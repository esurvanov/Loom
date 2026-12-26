import AppKit
import LoomCore
import LoomUI

final class HairlineSeparatorView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyColor()
    }

    required init?(coder: NSCoder) { fatalError() }

    @available(macOS 10.14, *)
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColor()
    }

    private func applyColor() {
        let dark = effectiveAppearance.loomIsDark
        layer?.backgroundColor = EditorDesignPalette.separator(dark: dark).color.cgColor
    }
}

final class EmptyHintView: NSView {
    private let iconView = NSImageView()
    private let titleLabel: NSTextField
    private let subtitleLabel: NSTextField

    init(icon: String, title: String, subtitle: String) {
        titleLabel = NSTextField(labelWithString: title)
        subtitleLabel = NSTextField(wrappingLabelWithString: subtitle)
        super.init(frame: .zero)
        wantsLayer = true
        if let sym = EditorDesign.symbolImage(icon, pointSize: 22, weight: .regular) {
            iconView.image = sym
            if #available(macOS 10.14, *) { iconView.contentTintColor = .tertiaryLabelColor }
        }
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .center
        subtitleLabel.font = NSFont.systemFont(ofSize: 11.5)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.alignment = .center
        let stack = NSStackView(views: [iconView, titleLabel, subtitleLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        pin(stack, to: self, .centerX, .centerY)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
        ])
        applyColor()
    }

    required init?(coder: NSCoder) { fatalError() }

    @available(macOS 10.14, *)
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColor()
    }

    private func applyColor() {
        let dark = effectiveAppearance.loomIsDark
        layer?.backgroundColor = EditorDesignPalette.editorBackground(dark: dark).color.cgColor
    }
}

public enum LoomEditorWindow {
    private static var windows: [NSWindow] = []

    @discardableResult
    public static func present(_ config: LoomEditorConfiguration) -> NSWindow {
        let editor = LoomEditorView(config)
        return show(editor, title: config.title, minimum: NSSize(width: 900, height: 520), autosaveName: "LoomEditor", onClose: editor.releasePreviewRuntime)
    }

    fileprivate static func show(_ content: NSView, title: String, minimum: NSSize, autosaveName: String, onClose: @escaping () -> Void) -> NSWindow {
        let window = NSWindow(contentRect: content.frame, styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        LoomEditorWindowStyle.configure(window)
        window.title = "Loom · \(title)"
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentMinSize = minimum
        window.contentView = content
        window.setFrameAutosaveName(autosaveName)
        window.center()
        window.makeKeyAndOrderFront(nil)
        windows.removeAll { !$0.isVisible }
        windows.append(window)
        let observer = WindowCloseObserver(window: window) {
            onClose()
            windows.removeAll { !$0.isVisible }
        }
        objc_setAssociatedObject(window, &WindowCloseObserver.key, observer, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return window
    }

    public static func runApplication(presenting present: () -> Void) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        present()
        app.activate(ignoringOtherApps: true)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { if !NSApp.windows.contains(where: { $0.isVisible }) { exit(0) } }
        }
        app.run()
    }
}

final class WindowCloseObserver: NSObject {
    static var key = 0
    private var token: NSObjectProtocol?

    init(window: NSWindow, onClose: @escaping () -> Void) {
        super.init()
        token = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self, weak window] _ in
            if let token = self?.token { NotificationCenter.default.removeObserver(token) }
            self?.token = nil
            onClose()
            window?.contentView = nil
        }
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }
}

extension LoomEditorWindowStyle {
    public static func configure(_ window: NSWindow) {
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.colorSpace = .sRGB
        if #available(macOS 11.0, *) {
            window.toolbarStyle = .unified
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: NSToolbar.Identifier("LoomUnifiedHeader"))
                toolbar.showsBaselineSeparator = false
                toolbar.displayMode = .iconOnly
                window.toolbar = toolbar
            }
        }
    }
}

extension EditorDesignPalette.ColorValue {
    var color: NSColor { EditorDesign.color(hex, alpha: alpha) }
}

struct EditorDesign {
    static let sRGBColorSpace: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255,
                alpha: alpha)
    }

    static func symbolImage(_ name: String, pointSize: CGFloat = 13, weight: NSFont.Weight = .medium) -> NSImage? {
        guard #available(macOS 11.0, *) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    static func chromeTheme(dark: Bool) -> LoomTheme {
        LoomTheme(colors: EditorDesignPalette.chromeColors(dark: dark).mapValues { LoomTheme.rgb($0.hex, CGFloat($0.alpha)) }, isDark: dark)
    }

    static func parseHexColor(_ string: String) -> NSColor? {
        EditorDesignPalette.parseHex(string)?.color
    }

    static func hexString(_ color: CGColor) -> String {
        guard let rgb = color.converted(to: sRGBColorSpace, intent: .defaultIntent, options: nil),
              let comps = rgb.components, comps.count >= 3 else { return "" }
        let a = comps.count >= 4 ? Double(comps[3]) : 1
        return EditorDesignPalette.formatHex(red: Double(comps[0]), green: Double(comps[1]), blue: Double(comps[2]), alpha: a)
    }
}
