import AppKit
import AskGPTCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var store: ReaderStore!
    private var panels: PanelController!
    private var quickStart: QuickStartController!
    private var nativePDFs: NativePDFTranslationController!
    private var inlinePages: InlineIntegrationController!
    private let capture = SelectionCapture()
    private let hotKey = GlobalHotKey()
    private let questionHotKey = GlobalHotKey()
    private var watcher: SelectionWatcher!
    private var menu: NSMenu!
    private var automaticItem: NSMenuItem!
    private var documentItem: NSMenuItem!
    private var modelItem: NSMenuItem!
    private struct ModelChoice {
        let profile: APIProviderProfile?
        let model: String?
    }
    private var registeredTranslationSpec: HotKeySpec?
    private var terminationReplied = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isNewUser = UserDefaults.standard.object(forKey: "nativeTranslationShortcutVersion") == nil
        installApplicationMenu()
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AskGPTReader", isDirectory: true)
        let integration = EasydictIntegration(backupDirectory: directory.appendingPathComponent("EasydictBackup", isDirectory: true))
        store = ReaderStore(capture: capture, integration: integration, paperHistory: PaperChatHistory())
        let updates = AppUpdateController()
        panels = PanelController(store: store, capture: capture, updates: updates)
        updates.startMonitoring()
        nativePDFs = NativePDFTranslationController()
        nativePDFs.start()
        inlinePages = InlineIntegrationController()
        quickStart = QuickStartController(store: store, panels: panels, integration: inlinePages)
        panels.onOpenQuickStart = { [weak self] in self?.openQuickStart() }
        panels.onOpenPageSetup = { [weak self] in self?.openInlinePages() }
        if isNewUser { quickStart.scheduleFirstLaunch() }
        inlinePages.paperChatDock = PaperChatDockController(makeStore: { [capture] in
            ReaderStore(capture: capture, integration: integration, paperHistory: PaperChatHistory(),
                        publishModelRoute: { _ in })
        }, settings: { [weak store] in store?.appliedSettings ?? CodexSettings() },
        jump: { [weak inlinePages] action in
            guard let inlinePages else { throw PaperReadingFailure.connection }
            return try await inlinePages.requestZoteroReadingAction(action, activate: false)
        }, updater: updates)
        inlinePages.onZoteroTutorialProgress = { [weak self] precision in
            self?.quickStart.recordZoteroProgress(precision)
        }
        inlinePages.onBrowserTranslation = { [weak self] in self?.quickStart.recordBrowserProgress() }
        inlinePages.onPaperContext = { [weak panels] context, nonce in
            panels?.showPaperQuestion(context, shortcutNonce: nonce) ?? false
        }
        panels.onZoteroPaperShortcut = { [weak inlinePages] nonce in
            await inlinePages?.requestZoteroPaperShortcut(nonce) ?? false
        }
        store.onZoteroReadingAction = { [weak inlinePages] action in
            guard let inlinePages else { throw PaperReadingFailure.connection }
            _ = try await inlinePages.requestZoteroReadingAction(action)
        }
        inlinePages.start()
        panels.onOpenDocument = { [weak self] in self?.openPageTranslation() }
        watcher = SelectionWatcher(capture: capture) { [weak self] selection in
            guard let self else { return }
            if self.store.automaticEnabled { self.panels.showAutomatic(selection) }
            else { self.store.prefetchTranslation(selection.excerpt) }
        }
        store.onHotKeyChanged = { [weak self] spec in
            guard let self else { return }
            try self.registerTranslationShortcut(spec)
        }
        store.onAutomaticModeChanged = { [weak self] enabled in
            guard let self else { return }
            self.automaticItem.state = enabled ? .on : .off
            if enabled { self.watcher.start() }
            else { self.panels.hideAutomatic() }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.bubble", accessibilityDescription: "Ask for GPT")
        menu = NSMenu()
        menu.delegate = self
        addMenu("Translate  \(store.hotKey.displayName)", action: #selector(openTranslation))
        addMenu("Ask GPT  \(HotKeySpec.questionSpec.displayName)", action: #selector(openReader))
        modelItem = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        modelItem.submenu = NSMenu(title: "Model")
        menu.addItem(modelItem)
        documentItem = addMenu("Page Translation…", action: #selector(openInlinePages))
        let pdfMenuItem = NSMenuItem(title: "PDF · Native Reader", action: nil, keyEquivalent: "")
        pdfMenuItem.submenu = makeNativePDFMenu()
        menu.addItem(pdfMenuItem)
        automaticItem = addMenu("Translate Selection Automatically", action: #selector(toggleAutomatic))
        addMenu("Open Easydict", action: #selector(openEasydict))
        menu.addItem(.separator())
        addMenu("Quick Start…", action: #selector(openQuickStart))
        addMenu("Settings…", action: #selector(openSettings))
        addMenu("Quit", action: #selector(quit))
        statusItem.menu = menu
        do { try questionHotKey.register(.questionSpec) { [weak self] in
            guard let self else { return }
            if !quickStart.tryPractice(question: true) { panels.showShortcutQuestion() }
        } }
        catch { store.errorMessage = error.localizedDescription }
        do { try registerTranslationShortcut(store.hotKey, restoringSavedShortcut: true) }
        catch { store.errorMessage = error.localizedDescription }
        watcher.start()
        store.connect()
        let arguments = CommandLine.arguments
        if arguments.contains("--settings") { panels.showSettings() }
        else if !arguments.contains("--background") { showManualLaunch(isNewUser: isNewUser) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.absoluteString == "askgpt://connect" }) else { return }
        // A targeted background launch retries the existing local services;
        // it carries no document text and does not open a translation panel.
        inlinePages?.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Re-activating an already visible reader must not capture a different
        // selection or discard its current translation.
        if !flag { showManualLaunch(isNewUser: false) }
        return true
    }

    private func showManualLaunch(isNewUser: Bool) {
        if isNewUser || quickStart.shouldResume { quickStart.show() }
        else { panels.showTranslation() }
    }

    // Accessory applications still need a main menu for Cocoa's standard key
    // equivalents. Without Edit, NSTextView cannot dispatch Command-V/C/A.
    private func installApplicationMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        bar.addItem(appItem)
        let appMenu = NSMenu(title: "Ask for GPT")
        let settingsItem = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Ask for GPT", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Ask for GPT", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        bar.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit

        let windowItem = NSMenuItem()
        bar.addItem(windowItem)
        let window = NSMenu(title: "Window")
        let inlineItem = window.addItem(withTitle: "Page Translation…", action: #selector(openInlinePages), keyEquivalent: "")
        inlineItem.target = self
        let pdfItem = NSMenuItem(title: "PDF · Native Reader", action: nil, keyEquivalent: "")
        pdfItem.submenu = makeNativePDFMenu()
        window.addItem(pdfItem)
        window.addItem(.separator())
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window
        NSApp.mainMenu = bar
        NSApp.windowsMenu = window
    }

    private func registerTranslationShortcut(_ spec: HotKeySpec, restoringSavedShortcut: Bool = false) throws {
        guard spec != .questionSpec,
              restoringSavedShortcut || spec != .readingSpec || spec == registeredTranslationSpec else {
            throw ReaderError.message("\(spec.displayName) is already used for questions or page translation. Choose another translation shortcut.")
        }
        try hotKey.register(spec) { [weak self] in
            guard let self else { return }
            if !quickStart.tryPractice(question: false) { panels.showShortcutTranslation() }
        }
        registeredTranslationSpec = spec
        menu?.items.first?.title = "Translate  \(spec.displayName)"
        // The foreground browser/Zotero addon owns Option+Shift+X so it can
        // obtain the current page's permission and render inside that page.
        // A saved custom selection shortcut still retains its existing priority.
        documentItem?.title = "Page Translation…"
    }

    @discardableResult private func addMenu(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self; menu.addItem(item); return item
    }
    @objc private func openTranslation() { panels.showShortcutTranslation() }
    @objc private func openReader() { panels.showShortcutQuestion() }
    @objc private func openInlinePages() { inlinePages.showSetup() }
    private func openPageTranslation() {
        if nativePDFs.supportsCurrentReader { nativePDFs.showCurrentPage() }
        else { inlinePages.showSetup() }
    }
    @objc private func openDocument() { nativePDFs.showCurrentPage() }
    @objc private func openWholeDocument() { nativePDFs.showWholeDocument() }
    @objc private func openPDF() { nativePDFs.openPDF() }
    @objc private func showMonoPDF() { nativePDFs.setOutputMode(.mono) }
    @objc private func showDualPDF() { nativePDFs.setOutputMode(.dual) }
    @objc private func restoreOriginalPDF() { nativePDFs.restoreOriginal() }
    @objc private func cancelPDFTranslation() { nativePDFs.cancel() }
    @objc private func showLatestPDFTranslation() { nativePDFs.showLatestTranslation() }
    @objc private func translatePDFToChinese() { nativePDFs.setDirection(source: "en", target: "zh-Hans") }
    @objc private func translatePDFToEnglish() { nativePDFs.setDirection(source: "zh-Hans", target: "en") }

    private func makeNativePDFMenu() -> NSMenu {
        let result = NSMenu(title: "PDF · Native Reader")
        result.autoenablesItems = false
        result.delegate = self
        for (title, action) in [("Translate Current Page  ⌥⇧X", #selector(openDocument)),
                                ("Translate Entire PDF", #selector(openWholeDocument)),
                                ("Choose PDF…", #selector(openPDF))] {
            result.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        result.addItem(.separator())
        for (title, action) in [("Translation Only", #selector(showMonoPDF)), ("Side by Side", #selector(showDualPDF)),
                                ("EN → Chinese", #selector(translatePDFToChinese)), ("Chinese → EN", #selector(translatePDFToEnglish))] {
            result.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        result.addItem(.separator())
        result.addItem(withTitle: "Open Latest Translation", action: #selector(showLatestPDFTranslation), keyEquivalent: "").target = self
        result.addItem(withTitle: "Restore Original", action: #selector(restoreOriginalPDF), keyEquivalent: "").target = self
        result.addItem(withTitle: "Cancel Translation", action: #selector(cancelPDFTranslation), keyEquivalent: "").target = self
        return result
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === self.menu { updateModelMenu() }
        guard let nativePDFs else { return }
        for item in menu.items {
            if item.action == #selector(showMonoPDF) { item.state = nativePDFs.selectedMode == .mono ? .on : .off }
            if item.action == #selector(showDualPDF) { item.state = nativePDFs.selectedMode == .dual ? .on : .off }
            if item.action == #selector(cancelPDFTranslation) { item.isEnabled = nativePDFs.isTranslating }
            if item.action == #selector(showLatestPDFTranslation) { item.isEnabled = nativePDFs.hasTranslation }
            if item.action == #selector(translatePDFToChinese) { item.state = nativePDFs.sourceLanguage == "en" ? .on : .off }
            if item.action == #selector(translatePDFToEnglish) { item.state = nativePDFs.sourceLanguage == "zh-Hans" ? .on : .off }
        }
    }
    private func updateModelMenu() {
        guard let choices = modelItem.submenu else { return }
        modelItem.title = "Model · " + store.activeModelName
        choices.removeAllItems()
        let canSwitch = !store.isSending && !store.isTesting
        choices.autoenablesItems = false

        func addChoice(to menu: NSMenu, title: String, profile: APIProviderProfile?, model: String?, selected: Bool) {
            let item = menu.addItem(withTitle: title, action: #selector(switchModel(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ModelChoice(profile: profile, model: model)
            item.state = selected ? .on : .off
            item.isEnabled = canSwitch
        }

        let active = store.appliedSettings.apiProfile
        addChoice(to: choices, title: "Codex (ChatGPT)", profile: nil, model: nil, selected: active == nil)
        for profile in store.apiProfiles {
            let profileItem = NSMenuItem(title: profile.displayName, action: nil, keyEquivalent: "")
            profileItem.state = active?.id == profile.id ? .on : .off
            let models = NSMenu(title: profile.displayName)
            models.autoenablesItems = false
            for model in profile.selectableModels.prefix(12) {
                addChoice(to: models, title: model, profile: profile, model: model,
                          selected: active?.id == profile.id && active?.model == model)
            }
            profileItem.submenu = models
            choices.addItem(profileItem)
        }
        choices.addItem(.separator())
        choices.addItem(withTitle: "Manage models…", action: #selector(openSettings), keyEquivalent: "").target = self
    }

    @objc private func switchModel(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? ModelChoice else { return }
        store.activateProfile(choice.profile, model: choice.model)
    }

    @objc private func openSettings() { panels.showSettings() }
    @objc private func openQuickStart() { quickStart.show() }
    @objc private func toggleAutomatic() { store.setAutomatic(!store.automaticEnabled) }
    @objc private func openEasydict() { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Easydict.app")) }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        watcher.stop(); hotKey.unregister(); questionHotKey.unregister()
        panels.stopUpdates()
        panels.hideAutomatic()
        Task { [weak self] in
            guard let self else { return }
            async let selectionShutdown: Void = self.store.shutdown()
            async let documentShutdown: Void = self.nativePDFs.shutdown()
            async let inlineShutdown: Void = self.inlinePages.shutdown()
            _ = await (selectionShutdown, documentShutdown, inlineShutdown)
            self.finishTermination()
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self?.finishTermination()
        }
        return .terminateLater
    }
    private func finishTermination() {
        guard !terminationReplied else { return }
        terminationReplied = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}
