import AppKit
import AskGPTCore
import Combine

@MainActor final class AppUpdateController: ObservableObject {
    @Published private(set) var offer: AppUpdate?
    @Published private(set) var busy = false
    private var checking = false
    private var nextCheck = Date.distantPast
    private var prepared: URL?
    private var installation: Task<Void, Never>?
    private var stopping = false
    private let installedVersion: String
    private let findUpdate: (String) async throws -> AppUpdate?

    init(installedVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
         findUpdate: @escaping (String) async throws -> AppUpdate? = { try await AppUpdate.latest(installedVersion: $0) }) {
        self.installedVersion = installedVersion
        self.findUpdate = findUpdate
    }

    func check() {
        guard !stopping, !installedVersion.isEmpty, !checking, !busy, prepared == nil, Date() >= nextCheck else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                offer = try await findUpdate(installedVersion)
                nextCheck = Date().addingTimeInterval(30 * 60)
            } catch {
                nextCheck = Date().addingTimeInterval(5 * 60)
            }
        }
    }

    func start(from window: NSWindow?) {
        guard let offer, !stopping, !busy else { return }
        busy = true
        installation = Task {
            defer {
                busy = false
                installation = nil
            }
            do {
                if prepared == nil {
                    let stage = try await Self.downloadAndPrepare(offer)
                    if Task.isCancelled {
                        PinnedAppUpdateInstaller.discard(stage: stage)
                        return
                    }
                    prepared = stage
                }
                guard let prepared, await confirmRestart(version: offer.version, window: window),
                      !Task.isCancelled else { return }
                do {
                    try PinnedAppUpdateInstaller.handOff(stage: prepared, version: offer.version)
                } catch {
                    self.prepared = nil
                    throw error
                }
                self.prepared = nil
                NSApp.terminate(nil)
            } catch {
                guard !Task.isCancelled else { return }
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

    nonisolated private static func downloadAndPrepare(_ update: AppUpdate) async throws -> URL {
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.urlCredentialStorage = nil
        options.timeoutIntervalForRequest = 30
        options.timeoutIntervalForResource = 20 * 60
        let delegate = DownloadDelegate()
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
        return try PinnedAppUpdateInstaller.prepare(diskImage: diskImage, version: update.version)
    }
}

private final class DownloadDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    static let maximumBytes = 512 * 1_024 * 1_024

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
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
