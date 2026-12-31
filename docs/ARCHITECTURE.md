# Architecture

How PhoenixRM is put together, and why it is split the way it is.
For using the mod, see the [README](../README.md).

[← Back to the README](../README.md)

The BeamMP server has no physics access, so the mod is split in three:

| Part | Path | Runtime | Role |
|------|------|---------|------|
| Server plugin | `server/RaceManager/main.lua` | BeamMP server (Lua 5.3, `MP.*` API) | Authoritative race state machine: grid, countdown, one shared clock, finish timestamps, broadcasts the driver table |
| Mod entry point | `scripts/raceManager/modScript.lua` | In-game (runs at mod mount) | Loads the client bridge - BeamNG **never** auto-loads GE extensions shipped in a mod zip |
| Client bridge | `lua/ge/extensions/raceManager.lua` | In-game GE Lua (LuaJIT / 5.1) | Waypoint editor, local finish-line detection (the server has no physics), the drag christmas tree and its reaction timing, relays server broadcasts to the UI. The rest is in [files beside it](#modules-inside-the-client) |
| UI app | `ui/modules/apps/RaceManager/` | In-game UI (Angular) | Race controls, live driver table, waypoint editor panel. Its source is in [parts](#parts-of-the-panel) |
| Lights app | `ui/modules/apps/RaceManagerLights/` | In-game UI (Angular, no bindings) | Start lights, flags and the drag tree in a box of their own. Draws the one light `raceManager/lights.lua` pushes on change, which also plays the start sounds. The lift meter is the one thing pushed faster, up to ten times a second while a lift is served |
| Radar app | `ui/modules/apps/RaceManagerRadar/` | In-game UI (Angular, no bindings) | The cars around this driver's car, in its frame, with outline-to-outline gaps. `raceManager/radar.lua` scans four times a second alone and pushes twenty times a second only while a car is in range |
| Tire Wear app | `ui/modules/apps/RaceManagerTires/` | In-game UI (Angular, no bindings) | This driver's tires from above: the tread and heat of each zone, grip and the next stop's set, and the figures behind them on request ([TIRE_MODEL.md](TIRE_MODEL.md)). Draws the `RaceManagerTires` push from `raceManager/tires.lua`, twice a second from the car's own extension (`lua/vehicle/extensions/raceManager/tireWear.lua`, its math in `tireThermals.lua`), loaded into this driver's car while tire wear, warm-up or brake cooling is on; asks for one with `tiresResend` as it mounts |
| Mini-Map app | `ui/modules/apps/RaceManagerMap/` | In-game UI (Angular, no bindings) | The loaded track from above with every car on it. `raceManager/trackmap.lua` scans five times a second only while the app renews a lease (a ping every two seconds) or a feed reader asks, and records a layout's map (the lap and each extra route) from an admin's driving |
| Lobby page | `ui/ui-vue/mods/PhoenixRM/` | In-game UI (Vue, BeamNG 0.39 or newer) | A full-screen page, not a HUD app: nobody has to add it. The game runs `index.js` as the mod mounts, which registers the page with its UI router; `raceManager/lobby.lua` opens it once per join, after each event, and by the panel's button or F3 (`settings/inputmaps/`, an action in `core/input/actions/raceManager.json`), and sends all it shows (`RaceManagerLobby`). If the page does not come, the welcome splash does |
| App names | `locales/translations/en-US/phoenixRM.translation.json` | In-game (game locale file) | Each HUD app's `app.json` name mapped to itself plus a trailing space. The game's Edit Layout screen shows the `directive` id for any name whose translation is missing or identical, so the space is what makes the name appear. A new or renamed app needs its line here (`tests/naming_test.lua` checks) |

Event flow: local car crosses the start/finish gate → `RM_QualiLap`/`RM_Lap`
to server → server scores it on its own clock → `RM_Update` broadcast to all
clients → UI.

`RM_Update` is the timing push, sent about three times a second while a session
runs, so anything that changes rarely does not ride it. The Garage List goes out
as `RM_Garage` when it changes and to each client that asks for state, numbered
so a late copy cannot replace a newer one.

## What the server keeps

Everything durable lives under the plugin in `Resources/Server/PhoenixRM Server/Data/`,
written as JSON on every change through one small codec in `main.lua` (the
network payloads use BeamMP's `Util.JsonEncode`; persistence gets its own strict
one so the headless tests exercise the real file format).

| File | Holds | Cleared by |
|------|-------|-----------|
| `config.json` | The server's settings, the passwords and the admin and moderator lists | Nothing |
| `Race Layout/<map>.json` | That map's saved track layouts: gates, joker route, branch gates, pit lane, props, starting grid, recorded map | Overwriting a name, or deleting the layout |
| `Derby Arena/<map>.json` | That map's saved derby arenas | Deleting an arena |
| `dragLadder.json` | The drag tournament in progress: rules, entrants, records, every round drawn so far | Clear Ladder |
| `garage.json` | Approved vehicles/setups and the enforcement switch | Clear Garage |
| `roster.json` | Saved drivers: the display names an admin has assigned | Deleting a driver |
| `cup.json` | Cup scoring rules, standings, per-round breakdown, adjustments | End Cup |
| `cups/*.json` | Each cup that was ended, as `cup.json` had it | Nothing |
| `teams.json` | Teams, and each driver's team, car number and color | Deleting a team or an entry |
| `looks.json` | Overlay looks saved on the server | Deleting a look |
| `results/*.txt` | One results file per finished session, while Save results is on for the server (`saveResultsOnServer` in `config.json`, off as shipped) | Clear Results Cache |
| `mapSwitch.json` | A map switch waiting for its restart, so the next boot can say whether it took | The next boot |
| `mapPin.json` | A map chosen in game on a panel that sets its own at each start | Choosing the panel's own map |
| `mapNames.json` | Display names for maps, by level name | Renaming each map back |
| `update/last.json` | The last in-game update: from, to, when, by whom, and the `_attic` folder holding the old files | The next update |
| `discord.json` | The Discord webhook and which results it posts | Removing the webhook |
| `prlm.json`, `prlm/` | The League Manager link file, and results waiting to go there, held until they are final (`held/`), or refused | Deleting the file unlinks the server |
| `rules.json` | The race rules in force (the Race tab), the `config.json` defaults they were written against, and the saved rulesets | Deleting a ruleset; Server defaults puts the rules back |
| `Lap Records/<map>.json` | Each driver's best lap per saved layout on that map | Clear Board, or deleting the file |
| `Lap Records/Practice/<map>.json` | Each driver's best practice lap per saved circuit on that map | Clear Board on the Practice tab, or deleting the file |
| `loops.json` | Saved event loops for every map, the one running and its event, the one Resume goes on with, and the server's own rules while an event's are in force | Deleting a loop |
| `practice.json` | The Auto practice switch, and the layout last loaded on each map, loaded again at boot while the switch is on | Clearing the track, or deleting its layout |

`roster.json` and `cup.json` are deliberately **not** under `results/`: Clear
Results Cache deletes every `.txt` it finds there, and a championship that
routine housekeeping can destroy is not persistent in any sense that matters.

## Modules inside the server plugin

Twenty-two parts of the plugin are self-contained: **Demo Derby**, **drag racing**,
**map switching**, **lap records**, **lap history**, **updates**, **Discord**, **teams and car
numbers**, **race rules and rulesets**, **saved overlay looks**, **auto
practice**, the **server console**, the **League Manager link**, **contacts
between cars**, **hits and takedowns**, **race control's contacts list**, **after
the race**, the **driver roster**, the **cup**, the
**Garage List**, the **event loop** and the **settings file**.
Each has its own state tables, its own `RM_*` event namespace and its own
broadcast channel (teams and rules excepted: see below), and none of them is
reachable from the racing state machine except through a handful of named
functions.

Each is a FILE of its own beside `main.lua`, for Lua's 200-local ceiling:
`derby.lua`, `drag.lua`, `maps.lua`, `records.lua`, `laps.lua`, `update.lua`,
`discord.lua`, `teams.lua`, `rules.lua`, `looks.lua`, `practice.lua`, `console.lua`,
`prlm.lua`, `websend.lua`, `contacts.lua`, `hits.lua`, `incidents.lua`, `review.lua`, `roster.lua`,
`cup.lua`, `garage.lua`, `loop.lua`, `bots.lua`, `config.lua` and `clock.lua`.

Parts of the race itself are files as well, one topic each: `caution.lua`,
`penalties.lua` and `results.lua` (the classification, the results file and where
it goes). They keep their state on `race` and on the drivers' records, because
the board, the results file and `review.lua` read it there.

**BeamMP also runs every `.lua` in the plugin folder on its own**, alphabetically.
A file whose name sorts after `main.lua` runs after it, so a global it defined at
file scope would replace the one `main.lua` initialised. A module therefore
defines nothing global at file scope: its `RM_*` handlers come from `init()`, which
is also handed everything it uses of `main.lua`'s. `tests/modules_test.lua` checks
both for every file. Only `derby.lua` and `drag.lua` define their handlers at file
scope, and both sort before `main.lua`.

**A contact is measured in the game and judged on the server.** Each game sends
one `RM_Contact` for each car its own car touches (`raceManager/contacts.lua`:
`map.objects[id].objectCollisions`, read every frame because a touch can last
one), and `contacts.lua` pairs the two reports on `MP.CreateTimer`'s clock, which
counts in fractions where `os.time` does not. The server says what mode it is in
with `RM_ContactLog` (`on`, `lab`, `off`) and `prmContacts` on full admins' own
`RM_Update`. The Contact Lab (`raceManager/contactlab.lua`) runs that same
detector over one admin's own cars and only drives them. The scenario ids are in
both files: the driving in one, what each should give in the other, and
`tests/contact_lab_test.lua` fails if they differ. Off, it is two comparisons a
frame and no timer.

**`hits.lua` scores a session from those contacts** and never talks to a game.
`contacts.score(true, 'hits')` at the green runs detection for it, beside the log
or without it, and each settled contact comes to `hits.contact`. The score sits on
the driver's record (`rec.hit`), so it follows a driver who drops and rejoins.
A contact is judged up to `contacts.EXPIRE` seconds after the touch, so
everything is asked *as of the touch*: `contacts.roll`, synced from
`broadcastState`, notes when a car went out and when a caution fell. A takedown
waits that long too, and is
worked out from when the car stopped (`ago` on `RM_DerbyDemolished` and
`RM_DerbyDisqualified`, `still` on `RM_Contact`), never from the elimination.

**`incidents.lua` lists a race's contacts for race control**, from the same
settled contacts and the same `contacts.roll`, and can run beside `hits.lua`:
detection stays on until neither wants it. What became of a car after a touch
comes from its own game as `aft` on the `RM_Progress` it sends anyway (in the lab,
`RM_ContactLab`), and `contacts.followed` matches it to the contact by time. A lost
place is the server's own: `assignPositions` hands `incidents.place` every car, and
a changed place is noted with its time. The list goes to signed-in admins alone, on
`RM_Incidents`, at most twice a second and only when it changed. It must never
write to a driver's record: it lists, and a person decides.

**`loop.lua` runs the event loop by watching, not by being told.** Once a second it
asks what is on (`host.where`) and goes on from there, so an admin may do anything
by hand. It presses the panel's own buttons: `auth.runAs` calls an `RM_on*` handler
as a full admin under an id no player has, as the console does. While it runs,
`race.optIn` makes everyone a spectator until they join; `satOut` on a record marks
who the loop put out, so that stopping puts back those and nobody else.

**An AI driver is a player.** On a PhoenixMP server `bots.lua` asks for them
(`MP.AddBot`), and from then on each has an id, a record and a car like anybody.
`race.isBot(pid)` excludes AI drivers from map votes, lap records and
League Manager files. Derby and drag automatically ready them when called. The PC that runs one
(`MP.GetBotDriver`) sends the reports a person's game sends, under the AI driver's
id. On BeamMP neither function exists, `M.can` is false and nothing runs.
In Automatic mode the human client sends `RM_BotLoad` from PhoenixMPBots.performance.
Server bots.lua bounds and smooths samples and adjusts quotas only when idle.
Vehicle racer.lua reports numeric observations at lap crossings. Client experience.lua
validates and saves them locally, keyed by driver, vehicle setup and course.
With server learning enabled, the bot asks for its profile on the grid via
`RM_BotMemory`. Server botmemory.lua binds it to the bot's name and the client
course/setup key. A timed lap allows one reply to `RM_BotRecord` within five
seconds. The bot timer batches writes to `Data/bot-learning-v1.json`.
The key includes the manually selected surface. Matching names get their own
history. For a new name the server combines matching profiles by median and
majority. Vehicle racer.lua scores passing attempts on its existing traffic
tick. Opponent IDs and section preferences never leave the vehicle.
Tests: capacity_test.lua, experience_test.lua, botmemory_test.lua,
racecraft_test.lua and bots_test.lua.

**`laps.lua` writes down every lap and rules on none.** `RM_onLap` decides first
and hands over what it decided; each call into the module is a `pcall`, so a fault
there costs the history and never a lap or a result. It keeps the laps by the
driver's record, so they follow a driver who comes back on another id. The panel
polls: `RM_LapsRequest` says which session it shows and how many of its laps it
holds, and `RM_Laps` carries the rest, 1,000 at a time, or no answer at all when
nothing changed. A lap's marks are bits, in both `laps.lua` and `panel/laps.js`, and
`tests/laps_test.lua` fails if they differ. A race's finishing order is taken as it
closes, and again (`places`) after a late ruling (`review.lua`), which moves the
order and never a lap.

**`review.lua` rules on a finished race through a copy of it.** `finishSession`
hands it the race before anything is banked (`open`), and what was banked after
(`filed`: the cup's rows, the lap records it set, the results file). The rulings are
a list, and the result is always the copy plus that list, worked out from the
start, which is what lets any of them be undone. To write it out, `with` refills the
same record tables and `race`'s own fields with the finished race, runs the ordinary
builders (`buildResultsText`, `cupFillRace`, the Discord and League Manager
payloads) and puts the live race back, so no builder has a second version for late
rulings. Meanwhile `race.standIn` is set and nothing may be broadcast. A builder
that starts to read a new *table* off `race` needs it named in `review.lua`'s
`TABLES`; numbers, strings and booleans are copied without being asked. The live
race is never read after the flag: its rules change, and a player who joins can take
over a leaver's id.

**One file starts other programs for the game server's own sake:
`hosttools.lua`.** It holds the process probe, the restart helper, the zip moves
and the League Manager's curl, and puts them onto `maps.lua` and `prlm.lua` when
it loads. `update.lua` and `discord.lua` start theirs through its `spawn`. The file
helpers all five share are `disk.lua`'s, which the hosted zip has. Those three are
`FULL_ONLY` in `tools/deploy.py`, and the hosted zip is the release without them,
for game hosts that refuse a plugin able to start programs. Nothing else may name
a shell call, in a comment either: `tests/hosted_test.lua` reads every other
server file for one, then runs a server on just those files with every process
call rigged to fail. `race.hosted` is `hosttools.lua` not being there; `update.lua`
and `discord.lua` are then not loaded, even if a full install left them behind. The hosted zip's `README.txt` is
also a lock: updaters from before it refuse a path they do not know, and later
ones refuse a release with no `update.lua`.

**PhoenixMP is another project, in a repository of its own.** The two share no code.
They meet in two places: the functions and events in PhoenixMP's `docs/PLUGINS.md`,
which PRM looks for and does without when they are not there (`MP.AddBot`,
`MP.WebSend`, `MP.IsPlayerAdmin` and so on), and the layout of the zip that
`python tools/deploy.py --phoenixmp` builds. PRM looks for functions, not for the
server's name, so one version runs on both. That zip is not in PRM's releases yet.

**The server console is the Admin tab's handlers, called as the console.**
`console.lua` runs the same `RM_on*` handlers the panel's events reach, as
`auth.CONSOLE`, an id that passes the admin check only while a console command is
running. What those handlers would send to that id is collected and printed. So a
check added to a handler covers both, and a rule added to `settings.lua`'s `RULES`
fails `tests/console_test.lua` until it has a name in `SETTINGS`.
**`onConsoleInput` returns a value only on BeamMP 3.9.3 or newer**: before that, a
value returned from a Lua state with an event timer can crash the server.

**Every setting is one line in `settings.lua`**: its key, what it may be, its
limits and what it ships as. `main.lua` builds `CFG` from it and starts `race` on
it; `config.lua` reads and writes `config.json` with it; `rules.lua` keeps the
`RULES` half over a restart and in rulesets. It holds no state, so a hot reload of
`main.lua` reads it again.

**`main.lua` does not start without** `settings.lua`, `config.lua`, `clock.lua`,
`caution.lua`, `penalties.lua`, `garage.lua`, `results.lua`, `roster.lua`, `cup.lua`,
`derby.lua` and `drag.lua`. The rest go through a `pcall`: without the file, the
console says what is off and the race still runs.

**A tick is not a length of time.** BeamMP starts an event timer again from when it
noticed it was due, so a 100 ms one fires about every 110. `RM_Tick`, `RM_DerbyTick`
and `RM_DragTick` each ask a `clock.lua` clock how long it really was, on
`MP.CreateTimer`, and move everything they time by that one step. `start()` belongs
wherever that time goes to 0. A test whose fake `MP` has no `CreateTimer`, or one
that stands still, gets the fixed step on every call.

**Race rules are found changed, not reported.** They live in `race`, set by a
dozen handlers, and every one of those ends in `broadcastState`, which calls
`race.rulesSync` first: the live rules against what `rules.json` last got, a
write on a difference. So the automatic switch-offs (the joker on a track with
no route, the pace lap on a sprint, Reset ending the heats) are kept too, and a
rule added later needs no call of its own, only a line in `settings.lua`'s `RULES`.
`onInit` restores the file right after `applyConfigToRace`, before anything
broadcasts, except for each rule whose `config.json` value has changed since
the file was written: a hand edit there is newer than the file. The saved names
ride `RM_Update` on admins' own sends and the one broadcast after a change, like
teams. **A test that expects config.json's rules removes `rules.json` before it
boots**: the suite shares one Data folder, and the last test's rules would
otherwise be restored.

**Map switching is instant when the map is already loaded, and a restart
otherwise.** BeamMP hands each joiner the map in its settings, and `MP.Set`
changes that in the running server (`MP.Get` reads it back, 3.6+); but it lists
and hashes `Resources/Client` only at startup, and on `reloadmods` from 3.9.0. That
list is `Resources/Client/mods.json`, which `maps.lua` reads, with the size checked
against the zip on disk. Before 3.9 it keeps what the process started with (`boot()`: the map and the zips in `Resources/Client`,
taken once and kept on the module across hot reloads). A stock level or one of
those zips is `MP.Set`, verified, then a kick, with `host.mapChanged` clearing
the old map's track and arena. Anything else moves zips between `custom_maps/`
and `Resources/Client/` (the Management Tool's layout), rewrites only the `Map`
value in `ServerConfig.toml`, and restarts by whichever means is available: the
Management Tool's config watch, a detached helper that waits for this process to
exit and starts it again, or `exit()` for a service manager or a game panel's
crash restart. A game panel rewrites `Map` at every start, so a map chosen in
game is pinned (`Data/mapPin.json`, against the map the process started on) and
set again at the next start only if the panel put that one back. See [Switching
maps](REFERENCE.md#switching-maps).

**Hot reload runs onInit again in the same Lua state**, whenever a plugin file
changes on a running server: required modules stay cached, and BeamMP does not
de-duplicate timers. Every timer is cancelled before it is created, or guarded
by its module's `ticking` flag.

**Updates restart the server the same way**, through `maps.lua`'s helper, its
`exit()` or the Management Tool's config watch. The release comes from GitHub, or
from an admin's PC: `upload.lua` on the client sends it in numbered base64
pieces on `RM_UpdateUpload`, paced and windowed against the server's count on
`prmUpdate`, and it joins the same check and swap held in memory until Install.
Three choices in `update.lua` are load-bearing:

- **Downloads run in a process of their own** (curl, or wget on Linux) that
  leaves a `.done` file holding its exit code, polled once a second, so the Lua
  state never waits on the network. On Windows it is started through
  `Start-Process`, which hands it none of the server's sockets.
- **The zip is read in plain Lua**: SHA-256 against the digest GitHub lists,
  CRC-32 per entry and inflate, about a second for a release, because many Linux
  hosts have no `unzip`. It installs only `Client/PhoenixRM Client.zip` and top-level
  `Server/PhoenixRM Server/*.lua` (and the LICENSE beside them), and refuses a release with any other path rather
  than install half of one. The package workflow fails a release that has one.
- **Its state rides each admin's own `RM_Update`** (`prmUpdate`, from
  `broadcastState(pid)`), not an event of its own. A client binds its server
  events once per game session, so an event added in a new release would not
  reach an admin who rejoined after updating without restarting the game.

**The installers apply the same rules from outside the game.**
`installer/windows` is a C# 5 WinForms program built with the compiler that is
part of .NET Framework 4.x, so building it and running it need nothing
installed; the release zip is embedded in the exe. `installer/linux` is a bash
script with the package appended as a base64 tarball, because tar and base64
are on every Linux and unzip is not. Each has a test (`test.ps1`, `test.sh`)
that the package workflow runs against scratch server folders before anything
is published.

**Discord is an add-on: nothing depends on it.** `main.lua` loads it with
`pcall` and every call site checks `race.discordPost` first, so a missing or
broken `discord.lua` costs the posts and nothing else. It is a consumer of
results too: `finishSession`, `finishDerby` and the drag ladder's
`finishTournament` each hand it one snapshot as the session closes, with the
results text itself (the server may keep no file of it), and the
post is sent from its own 1 second tick by curl in a process of its own, the
way `update.lua` downloads. Two rules hold it together: the webhook URL never
leaves the server (the panel gets the last digits of its id, and curl reads it
from a config file, not its command line), and only a URL rebuilt from checked
parts is stored, so nothing an admin types reaches a shell.

**The broadcast feed is the client's, so it works on any host.** Overlay
software wants the race pushed to it live, and the server has no way to push
anything: no HTTP client, and the one way out (curl in a process of its own) is
what got a server cut off on a rented host (`onlineFeatures`). But every client
already holds the race: `RM_Update` arrives about three times a second while a
session runs. So `lua/ge/extensions/raceManager/feed.lua` serves it on the
streamer's own PC with LuaSocket (the library BeamMP's own client mod talks to
its launcher with), non-blocking and polled from `onUpdate`: one comparison a
frame while it is off. Five rules hold it together:

- **A schema, not the wire format.** The document is rebuilt from `RM_Update`
  through fixed key lists (`SESSION_KEYS`, `DRIVER_KEYS`...) by the module's own
  encoder (fixed key order, explicit `null`, `[]` for an empty list). Nothing off
  those lists leaves the game, so an admin's targeted fields never do.
  `tests/feed_test.lua` checks that and that REFERENCE names every key;
  `tests/ui_bindings_test.lua` checks every row field it reads is on the wire.
- **No new event.** What the feed needed from the server (`lastLap`,
  `lastLapOn`, `pitStops`) rides `DRIVER_WIRE_FIELDS`, for the same bind-once
  reason as update state.
- **The derby and the ladder ride their own sends.** `derby.lua` and `drag.lua`
  hand each `RM_DerbyUpdate`, `RM_DragUpdate` and tree change to the feed
  through host hooks; `feedmodes.lua` builds the `derby` and `drag` sections on
  key lists of their own. A pass-only drag send is merged onto the last whole
  one, as the panel does. `show` mirrors the spectator board's rule
  (`derbyOnBoard`, `dragOnBoard`) while one is live, so overlay and board
  switch together. The
  board builds its bracket once per drag send (`buildBoardDrag`), not in the
  template.
- **Events are differences.** A lap, the joker, a pit stop, a flag: found by
  comparing consecutive snapshots, each on its own field, so one that lands
  between two broadcasts is still caught. None from the first snapshot.
- **The track map has its own frames.** Positions change every frame, so they
  never touch the state document: `event: track` and `event: cars` go only to a
  reader that opened `/stream?map=1`, and `/track.json` and `/cars.json` are
  separate documents. The scan runs only while one of those asks for it.
- **Its port outlives nothing.** The listener sits in a `_G` slot a reloaded
  copy closes before binding, `onExtensionUnloaded` closes it, and BeamMP
  unloads the mod on leaving a server. `reuseaddr` is never set on Windows,
  where it lets two programs share a port.

**A recorded track map never re-applies a track.** The map is stored on the
layout (`outline`, the lap as flat x, y pairs, `pace`, the speed it was driven at in even steps, and `paths`, the pit lane, joker
and branches) and rides `RM_ApplyLayout` and the layout list. Recording one for the loaded track sends it once on `RM_Update`
(`trackOutline`, the teams' dirty-flag pattern), and the client's apply guard
treats a layout that differs only by its outline as the same track, or a map
recorded mid-race would reset every lap in progress.

**Teams ride the race, they do not have a channel.** A driver row carries
`team` and `number` (both nil when unset, so a league with no teams sends no
extra bytes); `teams.lua` stamps them through `race.teamOf`, memoized on the
record by the list's revision, the alias and the name, so a settled broadcast
allocates nothing and a rename is seen at once. The team LIST rides `RM_Update`
too, on every targeted send and on the one broadcast after a change (a dirty
flag), never on the 3 Hz ticks; an admin's targeted send also carries every
entry. No new server-to-client event, for the bind-once reason.

**The overlay's look is the one thing the feed writes.** It is the streamer's,
kept in their user folder (`feedstyle.lua`: one spec drives the checks, the
defaults and the key order), so it needs no server either. A write takes the
style key (made at start, kept in `feed.json`, carried to the browser in the
link's fragment), a matching `Origin` when a browser sends one, one writer at a
time, a `Content-Length` under a cap, and a body read across polls with a
stall timeout; ten wrong keys shut writes for a minute. The OPTIONS answer still
allows GET only, so another site's page cannot even ask. A change goes out as
`event: style` in each reader's own slot (`styleNext`), drained before state
frames, so a busy race never overwrites it; a reader that polls sees `styleSeq`
move. The overlay page and the style page each check every value again, and
draw text with `textContent` only.

**Race control is the one write that reaches the race, and it never carries
code.** `/control` (off as shipped, admins' panel only) takes its own key, not
the style key, through the same Origin check and lockout. A POST names an
action on `Ctl.ACTIONS`, and the feed calls the extension function the panel's
own button calls (`feed.init` hands it `M`), so the server sees this game's
login through the existing `RM_*` events and nothing new. Each action lists its
arguments by kind (a player id, a whole number in a range, a mode on a list, a
short reason, a layout on the list `RM_Layouts` last gave this game), checked
before the call. `/control.json` gives the page what decides its buttons, and
while the game is logged in the drivers' race control fields and the rules
between sessions; the board comes from the public feed.
`tests/race_control_test.lua` pins what it refuses.

**Lap records are a consumer of results, like the cup.** `finishSession` calls
them once per session through `race.recordsSession`, after the joker ruling.
The file on disk is the board: every read opens it and every write reads it
first, so a hand edit is never overwritten by a copy held in memory. Practice
times are the exception to once per session: the client sends each practice
lap on an unedited saved circuit (`RM_PracticeLap`), and only a personal best
writes the practice file.

**Drag racing reads two things from the racing state and writes neither**:
`race.startPositions`, which is where the lanes are, and `race.slotCount`,
which is how it knows the loaded layout has a finish line. Both are properties
of the loaded TRACK rather than of a session. That is the whole reuse: a drag
strip is a point-to-point layout, its start positions are the lanes and its
last gate is the finish, so there is no second track editor and no second
layout store. Three names cross back the other way, and all three hang off
`race` rather than taking a local: `dragUnderWay`, `dragEntryChanged`,
`dragWarm`.

**Where the timing happens is split differently from everywhere else.** A
reaction time is decided in the third decimal place, so the christmas tree runs
on each CLIENT against its own clock -- the server sends the shape of the tree
and every client measures its own launch against its own green. A tree driven
from server ticks would measure the network. The server still owns the bracket,
the ranking and the result.

The cup is a **consumer of results**. It is entered from three places, the ends
of `finishSession`, of a derby and of a drag tournament, and reads the same
classification the results file is built from. Nothing cup-shaped runs while
cars are on track, which `tests/stress_test.lua` asserts by counting messages
rather than by timing.

Client and server obey **different rules**:

- **Client (BeamNG.drive)**: mods are zips mounted into the virtual
  filesystem. A UI app requires all four files (`app.js`, `app.html`,
  `app.json`, `app.png`) or it won't appear in the app selector, and GE
  extensions only load if `scripts/<name>/modScript.lua` loads them.
  Events use `AddEventHandler(name, fn)` / `TriggerServerEvent(name, str)`.
- **Server (BeamMP)**: Lua 5.3, no game/physics access. Handlers must be
  **global** functions registered by name string via
  `MP.RegisterEvent(event, "fnName")`; broadcast with
  `MP.TriggerClientEvent(-1, event, jsonString)`.

## Modules inside the client

`raceManager.lua` is the driving: gates and laps, the grid, ghosts, resets, and
the server's broadcasts. Beside it, in `raceManager/`, one topic each:

| Files | What |
|---|---|
| `commands.lua` | What the panel sends the server. It checks the shape of a value and sends it on |
| `editor.lua`, `startgrid.lua`, `placemode.lua` | The track editor: the gates, the grid's slots, and moving either with the mouse |
| `pitstop.lua`, `pitlane.lua` | The stalls, a stop, its services and no refuel on reset; the lane and the speed limiter |
| `garage.lua` | The exact car, read and declared for the Garage List |
| `results.lua` | An admin's copies of the results on their own PC |
| `render.lua`, `props.lua` | What is drawn on the track, and the props placed on it |
| `derby.lua`, `drag.lua`, `tires.lua`, `draft.lua`, `contacts.lua`, `contactlab.lua` | A feature each, or its client half |
| `limits.lua` | Track limits. `lua/vehicle/extensions/raceManager/trackLimits.lua`, loaded into this driver's own car while the rule is on, says when every tire is off the pavement and when one is back; this times it, judges it and sends `RM_TrackLimit`, which `penalties.lua` rules on |
| `lights.lua`, `radar.lua`, `trackmap.lua`, `splash.lua` | What the small HUD apps show |
| `lobby.lua`, `lobbyinfo.lua`, `lobbysetup.lua`, `lobbycars.lua` | The lobby page: when it opens and comes back, an admin's start buttons, and what happens when it cannot open; the wording of the rules and the results on it; an admin's Race setup. The server sends that page every rule, its limits and the console's words for it (`RM_RuleSheet`, from `rules.lua`), then only what changes, and only to whoever has it open. A new rule shows by itself: `lobbysetup.lua` is where it gets a better name, or is hidden while another is off. `lobbycars.lua` opens the game's vehicle selector, with its filter wrapped while the Garage List is enforced and put back when it closes |
| `feed.lua`, `feedmodes.lua`, `feedstyle.lua`, `feedprlm.lua` | The broadcast feed |
| `maps.lua`, `records.lua`, `laps.lua`, `stock.lua`, `share.lua`, `upload.lua` | The panel's lists and files |
| `bots.lua`, `racingline.lua` | AI drivers this PC runs: their grid slots, laps, stops and orders, and the line they drive |

The driving itself is in the car: `lua/vehicle/extensions/raceManager/racer.lua` steers
by the line it is given, learns the car's grip as it goes, and looks at the cars around
it. `bots.lua` tells it the line, the speed limit and when to go, several times a second
at most.

**State that several files read stays in `raceManager.lua`** (`track`, `session`,
`pit`, `branch`, `nudge`, `edit`) and is handed over once, by reference, through
the module's `init()`. A module never keeps a field of one of those that is
reassigned (`track.route`): it reads it through the table. A plain local that is
reassigned (`localTime`, `isBystander`) goes over as a function.

**What the panel calls has to be on the extension.** `commands.lua`, `garage.lua`,
`results.lua`, `pitstop.lua`, `pitlane.lua` and the three editor files put those
functions on a table of their own, `panel`, and `adopt()` copies all of it. The
older modules are copied by a list of names. The editor's actions are then
wrapped, all at once, to refuse while a session is running (`editor.lua`'s
`closeInSession`), so a module calls another's action through the extension and
never past that check.

`tests/client_modules_test.lua` fails if a module is not handed something its
`init()` reads, defines a global, or has a function over LuaJIT's 60 captured
locals.

## Parts of the panel

The game loads one script and one template for a HUD app, so the panel ships as
one `app.js` and one `app.html`. In the repo those two are outlines: each
`@include panel/<part>` line stands for that file, and `tools/deploy.py` puts the
text in its place as it builds the client zip. Nothing is wrapped or renamed on the
way. The script's parts are slices of one controller function, so they share its
variables and run in the order `app.js` names them; the styles cascade in the order
`app.html` names them. The tests read the joined files (`tests/lib/ui.lua`,
`tests/lib/panel.js`), and `tests/wiring_test.lua` fails if a part is left out.

A topic has the same name in each language where it has a file of its own
(`cup.js`, `cup.html`, `cup.css`). The ones a name does not explain:

| Parts | What |
|---|---|
| `state.js`, `update.js` | What the server's state is before it arrives, and reading `RaceManagerUpdate` into it |
| `names.js` | Display names, the panel's build stamp |
| `board.js`, `gaps.js`, `boards.html` | The live tables: who is where, and the time between them |
| `notices.js`, `banners.html` | The notice queue and the flag band; also the login's answer and the lists as they arrive |
| `session.js`, `racecontrol.html` | Logging in, the session buttons, the ready check; race control's strips |
| `raceview.*` | An admin at the wheel: when they get the drivers' view, and its one row of race control |
| `penalties.js`, `caution.js`, `racestart.js`, `pits.js`, `hits.js`, `length.js` | The Race tab's rules, in `race_*.html`. `length.js` also has its folding groups |
| `review.js` | Rulings after the race and drivers' reports |
| `loop.*`, `loopbar.html` | The event loop's admin tab, and the bar with JOIN that every driver sees |
| `derbydrag.js`, `derby.js`, `arena.js`, `drag.js` | What the panel holds for a derby and a drag event, the derby's broadcasts, its arena editor, the drag ladder |
| `gates.js`, `editor.js`, `track*.html` | The track editor: the gate list, and its buttons |
| `preview.js` | The layout drawing, and Record Map |
| `online.js`, `admin_online.html` | Updates, Discord, the League Manager |
| `hud.js` | The panel's size, fading, folding away; also `loadPref` and `savePref` |
