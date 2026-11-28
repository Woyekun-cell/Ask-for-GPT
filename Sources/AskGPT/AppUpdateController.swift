import AppKit
import AskGPTCore
import Combine

@MainActor final class AppUpdateController: ObservableObject {
    @Published private(set) var offer: AppUpdate?
    @Published private(set) var busy = false
    private var checking = false
    private var nextCheck = Date.distantPast
    private var timer: Timer?
    private var prompt: AppUpdatePanel?
    private var offeredVersion: String?
    private var progressSession: UUID?
    private let preferences: UserDefaults
    private static let deferredVersionKey = "appUpdateDeferredVersion"

    private var prepared: URL?
    private var installation: Task<Void, Never>?
    private var stopping = false
    private let installedVersion: String
    private let findUpdate: (String) async throws -> AppUpdate?

    init(installedVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
         preferences: UserDefaults = .standard,
         findUpdate: @escaping (String) async throws -> AppUpdate? = { try await AppUpdate.latest(installedVersion: $0) }) {
        self.installedVersion = installedVersion
        self.preferences = preferences
        self.findUpdate = findUpdate
    }

    func startMonitoring() {
        guard !stopping, timer == nil else { return }
        check()
        let timer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func check() {
        guard !stopping, !installedVersion.isEmpty, !checking, !busy, prepared == nil, Date() >= nextCheck else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                let available = try await findUpdate(installedVersion)
                guard !stopping, !busy, prepared == nil else { return }
                offer = available
                nextCheck = Date().addingTimeInterval(30 * 60)
                if let available {
                    presentIfNeeded(available)
                } else {
                    prompt?.close()
                    prompt = nil
                }
            } catch {
                nextCheck = Date().addingTimeInterval(5 * 60)
            }
        }
    }

    private func presentIfNeeded(_ update: AppUpdate) {
        guard update.version != offeredVersion,
              update.version != preferences.string(forKey: Self.deferredVersionKey) else { return }
        offeredVersion = update.version
        prompt?.close()
        let panel = AppUpdatePanel(installedVersion: installedVersion, update: update,
            install: { [weak self] in self?.start(from: nil, restartWhenReady: true) },
            postpone: { [weak self] in
                self?.preferences.set(update.version, forKey: Self.deferredVersionKey)
                self?.prompt?.close()
                self?.prompt = nil
            },
            cancelDownload: { [weak self] in self?.installation?.cancel() })
        prompt = panel
        panel.present()
    }

    func start(from window: NSWindow?, restartWhenReady: Bool = false) {
        guard let offer, !stopping, !busy else { return }
        busy = true
        let panel = restartWhenReady ? prompt : nil
        if !restartWhenReady { prompt?.close() }
        let session = UUID()
        progressSession = session
        panel?.show(prepared == nil ? .downloading(nil) : .verifying)
        installation = Task { [self] in
            defer {
                if Task.isCancelled, !stopping { panel?.show(.available) }
                progressSession = nil
                busy = false
                installation = nil
            }
            do {
                if prepared == nil {
                    let stage = try await Self.downloadAndPrepare(offer) { [weak self] phase in
                        Task { @MainActor in
                            guard self?.progressSession == session, let panel else { return }
                            panel.reportDownload(phase)
                        }
                    }
                    if Task.isCancelled {
                        PinnedAppUpdateInstaller.discard(stage: stage)
                        return
                    }
                    prepared = stage
                }
                guard let prepared else { return }
                if !restartWhenReady, !(await confirmRestart(version: offer.version, window: window)) { return }
                guard !Task.isCancelled else { return }
                do {
                    try PinnedAppUpdateInstaller.handOff(stage: prepared, version: offer.version)
                } catch {
                    self.prepared = nil
                    throw error
                }
                self.prepared = nil
                panel?.close()
                NSApp.terminate(nil)
            } catch {
                guard !Task.isCancelled else { return }
                if let panel {
                    panel.show(.failed)
                    return
                }
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Update couldn't be installed"
                alert.informativeText = "Ask for GPT is still running. Try again, or download the installer from GitHub."
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: "View Releases")
                if await show(alert, from: window) == .alertSecondButtonReturn,
                   let url = URL(string: "https://github.com/Woyekun-cell/Ask-for-GPT/releases/latest") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    func stop() {
        stopping = true
        timer?.invalidate()
        timer = nil
        prompt?.close()
        prompt = nil
        installation?.cancel()
        if let prepared { PinnedAppUpdateInstaller.discard(stage: prepared) }
        prepared = nil
    }

    private func confirmRestart(version: String, window: NSWindow?) async -> Bool {
        let alert = NSAlert()
        alert.messageText = "Ask for GPT \(version) is ready"
        alert.informativeText = "Ask for GPT will reopen to finish updating. Finish any active translations or questions first."
        alert.addButton(withTitle: "Restart & Update")
        alert.addButton(withTitle: "Later")
        return await show(alert, from: window) == .alertFirstButtonReturn
    }

    private func show(_ alert: NSAlert, from window: NSWindow?) async -> NSApplication.ModalResponse {
        if let window, window.isVisible, window.attachedSheet == nil {
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    nonisolated private static func downloadAndPrepare(_ update: AppUpdate,
        report: @escaping @Sendable (AppUpdatePanel.State) -> Void) async throws -> URL {
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.urlCredentialStorage = nil
        options.timeoutIntervalForRequest = 30
        options.timeoutIntervalForResource = 20 * 60
        let delegate = DownloadDelegate { report(.downloading($0)) }
        let session = URLSession(configuration: options, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (diskImage, response) = try await session.download(from: update.downloadURL)
        defer { try? FileManager.default.removeItem(at: diskImage) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url.map(DownloadDelegate.allowed) == true,
              let fileSize = try diskImage.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              fileSize > 0, fileSize <= DownloadDelegate.maximumBytes else {
            throw URLError(.cannotDecodeContentData)
        }
        try Task.checkCancellation()
        report(.verifying)
        return try PinnedAppUpdateInstaller.prepare(diskImage: diskImage.resolvingSymlinksInPath(), version: update.version)
    }
}

private final class DownloadDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    static let maximumBytes = 512 * 1_024 * 1_024
    private let progress: @Sendable (Int) -> Void
    private var lastPercent: Int?

    init(progress: @escaping @Sendable (Int) -> Void) {
        self.progress = progress
    }

    static func allowed(_ url: URL) -> Bool {
        url.scheme == "https" && url.port == nil && url.user == nil && url.password == nil
            && ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(Self.allowed) == true ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > Self.maximumBytes || totalBytesExpectedToWrite > Self.maximumBytes {
            downloadTask.cancel()
            return
        }
        guard totalBytesExpectedToWrite > 0 else { return }
        let percent = Int(min(100, max(0, totalBytesWritten * 100 / totalBytesExpectedToWrite)))
        guard percent != lastPercent else { return }
        lastPercent = percent
        progress(percent)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
