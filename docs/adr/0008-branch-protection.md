# 0008: Branch protection

Scope: `.github/rulesets/` and the repo's merge settings on GitHub. Code paths below are relative to the repo root.

## Change main only through pull requests, with the owner as the only bypass

- Status: accepted
- Date: 2026-12-04
- Code: `.github/rulesets/main.json`, `.github/rulesets/all-branches.json`, `.github/workflows/checks.yml`
- Issues: #3 Apply the branch rulesets when the repo goes public

### Context

- The repo is meant to take pull requests from other people, and `main` is what everyone installs.
- The owner sometimes needs to rewrite history, for example to remove something pushed by mistake.
- GitHub rulesets on a private repo need GitHub Pro; on a public repo they're free.
- The `Swift` workflow runs only when Swift code, tests or a `build.sh` change, so a rule that required its check would block every other pull request.

### Decision

- `main.json` applies to the default branch: no deletion, no force push, linear history, changes only through a pull request with resolved review threads and squash merges, and the `checks` job of `Checks` must pass. No approving review is required: only people with write access can merge, and that's the owner.
- `all-branches.json` blocks force pushes on every branch.
- Both rulesets exempt the Repository admin role with `bypass_mode: always`, so the owner can still push or force-push directly; GitHub records each bypass.
- The repo allows squash merges only, uses the pull request's title and description as the commit message, and deletes a branch once it's merged.
- The JSON files are the source of the rulesets; issue #3 holds the one-time commands that apply them once the repo is public.

### Consequences

- Until issue #3 is done, nothing on GitHub enforces these rules; while the repo is private, only the owner can push anyway.
- Changing a rule means changing its JSON file and updating the ruleset on GitHub (`gh api -X PUT repos/mujdat/alfred-workflows/rulesets/<id> --input <file>`), or the two drift apart.
- A new required check needs its job name in `main.json`; a check that doesn't run on every pull request must not be required.
