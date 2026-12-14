# Architecture Decision Records

Non-obvious decisions about this repo's code. They replace code comments ([0001](0001-no-code-comments.md)).

Each file covers one code area, and each `##` section in it is one decision record. The format is in [`template.md`](template.md). A new decision goes into the file for its area; a new area gets the next number. When a decision changes, update its section, or set its status to superseded and link the section that replaces it.

| Record | Scope |
|---|---|
| [0001](0001-no-code-comments.md) No code comments | `tools/comment-ratchet`, `tools/test_comment_ratchet.py`, `.githooks/`, `.comment-baseline.json` |
| [0002](0002-processes.md) Processes workflow | `workflows/processes/` |
| [0003](0003-clipboard.md) Clipboard workflow | `workflows/clipboard/` |
| [0004](0004-teleprompter-and-emoji.md) Teleprompter and Emoji workflows | `workflows/teleprompter/`, `workflows/emoji/` |
| [0005](0005-alfred-helper-conventions.md) Alfred helper conventions | `alfredkit/`, the shared parts of every Alfred helper |
| [0006](0006-keyboard-lock.md) Keyboard Lock workflow | `workflows/keyboard-lock/` |
| [0007](0007-espresso.md) Espresso workflow | `workflows/espresso/` |
| [0008](0008-branch-protection.md) Branch protection | `.github/rulesets/`, the repo's merge settings |
| [0009](0009-releases.md) Releases | `tools/package-workflow`, `tools/test_package_workflow.py`, `.github/workflows/release.yml` |
| [0010](0010-workflow-metadata.md) Workflow metadata | every `info.plist`, `tools/check-workflows`, `tools/test_check_workflows.py` |
| [0011](0011-github-security.md) GitHub security | `.github/workflows/`, `.github/dependabot.yml`, `.github/SECURITY.md`, the repo's security settings |
