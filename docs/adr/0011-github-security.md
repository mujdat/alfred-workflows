# 0011: GitHub security

Scope: `.github/workflows/`, `.github/dependabot.yml`, `.github/SECURITY.md`, the repo's security settings on GitHub. Code paths below are relative to the repo root.

## Pin Actions to commit SHAs and let Dependabot update them

- Status: accepted
- Date: 2026-12-14
- Code: `.github/workflows/checks.yml`, `.github/workflows/swift.yml`, `.github/workflows/release.yml`, `.github/dependabot.yml`

### Context

- A tag such as `actions/checkout@v4` can be moved by whoever controls that action's repo, and the next run uses the new code.
- `release.yml` runs with `contents: write` and builds the files users import; the helpers they contain run on users' machines.
- The only dependencies the repo pulls from outside are GitHub Actions.

### Decision

- Every `uses:` names a full commit SHA, without a version comment ([0001](0001-no-code-comments.md)). The repo's Actions settings require it (`sha_pinning_required`) and allow only actions owned by GitHub, so a workflow can't use any other action, also in a pull request.
- Dependabot checks the `github-actions` ecosystem weekly and opens a pull request that moves the SHA; Dependabot security updates are on as well.

### Consequences

- A new action, or a new major version, is a reviewed pull request; nothing in CI changes without one.
- The version behind a SHA is visible only in Dependabot's pull requests or on the action's tags page.
- Dependabot's pull requests go through the same `checks` job and squash merge as any other ([0008](0008-branch-protection.md)).

## Take vulnerability reports privately and block pushed secrets

- Status: accepted
- Date: 2026-12-14
- Code: `.github/SECURITY.md`, `.github/ISSUE_TEMPLATE/config.yml`

### Context

- The workflows handle sensitive data: Clipboard reads Alfred's clipboard history, Processes reads command lines, Espresso installs a sudoers rule, Keyboard Lock and paste actions need Accessibility.
- A public issue about a vulnerability tells everyone before a fix exists.
- The repo is public, so GitHub's secret scanning and push protection cost nothing.

### Decision

- Private vulnerability reporting is on; `.github/SECURITY.md` and the issue chooser point to it.
- Secret scanning and push protection are on, so a push containing a known token format is rejected.

### Consequences

- Reports arrive as draft security advisories that only the owner sees; a fix can be prepared in the advisory's private fork.
- A push that trips push protection needs the secret removed, or a bypass with a reason, which GitHub records.

## Run CI for pull requests from forks only after the owner approves it

- Status: accepted
- Date: 2026-12-14
- Code: `.github/workflows/checks.yml`, `.github/workflows/swift.yml`

### Context

- For the `pull_request` trigger, GitHub runs the workflow files from the pull request itself, so a pull request that edits `.github/workflows/` runs its own commands.
- Such a run gets a read-only token and no secrets, but it runs on GitHub's machines under this repo's name.
- GitHub's default asks for approval only for first-time contributors.

### Decision

- The Actions setting for fork pull requests requires approval for all external contributors (`all_external_contributors`).
- No workflow uses `pull_request_target` or `workflow_run`, which would run code from a fork with write access or secrets.

### Consequences

- Every pull request from someone without write access waits for the owner to approve its CI after reading the diff, including changes under `.github/workflows/`.
- Dependabot's pull requests come from this repo, not a fork, and run without approval.
