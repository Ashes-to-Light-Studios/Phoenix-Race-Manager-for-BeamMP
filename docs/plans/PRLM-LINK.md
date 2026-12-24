# Plan: PRM results into the League Manager, and the studio's other projects

Status: **planning**. Nothing here is built. This is the PRM half; the League
Manager (PRLM, phoenixrlm.com) keeps the other half in its own repository.

Two asks:

1. From an admin: a place, on the PRLM dashboard, on phoenixracemanager.com or
   both, for **Ashes to Light Studios' other projects and partners**.
2. **PRM posting results (and more) to PRLM by itself**, so a league night
   raced in BeamMP lands in the league's standings without anyone retyping it.

---

## 1. The studio's other projects

PRLM gets a public **Ashes to Light Studios** page (`phoenixrlm.com/studio`)
with every project and partner, and a public JSON list of them
(`/api/studio`). PRM's side is small:

- **phoenixracemanager.com** (`site/index.html`): a "More from Ashes to Light
  Studios" strip above the footer: a card each for the League Manager, the
  Sim Racing Multiplayer Career Mode and the Prodigy Racing Association,
  written into the page, and **All our projects →** linking to the studio page.
  Written in, not fetched: the page must load with PRLM down, and it already
  makes one runtime fetch (the release version) that it can do without.
- **Footer**: "An Ashes to Light Studios project", linking to the studio page.
- **README**: one line under the intro pointing at the League Manager and the
  studio page.
- **In game (optional)**: an **About** line on the Admin tab with the same
  link. Low priority: the game cannot open a browser for us, so it would be a
  link to copy.

---

## 2. Results into PRLM

### What we already have

| Fact | Why it matters |
|---|---|
| The BeamMP server has **no HTTP client**. `discord.lua` posts by spawning curl, and only with `onlineFeatures` on | Server push is possible, and already has a tested pattern to copy |
| `onlineFeatures` is **off as shipped**: some game hosts cut a server off the internet when it goes online by itself | Server push only ever reaches **self-hosted** servers. Most leagues rent |
| Every admin's game already gets a **copy of each results file** over BeamMP's own connection ("On admins' PCs") | The results are on a PC with a browser, whatever the host |
| The **broadcast feed** serves pages from the admin's game on `127.0.0.1:8128` | A page there can post to phoenixrlm.com from the browser: **no server network at all** |
| PRM knows each driver's **BeamMP account id** (`auth.accountOf`) | Exact driver matching in PRLM, not just names |
| PRM's race table (Pos, Start, Driver, Best Lap, Laps Led, Laps, Race Time) | **Already pastes into PRLM's Smart Import**: every column maps (tested). DNF and DSQ rows come through as finishers, and the award lines under the table as two empty rows: fixes on PRLM's side |
| PRM's derby, drag ladder and heats | PRLM already has Demo Derby mode, Bracket Racing and heat/consolation/feature sessions to receive them |

And one rule from PRLM: **an import never writes results by itself.** It fills
the results grid; staff review it and press Save, so points are worked out in
one place. Everything below delivers results to PRLM for review, never
straight into the standings (see Phase 4 for the one opt-in exception).

### The routes, from least to most

| Phase | Route | Rented hosts | Network | PRM work |
|---|---|---|---|---|
| 0 | Paste the table into Smart Import | yes | none | none (PRLM fixes the DNF and award rows) |
| 1 | **Drop the results file** into PRLM: a JSON file PRM writes beside the `.txt` | yes | none | small |
| 2 | **Server sends it** to the league's PRLM inbox | self-hosted only | server, curl | medium |
| 3 | **Browser bridge**: the admin's feed page sends it | yes | admin's browser | medium |
| 4 | **Two-way**: PRM loads tonight's race from PRLM | 2 or 3 | as 2 or 3 | large |
| 5 | Lap records, practice, incidents, "live now" (every lap is in, see the format) | as 2 or 3 | as 2 or 3 | per item |

Recommended order: 1, then 2 and 3 together (they share the key and the
inbox), then 4. Phase 1 is the foundation: the same JSON is what 2 to 5 send.

### Phase 1: `results_<date>_<time>.json` beside the text file

