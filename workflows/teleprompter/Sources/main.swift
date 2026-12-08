import Foundation

private func uiText(_ arguments: CommandArguments, _ index: Int) -> String {
    unescapePlaceholders(arguments.optional(index)).trimmingCharacters(in: .whitespacesAndNewlines)
}

private func run(_ arguments: CommandArguments) throws -> JSON? {
    Paths.ensure()

    let command = try arguments.required(1)
    let changesSession = command != "warm" && command != "finish"

    if changesSession {
        lockSession(Paths.sessionLock)
    }

    var session = Session.load()

    defer {
        if changesSession {
            session.save()
        }
    }

    func rerender(rebakesLaunchScreen: Bool = false) -> JSON {
        let library = loadLibrary()
        let usage = Usage.load()

        if rebakesLaunchScreen {
            writeLaunchCache(library, session: session, usage: usage)
        }

        let output = render(library, session: session, usage: usage)
        session.selected = (output["variables"] as? JSON)?["selected"] as? String ?? ""

        return output
    }

    func showSaved(_ id: String) -> JSON {
        session.selected = id
        session.query = ""
        var output = rerender(rebakesLaunchScreen: true)
        var update = output["update"] as? JSON ?? [:]
        var ids = update["ids"] as? JSON ?? [:]
        ids["search"] = ["text": ""]
        update["ids"] = ids
        output["update"] = update

        return output
    }

    func use(_ prompt: Prompt, mode: UseMode) -> JSON {
        let asked = askedVariables(prompt)

        guard asked.isEmpty else {
            return fillSheet(prompt, variables: asked)
        }

        Usage.record(prompt.id)

        return finish(mode.rawValue, fill(prompt.body, values: automaticValues(prompt)))
    }

    func dispatch(_ arguments: CommandArguments) throws -> JSON? {
        let command = try arguments.required(1)

        switch command {
        case "open":
            session = launchSession(session)

            if let meta = freshLaunchMeta() {
                session.selected = meta.selected

                return [:]
            }

            return rerender(rebakesLaunchScreen: true)

        case "warm":
            writeLaunchCache(loadLibrary(), session: launchSession(session), usage: Usage.load())

            return nil

        case "render":
            let query = arguments.optional(2)

            if query == session.query {
                return [:]
            }

            session.query = query

            return rerender()

        case "preview":
            let id = arguments.optional(2)

            if id == session.selected {
                return [:]
            }

            session.selected = id

            return previewUpdate(loadPrompt(id), session: session, libraryIsEmpty: promptIds().isEmpty, usage: Usage.load())

        case "use":
            let id = arguments.optional(2)
            let mode = UseMode(rawValue: arguments.optional(3)) ?? .paste

            if id.isEmpty && promptIds().isEmpty {
                return editorSheet(nil)
            }

            return use(try requirePrompt(id), mode: mode)

        case "fill-run":
            let prompt = try requirePrompt(try arguments.required(2))
            let mode = UseMode(rawValue: try arguments.required(3)) ?? .paste
            let typed = fillValues(askedVariables(prompt), arguments: Array(arguments.values.dropFirst(4)))
            let values = automaticValues(prompt).merging(typed) { _, typed in typed }

            Usage.record(prompt.id)

            return fillResult(prompt, mode: mode, values: values)

        case "new":
            return editorSheet(nil)

        case "edit":
            return editorSheet(try requirePrompt(arguments.optional(2)))

        case "editor-variables":
            let names = variableNames(in: unescapePlaceholders(arguments.optional(2)))

            return ["update": ["ids": chipUpdates(names), "relayout": true]]

        case "editor-save":
            let existingId = arguments.optional(2)
            let title = uiText(arguments, 3)
            let tags = parseTags(uiText(arguments, 4))
            let body = uiText(arguments, 5)

            if title.isEmpty && body.isEmpty {
                return ["sheet": ["close": editorSheetId]]
            }

            let resolvedTitle = title.isEmpty ? "Untitled" : title
            let existing = existingId.isEmpty ? nil : loadPrompt(existingId)
            let id = fileId(forTitle: resolvedTitle, existing: existing, ids: promptIds())
            let prompt = Prompt(id: id, title: resolvedTitle, tags: tags, variables: existing?.variables ?? [], body: body)

            try savePrompt(prompt)

            var removalFailure: Error? = nil

            if let existing, existing.id != id {
                do {
                    try FileManager.default.removeItem(at: promptFile(existing.id))
                    Usage.rename(existing.id, to: id)
                } catch {
                    removalFailure = error
                }
            }

            let output = showSaved(id)

            if let removalFailure, let existing {
                return closing(editorSheetId, output.merging(notice("Saved as \(id).md, but \(existing.id).md couldn't be removed, so both are in the list: \(removalFailure.localizedDescription)")) { _, new in new })
            }
            let previousNames = Set(existing.map { variableNames(in: $0.body) } ?? [])
            let introduced = variableNames(in: body).filter { !previousNames.contains($0) }

            if !introduced.isEmpty {
                return closing(editorSheetId, output.merging(variablesSheet(prompt, variables: effectiveVariables(prompt))) { _, new in new })
            }

            return closing(editorSheetId, output)

        case "variables":
            let prompt = try requirePrompt(arguments.optional(2))
            let variables = effectiveVariables(prompt)

            guard !variables.isEmpty else {
                return notice("“\(prompt.title)” has no variables. Add one by writing {name} in its text (⌘E).")
            }

            return variablesSheet(prompt, variables: variables)

        case "variables-save":
            var prompt = try requirePrompt(try arguments.required(2))
            var settings: [Variable] = []
            var index = 3

            while index + 4 < arguments.values.count {
                settings.append(Variable(
                    name: arguments.values[index],
                    type: VariableType(rawValue: pickerValue(arguments.values[index + 1])) ?? .text,
                    label: uiText(arguments, index + 2),
                    defaultValue: uiText(arguments, index + 3),
                    options: parseOptions(uiText(arguments, index + 4))
                ))
                index += 5
            }

            prompt.variables = settings
            try savePrompt(prompt)

            return closing(variablesSheetId, showSaved(prompt.id))

        case "duplicate":
            let original = try requirePrompt(arguments.optional(2))
            var copy = original
            copy.title = "\(original.title) Copy"
            copy.id = slug(copy.title, taken: Set(promptIds()))
            try savePrompt(copy)

            return showSaved(copy.id)

        case "delete":
            return deleteSheet(try requirePrompt(arguments.optional(2)))

        case "delete-confirm":
            let prompt = try requirePrompt(try arguments.required(2))
            let visible = loadLibrary().filter { matches($0, query: session.query) }
            let position = visible.firstIndex { $0.id == prompt.id } ?? 0
            let neighbors = visible.filter { $0.id != prompt.id }

            try trashPrompt(prompt.id)
            session.selected = neighbors.isEmpty ? "" : neighbors[min(position, neighbors.count - 1)].id

            return closing(deleteSheetId, rerender(rebakesLaunchScreen: true))

        case "open-file":
            let prompt = try requirePrompt(arguments.optional(2))

            return finish("open", promptFile(prompt.id).path)

        case "menu":
            return actionPanel(for: try requirePrompt(arguments.optional(2)))

        case "menu-run":
            let forwarded = try arguments.panelCommand()
            let action = try forwarded.required(1)
            let id = try forwarded.required(2)
            let output: JSON

            switch action {
            case "use-paste", "use-copy":
                output = use(try requirePrompt(id), mode: action == "use-copy" ? .copy : .paste)
            default:
                output = try dispatch(forwarded) ?? [:]
            }

            return closing(actionPanelId, output)

        case "finish":
            let action = arguments.optional(2)
            let text = unescapePlaceholders(arguments.optional(3))

            try? "\(Date()) action=\(action) text=\(text.count) chars\n".write(to: Paths.finishTrace, atomically: true, encoding: .utf8)

            switch action {
            case "paste", "copy":
                guard writeTextToPasteboard(text) else {
                    throw UsageError(description: "Couldn't write to the pasteboard")
                }
            case "open":
                openInDefaultEditor(text)
            default:
                throw UsageError(description: "Unknown finish action \(action)")
            }

            writeLaunchCache(loadLibrary(), session: launchSession(session), usage: Usage.load())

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
    FileHandle.standardError.write(Data("teleprompter: \(error)\n".utf8))

    if arguments.optional(1) == "finish" {
        try? "\(Date()) finish failed: \(error)\n".write(to: Paths.finishTrace, atomically: true, encoding: .utf8)
        emit(["alfredworkflow": ["arg": "", "variables": ["tp_action": "failed"]]])
        exit(0)
    }

    emit(notice("\(error)"))
    exit(1)
}
