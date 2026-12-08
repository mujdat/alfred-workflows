import Foundation

let helper = "bin/clipboard"
private let titleLength = 80

private let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateStyle = .medium
    formatter.timeStyle = .medium
    formatter.doesRelativeDateFormatting = true

    return formatter
}()

private func title(for entry: Entry) -> String {
    if let secretLabel = entry.secretLabel {
        return maskedTitle(secretLabel)
    }

    return escapePlaceholders(rawTitle(for: entry))
}

private func rawTitle(for entry: Entry) -> String {
    switch entry.kind {
    case .image:
        guard let size = imagePixelSize(entry) else {
            return "Image"
        }

        return "Image (\(size.width)×\(size.height))"
    case .file:
        let names = entry.filePaths.map { ($0 as NSString).lastPathComponent }

        return names.count > 1 ? "\(names[0]) +\(names.count - 1)" : names.first ?? "File"
    default:
        let firstLine = entry.text.prefix(400)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init) ?? ""

        return firstLine.count > titleLength ? String(firstLine.prefix(titleLength)) + "…" : firstLine
    }
}

private let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.timeStyle = .short

    return formatter
}()

private let dayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateStyle = .medium
    formatter.doesRelativeDateFormatting = true

    return formatter
}()

private func thumbnailImage(for entry: Entry) -> JSON? {
    guard entry.kind == .image, let thumbnail = thumbnail(for: entry) else {
        return nil
    }

    return ["type": "file", "src": thumbnail.path]
}

private func colorHex(_ entry: Entry) -> String? {
    guard entry.kind == .color else {
        return nil
    }

    return parseColor(entry.text.trimmingCharacters(in: .whitespacesAndNewlines))?.hex
}

private func subtitle(for entry: Entry) -> String {
    let when = Calendar.current.isDateInToday(entry.date) ? timeFormatter.string(from: entry.date) : dayFormatter.string(from: entry.date)

    return [escapePlaceholders(entry.app), when].filter { !$0.isEmpty }.joined(separator: ", ")
}

func accessibilityLabel(for entry: Entry) -> String {
    let states = [entry.isPinned ? "pinned" : nil, entry.isEdited ? "edited" : nil].compactMap { $0 }

    return ([entry.kind.label, title(for: entry), subtitle(for: entry)] + states)
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
}

private func row(_ entry: Entry) -> JSON {
    let thumbnail = thumbnailImage(for: entry)
    let swatch = colorHex(entry)
    let truncatesMiddle = entry.kind == .link || entry.kind == .file

    return [
        "uid": entry.uid,
        "cell.accessibility": ["label": accessibilityLabel(for: entry)],
        "title.text": title(for: entry),
        "title.font": ["size": 13, "weight": "medium", "monospaced": entry.kind == .code],
        "title.linebreak": truncatesMiddle ? "truncatemiddle" : "truncatetail",
        "subtitle.text": subtitle(for: entry),
        "badge.background": swatch ?? (thumbnail == nil ? entry.kind.shades.tile : "clearColor"),
        "badge.border": ["width": swatch == nil ? 0 : 1, "colour": "separatorColor"],
        "badge.accessibility": ["label": entry.kind.label],
        "icon.image": ["type": "symbol", "src": entry.isSecret ? "key.fill" : entry.kind.symbol],
        "icon.contenttintcolour": entry.kind.shades.glyph,
        "icon.hidden": thumbnail != nil || swatch != nil,
        "thumb.image": thumbnail ?? NSNull(),
        "thumb.hidden": thumbnail == nil,
        "pin.hidden": !entry.isPinned,
        "edit.hidden": !entry.isEdited,
    ]
}

let moreRowUid = "more"

private func moreRow(remaining: Int) -> JSON {
    let count = min(remaining, pageStep)

    return [
        "uid": moreRowUid,
        "cell.accessibility": ["label": "Show \(count) more of \(remaining) older entries"],
        "title.text": "Show \(count) more",
        "title.font": ["size": 13, "weight": "medium", "monospaced": false],
        "title.linebreak": "truncatetail",
        "subtitle.text": "\(remaining.formatted()) older \(remaining == 1 ? "entry" : "entries")",
        "badge.background": "clearColor",
        "badge.border": ["width": 0, "colour": "separatorColor"],
        "badge.accessibility": ["label": "More"],
        "icon.image": ["type": "symbol", "src": "ellipsis"],
        "icon.contenttintcolour": "secondaryLabelColor",
        "icon.hidden": false,
        "thumb.image": NSNull(),
        "thumb.hidden": true,
        "pin.hidden": true,
        "edit.hidden": true,
    ]
}

