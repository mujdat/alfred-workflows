import Foundation

enum VariableType: String, CaseIterable {
    case text
    case multiline
    case choice

    var label: String {
        switch self {
        case .text: "Text"
        case .multiline: "Multiline"
        case .choice: "Choice"
        }
    }
}

struct Variable: Equatable {
    var name: String
    var type: VariableType = .text
    var label = ""
    var defaultValue = ""
    var options: [String] = []

    var displayLabel: String { label.isEmpty ? humanized(name) : label }

    var showsPicker: Bool { type == .choice && !options.isEmpty }

    var hasSettings: Bool { type != .text || !label.isEmpty || !defaultValue.isEmpty || !options.isEmpty }
}

struct Prompt: Equatable {
    var id: String
    var title: String
    var tags: [String] = []
    var variables: [Variable] = []
    var body: String
}

func humanized(_ name: String) -> String {
    let spaced = name.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)

    return spaced.prefix(1).uppercased() + spaced.dropFirst()
}

private let tokenPattern = try! NSRegularExpression(pattern: #"\{\{([A-Za-z_][A-Za-z0-9_]*)\}\}|\{([A-Za-z_][A-Za-z0-9_]*)\}"#)

func tokens(in text: String) -> [NSTextCheckingResult] {
    tokenPattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
}

func variableNames(in body: String) -> [String] {
    var names: [String] = []

    for match in tokens(in: body) {
        guard let range = Range(match.range(at: 2), in: body) else {
            continue
        }

        let name = String(body[range])

        if !names.contains(name) {
            names.append(name)
        }
    }

    return names
}

func effectiveVariables(_ prompt: Prompt) -> [Variable] {
    variableNames(in: prompt.body).map { name in
        prompt.variables.first { $0.name == name } ?? Variable(name: name)
    }
}

func fill(_ body: String, values: [String: String]) -> String {
    var result = ""
    var cursor = body.startIndex

    for match in tokens(in: body) {
        guard let whole = Range(match.range, in: body) else {
            continue
        }

        result += body[cursor..<whole.lowerBound]

        if let literal = Range(match.range(at: 1), in: body) {
            result += "{\(body[literal])}"
        } else if let nameRange = Range(match.range(at: 2), in: body) {
            result += values[String(body[nameRange])] ?? String(body[whole])
        }

        cursor = whole.upperBound
    }

    return result + body[cursor...]
}

private func parseScalar(_ raw: String) -> String {
    let value = raw.trimmingCharacters(in: .whitespaces)

    if value.hasPrefix("\""), let data = value.data(using: .utf8),
       let decoded = try? JSONDecoder().decode(String.self, from: data) {
        return decoded
    }

    if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
        return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
    }

    return value
}

private func parseList(_ raw: String) -> [String] {
    var value = raw.trimmingCharacters(in: .whitespaces)

    guard !value.isEmpty else {
        return []
    }

    if value.hasPrefix("["), value.hasSuffix("]") {
        value = String(value.dropFirst().dropLast())
    }

    var items: [String] = []
    var current = ""
    var quote: Character? = nil
    var escaped = false

    for character in value {
        if escaped {
            current.append(character)
            escaped = false
            continue
        }

        if quote == "\"", character == "\\" {
            current.append(character)
            escaped = true
            continue
        }

        if let open = quote {
            if character == open {
                quote = nil
            }

            current.append(character)
            continue
        }

        if character == "\"" || character == "'" {
            quote = character
            current.append(character)
            continue
        }

        if character == "," {
            items.append(current)
            current = ""
            continue
        }

        current.append(character)
    }

    items.append(current)

    return items.map(parseScalar).filter { !$0.isEmpty }
}

private func splitKeyValue(_ line: Substring) -> (key: String, value: String)? {
    guard let colon = line.firstIndex(of: ":") else {
        return nil
    }

    let key = line[..<colon].trimmingCharacters(in: .whitespaces)
    let value = String(line[line.index(after: colon)...])

    return key.isEmpty ? nil : (key, value)
}

private func applyVariableField(_ key: String, _ value: String, to variable: inout Variable) {
    switch key {
    case "name": variable.name = parseScalar(value)
    case "type": variable.type = VariableType(rawValue: parseScalar(value).lowercased()) ?? .text
    case "label": variable.label = parseScalar(value)
    case "default": variable.defaultValue = parseScalar(value)
    case "options": variable.options = parseList(value)
    default: break
    }
}

