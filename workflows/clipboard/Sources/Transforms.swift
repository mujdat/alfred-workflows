import Foundation

private let trackingParameters: Set<String> = [
    "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "si",
]

func cleanLink(_ text: String) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

    guard var components = URLComponents(string: trimmed), let items = components.percentEncodedQueryItems else {
        return text
    }

    var kept: [URLQueryItem] = []

    for item in items {
        let name = (item.name.removingPercentEncoding ?? item.name).lowercased()

        if name.hasPrefix("utm_") || trackingParameters.contains(name) {
            continue
        }

        kept.append(item)
    }

    components.percentEncodedQueryItems = kept.isEmpty ? nil : kept

    return components.string ?? text
}

private let listItemPattern = try! NSRegularExpression(pattern: #"^\s*(?:[-*•]|\d+[.)])\s"#)

func joinWrappedLines(_ text: String) -> String {
    let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
    let paragraphs = normalized.components(separatedBy: try! Regex(#"\n[ \t]*\n"#))
    var joined: [String] = []

    for paragraph in paragraphs {
        var result = ""

        for line in paragraph.split(separator: "\n", omittingEmptySubsequences: false) {
            let lineText = String(line)
            let startsListItem = listItemPattern.firstMatch(in: lineText, range: NSRange(lineText.startIndex..., in: lineText)) != nil

            if result.isEmpty {
                result = lineText
            } else if startsListItem {
                result += "\n" + lineText
            } else {
                result += " " + lineText.trimmingCharacters(in: .whitespaces)
            }
        }

        joined.append(result)
    }

    return joined.joined(separator: "\n\n")
}

extension String {
    func components(separatedBy regex: Regex<Substring>) -> [String] {
        split(separator: regex, omittingEmptySubsequences: false).map(String.init)
    }
}
