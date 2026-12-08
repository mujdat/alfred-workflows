<img src="icon.png" width="72" alt="">

# Finder Path

Copies the folder shown in the frontmost Finder window to the clipboard as a POSIX path (`/Users/…/Documents/Projects/`), without a trailing newline.

**Open:** keyword set on the Keyword trigger in Alfred Preferences → Workflows → Finder Path

## Using it

Only the folder the window shows is copied, not the files selected in it.

## Requirements

- Alfred 6 with Powerpack.
- Automation permission for Alfred to control Finder (System Settings → Privacy & Security → **Automation**): without it nothing is copied. macOS asks the first time the workflow runs.

## How it works

A Run Script asks Finder through AppleScript for the target of its front window and passes the path to a Copy to Clipboard output.

## Troubleshooting

- **The clipboard ends up empty:** no Finder window was open, so the script returned an empty string. Open a Finder window first.
- **Nothing happens on the first run:** the Automation prompt was dismissed. Allow Alfred → Finder in System Settings → Privacy & Security → **Automation**.
