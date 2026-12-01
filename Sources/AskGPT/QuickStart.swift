import AppKit
import AskGPTCore
import Combine
import SwiftUI

/// Route shortcut practice only while the guide's sample page is in front.
@MainActor final class QuickStartController: ObservableObject {
    enum Language: String {
        case english, chinese
    }

    enum Step: Int, Identifiable {
        case shortcuts, model, zotero, browser, language
        static let tutorialSteps: [Self] = [.shortcuts, .model, .browser, .zotero]
        var id: Self { self }
        func title(_ language: Language) -> String {
            switch self {
            case .shortcuts: language == .english ? "Shortcuts" : "划词与提问"
            case .model: language == .english ? "AI Models" : "AI 模型"
            case .zotero: "Zotero"
            case .browser: "Chrome"
            case .language: language == .english ? "Language" : "语言"
            }
        }
        var symbol: String {
            switch self {
            case .shortcuts: "keyboard"
            case .model: "sparkle"
            case .zotero: "doc.text"
            case .browser: "globe"
            case .language: "character.bubble"
            }
        }
    }

    let store: ReaderStore
    let integration: InlineIntegrationController
    private weak var panels: PanelController?
    private let preferences: UserDefaults
    let isPreview: Bool
    private var window: NSWindow?
    @Published var step: Step {
        didSet { preferences.set(step.rawValue, forKey: "quickStart.step") }
    }
    @Published private(set) var completed: Int {
        didSet { preferences.set(completed, forKey: "quickStart.completed") }
    }
    @Published private(set) var language: Language
    @Published private(set) var zoteroURL: URL?
    @Published private(set) var chromeURL: URL?
    @Published private(set) var browserSetupRequested = false
    @Published private(set) var zoteroSetupRequested = false
    @Published private(set) var paperOpened = false
    @Published private(set) var selectionRequired = false
    @Published private(set) var setupError: String?
    @Published private(set) var previewNotice: String?
    private var usedTranslation = false
    private var usedQuestion = false
    private var observations = Set<AnyCancellable>()
    private static let practiceSource = "local.askgpt.quickstart"
    var shouldResume: Bool { preferences.bool(forKey: "quickStart.pending") }

    init(store: ReaderStore, panels: PanelController?, integration: InlineIntegrationController,
         preferences: UserDefaults = .standard, isPreview: Bool = false) {
        self.store = store
        self.panels = panels
        self.integration = integration
        self.preferences = preferences
        self.isPreview = isPreview
        let savedLanguage = preferences.string(forKey: "quickStart.language").flatMap(Language.init(rawValue:))
        self.language = savedLanguage ?? .english
        self.step = savedLanguage == nil ? .language :
            (Step(rawValue: preferences.integer(forKey: "quickStart.step")) ?? .shortcuts)
        self.completed = preferences.integer(forKey: "quickStart.completed")
        store.$automaticText.combineLatest(store.$wordEntry).sink { [weak self] text, entry in
            guard let self, self.store.automaticExcerpt?.sourceBundleID == Self.practiceSource,
                  !text.isEmpty || entry != nil else { return }
            self.usedTranslation = true
            if self.usedQuestion { self.mark(.shortcuts) }
        }.store(in: &observations)
        store.$modelVerified.sink { [weak self] verified in
            if verified, self?.window?.isVisible == true { self?.mark(.model) }
        }.store(in: &observations)
    }

    func scheduleFirstLaunch() { preferences.set(true, forKey: "quickStart.pending") }

    func chooseLanguage(_ value: Language) {
        language = value
        preferences.set(value.rawValue, forKey: "quickStart.language")
        step = .shortcuts
    }

    func text(_ english: String, _ chinese: String) -> String {
        language == .english ? english : chinese
    }

