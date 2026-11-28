import Foundation
import Testing
@testable import AskGPTCore

struct PaperReadingTests {
    @Test func citedPassagesComeFromThisTurnAndSurviveSavedHistory() throws {
        let catalog = PaperEvidenceCatalog(pages: [
            .init(number: 4, text: "The study randomized 24 fish.\n\nGroup B received vehicle."),
            .init(number: 6, text: "This is the follow-up period.")
        ])
        #expect(catalog.pages.first?.text.contains("[[p4.2]] Group B received vehicle.") == true)
        let answer = "对照组收到溶媒。[[p4.2]] [[p5.1]] [[p4.2]]"
        let sources = catalog.citations(in: answer)
        #expect(sources.map(\.quote) == ["Group B received vehicle."])
        let message = ChatMessage(role: .assistant, text: answer, paperSources: sources)
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        #expect(restored.paperSources == sources)
        let rendered = PaperEvidenceCatalog.render(answer, sources: sources) { _ in "paper-source://fixture/p4.2" }
        #expect(rendered.contains("[PDF p. 4](paper-source://fixture/p4.2)"))
        #expect(!rendered.contains("p5.1"))
        #expect(PaperEvidenceCatalog.render("仍在生成 [[p4.", sources: [], link: nil) == "仍在生成 ")
    }

    @Test func aCitationRunDisplaysOneLinkPerPageWithoutLosingSeparatePassages() {
        let catalog = PaperEvidenceCatalog(pages: [
            .init(number: 10, text: "The first result is supported here.\n\nThe second result has its own evidence."),
            .init(number: 11, text: "The follow-up controlled for sample size.")
        ])
        let text = "结论。[[p10.1]] [[p10.2]] [[p10.1]]，[[p11.1]]"
        let sources = catalog.citations(in: text)
        let display = PaperEvidenceCatalog.renderGroups(text, sources: sources) { $0.map(\.marker).joined(separator: "+") }
        #expect(display == "结论。 [PDF p. 10 · 2 passages](p10.1+p10.2) [PDF p. 11](p11.1)")
        #expect(PaperEvidenceCatalog.withoutMarkers(text) == "结论。")
    }

    @Test func eachSentenceKeepsItsOwnInlineLinkEvenOnTheSamePage() {
        let catalog = PaperEvidenceCatalog(pages: [
            .init(number: 4, text: "The study used an independent control.\n\nThe groups had equal sample sizes.")
        ])
        let answer = "**设计**采用独立对照。[[p4.1]]\n\n两组样本量相同。[[p4.2]] [[p2.9]]"
        let rendered = PaperEvidenceCatalog.renderGroups(answer, sources: catalog.citations(in: answer)) {
            "askgpt-paper-source://fixture/" + $0.map(\.marker).joined(separator: "+")
        }
        #expect(rendered == "**设计**采用独立对照。 [PDF p. 4](askgpt-paper-source://fixture/p4.1)\n\n两组样本量相同。 [PDF p. 4](askgpt-paper-source://fixture/p4.2)")
    }

    @Test func numberedPointsReuseOnlyTheirOwnVerifiedCitations() {
        let text = """
        Intro evidence [[p1.1]]
        1. Counts. [[p2.1]] [[p99.9]]
           More detail. [[p2.2]] [[p2.1]]
        2. Outcome. [[p3.1]]
        Final summary [[p4.1]]
        4、Another outcome. [[p4.2]]

        Separate paragraph [[p4.3]]
        5. Unsupported point [[p98.7]]
        """
        let points = PaperEvidenceCatalog.numberedPointMarkers(in: text,
            verified: ["p1.1", "p2.1", "p2.2", "p3.1", "p4.1", "p4.2", "p4.3"])
        #expect(points.map(\.number) == [1, 2, 4])
        #expect(points.map(\.markers) == [["p2.1", "p2.2"], ["p3.1"], ["p4.2"]])
    }

    @Test func repeatedPointNumbersAndNestedOrFencedExamplesAreExcluded() {
        let text = """
        1. First list. [[p1.1]]
        2. Unambiguous. [[p2.1]]
           3. Ambiguous nested numbering. [[p3.1]]
           Still nested. [[p3.2]]
        1. Restarted numbering. [[p1.2]]
        ```markdown
        4. Example only. [[p4.1]]
        ```
        5) Additional finding. [[p5.1]]
        """
        let points = PaperEvidenceCatalog.numberedPointMarkers(in: text,
            verified: ["p1.1", "p1.2", "p2.1", "p3.1", "p3.2", "p4.1", "p5.1"])
        #expect(points.map(\.number) == [2, 5])
        #expect(points.map(\.markers) == [["p2.1"], ["p5.1"]])
    }

