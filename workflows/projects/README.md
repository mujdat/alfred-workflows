<img src="icon.png" width="72" alt="">

# Projects

Finds project folders in a folder you choose without Spotlight, so folders excluded from indexing still show up.

**Open:** keyword set on the Script Filter in Alfred Preferences → Workflows → Projects, then part of the folder name or path

## Using it

| Shortcut | Action |
|---|---|
| ↩ | Open the folder in Finder |
| ⌘↩ | Open the folder in the app set as **Open with** (with Rex: a new Rex session named after the folder) |

### What's listed

Every non-hidden folder one and two levels deep in the projects folder: `<projects folder>/<folder>` and `<projects folder>/<folder>/<subfolder>`. Alfred matches the folder name and the words of its path (`/`, `_` and `-` count as spaces), so `shop frontend` finds `shop/frontend`. The subtitle shows the parent folder.

### Settings

- **Projects folder** (Workflow Configuration → **Projects folder**, default `~/Developer`): the folder to list; `~` stands for your home folder.
- **Open with** (Workflow Configuration → **Open with**, default Terminal): the app ⌘↩ opens the folder in, by name (Ghostty, Visual Studio Code) or path.

## Requirements

- Alfred 6 with Powerpack.
- The app set as **Open with**, installed: otherwise ⌘↩ posts a notification saying it couldn't open the folder. Rex must be in `/Applications`; otherwise ⌘↩ says Rex didn't open a session.

## How it works

A zsh Script Filter lists the folders with a `match` field built from name and path, and Alfred filters the results. ↩ goes to an Open File action. ⌘↩ goes to a Run Script that runs `open -a <app> <folder>`; when the app is Rex, it calls the `rex` CLI inside the app bundle instead (`rex new <folder name> -c <folder> --json`, then `rex do session.select`) and brings Rex forward. Anything the Run Script prints goes to a Post Notification.

## Troubleshooting

- **The list says the projects folder doesn't exist:** the setting points to a folder that isn't there. Fix it in Workflow Configuration.
- **A folder is missing:** only the first two levels of the projects folder are listed, and folders starting with `.` are skipped. Search for its parent folder instead.
- **⌘↩ says it couldn't open the folder:** the app set as **Open with** isn't installed or its name is misspelled. Set it in Workflow Configuration; a path such as `/Applications/Ghostty.app` always works.
- **⌘↩ says Rex didn't open a session:** `rex new … --json` returned no `session_id`. To see the error, run `"/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" new test -c ~/Developer --json` in a terminal; if it works, it creates a session named "test" that you can close again.
