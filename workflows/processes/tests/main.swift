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

let table = """
    1     0         1 0   0,3  12000 12-01:02:03 /sbin/launchd
  500     1     500 501   2.5 204800 02-03:04:05 /Applications/Brave Browser.app/Contents/MacOS/Brave Browser
  510   500     510 501  10.0 512000    03:04:05 /Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/1/Helpers/Brave Browser Helper (Renderer).app/Contents/MacOS/Brave Browser Helper (Renderer)
  600     1     600 501   0.0   4096       04:05 /usr/libexec/rapportd
  700   650     700 501   0.0   2048       00:09 /bin/zsh
  710   700     710 501   0.1  30000       00:09 /opt/homebrew/bin/pnpm
  720   710     710 501  12.5  90000       00:08 /opt/homebrew/bin/node
  800     1       800 0   1.0   8000 12-01:02:03 /usr/sbin/syslogd
"""
let arguments = """
  500 /Applications/Brave Browser.app/Contents/MacOS/Brave Browser --flag
  720 node /Users/me/Developer/app/node_modules/.bin/../nuxt/bin/nuxt.mjs dev --port 3000
"""

let records = parseProcessTable(table, arguments: arguments)

func record(_ pid: Int32) -> ProcessRecord {
    records.first { $0.pid == pid }!
}
expect(records.map(\.pid), [1, 500, 510, 600, 700, 710, 720, 800], "reads every row of the process table")
expect(record(510).executable, "/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/1/Helpers/Brave Browser Helper (Renderer).app/Contents/MacOS/Brave Browser Helper (Renderer)", "keeps spaces in executable paths")
expect(record(1).cpu, 0.3, "reads a decimal comma as a decimal point")
expect(record(720).arguments, "node /Users/me/Developer/app/node_modules/.bin/../nuxt/bin/nuxt.mjs dev --port 3000", "attaches each process's arguments")
expect(record(600).arguments, "/usr/libexec/rapportd", "falls back to the executable without arguments")
expect(record(500).elapsed, "02-03:04:05", "reads how long a process has been running")

expect(formatRunningTime("02-03:04:05"), "2 d 3 h", "shows days and hours for a process running for days")
expect(formatRunningTime("03:04:05"), "3 h 4 min", "shows hours and minutes for a process running for hours")
expect(formatRunningTime("04:05"), "4 min", "shows minutes for a process running for minutes")
expect(formatRunningTime("00:09"), "9 s", "shows seconds for a process that just started")

expect(appBundle(forExecutable: record(510).executable), "/Applications/Brave Browser.app", "counts a helper inside an app as the outermost app")
expect(appBundle(forExecutable: "/opt/homebrew/bin/node"), nil, "finds no app for a command-line tool")

let groups = groupProcesses(records, uid: 501, listeningPids: [720])
expect(groups.contains { $0.title == "syslogd" || $0.title == "launchd" }, false, "lists only your own processes")
expect(groups.map(\.title), ["rapportd", "zsh", "pnpm", "node", "Brave Browser"], "lists loose processes first and apps after them")
expect(groups.last?.pids, [500, 510], "folds an app's helpers into the app")
expect(groups.last?.mainPid, 500, "picks the app's own process as its main process")
expect(groups.last?.memoryKB, 716_800, "adds up the app's memory")
expect(groups.last?.cpu, 12.5, "adds up the app's CPU")
expect(groups.map(\.kind), [.daemon, .tool, .tool, .server, .app], "classifies daemons, tools, servers and apps")

expect(descendants(of: 700, in: records), [710, 720], "finds a process's whole subtree")
expect(killRoot(for: 720, in: records), 710, "climbs from the listener to the runner but stops below the shell")

let agent = records + [ProcessRecord(pid: 730, ppid: 710, uid: 501, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: "/opt/homebrew/bin/node", arguments: "node mcp-server")]
expect(killRoot(for: 720, in: agent), 720, "doesn't climb into a parent that runs other processes too")

func process(_ pid: Int32, parent: Int32, group: Int32 = 0, uid: UInt32 = 501, _ executable: String, start: UInt64 = 0) -> ProcessRecord {
    ProcessRecord(pid: pid, ppid: parent, uid: uid, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: executable, arguments: executable, pgid: group, startTime: start)
}

expect(isProtected(record(1), ownPid: 999, protectedPids: []), true, "protects launchd")
expect(isProtected(process(50, parent: 1, "/Applications/Alfred 6.app/Contents/MacOS/Alfred"), ownPid: 999, protectedPids: [50]), true, "protects Alfred by its running app, not its path")
expect(isProtected(process(51, parent: 1, "/Users/me/x/Alfred.app/Contents/MacOS/m"), ownPid: 999, protectedPids: [50]), false, "doesn't protect a lookalike named Alfred")
expect(isProtected(record(720), ownPid: 720, protectedPids: []), true, "protects its own helper process")
expect(isProtected(record(720), ownPid: 999, protectedPids: []), false, "lets a dev server be killed")
expect(isProtected(process(176, parent: 1, "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"), ownPid: 999, protectedPids: []), true, "protects loginwindow, which ends the login session")
expect(needsQuitConfirmation(process(60, parent: 1, "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock")), true, "asks before quitting a macOS component")
expect(needsQuitConfirmation(record(500)), false, "quits a regular app without asking")

expect(shortCommand("node /Users/me/app/node_modules/.bin/../nuxt/bin/nuxt.mjs dev --port 3000"), "node nuxt.mjs dev --port 3000", "shortens paths in a command to their last part")

