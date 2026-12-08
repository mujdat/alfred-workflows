import Foundation

struct ProcessRecord: Codable, Equatable {
    let pid: Int32
    let ppid: Int32
    let uid: UInt32
    let cpu: Double
    let memoryKB: Int
    let elapsed: String
    let executable: String
    let arguments: String
    var pgid: Int32 = 0
    var startTime: UInt64 = 0

    var name: String { (executable as NSString).lastPathComponent }
}

private func splitFields(_ line: Substring, count: Int) -> (fields: [Substring], rest: String)? {
    var fields: [Substring] = []
    var remainder = line.drop { $0 == " " }

    while fields.count < count {
        guard let space = remainder.firstIndex(of: " ") else {
            return nil
        }

        fields.append(remainder[..<space])
        remainder = remainder[space...].drop { $0 == " " }
    }

    return (fields, String(remainder))
}

func parseProcessTable(_ table: String, arguments: String) -> [ProcessRecord] {
    var argumentsByPid: [Int32: String] = [:]

    for line in arguments.split(separator: "\n") {
        if let (fields, rest) = splitFields(line, count: 1), let pid = Int32(fields[0]) {
            argumentsByPid[pid] = rest
        }
    }

    var records: [ProcessRecord] = []

    for line in table.split(separator: "\n") {
        guard let (fields, executable) = splitFields(line, count: 7),
              let pid = Int32(fields[0]), let ppid = Int32(fields[1]), let pgid = Int32(fields[2]), let uid = UInt32(fields[3]),
              let cpu = Double(fields[4].replacingOccurrences(of: ",", with: ".")), let memory = Int(fields[5]),
              !executable.isEmpty
        else {
            continue
        }

        records.append(ProcessRecord(
            pid: pid, ppid: ppid, uid: uid, cpu: cpu, memoryKB: memory, elapsed: String(fields[6]),
            executable: executable, arguments: argumentsByPid[pid] ?? executable, pgid: pgid
        ))
    }

    return records
}

func appBundle(forExecutable executable: String) -> String? {
    guard let range = executable.range(of: ".app/") else {
        return executable.hasSuffix(".app") ? executable : nil
    }

    return String(executable[..<range.lowerBound]) + ".app"
}

func appName(forBundle bundle: String) -> String {
    ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
}

enum ProcessKind: String, Codable {
    case app
    case server
    case daemon
    case tool
}

enum ProcessCategory: String, Codable, CaseIterable, Cycling {
    case all
    case apps
    case system
    case other

    var next: ProcessCategory {
        switch self {
        case .all: .apps
        case .apps: .system
        case .system: .other
        case .other: .all
        }
    }

    func count(_ number: Int) -> String {
        let process = number == 1 ? "process" : "processes"

        switch self {
        case .apps: return "\(number) \(number == 1 ? "app" : "apps")"
        case .other: return "\(number) other \(process)"
        case .system: return "\(number) system \(process)"
        case .all: return "\(number) \(process)"
        }
    }
}

private let systemPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"]

func isSystemPath(_ path: String) -> Bool {
    !path.hasPrefix("/usr/local/") && systemPrefixes.contains { path.hasPrefix($0) }
}

func processCategory(bundle: String?, executable: String, isRegularApp: Bool) -> ProcessCategory {
    if let bundle, isRegularApp || !isSystemPath(bundle) {
        return .apps
    }

    return isSystemPath(executable) ? .system : .other
}

struct ProcessGroup: Codable, Equatable {
    let id: String
    let title: String
    let kind: ProcessKind
    let bundle: String?
    let mainPid: Int32
    let pids: [Int32]
    let cpu: Double
    let memoryKB: Int
}

func groupProcesses(_ records: [ProcessRecord], uid: UInt32, listeningPids: Set<Int32>) -> [ProcessGroup] {
    var byBundle: [String: [ProcessRecord]] = [:]
    var bundleOrder: [String] = []
    var groups: [ProcessGroup] = []

    for record in records where record.uid == uid {
        guard let bundle = appBundle(forExecutable: record.executable) else {
            let kind: ProcessKind = listeningPids.contains(record.pid) ? .server : record.ppid == 1 ? .daemon : .tool

            groups.append(ProcessGroup(
                id: "pid:\(record.pid)", title: record.name, kind: kind, bundle: nil, mainPid: record.pid,
                pids: [record.pid], cpu: record.cpu, memoryKB: record.memoryKB
            ))
            continue
        }

        if byBundle[bundle] == nil {
            bundleOrder.append(bundle)
        }

        byBundle[bundle, default: []].append(record)
    }

    for bundle in bundleOrder {
        let members = byBundle[bundle] ?? []
        let pids = Set(members.map(\.pid))
        let main = members.first { ($0.executable as NSString).deletingLastPathComponent == bundle + "/Contents/MacOS" }
            ?? members.first { !pids.contains($0.ppid) } ?? members[0]
        var cpu = 0.0
        var memory = 0

        for member in members {
            cpu += member.cpu
            memory += member.memoryKB
        }

        groups.append(ProcessGroup(
            id: "app:\(bundle)", title: appName(forBundle: bundle), kind: .app, bundle: bundle, mainPid: main.pid,
            pids: members.map(\.pid).sorted(), cpu: cpu, memoryKB: memory
        ))
    }

    return groups
}

func descendants(of pid: Int32, in records: [ProcessRecord]) -> [Int32] {
    var children: [Int32: [Int32]] = [:]

    for record in records {
        children[record.ppid, default: []].append(record.pid)
    }

    var result: [Int32] = []
    var queue = children[pid] ?? []

    while !queue.isEmpty {
        let next = queue.removeFirst()
        result.append(next)
        queue += children[next] ?? []
    }

    return result
}

