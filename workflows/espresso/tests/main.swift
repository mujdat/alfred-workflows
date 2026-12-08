import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        print("ok    \(name)")
        return
    }

    failures += 1
    print("FAIL  \(name)\n      expected: \(expected)\n      actual:   \(actual)")
}

expect(parseDuration(""), .none, "reads an empty query as no time")
expect(parseDuration("  "), .none, "reads blanks as no time")
expect(parseDuration("45"), .minutes(45), "reads a bare number as minutes")
expect(parseDuration("45m"), .minutes(45), "reads minutes with m")
expect(parseDuration("45 min"), .minutes(45), "reads minutes with min")
expect(parseDuration("2h"), .minutes(120), "reads hours")
expect(parseDuration("2H"), .minutes(120), "reads hours in any case")
expect(parseDuration("1h30m"), .minutes(90), "reads hours and minutes")
expect(parseDuration("1h30"), .minutes(90), "reads hours and minutes without m")
expect(parseDuration("1 h 30 min"), .minutes(90), "reads hours and minutes with spaces")
expect(parseDuration("90m"), .minutes(90), "keeps minutes above an hour")
expect(parseDuration("0"), .invalid, "rejects zero")
expect(parseDuration("0h0m"), .invalid, "rejects a zero total")
expect(parseDuration("abc"), .invalid, "rejects text")
expect(parseDuration("2x"), .invalid, "rejects unknown units")
expect(parseDuration("h"), .invalid, "rejects a unit without a number")
expect(parseDuration("99999999999999999999"), .invalid, "rejects numbers too large to read")
expect(parseDuration("999999999999999999h"), .invalid, "rejects hours that overflow in minutes")
expect(apply(.awake(minutes: Int.max, lid: false), to: EspressoState(), now: Date()).isOn, true, "survives the largest time it can read")

expect(formatDuration(45), "45 min", "formats minutes")
expect(formatDuration(120), "2 h", "formats whole hours")
expect(formatDuration(90), "1 h 30 min", "formats hours and minutes")

let now = Date(timeIntervalSince1970: 1_000_000)
expect(minutesLeft(until: now.addingTimeInterval(41 * 60 + 1), now: now), 42, "rounds the time left up")
expect(minutesLeft(until: now.addingTimeInterval(-5), now: now), 1, "never shows less than a minute")
expect(minutesLeft(until: .distantFuture, now: now) > 0, true, "survives a time far in the future")

for action in [Action.toggle, .awake(minutes: nil, lid: false), .awake(minutes: 45, lid: true), .awake(minutes: nil, lid: true), .off, .setLid(true), .setLid(false)] {
    expect(Action(action.text), action, "round-trips \(action.text)")
}
expect(Action("awake 0"), nil, "rejects a zero time")
expect(Action("lid maybe"), nil, "rejects an unknown lid value")
expect(Action("espresso"), nil, "rejects an unknown command")
expect(Action("toggle lid"), nil, "toggle takes no options")
expect(Action(""), nil, "rejects an empty command")

let off = EspressoState()
let indefinitely = EspressoState(isOn: true, until: nil, lid: false)
let timed = EspressoState(isOn: true, until: now.addingTimeInterval(45 * 60), minutes: 45, lid: false)
let timedLid = EspressoState(isOn: true, until: now.addingTimeInterval(45 * 60), minutes: 45, lid: true)

