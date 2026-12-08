import Foundation

enum DurationInput: Equatable {
    case none
    case minutes(Int)
    case invalid
}

private let durationPattern = try! NSRegularExpression(
    pattern: #"^(?:(\d+)\s*h(?:ours?|rs?)?)?\s*(?:(\d+)\s*(?:m|mins?|minutes?)?)?$"#,
    options: [.caseInsensitive]
)

func parseDuration(_ text: String) -> DurationInput {
    let trimmed = text.trimmingCharacters(in: .whitespaces)

    guard !trimmed.isEmpty else {
        return .none
    }

    let range = NSRange(trimmed.startIndex..., in: trimmed)

    guard let match = durationPattern.firstMatch(in: trimmed, range: range) else {
        return .invalid
    }

    func group(_ index: Int) -> Substring? {
        Range(match.range(at: index), in: trimmed).map { trimmed[$0] }
    }

    let hourText = group(1)
    let minuteText = group(2)

    guard hourText != nil || minuteText != nil,
          let hours = Int(hourText ?? "0"),
          let minutes = Int(minuteText ?? "0")
    else {
        return .invalid
    }

    let (hourMinutes, hourOverflow) = hours.multipliedReportingOverflow(by: 60)
    let (total, totalOverflow) = hourMinutes.addingReportingOverflow(minutes)

    guard !hourOverflow, !totalOverflow, total > 0 else {
        return .invalid
    }

    return .minutes(total)
}

func formatDuration(_ minutes: Int) -> String {
    let hours = minutes / 60
    let rest = minutes % 60

    switch (hours, rest) {
    case (0, _): return "\(rest) min"
    case (_, 0): return "\(hours) h"
    default: return "\(hours) h \(rest) min"
    }
}

func minutesLeft(until: Date, now: Date) -> Int {
    let minutes = (until.timeIntervalSince(now) / 60).rounded(.up)
    return minutes >= Double(Int.max) ? Int.max : max(1, Int(minutes))
}

func formatClock(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

func describe(_ state: EspressoState, now: Date) -> String {
    guard state.isOn else {
        return "Off"
    }

    let time = state.until.map { "\(formatDuration(minutesLeft(until: $0, now: now))) left" } ?? "until you turn it off"
    return "On, \(time)"
}
