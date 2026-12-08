import Foundation

private struct SecretPattern {
    let label: String
    let expression: NSRegularExpression

    init(_ label: String, _ pattern: String, options: NSRegularExpression.Options = []) {
        self.label = label
        expression = try! NSRegularExpression(pattern: pattern, options: options)
    }
}

private let secretPatterns = [
    SecretPattern("Private key", #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#),
    SecretPattern("GitHub token", #"\b(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})\b"#),
    SecretPattern("Slack token", #"\bxox[abposr]-[A-Za-z0-9-]{10,}"#),
    SecretPattern("AWS access key", #"\bAKIA[0-9A-Z]{16}\b"#),
    SecretPattern("API key", #"\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,}"#),
    SecretPattern("JWT", #"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#),
    SecretPattern("Bearer token", #"\bBearer\s+[A-Za-z0-9._~+/-]{20,}"#),
    SecretPattern(
        "Password",
        #"(?:^|[^A-Za-z])(?:password|passwd|pwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token)\s*[:=]\s*['"]?(?=[^\s'"]*[0-9])[^\s'"$]{8,}"#,
        options: [.caseInsensitive, .anchorsMatchLines]
    ),
]

func detectSecret(_ text: String) -> String? {
    let range = NSRange(text.startIndex..., in: text)

    for pattern in secretPatterns where pattern.expression.firstMatch(in: text, range: range) != nil {
        return pattern.label
    }

    return nil
}

func maskedTitle(_ label: String) -> String {
    "Secret (\(label))"
}

func maskedPreview(_ label: String) -> String {
    "•••••••• \(label) hidden\n\nPaste and Copy use the real value. Reveal it with ⌘⇧R; it's hidden again when you select another entry."
}