    func show(activate: Bool = true) {
        refresh()
        if window == nil {
            let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 760, height: 454)
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(760, screen.width), height: min(454, screen.height - 40)),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false)
            panel.title = isPreview ? "Ask for GPT Preview" : "Ask for GPT"
            panel.titlebarAppearsTransparent = true
            panel.titlebarSeparatorStyle = .none
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 510, height: 380)
            let frost = NSVisualEffectView()
            frost.material = .windowBackground
            frost.blendingMode = .behindWindow
            frost.state = .followsWindowActiveState
            let content = NSHostingView(rootView: QuickStartView(guide: self, store: store))
            content.sizingOptions = []
            content.translatesAutoresizingMaskIntoConstraints = false
            frost.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: frost.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: frost.trailingAnchor),
                content.topAnchor.constraint(equalTo: frost.topAnchor),
                content.bottomAnchor.constraint(equalTo: frost.bottomAnchor)
            ])
            panel.contentView = frost
            panel.center()
            window = panel
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window?.deminiaturize(nil)
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderBack(nil)
        }
    }

    func dismiss() {
        preferences.set(false, forKey: "quickStart.pending")
        window?.close()
        window = nil
        if isPreview { NSApp.terminate(nil) }
    }

    func refresh() {
        store.refreshPermission()
        zoteroURL = applicationURL(bundleID: ZoteroPaperShortcutGate.bundleIdentifier, name: "Zotero.app")
        chromeURL = applicationURL(bundleID: "com.google.Chrome", name: "Google Chrome.app")
    }

    private func applicationURL(bundleID: String, name: String) -> URL? {
        if let registered = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return registered }
        // A newly copied app may not have been registered with Launch Services yet.
        let directories = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
        return directories.lazy.map { $0.appendingPathComponent(name) }
            .first { Bundle(url: $0)?.bundleIdentifier == bundleID }
    }

    func refreshWhenFocused(_ note: Notification) {
        if let activated = note.object as? NSWindow, activated === window { refresh() }
    }

    func openSettings() { panels?.showSettings(isPreview: isPreview) }

    func testModel() {
        if isPreview {
            previewNotice = text("Model replied", "模型已回复")
            mark(.model)
        } else { store.testConnection() }
    }

    func clearPreviewNotice() { previewNotice = nil }

    func previewPractice(question: Bool) {
        guard isPreview else { return }
        if question {
            previewNotice = text("What does this sentence mean?", "这句话是什么意思？")
            usedQuestion = true
        } else {
            previewNotice = "花点时间读一读这句话。"
            usedTranslation = true
        }
        if usedTranslation && usedQuestion { mark(.shortcuts) }
    }

    func configureModel(_ kind: APIProviderKind?) {
        if store.settings == store.appliedSettings, !store.isTesting, !store.isSending {
            store.settings.apiProfile = kind.map { APIProviderProfile(kind: $0) }
        }
        openSettings()
    }

    func prepareBrowser() {
        if isPreview { previewNotice = text("Ready to load in Chrome", "可在 Chrome 加载扩展"); return }
        setupError = nil
        browserSetupRequested = true
        integration.start()
        guard integration.browserDirectory != nil, let chromeURL else { return }
        openInChrome(URL(string: "chrome://extensions")!, application: chromeURL)
    }

    func openBrowserExercise() {
        if isPreview { previewNotice = text("Translation ready", "译文已完成"); mark(.browser); return }
        guard let chromeURL else { return }
        openInChrome(URL(string: "https://example.com/")!, application: chromeURL)
    }

    private func openInChrome(_ url: URL, application: URL) {
        setupError = nil
        NSWorkspace.shared.open([url], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) {
            [weak self] _, error in
            if error != nil {
                Task { @MainActor in
                    self?.setupError = self?.text("Open Chrome and try again.", "请打开 Chrome 后重试。")
                }
            }
        }
    }

    func prepareZotero() {
        if isPreview { previewNotice = text("Ready to install in Zotero", "可在 Zotero 安装插件"); return }
        zoteroSetupRequested = true
        integration.start()
        guard let zoteroURL, integration.hasZoteroPackage else { return }
        NSWorkspace.shared.open(zoteroURL)
        integration.revealZotero()
    }

    func recordBrowserProgress() {
        guard window?.isVisible == true, step == .browser else { return }
        mark(.browser)
    }

    func tryPractice(question: Bool) -> Bool {
        guard step == .shortcuts, let window, window.isKeyWindow, let panels else { return false }
        let sample = window.firstResponder as? QuickStartSample
        let selection = sample?.selectedRange()
        guard let sample, let selection, selection.length > 0,
              NSMaxRange(selection) <= (sample.string as NSString).length else {
            selectionRequired = true
            return true
        }
        let text = (sample.string as NSString).substring(with: selection).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { selectionRequired = true; return true }
        selectionRequired = false
        let captured = CapturedSelection(excerpt: SelectedExcerpt(text: text,
            sourceBundleID: Self.practiceSource, sourceName: "Quick Start"))
        if question {
            panels.showPracticeQuestion(captured)
            usedQuestion = true
        } else {
            panels.showTranslation(with: captured)
        }
        if usedTranslation && usedQuestion { mark(.shortcuts) }
        return true
    }

    func isComplete(_ step: Step) -> Bool { completed & (1 << step.rawValue) != 0 }

    func mark(_ step: Step) {
        guard !isComplete(step) else { return }
        completed |= 1 << step.rawValue
    }

    func recordZoteroProgress(_ precision: PaperChatDockState.Precision?) {
        guard window?.isVisible == true, step == .zotero else { return }
        paperOpened = true
        if precision == .quote { mark(.zotero) }
    }
}

