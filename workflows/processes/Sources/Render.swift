import Foundation

let helper = "bin/processes"

enum ProcessView: String, Codable, CaseIterable {
    case processes
    case ports
}

enum SortOrder: String, Codable, Cycling {
    case cpu
    case memory
    case name

    var next: SortOrder {
        switch self {
        case .cpu: .memory
        case .memory: .name
        case .name: .cpu
        }
    }

    var label: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "memory"
        case .name: "name"
        }
    }
}

let barSegments = 20
private let cpuScale = 100.0
private let memoryScaleKB = 4 * 1024 * 1024.0
private let emptySegment = "#7F7F7F33"

func filledSegments(_ value: Double, scale: Double) -> Int {
    min(barSegments, max(0, Int((value / scale * Double(barSegments)).rounded())))
}

func cpuShades(_ percent: Double) -> TailwindShades {
    percent < 25 ? Tailwind.emerald : percent < 70 ? Tailwind.amber : Tailwind.rose
}

func memoryShades(_ kilobytes: Int) -> TailwindShades {
    kilobytes < 512 * 1024 ? Tailwind.emerald : kilobytes < 2 * 1024 * 1024 ? Tailwind.amber : Tailwind.rose
}

func formatMemory(_ kilobytes: Int) -> String {
    kilobytes >= 1024 * 1024 ? String(format: "%.1f GB", Double(kilobytes) / 1024 / 1024) : "\(kilobytes / 1024) MB"
}

func appVersion(_ bundle: String) -> String? {
    guard let info = bundleInfo(bundle), let version = info["CFBundleShortVersionString"] as? String else {
        return nil
    }

    guard let build = info["CFBundleVersion"] as? String, build != version else {
        return version
    }

    return "\(version) (\(build))"
}

func formatCPU(_ percent: Double) -> String {
    String(format: "%.1f %%", percent)
}

extension ProcessKind {
    var symbol: String {
        switch self {
        case .app: "app.fill"
        case .server: "server.rack"
        case .daemon: "gearshape.fill"
        case .tool: "terminal.fill"
        }
    }

    var shades: TailwindShades {
        switch self {
        case .app: Tailwind.sky
        case .server: Tailwind.teal
        case .daemon: Tailwind.slate
        case .tool: Tailwind.indigo
        }
    }

    var label: String {
        switch self {
        case .app: "App"
        case .server: "Server"
        case .daemon: "Background process"
        case .tool: "Command-line process"
        }
    }
}

struct Row {
    let id: String
    let title: String
    let subtitle: String
    let kind: ProcessKind
    let bundle: String?
    let pid: Int32
    var group: ProcessGroup? = nil
    var listener: Listener? = nil
    var folder: String? = nil
    var isDevServer = false
    var isDivider = false
    var isMore = false

    var isPlaceholder: Bool { isDivider || isMore }
}

let dividerId = "divider"
let moreRowId = "more"
private let pagePreloadMargin = 3

