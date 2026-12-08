import Foundation

enum Kind: String, Codable {
    case text, link, code, image, file, color

    var label: String {
        switch self {
        case .text: "Text"
        case .link: "Link"
        case .code: "Code"
        case .image: "Image"
        case .file: "File"
        case .color: "Color"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .code: "curlybraces"
        case .image: "photo"
        case .file: "doc.fill"
        case .color: "circle.fill"
        }
    }
}

enum Filter: String, CaseIterable {
    case all, pinned, text, links, code, images, files, colors

    var pillName: String {
        switch self {
        case .all: "All"
        case .pinned: "Pinned"
        default: label
        }
    }

    var label: String {
        switch self {
        case .all: "All Types"
        case .text: "Text"
        case .links: "Links"
        case .code: "Code"
        case .images: "Images"
        case .files: "Files"
        case .colors: "Colors"
        case .pinned: "Pinned entries"
        }
    }

    func matches(_ entry: Entry) -> Bool {
        switch self {
        case .all: true
        case .text: entry.kind == .text
        case .links: entry.kind == .link
        case .code: entry.kind == .code
        case .images: entry.kind == .image
        case .files: entry.kind == .file
        case .colors: entry.kind == .color
        case .pinned: entry.isPinned
        }
    }
}

private func regex(_ pattern: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines])
}

private func matchCount(_ expression: NSRegularExpression, in text: String) -> Int {
    expression.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
}