private final class QuickStartSample: NSTextView {}

private struct SampleTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSTextView {
        let sample = QuickStartSample()
        sample.isEditable = false
        sample.isSelectable = true
        sample.drawsBackground = false
        sample.textColor = .labelColor
        sample.font = .systemFont(ofSize: 17)
        sample.string = "Take a moment to read this sentence."
        sample.textContainerInset = NSSize(width: 10, height: 10)
        sample.textContainer?.widthTracksTextView = true
        sample.isHorizontallyResizable = false
        sample.setAccessibilityLabel("Practice text")
        return sample
    }

    func updateNSView(_ view: NSTextView, context: Context) {}
}

@MainActor struct QuickStartView: View {
    @ObservedObject var guide: QuickStartController
    @ObservedObject var store: ReaderStore
    @ObservedObject private var integration: InlineIntegrationController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var selection
    @State private var modelPicker = false
    @State private var copiedBrowserPath = false
    @State private var direction: CGFloat = 1
    private var steps: [QuickStartController.Step] { QuickStartController.Step.tutorialSteps }
    private var index: Int { steps.firstIndex(of: guide.step) ?? 0 }
    private func text(_ english: String, _ chinese: String) -> String { guide.text(english, chinese) }

    init(guide: QuickStartController, store: ReaderStore) {
        self.guide = guide
        self.store = store
        self.integration = guide.integration
    }

