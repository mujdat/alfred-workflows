# 0001: No code comments

Scope: `tools/comment-ratchet`, `tools/test_comment_ratchet.py`, `.githooks/`, `.comment-baseline.json`. Code paths below are relative to the repo root.

## Ban code comments; record decisions in ADRs

- Status: accepted
- Date: 2026-12-01
- Code: `tools/comment-ratchet:comments_in`, `tools/comment-ratchet:shell_comments`, `tools/comment-ratchet:alfred_comments`, `tools/comment-ratchet:ALFRED_SHELL_TYPES`, `tools/comment-ratchet:DIRECTIVE`, `tools/comment-ratchet:EXCLUDED`, `tools/comment-ratchet:load_baseline`, `.githooks/pre-commit`, `.comment-baseline.json`, `.github/workflows/checks.yml`

### Context

The code here was written largely by agents, and agents comment heavily. A sweep of the repo these workflows grew up in found 780 comments. Most of them repeated the code, had gone stale, or excused a hack that later code then copied. The few that recorded real decisions were scattered across files and couldn't be found when the code they described changed.

### Decision

- **No comments:** decisions go into an ADR in `docs/adr/`, and hacks into a GitHub issue labeled `comment-sweep`.
- **Scanner:** `tools/comment-ratchet` finds comments per language with a small scanner instead of per-language linters, so nothing has to be installed. Text in strings isn't a comment (Swift raw and multi-line strings, Lua long strings, shell quotes and heredocs). In shell, `#` only starts a comment at the beginning of a word, so `${#x}`, `$#` and `a#b` don't count. Shebangs and linter directives don't count.
- **Alfred scripts:** the shell scripts inside each workflow's `info.plist` (the script types in `ALFRED_SHELL_TYPES`) are read as shell by `alfred_comments`, and their comments are reported at the plist line.
- **Excluded:** `EXCLUDED` in `tools/comment-ratchet` lists vendored third-party files, whose comments would come back with every update; it's empty for now.
- **Ratchet:** `.comment-baseline.json` allows existing comments per file and is empty here, so any comment fails `check`. `update` only lowers the counts; only `update --init` may raise them, for the first baseline.
- **Enforcement:** a pre-commit hook in `.githooks/` checks the staged content once a clone sets `git config core.hooksPath .githooks` (see `CONTRIBUTING.md`), and CI runs `tools/comment-ratchet check` on every pull request, so a clone without the hook can't merge comments either.

### Consequences

- A commit that adds a comment fails with the file and line. Delete the comment, or move what it says into an ADR or an issue.
- The scanner is heuristic. If it misreads something, fix the scanner; don't add a comment to explain it.
