import AppKit
import Foundation

let bundleId = "dev.mujdat.teleprompter"
enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let package = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let workflow = package.deletingLastPathComponent()
    static let prompts = promptsFolder(
        setting: userConfigurationValue("prompts_folder", saved: userConfiguration, workflowInfo: workflowInfo) as? String,
        home: home,
        data: data
    )
    static let samples = workflow.appending(path: "samples")
    static let userConfiguration = workflow.appending(path: "prefs.plist")
    static let workflowInfo = workflow.appending(path: "info.plist")
    static let headerIcon = package.appending(path: "header-icon.tiff")
    static let data = home.appending(path: "Library/Application Support/Alfred/Workflow Data/\(bundleId)")
    static let usage = data.appending(path: "usage.json")
    static let cache = home.appending(path: "Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/\(bundleId)")
    static let session = cache.appending(path: "session.json")
    static let sessionLock = cache.appending(path: "session.lock")
    static let finishTrace = cache.appending(path: "finish.last")
    static let uiCache = package.appending(path: "cache")
    static let launchMeta = uiCache.appending(path: "launch.json")
    static let components = package.appending(path: "components")

    static func ensure() {
        seedPrompts(folder: prompts, samples: samples)
        for directory in [data, cache, uiCache] {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}

func promptsFolder(setting: String?, home: URL, data: URL) -> URL {
    let path = setting?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    if path.isEmpty {
        return data.appending(path: "prompts")
    }
    if path.hasPrefix("/") {
        return URL(fileURLWithPath: path)
    }
    if path == "~" {
        return home
    }
    return home.appending(path: path.hasPrefix("~/") ? String(path.dropFirst(2)) : path)
}

func seedPrompts(folder: URL, samples: URL) {
    let files = FileManager.default

    guard !files.fileExists(atPath: folder.path) else {
        return
    }

    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    let sampleFiles = (try? files.contentsOfDirectory(at: samples, includingPropertiesForKeys: nil)) ?? []
    for sample in sampleFiles where sample.pathExtension == "md" {
        try? files.copyItem(at: sample, to: folder.appending(path: sample.lastPathComponent))
    }
}

struct LibraryError: Error, CustomStringConvertible {
    let description: String
}

func isValidPromptId(_ id: String) -> Bool {
    !id.isEmpty && !id.hasPrefix(".") && !id.contains("/")
}

func promptFile(_ id: String) -> URL {
    Paths.prompts.appending(path: "\(id).md")
}

func promptIds() -> [String] {
    let files = (try? FileManager.default.contentsOfDirectory(at: Paths.prompts, includingPropertiesForKeys: nil)) ?? []

    return files.filter { $0.pathExtension == "md" }.map { $0.deletingPathExtension().lastPathComponent }
}

func loadPrompt(_ id: String) -> Prompt? {
    guard isValidPromptId(id), let text = try? String(contentsOf: promptFile(id), encoding: .utf8) else {
        return nil
    }

    return parsePrompt(id: id, text: text)
}

func requirePrompt(_ id: String) throws -> Prompt {
    guard !id.isEmpty else {
        throw LibraryError(description: "Select a prompt first.")
    }

    guard let prompt = loadPrompt(id) else {
        throw LibraryError(description: "The prompt “\(id)” no longer exists.")
    }

    return prompt
}

func savePrompt(_ prompt: Prompt) throws {
    try serialize(prompt).write(to: promptFile(prompt.id), atomically: true, encoding: .utf8)
}

func trashPrompt(_ id: String) throws {
    try FileManager.default.trashItem(at: promptFile(id), resultingItemURL: nil)
}

struct UsageRecord: Codable {
    var count = 0
    var lastUsed = Date.distantPast
}

enum Usage {
    static func load() -> [String: UsageRecord] {
        guard let data = try? Data(contentsOf: Paths.usage) else {
            return [:]
        }

        return (try? JSONDecoder().decode([String: UsageRecord].self, from: data)) ?? [:]
    }

    static func save(_ usage: [String: UsageRecord]) {
        if let data = try? JSONEncoder().encode(usage) {
            try? data.write(to: Paths.usage, options: .atomic)
        }
    }

    static func record(_ id: String) {
        var usage = load()
        var record = usage[id] ?? UsageRecord()
        record.count += 1
        record.lastUsed = Date()
        usage[id] = record
        save(usage)
    }

    static func rename(_ old: String, to new: String) {
        var usage = load()
        usage[new] = usage.removeValue(forKey: old)
        save(usage)
    }
}

func sortedPrompts(_ prompts: [Prompt], usage: [String: UsageRecord]) -> [Prompt] {
    prompts.sorted { a, b in
        let aUsed = usage[a.id]?.lastUsed ?? .distantPast
        let bUsed = usage[b.id]?.lastUsed ?? .distantPast

        if aUsed != bUsed {
            return aUsed > bUsed
        }

        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

func loadLibrary() -> [Prompt] {
    sortedPrompts(promptIds().compactMap(loadPrompt), usage: Usage.load())
}

var isClipboardVariableEnabled: Bool {
    userConfigurationFlag("clipboard_variable", saved: Paths.userConfiguration, workflowInfo: Paths.workflowInfo)
}

let clipboardVariable = "clipboard"

func askedVariables(_ prompt: Prompt) -> [Variable] {
    let enabled = isClipboardVariableEnabled

    return effectiveVariables(prompt).filter { !(enabled && $0.name == clipboardVariable) }
}

func automaticValues(_ prompt: Prompt) -> [String: String] {
    guard isClipboardVariableEnabled, variableNames(in: prompt.body).contains(clipboardVariable) else {
        return [:]
    }

    return [clipboardVariable: NSPasteboard.general.string(forType: .string) ?? ""]
}

struct Session: Codable {
    var query = ""
    var selected = ""

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        query = try container.decodeIfPresent(String.self, forKey: .query) ?? ""
        selected = try container.decodeIfPresent(String.self, forKey: .selected) ?? ""
    }

    static func load() -> Session {
        guard let data = try? Data(contentsOf: Paths.session),
              let stored = try? JSONDecoder().decode(Session.self, from: data)
        else {
            return Session()
        }

        return stored
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: Paths.session, options: .atomic)
        }
    }
}
