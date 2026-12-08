import AppKit

struct HUDMessage: Codable, Equatable {
    var seq: Double
    var text: String
}

struct HUDTimeline {
    let duration: TimeInterval
    private var shown: Double = -1
    private(set) var deadline = Date.distantPast

    init(duration: TimeInterval) {
        self.duration = duration
    }

    func isNew(_ message: HUDMessage) -> Bool {
        message.seq > shown
    }

    mutating func receive(_ message: HUDMessage, now: Date) {
        shown = message.seq
        deadline = now.addingTimeInterval(duration)
    }

    func isExpired(now: Date) -> Bool {
        now >= deadline
    }
}

private let hudDuration: TimeInterval = 1.5
private let hudPollInterval: TimeInterval = 0.05

private func readHUDMessage() -> HUDMessage? {
    (try? Data(contentsOf: Paths.hudMessage)).flatMap { try? JSONDecoder().decode(HUDMessage.self, from: $0) }
}

private func lockHUD() -> Int32? {
    let descriptor = open(Paths.hudLock.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)

    guard descriptor >= 0 else {
        return nil
    }

    if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
        return descriptor
    }

    close(descriptor)
    return nil
}

private func isHUDRunning() -> Bool {
    guard let descriptor = lockHUD() else {
        return true
    }

    close(descriptor)
    return false
}

func showHUD(_ text: String) {
    let message = HUDMessage(seq: Date().timeIntervalSince1970, text: text)

    guard let data = try? JSONEncoder().encode(message), (try? data.write(to: Paths.hudMessage, options: .atomic)) != nil,
          !isHUDRunning()
    else {
        return
    }

    do {
        try spawnDetached(["hud"])
    } catch {
        recordFinishFailure(error)
    }
}

func runHUD() -> Never {
    guard var descriptor = lockHUD(), let first = readHUDMessage() else {
        exit(0)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let window = HUDWindow()
    var timeline = HUDTimeline(duration: hudDuration)

    func present(_ message: HUDMessage) {
        timeline.receive(message, now: Date())
        window.show(message.text)
    }

    present(first)

    let timer = Timer(timeInterval: hudPollInterval, repeats: true) { _ in
        if let message = readHUDMessage(), timeline.isNew(message) {
            present(message)
        }

        guard timeline.isExpired(now: Date()) else {
            return
        }

        close(descriptor)

        guard let message = readHUDMessage(), timeline.isNew(message), let relocked = lockHUD() else {
            exit(0)
        }

        descriptor = relocked
        present(message)
    }

    RunLoop.main.add(timer, forMode: .common)

    withExtendedLifetime((window, timer)) {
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

private final class HUDWindow {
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
        panel.setAccessibilityTitle("Clipboard")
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
