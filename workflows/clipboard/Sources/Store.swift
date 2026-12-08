import AppKit
import CryptoKit
import Foundation

let bundleId = "dev.mujdat.clipboard"
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let alfredDatabase = home.appending(path: "Library/Application Support/Alfred/Databases/clipboard.alfdb")
    static let alfredData = home.appending(path: "Library/Application Support/Alfred/Databases/clipboard.alfdb.data")
    static let data = home.appending(path: "Library/Application Support/Alfred/Workflow Data/\(bundleId)")
    static let cache = home.appending(path: "Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/\(bundleId)")
    static let pins = data.appending(path: "pins.sqlite")
    static let session = cache.appending(path: "session.json")
    static let sessionLock = cache.appending(path: "session.lock")
    static let finishTrace = cache.appending(path: "finish.last")
    static let hudMessage = cache.appending(path: "hud.json")
    static let hudLock = cache.appending(path: "hud.lock")
    static let thumbnails = cache.appending(path: "thumbs")
    static let ocr = cache.appending(path: "ocr")
    static let previews = cache.appending(path: "previews")
    static let kinds = cache.appending(path: "kinds-v2.json")
    static let legacyKinds = cache.appending(path: "kinds.json")

    static let uiCache = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().appending(path: "cache")
    static let uiCacheTarget = cache.appending(path: "launch-screen")
    static let launchMeta = uiCache.appending(path: "launch.json")
    static let components = uiCache.deletingLastPathComponent().appending(path: "components")
    static let headerIcon = uiCache.deletingLastPathComponent().appending(path: "header-icon.tiff")

    static func ensure() {
        for directory in [data, cache, thumbnails, ocr, previews, uiCacheTarget] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }

        linkUICache()
    }

    private static func linkUICache() {
        let manager = FileManager.default
        let target = uiCacheTarget.path

        if (try? manager.destinationOfSymbolicLink(atPath: uiCache.path)) == target {
            return
        }

        try? manager.removeItem(at: uiCache)
        try? manager.createSymbolicLink(atPath: uiCache.path, withDestinationPath: target)
    }
}

enum AlfredDataType: Int64 {
    case text = 0
    case image = 1
    case file = 2
}

struct Entry {
    let uid: String
    let original: String
    let text: String
    let date: Date
    let app: String
    let appPath: String
    let kind: Kind
    let dataHash: String?
    let isPinned: Bool
    var secretLabel: String? = nil

    var isEdited: Bool { text != original }
    var isSecret: Bool { secretLabel != nil }
    var isTextual: Bool { kind != .image && kind != .file }
    var overlayKey: String { contentKey(original) }

    var imagePath: URL? {
        guard kind == .image, let dataHash else {
            return nil
        }

        return Paths.alfredData.appending(path: dataHash)
    }

    var filePaths: [String] {
        guard kind == .file else {
            return []
        }

        return original
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

private let hexDigits = Array("0123456789abcdef".utf8)

func contentKey(_ text: String) -> String {
    var hex: [UInt8] = []
    hex.reserveCapacity(40)

    for byte in Insecure.SHA1.hash(data: Data(text.utf8)) {
        hex.append(hexDigits[Int(byte >> 4)])
        hex.append(hexDigits[Int(byte & 0xF)])
    }

    return String(decoding: hex, as: UTF8.self)
}

func recordFinishFailure(_ error: Error) {
    guard let handle = try? FileHandle(forWritingTo: Paths.finishTrace) else {
        try? "\(Date()) failed: \(error)\n".write(to: Paths.finishTrace, atomically: true, encoding: .utf8)
        return
    }

    handle.seekToEndOfFile()
    handle.write(Data("\(Date()) failed: \(error)\n".utf8))
    try? handle.close()
}

struct Session: Codable {
    var alfredPid: Int32 = 0
    var overlays: [String: String] = [:]
    var pasteQueue = PasteQueue()
    var filter = Filter.all.rawValue
    var query = ""
    var selected = "" {
        didSet {
            if selected != oldValue {
                revealed = ""
            }
        }
    }
    var queueVisible = false
    var limit = initialPageSize
    var pageTail: [String] = []
    var revealed = ""

    static func load() -> Session {
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.runningwithcrayons.Alfred").first?.processIdentifier ?? 0

        guard let data = try? Data(contentsOf: Paths.session),
              let stored = try? JSONDecoder().decode(Session.self, from: data),
              stored.alfredPid == pid
        else {
            return Session(alfredPid: pid)
        }

        return stored
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else {
            return
        }

        try? data.write(to: Paths.session, options: .atomic)
    }
}

private enum LegacyQueueKeys: String, CodingKey {
    case queue, queueSelected
}

extension Session {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        alfredPid = try container.decodeIfPresent(Int32.self, forKey: .alfredPid) ?? 0
        overlays = try container.decodeIfPresent([String: String].self, forKey: .overlays) ?? [:]
        let legacy = try decoder.container(keyedBy: LegacyQueueKeys.self)
        pasteQueue = try container.decodeIfPresent(PasteQueue.self, forKey: .pasteQueue) ?? PasteQueue(
            items: legacy.decodeIfPresent([QueueItem].self, forKey: .queue) ?? [],
            selected: legacy.decodeIfPresent(String.self, forKey: .queueSelected) ?? ""
        )
        filter = try container.decodeIfPresent(String.self, forKey: .filter) ?? Filter.all.rawValue
        query = try container.decodeIfPresent(String.self, forKey: .query) ?? ""
        selected = try container.decodeIfPresent(String.self, forKey: .selected) ?? ""
        queueVisible = try container.decodeIfPresent(Bool.self, forKey: .queueVisible) ?? false
        limit = try container.decodeIfPresent(Int.self, forKey: .limit) ?? initialPageSize
        pageTail = try container.decodeIfPresent([String].self, forKey: .pageTail) ?? []
        revealed = try container.decodeIfPresent(String.self, forKey: .revealed) ?? ""
    }
}

struct Pin {
    let id: Int64
    let text: String
    let app: String
    let appPath: String
    let created: Double

