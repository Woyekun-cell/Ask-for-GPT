import AppKit

@main struct AskGPTApplication {
    @MainActor static func main() {
        if PinnedAppUpdateInstaller.applyIfRequested() { return }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
