# 0007: Espresso workflow

Scope: `workflows/espresso/`. Code paths below are relative to it.

## Hold a display-sleep assertion in a LaunchAgent

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Power.swift:AwakeAssertion`, `Sources/Agent.swift:Agent`, `Sources/Agent.swift:stayResponsive`, `Sources/Store.swift:sendCommand`, `Sources/Store.swift:runningSnapshot`, `build.sh:install`

### Context

- An IOKit power assertion (`kIOPMAssertionTypePreventUserIdleDisplaySleep`) keeps the display and the machine awake without permissions or root, and macOS drops it when the holding process exits.
- The menu bar cup must show the state while Espresso is off too, so some process must run all the time.
- Alfred's scripts are short-lived and can't hold an assertion or a menu bar item.
- An accessory app's distributed notifications may be held back while it is inactive unless they are posted to be delivered immediately.
- App Nap throttles the timers of a background app with no visible windows, which can delay a timer's end well past its time.

### Decision

- `Espresso agent` runs from `~/Library/LaunchAgents/dev.mujdat.espresso.plist` (`RunAtLoad`, `KeepAlive`, Aqua sessions only), which `build.sh install` generates like Clipboard's ([0003](0003-clipboard.md#keep-the-baked-screen-fresh-with-a-launchagent)). `launchctl bootout` returns before launchd has unloaded a running agent, and a `bootstrap` right after it fails with an input/output error, so `install` waits until `launchctl print` no longer finds the agent. It owns the status item, the assertion and the timer, and it starts off.
- `Espresso send` posts the command as a distributed notification with `deliverImmediately`; the agent observes it with `.deliverImmediately`.
- After every change, the agent writes `state.json` with its state, lid support and PID. The Script Filter and `send` treat the agent as running only when that PID is alive.
- Commands travel as text (`awake 90 lid`, `off`, `lid on`) parsed by `Action`; `apply` maps a command and the current state to the next state and holds every rule about timers and lid mode.
- A tick (`tickInterval`) checks the timer and the battery and rereads the settings; a power-source notification checks the battery at once. While Espresso is on, the agent holds a `userInitiatedAllowingIdleSystemSleep` activity, which opts it out of App Nap without a second power assertion.

### Consequences

- `build.sh install` and `ensure` restart the agent, which turns Espresso off; a pull that changes Espresso's sources ends a running session at the next `ensure` or use.
- A timer can end up to one tick late.
- While Espresso is off, App Nap may delay the tick, so a settings change can take longer to show.
- Deleting the LaunchAgent's plist makes the next use of the keyword or hotkey install it again (`build.sh ready`); unloading it without deleting the plist leaves the keyword saying "Espresso isn't running".
- Any process of the same user can post the command notification, including `lid on`; the worst it can do is keep the machine awake, so commands aren't authenticated.
- A new command needs an `Action` case, its text form and a test of its round trip and of `apply`.

## Package the helper as Espresso.app

- Status: accepted
- Date: 2026-12-04
- Code: `build.sh`, `Sources/Info.plist`, `Sources/Agent.swift:notify`

### Context

`osascript`'s `display notification` posts as Script Editor, with Script Editor's icon, and stays silent when Script Editor's notifications are off. `UNUserNotificationCenter` needs a bundle identifier, which a bare executable lacks.

### Decision

`build.sh` packages `Espresso` as `bin/Espresso.app` (`LSUIElement`, bundle identifier `dev.mujdat.espresso`, an icon set built from `icon.png`, ad-hoc signed). The LaunchAgent and Alfred's scripts run `bin/Espresso.app/Contents/MacOS/Espresso`. The agent asks for notification permission at start and posts through `UNUserNotificationCenter`, showing banners even while it counts as the active app. `Paths.workflow` is two folders above the bundle. `ensure` also rebuilds when `icon.png` or `Sources/Info.plist` changes.

### Consequences

- Without notification permission, Espresso posts nothing; the README's troubleshooting covers it.
- Rebuilding re-signs the app ad hoc, which may make macOS ask for notification permission again.
- Messages printed by `Espresso send` still reach the user through Alfred's Post Notification, as Alfred.

## Keep the machine awake with the lid closed through pmset

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Power.swift:SleepSetting`, `Sources/Power.swift:currentLidSupport`, `Sources/Power.swift:SleepGuard`, `Sources/Agent.swift:commit`, `Sources/Agent.swift:cleanUpOnTerminate`, `build.sh:sudoers`

