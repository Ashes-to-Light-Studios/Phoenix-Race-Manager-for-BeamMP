---
name: deploy
description: Build the Race Manager package and install it on the local BeamMP server. Use when asked to deploy, install to the server, push the mod to the server, or update the running server with the current build.
---

# Deploy PRM to the local BeamMP server

From the repo root: `python tools/deploy.py`

It runs the suite first, skipped when this tree already passed
(`tools/tests.py`), so do not run the tests yourself beforehand. Flags:
`--dry-run`, `--build-only` (only `dist/` and `package/`), `--server PATH`,
`--tidy`, `--force` (plugin files even while the server is up), `--no-tests`.

It writes only `Resources/Client/PhoenixRM Client.zip` and the plugin `.lua`
files in `Resources/Server/PhoenixRM Server/`, backs up what it replaces to
`_attic/`, checks hashes, and never touches `Data/` (tracks, cup, roster,
results). It refuses plugin files while the server runs (BeamMP hot-reloads
them and ends the session) and fails if another Race Manager plugin folder is
under `Resources/Server` (BeamMP runs every folder there).

- Say the branch, and whether the tree is dirty.
- After: tell the user to restart the server; never restart it yourself.
  Until then `mods.json` advertises the old zip and joining clients can fail
  the hash check.
- A dead control right after a deploy: check both halves landed before
  debugging code.
