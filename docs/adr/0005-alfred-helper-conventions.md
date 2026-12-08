# 0005: Alfred helper conventions

Scope: `alfredkit/`, the helpers of Processes, Clipboard, Teleprompter, Emoji, Espresso and Keyboard Lock in `workflows/`, and the hotkey triggers of every workflow. Code paths below are relative to the repo root.

## Build each helper on every machine with build.sh

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/processes/build.sh:ensure`, `workflows/processes/build.sh:ready`, `workflows/processes/build.sh:notify`, `workflows/keyboard-lock/build.sh:ready`, `workflows/clipboard/build.sh:ensure`, `workflows/teleprompter/build.sh:ensure`, `workflows/emoji/build.sh:ensure`, `work/today/build.sh:ensure`, `workflows/espresso/build.sh:ensure`

### Context

- Each Swift helper (`processes`, `clipboard`, `teleprompter`, `emoji`) is compiled into its Alfred UI package (`<name>.alfredui/bin/`), and each also compiles the shared sources in `alfredkit/`; Espresso's `Espresso` does too, compiled into `bin/Espresso.app`. Compiling needs the Xcode Command Line Tools (`swiftc`). The binaries are gitignored, so every machine builds them itself.
- A maintainer's sync script may run `build.sh ensure` for every workflow after each pull and stop when one fails.
- `git pull` bumps the mtime of every file it changes, so a changed source is newer than the binary.
- In zsh, a relative `$0` no longer points at the script after `cd`. A workflow folder may be symlinked into Alfred's workflows folder, and its `build.sh` then runs through the link.
- A workflow may be cloned, symlinked or imported from a `.alfredworkflow` file. There, nothing builds the helper before the first use, and `alfredkit/` sits at a different depth (or inside the workflow itself).
- A cold build takes about ten seconds per helper.
- `warm` depends on runtime state that a fresh machine may lack: Clipboard's `warm` fails while Alfred's clipboard database is missing (a fresh machine, or clipboard history off).

### Decision

- **Modes:** no argument builds the release binary and runs `<helper> warm`, so the first open after a build is already baked. `test` compiles every source except `main.swift` together with `tests/main.swift` and runs the result. `ensure` exits early when the binary exists and no `.swift` file in the helper folder or `alfredkit/` is newer than it; otherwise it re-executes the script for a full build.
- **Paths:** the script resolves `script="${0:A}"` before `cd`, so it builds in the real folder and `ensure` re-executes the resolved path; in the Swift helpers, `kit` is the `alfredkit/` folder in the workflow's folder or the nearest folder above it.
- **First use:** `ready` does what `ensure` does, but holds a lock in the helper's `bin/` so concurrent calls build once, checks for the Command Line Tools (`xcode-select -p`) and reports through notifications instead of output: `notify` asks Alfred to run the workflow's External Trigger `build-notice` (the workflow found by its `bundleid`), which feeds a Post Notification. Alfred runs it on every use: Espresso's and Keyboard Lock's scripts call it before the helper, and in the Toolkit workflows a Run Script between the triggers and the Alfred UI object runs it and passes the argument on, or `build-failed` when the build failed; a Conditional after it opens the window only for anything else, so a failed build leaves just the notification. The lock sits in the `bin/` folder closest to the helper.
- **Best effort at runtime:** runtime-dependent steps (`warm`) are best effort in every helper. A failure prints a warning (`|| echo`), and the first open renders instead (Emoji: builds the index).
- **Deviations:** Clipboard's `ensure` also checks its LaunchAgent ([0003](0003-clipboard.md#keep-the-baked-screen-fresh-with-a-launchagent)). Keyboard Lock's helper sits in `bin/` without a `.alfredui` package; its `build.sh` has no `warm` and doesn't compile `alfredkit/` ([0006](0006-keyboard-lock.md#use-a-native-panel-instead-of-the-toolkit)). Espresso's helper is packaged as `bin/Espresso.app` without a `.alfredui` package and has no `warm`; like Clipboard, its `ensure` installs a LaunchAgent, and it adds a `sudoers` mode that only you run ([0007](0007-espresso.md#keep-the-machine-awake-with-the-lid-closed-through-pmset)).

### Consequences

- In the Swift helpers, `ensure` compares the mtimes of `.swift` files only. A change to a non-Swift input (component JSON, data files) doesn't trigger a rebuild.
- A new source folder must be added to the `find` in `ensure`, or changes to it won't trigger a rebuild.
- A workflow folder builds wherever `alfredkit/` is beside it or above it; a release bundles its own copy.
- The first use waits for the build without a progress view; the notification is the only sign.
- The notices come from Alfred, like the workflows' other messages, because the helpers can't post them: before the build no helper exists, and only Espresso's is an app bundle with its own notification identity. `osascript`'s `display notification` would post as Script Editor and stay silent when Script Editor's notifications are off.
- A new Swift workflow needs the `build-notice` External Trigger wired to a Post Notification, or its build notices go nowhere.
- A new trigger that opens a Toolkit window must connect to the Run Script, not to the Alfred UI object, or it opens unbuilt on a fresh install.
- While a workflow is in Alfred, deleting its LaunchAgent plist doesn't stick: `is_current` counts the plist, so the next use installs it again. Uninstalling starts in Alfred Preferences.
- Keep the `${0:A}` resolution before any `cd`; resolving afterwards breaks relative invocations and symlinked workflow folders.
- Don't make a runtime-dependent step fatal: removing the `|| echo` from a `warm` step makes every unattended build (`ensure`, `ready`) fail on a fresh machine.

## Derive paths from the helper binary and keep user state per machine

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/processes/Sources/System.swift:Paths`, `workflows/clipboard/Sources/Store.swift:Paths`, `workflows/teleprompter/Sources/Library.swift:Paths`, `workflows/emoji/Sources/Store.swift:Paths`

