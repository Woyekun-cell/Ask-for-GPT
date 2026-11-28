import Foundation
import Testing
@testable import AskGPTCore

struct ChatContextCompactionTests {
    @Test func thresholdsLeaveTheNewestWholeTurns() {
        let small = conversation(turns: 13)
        #expect(ChatContextCompaction.cutoff(in: Array(small.prefix(24)), after: 0) == nil)
        #expect(ChatContextCompaction.cutoff(in: small, after: 2) == nil)
        #expect(ChatContextCompaction.cutoff(in: small, after: 0) == 18)

        let large = conversation(turns: 3, text: String(repeating: "a", count: 6 * 1024))
        #expect(ChatContextCompaction.cutoff(in: large, after: 0) == 4)
        let oversizedLatestTurn = [
            ChatMessage(role: .user, text: "Question"),
            ChatMessage(role: .assistant, text: String(repeating: "a", count: 33 * 1024))
        ]
        #expect(ChatContextCompaction.cutoff(in: oversizedLatestTurn, after: 0) == oversizedLatestTurn.count)
    }

    @Test func checkpointsApplyOnlyToTheSameOrderedPrefix() throws {
        let history = conversation(turns: 3)
        let checkpoint = try #require(ChatContextCheckpoint(text: " Summary \n", historyPrefix: history.prefix(4)))
        #expect(checkpoint.text == "Summary")
        #expect(checkpoint.coveredMessageCount == 4)
        #expect(checkpoint.coveredCount(in: history + conversation(turns: 1)) == 4)
        #expect(checkpoint.coveredCount(in: Array(history.prefix(3))) == 0)

        var reordered = history
        reordered.swapAt(0, 2)
        #expect(checkpoint.coveredCount(in: reordered) == 0)
        #expect(checkpoint.coveredCount(in: conversation(turns: 3)) == 0)
        #expect(ChatContextCheckpoint(text: "  ", historyPrefix: history[...]) == nil)
        #expect(ChatContextCheckpoint(text: "Summary", historyPrefix: history.prefix(0)) == nil)
        #expect(ChatContextCheckpoint(text: String(repeating: "字", count: 4097), historyPrefix: history[...]) == nil)
    }

    @Test func archivesDecodeWithoutCheckpointsAndPreserveNewOnes() throws {
        let old = Data(#"{"lastScope":"nearby","nearby":[],"whole":[]}"#.utf8)
        let decoder = JSONDecoder()
        #expect(try decoder.decode(PaperChatRecord.self, from: old) == PaperChatRecord())

        let messages = conversation(turns: 2)
        let checkpoint = try #require(ChatContextCheckpoint(text: "Earlier discussion", historyPrefix: messages.prefix(2)))
        let record = PaperChatRecord(nearby: messages, contextCheckpoints: ["nearby": checkpoint])
        let restored = try decoder.decode(PaperChatRecord.self, from: JSONEncoder().encode(record))
        #expect(restored == record)
        #expect(restored.contextCheckpoints?["nearby"]?.coveredCount(in: restored.nearby) == 2)
    }

    @Test func oversizedMultilingualMessagesAreBatchedWithoutLoss() throws {
        let question = ChatMessage(role: .user, text: "Explain these results")
        let first = ChatMessage(role: .assistant, text: String(repeating: "👩🏾‍🔬e\u{301}核", count: 3000))
        let second = ChatMessage(role: .assistant, text: "e" + String(repeating: "\u{301}", count: 25_000))
        let tail = ChatMessage(role: .user, text: "Now describe the limitation")
        let history = [question, first, second, tail]
        let batches = ChatContextCompaction.batches(history[...])
        let fragments = batches.flatMap { $0 }

        #expect(batches.allSatisfy { $0.reduce(0, { $0 + $1.text.utf8.count }) <= 48 * 1024 })
        #expect(fragments.first == question)
        #expect(fragments.last == tail)
        for message in [first, second] {
            let parts = fragments.filter { $0.id == message.id }
            #expect(parts.count > 1)
            #expect(parts.allSatisfy { $0.role == message.role })
            #expect(Array(parts.map(\.text).joined().utf8) == Array(message.text.utf8))
        }
        #expect(fragments.prefix { $0.id != second.id }.dropFirst().allSatisfy { $0.id == first.id })
        #expect(ChatContextCompaction.batches(history.prefix(0)).isEmpty)
    }

    private func conversation(turns: Int, text: String = "brief") -> [ChatMessage] {
        (0..<turns).flatMap { _ in [
            ChatMessage(role: .user, text: text),
            ChatMessage(role: .assistant, text: text)
        ] }
    }
}
