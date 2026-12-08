import Foundation

let helper = "bin/teleprompter"

private let english = Locale(identifier: "en_US")

private let dayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = english
    formatter.dateStyle = .medium
    formatter.doesRelativeDateFormatting = true

    return formatter
}()

private func variableSummary(_ count: Int) -> String {
    switch count {
    case 0: "No variables"
    case 1: "1 variable"
    default: "\(count) variables"
    }
}

private func subtitle(for prompt: Prompt) -> String {
    let tags = prompt.tags.map { "#\($0)" }.joined(separator: " ")

    return [tags, variableSummary(variableNames(in: prompt.body).count)].filter { !$0.isEmpty }.joined(separator: ", ")
}

func accessibilityLabel(for prompt: Prompt) -> String {
    let tags = prompt.tags.isEmpty ? nil : "tags \(prompt.tags.joined(separator: ", "))"

    return [prompt.title, tags, variableSummary(variableNames(in: prompt.body).count).lowercased()]
        .compactMap { $0 }
        .joined(separator: ", ")
}

private func row(_ prompt: Prompt) -> JSON {
    let colors = shades(for: prompt)

    return [
        "uid": prompt.id,
        "cell.accessibility": ["label": escapePlaceholders(accessibilityLabel(for: prompt))],
        "title.text": escapePlaceholders(prompt.title),
        "subtitle.text": escapePlaceholders(subtitle(for: prompt)),
        "badge.background": colors.tile,
        "icon.contenttintcolour": colors.glyph,
    ]
}

private func lastUsed(_ record: UsageRecord?) -> String {
    guard let record, record.count > 0 else {
        return "Never"
    }

    return "\(dayFormatter.string(from: record.lastUsed)), \(record.count)×"
}

private func emptyStateText(_ session: Session, libraryIsEmpty: Bool) -> String {
    if libraryIsEmpty {
        return escapePlaceholders("No prompts yet.\n\nPress ⌘N to write one. Put `{name}` in the text wherever a value should go in, like:\n\nReview PR `{pr_id}` according to my review and testing standards.")
    }

    return "Nothing matches “\(escapePlaceholders(session.query))”.\n\nSearch covers titles, tags and prompt text."
}

func previewUpdate(_ prompt: Prompt?, session: Session, libraryIsEmpty: Bool, usage: [String: UsageRecord]) -> JSON {
    var ids: JSON = [:]

    guard let prompt else {
        ids["preview_text"] = ["text": emptyStateText(session, libraryIsEmpty: libraryIsEmpty)]

        for field in ["info_variables", "info_tags", "info_used", "info_file"] {
            ids[field] = ["text": ""]
        }

        return ["update": ["ids": ids], "variables": ["selected": ""]]
    }

    let names = variableNames(in: prompt.body)

    ids["preview_text"] = ["text": escapePlaceholders(previewMarkdown(prompt.body))]
    ids["info_variables"] = ["text": names.isEmpty ? "None" : escapePlaceholders(names.map { "{\($0)}" }.joined(separator: " "))]
    ids["info_tags"] = ["text": prompt.tags.isEmpty ? "None" : escapePlaceholders(prompt.tags.joined(separator: ", "))]
    ids["info_used"] = ["text": lastUsed(usage[prompt.id])]
    ids["info_file"] = ["text": "\(prompt.id).md"]

    return ["update": ["ids": ids, "relayout": true], "variables": ["selected": prompt.id]]
}

func footerStatus(shown: Int, total: Int, session: Session) -> String {
    if session.query.isEmpty {
        return total == 1 ? "1 prompt" : "\(total) prompts"
    }

    return shown == 1 ? "1 match" : "\(shown) matches"
}

func render(_ library: [Prompt], session: Session, usage: [String: UsageRecord]) -> JSON {
    let results = library.filter { matches($0, query: session.query) }
    let selected = results.first { $0.id == session.selected } ?? results.first

    var output = previewUpdate(selected, session: session, libraryIsEmpty: library.isEmpty, usage: usage)
    var ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]

    ids["list"] = ["data": ["src": results.map(row)], "select": selected?.id ?? ""]
    ids["empty_label"] = ["hidden": !results.isEmpty]
    ids["empty_text"] = ["text": library.isEmpty ? "No Prompts Yet" : "No Matching Prompts"]
    ids["footer_status"] = ["text": footerStatus(shown: results.count, total: library.count, session: session)]
    ids["header_icon"] = ["image": ["type": "file", "src": Paths.headerIcon.path]]

    output["update"] = ["ids": ids, "relayout": true]

    return output
}

func launchSession(_ session: Session) -> Session {
    var launch = session
    launch.query = ""
    launch.selected = ""

    return launch
}

struct LaunchMeta: Codable {
    let stamp: String
    let selected: String
}

private let bakedComponents = ["sidebar_list", "preview_panel", "footer_status", "header_icon"]

private func modified(_ url: URL) -> String {
    let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

    return String(date.timeIntervalSinceReferenceDate)
}

private func launchStamp() -> String {
    let files = promptIds().sorted().map { "\($0)@\(modified(promptFile($0)))" }
    let templates = bakedComponents.map { modified(Paths.components.appending(path: "\($0).json")) }
    let today = String(Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate)

    return ([Paths.prompts.path] + files + templates + [modified(Paths.usage), isDarkMode ? "dark" : "light", today])
        .joined(separator: "|")
}

func freshLaunchMeta() -> LaunchMeta? {
    guard let data = try? Data(contentsOf: Paths.launchMeta),
          let meta = try? JSONDecoder().decode(LaunchMeta.self, from: data),
          meta.stamp == launchStamp()
    else {
        return nil
    }

    return meta
}

func writeLaunchCache(_ library: [Prompt], session: Session, usage: [String: UsageRecord]) {
    let output = render(library, session: launchSession(session), usage: usage)
    let ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]
    let selected = ((ids["list"] as? JSON)?["select"] as? String) ?? ""
    let meta = try? JSONEncoder().encode(LaunchMeta(stamp: launchStamp(), selected: selected))

    writeBakedScreen(ids, components: bakedComponents, templates: Paths.components, cache: Paths.uiCache, meta: meta, metaFile: Paths.launchMeta)
}
