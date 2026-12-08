import Foundation

private func requireEmoji(_ uid: String, in index: [IndexedEmoji]) throws -> IndexedEmoji {
    let base = baseEmoji(fromUid: uid)

    guard !base.isEmpty, let emoji = index.first(where: { $0.emoji == base }) else {
        throw UsageError(description: "Select an emoji first.")
    }

    return emoji
}

private func run(_ arguments: CommandArguments) throws -> JSON? {
    Paths.ensure()

    let command = try arguments.required(1)
    let changesSession = command != "warm" && command != "finish"

    if changesSession {
        lockSession(Paths.sessionLock)
    }

    var session = Session.load()
    var preferences = Preferences.load()
    let index = try loadIndex()

    defer {
        if changesSession {
            session.save()
        }
    }

    func rerender(rebakesLaunchScreen: Bool = false) -> JSON {
        if rebakesLaunchScreen {
            writeLaunchCache(index, session: session, preferences: preferences)
        }

        let output = render(index, session: session, preferences: preferences)
        session.selected = (output["variables"] as? JSON)?["selected"] as? String ?? ""

        return output
    }

    func use(_ emoji: IndexedEmoji, mode: UseMode) throws -> JSON {
        preferences.recordUse(emoji.emoji)
        try preferences.save()

        return finish(mode, displayed(emoji, preferences: preferences))
    }

    func dispatch(_ arguments: CommandArguments) throws -> JSON? {
        let command = try arguments.required(1)

        switch command {
        case "open":
            session = launchSession(session)
            let query = arguments.optional(2).hasPrefix("{var:") ? "" : arguments.optional(2).trimmingCharacters(in: .whitespaces)

            if !query.isEmpty {
                session.query = query
                var output = rerender()
                var update = output["update"] as? JSON ?? [:]
                var ids = update["ids"] as? JSON ?? [:]
                ids["search"] = ["text": escapePlaceholders(query)]
                update["ids"] = ids
                output["update"] = update

                return output
            }

            if let meta = freshLaunchMeta() {
                session.selected = meta.selected

                return [:]
            }

            return rerender(rebakesLaunchScreen: true)

        case "warm":
            writeLaunchCache(index, session: launchSession(session), preferences: preferences)

            return nil

        case "render":
            let query = arguments.optional(2)

            if query == session.query {
                return [:]
            }

            session.query = query
            session.limit = initialPageSize

            return rerender()

        case "group":
            let group = try arguments.required(2)
            session.group = EmojiGroup(rawValue: group) == nil ? allGroups : group
            session.limit = initialPageSize

            return rerender()

        case "default-tone":
            preferences.defaultTone = SkinTone(rawValue: try arguments.required(2)) ?? .none
            try preferences.save()

            return rerender(rebakesLaunchScreen: true)

        case "select":
            let uid = arguments.optional(2)

            if uid == session.selected {
                return [:]
            }

            session.selected = uid
            let items = visibleItems(index, session: session, preferences: preferences)

            if pageTail(items, session: session).contains(uid) {
                session.limit += pageStep

                return rerender()
            }

            return ["update": ["ids": ["footer_name": ["text": footerText(items.first { $0.uid == uid }, preferences: preferences)]]]]

        case "use":
            return try use(try requireEmoji(arguments.optional(2), in: index), mode: UseMode(rawValue: arguments.optional(3)) ?? .copy)

        case "tones":
            let emoji = try requireEmoji(arguments.optional(2), in: index)

            guard emoji.hasTones else {
                return notice("\(emoji.english) has no skin tones.")
            }

            return toneSheet(emoji, preferences: preferences)

        case "tone-pick":
            let emoji = try requireEmoji(try arguments.required(2), in: index)
            let chosen = try arguments.required(3)

            guard chosen == emoji.emoji || emoji.variants.contains(chosen) else {
                throw UsageError(description: "\(chosen) isn't a skin tone of \(emoji.english).")
            }

            let fromDefault = resolvedEmoji(emoji.catalogEntry, tone: preferences.defaultTone, choice: nil)
            preferences.toneChoices[emoji.emoji] = chosen == fromDefault ? nil : chosen

            return closing(toneSheetId, try use(emoji, mode: UseMode(rawValue: arguments.optional(4)) ?? .copy))

        case "tone-reset":
            let emoji = try requireEmoji(arguments.optional(2), in: index)
            preferences.toneChoices[emoji.emoji] = nil
            try preferences.save()

            return rerender(rebakesLaunchScreen: true)

        case "menu":
            let uid = arguments.optional(2)

            return actionPanel(for: try requireEmoji(uid, in: index), uid: uid, preferences: preferences)

        case "menu-run":
            let forwarded = try arguments.panelCommand()
            let action = try forwarded.required(1)
            let uid = try forwarded.required(2)
            let output: JSON

            switch action {
            case "use-copy", "use-paste":
                output = try use(try requireEmoji(uid, in: index), mode: action == "use-paste" ? .paste : .copy)
            default:
                output = try dispatch(forwarded) ?? [:]
            }

            return closing(actionPanelId, output)

        case "finish":
            let action = arguments.optional(2)
            let text = unescapePlaceholders(arguments.optional(3))

            try? "\(Date()) action=\(action) text=\(text)\n".write(to: Paths.finishTrace, atomically: true, encoding: .utf8)

            guard !text.isEmpty, writeTextToPasteboard(text) else {
                throw UsageError(description: "Couldn't put \"\(text)\" on the pasteboard")
            }

            writeLaunchCache(index, session: launchSession(session), preferences: preferences)

            return nil

        default:
            throw UsageError(description: "Unknown command \(command)")
        }
    }

    return try dispatch(arguments)
}

let arguments = CommandArguments(values: CommandLine.arguments)

do {
    if let output = try run(arguments) {
        emit(output)
    }
} catch {
    FileHandle.standardError.write(Data("emoji: \(error)\n".utf8))

    if arguments.optional(1) == "finish" {
        try? "\(Date()) failed: \(error)\n".write(to: Paths.finishTrace, atomically: true, encoding: .utf8)
        emit(["alfredworkflow": ["arg": "", "variables": ["em_action": "failed"]]])
        exit(0)
    }

    emit(notice("\(error)"))
    exit(1)
}
