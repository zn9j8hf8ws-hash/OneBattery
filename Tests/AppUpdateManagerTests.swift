import XCTest
@testable import OneBattery

@MainActor
final class AppUpdateManagerTests: XCTestCase {
    private func asset(_ name: String, digest: String? = nil) -> GitHubReleaseResponse.Asset {
        GitHubReleaseResponse.Asset(
            name: name,
            browser_download_url: "https://example.com/\(name)",
            digest: digest)
    }

    func testVersionParsingForBothTagStyles() {
        XCTAssertEqual(AppUpdateManager.versionString("v2.0.0"), "2.0.0")
        XCTAssertEqual(AppUpdateManager.versionString("v1.2.0-build7"), "1.2.0")
        XCTAssertEqual(AppUpdateManager.versionString("2.1.3"), "2.1.3")
        XCTAssertEqual(AppUpdateManager.buildNumber(fromTag: "v2.0.0"), nil)
        XCTAssertEqual(AppUpdateManager.buildNumber(fromTag: "v1.2.0-build7"), 7)
        XCTAssertEqual(AppUpdateManager.buildNumber(fromTag: "1.2.0-build12"), 12)
    }

    func testCompareVersions() {
        XCTAssertEqual(AppUpdateManager.compareVersions("2.0.0", "1.2.0"), 1)
        XCTAssertEqual(AppUpdateManager.compareVersions("1.2.0", "2.0.0"), -1)
        XCTAssertEqual(AppUpdateManager.compareVersions("2.0", "2.0.0"), 0)
        XCTAssertEqual(AppUpdateManager.compareVersions("v2.0.1", "2.0.0"), 1)
        XCTAssertEqual(AppUpdateManager.compareVersions("1.2.0-build7", "1.2.0"), 0)
    }

    func testIsNewerHandlesBuildSuffix() {
        XCTAssertTrue(AppUpdateManager.isNewer(
            version: "2.0.0", build: nil, thanVersion: "1.2.0", build: 7))
        XCTAssertFalse(AppUpdateManager.isNewer(
            version: "2.0.0", build: nil, thanVersion: "2.0.0", build: 8))
        XCTAssertFalse(AppUpdateManager.isNewer(
            version: "1.2.0", build: 7, thanVersion: "1.2.0", build: 7))
        XCTAssertTrue(AppUpdateManager.isNewer(
            version: "1.2.0", build: 8, thanVersion: "1.2.0", build: 7))
        XCTAssertFalse(AppUpdateManager.isNewer(
            version: "1.2.0", build: nil, thanVersion: "1.2.0", build: 7))
        XCTAssertTrue(AppUpdateManager.isNewer(
            version: "2.0.0", build: nil, thanVersion: "1.2.0", build: 0))
    }

    func testPickAssetMatchesUniversalNameAndChecksum() {
        let assets = [
            asset("Source code (zip)"),
            asset("OneBattery-2.0.0-macOS-universal.zip", digest: "sha256:abc"),
            asset("OneBattery-2.0.0-macOS-universal.zip.sha256"),
            asset("SomethingElse.zip"),
        ]
        let picked = AppUpdateManager.pickAsset(assets, version: "2.0.0")
        XCTAssertEqual(picked?.zip.name, "OneBattery-2.0.0-macOS-universal.zip")
        XCTAssertEqual(picked?.zip.digest, "sha256:abc")
        XCTAssertEqual(picked?.checksum?.name, "OneBattery-2.0.0-macOS-universal.zip.sha256")
    }

    func testPickAssetFallsBackToPrefixAndIgnoresSourceZip() {
        let assets = [
            asset("Source code (zip)"),
            asset("OtherApp-1.0.zip"),
            asset("OneBattery-beta.zip"),
        ]
        XCTAssertEqual(
            AppUpdateManager.pickAsset(assets, version: "9.9.9")?.zip.name,
            "OneBattery-beta.zip")
        XCTAssertNil(AppUpdateManager.pickAsset([asset("Source code (zip)")], version: "1.0.0"))
    }

    func testPlainReleaseNotesStripsMarkdown() {
        let notes = """
        # 更新内容

        - **修复** `检查更新` [链接](https://example.com)
        * 增加了分段统计
        """
        let plain = AppUpdateManager.plainReleaseNotes(notes)
        XCTAssertEqual(plain, "更新内容\n\n• 修复 检查更新 链接\n• 增加了分段统计")
    }
}
