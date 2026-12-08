import AppKit
import Foundation

let bundleId = "dev.mujdat.processes"

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let package = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let cache = home.appending(path: "Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/\(bundleId)")
    static let session = cache.appending(path: "session.json")
    static let sessionLock = cache.appending(path: "session.lock")
    static let snapshot = cache.appending(path: "snapshot.json")
    static let finishTrace = cache.appending(path: "finish.last")
    static let uiCache = package.appending(path: "cache")
    static let components = package.appending(path: "components")
    static let headerIcon = package.appending(path: "header-icon.tiff")

    static func ensure() {
        for directory in [cache, uiCache] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

struct CommandError: Error, CustomStringConvertible {
    let description: String
}

private func run(_ executable: String, _ arguments: [String]) -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice

    guard (try? process.run()) != nil else {
        return ""
    }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return String(decoding: data, as: UTF8.self)
}

private let commandTimeout: TimeInterval = 3

private func read(_ executable: String, _ arguments: [String]) throws -> String {
    let result = runCommand(executable, arguments, timeout: commandTimeout)
    let name = (executable as NSString).lastPathComponent

    if result.timedOut {
        throw CommandError(description: "\(name) didn't answer within \(Int(commandTimeout)) seconds, maybe because of an unresponsive network volume.")
    }

    guard result.status == 0 || result.status == 1 && result.output.isEmpty && name == "lsof" else {
        throw CommandError(description: "\(name) failed with exit status \(result.status).")
    }

    return result.output
}

struct Snapshot: Codable {
    var processes: [ProcessRecord] = []
    var listeners: [Listener] = []
    var folders: [Int32: String] = [:]
    var git: [String: GitInfo] = [:]
    var regularApps: Set<Int32> = []

    func record(_ pid: Int32) -> ProcessRecord? {
        processes.first { $0.pid == pid }
    }

    static func capture() throws -> Snapshot {
        var snapshot = Snapshot()
        snapshot.processes = parseProcessTable(
            try read("/bin/ps", ["-axww", "-o", "pid=,ppid=,pgid=,uid=,pcpu=,rss=,etime=,comm="]),
            arguments: try read("/bin/ps", ["-axww", "-o", "pid=,args="])
        )

        guard !snapshot.processes.isEmpty else {
            throw CommandError(description: "Couldn't read the process list: ps returned nothing.")
        }
        for index in snapshot.processes.indices {
            snapshot.processes[index].startTime = processStartTime(snapshot.processes[index].pid) ?? 0
        }

        snapshot.regularApps = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier))
        snapshot.listeners = parseListeners(try read("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pn"]))

        let pids = Set(snapshot.listeners.map(\.pid)).map(String.init).sorted()

        if !pids.isEmpty {
            snapshot.folders = parseWorkingFolders(try read("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pids.joined(separator: ","), "-F", "pn"]))
        }

        for folder in Set(snapshot.folders.values) {
            if let info = gitInfo(forFolder: folder) {
                snapshot.git[folder] = info
            }
        }

        return snapshot
    }

    static func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: Paths.snapshot) else {
            return nil
        }

        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Paths.snapshot, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.snapshot.path)
        }
    }
}

func processStartTime(_ pid: Int32) -> UInt64? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var request: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]

    guard sysctl(&request, 4, &info, &size, nil, 0) == 0, size > 0 else {
        return nil
    }

    let start = info.kp_proc.p_un.__p_starttime

    return UInt64(start.tv_sec) * 1_000_000 + UInt64(start.tv_usec)
}

func protectedPids() -> Set<Int32> {
    var pids: Set<Int32> = [getppid()]

    for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.runningwithcrayons.Alfred") {
        pids.insert(app.processIdentifier)
    }

    return pids
}

func send(_ signal: Int32, to pids: [Int32]) throws {
    var refusals: [String] = []

    for pid in pids where kill(pid, signal) != 0 {
        let reason = errno

        if reason != ESRCH {
            refusals.append("\(pid): \(String(cString: strerror(reason)))")
        }
    }

    if !refusals.isEmpty {
        throw CommandError(description: "macOS refused to signal \(refusals.joined(separator: "; ")). The process belongs to another user or macOS protects it.")
    }
}

