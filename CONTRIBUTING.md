# Contributing

Pull requests are welcome. Keep each one to a single change, and open an issue first for a new workflow or a bigger redesign. Report a vulnerability privately as described in [`SECURITY.md`](.github/SECURITY.md), not in an issue or pull request. This is a personal collection: every workflow, a contributed one too, lists Müjdat Korkmaz as its author and `https://mujdat.dev` as its website ([ADR 0010](docs/adr/0010-workflow-metadata.md)); your contribution shows in the git history and the pull request.

## Set up

1. Clone the repo and link the workflow you're working on into Alfred, as in [`README.md`](README.md#install).
2. In the clone, run `git config core.hooksPath .githooks` once. The pre-commit hook rejects code comments ([ADR 0001](docs/adr/0001-no-code-comments.md)).

Alfred reads and writes the linked folder directly, so a change to `info.plist` in Alfred Preferences shows up in your working tree. Review those edits before committing them; `prefs.plist`, your own settings, is gitignored.

## Check your change

In the workflow's folder:

```zsh
./build.sh test          # the helper's tests
./build.sh               # compile and bake the first screen
plutil -lint info.plist  # after any change to info.plist
```

From the repo root:

```zsh
tools/comment-ratchet check
tools/check-workflows
/usr/bin/python3 -m unittest discover -s tools
```

CI runs the ratchet and `tools/check-workflows` (every `info.plist` with its metadata, every `ui.json`, the bug report form's workflow list) on each pull request, on Linux; the helper tests run on macOS when a pull request changes Swift code, a `tests/` folder or a `build.sh`.

## What a pull request needs

Every change to `main` goes through a pull request, which is squash-merged once the `Checks` job passes ([ADR 0008](docs/adr/0008-branch-protection.md)).


- **Tests:** a bug fix comes with a test that fails without it (`tests/main.swift`).
- **No comments:** names and structure explain the code; a non-obvious decision goes into the ADR for its area in `docs/adr/`.
- **Docs:** update the workflow's README and any ADR the change affects. The rules for each kind of document are in [`AGENTS.md`](AGENTS.md#documentation).
- **UI:** say how you tested the parts the tests can't reach, step by step.

## Releasing

Each workflow is released on its own, with [semantic versions](https://semver.org): the pull request that's released bumps `version` in the workflow's `info.plist`, and after merging, a tag `<folder>/v<version>` with the same version starts the `Release` workflow, which packs that workflow with `tools/package-workflow` and attaches the `.alfredworkflow` file to a GitHub release. A tag that doesn't match `info.plist` fails the run. From the repo root, after the pull request is merged:

```zsh
git switch main && git pull
git tag espresso/v1.1.0
git push origin espresso/v1.1.0
```

Push each tag on its own: GitHub starts no workflow for any tag in a push that carries more than three.

To get the file without a release, run `tools/package-workflow espresso 1.1.0`; it lands in `dist/` (gitignored). Test an import on a machine or user account where the workflow isn't already linked from a clone: Alfred treats an import with the same bundle ID as an update of the installed workflow.

Coding agents: [`AGENTS.md`](AGENTS.md) is written for you.