    var body: some View {
        VStack(spacing: 13) {
            header
            GeometryReader { geometry in
                if guide.step == .language {
                    workspace
                } else if geometry.size.width >= 620 {
                    HStack(alignment: .top, spacing: 14) {
                        navigation(vertical: true).frame(width: 157)
                        workspace
                    }
                } else {
                    VStack(spacing: 10) {
                        navigation(vertical: false)
                        workspace
                    }
                }
            }
            footer
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 14)
        .background(Color(nsColor: .windowBackgroundColor).opacity(reduceTransparency ? 1 : 0.65))
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification), perform: guide.refreshWhenFocused)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.bubble")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 43, height: 43)
                .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            Text(text("Quick Start", "快速入门")).font(.system(size: 19, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if guide.step != .language {
                Button(action: guide.openSettings) { Label(text("Settings", "设置"), systemImage: "gearshape") }
                    .buttonStyle(QuickStartPressStyle(kind: .secondary))
            }
        }
    }

    private func navigation(vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 3))
        return layout {
            ForEach(steps) { step in
                let active = guide.step == step
                Button {
                    select(step)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: guide.isComplete(step) ? "checkmark.circle.fill" : step.symbol)
                            .foregroundStyle(active || guide.isComplete(step) ? Color.accentColor : Color.secondary)
                            .frame(width: 18).accessibilityHidden(true)
                        Text(!vertical && step == .shortcuts ? text("Shortcuts", "划词") : step.title(guide.language)).lineLimit(1)
                        if vertical { Spacer(minLength: 0) }
                    }
                    .font(.system(size: 14, weight: active ? .semibold : .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, vertical ? 11 : 4).frame(height: 40)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.14))
                                .matchedGeometryEffect(id: "Current step", in: selection)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuickStartPressStyle())
                .accessibilityLabel(step.title(guide.language) + (guide.isComplete(step) ? text(", complete", "，已完成") : ""))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(5).glassCard(radius: 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text("Tutorial steps", "引导步骤"))
    }

    private var workspace: some View {
        ZStack {
            Group {
                if guide.step == .language {
                    languagePicker.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            switch guide.step {
                            case .shortcuts: shortcuts
                            case .model: model
                            case .browser: browser
                            case .zotero: zotero
                            case .language: EmptyView()
                            }
                            if let notice = guide.previewNotice {
                                feedback(notice, icon: "info.circle")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
            }
            .id(guide.step)
            .transition(reduceMotion ? .identity : .asymmetric(
                insertion: .offset(x: 17 * direction).combined(with: .opacity),
                removal: .offset(x: -11 * direction).combined(with: .opacity)
            ))
        }
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor).opacity(reduceTransparency ? 1 : 0.61),
                    in: RoundedRectangle(cornerRadius: 22))
        .glassCard(radius: 22)
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Button(text("Later", "稍后"), action: guide.dismiss)
                .buttonStyle(QuickStartPressStyle())
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if guide.step != .language {
                Button { select(index == 0 ? .language : steps[index - 1]) } label: {
                    Label(text("Back", "上一步"), systemImage: "chevron.left")
                }
                .buttonStyle(QuickStartPressStyle(kind: .secondary))
                Button {
                    if index + 1 < steps.count { select(steps[index + 1]) }
                    else { guide.dismiss() }
                } label: {
                    Label(index + 1 == steps.count ? text("Get Started", "开始使用") : text("Continue", "继续"),
                          systemImage: "arrow.right")
                        .labelStyle(.trailingIcon)
                }
                .buttonStyle(QuickStartPressStyle(kind: .primary))
            }
        }
    }

    private var languagePicker: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero("Choose a language", symbol: "character.bubble")
            HStack(spacing: 14) {
                languageButton("English", .english, symbol: "a.circle")
                languageButton("简体中文", .chinese, symbol: "character")
            }
        }
    }

    private func languageButton(_ title: String, _ language: QuickStartController.Language, symbol: String) -> some View {
        Button {
            direction = 1
            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) {
                guide.chooseLanguage(language)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(Color.accentColor).font(.system(size: 21))
                Text(title).font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 6)
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 74)
            .glassCard(radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuickStartPressStyle())
    }

    private var shortcuts: some View {
        Group {
            hero(text("Translate and ask", "试一次划词"), guide.isPreview ? text("Try the two shortcuts below.", "点下方按钮试一次。") : text("Select a few words, then translate them or start a question.", "选中下方文字，按快捷键。"), symbol: "character.bubble")
            VStack(alignment: .leading, spacing: 10) {
                SampleTextView().frame(height: 44)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 14) {
                    if guide.isPreview {
                        Button { guide.previewPractice(question: false) } label: { keycap(store.hotKey.displayName, text("Translate", "翻译")) }
                            .buttonStyle(QuickStartPressStyle(kind: .secondary))
                        Button { guide.previewPractice(question: true) } label: { keycap("⌥X", text("Ask", "提问")) }
                            .buttonStyle(QuickStartPressStyle(kind: .secondary))
                    } else {
                        keycap(store.hotKey.displayName, text("Translate", "翻译"))
                        keycap("⌥X", text("Ask", "提问"))
                    }
                }
                if guide.selectionRequired { feedback(text("Select some text first.", "先选中示例里的几个词。"), icon: "cursorarrow.motionlines") }
                if guide.isComplete(.shortcuts) { feedback(text("Shortcuts complete", "划词与提问练习已完成"), icon: "checkmark.circle.fill") }
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading).glassCard(radius: 15)
            if !guide.isPreview && !store.permissionGranted {
                Button(action: store.requestPermission) {
                    Label(text("Allow text selection in other apps", "允许跨应用划词"), systemImage: "hand.raised")
                }
                .buttonStyle(QuickStartPressStyle(kind: .secondary))
            }
        }
    }

    private var model: some View {
        Group {
            hero(text("Connect a model", "连接模型"), text("Choose a connection, then test the model you’ll use.", "选择连接方式，再测试要使用的模型。"), symbol: "sparkle")
            HStack(spacing: 10) {
                Button { guide.configureModel(nil) } label: { Label(text("Codex (ChatGPT)", "Codex（ChatGPT）"), systemImage: "person.crop.circle") }
                    .buttonStyle(QuickStartPressStyle(kind: .secondary))
                Menu {
                    ForEach(APIProviderKind.allCases) { kind in
                        Button(kind.title) { guide.configureModel(kind) }
                    }
                } label: {
                    Label(text("API providers", "选择 API 厂商"), systemImage: "key")
                }
                .menuStyle(.borderedButton)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(text("Active model", "当前模型")).font(.headline)
                HStack {
                    Button {
                        if guide.isPreview { guide.openSettings() }
                        else { modelPicker = true }
                    } label: {
                        Label(store.activeModelName, systemImage: "chevron.up.chevron.down").lineLimit(1)
                    }
                    .buttonStyle(QuickStartPressStyle(kind: .secondary))
                    .popover(isPresented: $modelPicker) {
                        ChatModelPicker(store: store, close: { modelPicker = false }, openSettings: guide.openSettings)
                    }
                    Spacer(minLength: 4)
                    Button(store.isTesting ? text("Testing…", "测试中…") : text("Test connection", "测试连接"), action: guide.testModel)
                        .buttonStyle(QuickStartPressStyle(kind: .primary))
                        .disabled(!guide.isPreview && (store.isTesting || store.isSending || store.settings != store.appliedSettings))
                }
                if store.isTesting {
                    HStack { ProgressView().controlSize(.small); Text(text("Waiting for the model…", "等待模型回复…")) }.font(.callout)
                } else if store.modelVerified {
                    feedback(text("Model replied", "模型已回复"), icon: "checkmark.circle.fill")
                } else if store.settings != store.appliedSettings {
                    Text(text("Save the connection in Settings to test it.", "请先保存新连接。")).foregroundStyle(.secondary)
                } else if let error = store.errorMessage {
                    Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading).glassCard(radius: 15)
            if !guide.isPreview && store.appliedSettings.apiProfile == nil {
                Link(destination: URL(string: "https://github.com/Woyekun-cell/Ask-for-GPT/blob/main/docs/INSTALL.macOS.zh-CN.md")!) {
                    Label(text("Codex sign-in help", "Codex 登录帮助"), systemImage: "questionmark.circle").font(.body)
                }
            }
        }
    }

    private var browser: some View {
        Group {
            hero(text("Translate in Chrome", "网页翻译"), text("Read the translation alongside the original page.", "在原网页里对照阅读两种语言。"), symbol: "globe")
            if guide.chromeURL == nil {
                missingApp("Chrome", download: "https://www.google.com/chrome/")
            } else {
                HStack(spacing: 8) {
                    Button(action: guide.prepareBrowser) {
                        Label(text("Set up Chrome", "一键配置 Chrome"), systemImage: "puzzlepiece.extension")
                    }
                        .buttonStyle(QuickStartPressStyle(kind: .primary))
                    if guide.browserSetupRequested, let directory = integration.browserDirectory {
                        Button {
                            NSPasteboard.general.clearContents()
                            copiedBrowserPath = NSPasteboard.general.setString(directory.path, forType: .string)
                        } label: {
                            Label(copiedBrowserPath ? text("Copied", "已复制") : text("Copy extension path", "复制扩展路径"), systemImage: copiedBrowserPath ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(QuickStartPressStyle(kind: .secondary))
                    }
                }
                if guide.browserSetupRequested && integration.browserDirectory != nil && !guide.isComplete(.browser) {
                    instruction(text("Load the extension in Chrome", "在 Chrome 确认加载"), text("Turn on Developer mode and choose Load unpacked. Press ⌘⇧G to paste the folder path.", "打开开发者模式，选「加载已解压的扩展程序」。选目录时可按 ⌘⇧G 粘贴路径。"))
                }
                if let error = guide.setupError { feedback(error, icon: "exclamationmark.circle") }
                else if guide.browserSetupRequested && integration.browserDirectory == nil {
                    Text(guide.language == .chinese ? integration.status : "Setup unavailable. Open the full app and try again.").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(text("Page translation", "网页翻译"), systemImage: "play.circle").font(.headline)
                    Spacer(minLength: 6)
                    if guide.chromeURL != nil {
                        Button(action: guide.openBrowserExercise) { Label(text("Try it", "试译一页"), systemImage: "arrow.up.right") }
                            .buttonStyle(QuickStartPressStyle(kind: .secondary))
                    }
                }
                Text("Small choices shape how we read.")
                Text("细小的选择会影响我们的阅读方式。")
                    .foregroundStyle(Color.accentColor)
                    .padding(.leading, 9)
                    .overlay(alignment: .leading) { Rectangle().fill(Color.accentColor.opacity(0.38)).frame(width: 2) }
                if guide.isComplete(.browser) && !guide.isPreview { feedback(text("Page translation received", "已收到 Chrome 的译文结果"), icon: "checkmark.circle.fill") }
                else if guide.chromeURL != nil {
                    Text(text("Click Ask for GPT in the Chrome toolbar to translate or restore the page.", "点击浏览器工具栏的 Ask for GPT 试译。"))
                        .font(.body).foregroundStyle(.secondary)
                }
            }
            .padding(13).frame(maxWidth: .infinity, alignment: .leading).glassCard(radius: 15)
        }
    }

    private var zotero: some View {
        Group {
            hero(text("Read in Zotero", "在 Zotero 里读论文"), text("Ask about a passage while the paper is open.", "打开论文，针对正文随时提问。"), symbol: "doc.text.magnifyingglass")
            if let zoteroURL = guide.zoteroURL {
                HStack(spacing: 8) {
                    Button(action: guide.prepareZotero) {
                        Label(text("Set up Zotero", "一键配置 Zotero"), systemImage: "puzzlepiece.extension")
                    }
                        .buttonStyle(QuickStartPressStyle(kind: .primary))
                    if guide.zoteroSetupRequested, integration.hasZoteroPackage {
                        Button(action: integration.revealZotero) { Label(text("Show add-on file", "定位插件"), systemImage: "folder") }
                            .buttonStyle(QuickStartPressStyle(kind: .secondary))
                    }
                }
                if guide.zoteroSetupRequested && integration.hasZoteroPackage && !guide.paperOpened && !guide.isComplete(.zotero) {
                    instruction(text("Install the add-on in Zotero", "在 Zotero 确认安装"), text("In Tools → Plugins, choose Install Plugin From File and select the XPI.", "工具 → 插件 → 从文件安装，选择已定位的 XPI。"))
                }
                exercise(text("Try it in a paper", "试读一篇论文"), text("Press ⌥X to ask about a passage. Click an answer’s source to jump back, or press ⌥⇧X to translate the page.", "⌥X 提问并点证据跳回原文。⌥⇧X 试译一页。"),
                         openPaper: guide.zoteroSetupRequested || guide.paperOpened || guide.isComplete(.zotero)
                            ? { NSWorkspace.shared.open(zoteroURL) } : nil)
                if guide.isComplete(.zotero) { feedback(text("Returned to the source passage", "已跳回论文原句"), icon: "checkmark.circle.fill") }
                else if guide.paperOpened { feedback(text("Paper chat connected", "论文问答已连接"), icon: "checkmark.circle") }
                if !integration.hasZoteroPackage && guide.zoteroSetupRequested {
                    Text(guide.language == .chinese ? integration.status : "Setup unavailable. Open the full app and try again.").foregroundStyle(.secondary)
                }
                if guide.zoteroSetupRequested || guide.paperOpened || guide.isComplete(.zotero) {
                    DisclosureGroup(text("PDF translation and reading tools", "PDF 组件与更多阅读功能")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(text("Set up the PDF engine to read a translation or a bilingual layout. In paper chat, you can add notes or annotations. Open PaperLens from the reader toolbar.", "PDF 翻译组件准备好后，可以切换译文或双语。问答可添加笔记和批注，也能从顶栏打开 PaperLens。"))
                            Link(text("Set up the PDF engine", "查看 PDF 组件准备步骤"), destination: URL(string: "https://github.com/Woyekun-cell/Ask-for-GPT/blob/main/docs/INSTALL.macOS.zh-CN.md#4-第一次准备-pdf-支持")!)
                        }
                        .padding(.vertical, 6).font(.body)
                    }
                }
            } else {
                missingApp("Zotero", download: "https://www.zotero.org/download/")
            }
        }
    }

    private func hero(_ title: String, _ detail: String? = nil, symbol: String) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.system(size: 23, weight: .semibold)).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 29, weight: .light))
                .foregroundStyle(Color.accentColor)
                .frame(width: 49, height: 49)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 17))
                .accessibilityHidden(true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if !reduceTransparency {
                RoundedRectangle(cornerRadius: 17)
                    .fill(LinearGradient(colors: [Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12),
                                                 Color.accentColor.opacity(0.035)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
    }

    private func feedback(_ label: String, icon: String) -> some View {
        Label(label, systemImage: icon).font(.body.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .transition(reduceMotion ? .identity : .opacity)
    }

    private func keycap(_ key: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(key).font(.system(.callout, design: .monospaced).weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            Text(label).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func missingApp(_ name: String, download: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text("Install \(name) to continue", "安装 \(name) 后继续"), systemImage: "arrow.down.circle")
                .font(.headline)
            HStack(spacing: 12) {
                Link(destination: URL(string: download)!) { Label(text("Download \(name)", "下载 \(name)"), systemImage: "arrow.down.circle") }
                Button(action: guide.refresh) { Label(text("Check again", "重新检测"), systemImage: "arrow.clockwise") }
                    .buttonStyle(QuickStartPressStyle(kind: .secondary))
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading).glassCard(radius: 15)
    }

    private func instruction(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: "puzzlepiece.extension").font(.headline)
            Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func exercise(_ title: String, _ detail: String, openPaper: (() -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: "play.circle").font(.headline)
                Spacer(minLength: 6)
                if let openPaper {
                    Button(action: openPaper) { Label(text("Open Zotero", "打开 Zotero"), systemImage: "arrow.up.right") }
                        .buttonStyle(QuickStartPressStyle(kind: .secondary))
                }
            }
            Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading).glassCard(radius: 15)
    }

    private func select(_ step: QuickStartController.Step) {
        guard step != guide.step else { return }
        let next = steps.firstIndex(of: step) ?? -1
        direction = next > index ? 1 : -1
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86, blendDuration: 0.1)) {
            guide.step = step
        }
        copiedBrowserPath = false
        guide.clearPreviewNotice()
        if step == .browser || step == .zotero { guide.refresh() }
    }
}

