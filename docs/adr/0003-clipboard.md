# 0003: Clipboard workflow

Scope: `workflows/clipboard/`. Code paths below are relative to that folder.

## Bake the first screen outside the repo

- Status: accepted
- Date: 2026-12-01
- Code: `clipboard.alfredui/ui.json:fileraw`, `Sources/Render.swift:launchStamp`, `Sources/Render.swift:subtitle`, `Sources/Render.swift:writeLaunchCache`, `Sources/Store.swift:Paths.uiCache`, `Sources/Store.swift:Paths.uiCacheTarget`, `Sources/main.swift:dispatch`

### Context

Baking follows [0005](0005-alfred-helper-conventions.md#bake-the-first-screen). The baked content holds the newest clipboard entries, which don't belong in the repo folder. Relative times ("5m ago") go stale between bakes. On a fresh machine or with clipboard history off, Alfred's database is missing.

### Decision

clipboard bakes `sidebar_list`, `preview_panel`, `filter_pills`, `footer_status` and `header_icon` into `clipboard.alfredui/cache/`, a symlink to `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.clipboard/launch-screen`. The stamp covers Alfred's database, the pins, edits, the Alfred PID (restarts), the appearance, the template files and the current day. On `open`, a fresh stamp means only the queue state is sent. Rows show the clock time for today and a relative day ("Yesterday") or medium date otherwise, so baked rows only go stale at midnight, which the day in the stamp covers. Pins, edits and transforms re-bake; other changes don't. When Alfred's database is missing, `warm` fails and `open` shows the error in a notice sheet.

### Consequences

- Don't switch rows back to relative times; they would go stale between bakes.

## Keep the baked screen fresh with a LaunchAgent

- Status: accepted
- Date: 2026-12-01
- Code: `build.sh:ensure`, `build.sh:WatchPaths`, `Sources/main.swift:dispatch`

### Context

The baked screen must reflect every new clipboard entry. launchd needs absolute paths, which differ per machine. launchd throttles jobs to one run per 10 s by default, which misses back-to-back copies. Watching only `clipboard.alfdb` never fired: the file changes in place (same inode) and launchd reported zero runs. Alfred's clipboard database uses SQLite's rollback journal, so the journal file appearing and vanishing changes the `Databases` folder on every write. `launchd.plist(5)` calls `WatchPaths` race-prone and documents no rule for files changed in place. The agent's definition lives inside `build.sh`.

### Decision

- `build.sh install` generates `~/Library/LaunchAgents/dev.mujdat.clipboard.warm.plist` instead of copying one from the repo. It runs `clipboard warm`, watches only the `Databases` folder, sets `ThrottleInterval` to 1 and `ProcessType` to `Background`, since `warm` decodes and OCRs images and shouldn't compete with foreground work.
- `launchctl bootout` can return before launchd has unloaded the agent (for example while `warm` runs), and a `bootstrap` right after it then fails with an input/output error, which would fail an unattended `ensure` or `ready`; `install` waits until `launchctl print` no longer finds the agent.
- Unlike the other helpers' `ensure` ([0005](0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh)), Clipboard's exits early only when the binary and the agent plist exist, `build.sh` isn't newer than the plist, and no Swift source is newer than the binary. Otherwise it runs `install`.

### Consequences

- `warm` runs on any change in Alfred's `Databases` folder, including other Alfred databases, so it must stay cheap when nothing relevant changed.
- Editing `build.sh` reinstalls the agent on the next sync.
- `warm` relies on the journal file: if Alfred switched the database to WAL mode, the folder would stop changing on each write, and the first open after a copy would render instead of showing a baked screen.

## Paste and copy after the UI closes

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Menu.swift:finishingAction`, `Sources/Render.swift:finishAction`, `Sources/main.swift:dispatch`, `Sources/Store.swift:recordFinishFailure`, `Sources/Store.swift:Paths.finishTrace`, `Sources/Native.swift:writeToPasteboard`, `info.plist:paste`

### Context

The handoff follows [0005](0005-alfred-helper-conventions.md#hand-off-to-the-workflow-with-finish). Quick Look must also leave the Toolkit UI. A failed pasteboard write that cleared first would lose the previous contents.

### Decision

`paste`, `copy` and `quicklook` are finishing actions: they close the UI with a `finish` that sets `ck_action` and `ck_uid` and carries the text or the uid. `clipboard finish` overwrites `finish.last` with a trace line, and `recordFinishFailure` appends an error. `merge` joins a text-only paste queue into one text and finishes as `paste-text`; `paste-queue` pastes the queue's first item ([Paste the queue one item at a time](#paste-the-queue-one-item-at-a-time)). `writeToPasteboard` reads all data (including the PNG conversion) before clearing the pasteboard, so missing image data leaves the previous contents in place.

### Consequences

- Any pasteboard write must read its data before clearing the pasteboard.

## Work within the Toolkit's rendering model

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Render.swift:row`, `Sources/Render.swift:previewUpdate`, `Sources/Render.swift:pillUpdates`, `Sources/Arguments.swift:CommandArguments.selectedUid`, `Sources/main.swift:dispatch`

### Context

Beyond the shared workarounds ([0005](0005-alfred-helper-conventions.md#work-around-the-toolkits-layout-and-data-binding)):
- Selection-based actions receive both the list's and the grid's selected uid; only one of them is visible.
- The search field passes no filter; the pills own it.
- Keyboard shortcuts fire even while the component they target (the queue) is hidden.

### Decision

- `selectedUid` picks the grid uid under the Images filter and the list uid otherwise.
- `render` keeps the current filter when the argument isn't a known filter.
- `queue-move` and `queue-remove` ignore shortcuts while the queue is hidden.
- The filter pill row never changes text, font or size (set in the `filter_pills` template), so it stays put; only the active pill switches to the Queue chip's bordered glass capsule.

### Consequences

- Changing pill text or size per state makes the row jump.

## Page only the unfiltered list

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Render.swift:isPaged`, `Sources/Render.swift:moreRow`, `Sources/Render.swift:initialPageSize`, `Sources/Render.swift:pageStep`, `Sources/Render.swift:pagePreloadMargin`, `Sources/main.swift:showMore`, `Sources/main.swift:dispatch`

### Context

Rendering the full history on every open is slow; filters and search must still show every match. Selection-driven paging alone is invisible and can't be triggered by mouse.

### Decision

Only the unfiltered, unsearched list is paged: `initialPageSize` rows initially, `pageStep` more per step. Selecting one of the last `pagePreloadMargin` loaded rows loads the next page. A "Show N more" row makes paging visible and clickable; selecting it or pressing ↩ or double-clicking it loads the next page and selects its first new entry.

### Consequences

- The "more" row has the uid `more`, which every command that takes a uid must reject or handle.

## Keep the session until Alfred quits

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Store.swift:Session.load`, `Sources/Store.swift:Session`

### Context

Edits, the paste queue and UI state should survive closing and reopening the window, but not an Alfred restart.

### Decision

The session stores Alfred's PID; a different PID loads a fresh session. Locking and decoding follow [0005](0005-alfred-helper-conventions.md#serialize-ui-events-with-a-session-lock).

### Consequences

- The queue and edits are lost when Alfred quits, by design.

## Detect and mask secrets

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Secrets.swift:secretPatterns`, `Sources/Store.swift:Entry.secretLabel`, `Sources/Render.swift:previewUpdate`, `Sources/main.swift:dispatch`

### Context

Clipboard history captures credentials, and the baked first screen writes entries to disk. Pins never expire, unlike Alfred's history. Plain assignment patterns would also match code such as `password: string` in TypeScript.

### Decision

Secret formats with a recognizable shape are matched most specific first (private keys, GitHub, Slack, AWS access key IDs, `sk-` API keys, JWTs, Bearer tokens). Assignments (`password=`, `api_key:` …) only count when the value has 8+ characters including a digit. A detected secret is masked everywhere, including VoiceOver labels and the baked first screen, and can't be pinned. Only color entries fill the preview swatch label, so no other text (secrets included) reaches the UI through it.

### Consequences

- Every new UI surface that shows entry text must go through the masking path.
- Detection is heuristic; the tests pin the known false positives that must stay visible.

## Treat clipboard data as private and Alfred's database as read-only

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Store.swift:Paths.ensure`, `Sources/Store.swift:loadEntries`, `Sources/Store.swift:findEntry`, `Sources/Database.swift:transient`, `Sources/Database.swift:Database`

### Context

The workflow's folders hold clipboard contents (text, OCR, thumbnails, the baked first screen). Alfred owns `clipboard.alfdb`. Swift can't import the `SQLITE_TRANSIENT` macro.

### Decision

All data and cache folders are created with mode 0700. Alfred's database is opened with `mode=ro`; the workflow never writes to it. `SQLITE_TRANSIENT` is rebuilt from its definition in `sqlite3.h` as `unsafeBitCast(-1, to: sqlite3_destructor_type.self)`.

### Consequences

- New folders must be added to `Paths.ensure`'s list.
- Writes belong in `pins.sqlite`, never in Alfred's database.

## Keep renders fast on large histories

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Classify.swift:classifiedPrefixLength`, `Sources/Store.swift:contentKey`, `Sources/Store.swift:KindCache`, `Sources/Store.swift:Paths.kinds`, `Sources/Store.swift:Paths.legacyKinds`, `Sources/Store.swift:search`, `Sources/Render.swift:previewTextLimit`

### Context

Every keystroke renders the whole history. Measured costs: scanning long entries in full for classification adds ~50 ms per render; `String(format:)` per hash byte adds ~5 ms per full load; classifying every entry is the slowest part of a render; `range(of:options:)` scans every character per keystroke when nothing matches; previews of log dumps sent ~100 KB per update.

### Decision

- Classification looks at the first `classifiedPrefixLength` characters only (code signals show up early; links and colors are short).
- `contentKey` hashes with SHA-1 and a lookup-table hex encoder.
- Kinds are cached by content hash in `kinds-v2.json` as `"kind"` or `"kind|secret label"`. `warm` deletes the unversioned `kinds.json` (`Paths.legacyKinds`). Pruning keeps only the kinds looked up in the current run, so it runs only after a full load (`warm`).
- Search folds case and diacritics once, then byte-searches with `memmem`.
- The preview text is capped at `previewTextLimit` characters; Copy and Paste use the full text.

### Consequences

- Changing what a cached kind encodes requires a new kinds file version.
- Pruning after a partial load would drop valid entries.

## Do image work in the background on small renditions

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Native.swift:thumbnail`, `Sources/Native.swift:previewImage`, `Sources/Native.swift:scaledImage`, `Sources/Native.swift:isWithinBackgroundImageLimits`, `Sources/Native.swift:thumbnailEdge`, `Sources/Native.swift:previewEdge`, `Sources/Native.swift:backgroundImageByteLimit`, `Sources/Native.swift:backgroundImagePixelLimit`, `Sources/main.swift:dispatch`

### Context

Alfred keeps images as full-size TIFFs of up to ~20 MB. OCR's first run costs ~330 ms and renditions up to ~26 ms, too slow for interactive paths. Oversized images are where decoder bugs and memory spikes happen.

### Decision

The UI loads PNG renditions (`thumbnailEdge` thumbnails, `previewEdge` previews) created with ImageIO, which decodes straight to the target size. `warm` precomputes renditions and OCR for images within `backgroundImageByteLimit` and `backgroundImagePixelLimit`; the limit check reads only the file size and image header. Larger images are processed when selected.

### Consequences

- Cached renditions and OCR text are keyed by Alfred's data hash and pruned by `warm` once the image leaves Alfred's history.

## Classify text with a scored heuristic

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Classify.swift:classifyText`, `Sources/Classify.swift:sqlPattern`, `Sources/Classify.swift:codeThreshold`, `Sources/Classify.swift:oklchToRGB`

### Context

Clipboard text must be sorted into Text, Link, Code and Color without false "Code" hits on prose. SQL keywords appear in normal sentences ("select a file").

### Decision

Each code signal adds points; reaching `codeThreshold` means Code, tuned so plain prose with one parenthesis stays Text. SQL keywords count only in uppercase. OKLCH colors convert via OKLab and linear sRGB using the matrices from https://bottosson.github.io/posts/oklab/.

### Consequences

- Changing the threshold or adding signals needs the classification tests rerun against prose samples.

## Keep percent-encoding intact in Clean Link

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Transforms.swift:cleanLink`

### Context

Re-encoding query items would turn `%2B` into `+`, which servers read as a space.

### Decision

`cleanLink` works on `percentEncodedQueryItems`, so kept parameters stay byte-identical; only tracking parameters are dropped.

### Consequences

- Don't switch to `queryItems`.

## Label icon-only state for VoiceOver

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Render.swift:accessibilityLabel`, `Sources/Render.swift:row`, `Sources/Render.swift:previewUpdate`

### Context

A row's type and pin state are shown only as icons. White or background-colored color swatches disappear against the background.

### Decision

Each row gets a VoiceOver label with type, title, app, time and "pinned"/"edited". Swatches get a 1 pt `separatorColor` hairline. In the info badge, the text carries the state in `labelColor`; the symbol only adds the accent color.

### Consequences

- New icon-only states need a matching word in `accessibilityLabel`.

## Paste the queue one item at a time

- Status: accepted
- Date: 2026-12-08
- Code: `Sources/Queue.swift:QueueItem`, `Sources/Queue.swift:PasteQueue`, `Sources/Native.swift:pasteQueued`, `Sources/Native.swift:pasteNextQueued`, `Sources/Native.swift:postPasteShortcut`, `Sources/Native.swift:isAvailable`, `Sources/Arguments.swift:commandChangesSession`, `Sources/Arguments.swift:queueNextResult`, `Sources/main.swift:startQueue`, `info.plist:queue-next`

### Context

- Pasting into several places, or several fields of a form, needs one item per paste, with the app in front between pastes; the window can't stay open for that.
- While the Toolkit window is open, a ⌘V posted by the helper doesn't reach the app ([0005](0005-alfred-helper-conventions.md#hand-off-to-the-workflow-with-finish)); Alfred's Dispatch Key Combo does. From a hotkey, with no Alfred window open, a ⌘V the helper posts does reach the frontmost app (checked on 2026-12-08).
- With pass-through modifiers, the hotkey's modifiers are still held when its workflow sends ⌘V, so a ⌘V that inherits them reaches the app as a different shortcut.
- A paste from the hotkey should feel as fast as ⌘V; *Simulate modifier keys released*, a build check and Alfred's Conditional and Dispatch Key Combo each added a noticeable delay.
- Images and files can be large and live in Alfred's data folder or on disk.

### Decision

- **Items:** a `QueueItem` stores the kind and the shown text (with edits applied) for text, the paths for files, and Alfred's data hash for images; images aren't copied. An item without a kind decodes as text.
- **Order:** ↩ in the queue view runs `queue-start`, which closes the UI with `finish` and `ck_action` `paste-queue`, so the Conditional and Dispatch Key Combo send ⌘V. The second hotkey runs `clipboard queue-next`. Both paste the first item, so there is no separate "started" state.
- **Hotkey path:** `queue-next` skips the usual setup (folders, pins database), takes the session lock, fills the pasteboard and posts ⌘V itself with only ⌘ in its flags (`postPasteShortcut`), so held modifiers don't reach the app. It then prints `ck_action` `done`, which the Conditional ignores. When the helper may not post events (`AXIsProcessTrusted`), it prints `paste-queue` and Alfred sends ⌘V instead.
- **Removal:** `PasteQueue.pasteNext` removes an item only after its pasteboard write succeeded (`isAvailable` checks images and files first); a failed write keeps it first and sets `ck_action` to `failed`, so no ⌘V is sent. An image or file that no longer exists is removed and counted as skipped.
- **Lock:** `finish paste-queue` and `queue-next` change the session, so `commandChangesSession` makes them take the session lock; every other `finish` stays read-only.
- **No build check:** the second hotkey's Run Script `exec`s the helper directly and runs `build.sh ready` only when the helper is missing, unlike every other trigger ([0005](0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh)): it runs on every paste, and queueing items needs the window, whose trigger already builds.
- **Trigger:** the second hotkey uses pass-through modifiers like every other ([0005](0005-alfred-helper-conventions.md#create-hotkeys-with-pass-through-modifiers)), since its ⌘V carries its own flags.

### Consequences

- A queued image is lost once Alfred's Clipboard History drops it; queued files follow their paths.
- If ⌘V doesn't reach the app, the item is already removed: the helper can't observe the paste.
- The posted ⌘V uses the V key's position on ANSI and ISO layouts; a layout that puts V elsewhere (Dvorak) gets a different key. Alfred's Dispatch Key Combo maps the character instead.
- Without Accessibility for Alfred, the fallback ⌘V can inherit the hotkey's held modifiers.
- Each queued paste writes the pasteboard, so Alfred's Clipboard History records the item again, as for any paste.
- A window that is open while the hotkey pastes shows the old queue until its next render.

## Show the queue's progress in a separate HUD process

- Status: accepted
- Date: 2026-12-08
- Code: `Sources/HUD.swift:showHUD`, `Sources/HUD.swift:runHUD`, `Sources/HUD.swift:HUDTimeline`, `Sources/HUD.swift:HUDWindow`, `Sources/HUD.swift:spawnDetached`, `Sources/Store.swift:Paths.hudMessage`, `Sources/Store.swift:Paths.hudLock`

### Context

- The hotkey's Run Script must return at once; Alfred waits until its output closes ([0006](0006-keyboard-lock.md#start-the-lock-as-a-detached-process-after-a-trial-tap)).
- The HUD must not take focus from the app being pasted into, and quick presses must not stack HUDs.

### Decision

- `showHUD` writes the text and a sequence number to `hud.json`, then starts `clipboard hud` detached (new session, `/dev/null` streams, close-on-exec) unless a running HUD holds `hud.lock`.
- The HUD process holds `hud.lock`, polls `hud.json`, and shows each newer message in a borderless, non-activating, status-level panel at the bottom of the screen under the pointer; it announces the text to VoiceOver. It quits a fixed time after the last message.
- Before quitting it releases the lock and reads `hud.json` once more, so a message written meanwhile either keeps it running or starts a new HUD.
- The HUD is a mode of the helper, not a second binary, and stays in Clipboard's `Sources/` rather than `alfredkit/`.

### Consequences

- The HUD's text never contains queued content, only counts and outcomes.
- Keyboard Lock has its own copy of the detached spawn; move it to shared code only when a helper that uses `alfredkit/` needs it too.