private func matches(_ text: String, query: String) -> Bool {
    let haystack = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)

    return query.split(separator: " ").allSatisfy { haystack.contains($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
}

private func categoryRows(_ snapshot: Snapshot, session: Session, category: ProcessCategory, uid: UInt32, now: Date) -> [Row] {
    let listening = Set(snapshot.listeners.map(\.pid))
    var groups = groupProcesses(snapshot.processes, uid: uid, listeningPids: listening).filter { group in
        category == .all || category == processCategory(
            bundle: group.bundle, executable: snapshot.record(group.mainPid)?.executable ?? "", isRegularApp: snapshot.regularApps.contains(group.mainPid)
        )
    }

    switch session.sort {
    case .cpu:
        groups.sort { ($0.cpu, $0.memoryKB) > ($1.cpu, $1.memoryKB) }
    case .memory:
        groups.sort { ($0.memoryKB, $0.cpu) > ($1.memoryKB, $1.cpu) }
    case .name:
        let key = { (group: ProcessGroup) in String(group.title.drop { $0 == "-" }) }
        groups.sort { key($0).localizedStandardCompare(key($1)) == .orderedAscending }
    }

    let matching: [Row] = groups.compactMap { group in
        let states = group.pids.compactMap(snapshot.record).map { stopState(of: $0, pending: session.pending, now: now) }

        if states.contains(.stopping) {
            return nil
        }

        let arguments = snapshot.record(group.mainPid)?.arguments ?? ""

        guard session.query.isEmpty || matches("\(group.title) \(arguments) \(group.pids.map(String.init).joined(separator: " "))", query: session.query) else {
            return nil
        }

        let helpers = group.pids.count > 1 ? ", \(group.pids.count) processes" : ""
        let stuck = states.contains(.stillRunning) ? ", still running" : ""

        return Row(
            id: group.id, title: group.title, subtitle: "\(formatCPU(group.cpu)), \(formatMemory(group.memoryKB))\(helpers)\(stuck)",
            kind: group.kind, bundle: group.bundle, pid: group.mainPid, group: group
        )
    }

    return matching
}

func processRows(_ snapshot: Snapshot, session: Session, uid: UInt32, now: Date = Date(), limit: Int = 0) -> [Row] {
    let matching = categoryRows(snapshot, session: session, category: session.category, uid: uid, now: now)
    let shown = limit * max(1, session.pages)

    guard session.query.isEmpty, limit > 0, matching.count > shown else {
        return matching
    }

    let top = Array(matching.prefix(shown))
    let selected = matching.dropFirst(shown).first { $0.id == session.selected }
    let remaining = matching.count - shown - (selected == nil ? 0 : 1)
    let more = Row(
        id: moreRowId, title: "Show \(min(limit, remaining)) more", subtitle: "\(session.category.count(remaining)) not shown",
        kind: .daemon, bundle: nil, pid: 0, isMore: true
    )

    return top + (selected.map { [$0] } ?? []) + (remaining > 0 ? [more] : [])
}

func matchesElsewhere(_ snapshot: Snapshot, session: Session, uid: UInt32, now: Date = Date()) -> Int {
    guard !session.query.isEmpty, session.category != .all else {
        return 0
    }

    let everywhere = categoryRows(snapshot, session: session, category: .all, uid: uid, now: now).count

    return everywhere - categoryRows(snapshot, session: session, category: session.category, uid: uid, now: now).count
}

func pagesAfterMove(to index: Int, in rows: [Row], pages: Int) -> Int {
    guard rows.last?.isMore == true, index >= rows.count - 1 - pagePreloadMargin else {
        return pages
    }

    return pages + 1
}

func portRows(_ snapshot: Snapshot, session: Session, home: String, now: Date = Date()) -> [Row] {
    var dev: [Row] = []
    var other: [Row] = []

    for listener in snapshot.listeners.sorted(by: { $0.port < $1.port }) {
        guard let record = snapshot.record(listener.pid) else {
            continue
        }

        let state = stopState(of: record, pending: session.pending, now: now)

        if state == .stopping {
            continue
        }

        let folder = snapshot.folders[listener.pid]
        let isDev = isDevServer(folder: folder, executable: record.executable, home: home)
        let bundle = appBundle(forExecutable: record.executable)
        let name = bundle.map(appName) ?? shortCommand(record.arguments)
        var details: [String] = []

        if isDev, let folder {
            let git = snapshot.git[folder]
            details.append(projectLabel(folder: folder, git: git))

            if let branch = git?.branch {
                details.append(branch)
            }

            if record.ppid == 1 {
                details.append("orphaned")
            }
        } else {
            details.append(bundle.map(appName) ?? record.name)
        }

        if state == .stillRunning {
            details.append("still running")
        }

        let text = "\(listener.port) \(name) \(details.joined(separator: " "))"

        guard session.query.isEmpty || matches(text, query: session.query) else {
            continue
        }

        let row = Row(
            id: "port:\(listener.pid):\(listener.port)", title: ":\(listener.port)  \(name)", subtitle: details.joined(separator: ", "),
            kind: bundle == nil ? .server : .app, bundle: bundle, pid: listener.pid, listener: listener, folder: folder, isDevServer: isDev
        )

        if isDev {
            dev.append(row)
        } else {
            other.append(row)
        }
    }

    guard !other.isEmpty, !dev.isEmpty else {
        return dev + other
    }

    let divider = Row(id: dividerId, title: "Other listeners", subtitle: "macOS and apps", kind: .daemon, bundle: nil, pid: 0, isDivider: true)

    return dev + [divider] + other
}

func rows(_ snapshot: Snapshot, session: Session, uid: UInt32 = getuid(), limit: Int = processLimit) -> [Row] {
    session.view == .processes
        ? processRows(snapshot, session: session, uid: uid, limit: limit)
        : portRows(snapshot, session: session, home: Paths.home.path)
}

func soleRow(_ rows: [Row]) -> Row? {
    let real = rows.filter { !$0.isPlaceholder }

    return real.count == 1 ? real[0] : nil
}

private func symbolIcon(_ row: Row) -> (symbol: String, shades: TailwindShades)? {
    if row.isDivider {
        return ("ellipsis", Tailwind.slate)
    }

    if row.isMore {
        return ("arrow.down", Tailwind.slate)
    }

    guard let bundle = row.bundle else {
        return (row.kind.symbol, row.kind.shades)
    }

    if hasOwnIcon(bundleInfo(bundle)) {
        return nil
    }

    let symbol = iconlessSymbol(forBundle: bundle)

    return (symbol, symbol == "apple.logo" ? Tailwind.slate : Tailwind.sky)
}

private func cell(_ row: Row) -> JSON {
    let tile = symbolIcon(row)

    return [
        "uid": row.id,
        "cell.accessibility": ["label": escapePlaceholders("\(row.title), \(row.subtitle)")],
        "title.text": escapePlaceholders(row.title),
        "title.font": ["size": 13, "weight": row.isDivider ? "semibold" : "medium"],
        "subtitle.text": escapePlaceholders(row.subtitle),
        "badge.background": row.isPlaceholder ? "clearColor" : tile?.shades.tile ?? "clearColor",
        "icon.image": ["type": "symbol", "src": tile?.symbol ?? "app"],
        "icon.contenttintcolour": row.isPlaceholder ? "secondaryLabelColor" : tile?.shades.glyph ?? "secondaryLabelColor",
        "icon.hidden": tile == nil,
        "appicon.image": tile == nil ? ["type": "fileicon", "src": row.bundle ?? ""] as Any : NSNull(),
        "appicon.hidden": tile != nil,
    ]
}

private func bar(_ prefix: String, filled: Int, color: String) -> JSON {
    var ids: JSON = [:]

    for index in 0..<barSegments {
        ids["\(prefix)_\(index)"] = ["background": index < filled ? color : emptySegment]
    }

    return ids
}

private func emptyPreview(_ text: String) -> JSON {
    var ids: JSON = [
        "preview_content": ["hidden": true],
        "preview_empty": ["hidden": false, "text": text],
        "preview_title": ["text": ""],
        "preview_kind": ["text": ""],
        "preview_icon": ["hidden": true],
        "preview_appicon": ["hidden": true],
        "preview_tile": ["background": "clearColor"],
        "cpu_value": ["text": ""],
        "memory_value": ["text": ""],
    ]

    for field in ["info_pid", "info_running", "info_version", "info_command", "info_path", "info_folder", "info_branch", "info_ports", "info_parent"] {
        ids[field] = ["text": ""]
    }

    ids.merge(bar("cpu", filled: 0, color: emptySegment)) { _, new in new }
    ids.merge(bar("memory", filled: 0, color: emptySegment)) { _, new in new }

    return ids
}

func previewIds(_ row: Row?, snapshot: Snapshot) -> JSON {
    guard let row, !row.isPlaceholder, let record = snapshot.record(row.pid) else {
        return emptyPreview(row?.isDivider == true ? "macOS and app listeners are listed below." : "Nothing selected")
    }

    let cpu = row.group?.cpu ?? record.cpu
    let memory = row.group?.memoryKB ?? record.memoryKB
    let pids = row.group?.pids ?? [record.pid]
    let ports = snapshot.listeners.filter { pids.contains($0.pid) }.map { ":\($0.port)" }
    let folder = row.folder ?? snapshot.folders[record.pid]
    let git = folder.flatMap { snapshot.git[$0] }
    let parent = snapshot.record(record.ppid)
    let kind = row.listener.map { _ in row.isDevServer ? "Dev server" : row.kind.label } ?? row.kind.label
    let tile = symbolIcon(row)

    var ids: JSON = [
        "preview_content": ["hidden": false],
        "preview_empty": ["hidden": true],
        "preview_title": ["text": escapePlaceholders(row.group?.title ?? row.bundle.map(appName) ?? record.name)],
        "preview_kind": ["text": kind],
        "preview_icon": ["image": ["type": "symbol", "src": tile?.symbol ?? "app"], "contenttintcolour": tile?.shades.glyph ?? "secondaryLabelColor", "hidden": tile == nil],
        "preview_appicon": ["image": tile == nil ? ["type": "fileicon", "src": row.bundle ?? ""] as Any : NSNull(), "hidden": tile != nil],
        "preview_tile": ["background": tile?.shades.tile ?? "clearColor"],
        "cpu_value": ["text": formatCPU(cpu)],
        "memory_value": ["text": formatMemory(memory)],
        "info_pid": ["text": pids.count > 1 ? "\(record.pid) + \(pids.count - 1) helpers" : "\(record.pid)"],
        "info_running": ["text": formatRunningTime(record.elapsed)],
        "info_version": ["text": escapePlaceholders(row.bundle.flatMap(appVersion) ?? "—")],
        "info_command": ["text": escapePlaceholders(record.arguments)],
        "info_path": ["text": escapePlaceholders((record.executable as NSString).abbreviatingWithTildeInPath)],
        "info_folder": ["text": escapePlaceholders(folder.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "—")],
        "info_branch": ["text": escapePlaceholders(git?.branch ?? "—")],
        "info_ports": ["text": ports.isEmpty ? "None" : ports.joined(separator: " ")],
        "info_parent": ["text": escapePlaceholders(parent.map { "\($0.name) (\($0.pid))" } ?? "—")],
    ]

    ids.merge(bar("cpu", filled: filledSegments(cpu, scale: cpuScale), color: cpuShades(cpu).glyph)) { _, new in new }
    ids.merge(bar("memory", filled: filledSegments(Double(memory), scale: memoryScaleKB), color: memoryShades(memory).glyph)) { _, new in new }

    return ids
}

func footerStatus(_ rows: [Row], session: Session, total: Int? = nil, elsewhere: Int = 0) -> String {
    var status = listStatus(rows, session: session, total: total)

    if elsewhere > 0 {
        status += ", \(elsewhere) more in other categories (⌘E)"
    }

    return session.updating ? "\(status), updating…" : status
}

private func listStatus(_ rows: [Row], session: Session, total: Int?) -> String {
    let real = rows.filter { !$0.isPlaceholder }

    if session.view == .ports {
        let dev = real.filter(\.isDevServer).count

        return "\(real.count) \(real.count == 1 ? "port" : "ports"), \(dev) dev \(dev == 1 ? "server" : "servers")"
    }

    if let total, total > real.count, session.query.isEmpty {
        return "Top \(real.count) of \(session.category.count(total)), by \(session.sort.label)"
    }

    return "\(session.category.count(real.count)), by \(session.sort.label)"
}

func pillUpdates(active: ProcessView) -> JSON {
    var ids: JSON = [:]

    for view in ProcessView.allCases {
        let isActive = view == active

        ids["pill_\(view.rawValue)"] = [
            "bordered": isActive,
            "effect": isActive ? "glass" : "default",
            "accessibility": ["label": (view == .processes ? "Processes" : "Ports") + (isActive ? ", selected" : "")],
        ]
    }

    return ids
}

func render(_ snapshot: Snapshot, uid: UInt32 = getuid(), limit: Int = processLimit, session: Session, scrollsToTop: Bool = false) -> JSON {
    let list = rows(snapshot, session: session, uid: uid, limit: limit)
    let selected = list.first { $0.id == session.selected && !$0.isPlaceholder }

    var ids = previewIds(selected, snapshot: snapshot)
    ids["list"] = ["data": ["src": list.map(cell)], "select": selected?.id ?? ""]
    ids["empty_label"] = ["hidden": !list.isEmpty]
    let isProcesses = session.view == .processes
    let total = isProcesses ? processRows(snapshot, session: session, uid: uid).count : nil
    let elsewhere = isProcesses ? matchesElsewhere(snapshot, session: session, uid: uid) : 0
    ids["footer_status"] = ["text": footerStatus(list, session: session, total: total, elsewhere: elsewhere)]
    ids["enter_button"] = ["text": session.view == .ports ? "Free Port" : "Quit"]
    ids["header_icon"] = ["image": ["type": "file", "src": Paths.headerIcon.path]]
    ids.merge(pillUpdates(active: session.view)) { _, new in new }
    ids["sort_picker"] = ["selected": session.sort.rawValue, "hidden": !isProcesses]
    ids["category_picker"] = ["selected": session.category.rawValue, "hidden": !isProcesses]

    var output: JSON = ["update": ["ids": ids, "relayout": true], "variables": ["selected": selected?.id ?? ""]]

    let functions = (selected == nil ? ["selectnone"] : []) + (scrollsToTop ? ["scrolltop"] : [])

    if !functions.isEmpty {
        output["functions"] = ["ids": ["list": functions]]
    }

    return output
}

func soleSearchRow(_ rows: [Row], query: String) -> Row? {
    query.isEmpty ? nil : soleRow(rows)
}
