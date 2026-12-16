---
name: pr
description: Open a pull request for the current branch of Phoenix Race Manager. Use when asked to create, open or raise a PR. Not for releasing or merging (the release skill).
---

# Open a PR

Only when the user asks for one. Never merge from here: a merge with a
version bump publishes (see the release skill).

1. **Branch.** Never `main`; branch first if on it. `git fetch origin main`.
   If `main` has commits the branch lacks that touch the same files, merge
   (`git merge --no-edit origin/main`) and rerun the tests.

2. **The template's checklist**, done before pushing
   (`.github/pull_request_template.md`):
   - A `changes/<topic>.md` for anything a driver or admin will notice (format
     in `changes/README.md`), never `CHANGELOG.md`.
   - `docs/REFERENCE.md` and `README.md` for the same; a guide in `docs/forum/`
     if the change makes it wrong.
   - New settings in `server/RaceManager/rules.lua` SPEC, and documented as
     `config.json` keys.

3. **Tests.** `python3 tools/tests.py` (skips a tree that already passed;
   `--force` reruns). Every file must pass.
   - One file alone: `rm -rf Resources && lua tests/<name>_test.lua`. A
     `Resources/` left by an earlier run fails unrelated tests.
   - `race_bench_test` is a timing budget: rerun it alone before calling it a
     failure.

4. **Commit and push**: `git push -u origin <branch>`.

5. **Body**, the template's headings in order, its comments removed:
   - **Summary**: what changes and why, a few lines. A bug: what a driver or
     admin saw, and the cause. Several unrelated changes: a line each.
   - **Changes**: bold area headings (**Server**, **Client**, **UI**, **Docs**,
     **Tests**), one bullet per change. With several changes, a bold heading
     per change instead, areas inside.
   - **Testing**: tick only what was run, with the result (file count).
     "Tested on a live server" stays unticked, with the reason, unless it was.
   - **Checklist**: tick what was done; mark the rest n/a.
   - Plain words a league admin follows. Settings by their panel name and
     `config.json` key. PRs as full URLs, never a bare `#N`.
   - End with the session's attribution footer, if it gives one.

   Write it to a file outside the repo (the scratchpad or a temp dir): the
   release script refuses untracked files.

6. **Title**: `Area: what it does`, in plain words, as in
   `Pit fuel limit: admins cap the liters a stop fills a car to`. Several
   changes: name each briefly, most important first.

7. **Create**, against `main`:

   ```bash
   gh pr create --base main --head <branch> --title "<title>" --body-file <file>
   ```

   Where only `gh api` works (cloud sessions):

   ```bash
   gh api repos/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/pulls -f base=main -f head=<branch> -f title="<title>" -F body=@<file>
   ```

   An open PR for the branch already: update its body instead
   (`gh api -X PATCH .../pulls/N -F body=@<file>`), never a second PR.

8. **Report** the PR's full URL, then ask whether to watch it, where the
   session can.
