import CryptoKit
import Foundation

public enum ZoteroReadingAction: Sendable {
    case jump(attachmentID: String, page: Int, quote: String)
    case saveNote(attachmentID: String, requestID: UUID, sections: PaperReadingCard)

    fileprivate func wireBody() throws -> Data {
        let body: [String: Any]
        switch self {
        case let .jump(attachmentID, page, quote):
            guard (1...2_000).contains(page), !quote.isEmpty, quote.utf8.count <= 6_000 else {
                throw PaperReadingFailure.refused
            }
            body = ["action": "jump", "attachmentID": attachmentID, "page": page, "quote": quote]
        case let .saveNote(attachmentID, requestID, sections):
            guard sections.isValid else { throw PaperReadingFailure.invalidDraft }
            body = ["action": "saveNote", "attachmentID": attachmentID, "requestID": requestID.uuidString.lowercased(),
                    "sections": ["findings": sections.findings, "design": sections.design,
                                 "limitations": sections.limitations, "sources": sections.sources]]
        }
        let encoded = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        guard encoded.count <= 128 * 1_024 else { throw PaperReadingFailure.refused }
        return encoded
    }
}

public enum ZoteroReadingClient {
    private static let endpoint = URL(string: "http://127.0.0.1:23119/askgpt/reading-action")!
    private static let timeout: TimeInterval = 18

    static func makeRequest(configuration: InlineConnectionConfiguration, action: ZoteroReadingAction,
                            nonce: String, timestamp: Int64) throws -> URLRequest {
        try configuration.validate()
        guard ZoteroPaperShortcut.isValidNonce(nonce), timestamp > 0 else { throw PaperReadingFailure.refused }
        let body = try action.wireBody()
        var message = Data("askgpt-reading-v1\n\(timestamp)\n\(nonce)\n".utf8)
        message.append(body)
        let proof = HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: Data(configuration.token.utf8)))
            .map { String(format: "%02x", $0) }.joined()
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(String(timestamp), forHTTPHeaderField: "X-AskGPT-Timestamp")
        request.setValue(nonce, forHTTPHeaderField: "X-AskGPT-Nonce")
        request.setValue(proof, forHTTPHeaderField: "X-AskGPT-Proof")
        return request
    }

    @discardableResult public static func send(configuration: InlineConnectionConfiguration, action: ZoteroReadingAction) async throws -> String? {
        let request = try makeRequest(configuration: configuration, action: action,
            nonce: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            timestamp: Int64(Date().timeIntervalSince1970 * 1_000))
        let options = URLSessionConfiguration.ephemeral
        options.connectionProxyDictionary = [:]
        options.timeoutIntervalForResource = timeout
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.httpShouldSetCookies = false
        let session = URLSession(configuration: options, delegate: ZoteroPaperShortcut.NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode != 404 else {
                throw PaperReadingFailure.connection
            }
            guard http.statusCode == 200, response.expectedContentLength <= 1_024 else { throw PaperReadingFailure.refused }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 1_024 else { throw PaperReadingFailure.refused }
                data.append(byte)
            }
            let reply = try JSONDecoder().decode(Acknowledgment.self, from: data)
            guard reply.ok else { throw PaperReadingFailure.refused }
            switch action {
            case .jump:
                guard ["quote", "page"].contains(reply.precision) else { throw PaperReadingFailure.refused }
            case .saveNote:
                guard let key = reply.noteKey, key.utf8.count == 8,
                      key.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }) else {
                    throw PaperReadingFailure.refused
                }
            }
            return reply.precision
        } catch let error as PaperReadingFailure {
            throw error
        } catch {
            try Task.checkCancellation()
            throw PaperReadingFailure.connection
        }
    }

    private struct Acknowledgment: Decodable {
        let ok: Bool
        let precision: String?
        let noteKey: String?
    }
}
