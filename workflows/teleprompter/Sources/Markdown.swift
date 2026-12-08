import Foundation

private func highlightVariables(_ text: String) -> String {
    var result = ""
    var cursor = text.startIndex

    for match in tokens(in: text) {
        guard let whole = Range(match.range, in: text), match.range(at: 2).location != NSNotFound else {
            continue
        }

        result += text[cursor..<whole.lowerBound] + "`" + text[whole] + "`"
        cursor = whole.upperBound
    }

    return result + text[cursor...]
}

private func highlightLine(_ line: Substring) -> String {
    line.split(separator: "`", omittingEmptySubsequences: false)
        .enumerated()
        .map { $0.offset.isMultiple(of: 2) ? highlightVariables(String($0.element)) : String($0.element) }
        .joined(separator: "`")
}

func previewMarkdown(_ body: String) -> String {
    var lines: [String] = []
    var inCodeBlock = false
    let source = body.split(separator: "\n", omittingEmptySubsequences: false)

    for (index, line) in source.enumerated() {
        let isFence = line.trimmingCharacters(in: .whitespaces).hasPrefix("```")
        let isLast = index == source.count - 1

        if isFence {
            inCodeBlock.toggle()
        }

        if inCodeBlock {
            lines.append(String(line))
            continue
        }

        let rendered = isFence ? String(line) : highlightLine(line)
        lines.append(isLast ? rendered : rendered + "  ")
    }

    return lines.joined(separator: "\n")
}
