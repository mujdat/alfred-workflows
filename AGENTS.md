# alfred-workflows: agent guide

Scope: the whole repo: the Alfred 6 workflows in `workflows/`, the shared Swift code in `alfredkit/`, `docs/adr/` and `tools/`. Reasons for the shared helper conventions are in [ADR 0005](docs/adr/0005-alfred-helper-conventions.md).

## Rules

- Prefer the simplest shape that works (see Choosing the shape). Only depend on macOS and Alfred itself: no other workflows, no downloaded Automation Tasks (a three-line `osascript` call replaces one).
- Reuse `alfredkit/*.swift`; don't copy it.
- Never document current hotkey or keyword values; say where to set them.
- Each workflow has a `README.md` built from [`README.template.md`](README.template.md); list it in the root `README.md`.
- Every bug fix gets a red/green test (`tests/main.swift` with the `expect(actual, expected, name)` harness).
- API keys of the Toolkit are British (`colour`, `centre`, `contenttintcolour`). Keep them; everything else in code and docs is American English.

## Repo mechanics

- Each workflow lives in `workflows/<name>/`, named after the workflow in lowercase with hyphens. Alfred loads it from a `user.workflow.<UUID>` folder in its workflows folder; for development that folder is a symlink into the clone (see [`README.md`](README.md#from-a-clone)). A new workflow gets its own folder here and a fresh `uuidgen` for its link.
- Alfred reads and rewrites `info.plist` while running, including hotkey assignments. Change single keys with `plutil -replace <key> …`, check with `plutil -lint`, and review Alfred's own edits before committing them.
- `prefs.plist` holds a user's Workflow Configuration values and is gitignored; defaults live in `info.plist`.
- Releases are per workflow: a tag `<folder>/v<version>` makes `.github/workflows/release.yml` run `tools/package-workflow`, which packs the workflow's tracked files without `tests/`, with a copy of `alfredkit/` when `build.sh` uses it. The tag's version must equal `version` in `info.plist`: bump it in the pull request you'll release ([ADR 0009](docs/adr/0009-releases.md)). Keep everything a workflow needs at runtime inside its folder or in `alfredkit/`. Only the owner can push release tags ([ADR 0008](docs/adr/0008-branch-protection.md)); push each tag on its own (`git tag espresso/v1.1.0 main && git push origin espresso/v1.1.0`), since GitHub starts no workflow for a push of more than three tags.
- Every `info.plist` must pass `tools/check-workflows`: author, website, bundle ID `dev.mujdat.<folder>` (the folder is the `name` in kebab case, a short explanatory name such as Clipboard or Projects), default category, description, `readme` ending, version, and the workflow's name in `.github/ISSUE_TEMPLATE/bug.yml` ([ADR 0010](docs/adr/0010-workflow-metadata.md)). The `readme` starts with the README's first sentence, plus its constraint sentence if any; the check doesn't verify that part.
- `alfredkit/*.swift` is Swift shared by every helper except Keyboard Lock's: placeholder escaping, Tailwind palette and `isDarkMode`, sheets, notices, `emit`, `applyUpdate`, screen baking with `bakeComponents`/`writeBakedScreen`, `lockSession`, and the Workflow Configuration lookup `userConfigurationValue`/`userConfigurationFlag`. File names must stay unique across a helper's sources (swiftc rejects duplicates).
- `main` changes only through squash-merged pull requests with the `Checks` job passing; only the owner may push or force-push directly. The rules live in `.github/rulesets/` ([ADR 0008](docs/adr/0008-branch-protection.md)); edit them there and update GitHub to match.
- Every `uses:` in `.github/workflows/` names a full commit SHA, with no version comment; Dependabot moves the SHAs ([ADR 0011](docs/adr/0011-github-security.md)).
- Builds run unattended (`ensure` after a pull, `ready` on first use), so build steps that depend on runtime state (Alfred's DB, permissions) must not be fatal.

## Patterns

### Choosing the shape

| Need | Use |
|---|---|
| One action, no UI | Keyword/Hotkey → Run Script (Finder Path, Appearance) |
| One action that keeps running with a small window | Keyword/Hotkey → Run Script that starts a detached Swift helper `bin/<workflow>` (gitignored) showing an AppKit panel; errors go to a Post Notification (Keyboard Lock) |
| State that lives in the menu bar | LaunchAgent running a Swift helper packaged as `bin/<Name>.app` (gitignored, for its own notifications) with an `NSStatusItem`; a Script Filter reads its state file and a Run Script sends it commands as distributed notifications (Espresso) |
| Pick from a list | Script Filter returning JSON items (Projects) |
| Rich window: list and preview, sheets, shortcuts | Alfred UI Toolkit (`.alfredui` package) and a compiled Swift helper `<workflow>.alfredui/bin/<workflow>`, gitignored (Clipboard, Emoji, Processes, Teleprompter) |

### Triggers

- Keywords are configurable through Workflow Configuration (`userconfigurationconfig` textfield and `"keyword": "{var:name}"`). Exceptions: Finder Path and Projects set their keyword on the trigger itself, so it has no separate default; their READMEs say which trigger holds it.
- Hotkeys are created unset (`hotkey 0`, `hotmod 0`, `hotstring ""`; the owner's own assignments are then committed with `info.plist` and act as suggested defaults) with `modsmode: 2` (*Pass through modifier keys*; [ADR 0005](docs/adr/0005-alfred-helper-conventions.md#create-hotkeys-with-pass-through-modifiers)).

### Alfred UI Toolkit

The Toolkit's reference is [Alfred's UI docs](https://www.alfredapp.com/help/alfredui/): look up a component, property or action there before using it. Everything below that doesn't link a doc page was learned by testing. A `.alfredui` folder holds `ui.json`. Alfred builds the window from it, runs scripts on events and applies the JSON they print.

**Components** seen working: `view` (layouts `border` with regions top/left/centre/right/bottom, `flex` with rows/cols and `grid` constraints plus `colweight`, `inline` horizontal/vertical, `stack`, `form` for label/value pairs), `label`, `textfield`, `textarea`, `button` (`bordershape: capsule`, `effect: glass`), `imageview` (image `{type: symbol|file|fileicon, src}`), `dataview` (lists and grids), `picker` (`items: [{text, value}]`, `selected`), `markdownarea` (renders Markdown; see Gotchas). Alfred's docs also cover `checkbox`, `file`, `passwordfield`, `progress` and `webkitview`, which no workflow here uses yet.

**Events:** `launched`, `preload`, `actioned`, `changed`, `typingstopped`, `mousedown`, `mouseup`, `clicked`, `doubleclicked`, `quit` (the window closes; Processes uses it).

**Shortcuts** on a view: `{"shortcut": "⌘K", "action": …}`; sheets have their own.

**Actions:**

- `{"type": "script", "src": "bin/helper", "args": [...], "async": bool}`: runs relative to the package; prints JSON.
- `{"type": "json", "src": {...}}` with keys `update` (`{"ids": {id: props}, "relayout": true}`), `sheet` (`{id, root, closeonescape}` to open, `{"close": id}` to close; both in one object replace one sheet with another), `finish` (`{"variables": {...}, "args": "..."}` closes the UI and continues the workflow), `functions` (`{"ids": {list: "selectnext"}}`, or an array of names such as `["selectnone", "scrolltop"]`).
- `{"type": "function", "src": id, "args": "selectnext"}`.

**Pulse:** a top-level `pulse` in `ui.json` (`src`, `args`, `interval` in seconds, `intervalmode` `delay` or `regular`, `now: true` for one run at once) runs a script periodically while the window is open; its JSON output applies like an action, and a `pulse` key in any response reconfigures it (`interval: 0` stops it). Use it for live data ([docs](https://www.alfredapp.com/help/alfredui/pulse/)).

**Placeholders** in args: `{value:id.text}`, `{value:id.selected}` (a picker returns JSON `{"value","text"}`), `{value:list.selected.uid}`, `{data:uid}` inside dataview cells, `{var:name}`, and in `ui.json` `{fileraw:path}` to inline a JSON file relative to the package (`fileraw`, not `file`, so placeholders inside the data stay untouched).

**Dataview cells** bind by `"<componentId>.<property>"` keys (`title.text`, `icon.hidden`); `uid` identifies the row; `init`/`selected` maps restyle the selected row. Cells are reused, so every row sets every key it might change.

#### Gotchas

- The Toolkit substitutes `{var:…}`, `{query}` etc. in **every string a script sends**, with no escape syntax. Escape user and data text with `escapePlaceholders` (WORD JOINER after the brace) and run text coming back through `unescapePlaceholders`. Also escape `{name}` built from parts (`"{\(name)}"`), not just the name.
- An empty response is rejected: "nothing to do" is `{}`.
- `changed` doesn't fire for text the helper sets through `update`, so a hidden field can't drive a loop; use the pulse.
- A dataview selects its first row by itself, at window build and whenever its data is replaced, unless `"behaviour": {"selection": {"allowempty": true}}` is set; only then does an empty `select` mean no selection ([docs](https://www.alfredapp.com/help/alfredui/components/dataview/); they also call it `behaviour.allowemptyselection`, so Processes sets both).
- A dataview's own selections arrive in `changed` exactly like a user's pick. When it matters whose selection it is, handle `clicked` instead of `changed` and route ↑/↓ through the helper.
- To clear a selection, send `"functions": {"ids": {"<list>": ["selectnone"]}}`; functions run after `update`, and `scrolltop` scrolls up.
- `autoselect` exists only for partial edits under `data.modify`.
- A sheet's root ignores its size: wrap content with `sizedSheet`.
- A `finish` sent from a sheet leaves the window open; close the sheet in the same response.
- While the Toolkit window is open, a ⌘V posted by the helper never reaches the target app. Paste = `finish` → Run Script fills the pasteboard → Conditional `{var:<prefix>_action} =~ ^paste` → Dispatch Key Combo ⌘V. On failure the Run Script prints `{"alfredworkflow": {"variables": {"<prefix>_action": "failed"}}}` so ⌘V is skipped. From a hotkey with no Alfred window open, the helper may post ⌘V itself with explicit flags (Clipboard's `postPasteShortcut`).
- Content can't be added to an open sheet: pre-create hidden slots and fill them with updates (Teleprompter's variable chips).
- No per-word colors anywhere; Markdown has no color syntax. Inline code is the only distinct inline style. Colored things must be views with backgrounds.
- `markdownarea` sometimes draws list bullets square right after its text is replaced; the next redraw makes them round. It's Alfred's bug: don't work around it in the helper.
- `markdownarea` renders at its natural height, which is much taller than one line; with a fixed small height it showed nothing. Use labels for one-line rows.
- A `button` with both `image` and `text` draws them on top of each other.
- Adaptable macOS colors (`labelColor`, `systemOrangeColor`) and Alfred's theme colors follow the appearance by themselves, but a fixed value (hex, `rgb()`) has no light/dark pair, and the docs offer alpha only for hex, `rgb()` and `hsv()` ([docs](https://www.alfredapp.com/help/alfredui/properties/colour/)). Pick Tailwind shades in the helper from `AppleInterfaceStyle` (`isDarkMode`) and include the appearance in the launch stamp; for a translucent theme color, put it on its own view with `opacity`.
- Images need absolute paths, which differ per machine: bake them. Render small images at their display size (1× and 2× TIFF); scaling a 512 px PNG down looks blurry.
- Containers keep the size of the text they were built with unless the update has `"relayout": true`.

### Swift helper pattern

- Name things after the workflow, in lowercase with hyphens: the package `<workflow>.alfredui`, the helper `bin/<workflow>` (what Activity Monitor, Login Items and Privacy & Security show) and the Swift sources in `Sources/`; only the shared library keeps the name `alfredkit/`.
- One binary per workflow, one process per UI event, commands dispatched in `main.swift`. Keep logic in other files so tests can compile it (`build.sh test` compiles everything except `main.swift`).
- **Baked first screen:** component templates in `<pkg>/components/` are filled with the launch state and written to `<pkg>/cache/` (gitignored) for `{fileraw:cache/…}`. `launch.json` holds a stamp of every input (data files' mtimes, appearance, templates, day); `open` returns `{}` when it matches, else re-renders. Bake all-or-nothing (`writeBakedScreen`). The `launched` event script runs `async`. Live data (Processes) bakes without a stamp or selection and re-renders on every open ([ADR 0002](docs/adr/0002-processes.md#bake-the-list-without-a-selection-or-preview)).
- **State:** a `Session` JSON in `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/<bundleid>/`, guarded by `lockSession`. Decode every field with `decodeIfPresent ?? default`. Persistent user data goes to `~/Library/Application Support/Alfred/Workflow Data/<bundleid>/` or, if it should be versioned, into the workflow folder.
- Ignore the UI's own echoes: a render's `select` fires `changed`; compare with the stored selection and return `{}`.
- Validate ids that become file names (no `/`, no leading `.`); compare names case-insensitively.
- Anything that stops processes: confirm with the exact PIDs plus start times and re-check them right before signaling, check afterwards whether they're gone, and read files under other processes' folders only as small regular files (`readSmallFile` in Processes' `System.swift`).
- External commands (`ps`, `lsof`) get a timeout (`runCommand`, same file).
- Errors become a `notice` sheet (main window) or are written to `finish.last` in the session's cache folder (see **State**; after `finish`, where nothing can show them).
- `build.sh`: copy Processes'. Modes are default (build and warm), `test`, `ensure` and `ready` (`ensure` under a lock, reporting through the workflow's `build-notice` External Trigger) ([ADR 0005](docs/adr/0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh)); Clipboard and Espresso add `install` (build plus their LaunchAgent), which their `ensure` runs, and Espresso adds `sudoers`. Every trigger goes through a Run Script that runs `./build.sh ready` before the helper, in Toolkit workflows followed by a Conditional in front of the Alfred UI object; Clipboard's Paste Queue hotkey runs it only when the helper is missing ([ADR 0003](docs/adr/0003-clipboard.md#paste-the-queue-one-item-at-a-time)). Keyboard Lock deviates: `bin/keyboard-lock`, no `alfredkit/`, no warm ([ADR 0006](docs/adr/0006-keyboard-lock.md#use-a-native-panel-instead-of-the-toolkit)). Espresso deviates: `bin/Espresso.app`, no warm, and its `ensure` also compares the non-Swift files in `Sources/` and `icon.png` ([ADR 0007](docs/adr/0007-espresso.md#package-the-helper-as-espressoapp)).

### Look and feel

- Window 880×540, `blur: true`; header row: magnifier, search field (font 20, no border), optional glass capsule buttons, workflow icon (30 pt, baked `header-icon.tiff`); optional row of glass filter pills below it; left list 330 wide (Emoji: a grid instead) with the preview on the right; footer with status text, the primary action and "Actions ⌘K".
- ⌘K opens an action panel sheet listing only applicable actions with a fixed-width shortcut column (`Menu.swift` in Clipboard and Teleprompter, `Sheets.swift` in Emoji and Processes).
- Colors: every Tailwind color and shade (50–950) from `Tailwind` in `alfredkit/Tailwind.swift`; light mode 700 glyph on 100 tile, dark mode 300 on 900 (all ≥ 4.5:1).
- Accessibility: VoiceOver labels on rows, cells, pills and buttons; status as text plus symbol, never color alone; keyboard paths for every action.
- **Icon:** 512 px, white SF Symbol (semibold, ~230–250 pt) on a rounded tile (24 px inset, 104 px radius) with a vertical Tailwind 400→700 gradient; second symbol layer white at 60 %, the tile's dark shade, or a Tailwind accent gradient (Keyboard Lock: amber 100→500). Espresso deviates: a green, white and red cup filled with coffee, with a drop shadow, on a navy tile. Every workflow gets its own hue. Taken: slate (Appearance), orange (Clipboard), blue (Finder Path), emerald (Projects), amber (Emoji), violet (Teleprompter), fuchsia (Processes), indigo (Keyboard Lock), navy (Espresso, outside Tailwind); rose and cyan belong to the owner's private workflows. Free: red, yellow, lime, green, teal, sky, purple, pink and the grays (gray, zinc, neutral, stone, taupe, mauve, mist, olive), which sit close to slate.

## Verifying changes

Run the checks in [`CONTRIBUTING.md`](CONTRIBUTING.md#check-your-change); run `plutil -lint info.plist` after any `plutil` change.

Never run `./build.sh install`, `./build.sh ensure` or `./build.sh ready` in Clipboard: all three can reinstall its LaunchAgent. In Espresso they restart its LaunchAgent, which turns Espresso off; `./build.sh sudoers` asks for a password and is the owner's to run.

UI log: `~/Library/Application Support/Alfred/AlfredUI/Logs/<log.path>`; set `log.level` to `info` in `ui.json` to see every event.

## Working with the owner

- Don't drive the macOS UI from the terminal (synthetic keys, screenshots, Apple Events): the terminal app lacks those permissions by choice. Verify headlessly (tests, running the helper with args, logs) and give the owner a short numbered test script for the UI part.
- Ask design questions with options and a recommendation.

## No code comments

This repo has no code comments. This rule overrides any global instruction to write "why" comments.

- **Code** explains itself through names and structure.
- **Non-obvious decisions** (a platform quirk, a safety rule, a constraint you measured) go into an ADR in `docs/adr/`. Extend the record for that area, or add one from `docs/adr/template.md`.
- **A hack you can't fix now** gets a GitHub issue labeled `comment-sweep`, not a comment that excuses it.
- **Tool directives** stay: shebangs, `shellcheck`/`swiftlint`/`luacheck` directives and modelines.

`tools/comment-ratchet` enforces the rule through `.githooks/pre-commit` and CI; [ADR 0001](docs/adr/0001-no-code-comments.md) says why. Before changing how it reads a language, add a case to `tools/test_comment_ratchet.py`.

## Documentation

### Which document holds what

| Document | Reader | Contains | Never contains |
|---|---|---|---|
| `README.md` (root) | Someone deciding whether to install a workflow | What the repo is, the workflows with one line each, how to install and update, how the workflows are built | Per-workflow details, reasons |
| `CONTRIBUTING.md` | Someone sending a pull request | Development setup, checks, pull request expectations | Workflow behavior, reasons |
| `.github/SECURITY.md` | Someone who found a vulnerability | How to report it privately, scope, supported versions | Details of any vulnerability, reasons |
| Workflow README | Someone using or maintaining one workflow | Behavior, triggers (where to set them), requirements and what fails without each, build, a short architecture note, data locations, troubleshooting | Tuning values, current hotkeys or keywords, Toolkit facts, reasons |
| `info.plist` `readme` | A user in Alfred Preferences | The README's first sentence (plus its constraint sentence, if any), then `Details: README.md in this workflow's folder.` | Triggers, shortcuts, build notes |
| ADR (`docs/adr/`) | Anyone changing the code a record names | One decision per section: context, decision, consequences, the code it covers, open issues | How-to steps, history |
| Agent guide (`AGENTS.md`) | Coding agents | Rules, repo mechanics an agent would otherwise break, patterns, verification commands | User-facing behavior, reasons (link the ADR) |

Each fact has one owner; everything else links to it.
- **Install:** installing lives in `README.md`; developing lives in `CONTRIBUTING.md`.
- **Workflows:** per-workflow usage lives in that workflow's README.
- **Shared helper decisions:** decisions shared by every Swift helper live in ADR 0005; the per-workflow ADRs keep only deviations.
- **Toolkit:** Alfred UI Toolkit facts live in this file.
- **Values:** a tuning value lives in code; an ADR names the constant, and a README names the setting and where to change it. A shipped default appears once.

One-time procedures (migrations, history rewrites) go into the PR or issue that caused them.

### Style

- **Language:** American English. Quoted UI labels keep their spelling (Alfred's "Trigger behaviour"); German UI text appears in quotes.
- **Voice:** instructions in the imperative ("Run", "Set"), behavior in the present tense ("↩ pastes"). Address the reader as "you"; never "we".
- **Headings:** one H1 per file. Sentence case, no numbers (except the step headings of a skill), no `&`, no parentheses. A blank line after every heading. No `---` rules.
- **Keys:** glyphs only, modifiers in Apple order ⌃⌥⇧⌘ (`⇧⌘P`). Return is `↩`, escape `⎋`, delete `⌫`, arrows `↑ ↓ ← →`. Never `Cmd+` or `Opt+`, never backticks around keys. A hotkey is a global Alfred trigger; a shortcut is a key inside a window. Key tables are `| Shortcut | Action |`, one row per shortcut.
- **References:** files, paths, commands, functions, settings and symbols in backticks. UI paths as plain text joined by ` → `, with only the label to set in bold: System Settings → Privacy & Security → **Accessibility**. Link another doc on its first mention in a section, with a relative path. Workflows by display name (Clipboard), not by folder name, except in links.
- **Code blocks:** always tagged (`zsh`, `text`, `json`, `toml`, `markdown`). No `$` prompts. Say where to run them ("in this folder", "from the repo root").
- **Lists and tables:** a table for mappings with two or more columns; a numbered list for steps in order; bullets with a bold lead (`- **Label:** text.`) for parallel facts, at most two levels; prose for cause and effect. Troubleshooting entries are `- **<Symptom as the user sees it>:** <cause>. <Fix>.`
- **Warnings:** only `> [!WARNING]`, for data loss or "do this first or it breaks". Everything else is prose.
- **Values:** no counts, durations, thresholds, versions or current hotkeys in READMEs.
- **Lines:** one paragraph per source line; no hard wrapping.

### Terms

| Use | Not |
|---|---|
| machine | Mac, computer |
| repo | repository |
| Alfred's workflows folder | preferences folder |
| helper (`bin/<workflow>`) | binary, backend, kit |
| baked first screen | launch cache, launch screen |
| Alfred UI Toolkit, then Toolkit | UI framework |
| pull request (prose), PR (tables) | merge request |

### Templates

- **Workflow README:** [`README.template.md`](README.template.md)
- **ADR:** [`docs/adr/template.md`](docs/adr/template.md)
- **Agent guide:** this file's shape: a scope line, then Rules, Repo mechanics, Patterns, Verifying changes, Working with the owner, then the repo-wide rules.
