import Foundation
import Testing
@testable import AskGPTCore

struct AppUpdateTests {
    private let releases = "https://github.com/Woyekun-cell/Ask-for-GPT/releases"

    private func release(
        tag: String = "v1.2.10",
        draft: Bool = false,
        prerelease: Bool = false,
        asset: [String: Any]? = nil,
        body: String? = nil
    ) throws -> Data {
        let name = "Ask-for-GPT-\(tag.dropFirst())-macOS-arm64.dmg"
        let package: [String: Any] = [
            "name": name, "state": "uploaded", "size": 3_000,
            "browser_download_url": "\(releases)/download/\(tag)/\(name)"
        ]
        var value: [String: Any] = [
            "tag_name": tag, "draft": draft, "prerelease": prerelease,
            "html_url": "\(releases)/tag/\(tag)", "assets": [asset ?? package]
        ]
        if let body { value["body"] = body }
        return try JSONSerialization.data(withJSONObject: value)
    }

    @Test func selectsOnlyVersionsNewerThanTheInstalledBundle() throws {
        let bytes = try release()
        let update = try AppUpdate.parseRelease(bytes, installedVersion: "1.2.9")
        #expect(update?.version == "1.2.10")
        #expect(update?.downloadURL.absoluteString == "\(releases)/download/v1.2.10/Ask-for-GPT-1.2.10-macOS-arm64.dmg")
        #expect(try AppUpdate.parseRelease(bytes, installedVersion: "1.2") == update)
        #expect(try AppUpdate.parseRelease(bytes, installedVersion: "1.02.09") == update)
        for installed in ["1.2.10", "1.2.11", "2.0.0", "unknown", "01.2.9", "1.2.9.0"] {
            #expect(try AppUpdate.parseRelease(bytes, installedVersion: installed) == nil)
        }
    }

    @Test func readsOnlySupportedEnglishHighlightsAndBoundsTheirLength() throws {
        let body = """
        ## 更新说明
        - 論文のメモ
        ## English
        - **Nested outline**
        - Older section
        ## Update highlights
        - **Open the update dialog**
        - \(String(repeating: "x", count: 111))
        \((1...8).map { "- Item \($0)" }.joined(separator: "\n"))
        ## Other
        - Do not include separate sections
        """
        let update = try AppUpdate.parseRelease(release(body: body.replacingOccurrences(of: "\n", with: "\r\n")), installedVersion: "1.2.9")
        #expect(update?.highlights == ["Open the update dialog", "Item 1", "Item 2", "Item 3", "Item 4", "Item 5", "Item 6"])
        let translatedOnly = try AppUpdate.parseRelease(release(body: "## 更新说明\n- 論文のメモ"), installedVersion: "1.2.9")
        #expect(translatedOnly?.highlights == [])
    }

    @Test func ignoresDraftsPrereleasesMalformedTagsAndInvalidAssets() throws {
        for bytes in [
            try release(draft: true),
            try release(prerelease: true),
            try release(tag: "v1.3.0-beta"),
            try release(tag: "v1.03.0"),
            try release(tag: "v1.3.0%2Fother"),
            try release(tag: "v1.3"),
            try release(tag: "v1.3.0\n")
        ] {
            #expect(try AppUpdate.parseRelease(bytes, installedVersion: "1.2.9") == nil)
        }
        let correctName = "Ask-for-GPT-1.2.10-macOS-arm64.dmg"
        let correctURL = "\(releases)/download/v1.2.10/\(correctName)"
        for (name, state, size, url) in [
            ("Ask-for-GPT-1.2.10-macOS-arm64.zip", "uploaded", 3_000, correctURL),
            (correctName, "open", 3_000, correctURL),
            (correctName, "uploaded", 0, correctURL),
            (correctName, "uploaded", 3_000, correctURL + "?extra=1"),
            (correctName, "uploaded", 3_000, "https://another.example/\(correctName)"),
            (correctName, "uploaded", 3_000, correctURL.replacingOccurrences(of: "Woyekun-cell", with: "different-owner"))
        ] {
            let bytes = try release(asset: ["name": name, "state": state, "size": size, "browser_download_url": url])
            #expect(try AppUpdate.parseRelease(bytes, installedVersion: "1.2.9") == nil)
        }
    }

    @Test func publicFallbackRequiresTheExactProjectAndAssetHost() throws {
        let location = "\(releases)/tag/v1.2.10"
        let fallback = AppUpdate.releaseAt(location: location, installedVersion: "1.2.9")
        let fromAPI = try AppUpdate.parseRelease(release(), installedVersion: "1.2.9")
        #expect(fallback == fromAPI)
        for other in [
            location + "?extra=1", location + "#fragment",
            "http://github.com/Woyekun-cell/Ask-for-GPT/releases/tag/v1.2.10",
            location.replacingOccurrences(of: "github.com", with: "github.com.example"),
            location.replacingOccurrences(of: "Ask-for-GPT", with: "Other")
        ] {
            #expect(AppUpdate.releaseAt(location: other, installedVersion: "1.2.9") == nil)
        }
        #expect(AppUpdate.releaseAt(location: location, installedVersion: "1.2.10") == nil)
        #expect(AppUpdate.isAssetRedirect("https://release-assets.githubusercontent.com/github-production-release-asset/123?sig=one"))
        #expect(!AppUpdate.isAssetRedirect("https://release-assets.githubusercontent.com.evil.example/file"))
        #expect(!AppUpdate.isAssetRedirect("https://sneaky@release-assets.githubusercontent.com/file"))
        #expect(!AppUpdate.isAssetRedirect("http://release-assets.githubusercontent.com/file"))
    }
}