private let shells: Set<String> = ["zsh", "bash", "sh", "fish", "login", "tmux", "screen", "-zsh", "-bash", "-sh", "-fish"]

let agentNames: Set<String> = ["claude", "codex", "cursor-agent", "gemini"]

func killRoot(for pid: Int32, in records: [ProcessRecord]) -> Int32 {
    var byPid: [Int32: ProcessRecord] = [:]
    var childCount: [Int32: Int] = [:]

    for record in records {
        byPid[record.pid] = record
        childCount[record.ppid, default: 0] += 1
    }

    var current = pid

    while let record = byPid[current], let parent = byPid[record.ppid], parent.pid > 1,
          !shells.contains(parent.name), !agentNames.contains(parent.name), appBundle(forExecutable: parent.executable) == nil,
          childCount[parent.pid] == 1, parent.uid == record.uid,
          parent.pgid == 0 || record.pgid == 0 || parent.pgid == record.pgid {
        current = parent.pid
    }

    return current
}

func portKillTargets(for pid: Int32, in records: [ProcessRecord], isProtected: (ProcessRecord) -> Bool) -> [Int32] {
    let root = killRoot(for: pid, in: records)
    var byPid: [Int32: ProcessRecord] = [:]

    for record in records {
        byPid[record.pid] = record
    }

    return ([root] + descendants(of: root, in: records)).filter { pid in byPid[pid].map { !isProtected($0) } ?? false }
}

func forceQuitTargets(_ group: ProcessGroup, isProtected: (Int32) -> Bool) -> [Int32] {
    group.pids.filter { !isProtected($0) }
}

private let loginWindow = "/System/Library/CoreServices/loginwindow.app/"

func isProtected(_ record: ProcessRecord, ownPid: Int32, protectedPids: Set<Int32>) -> Bool {
    record.pid <= 1 || record.pid == ownPid || protectedPids.contains(record.pid) || record.executable.hasPrefix(loginWindow)
}

func needsQuitConfirmation(_ record: ProcessRecord) -> Bool {
    record.executable.hasPrefix("/System/")
}

struct SignalTarget: Equatable {
    let pid: Int32
    let startTime: UInt64
}

func encodeTargets(_ targets: [SignalTarget]) -> String {
    targets.map { "\($0.pid)@\($0.startTime)" }.joined(separator: ",")
}

func decodeTargets(_ text: String) -> [SignalTarget] {
    text.split(separator: ",").compactMap { item in
        let parts = item.split(separator: "@")

        guard parts.count == 2, let pid = Int32(parts[0]), let start = UInt64(parts[1]) else {
            return nil
        }

        return SignalTarget(pid: pid, startTime: start)
    }
}

func verifiedPids(_ targets: [SignalTarget], currentStartTime: (Int32) -> UInt64?) -> [Int32] {
    targets.filter { currentStartTime($0.pid) == $0.startTime }.map(\.pid)
}

func shortCommand(_ arguments: String) -> String {
    arguments.split(separator: " ").map { $0.contains("/") ? Substring(($0 as NSString).lastPathComponent) : $0 }.joined(separator: " ")
}

func formatRunningTime(_ elapsed: String) -> String {
    let dayParts = elapsed.split(separator: "-")
    let days = dayParts.count == 2 ? Int(dayParts[0]) ?? 0 : 0
    let clock = (dayParts.last ?? "").split(separator: ":").compactMap { Int($0) }
    let seconds = clock.last ?? 0
    let minutes = clock.count >= 2 ? clock[clock.count - 2] : 0
    let hours = clock.count >= 3 ? clock[clock.count - 3] : 0

    if days > 0 {
        return "\(days) d \(hours) h"
    }

    if hours > 0 {
        return "\(hours) h \(minutes) min"
    }

    return minutes > 0 ? "\(minutes) min" : "\(seconds) s"
}

func hasOwnIcon(_ info: [String: Any]?) -> Bool {
    guard let info else {
        return false
    }

    return info["CFBundleIconFile"] != nil || info["CFBundleIconName"] != nil || info["CFBundleIcons"] != nil
}

func iconlessSymbol(forBundle bundle: String) -> String {
    bundle.hasPrefix("/System/") ? "apple.logo" : "app.dashed"
}

struct PendingStop: Codable, Equatable {
    let pid: Int32
    let startTime: UInt64
    let since: Date
}

enum StopState {
    case none
    case stopping
    case stillRunning
}

let stopGrace: TimeInterval = 3

func stopState(of record: ProcessRecord, pending: [PendingStop], now: Date) -> StopState {
    guard let stop = pending.first(where: { $0.pid == record.pid && $0.startTime == record.startTime }) else {
        return .none
    }

    return now.timeIntervalSince(stop.since) < stopGrace ? .stopping : .stillRunning
}

func prunePending(_ pending: [PendingStop], in records: [ProcessRecord]) -> [PendingStop] {
    pending.filter { stop in records.contains { $0.pid == stop.pid && $0.startTime == stop.startTime } }
}

let pendingExpiry: TimeInterval = 30

func addingStops(_ existing: [PendingStop], _ new: [PendingStop]) -> [PendingStop] {
    existing.filter { old in !new.contains { $0.pid == old.pid && $0.startTime == old.startTime } } + new
}

func prunePending(_ pending: [PendingStop], in records: [ProcessRecord], now: Date) -> [PendingStop] {
    prunePending(pending, in: records).filter { now.timeIntervalSince($0.since) < pendingExpiry }
}
