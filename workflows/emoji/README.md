<img src="icon.png" width="72" alt="">

# Emoji

Picks emoji exactly as macOS draws them (Apple Color Emoji), with skin tones and search in English or German, by name, color or group.

**Open:** keyword from Workflow Configuration → **Keyword** (default `emoji`; text after it starts the search), or a hotkey you assign in Alfred Preferences → Workflows → Emoji

## Using it

| Shortcut | Action |
|---|---|
| ↩ | Copy the emoji and close |
| ⌥↩ | Paste it into the app you came from |
| ⌘T | Skin tones for this emoji: ↩ copies the variant, ⌥↩ pastes it; both remember it for this emoji |
| ⌘K | All actions, including Use Default Tone to forget a per-emoji tone |
| ⌘0 | All groups |
| ⌘1 | Smileys |
| ⌘2 | People |
| ⌘3 | Animals |
| ⌘4 | Food |
| ⌘5 | Travel |
| ⌘6 | Activities |
| ⌘7 | Objects |
| ⌘8 | Symbols |
| ⌘9 | Flags |
| ← | Move left in the grid |
| → | Move right in the grid |
| ↑ | Move up in the grid |
| ↓ | Move down in the grid |

The groups are the same as the pills under the search field.

- **Default skin tone:** the dots next to the search field; applies to every emoji with tones (couples get the same tone for both people). A tone chosen with ⌘T for one emoji wins over the default.
- **Start view:** your most-used emoji, then all emoji in Unicode order. The grid loads more as the selection reaches its last row.
- **Search:** English and German, by name, by keyword (Unicode's CLDR keywords, so `krank`, `sick` or `geburtstag` find related emoji), by color or by group. Every word must match the start of a word, so `cat` finds 🐱 but not "education". Color words: red/rot, orange, yellow/gelb, green/grün, blue/blau, purple/lila/violett, pink/rosa, brown/braun, black/schwarz, white/weiß, gray/grau.

## Requirements

- Alfred 6 with Powerpack.
- Accessibility permission for Alfred (System Settings → Privacy & Security → **Accessibility**): without it ⌥↩ copies but doesn't paste.
- Xcode Command Line Tools, for `swiftc`.

## Install and update

The first use builds the helper: a notification says so, and the window opens after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh          # compile emoji, build the emoji index, bake the first screen
./build.sh ensure   # rebuild only when a source is newer than the helper
./build.sh test     # run the tests
```

## How it works

A Toolkit window with a Swift helper, built like the others ([AGENTS.md](../../AGENTS.md#swift-helper-pattern)); this one differs in building an emoji index from bundled Unicode data and the installed font. Emoji are drawn as text in grid labels, so they are always the system's own glyphs. ↩ and ⌥↩ end in a `finish`; the workflow's Run Script puts the emoji on the pasteboard, and for paste a Conditional has Alfred send ⌘V.

- `Sources/Catalog.swift`: parses `data/emoji-test.txt` and folds skin-tone variants into their base.
- `Sources/Tones.swift`: picks the variant to show.
- `Sources/Colors.swift`: turns a glyph's pixels into color names.
- `Sources/Search.swift`: matches, ranks and computes the most-used row.
- `Sources/Native.swift`: checks font coverage and draws glyphs.
- `Sources/Store.swift`: builds and caches the index and keeps preferences.
- `Sources/Render.swift`, `Sources/Sheets.swift`: build the window and its sheets.

| What | Source |
|---|---|
| The list, order, groups and skin-tone variants | `data/emoji-test.txt`, Unicode's official test file |
| Which emoji appear | Only those the installed Apple Color Emoji font draws as one emoji; newer ones appear after a macOS update |
| English and German names | macOS: `CoreEmoji.framework/…/{en,de}.lproj/AppleName.strings`, Unicode's English name where macOS has none |
| English and German keywords | `data/cldr-{en,de}.json` and `-derived.json`, Unicode CLDR annotations |
| Colors | Each glyph's dominant colors, counted from its rendered pixels |

Why it works this way: [ADR 0004](../../docs/adr/0004-teleprompter-and-emoji.md), [ADR 0005](../../docs/adr/0005-alfred-helper-conventions.md).

## Data

`<data>` is `~/Library/Application Support/Alfred/Workflow Data/dev.mujdat.emoji`; `<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.emoji`.

| What | Where |
|---|---|
| Default tone, per-emoji tones, usage (per machine) | `<data>/preferences.json` |
| Emoji index (names, colors, variants) | `<cache>/index.json` |
| Search state | `<cache>/session.json` |
| Last copy or paste after the window closed, with any error | `<cache>/finish.last` |
| Baked first screen | `emoji.alfredui/cache/` (gitignored) |

## Troubleshooting

The UI log is `~/Library/Application Support/Alfred/AlfredUI/Logs/emoji.log`; set `log.level` in `ui.json` to `info` to log every event.

- **An emoji is missing:** the installed macOS font doesn't draw it yet, or it is newer than `data/emoji-test.txt`. Check that it renders in another app; if it does, update the data (see Maintenance).
- **↩ or ⌥↩ does nothing:** the Run Script failed, which also skips ⌘V. `<cache>/finish.last` holds the last run and any error; for paste, check Alfred's Accessibility permission.
- **Tones or the most-used row are wrong:** the stored preferences are off. Delete `<data>/preferences.json` and `<cache>` to reset everything.

## Maintenance

To update to a new Unicode emoji version, run `data/update.sh` in this folder (downloads the emoji list and the CLDR keywords), then `./build.sh`, and commit `data/`. The index rebuilds by itself when these files or macOS change.

The files in `data/` are Unicode's and come with their license in `data/LICENSE` (Unicode License v3); keep it next to them.
