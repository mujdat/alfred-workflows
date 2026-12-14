# 0010: Workflow metadata

Scope: every `workflows/<folder>/info.plist`, `tools/check-workflows` and `tools/test_check_workflows.py`. Code paths below are relative to the repo root.

## Give every workflow the same author metadata and one of Alfred's default categories

- Status: accepted
- Date: 2026-12-04
- Code: `tools/check-workflows:EXPECTED`, `tools/check-workflows:CATEGORIES`, `tools/check-workflows:workflow_problems`, `tools/check-workflows:template_problems`, `.github/workflows/checks.yml`

### Context

- Alfred shows a workflow's name, author (`createdby`), website (`webaddress`), bundle ID, category and version in the workflow's details sheet; the category groups it in the sidebar of Alfred Preferences → Workflows.
- The workflows are one person's collection, published so others can install them.
- Alfred keeps its category list in each user's preferences. Every list starts with Tools, Internet and Productivity, plus the built-in Uncategorised; anything else exists only in the Alfred of someone who added it, like the owner's own "By me".
- Alfred identifies a workflow by its bundle ID, so an import with the same ID updates the installed workflow.
- Missing metadata isn't visible in Alfred until someone opens the details sheet.

### Decision

- Every workflow carries `createdby` "Müjdat Korkmaz" and `webaddress` `https://mujdat.dev`, including a workflow someone else contributes, and a `bundleid` `dev.mujdat.<folder>`, where the folder is the `name` in kebab case.
- `category` is one of Alfred's defaults: Productivity for Clipboard, Emoji, Teleprompter and Projects, Tools for Appearance, Espresso, Finder Path, Keyboard Lock and Processes; Internet is allowed for a future workflow.
- `description` isn't empty: Alfred shows it under the name in Alfred Preferences → Workflows and in the import dialog.
- `readme` ends with "Details: README.md in this workflow's folder.", and every workflow has a `README.md`.
- `version` holds three numbers like 1.2.3: the version of the workflow's latest release, or of the one being prepared ([0009](0009-releases.md)).
- The bug report form (`.github/ISSUE_TEMPLATE/bug.yml`) lists exactly the workflows' names, so reports name a real workflow.
- `tools/check-workflows` checks all of this, plus that every `info.plist`, `ui.json` and component parses; the `Checks` job runs it on every pull request.

### Consequences

- A contributed workflow lists the owner as its author; `CONTRIBUTING.md` says so before anyone starts.
- A personal category such as "By me" fails CI; set it in your own Alfred instead, which keeps it locally.
- Renaming a workflow means renaming its folder and changing its bundle ID, which makes it a different workflow for everyone who installed it.
