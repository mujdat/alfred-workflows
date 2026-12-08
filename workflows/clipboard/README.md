<img src="icon.png" width="72" alt="">

# Clipboard

Searches, previews, pastes and transforms everything Alfred's Clipboard History records, in one window that reads Alfred's clipboard database and never writes to it.

**Open:** hotkey you assign in Alfred Preferences → Workflows → Clipboard

**Paste the next queued item:** Paste Queue hotkey you assign in Alfred Preferences → Workflows → Clipboard

## Using it

| Shortcut | Action |
|---|---|
| ↩ | Paste the selected entry into the frontmost app; on "Show n more", load the next page; in the Paste Queue, paste the first item |
| ⌘↩ | Add to Paste Queue |
| ⌘C | Copy |
| ⌘E | Edit (kept until Alfred quits) |
| ⇧⌘P | Pin or unpin (text only) |
| ⇧⌘L | Clean Link: removes tracking parameters (list in `Sources/Transforms.swift`) |
| ⇧⌘J | Join Wrapped Lines: single line breaks become spaces; paragraphs and list items stay |
| ⇧⌘T | Extract Text from an image (Vision OCR, on device, German and English) |
| ⌘Y | Quick Look (images, and files still on disk) |
| ⌘R | Revert an edit or transform |
| ⇧⌘R | Reveal or hide a masked secret |
| ⌘U | Show the Paste Queue (reorder, remove, clear, paste) |
| ⌥⌘↑ | Move the selected queue item up (queue shown) |
| ⌥⌘↓ | Move the selected queue item down (queue shown) |
| ⌥⌘⌫ | Remove the selected queue item (queue shown) |
| ⌘K | All actions for the selected entry |
| ⌘1 | Filter: All |
| ⌘2 | Filter: Pinned |
| ⌘3 | Filter: Text |
| ⌘4 | Filter: Links |
| ⌘5 | Filter: Code |
| ⌘6 | Filter: Images |
| ⌘7 | Filter: Files |
| ⌘8 | Filter: Colors |
| ↑ | Move the selection up |
| ↓ | Move the selection down |
| ⌘← | Move left in the image grid |
| ⌘→ | Move right in the image grid |

The filters are the same as the pills under the search field. Search matches every word, in any order, ignoring case and diacritics, against the content, the source app, file paths and OCR text already extracted.

The unfiltered list loads one page at a time and ends with a "Show n more" row; selecting it, or nearing the end of the page, loads the next one. Filters and search always show every match. The footer shows how many entries are loaded or how many match.

Pins never expire: a pinned entry is kept in the workflow's own pin store and stays after Alfred's Clipboard History drops the original, until you unpin it.

### Paste Queue

The Paste Queue pastes several entries one after another, into the same app or different ones:

1. Press ⌘↩ on each entry, in the order you want; text, images and files can all be queued.
2. Press ⌘U to check the queue: reorder or remove items, or click Clear to empty it.
3. Press ↩ (or click Paste): the window closes and the first item is pasted into the frontmost app.
4. Press the Paste Queue hotkey for each next item; the window stays closed. A small panel at the bottom of the screen shows how many items are left, or why nothing was pasted, without taking focus.

The queue ends after its last item. An image or file that is no longer available (Alfred dropped the image, or the file was deleted) is skipped, and the panel says so. Merge and Paste in the queue pastes all items at once as one text, joined with blank lines; it works only while the queue holds text alone. The queue is kept until Alfred quits.

The window takes Alfred's theme; use a light and dark theme pair in Alfred Preferences → Appearance so it follows the system.

### Types

- **Image, File:** what Alfred recorded as an image or a file.
- **Link:** the whole trimmed entry is one `scheme://` URL or a `mailto:` address.
- **Color:** the whole entry is a hex color, `rgb[a]()`, `hsl[a]()` or `oklch()`.
- **Code:** text that looks like code (keywords, shell prompts, statement endings, indentation, tags, calls, uppercase SQL), judged by its start; the rules are in `Sources/Classify.swift`.
- **Text:** everything else.

### Secrets

Text that looks like a credential is masked as "Secret (<kind>)" in the list, preview, queue and VoiceOver, and gets a key icon. Detected: private key blocks, GitHub, Slack and `sk-…` API keys, AWS access key IDs, JWTs, Bearer tokens, and `password=`/`secret:`/`api_key=`-style assignments with a credential-like value (so `password: string` in code stays visible). Patterns live in `Sources/Secrets.swift`.

- Paste and Copy use the real value; ⇧⌘R shows it until you select another entry.
- Secrets can't be pinned and stay masked in the baked first screen.
- Detection misses secrets without a known shape. Add password managers to Alfred's Clipboard History **Ignore Apps** list to keep their contents out entirely.

### Known limits

- Decorative images can't be hidden from VoiceOver.
- ⌘C copies the entry even while search text is selected.

## Requirements

