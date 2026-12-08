import Foundation

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        print("ok    \(name)")
        return
    }

    failures += 1
    print("FAIL  \(name)\n      expected: \(expected)\n      actual:   \(actual)")
}

let sample = """
# group: Smileys & Emotion
# subgroup: face-smiling
1F600                                                  ; fully-qualified     # 😀 E1.0 grinning face
263A FE0F                                              ; fully-qualified     # ☺️ E0.6 smiling face
263A                                                   ; unqualified         # ☺ E0.6 smiling face
# group: People & Body
1F44B                                                  ; fully-qualified     # 👋 E0.6 waving hand
1F44B 1F3FB                                            ; fully-qualified     # 👋🏻 E1.0 waving hand: light skin tone
1F44B 1F3FD                                            ; fully-qualified     # 👋🏽 E1.0 waving hand: medium skin tone
# group: Component
1F3FB                                                  ; component           # 🏻 E1.0 light skin tone
1F9B0                                                  ; fully-qualified     # 🦰 E11.0 red hair
# group: Flags
1F1E9 1F1EA                                            ; fully-qualified     # 🇩🇪 E2.0 flag: Germany
"""

let catalog = parseEmojiTest(sample)
expect(catalog.map(\.emoji), ["😀", "☺️", "👋", "🇩🇪"], "keeps fully-qualified emoji in file order, skipping components and tone variants")
expect(catalog.map(\.group), [.smileys, .smileys, .people, .flags], "assigns each emoji its Unicode group")
expect(catalog[2].variants, ["👋🏻", "👋🏽"], "folds skin tone variants into their base")
expect(catalog[3].unicodeName, "flag: Germany", "reads the Unicode name after the version")
expect(toneKey("🕵🏽‍♂️"), toneKey("🕵️‍♂️"), "gives a toned variant and its base the same key despite differing FE0F")

let wave = catalog[2]
expect(resolvedEmoji(wave, tone: .none, choice: nil), "👋", "shows the base without a default tone")
expect(resolvedEmoji(wave, tone: .medium, choice: nil), "👋🏽", "applies the default tone")
expect(resolvedEmoji(wave, tone: .dark, choice: nil), "👋", "falls back to the base when the tone variant is missing")
expect(resolvedEmoji(wave, tone: .medium, choice: "👋🏻"), "👋🏻", "prefers the emoji's own tone choice over the default")
expect(resolvedEmoji(wave, tone: .medium, choice: "🐶"), "👋🏽", "ignores a choice that isn't one of the emoji's variants")
expect(resolvedEmoji(catalog[0], tone: .medium, choice: nil), "😀", "leaves emoji without tones alone")

let couple = CatalogEmoji(emoji: "🧑‍🤝‍🧑", group: .people, unicodeName: "people holding hands", variants: ["🧑🏻‍🤝‍🧑🏻", "🧑🏻‍🤝‍🧑🏽", "🧑🏽‍🤝‍🧑🏻", "🧑🏽‍🤝‍🧑🏽"])
expect(resolvedEmoji(couple, tone: .medium, choice: nil), "🧑🏽‍🤝‍🧑🏽", "gives both people the default tone")
expect(resolvedEmoji(couple, tone: .medium, choice: "🧑🏻‍🤝‍🧑🏽"), "🧑🏻‍🤝‍🧑🏽", "keeps a chosen mixed-tone couple")

expect(colorBucket(PixelSample(hue: 0, saturation: 0.9, brightness: 0.9)), .red, "classifies saturated bright red")
expect(colorBucket(PixelSample(hue: 30, saturation: 0.8, brightness: 0.45)), .brown, "classifies dark orange as brown")
expect(colorBucket(PixelSample(hue: 200, saturation: 0.05, brightness: 0.95)), .white, "classifies a bright unsaturated pixel as white")
expect(colorBucket(PixelSample(hue: 120, saturation: 0.05, brightness: 0.1)), .black, "classifies a dark unsaturated pixel as black")
expect(colorBucket(PixelSample(hue: 220, saturation: 0.7, brightness: 0.8)), .blue, "classifies blue")
expect(colorBucket(PixelSample(hue: 300, saturation: 0.6, brightness: 0.5)), .purple, "classifies an eggplant-like magenta-purple as purple")
expect(colorBucket(PixelSample(hue: 335, saturation: 0.4, brightness: 0.95)), .pink, "classifies a cherry-blossom pink as pink")

let yellow = PixelSample(hue: 50, saturation: 0.9, brightness: 0.95)
let brown = PixelSample(hue: 30, saturation: 0.8, brightness: 0.4)
let blue = PixelSample(hue: 220, saturation: 0.7, brightness: 0.8)
expect(dominantColors(Array(repeating: yellow, count: 7) + Array(repeating: brown, count: 3)), [.yellow, .brown], "lists colors covering a fifth or more, largest first")
expect(dominantColors(Array(repeating: yellow, count: 9) + [blue]), [.yellow], "ignores a color below a fifth")
expect(dominantColors([]), [], "finds no color in an empty glyph")

