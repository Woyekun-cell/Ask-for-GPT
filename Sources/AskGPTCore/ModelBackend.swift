import Foundation

public protocol ModelBackend: PassageRefinementBackend {
    func validateConnection() async throws -> BackendConnectionInfo
    func send(threadID: String, text: String, onActivity: (@Sendable (CodexActivity) -> Void)?,
              onDelta: @escaping @Sendable (String) -> Void) async throws -> BackendTurnResult
    func interrupt(threadID: String) async
    func diagnostics() async -> [String: Int]
}

public extension ModelBackend {
    func diagnostics() async -> [String: Int] { [:] }
}

public enum ModelBackendFactory {
    public static func make(settings: CodexSettings, capabilities: CodexCapabilities = .textOnly,
                            turnTimeout: TimeInterval? = nil, enforceTurnTimeout: Bool = true) -> any ModelBackend {
        if let profile = settings.apiProfile {
            return APIModelBackend(profile: profile, turnTimeout: enforceTurnTimeout ? turnTimeout ?? 120 : nil)
        }
        return CodexBackend(settings: settings, capabilities: capabilities, turnTimeout: turnTimeout,
                            enforceTurnTimeout: enforceTurnTimeout)
    }
}
