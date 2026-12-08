# 0009: Releases

Scope: `tools/package-workflow`, `tools/test_package_workflow.py`, `.github/workflows/release.yml`. Code paths below are relative to the repo root.

## Release each workflow as an .alfredworkflow with its sources

- Status: accepted
- Date: 2026-12-04
- Code: `tools/package-workflow:entries`, `tools/package-workflow:declared_info`, `tools/package-workflow:package`, `.github/workflows/release.yml`

### Context

- An `.alfredworkflow` file is a zip of a workflow folder; Alfred imports it with a double-click. Each workflow has its own `version` in `info.plist`, which Alfred shows in the workflow's details sheet, also for a workflow linked from a clone.
- A helper compiled elsewhere and downloaded is blocked by Gatekeeper unless it's signed and notarized, which needs a paid Apple Developer account. A helper compiled on the user's machine isn't, and every Swift workflow already builds itself on first use ([0005](0005-alfred-helper-conventions.md#build-each-helper-on-every-machine-with-buildsh)).
- `build.sh` finds `alfredkit/` in the workflow folder or the nearest folder above it, so a copy inside the workflow works after an import.
- The workflows change independently; one version for all would bump every workflow for a fix in one.

### Decision

- Each workflow is released on its own from a tag `<folder>/v<major>.<minor>.<patch>` on `main`. The `Release` workflow, on Linux, runs `tools/package-workflow <folder> <version>` and creates a GitHub release named `<Name> <version>` with the file and a short note.
- `package-workflow` packs only files git tracks in `workflows/<folder>/`, leaving out `tests/` and `.gitignore`, so build output, caches and `prefs.plist` never ship. The version lives in the repo: `version` in each `info.plist` is bumped in the pull request that's released, and `package-workflow` refuses a tag whose version differs from it, so the `Release` run fails before anything is published. When `build.sh` mentions `alfredkit`, it adds the tracked `alfredkit/*.swift` as `alfredkit/` inside the file.
- Every entry gets a fixed timestamp and its file mode (scripts stay executable), so packing the same commit twice gives the same bytes.
- Releases carry Swift sources, not compiled helpers.

### Consequences

- An imported Swift workflow needs the Xcode Command Line Tools, and its first use waits for the build.
- The hotkeys committed in `info.plist` ship as suggested defaults; Alfred reports conflicts on import.
- A file a workflow needs at runtime must be tracked inside its folder or in `alfredkit/`; anything else is missing from the release.
- A workflow linked from a clone shows the version of its latest release, or of the one being prepared, in Alfred's details sheet.
- A change that's merged without a version bump ships with the next release that bumps it.
- GitHub creates no workflow events for a push of more than three tags, so a batch of releases needs one push per tag.
- Importing a release where the same workflow is linked from a clone updates the linked workflow, because the bundle IDs match.
