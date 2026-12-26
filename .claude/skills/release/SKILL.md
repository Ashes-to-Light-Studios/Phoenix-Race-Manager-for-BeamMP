---
name: release
description: Release Phoenix Race Manager as a version the user names. Use when asked to release, cut, bump or publish X.Y.Z.
---

# Release PRM

The user names the version. Never pick or suggest one; jumps are normal.

1. On the PR branch, `git add` the feature work (do not commit it on its own), then:

   ```bash
   python tools/release.py X.Y.Z "Short title" -m "What changed"
   ```

   One commit: the staged work, the nine stamps and the changelog section
   (`## Unreleased` plus `changes/*.md`). It builds the package to see that it
   does, and runs the suite only if this tree has not already passed. It refuses unstaged or untracked files the
   tests would see. `--dry-run` previews.

2. Push, then `gh pr merge N --merge`. Merge `origin/main` into the branch only
   when `gh pr view N --json mergeable` says CONFLICTING. The merge publishes
   (`package.yml` tags, builds, releases, posts to Discord). Watch it once, in
   the background: `gh run list -w package.yml -c <merge sha>` for the id, then
   `gh run watch <id> --exit-status --compact -i 30`.

3. Every release gets a dev-log, unasked: run the `dev-log` skill for X.Y.Z
   while the publish runs. The release is not done until the post is in your
   final message, ready to copy, with whether the publish went through.

4. Deploy locally only if asked: switch to the updated `main`, then the deploy skill.

A merge with no version bump publishes nothing. Re-publish by hand:
`gh workflow run package.yml --ref main`.

The Discord step may fail while the run stays green: check its log
(`gh run view <id> --log | grep 'Post to Discord'`). Post again with
`gh workflow run discord.yml -f tag=vX.Y.Z`.
