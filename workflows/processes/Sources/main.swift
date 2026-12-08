import Foundation

private let bakedComponents = ["process_list", "preview_panel", "footer_status", "view_pills", "header_icon"]
private let restartExitTimeout: TimeInterval = 1

private func run() throws -> JSON? {
    Paths.ensure()

    let commandLine = Array(CommandLine.arguments.dropFirst())

    guard let command = commandLine.first else {
        throw CommandError(description: "Missing command")
    }

    var captured: Snapshot? = nil
    var captureError: Error? = nil

    if command == "tick" {
        do {
            captured = try Snapshot.capture()
        } catch {
            captureError = error
        }
    }

    let usesSession = command != "finish" && command != "restart-wait"

    if usesSession {
        lockSession(Paths.sessionLock)
    }

    var session = Session.load()
    var snapshot = Snapshot.load() ?? Snapshot()

    defer {
        if usesSession {
            session.save()
        }
    }

    func currentRows() -> [Row] {
        rows(snapshot, session: session)
    }

    func requireRow(_ id: String) throws -> Row {
        guard let row = currentRows().first(where: { $0.id == id }), !row.isPlaceholder else {
            throw CommandError(description: "Select a process with ↑ ↓ or a click first.")
        }

        return row
    }

    func refresh(bakes: Bool = true) throws -> JSON {
        snapshot = try captured ?? Snapshot.capture()
        snapshot.save()
        session.pending = prunePending(session.pending, in: snapshot.processes, now: Date())
        session.updating = false

        let output = render(snapshot, session: session)
        var ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]
        session.selected = (output["variables"] as? JSON)?["selected"] as? String ?? ""

        var list = ids["list"] as? JSON ?? [:]
        list["select"] = ""
        ids["list"] = list
        ids.merge(previewIds(nil, snapshot: snapshot)) { _, empty in empty }

        guard bakes else {
            return output
        }

        writeBakedScreen(ids, components: bakedComponents, templates: Paths.components, cache: Paths.uiCache, meta: Data("{}".utf8), metaFile: Paths.uiCache.appending(path: "launch.json"))

        return output
    }

    func adding(_ extra: JSON, to output: JSON) -> JSON {
        var result = output
        var update = output["update"] as? JSON ?? [:]
        var ids = update["ids"] as? JSON ?? [:]
        ids.merge(extra) { _, new in new }
        update["ids"] = ids
        result["update"] = update

        return result
    }

    func showMore() -> JSON {
        let loaded = Set(currentRows().map(\.id))
        session.pages += 1
        session.selected = currentRows().first { !$0.isPlaceholder && !loaded.contains($0.id) }?.id ?? ""

        return render(snapshot, session: session)
    }

    func stopOptimistically(_ shown: [SignalTarget], name: String, _ action: ([Int32]) throws -> Void) throws -> JSON {
        let pids = try liveTargets(shown, name: name)
        try action(pids)

        let now = Date()
        session.pending = addingStops(session.pending, shown.filter { pids.contains($0.pid) }.map { PendingStop(pid: $0.pid, startTime: $0.startTime, since: now) })
        session.selected = ""

        return render(snapshot, session: session)
    }

    let ownPid = getpid()
    let protected = protectedPids()

    func guarded(_ record: ProcessRecord) -> Bool {
        isProtected(record, ownPid: ownPid, protectedPids: protected)
    }

    func requireUnprotected(_ row: Row) throws {
        if let record = snapshot.record(row.pid), guarded(record) {
            throw CommandError(description: "\(row.title) is protected: stopping it would end Alfred, this window or your login session.")
        }
    }

    func targets(_ pids: [Int32]) -> [SignalTarget] {
        pids.compactMap { pid in snapshot.record(pid).map { SignalTarget(pid: pid, startTime: $0.startTime) } }
    }

    func liveTargets(_ shown: [SignalTarget], name: String) throws -> [Int32] {
        let pids = verifiedPids(shown, currentStartTime: processStartTime)

        guard !pids.isEmpty else {
            throw CommandError(description: "\(name) has already stopped or was replaced by another process.")
        }

        return pids
    }

    func processNames(_ pids: [Int32]) -> String {
        let names = pids.compactMap { pid in snapshot.record(pid).map { "\(shortCommand($0.arguments).split(separator: " ").prefix(3).joined(separator: " ")) (\(pid))" } }
        let shown = names.prefix(4).joined(separator: ", ")

        return names.count > 4 ? "\(shown) and \(names.count - 4) more" : shown
    }

    func dispatch(_ command: String, _ arguments: [String]) throws -> JSON? {
        func argument(_ index: Int) throws -> String {
            try requiredArgument(arguments, index, of: command)
        }

        func optionalArgument(_ index: Int) -> String {
            arguments.indices.contains(index) ? arguments[index] : ""
        }

        switch command {
        case "open":
            let raw = optionalArgument(0).hasPrefix("{var:") ? "" : optionalArgument(0)
            let words = raw.split(separator: " ", maxSplits: 1).map(String.init)
            let keyword = words.count > 1 ? words[1].trimmingCharacters(in: .whitespaces) : ""
            session.open(view: ProcessView(rawValue: words.first ?? "") ?? .processes, keyword: keyword)

            let output = render(snapshot, session: session)

            return keyword.isEmpty ? output : adding(["search": ["text": escapePlaceholders(keyword)]], to: output)

        case "tick":
            if let captureError {
                session.updating = false

                return ["update": ["ids": ["footer_status": ["text": "Couldn't update: \(captureError)"]]]]
            }

            return try refresh(bakes: session.updating)

        case "refresh":
            return try refresh()

        case "warm":
            _ = try refresh()

            return nil

        case "render":
            guard session.typed(optionalArgument(0)) else {
                return [:]
            }

            return render(snapshot, session: session)

        case "closed":
            session.closed()

            return [:]

        case "settle":
            guard let row = soleSearchRow(currentRows(), query: session.query), row.id != session.selected else {
                return [:]
            }

            session.selected = row.id
            var ids = previewIds(row, snapshot: snapshot)
            ids["list"] = ["select": row.id]

            return ["update": ["ids": ids, "relayout": true]]

        case "view":
            session.view = ProcessView(rawValue: try argument(0)) ?? .processes
            session.selected = ""
            session.pages = 1

            return render(snapshot, session: session, scrollsToTop: true)

        case "sort":
            guard session.pick(optionalArgument(0), \.sort, echoes: \.sortEchoes) else {
                return [:]
            }

            session.selected = ""
            session.pages = 1

            return render(snapshot, session: session, scrollsToTop: true)

        case "category":
            guard session.pick(optionalArgument(0), \.category, echoes: \.categoryEchoes) else {
                return [:]
            }

            session.selected = ""
            session.pages = 1

            return render(snapshot, session: session, scrollsToTop: true)

        case "move":
            let list = currentRows()
            let current = list.firstIndex { $0.id == session.selected }

            guard let index = movedIndex(in: list.map(\.isPlaceholder), from: current, step: optionalArgument(0) == "previous" ? -1 : 1) else {
                return [:]
            }

            session.selected = list[index].id
            let pages = pagesAfterMove(to: index, in: list, pages: session.pages)

            if pages != session.pages {
                session.pages = pages

                return render(snapshot, session: session)
            }

            var ids = previewIds(list[index], snapshot: snapshot)
            ids["list"] = ["select": list[index].id]

            return ["update": ["ids": ids, "relayout": true]]

        case "preview":
            let id = optionalArgument(0)

            if id == moreRowId {
                return showMore()
            }

            if id == session.selected {
                return [:]
            }

            session.selected = id

            return ["update": ["ids": previewIds(currentRows().first { $0.id == id }, snapshot: snapshot), "relayout": true]]

        case "enter":
            let uid = optionalArgument(0).isEmpty ? soleSearchRow(currentRows(), query: session.query)?.id ?? "" : optionalArgument(0)

            if uid == moreRowId {
                return showMore()
            }

            let forwarded = enterCommand(for: try requireRow(uid))

            return try dispatch(forwarded.command, forwarded.arguments)

        case "quit":
            let row = try requireRow(optionalArgument(0))
            try requireUnprotected(row)
            let shown = targets([row.pid])

            if let record = snapshot.record(row.pid), needsQuitConfirmation(record) {
                return confirmSheet(
                    title: "Quit \(row.title)?",
                    detail: "\(row.title) is part of macOS. It usually restarts by itself, but what it shows may close.",
                    actions: [("Quit", ["quit-confirm", row.id, encodeTargets(shown)])]
                )
            }

            return try stopOptimistically(shown, name: row.title) { try quitApp($0[0]) }

        case "quit-confirm":
            let shown = decodeTargets(try argument(1))

            return closing(confirmSheetId, try stopOptimistically(shown, name: "The process") { try quitApp($0[0]) })

        case "force":
            let row = try requireRow(optionalArgument(0))
            try requireUnprotected(row)

            if row.listener != nil {
                let tree = portKillTargets(for: row.pid, in: snapshot.processes, isProtected: guarded)

                return confirmSheet(
                    title: "Force free \(row.title.trimmingCharacters(in: .whitespaces))?",
                    detail: "Kills \(tree.count) process\(tree.count == 1 ? "" : "es") immediately (SIGKILL): \(processNames(tree)).",
                    actions: [("Force Free", ["signal-confirm", "KILL", encodeTargets(targets(tree))])]
                )
            }

            let group = row.group ?? ProcessGroup(id: row.id, title: row.title, kind: row.kind, bundle: row.bundle, mainPid: row.pid, pids: [row.pid], cpu: 0, memoryKB: 0)
            let pids = forceQuitTargets(group) { pid in snapshot.record(pid).map(guarded) ?? true }

            return confirmSheet(
                title: "Force quit \(row.title)?",
                detail: "\(pids.count == 1 ? "It stops" : "All \(pids.count) processes stop") immediately; unsaved changes are lost.",
                actions: [("Force Quit", ["signal-confirm", "KILL", encodeTargets(targets(pids))])]
            )

        case "free":
            let row = try requireRow(optionalArgument(0))
            try requireUnprotected(row)
            let tree = portKillTargets(for: row.pid, in: snapshot.processes, isProtected: guarded)
            let shown = encodeTargets(targets(tree))

            return confirmSheet(
                title: "Free \(row.title.trimmingCharacters(in: .whitespaces))?",
                detail: "Stops \(processNames(tree)), so nothing restarts the server.",
                actions: [("Stop", ["signal-confirm", "TERM", shown]), ("Force", ["signal-confirm", "KILL", shown])]
            )

        case "signal-confirm":
            let signal = try argument(0) == "KILL" ? SIGKILL : SIGTERM
            let shown = decodeTargets(try argument(1))

            return closing(confirmSheetId, try stopOptimistically(shown, name: "The process") { try send(signal, to: $0) })

        case "restart":
            let row = try requireRow(optionalArgument(0))

            guard let group = row.group, group.kind == .app else {
                return notice("Only apps can be restarted.")
            }

            try requireUnprotected(row)
            let shown = targets([group.mainPid])
            _ = try liveTargets(shown, name: group.title)
            try restartApp(group, startTime: shown[0].startTime)

            if !waitUntilGone(shown[0], timeout: restartExitTimeout) {
                session.pending = addingStops(session.pending, [PendingStop(pid: shown[0].pid, startTime: shown[0].startTime, since: Date())])
            }

            return try refresh()

        case "restart-wait":
            try waitAndReopen(pid: Int32(try argument(0)) ?? 0, startTime: UInt64(try argument(1)) ?? 0, bundle: try argument(2))

            return nil

        case "menu":
            return actionPanel(for: try requireRow(optionalArgument(0)))

        case "menu-run":
            let forwarded = try panelCommand(arguments)

            return closing(actionPanelId, try dispatch(forwarded.command, forwarded.arguments) ?? [:])

        case "copy-pid":
            let row = try requireRow(optionalArgument(0))

            return finish("copy", String(row.pid))

        case "copy-command":
            let row = try requireRow(optionalArgument(0))

            return finish("copy-concealed", snapshot.record(row.pid)?.arguments ?? row.title)

        case "copy", "copy-url", "open-url":
            let row = try requireRow(optionalArgument(0))

            guard let url = browserURL(for: row.listener?.port) else {
                return command == "copy" ? finish("copy", String(row.pid)) : [:]
            }

            return finish(command == "open-url" ? "open-url" : "copy", url)

        case "open-folder", "open-rex":
            let row = try requireRow(optionalArgument(0))

            guard let folder = row.folder else {
                return notice("\(row.title) has no project folder.")
            }

            return finish(command, folder)

        case "finish":
            let action = optionalArgument(0)
            let text = unescapePlaceholders(optionalArgument(1))
            appendTrace("\(Date()) action=\(action) (\(text.count) characters)", to: Paths.finishTrace)

            switch action {
            case "copy", "copy-concealed":
                guard writeTextToPasteboard(text, concealed: action == "copy-concealed") else {
                    throw CommandError(description: "Couldn't put the text on the pasteboard.")
                }
            case "open-url":
                try openURL(text)
            case "open-folder":
                try revealInFinder(text)
            case "open-rex":
                try openInRex(text)
            default:
                throw CommandError(description: "Unknown finish action \(action)")
            }

            return nil

        default:
            throw CommandError(description: "Unknown command \(command)")
        }
    }

    return try dispatch(command, Array(commandLine.dropFirst()))
}

do {
    if let output = try run() {
        emit(output)
    }
} catch {
    FileHandle.standardError.write(Data("processes: \(error)\n".utf8))

    if let command = CommandLine.arguments.dropFirst().first, command == "finish" || command == "restart-wait" {
        appendTrace("\(Date()) \(command) failed: \(error)", to: Paths.finishTrace)
        exit(0)
    }

    emit(notice("\(error)"))
    exit(1)
}