private func gridCell(_ entry: Entry) -> JSON {
    [
        "uid": entry.uid,
        "cell.accessibility": ["label": accessibilityLabel(for: entry)],
        "thumb.image": thumbnailImage(for: entry) ?? NSNull(),
    ]
}

private func sizeFacts(_ entry: Entry) -> String {
    switch entry.kind {
    case .image:
        let bytes = (try? entry.imagePath?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? nil
        let size = imagePixelSize(entry).map { "\($0.width)×\($0.height)" } ?? "Unknown size"

        guard let bytes else {
            return size
        }

        return "\(size), \(Int64(bytes).formatted(.byteCount(style: .file).locale(Locale(identifier: "en_US"))))"
    case .file:
        let count = entry.filePaths.count
        let missing = entry.filePaths.filter { !FileManager.default.fileExists(atPath: $0) }.count

        return missing > 0 ? "\(count) file(s), \(missing) missing on disk" : "\(count) file(s)"
    default:
        let characters = entry.text.count
        let words = entry.text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let lines = entry.text.split(separator: "\n", omittingEmptySubsequences: false).count

        let format = IntegerFormatStyle<Int>.number.locale(Locale(identifier: "en_US"))

        return "\(characters.formatted(format)) characters, \(words.formatted(format)) words, \(lines.formatted(format)) lines"
    }
}

private let previewTextLimit = 10_000

private func previewText(_ entry: Entry) -> String {
    let text = switch entry.kind {
    case .file: entry.filePaths.joined(separator: "\n")
    case .image: cachedOCR(entry) ?? ""
    default: entry.text
    }

    return escapePlaceholders(text.count > previewTextLimit ? String(text.prefix(previewTextLimit)) + "\n…" : text)
}

private func colorDescription(_ color: RGBA) -> String {
    let channels = [color.red, color.green, color.blue].map { String(Int(($0 * 255).rounded())) }
    let alpha = color.alpha < 1 ? String(format: " / %.2f", color.alpha) : ""

    return "rgb(\(channels.joined(separator: " "))\(alpha))"
}

private func emptyStateText(_ session: Session) -> String {
    if !session.query.isEmpty {
        return "Nothing matches “\(escapePlaceholders(session.query))”.\n\nSearch covers text, app names, file paths and text found in images. Try fewer words."
    }

    if let filter = Filter(rawValue: session.filter), filter != .all {
        return "No \(filter.label.lowercased()) in your clipboard history."
    }

    return "Your clipboard history is empty. Copy something and it shows up here."
}

func previewUpdate(_ entry: Entry?, session: Session) -> JSON {
    var ids: JSON = [
        "preview_panel": ["hidden": session.queueVisible],
        "queue_panel": ["hidden": !session.queueVisible],
    ]

    guard let entry else {
        ids["preview_text"] = ["text": emptyStateText(session), "colour": "secondaryLabelColor", "font": ["size": "medium", "monospaced": false], "hidden": false]
        ids["preview_image"] = ["hidden": true]
        ids["preview_color"] = ["hidden": true]
        ids["info_app_icon"] = ["image": NSNull()]
        ids["info_badge_icon"] = ["hidden": true]

        for field in ["info_app", "info_type", "info_date", "info_size", "info_badge"] {
            ids[field] = ["text": ""]
        }

        return ["update": ["ids": ids], "variables": ["selected": ""]]
    }

    let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let badges = [entry.isSecret ? "Secret" : nil, entry.isPinned ? "Pinned" : nil, entry.isEdited ? "Edited" : nil].compactMap { $0 }
    let masksContent = entry.isSecret && session.revealed != entry.uid

    ids["preview_text"] = [
        "text": masksContent ? maskedPreview(entry.secretLabel ?? "") : previewText(entry),
        "colour": masksContent ? "secondaryLabelColor" : "labelColor",
        "font": ["size": "medium", "monospaced": !masksContent && (entry.kind == .code || entry.kind == .file)],
        "hidden": entry.kind == .image || entry.kind == .color,
    ]
    ids["preview_image"] = entry.kind == .image
        ? ["image": ["type": "file", "src": (previewImage(for: entry) ?? entry.imagePath)?.path ?? ""], "hidden": false]
        : ["hidden": true]
    ids["preview_color"] = ["hidden": entry.kind != .color]
    ids["swatch"] = ["background": parseColor(trimmed)?.hex ?? "clearColor"]
    ids["swatch_label"] = ["text": entry.kind == .color ? escapePlaceholders(trimmed) : ""]
    ids["swatch_values"] = ["text": parseColor(trimmed).map(colorDescription) ?? ""]
    ids["info_app_icon"] = ["image": entry.appPath.isEmpty ? ["type": "symbol", "src": "app.dashed"] : ["type": "fileicon", "src": entry.appPath]]
    ids["info_app"] = ["text": entry.app.isEmpty ? "Unknown" : escapePlaceholders(entry.app)]
    ids["info_type"] = ["text": entry.kind.label]
    ids["info_date"] = ["text": dateFormatter.string(from: entry.date)]
    ids["info_size"] = ["text": sizeFacts(entry)]
    ids["info_badge"] = ["text": badges.joined(separator: ", ")]
    ids["info_badge_icon"] = [
        "hidden": badges.isEmpty,
        "image": ["type": "symbol", "src": entry.isSecret ? "key.fill" : entry.isPinned ? "pin.fill" : "pencil"],
        "contenttintcolour": entry.isPinned && !entry.isSecret ? pinColor : "secondaryLabelColor",
    ]

    return ["update": ["ids": ids, "relayout": true], "variables": ["selected": entry.uid]]
}

private func queueRows(_ session: Session) -> [JSON] {
    var rows: [JSON] = []

    for (index, item) in session.pasteQueue.items.enumerated() {
        let entry = item.entry
        let title = item.isTextual
            ? detectSecret(item.text).map(maskedTitle) ?? escapePlaceholders(rawTitle(for: entry))
            : escapePlaceholders(rawTitle(for: entry))

        rows.append([
            "uid": item.id,
            "cell.accessibility": ["label": "Queue item \(index + 1) of \(session.pasteQueue.count), \(entry.kind.label): \(title)"],
            "title.text": "\(index + 1). \(title)",
            "up.enabled": index > 0,
            "down.enabled": index < session.pasteQueue.count - 1,
        ])
    }

    return rows
}

let initialPageSize = 20
let pageStep = 10
let pagePreloadMargin = 3

func isPaged(_ session: Session) -> Bool {
    session.filter == Filter.all.rawValue && session.query.isEmpty
}

func visibleResults(_ entries: [Entry], session: Session) -> [Entry] {
    let matches = search(entries, filter: Filter(rawValue: session.filter) ?? .all, query: session.query)

    return isPaged(session) ? Array(matches.prefix(session.limit)) : matches
}

func pageTail(_ entries: [Entry], session: Session) -> [String] {
    isPaged(session) ? visibleResults(entries, session: session).suffix(pagePreloadMargin).map(\.uid) : []
}

func launchSession(_ session: Session) -> Session {
    var launch = session
    launch.filter = Filter.all.rawValue
    launch.query = ""
    launch.selected = ""
    launch.queueVisible = false
    launch.limit = initialPageSize
    launch.revealed = ""

    return launch
}

struct LaunchMeta: Codable {
    let stamp: String
    let selected: String
    let pageTail: [String]
}

private let bakedComponents = ["sidebar_list", "preview_panel", "filter_pills", "footer_status", "header_icon"]

private func launchStamp(_ session: Session) -> String {
    let modified = { (url: URL) -> String in
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

        return String(date.timeIntervalSinceReferenceDate)
    }
    let overlays = session.overlays.keys.sorted().map { "\($0)=\(contentKey(session.overlays[$0] ?? ""))" }.joined(separator: ",")
    let templates = bakedComponents.map { modified(Paths.components.appending(path: "\($0).json")) }

    let today = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate

    return ([modified(Paths.alfredDatabase), modified(Paths.pins), String(session.alfredPid), contentKey(overlays), isDarkMode ? "dark" : "light", String(today)] + templates)
        .joined(separator: "|")
}

func freshLaunchMeta(_ session: Session) -> LaunchMeta? {
    guard let data = try? Data(contentsOf: Paths.launchMeta),
          let meta = try? JSONDecoder().decode(LaunchMeta.self, from: data),
          meta.stamp == launchStamp(session)
    else {
        return nil
    }

    return meta
}

func writeLaunchCache(_ entries: [Entry], session: Session) {
    let launch = launchSession(session)
    let output = render(entries, session: launch)
    let ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]
    let selected = ((ids["list"] as? JSON)?["select"] as? String) ?? ""
    let meta = try? JSONEncoder().encode(LaunchMeta(stamp: launchStamp(launch), selected: selected, pageTail: pageTail(entries, session: launch)))

    writeBakedScreen(ids, components: bakedComponents, templates: Paths.components, cache: Paths.uiCache, meta: meta, metaFile: Paths.launchMeta)
}

