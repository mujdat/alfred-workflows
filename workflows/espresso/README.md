<img src="icon.png" width="72" alt="">

# Espresso

Keeps the machine awake until you turn it off or for a time you type, with a cup in the menu bar.

**Open:** keyword from Workflow Configuration → **Keyword** (default `esp`; a time after it sets how long), or a toggle hotkey you assign in Alfred Preferences → Workflows → Espresso

## Using it

While Espresso is on, neither the machine nor the display sleeps, so the screen saver and the screen lock that follows it don't start. The cup in the menu bar is filled while it's on and empty while it's off.

| Input | ↩ | ⌘↩ |
|---|---|---|
| Keyword while off | Keep awake until you turn it off | Same, with the lid closed too |
| Keyword while on | Turn off | Turn lid mode on or off |
| Keyword and a time (`45`, `2h`, `1h30m`) | Keep awake for that long; while on, start the new time | Same, with the lid closed too |
| Toggle hotkey | Turn on until you turn it off, or turn off | – |

A bare number means minutes. The result shows what ↩ does and when the time ends before you confirm.

Click the cup for a menu: the status with the time left, Turn Off, Keep Awake Indefinitely or for a fixed time, and **Keep Awake with Lid Closed**.

### Lid closed

Normally, closing a MacBook's lid sleeps it even while Espresso is on. Lid mode, the checkmark next to **Keep Awake with Lid Closed** in the menu, keeps it awake with the lid closed too whenever Espresso is on. The checkmark is a choice that stays: turning Espresso off, by hotkey, keyword, timer or battery cutoff, keeps it, also across restarts. ⌘↩ checks it and turns Espresso on. It needs a one-time setup per machine (see Install and update); until then, its menu item is disabled and ⌘↩ says so. Machines without a lid don't show it.

A closed laptop that stays awake gets warm in a bag; turn lid mode off before you pack it.

### Settings

- **Menu Bar** (Workflow Configuration → **Show menu bar icon**): off hides the cup; Espresso then posts a notification each time it turns on or off.
- **Battery Cutoff** (Workflow Configuration → **Battery Cutoff**, default `20`): on battery power, Espresso turns off below this percentage and posts a notification; `0` never turns it off.

Changes apply shortly, and at the latest the next time you use Espresso.

## Requirements

- Alfred 6 with Powerpack.
- Xcode Command Line Tools, for `swiftc`.
- For lid mode only: an administrator account, to install the sudoers rule once.

## Install and update

The first use builds the helper: a notification says so, and the keyword answers after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh           # build Espresso.app
./build.sh install   # build Espresso.app and install or restart its LaunchAgent
./build.sh ensure    # install only when a source or build.sh changed
./build.sh test      # run the tests
./build.sh sudoers   # once per machine, for lid mode; asks for your password
```

`sudoers` installs `/etc/sudoers.d/espresso`, which lets your user run exactly `pmset -a disablesleep 0` and `pmset -a disablesleep 1` without a password, then restarts the helper so lid mode is available at once. Nothing runs it automatically.

Installing restarts the helper, which turns Espresso off.

## How it works

`Espresso agent`, packaged as `bin/Espresso.app` so its notifications come from Espresso, runs from a LaunchAgent at login and stays running: it holds the menu bar cup, a power assertion while Espresso is on and, in lid mode, `pmset disablesleep`. The keyword's Script Filter runs `Espresso filter`, which reads the agent's state, and ↩ runs `Espresso send`, which passes the command to the agent. Espresso always starts off: after a login, a restart or a crash of the helper, lid mode is reset before anything else.

- `Sources/State.swift`: commands and what each does to the state.
- `Sources/Duration.swift`: reads and formats times.
- `Sources/Filter.swift`: the Alfred results.
- `Sources/Power.swift`: the power assertion, `pmset`, the lid and the battery.
- `Sources/Agent.swift`: the menu bar item, the timer and the battery cutoff.
- `Sources/Store.swift`: paths, settings, the state file and sending commands.

Why it works this way: [ADR 0007](../../docs/adr/0007-espresso.md), [ADR 0005](../../docs/adr/0005-alfred-helper-conventions.md).

## Data

`<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.espresso`.

| What | Where |
|---|---|
| The agent's current state, for the keyword | `<cache>/state.json` |
| LaunchAgent | `~/Library/LaunchAgents/dev.mujdat.espresso.plist` |
| Lid mode's sudoers rule | `/etc/sudoers.d/espresso` |
| Compiled helper, packaged as an app | `bin/Espresso.app` (gitignored) |

## Troubleshooting

- **No notifications:** Espresso isn't allowed to notify. Allow it in System Settings → Notifications → **Espresso**; macOS asks the first time the helper starts.
- **"Espresso isn't running":** the LaunchAgent isn't installed or loaded. Run `./build.sh install` in this folder.
- **"Lid mode needs setup":** the sudoers rule is missing on this machine. Run `./build.sh sudoers` in this folder.
- **The machine still sleeps with the lid closed:** lid mode is off; check the menu. Without it, closing the lid always sleeps the machine.
- **Espresso turned off by itself:** the time ran out, the battery fell below the cutoff, or a build restarted the helper.
- **The machine never sleeps although Espresso is off:** run `pmset -g | grep SleepDisabled` in a terminal. If it shows `1`, run `sudo pmset -a disablesleep 0`, then `./build.sh install` in this folder.

## Maintenance

To uninstall, first delete the workflow in Alfred Preferences: as long as it's there, its next use installs the LaunchAgent again. Then run `launchctl bootout gui/$UID/dev.mujdat.espresso`, then delete `~/Library/LaunchAgents/dev.mujdat.espresso.plist` and, if installed, `sudo rm /etc/sudoers.d/espresso`.
