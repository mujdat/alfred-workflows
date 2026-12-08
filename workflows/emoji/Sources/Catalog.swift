import Foundation

enum EmojiGroup: String, CaseIterable, Codable {
    case smileys
    case people
    case animals
    case food
    case travel
    case activities
    case objects
    case symbols
    case flags

    init?(unicodeName: String) {
        switch unicodeName {
        case "Smileys & Emotion": self = .smileys
        case "People & Body": self = .people
        case "Animals & Nature": self = .animals
        case "Food & Drink": self = .food
        case "Travel & Places": self = .travel
        case "Activities": self = .activities
        case "Objects": self = .objects
        case "Symbols": self = .symbols
        case "Flags": self = .flags
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .smileys: "Smileys"
        case .people: "People"
        case .animals: "Animals"
        case .food: "Food"
        case .travel: "Travel"
        case .activities: "Activities"
        case .objects: "Objects"
        case .symbols: "Symbols"
        case .flags: "Flags"
        }
    }
}

struct CatalogEmoji: Equatable {
    let emoji: String
    let group: EmojiGroup
    let unicodeName: String
    var variants: [String] = []
}

let skinToneModifiers: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF
private let variationSelector16: UInt32 = 0xFE0F

func toneKey(_ emoji: String) -> String {
    var scalars = String.UnicodeScalarView()

    for scalar in emoji.unicodeScalars where !skinToneModifiers.contains(scalar.value) && scalar.value != variationSelector16 {
        scalars.append(scalar)
    }

    return String(scalars)
}

func hasSkinTone(_ emoji: String) -> Bool {
    emoji.unicodeScalars.contains { skinToneModifiers.contains($0.value) }
}

func parseEmojiTest(_ text: String) -> [CatalogEmoji] {
    var emoji: [CatalogEmoji] = []
    var indexByKey: [String: Int] = [:]
    var group: EmojiGroup? = nil

    for line in text.split(separator: "\n") {
        if line.hasPrefix("# group: ") {
            group = EmojiGroup(unicodeName: String(line.dropFirst("# group: ".count)))
            continue
        }

        guard let group, !line.hasPrefix("#"), line.contains("; fully-qualified"),
              let hash = line.firstIndex(of: "#")
        else {
            continue
        }

        let comment = line[line.index(after: hash)...].split(separator: " ", maxSplits: 2)

        guard comment.count == 3 else {
            continue
        }

        let sequence = String(comment[0])
        let key = toneKey(sequence)

        if hasSkinTone(sequence) {
            if let index = indexByKey[key] {
                emoji[index].variants.append(sequence)
            }

            continue
        }

        indexByKey[key] = emoji.count
        emoji.append(CatalogEmoji(emoji: sequence, group: group, unicodeName: String(comment[2])))
    }

    return emoji
}
