import Foundation

enum EmojiColor: String, CaseIterable, Codable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case pink
    case brown
    case black
    case white
    case gray

    var words: [String] {
        switch self {
        case .red: ["red", "rot"]
        case .orange: ["orange"]
        case .yellow: ["yellow", "gelb"]
        case .green: ["green", "grün"]
        case .blue: ["blue", "blau"]
        case .purple: ["purple", "violet", "lila", "violett"]
        case .pink: ["pink", "rosa"]
        case .brown: ["brown", "braun"]
        case .black: ["black", "schwarz"]
        case .white: ["white", "weiß"]
        case .gray: ["gray", "grey", "grau"]
        }
    }
}

struct PixelSample {
    let hue: Double
    let saturation: Double
    let brightness: Double
}

func colorBucket(_ pixel: PixelSample) -> EmojiColor {
    if pixel.saturation < 0.18 {
        if pixel.brightness > 0.85 {
            return .white
        }

        return pixel.brightness < 0.22 ? .black : .gray
    }

    if pixel.brightness < 0.2 {
        return .black
    }

    switch pixel.hue {
    case ..<15, 345...:
        return pixel.brightness < 0.45 ? .brown : .red
    case 15..<42:
        return pixel.brightness < 0.6 ? .brown : .orange
    case 42..<68:
        return pixel.brightness < 0.45 ? .brown : .yellow
    case 68..<170:
        return .green
    case 170..<255:
        return .blue
    case 255..<315:
        return .purple
    default:
        return .pink
    }
}

func dominantColors(_ pixels: [PixelSample]) -> [EmojiColor] {
    guard !pixels.isEmpty else {
        return []
    }

    var counts: [EmojiColor: Int] = [:]

    for pixel in pixels {
        counts[colorBucket(pixel), default: 0] += 1
    }

    let threshold = Double(pixels.count) * 0.2

    return counts
        .filter { Double($0.value) >= threshold }
        .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
        .prefix(2)
        .map(\.key)
}
