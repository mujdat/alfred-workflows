import AppKit

struct PanelNotice: Codable, Equatable {
    var seq: Double
    var text: String
}

struct PanelTimeline {
    let duration: TimeInterval
    private(set) var shown: Double = -1
    private(set) var deadline = Date.distantPast

    init(duration: TimeInterval) {
        self.duration = duration
    }

    mutating func receive(_ notice: PanelNotice, now: Date) -> Bool {
        guard notice.seq > shown else {
            return false
        }

        shown = notice.seq
        deadline = now.addingTimeInterval(duration)
        return true
    }

    func isExpired(now: Date) -> Bool {
        now >= deadline
    }
}

private let panelDuration: TimeInterval = 1.5
private let panelPollInterval: TimeInterval = 0.05

private func readPanelNotice() -> PanelNotice? {
    (try? Data(contentsOf: Paths.panelNotice)).flatMap { try? JSONDecoder().decode(PanelNotice.self, from: $0) }
}

private func lockPanel() -> Int32? {
    let descriptor = open(Paths.panelLock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)

    guard descriptor >= 0 else {
        return nil
    }

    if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
        return descriptor
    }

    close(descriptor)
    return nil
}

func showPanel(_ text: String) {
    let notice = PanelNotice(seq: Date().timeIntervalSince1970, text: text)

    guard let data = try? JSONEncoder().encode(notice), (try? data.write(to: Paths.panelNotice, options: .atomic)) != nil else {
        return
    }

    guard let probe = lockPanel() else {
        return
    }

    close(probe)

    do {
        try spawnDetached(["panel"])
    } catch {
        recordFinishFailure(error)
    }
}

func runPanel() -> Never {
    guard var descriptor = lockPanel(), let first = readPanelNotice() else {
        exit(0)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    var timeline = PanelTimeline(duration: panelDuration)
    let panel = QueuePanel()
    _ = timeline.receive(first, now: Date())
    panel.show(first.text)

    let timer = Timer(timeInterval: panelPollInterval, repeats: true) { _ in
        if let notice = readPanelNotice(), timeline.receive(notice, now: Date()) {
            panel.show(notice.text)
        }

        guard timeline.isExpired(now: Date()) else {
            return
        }

        close(descriptor)

        if let notice = readPanelNotice(), notice.seq > timeline.shown, let relocked = lockPanel() {
            descriptor = relocked
            _ = timeline.receive(notice, now: Date())
            panel.show(notice.text)
            return
        }

        exit(0)
    }

    RunLoop.main.add(timer, forMode: .common)

    withExtendedLifetime((panel, timer)) {
        app.run()
    }
    exit(0)
}

private func spawnDetached(_ arguments: [String]) throws {
    guard let executable = Bundle.main.executablePath else {
        throw POSIXError(.ENOENT)
    }

    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }

    for descriptor: Int32 in 0...2 {
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", descriptor == 0 ? O_RDONLY : O_WRONLY, 0)
    }

    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))

    let argv = ([executable] + arguments).map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }

    var pid: pid_t = 0
    let status = posix_spawn(&pid, executable, &actions, &attributes, argv, environ)

    if status != 0 {
        throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EIO)
    }
}

private final class QueuePanel {
    private static let bottomInset: CGFloat = 96
    private static let cornerRadius: CGFloat = 14

    private let label = NSTextField(labelWithString: "")
    private let panel = NSPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )

    init() {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.setAccessibilityTitle("Paste Queue")
        panel.contentView = makeContent()
    }

    func show(_ text: String) {
        label.stringValue = text

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let size = panel.contentView?.fittingSize ?? .zero

        if let visible = screen?.visibleFrame {
            panel.setFrame(
                NSRect(x: visible.midX - size.width / 2, y: visible.minY + Self.bottomInset, width: size.width, height: size.height),
                display: true
            )
        }

        panel.orderFrontRegardless()
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    private func makeContent() -> NSView {
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.masksToBounds = true

        let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        let symbol = NSImageView(image: NSImage(systemSymbolName: "list.number", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) ?? NSImage())
        symbol.contentTintColor = .labelColor
        symbol.setAccessibilityElement(false)

        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .labelColor

        let stack = NSStackView(views: [symbol, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 18)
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
}
