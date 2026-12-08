# 0002: Processes workflow

Scope: `workflows/processes/`. Code paths below are relative to that folder.

## Bake the list without a selection or preview

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/main.swift:refresh`, `Sources/main.swift:bakedComponents`, `Sources/System.swift:Session.open`, `Sources/System.swift:Session.typed`, `Sources/System.swift:Session.closed`, `processes.alfredui/ui.json` (`quit` event)

### Context

The window should show a recent list immediately on open ([0005](0005-alfred-helper-conventions.md#bake-the-first-screen)). Processes data is live, so a baked selection could be acted on before `open` replaces it, and command lines can hold tokens. The cache sits in the synced package folder. The pulse ticks every few seconds while the window is open. `open` runs async, so letters typed into the opening window can reach the helper before `open` does.

### Decision

Processes bakes without a stamp; its `launch.json` is `{}`. `refresh(bakes:)` bakes on `refresh`, `warm` and the first `tick` after `open`; the pulse's later ticks don't bake, so files in the workflow folder aren't rewritten every few seconds. The baked screen has no selection and an empty preview, and `render` sends the header icon's absolute path on every render. `open` renders the cached list at once with `updating` set; the first tick replaces it. The search field is only written when the keyword brought a query. To keep letters typed while the window opens, the session tracks the window: the Toolkit's `quit` event runs `closed`, which marks it closed; `typed` notes any text typed while it's closed (that is, into a window whose `open` hasn't run yet), even text equal to the last search; and `open` keeps the query only if such text was noted, otherwise it starts empty, then marks the window open. `open` runs asynchronously, so a window closed right away can run `closed` before its own `open`: `closed` then remembers that (`closedBeforeOpen`), and that `open` leaves the window marked closed.

### Consequences

- The baked screen is never more recent than the last open's first tick.
- Don't put selections or preview details into the bake.
- This relies on `quit` firing on every close. Checked on 2026-12-01 for ⎋, the hotkey pressed again, an action that closes the window (⌘C) and a click into another app. If Alfred quits without it (a crash), the next window treats early typing as normal typing and starts empty once; it never shows the old search.
- Known limit: a search event from the closing window that reaches the session after `closed` (typing and closing within a split second) counts as typed before the next open, so the next window opens filtered by it once. Whether Alfred delivers such late events at all is unverified. A fix needs a per-window token that the window sends back with every search event (a Toolkit variable set by `open`).
- A session saved before this change has no window state and counts as closed, so the first open after an update keeps early typing.

## Hold the session lock only to render

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/main.swift:run`, `Sources/System.swift:Snapshot.capture`

### Context

