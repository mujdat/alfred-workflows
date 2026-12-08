import Foundation

struct EspressoState: Codable, Equatable {
    var isOn = false
    var until: Date?
    var minutes: Int?
    var lid = false
}

enum Action: Equatable {
    case toggle
    case awake(minutes: Int?, lid: Bool)
    case off
    case setLid(Bool)

    init?(_ text: String) {
        let words = text.split(separator: " ").map(String.init)
        let wantsLid = words.dropFirst().contains("lid")

        switch words.first {
        case "toggle" where words.count == 1:
            self = .toggle
        case "awake":
            let minutes = words.dropFirst().compactMap { Int($0) }.first
            if let minutes, minutes <= 0 {
                return nil
            }
            self = .awake(minutes: minutes, lid: wantsLid)
        case "off":
            self = .off
        case "lid" where words.count == 2 && ["on", "off"].contains(words[1]):
            self = .setLid(words[1] == "on")
        default:
            return nil
        }
    }

    var text: String {
        switch self {
        case .toggle:
            return "toggle"
        case .awake(let minutes, let lid):
            return (["awake"] + [minutes.map(String.init), lid ? "lid" : nil].compactMap { $0 }).joined(separator: " ")
        case .off:
            return "off"
        case .setLid(let on):
            return on ? "lid on" : "lid off"
        }
    }
}

func apply(_ action: Action, to state: EspressoState, now: Date) -> EspressoState {
    switch action {
    case .toggle:
        return EspressoState(isOn: !state.isOn, until: nil, lid: state.lid)
    case .awake(let minutes, let lid):
        let until = minutes.map { now.addingTimeInterval(TimeInterval($0) * 60) }
        return EspressoState(isOn: true, until: until, minutes: minutes, lid: lid || state.lid)
    case .off:
        return EspressoState(isOn: false, until: nil, lid: state.lid)
    case .setLid(let lid):
        return EspressoState(isOn: state.isOn, until: state.until, minutes: state.minutes, lid: lid)
    }
}

func isChosen(_ minutes: Int?, in state: EspressoState) -> Bool {
    state.isOn && state.minutes == minutes
}

func hasExpired(_ state: EspressoState, now: Date) -> Bool {
    guard state.isOn, let until = state.until else {
        return false
    }
    return until <= now
}
