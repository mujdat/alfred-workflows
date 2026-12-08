import AppKit

final class LockPanel: NSObject {
    private static let topInset: CGFloat = 24
    private static let cornerRadius: CGFloat = 14

    private let onUnlock: () -> Void
    private var screenObserver: NSObjectProtocol?
    private let panel = NSPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )

    init(onUnlock: @escaping () -> Void) {
        self.onUnlock = onUnlock
        super.init()
        configurePanel()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.show()
        }
    }

    func show() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let size = panel.contentView?.fittingSize ?? .zero

        if let visible = screen?.visibleFrame {
            panel.setFrame(
                NSRect(
                    x: visible.midX - size.width / 2,
                    y: visible.maxY - size.height - Self.topInset,
                    width: size.width,
                    height: size.height
                ),
                display: true
            )
        }

        panel.orderFrontRegardless()
    }

    @objc private func unlock() {
        onUnlock()
    }

    private func configurePanel() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.setAccessibilityTitle("Keyboard Lock")
        panel.contentView = makeContent()
    }

    private func makeContent() -> NSView {
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.masksToBounds = true

        let stack = NSStackView(views: [makeSymbol(), makeTitle(), makeButton()])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])

        return background
    }

    private func makeSymbol() -> NSView {
        let configuration = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        let image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let view = NSImageView(image: image ?? NSImage())
        view.contentTintColor = .labelColor
        view.setAccessibilityElement(false)
        return view
    }

    private func makeTitle() -> NSView {
        let label = NSTextField(labelWithString: "Keyboard locked")
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .labelColor
        return label
    }

    private func makeButton() -> NSView {
        let button = NSButton(title: "Unlock", target: self, action: #selector(unlock))
        button.bezelStyle = .rounded
        button.controlSize = .large
        return button
    }
}