Every event waits on the session lock ([0005](0005-alfred-helper-conventions.md#serialize-ui-events-with-a-session-lock)). Holding it while `ps` and `lsof` run would block every other event (selection, typing) for the duration of the read.

### Decision

The live refresh (`tick`) captures the snapshot before taking the lock, so it holds the lock only to render, and a selection made meanwhile is already in the session it renders. Unlike the other helpers, Processes' `warm` takes the lock; `finish` and `restart-wait` don't.

### Consequences

- Keep `Snapshot.capture` ahead of `lockSession` in `run`.

## Read the process table from ps

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Processes.swift:ProcessRecord`, `Sources/Processes.swift:parseProcessTable`, `Sources/System.swift:Snapshot`, `Sources/System.swift:Snapshot.capture`, `Sources/System.swift:processStartTime`, `Sources/Render.swift:categoryRows`, `Sources/main.swift:dispatch`

### Context

- `ps -axww -o pid=,ppid=,pgid=,uid=,pcpu=,rss=,etime=,comm=` gives the table; `ps -axww -o pid=,args=` the command lines. Executables and arguments contain spaces.
- `%CPU` is a decaying average, so short spikes show and fade. `etime` is `[[dd-]hh:]mm:ss` since start.
- PIDs are reused; a PID alone doesn't identify a process.
- Login shells are named `-zsh`.
- An empty list caused by a failed or hung read would look like nothing runs.
- Selecting a row shouldn't rerun `ps` and `lsof`.

### Decision

Each line is split into a fixed number of fields, and the executable or arguments is the rest of the line. Each record gets its start time from `sysctl(KERN_PROC_PID)` in microseconds since 1970; PID plus start time identify a process. Sorting by name ignores leading dashes. `Snapshot` holds everything one render needs (processes, listeners, working folders, git info, regular apps) and is cached in `snapshot.json`. `capture` throws on a failed or empty read; `tick` then keeps the last list and reports the error in the footer.

### Consequences

- Changing the `ps` columns requires changing the field count in `parseProcessTable`.
- Anything that signals processes must compare start times, not just PIDs.

## Read port listeners and working folders from lsof

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Ports.swift:parseListeners`, `Sources/Ports.swift:parseWorkingFolders`, `Sources/Ports.swift:gitInfo`, `Sources/System.swift:read`, `tests/main.swift:projectLabel`

### Context

- `lsof -nP -iTCP -sTCP:LISTEN -F pn` prints `p<pid>` to start a process and `n<address>:<port>` per socket; IPv4 and IPv6 sockets of one port appear separately.
- `lsof -a -d cwd -p <pids> -F pn` gives each process's working folder.
- `lsof` exits with 1 and prints nothing when nothing matches.
- Spawning `git` per folder would be slow. A worktree's `.git` is a file pointing at its own git dir, which holds that worktree's HEAD.
- `lsof` reports folders with `/private` (e.g. `/private/var/…`), while `URL.standardized` strips it.

### Decision

IPv4 and IPv6 sockets of one PID and port become one `Listener`. `read` accepts exit status 1 with empty output from `lsof`. `gitInfo` walks up from the folder and reads `.git` and `HEAD` directly (no `git` process), following a worktree's pointer file; it doesn't standardize paths, so the `/private` prefix stays consistent with `lsof`. A test in `tests/main.swift` covers `projectLabel` under `/private`.

### Consequences

- Path comparisons between `lsof` output and Foundation paths must keep `/private`.
- Branch detection handles `ref: refs/heads/…` and a detached HEAD (short hash) only.

## Detect dev servers and label projects

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Ports.swift:isDevServer`, `Sources/Ports.swift:projectLabel`, `Sources/Processes.swift:agentNames`, `Sources/Render.swift:portRows`

### Context

The Ports view should put dev servers first. Dev servers are started from a project folder; macOS and app listeners run from `/` or the home folder. Coding agents (`claude`, `codex`, `cursor-agent`, `gemini`) run long sessions with internal ports that aren't dev servers. Worktrees are named after their folder, so the repository name alone doesn't tell them apart.

### Decision

A listener is a dev server when its working folder is under the home folder (not the home folder itself), `/Volumes/` or a tmp folder, its executable isn't inside an app bundle, and it isn't an agent. Dev servers are listed first, separated from the rest by a divider row only when both groups are non-empty. The label is the repository folder plus the path inside it (`opengeno/apps/frontend`); outside a repository, the last two folders. A dev server whose parent is launchd (PPID 1) is marked "orphaned": its runner exited and launchd adopted it, usually a leftover worker nobody stopped.

### Consequences

- A new coding agent must be added to `agentNames`, which also protects it in Free Port.

## Group apps and categorize processes

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Processes.swift:appBundle`, `Sources/Processes.swift:groupProcesses`, `Sources/Processes.swift:isSystemPath`, `Sources/Processes.swift:processCategory`, `Sources/Processes.swift:hasOwnIcon`, `Sources/System.swift:Snapshot.regularApps`

### Context

Apps run many helpers inside their bundle (Frameworks, XPC services). Other users' processes can't be stopped without admin rights. An app's main process isn't always the lowest PID or the parentless one: login items and XPC services also have parents outside the app (launchd, a browser) and often lower PIDs. `/usr/local` belongs to Homebrew and other installers, not macOS. "Apps" should be what a user would quit from the Dock or menu bar: Finder counts, Dock and Control Center don't. Some bundles (WindowManager) declare no icon, and macOS draws a generic wireframe app for them.

### Decision

Only the current user's processes are listed. A process belongs to the outermost `.app` in its executable path; one row per bundle sums CPU and memory. The main process is the executable in `Contents/MacOS`, else the first member whose parent is outside the group. System paths are `/System/`, `/usr/`, `/bin/`, `/sbin/`, `/Library/Apple/`, minus `/usr/local/`. A bundle is an app when it's outside system paths or has a regular activation policy (Dock icon, from `NSWorkspace`); otherwise the executable path decides system vs. other. Bundles without `CFBundleIconFile`, `CFBundleIconName` or `CFBundleIcons` get a symbol tile (`apple.logo` for `/System/`, else `app.dashed`).

### Consequences

- The category depends on a live `NSWorkspace` read, so the snapshot stores `regularApps`.

## Signal only verified processes

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Processes.swift:SignalTarget`, `Sources/Processes.swift:verifiedPids`, `Sources/Processes.swift:killRoot`, `Sources/Processes.swift:portKillTargets`, `Sources/Processes.swift:isProtected`, `Sources/Processes.swift:needsQuitConfirmation`, `Sources/System.swift:protectedPids`, `Sources/System.swift:send`, `Sources/System.swift:quitApp`, `Sources/Sheets.swift:confirmSheet`, `Sources/main.swift:targets`, `Sources/main.swift:liveTargets`

### Context

Stopping the wrong process is irreversible. The cached list can be older than the process now holding a PID. Freeing a port must stop whatever would restart the server (pnpm, nodemon), but never a shell, an app, a coding agent, launchd, or a parent with other children. Job-control shells put each job in its own process group. Ending loginwindow logs the user out; ending Alfred or this helper ends the window. A path check alone could be spoofed by a lookalike Alfred path. macOS components restart or misbehave when quit by accident. `errno` is overwritten by the next `kill`. SIGTERM skips an app's save prompt.

### Decision

- Every stop is pinned to PID plus start time and re-verified right before signaling; exited or replaced PIDs are skipped. Restart is pinned the same way.
- Free Port, Force Quit and Force Free, and quitting a process under `/System/`, first show a confirm sheet that names what will stop (↩ runs the first action). A plain Quit, which lets an app save, doesn't ask.
- `killRoot` climbs from the listener while the parent is the only child's parent, has the same UID, isn't PID 1, a shell (by name), an agent or an app, and is in the same process group. `portKillTargets` is that root and all its descendants, minus protected processes.
- Protected: PID ≤ 1, this helper, the helper's parent (Alfred's UI process), Alfred by its running-app bundle id, and loginwindow.
- `send` reads `errno` immediately after each failed `kill` and ignores `ESRCH`.
- `quitApp` asks an app to quit like ⌘Q (`NSRunningApplication.terminate`); plain processes get SIGTERM. An app that refuses isn't sent SIGTERM instead.

### Consequences

- New stop paths must go through `SignalTarget` and `liveTargets`.
- Loosening `killRoot` risks killing a user's shell or agent session.

## Hide stopped processes optimistically

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Processes.swift:stopGrace`, `Sources/Processes.swift:stopState`, `Sources/Processes.swift:prunePending`, `Sources/Processes.swift:pendingExpiry`, `Sources/Processes.swift:addingStops`, `Sources/main.swift:stopOptimistically`

### Context

Quit and Force Quit should feel immediate, but an app may ask to save and a server may ignore SIGTERM.

### Decision

A stopped process's row disappears at once (`PendingStop`, keyed by PID and start time). If it outlives `stopGrace`, the row returns marked "still running". Stops whose process is gone (exited or PID reused) are pruned; after `pendingExpiry` (e.g. a canceled save dialog) the row shows plainly again. A new stop of the same process replaces the old one, so Force Quit after Quit hides the row again. Nothing is selected afterwards, so a second ↩ can't stop a process the user didn't pick.

### Consequences

- Both durations are user-visible timing; change them together with the tests in `tests/main.swift`.

## Restart apps outside the window's lock

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:restartApp`, `Sources/System.swift:waitAndReopen`, `Sources/System.swift:waitUntilGone`, `Sources/main.swift:restartExitTimeout`, `Sources/main.swift:dispatch`

### Context

An app may take a while to save and quit. The window's events wait on the session lock, so waiting inside the `restart` command would freeze the window.

### Decision

`restart` asks the app to quit, spawns a separate `restart-wait` process, waits with `waitUntilGone` until the app's PID no longer carries its start time (at most `restartExitTimeout`) and refreshes the list. If the app is still running then, `restart` adds a `PendingStop` for it, so the row hides like after Quit and returns marked "still running" if the app outlives `stopGrace`. `restart-wait` waits the same way for up to `restartTimeout`, then reopens the bundle with `open -a`. If the app never quits, it gives up and records why in the trace.

### Consequences

- `restart-wait` doesn't take the session lock and can't show a notice; failures only appear in `finish.last`.
- `restart` holds the session lock while it waits, so `restartExitTimeout` bounds how long the window can stall; keep it short.

## Time out external commands and drain their pipes

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:runCommand`, `Sources/System.swift:run`, `Sources/System.swift:read`

### Context

`ps` and `lsof` can block on an unresponsive network volume. A hung command would freeze the window, since every event waits on the session lock. A child writing more than the pipe buffer blocks until someone reads, so waiting before reading deadlocks.

### Decision

`runCommand` reads the pipe on another thread, polls until a timeout (`commandTimeout` for `ps`/`lsof` via `read`), then SIGKILLs the child and reports `timedOut`. `run` (used for Rex) reads to EOF before waiting.

### Consequences

- `run` has no timeout; only use it for commands that can't hang.
- A timeout surfaces as a footer error, not an empty list.

## Read files under other processes' folders defensively

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:readSmallFile`, `Sources/System.swift:readSmallData`, `Sources/System.swift:bundleInfo`

### Context

Working folders and bundle paths come from other processes and are untrusted: a FIFO would block forever, a symlink to `/dev/zero` would never end.

### Decision

`readSmallData` opens with `O_NONBLOCK | O_NOFOLLOW`, requires a regular file via `fstat`, and enforces a size limit (`largestSmallFile` for `.git` files, `largestInfoPlist` for `Info.plist`). `bundleInfo` reads `Info.plist` through the same guard.

### Consequences

- Any new read of a path derived from another process must use `readSmallData`.

## Treat command lines as secrets

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:Snapshot.save`, `Sources/System.swift:writeTextToPasteboard`, `Sources/main.swift:refresh`, `Sources/main.swift:appendTrace`

### Context

Command lines can hold tokens.

### Decision

`snapshot.json` is written with mode 0600. Copied command lines (`copy-command`) are marked with `org.nspasteboard.ConcealedType`, so clipboard managers skip them. The baked screen, which lives in the synced package folder, has no preview and therefore no command lines. The `finish` trace records only the action and the text length.

### Consequences

- New output that includes arguments must not land in the package folder, logs or unconcealed pasteboard writes.

## Move the selection only when the user moves it

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/Render.swift:render`, `Sources/Render.swift:processRows`, `Sources/Render.swift:pagesAfterMove`, `Sources/Render.swift:soleSearchRow`, `Sources/System.swift:movedIndex`, `Sources/System.swift:Session.pages`, `Sources/main.swift:dispatch`, `processes.alfredui/components/process_list.json:allowempty`

### Context

↩ stops processes, so it must never act on a row the user didn't choose. A Toolkit dataview selects its first row by itself whenever its data is replaced, and those automatic selections arrive like a user's.

### Decision

Opening, refreshing, sorting and stopping never select a row. With `behaviour.selection.allowempty`, an empty `select` means no selection, and `render` sends `selectnone` to clear the list's own selection. ↑ and ↓ go through the helper (`move`), so only the helper decides the selection; the divider and Show More rows are stepped over and the ends don't wrap. Typing clears the selection; the search field's `typingstopped` (`settle`) selects the sole remaining result, and ↩ with nothing selected acts on that sole result. Without a search, the Processes view shows `Processes Shown` rows per loaded page plus a Show More row; ↓ within three rows of the end loads another page, and the selected process stays listed even if it slips out of the loaded pages. Ports are always sorted by port, so the sort picker is hidden there.

### Consequences

- Don't use the dataview's own `selectnext`/`changed` for the main list; route through the helper.

## Ignore picker echoes after a shortcut

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:pickedAfter`, `Sources/System.swift:Picked`, `Sources/System.swift:Session.pick`, `Sources/System.swift:Session.open`, `Sources/System.swift:Session.sortEchoes`, `Sources/System.swift:Session.categoryEchoes`, `Sources/main.swift:dispatch`

### Context

After ⌘S or ⌘E cycles the sort or category picker, the Toolkit fires the picker's change event with the new value. Two quick presses would otherwise undo each other. The Ports view hides both pickers, and whether the Toolkit fires a change event for a hidden picker is unverified.

### Decision

`Session.pick` runs `pickedAfter`, which cycles on `next` (the shortcut). Only while the pickers are visible (the Processes view) does it record the new value as an expected echo (`sortEchoes`, `categoryEchoes` in the session); in Ports a shortcut cycles without recording one. That is safe either way: an echo of the current value changes nothing even when it wasn't expected. A picker event whose value is an expected echo consumes that one echo and changes nothing; any other value applies when it differs from the current one. `Session.open` clears both lists on every `open`, so an echo lost with a closed window can't swallow a pick in the next one.

### Consequences

- Echo detection doesn't depend on timing: a slow echo is still ignored, and a click made before the echo arrives applies.
- It relies on the Toolkit firing exactly one picker event per value the shortcut sets while the picker is visible. If an echo never arrives, the next pick of that same value in the same window is ignored once; this is the accepted cost of not depending on timing, and the tests pin it.
- If a hidden picker does echo in Ports, the echo carries the current value and is ignored as a no-op, so not recording it loses nothing.

## Open project folders in Finder and Rex

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:revealInFinder`, `Sources/System.swift:openInRex`, `Sources/System.swift:rexSessionId`, `Sources/System.swift:rexLabel`

### Context

A working folder named like a bundle (`Foo.app`) would launch if opened. ⌘↩ in the Projects workflow already defines how a folder opens in Rex. Rex reads a leading `-` as an option, so a folder named `--server=…` could inject one.

### Decision

Folders are revealed (`activateFileViewerSelecting`), never opened. Open in Rex matches Projects: a new Rex session in the folder, named after it, then Rex in front. `rexSessionId` decodes the top-level `session_id` of `rex new --json` (`{"session_id": "session:…", "initial_windows": […]}`); a nested `session_id` or output that isn't JSON yields no session. `rexLabel` strips leading dashes and falls back to `project`.

### Consequences

- Changes to the Projects workflow's Rex behavior should be mirrored here.
- Projects reads `session_id` with `sed` and doesn't share `rexSessionId`.

## Read Processes Shown from prefs.plist, then info.plist

- Status: accepted
- Date: 2026-12-01
- Code: `Sources/System.swift:processLimit`, `Sources/System.swift:parseLimit`

### Context

Workflow Configuration's "Processes Shown" is saved by Alfred to `prefs.plist` in the workflow folder once it's changed; until then, only `info.plist` declares its default. Whether Alfred also passes it to UI scripts as an environment variable isn't documented.

### Decision

`processLimit` reads the setting with `userConfigurationValue` ([0005](0005-alfred-helper-conventions.md#read-workflow-configuration-from-prefsplist-then-infoplist)): the value saved in `prefs.plist`, else the default `info.plist` declares. The value may be text or an `NSNumber`; 0 or less shows all; anything unparsable uses `defaultProcessLimit`.

### Consequences

- Renaming the setting requires changing `processLimit` and the `info.plist` field together.
- The lookup depends on Alfred's on-disk format for Workflow Configuration (`prefs.plist`, `userconfigurationconfig`); if Alfred changes it, the setting falls back to `defaultProcessLimit`.