let lsof = """
p432
cControlCe
f9
n*:7000
f10
n*:7000
p8972
cnode
f16
n[::1]:3000
f17
n127.0.0.1:3000
p24888
cnode
f26
n*:3967
"""
expect(parseListeners(lsof), [
    Listener(pid: 432, port: 7000, addresses: ["*"]),
    Listener(pid: 8972, port: 3000, addresses: ["[::1]", "127.0.0.1"]),
    Listener(pid: 24888, port: 3967, addresses: ["*"]),
], "merges the IPv4 and IPv6 sockets of a port")
expect(parseWorkingFolders("p8972\nfcwd\nn/Users/me/app/frontend\np432\nfcwd\nn/\n"), [8972: "/Users/me/app/frontend", 432: "/"], "reads each process's working folder")

let gitRoot = FileManager.default.temporaryDirectory.appending(path: "processes-\(UUID().uuidString)")
let repo = gitRoot.appending(path: "opengeno")
let worktree = gitRoot.appending(path: "opengeno-login")
try! FileManager.default.createDirectory(at: repo.appending(path: ".git/worktrees/login"), withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: repo.appending(path: "apps/frontend"), withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: worktree.appending(path: "apps/frontend"), withIntermediateDirectories: true)
try! "ref: refs/heads/main\n".write(to: repo.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
try! "ref: refs/heads/feature/login\n".write(to: repo.appending(path: ".git/worktrees/login/HEAD"), atomically: true, encoding: .utf8)
try! "gitdir: \(repo.path)/.git/worktrees/login\n".write(to: worktree.appending(path: ".git"), atomically: true, encoding: .utf8)

let mainInfo = gitInfo(forFolder: repo.appending(path: "apps/frontend").path)
expect(mainInfo?.branch, "main", "reads the branch of the repository a folder is in")
expect(projectLabel(folder: repo.appending(path: "apps/frontend").path, git: mainInfo), "opengeno/apps/frontend", "labels a project by its repository and the path inside it")
let worktreeInfo = gitInfo(forFolder: worktree.appending(path: "apps/frontend").path)
expect(worktreeInfo?.branch, "feature/login", "reads a worktree's own branch")
expect(projectLabel(folder: worktree.appending(path: "apps/frontend").path, git: worktreeInfo), "opengeno-login/apps/frontend", "tells a worktree apart by its folder")
let detached = gitRoot.appending(path: "detached")
try! FileManager.default.createDirectory(at: detached.appending(path: ".git"), withIntermediateDirectories: true)
try! "4f2c9a1b8e7d6c5b4a39281706f5e4d3c2b1a090\n".write(to: detached.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
expect(gitInfo(forFolder: detached.path)?.branch, "4f2c9a1", "shows a short commit for a detached HEAD")
expect(gitInfo(forFolder: "/"), nil, "finds no repository outside one")
try? FileManager.default.removeItem(at: gitRoot)

expect(isDevServer(folder: "/Users/me/Developer/app", executable: "/opt/homebrew/bin/node", home: "/Users/me"), true, "treats a process started in a project folder as a dev server")
expect(isDevServer(folder: "/", executable: "/usr/libexec/rapportd", home: "/Users/me"), false, "treats a process running from / as a system listener")
expect(isDevServer(folder: "/Users/me", executable: "/opt/homebrew/bin/node", home: "/Users/me"), false, "treats a process running from the home folder as a system listener")
expect(isDevServer(folder: "/Users/me/Developer/app", executable: "/Applications/Rex.app/Contents/MacOS/Rex", home: "/Users/me"), false, "never counts an app as a dev server")
expect(isDevServer(folder: "/Users/me/Developer/app", executable: "/Users/me/.local/bin/claude", home: "/Users/me"), false, "doesn't count a coding agent's internal port as a dev server")

var orphanSnapshot = Snapshot()
orphanSnapshot.processes = [
    ProcessRecord(pid: 91442, ppid: 1, uid: 501, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: "/usr/local/bin/node", arguments: "node nuxi.mjs _dev"),
    ProcessRecord(pid: 720, ppid: 710, uid: 501, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: "/usr/local/bin/node", arguments: "node nuxt.mjs dev"),
]
orphanSnapshot.listeners = [Listener(pid: 91442, port: 50169, addresses: ["*"]), Listener(pid: 720, port: 3000, addresses: ["*"])]
orphanSnapshot.folders = [91442: "/Users/me/Developer/shop", 720: "/Users/me/Developer/app"]
let orphanRows = portRows(orphanSnapshot, session: Session(), home: "/Users/me")
expect(orphanRows.first { $0.pid == 91442 }?.subtitle, "Developer/shop, orphaned", "marks a dev server whose parent has exited as orphaned")
expect(orphanRows.first { $0.pid == 720 }?.subtitle, "Developer/app", "doesn't mark a dev server whose runner still runs")

expect(hasOwnIcon(["CFBundleIconFile": "app.icns"]), true, "treats an app with an icon file as having an icon")
expect(hasOwnIcon(["CFBundleIconName": "AppIcon"]), true, "treats an app with an asset-catalog icon as having an icon")
expect(hasOwnIcon(["CFBundleIcons": ["CFBundlePrimaryIcon": [:]]]), true, "treats an app with icon dictionaries as having an icon")
expect(hasOwnIcon(["CFBundleName": "WindowManager"]), false, "treats an app without icon keys as iconless, like WindowManager")
expect(hasOwnIcon(nil), false, "treats an unreadable Info.plist as iconless")
expect(iconlessSymbol(forBundle: "/System/Library/CoreServices/WindowManager.app"), "apple.logo", "marks an iconless macOS component with the Apple logo")
expect(iconlessSymbol(forBundle: "/Applications/Tool.app"), "app.dashed", "marks another iconless app with a dashed app outline")

let oneApp = [
    process(38401, parent: 38360, "/Applications/1Password.app/Contents/Library/LoginItems/1Password Browser Helper.app/Contents/MacOS/1Password-BrowserSupport"),
    process(65066, parent: 1, "/Applications/1Password.app/Contents/MacOS/1Password"),
    process(65079, parent: 65066, "/Applications/1Password.app/Contents/Frameworks/1Password Helper.app/Contents/MacOS/1Password Helper"),
]
expect(groupProcesses(oneApp, uid: 501, listeningPids: []).first?.mainPid, 65066, "picks the app's own executable as its main process, not a login-item helper with a lower PID")

let agentTree = [
    process(38660, parent: 700, "/Users/me/.local/bin/claude"),
    process(38705, parent: 38660, "/opt/homebrew/bin/npm"),
    process(38710, parent: 38705, "/opt/homebrew/bin/node"),
]
expect(killRoot(for: 38710, in: agentTree), 38705, "never climbs into a coding agent")

let jobTree = [
    process(800, parent: 1, group: 800, "/opt/homebrew/bin/nu"),
    process(810, parent: 800, group: 810, "/opt/homebrew/bin/pnpm"),
    process(820, parent: 810, group: 810, "/opt/homebrew/bin/node"),
]
expect(killRoot(for: 820, in: jobTree), 810, "stops where the process group changes, so an unknown shell is never climbed into")

let serverTree = [
    process(700, parent: 650, "/bin/zsh"),
    process(710, parent: 700, "/opt/homebrew/bin/pnpm"),
    process(720, parent: 710, "/opt/homebrew/bin/node"),
    process(730, parent: 720, "/opt/homebrew/bin/esbuild"),
]
expect(portKillTargets(for: 720, in: serverTree, isProtected: { _ in false }), [710, 720, 730], "frees a port by stopping the runner and everything it started")
expect(portKillTargets(for: 720, in: serverTree, isProtected: { $0.pid == 730 }), [710, 720], "never signals a protected process in the tree")

let appGroup = ProcessGroup(id: "app:/Applications/X.app", title: "X", kind: .app, bundle: "/Applications/X.app", mainPid: 500, pids: [500, 510, 520], cpu: 0, memoryKB: 0)
expect(forceQuitTargets(appGroup, isProtected: { $0 == 520 }), [500, 510], "force-quits an app's processes except protected ones")

let targets = [SignalTarget(pid: 710, startTime: 111), SignalTarget(pid: 720, startTime: 222)]
expect(decodeTargets(encodeTargets(targets)), targets, "carries the confirmed processes through the confirm sheet unchanged")
expect(verifiedPids(targets, currentStartTime: { $0 == 710 ? 111 : 999 }), [710], "skips a process whose PID now belongs to a different process")
expect(verifiedPids(targets, currentStartTime: { _ in nil }), [], "skips processes that have exited")

let slow = runCommand("/bin/sleep", ["5"], timeout: 0.3)
expect(slow.timedOut, true, "gives up on a command that hangs")
expect(runCommand("/bin/echo", ["hi"], timeout: 2).output, "hi\n", "returns a command's output")
expect(runCommand("/usr/bin/false", [], timeout: 2).status, 1, "returns a command's exit status")

let unsafe = FileManager.default.temporaryDirectory.appending(path: "processes-unsafe-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: unsafe, withIntermediateDirectories: true)
mkfifo(unsafe.appending(path: "fifo").path, 0o600)
try! FileManager.default.createSymbolicLink(atPath: unsafe.appending(path: "zero").path, withDestinationPath: "/dev/zero")
try! String(repeating: "x", count: 10_000).write(to: unsafe.appending(path: "big"), atomically: true, encoding: .utf8)
try! "ref: refs/heads/main\n".write(to: unsafe.appending(path: "HEAD"), atomically: true, encoding: .utf8)
expect(readSmallFile(unsafe.appending(path: "fifo")), nil, "doesn't read a FIFO, which would block forever")
expect(readSmallFile(unsafe.appending(path: "zero")), nil, "doesn't follow a symlink to a device")
expect(readSmallFile(unsafe.appending(path: "big")), nil, "doesn't read a file larger than a git HEAD can be")
expect(readSmallFile(unsafe.appending(path: "HEAD")), "ref: refs/heads/main\n", "reads a small regular file")
try? FileManager.default.removeItem(at: unsafe)

let tmpRepo = FileManager.default.temporaryDirectory.appending(path: "processes-tmp-\(UUID().uuidString)")
try! FileManager.default.createDirectory(at: tmpRepo.appending(path: ".git"), withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: tmpRepo.appending(path: "apps/web"), withIntermediateDirectories: true)
try! "ref: refs/heads/main\n".write(to: tmpRepo.appending(path: ".git/HEAD"), atomically: true, encoding: .utf8)
let privateFolder = "/private" + tmpRepo.appending(path: "apps/web").path
expect(projectLabel(folder: privateFolder, git: gitInfo(forFolder: privateFolder)), tmpRepo.lastPathComponent + "/apps/web", "keeps the path inside the repository for folders under /private")
try? FileManager.default.removeItem(at: tmpRepo)

expect(browserURL(for: 3000), "http://localhost:3000", "opens a port in the browser")
expect(browserURL(for: nil), nil, "has nothing to open for a process without a port")

var noDevSnapshot = Snapshot()
noDevSnapshot.processes = [ProcessRecord(pid: 432, ppid: 1, uid: 501, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: "/usr/libexec/rapportd", arguments: "rapportd")]
noDevSnapshot.listeners = [Listener(pid: 432, port: 7000, addresses: ["*"])]
noDevSnapshot.folders = [432: "/"]
expect(portRows(noDevSnapshot, session: Session(), home: "/Users/me").map(\.id), ["port:432:7000"], "shows no divider when there are no dev servers")


do {
    try send(0, to: [1, 999_999])
    expect("no error", "an error", "reports a refused signal")
} catch {
    expect("\(error)".contains("Operation not permitted"), true, "reports why each refused signal failed, not the error of a later process")
}

let trace = FileManager.default.temporaryDirectory.appending(path: "processes-trace-\(UUID().uuidString)")
appendTrace("first", to: trace)
appendTrace("second", to: trace)
expect(try? String(contentsOf: trace, encoding: .utf8), "first\nsecond\n", "appends to the trace instead of replacing it")
try? FileManager.default.removeItem(at: trace)

expect(rexLabel(forFolder: "/Users/me/Developer/--server=evil:7000"), "server=evil:7000", "strips leading dashes so a folder name can't pass as a Rex option")
expect(rexLabel(forFolder: "/Users/me/---"), "project", "falls back to a fixed label when nothing is left")

let rexNewOutput = """
{
  "session_id": "session:01a20daa-3c75-74c2-8592-98c8d633dc6e",
  "initial_windows": [
    {"window_id": "window:7f3e", "label": "shop"}
  ]
}
"""
expect(rexSessionId(rexNewOutput), "session:01a20daa-3c75-74c2-8592-98c8d633dc6e", "reads the new session's id from rex new --json")
expect(rexSessionId(#"{"initial_windows": [{"session_id": "session:nested"}], "session_id": "session:real"}"#), "session:real", "takes the top-level session_id even when a nested one comes first")
expect(rexSessionId(#"{"session_id": "session:a\"b"}"#), #"session:a"b"#, "reads an id with an escaped quote in full")
expect(rexSessionId(#"{"initial_windows": [{"session_id": "session:nested"}]}"#), nil, "ignores a session_id nested below the top level")
expect(rexSessionId("Error: no server"), nil, "finds no session in output that isn't JSON")

let quitAt = Date(timeIntervalSinceReferenceDate: 800_000_000)
let quitting = process(900, parent: 1, "/opt/homebrew/bin/node", start: 42)
let pending = [PendingStop(pid: 900, startTime: 42, since: quitAt)]
expect(stopState(of: quitting, pending: pending, now: quitAt.addingTimeInterval(1)), .stopping, "hides a process right after it was asked to stop")
expect(stopState(of: quitting, pending: pending, now: quitAt.addingTimeInterval(4)), .stillRunning, "marks a process still running once the grace period is over")
expect(stopState(of: process(900, parent: 1, "/opt/homebrew/bin/node", start: 43), pending: pending, now: quitAt), .none, "doesn't hide a new process that reuses the PID")
expect(prunePending(pending, in: []), [], "forgets a stop once the process is gone")
expect(prunePending(pending, in: [quitting]), pending, "keeps a stop while the process still runs")

let restarting = SignalTarget(pid: 900, startTime: 42)
expect(waitUntilGone(restarting, timeout: 5, currentStartTime: { _ in nil }), true, "stops waiting once the quitting app has exited")
expect(waitUntilGone(restarting, timeout: 5, currentStartTime: { _ in 43 }), true, "stops waiting once the app's PID belongs to another process")
expect(waitUntilGone(restarting, timeout: 0.2, currentStartTime: { _ in 42 }), false, "gives up when the app is still running at the timeout")

let shortLived = Process()
shortLived.executableURL = URL(fileURLWithPath: "/bin/sleep")
shortLived.arguments = ["0.3"]
try! shortLived.run()
let shortLivedTarget = SignalTarget(pid: shortLived.processIdentifier, startTime: processStartTime(shortLived.processIdentifier)!)
let waitStarted = Date()
let shortLivedGone = waitUntilGone(shortLivedTarget, timeout: 5)
let shortLivedWait = Date().timeIntervalSince(waitStarted)
expect(shortLivedGone, true, "sees a real process exit")
expect(shortLivedWait >= 0.2, true, "keeps waiting while a real process still runs")
expect(shortLivedWait < 2, true, "returns soon after a real process exits, not at the timeout")

func allSession() -> Session {
    var session = Session()
    session.category = .all

    return session
}

var stopSnapshot = Snapshot()
stopSnapshot.processes = [quitting, process(901, parent: 1, "/opt/homebrew/bin/deno", start: 7)]
var stopSession = allSession()
stopSession.pending = pending
expect(processRows(stopSnapshot, session: stopSession, uid: 501, now: quitAt.addingTimeInterval(1)).map(\.pid), [901], "leaves a stopping process out of the list")
expect(processRows(stopSnapshot, session: stopSession, uid: 501, now: quitAt.addingTimeInterval(4)).first { $0.pid == 900 }?.subtitle.hasSuffix("still running"), true, "brings a process back marked when it didn't stop")

var sortSnapshot = Snapshot()
sortSnapshot.processes = [
    ProcessRecord(pid: 11, ppid: 1, uid: 501, cpu: 5, memoryKB: 900, elapsed: "00:01", executable: "/bin/zeta", arguments: "zeta"),
    ProcessRecord(pid: 12, ppid: 1, uid: 501, cpu: 50, memoryKB: 100, elapsed: "00:01", executable: "/bin/Alpha", arguments: "Alpha"),
    ProcessRecord(pid: 13, ppid: 1, uid: 501, cpu: 1, memoryKB: 5000, elapsed: "00:01", executable: "/bin/beta", arguments: "beta"),
]
var byName = allSession()
byName.sort = .name
expect(processRows(sortSnapshot, session: byName, uid: 501).map(\.title), ["Alpha", "beta", "zeta"], "sorts by name, ignoring case")
var shellSnapshot = sortSnapshot
shellSnapshot.processes.append(ProcessRecord(pid: 14, ppid: 1, uid: 501, cpu: 0, memoryKB: 1, elapsed: "00:01", executable: "-zsh", arguments: "-zsh"))
expect(processRows(shellSnapshot, session: byName, uid: 501).map(\.title), ["Alpha", "beta", "zeta", "-zsh"], "sorts a login shell (-zsh) by its name, not its dash")
var byMemory = allSession()
byMemory.sort = .memory
expect(processRows(sortSnapshot, session: byMemory, uid: 501).map(\.title), ["beta", "zeta", "Alpha"], "sorts by memory, largest first")
expect(SortOrder.cpu.next, .memory, "cycles from CPU to memory")
expect(SortOrder.name.next, .cpu, "cycles from name back to CPU")

func listFunctions(_ output: JSON) -> [String] {
    (((output["functions"] as? JSON)?["ids"] as? JSON)?["list"] as? [String]) ?? []
}

func selectedId(_ output: JSON) -> String? {
    (output["variables"] as? JSON)?["selected"] as? String
}

expect(selectedId(render(sortSnapshot, uid: 501, limit: 0, session: allSession())), "", "selects nothing until the user picks a row")
var picked = allSession()
picked.selected = "pid:13"
expect(selectedId(render(sortSnapshot, uid: 501, limit: 0, session: picked)), "pid:13", "keeps the row the user picked")
var vanished = allSession()
vanished.selected = "pid:99"
expect(selectedId(render(sortSnapshot, uid: 501, limit: 0, session: vanished)), "", "selects nothing when the picked process is gone")

let unpicked = render(sortSnapshot, uid: 501, limit: 0, session: allSession())
expect(listFunctions(unpicked), ["selectnone"], "clears a selection the list made by itself")
expect(render(sortSnapshot, uid: 501, limit: 0, session: picked)["functions"] == nil, true, "leaves a selection the user made alone")

expect(movedIndex(in: [false, false, false], from: nil, step: 1), 0, "selects the first row on ↓ when nothing is selected")
expect(movedIndex(in: [false, false, false], from: nil, step: -1), 2, "selects the last row on ↑ when nothing is selected")
expect(movedIndex(in: [false, true, false], from: 0, step: 1), 2, "steps over the divider")
expect(movedIndex(in: [false, false], from: 1, step: 1), 1, "stays on the last row at the end")
expect(movedIndex(in: [false, false], from: 0, step: -1), 0, "stays on the first row at the start")
expect(movedIndex(in: [], from: nil, step: 1), nil, "selects nothing in an empty list")

expect(listFunctions(render(sortSnapshot, uid: 501, limit: 0, session: allSession(), scrollsToTop: true)), ["selectnone", "scrolltop"], "clears the selection and scrolls to the top after a re-sort")
expect(listFunctions(render(sortSnapshot, uid: 501, limit: 0, session: allSession())), ["selectnone"], "only clears the selection on a plain refresh")

let manySnapshot = sortSnapshot
expect(processRows(manySnapshot, session: allSession(), uid: 501, limit: 2).map(\.title), ["Alpha", "zeta", "Show 1 more"], "shows only the top processes of the current sort")
var searching = allSession()
searching.query = "beta"
expect(processRows(manySnapshot, session: searching, uid: 501, limit: 1).map(\.title), ["beta"], "searches all processes, not only the top ones")
expect(processRows(manySnapshot, session: allSession(), uid: 501, limit: 0).count, 3, "shows every process when the limit is 0")
expect(footerStatus(processRows(manySnapshot, session: allSession(), uid: 501, limit: 2), session: allSession(), total: 3), "Top 2 of 3 processes, by CPU", "says how many of all processes are shown")

let oneLeft = processRows(manySnapshot, session: searching, uid: 501)
expect(soleRow(oneLeft)?.title, "beta", "picks the only search result")
expect(soleRow(processRows(manySnapshot, session: allSession(), uid: 501)) == nil, true, "picks nothing when several rows are left")

let firstStop = PendingStop(pid: 900, startTime: 42, since: quitAt)
let secondStop = PendingStop(pid: 900, startTime: 42, since: quitAt.addingTimeInterval(10))
expect(addingStops([firstStop], [secondStop]), [secondStop], "replaces an earlier stop of the same process, so a Force Quit after a Quit hides the row again")
expect(prunePending(pending, in: [quitting], now: quitAt.addingTimeInterval(pendingExpiry + 1)), [], "forgets a stop after a while, even if the process kept running")
expect(prunePending(pending, in: [quitting], now: quitAt.addingTimeInterval(5)), pending, "keeps a recent stop while the process still runs")

var typedDuringOpening = Session()
_ = typedDuringOpening.typed("fo")
typedDuringOpening.open(view: .processes, keyword: "")
expect(typedDuringOpening.query, "fo", "keeps letters typed before the opening window's open ran")

var searchedLastTime = Session()
searchedLastTime.open(view: .processes, keyword: "")
_ = searchedLastTime.typed("fo")
searchedLastTime.closed()
searchedLastTime.open(view: .processes, keyword: "")
expect(searchedLastTime.query, "", "starts empty when the search is from a window that has closed")

var onlySearchTypedEarly = Session()
_ = onlySearchTypedEarly.typed("fo")
onlySearchTypedEarly.open(view: .processes, keyword: "")
onlySearchTypedEarly.closed()
onlySearchTypedEarly.open(view: .processes, keyword: "")
expect(onlySearchTypedEarly.query, "", "starts empty when the last window's only search was typed before its open")

var laterWindow = Session()
laterWindow.open(view: .processes, keyword: "")
laterWindow.closed()
_ = laterWindow.typed("fo")
laterWindow.open(view: .processes, keyword: "")
expect(laterWindow.query, "fo", "keeps letters typed before open in a later window, after the previous one closed")

var sameLettersAgain = Session()
sameLettersAgain.open(view: .processes, keyword: "")
_ = sameLettersAgain.typed("fo")
sameLettersAgain.closed()
_ = sameLettersAgain.typed("fo")
sameLettersAgain.open(view: .processes, keyword: "")
expect(sameLettersAgain.query, "fo", "keeps letters typed before open that match the last window's search")

var quitNeverArrived = Session()
quitNeverArrived.open(view: .processes, keyword: "")
_ = quitNeverArrived.typed("fo")
quitNeverArrived.open(view: .processes, keyword: "")
expect(quitNeverArrived.query, "", "starts empty when the previous window's quit never arrived")

var earlyTypingThenNoQuit = Session()
_ = earlyTypingThenNoQuit.typed("fo")
earlyTypingThenNoQuit.open(view: .processes, keyword: "")
earlyTypingThenNoQuit.open(view: .processes, keyword: "")
expect(earlyTypingThenNoQuit.query, "", "starts empty when a window with early typing never sent quit")

var closedBeforeItsOpen = Session()
closedBeforeItsOpen.closed()
closedBeforeItsOpen.open(view: .processes, keyword: "")
_ = closedBeforeItsOpen.typed("ba")
closedBeforeItsOpen.open(view: .processes, keyword: "")
expect(closedBeforeItsOpen.query, "ba", "keeps letters typed before the next open when the previous window's quit ran before its open")

var keywordQuery = Session()
_ = keywordQuery.typed("fo")
keywordQuery.open(view: .ports, keyword: "3000")
expect(keywordQuery.query, "3000", "uses the keyword's query when there is one")

var typingAfterOpen = Session()
typingAfterOpen.open(view: .processes, keyword: "")
expect(typingAfterOpen.typed("fo"), true, "reports a changed search")
expect(typingAfterOpen.typed("fo"), false, "reports an unchanged search as no change")

var typingClearsSelection = Session()
typingClearsSelection.selected = "pid:13"
typingClearsSelection.pages = 3
_ = typingClearsSelection.typed("fo")
expect(typingClearsSelection.selected, "", "clears the selection when the search changes")
expect(typingClearsSelection.pages, 1, "goes back to the first page when the search changes")

var openingClearsSelection = Session()
openingClearsSelection.selected = "pid:13"
openingClearsSelection.pages = 3
openingClearsSelection.open(view: .processes, keyword: "")
expect(openingClearsSelection.selected, "", "selects nothing when the window opens")
expect(openingClearsSelection.pages, 1, "starts on the first page when the window opens")

var firstOpenAfterUpdate = try! JSONDecoder().decode(Session.self, from: Data("{}".utf8))
_ = firstOpenAfterUpdate.typed("fo")
firstOpenAfterUpdate.open(view: .processes, keyword: "")
expect(firstOpenAfterUpdate.query, "fo", "keeps letters typed before the first open after an update, whose session has no window state yet")

expect(pickedAfter("next", current: SortOrder.cpu, echoes: [], pickerShown: true), Picked(value: .memory, echoes: [.memory]), "cycles the sort on ⌘S and expects the picker to echo the new value")
expect(pickedAfter(#"{"value":"name","text":"Sort by Name"}"#, current: SortOrder.cpu, echoes: [], pickerShown: true), Picked(value: .name, echoes: []), "takes a value picked in the picker")
expect(pickedAfter(#"{"value":"cpu","text":"Sort by CPU"}"#, current: SortOrder.cpu, echoes: [], pickerShown: true), Picked(value: nil, echoes: []), "ignores the picker echoing the current sort")
expect(pickedAfter(#"{"value":"memory","text":"Sort by Memory"}"#, current: SortOrder.memory, echoes: [.memory], pickerShown: true), Picked(value: nil, echoes: []), "consumes the picker's echo of the value ⌘S set")
expect(pickedAfter(#"{"value":"memory","text":"Sort by Memory"}"#, current: SortOrder.name, echoes: [.memory, .name], pickerShown: true), Picked(value: nil, echoes: [.name]), "ignores the first press's echo after two quick ⌘S presses")
expect(pickedAfter(#"{"value":"memory","text":"Sort by Memory"}"#, current: SortOrder.name, echoes: [], pickerShown: true), Picked(value: .memory, echoes: []), "takes a later pick of a value whose echo was already consumed")
expect(pickedAfter(#"{"value":"name","text":"Sort by Name"}"#, current: SortOrder.memory, echoes: [.memory], pickerShown: true), Picked(value: .name, echoes: [.memory]), "takes a pick made before the shortcut's echo arrived")

var portsSort = Session()
portsSort.view = .ports
expect(portsSort.pick("next", \.sort, echoes: \.sortEchoes), true, "cycles the sort on ⌘S in Ports")
expect(portsSort.sort, .memory, "sets the next sort in Ports")
expect(portsSort.sortEchoes, [], "expects no echo from the sort picker Ports hides")

var portsCategory = Session()
portsCategory.view = .ports
expect(portsCategory.pick("next", \.category, echoes: \.categoryEchoes), true, "cycles the category on ⌘E in Ports")
expect(portsCategory.categoryEchoes, [], "expects no echo from the category picker Ports hides")

var processesSort = Session()
expect(processesSort.pick("next", \.sort, echoes: \.sortEchoes), true, "cycles the sort on ⌘S in Processes")
expect(processesSort.sortEchoes, [.memory], "expects an echo from the sort picker Processes shows")

var staleEcho = Session()
_ = staleEcho.pick("next", \.sort, echoes: \.sortEchoes)
_ = staleEcho.pick(#"{"value":"name","text":"Sort by Name"}"#, \.sort, echoes: \.sortEchoes)
expect(staleEcho.pick(#"{"value":"memory","text":"Sort by Memory"}"#, \.sort, echoes: \.sortEchoes), false, "ignores the first pick of a value whose echo never arrived in the same window")
expect(staleEcho.sort, .name, "keeps the sort when a pick is taken for a missing echo")
expect(staleEcho.pick(#"{"value":"memory","text":"Sort by Memory"}"#, \.sort, echoes: \.sortEchoes), true, "takes the next pick of that value")

var reopened = Session()
reopened.sortEchoes = [.memory]
reopened.categoryEchoes = [.system]
reopened.open(view: .processes, keyword: "")
expect(reopened.sortEchoes, [], "forgets sort echoes that never arrived when the window opens")
expect(reopened.categoryEchoes, [], "forgets category echoes that never arrived when the window opens")

expect(pickerValue(#"{"value":"memory","text":"Sort by Memory"}"#), "memory", "reads a picker's value")
expect(pickerValue("cpu"), "cpu", "passes a plain value through")

expect(soleSearchRow(oneLeft, query: "beta")?.title, "beta", "picks the only result of a search")
expect(soleSearchRow(oneLeft, query: "") == nil, true, "never picks a row without a search")

expect(parseLimit(nil), 15, "shows 15 processes by default")
expect(parseLimit("40"), 40, "reads the limit from text")
expect(parseLimit(NSNumber(value: 0)), 0, "reads 0 as all")
expect(parseLimit("-3"), 0, "reads a negative limit as all")
expect(parseLimit("many"), 15, "falls back to the default for text that isn't a number")

var keptSelection = allSession()
keptSelection.selected = "pid:13"
expect(processRows(manySnapshot, session: keptSelection, uid: 501, limit: 1).map(\.id), ["pid:12", "pid:13", moreRowId], "keeps the selected process listed when it falls out of the top ones")

expect(processCategory(bundle: "/Applications/Slack.app", executable: "/Applications/Slack.app/Contents/MacOS/Slack", isRegularApp: false), .apps, "counts an app in /Applications as an app")
expect(processCategory(bundle: "/System/Library/CoreServices/Finder.app", executable: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", isRegularApp: true), .apps, "counts a macOS app with a window, like Finder, as an app")
expect(processCategory(bundle: "/System/Library/CoreServices/ControlCenter.app", executable: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", isRegularApp: false), .system, "counts a macOS component without a window, like Control Center, as system")
expect(processCategory(bundle: nil, executable: "/usr/libexec/rapportd", isRegularApp: false), .system, "counts a process in /usr as system")
expect(processCategory(bundle: nil, executable: "/sbin/launchd", isRegularApp: false), .system, "counts a process in /sbin as system")
expect(processCategory(bundle: nil, executable: "/System/Library/PrivateFrameworks/X.framework/Versions/A/x", isRegularApp: false), .system, "counts a process in /System as system")
expect(processCategory(bundle: nil, executable: "/usr/local/bin/node", isRegularApp: false), .other, "counts /usr/local as yours, not macOS's")
expect(processCategory(bundle: nil, executable: "/opt/homebrew/bin/node", isRegularApp: false), .other, "counts a Homebrew tool as other")
expect(processCategory(bundle: nil, executable: "-zsh", isRegularApp: false), .other, "counts a process without a path as other")

expect(Session().category, .apps, "shows apps by default")
expect((try? JSONDecoder().decode(Session.self, from: Data("{}".utf8)))?.category, .apps, "shows apps for a session saved before categories existed")
expect(ProcessCategory.apps.next, .system, "cycles from apps to system")
expect(ProcessCategory.other.next, .all, "cycles from other back to all")
expect(pickedAfter(#"{"value":"system","text":"System"}"#, current: ProcessCategory.apps, echoes: [], pickerShown: true).value, .system, "takes a category picked in the picker")

var categorySnapshot = Snapshot()
categorySnapshot.processes = [
    process(500, parent: 1, "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"),
    process(600, parent: 1, "/usr/libexec/rapportd"),
    process(720, parent: 1, "/opt/homebrew/bin/node"),
]
expect(processRows(categorySnapshot, session: Session(), uid: 501).map(\.title), ["Brave Browser"], "lists only apps in Apps")
var systemOnly = Session()
systemOnly.category = .system
expect(processRows(categorySnapshot, session: systemOnly, uid: 501).map(\.title), ["rapportd"], "lists only macOS processes in System")
var otherOnly = Session()
otherOnly.category = .other
expect(processRows(categorySnapshot, session: otherOnly, uid: 501).map(\.title), ["node"], "lists everything else in Other")
expect(processRows(categorySnapshot, session: allSession(), uid: 501).count, 3, "lists every process in All")

var nodeInApps = Session()
nodeInApps.query = "node"
expect(processRows(categorySnapshot, session: nodeInApps, uid: 501).isEmpty, true, "searches only the chosen category")
expect(matchesElsewhere(categorySnapshot, session: nodeInApps, uid: 501), 1, "counts search results in the other categories")
expect(footerStatus([], session: nodeInApps, elsewhere: 1), "0 apps, by CPU, 1 more in other categories (⌘E)", "points to search results in other categories")
expect(footerStatus(processRows(categorySnapshot, session: Session(), uid: 501), session: Session()), "1 app, by CPU", "names the category in the count")
var updatingSession = Session()
updatingSession.updating = true
expect(footerStatus(processRows(categorySnapshot, session: updatingSession, uid: 501), session: updatingSession), "1 app, by CPU, updating…", "appends the update in progress to the status in lowercase")

var pageSnapshot = Snapshot()
pageSnapshot.processes = (1...7).map { index in
    ProcessRecord(pid: Int32(index), ppid: 1, uid: 501, cpu: Double(10 - index), memoryKB: 1, elapsed: "00:01", executable: "/opt/homebrew/bin/p\(index)", arguments: "p\(index)")
}
var firstPage = Session()
firstPage.category = .other
let pageRows = processRows(pageSnapshot, session: firstPage, uid: 501, limit: 5)
expect(pageRows.map(\.title), ["p1", "p2", "p3", "p4", "p5", "Show 2 more"], "ends a shortened list with a row that loads more")
var secondPage = firstPage
secondPage.pages = 2
expect(processRows(pageSnapshot, session: secondPage, uid: 501, limit: 5).count, 7, "loads the next rows and drops the row at the end once all are shown")
expect(pagesAfterMove(to: 1, in: pageRows, pages: 1), 1, "doesn't load more while the selection is far from the end")
expect(pagesAfterMove(to: 2, in: pageRows, pages: 1), 2, "loads the next page when the selection gets near the end")
expect(pagesAfterMove(to: 6, in: processRows(pageSnapshot, session: secondPage, uid: 501, limit: 5), pages: 2), 2, "doesn't page a list that shows everything")
expect(movedIndex(in: pageRows.map(\.isPlaceholder), from: 4, step: 1), 4, "never selects the Show More row with the arrow keys")
var searchingPages = firstPage
searchingPages.query = "p"
expect(processRows(pageSnapshot, session: searchingPages, uid: 501, limit: 5).count, 7, "shows every search result without paging")

let configFolder = FileManager.default.temporaryDirectory.appending(path: "processes-config-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: configFolder, withIntermediateDirectories: true)
let declaredInfo = configFolder.appending(path: "info.plist")
let savedPrefs = configFolder.appending(path: "prefs.plist")
let missingPrefs = configFolder.appending(path: "missing.plist")
NSDictionary(dictionary: ["userconfigurationconfig": [["variable": "process_limit", "config": ["default": "25"]]]]).write(to: declaredInfo, atomically: true)
NSDictionary(dictionary: ["process_limit": "40"]).write(to: savedPrefs, atomically: true)
expect(parseLimit(userConfigurationValue("process_limit", saved: savedPrefs, workflowInfo: declaredInfo)), 40, "takes Processes Shown from prefs.plist when Alfred saved it")
expect(parseLimit(userConfigurationValue("process_limit", saved: missingPrefs, workflowInfo: declaredInfo)), 25, "falls back to the default info.plist declares when prefs.plist is missing")
NSDictionary(dictionary: ["other": "1"]).write(to: savedPrefs, atomically: true)
expect(parseLimit(userConfigurationValue("process_limit", saved: savedPrefs, workflowInfo: declaredInfo)), 25, "falls back to the declared default when prefs.plist lacks the setting")
expect(parseLimit(userConfigurationValue("process_limit", saved: missingPrefs, workflowInfo: missingPrefs)), 15, "uses the built-in default when neither file has the setting")
try? FileManager.default.removeItem(at: configFolder)

expect(try? panelCommand(["force", "pid:500"]), ForwardedCommand(command: "force", arguments: ["pid:500"]), "runs the action chosen in the panel with the panel's row id as argument 1, where force reads the row")
expect(try? panelCommand(["copy-url", "port:720:3000"]), ForwardedCommand(command: "copy-url", arguments: ["port:720:3000"]), "runs a port's panel action with the port row's id as argument 1, where copy-url reads the row")

func thrownMessage(_ body: () throws -> String) -> String {
    do {
        return try body()
    } catch {
        return "\(error)"
    }
}

expect(thrownMessage { try panelCommand(["force"]).command }, "Missing argument 2 for menu-run", "names menu-run when the panel sends no row id")

let enteredApp = Row(id: "pid:500", title: "Brave Browser", subtitle: "", kind: .app, bundle: nil, pid: 500)
var enteredPort = Row(id: "port:720:3000", title: ":3000  node", subtitle: "", kind: .server, bundle: nil, pid: 720)
enteredPort.listener = Listener(pid: 720, port: 3000, addresses: ["*"])
expect(enterCommand(for: enteredApp), ForwardedCommand(command: "quit", arguments: ["pid:500"]), "quits a process on ↩, with its row id as argument 1, where quit reads the row")
expect(enterCommand(for: enteredPort), ForwardedCommand(command: "free", arguments: ["port:720:3000"]), "frees a port on ↩, with its row id as argument 1, where free reads the row")

if failures > 0 {
    print("\n\(failures) failed")
    exit(1)
}

print("\nall passed")
