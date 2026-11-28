import CryptoKit
import Foundation

public struct ChatContextCheckpoint: Codable, Equatable, Sendable {
    public let text: String
    public let coveredMessageCount: Int
    private let coveredMessageDigest: Data
    private static let maximumSummaryBytes = 12 * 1024

    public init?(text: String, historyPrefix: ArraySlice<ChatMessage>) {
        let summary = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !historyPrefix.isEmpty, !summary.isEmpty, summary.utf8.count <= Self.maximumSummaryBytes else { return nil }
        self.text = summary
        self.coveredMessageCount = historyPrefix.count
        self.coveredMessageDigest = Self.digest(historyPrefix)
    }

    /// A concurrent edit or merge can change the prefix without changing its size.
    public func coveredCount(in history: [ChatMessage]) -> Int {
        guard coveredMessageCount > 0, coveredMessageCount <= history.count,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= Self.maximumSummaryBytes,
              Self.digest(history.prefix(coveredMessageCount)) == coveredMessageDigest else { return 0 }
        return coveredMessageCount
    }

    private static func digest(_ messages: ArraySlice<ChatMessage>) -> Data {
        var hash = SHA256()
        for message in messages {
            withUnsafeBytes(of: message.id.uuid) { hash.update(bufferPointer: $0) }
        }
        return Data(hash.finalize())
    }
}

public enum ChatContextCompaction {
    private static let triggerMessages = 24
    private static let triggerBytes = 32 * 1024
    private static let retainedMessages = 8
    private static let retainedBytes = 16 * 1024
    private static let batchBytes = 48 * 1024

    /// Returns the end of the next prefix to summarize, leaving a contiguous tail of whole turns.
    public static func cutoff(in history: [ChatMessage], after covered: Int) -> Int? {
        guard (0...history.count).contains(covered) else { return nil }
        let pending = history.suffix(from: covered)
        guard pending.count > triggerMessages || pending.reduce(0, { $0 + $1.text.utf8.count }) > triggerBytes else { return nil }

        var tailStart = history.endIndex
        var tailBytes = 0
        while let turnStart = history[covered..<tailStart].lastIndex(where: { $0.role == .user }) {
            guard history.endIndex - turnStart <= retainedMessages else { break }
            let turnBytes = history[turnStart..<tailStart].reduce(0) { $0 + $1.text.utf8.count }
            guard tailBytes + turnBytes <= retainedBytes else { break }
            tailStart = turnStart
            tailBytes += turnBytes
        }
        return tailStart > covered ? tailStart : nil
    }

    /// Batches are transient inputs. A split message keeps its role, ID, and exact text in order.
    public static func batches(_ messages: ArraySlice<ChatMessage>) -> [[ChatMessage]] {
        var result: [[ChatMessage]] = []
        var batch: [ChatMessage] = []
        var size = 0

        func append(_ message: ChatMessage, bytes: Int) {
            if !batch.isEmpty && size + bytes > batchBytes {
                result.append(batch)
                batch = []
                size = 0
            }
            batch.append(message)
            size += bytes
        }

        for message in messages {
            let bytes = message.text.utf8.count
            guard bytes > batchBytes else {
                append(message, bytes: bytes)
                continue
            }

            var fragment = ""
            var fragmentBytes = 0
            func flush() {
                guard fragmentBytes > 0 else { return }
                var part = message
                part.text = fragment
                append(part, bytes: fragmentBytes)
                fragment = ""
                fragmentBytes = 0
            }

            for character in message.text {
                let characterBytes = character.utf8.count
                if characterBytes <= batchBytes {
                    if fragmentBytes + characterBytes > batchBytes { flush() }
                    fragment.append(character)
                    fragmentBytes += characterBytes
                } else {
                    // An arbitrarily long combined character may fill a batch on its own.
                    // Split it at scalar boundaries so even that input stays valid UTF-8.
                    for scalar in character.unicodeScalars {
                        let scalarBytes = scalar.utf8.count
                        if fragmentBytes + scalarBytes > batchBytes { flush() }
                        fragment.unicodeScalars.append(scalar)
                        fragmentBytes += scalarBytes
                    }
                }
            }
            flush()
        }
        if !batch.isEmpty { result.append(batch) }
        return result
    }
}
