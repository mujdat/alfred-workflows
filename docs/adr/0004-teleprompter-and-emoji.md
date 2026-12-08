# 0004: Teleprompter and Emoji workflows

Scope: `workflows/teleprompter/` (Teleprompter) and `workflows/emoji/` (Emoji). Code paths below are relative to the repo root.

## Stamp the baked screens

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Render.swift:launchStamp`, `workflows/teleprompter/Sources/Render.swift:writeLaunchCache`, `workflows/teleprompter/Sources/main.swift:dispatch`, `workflows/emoji/Sources/Render.swift:launchStamp`, `workflows/emoji/Sources/Render.swift:writeLaunchCache`, `workflows/emoji/Sources/main.swift:dispatch`

### Context

Baking follows [0005](0005-alfred-helper-conventions.md#bake-the-first-screen). Using a prompt moves it to the top of the list; using an emoji changes the frequent row. Frequent emoji fade over time, and Teleprompter shows "Today" and "Yesterday".

### Decision

Both helpers bake the list or grid, the preview, the footer and the header icon, and store the selection in `launch.json` next to the stamp. Teleprompter's stamp covers every prompt file, usage (order, "Last used"), the appearance, the templates and the day. Emoji's covers the index, tones and usage, the appearance (pill colors), the templates and the day. `finish` re-bakes after a use, so the next open needs no render.

### Consequences

- A new input to either first screen must be added to its `launchStamp`.

## Work around Toolkit limits in the prompt and emoji windows

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/Sources/Render.swift:selectionColor`, `workflows/emoji/Sources/Render.swift:toneUpdates`, `workflows/emoji/Sources/Render.swift:GridItem`, `workflows/emoji/Sources/Sheets.swift:emojiCell`, `workflows/teleprompter/Sources/Render.swift:row`, `workflows/teleprompter/Sources/Render.swift:previewUpdate`, `workflows/teleprompter/Sources/Sheets.swift:buttonRow`, `workflows/teleprompter/Sources/Sheets.swift:chipUpdates`, `workflows/teleprompter/Sources/main.swift:dispatch`

### Context