### Context

The helpers run from inside Alfred's workflows folder, or from a clone symlinked into it, at a location that differs per machine. Alfred doesn't pass the workflow folder to UI scripts reliably. Usage data, preferences and sessions are personal and machine-local.

### Decision

`Paths` derives the package from `CommandLine.arguments[0]` with symlinks resolved: `bin/<helper>` sits in `<name>.alfredui/`, which sits in the workflow folder. Usage, preferences, sessions and traces live in Alfred's per-machine Workflow Data folder (`~/Library/Application Support/Alfred/Workflow Data/<bundle id>`) and cache folder (`~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/<bundle id>`).

### Consequences

- The binary must stay at `<name>.alfredui/bin/`; moving it breaks every path.
- Usage, preferences and sessions don't sync between machines. Teleprompter's prompts are the exception: they live in the workflow folder ([0004](0004-teleprompter-and-emoji.md#store-prompts-as-markdown-files-with-a-small-yaml-frontmatter)).

## Bake the first screen

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/UI.swift:bakeComponents`, `alfredkit/UI.swift:writeBakedScreen`, `workflows/clipboard/Sources/Render.swift:launchStamp`, `workflows/teleprompter/Sources/Render.swift:launchStamp`, `workflows/emoji/Sources/Render.swift:launchStamp`, `workflows/processes/Sources/main.swift:refresh`

### Context

- Alfred builds the window from `ui.json` before the helper has run, so an empty template would flash and then fill in.
- `ui.json` can only inline files from inside the `.alfredui` package, through `{fileraw:…}`.
- An image component needs an absolute path, which differs per machine. Scaling the 512 px `icon.png` down to header size looks blurry.
- `launch.json` is the file `open` trusts; a partial bake would show stale components under a fresh stamp.
- Colors depend on the appearance ([Tailwind palette](#pick-light-and-dark-colors-from-the-tailwind-palette)), so a baked screen is only right for the appearance it was baked in.

### Decision

- The helper renders the launch state of its main components into `<name>.alfredui/cache/` (gitignored), which `ui.json` includes with `{fileraw:cache/…}`.
- `writeBakedScreen` applies the update to each component template (`bakeComponents`) and writes `launch.json` only after every component. On any failure it removes `launch.json`, and the next open renders from scratch.
- The header icon is a pre-rendered `header-icon.tiff` at header size (1× and 2×), set with its absolute path at runtime.
- Clipboard, Teleprompter and Emoji write a stamp (`launchStamp`) into `launch.json` that covers every input of the baked screen, including the appearance, the component templates and the current day. On `open`, a matching stamp means the window is already correct, so the helper answers `{}` (Clipboard: only the queue state).
- Only changes to the launch state re-bake (`rerender(rebakesLaunchScreen: true)`), because each bake writes files.
- Per-workflow details: Processes bakes without a stamp, selection or preview ([0002](0002-processes-and-alfredkit.md#bake-the-list-without-a-selection-or-preview)); Clipboard bakes into Alfred's cache folder ([0003](0003-clipboard.md#bake-the-first-screen-outside-the-repo)); Teleprompter and Emoji re-bake after a use ([0004](0004-teleprompter-and-emoji.md#stamp-the-baked-screens)).

### Consequences

- Any new input to the baked screen must be added to `launchStamp`, or Alfred opens with stale content.
- Use `rerender(rebakesLaunchScreen: true)` only for changes that affect the launch state; every call costs a disk write.
- New images must be set at runtime with absolute paths.

## Serialize UI events with a session lock

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/UI.swift:lockSession`, `workflows/processes/Sources/main.swift:usesSession`, `workflows/clipboard/Sources/main.swift:changesSession`, `workflows/teleprompter/Sources/main.swift:changesSession`, `workflows/emoji/Sources/main.swift:changesSession`

### Context

Each UI event runs in its own helper process. Without serialization, a slower process could save a `session.json` that predates a faster one's changes. Some commands run long or after the window closed: `warm` (Clipboard's LaunchAgent; OCR), `finish` (blocks while Quick Look is open), Processes' `restart-wait` (runs in the background).

### Decision

`lockSession` takes an exclusive `flock` on `session.lock`, released when the process exits. Every command that may change the session takes it first. `warm` and `finish` (Processes: `finish` and `restart-wait`) only read the session: they neither take the lock nor save, so they never block interactive commands. Clipboard's `finish paste-queue` removes the pasted queue item, so it takes the lock (`commandChangesSession`). Processes reads `ps` and `lsof` before locking ([0002](0002-processes-and-alfredkit.md#hold-the-session-lock-only-to-render)).

### Consequences

- Any new command that changes the session must take the lock and must not be added to the read-only list.

## Decode stored state field by field

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/processes/Sources/System.swift:Session`, `workflows/processes/Sources/System.swift:Snapshot`, `workflows/clipboard/Sources/Store.swift:Session`, `workflows/emoji/Sources/Store.swift:Preferences`, `workflows/emoji/Sources/Store.swift:Session`, `workflows/teleprompter/Sources/Library.swift:Session`

### Context

Session, snapshot and preferences files gain fields over time, and the files on disk may come from an older build. Swift's synthesized `Decodable` initializer requires every key, so an older file fails to decode, the helper falls back to defaults, and the next save drops what the file held (Clipboard's queue and edits, Emoji's tones and usage).

### Decision

A hand-written `init(from:)` decodes every field with `decodeIfPresent` and a default: Processes' `Session` and `Snapshot`, Clipboard's `Session`, Emoji's `Preferences` and `Session`. Teleprompter's `Session` holds only the query and selection and keeps the synthesized decoder; a failed decode starts a fresh session.

### Consequences

- Every new stored field needs a `decodeIfPresent` line in the custom initializer, or old files reset. Clipboard's tests cover sessions written before newer fields existed.
- A field added to Teleprompter's `Session` that must survive an upgrade needs a custom decoder first.

## Ignore the Toolkit's echo events

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/clipboard/Sources/main.swift:rerender`, `workflows/teleprompter/Sources/main.swift:rerender`, `workflows/emoji/Sources/main.swift:rerender`

### Context

A render response that sets `select` on a list makes the Toolkit fire a `changed` event for that selection. Keystrokes that don't change the text (a modifier key) still fire the search event. Each render reloads data and sends a full update.

### Decision

`rerender` stores the selection it sends in the session (Clipboard also the page tail). The selection event (`preview` in Clipboard and Teleprompter, `select` in Emoji) returns `{}` when the uid equals the stored selection, since the render already sent the preview or footer. `render` returns `{}` when the query equals the stored one (Clipboard: filter and query). Processes routes the selection through the helper instead ([0002](0002-processes-and-alfredkit.md#move-the-selection-only-when-the-user-moves-it)) and ignores picker echoes separately ([0002](0002-processes-and-alfredkit.md#ignore-picker-echoes-after-a-shortcut)).

### Consequences

- Any code path that renders or changes the selection must go through `rerender` or keep `session.selected` in sync, or the next `changed` event is either swallowed or rendered twice.

## Show the action panel as a sheet

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/processes/Sources/Sheets.swift:actionPanel`, `workflows/clipboard/Sources/Menu.swift:actionPanel`, `workflows/teleprompter/Sources/Menu.swift:actionPanel`, `workflows/emoji/Sources/Sheets.swift:actionPanel`, `workflows/processes/Sources/main.swift:dispatch`, `workflows/clipboard/Sources/main.swift:dispatch`, `workflows/teleprompter/Sources/main.swift:dispatch`, `workflows/emoji/Sources/main.swift:dispatch`, `workflows/clipboard/Sources/Arguments.swift:CommandArguments`, `workflows/teleprompter/Sources/Arguments.swift:CommandArguments`, `workflows/emoji/Sources/Arguments.swift:CommandArguments`, `workflows/processes/Sources/Arguments.swift:panelCommand`, `workflows/processes/Sources/Arguments.swift:enterCommand`

### Context

Toolkit menus are text-only: no SF Symbols and no fixed-width shortcut column. The action panel needs the Return key drawn with the same symbol as the footer, and action names that line up. The chosen action should run in the process that already loaded and locked the session.

### Decision

⌘K opens a sheet (`actionPanel`) with a dataview of the `actionMenuItems`, a flat list without group separators. Each row's shortcut cell is a 52 pt wide flex view with three columns (the key text, the Return symbol, a weighted empty column), so shortcuts stay left-aligned and the action names line up; all four helpers build the same cell. A `return` SF Symbol shows only when the shortcut contains `returnGlyph` (`↵`, U+21B5); the rest of the shortcut is text. `MenuItem` shortcuts are therefore written with `↵` in code (the Toolkit's own `shortcut` bindings use `↩`), while the docs show ↩ to readers. `menu-run` dispatches the item's command with the selected uid in the same process, then closes the panel. `dispatch` takes the command's arguments as a parameter, so `menu-run` calls it again with a new argument list built from the action and the uid, and the caller's arguments stay unchanged; Processes' `enter` re-dispatches the same way. Each helper builds that list in a tested function outside `main.swift`, which puts the uid where the forwarded commands read it: Clipboard, Teleprompter and Emoji wrap the list in `CommandArguments`, whose `panelCommand()` turns `<helper> menu-run <action> <uid>` into `<helper> <action> <uid>`; Processes keeps a `[String]` per command, and `panelCommand` and `enterCommand(for:)` return a `ForwardedCommand` whose first argument is the row id.

### Consequences

- The panel's look and keyboard handling are maintained by hand instead of coming from the system menu.
- A `MenuItem` shortcut written with `↩` shows no Return symbol.
- A command reached through `menu-run` sees only the action and the uid; one that needs more arguments must be run from its own event, not from the panel.

## Hand off to the workflow with finish

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/UI.swift:notice`, `workflows/processes/Sources/Sheets.swift:finish`, `workflows/clipboard/Sources/Render.swift:finishAction`, `workflows/teleprompter/Sources/Sheets.swift:finish`, `workflows/emoji/Sources/Sheets.swift:finish`

### Context

- Copy and paste must happen after the Alfred UI has closed. A ⌘V posted by the helper doesn't reach the frontmost app; Alfred's Dispatch Key Combo does.
- Alfred may not continue to the following Run Script when a `finish` carries no `args`, and `finish` args pass through the Toolkit's placeholder substitution.
- A `finish` sent from an open sheet doesn't close the window.
- A status label is easy to miss, and VoiceOver doesn't announce it. After the UI closes, nobody sees anything the helper shows, and a failed `finish` followed by ⌘V would paste whatever was on the pasteboard before.

### Decision

- **Handoff:** finishing actions close the UI with a `finish` that sets an action variable (`pk_action`, `ck_action`, `tp_action`, `em_action`) and always carries an `args` string. Processes, Teleprompter and Emoji escape it; Clipboard passes the entry uid, the merged queue text escaped, or the OCR text through the `{value:ocr_text.text}` placeholder. The workflow's Run Script calls `<helper> finish`, which unescapes the argument and fills the pasteboard or opens the target (Quick Look in Clipboard, the prompt file in Teleprompter, a URL, folder or Rex session in Processes).
- **Paste:** in Clipboard, Teleprompter and Emoji, the workflow's Conditional (`^paste`) has Alfred send ⌘V. Processes doesn't paste.
- **Sheets:** a response from a sheet closes that sheet in the same response.
- **Errors in the window:** errors and refusals open a `notice` sheet.
- **Errors after the window:** each `finish` run writes a trace to `finish.last` in the cache folder. On failure, Clipboard, Teleprompter and Emoji record the error there, emit an `alfredworkflow` result with the action variable set to `failed` so the Conditional skips ⌘V, and exit 0; they overwrite `finish.last` on each run. Processes, which never pastes, only appends the error to `finish.last` (also for `restart-wait`) and exits 0.

### Consequences

- Removing the `args` from a `finish` can silently stop the workflow.
- Changing an action variable's name or values, or adding a finishing action, needs the matching change in `info.plist`'s Conditional.
- `finish.last` is the only place a post-UI error is visible; check it when an action after the window closes seems to do nothing.

## Escape Toolkit placeholders in every string

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/Placeholders.swift:escapePlaceholders`, `alfredkit/Placeholders.swift:unescapePlaceholders`, `workflows/teleprompter/Sources/main.swift:uiText`

### Context

The Toolkit substitutes `{var:…}`, `{value:…}`, `{query}` and similar placeholders in every string a script sends it, and it has no escape syntax. Process names, command lines, paths, clipboard text and prompts are data and can contain such sequences. Text typed into the UI comes back with the escaping still applied. When a keyword or hotkey opens the window without a query, the argument `{var:query}` arrives unexpanded.

### Decision

`escapePlaceholders` inserts a WORD JOINER (U+2060) after an opening brace that starts a placeholder (`{` followed by letters and `:` or `}`), which keeps the text literal on screen. Text coming back from the UI (the `finish` argument, Teleprompter's `uiText`) goes through `unescapePlaceholders`, which removes exactly that sequence. `open` treats an argument starting with `{var:` as an empty query.

### Consequences

- Every user- or data-derived string sent to the Toolkit must be escaped, including strings built from parts (`"{\(name)}"`).
- Text read back must be unescaped before it is used (pasteboard, `open`, Rex).
- Don't widen the unescape to strip other U+2060 characters.

## Work around the Toolkit's layout and data binding

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/UI.swift:sizedSheet`, `workflows/processes/Sources/System.swift:pickerValue`, `workflows/teleprompter/Sources/Sheets.swift:pickerValue`

### Context

The Toolkit is undocumented in several places; these behaviors were found by testing (the full list is in [`AGENTS.md`](../../AGENTS.md#alfred-ui-toolkit)):
- A sheet's root ignores its own size constraint, since there is no parent to apply it.
- Dataview cells bind data through `"<componentId>.<property>"` keys; `uid` identifies the row and must be unique per list. Cells are reused.
- Labels and containers keep the width of the text they were built with unless the update requests a relayout, so longer text gets truncated.
- An empty response is rejected.
- A picker read through `{value:<id>.selected}` arrives as JSON `{"value": …, "text": …}`.

### Decision

- `sizedSheet` puts the content in a fixed-size view inside the sheet root; every sheet, including `notice`, goes through it.
- Every row sets every key it could change, so a reused cell never keeps a previous row's state.
- Updates that change label text send `"relayout": true`.
- "Nothing to update" is an empty JSON object (`{}`).
- `pickerValue` extracts `value` from the picker JSON and falls back to the raw string.

### Consequences

- New sheets must go through `sizedSheet`. A new row key must be set for every row. Dropping `relayout` reintroduces truncation.
- There is no automated test against the Toolkit; re-verify these by hand after Alfred updates.

## Pick light and dark colors from the Tailwind palette

- Status: accepted
- Date: 2026-12-01
- Code: `alfredkit/Tailwind.swift:TailwindShades`, `alfredkit/Tailwind.swift:Tailwind`, `alfredkit/Tailwind.swift:isDarkMode`

### Context

The Toolkit has no light/dark color pairs, so a color set by the helper doesn't follow the appearance. Icon tiles must stay legible in both modes.

### Decision

Colors are the hex values on Tailwind CSS's color page: every color with every shade from 50 to 950, which for the colors Tailwind v3.4 already had are its v3.4 values, plus v4's taupe, mauve, mist and olive. `alfredkit/Tailwind.swift` holds the table. Light mode draws a 700 glyph on a 100 tile; dark mode a 300 glyph on a 900 tile. Every pair is at least 4.5:1 (WCAG AA), above the 3:1 required for icons. `isDarkMode` reads `AppleInterfaceStyle`; Alfred's theme pair follows the system appearance, so both match.

### Consequences

- Every color in the table keeps 4.5:1 in both pairs; a new or changed value must too.
- A baked screen depends on the appearance at bake time, so the appearance is part of the launch stamp.

## Create hotkeys with pass-through modifiers

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/appearance/info.plist:modsmode`, `workflows/processes/info.plist:modsmode`, `workflows/clipboard/info.plist:modsmode`, `workflows/teleprompter/info.plist:modsmode`, `workflows/emoji/info.plist:modsmode`, `workflows/keyboard-lock/info.plist:modsmode`, `workflows/espresso/info.plist:modsmode`

### Context

A Hotkey trigger's **Trigger behaviour** defaults to *Simulate modifier keys released*, which adds a noticeable delay before the window opens or the action runs.

### Decision

Every Hotkey trigger ships with `modsmode` 2, *Pass through modifier keys (Fastest)*: Appearance, Processes, Clipboard, Teleprompter, Emoji, Keyboard Lock and Espresso. Exception: a hotkey whose workflow then sends keys itself keeps `modsmode` 0, *Simulate modifier keys released*: Clipboard's Paste Queue hotkey, which ends in a Dispatch Key Combo ⌘V ([0003](0003-clipboard.md#paste-the-queue-one-item-at-a-time)).

### Consequences

- Keys pressed while the hotkey's modifiers are still held arrive with those modifiers.
- A new Hotkey trigger must keep `modsmode` 2, or opening it feels slow, unless its workflow sends keys right after it.

## Read Workflow Configuration from prefs.plist, then info.plist

- Status: accepted
- Date: 2026-12-04
- Code: `alfredkit/Configuration.swift:userConfigurationValue`, `alfredkit/Configuration.swift:userConfigurationFlag`

### Context

Alfred saves a Workflow Configuration value to `prefs.plist` in the workflow folder once it's changed; until then, only `info.plist` declares its default under `userconfigurationconfig`. Alfred passes the values to its own scripts as environment variables, but not to processes started elsewhere, like a LaunchAgent, and whether Toolkit UI scripts receive them is undocumented. Processes, Teleprompter and Espresso each read a setting.

### Decision

`userConfigurationValue` returns the value saved in `prefs.plist`, else the default `info.plist` declares; the environment isn't read. `userConfigurationFlag` reads a checkbox through it: a Bool or number counts as is, text counts as on when it is `1`, `true` or `yes` in any case, and anything else is off. Each helper parses other values itself (Processes' `parseLimit`, Espresso's `parsePercent`).

### Consequences

- The lookup depends on Alfred's on-disk format for Workflow Configuration; if Alfred changes it, every setting falls back to its declared default.
- A shipped default lives only in `info.plist`; code reads it from there instead of repeating it.

## Name helpers after their workflow

- Status: accepted
- Date: 2026-12-04
- Code: `workflows/processes/Sources/Render.swift:helper`, `workflows/clipboard/Sources/Render.swift:helper`, `workflows/emoji/Sources/Render.swift:helper`, `workflows/teleprompter/Sources/Render.swift:helper`, `workflows/processes/build.sh:binary`, `workflows/clipboard/build.sh:binary`, `workflows/emoji/build.sh:binary`, `workflows/teleprompter/build.sh:binary`, `workflows/keyboard-lock/build.sh:binary`, `workflows/espresso/build.sh:binary`, `workflows/espresso/Sources/Info.plist:CFBundleExecutable`

### Context

- macOS shows a helper's executable name to people: in Activity Monitor and the Processes workflow, and in System Settings → General → **Login Items** for the LaunchAgents of Clipboard and Espresso.
- The helpers were called `prockit`, `clipkit`, `emojikit`, `promptkit`, `lockkit` and `espkit`, names that say nothing to someone who installed a workflow.
- The workflows are meant to be shared, and their folders are read on GitHub.

### Decision

- Each helper is named after its workflow, in lowercase with hyphens: `processes`, `clipboard`, `emoji`, `teleprompter`, `keyboard-lock`. Espresso's executable is `Espresso` inside `Espresso.app`, matching its notifications.
- A Toolkit package is `<workflow>.alfredui`, and every workflow keeps its Swift sources in `Sources/`.
- The shared library keeps the name `alfredkit/`: only contributors see it.

### Consequences

- Helpers started by Alfred run under Alfred's permissions ([0006](0006-keyboard-lock.md#block-keys-with-a-session-event-tap-under-alfreds-accessibility)), so renaming one needs no new grant.
- A LaunchAgent's `ProgramArguments` names the executable, so renaming one reinstalls the agent; `ensure` and `ready` do that because `build.sh` changed.
