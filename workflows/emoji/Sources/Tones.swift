import Foundation

enum SkinTone: String, CaseIterable, Codable {
    case none
    case light
    case mediumLight
    case medium
    case mediumDark
    case dark

    var modifier: UInt32? {
        switch self {
        case .none: nil
        case .light: 0x1F3FB
        case .mediumLight: 0x1F3FC
        case .medium: 0x1F3FD
        case .mediumDark: 0x1F3FE
        case .dark: 0x1F3FF
        }
    }

    var label: String {
        switch self {
        case .none: "Default"
        case .light: "Light"
        case .mediumLight: "Medium-Light"
        case .medium: "Medium"
        case .mediumDark: "Medium-Dark"
        case .dark: "Dark"
        }
    }

    var dotColor: String {
        switch self {
        case .none: "#FFC83D"
        case .light: "#F7DECE"
        case .mediumLight: "#F3D2A2"
        case .medium: "#D5AB88"
        case .mediumDark: "#AF7E57"
        case .dark: "#7C533E"
        }
    }
}

private func toneModifiers(in emoji: String) -> [UInt32] {
    emoji.unicodeScalars.map(\.value).filter { skinToneModifiers.contains($0) }
}

func resolvedEmoji(_ emoji: CatalogEmoji, tone: SkinTone, choice: String?) -> String {
    if let choice, choice == emoji.emoji || emoji.variants.contains(choice) {
        return choice
    }

    guard let modifier = tone.modifier else {
        return emoji.emoji
    }

    return emoji.variants.first { variant in
        let modifiers = toneModifiers(in: variant)

        return !modifiers.isEmpty && modifiers.allSatisfy { $0 == modifier }
    } ?? emoji.emoji
}
