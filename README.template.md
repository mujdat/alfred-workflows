<img src="icon.png" width="72" alt="">

# <Name>

<One sentence: what it does for the user, in their terms. A second sentence only for a constraint that decides whether to use it, e.g. "Needs Alfred's Clipboard History.">

**Open:** keyword from Workflow Configuration → **Keyword** (default `x`; text after it filters), or a hotkey you assign in Alfred Preferences → Workflows → <Name>

## Using it

| Shortcut | Action |
|---|---|
| ↩ | … |
| ⌘K | All actions for the selection |

<Behavior the window doesn't make obvious, as short paragraphs or ### subsections (Search, Variables, Safety). Name each setting and where it is set; no counts, durations or thresholds.>

## Requirements

- Alfred 6 with Powerpack.
- <Permission> for Alfred (System Settings → Privacy & Security → **<Pane>**): <what fails without it>.
- <Only for workflows with a build.sh.> Xcode Command Line Tools, for `swiftc`.

## Install and update

<Only for workflows with a build.sh.> The first use builds the helper: a notification says so, and <what happens> after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh          # <what it does>
./build.sh ensure   # rebuild only when a source is newer than the helper
./build.sh test     # run the tests
```


## How it works

<Two to four sentences: trigger → Alfred objects → helper → output. For Toolkit workflows: "A Toolkit window with a Swift helper, built like the others ([AGENTS.md](<rel>/AGENTS.md#swift-helper-pattern)); this one differs in …">

- `<file>`: <responsibility>.

Why it works this way: [ADR 000N](<rel>/docs/adr/000N-<slug>.md).

## Data

`<data>` is `~/Library/Application Support/Alfred/Workflow Data/<bundleid>`; `<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/<bundleid>`.

| What | Where |
|---|---|
| … | `<data>/…` |

## Troubleshooting

<Only for Toolkit workflows.> The UI log is `~/Library/Application Support/Alfred/AlfredUI/Logs/<name>.log`; set `log.level` in `ui.json` to `info` to log every event.

- **<Symptom as the user sees it>:** <cause>. <Fix>.

## Maintenance

<Optional: refreshing bundled data, uninstalling, adding entries.>