func parsePrompt(id: String, text: String) -> Prompt {
    let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
    var lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)

    guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else {
        return Prompt(id: id, title: humanized(id.replacingOccurrences(of: "-", with: " ")), body: normalized.trimmingCharacters(in: .newlines))
    }

    var prompt = Prompt(id: id, title: "", body: "")
    var variable: Variable? = nil
    var inVariables = false

    for line in lines[1..<end] {
        let isIndented = line.first == " " || line.first == "\t"
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty || trimmed.hasPrefix("#") {
            continue
        }

        if !isIndented {
            if let current = variable {
                prompt.variables.append(current)
                variable = nil
            }

            guard let (key, value) = splitKeyValue(line) else {
                continue
            }

            inVariables = key == "variables"

            switch key {
            case "title": prompt.title = parseScalar(value)
            case "tags": prompt.tags = parseList(value)
            default: break
            }

            continue
        }

        guard inVariables else {
            continue
        }

        var field = Substring(trimmed)

        if field.hasPrefix("-") {
            if let current = variable {
                prompt.variables.append(current)
            }

            variable = Variable(name: "")
            field = field.dropFirst().drop { $0 == " " }
        }

        if var current = variable, let (key, value) = splitKeyValue(field) {
            applyVariableField(key, value, to: &current)
            variable = current
        }
    }

    if let current = variable {
        prompt.variables.append(current)
    }

    prompt.variables.removeAll { $0.name.isEmpty }

    if prompt.title.isEmpty {
        prompt.title = humanized(id.replacingOccurrences(of: "-", with: " "))
    }

    lines.removeSubrange(0...end)
    prompt.body = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)

    return prompt
}

private let plainScalar = try! NSRegularExpression(pattern: #"^[\p{L}\p{N}_.()/ -]*[\p{L}\p{N}_.()/-]$"#)
private let yamlKeywords: Set<String> = ["true", "false", "yes", "no", "on", "off", "null", "~"]

private func scalar(_ value: String) -> String {
    let isPlain = plainScalar.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
        && !value.hasPrefix("-") && !value.hasPrefix(" ")
        && !yamlKeywords.contains(value.lowercased())
        && Double(value) == nil

    if isPlain {
        return value
    }

    let data = (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8)

    return String(decoding: data, as: UTF8.self)
}

private func list(_ values: [String]) -> String {
    "[" + values.map(scalar).joined(separator: ", ") + "]"
}

func serialize(_ prompt: Prompt) -> String {
    var lines = ["---", "title: \(scalar(prompt.title))"]

    if !prompt.tags.isEmpty {
        lines.append("tags: \(list(prompt.tags))")
    }

    let used = Set(variableNames(in: prompt.body))
    let configured = prompt.variables.filter { used.contains($0.name) && $0.hasSettings }

    if !configured.isEmpty {
        lines.append("variables:")

        for variable in configured {
            lines.append("  - name: \(variable.name)")

            if variable.type != .text {
                lines.append("    type: \(variable.type.rawValue)")
            }

            if !variable.label.isEmpty {
                lines.append("    label: \(scalar(variable.label))")
            }

            if !variable.options.isEmpty {
                lines.append("    options: \(list(variable.options))")
            }

            if !variable.defaultValue.isEmpty {
                lines.append("    default: \(scalar(variable.defaultValue))")
            }
        }
    }

    lines.append("---")

    return lines.joined(separator: "\n") + "\n\n" + prompt.body + "\n"
}

func parseTags(_ raw: String) -> [String] {
    var tags: [String] = []

    for part in raw.split(separator: ",") {
        let tag = part.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))

        if !tag.isEmpty, !tags.contains(tag) {
            tags.append(tag)
        }
    }

    return tags
}

func parseOptions(_ raw: String) -> [String] {
    parseList(raw)
}

func slug(_ title: String, taken: Set<String>) -> String {
    let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
        .replacingOccurrences(of: "ß", with: "ss")
    var parts: [String] = []
    var current = ""

    for character in folded {
        if character.isASCII && (character.isLetter || character.isNumber) {
            current.append(character)
        } else if !current.isEmpty {
            parts.append(current)
            current = ""
        }
    }

    if !current.isEmpty {
        parts.append(current)
    }

    let base = String(parts.joined(separator: "-").prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    let stem = base.isEmpty ? "prompt" : base
    let takenLowercased = Set(taken.map { $0.lowercased() })
    var candidate = stem
    var counter = 2

    while takenLowercased.contains(candidate.lowercased()) {
        candidate = "\(stem)-\(counter)"
        counter += 1
    }

    return candidate
}

func matches(_ prompt: Prompt, query: String) -> Bool {
    let words = query.split(whereSeparator: \.isWhitespace)

    guard !words.isEmpty else {
        return true
    }

    let haystack = ([prompt.title, prompt.body] + prompt.tags).joined(separator: "\n")
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)

    return words.allSatisfy { haystack.contains(String($0).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)) }
}

func fileId(forTitle title: String, existing: Prompt?, ids: [String]) -> String {
    guard let existing else {
        return slug(title, taken: Set(ids))
    }

    if existing.title == title {
        return existing.id
    }

    let candidate = slug(title, taken: Set(ids.filter { $0 != existing.id }))

    return candidate.caseInsensitiveCompare(existing.id) == .orderedSame ? existing.id : candidate
}

func formatOptions(_ options: [String]) -> String {
    options.map { option in
        let needsQuotes = option.contains(",") || option.contains("\"") || option.hasPrefix("'") || option != option.trimmingCharacters(in: .whitespaces)

        return needsQuotes ? String(decoding: (try? JSONEncoder().encode(option)) ?? Data(), as: UTF8.self) : option
    }
    .joined(separator: ", ")
}
