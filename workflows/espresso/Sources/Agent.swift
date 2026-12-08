import AppKit
import IOKit.ps
import UserNotifications

private let tickInterval: TimeInterval = 15
private let menuDurations = [30, 60, 120]

final class Agent: NSObject, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let assertion = AwakeAssertion()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var state = EspressoState()
    private var settings = Settings.load()
    private var lidSupport = currentLidSupport()
    private var signalSource: DispatchSourceSignal?
    private var activity: NSObjectProtocol?
    private lazy var sleepGuard = SleepGuard(mayBeDisabled: lidSupport == .ready, setDisabled: SleepSetting.disableSleep)

    override init() {
        super.init()

        let notifications = UNUserNotificationCenter.current()
        notifications.delegate = self
        notifications.requestAuthorization(options: [.alert]) { _, _ in }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(receive(_:)),
            name: Paths.commandNotification,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        RunLoop.main.add(Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in self?.tick() }, forMode: .common)
        watchPowerSources()
        cleanUpOnTerminate()
        commit(EspressoState(lid: lidSupport != .noLid && (loadSnapshot()?.state.lid ?? false)), announce: false)
    }

    @objc private func receive(_ notification: Notification) {
        guard let command = notification.userInfo?["command"] as? String, let action = Action(command) else {
            return
        }
        settings = Settings.load()
        lidSupport = currentLidSupport()
        perform(action)
    }

    private func perform(_ action: Action) {
        commit(apply(action, to: state, now: Date()), announce: true)
    }

    private func commit(_ requested: EspressoState, announce: Bool) {
        var next = requested

        if next.isOn, isBelowCutoff(currentBattery(), cutoff: settings.batteryCutoff) {
            next = apply(.off, to: next, now: Date())
            notify("Battery below \(settings.batteryCutoff) %, so Espresso \(state.isOn ? "turned" : "stays") off.")
        }

        if next.isOn && next.lid && !(state.isOn && state.lid) && (lidSupport != .ready || !sleepGuard.disable()) {
            next.lid = false
            notify(lidSupport == .noLid ? "This Mac has no lid." : "\(lidSetupHint).")
        }

        assertion.hold(next.isOn)
        stayResponsive(next.isOn)
        let changed = next != state
        state = next
        sleepGuard.restore(unlessWanted: state.isOn && state.lid)
        saveSnapshot(Snapshot(state: state, lid: lidSupport, pid: getpid()))
        refreshIcon()

        if announce && changed && !settings.showIcon {
            notify("\(describe(state, now: Date())).")
        }
    }

    private func stayResponsive(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Espresso's timer and battery cutoff"
            )
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    private func tick() {
        settings = Settings.load()
        refreshIcon()
        sleepGuard.restore(unlessWanted: state.isOn && state.lid)

        if hasExpired(state, now: Date()) {
            commit(apply(.off, to: state, now: Date()), announce: true)
        } else if state.isOn, isBelowCutoff(currentBattery(), cutoff: settings.batteryCutoff) {
            commit(state, announce: false)
        }
    }

    private func refreshIcon() {
        statusItem.isVisible = settings.showIcon
        let name = state.isOn ? "cup.and.saucer.fill" : "cup.and.saucer"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Espresso: \(describe(state, now: Date()))")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "Espresso: \(describe(state, now: Date()))"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        lidSupport = currentLidSupport()
        menu.removeAllItems()

        let status = NSMenuItem(title: "Espresso: \(describe(state, now: Date()))", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        if state.isOn {
            menu.addItem(item("Turn Off", .off))
        }
        menu.addItem(durationItem("Keep Awake Indefinitely", minutes: nil))
        for minutes in menuDurations {
            menu.addItem(durationItem("Keep Awake for \(formatDuration(minutes))", minutes: minutes))
        }

        guard lidSupport != .noLid else {
            return
        }

        menu.addItem(.separator())
        let lid = item("Keep Awake with Lid Closed", .setLid(!state.lid))
        lid.state = state.lid ? .on : .off
        if lidSupport == .needsSetup && !state.lid {
            lid.isEnabled = false
            lid.toolTip = lidSetupHint
        }
        menu.addItem(lid)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    private func item(_ title: String, _ action: Action) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action.text
        return item
    }

    private func durationItem(_ title: String, minutes: Int?) -> NSMenuItem {
        let item = item(title, .awake(minutes: minutes, lid: false))
        item.state = isChosen(minutes, in: state) ? .on : .off
        return item
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String, let action = Action(text) else {
            return
        }
        perform(action)
    }

    private func watchPowerSources() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else {
                return
            }
            Unmanaged<Agent>.fromOpaque(context).takeUnretainedValue().tick()
        }, context).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func cleanUpOnTerminate() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.sleepGuard.restoreBeforeExit()
            exit(0)
        }
        source.resume()
        signalSource = source
    }
}

func notify(_ message: String) {
    let content = UNMutableNotificationContent()
    content.body = message
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
}

func runAgent() -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let agent = Agent()

    withExtendedLifetime(agent) {
        app.run()
    }
    exit(0)
}