- Alfred 6 with Powerpack, Clipboard History enabled for text, images and files: without it the list is empty.
- Alfred's own viewer hotkey cleared in Alfred Preferences → Features → **Clipboard History**, so this workflow is the only viewer; Alfred keeps recording in the background.
- Accessibility permission for Alfred (System Settings → Privacy & Security → **Accessibility**): without it ↩ copies but doesn't paste.
- Xcode Command Line Tools, for `swiftc`.

## Install and update

The first use builds the helper: a notification says so, and the window opens after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh           # compile clipboard and bake the first screen
./build.sh install   # the same, plus install the LaunchAgent
./build.sh ensure    # run install only when a source is newer than the helper, the agent is missing or build.sh changed
./build.sh test      # run the tests
```

## How it works

A Toolkit window with a Swift helper, built like the others ([AGENTS.md](../../AGENTS.md#swift-helper-pattern)); this one differs in keeping the baked first screen fresh in the background: the LaunchAgent `dev.mujdat.clipboard.warm` runs `clipboard warm` whenever Alfred's `Databases` folder changes, which re-bakes the first screen and prepares thumbnails, previews and OCR text for new images. Paste and Copy run after the window closes: `finish` hands over to a Run Script (`clipboard finish`) that fills the pasteboard, and a Conditional passes paste on to a Dispatch Key Combo ⌘V. The Paste Queue hotkey skips the window: `clipboard queue-next` fills the pasteboard and sends ⌘V itself.

- `Sources/Store.swift`: reads Alfred's database, keeps pins and session state.
- `Sources/Queue.swift`: the Paste Queue and pasting its next item.
- `Sources/HUD.swift`: the panel that shows how many queued items are left; `clipboard hud` runs it as a separate background process.
- `Sources/Render.swift`: turns entries into Toolkit updates.
- `Sources/Native.swift`: pasteboard, OCR, thumbnails and Quick Look.
- `Sources/Classify.swift`, `Sources/Secrets.swift`, `Sources/Transforms.swift`: types, secret detection, Clean Link and Join Wrapped Lines.

Why it works this way: [ADR 0003](../../docs/adr/0003-clipboard.md), [ADR 0005](../../docs/adr/0005-alfred-helper-conventions.md).

## Data

Everything stays on the machine, outside the repo, in folders `clipboard` creates as owner-only. With FileVault off, these files are readable by anyone with physical access to the disk.

`<data>` is `~/Library/Application Support/Alfred/Workflow Data/dev.mujdat.clipboard`; `<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.clipboard`.

| What | Where |
|---|---|
| Clipboard history (read-only) | `~/Library/Application Support/Alfred/Databases/clipboard.alfdb` |
| Pins | `<data>/pins.sqlite` |
| Edits, Paste Queue, window state; reset when Alfred restarts | `<cache>/session.json` |
| Thumbnails, preview images, OCR text; deleted once Alfred drops the image | `<cache>/thumbs/`, `<cache>/previews/`, `<cache>/ocr/` |
| Entry types and secret labels by content hash | `<cache>/kinds-v2.json` |
| Last paste or copy after the window closed, with any error | `<cache>/finish.last` |
| What the queue panel shows | `<cache>/hud.json`, `<cache>/hud.lock` |
| Baked first screen | `<cache>/launch-screen/`; `clipboard.alfredui/cache` is a symlink to it, created by `clipboard` |

## Troubleshooting

The UI log is `~/Library/Application Support/Alfred/AlfredUI/Logs/clipboard.log`; set `log.level` in `ui.json` to `info` to log every event.

- **An action shows an error sheet:** the helper failed; the error also goes to stderr. Run `clipboard.alfredui/bin/clipboard render all "test"` in this folder to reproduce a render, with a query that differs from the last one (an unchanged query returns `{}`).
- **↩ doesn't paste:** the paste or copy failed, or ⌘V didn't reach the app. `<cache>/finish.last` holds the last run and any error; if it is current and error-free, check the Conditional → Dispatch Key Combo wiring and Alfred's Accessibility permission.
- **The first screen is stale:** the LaunchAgent isn't running. `launchctl print gui/$UID/dev.mujdat.clipboard.warm` should show `last exit code = 0` after a copy; if the agent is missing, run `./build.sh install` in this folder.
- **The Paste Queue hotkey pastes nothing, or the app reacts as if a modifier were held:** Alfred lacks Accessibility, so the helper can't send ⌘V and Alfred's fallback ⌘V picks up the held modifiers. Allow Alfred in System Settings → Privacy & Security → **Accessibility**.
- **The panel says "Couldn't paste":** the item couldn't be put on the pasteboard and stays first in the queue. `<cache>/finish.last` holds the error.
- **Opening feels slow after editing the hotkey:** its **Trigger behaviour** changed. Set it back to *Pass through modifier keys (Fastest)*.

## Maintenance

To uninstall, first delete the workflow in Alfred Preferences: as long as it's there, its next use installs the LaunchAgent again. Then remove the LaunchAgent:

```zsh
launchctl bootout gui/$UID/dev.mujdat.clipboard.warm
rm ~/Library/LaunchAgents/dev.mujdat.clipboard.warm.plist
```

Then restore the Clipboard History viewer hotkey.
