import AppKit
import SwiftUI
import AskGPTCore
import Combine
import os

final class ReaderPanel: NSPanel {
    var onClose: (() -> Void)?
    private let windowLog = Logger(subsystem: "local.askgpt.reader", category: "window")
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { !styleMask.contains(.nonactivatingPanel) }
    override func cancelOperation(_ sender: Any?) { close() }
    override func close() {
        onClose?()
        orderOut(nil)
        windowLog.info("Window hidden; visible=\(self.isVisible, privacy: .public)")
    }
}

@MainActor final class PanelController: NSObject, NSToolbarDelegate, NSWindowDelegate {
    var onOpenDocument: (() -> Void)?
    var onOpenQuickStart: (() -> Void)?
    var onOpenPageSetup: (() -> Void)?
    var onZoteroPaperShortcut: ((String) async -> Bool)?
    private let store: ReaderStore
    private let capture: SelectionCapture
    private let updates: AppUpdateController
    private var updateObservation: AnyCancellable?
    private static let updateAccessory = NSUserInterfaceItemIdentifier("AskGPTReader.update")
    private var reader: ReaderPanel!
    private var settings: NSWindow?
    private var translation: ReaderPanel?
    private var translationLocalClickMonitor: Any?
    private var translationGlobalClickMonitor: Any?
    private var translationMonitorGeneration = UUID()
    private var translationTrackingMenus = Set<ObjectIdentifier>()
    private var shortcutCaptureTask: Task<Void, Never>?
    private var shortcutCaptureGeneration = UUID()
    private var paperShortcutGate = ZoteroPaperShortcutGate()
    private let windowLog = Logger(subsystem: "local.askgpt.reader", category: "window")

