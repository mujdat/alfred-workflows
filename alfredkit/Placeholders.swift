import Foundation

private let placeholderOpening = try! NSRegularExpression(pattern: #"\{(?=[A-Za-z]+[:}])"#)
private let guardedBrace = "{\u{2060}"

func escapePlaceholders(_ text: String) -> String {
    placeholderOpening.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: guardedBrace)
}

func unescapePlaceholders(_ text: String) -> String {
    text.replacingOccurrences(of: guardedBrace, with: "{")
}
