import Foundation

enum Paths {
    static let bundleID = "dev.mujdat.espresso"
    static let commandNotification = Notification.Name("\(bundleID).command")

    static let workflow = Bundle.main.bundleURL
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    static let workflowInfo = workflow.appending(path: "info.plist")
    static let userConfiguration = workflow.appending(path: "prefs.plist")
    static let cache = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/\(bundleID)")
    static let snapshot = cache.appending(path: "state.json")
}

struct Snapshot: Codable, Equatable {
    var state: EspressoState
    var lid: LidSupport
    var pid: Int32
}

func saveSnapshot(_ snapshot: Snapshot) {
    try? FileManager.default.createDirectory(at: Paths.cache, withIntermediateDirectories: true)
    guard let data = try? JSONEncoder().encode(snapshot) else {
        return
    }
    try? data.write(to: Paths.snapshot, options: .atomic)
}

func loadSnapshot() -> Snapshot? {
    guard let data = try? Data(contentsOf: Paths.snapshot) else {
        return nil
    }
    return try? JSONDecoder().decode(Snapshot.self, from: data)
}

func runningSnapshot() -> Snapshot? {
    guard let snapshot = loadSnapshot(), kill(snapshot.pid, 0) == 0 else {
        return nil
    }
    return snapshot
}

struct Settings: Equatable {
    var showIcon: Bool
    var batteryCutoff: Int

    static func load(saved: URL = Paths.userConfiguration, workflowInfo: URL = Paths.workflowInfo) -> Settings {
        let cutoff = parsePercent(userConfigurationValue("battery_cutoff", saved: saved, workflowInfo: workflowInfo))
            ?? parsePercent(declaredConfigurationDefault("battery_cutoff", workflowInfo: workflowInfo))
            ?? 0

        return Settings(
            showIcon: userConfigurationFlag("show_icon", saved: saved, workflowInfo: workflowInfo),
            batteryCutoff: cutoff
        )
    }
}

func parsePercent(_ value: Any?) -> Int? {
    let number: Int?

    switch value {
    case let value as NSNumber: number = value.intValue
    case let value as String: number = Int(value.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "%"))))
    default: number = nil
    }

    guard let number, (0...100).contains(number) else {
        return nil
    }
    return number
}

func sendCommand(_ command: String) {
    guard Action(command) != nil else {
        print("Espresso didn't understand \"\(command)\".")
        return
    }

    guard runningSnapshot() != nil else {
        print("Espresso isn't running. \(notRunningHint).")
        return
    }

    DistributedNotificationCenter.default().postNotificationName(
        Paths.commandNotification,
        object: nil,
        userInfo: ["command": command],
        deliverImmediately: true
    )
}
