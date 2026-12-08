# 0006: Keyboard Lock workflow

Scope: `workflows/keyboard-lock/`. Code paths below are relative to it.

## Block keys with a session event tap under Alfred's Accessibility

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Tap.swift:KeyboardTap`, `Sources/Filter.swift:KeyEvent`

### Context

- A `CGEvent` tap at `.cgSessionEventTap` with `.defaultTap` can drop key events for every keyboard at once, including Karabiner's virtual keyboard. Creating one that sees key events needs Accessibility; without it `tapCreate` returns `nil`.
- macOS attributes a process that Alfred starts to Alfred, so the helper runs under Alfred's Accessibility permission and needs no grant of its own.
- Locking only some keyboards would need `IOHIDManager` to seize devices, which needs Input Monitoring and a device list.
- Media, volume and brightness keys arrive as system-defined events (type 14) with subtype 8; other subtypes carry non-keyboard events.
- macOS disables a tap whose callback is too slow or after some user input, and sends `tapDisabledByTimeout` or `tapDisabledByUserInput`.

### Decision

One session tap blocks key down, key up and modifier changes on every keyboard, plus system-defined events of subtype 8. Other system-defined events pass. A disabled tap is re-enabled at once.

### Consequences

- The lock can't spare one keyboard; per-device locking means moving to `IOHIDManager`.
- The power button, Touch ID and keys handled in a keyboard's firmware stay active.
- While Secure Event Input is on (a focused password field, Terminal's Secure Keyboard Entry), key events bypass session taps and the lock doesn't block them.
- Running `keyboard-lock` from a terminal uses that terminal's Accessibility, not Alfred's.

## Start the lock as a detached process after a trial tap

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Launch.swift:startLock`, `Sources/Launch.swift:runLock`, `Sources/Launch.swift:spawnDetached`, `Sources/Launch.swift:LockFile`, `info.plist`

### Context

- Alfred's Run Script waits for its process and for its output pipe to close, and the lock has to keep running after that.
- Once the lock runs, nothing it prints reaches the user; an error has to surface before it starts.
- The lock blocks every keyboard, so the keyword and hotkey can't run while it is active, but a double press or the keyword followed by the hotkey can start a second `keyboard-lock` before the first has locked the keyboard.

### Decision

- `start` creates and drops a trial tap and on failure prints the error, which the Post Notification shows (it only posts non-empty text). Otherwise it `posix_spawn`s `keyboard-lock lock` in a new session with `/dev/null` for its standard streams and no other inherited descriptors, then exits.
- `lock` takes a non-blocking `flock` on `<cache>/lock` and exits quietly when another lock holds it, so two quick triggers run one lock.
- Unlock, sleep, screen lock and switching users end the lock by exiting the process; the tap goes with it.

### Consequences

- A lock that fails after the trial tap (between `start` and `lock`) exits without a message.
- Any end of the process, including a crash or Activity Monitor, unlocks the keyboard; don't move the tap into a long-lived process like a LaunchAgent.

## Let keys held at lock time finish

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Filter.swift:KeyFilter`, `Sources/Tap.swift:currentlyHeld`

### Context

The hotkey's keys and the ↩ that runs the keyword are usually still down when the tap starts. Dropping their release leaves apps and the window server believing the key or modifier is still pressed after the unlock. A modifier change event carries all modifiers currently down, including ones pressed during the lock.

### Decision

`KeyFilter` starts with the keys and modifiers down at lock time. Releases of those keys pass once. A modifier change passes only when it releases a modifier from that set; when modifiers pressed during the lock are down too, the event passes with those modifiers and every side-specific modifier bit (`sideSpecificModifierMask`) removed. Everything else is blocked.

### Consequences

- A key repeat of a held key is blocked; only its release passes.
- Changes to the filter need a case in `tests/main.swift`.

## Use a native panel instead of the Toolkit

- Status: accepted
- Date: 2026-12-04
- Code: `Sources/Panel.swift:LockPanel`, `build.sh`

### Context

The Toolkit's windows close when Alfred hides and their scripts run per event, while the lock needs one process that holds the tap and shows a window for as long as it runs. The panel has one label and one button and nothing from `alfredkit/` applies.

### Decision

`lock` is an accessory AppKit app with a borderless, non-activating `NSPanel` at status-bar level that joins all Spaces and full-screen apps, placed at the top of the screen under the pointer and placed again whenever the screen configuration changes, so a disconnected display can't take it out of reach. The helper lives at `bin/keyboard-lock`, not in a `.alfredui` package, and `build.sh` doesn't compile `alfredkit/` and has no `warm` step, deviating from [0005](0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh).

### Consequences

- The panel's colors come from the system material and `labelColor`, not the Tailwind palette.
- If the helper ever needs `alfredkit/`, add it to `build.sh`'s compile and to the `find` in `ensure`.
