import Foundation

let helper = "bin/emoji"
let gridColumns = 12
let selectionColor = "alfredSelectedResultBackgroundColor"
let initialPageSize = 240
let pageStep = 240
let frequentLimit = gridColumns * 2

struct GridItem {
    let uid: String
    let emoji: IndexedEmoji
    let isFrequent: Bool
}

private let frequentPrefix = "f:"
private let emojiPrefix = "e:"

func baseEmoji(fromUid uid: String) -> String {
    uid.hasPrefix(frequentPrefix) || uid.hasPrefix(emojiPrefix) ? String(uid.dropFirst(2)) : uid
}

func visibleItems(_ index: [IndexedEmoji], session: Session, preferences: Preferences, now: Date = Date()) -> [GridItem] {
    let scoped = session.group == allGroups ? index : index.filter { $0.group.rawValue == session.group }

    if !session.query.isEmpty {
        return search(scoped, query: session.query).map { GridItem(uid: emojiPrefix + $0.emoji, emoji: $0, isFrequent: false) }
    }

    var items: [GridItem] = []

    if session.group == allGroups {
        var byEmoji: [String: IndexedEmoji] = [:]

        for emoji in index {
            byEmoji[emoji.emoji] = emoji
        }

        for base in frequentEmoji(preferences.usage, limit: frequentLimit, now: now) {
            if let emoji = byEmoji[base] {
                items.append(GridItem(uid: frequentPrefix + base, emoji: emoji, isFrequent: true))
            }
        }
    }

    return items + scoped.map { GridItem(uid: emojiPrefix + $0.emoji, emoji: $0, isFrequent: false) }
}

func displayed(_ emoji: IndexedEmoji, preferences: Preferences) -> String {
    resolvedEmoji(emoji.catalogEntry, tone: preferences.defaultTone, choice: preferences.toneChoices[emoji.emoji])
}

private func cell(_ item: GridItem, preferences: Preferences) -> JSON {
    [
        "uid": item.uid,
        "emoji.text": displayed(item.emoji, preferences: preferences),
        "cell.accessibility": ["label": escapePlaceholders(item.emoji.english + (item.isFrequent ? ", frequently used" : ""))],
    ]
}

func footerText(_ item: GridItem?, preferences: Preferences) -> String {
    guard let item else {
        return ""
    }

    let tones = item.emoji.hasTones ? "   ⌘T for skin tones" : ""

    return escapePlaceholders("\(displayed(item.emoji, preferences: preferences))  \(item.emoji.english)\(tones)")
}

func pageTail(_ items: [GridItem], session: Session) -> [String] {
    items.count > session.limit ? items.prefix(session.limit).suffix(gridColumns).map(\.uid) : []
}

func pillUpdates(active: String) -> JSON {
    var ids: JSON = [:]

    for (id, label) in [(allGroups, "All")] + EmojiGroup.allCases.map({ ($0.rawValue, $0.label) }) {
        let isActive = id == active

        ids["pill_\(id)"] = [
            "bordered": isActive,
            "effect": isActive ? "glass" : "default",
            "accessibility": ["label": label + (isActive ? ", selected" : "")],
        ]
    }

    return ids
}

func toneUpdates(active: SkinTone) -> JSON {
    var ids: JSON = [:]

    for tone in SkinTone.allCases {
        let isActive = tone == active

        ids["ring_\(tone.rawValue)"] = ["border": ["width": isActive ? 2 : 0, "colour": selectionColor]]
        ids["tone_\(tone.rawValue)"] = [
            "contenttintcolour": tone.dotColor,
            "bordered": false,
            "accessibility": ["label": "\(tone.label) skin tone" + (isActive ? ", selected" : "")],
        ]
    }

    return ids
}

func render(_ index: [IndexedEmoji], session: Session, preferences: Preferences) -> JSON {
    let items = visibleItems(index, session: session, preferences: preferences)
    let page = Array(items.prefix(session.limit))
    let selected = page.first { $0.uid == session.selected } ?? page.first

    var ids: JSON = [
        "grid": ["data": ["src": page.map { cell($0, preferences: preferences) }], "select": selected?.uid ?? ""],
        "empty_label": ["hidden": !items.isEmpty],
        "footer_name": ["text": footerText(selected, preferences: preferences)],
        "header_icon": ["image": ["type": "file", "src": Paths.headerIcon.path]],
    ]
    ids.merge(pillUpdates(active: session.group)) { _, new in new }
    ids.merge(toneUpdates(active: preferences.defaultTone)) { _, new in new }

    return ["update": ["ids": ids, "relayout": true], "variables": ["selected": selected?.uid ?? ""]]
}

func launchSession(_ session: Session) -> Session {
    var launch = session
    launch.query = ""
    launch.group = allGroups
    launch.selected = ""
    launch.limit = initialPageSize

    return launch
}

struct LaunchMeta: Codable {
    let stamp: String
    let selected: String
    let pageTail: [String]
}

private let bakedComponents = ["emoji_grid", "filter_pills", "tone_dots", "footer_name", "header_icon"]

private func modified(_ url: URL) -> String {
    let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

    return String(date.timeIntervalSinceReferenceDate)
}

func launchStamp() -> String {
    let templates = bakedComponents.map { modified(Paths.components.appending(path: "\($0).json")) }
    let today = String(Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate)

    return ([indexStamp, modified(Paths.preferences), isDarkMode ? "dark" : "light", today] + templates).joined(separator: "|")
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

func writeLaunchCache(_ index: [IndexedEmoji], session: Session, preferences: Preferences) {
    let launch = launchSession(session)
    let output = render(index, session: launch, preferences: preferences)
    let ids = (output["update"] as? JSON)?["ids"] as? JSON ?? [:]
    let selected = ((ids["grid"] as? JSON)?["select"] as? String) ?? ""
    let tail = pageTail(visibleItems(index, session: launch, preferences: preferences), session: launch)
    let meta = try? JSONEncoder().encode(LaunchMeta(stamp: launchStamp(), selected: selected, pageTail: tail))

    writeBakedScreen(ids, components: bakedComponents, templates: Paths.components, cache: Paths.uiCache, meta: meta, metaFile: Paths.launchMeta)
}