func queueUpdate(_ session: Session) -> JSON {
    [
        "queue_chip": ["text": "Queue \(session.pasteQueue.count)", "hidden": session.pasteQueue.isEmpty],
        "queue_list": ["data": ["src": queueRows(session)], "select": session.pasteQueue.selected],
        "merge_button": ["enabled": session.pasteQueue.mergedText != nil],
        "queue_paste_button": ["enabled": !session.pasteQueue.isEmpty],
        "queue_clear_button": ["enabled": !session.pasteQueue.isEmpty],
    ]
}

func pillUpdates(active: Filter) -> JSON {
    var ids: JSON = [:]

    for filter in Filter.allCases {
        let isActive = filter == active

        ids["pill_\(filter.rawValue)"] = [
            "bordered": isActive,
            "effect": isActive ? "glass" : "default",
            "accessibility": ["label": filter.pillName + (isActive ? ", selected" : "")],
        ]
    }

    return ids
}

func footerStatus(shown: Int, total: Int, session: Session) -> String {
    let isUnfiltered = Filter(rawValue: session.filter) == .all && session.query.isEmpty

    if isUnfiltered {
        return total == 0 ? "No entries" : "\(shown.formatted()) of \(total.formatted()) entries"
    }

    return total == 1 ? "1 match" : "\(total.formatted()) matches"
}