    init(_ row: [SQLValue]) {
        id = row[0].integer ?? 0
        text = row[1].string ?? ""
        app = row[2].string ?? ""
        appPath = row[3].string ?? ""
        created = row[4].double ?? 0
    }
}

final class PinStore {
    private let database: Database

    init() throws {
        database = try Database(path: Paths.pins.path, readOnly: false)
        try database.execute("""
            CREATE TABLE IF NOT EXISTS pins(
                id INTEGER PRIMARY KEY,
                text TEXT NOT NULL UNIQUE,
                app TEXT NOT NULL DEFAULT '',
                apppath TEXT NOT NULL DEFAULT '',
                created REAL NOT NULL
            )
            """)
    }

    func all() throws -> [Pin] {
        try database.query("SELECT id, text, app, apppath, created FROM pins ORDER BY created DESC").map(Pin.init)
    }

    func find(id: Int64) throws -> Pin? {
        try database.query("SELECT id, text, app, apppath, created FROM pins WHERE id = ?", [.integer(id)]).first.map(Pin.init)
    }

    func add(text: String, app: String, appPath: String) throws {
        try database.execute(
            "INSERT OR IGNORE INTO pins(text, app, apppath, created) VALUES (?, ?, ?, ?)",
            [.text(text), .text(app), .text(appPath), .real(Date().timeIntervalSinceReferenceDate)]
        )
    }

    func remove(text: String) throws {
        try database.execute("DELETE FROM pins WHERE text = ?", [.text(text)])
    }

    func remove(id: Int64) throws {
        try database.execute("DELETE FROM pins WHERE id = ?", [.integer(id)])
    }
}

final class KindCache {
    private var kinds: [String: String]
    private var used = Set<String>()
    private var isDirty = false