func quitApp(_ pid: Int32) throws {
    guard let app = NSRunningApplication(processIdentifier: pid) else {
        try send(SIGTERM, to: [pid])
        return
    }

    if !app.terminate() {
        throw CommandError(description: "\(app.localizedName ?? "The app") didn't accept the quit request. Force Quit stops it immediately.")
    }
}

func forceQuitApp(_ group: ProcessGroup) throws {
    _ = NSRunningApplication(processIdentifier: group.mainPid)?.forceTerminate()
    try send(SIGKILL, to: group.pids)
}

func restartApp(_ group: ProcessGroup, startTime: UInt64) throws {
    guard let bundle = group.bundle else {
        throw CommandError(description: "\(group.title) isn't an app.")
    }

    try quitApp(group.mainPid)

    let waiter = Process()
    waiter.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    waiter.arguments = ["restart-wait", String(group.mainPid), String(startTime), bundle]
    try waiter.run()
}

private let restartTimeout: TimeInterval = 30
private let exitPollInterval: useconds_t = 50_000

func waitUntilGone(_ target: SignalTarget, timeout: TimeInterval, currentStartTime: (Int32) -> UInt64? = processStartTime) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)

    while currentStartTime(target.pid) == target.startTime {
        if Date() >= deadline {
            return false
        }

        usleep(exitPollInterval)
    }

    return true
}

func waitAndReopen(pid: Int32, startTime: UInt64, bundle: String) throws {
    guard waitUntilGone(SignalTarget(pid: pid, startTime: startTime), timeout: restartTimeout) else {
        throw CommandError(description: "\(appName(forBundle: bundle)) didn't quit within \(Int(restartTimeout)) seconds, so it wasn't reopened.")
    }

    let result = runCommand("/usr/bin/open", ["-a", bundle], timeout: 10)

    guard result.status == 0 else {
        throw CommandError(description: "\(appName(forBundle: bundle)) quit, but reopening it failed (open exited with \(result.status)).")
    }
}

func writeTextToPasteboard(_ text: String, concealed: Bool = false) -> Bool {
    NSPasteboard.general.clearContents()

    if concealed {
        NSPasteboard.general.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }

    return NSPasteboard.general.setString(text, forType: .string)
}

func revealInFinder(_ path: String) throws {
    guard FileManager.default.fileExists(atPath: path) else {
        throw CommandError(description: "\(path) doesn't exist anymore.")
    }

    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
}

func openURL(_ address: String) throws {
    guard let url = URL(string: address), NSWorkspace.shared.open(url) else {
        throw CommandError(description: "Couldn't open \(address).")
    }
}

private let rex = "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"

private struct RexSession: Decodable {
    let sessionId: String

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
    }
}

func rexSessionId(_ output: String) -> String? {
    try? JSONDecoder().decode(RexSession.self, from: Data(output.utf8)).sessionId
}

func openInRex(_ folder: String) throws {
    guard FileManager.default.isExecutableFile(atPath: rex) else {
        throw CommandError(description: "Rex isn't installed at \(rex).")
    }

    let output = run(rex, ["new", rexLabel(forFolder: folder), "-c", folder, "--json"])

    guard let sessionId = rexSessionId(output) else {
        throw CommandError(description: "Rex didn't open a session for \(folder).")
    }

    _ = run(rex, ["do", "session.select", "session_id=\(sessionId)"])
    _ = run("/usr/bin/open", ["-a", "Rex"])
}

struct Session: Codable {
    var view = ProcessView.processes
    var query = ""
    var selected = ""
    var sort = SortOrder.cpu
    var pending: [PendingStop] = []
    var updating = false
    var windowOpen = false
    var typedBeforeOpen = false
    var closedBeforeOpen = false
    var sortEchoes: [SortOrder] = []
    var category = ProcessCategory.apps
    var categoryEchoes: [ProcessCategory] = []
    var pages = 1