func render(_ entries: [Entry], session: Session) -> JSON {
    let filter = Filter(rawValue: session.filter) ?? .all
    let matchCount = search(entries, filter: filter, query: session.query).count
    let results = visibleResults(entries, session: session)
    let selected = results.first { $0.uid == session.selected } ?? results.first
    let showsGrid = filter == .images
    let remaining = matchCount - results.count
    let rows = results.map(row) + (remaining > 0 ? [moreRow(remaining: remaining)] : [])

    var output = previewUpdate(selected, session: session)
    var ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]

    ids["list"] = ["data": ["src": showsGrid ? [] : rows], "select": selected?.uid ?? "", "hidden": showsGrid]
    ids["footer_status"] = ["text": footerStatus(shown: results.count, total: matchCount, session: session)]
    ids["header_icon"] = ["image": ["type": "file", "src": Paths.headerIcon.path]]
    ids.merge(pillUpdates(active: filter)) { _, new in new }
    ids["grid"] = ["data": ["src": showsGrid ? results.map(gridCell) : []], "select": selected?.uid ?? "", "hidden": !showsGrid]
    ids["empty_label"] = ["hidden": !results.isEmpty]
    ids.merge(queueUpdate(session)) { _, new in new }

    output["update"] = ["ids": ids, "relayout": true]

    return output
}

func editSheet(id: String, title: String, text: String, monospaced: Bool, buttons: [JSON]) -> JSON {
    sizedSheet(id: id, width: 560, height: 340, content: [
        "type": "view",
        "layout": "border",
        "padding": 16,
        "spacing": 12,
        "components": [
            ["type": "label", "text": title, "font": ["size": "large", "weight": "semibold"], "constraints": ["region": "top"]],
            [
                "type": "textarea",
                "id": "\(id)_text",
                "text": escapePlaceholders(text),
                "editable": true,
                "focus": true,
                "bordertype": "none",
                "background": "quaternarySystemFillColor",
                "textinsets": 10,
                "font": ["monospaced": monospaced],
                "constraints": ["region": "centre"],
            ],
            [
                "type": "view",
                "layout": "inline",
                "spacing": 8,
                "constraints": ["region": "bottom", "position": "right"],
                "components": buttons,
            ],
        ],
    ])
}

func finishResponse(_ action: String, uid: String = "", text: String? = nil) -> JSON {
    ["finish": ["variables": ["ck_action": action, "ck_uid": uid], "args": text ?? uid]]
}

func finishAction(_ action: String, uid: String = "", text: String? = nil) -> JSON {
    ["type": "json", "src": finishResponse(action, uid: uid, text: text)]
}

