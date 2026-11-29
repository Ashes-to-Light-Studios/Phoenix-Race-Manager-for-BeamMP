# Changelog entries waiting for a release

One file per branch, `changes/<topic>.md`, instead of editing CHANGELOG.md: two
branches that both add to `## Unreleased` conflict, and that conflict costs a
"merge main" commit before the PR can merge.

Same format as a CHANGELOG section, without the `##` line:

```markdown
#### Added

- **Thing.** What it does for a driver or an admin.

#### Fixed

- ...
```

`tools/release.py` folds every file here (and anything under `## Unreleased`)
into the new version's section, grouped by heading, and deletes them.