    init(store: ReaderStore, capture: SelectionCapture, updates: AppUpdateController? = nil) {
        self.store = store; self.capture = capture
        self.updates = updates ?? AppUpdateController()
        super.init()
        reader = ReaderPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 490),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        reader.title = "Ask GPT"
        reader.isReleasedWhenClosed = false
        reader.delegate = self
        reader.onClose = { [weak self] in self?.cancelPendingShortcutCapture() }
        reader.level = .floating
        reader.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let toolbar = NSToolbar(identifier: "AskGPTReader.toolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        reader.toolbarStyle = .unifiedCompact
        reader.toolbar = toolbar
        let readerContent = NSHostingView(rootView: ReaderView(store: store, openSettings: { [weak self] in self?.showSettings() }))
        readerContent.sizingOptions = [.minSize]
        reader.contentView = readerContent
        reader.contentMinSize = NSSize(width: 380, height: 400)
        applyGlass(to: reader)
        reader.setContentSize(NSSize(width: 400, height: 490))
        updateObservation = self.updates.$offer.combineLatest(self.updates.$busy).sink { [weak self] offer, busy in
            guard let self else { return }
            showUpdate(offer, busy: busy, in: reader)
            if let translation { showUpdate(offer, busy: busy, in: translation) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(translationMenuDidBeginTracking(_:)),
            name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(translationMenuDidEndTracking(_:)),
            name: NSMenu.didEndTrackingNotification, object: nil)
    }

    func showQuestion(with explicit: CapturedSelection? = nil) {
        cancelPendingShortcutCapture()
        let selection = explicit ?? capture.capture() ?? recentQuestionSelection
        presentQuestion(selection)
    }

    func showPracticeQuestion(_ selection: CapturedSelection) {
        // Leave a live conversation or unsent draft in place when replaying the guide.
        let isPractice = store.ledger.excerpt?.sourceBundleID == selection.excerpt.sourceBundleID
        if store.paperContext != nil || !store.ledger.messages.isEmpty || !store.question.isEmpty ||
            (!isPractice && (store.ledger.excerpt != nil || !store.pastedExcerpt.isEmpty)) {
            dismissTranslation()
            revealQuestion()
        } else {
            showQuestion(with: selection)
        }
    }

    func showPaperQuestion(_ context: PaperContext, shortcutNonce: String?) -> Bool {
        if let shortcutNonce {
            guard consumePaperShortcut(shortcutNonce) else { return false }
            // Let the outbound request receive its acknowledgement. Dismissal
            // invalidates the generation so it cannot also present an AX draft.
            shortcutCaptureTask = nil
        }
        dismissTranslation()
        store.attachPaper(context)
        revealQuestion()
        return true
    }

    func showShortcutQuestion() { beginShortcutCapture(question: true) }
    func showShortcutTranslation() { beginShortcutCapture(question: false) }

    private func beginShortcutCapture(question: Bool) {
        cancelPendingShortcutCapture()
        let source = question ? NSWorkspace.shared.frontmostApplication : nil
        let sourcePID = source?.processIdentifier
        // A repeated press after the paper composer takes focus keeps its draft.
        if sourcePID == ProcessInfo.processInfo.processIdentifier, store.paperContext != nil {
            if !reader.isKeyWindow { revealQuestion() }
            return
        }
        let requestPaper = onZoteroPaperShortcut
        let nonce = requestPaper == nil ? nil : paperShortcutGate.begin(bundleID: source?.bundleIdentifier, processID: sourcePID)
        let generation = shortcutCaptureGeneration
        shortcutCaptureTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if generation == shortcutCaptureGeneration {
                    shortcutCaptureTask = nil
                    paperShortcutGate.cancel()
                }
            }
            if let nonce, let requestPaper {
                let handled = await requestPaper(nonce)
                guard !Task.isCancelled, generation == shortcutCaptureGeneration,
                      consumePaperShortcut(nonce), !handled else { return }
            }
            let selected = await capture.captureForShortcut()
            guard !Task.isCancelled, generation == shortcutCaptureGeneration,
                  nonce == nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == sourcePID else { return }
            // Presentation dismisses the old translation panel. Clear the task
            // first so that dismissal cannot cancel this successful capture.
            shortcutCaptureTask = nil
            if question {
                presentQuestion(selected ?? recentQuestionSelection)
            } else { presentManualTranslation(selected) }
        }
    }

    private func consumePaperShortcut(_ nonce: String) -> Bool {
        let active = NSWorkspace.shared.frontmostApplication
        return paperShortcutGate.consume(nonce, bundleID: active?.bundleIdentifier, processID: active?.processIdentifier)
    }

    private func cancelPendingShortcutCapture() {
        shortcutCaptureGeneration = UUID()
        paperShortcutGate.cancel()
        shortcutCaptureTask?.cancel()
        shortcutCaptureTask = nil
    }

    private var recentQuestionSelection: CapturedSelection? {
        guard store.paperContext == nil else { return nil }
        return store.automaticExcerpt.map { CapturedSelection(excerpt: $0) }
    }

    private func presentQuestion(_ selection: CapturedSelection?) {
        dismissTranslation()
        if let selection { store.adopt(selection.excerpt) }
        else { store.detachPaperContext() }
        revealQuestion(anchor: selection?.anchor)
    }

    private func revealQuestion(anchor: CGRect? = nil) {
        if reader.isMiniaturized { reader.deminiaturize(nil) }
        place(reader, anchor: anchor)
        NSApp.activate(ignoringOtherApps: true)
        reader.makeKeyAndOrderFront(nil)
        store.refreshPermission()
        updates.check()
    }

    func showSettings(isPreview: Bool = false) {
        cancelPendingShortcutCapture()
        if settings == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 544, height: 452), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = isPreview ? "Ask for GPT · Settings Preview" : "Ask for GPT · Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(store: store,
                openQuickStart: onOpenQuickStart, openPageSetup: onOpenPageSetup, isPreview: isPreview))
            applyGlass(to: window)
            window.center(); settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        if settings?.isMiniaturized == true { settings?.deminiaturize(nil) }
        settings?.level = reader.isVisible ? reader.level : .normal
        settings?.makeKeyAndOrderFront(nil)
    }

    func showAutomatic(_ selection: CapturedSelection) {
        guard store.automaticEnabled else { return }
        store.translateAutomatic(selection.excerpt)
        presentTranslation(anchor: selection.anchor)
    }

    func showTranslation(with explicit: CapturedSelection? = nil) {
        cancelPendingShortcutCapture()
        let selection = explicit ?? capture.capture()
        presentManualTranslation(selection)
    }

    private func presentManualTranslation(_ selection: CapturedSelection?) {
        if let selection { store.translateSelection(selection.excerpt) }
        else { store.prepareManualTranslationInput() }
        presentTranslation(anchor: selection?.anchor)
        if selection == nil {
            NSApp.activate(ignoringOtherApps: true)
            translation?.makeKeyAndOrderFront(nil)
        }
    }

    private func presentTranslation(anchor: CGRect?) {
        if translation == nil {
            let panel = ReaderPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 250), styleMask: [.nonactivatingPanel, .titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            panel.title = "Quick Translate"
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isReleasedWhenClosed = false
            panel.delegate = self
            panel.onClose = { [weak self] in self?.dismissTranslation() }
            let translationContent = NSHostingView(rootView: AutomaticTranslationView(store: store,
                ask: { [weak self] in self?.askAboutTranslation() },
                openDocument: { [weak self] in self?.onOpenDocument?() }))
            translationContent.sizingOptions = [.minSize]
            panel.contentView = translationContent
            panel.contentMinSize = NSSize(width: 320, height: 200)
            applyGlass(to: panel)
            panel.setContentSize(NSSize(width: 360, height: 250))
            translation = panel
            showUpdate(updates.offer, busy: updates.busy, in: panel)
        }
        if translation?.isMiniaturized == true { translation?.deminiaturize(nil) }
        place(translation!, anchor: anchor)
        translation?.orderFrontRegardless()
        startTranslationClickMonitors()
        updates.check()
    }

    private func showUpdate(_ offer: AppUpdate?, busy: Bool, in panel: NSWindow) {
        let existing = panel.titlebarAccessoryViewControllers.firstIndex { $0.identifier == Self.updateAccessory }
        guard let offer else {
            if let existing { panel.removeTitlebarAccessoryViewController(at: existing) }
            return
        }
        let controller: NSTitlebarAccessoryViewController
        if let existing {
            controller = panel.titlebarAccessoryViewControllers[existing]
        } else {
            controller = NSTitlebarAccessoryViewController()
            controller.identifier = Self.updateAccessory
            controller.layoutAttribute = .left
            controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 24))
        }

        let accessory = controller.view
        accessory.subviews.forEach { $0.removeFromSuperview() }
        if busy {
            let progress = NSProgressIndicator(frame: NSRect(x: 7, y: 4, width: 16, height: 16))
            progress.style = .spinning
            progress.controlSize = .small
            progress.setAccessibilityLabel("Preparing Ask for GPT \(offer.version)")
            accessory.addSubview(progress)
            progress.startAnimation(nil)
        } else if let image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil) {
            let label = "Update Ask for GPT to \(offer.version)"
            let button = NSButton(image: image, target: self, action: #selector(installAppUpdate(_:)))
            button.frame = NSRect(x: 1, y: 0, width: 28, height: 24)
            button.isBordered = false
            button.contentTintColor = .controlAccentColor
            button.toolTip = label
            button.setAccessibilityLabel(label)
            accessory.addSubview(button)
        }
        if existing == nil { panel.addTitlebarAccessoryViewController(controller) }
    }

    @objc private func installAppUpdate(_ sender: NSButton) { updates.start(from: sender.window) }

    func stopUpdates() { updates.stop() }

    func askAboutTranslation() {
        guard let excerpt = store.automaticExcerpt else { return }
        showQuestion(with: CapturedSelection(excerpt: excerpt, anchor: nil))
    }

    func hideAutomatic() { dismissTranslation() }

    private func dismissTranslation() {
        cancelPendingShortcutCapture()
        stopTranslationClickMonitors()
        translation?.orderOut(nil)
        store.cancelAutomatic()
    }

    private func startTranslationClickMonitors() {
        stopTranslationClickMonitors()
        guard let translation, translation.isVisible, !translation.isMiniaturized else { return }
        let generation = translationMonitorGeneration
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        translationLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            // AppKit runs both monitors on the main thread. Classify before
            // dispatch can enter a drag/menu loop and move the window.
            MainActor.assumeIsolated {
                self?.handleTranslationMouseDown(event, isGlobal: false, generation: generation)
            }
            // Observe the click while allowing the original target to receive it.
            return event
        }
        translationGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleTranslationMouseDown(event, isGlobal: true, generation: generation)
            }
        }
    }

    static func translationContainsMouseDown(_ event: NSEvent, panel: NSWindow, isGlobal: Bool,
                                             menuIsTracking: Bool = false) -> Bool {
        if event.windowNumber == panel.windowNumber { return true }
        if let target = event.window ?? NSApp.window(withWindowNumber: event.windowNumber) {
            var ancestor: NSWindow? = target
            while let window = ancestor {
                if window === panel { return true }
                ancestor = window.parent ?? window.sheetParent
            }
            if !isGlobal && target.level.rawValue >= NSWindow.Level.mainMenu.rawValue { return true }
            // A known different app window remains outside even if it overlaps.
            return false
        }
        // Native menus may be hosted outside this process and have no NSWindow.
        if menuIsTracking { return true }
        // For a windowless mouse event, locationInWindow is a screen point.
        return panel.frame.contains(event.locationInWindow)
    }

    @objc private func translationMenuDidBeginTracking(_ notification: Notification) {
        guard translation?.isVisible == true, let menu = notification.object as? NSMenu else { return }
        translationTrackingMenus.insert(ObjectIdentifier(menu))
    }

    @objc private func translationMenuDidEndTracking(_ notification: Notification) {
        guard let menu = notification.object as? NSMenu else { return }
        translationTrackingMenus.remove(ObjectIdentifier(menu))
    }

    private func handleTranslationMouseDown(_ event: NSEvent, isGlobal: Bool, generation: UUID) {
        guard generation == translationMonitorGeneration else { return }
        guard let translation, translation.isVisible, !translation.isMiniaturized else {
            stopTranslationClickMonitors()
            return
        }
        if Self.translationContainsMouseDown(event, panel: translation, isGlobal: isGlobal,
                                             menuIsTracking: !translationTrackingMenus.isEmpty) { return }
        dismissTranslation()
    }

    private func stopTranslationClickMonitors() {
        translationMonitorGeneration = UUID()
        translationTrackingMenus.removeAll()
        if let translationLocalClickMonitor { NSEvent.removeMonitor(translationLocalClickMonitor) }
        if let translationGlobalClickMonitor { NSEvent.removeMonitor(translationGlobalClickMonitor) }
        translationLocalClickMonitor = nil
        translationGlobalClickMonitor = nil
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        shortcutCaptureTask?.cancel()
        if let translationLocalClickMonitor { NSEvent.removeMonitor(translationLocalClickMonitor) }
        if let translationGlobalClickMonitor { NSEvent.removeMonitor(translationGlobalClickMonitor) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .init("AskGPTReader.settings")]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .init("AskGPTReader.settings")]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier.rawValue == "AskGPTReader.settings" else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = "Settings"
        item.toolTip = "Settings"
        item.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
        item.target = self
        item.action = #selector(openSettingsFromToolbar)
        return item
    }

    @objc private func openSettingsFromToolbar() { showSettings() }

    private func applyGlass(to window: NSWindow) {
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        window.titlebarSeparatorStyle = .automatic
        window.hasShadow = true
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = false
            let mask: NSWindow.StyleMask = type == .closeButton ? .closable : (type == .miniaturizeButton ? .miniaturizable : .resizable)
            window.standardWindowButton(type)?.isEnabled = window.styleMask.contains(mask)
        }
        if let panel = window as? NSPanel { panel.hidesOnDeactivate = false }
    }

    // Fixed lifecycle events only; never log selections, questions, or responses.
    func windowDidMiniaturize(_ notification: Notification) {
        cancelPendingShortcutCapture()
        if let window = notification.object as? NSWindow, window === translation { stopTranslationClickMonitors() }
        windowLog.info("Window miniaturized")
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === translation { startTranslationClickMonitors() }
        windowLog.info("Window restored from miniaturization")
    }

    private func place(_ window: NSWindow, anchor: CGRect?) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame
        let top = NSScreen.screens.first?.frame.maxY ?? visible.maxY
        let point = anchor.map { NSPoint(x: $0.minX, y: top - $0.maxY) } ?? mouse
        let width = window.frame.width, height = window.frame.height
        let x = min(max(point.x + 12, visible.minX + 8), visible.maxX - width - 8)
        let y = min(max(point.y - height - 10, visible.minY + 8), visible.maxY - height - 8)
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