private let urlPattern = regex(#"\A(?:[a-z][a-z0-9+.-]*://\S+|mailto:[^\s@]+@\S+)\z"#)
private let hexColorPattern = regex(#"\A#(?:[0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})\z"#)
private let functionColorPattern = regex(#"\A(rgba?|hsla?|oklch)\(\s*([^)]*)\)\z"#)

private let keywordPattern = regex(#"\b(?:const|let|var|function|def|class|import|export|return|func|fn|public|private|protected|static|require|include|elif|endif|foreach|lambda|struct|interface|namespace|async|await)\b|=>|->|::|<\?php"#)
private let shellPattern = regex(#"^\s*(?:\$ |sudo |npm |npx |pnpm |yarn |git |cd |brew |docker |curl |ssh |php |composer |make )"#)
private let statementEndPattern = regex(#"[;{}]\s*$"#)
private let indentedPattern = regex(#"^(?:\t| {2,})\S"#)
private let tagPattern = regex(#"</?[a-z][a-z0-9-]*(?:\s[^>]*)?>"#)
private let callPattern = regex(#"\b[a-zA-Z_][a-zA-Z0-9_.]*\([^)]*\)"#)
private let sqlPattern = try! NSRegularExpression(pattern: #"\b(?:SELECT|INSERT INTO|UPDATE|DELETE FROM|ALTER|CREATE|DROP|SHOW|SET|GRANT|WHERE|JOIN)\b"#)

private let codeThreshold = 3

private let classifiedPrefixLength = 2000

func classifyText(_ text: String) -> Kind {
    let trimmed = String(text.prefix(classifiedPrefixLength)).trimmingCharacters(in: .whitespacesAndNewlines)

    if matchCount(urlPattern, in: trimmed) > 0 {
        return .link
    }

    if parseColor(trimmed) != nil {
        return .color
    }

    var score = 0
    score += min(matchCount(keywordPattern, in: trimmed), 2) * 2
    score += min(matchCount(shellPattern, in: trimmed), 1) * 3
    score += min(matchCount(statementEndPattern, in: trimmed), 3)
    score += min(matchCount(indentedPattern, in: trimmed), 2)
    score += min(matchCount(tagPattern, in: trimmed), 2)
    score += min(matchCount(callPattern, in: trimmed), 1)
    score += min(matchCount(sqlPattern, in: trimmed), 1) * 2

    return score >= codeThreshold ? .code : .text
}

struct RGBA {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    var hex: String {
        let channels = [red, green, blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }

        if alpha < 1 {
            return "#" + channels.joined() + String(format: "%02X", Int((alpha * 255).rounded()))
        }

        return "#" + channels.joined()
    }
}

func parseColor(_ text: String) -> RGBA? {
    let range = NSRange(text.startIndex..., in: text)

    if hexColorPattern.firstMatch(in: text, range: range) != nil {
        return parseHex(String(text.dropFirst()))
    }

    guard let match = functionColorPattern.firstMatch(in: text, range: range),
          let nameRange = Range(match.range(at: 1), in: text),
          let argumentRange = Range(match.range(at: 2), in: text)
    else {
        return nil
    }

    let name = text[nameRange].lowercased()
    let parts = text[argumentRange]
        .replacingOccurrences(of: "/", with: " ")
        .replacingOccurrences(of: ",", with: " ")
        .split(separator: " ")
        .map(String.init)

    guard parts.count == 3 || parts.count == 4 else {
        return nil
    }

    let alpha = parts.count == 4 ? parseUnit(parts[3], scale: 1) : 1

    guard let alpha else {
        return nil
    }

    switch name {
    case "rgb", "rgba":
        guard let red = parseUnit(parts[0], scale: 255),
              let green = parseUnit(parts[1], scale: 255),
              let blue = parseUnit(parts[2], scale: 255)
        else {
            return nil
        }

        return RGBA(red: red, green: green, blue: blue, alpha: alpha)
    case "hsl", "hsla":
        guard let hue = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
              let saturation = parseUnit(parts[1], scale: 100),
              let lightness = parseUnit(parts[2], scale: 100)
        else {
            return nil
        }

        return hslToRGB(hue: hue, saturation: saturation, lightness: lightness, alpha: alpha)
    default:
        guard let lightness = parseUnit(parts[0], scale: 1),
              let chroma = Double(parts[1].replacingOccurrences(of: "%", with: "")),
              let hue = Double(parts[2].replacingOccurrences(of: "deg", with: ""))
        else {
            return nil
        }

        return oklchToRGB(lightness: lightness, chroma: parts[1].hasSuffix("%") ? chroma / 100 * 0.4 : chroma, hue: hue, alpha: alpha)
    }
}

private func parseHex(_ digits: String) -> RGBA? {
    let expanded = digits.count <= 4 ? digits.map { "\($0)\($0)" }.joined() : digits

    guard let value = UInt64(expanded, radix: 16) else {
        return nil
    }

    let hasAlpha = expanded.count == 8
    let shifted = hasAlpha ? value : value << 8

    return RGBA(
        red: Double((shifted >> 24) & 0xFF) / 255,
        green: Double((shifted >> 16) & 0xFF) / 255,
        blue: Double((shifted >> 8) & 0xFF) / 255,
        alpha: hasAlpha ? Double(shifted & 0xFF) / 255 : 1
    )
}

private func parseUnit(_ text: String, scale: Double) -> Double? {
    if text.hasSuffix("%") {
        return Double(text.dropLast()).map { min(max($0 / 100, 0), 1) }
    }

    return Double(text).map { min(max($0 / scale, 0), 1) }
}

private func hslToRGB(hue: Double, saturation: Double, lightness: Double, alpha: Double) -> RGBA {
    let chroma = (1 - abs(2 * lightness - 1)) * saturation
    let sector = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
    let secondary = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
    let offset = lightness - chroma / 2

    let (red, green, blue): (Double, Double, Double) = switch Int(sector) {
    case 0: (chroma, secondary, 0)
    case 1: (secondary, chroma, 0)
    case 2: (0, chroma, secondary)
    case 3: (0, secondary, chroma)
    case 4: (secondary, 0, chroma)
    default: (chroma, 0, secondary)
    }

    return RGBA(red: red + offset, green: green + offset, blue: blue + offset, alpha: alpha)
}

private func oklchToRGB(lightness: Double, chroma: Double, hue: Double, alpha: Double) -> RGBA {
    let radians = hue * .pi / 180
    let a = chroma * cos(radians)
    let b = chroma * sin(radians)

    let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
    let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
    let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)

    let gamma = { (linear: Double) -> Double in
        let clamped = min(max(linear, 0), 1)

        return clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055
    }

    return RGBA(
        red: gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
        green: gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
        blue: gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
        alpha: alpha
    )
}
