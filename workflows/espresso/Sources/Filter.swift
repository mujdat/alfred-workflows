import Foundation

enum LidSupport: String, Codable {
    case ready
    case needsSetup
    case noLid
}

let lidSetupHint = "Lid mode needs setup: run ./build.sh sudoers in this workflow's folder"
let notRunningHint = "Run ./build.sh install in this workflow's folder"

func filterItems(query: String, snapshot: Snapshot?, now: Date) -> [JSON] {
    guard let snapshot else {
        return [["title": "Espresso isn't running", "subtitle": notRunningHint, "valid": false]]
    }

    let state = snapshot.state

    switch parseDuration(query) {
    case .invalid:
        return [["title": "Type a time like 45, 2h or 1h30m", "subtitle": "A bare number means minutes", "valid": false]]

    case .minutes(let minutes):
        let length = formatDuration(minutes)
        let until = "Until \(formatClock(now.addingTimeInterval(TimeInterval(minutes) * 60)))"
        return [[
            "title": "Keep Awake for \(length)",
            "subtitle": until,
            "arg": Action.awake(minutes: minutes, lid: false).text,
            "mods": ["cmd": lidModifier(snapshot.lid, subtitle: "\(until), lid closed too", action: .awake(minutes: minutes, lid: true))],
        ]]

    case .none where state.isOn:
        let lidAction = Action.setLid(!state.lid)
        let lidSubtitle = state.lid ? "Keep awake, but let the lid sleep" : "Also keep awake with the lid closed"
        return [[
            "title": "Turn Off Espresso",
            "subtitle": describe(state, now: now),
            "arg": Action.off.text,
            "mods": ["cmd": lidModifier(snapshot.lid, subtitle: lidSubtitle, action: lidAction)],
        ]]

    case .none:
        return [[
            "title": "Keep Awake",
            "subtitle": "Until you turn it off; type a time like 45 or 2h to stop by itself",
            "arg": Action.awake(minutes: nil, lid: false).text,
            "mods": ["cmd": lidModifier(snapshot.lid, subtitle: "Until you turn it off, lid closed too", action: .awake(minutes: nil, lid: true))],
        ]]
    }
}

private func lidModifier(_ support: LidSupport, subtitle: String, action: Action) -> JSON {
    switch support {
    case .ready: return ["subtitle": subtitle, "arg": action.text, "valid": true]
    case .needsSetup: return ["subtitle": lidSetupHint, "valid": false]
    case .noLid: return ["subtitle": "This Mac has no lid", "valid": false]
    }
}
