<img src="icon.png" width="72" alt="">

# Appearance

Switches macOS between light and dark mode.

**Open:** keywords from Workflow Configuration, or a toggle hotkey you assign in Alfred Preferences → Workflows → Appearance

## Using it

| Trigger | Effect |
|---|---|
| Light keyword (Workflow Configuration → **Light Mode Keyword**, default `light`) | Light mode |
| Dark keyword (Workflow Configuration → **Dark Mode Keyword**, default `dark`) | Dark mode |
| Toggle keyword (Workflow Configuration → **Toggle Keyword**, default `toggle`) | The other mode |
| Toggle hotkey | The other mode; ships without a key |

## Requirements

- Alfred 6 with Powerpack.
- Automation permission for Alfred to control System Events (System Settings → Privacy & Security → **Automation**): without it the mode doesn't change. macOS asks the first time the workflow runs.

## How it works

Each trigger runs `set-appearance.sh light|dark|toggle` from this folder, which sets System Events' `dark mode` appearance preference through `osascript`.

## Troubleshooting

- **Nothing happens:** the Automation prompt was dismissed. Allow Alfred → System Events in System Settings → Privacy & Security → **Automation**.
- **Still nothing after allowing it:** the script itself fails. Run `./set-appearance.sh toggle` in a terminal in this folder to see the error; that terminal app needs the same Automation permission.
