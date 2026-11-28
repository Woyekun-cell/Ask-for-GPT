import AppKit
import AskGPTCore
import Foundation

@MainActor
private final class RoundedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
private final class RoundedSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 20, yRadius: 20)
        NSColor.windowBackgroundColor.setFill()
        rim.fill()
        NSColor.separatorColor.setStroke()
        rim.lineWidth = 1
        rim.stroke()
    }
}

@MainActor
final class AppUpdatePanel: NSObject {
    enum State: Sendable { case available, downloading(Int?), verifying, failed }

    private let update: AppUpdate
    private let installedVersion: String
    private let install: () -> Void
    private let postpone: () -> Void
    private let cancelDownload: () -> Void

    private let window = RoundedPanel(contentRect: NSRect(x: 0, y: 0, width: 456, height: 300),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var primary: NSButton?
    private var secondary: NSButton?
    private var progress: NSProgressIndicator?
    private var progressLabel: NSTextField?
    private var state = State.available

    init(installedVersion: String, update: AppUpdate, install: @escaping () -> Void,
         postpone: @escaping () -> Void, cancelDownload: @escaping () -> Void) {
        self.installedVersion = installedVersion
        self.update = update
        self.install = install
        self.postpone = postpone
        self.cancelDownload = cancelDownload
        super.init()
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isFloatingPanel = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.title = "Ask for GPT Update"
        redraw()
    }

    func present() {
        window.center()
        window.orderFrontRegardless()
    }

    func close() { window.orderOut(nil) }

    func show(_ state: State) {
        if case .downloading = self.state, case .downloading(let percentage) = state,
           let percentage, let progress, !progress.isIndeterminate {
            self.state = state
            progress.doubleValue = Double(percentage)
            progressLabel?.stringValue = "\(percentage)%"
            return
        }
        self.state = state
        redraw()
    }

    func reportDownload(_ phase: State) {
        guard case .downloading = state else { return }
        show(phase)
    }

    private func label(_ text: String, size: CGFloat = 15, weight: NSFont.Weight = .regular,
                       muted: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = muted ? .secondaryLabelColor : .labelColor
        field.maximumNumberOfLines = 0
        return field
    }

    private func stack(_ views: [NSView], horizontal: Bool = false, spacing: CGFloat = 9) -> NSStackView {
        let result = NSStackView(views: views)
        result.orientation = horizontal ? .horizontal : .vertical
        result.alignment = horizontal ? .centerY : .leading
        result.spacing = spacing
        return result
    }

    private func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    private func button(_ text: String, action: Selector, key: String, prominent: Bool = false) -> NSButton {
        let control = NSButton(title: text, target: self, action: action)
        control.controlSize = .large
        control.bezelStyle = .rounded
        control.keyEquivalent = key
        control.font = .systemFont(ofSize: 15, weight: .medium)
        control.setContentHuggingPriority(.required, for: .horizontal)
        if prominent {
            control.isBordered = false
            control.wantsLayer = true
            control.layer?.backgroundColor = NSColor(srgbRed: 0.04, green: 0.34, blue: 0.74, alpha: 1).cgColor
            control.layer?.cornerRadius = 17
            control.attributedTitle = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: NSColor.white,
            ])
            control.widthAnchor.constraint(equalToConstant: ceil(control.attributedTitle.size().width) + 30).isActive = true
        }
        control.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return control
    }

    private func header(_ title: String, _ version: String) -> NSStackView {
        let image = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        image.imageScaling = .scaleProportionallyUpOrDown
        image.widthAnchor.constraint(equalToConstant: 43).isActive = true
        image.heightAnchor.constraint(equalToConstant: 43).isActive = true
        image.setAccessibilityElement(false)
        let heading = stack([label(title, size: 21, weight: .semibold),
                             label(version, size: 14, weight: .medium, muted: true)], spacing: 3)
        heading.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return stack([image, heading], horizontal: true, spacing: 11)
    }

    private func highlightRow(_ text: String) -> NSStackView {
        let bullet = label("•", size: 13, muted: true)
        bullet.setAccessibilityElement(false)
        let line = label(text, size: 14)
        line.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = stack([bullet, line], horizontal: true, spacing: 7)
        row.alignment = .firstBaseline
        return row
    }

    private func redraw() {
        primary = nil
        progress?.stopAnimation(nil)
        progress = nil
        progressLabel = nil

        let heading: String
        let version: String
        switch state {
        case .available:
            heading = "Ask for GPT update"
            version = "\(installedVersion)  →  \(update.version)"
        case .failed:
            heading = "Update failed"
            version = "\(installedVersion)  →  \(update.version)"
        case .downloading:
            heading = "Downloading update"
            version = "Ask for GPT \(update.version)"
        case .verifying:
            heading = "Verifying update"
            version = "Ask for GPT \(update.version)"
        }
        let identity = header(heading, version)
        var rows: [NSView] = [identity]

        switch state {
        case .available:
            if !update.highlights.isEmpty {
                let changes = stack(update.highlights.map(highlightRow), spacing: 4)
                for row in changes.arrangedSubviews {
                    row.widthAnchor.constraint(equalTo: changes.widthAnchor).isActive = true
                }
                rows.append(changes)
            }
            secondary = button("Later", action: #selector(later), key: "\u{1b}")
            primary = button("Update & Restart", action: #selector(beginUpdate), key: "\r", prominent: true)

        case .failed:
            rows.append(label("Try again or download the installer from GitHub.", size: 14))
            secondary = button("Later", action: #selector(later), key: "\u{1b}")
            primary = button("Retry", action: #selector(beginUpdate), key: "\r", prominent: true)

        case .downloading, .verifying:
            let percentage: Int?
            if case .downloading(let count) = state { percentage = count } else { percentage = nil }
            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.isIndeterminate = percentage == nil
            bar.minValue = 0
            bar.maxValue = 100
            bar.doubleValue = Double(percentage ?? 0)
            bar.heightAnchor.constraint(equalToConstant: 12).isActive = true
            bar.setAccessibilityLabel(heading)
            bar.setContentHuggingPriority(.defaultLow, for: .horizontal)
            progress = bar
            if let percentage {
                let info = label("\(percentage)%", weight: .medium)
                info.font = .monospacedDigitSystemFont(ofSize: 15, weight: .medium)
                info.setContentHuggingPriority(.required, for: .horizontal)
                progressLabel = info
                rows.append(stack([bar, info], horizontal: true))
            } else {
                bar.startAnimation(nil)
                rows.append(bar)
            }
            secondary = button("Cancel", action: #selector(cancel), key: "\u{1b}")
        }

        let actionButtons = [secondary, primary].compactMap { $0 }
        rows.append(stack([spacer()] + actionButtons, horizontal: true))
        let surface = RoundedSurface()
        let content = stack(rows, spacing: 12)
        content.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: surface.topAnchor, constant: 15),
            content.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -18),
            content.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -15),
        ])
        for row in rows { row.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true }
        let wasVisible = window.isVisible
        let previousFrame = window.frame
        window.contentView = surface
        window.defaultButtonCell = primary?.cell as? NSButtonCell
        window.setContentSize(NSSize(width: 456, height: 300))
        surface.layoutSubtreeIfNeeded()
        window.setContentSize(NSSize(width: 456, height: ceil(content.fittingSize.height) + 30))
        if wasVisible {
            window.setFrameOrigin(NSPoint(x: previousFrame.minX, y: previousFrame.maxY - window.frame.height))
        }
    }

    @objc private func beginUpdate() { install() }
    @objc private func later() { postpone() }
    @objc private func cancel() {
        secondary?.isEnabled = false
        cancelDownload()
    }
}
