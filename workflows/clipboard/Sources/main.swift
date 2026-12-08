import Foundation

private func requireEntry(_ uid: String, _ session: Session, _ pins: PinStore) throws -> Entry {
    if uid == moreRowUid || uid.isEmpty {
        throw UsageError(description: "Select an entry first.")
    }

    guard let entry = try findEntry(uid, session: session, pins: pins) else {
        throw UsageError(description: "Entry \(uid) is no longer in the history")
    }

    return entry
}

private func merged(_ base: JSON, _ extra: JSON) -> JSON {
    base.merging(extra) { first, _ in first }
}

private func run(_ arguments: CommandArguments) throws -> JSON? {
    Paths.ensure()

    let command = try arguments.required(1)
    let changesSession = commandChangesSession(command, action: arguments.optional(2))

    if changesSession {
        lockSession(Paths.sessionLock)
    }

    var session = Session.load()
    let pins = try PinStore()

    defer {
        if changesSession {
            session.save()
        }
    }

    func rerender(_ loaded: [Entry]? = nil, rebakesLaunchScreen: Bool = false) throws -> JSON {
        let entries = try loaded ?? loadEntries(session: session, pins: pins)

        if rebakesLaunchScreen {
            writeLaunchCache(entries, session: session)
        }

        let output = render(entries, session: session)
        session.pageTail = pageTail(entries, session: session)
        session.selected = (output["variables"] as? JSON)?["selected"] as? String ?? ""

        return output
    }

    func showMore() throws -> JSON {
        let entries = try loadEntries(session: session, pins: pins)
        let firstNew = session.limit
        session.limit += pageStep
        session.selected = visibleResults(entries, session: session).dropFirst(firstNew).first?.uid ?? ""

        return try rerender(entries)
    }

    func startQueue() -> JSON? {
        guard !session.queue.isEmpty else {
            return notice("The queue is empty")
        }

        return finishAction(queuePasteAction, text: "queue")["src"] as? JSON
    }

    func dispatch(_ arguments: CommandArguments) throws -> JSON? {
        let command = try arguments.required(1)

        switch command {
        case "open":
            session = launchSession(session)

            if let meta = freshLaunchMeta(session) {
                session.selected = meta.selected
                session.pageTail = meta.pageTail

                return session.queue.isEmpty ? [:] : ["update": ["ids": queueUpdate(session)]]
            }

            return try rerender(rebakesLaunchScreen: true)

        case "warm":
            try? FileManager.default.removeItem(at: Paths.legacyKinds)
            let entries = try loadEntries(session: session, pins: pins, pruneKinds: true)
            pruneCache(entries)
            writeLaunchCache(entries, session: session)

            for entry in entries where entry.kind == .image && isWithinBackgroundImageLimits(entry) {
                _ = thumbnail(for: entry)
                _ = previewImage(for: entry)
                _ = try? recognizeText(entry)
            }

            return nil

        case "render":
            let filter = Filter(rawValue: try arguments.required(2)).map(\.rawValue) ?? session.filter
            let query = arguments.optional(3)

            if filter == session.filter && query == session.query {
                return [:]
            }

            session.filter = filter
            session.query = query
            session.limit = initialPageSize

            return try rerender()

        case "filter":
            let filter = Filter(rawValue: try arguments.required(2)) ?? .all
            session.filter = filter.rawValue
            session.limit = initialPageSize

            return try rerender()

        case "preview":
            let uid = try arguments.selectedUid(session)

            if uid == session.selected {
                return [:]
            }

            if uid == moreRowUid {
                return try showMore()
            }

            session.selected = uid

            if isPaged(session), session.pageTail.contains(uid) {
                let entries = try loadEntries(session: session, pins: pins)

                if entries.count > session.limit {
                    session.limit += pageStep

                    return try rerender(entries)
                }
            }

            return previewUpdate(try findEntry(uid, session: session, pins: pins), session: session)

        case "enter":
            if session.queueVisible {
                return startQueue()
            }

            let uid = try arguments.selectedUid(session)

            if uid == moreRowUid {
                return try showMore()
            }

            let entry = try requireEntry(uid, session, pins)

            return finishAction("paste", uid: entry.uid)["src"] as? JSON

        case "reveal":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            guard entry.isSecret else {
                return [:]
            }

            session.revealed = session.revealed == entry.uid ? "" : entry.uid

            return previewUpdate(entry, session: session)

        case "menu":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            return actionPanel(for: entry, queueCount: session.queue.count)

        case "menu-run":
            let forwarded = try arguments.panelCommand()
            let action = try forwarded.required(1)
            let uid = try forwarded.required(2)
            var output: JSON

            if let finishing = finishingAction(action) {
                output = finishAction(finishing, uid: uid)["src"] as? JSON ?? [:]
            } else {
                output = try dispatch(forwarded) ?? [:]
            }

            var sheet = output["sheet"] as? JSON ?? [:]
            sheet["close"] = actionPanelId
            output["sheet"] = sheet

            return output

        case "pin":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            guard entry.isTextual else {
                return notice("Only text entries can be pinned")
            }

            if let secretLabel = entry.secretLabel, !entry.isPinned {
                return notice("This entry looks like a secret (\(secretLabel)). Pins never expire, so secrets can't be pinned.")
            }

            if entry.isPinned {
                try pins.remove(text: entry.original)
                session.selected = ""
            } else {
                try pins.add(text: entry.text, app: entry.app, appPath: entry.appPath)
                session.overlays[entry.overlayKey] = nil
                session.selected = try pins.all().first { $0.text == entry.text }.map { "p:\($0.id)" } ?? ""
            }

            return try rerender(rebakesLaunchScreen: true)

        case "edit":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            guard entry.isTextual else {
                return notice("Only text entries can be edited")
            }

            return editSheet(
                id: "edit",
                title: "Edit",
                text: entry.text,
                monospaced: entry.kind == .code,
                buttons: [
                    sheetButton("Cancel", action: closeSheet("edit")),
                    sheetButton("Done", shortcut: "⌘↩", action: [
                        "type": "script", "src": helper, "args": ["edit-save", entry.uid, "{value:edit_text.text}"],
                    ]),
                ]
            )

        case "edit-save":
            let entry = try requireEntry(try arguments.required(2), session, pins)
            let text = unescapePlaceholders(try arguments.required(3))
            session.overlays[entry.overlayKey] = text == entry.original ? nil : text

            return merged(try rerender(rebakesLaunchScreen: true), ["sheet": ["close": "edit"]])

        case "revert":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)
            session.overlays[entry.overlayKey] = nil

            return try rerender(rebakesLaunchScreen: true)

        case "clean-link", "join-lines":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            if command == "clean-link" && entry.kind != .link {
                return notice("Clean Link works on links only")
            }

            guard entry.isTextual else {
                return notice("Only text entries can be transformed")
            }

            let transformed = command == "clean-link" ? cleanLink(entry.text) : joinWrappedLines(entry.text)
            session.overlays[entry.overlayKey] = transformed == entry.original ? nil : transformed

            return try rerender(rebakesLaunchScreen: true)

        case "ocr":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            guard entry.kind == .image else {
                return notice("Extract Text works on images only")
            }

            let text = try recognizeText(entry)

            return editSheet(
                id: "ocr",
                title: text.isEmpty ? "No text found" : "Extracted Text",
                text: text,
                monospaced: false,
                buttons: [
                    sheetButton("Cancel", action: closeSheet("ocr")),
                    sheetButton("Copy", shortcut: "⌘C", action: finishAction("copy-text", text: "{value:ocr_text.text}")),
                    sheetButton("Paste", shortcut: "⌘↩", action: finishAction("paste-text", text: "{value:ocr_text.text}")),
                ]
            )

        case "queue-add":
            let entry = try requireEntry(try arguments.selectedUid(session), session, pins)

            guard let item = QueueItem(from: entry) else {
                return notice("This entry can't be queued")
            }

            session.pasteQueue.add(item)

            return try rerender()

        case "queue-move":
            guard session.queueVisible else {
                return [:]
            }

            session.pasteQueue.move(id: try arguments.required(2), by: try arguments.required(3) == "up" ? -1 : 1)

            return try rerender()

        case "queue-remove":
            let id = try arguments.required(2)

            guard session.queueVisible, session.queue.contains(where: { $0.id == id }) else {
                return [:]
            }

            session.pasteQueue.remove(id: id)

            return try rerender()

        case "queue-toggle":
            session.queueVisible = !session.queueVisible && !session.queue.isEmpty

            return try rerender()

        case "queue-clear":
            session.pasteQueue.clear()

            return try rerender()

        case "queue-start":
            return startQueue()

        case "queue-next":
            return queuePasteResult(pasteQueued(&session))

        case "merge":
            guard !session.queue.isEmpty else {
                return notice("The queue is empty")
            }

            guard let text = session.pasteQueue.mergedText else {
                return notice("Merge and Paste works on text only. Remove the images and files, or paste one at a time.")
            }

            session.pasteQueue.clear()

            return ["finish": ["args": escapePlaceholders(text), "variables": ["ck_action": "paste-text", "ck_uid": ""]]]

        case "finish":
            let action = try arguments.required(2)
            let listUid = arguments.optional(3)
            let text = unescapePlaceholders(arguments.optional(4))
            let gridUid = arguments.optional(5)
            let uid = session.filter == Filter.images.rawValue && !gridUid.isEmpty ? gridUid : listUid

            let trace = "\(Date()) action=\(action) uid=\(uid) text=\(text.count) chars\n"
            try? trace.write(to: Paths.finishTrace, atomically: true, encoding: .utf8)

            switch action {
            case "copy", "paste":
                try writeToPasteboard(try requireEntry(uid, session, pins))
            case "copy-text", "paste-text":
                writeTextToPasteboard(text)
            case "quicklook":
                quickLook(try requireEntry(uid, session, pins))
            case queuePasteAction:
                return pasteQueued(&session) ? nil : queuePasteResult(false)
            default:
                break
            }

            return nil

        default:
            throw UsageError(description: "Unknown command \(command)")
        }

    }

    return try dispatch(arguments)
}

let arguments = CommandArguments(values: CommandLine.arguments)

if arguments.optional(1) == "panel" {
    runPanel()
}

do {
    if let output = try run(arguments) {
        emit(output)
    }
} catch {
    FileHandle.standardError.write(Data("clipboard: \(error)\n".utf8))

    if arguments.optional(1) == "queue-next" {
        recordFinishFailure(error)
        showPanel(queuePasteFailedNotice)
        emit(queuePasteResult(false))
        exit(0)
    }

    if arguments.optional(1) == "finish" {
        recordFinishFailure(error)
        emit(["alfredworkflow": ["arg": "", "variables": ["ck_action": "failed"]]])
        exit(0)
    }

    emit(notice("\(error)"))
    exit(1)
}
