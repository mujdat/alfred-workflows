import AppKit
import Foundation

let bundleId = "dev.mujdat.emoji"
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let package = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let workflow = package.deletingLastPathComponent()
    static let bundledData = workflow.appending(path: "data")
    static let emojiTest = bundledData.appending(path: "emoji-test.txt")
    static let appleNames = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/CoreEmoji.framework/Versions/A/Resources")
    static let data = home.appending(path: "Library/Application Support/Alfred/Workflow Data/\(bundleId)")
    static let preferences = data.appending(path: "preferences.json")
    static let cache = home.appending(path: "Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/\(bundleId)")
    static let index = cache.appending(path: "index.json")
    static let session = cache.appending(path: "session.json")
    static let sessionLock = cache.appending(path: "session.lock")
    static let finishTrace = cache.appending(path: "finish.last")
    static let uiCache = package.appending(path: "cache")
    static let launchMeta = uiCache.appending(path: "launch.json")
    static let components = package.appending(path: "components")
    static let headerIcon = package.appending(path: "header-icon.tiff")

    static func ensure() {
        for directory in [data, cache, uiCache] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

struct Preferences: Codable {
    var defaultTone = SkinTone.none
    var toneChoices: [String: String] = [:]
    var usage: [String: UsageRecord] = [:]

    static func load() -> Preferences {
        guard let data = try? Data(contentsOf: Paths.preferences) else {
            return Preferences()
        }

        return (try? JSONDecoder().decode(Preferences.self, from: data)) ?? Preferences()
    }

    func save() throws {
        try JSONEncoder().encode(self).write(to: Paths.preferences, options: .atomic)
    }

    mutating func recordUse(_ base: String) {
        var record = usage[base] ?? UsageRecord()
        record.count += 1
        record.lastUsed = Date()
        usage[base] = record
    }
}

extension Preferences {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        defaultTone = try container.decodeIfPresent(SkinTone.self, forKey: .defaultTone) ?? .none
        toneChoices = try container.decodeIfPresent([String: String].self, forKey: .toneChoices) ?? [:]
        usage = try container.decodeIfPresent([String: UsageRecord].self, forKey: .usage) ?? [:]
    }
}

let allGroups = "all"

struct Session: Codable {
    var query = ""
    var group = allGroups
    var selected = ""
    var limit = initialPageSize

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
        query = try container.decodeIfPresent(String.self, forKey: .query) ?? ""
        group = try container.decodeIfPresent(String.self, forKey: .group) ?? allGroups
        selected = try container.decodeIfPresent(String.self, forKey: .selected) ?? ""
        limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? initialPageSize
    }
}

private struct IndexFile: Codable {
    let stamp: String
    let emoji: [IndexedEmoji]
}

private func modified(_ url: URL) -> String {
    let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])

    return "\(values?.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0):\(values?.fileSize ?? 0)"
}

private let indexFormat = 2

var indexStamp: String {
    let files = ((try? FileManager.default.contentsOfDirectory(at: Paths.bundledData, includingPropertiesForKeys: nil)) ?? [])
        .map(\.lastPathComponent).sorted().map { "\($0)@\(modified(Paths.bundledData.appending(path: $0)))" }

    return "\(indexFormat)|\(ProcessInfo.processInfo.operatingSystemVersionString)|" + files.joined(separator: ",")
}

private func appleNames(_ language: String) -> [String: String] {
    let names = NSDictionary(contentsOf: Paths.appleNames.appending(path: "\(language).lproj/AppleName.strings")) as? [String: String] ?? [:]
    var byKey: [String: String] = [:]

    for (emoji, name) in names {
        byKey[toneKey(emoji)] = name
    }

    return byKey
}

private func cldrKeywords() -> [String: [String]] {
    var keywords: [String: [String]] = [:]

    for file in ["cldr-en", "cldr-en-derived", "cldr-de", "cldr-de-derived"] {
        guard let data = try? Data(contentsOf: Paths.bundledData.appending(path: "\(file).json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let section = root.values.first as? [String: Any],
              let annotations = section["annotations"] as? [String: [String: [String]]]
        else {
            continue
        }

        for (emoji, annotation) in annotations where !hasSkinTone(emoji) {
            keywords[toneKey(emoji), default: []] += annotation["default"] ?? []
        }
    }

    return keywords
}

func buildIndex() throws -> [IndexedEmoji] {
    let text = try String(contentsOf: Paths.emojiTest, encoding: .utf8)
    let english = appleNames("en")
    let german = appleNames("de")
    let keywords = cldrKeywords()
    var index: [IndexedEmoji] = []

    for entry in parseEmojiTest(text) where rendersNatively(entry.emoji) {
        let key = toneKey(entry.emoji)

        index.append(IndexedEmoji(
            emoji: entry.emoji,
            group: entry.group,
            english: english[key] ?? entry.unicodeName,
            unicodeName: entry.unicodeName,
            german: german[key] ?? "",
            keywords: keywords[key] ?? [],
            colors: dominantColors(glyphPixels(entry.emoji)),
            variants: entry.variants.filter(rendersNatively)
        ))
    }

    return index
}

func loadIndex() throws -> [IndexedEmoji] {
    let stamp = indexStamp

    if let data = try? Data(contentsOf: Paths.index),
       let file = try? JSONDecoder().decode(IndexFile.self, from: data),
       file.stamp == stamp {
        return file.emoji
    }

    let emoji = try buildIndex()
    try JSONEncoder().encode(IndexFile(stamp: stamp, emoji: emoji)).write(to: Paths.index, options: .atomic)

    return emoji
}
