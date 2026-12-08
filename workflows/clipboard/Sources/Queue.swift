import Foundation

struct QueueItem: Codable, Equatable {
    var id: String
    var text: String
    var kind = Kind.text.rawValue
    var dataHash: String? = nil
}

extension QueueItem {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? Kind.text.rawValue
        dataHash = try container.decodeIfPresent(String.self, forKey: .dataHash)
    }

    init?(from entry: Entry, id: String = UUID().uuidString) {
        switch entry.kind {
        case .image:
            guard let hash = entry.dataHash else {
                return nil
            }

            self.init(id: id, text: "", kind: entry.kind.rawValue, dataHash: hash)
        case .file:
            guard !entry.filePaths.isEmpty else {
                return nil
            }

            self.init(id: id, text: entry.original, kind: entry.kind.rawValue)
        default:
            self.init(id: id, text: entry.text, kind: entry.kind.rawValue)
        }
    }

    var entry: Entry {
        Entry(
            uid: "q:\(id)",
            original: text,
            text: text,
            date: .distantPast,
            app: "",
            appPath: "",
            kind: Kind(rawValue: kind) ?? .text,
            dataHash: dataHash,
            isPinned: false
        )
    }

    var isTextual: Bool { entry.isTextual }

    var isAvailable: Bool {
        let entry = entry

        switch entry.kind {
        case .image:
            return entry.imagePath.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        case .file:
            return entry.filePaths.contains { FileManager.default.fileExists(atPath: $0) }
        default:
            return true
        }
    }
}

struct PasteQueue: Equatable {
    var items: [QueueItem]
    var selected: String

    var mergedText: String? {
        guard !items.isEmpty, items.allSatisfy(\.isTextual) else {
            return nil
        }

        return items.map(\.text).joined(separator: "\n\n")
    }

    mutating func add(_ item: QueueItem) {
        items.append(item)
    }

    mutating func move(id: String, by offset: Int) {
        selected = id

        if let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) {
            items.swapAt(index, index + offset)
        }
    }

    mutating func remove(id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            return
        }

        items.remove(at: index)
        selected = items.isEmpty ? "" : items[min(index, items.count - 1)].id
    }

    mutating func clear() {
        items = []
        selected = ""
    }

    mutating func pasteNext(isAvailable: (QueueItem) -> Bool, write: (QueueItem) throws -> Void) throws -> QueuePaste {
        var skipped = 0

        while let item = items.first {
            guard isAvailable(item) else {
                remove(id: item.id)
                skipped += 1
                continue
            }

            try write(item)
            let wasSelected = selected == item.id
            items.removeFirst()

            if wasSelected {
                selected = items.first?.id ?? ""
            }

            return .pasted(remaining: items.count, skipped: skipped)
        }

        return skipped > 0 ? .unavailable(skipped: skipped) : .empty
    }
}

enum QueuePaste: Equatable {
    case pasted(remaining: Int, skipped: Int)
    case unavailable(skipped: Int)
    case empty

    var didPaste: Bool {
        if case .pasted = self {
            return true
        }

        return false
    }

    var notice: String {
        switch self {
        case .pasted(let remaining, let skipped):
            let progress = remaining == 0 ? "Last item pasted" : "\(remaining) left"

            return skipped == 0 ? progress : "\(progress) · \(skippedText(skipped))"
        case .unavailable(let skipped):
            return "Queue is empty · \(skippedText(skipped))"
        case .empty:
            return "Queue is empty"
        }
    }

    private func skippedText(_ count: Int) -> String {
        count == 1 ? "1 item no longer available" : "\(count) items no longer available"
    }
}

let queuePasteAction = "paste-queue"
let queuePasteFailedNotice = "Couldn't paste"

func queuePasteResult(_ didPaste: Bool) -> JSON {
    ["alfredworkflow": ["arg": "", "variables": ["ck_action": didPaste ? queuePasteAction : "failed"]]]
}

func pasteQueued(_ session: inout Session) -> Bool {
    do {
        let result = try session.pasteQueue.pasteNext(isAvailable: \.isAvailable) { try writeToPasteboard($0.entry) }
        showPanel(result.notice)

        return result.didPaste
    } catch {
        recordFinishFailure(error)
        showPanel(queuePasteFailedNotice)

        return false
    }
}

func commandChangesSession(_ command: String, action: String) -> Bool {
    switch command {
    case "warm":
        false
    case "finish":
        action == queuePasteAction
    default:
        true
    }
}

extension Session {
    var pasteQueue: PasteQueue {
        get { PasteQueue(items: queue, selected: queueSelected) }
        set {
            queue = newValue.items
            queueSelected = newValue.selected

            if queue.isEmpty {
                queueVisible = false
            }
        }
    }
}
