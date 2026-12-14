# Alfred workflows

Alfred 6 workflows for everyday macOS chores. Most are rich windows built with the Alfred UI Toolkit; where the Toolkit can't reach, such as the menu bar or a panel that blocks the keyboard, a small native Swift helper does the work and Alfred stays the remote control.

## Workflows

| Workflow | What it does |
|---|---|
| [Clipboard](workflows/clipboard/README.md) | Searches, previews, pastes and transforms everything Alfred's Clipboard History records, in one window that reads Alfred's clipboard database and never writes to it. |
| [Emoji](workflows/emoji/README.md) | Picks emoji exactly as macOS draws them, with skin tones and search in English or German, by name, color or group. |
| [Espresso](workflows/espresso/README.md) | Keeps the machine awake until you turn it off or for a time you type, with a cup in the menu bar. |
| [Keyboard Lock](workflows/keyboard-lock/README.md) | Blocks every keyboard until you click Unlock, so you can clean it. |
| [Processes](workflows/processes/README.md) | Your processes and listening ports in one window: quit or force quit, free a dev server's port along with the runner that started it. |
| [Teleprompter](workflows/teleprompter/README.md) | A prompt library of Markdown files with fill-in variables: pick one, fill in the blanks, and it's pasted into the frontmost app. |
| [Appearance](workflows/appearance/README.md) | Switches macOS between light and dark mode. |
| [Finder Path](workflows/finder-path/README.md) | Copies the folder shown in the frontmost Finder window as a POSIX path. |
| [Projects](workflows/projects/README.md) | Finds project folders in a folder you choose, without Spotlight. |

## Requirements

- Alfred 6 with Powerpack.
- Xcode Command Line Tools, for the workflows with a Swift helper (Clipboard, Emoji, Espresso, Keyboard Lock, Processes, Teleprompter). Install them with `xcode-select --install`.

Each workflow's README lists what else it needs, such as a permission.

## Install

Download a workflow's `.alfredworkflow` file from [Releases](https://github.com/mujdat/alfred-workflows/releases) and double-click it; Alfred imports it. The first use of a workflow with a Swift helper builds the helper on your machine, and a notification says so. To update, import the newer release.

### From a clone

To follow `main` and update with `git pull`, link the workflows from a clone instead:

1. Clone this repo, for example into `~/Developer/alfred-workflows`.
2. Find Alfred's preferences folder in Alfred Preferences → Advanced → **Set preferences folder** (the default is `~/Library/Application Support/Alfred/Alfred.alfredpreferences`).
3. Link each workflow you want into its `workflows` folder, here Espresso:

   ```zsh
   ln -s ~/Developer/alfred-workflows/workflows/espresso "$HOME/Library/Application Support/Alfred/Alfred.alfredpreferences/workflows/user.workflow.$(uuidgen)"
   ```

4. Use it. The first use builds its helper; a notification says so.

Alfred usually picks up a linked workflow by itself; if it doesn't show up, quit and reopen Alfred. Set keywords, hotkeys and settings in Alfred Preferences → Workflows.

### Update a clone

Run `git pull` in the clone. The next use of each workflow rebuilds what changed.

## How they're built

Each workflow keeps its Swift helper in `Sources/`, compiled on your machine by its `build.sh` into a gitignored `bin/`; `alfredkit/` holds the code they share. Toolkit windows (Clipboard, Emoji, Processes, Teleprompter) open from a baked first screen and talk to their helper on every event. Espresso runs a helper app with a menu bar item from a LaunchAgent, and Keyboard Lock runs a floating panel with an event tap. The decisions behind all of this are in [`docs/adr/`](docs/adr/README.md); [`AGENTS.md`](AGENTS.md) holds the conventions and the Toolkit notes.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md).

## License

[MIT](LICENSE). Emoji bundles Unicode's emoji list and CLDR annotations in `workflows/emoji/data/`, which are under the [Unicode License v3](workflows/emoji/data/LICENSE).
