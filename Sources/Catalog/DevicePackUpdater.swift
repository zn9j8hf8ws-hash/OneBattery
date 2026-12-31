import CryptoKit
import Foundation

enum DevicePackUpdateConfig {
    private static let feedURLKey = "ob.devicePackFeedURL"
    private static let publicKeyKey = "ob.devicePackPublicKey"
    private static let defaultFeedURLString =
        "https://github.com/zn9j8hf8ws-hash/OneBattery/releases/download/device-pack/device-pack-manifest.json"
    private static let defaultPublicKeyBase64 =
        "4Vdb2OFKY6KLH13Ve6I9PE68leZ31ykUNf1amCgHanw="

    static var feedURL: URL? {
        let value = ProcessInfo.processInfo.environment["ONEBATTERY_DEVICE_PACK_FEED_URL"]
            ?? UserDefaults.standard.string(forKey: feedURLKey)
        if let value { return URL(string: value) }
        return URL(string: defaultFeedURLString)
    }

    static var publicKey: Data? {
        let value = ProcessInfo.processInfo.environment["ONEBATTERY_DEVICE_PACK_PUBLIC_KEY"]
            ?? UserDefaults.standard.string(forKey: publicKeyKey)
        if let value { return Data(base64Encoded: value) }
        return Data(base64Encoded: defaultPublicKeyBase64)
    }

    static var isConfigured: Bool {
        feedURL != nil && publicKey != nil
    }
}

struct DevicePackUpdateManifest: Codable {
    let schema: Int
    let version: Int
    let generatedFrom: String
    let packURL: String
    let sha256: String
    let signature: String
}

struct DevicePackUpdateProgress: Sendable {
    let stage: String
    let fraction: Double
}

enum DevicePackUpdater {
    enum Status: Equatable {
        case upToDate(version: Int)
        case installed(version: Int, devices: Int)
        case unavailable(String)
        case failed(String)
    }

    private static let maxManifestBytes = 256 * 1024
    private static let maxPackBytes = 2 * 1024 * 1024

    static func checkAndInstall(
        progress: (@MainActor @Sendable (DevicePackUpdateProgress) -> Void)? = nil
    ) async -> Status {
        func report(_ stage: String, _ fraction: Double) async {
            guard let progress else { return }
            await progress(DevicePackUpdateProgress(
                stage: stage, fraction: min(max(fraction, 0), 1)))
        }

        guard let feedURL = DevicePackUpdateConfig.feedURL else {
            return .unavailable("协议库更新源未配置")
        }
        guard let publicKey = DevicePackUpdateConfig.publicKey else {
            return .unavailable("协议库签名公钥未配置")
        }

        await report("正在连接更新服务", 0.05)
        do {
            let manifestData = try await fetch(feedURL, limit: maxManifestBytes)
            await report("正在读取更新清单", 0.15)
            let manifest = try JSONDecoder().decode(
                DevicePackUpdateManifest.self, from: manifestData)
            guard manifest.schema == 1,
                  manifest.version > 0,
                  manifest.generatedFrom.count <= 200 else {
                throw ProtocolPackError.invalid("协议库更新清单格式错误")
            }
            guard let packURL = URL(string: manifest.packURL),
                  packURL.scheme == "https" else {
                throw ProtocolPackError.invalid("协议库下载地址必须使用 HTTPS")
            }

            await report("正在下载协议数据", 0.25)
            let packData = try await fetch(packURL, limit: maxPackBytes)
            await report("正在校验协议数据", 0.55)
            guard sha256(packData) == manifest.sha256.lowercased() else {
                throw ProtocolPackError.invalid("协议库 SHA256 校验失败")
            }
            guard let signature = Data(base64Encoded: manifest.signature),
                  verifySignature(signature, data: packData, publicKey: publicKey) else {
                throw ProtocolPackError.invalid("协议库签名校验失败")
            }

            await report("正在解析协议数据", 0.68)
            let pack = try JSONDecoder().decode(ProtocolPack.self, from: packData)
            try ProtocolPackValidation.validate(pack)
            guard pack.version == manifest.version else {
                throw ProtocolPackError.invalid("协议库版本与更新清单不一致")
            }

            await report("正在检查协议兼容性", 0.8)
            let current = HIDRuleRegistry.currentPack
            try ProtocolPackUpgradePolicy.validate(
                previous: current, candidate: pack)
            if pack.version == current.version {
                await report("已是最新协议库", 1.0)
                return .upToDate(version: current.version)
            }
            guard pack.version > current.version else {
                throw ProtocolPackError.invalid("拒绝安装旧版协议库")
            }

            await report("正在安装协议数据", 0.9)
            let installed = try ProtocolPackStore.install(packData)
            HIDRuleRegistry.install(pack: installed, source: "在线更新")
            await report("更新完成", 1.0)
            return .installed(
                version: installed.version,
                devices: HIDRuleRegistry.availableDeviceCount)
        } catch let error as ProtocolPackError {
            return .failed(error.localizedDescription)
        } catch {
            return .failed("协议库更新失败，请检查网络连接")
        }
    }

    static func verifySignature(_ signature: Data, data: Data, publicKey: Data) -> Bool {
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey) else {
            return false
        }
        return key.isValidSignature(signature, for: data)
    }

    private static func fetch(_ url: URL, limit: Int) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("OneBattery", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw ProtocolPackError.invalid("协议库下载失败，请检查网络连接")
        }
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ProtocolPackError.invalid("协议库下载失败（HTTP \(code)）")
        }
        guard data.count <= limit else {
            throw ProtocolPackError.invalid("协议库文件过大")
        }
        return data
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
