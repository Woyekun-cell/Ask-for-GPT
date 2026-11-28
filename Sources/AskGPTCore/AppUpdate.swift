import Foundation

public struct AppUpdate: Equatable, Sendable {
    public let version: String
    public let downloadURL: URL
    public let highlights: [String]

    private init(version: String, downloadURL: URL, highlights: [String] = []) {
        self.version = version
        self.downloadURL = downloadURL
        self.highlights = highlights
    }

    private static let releases = "https://github.com/Woyekun-cell/Ask-for-GPT/releases"
    private static let api = URL(string: "https://api.github.com/repos/Woyekun-cell/Ask-for-GPT/releases/latest")!
    private static let publicLatest = URL(string: releases + "/latest")!
    private static let timeout: TimeInterval = 8
    private static let maximumResponseBytes = 512 * 1_024

    public static func latest(installedVersion: String) async throws -> Self? {
        #if arch(arm64)
        guard components(installedVersion) != nil else { return nil }
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForResource = timeout
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.httpShouldSetCookies = false
        let session = URLSession(configuration: options, delegate: ZoteroPaperShortcut.NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var request = releaseRequest(api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == api else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200:
            guard response.expectedContentLength <= maximumResponseBytes else { throw URLError(.dataLengthExceedsMaximum) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maximumResponseBytes else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            return try parseRelease(data, installedVersion: installedVersion)
        case 403, 429:
            // GitHub shares an anonymous API quota across clients behind the same network.
            return try await latestFromPublicPage(session: session, installedVersion: installedVersion)
        case 404:
            return nil
        default:
            throw URLError(.badServerResponse)
        }
        #else
        return nil
        #endif
    }

    private static func latestFromPublicPage(session: URLSession, installedVersion: String) async throws -> Self? {
        var request = releaseRequest(publicLatest)
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url == publicLatest, http.statusCode == 302,
              let location = http.value(forHTTPHeaderField: "Location"),
              let update = releaseAt(location: location, installedVersion: installedVersion) else { return nil }
        request = releaseRequest(update.downloadURL)
        request.httpMethod = "HEAD"
        let (_, asset) = try await session.data(for: request)
        guard let download = asset as? HTTPURLResponse, download.url == update.downloadURL, download.statusCode == 302,
              let redirect = download.value(forHTTPHeaderField: "Location"), isAssetRedirect(redirect) else { return nil }
        return update
    }

    private static func releaseRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("Ask-for-GPT", forHTTPHeaderField: "User-Agent")
        return request
    }

    static func parseRelease(_ data: Data, installedVersion: String) throws -> Self? {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.html_url == releases + "/tag/" + release.tag_name,
              let update = releaseAt(location: release.html_url, installedVersion: installedVersion),
              release.assets.contains(where: {
                  $0.name == update.downloadURL.lastPathComponent && $0.state == "uploaded" && $0.size > 0 &&
                      $0.browser_download_url == update.downloadURL.absoluteString
              }) else { return nil }
        return Self(version: update.version, downloadURL: update.downloadURL, highlights: releaseHighlights(release.body))
    }

    private static func releaseHighlights(_ body: String?) -> [String] {
        guard let body else { return [] }
        let headings = ["## update highlights", "## what's new", "## what’s new", "## english"]
        let rows = body.prefix(24_000).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for heading in headings {
            guard let start = rows.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == heading }) else { continue }
            let items = rows.dropFirst(start + 1).prefix(while: { !$0.hasPrefix("# ") && !$0.hasPrefix("## ") })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.hasPrefix("- ") || $0.hasPrefix("* ") }
                .map { String($0.dropFirst(2)).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0.count <= 110 &&
                    !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
            if !items.isEmpty { return Array(items.prefix(7)) }
        }
        return []
    }

    static func releaseAt(location: String, installedVersion: String) -> Self? {
        let prefix = releases + "/tag/v"
        guard location.hasPrefix(prefix) else { return nil }
        let version = String(location.dropFirst(prefix.count))
        guard let current = components(installedVersion), let candidate = components(version),
              current.lexicographicallyPrecedes(candidate), version == candidate.map(String.init).joined(separator: "."),
              let url = URL(string: releases + "/download/v\(version)/Ask-for-GPT-\(version)-macOS-arm64.dmg")
        else { return nil }
        return Self(version: version, downloadURL: url)
    }

    static func isAssetRedirect(_ value: String) -> Bool {
        guard let url = URLComponents(string: value) else { return false }
        return url.scheme == "https" && url.host == "release-assets.githubusercontent.com" &&
            url.user == nil && url.password == nil && url.port == nil && url.fragment == nil
    }

    private static func components(_ version: String) -> [Int]? {
        guard version.utf8.count <= 10, let first = version.utf8.first, (49...57).contains(first) else { return nil }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers = [0, 0, 0]
        for (index, part) in parts.enumerated() {
            guard part.utf8.count <= (index == 0 ? 4 : 2),
                  part.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(part) else { return nil }
            numbers[index] = value
        }
        return numbers
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let state: String
            let size: Int
            let browser_download_url: String
        }

        let tag_name: String
        let html_url: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
        let body: String?
    }
}
