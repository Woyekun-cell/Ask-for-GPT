import Foundation

/// Explicit, local actions from the Zotero reader's Ask GPT dock.
public struct PaperChatDockRequest: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case open, send, summarize, state, stop, scope, jump, update }
    public enum Scope: String, Codable, Sendable { case nearby, whole }
    public static let route = "/v1/inline/paper-chat"
    private static let questionBytes = 12_000
    // Leave room for the dock envelope and JSON escapes without shrinking the old paper snapshot.
    public static let maximumBodyBytes = PaperContext.maximumBodyBytes + questionBytes * 6 + 512

    public let action: Action
    public let clientID: UUID
    public let context: PaperContext?
    public let question: String?
    public let scope: Scope?
    public let messageID: UUID?
    public let marker: String?
    public let resolveActions: Bool?

    public init(action: Action, clientID: UUID, context: PaperContext? = nil, question: String? = nil,
                scope: Scope? = nil, messageID: UUID? = nil, marker: String? = nil, resolveActions: Bool? = nil) {
        self.action = action
        self.clientID = clientID
        self.context = context
        self.question = question
        self.scope = scope
        self.messageID = messageID
        self.marker = marker
        self.resolveActions = resolveActions
    }

    public static func decodeRequest(_ data: Data) throws -> Self {
        guard data.count <= maximumBodyBytes else { throw InlineBridgeFailure.tooLarge }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let action = (object["action"] as? String).flatMap(Action.init(rawValue:)),
              let clientID = uuid(object["clientID"]) else { throw invalid }
        let keys = Set(object.keys)
        let base: Set<String> = ["action", "clientID"]
        switch action {
        case .open:
            guard keys == base.union(["context"]) else { throw invalid }
            return try Self(action: action, clientID: clientID, context: decodeContext(object["context"]))
        case .send:
            let required = base.union(["question"])
            guard required.isSubset(of: keys), keys.isSubset(of: required.union(["context", "resolveActions"])),
                  !keys.contains("resolveActions") || PaperChatActionOutput.isTrueBoolean(object["resolveActions"]),
                  let question = object["question"] as? String,
                  !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  question.utf8.count <= questionBytes, !question.utf8.contains(0) else { throw invalid }
            return try Self(action: action, clientID: clientID, context: object["context"].map(decodeContext),
                question: question, resolveActions: keys.contains("resolveActions") ? true : nil)
        case .summarize:
            guard keys.isSubset(of: base.union(["context"])) else { throw invalid }
            return try Self(action: action, clientID: clientID, context: object["context"].map(decodeContext))
        case .state, .stop, .update:
            guard keys == base else { throw invalid }
            return Self(action: action, clientID: clientID)
        case .scope:
            guard keys == base.union(["scope"]),
                  let scope = (object["scope"] as? String).flatMap(Scope.init(rawValue:)) else { throw invalid }
            return Self(action: action, clientID: clientID, scope: scope)
        case .jump:
            guard keys == base.union(["messageID", "marker"]), let messageID = uuid(object["messageID"]),
                  let marker = object["marker"] as? String, marker.utf8.count <= 10,
                  let citation = marker.wholeMatch(of: #/p([1-9][0-9]{0,3})\.[1-9][0-9]{0,3}/#),
                  let page = Int(citation.1), page <= 2_000 else { throw invalid }
            return Self(action: action, clientID: clientID, messageID: messageID, marker: marker)
        }
    }

    private static let invalid = InlineBridgeFailure(status: 400, code: "invalid_paper_chat",
        message: "The paper chat request is invalid.")

    private static func uuid(_ value: Any?) -> UUID? {
        guard let value = value as? String, value.utf8.count == 36 else { return nil }
        return UUID(uuidString: value)
    }

    private static func decodeContext(_ value: Any?) throws -> PaperContext {
        guard let value = value as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: value, options: .withoutEscapingSlashes) else { throw invalid }
        return try PaperContext.decodeRequest(data)
    }
}

public struct PaperChatDockState: Codable, Equatable, Sendable {
    public enum Precision: String, Codable, Sendable { case quote, page }

    public struct Source: Codable, Equatable, Sendable {
        public let page: Int
        public let marker: String
        public let label: String
        public let quote: String

        public init(page: Int, marker: String, label: String, quote: String) {
            self.page = page
            self.marker = marker
            self.label = label
            self.quote = quote
        }
    }

    public struct EvidencePoint: Codable, Equatable, Sendable {
        public let number: Int
        public let markers: [String]

        public init(number: Int, markers: [String]) {
            self.number = number
            self.markers = markers
        }
    }

    public struct Message: Codable, Equatable, Sendable {
        public enum Role: String, Codable, Sendable { case user, assistant }
        public let id: UUID
        public let role: Role
        public let text: String
        public let markedText: String?
        public let completed: Bool
        public let sources: [Source]?
        public let evidencePoints: [EvidencePoint]?

        public init(id: UUID, role: Role, text: String, completed: Bool, sources: [Source]? = nil,
                    evidencePoints: [EvidencePoint]? = nil, markedText: String? = nil) {
            self.id = id
            self.role = role
            self.text = text
            self.markedText = markedText
            self.completed = completed
            self.sources = sources
            self.evidencePoints = evidencePoints
        }
    }

    public struct ActionPlan: Codable, Equatable, Sendable {
        public let questionID: UUID
        public let answerID: UUID
        public let body: String

        public init(questionID: UUID, answerID: UUID, body: String) {
            self.questionID = questionID
            self.answerID = answerID
            self.body = body
        }
    }

    public let title: String
    public let attachmentID: String
    public let scope: PaperChatDockRequest.Scope
    public let model: String
    public let messages: [Message]
    public let isSending: Bool
    public let error: String?
    public let precision: Precision?
    public let updateVersion: String?
    public let updating: Bool?
    public let localActions: Bool?
    public let actionPlan: ActionPlan?

    public init(title: String, attachmentID: String, scope: PaperChatDockRequest.Scope, model: String,
                messages: [Message], isSending: Bool, error: String? = nil, precision: Precision? = nil,
                updateVersion: String? = nil, updating: Bool? = nil,
                localActions: Bool? = nil, actionPlan: ActionPlan? = nil) {
        self.title = title
        self.attachmentID = attachmentID
        self.scope = scope
        self.model = model
        self.messages = messages
        self.isSending = isSending
        self.error = error
        self.precision = precision
        self.updateVersion = updateVersion
        self.updating = updating
        self.localActions = localActions
        self.actionPlan = actionPlan
    }
}