### Context

- Power assertions don't stop clamshell sleep unless an external display and power are connected; `pmset -a disablesleep 1` does, and it needs root.
- `disablesleep` is a system setting: it stays set after the process that set it exits, so a crashed helper would leave a machine that never sleeps.
- Builds run unattended (`ensure`, and `ready` on first use) and can't ask for a password.
- `IOPMrootDomain` has an `AppleClamshellState` property only on machines with a lid.

### Decision

- `build.sh sudoers`, run by hand once per machine, writes a rule that lets the current user run exactly `/usr/bin/pmset -a disablesleep 0` and `1` without a password, after `visudo -c` accepts it. The agent calls them through `sudo -n` and checks with `sudo -n -l` whether they are allowed.
- Lid mode is a remembered choice on top of the assertion (`EspressoState.lid`), set by the menu item and ⌘↩. `apply` keeps it when Espresso turns off, and the agent restores it from the last `state.json` at start, so the hotkey and restarts don't reset it. `disablesleep 1` applies only while Espresso is on and the choice is set; turning Espresso off or unchecking the choice sets `disablesleep 0`.
- `SleepGuard` tracks whether sleep may still be disabled, starting with yes when the rule exists. Whenever lid mode isn't wanted, every commit and tick retries `disablesleep 0` until it succeeds, and SIGTERM tries once more before exiting. Its rules are tested with a fake `pmset`. With `KeepAlive`, a crash or a SIGKILL ends in the safe state as soon as launchd restarts the agent.
- `build.sh sudoers` restarts the agent, which checks lid support at start, so ⌘↩ and the menu item work right after it. The agent also rechecks on every command and menu opening, but not on the tick, which would start `sudo` every few seconds. While lid mode is on, its menu item stays enabled even if the rule disappears, so it can always be turned off.
- Without the rule, the lid options are disabled and point to `build.sh sudoers`; without a lid, the menu item is hidden and ⌘↩ says the machine has no lid.

### Consequences

- Between a crash and the agent's restart, `disablesleep` can stay set for the length of launchd's restart throttle.
- If the LaunchAgent is removed while lid mode is on, nothing resets `disablesleep`; the README's troubleshooting covers the manual reset.
- The sudoers rule names the user, so it is per machine and per account and is never synced.

## Read times and settings in the helper

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Duration.swift:parseDuration`, `Sources/Filter.swift:filterItems`, `Sources/Store.swift:Settings`, `Sources/Power.swift:isBelowCutoff`

### Context

- The keyword's text is free input: a bare number, hours and minutes, typos, or numbers too large for minutes.
- Workflow Configuration values reach scripts as environment variables, but the agent runs from launchd, outside Alfred.

### Decision

- `parseDuration` accepts `45`, `45m`, `2h`, `1h30`, `1h30m` and spaced forms in any case; a bare number means minutes; zero, unknown units and overflowing values are invalid, and the Script Filter shows a non-actionable hint for them.
- Times become seconds in floating point, and `minutesLeft` clamps far-future times, so no input can overflow integer math.
- The agent reads `battery_cutoff` with `userConfigurationValue` and `show_icon` with `userConfigurationFlag` ([0005](0005-alfred-helper-conventions.md#read-workflow-configuration-from-prefsplist-then-infoplist)) on every command and tick; an unreadable cutoff falls back to the default declared in `info.plist`.
- The battery cutoff applies on battery power only; `0` disables it, and a reading without a percentage never cuts off.

### Consequences

- A setting changed in Workflow Configuration applies at the next tick or command, not instantly.
- Renaming a setting needs the `info.plist` field and `Settings.load` changed together.