expect(apply(.toggle, to: off, now: now), indefinitely, "the hotkey turns Espresso on indefinitely")
expect(apply(.toggle, to: timedLid, now: now), EspressoState(lid: true), "the hotkey turns Espresso off and keeps the lid choice")
expect(apply(.toggle, to: EspressoState(lid: true), now: now), EspressoState(isOn: true, until: nil, lid: true), "the hotkey turns Espresso on with the lid choice")
expect(apply(.awake(minutes: 45, lid: false), to: off, now: now), timed, "a time turns Espresso on for that long")
expect(apply(.awake(minutes: 45, lid: false), to: EspressoState(lid: true), now: now), timedLid, "a time turns Espresso on with the lid choice")
expect(apply(.awake(minutes: 45, lid: false), to: indefinitely, now: now), timed, "a time while on sets a new timer")
expect(apply(.awake(minutes: 45, lid: false), to: EspressoState(isOn: true, until: nil, lid: true), now: now), timedLid, "a new time keeps lid mode")
expect(apply(.awake(minutes: nil, lid: true), to: off, now: now), EspressoState(isOn: true, until: nil, lid: true), "⌘↩ without a time turns on lid mode indefinitely")
expect(apply(.setLid(true), to: off, now: now), EspressoState(lid: true), "choosing lid mode while off only checks it")
expect(apply(.setLid(true), to: timed, now: now), timedLid, "choosing lid mode while on applies it and keeps the timer")
expect(apply(.setLid(false), to: timedLid, now: now), timed, "turning lid mode off keeps Espresso on")
expect(apply(.setLid(false), to: EspressoState(lid: true), now: now), off, "unchecking lid mode while off only unchecks it")
expect(apply(.off, to: timedLid, now: now), EspressoState(lid: true), "turning off clears the timer and keeps the lid choice")
expect(isChosen(nil, in: apply(.toggle, to: off, now: now)), true, "the hotkey checks Keep Awake Indefinitely")
expect(isChosen(45, in: timed), true, "a time checks its duration")
expect(isChosen(nil, in: timed), false, "a time unchecks Keep Awake Indefinitely")
expect(isChosen(30, in: timed), false, "a time checks no other duration")
expect(isChosen(nil, in: off), false, "nothing is checked while off")
expect(isChosen(45, in: apply(.setLid(true), to: timed, now: now)), true, "changing lid mode keeps the duration checked")
expect(apply(.off, to: timed, now: now).minutes, nil, "turning off forgets the duration")

expect(hasExpired(timed, now: now.addingTimeInterval(45 * 60)), true, "a timer expires at its end")
expect(hasExpired(timed, now: now.addingTimeInterval(44 * 60)), false, "a timer runs until its end")
expect(hasExpired(indefinitely, now: now.addingTimeInterval(1_000_000)), false, "indefinitely never expires")

expect(describe(off, now: now), "Off", "describes off")
expect(describe(indefinitely, now: now), "On, until you turn it off", "describes indefinitely")
expect(describe(timedLid, now: now), "On, 45 min left", "leaves lid mode to the menu's checkmark")

expect(isBelowCutoff(Battery(onBattery: true, percent: 19), cutoff: 20), true, "cuts off on battery below the level")
expect(isBelowCutoff(Battery(onBattery: true, percent: 20), cutoff: 20), false, "keeps running at the level")
expect(isBelowCutoff(Battery(onBattery: false, percent: 5), cutoff: 20), false, "keeps running while plugged in")
expect(isBelowCutoff(Battery(onBattery: true, percent: 5), cutoff: 0), false, "never cuts off at 0")
expect(isBelowCutoff(Battery(onBattery: true, percent: nil), cutoff: 20), false, "keeps running without a battery reading")

expect(parsePercent("20"), 20, "reads a percentage")
expect(parsePercent(" 15 % "), 15, "reads a percentage with a sign")
expect(parsePercent(NSNumber(value: 30)), 30, "reads a number")
expect(parsePercent("120"), nil, "rejects more than 100")
expect(parsePercent("lots"), nil, "rejects text")

final class FakePmset {
    var results: [Bool]
    var calls: [Bool] = []

    init(_ results: [Bool]) {
        self.results = results
    }

    func set(_ disabled: Bool) -> Bool {
        calls.append(disabled)
        return results.isEmpty ? true : results.removeFirst()
    }
}

var pmset = FakePmset([])
var guarded = SleepGuard(mayBeDisabled: true, setDisabled: pmset.set)
guarded.restore(unlessWanted: false)
expect(pmset.calls, [false], "resets sleep at start when it may be disabled")
expect(guarded.mayBeDisabled, false, "remembers a successful reset")
guarded.restore(unlessWanted: false)
expect(pmset.calls, [false], "doesn't reset again once sleep is known to be enabled")

pmset = FakePmset([true, false, true])
guarded = SleepGuard(mayBeDisabled: false, setDisabled: pmset.set)
expect(guarded.disable(), true, "turns lid mode on")
guarded.restore(unlessWanted: true)
expect(pmset.calls, [true], "keeps sleep disabled while lid mode is wanted")
guarded.restore(unlessWanted: false)
expect(guarded.mayBeDisabled, true, "remembers a failed reset")
guarded.restore(unlessWanted: false)
expect(pmset.calls, [true, false, false], "retries a failed reset on the next tick")
expect(guarded.mayBeDisabled, false, "stops retrying once the reset succeeds")

