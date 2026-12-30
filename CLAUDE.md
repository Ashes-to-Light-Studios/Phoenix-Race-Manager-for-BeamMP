# Phoenix Race Manager (PRM)

Racing for BeamMP servers: a server plugin that decides everything, a client
extension that measures and draws, and Angular HUD apps.
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) says how they fit, what each module
holds and what every data file is. Read it before a change that crosses parts.

## Where things are

| Path | What |
|---|---|
| `server/RaceManager/` | The plugin (Lua 5.3, `MP.*`). `main.lua` is the race itself; one file per other feature |
| `lua/ge/extensions/raceManager.lua`, `raceManager/` | The client (LuaJIT, so Lua 5.1). `raceManager.lua` is the driving; one file per other feature |
| `lua/vehicle/extensions/raceManager/` | Tire wear and track limits, inside the car |
| `ui/modules/apps/RaceManager/` | The panel (AngularJS 1.5.8): `app.js` and `app.html` are outlines, the code is in `panel/`, one file per topic. The four apps beside it are small |
| `tests/` | One plain Lua script per topic. A new one starts from `tests/lib/`: `check`, `server` (a fake BeamMP), `client`, `json`. `panel_test.js` runs the panel's own script in Node (`panel.js`) |
| `docs/REFERENCE.md` | Every feature and setting, as a user sees it |
| `changes/` | Changelog entries waiting for a release |

**Never read these whole.** Grep, then read the range: `main.lua` and
`raceManager.lua` (over 8,000 lines each), `docs/REFERENCE.md` (use its contents
list), `CHANGELOG.md`.

## Commands

- `python tools/tests.py pit caution`: the tests with a word in their name, while working.
- `python tools/tests.py`: all of them, before a PR. Skips a tree that already passed; `--force` reruns.
- `node --check <file>`: after editing a UI script. Only the panel's is run by a test.
- `python tools/release.py --check`: the version, if every stamp agrees.
- `python tools/parity.py before`, the refactor, then `python tools/parity.py after`: shows that nothing changed.
- Deploying, pull requests, releases and dev logs each have a skill in `.claude/skills/`.

## Traps

- **Lua allows 200 locals at the top of a file**: `raceManager.lua` has about 30
  left, `main.lua` about 60. One too many and the file does not load. Put a new
  helper on an existing table (`race.` on the server) or in a module.
- **BeamMP runs every plugin `.lua` on its own.** A module whose name sorts after
  `main` defines nothing global at file scope: its `RM_*` handlers come from `init()`.
- **The panel calls the client by name**, `raceManager.thing()`. In a module that is
  `function M.thing`, and `raceManager.lua` copies it over with `adopt(module.panel)`.
- **The panel's parts are one function and one template.** `tools/deploy.py` puts
  them back into `app.js` and `app.html` in the order those name them, so a `var`
  in one part is seen by all, and a new part needs its `@include` line.
- **Clients are not trusted.** An admin handler starts with `requireAuth`, and
  every field from a payload is checked before use.
- **An empty Lua list reaches the UI as `{}`.** Read lists through `toArray`.
- **A setting** is one line in `settings.lua` (limits, default, `config.json`). A race
  rule also needs its line in `console.lua` `SETTINGS`. Both go in `docs/REFERENCE.md`.
- **`package/` and `dist/` are built** and not in git. Only `tools/release.py`
  changes a version stamp, to a number the user names.
- **A new HUD app** also needs its line in `STAMPS` (`tools/release.py`) and in
  `locales/`.

## House rules

- Comments are short and give the trap, not the history. No em dashes anywhere.
- Code that nothing calls any more is marked as unused and kept, not deleted.
- Users see "Phoenix Race Manager" or "PhoenixRM". `RaceManager` stays in ids,
  paths and events.
- Anything a driver or admin will notice gets a `changes/<topic>.md`, never an
  edit to `CHANGELOG.md`, and its place in `docs/REFERENCE.md`.
