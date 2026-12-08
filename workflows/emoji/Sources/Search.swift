import Foundation

struct IndexedEmoji: Codable, Equatable {
    let emoji: String
    let group: EmojiGroup
    let english: String
    let unicodeName: String
    let german: String
    let keywords: [String]
    let colors: [EmojiColor]
    let variants: [String]

    var catalogEntry: CatalogEmoji {
        CatalogEmoji(emoji: emoji, group: group, unicodeName: unicodeName, variants: variants)
    }

    var hasTones: Bool { !variants.isEmpty }
}

func folded(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
}

private func words(_ text: String) -> [String] {
    folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

private func wordMatch(_ word: String, names: [String], keywords: [String], extras: [String]) -> Int? {
    if names.contains(word) {
        return 0
    }

    if keywords.contains(word) {
        return 1
    }

    if names.contains(where: { $0.hasPrefix(word) }) {
        return 2
    }

    if keywords.contains(where: { $0.hasPrefix(word) }) {
        return 3
    }

    return extras.contains(where: { $0.hasPrefix(word) }) ? 4 : nil
}

func matchRank(_ emoji: IndexedEmoji, queryWords: [String]) -> Int? {
    guard !queryWords.isEmpty else {
        return 0
    }

    let names = words(emoji.english) + words(emoji.unicodeName) + words(emoji.german)
    let keywords = emoji.keywords.flatMap(words)
    let extras = emoji.colors.flatMap { $0.words.map(folded) } + [folded(emoji.group.label)]
    var weakest = 0

    for word in queryWords {
        guard let match = wordMatch(word, names: names, keywords: keywords, extras: extras) else {
            return nil
        }

        weakest = max(weakest, match)
    }

    let startsName = folded(emoji.english).hasPrefix(queryWords.joined(separator: " "))

    return weakest * 2 + (startsName ? 0 : 1)
}

func search(_ emoji: [IndexedEmoji], query: String) -> [IndexedEmoji] {
    let queryWords = words(query)
    var ranked: [(rank: Int, position: Int, emoji: IndexedEmoji)] = []

    for (position, item) in emoji.enumerated() {
        if let rank = matchRank(item, queryWords: queryWords) {
            ranked.append((rank, position, item))
        }
    }

    return ranked.sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.position < $1.position }.map(\.emoji)
}

struct UsageRecord: Codable, Equatable {
    var count = 0
    var lastUsed = Date.distantPast
}

func frequencyScore(_ record: UsageRecord, now: Date) -> Double {
    let weeks = max(now.timeIntervalSince(record.lastUsed), 0) / (7 * 24 * 3600)

    return Double(record.count) * pow(0.5, weeks)
}

func frequentEmoji(_ usage: [String: UsageRecord], limit: Int, now: Date) -> [String] {
    usage
        .map { (emoji: $0.key, score: frequencyScore($0.value, now: now)) }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.emoji < $1.emoji }
        .prefix(limit)
        .map(\.emoji)
}