private struct QuickStartPressStyle: ButtonStyle {
    enum Kind { case plain, secondary, primary }
    var kind: Kind = .plain
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let surface = RoundedRectangle(cornerRadius: 11)
        return configuration.label
            .font(kind == .plain ? nil : .system(size: 14, weight: .semibold))
            .padding(.horizontal, kind == .plain ? 0 : 13)
            .padding(.vertical, kind == .plain ? 0 : 8)
            .foregroundStyle(kind == .primary && enabled ? Color.white : Color.primary)
            .background {
                switch kind {
                case .plain: surface.fill(Color.primary.opacity(pressed ? 0.09 : 0))
                case .secondary: surface.fill(Color.primary.opacity(pressed ? 0.13 : 0.065))
                case .primary: surface.fill(enabled ? Color.accentColor.opacity(pressed ? 0.79 : 1) : Color.primary.opacity(0.1))
                }
            }
            .scaleEffect(pressed && !reduceMotion ? 0.955 : 1)
            .animation(reduceMotion || pressed ? nil : .spring(response: 0.24, dampingFraction: 0.66), value: pressed)
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) { configuration.title; configuration.icon }
    }
}

private extension LabelStyle where Self == TrailingIconLabelStyle {
    static var trailingIcon: Self { .init() }
}