func indexed(_ emoji: String, _ english: String, german: String = "", keywords: [String] = [], colors: [EmojiColor] = [], group: EmojiGroup = .objects) -> IndexedEmoji {
    IndexedEmoji(emoji: emoji, group: group, english: english, unicodeName: english, german: german, keywords: keywords, colors: colors, variants: [])
}

let searchable = [
    indexed("🎓", "education cap"),
    indexed("💔", "broken heart", german: "gebrochenes Herz", colors: [.red]),
    indexed("🐱", "cat face", group: .animals),
    indexed("❤️‍🔥", "heart on fire", german: "brennendes Herz", colors: [.red, .orange]),
    indexed("🍎", "red apple", german: "roter Apfel", colors: [.red]),
    indexed("🏫", "school", german: "Schule"),
]
expect(search(searchable, query: "cat").map(\.emoji), ["🐱"], "matches word prefixes, so cat doesn't find education words")
expect(search(searchable, query: "heart").map(\.emoji), ["❤️‍🔥", "💔"], "ranks a name starting with the query before other name matches")
expect(search(searchable, query: "Herz").map(\.emoji), ["💔", "❤️‍🔥"], "finds German names")
expect(search(searchable, query: "rot").map(\.emoji), ["🍎", "💔", "❤️‍🔥"], "finds German color words, name matches first")
expect(search(searchable, query: "red").map(\.emoji), ["🍎", "💔", "❤️‍🔥"], "finds emoji by measured color")
expect(search(searchable, query: "heart fire").map(\.emoji), ["❤️‍🔥"], "requires every word")
expect(search(searchable, query: "animals").map(\.emoji), ["🐱"], "finds emoji by group")
expect(search(searchable, query: "").count, 6, "returns everything for an empty query")

let sickness = [
    indexed("🚑", "ambulance", german: "Krankenwagen", keywords: ["ambulance", "Notfall"]),
    indexed("🤒", "face with thermometer", german: "Gesicht mit Fieberthermometer", keywords: ["ill", "sick", "Fieber", "krank"]),
    indexed("🏥", "hospital", german: "Krankenhaus", keywords: ["doctor", "Arzt", "krank"]),
]
expect(search(sickness, query: "krank").map(\.emoji), ["🤒", "🏥", "🚑"], "ranks emoji with the keyword krank above names that merely start with it")
expect(search(sickness, query: "sick").map(\.emoji), ["🤒"], "finds an emoji by an English keyword")
expect(search(sickness, query: "fieber").map(\.emoji), ["🤒"], "finds an emoji by a German keyword, ignoring case")
expect(search(sickness, query: "arz").map(\.emoji), ["🏥"], "matches the start of a keyword")

let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
let week: TimeInterval = 7 * 24 * 3600
let usage: [String: UsageRecord] = [
    "🎉": UsageRecord(count: 8, lastUsed: now.addingTimeInterval(-4 * week)),
    "👍": UsageRecord(count: 3, lastUsed: now),
    "🚀": UsageRecord(count: 1, lastUsed: now.addingTimeInterval(-week)),
]
expect(frequentEmoji(usage, limit: 2, now: now), ["👍", "🎉"], "puts recent use ahead of older heavy use (3 now beats 8 a month ago)")
expect(frequencyScore(UsageRecord(count: 4, lastUsed: now.addingTimeInterval(-week)), now: now), 2, "halves a score after a week")

let toneIds = toneUpdates(active: .none)
expect(((toneIds["ring_none"] as? JSON)?["border"] as? JSON)?["width"] as? Int, 2, "outlines the active tone with a ring")
expect(((toneIds["ring_dark"] as? JSON)?["border"] as? JSON)?["width"] as? Int, 0, "draws no ring around inactive tones")
expect((toneIds["tone_none"] as? JSON)?["bordered"] as? Bool, false, "never gives a dot the button border that turns it black")
expect((toneIds["tone_none"] as? JSON)?["contenttintcolour"] as? String, "#FFC83D", "keeps the selected default-tone dot yellow")
expect((toneIds["tone_dark"] as? JSON)?["contenttintcolour"] as? String, "#7C533E", "keeps an unselected dot in its tone color")

func thrownMessage(_ body: () throws -> String) -> String {
    do {
        return try body()
    } catch {
        return "\(error)"
    }
}

let forwarded = try? CommandArguments(values: ["emoji", "menu-run", "tones", "e:👋"]).panelCommand()
expect(forwarded?.values, ["emoji", "tones", "e:👋"], "runs the action chosen in the panel as the command, with the panel's uid as argument 2")
expect(forwarded?.optional(2), "e:👋", "hands tones the emoji uid where tones reads it")
expect(thrownMessage { try CommandArguments(values: ["emoji", "menu-run", "tones"]).panelCommand().required(1) }, "Missing argument 3 for menu-run", "names menu-run when the panel sends no uid")
expect(CommandArguments(values: ["emoji", "render"]).optional(2), "", "reads a missing optional argument as empty")

if failures > 0 {
    print("\n\(failures) failed")
    exit(1)
}

print("\nall passed")