    @Test func localActionOutputRequiresOneFinalBoundAndSupportedPlan() throws {
        let request = "Save this answer to a note"
        let body = #"{"request":"Save this answer to a note","operations":[{"type":"note","target":"answer"}]}"#
        let answer = "Verified result. [[p4.2]]"
        let line = PaperChatActionOutput.marker + " " + body
        let valid = PaperChatActionOutput.separate(answer + "\n" + line + "\n", question: request)
        #expect(valid.text == answer)
        #expect(valid.body == body)
        for output in [answer + "\n" + line + "\nContinue reading", answer + "\n" + line + "\n" + line,
                       answer + "\n" + line.replacingOccurrences(of: "note", with: "unsupported"),
                       answer + "\n" + line.replacingOccurrences(of: #""target":"answer""#, with: #""target":"previous-paper""#)] {
            let rejected = PaperChatActionOutput.separate(output, question: request)
            #expect(rejected.body == nil)
            #expect(!rejected.text.contains(PaperChatActionOutput.marker))
        }
        #expect(PaperChatActionOutput.separate(answer + "\n" + line,
                question: "Explain this abstract.").body == nil)
        let invented = #"{"request":"Replace my last note","operations":[{"type":"noteReplace","text":"Invented"}]}"#
        #expect(PaperChatActionOutput.separate(answer + "\n" + PaperChatActionOutput.marker + " " + invented,
                question: "Replace my last note").body == nil)
        let ordinary = "\n- **Answer** [[p4.1]]\n"
        #expect(PaperChatActionOutput.separate(ordinary, question: request).text == ordinary)
    }

    @Test func actionControlLineNeverAppearsAcrossStreamBoundaries() {
        let visible = "A result. [[p4.1]]\n"
        let result = visible + PaperChatActionOutput.marker + #" {"operations":[]}"#
        var filter = PaperChatActionOutput.Stream()
        var streamed = ""
        for character in result { streamed += filter.append(String(character)) }
        #expect(streamed == visible)
        #expect(filter.append("more control text").isEmpty)
    }

    @Test func nativeNoteToolAcceptsThePreviousAnswerAsItsSource() throws {
        let question = "上面讲配体的那个回答，我以后还想翻出来看，你给我在这篇文献底下单独留一份吧"
        let output = #"{"answer":"","request":"\#(question)","operations":[{"type":"note","target":"previousAnswer","text":null}]}"#
        let decoded = PaperChatActionOutput.decode(output, question: question)
        let data = try #require(decoded.body?.data(using: .utf8))
        let plan = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(plan["request"] as? String == question)
        #expect(plan["operations"] as? [[String: String]] == [["type": "note", "target": "previousAnswer"]])
        #expect(PaperChatActionOutput.decode(output, question: "解释配体。").body == nil)
        #expect(PaperChatActionOutput.decode(output, question: "先别处理。" + question).rejectedOperation)
        #expect(PaperChatActionOutput.decode(output.replacingOccurrences(of: "previousAnswer", with: "answer"),
            question: question).rejectedOperation)
        #expect(PaperChatActionOutput.decode(#"{"answer":"普通回答","request":null,"operations":[]}"#,
            question: question).text == "普通回答")
    }

    @Test func structuredAnswerStreamsOnlyVisibleTextAcrossJSONEscapes() {
        let output = #"{"request":"private","answer":"研究发现\n\"蓝色\" 🧬 \uD83D\uDD0D","operations":[{"type":"note"}]}"#
        var stream = PaperChatActionOutput.StructuredStream()
        var visible = ""
        for character in output { visible += stream.append(String(character)) }
        #expect(visible == "研究发现\n\"蓝色\" 🧬 🔍")
    }

    @Test func contextualCommentsKeepLiteralTextAndSeparatePaperNoteIntent() {
        let request = "刚才说的那句底下划一下，留个提醒：复核图三。"
        let answer = "好。\n" + PaperChatActionOutput.marker + " "
        let comment = #"{"request":"刚才说的那句底下划一下，留个提醒：复核图三。","operations":[{"type":"highlight","target":"citation","mark":"underline","comment":"复核图三。"}]}"#
        let misplaced = #"{"request":"刚才说的那句底下划一下，留个提醒：复核图三。","operations":[{"type":"note","text":"复核图三。"}]}"#
        #expect(PaperChatActionOutput.separate(answer + comment, question: request).body == comment)
        #expect(PaperChatActionOutput.separate(answer + misplaced, question: request).body == nil)
        #expect(PaperChatActionOutput.separate(answer + comment.replacingOccurrences(of: #""comment":"复核图三。""#,
            with: #""comment":"模型捏造的内容""#), question: request).body == nil)
        let explicit = #"{"request":"给这篇论文单独写个子笔记：复核图三。","operations":[{"type":"note","text":"复核图三。"}]}"#
        #expect(PaperChatActionOutput.separate(answer + explicit, question: "给这篇论文单独写个子笔记：复核图三。").body == explicit)
    }

    @Test func paperDockAcceptsLocalActionResolutionOnlyAsAnExplicitSendBoolean() throws {
        let client = UUID()
        let request = PaperChatDockRequest(action: .send, clientID: client, question: "Save this answer",
                                           resolveActions: true)
        #expect(try PaperChatDockRequest.decodeRequest(JSONEncoder().encode(request)) == request)
        for value in ["1", "false", "null", #""true""#] {
            let invalid = #"{"action":"send","clientID":"\#(client)","question":"Save","resolveActions":\#(value)}"#
            #expect(throws: InlineBridgeFailure.self) {
                try PaperChatDockRequest.decodeRequest(Data(invalid.utf8))
            }
        }
        let invalid = #"{"action":"state","clientID":"\#(client)","resolveActions":true}"#
        #expect(throws: InlineBridgeFailure.self) {
            try PaperChatDockRequest.decodeRequest(Data(invalid.utf8))
        }
    }

    @Test func paperDockMessageKeepsOptionalPointMetadata() throws {
        let message = PaperChatDockState.Message(id: UUID(), role: .assistant, text: "1. Summary", completed: true,
            evidencePoints: [.init(number: 1, markers: ["p2.1"])])
        let encoded = try JSONEncoder().encode(message)
        #expect(try JSONDecoder().decode(PaperChatDockState.Message.self, from: encoded) == message)
        let legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            .filter { $0.key != "evidencePoints" }
        let restored = try JSONDecoder().decode(PaperChatDockState.Message.self,
            from: JSONSerialization.data(withJSONObject: legacy))
        #expect(restored.evidencePoints == nil)
    }

    @Test func readingCardAcceptsOnlyEditableSectionsAndLocalSources() throws {
        let result = try PaperReadingCard.decodeDraft(
            """
            ```json
            {"findings":"Found an association","design":"24 samples","limitations":"Observational data"}
            ```
            """, sources: [.init(marker: "p4.1", page: 4, quote: "24 samples were included.")])
        #expect(result.design == "24 samples")
        #expect(result.sources == "PDF p. 4 — 24 samples were included.")
        #expect(throws: PaperReadingFailure.self) {
            try PaperReadingCard.decodeDraft("{\"findings\":\"Unverified\"}", sources: [])
        }
    }

    @Test func localReadingRequestAuthenticatesTheExactBodyAndNeverSendsTheSecret() throws {
        let token = String(repeating: "x", count: 64)
        let configuration = try InlineConnectionConfiguration(token: token, extensionID: String(repeating: "a", count: 32))
        let nonce = String(repeating: "1", count: 32)
        let time: Int64 = 1_768_000_000_000
        let reading = ZoteroReadingAction.jump(attachmentID: "1:ABCDEFGH", page: 4, quote: "原文\nOnly 24.")
        let request = try ZoteroReadingClient.makeRequest(configuration: configuration, action: reading, nonce: nonce, timestamp: time)
        let body = try #require(request.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(json.keys) == ["action", "attachmentID", "page", "quote"])
        #expect(json["quote"] as? String == "原文\nOnly 24.")
        #expect(request.url?.absoluteString == "http://127.0.0.1:23119/askgpt/reading-action")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "text/plain; charset=utf-8")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let changed = try ZoteroReadingClient.makeRequest(configuration: configuration,
            action: .jump(attachmentID: "1:ABCDEFGH", page: 5, quote: "原文\nOnly 24."), nonce: nonce, timestamp: time)
        #expect(request.value(forHTTPHeaderField: "X-AskGPT-Proof") != changed.value(forHTTPHeaderField: "X-AskGPT-Proof"))
        #expect(!String(decoding: body, as: UTF8.self).contains(token))
    }
}
