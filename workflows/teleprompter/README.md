<img src="icon.png" width="72" alt="">

# Teleprompter

A prompt library whose prompts are Markdown files with fill-in variables: pick one, fill in the blanks, and it's copied or pasted into the frontmost app.

**Open:** keyword from Workflow Configuration → **Keyword** (default `tp`), or a hotkey you assign in Alfred Preferences → Workflows → Teleprompter

## Using it

| Shortcut | Action |
|---|---|
| ↩ | Use the prompt: paste it, or for one with variables, open the fill-in form (with no prompts yet: write the first one) |
| ⌘C | Use the prompt, but copy instead of paste |
| ⌘N | New prompt |
| ⌘E | Edit title, tags and text |
| ⇧⌘E | Edit variables: type, label, default, options |
| ⌘D | Duplicate |
| ⌘O | Open the Markdown file in its default editor |
| ⌥⌘⌫ | Delete (asks first; the file goes to the Trash) |
| ⌘K | All actions for the prompt (Edit Variables only for prompts that have variables) |
| ↑ | Move the selection up |
| ↓ | Move the selection down |

In the fill-in form, ↩ in a text field or ⌘↩ copies the result and closes Teleprompter; ⌥⌘↩ pastes instead. ⇥ moves between fields, ⎋ cancels.

Search matches every word, in any order, ignoring case and diacritics, against title, tags and text. Recently used prompts come first, the rest alphabetically.

### Variables

Write `{name}` wherever a value goes in. Names are letters, digits and `_`, starting with a letter or `_`. `{{name}}` stays a literal `{name}` in the result, for prompts that quote templates or code.

```text
Review PR {pr_id} according to my review and testing standards.
```

The preview renders the prompt as Markdown with every line break kept and shows variables as inline code. The editor lists the variables the text uses as chips below it, updated as you type.

Saving a prompt with a new variable opens the Variables sheet. Each variable has:

| Setting | Effect |
|---|---|
| Type | **Text** (one line), **Multiline** (a text area) or **Choice** (a dropdown of the options) |
| Label | Shown next to the field; default: the name, humanized (`pr_id` → "Pr id") |
| Default | Prefilled value; for Choice, the preselected option (the first one if it isn't listed) |
| Options | Comma-separated, for Choice. A Choice without options is a text field |

A variable left without a value stays as `{name}` in the result, so the gap is visible. Values are trimmed; line breaks inside a Multiline value stay.

### Built-in variables

Workflow Configuration → **Built-in variables**, off by default. When on, `{clipboard}` fills itself with the current clipboard text and isn't asked for. When off, `{clipboard}` is an ordinary variable.

### Prompt files

One file per prompt in the prompts folder, set in Workflow Configuration → **Prompts folder**; empty keeps them in `<data>/prompts` (see Data). A folder that doesn't exist yet starts with copies of the sample prompts in `samples/`. To share prompts between machines, point the setting at a folder in a synced location, such as a repo or a cloud drive. The file name comes from the title (`Review PR` → `review-pr.md`) and follows it on rename.

```markdown
---
title: Review PR
tags: [review, github]
variables:
  - name: pr_id
    label: PR number
  - name: depth
    type: choice
    options: [quick, thorough]
    default: quick
---

Review PR {pr_id} with a {depth} pass according to my review and testing standards.
```

Files can be written or edited by hand. The frontmatter is a YAML subset: `key: value` scalars (plain, `"double"` or `'single'` quoted), `[a, b]` lists and the `variables:` list shown above. Other keys are ignored and dropped when the prompt is saved from the UI. A file without frontmatter works too: the whole file is the text, and the title comes from the file name. Variable settings are written only for variables that have any, and dropped once the text no longer uses the variable.

## Requirements

- Alfred 6 with Powerpack.
- Accessibility permission for Alfred (System Settings → Privacy & Security → **Accessibility**): without it ↩ copies but doesn't paste.
- Xcode Command Line Tools, for `swiftc`.

## Install and update

The first use builds the helper: a notification says so, and the window opens after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh          # compile teleprompter and bake the first screen
./build.sh ensure   # rebuild only when a source is newer than the helper
./build.sh test     # run the tests
```

## How it works

A Toolkit window with a Swift helper, built like the others ([AGENTS.md](../../AGENTS.md#swift-helper-pattern)); this one differs in reading its data from Markdown files in the prompts folder and re-baking the first screen when they change, such as after a `git pull` or a hand edit. Paste and Copy run after the window closes: `finish` hands over to a Run Script (`teleprompter finish`) that fills the pasteboard, and a Conditional passes paste on to a Dispatch Key Combo ⌘V.

- `Sources/Prompt.swift`: parses and writes prompt files and fills variables.
- `Sources/Library.swift`: files, usage, settings and session.
- `Sources/Render.swift`, `Sources/Markdown.swift`: the list and the preview's Markdown.
- `Sources/Sheets.swift`: the fill-in form, editor, variables, delete and notice sheets.
- `Sources/Menu.swift`: the action panel.

Why it works this way: [ADR 0004](../../docs/adr/0004-teleprompter-and-emoji.md), [ADR 0005](../../docs/adr/0005-alfred-helper-conventions.md).

## Data

`<data>` is `~/Library/Application Support/Alfred/Workflow Data/dev.mujdat.teleprompter`; `<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.teleprompter`.

| What | Where |
|---|---|
| Prompts | `*.md` in the prompts folder (default `<data>/prompts`) |
| Sample prompts, copied into a new prompts folder | `samples/*.md` in this workflow folder |
| Usage (last used, count) | `<data>/usage.json` |
| Search and selection state | `<cache>/session.json` |
| Last copy or paste after the window closed | `<cache>/finish.last` |
| Baked first screen | `teleprompter.alfredui/cache/` (gitignored) |

## Troubleshooting

The UI log is `~/Library/Application Support/Alfred/AlfredUI/Logs/teleprompter.log`; set `log.level` in `ui.json` to `info` to log every event.

- **An action shows an error sheet:** the helper failed; the error also goes to stderr. Run `teleprompter.alfredui/bin/teleprompter use review-pr paste` in this folder to reproduce a run.
- **↩ doesn't paste:** the Run Script failed, or ⌘V didn't reach the app. `<cache>/finish.last` holds the last run; if it is current, check the Conditional → Dispatch Key Combo wiring and Alfred's Accessibility permission.
- **`{clipboard}` is still asked for:** the setting is off. Turn on Workflow Configuration → **Built-in variables**; `teleprompter` reads it from `prefs.plist` in this folder, where Alfred saves the setting, and uses the default from `info.plist` while nothing is saved there.