    init() {
        let stored = (try? Data(contentsOf: Paths.kinds)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        kinds = stored ?? [:]
    }

    func classify(_ text: String) -> (kind: Kind, secretLabel: String?) {
        let key = contentKey(text)
        used.insert(key)

        if let stored = kinds[key] {
            let parts = stored.split(separator: "|", maxSplits: 1).map(String.init)

            if let kind = Kind(rawValue: parts[0]) {
                return (kind, parts.count > 1 ? parts[1] : nil)
            }
        }

        let kind = classifyText(text)
        let secretLabel = detectSecret(text)
        kinds[key] = secretLabel.map { "\(kind.rawValue)|\($0)" } ?? kind.rawValue
        isDirty = true

        return (kind, secretLabel)
    }

    func save(pruning: Bool = false) {
        if pruning {
            isDirty = isDirty || kinds.count != used.count
            kinds = kinds.filter { used.contains($0.key) }
        }

        guard isDirty, let data = try? JSONEncoder().encode(kinds) else {
            return
        }

        try? data.write(to: Paths.kinds, options: .atomic)
    }
}

private let alfredColumns = "rowid, item, ts, app, apppath, dataType, dataHash"

private func pinEntry(_ pin: Pin, session: Session, kinds: KindCache) -> Entry {
    let shown = session.overlays[contentKey(pin.text)] ?? pin.text
    let classified = kinds.classify(shown)

    return Entry(
        uid: "p:\(pin.id)",
        original: pin.text,
        text: shown,
        date: Date(timeIntervalSinceReferenceDate: pin.created),
        app: pin.app,
        appPath: pin.appPath,
        kind: classified.kind,
        dataHash: nil,
        isPinned: true,
        secretLabel: classified.secretLabel
    )
}

private func alfredEntry(_ row: [SQLValue], session: Session, kinds: KindCache) -> Entry {
    let item = row[1].string ?? ""
    let dataType = row[5].integer ?? 0
    let isText = dataType == AlfredDataType.text.rawValue
    let shown = isText ? session.overlays[contentKey(item)] ?? item : item
    let classified: (kind: Kind, secretLabel: String?) = switch AlfredDataType(rawValue: dataType) {
    case .image: (.image, nil)
    case .file: (.file, nil)
    default: kinds.classify(shown)
    }

    return Entry(
        uid: "a:\(row[0].integer ?? 0)",
        original: item,
        text: shown,
        date: Date(timeIntervalSinceReferenceDate: row[2].double ?? 0),
        app: row[3].string ?? "",
        appPath: row[4].string ?? "",
        kind: classified.kind,
        dataHash: row[6].string.flatMap { $0.isEmpty ? nil : $0 },
        isPinned: false,
        secretLabel: classified.secretLabel
    )
}

func loadEntries(session: Session, pins: PinStore, pruneKinds: Bool = false) throws -> [Entry] {
    let kinds = KindCache()
    var entries: [Entry] = []
    var pinnedTexts = Set<String>()

    for pin in try pins.all() {
        pinnedTexts.insert(pin.text)
        entries.append(pinEntry(pin, session: session, kinds: kinds))
    }

    let alfred = try Database(path: Paths.alfredDatabase.path, readOnly: true)

    for row in try alfred.query("SELECT \(alfredColumns) FROM clipboard ORDER BY ts DESC") {
        if pinnedTexts.contains(row[1].string ?? "") {
            continue
        }

        entries.append(alfredEntry(row, session: session, kinds: kinds))
    }

    kinds.save(pruning: pruneKinds)

    return entries
}

func findEntry(_ uid: String, session: Session, pins: PinStore) throws -> Entry? {
    let parts = uid.split(separator: ":", maxSplits: 1)

    guard parts.count == 2, let id = Int64(parts[1]) else {
        return nil
    }

    let kinds = KindCache()
    defer { kinds.save() }

    if parts[0] == "p" {
        return try pins.find(id: id).map { pinEntry($0, session: session, kinds: kinds) }
    }

    let alfred = try Database(path: Paths.alfredDatabase.path, readOnly: true)

    return try alfred.query("SELECT \(alfredColumns) FROM clipboard WHERE rowid = ?", [.integer(id)])
        .first
        .map { alfredEntry($0, session: session, kinds: kinds) }
}

func cachedOCR(_ entry: Entry) -> String? {
    guard let hash = entry.dataHash else {
        return nil
    }

    return try? String(contentsOf: Paths.ocr.appending(path: "\(hash).txt"), encoding: .utf8)
}

private func folded(_ text: String) -> [UInt8] {
    Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).utf8)
}

func search(_ entries: [Entry], filter: Filter, query: String) -> [Entry] {
    let words = query.split(whereSeparator: \.isWhitespace).map { folded(String($0)) }
    var results: [Entry] = []

    for entry in entries {
        guard filter.matches(entry) else {
            continue
        }

        if words.isEmpty {
            results.append(entry)
            continue
        }

        let haystack = folded([entry.text, entry.app, entry.appPath, cachedOCR(entry) ?? ""].joined(separator: "\n"))
        let matchesAll = haystack.withUnsafeBufferPointer { hay in
            words.allSatisfy { word in
                word.withUnsafeBufferPointer { needle in
                    memmem(hay.baseAddress, hay.count, needle.baseAddress, needle.count) != nil
                }
            }
        }

        if matchesAll {
            results.append(entry)
        }
    }

    return results
}

func pruneCache(_ entries: [Entry]) {
    let liveHashes = Set(entries.compactMap(\.dataHash))

    for directory in [Paths.thumbnails, Paths.previews, Paths.ocr] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []

        for file in files where !liveHashes.contains((file as NSString).deletingPathExtension) {
            try? FileManager.default.removeItem(at: directory.appending(path: file))
        }
    }
}
