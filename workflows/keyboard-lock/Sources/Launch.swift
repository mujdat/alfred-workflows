import AppKit

enum Message {
    static let noAccessibility = "Alfred needs Accessibility to lock the keyboard: System Settings → Privacy & Security → Accessibility."

    static func couldNotStart(_ error: Error) -> String {
        "Keyboard Lock couldn't start: \(error.localizedDescription)"
    }
}

enum LockFile {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.keyboard-lock/lock")

    static func acquire() -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)

        guard descriptor >= 0 else {
            return false
        }

        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            return true
        }

        close(descriptor)
        return false
    }
}

func startLock() {
    guard KeyboardTap.canCreate() else {
        print(Message.noAccessibility)
        return
    }

    do {
        try spawnDetached(["lock"])
    } catch {
        print(Message.couldNotStart(error))
    }
}

func runLock() -> Never {
    guard LockFile.acquire() else {
        exit(0)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let tap = KeyboardTap(filter: .currentlyHeld())

    guard tap.start() else {
        exit(1)
    }

    let panel = LockPanel { exit(0) }
    panel.show()
    let observers = endOnSessionChange { exit(0) }

    withExtendedLifetime((tap, panel, observers)) {
        app.run()
    }
    exit(0)
}

private func endOnSessionChange(_ end: @escaping () -> Void) -> [NSObjectProtocol] {
    let workspace = NSWorkspace.shared.notificationCenter
    let distributed = DistributedNotificationCenter.default()

    return [
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in end() },
        workspace.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in end() },
        distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in end() },
    ]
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