`resultsOut.save` writes the `.txt` today; it writes a `.json` with the same
name beside it, wherever Save results puts the text (server, admins' PCs), and
`discord.lua` can attach it too. A restart adds its rerun to the same JSON as a
second race session, as the text file does.

- One builder (`resultsJson`) reads the same classification the text is built
  from, so the two cannot disagree. Times in whole milliseconds, never
  formatted.
- The admin's copy has a 60 KB cap, and PRLM refuses a file over 256 KB. The three
  per-lap lists are left out of a copy they would push over, and the file says so
  (`"laps_trimmed": true`).
- Tests: a race, a quali, a restart, a heat night, a derby and a drag ladder
  each give a file that parses and matches the text.

### The format: `prm-results/1`

Public and versioned, so anyone can read it (another league site, a stats
bot), and PRLM can tell a newer PRM from an older one. Within major version 1,
fields are only ever **added**; a reader ignores what it does not know. A change
that breaks that is `prm-results/2`, which PRLM refuses with a message saying to
update.

```json
{
  "schema": "prm-results/1",
  "generator": { "name": "Phoenix Race Manager", "version": "0.35.0" },
  "server": { "name": "Phoenix Thursday Night" },
  "map": "west_coast_usa",
  "layout": { "name": "Infield", "point_to_point": false },
  "started_at": "2026-12-11T01:02:03Z",
  "ended_at": "2026-12-11T01:30:44Z",
  "prlm_race_id": null,
  "sessions": [
    {
      "kind": "race",
      "name": "Feature",
      "class": "GT",
      "distance": { "laps": 12 },
      "ended": "all drivers finished",
      "restart": false,
      "rows": [
        {
          "pos": 1, "status": "finished", "reason": null,
          "start": 3,
          "driver": { "name": "Cara", "beammp_id": "123456" },
          "number": "7", "team": "Ember Racing",
          "car": { "model": "sunburst2", "config": "race" },
          "laps": 12, "laps_led": 5,
          "best_lap_ms": 90000, "race_time_ms": 1101200, "laps_down": 0,
          "penalty_ms": 0, "resets": { "used": 1, "allowed": 3, "blocked": 0 },
          "joker": { "taken": 1, "due": 1 },
          "lap_times_ms": [95210, 90000, 90450],
          "lap_marks": ["s", "", ""],
          "lap_places": [2, 1, 1],
          "clean_laps": 2, "avg_lap_ms": 90225
        }
      ],
      "awards": { "halfway_leader": "Alice", "hard_charger": "Cara" }
    }
  ],
  "records": [
    { "driver": { "name": "Cara", "beammp_id": "123456" }, "lap_ms": 90000,
      "car": "sunburst2", "session": "race" }
  ]
}
```

- `kind`: `qualifying`, `race`, `heat`, `consolation`, `feature` (PRLM's own
  session types, so no translation table), plus `derby` and `drag`, which PRLM
  stores as a race in a Demo Derby or Bracket Racing series.
- **Every lap**: `lap_times_ms`, `lap_marks` and `lap_places` have one entry per
  lap, in order (no `lap_places` in qualifying). A lap that set no lap time has
  the server's own measure of it, and one that was given, not driven, has `0`.
  `lap_marks` is the letters in [Lap history](../REFERENCE.md#lap-history), `""` for
  a clean lap. `clean_laps`, `avg_lap_ms` and `spread_ms` are of the clean laps;
  the last two are left out when there are too few to work them out. A driver with
  no lap has none of these.
- `status`: `finished`, `dnf`, `dsq`, `dns`. The text file's reason
  ("Disconnected (was P3)") goes in `reason`.
- `derby` sessions add `eliminated_order` and how each car went out. PRLM's
  derby scoring wants **takedowns** (who wrecked whom). A derby that scored hits
  sends them: `takedowns` on each row, and a session list of
  `{ driver, victim, at_ms, how }`, `how` being `demolished` or `out of bounds`.
  See **Contacts** below.
- A session that scored hits adds `hits`, `hit_points` and, with the door foul
  on, `door_fouls` to each row, and `awards.most_lethal` (derby) or
  `awards.best_wrecker` (race). `decided_on: "points"` marks a derby won on
  points: `result` is then still `winner` for the first row, which may have an
  `out_at_ms`. None of these fields is there when hits were not scored.
- `contacts` (once Contacts exists): per session, each contact's time, lap,
  place on the track, the two drivers, how hard, and whether both games saw
  it; per row, a contact count.
- `drag` sessions add the ladder: rounds, pairs, each pass's reaction and ET,
  and the bracket size, which PRLM's Bracket Racing grid lays itself out from.
- `provisional: true` marks a race whose results race control can still change.
  Only the copy beside the server's `.txt` ever says it: a race is not sent, nor
  handed to an admin's PC, until its results are final. `corrected` is the number of
  the correction, on a race ruled on after it was sent. Its `name` ends in
  "(corrected)", because every send is an entry of its own in the inbox. Both are
  left out otherwise.
- **No IP addresses, ever.** `beammp_id` is the only identifier; a guest has
  none and is matched by name.

### Phase 2: the server sends it (`prlm.lua`)

A module built the way `discord.lua` is, and loaded the same way (`pcall`,
nothing global at file scope):

- **Per league, invisible until linked** (decided). The link is a **file**,
  `Data/prlm.json`, that PRLM's League Setup hands out (`prlm-link/1`: site,
  league id and name, the server's label, the key). No file, no row, no JSON,
  no network: a league that does not use PRLM sees nothing. There is nothing to
  paste on the panel. The key is a secret under the same rules as the webhook
  URL: never sent to a client, never printed, read by curl from a config file,
  not its command line.
- **Admin tab row "League Manager"**, only on a linked server: the league's
  name, **Test** (PRLM answers with the league's name; admin tier, online
  servers only), the last send, **Retry** (either tier), and files PRLM refused
  for good (kept in `Data/prlm/refused` for Smart Import).
- **Its own curl runner** in `prlm.lua`, built like `discord.lua`'s and behind
  the same `onlineFeatures` check. (Built that way rather than a shared
  `net.lua`, so Discord's code is untouched.)
- **An outbox on disk** (`Data/prlm/outbox/`), not just memory: a restart, or
  PRLM being down for an evening, must not lose a race. Sent one at a time from
  the tick; kept until PRLM answers 2xx, or 7 days.
- What PRLM answers (`201` with a link to the review page) goes to the admins in
  chat: "Results sent to Phoenix League: review them at ...".

### Phase 3: the browser bridge (rented hosts)

The admin's game already has every results file (Phase 1 JSON included) and
serves the feed. A **League Manager** page beside the race control page:

- `http://127.0.0.1:8128/prlm`, read only (the results JSON on this PC, which
  every driver already saw). The Feed panel shows its link only while the
  server is linked and does not go online by itself.
- Lists the results files on this PC, newest first, each with **Send** and what
  PRLM answered. **Send new results automatically** while the page is open
  (only results that arrive after it is turned on).
- The admin drops the **same link file** into the page once; it is kept in that
  browser's storage for the page, never in the game or on the server. The page
  posts straight to the League Manager; PRLM allows `/api/v1/prm/*` from
  `127.0.0.1`, `localhost` and private-network origins.
- Nothing on the server changes and nothing goes online from it, so it is safe
  on every host.

### Phase 4: tonight's race from PRLM

**Built, first part:** **Load tonight's race** (admin row, and the League
Manager page for rented servers) reads `GET /api/v1/prm/tonight` and tags
results with the race's id for 18 hours; PRLM files them with the race chosen
and, where the league turned it on, saves the ones that need nobody. **Not
yet:** applying the track, distance and entry list (numbers, classes, teams,
car locks) as PRM settings; the answer already carries the entry list.

**Load from League Manager** on the Admin tab (server route, or a button on the
bridge page that hands the answer to the game): PRLM's next scheduled race for
that league, applied as settings the admin can still change:

- Track (if a saved layout matches), laps or minutes, qualifying.
- **Entry list**: car numbers, classes, teams, and the grid order or pins if
  the league sets them; car locking from each entry's selected car in PRLM.
- The race's PRLM id, so the results go back pre-attached to that race.

With that, PRLM can offer **Save automatically when every driver matched** (off
by default, a league setting). Still in the audit log and undoable from the
race page.

### Phase 5: beyond results (pick per league demand)

- **Lap records** to PRLM's Track Records (layout matched to a PRLM track once).
- **Practice boards** as a PRLM Time Trial session.
- **Every lap time**, for lap charts PRLM does not have yet (its Time Trials
  already list each driver's laps).
- **Steward data** (black flags, disqualifications, passed-under-caution,
  resets) as draft incident reports in PRLM's steward queue.
- **"Live now"** on PRLM's schedule from a heartbeat while a session runs (self-
  hosted only: a heartbeat is the server going online every minute).

### Contacts between cars

Likely possible, not proven, so it starts with a **spike**. It is PRM work
first and useful on its own (a stewards' list in race control), with or without
PRLM.

**Why it may work.** In BeamMP every game runs full physics for every car it
can see, so when two cars touch, both drivers' games simulate the hit. A car's
vehicle Lua can tell which other objects it is touching (BeamNG's own traffic
and police AI use this to notice crashes), and PRM already reads
`beamstate.damage` there for pit stops, so a damage jump at the same moment says
how hard. Each game reports only **its own car's** contacts, so nothing is
counted twice per game.

**Why it is hard.**

- **Lag makes phantom hits.** A remote car's position is corrected a few times
  a second; on one screen it can clip a car it never touched on the other.
  So the server **pairs reports**: A says it touched B and B says it touched A
  within a second or so is a **confirmed** contact. One-sided reports are kept
  as **unconfirmed** and never counted against anyone.
- **Fault is a guess.** Who hit whom comes from geometry and PRM's track
  progress: the car behind, closing faster, nose into the other's side or rear,
  is the **likely** cause. Shown as "likely", for stewards to decide. Never a
  penalty by itself.
- **Ghosted cars cannot collide** (qualifying, resets, pits, finished cars), so
  nothing is reported for them; walls and props are not contacts between
  drivers.
- **Traffic**: one small message per contact, throttled per car (a long
  door-to-door rub is one contact, not sixty).

**What it gives.**

- In race control: a **Contacts** list (lap, place, the two drivers, how hard,
  confirmed or not) with **Watch** for each, and the count beside each driver.
- In the results: a contact count per driver, filling PRLM's **Inc** column.
- In a Demo Derby: **takedowns**, credited to the last car to make a confirmed
  hit on a car in the few seconds before it stopped for good, or left the arena.
  That fills PRLM's Takedowns column and Most Lethal bonus.
- In PRLM: each confirmed contact as a **draft incident** for the stewards.

**Phase 1 is built**: detection, who hit whom, how hard, and a way to test it
alone (`server/RaceManager/contacts.lua`, the game side in
`raceManager/contacts.lua` and `contactlab.lua`; *Contacts between cars (test
build)* in the reference). It reads the game map's per-car collision list
(`map.objects[id].objectCollisions`) and damage. Both work in a BeamMP session
on 0.41: one player's lab run passed all six scenarios (2026-12-23). A game that
lacks them reports *unsupported* and falls back to outlines and damage.

**Phase 2 is built**, all of it off by default: hits and takedowns in a derby, a
hit score beside a race, the awards, a derby won on points and hit points in the
cup (`server/RaceManager/hits.lua`; *Hits and takedowns* in the reference). It
has run in the headless tests only. Every scored session prints how many contacts
both games saw, which is what a session with two or more players has to show:
under about 80%, the scores are not to be trusted.

**Phase 3 is built**, off by default: the **Contacts** list in race control, with
the likely cause, what became of the cars and **Watch**
(`server/RaceManager/incidents.lua`; *Contacts and incidents* in the reference). It
has run in the headless tests only, and was built before the session with other
players, so its thresholds are guesses until that session. Not built: the count
beside each driver, the Inc column, and draft incidents in PRLM.

Next: that session.

**The spike.** Two or three games on a BeamMP server with a test build that only
logs: does each game see its own contacts with remote cars, how often do the
two sides agree, and how many phantoms does a laggy connection make? If
agreement is poor, Contacts stays a stewards' hint in race control and never
reaches results.

### Things that can go wrong

| Risk | Plan |
|---|---|
| A game host cuts the server off | Phases 1 and 3 never use the server's network; 2 stays behind `onlineFeatures` |
| Fake or wrong results | Everything lands in a review inbox; keys are per server and revocable; PRLM rate-limits and size-caps |
| PRLM cannot tell which race it was | Staff pick it, with a suggestion by date, track and series; Phase 4 attaches it up front |
| Names do not match | PRLM's per-game names and aliases, then the BeamMP id, which PRLM remembers once staff match a name |
| A restart, heats, classes | Sessions are explicit in the JSON; a restart is marked, so only the rerun scores |
| Old PRM, new PRLM (or the reverse) | `schema` major version; additive fields only within it |
| Double Discord posts | When linked, PRLM's own post-race highlights can replace PRM's Discord post; the Discord row says so |

### Decided

- Every studio project is on the studio page and the download page's strip.
- The League Manager link is **free**.
- **Auto-save** in PRLM is a league option, off until turned on.
- **Contacts**: worth a spike before any promise.
- **Per league**: only a server with a league's link file shows or does
  anything; PRLM offers link files only to leagues that race BeamNG.

### Open questions for the admins

1. A tagline and logo per project, and any partners.