pmset = FakePmset([false])
guarded = SleepGuard(mayBeDisabled: false, setDisabled: pmset.set)
expect(guarded.disable(), false, "reports when lid mode can't be turned on")
expect(guarded.mayBeDisabled, false, "a failed attempt leaves sleep enabled")

pmset = FakePmset([true, false])
guarded = SleepGuard(mayBeDisabled: false, setDisabled: pmset.set)
_ = guarded.disable()
guarded.restore(unlessWanted: false)
guarded.restoreBeforeExit()
expect(pmset.calls, [true, false, false], "tries once more before exiting while a reset is pending")

pmset = FakePmset([])
SleepGuard(mayBeDisabled: false, setDisabled: pmset.set).restoreBeforeExit()
expect(pmset.calls, [], "leaves pmset alone at exit when sleep is enabled")

func titles(_ items: [JSON]) -> [String] { items.compactMap { $0["title"] as? String } }
func args(_ items: [JSON]) -> [String] { items.compactMap { $0["arg"] as? String } }
func cmd(_ items: [JSON]) -> JSON { (items.first?["mods"] as? JSON)?["cmd"] as? JSON ?? [:] }

let ready = Snapshot(state: off, lid: .ready, pid: 1)
expect(titles(filterItems(query: "", snapshot: nil, now: now)), ["Espresso isn't running"], "says when the helper isn't running")
expect(args(filterItems(query: "", snapshot: ready, now: now)), ["awake"], "esp while off keeps awake indefinitely")
expect(cmd(filterItems(query: "", snapshot: ready, now: now))["arg"] as? String, "awake lid", "⌘ on esp while off adds the lid")
expect(args(filterItems(query: "", snapshot: Snapshot(state: timed, lid: .ready, pid: 1), now: now)), ["off"], "esp while on turns off")
expect(cmd(filterItems(query: "", snapshot: Snapshot(state: timed, lid: .ready, pid: 1), now: now))["arg"] as? String, "lid on", "⌘ on esp while on turns on lid mode")
expect(cmd(filterItems(query: "", snapshot: Snapshot(state: timedLid, lid: .ready, pid: 1), now: now))["arg"] as? String, "lid off", "⌘ on esp with lid mode turns it off")
expect(titles(filterItems(query: "1h30", snapshot: ready, now: now)), ["Keep Awake for 1 h 30 min"], "shows the parsed time")
expect((filterItems(query: "45", snapshot: Snapshot(state: timedLid, lid: .ready, pid: 1), now: now).first?["subtitle"] as? String)?.contains("lid"), false, "doesn't mention lid mode for ↩")
expect(args(filterItems(query: "1h30", snapshot: ready, now: now)), ["awake 90"], "passes the time in minutes")
expect(cmd(filterItems(query: "1h30", snapshot: ready, now: now))["arg"] as? String, "awake 90 lid", "⌘ on a time adds the lid")
expect(cmd(filterItems(query: "45", snapshot: Snapshot(state: off, lid: .needsSetup, pid: 1), now: now))["valid"] as? Bool, false, "⌘ is disabled until sudoers is set up")
expect(cmd(filterItems(query: "45", snapshot: Snapshot(state: off, lid: .noLid, pid: 1), now: now))["subtitle"] as? String, "This Mac has no lid", "⌘ explains a Mac without a lid")
expect(filterItems(query: "soon", snapshot: ready, now: now).first?["valid"] as? Bool, false, "rejects a time it can't read")

let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let declared = folder.appending(path: "info.plist")
let saved = folder.appending(path: "prefs.plist")
NSDictionary(dictionary: ["userconfigurationconfig": [
    ["variable": "show_icon", "type": "checkbox", "config": ["default": true]],
    ["variable": "battery_cutoff", "type": "textfield", "config": ["default": "20"]],
]]).write(to: declared, atomically: true)
expect(Settings.load(saved: saved, workflowInfo: declared), Settings(showIcon: true, batteryCutoff: 20), "uses the declared defaults")
NSDictionary(dictionary: ["show_icon": "0", "battery_cutoff": "35"]).write(to: saved, atomically: true)
expect(Settings.load(saved: saved, workflowInfo: declared), Settings(showIcon: false, batteryCutoff: 35), "uses saved settings")
NSDictionary(dictionary: ["battery_cutoff": "a lot"]).write(to: saved, atomically: true)
expect(Settings.load(saved: saved, workflowInfo: declared).batteryCutoff, 20, "falls back to the declared cutoff when the saved one is unreadable")

exit(failures == 0 ? 0 : 1)