    static func load() -> Session {
        guard let data = try? Data(contentsOf: Paths.session) else {
            return Session()
        }

        return (try? JSONDecoder().decode(Session.self, from: data)) ?? Session()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Paths.session, options: .atomic)
        }
    }
}

extension Session {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        view = try container.decodeIfPresent(ProcessView.self, forKey: .view) ?? .processes
        query = try container.decodeIfPresent(String.self, forKey: .query) ?? ""
        selected = try container.decodeIfPresent(String.self, forKey: .selected) ?? ""
        sort = try container.decodeIfPresent(SortOrder.self, forKey: .sort) ?? .cpu
        pending = try container.decodeIfPresent([PendingStop].self, forKey: .pending) ?? []
        updating = try container.decodeIfPresent(Bool.self, forKey: .updating) ?? false
        windowOpen = try container.decodeIfPresent(Bool.self, forKey: .windowOpen) ?? false
        typedBeforeOpen = try container.decodeIfPresent(Bool.self, forKey: .typedBeforeOpen) ?? false
        closedBeforeOpen = try container.decodeIfPresent(Bool.self, forKey: .closedBeforeOpen) ?? false
        sortEchoes = try container.decodeIfPresent([SortOrder].self, forKey: .sortEchoes) ?? []
        category = try container.decodeIfPresent(ProcessCategory.self, forKey: .category) ?? .apps
        categoryEchoes = try container.decodeIfPresent([ProcessCategory].self, forKey: .categoryEchoes) ?? []
        pages = try container.decodeIfPresent(Int.self, forKey: .pages) ?? 1
    }

    mutating func open(view: ProcessView, keyword: String) {
        self.view = view
        query = keyword.isEmpty ? (typedBeforeOpen ? query : "") : keyword
        windowOpen = !closedBeforeOpen
        typedBeforeOpen = false
        closedBeforeOpen = false
        selected = ""
        pages = 1
        updating = true
        sortEchoes = []
        categoryEchoes = []
    }

    mutating func typed(_ text: String) -> Bool {
        if !windowOpen {
            typedBeforeOpen = true
        }

        guard text != query else {
            return false
        }

        query = text
        selected = ""
        pages = 1

        return true
    }

    mutating func closed() {
        closedBeforeOpen = !windowOpen
        windowOpen = false
        typedBeforeOpen = false
    }

    mutating func pick<Value: Cycling>(_ raw: String, _ value: WritableKeyPath<Session, Value>, echoes: WritableKeyPath<Session, [Value]>) -> Bool {
        let picked = pickedAfter(raw, current: self[keyPath: value], echoes: self[keyPath: echoes], pickerShown: view == .processes)
        self[keyPath: echoes] = picked.echoes

        guard let pickedValue = picked.value else {
            return false
        }

        self[keyPath: value] = pickedValue

        return true
    }
}

extension Snapshot {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        processes = try container.decodeIfPresent([ProcessRecord].self, forKey: .processes) ?? []
        listeners = try container.decodeIfPresent([Listener].self, forKey: .listeners) ?? []
        folders = try container.decodeIfPresent([Int32: String].self, forKey: .folders) ?? [:]
        git = try container.decodeIfPresent([String: GitInfo].self, forKey: .git) ?? [:]
        regularApps = try container.decodeIfPresent(Set<Int32>.self, forKey: .regularApps) ?? []
    }
}

struct CommandResult {
    let output: String
    let status: Int32
    let timedOut: Bool
}

private final class OutputBox: @unchecked Sendable {
    var data = Data()
}

func runCommand(_ executable: String, _ arguments: [String], timeout: TimeInterval) -> CommandResult {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice

    guard (try? process.run()) != nil else {
        return CommandResult(output: "", status: -1, timedOut: false)
    }

    let box = OutputBox()
    let done = DispatchSemaphore(value: 0)

    DispatchQueue.global().async {
        box.data = pipe.fileHandleForReading.readDataToEndOfFile()
        done.signal()
    }

    let deadline = Date().addingTimeInterval(timeout)

    while process.isRunning && Date() < deadline {
        usleep(5_000)
    }

    let timedOut = process.isRunning

    if timedOut {
        kill(process.processIdentifier, SIGKILL)
    }

    process.waitUntilExit()
    _ = done.wait(timeout: .now() + 1)

    return CommandResult(output: String(decoding: box.data, as: UTF8.self), status: process.terminationStatus, timedOut: timedOut)
}

