<img src="icon.png" width="72" alt="">

# Keyboard Lock

Blocks every keyboard until you click Unlock, so you can clean it.

**Open:** keyword from Workflow Configuration → **Keyword** (default `kblock`), or a hotkey you assign in Alfred Preferences → Workflows → Keyboard Lock

## Using it

The keyword or hotkey locks every connected keyboard, built-in and external, and shows a small "Keyboard locked" panel at the top of the screen under the pointer. The panel stays above full-screen apps and on every Space, and moves back under the pointer when a display is connected or disconnected; drag it anywhere. Mouse and trackpad keep working.

| Action | Effect |
|---|---|
| Click **Unlock** | Ends the lock |
| Sleep, screen lock or switching users | Ends the lock |
| Triggering it twice in quick succession | One lock |

What the lock blocks:

- **Blocked:** every key, modifier, F-key, and the media, volume and brightness keys.
- **Not blocked:** the power button and Touch ID, which macOS handles before any app.
- **Keys held when the lock starts:** releasing them still reaches the app, so a hotkey's modifiers or the ↩ that ran the keyword don't stay pressed.

## Requirements

- Alfred 6 with Powerpack.
- Accessibility for Alfred (System Settings → Privacy & Security → **Accessibility**): without it the lock doesn't start and a notification says so.
- Xcode Command Line Tools, for `swiftc`.

## Install and update

The first use builds the helper: a notification says so, and the lock starts after a few seconds. After an update, the next use rebuilds what changed. Without the Xcode Command Line Tools, a notification says to install them. By hand, in this folder:

```zsh
./build.sh          # compile keyboard-lock
./build.sh ensure   # rebuild only when a source is newer than the helper
./build.sh test     # run the tests
```

## How it works

The trigger runs `bin/keyboard-lock start`, whose output Alfred posts as a notification when there is any. `start` checks that no lock is running and that an event tap can be created, then starts `keyboard-lock lock` in the background and returns. `lock` installs a keyboard event tap and shows the panel; quitting it removes the tap, so a crash unlocks the keyboard too. Unlike the other Swift helpers, it has no Toolkit window and doesn't compile `alfredkit/`.

- `Sources/Filter.swift`: decides which key events pass.
- `Sources/Tap.swift`: the event tap.
- `Sources/Panel.swift`: the panel.
- `Sources/Launch.swift`: single instance, the background start and the end on sleep or screen lock.

Why it works this way: [ADR 0006](../../docs/adr/0006-keyboard-lock.md).

## Data

`<cache>` is `~/Library/Caches/com.runningwithcrayons.Alfred/Workflow Data/dev.mujdat.keyboard-lock`.

| What | Where |
|---|---|
| Lock file that keeps a second lock from starting | `<cache>/lock` |
| Compiled helper | `bin/keyboard-lock` (gitignored) |

## Troubleshooting

- **"Alfred needs Accessibility to lock the keyboard":** Alfred isn't allowed to filter key events. Turn Alfred on in System Settings → Privacy & Security → **Accessibility**, then run the keyword again.
- **The keyboard stays locked and you can't reach the panel:** press the Touch ID or power button briefly to lock the screen; the screen lock ends the keyboard lock. Or quit `keyboard-lock` from Activity Monitor; quitting it unlocks the keyboard.
- **Typing still reaches an app:** that app turned on Secure Event Input (a focused password field, or Terminal's Secure Keyboard Entry), which macOS lets no app filter. Click Unlock, move focus out of that field or turn Secure Keyboard Entry off, then lock again.
- **Volume or brightness still changes:** that key is handled by the keyboard's firmware or by macOS before apps see it, and no app can block it.