Beyond the shared workarounds ([0005](0005-alfred-helper-conventions.md#work-around-the-toolkits-layout-and-data-binding)):
- A glass button with a border draws its content tint black.
- Components can't be added to an open sheet.
- Grid layouts have no "align right/left" option.
- Frequent emoji appear twice: in the frequent row and in their group.

### Decision

- Selection outlines use `alfredSelectedResultBackgroundColor`, so they follow the Alfred theme; Emoji cells use a 3 px border in that color instead of a fill, because a filled cell drowns a colorful emoji.
- Emoji cells get prefixed uids (`f:`/`e:`), so the frequent row and the groups don't share a uid.
- The active skin tone gets a separate ring view around its dot; the dot button itself stays borderless.
- The prompt editor has 8 fixed chip slots plus a "+N" label that `chipUpdates` fills; the `editor-variables` event fires on every keystroke, so the chips reflect the current text.
- A weighted empty grid column pushes buttons right (`buttonRow`).

### Consequences

- Prompts with more than 8 variables show only the first 8 chips.
- Giving the tone dot button a border turns it black (covered by a test in Emoji's `tests/main.swift`).

## Build the emoji index from bundled Unicode and CLDR data

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/data/update.sh`, `workflows/emoji/Sources/Catalog.swift:toneKey`, `workflows/emoji/Sources/Catalog.swift:parseEmojiTest`, `workflows/emoji/Sources/Store.swift:cldrKeywords`, `workflows/emoji/Sources/Store.swift:buildIndex`, `workflows/emoji/Sources/Store.swift:indexStamp`, `workflows/emoji/Sources/Store.swift:loadIndex`, `workflows/emoji/Sources/Native.swift:rendersNatively`, `workflows/emoji/Sources/Search.swift:IndexedEmoji`

### Context

The picker needs every emoji with English and German names and keywords, its group, colors and skin-tone variants, and only emoji the installed Apple Color Emoji font can draw. A sequence newer than the installed font falls apart into several emoji side by side (twice the width or more) or falls back to LastResort. Glyph counts can't decide this: couples with a heart are one emoji drawn from two glyphs. Building the index takes a few seconds.

### Decision

`data/` bundles Unicode's `emoji-test.txt` and CLDR's English and German annotations (main and derived); `data/update.sh` refreshes them. `parseEmojiTest` keeps fully-qualified emoji in file order, skips the Component group (bare modifiers, hair styles), reads each line's trailing `# 😀 E1.0 grinning face` (emoji, Emoji version, name) and folds skin-tone variants into their base via `toneKey` (the sequence without skin-tone modifiers and U+FE0F). CLDR entries for skin-tone variants are skipped: tones aren't separate emoji in the grid, and their keywords only add tone names ("helle Hautfarbe"). The English name is Apple's, or Unicode's where macOS has none. `rendersNatively` keeps an emoji only if every glyph run uses AppleColorEmoji and the line is at most 1.25× the font size wide. The index is cached and rebuilt only when its stamp changes: index format version, macOS version string (emoji font and names), and the bundled data files. `build.sh` builds it in `warm`; when that fails, the first open builds it ([0005](0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh)).

### Consequences

- Changing the index structure requires bumping `indexFormat`.
- The 1.25× width threshold is the line between "one emoji" and "fell apart"; check new multi-glyph sequences against it after macOS updates.
- When a new Unicode emoji version is out, `data/update.sh` refreshes `data/`, then `./build.sh` rebuilds the index, and `data/` is committed.

## Detect each emoji's dominant colors from its rendered glyph

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/Sources/Native.swift:glyphPixels`, `workflows/emoji/Sources/Colors.swift:PixelSample`, `workflows/emoji/Sources/Colors.swift:EmojiColor.words`, `workflows/emoji/Sources/Colors.swift:dominantColors`

### Context

Users search by color ("rot", "blue"), but neither Unicode nor CLDR record emoji colors.

### Decision

The glyph is drawn into a 48 px premultiplied RGBA bitmap; only clearly visible pixels (alpha > 200) are kept, and RGB is divided by alpha, which is safe and accurate enough at that alpha. Pixels become HSB samples (hue 0–360, saturation and brightness 0–1) and are bucketed into named colors. `dominantColors` returns the colors that cover at least a fifth of the visible pixels, largest first, at most two. Each color has English and German search words (`EmojiColor.words`).

### Consequences

- The bucket thresholds were tuned by eye; changing them changes search results for many emoji.
- Results depend on the installed emoji font.

## Rank emoji search results by match strength and recent use

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/Sources/Search.swift:matchRank`, `workflows/emoji/Sources/Search.swift:search`, `workflows/emoji/Sources/Search.swift:frequencyScore`

### Context

Queries mix English and German, and short prefixes must not match the middle of words ("cat" shouldn't find "education").

### Decision

Words match only at their start. Per query word the match strength is, best first: exact name word, exact keyword ("krank" for 🤒), start of a name word ("krank" in "Krankenhaus"), start of a keyword, a color word or the group. The weakest word decides the rank; among equals, an English name that starts with the whole query comes first, then file order. The frequent row uses a use count that fades with a one-week half-life, so emoji used a lot long ago give way to current ones.

### Consequences

- A query word that matches nothing excludes the emoji.
- Changing the half-life changes the baked first screen daily (the day is part of the launch stamp).

## Resolve skin tones from a default plus per-emoji choices

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/Sources/Tones.swift:SkinTone.dotColor`, `workflows/emoji/Sources/Tones.swift:resolvedEmoji`, `workflows/emoji/Sources/Store.swift:Preferences`, `workflows/emoji/Sources/main.swift:dispatch`

### Context

Users pick a default skin tone and can override it per emoji. Multi-person emoji have variants with mixed tones.

### Decision

`Preferences` stores the default tone and per-emoji choices (base emoji → chosen variant) per machine ([0005](0005-alfred-helper-conventions.md#derive-paths-from-the-helper-binary-and-keep-user-state-per-machine)). The displayed emoji is the per-emoji choice if one exists, otherwise the variant where every person has the default tone, otherwise the base. Mixed-tone variants are only reachable through an explicit choice (`tone-pick`). A choice equal to what the default tone already gives isn't stored, so that emoji keeps following the default. The tone dots (`SkinTone.dotColor`) use the colors of Apple's own tone picker; the "none" dot is the yellow of the untoned emoji.

### Consequences

- Changing the default tone changes every emoji without an explicit choice.

## Page the emoji grid

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/emoji/Sources/Render.swift:initialPageSize`, `workflows/emoji/Sources/Render.swift:pageTail`

### Context

Rendering thousands of emoji cells in one response is slow.

### Decision

The grid starts with 240 cells (20 rows of 12) and loads 240 more once the selection reaches the last row of the loaded page (`pageTail`).

### Consequences

- `initialPageSize` and `pageStep` should stay multiples of `gridColumns`, or the last loaded row is partial.

## Store prompts as Markdown files with a small YAML frontmatter

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Prompt.swift:tokenPattern`, `workflows/teleprompter/Sources/Prompt.swift:fill`, `workflows/teleprompter/Sources/Prompt.swift:parsePrompt`, `workflows/teleprompter/Sources/Prompt.swift:scalar`, `workflows/teleprompter/Sources/Prompt.swift:serialize`, `workflows/teleprompter/Sources/Prompt.swift:Variable.hasSettings`, `workflows/teleprompter/Sources/Prompt.swift:formatOptions`, `workflows/teleprompter/Sources/Library.swift:Paths`, `workflows/teleprompter/Sources/Library.swift:promptsFolder`, `workflows/teleprompter/Sources/Library.swift:seedPrompts`

### Context

Prompts must be readable and hand-editable in any editor and versioned in git, without a YAML dependency. The workflow is shared, while each person's prompts are their own.

### Decision

A prompt is a `.md` file in the prompts folder: `prompts_folder` from Workflow Configuration (`~` expands, a relative path starts in the home folder), or `<Workflow Data>/prompts` when it's empty (`promptsFolder`). A folder that doesn't exist yet is created with copies of `samples/*.md` (`seedPrompts`). Usage stays per machine ([0005](0005-alfred-helper-conventions.md#derive-paths-from-the-helper-binary-and-keep-user-state-per-machine)). `{name}` is a variable; `{{name}}` writes a literal `{name}`, for prompts that quote templates or code. Variables without a value stay as `{name}` in the result, so a missing one is visible. The frontmatter is a YAML subset: `key: value` scalars, `[a, b]` lists and a `variables:` list of maps; other keys are ignored. Only variables with settings (`Variable.hasSettings`: non-text type, label, default or options) are written, and only for variables the body still uses. `scalar` quotes a value whenever plain YAML could read it differently (numbers, booleans, `: `, a leading `-`). In the Variables sheet, options are comma-separated and quoted when needed, so `parseOptions` keeps commas inside an option.

### Consequences

- Hand-written YAML beyond this subset (multi-line strings, anchors) isn't understood.
- Changing the setting doesn't move existing prompts; the launch stamp includes the folder's path, so the first screen re-bakes from the new folder.
- Deleting every prompt keeps the folder, so the samples don't come back; deleting the folder brings them back.
- Removing a variable from the body discards its settings on the next save.

## Name prompt files after their titles and keep edits safe

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Library.swift:isValidPromptId`, `workflows/teleprompter/Sources/Library.swift:trashPrompt`, `workflows/teleprompter/Sources/Prompt.swift:slug`, `workflows/teleprompter/Sources/Prompt.swift:fileId`, `workflows/teleprompter/Sources/main.swift:dispatch`

### Context

Prompt ids arrive as command arguments and become file names; an id with a path separator or a leading dot would reach files outside `prompts/`. APFS is case-insensitive, so "Notes" and "notes" are the same file.

### Decision

`isValidPromptId` rejects empty ids, a leading dot and `/`. File names are slugs of the title ("Review PR (strict)" → `review-pr-strict`), compared case-insensitively against existing names. A save (`editor-save`) keeps the existing file while the title is unchanged or differs only in case; otherwise it writes a new file and removes the old one. If the removal fails, the editor still closes and a notice reports the leftover file instead of letting it show up as an unexplained duplicate. After a save, the search is cleared so the saved prompt is visible; if the save introduced new variables, the Variables sheet opens right away, since new variables are plain text fields until set up. Deleting (`delete-confirm`) moves the file to the Trash (recoverable from there or git) and selects the next prompt, or the previous one at the end, so the keyboard position holds.

### Consequences

- Any new command that takes a prompt id must go through `loadPrompt`/`requirePrompt` to get the id check.

## Fill prompt variables through name/value pairs

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Sheets.swift:fillValues`, `workflows/teleprompter/Sources/Sheets.swift:fillSheet`, `workflows/teleprompter/Sources/Sheets.swift:fillResult`, `workflows/teleprompter/Sources/Library.swift:isClipboardVariableEnabled`

### Context

The prompt file can change while the fill-in form is open. Alfred saves the Workflow Configuration values a user changes to `prefs.plist` in the workflow folder; the shipped defaults are declared in `info.plist` under `userconfigurationconfig`. Alfred also passes the settings to scripts as environment variables, but whether Toolkit UI scripts receive them is unverified.

### Decision

The form sends name/value pairs, not positional values, so a prompt edited meanwhile can't shift values onto other variables; names the prompt no longer asks for are dropped. Values are trimmed at both ends (inner line breaks of a multiline value stay). With the Workflow Configuration checkbox `clipboard_variable` on, `{clipboard}` fills itself and isn't asked. `isClipboardVariableEnabled` reads the setting with `userConfigurationFlag` ([0005](0005-alfred-helper-conventions.md#read-workflow-configuration-from-prefsplist-then-infoplist)), which ignores the environment, so the result doesn't depend on how Alfred starts the helper.

### Consequences

- The pair order in `fillSheet` and `fillValues` must stay in sync.
- The helper depends on Alfred's on-disk format for Workflow Configuration. If Alfred moves the saved values or the declarations, the checkbox reads as off.
- The tests read the shipped `info.plist` next to `tests/` and fail when it no longer declares `clipboard_variable`, so renaming the setting needs both files changed together.

## Render prompt previews as Markdown with variables as inline code

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Markdown.swift:highlightVariables`, `workflows/teleprompter/Sources/Markdown.swift:highlightLine`, `workflows/teleprompter/Sources/Markdown.swift:previewMarkdown`

### Context

The Toolkit can't color single words and its Markdown has no color syntax; inline code is the one inline style it draws differently. Prompts are plain text whose line breaks matter, while Markdown joins consecutive lines into one paragraph.

### Decision

Variables become inline code, but only in the text segments of a line (backtick-separated segments alternate between text and code). Every line outside a fenced code block ends with a hard break (`"  "`).

### Consequences

- The preview isn't a faithful Markdown rendering of the prompt; it shows the prompt as pasted.

## Color prompts by their first tag with a stable hash

- Status: accepted
- Date: 2026-12-01
- Code: `workflows/teleprompter/Sources/Palette.swift:shades`

### Context

Swift's `hashValue` changes per process, so it can't give a tag a stable color.

### Decision

The palette index (`shades(forName:)`) is the sum of the lowercased name's Unicode scalars modulo the palette size, so a name keeps its color across runs. A prompt's first tag picks its color (`shades(for:)`), so prompts of one kind look alike; untagged prompts use slate.

### Consequences

- Adding or reordering palette entries recolors existing tags.
