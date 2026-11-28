import AskGPTCore
import Foundation

/// Keeps paper chat independent of the floating Ask GPT window and other tabs.
@MainActor final class PaperChatDockController {
    private struct Conversation {
        let store: ReaderStore
        var accessed: Date
        var actionClient: UUID?
    }

    private let makeStore: () -> ReaderStore
    private let settings: () -> CodexSettings
    private let jump: (ZoteroReadingAction) async throws -> String?
    private weak var updater: AppUpdateController?
    private var conversations: [String: Conversation] = [:]
    private var clients: [UUID: String] = [:]
    private var stopping = false

    init(makeStore: @escaping () -> ReaderStore, settings: @escaping () -> CodexSettings,
         jump: @escaping (ZoteroReadingAction) async throws -> String?, updater: AppUpdateController? = nil) {
        self.makeStore = makeStore
        self.settings = settings
        self.jump = jump
        self.updater = updater
    }

    func handle(_ request: PaperChatDockRequest) async throws -> PaperChatDockState {
        guard !stopping else { throw PaperReadingFailure.connection }
        let attachmentID: String
        if request.action == .open, let context = request.context {
            attachmentID = context.attachmentID
            if let established = clients[request.clientID], established != attachmentID {
                throw PaperReadingFailure.refused
            }
        } else if let established = clients[request.clientID] {
            attachmentID = established
        } else { throw PaperReadingFailure.connection }
        guard request.context.map({ $0.attachmentID == attachmentID }) != false else {
            throw PaperReadingFailure.refused
        }

        var store = conversations[attachmentID]?.store
        let canChangeRoute = request.action == .open || request.action == .send || request.action == .summarize
        if let existing = store, canChangeRoute, !existing.isSending,
           existing.appliedSettings != settings(), let context = request.context ?? existing.paperContext {
            let replacement = makeStore()
            replacement.attachPaper(context)
            store = replacement
            Task { await existing.shutdown() }
        }
        if store == nil {
            guard request.action == .open, let context = request.context else { throw PaperReadingFailure.connection }
            if conversations.count >= 24 {
                guard let idle = conversations.filter({ !$0.value.store.isSending })
                    .min(by: { $0.value.accessed < $1.value.accessed }) else { throw PaperReadingFailure.connection }
                conversations.removeValue(forKey: idle.key)
                clients = clients.filter { $0.value != idle.key }
                Task { await idle.value.store.shutdown() }
            }
            let created = makeStore()
            created.attachPaper(context)
            store = created
        }
        guard let store else { throw PaperReadingFailure.connection }
        if request.action == .open {
            guard clients[request.clientID] != nil || clients.count < 96 else { throw PaperReadingFailure.connection }
            clients[request.clientID] = attachmentID
        }
        let prior = conversations[attachmentID]
        conversations[attachmentID] = Conversation(store: store, accessed: Date(),
            actionClient: prior?.store === store ? prior?.actionClient : nil)
        if let context = request.context { store.refreshPaperContext(context) }
        updater?.check()

        var precision: PaperChatDockState.Precision?
        switch request.action {
        case .open, .state:
            break
        case .send:
            guard !store.isSending, let question = request.question else { throw PaperReadingFailure.refused }
            let resolvesActions = request.resolveActions == true
            conversations[attachmentID]?.actionClient = resolvesActions ? request.clientID : nil
            store.send(question, resolveActions: resolvesActions)
        case .summarize:
            guard store.canSummarizePaper else { throw PaperReadingFailure.refused }
            conversations[attachmentID]?.actionClient = nil
            store.summarizePaper()
        case .stop:
            conversations[attachmentID]?.actionClient = nil
            store.stop()
        case .update:
            updater?.start(from: nil)
        case .scope:
            guard !store.isSending, let scope = request.scope, let paperScope = PaperScope(rawValue: scope.rawValue) else {
                throw PaperReadingFailure.refused
            }
            conversations[attachmentID]?.actionClient = nil
            store.setPaperScope(paperScope)
        case .jump:
            guard let message = store.ledger.messages.first(where: { $0.id == request.messageID && $0.role == .assistant }),
                  let source = store.answerEvidence(message).first(where: { $0.marker == request.marker }),
                  let value = try await jump(.jump(attachmentID: attachmentID, page: source.page, quote: source.quote)),
                  let match = PaperChatDockState.Precision(rawValue: value) else { throw PaperReadingFailure.refused }
            precision = match
        }
        let actionPlan = request.action == .state && conversations[attachmentID]?.actionClient == request.clientID
            ? store.completedPaperActionPlan : nil
        return try state(store, precision: precision, actionPlan: actionPlan)
    }

    private func state(_ store: ReaderStore, precision: PaperChatDockState.Precision?,
                       actionPlan: PaperChatDockState.ActionPlan?) throws -> PaperChatDockState {
        guard let paper = store.paperContext,
              let scope = PaperChatDockRequest.Scope(rawValue: store.paperScope.rawValue) else {
            throw PaperReadingFailure.connection
        }
        let messages = store.ledger.messages.suffix(60).map { message in
            let assistant = message.role == .assistant
            let sources = assistant ? store.answerEvidence(message).prefix(30).map {
                PaperChatDockState.Source(page: $0.page, marker: $0.marker, label: $0.label,
                    quote: String($0.quote.prefix(260)))
            } : []
            let points = assistant && message.completed
                ? PaperEvidenceCatalog.numberedPointMarkers(in: message.text, verified: Set(sources.map(\.marker))).map {
                    PaperChatDockState.EvidencePoint(number: $0.number, markers: $0.markers)
                } : []
            return PaperChatDockState.Message(id: message.id, role: assistant ? .assistant : .user,
                text: assistant ? PaperEvidenceCatalog.withoutMarkers(message.text) : message.text,
                completed: message.completed, sources: sources.isEmpty ? nil : sources,
                evidencePoints: points.isEmpty ? nil : points,
                markedText: assistant && message.completed && !sources.isEmpty && message.text.contains("[[p")
                    ? message.text : nil)
        }
        return PaperChatDockState(title: paper.title, attachmentID: paper.attachmentID, scope: scope,
            model: store.activeModelName, messages: messages, isSending: store.isSending,
            error: store.errorMessage, precision: precision,
            updateVersion: updater?.offer?.version, updating: updater?.busy,
            localActions: true, actionPlan: actionPlan)
    }

    func shutdown() async {
        stopping = true
        for conversation in conversations.values { conversation.store.stop() }
        for conversation in conversations.values { await conversation.store.shutdown() }
        conversations.removeAll()
        clients.removeAll()
    }
}
