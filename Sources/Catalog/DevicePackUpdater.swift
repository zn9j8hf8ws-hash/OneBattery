import CryptoKit
import Foundation

enum DevicePackUpdateConfig {
    private static let feedURLKey = "ob.devicePackFeedURL"
    private static let publicKeyKey = "ob.devicePackPublicKey"

    static var feedURL: URL? {
        let value = ProcessInfo.processInfo.environment["ONEBATTERY_DEVICE_PACK_FEED_URL"]
            ?? UserDefaults.standard.string(forKey: feedURLKey)
        guard let value else { return nil }
        return URL(string: value)
    }

    static var publicKey: Data? {
        let value = ProcessInfo.processInfo.environment["ONEBATTERY_DEVICE_PACK_PUBLIC_KEY"]
            ?? UserDefaults.standard.string(forKey: publicKeyKey)
        guard let value else { return nil }
        return Data(base64Encoded: value)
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

enum DevicePackUpdater {
    enum Status: Equatable {
        case upToDate(version: Int)
        case installed(version: Int, devices: Int)
        case unavailable(String)
        case failed(String)
    }

    private static let maxManifestBytes = 256 * 1024
    private static let maxPackBytes = 2 * 1024 * 1024

    static func checkAndInstall() async -> Status {
        guard let feedURL = DevicePackUpdateConfig.feedURL else {
            return .unavailable("协议库更新源未配置")
        }
        guard let publicKey = DevicePackUpdateConfig.publicKey else {
            return .unavailable("协议库签名公钥未配置")
        }

        do {
            let manifestData = try await fetch(feedURL, limit: maxManifestBytes)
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

            let packData = try await fetch(packURL, limit: maxPackBytes)
            guard sha256(packData) == manifest.sha256.lowercased() else {
                throw ProtocolPackError.invalid("协议库 SHA256 校验失败")
            }
            guard let signature = Data(base64Encoded: manifest.signature),
                  verifySignature(signature, data: packData, publicKey: publicKey) else {
                throw ProtocolPackError.invalid("协议库签名校验失败")
            }

            let pack = try JSONDecoder().decode(ProtocolPack.self, from: packData)
            try ProtocolPackValidation.validate(pack)
            guard pack.version == manifest.version else {
                throw ProtocolPackError.invalid("协议库版本与更新清单不一致")
            }

            let current = HIDRuleRegistry.currentPack
            try ProtocolPackUpgradePolicy.validate(
                previous: current, candidate: pack)
            if pack.version == current.version {
                return .upToDate(version: current.version)
            }
            guard pack.version > current.version else {
                throw ProtocolPackError.invalid("拒绝安装旧版协议库")
            }

            let installed = try ProtocolPackStore.install(packData)
            HIDRuleRegistry.install(pack: installed, source: "在线更新")
            return .installed(version: installed.version, devices: installed.devices.count)
        } catch {
            return .failed(error.localizedDescription)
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
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count <= limit else {
            throw ProtocolPackError.invalid("协议库下载失败或文件过大")
        }
        return data
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
