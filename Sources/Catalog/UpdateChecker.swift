import Foundation

// 数据库更新检查：拉取上游 compatibility.json，与本地版本对比。
// 网络不可达时如实返回失败，不静默也不报错弹窗。
enum UpdateChecker {
    enum Status: Equatable {
        case upToDate(detail: String)
        case available(detail: String)
        case failed(reason: String)
    }

    struct RemoteSummary {
        let schema: Int
        let commit: String
        let readers: Int
        let profiles: Int
    }

    // 这里只同步兼容目录，不会下载或启用新的协议实现。
    private static let candidateURLs = [
        "https://raw.githubusercontent.com/wushuai0802/myfinder-device-battery/main/engine/compatibility.json",
    ]

    static func check() async -> Status {
        guard let local = localSummary() else {
            return .failed(reason: "本地数据库读取失败")
        }

        let remote: RemoteSummary
        do {
            remote = try await fetchRemote()
        } catch {
            return .failed(reason: "无法连接上游：\(error.localizedDescription)")
        }

        if remote.commit == local.commit && remote.readers == local.readers {
            return .upToDate(detail: "已是最新（\(local.readers) 个读取器）")
        }
        return .available(
            detail: "兼容目录有新版：读取器 \(local.readers) → \(remote.readers)，协议实现仍需本地支持")
    }

    private static func localSummary() -> RemoteSummary? {
        guard let url = Bundle.main.url(forResource: "compatibility", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let commit = (json["upstream"] as? [String: Any])?["commit"] as? String ?? ""
        let readers = (json["readers"] as? [Any])?.count ?? 0
        let profiles = (json["nativeProfiles"] as? [Any])?.count ?? 0
        return RemoteSummary(schema: json["schema"] as? Int ?? 0,
                             commit: commit, readers: readers, profiles: profiles)
    }

    private static func fetchRemote() async throws -> RemoteSummary {
        var lastError: Error?
        for src in candidateURLs {
            guard let url = URL(string: src) else { continue }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else { continue }
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                let commit = (json["upstream"] as? [String: Any])?["commit"] as? String ?? ""
                let readers = (json["readers"] as? [Any])?.count ?? 0
                let profiles = (json["nativeProfiles"] as? [Any])?.count ?? 0
                return RemoteSummary(schema: json["schema"] as? Int ?? 0,
                                     commit: commit, readers: readers, profiles: profiles)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? URLError(.cannotFindHost)
    }
}
