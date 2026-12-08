<img src="icon.png" width="72" alt="">

# Processes

Your processes and listening ports in one window: quit or force quit, free a dev server's port along with the runner that started it, and see which project folder and git branch each server runs from.

**Open:** keywords from Workflow Configuration → **Processes Keyword** (default `ps`) and **Ports Keyword** (default `port`; text after either filters, e.g. `port 3000`), or a hotkey you assign in Alfred Preferences → Workflows → Processes

## Using it

| Shortcut | Action |
|---|---|
| ↩ | Processes: quit (apps like ⌘Q, so they can save; others get SIGTERM). Ports: free the port, after a confirm sheet |
| ⌘↩ | Processes: force quit (SIGKILL), after a confirm sheet. Ports: force free (SIGKILL), after a confirm sheet |
| ⌘C | Processes: copy the PID. Ports: copy `http://localhost:<port>` |
| ⌘O | Ports: open `http://localhost:<port>` in the browser |
| ⇧⌘R | Processes: restart an app |
| ⌘K | All actions for the row; adds Copy Command for a process, and Copy PID, Reveal Folder in Finder and Open Folder in Rex for a port |
| ⌘E | Processes: cycle the category (All, Apps, System, Other), like the picker next to the pills |
| ⌘S | Processes: cycle the sort (CPU, memory, name), like the sort picker; ports are sorted by port |
| ⌘1 | Processes view, like its pill |
| ⌘2 | Ports view, like its pill |
| ⌘R | Refresh now |

The window refreshes on its own while it's open and shows the last list at once on opening, with "Updating…" in the footer. Nothing is selected until you pick a row with the arrow keys or a click; when a search leaves one row, that row is selected and ↩ acts on it. With nothing selected, the details pane says "Nothing selected".

**Processes Shown** in Workflow Configuration sets how many processes the list shows at first and how many more each page adds (default `15`, `0` for all).

### Processes view

Only your own processes (others need admin rights to stop), in one category at a time:

- **All.**
- **Apps:** the default. Every app outside `/System`, plus macOS apps with a Dock icon, like Finder or Mail.
- **System:** macOS itself: `/System` (including windowless components like the Dock or Control Center), `/usr` except `/usr/local`, `/bin`, `/sbin`, `/Library/Apple`.
- **Other:** everything else: dev tools, servers, Homebrew, third-party background helpers.

The category and the sort stay as you left them. Without a search, the list shows the top processes by the current sort and ends with **Show n more**; ↓ near the end loads the next page. Changing the sort or category clears the selection, scrolls to the top and goes back to the first page; a new search or reopening the window also goes back to the first page. A search shows every match in the category, and the footer says how many more match in the other categories.

An app's helper processes are folded into the app, with CPU and memory added up; Quit and Restart act on the app's own process. Rows show the app's icon (a symbol when the app has none), or a tile for servers (anything listening on a port), background processes and command-line processes.

### Ports view

Dev servers come first, labeled with the repo folder, the path inside it and the git branch, so worktrees are told apart (`shop-login/apps/frontend, feature/login`). A dev server is a non-app process whose working folder is below your home folder (or in `/Volumes`, `/tmp`); coding agents (claude, codex, …) don't count. **orphaned** marks a server whose runner exited, usually a leftover worker. macOS and app listeners follow below "Other listeners".

### Freeing a port

Freeing a port stops the runner that started the listener and everything below it, so nothing respawns it. It climbs from the listener through parents like pnpm or nodemon, but never into a shell, an app (Terminal, an editor), a coding agent, launchd, or a parent that runs other processes too. The confirm sheet names what it will stop.

### Safety

- Alfred, this window's helper, launchd and loginwindow (whose end logs you out) can't be stopped from here.
- Quitting a macOS component (anything in `/System`) asks first.
- A confirm step signals exactly the processes its sheet listed; one that exited or whose PID now belongs to another process is skipped.
- Quit, Force Quit and freeing a port remove the rows at once. A process that survives (an app asking to save changes, a server ignoring SIGTERM) comes back marked **still running**.

## Requirements

- Alfred 6 with Powerpack.
- Xcode Command Line Tools, for `swiftc`.
- Rex in `/Applications`: without it Open Folder in Rex does nothing.

## Install and update

The first use builds the helper: a notification says so, and the window opens after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh          # compile processes and bake the first screen
./build.sh ensure   # rebuild only when a source is newer than the helper
./build.sh test     # run the tests
```

## How it works

A Toolkit window with a Swift helper, built like the others ([AGENTS.md](../../AGENTS.md#swift-helper-pattern)); this one differs in refreshing live: the Toolkit's `pulse` in `ui.json` runs `processes tick` while the window is open. Each refresh reads `ps` and `lsof`, and finds each server folder's git branch from its `.git`.

- `Sources/Processes.swift`: parses `ps`, groups apps, builds the process tree, and decides what Free Port and Force Quit stop and what's protected.
- `Sources/Ports.swift`: parses `lsof`, finds git branches and dev servers.
- `Sources/System.swift`: runs the commands, sends signals and keeps the snapshot.
- `Sources/Render.swift`, `Sources/Sheets.swift`: build the window and its sheets.

Why it works this way: [ADR 0002](../../docs/adr/0002-processes-and-alfredkit.md), [ADR 0005](../../docs/adr/0005-alfred-helper-conventions.md).

## Data

`<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.processes`.

| What | Where |
|---|---|
| Last snapshot (processes with command lines, ports, folders, branches; owner-only) | `<cache>/snapshot.json` |
| View, search, sort and selection | `<cache>/session.json` |
| Copy and open actions and errors after the window closed (action and length, never the copied text) | `<cache>/finish.last` |
| Baked first screen (the list only, no selection or command lines) | `processes.alfredui/cache/` (gitignored) |

## Troubleshooting

The UI log is `~/Library/Application Support/Alfred/AlfredUI/Logs/processes.log`; set `log.level` in `ui.json` to `info` to log every event.

- **"macOS refused to signal …":** the process belongs to another user or macOS protects it. Stop it from Activity Monitor or a terminal with `sudo`.
- **A port is missing:** only listening TCP ports of your own processes are shown.
- **The list stays on "Updating…" or the footer says "Couldn't update: …":** `ps` or `lsof` didn't answer, so the last list stays. Set `log.level` to `info` and check the UI log for each pulse.
- **Restart didn't reopen the app:** the app didn't quit in time, or `open` failed. `<cache>/finish.last` says which.
