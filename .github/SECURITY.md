# Security policy

Report a vulnerability privately with [Report a vulnerability](https://github.com/mujdat/alfred-workflows/security/advisories/new) on this repo's Security tab, not in a public issue. Only the owner sees the report.

## Scope

- **In scope:** the workflows in `workflows/`, the shared code in `alfredkit/`, every `build.sh`, and the release packaging (`tools/package-workflow`, `.github/workflows/`). For example: a helper that leaks clipboard contents or command lines, a `build.sh` or LaunchAgent that can be made to run someone else's code, a secret that Clipboard shows unmasked, or Espresso's sudoers rule allowing more than switching sleep on and off.
- **Out of scope:** Alfred and macOS themselves. Report those to Running with Crayons or Apple.

## Supported versions

Fixes go into `main` and the next release of the affected workflow. To get a fix, import the newest release, or run `git pull` in a clone.

## What to include

- The workflow and its version, shown in Alfred Preferences → Workflows.
- Your macOS and Alfred versions.
- Steps to reproduce, and what an attacker gains.