private let largestSmallFile = 4096

func readSmallFile(_ url: URL, limit: Int = largestSmallFile) -> String? {
    readSmallData(url, limit: limit).map { String(decoding: $0, as: UTF8.self) }
}

func readSmallData(_ url: URL, limit: Int) -> Data? {
    let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)

    guard descriptor >= 0 else {
        return nil
    }

    defer {
        close(descriptor)
    }

    var status = stat()

    guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_size <= limit else {
        return nil
    }

    var buffer = [UInt8](repeating: 0, count: Int(status.st_size))
    let count = read(descriptor, &buffer, buffer.count)

    return count < 0 ? nil : Data(buffer.prefix(count))
}

private let largestInfoPlist = 512 * 1024

func bundleInfo(_ bundle: String) -> [String: Any]? {
    guard let data = readSmallData(URL(fileURLWithPath: bundle).appending(path: "Contents/Info.plist"), limit: largestInfoPlist) else {
        return nil
    }

    return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
}

func browserURL(for port: Int?) -> String? {
    port.map { "http://localhost:\($0)" }
}

func appendTrace(_ line: String, to url: URL) {
    let data = Data((line + "\n").utf8)

    guard let handle = try? FileHandle(forWritingTo: url) else {
        try? data.write(to: url, options: .atomic)
        return
    }

    handle.seekToEndOfFile()
    handle.write(data)
    try? handle.close()
}

func rexLabel(forFolder folder: String) -> String {
    let label = String((folder as NSString).lastPathComponent.drop { $0 == "-" })

    return label.isEmpty ? "project" : label
}

func movedIndex(in isDivider: [Bool], from current: Int?, step: Int) -> Int? {
    guard !isDivider.isEmpty else {
        return nil
    }

    var index = current.map { $0 + step } ?? (step > 0 ? 0 : isDivider.count - 1)

    while isDivider.indices.contains(index) && isDivider[index] {
        index += step
    }

    return isDivider.indices.contains(index) ? index : current
}

var processLimit: Int {
    let workflow = Paths.package.deletingLastPathComponent()

    return parseLimit(userConfigurationValue("process_limit", saved: workflow.appending(path: "prefs.plist"), workflowInfo: workflow.appending(path: "info.plist")))
}


protocol Cycling: RawRepresentable, Equatable where RawValue == String {
    var next: Self { get }
}

struct Picked<Value: Cycling>: Equatable {
    let value: Value?
    let echoes: [Value]
}

func pickedAfter<Value: Cycling>(_ raw: String, current: Value, echoes: [Value], pickerShown: Bool) -> Picked<Value> {
    if raw == "next" {
        return Picked(value: current.next, echoes: pickerShown ? echoes + [current.next] : echoes)
    }

    guard let picked = Value(rawValue: pickerValue(raw)) else {
        return Picked(value: nil, echoes: echoes)
    }

    if let echo = echoes.firstIndex(of: picked) {
        var remaining = echoes
        remaining.remove(at: echo)

        return Picked(value: nil, echoes: remaining)
    }

    return Picked(value: picked == current ? nil : picked, echoes: echoes)
}

private let defaultProcessLimit = 15

func parseLimit(_ raw: Any?) -> Int {
    switch raw {
    case let number as NSNumber: return max(0, number.intValue)
    case let text as String: return Int(text.trimmingCharacters(in: .whitespaces)).map { max(0, $0) } ?? defaultProcessLimit
    default: return defaultProcessLimit
    }
}

func pickerValue(_ raw: String) -> String {
    guard let data = raw.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? JSON,
          let value = object["value"] as? String
    else {
        return raw
    }

    return value
}
