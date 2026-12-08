import Foundation

struct QueueItem: Codable, Equatable {
    var id: String
    var text: String
    var kind = Kind.text
    var dataHash: String? = nil
}

extension QueueItem {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        kind = (try container.decodeIfPresent(String.self, forKey: .kind)).flatMap(Kind.init(rawValue:)) ?? .text
        dataHash = try container.decodeIfPresent(String.self, forKey: .dataHash)
    }

    init?(from entry: Entry, id: String = UUID().uuidString) {
        switch entry.kind {
        case .image:
            guard let hash = entry.dataHash else {
                return nil
            }

            self.init(id: id, text: "", kind: .image, dataHash: hash)
        case .file:
            guard !entry.filePaths.isEmpty else {
                return nil
            }

            self.init(id: id, text: entry.original, kind: .file)
        default:
            self.init(id: id, text: entry.text, kind: entry.kind)
        }
    }

    var entry: Entry {
        Entry(uid: "q:\(id)", original: text, text: text, date: .distantPast, app: "", appPath: "", kind: kind, dataHash: dataHash, isPinned: false)
    }

    var isTextual: Bool { kind != .image && kind != .file }
}

struct PasteQueue: Codable, Equatable {
    var items: [QueueItem] = []
    var selected = ""

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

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

        if selected == id {
            selected = items.isEmpty ? "" : items[min(index, items.count - 1)].id
        }
    }

    mutating func clear() {
        self = PasteQueue()
    }

    mutating func pasteNext(isAvailable: (QueueItem) -> Bool, write: (QueueItem) throws -> Void) throws -> QueuePaste {
        var skipped = 0

        while let item = items.first {
            if isAvailable(item) {
                try write(item)
                remove(id: item.id)

                return .pasted(remaining: items.count, skipped: skipped)
            }

            remove(id: item.id)
            skipped += 1
        }

        return .nothing(skipped: skipped)
    }
}

let queueEmptyNotice = "The queue is empty"

enum QueuePaste: Equatable {
    case pasted(remaining: Int, skipped: Int)
    case nothing(skipped: Int)

    var didPaste: Bool {
        if case .pasted = self {
            return true
        }

        return false
    }

    var notice: String {
        switch self {
        case .pasted(let remaining, let skipped):
            withSkipped(remaining == 0 ? "Last item pasted" : "\(remaining) left", skipped)
        case .nothing(let skipped):
            withSkipped(queueEmptyNotice, skipped)
        }
    }

    private func withSkipped(_ headline: String, _ skipped: Int) -> String {
        switch skipped {
        case 0: headline
        case 1: "\(headline) · 1 item no longer available"
        default: "\(headline) · \(skipped) items no longer available"
        }
    }
}
