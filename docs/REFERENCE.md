# Phoenix Race Manager (PRM) - full reference

Every feature in detail: the complete race-night walkthrough, league
regulations, the Demo Derby, drag racing, and how live positions are
worked out.
The [README](../README.md) has the short version.

[← Back to the README](../README.md)

## Contents

- [Track layouts (persistent, per-map)](#track-layouts-persistent-per-map)
- [Tutorial: running a race night](#tutorial-running-a-race-night)
  - [Step 1 - Open the app](#step-1---open-the-app)
  - [Two tiers: admin and moderator](#two-tiers-admin-and-moderator)
  - [Signed in by BeamMP account](#signed-in-by-beammp-account)
  - [Step 2 - Build a track](#step-2---build-a-track)
  - [Step 3 - Save it as a layout (so it survives the night)](#step-3---save-it-as-a-layout-so-it-survives-the-night)
  - [Step 4 - Who is actually in the race](#step-4---who-is-actually-in-the-race)
  - [Step 5 - Qualifying](#step-5---qualifying)
  - [Step 6 - Grid and race](#step-6---grid-and-race)
  - [Step 7 - Results](#step-7---results)
- [Live position tracking](#live-position-tracking)
- [Time behind](#time-behind)
- [Display names](#display-names)
- [League regulations](#league-regulations)
  - [Vehicle reset limits](#vehicle-reset-limits)
  - [Checkpoint skips (track cuts)](#checkpoint-skips-track-cuts)
  - [Track limits](#track-limits)
  - [Black flags](#black-flags)
  - [Race control](#race-control)
  - [After the race](#after-the-race)
  - [Fastest lap](#fastest-lap)
  - [The ready check](#the-ready-check)
  - [Holding the grid](#holding-the-grid)
  - [Reset ghosting](#reset-ghosting)
  - [Drafting](#drafting)
  - [Crash damage](#crash-damage)
  - [Picking a track or an arena](#picking-a-track-or-an-arena)
  - [Joining while a session is running](#joining-while-a-session-is-running)
  - [Cars on and off the track](#cars-on-and-off-the-track)
  - [Caution and restart](#caution-and-restart)
  - [Where the server keeps its data](#where-the-server-keeps-its-data)
  - [Where tracks and arenas are stored](#where-tracks-and-arenas-are-stored)
  - [Sharing layouts as files](#sharing-layouts-as-files)
  - [Opening BeamNG's own races (stock tracks)](#opening-beamngs-own-races-stock-tracks)
  - [Importing BeamMP scenarii races and derbies](#importing-beammp-scenarii-races-and-derbies)
  - [AI drivers](#ai-drivers)
  - [Multi-class racing](#multi-class-racing)
  - [The blue flag](#the-blue-flag)
  - [Heats and transfers](#heats-and-transfers)
  - [Pace lap](#pace-lap)
  - [Rallycross joker laps](#rallycross-joker-laps)
  - [Branch gates (two ways through a checkpoint)](#branch-gates-two-ways-through-a-checkpoint)
  - [Sectors](#sectors)
  - [Vehicle & setup locking (the Garage List)](#vehicle--setup-locking-the-garage-list)
  - [What a capture locks](#what-a-capture-locks)
  - [Car names](#car-names)
  - [Garage sets](#garage-sets)
  - [How it is enforced](#how-it-is-enforced)
  - [Admins, and the grid audit](#admins-and-the-grid-audit)
  - [When a car that should be allowed is refused](#when-a-car-that-should-be-allowed-is-refused)
  - [Upgrading an existing garage.json](#upgrading-an-existing-garagejson)
  - [Settings apply themselves](#settings-apply-themselves)
  - [Rulesets](#rulesets)
  - [Race setup in the lobby](#race-setup-in-the-lobby)
  - [What a checkpoint looks like](#what-a-checkpoint-looks-like)
  - [Driver UI (non-admins)](#driver-ui-non-admins)
  - [Racing as an admin](#racing-as-an-admin)
  - [Broadcast board (spectators)](#broadcast-board-spectators)
- [Broadcast feed](#broadcast-feed)
- [Teams and car numbers](#teams-and-car-numbers)
- [Cup points](#cup-points)
- [Event loop](#event-loop)
- [The menu bar](#the-menu-bar)
- [Free practice](#free-practice)
- [PhoenixRM Lights](#phoenixrm-lights)
- [PhoenixRM Radar](#phoenixrm-radar)
- [PhoenixRM Mini-Map](#phoenixrm-mini-map)
- [PhoenixRM Tire Wear](#phoenixrm-tire-wear)
- [Switching maps](#switching-maps)
- [Which zip](#which-zip)
- [The server console](#the-server-console)
- [Updating from the Admin tab](#updating-from-the-admin-tab)
- [Lap records](#lap-records)
- [Lap history](#lap-history)
- [Posting results to Discord](#posting-results-to-discord)
- [Sending results to the League Manager](#sending-results-to-the-league-manager)
- [Hits and takedowns](#hits-and-takedowns)
- [Contacts between cars (test build)](#contacts-between-cars-test-build)
- [Drag racing (parallel game mode)](#drag-racing-parallel-game-mode)
- [Demo Derby (parallel game mode)](#demo-derby-parallel-game-mode)

## Track layouts (persistent, per-map)

The **Track Layouts** panel at the bottom of the editor stores named
checkpoint configurations **on the BeamMP server** in
`Resources/Server/PhoenixRM Server/Data/Race Layout/`, one file per map, so they
survive server restarts and can be prepped days before an event:

- **Save As New** bundles the currently placed gates (positions, headings,
  gate dimensions) - including the **joker route**, the **pit lane**, the
  **branch gates**, the **starting grid**, **direction markers** and **props**,
  if any are placed - under a typed name,
  tagged with the level the server is hosting. A name that is already taken
  asks first.
- **Overwrite** and **Delete** act on the layout selected in the **Track**
  picker, so putting an edited track back needs no retyping. Both ask before
  they act.
- **Export…** writes saved layouts to the map's `.prm.json` file to share;
  **Import** and **Import All** add a shared file's layouts to the server without
  replacing any; the **Shared file or stock track** picker also opens one, or one
  of BeamNG's own races, in your editor to check and save. See
  [Sharing layouts as files](#sharing-layouts-as-files) and
  [Opening BeamNG's own races](#opening-beamngs-own-races-stock-tracks).
- A save can never quietly empty part of a stored layout. If the client sending
  it is not holding a section the saved copy has - its joker route, pit lane,
  grid or branch gates - the server **refuses the save** and reports exactly what
  would have gone. The admin can still go ahead, but has to say so. This is
  what stops a load, an edit and a save coming back as a bare route.
- The dropdown is **strictly filtered by map** - the server only lists
  layouts saved for the level it is currently hosting.
- Selecting a layout draws a top-down **2D track preview** (checkpoints,
  connecting lines, start/finish gate in green) scaled to fit the preview.
- Clicking a layout in the **Layouts** menu broadcasts the checkpoints to
  every connected client at once; everyone's gates rebuild instantly. Loading
  is locked during a countdown or an active race. A driver on a practice track
  of their own keeps it and is asked **Load it** or **Keep mine** (see
  [Auto practice](#auto-practice)); the next grid puts everyone on it.

### Props

The editor's **Props** tab places real objects in the world and saves them with
the layout: cones, bollards, barrels, crash cushions, concrete and plastic
barriers, blocks, crates, arrow boards, arrow signs, chevrons, rally corner signs
and closure tape. They are the game's own models, so every map has them.

- **Placing.** Pick a prop from the menu and press **+ ... Ahead**: it goes a few
  meters in front of your car, facing the way you face. With **✋ Place** on,
  **ctrl+click** the ground instead; clicked in a row, each one faces on from
  the last, so a line of barriers follows the road. Drag, scroll to turn and
  shift+scroll to raise or lower, as with gates. A dragged prop stays on the
  ground.
- **Each row** swaps the prop for another kind, switches it between **Solid**
  and **Ghost**, and turns it **180°** (for a sign whose face came out on the far
  side). **Go** stands your car behind it, facing it; **Move Here** puts it in
  front of your car.
- **Solid props stop cars like a wall.** They do not fall over. A **Ghost** prop
  is drawn and never collides: a guide, not a barrier.
- **While the Props tab is open every prop is a ghost**, so you can drive through
  them while you work. Leave the tab or close the editor and they turn solid,
  except any your car is still touching, which wait until you drive clear.
- **Every player gets them** when the layout is loaded, including practice loads
  and players who join later. Each PC spawns its own copy; BeamMP never sees
  them, so they do not count as cars and the Garage List ignores them.
- **Nothing turns solid during a session.** Making props solid rebuilds the
  map's collision, which can stutter for a moment, so it only happens between
  sessions.
- Up to **200 props** a layout. Saving over a layout that has props, from a
  client that sends none, is held for the admin to confirm, like the joker route
  and the grid.

## Tutorial: running a race night

Everything below happens inside the **PhoenixRM App** in game. The
session flow is always the same:

```
Build/Load a track  →  Start Quali  →  Start Countdown  →  Qualifying
                    →  Generate Grid  →  Start Countdown  →  Race  →  Results
```

Qualifying and the race run the **same** session lifecycle: form the grid,
hold the field, count down, run, take finished cars off the track, give
everybody their car back. The only things that differ are the lap target, how
a lap is scored (best lap in qualifying, running order in the race), and the
qualifying **out lap** - the first lap of a qualifying session is not timed,
because it starts from a standing grid (see [Step 5](#step-5---qualifying)).

### Step 1 - Open the app

**The lobby opens first.** A few seconds after you join, a full-screen page lists
everyone on the server and whether they are in a car, with the track and the
session. It needs nothing added, but does need BeamNG v0.39 or newer.

- **Race settings** lists the rules in force: the distance, qualifying, the grid,
  the start, resets, and whatever else is switched on. With a derby arena loaded
  its rules are there too. They are for reading: admins and moderators change them
  under [Race setup](#race-setup-in-the-lobby).
- **Garage** has **Choose a car**, which opens the game's own vehicle selector. The car
  you pick replaces the one you have, and the lobby comes back. While the
  [Garage List](#vehicle--setup-locking-the-garage-list) is enforced, the selector shows
  only the cars on it. Under it are the server's approved cars, where it has any:
  **Take** puts you in one.
- **Join** shows when you are spectating, or when a grid formed without you. With
  an event loop on it works at any time, otherwise between sessions.
- **Go to track** or Escape closes it. It closes by itself when you are called to a
  grid, so you can see **Ready** and the lights, and stays away if you come back to
  a race you are still in.
- **Open it yourself** with **Lobby** in the PhoenixRM App's menu bar, or with
  **F3**, which closes it again too. Change the key in **Options → Controls →
  Bindings → Gameplay**, "PRM lobby". Neither opens it while you are in a session,
  where it would cover the road, or over a menu.
- **It comes back after every event**, for everyone: about 5 seconds after
  qualifying, a race or a derby is over or called off, on the results.
  **Players** beside them shows who is here. If you are in a menu it waits up to 40
  seconds for you, and it does not come up over a grid called in the meantime.
- **Admins and moderators** also get **Qualifying**, **Race** and **Derby**, the same
  as **Start Quali**, **Generate Grid** and **Form Up**. Derby needs an arena loaded.
  If you are in the field, the lobby then closes for you as for everyone, and you
  start from the PhoenixRM App. If you are spectating it stays, with how many are
  ready and the next step: **Start Countdown** (**Start Race** with a pace lap,
  **Start Derby** for a derby), **Ready All** and **Call it off**. Starting without
  somebody who is not ready asks first. **Race setup**, at the top, is where they
  [load a track and change the rules](#race-setup-in-the-lobby).
- The HUD apps stay on beside it, so you can read and answer the chat.

Join the BeamMP server, open the HUD Apps list (**Pause menu → System → HUD
Apps**; *UI Apps* before BeamNG v0.39), and add **PhoenixRM App** (it's required, and
listed under the *Racing* and *Info* categories). The header shows the
current session phase (Waiting / Qualifying / Grid Locked / Countdown /
Racing / Race Over), the race clock, and your checkpoint progress (`CP 2/5`)
while you're on track.

Four optional apps sit beside it under *Racing*, each a box of its own to
place and size, and none needed to race:
[PhoenixRM Lights](#race-lights-prm) (start lights, flags and the drag tree),
[PhoenixRM Radar](#radar-prm) (the cars around you),
[PhoenixRM Mini-Map](#track-map-prm) (the track from above with every car on it) and
[PhoenixRM Tire Wear](#tires-prm) (your tires' tread, heat and grip).
Searching the list for *PhoenixRM* finds all five, and the welcome window that opens
when you join names them and opens the list for you.

Everyone can watch the live timing, but the **editor and all race/derby
controls are hidden until you log in**. Type a master password into the
**Admin Login** bar and press **Login**; on success the controls appear and a
badge shows in the header. Rights are dropped as soon as you disconnect (or
when you press **Log out**). A league's regulars can skip the password: see
[Signed in by BeamMP account](#signed-in-by-beammp-account).

### Two tiers: admin and moderator

There are **two passwords**, and the one you type decides what you can do. One
login box takes either, so nobody has to be told in advance which kind of login
they are performing.

| | Admin | Moderator |
|---|---|---|
| Run sessions, grids, flags, cautions | ✅ | ✅ |
| Black flags and disqualifications ([Race control](#race-control)) | ✅ | ✅ |
| Race, quali, reset and garage settings | ✅ | ✅ |
| Build, save and load track layouts | ✅ | ✅ |
| Cup, derby and drag ladder | ✅ | ✅ |
| **End** a cup that has points in it | ✅ | ❌ |
| Clear **your own** copies of the results | ✅ | ✅ |
| Change either password | ✅ | ❌ |
| **Clear Results Cache** (the server's files) | ✅ | ❌ |
| **Delete** a track layout, derby arena, garage set or ruleset | ✅ | ❌ |
| **Clear** a lap records board, or take a time off it | ✅ | ❌ |
| Choose where results are saved (**Save results**) | ✅ | ❌ |

What an admin keeps is what **cannot be undone from the game**, and what decides
whether a night is on record at all. A moderator
who presses one anyway is refused by the server, told why, and **stays logged
in** - a refusal on the tier is not a refusal on the login.

The header badge says which you are: green **ADMIN**, amber **MODERATOR**.

**The moderator password ships empty, which means off.** Nothing changes on a
server that never sets one: the password already in `config.json` is the admin
password and keeps every right it had. To hand out the narrower one, log in as
admin, open the **Admin** panel and fill in **Moderator password**. Leaving that box
empty and pressing **Set Moderator** turns the tier off again. It asks first,
because it logs out every moderator; with moderators listed in `config.json`
(see [Signed in by BeamMP account](#signed-in-by-beammp-account)) it names them
and asks whether to delete them too: **Yes, log out and delete**, **Log out, keep
names** (they are signed in again when they reconnect) or **Cancel**.

**Changing a password does not sign anybody out** - an admin rotating one mid
evening must not boot the race director out of the race they are running.
*Turning the moderator tier off* is the exception: anyone signed in at that
tier is signed out on the spot, listed accounts included, because a session at a tier that no longer
exists is the one reading of an empty box nobody meant. Rights are also dropped
on disconnect, and by **Log out**.

> **Upgrading, and your race directors already have your password?** They now
> hold the *admin* password. Set a new admin password first, then put the old
> one in the moderator box, and the people who already have it drop to the
> narrower tier without being sent anything new.

Both passwords live in `Resources/Server/PhoenixRM Server/Data/config.json` and
survive a restart.

### Signed in by BeamMP account

Players logged in to a BeamMP account can be signed in on join, with no
password, at either tier. A full admin manages the lists on the **Admin** tab
under **Admins & moderators**: type an account name or id and press **Add
Admin** or **Add Moderator**, or **✕** on a name to take it off. Adding a name
that is on the other list moves it, and whoever is connected on that account
changes tier at once (removing yourself keeps you signed in until you
reconnect). Moderators do not see the row. The lists live in `config.json`,
which you can also edit by hand:

```json
"admins": ["Phoenix"],
"moderators": ["Ryder", "1002"],
```

- **An entry is a BeamMP account name or an account id.** A name matches in any
  case. The id is the number BeamMP auth gives the account; the server console
  prints it when a listed player signs in.
- **Guests never match.** A guest has no account behind it, so a guest named
  like a listed player is not signed in. Only a connection BeamMP auth vouched
  for is compared at all.
- **On both lists, admin wins.**
- **An edit counts from the next join, no restart needed.** The server reads
  the two lists again each time somebody joins, and a save it makes itself (a
  password change, say) keeps what you added.
- **A password login adds you.** Log in with the admin or moderator password
  while logged in to a BeamMP account and your account name goes on that list,
  with a chat line saying so; from your next join you are signed in without it.
  A guest is never added, and an account already on `admins` is not added to
  `moderators`. Changing a password takes nobody off the lists, and taking
  someone off does not stop them logging in with a password they know (which
  puts them back on): to remove someone, take them off and change the password.
- **Log out holds until you reconnect.** Press **Log out** and you stay out for
  the rest of that connection; rejoining signs you in again. A password login
  still works for anyone, listed or not.
- **Turning the moderator login off** (an empty **Set Moderator**) signs out
  every moderator, listed ones too, and asks whether to delete the listed names
  from `config.json`. Kept names are out until they reconnect.
- **A hot reload keeps them signed in.** Password logins are forgotten when the
  plugin's files change under a running server; listed accounts are signed in
  again at once.

Both lists ship empty. An entry that is not a name or an id is skipped and
named in the console, and a value that is not a list is ignored.

You never have to log in just to watch: close the login bar with **✕** and the
live timing is already there.

**Retiring** is how you leave a session you are already in. **Retire** in the
Race Entry row asks first, then treats it exactly like taking the flag: the car
is ghosted where it stands and you go to spectate in it. It is a **classified** retirement,
not a disappearance. You hold a position, you are in the results file, and you
score cup points like any other DNF. The button is there only while you are
circulating: once you have retired, finished or been taken off the track it goes.

Where you place is **behind every car that can still finish**. Retiring from
second of a running field does not keep second, because everyone still going
will come past. Retire later and fewer cars are left to pass you, so you
classify higher, which is how motorsport has always ordered retirements. The
place you were *running* in is kept separately: the results line prints it as
`was P2`, and a cup set to pay retirements at their **held** position uses that
rather than where they finally classified.

**Sitting a session out** is a different thing, and it has its own control.
**👁 Spectate** in the Race Entry row takes you out of the field even under
*everyone races*, which otherwise has no opt-out short of leaving the server.
Your car stays exactly where it is and becomes a ghost, so nothing is deleted
and nothing is respawned, and you watch however you like: BeamNG's own controls
tab between cars and free camera works as it always does. **Race**, beside it, puts you back. Neither direction is available while a
session is running: sitting out decides whether you are in the field, and the
field is decided when the grid forms. Leaving a race you are already in is
retiring, above.

> The server ships with a **default admin password of `phoenix`** and **no
> moderator password** (both in `server/RaceManager/settings.lua`).
> **Change the admin one before your first public session:** log in, then use
> the **Admin password** bar in the **Admin** panel - it takes effect immediately and
> is written to `config.json`, so it survives a restart. Until you do, the server
> console says so at every start, and every full admin is told in chat and at the
> top of the panel between sessions. Drivers and moderators are never told.

#### Wrong passwords

**Five wrong passwords lock the login for that player for a minute.** The next
five lock it for two, then four, and so on up to 15 minutes. While it is locked
the right password is refused too, and the login box says how long is left.
Everyone logged in is told in chat who was locked out.

- Reconnecting does not get round it. A player signed in to BeamMP is remembered
  by account, a guest by address. An address is kept in memory only: it is never
  shown, printed or saved.
- Logging in, or half an hour without a wrong password, clears it. So does
  restarting the server.
- Locked out yourself? An account on the [admins list](#signed-in-by-beammp-account)
  needs no password, and `prm admin add NAME` on the server console adds one.

### Step 2 - Build a track

Open **Track** on the menu bar to open the checkpoint editor (it starts on the
**Main** tab), then drive the course you want to race:

1. At each place you want a timing gate, drive through it **in the direction
   of travel** and press **+ Checkpoint Here**. A gate is a **flat rectangle**
   standing perpendicular to your heading - cars must pass through it.
2. **The last gate you place is the start/finish line** (drawn white in the
   world; earlier gates are orange, and your next target turns green during
   a session).
3. Every gate has a **width** (how far it reaches across) and two independent
   vertical extents: **up**, how far it rises above the point it was placed at,
   and **down**, how far it drops below. **Each gate owns its own.** The first
   gate of a new route gets the standard size; every gate after it inherits the
   size of the one placed before, so you set it once and drive the rest of the
   route. Click any placed gate in the list to change its **W**, **Up** and
   **Dn**, then press **Apply** - **nothing else moves**. Raise
   **up** on **high-banked tracks** so the rectangle covers the banking; what you
   see drawn in the world *is* the trigger, so you can verify it at a glance.

   > **Why the vertical is two numbers.** It used to be one, centerd on the
   > placement point, so half of every gate hung below the road. Making a gate
   > tall enough to see from a distance buried an equal amount of it under the
   > map, and there was no way to have one without the other. Splitting them
   > costs nothing and fixes both. The default is weighted upward for the same
   > reason: 8 meters up, 2 down, the same 10 meters of gate in a more useful
   > place.
   >
   > A layout saved before the split carries one height that meant the full
   > span, and is converted as it loads: half up, half down. The gate keeps
   > exactly the shape it always had, and the next save writes it in the new
   > form.

   > There used to be a global width/height that every gate without an override
   > read live. Nudging that slider resized the entire circuit at once,
   > retroactively, with no way back - so it is gone. Layouts saved under it are
   > unaffected: each gate is given the size it was drawn with as the layout
   > loads.
4. Every placed gate has **Go** (stand your car on it, facing the way through)
   and **Move Here** (move the gate to where your car is standing) - the same
   pair the starting grid has. A gate keeps its Width/Height override when it
   moves. Both work on the joker route and pit stalls too.
5. **Undo** removes the last gate, **Clear** wipes the route,
   **Hide/Show Gates** toggles the in-world drawing.
6. **✋ Place** is the mouse pass. Press it (it reads **✋ Place: ON** while it
   is active) and the cursor is released from the camera: click a gate to pick
   it, drag to move it along the ground, scroll to turn it, **ctrl+click** open
   ground to place a new one. It works on whichever editor tab you are on, so
   checkpoints, joker gates, pit stalls, branch gates, markers, props and start
   positions are all movable. The **Derby** panel has its own **✋ Place** for
   arena markers, start positions and the arena center.

   **Dragging is horizontal only.** A gate keeps whatever height it has while
   you slide it around, including over trees and buildings, and the only thing
   that can change that is being dragged into rising ground, which lifts it
   clear rather than burying it.

   A **grid slot** is the exception: it is where a car is dropped, so a dragged
   slot keeps its height over the ground under it, down a hill as well as up
   one. On the **Grid** tab, **shift+click** picks more than one slot, and a
   drag, a scroll or **▲ Up** / **▼ Down** on any picked slot does the same to
   all of them as one block; scrolling turns the block about its centre.
   **Delete picked** removes every picked slot.

   **Shift+scroll raises and lowers** the selected gate, and **▲ Up** / **▼ Down**
   do the same for a mouse with no wheel: **0.1 m** per notch or click, for gates,
   props and grid slots alike. **Hold an arrow** to keep going: after a moment it
   moves on its own and speeds up the longer you hold it, so digging a gate out
   of a hillside is one long press. This is the only control
   that moves a gate vertically: the gate's **Up** and **Dn** sizes set how far
   it extends *up and down from where it sits*, which is a different thing, so a
   gate that ended up in the terrain could not be recovered with them. It will not let you
   push a gate below the ground under it. A grid slot can go a little under it
   (see [Building the grid](#building-the-grid)). On the arena, a held arrow is
   sent to the server once, when you let go.

   A placed gate faces the way the route is already traveling, from the previous
   gate toward the point you clicked, so clicking along a road in order gives you
   gates that face the way the road goes. The first gate on an empty route has no
   previous one and faces where the camera looks, which the scroll wheel fixes.

   With a gate picked, a placement goes in **after** it rather than at the end,
   which is how a gap noticed halfway round gets filled. **Delete picked** removes
   the selected gate.

   Turning it off leaves the cursor free unless the mode is certain it took the
   mouse from the camera in the first place. BeamNG offers no way to ask what the
   cursor was doing, and guessing wrong in the other direction leaves an admin
   unable to click anything at all, including the button that would give the
   cursor back. Use your normal camera key to return the mouse to the view.

   Driving to a spot and pressing the button is still how a track gets built: it
   puts a gate where a car actually fits, facing the way one actually travels.
   Place mode is for the pass afterwards, where a gate is ten meters late or a few
   degrees off and re-driving the corner is the expensive part.
7. There is no local scratch copy. Tracks live on the server, where everyone
   races on the same one - save as you go with **Overwrite**.

#### Circuit or point to point

The **Main** tab carries a **Type** toggle: **⟳ Circuit**, **⇥ P2P** (point to
point) or **Drag**.

- **Circuit** - the last gate is a start/finish line, and the race runs for the
  lap count.
- **P2P** - the stage is driven once, first gate to last, and the
  last gate is the finish. The gates relabel themselves (`1 START` … `N FINISH`),
  the header shows a **POINT TO POINT** badge, and the Laps field is disabled
  because laps do not apply.
- **Drag** - a point-to-point layout filed under **Drag Strip** in the
  **Layouts ▾** menu, with one start position per lane (see
  [Drag racing](#drag-racing-parallel-game-mode)).

Setting a circuit to one lap times the same thing, which is why that worked as a
workaround - but it reads as a one-lap circuit everywhere it is shown, and the
lap count becomes a setting an admin has to remember. The toggle is **saved with
the layout**, so a sprint stage stays a sprint stage.

Your lap setting is kept rather than overwritten, so switching a circuit layout
back in restores it. The mode is locked once a countdown or race starts.

#### Flags

An admin can show the field a **caution** at any point during a race or a
qualifying session, and go back to **green** when it is clear. Both are
announced in chat and pushed to every driver's panel as a notice, because the
panel is not where a driver is looking when a caution is called. A yellow lamp
pulses in the header for as long as it lasts; a red one shows while the field is
locked on the grid.

**The flag is advisory. It polices nothing.** Nobody is penalised for an
overtake under yellow and the running order is not frozen. Deciding that
automatically means holding a second running order that survives the caution and
reconciles on green, and a marshal who can see the incident is better at that
than a distance comparison. The flag tells the field what is happening; you
decide what it means.

Every session starts green: a caution belongs to the session it was called in
and is never carried into the next one.

#### Pit stalls

Switch the editor to the **Stalls** tab (in the **Pit** group, beside **In** and
**Out**), drive into each stall and press
**+ Place Pit Stall Here**. Stalls are drawn amber and labeled `PIT 1`, `PIT 2`.

**The box is drawn, because the box is the rule.** A stall is not a gate you
cross, it is a box you park in, measured on the stall's own axes so an angled
stall still reads correctly. Each stall has its own **width** (across) and
**length** (along, the way the car faces): 3.5 x 6 m by default, 2 to 20 m wide
and 3 to 30 m long. Click a stall in the list to change it; the next stall you
place takes the same size. The rule tests the car's center, so the box is room
to park rather than the car's outline.

On track a stall is an amber box on the ground with an outline like a grid slot
and see-through walls on both sides and the front, fading upward. The rear is
left open as the way in. The stall you are nearest to (your own, if you have an
[assigned stall](#assigned-pit-stalls)) also gets a **white stop bar** across
the front edge and a chevron pointing at it: stop with the nose at the bar. The box turns **green** the moment your car is inside it, before you
have stopped, and stays green for the stop.

Stalls from a layout saved before stalls had a length took a checkpoint's width,
often 20 m or more across the lane. They load at the default 3.5 x 6 m instead;
resize them if needed and save the layout.

**You have to stop in the box yourself.** Driving into a stall is not enough
the car has to actually come to a stop inside it. While you are in the box and
still rolling the panel says *"come to a stop inside the box"*; the moment you
stop, the stop begins: the car is **held, serviced in place and released**. What
it is serviced for, and so how long it is held, is up to the driver: see
[Pit services: fuel, tires and repair](#pit-services-fuel-tires-and-repair). The service lands
as the car stops, so it is done before the driver gets the car back, and the
same stall will not trigger again for 8 seconds.
Stalls work the same in [free practice](#free-practice), where the stop is
yours alone: it is not reported and adds no ghost.

Run through a stall without stopping and you simply **miss it**. Nothing is
seized, nothing is spent - no cooldown is started, so the stall is live again on
the very next visit and you can come round. Making the box alone the trigger is
what used to make a pit stop something that *happened to* a driver: clip a
corner of a stall at racing speed and the car was frozen where it stood,
mid-lane, at whatever angle it was traveling.

**A car serving a stop is ghosted.** It is frozen, so it cannot move out of the
way, and it is parked in the one part of the track everybody else arrives at
slowly and off-line. The ghost lasts exactly as long as the stop and is lifted
with the car. It rides the server's **reset-ghosting** switch: with that off,
nothing is ghosted here either - ghosting is applied per vehicle by each client
separately, so a car ghosted for its own driver and solid for everybody else is
worse than one that was never ghosted at all.

**A stall is an area, not a checkpoint.** They are kept out of the checkpoint
list entirely, so they can never affect laps, splits or the running order - you
can place them wherever a pit lane belongs without touching the race. A pit stop
is not a driver reset either: it spends no reset allowance and is never reported
as one. Every stop is logged server-side with the driver, the stall and the lap.

They are **not** respawn points. A stall repairs a car where it stands and does
nothing else - a later reset still goes wherever the reset ruleset says.

Qualifying and the race can each start **from** the stalls, with stall 1 as
pole or each car in its own assigned stall: see
[Starting from the pit stalls](#starting-from-the-pit-stalls).

With **Serve in pits** on, a stop also serves any checkpoint-skip penalty
seconds the driver owes, holding the car that much longer (see
[Serving penalty seconds in the pits](#serving-penalty-seconds-in-the-pits)).

#### Pit services: fuel, tires and repair

Each driver picks what their next stop does: **Fuel**, **Tires**, **Repair**,
any of them, or none. All three are on to begin with, all four tires: the full
service. The buttons are in
the Race Entry row of the full panel and in the driver bar (`PIT Fuel Tires
Repair`), and three keys flip them (**Options → Controls → Bindings →
Gameplay**: **PRM pit stop: fuel on/off**, **tires on/off** and **repair
on/off**). Only the services race control allows are offered (see **What
drivers may pit for** below). A button beside Fuel, and a key (**PRM pit stop:
fuel amount**), pick how full the stop leaves the tank (see **Fuel to** below).
With [tire wear](#tire-wear) on, one more button
and key (**PRM pit stop: tire set**) pick which tires a stop changes: all four,
a pair (the fronts, the rears, the lefts or the rights) or one tire, as finely
as race control allows. Picking a set turns Tires on. The plan is read as the
car stops in its stall, so a change on the way down the pit lane counts for
this stop; with the pit lane speed on, the `PIT LANE` notice at the entry says
what the stop will do (`This stop: FUEL + TIRES + REPAIR`) while there is time
to change it. A change while the car is held is for the next stop. The plan
stays as it is, stop after stop, until the driver changes it. The stop holds
for the services it does, added together:

| Service | What it does | How long |
|---|---|---|
| **Repair** | BeamNG's reset: the whole car back to new. Without it the car keeps its damage | `pitRepairSeconds`, 5 s as shipped |
| **Tires** | New tires: all of them with tire wear off, the chosen ones with it on | `pitTireSetSeconds` for all four (6 s as shipped), `pitTireSeconds` a tire for fewer (1.5 s) |
| **Fuel** | Fills every fuel tank (and battery) in place, to the driver's **Fuel to** percent or race control's **Pit fuel limit**, whichever is lower. Without it the car leaves with the fuel it came in with, reset or not | `pitFuelSeconds` once any fuel goes in (2 s), plus `pitFuelTankSeconds` for a whole tank (15 s), less for a part-full one |

**A reset fixes everything, so a stop pays for what its reset fixed.** The
only way BeamNG fixes a flat is the reset that repairs the whole car. A Repair
stop is that reset, and so is a Tires stop with tire wear off, or with a flat.
A reset on a **damaged** car pays the repair time (`PIT STOP: REPAIR 5s
(DAMAGED) + TIRES 6s (ALL 4)`), and a Repair stop with a **flat** pays that tire
(`PIT STOP: REPAIR 5s + TIRES 1.5s (1 FLAT)`).

With tire wear on and no flat, Tires are changed where the car stands, with no
reset: a damaged car stays damaged and pays nothing for it (`PIT STOP: TIRES 3s
(FRONTS)`). A flat needs the reset, so a flat outside the chosen set is changed
too, and charged a tire (`PIT STOP: TIRES 4.5s (REARS + 1 FLAT)`).

- **Damaged** is the game's own damage figure (the energy the car's structure
  has absorbed), with the flats taken out, at 1000 or more: the mark BeamNG's AI
  uses for a damaged car. A scrape along a wall stays under it.
- **Flat** is a tire the game has deflated, or one still going down from a
  puncture.

A fuel stop is shorter the fuller the tank: half a tank takes 2 + 7.5 = 9.5 s
as shipped, a tank 90% full 3.5 s, a full tank nothing. No service, or a full
tank with fuel only, is the shortest stop, 1 s: it still counts as a stop, for a
[mandatory stop](#mandatory-pit-stops) and for serving penalties.

The driver is told what the stop does as it starts: `PIT STOP: REPAIR 5s + FUEL
9.5s`, `PIT STOP: TANK FULL` or `PIT STOP: NO SERVICE`, with any wrong stall,
penalty or black flag seconds after it.

**Fuel to** is each driver's own: the button beside Fuel (`To 100%`) steps
through 100, 75, 50 and 25% of what the car holds, 100% to begin with. Less
fuel is a shorter stop and a lighter car. Picking one turns Fuel on, and it
stays, stop after stop, until the driver changes it. Every fuel tank on the car
counts together, and a battery charges to the same percent. The stop pays for
what goes in: a tank at 25% filled to 50% takes 2 + 3.75 = 5.8 s as shipped
(`PIT STOP: FUEL 5.8s (TO 50%)`). A car already holding more keeps it and pays
no fuel time (`PIT STOP: NO FUEL NEEDED (TO 50%)`). With a **Pit fuel limit** as
well, the lower of the two stops the fill. **Lock strategy** fills to 100%, or
to the limit.

**Pit fuel limit** (under **Race → Pits**, `pitFuelLimit`, off as shipped) is
the most fuel a stop fills a car to, in liters, the unit the game sets fuel in.
Every fuel tank on the car counts together: a car with room for 90 L, limited to
45 L, is filled to 45 L, each tank by the same share of its room. A car already
holding more keeps what it has and pays no fuel time (`PIT STOP: FUEL LIMIT
30L`); one with less pays for what goes in (`PIT STOP: FUEL 4.5s (TO 30L)`). A
repair's reset puts the tanks back to the car's starting fuel, and the stop
then sets them to the limit, so a repair is no way round it. Batteries are not
fuel: they still charge to the driver's **Fuel to**. A limit at or over what the car holds fills
every tank, as with none. It covers pit stops only: a reset outside the pits
still refuels to the starting fuel unless **Refuel on reset** is off.

**What drivers may pit for** is race control's. Under **Race → Pits**,
**Drivers may pit for** turns Fuel, Tires and Repair on or off, all on as
shipped. A service that is off is not offered, its key answers `PIT: FUEL NOT
ALLOWED`, and no stop does it:

- **Repair off:** nothing at a stop resets the car. Damage stays, and so does a
  flat: a Tires stop changes the other tires in the set and leaves it (`PIT
  STOP: TIRES 1.5s (FRONTS, 1 FLAT LEFT: NO REPAIRS)`).
- **Tires** with tire wear off are the reset, so they need Repair on too.
- **All off:** a stop is a stop and go. It still counts for a mandatory stop and
  still serves penalty seconds.
- **Lock strategy** (beside them): every stop gets every service turned on
  there, all four tires and a full tank included, whatever a driver picked. The drivers' pit
  buttons show the stop, greyed out, and their keys answer `PIT: STRATEGY
  LOCKED`. Unlocked, each driver's own plan is back as they left it.

With tire wear off, Tires are a whole set at the set time, so the shipped stop
is the repair, 6 s of tires and the fuel. A league without tire wear can turn
Tires off here, or set the tire times to 0.

**Tire changes** (under **Race → Tires and drafting**, shown with tire wear on and Tires
allowed) is the smallest change a driver may
pick: **Whole set** (all four only), **Pairs** (all four, the fronts, rears,
lefts or rights) or **Single tires** (any of those, or one tire), as shipped.
All four take the set time, **Pit tires ... s a set** (`pitTireSetSeconds`, 6 s as
shipped); fewer take `pitTireSeconds` each (1.5 s), so a driver can weigh two
fresh fronts (3 s) against a whole set. A flat outside the chosen tires is one
tire more.

The times are set under **Race → Pits** (**Pit repair**, **Pit fuel**) and
**Race → Tires and drafting** (**Pit tires**, a tire and a set), locked while a session runs
and kept in [rulesets](#rulesets). 0 makes a service free. The tire times apply
with tire wear off too: a flat fixed at a stop pays its tire.

- **The car is read before the stop.** While stalls are live the mod reads the
  car's tanks, damage and tires twice a second, because the reset puts the
  tanks back to the car's *starting* fuel, and the damage and flats to none,
  before a read at the stop could land. The fuel the car came in with (or full,
  with Fuel) goes back on after the reset.
- **A reset straightens the car on the stall** first, as it always did. A stop
  without Tires or Repair leaves the car where it stopped: moving it is a reset
  too, and would repair it.
- The server log says what each stop did: `stop #2 (repair, tires, fuel)`.

#### Tire wear

Off as shipped. With it on, every driver's tires wear as they are worked:
wheelspin, sliding, locking a wheel and hard cornering wear a tire, cruising
barely does. A worn tire grips less, down to **Worn grip** (85% as shipped)
once it is worn out. It applies whenever the admin has it on, in a session or
not, free roam included.

- **The readout.** The driver bar and the full panel's status line show `TIRES`
  with the tread left on each tire, front left first: green, amber under 50%,
  red under 25%, flat, or gone with its wheel. Hover a tire for its name and
  figures. BeamNG's own damage app is not used: it lights a tire for any damage at
  all and clears only on a reset, so it cannot show how worn a tire is.
- **Fresh tires** at the start of each session, at a pit stop with Tires (see
  [Pit services](#pit-services-fuel-tires-and-repair)), and on a reset outside a
  session or practice, the same way a reset there repairs the car. Auto practice
  is outside a session here. In a session or a practice you started the wear
  stays through a reset and a vehicle reload (Ctrl+R, a parts change), so
  neither is a free set of tires, unless race control has
  [resets fit fresh tires](#resets-and-tires).
- **Rate** is how fast tires wear, 100% as shipped: 200% wears them twice as
  fast. How long a set lasts depends on the car and the driving, so try a few
  laps and set it to the length of your races.
- **Flat when worn out**, off as shipped. With it on, a tire worn to 0% goes
  flat, deflated the way the game deflates a punctured tire, instead of running
  on at the worn grip. Only a reset fixes a flat, and in a session or practice
  the wear stays through one: a reset puts the tire back up and it goes flat
  again within a second. New tires at a pit stop fix it, and that stop's reset needs
  **Repair** allowed: with repairs off a flat stays flat. Outside a session a
  reset is a fresh set, as always.
- **By zone.** The inner, center and outer tread wear apart, by the share of the
  work each does: negative camber wears the inner third first. The tread shown for
  a tire, its grip and its flats go by the three together.
- **Heat changes wear**, off as shipped, needs [warm-up](#tire-warm-up) on too. An
  overheated tire then wears faster, up to three times as fast 40 °C over its
  window, and a cold one up to 15% faster.
- **Only your own car.** Each driver's game wears their own car and nobody
  else's. Nothing about wear is sent between drivers or to the server, so it
  adds no network traffic and two games cannot disagree about it. A rival's car
  on your screen is worn by their game.

Each tire's wear comes from its slip energy, the game's own measure of the
work a sliding tire does. Dirt, sand, grass, gravel, mud and snow give way under
the tire and take part of it, so the same slide wears a tire less there. Soft
rubber wears faster than hard: a race slick 20% faster than a sport tire. Grip is
the friction of the tire's tread, scaled the way the game scales it for a flat. A
flat tire is left as the game made it. [TIRE_MODEL.md](TIRE_MODEL.md#wear) has the
figures.

Set under **Race → Tires and drafting**: **Tire wear** on or off, **Rate** (10-1000%),
**Worn grip** (50-99%) and **Flat when worn out**. Locked while a session runs
and kept in [rulesets](#rulesets).

#### Tire warm-up

Off as shipped, and separate from [tire wear](#tire-wear): either, both or
neither. With it on, tires start cold and grip less, down to **Cold grip** (90%
as shipped) when stone cold, until they are driven up to working heat: one to
two laps at race pace. Sliding, wheelspin and hard braking warm a tire fastest,
rolling under load slowly. A tire cools when the car stands, and faster at speed
when it is not being worked. BeamNG's stock tires have no heat of their own, so
this is the only heat on them.

Each tire has four temperatures: the inner, center and outer thirds of the tread
and the core under them. The tread moves in seconds, so a locked wheel spikes it
and a straight cools it; the core takes a lap or more. Negative camber works the
inner third, and a corner the outer third of the tires carrying the car. The
working window goes by the tire's tread: 85 to 105 °C for a race slick, 68 to 88
for a standard road tire, 64 to 84 for an off-road one. The whole model, with every
constant, is in [TIRE_MODEL.md](TIRE_MODEL.md).

- **Cold tires** at the start of each session, out of a pit stop with Tires
  (the new ones only), and on a reset outside a session or practice. In a
  session or practice the heat stays through a reset and a vehicle reload.
- **The readout** adds each tire's temperature in °C to `TIRES`, tread and core
  together: blue while cold, amber warming, green in the window, red above it.
- **The ground counts.** Sliding on dirt, sand, grass or snow heats a tire less
  than the same slide on pavement.
- **The air counts.** Fresh tires start at the map's temperature, and a hot day
  warms them sooner.
- **Rate** is how much heat sliding makes, 100% as shipped. 200% warms tires
  about twice as fast, and also leaves them well over the window at race pace.
- **Overheating** (off as shipped): a tire above its window loses grip, down to
  **Hot grip** (85% as shipped) 40 °C over it, and gets it back as it cools. Off, a
  hot tire keeps full grip and only shows red.
- **Brake heat** (off as shipped) lets hot brakes warm the core, and the inner
  third a little. A car without brake temperatures is not affected.
- **With wear on too** the two multiply: a half-worn cold tire has both cuts.
- **Only your own car**, as with wear: nothing is sent between drivers.
- **Details and Log to file** are each driver's own, beside their pit plan while
  wear or warm-up is on. Details turns the [Tire Wear app](#tires-prm) into a table of
  figures; the log writes a spreadsheet file to
  `settings/raceManager/tirelogs/` in the BeamNG user folder until switched off.

Set under **Race → Tires and drafting**: **Tire warm-up** on or off, **Rate** (25-400%) and
**Cold grip** (50-99%), and with it on **Brake heat**, **Overheating** with its **Hot
grip** (50-99%) and, with wear on, **Heat changes wear**. Locked while a session runs
and kept in [rulesets](#rulesets).

#### Resets and tires

**Reset in a session** (`tireResetFresh`), under **Race → Tires and drafting**
while wear or warm-up is on, is what a driver's reset does to their tires in a
session or a practice they started:

- **Keep tires**, as shipped: wear and heat stay, so a reset is no free tire
  change.
- **Fresh tires**: every reset fits a new, cold set on all four corners, and so
  does a vehicle reload. A flat is fixed with it.

With Fresh tires only a driver's own reset counts. A reset refused because the
[allowance](#vehicle-reset-limits) is used up changes nothing, nor does one while
the car is held on the grid or in a stall. A pit stop changes the
tires it was asked to: a Repair stop is BeamNG's reset too, and leaves the wear
as it was.

Outside a session a reset always fits fresh tires, whichever is set. Locked
while a session runs and kept in [rulesets](#rulesets).

#### Brake cooling

Off as shipped, and separate from tire wear and warm-up. With **Brake cooling** set
to **Drivers choose** under **Race → Tires and drafting**, each driver gets two
sliders for their own car, front and rear, from 50 to 150% of the car's stock
cooling, in steps of 5.

- **Where.** In the Race Entry row beside the pit plan, and on the driver bar in the
  small HUD. The degrees beside each are the discs at that end, live. **Stock** puts
  both back to 100%.
- **Between sessions only.** While a session runs the sliders give way to the
  figures. Practice is not a session, so it is where to try a setting.
- **Kept for each model of car**, on that PC, in
  `settings/raceManager/brakecooling.json` in the BeamNG user folder. A setting stays
  through resets and vehicle reloads.
- **What it does.** Less cooling runs hotter brakes, and more runs colder ones. Road
  pads fade as they get hot, and race pads grip less cold. With
  [Brake heat](#tire-warm-up) on, hotter brakes also warm the tires.
- **Cars without brake temperatures** say **not on this car**: BeamNG has nothing
  there to cool.
- **Only your own car**, as with tires: nothing is sent between drivers.

Switched off, every car is on its stock cooling and saved settings wait. Kept in
[rulesets](#rulesets). The figures are in [TIRE_MODEL.md](TIRE_MODEL.md#brake-cooling).

#### Switching tires off between sessions

Off as shipped. With **Drivers may switch off** set to **Between sessions**
under **Race → Tires and drafting** (shown while wear, warm-up or brake cooling is
on), each driver may switch all three off for their own car, to test alone
without wearing out a set or waiting for heat.

- **The driver's switch** is in the Race Entry row, and on the driver bar in
  the small HUD: **Tire wear ✓ On** or **Off** (it names warm-up and brake
  cooling too when they are on). It shows only while the switch can work.
- **Between sessions only.** No session from the grid to the flag, and no
  started practice. Auto practice counts as between sessions, and a lap driven
  with tires switched off sets no [practice time](#practice-times). Any session or started practice runs
  on race control's rules, with fresh tires, whatever a driver picked; once it
  is over, a driver who switched them off has them off again.
- **Kept on that PC**, like the panel's other preferences, and only for that
  driver's own car.

Off again, or with race control taking the leave back, the car carries race
control's rules at once, on fresh tires. Kept in [rulesets](#rulesets).

#### Assigned pit stalls

A stall can belong to a driver, or to a team whose drivers share it. Give them
out on the [Teams panel](#teams-and-car-numbers): each driver row has a **Pit
stall** box, and so does each team. A driver's own stall wins over their
team's; empty, they use the team's, or have none.

| Where the car stops | The stop |
|---|---|
| Its own stall (or its team's) | The usual 5 seconds |
| A stall nobody in the field has | The usual 5 seconds: it is free for anyone |
| Another driver's stall | **5 seconds longer**, 10 in all, when the car has a stall of its own |
| Any stall, for a driver with none | The usual 5 seconds |

- **Wrong stall** in the Race settings sets the extra seconds (0 to 60, in
  steps of 0.5; `pitWrongStallSeconds` in `config.json`, `5` as shipped). `0`
  turns it off. It is kept over a restart and in [rulesets](#rulesets), and
  locked while a session runs, like the mandatory stops beside it.
- It applies in the race and in qualifying. [Free practice](#free-practice)
  ignores it.
- The driver is told as the stop starts: `PIT STOP: REPAIR 5s + NOT YOUR STALL 5s
  (yours is PIT 3)`. Everything else about the stop is the same: it counts as a
  [mandatory stop](#mandatory-pit-stops), and penalty seconds or a black flag
  served there go on top.
- **Each driver is shown their stall.** At the green, chat says `Your pit stall:
  PIT 3` to each driver who has one. On track the stop bar and the arrow are on
  your own stall rather than the nearest, and every assigned stall is labeled
  with who has it: `PIT 3 (YOURS)`, `PIT 2: #12` (a car number, else a name),
  or `PIT 4: PHX` for teammates sharing one. Any stall your car is in still
  turns green.
- A driver who is spectating does not hold their stall: it is free while they
  sit out.
- A stall number past the loaded layout's stalls counts as none, so one list of
  assignments can serve layouts with different pit lanes.
- Teammates sharing a stall who pit on the same lap: the second waits, or uses
  another stall at the wrong-stall time.

#### Mandatory pit stops

**Pit stops** in the Race settings makes every driver stop a set number of
times in the race (0, the default, turns it off). **If missed** decides what
happens to a driver who takes the flag short of the number:

| If missed | What happens |
|-----------|--------------|
| **Disqualify** (default) | `Disqualified - Pit Stop Not Made` at the flag, ruled like a missed joker lap |
| **Time** | The seconds you set (30 by default) go on the race time for **each** stop missed, in the final classification |

- **One stop counts per lap.** Driving out of one stall and straight into
  another is one stop. The driver is told after each one: `Pit stop 1 of 2
  done`, or `Same lap as your last stop: not counted`.
- Any stop in a stall counts, including one that serves penalty seconds.
  Standing in your stall at the green after a
  [start from the pits](#starting-from-the-pit-stalls) is not a stop.
- **Races only.** Qualifying and practice ignore it.
- **It needs stalls.** On a layout with no pit stalls the rule does not run,
  and the panel says so, so nobody is ruled out for having nowhere to stop.
- The rule is announced in chat at GO, every row of the timing table shows
  `PIT 1/2` (green once done), and it is locked once the race starts. The
  [broadcast overlay](#the-overlay) shows the same badge, and its banner can say
  how many cars have made all their stops (the `pits` item).
- A driver classified where they stood when the race closed is ruled the same
  way as one who took the flag. A retirement is already out.

The results file states the rule under the header, adds a **Pits** column
(`1/2`), and shows a time penalty beside the race time as `(+30.0s pit)`.

**It adds to a checkpoint penalty.** A driver short of their stops who also
carries [checkpoint-skip](#checkpoint-skips-track-cuts) seconds gets both: the
pit stop seconds go on top, never instead. Everything that states a penalty
gives the total: the driver hears it at the flag (`+30.0s on your race time
(35.0s of time penalties in all)`), the timing table's
penalty badge reads `+35.0s` (hover it for each part), the results file and the
Discord post say `(+35.0s pen incl. 30.0s pit)`, and the broadcast feed's
`penalty` is 35.

Every stall within **200 m** of your car is drawn as a box; only the nearest
gets the stop bar, the chevron and the two-band walls. That depends only on
where your car is, not on which gates you have crossed, so nothing hides a stall
from a driver on the way to one, whatever shape the pit lane is. On the far side
of the track the lane is not drawn at all.

**In** and **Out** are optional signs. They do not show or hide anything, but
together they mark the pit lane for its [speed limit](#pit-lane-speed-limit). The
**Pit In** gate carries a large white **P** across its face and no text, and is
drawn all race so drivers can see where the pits are (a player can hide it for
themselves, see [Seeing the checkpoints](#seeing-the-checkpoints)). The exit gate is labeled
**PIT OUT** and is drawn within 200 m, like the stalls. The editor still labels
both, numbered.

#### Pit lane speed limit

**Pit lane speed** in the Race settings holds every car to a speed from the pit
entry to the pit exit: 40 MPH as shipped, 10 to 200, typed in your own units
like the [caution speed](#caution-speed). It is **off** as shipped: switch on
**Limiter** beside it. Off, the pit lane has no speed at all. (Off by default
because a layout without a Pit In and a Pit Out falls back to a radius round
the stalls, below, which can reach a track that runs past them.)

**It is enforced, not just asked for.** Each driver's game switches on the car's
own **speed limiter**, the one BeamNG v0.40 builds into its vehicle controller
(the same one a factory top-speed limit uses). It cuts the throttle at the
speed, whatever the driver presses, on a keyboard, a pad or a wheel, in either
gearbox mode. The limiter is set a touch under the number, so the car settles at
it rather than just over.

- **It never brakes.** A car that crosses the entry too fast coasts down to the
  speed, and is told **SLOW DOWN** until it gets there: the
  `SLOW DOWN · 55 MPH · LIMIT 40 MPH` badge, the HUD line
  *SLOW DOWN: the pit lane speed is 40 MPH (64 KM/H).* and the **SLOW DOWN**
  light on PhoenixRM Lights. Brake for the pit entry as you would for a
  corner. Down at the speed the light goes out, with no green flag: a green is
  only ever the field's. One that falls while SLOW DOWN is up is heard as it
  falls.
- **Where the pit lane is.**
  - **With a Pit In and a Pit Out** (the [In and Out](#mandatory-pit-stops)
    gates), the limiter goes on as the car crosses Pit In and comes off as it
    crosses Pit Out. A lane with more than one way in or out works the same.
    A car that goes by the end of the Pit In gate and stops in a stall is in the
    pit lane from the stop, and limited from there to Pit Out. Until it stops
    nothing holds it, so place Pit In where every car entering the pits crosses
    it.
    Each gate is read the way it faces (the way it was driven through when it
    was placed), so backing out through Pit In is out of the pit lane again.
    Leaving is read generously: a car that goes by the end of the Pit Out gate,
    up to 60 m to the side, is still out (10 m on a layout with more than one
    Pit Out). So is a car more than 400 m from every pit gate and stall, or one
    that has gone more than a lap of checkpoints since Pit In.
  - **Without both gates**, the pit lane is anywhere within a radius of a
    stall: 15 m as shipped, 5 to 100, set beside the speed. It goes on inside
    the radius and comes off 5 m outside it. **If the track runs past the
    stalls closer than that, the radius reaches the track too** and slows cars
    that are not pitting: keep it small, or place a Pit In and a Pit Out. The
    panel says which the loaded layout uses.
  - With no gates and no stalls, the layout has no pit lane.
- **It stays on through a stop.** A pit stop's repair (like
  any reset) reloads the car and takes its limiter off. The mod puts it back on
  the next frame, and again every quarter second while the car is in the pit
  lane, so it holds through the stop, through one serving
  [penalty seconds](#serving-penalty-seconds-in-the-pits) or a
  [black flag](#black-flags), through a driver's own reset in the lane, and on
  the way out after the stop.
- **A field gridded in the stalls** ([Starting from the pit
  stalls](#starting-from-the-pit-stalls)) starts in the pit lane: limited from
  the green until Pit Out.
- **Told on the way in and out**: *PIT LANE: limiter on, 40 MPH (64 KM/H)* and
  *PIT EXIT: limiter off*. The driver bar carries **PIT LIMITER · 40 MPH** while
  it holds the car.
- **A car with no limiter** (a mod car whose controller is not BeamNG's, or a
  game older than v0.40) is told *NO SPEED LIMITER ON THIS CAR: hold 40 MPH
  yourself*, the driver bar says **NO LIMITER**, and it is warned like any
  other car.
- **In a session or practice**, wherever the [stalls](#pit-stalls) work. Not
  for a spectator, a finished driver or a bystander.
- **Never locked**: it scores nothing. Kept with the other race rules and in
  rulesets. To make it the server's default, set `"pitSpeed": 40`,
  `"pitSpeedUnit": "mph"` (or `"kmh"`), `"pitSpeedLimiter": true` (`false` as
  shipped) and
  `"pitLaneRadius": 15` in `Resources/Server/PhoenixRM Server/Data/config.json`.

Under a caution the pit lane keeps its own speed when it is the lower one; see
[Caution speed](#caution-speed).

#### Placing the starting grid

Switch the editor to the **Grid** tab, then drive to each grid slot
**facing down the track** and press **+ Place Start Position Here**. Slot 1 is
pole. Every placed slot stays editable:

- **Go** puts your car on that slot so you can check the spacing.
- **Move Here** moves the slot to wherever your car is standing now.
- **✕** deletes the slot; the rest of the grid closes up behind it.

Slots are drawn as numbered outlines with a direction arrow, and your own slot
turns green once the server assigns it. The grid is **saved and loaded with the
track layout**, so a track is its gates *and* where the cars line up.

Gridding part way round rather than just behind the line? Set **First
checkpoint** to the first gate ahead of the grid, so the out lap starts there
(see [Starting part way round](#starting-part-way-round-the-first-checkpoint)).

### Step 3 - Save it as a layout (so it survives the night)

**Track Layouts** (bottom of the editor panel) live on the server and persist
across server restarts:

1. Type a name in the **New layout name…** field and press **Save As New**.
   The server stores it tagged with the map it is hosting and announces it in
   chat. To put an edited track back under its own name, select it and press
   **Overwrite**.
2. To check a prepped track, pick it in the editor's layout picker - the list
   only ever shows layouts saved **for the current map** - and look at the 2D
   preview: gate dots, the connecting track shape, and the start/finish line
   in green.
3. To race it, open **Layouts ▾** in the menu bar and click it. Every connected
   player's gates rebuild instantly; nobody has to load anything manually.
   (Loading is locked while a countdown or race is running.)

### Step 4 - Who is actually in the race

**Everyone races.** Every connected player in a car is in the field, so a server
nobody has configured grids the people who turned up. The **Race Entry** bar
shows how many that is.

A driver who does not want to race presses **Spectate** and the session runs
without them. Their car stays exactly where it is and becomes a ghost: nothing
is deleted and nothing is respawned. **Race**, beside it, puts them back. That
one control is the whole entry system, and it belongs to the driver rather than
to an admin.

It covers the case an admin-set opt-in mode used to: a one on one is two drivers
racing and everybody else pressing **Spectate**, with no mode to set first.

**Spectate is settled before the lights.** Once a session is running, the field
is fixed and the button disables. The way out of a race you are already in is
**Retire**, which is a different thing with a different result - a classified
retirement that keeps a position and scores like any other DNF, rather than
never having entered. Sitting out *between* sessions survives a reconnect;
**Reset** puts the whole field back in.

A derby holds its field the same way, from **Form Up**: a driver still in it
cannot spectate, because a ghost cannot be damaged. Once they are out of it they
can, for the next one.

This replaced three overlapping answers to "am I in this race": an admin-set
entry mode, a per-driver **Join Race**, and spectating. They could disagree, and
the failure that made the case for cutting them down to one was a driver who sat
out and then had no way back in.

#### No car, no grid

**A player with no car spawned is not in the field.** When a grid forms (Generate
Grid, Start Quali, Restart From Grid), a heat draw is made, a derby forms up or
a drag ladder is drawn, everyone in a car is in, and anyone without one is left
off. They get a chat message saying so, and the admins are told who was left off.
The server asks BeamMP which cars each player has, so nothing is needed from the
player's game. Walking (BeamMP's unicycle) does not count as a car.

**A car spawned later does not put them in.** Once the grid has formed without
them, nothing happens on its own:

- **Join.** As soon as they are in a car, a **JOIN** banner appears where the
  Ready button does, with a HUD notice. Pressing it puts them on the back of the
  grid, placed and held like everyone else. It is offered while the grid is
  forming, before the start, with or without the ready check.
- **Never pressed, never listed.** A driver who does not join is on no board:
  not the driver tables, the broadcast board, the overlay feed, or the results
  file (the qualifying table included). Until then they have no place, so
  nobody else's place number moves for them.

**For an admin**, **Not in the field** (under Race Entry) lists everyone the
board leaves out:

| Tag | Means | Button |
|---|---|---|
| **NO CAR** | No car spawned | **Add**: in the field with or without a car, until they leave the server. On a grid being formed they are called to the back and press Ready once they are in a car. If they never do, the start goes without them, as for anyone not ready |
| **LEFT OFF** | The grid formed while they had no car; they have one now | **Place** (while the grid forms): onto the back of the grid now |
| **ADDED** | An admin added them | **Remove**: the no-car rule applies to them again. Still car-less and not yet placed, they come off the grid |

An added driver shows **ADDED** in the driver table too, with **Remove**. An Add
lasts until the player disconnects and survives Start Quali and Reset.

**A slot once given is kept.** Deleting your car on the grid and spawning another,
to change cars, does not take you off it. The rule decides who is picked, never
who is dropped.

If BeamMP cannot say which cars a player has (a server build without the call),
everyone counts as in a car, which is how the mod behaved before this rule.

### Step 5 - Qualifying

Press **Start Quali**, then **Start Countdown**. Start Quali forms a
qualifying grid exactly the way Generate Grid forms a race one - every
entrant is called to the grid, and stood on a start position and held once
they press Ready (see [The ready check](#the-ready-check)) - and the countdown
releases the field.

Qualifying can also line up in the pit stalls: see
[Starting from the pit stalls](#starting-from-the-pit-stalls).

**The out lap.** The field starts from a standing grid, so the first lap is
the lap you spent getting off the line. It is given away: **not timed, not
scored, and not counted against the lap allowance.** Your clock starts as you
cross the line for the first time, and **three qualifying laps still means
three timed laps** - four trips past the line in total.

This is not the out-lap the mod used to have. That one existed because
qualifying began wherever each driver happened to be parked, so the first
crossing arrived at a different point of the circuit for everybody and a
"3 lap" session took five or six laps to finish. This one starts on the grid
with everyone else's and is counted *separately* from the allowance, so
nothing is taken out of a driver's session - only the standing start is
excluded from the timing.

Drivers are told, rather than left to work it out from a lap time that never
appears:

- chat announces it at **GO**, and again to each driver as they complete it
  (`Out lap complete: your next lap is TIMED.`);
- the driver's own lap readout shows `NOT TIMED` in place of the running clock,
  then `OUT LAP DONE, TIMING` as they cross the line;
- the timing table shows `OUT LAP` in the Best Lap column for every driver
  still on theirs, and an **OUT LAP** badge sits in the header while you are on
  yours;
- the results file records `out lap not timed` in the qualifying format line,
  so a lap count read months later still adds up.

**The out lap takes the same route as any other lap.** Every checkpoint, in
order, ending at the start/finish line, with the next gate lit on screen
throughout. It is an ordinary lap that simply is not scored: crossing the
start/finish without having driven the route does not end it, however far round
you have got. Drive out, clear slot 1, turn round and come back over the line
and you are still on your out lap, with slot 2 still lit. On a grid part way
round it starts at the layout's **First checkpoint** instead of CP 1 (see
[Starting part way round](#starting-part-way-round-the-first-checkpoint)).

**A point-to-point stage has no out lap.** A sprint is driven once, first gate
to last - a lap given away there is the whole session given away, and there is
no line to come back past to start a timed one.

The out lap is also never the crossing that *ends* a driver's session. If the
qualifying clock expires while you are still on it (see the final lap below),
you complete it, start your flying lap, and take the flag on that - the same
one timed lap everybody else on track gets.

Each full lap through all gates posts to the server - the table shows
everyone's **Best Lap**, laps run and live provisional grid order, fastest on
top. Only your best counts. A driver who uses their lap allowance is taken
off the track until the session ends, then gets their car back with everyone
else. **End Session** closes qualifying early but keeps the times.

These qualifying options sit in the admin settings:

| Setting | What it does |
|---------|--------------|
| **Ghost quali** | Rival cars stop being obstacles for the session, so a flying lap can't be ruined by traffic. Ghosted cars are faded so you can see who they are. |
| **Invisible ghosts** | Shown with **Ghost quali** on, off as shipped. Each driver qualifies alone: rival cars are switched off on their screen, so there is nothing to see, hear, hit or draft, and no nametags. Spectators still see and hear every car. Rivals come back when qualifying ends: see [below](#invisible-ghosts). Kept in [rulesets](#rulesets). |
| **Quali length** | Whether the session is run to a **lap allowance** or to a **clock** - pick one, and only that box is shown. |

**A qualifying session runs to laps or to a clock, not both.** The **Quali
length** row is a choice between the two:

- **Laps** - the number of **timed** laps each driver gets. The out lap is not
  one of them, so `3` gives an out lap and then 3 flying laps. A driver's
  session ends when they use them up; the session closes once nobody has laps
  left.
- **Timed** - minutes of wall clock. The header shows the countdown; when it
  expires the session runs a **final lap** (below) rather than stopping dead.

Whichever you pick, `0` means unlimited, and switching between them switches the
other off - so the two can never be armed together by accident. Both are locked
while qualifying is actually running, so nobody has the rug pulled mid-lap.

**The final lap.** When a timed session's clock expires it does not end the
session - everyone still out is mid-lap, and in qualifying that is the lap
that matters. Instead:

- chat and the header announce **FINAL LAP**; the clock is replaced by that
  badge;
- every driver stays controllable and on track;
- each driver's session ends **as they cross the start/finish line** - their
  car is ghosted in place exactly as it is when a lap allowance runs out;
- when the last one is home, everybody's collisions come back together.

That last lap still **counts**: a time set on it goes into your Best Lap and
can move you up the order. The grid is not frozen at expiry, it settles when
the last driver has taken the flag.

Two rules keep it from hanging. A crossing the server sees *after* expiry is
terminal - there is no extra lap for whoever was closest to the line, and
arrival order at the server decides it, the same way it decides every other
question of who was first. (The one exception is the out lap, which is never
terminal: a driver still on theirs at expiry would otherwise be stood down
with no time at all, eliminated by the one lap the session had already
promised not to score.) And a driver who never comes round (parked, in the
pits, never left the grid) is bounded by a **3 minute grace**, after which
the stragglers are taken where they stand and the session closes normally.

**A driver who disconnects keeps their time.** They have it again when they are
back, on whatever player id, whether they dropped out before the grid or a race
later. While they are away they are on no grid and in no heat draw. Back once the
grid has formed, they are a late arrival: press **Generate Grid** again to put
them where their time does. A guest has theirs once an admin
[names or assigns them](#who-is-who). Everybody's times go with the next
qualifying, **Reset** and a map switch, and a driver who comes back more than six
hours after qualifying no longer has one.

#### Invisible ghosts

With **Ghost quali** and **Invisible ghosts** both on, each driver's game
switches the other players' cars off for the session. A switched-off car is not
drawn, simulated or heard: no engine, tires or crashes, no nametag, no tow, and
nothing to hit. It is done on each driver's own PC, so nobody else's session
changes, and timing and the leaderboard carry on as normal.

- **Who still sees everyone.** Spectators, drivers whose own session is over,
  and anyone without a car. Their rivals come back the moment they stop driving.
- **What else goes.** Switched-off cars are not on that driver's [Mini-Map](#track-map-prm)
  or Radar, and Tab does not stop on them.
- **Coming back.** When qualifying ends every rival is switched back on,
  undamaged on your screen, where it was last seen, and BeamMP moves it to its
  real place. It is a see-through ghost for about two seconds and goes solid
  once no other car is inside it.
- **A car that has just joined** can be heard for a few seconds before it is
  switched off, while BeamMP finishes setting it up.

### Step 6 - Grid and race

1. Set the **Race length**. A race runs to a **lap count** or to a **clock**,
   never both - one toggle, and picking one sends the other as zero, so they
   cannot both be armed by accident. It applies as you type; there is no Set
   button (see [Settings apply themselves](#settings-apply-themselves)), and the
   value in force is shown beside the box and to everyone else.

   - **Laps** - a fixed distance. The race ends as the last car completes them.
   - **Timed** - minutes, run as **"10 minutes + 1 lap"** (below). The lap count
     is inert while this is set; it is remembered, not used.
   - **Endurance** - **both**, whichever comes first: the distance, or the clock
     plus one lap. Both boxes are shown, because both are live.

   #### Endurance

   Set a distance *and* a clock. Whichever arrives first ends the race:

   - **The distance first** - the car that completes it takes the checkered
     flag, and the race ends as in every mode (below).
   - **The clock first** - the "+1 lap" ending below, with the lap target still
     armed underneath it. A 50-lap-or-60-minute race that runs out of time at
     lap 31 ends on lap 32.

   #### When the race ends: the finish countdown

   The same in every mode. **Lapped cars keep racing after the winner** is home:
   nobody is flagged off at their next crossing. Each car finishes when it
   completes the distance. Once **Race end: After N home** cars have finished,
   a countdown of **close in S seconds** starts, and when it reaches zero the
   race closes: every car still out is classified where it stands, **on the laps
   it has completed**. The header and the driver bar show it as `ENDS 0:45`.

   - **The order is laps completed first**, always. A lapped car that crosses
     the line ahead of a car on the lead lap never outranks it. Cars on the same
     lap that took the flag are in the order they took it; cars on the same lap
     still out are in the order they were running.
   - **A car a lap or more down** shows `+1 lap`, `+2 laps` in the results'
     Race Time column instead of a time it did not race the winner's distance in.
   - **End Race** after a car is home cuts the countdown short, with the same
     classification. Before anyone is home it is still an abandoned race and the
     field is retired.
   - **0 seconds** turns the countdown off: the race waits for every car, or for
     End Race. If fewer cars than **After** can still finish, the race also waits.
   - The rule is locked while a race runs, like the race length. The defaults
     (1 car, 60 seconds) are `finishAfter` and `finishTimer` in `config.json`.

   #### Timed races: "10 minutes + 1 lap"

   **The clock running out ends nothing.** That is the whole format. A driver
   watching it reach zero still has **two** laps to run: the one they are on,
   and the last one.

   | State | Header | What it means |
   |---|---|---|
   | Clock running | `LEFT 4:12` | Time **remaining** - the race clock counts down in a timed or endurance race. |
   | Expired | `+1 LAP` | Time is up. The final lap starts when **the leader** next takes the line. Nothing is terminal yet. |
   | Leader past | `FINAL LAP` | The lap everyone still running finishes on. |
   | Winner home | `FLAG OUT` / `ENDS 0:45` | The checkered flag, then the finish countdown. Complete the final lap to finish. |

   **Everyone still running gets the whole final lap**, not "your next
   crossing". A car two seconds behind the leader has not reached the line when
   the leader starts the last lap; flagging it off there would end its race a lap
   early while the leader ran a full one.

   **A lapped car races on** to the final lap number, like everybody else, until
   the finish countdown closes the race; then it is classified on its laps.

   **The leader is the car that reaches a lap number first**, not the first car
   past the line after expiry. Those differ exactly when a lapped car comes
   round, and using the second rule would hand the final lap to a backmarker.

   If **no** lead-lap crossing arrives within the 3 minute grace - the leader
   retired, the field is stopped - the flag goes out anyway and everyone still
   out is classified as they come past. The race cannot hang waiting on a
   crossing that is never coming.
2. Choose the **Grid order** from its dropdown:
   - **Quali order** - fastest-first from quali bests; drivers without a time go to
     the back (the default, and with no qualifying at all it falls back to
     join order).
   - **Reverse quali** - a reverse grid: **slowest qualifier on pole, fastest at the
     back**, so the quick drivers have to come through the field. It inverts
     the *times* and nothing else - a driver who set no time still starts at
     the back, behind everyone who did. A literal reversal would put them on
     pole, and then the quickest way to start first is to sit in the pits and
     set nothing; a reverse grid is meant to reward the slow, not the absent.
     (Which also means the fastest qualifier lines up last of the drivers who
     actually ran.)
   - **Random** - a random draw, for a race with no qualifying behind it.
   - **Custom** - type a slot number next to any driver in the **Start**
     column and press Enter. Pinning a slot someone else holds takes it off
     them rather than doubling up; unpinned drivers fall in behind by quali
     time.
3. Press **Generate Grid**. Every entered driver is **called to the grid**:
   they get a slot, and a **READY** button in the Race Entry row (plus a HUD
   notice, for anyone with the app closed). Nobody is moved until they press
   it. See [The ready check](#the-ready-check).

   Once a driver is ready they are **placed on their start position and held
   there** - you cannot move until the countdown finishes, so nobody jumps
   the start. The header shows your slot and a `HOLD` tag. If there are more
   drivers than placed start positions, chat warns you. Cars are ghosted while
   they land, so a placement cannot be refused for an occupied slot or arrive
   interpenetrated and blow itself apart; collisions come back once the car is
   standing still on its slot.
4. Press **Start Countdown**: everyone gets a synchronized 3‑2‑1‑**GO!**
   shown as **start lights**. Three lamps go red one at a time as the count
   falls, then all three snap green together on GO, in the same colors as the
   [Lights app](#race-lights-prm). The number stays under the lamps, because
   it is the part that reads at a glance on a narrow panel.
   overlay, every car is released by that same broadcast, and the race clock
   starts.

   The hold is **enforced, not just requested** - see
   [Holding the grid](#holding-the-grid) for what that means and what gets
   logged.

   **Or press Start Race**, if the [pace lap](#pace-lap) is armed. There is no
   countdown: the field is released under yellow and forms up for a lap, and the
   green falls somewhere on the leader's run back to the line. The two buttons are
   alternatives and only one is ever on screen -- counting a field down to GO and
   then telling it to hold position at 50 mph is two instructions for the same
   moment, and a driver obeys whichever they read.
5. Race. The table now shows **Pos** (live position), the starting grid slot,
   current lap, best race lap and **Led** (laps led), and it re-sorts itself
   leader-first in real time as places change (see *Live position tracking*
   below). Finish order is decided by the server's single clock, so it's fair
   for every client.
6. The race ends when everyone has finished, retired or disconnected, when
   the finish countdown runs out, or when you press **End Session** (before
   anyone is home that DNFs anyone still out; after, it classifies them on
   laps). Disconnecting mid-race is an automatic DNF. The last car out
   retiring ends the race too: it used to stay RUNNING with nobody left.
   At the flag **every** participant gets their car back - ghosted and
   staggered, the same as a grid forming - and each driver's camera is put
   explicitly back on their *own* car rather than on whichever vehicle the
   game happens to pick.

#### Starting from the pit stalls

Qualifying and the race can each line up in the [pit stalls](#pit-stalls)
instead of on the grid: **Start in pits** in the Qualifying settings, and again
in the Race settings. Both are off by default and, like every rule in those
tabs, are kept over a server restart and in [rulesets](#rulesets). A common
setup is qualifying from the pits and the race from the grid.

- **Grid order** (as shipped): **stall 1 is pole**, stall 2 is P2, and so on,
  in the usual grid order. So number the stalls from the pit exit back. Cars
  are placed and held exactly as on the grid, facing the way each stall was
  placed.
- **Assigned stalls**: each car starts in its own [assigned stall](#assigned-pit-stalls).
  A car with none, or whose team stall a teammate ahead of it on the grid has
  taken, gets the first free stall. The grid positions (and places gained)
  still come from the grid order; only where each car stands changes, so in a
  race the cars leave the pits in stall order. Pick **Grid order** or
  **Assigned stalls** in the dropdown beside each **Start in pits** switch. Either way, the assigned
  stalls are the ones the [wrong-stall rule](#assigned-pit-stalls) uses for
  stops during the session.
- **The first lap is an out lap.** Every car is sent to the same checkpoint
  first (CP 1, unless you set **Pit start** in the editor's Stalls tab), round
  the lap and over the line. It is not timed. In qualifying it is extra, as
  qualifying's out lap always is; in a race it counts as lap 1, as it does for
  any [grid away from the line](#the-out-lap).
- **Standing in your stall at the green is not a pit stop.** The stall only
  works again once you have driven out of it.

**The whole field starts behind the same checkpoint.** A car standing past the
checkpoint the field is sent to would never cross it on the way out, and its
out lap would be a lap longer than everyone else's. So before the field is
placed in the stalls, the server checks that no gate of that checkpoint (main
or branch) runs between two of the stalls in use. If one does, that session
lines up on the grid instead and chat says why, for example: *Race from the
track grid: CP 1 runs between pit stalls 3 and 4*. Move that gate, or set **Pit
start** to a checkpoint ahead of every stall. The Stalls tab shows the same
warning while you build the layout. The check follows the lane from stall to
stall by number, which is one more reason to number them in order. With
assigned stalls it covers every stall from the lowest in use to the highest.

The grid is also used when the layout has **fewer stalls than drivers** (per
heat, with heats) or no stalls at all, again with a chat line saying so. The
**Pit start** checkpoint is saved with the layout.

### Step 7 - Results

When the race closes, the server builds a results file (qualifying
classification, if there was qualifying, + race classification, pole and winner
tagged), ready for league standings or a broadcast overlay. Where it is kept is
the admin's choice: see
[Where results go](#where-results-go). **As shipped it is kept nowhere**, so
turn on **Save results** before the first race you want to keep.

The race table records **Pos, Start, Driver, Best Lap, Laps Led, Laps, Race
Time** (a formation lap is never a lap led) (plus Joker and Resets columns when those regulations are armed). `Start`
is the grid slot the driver lined up on, which is what makes a finishing position
readable: P2 means something very different from eighth on the grid than it does
from pole.

`Laps` is the racing laps each driver completed, finishers and retirements
alike, so a DNF shows how far they got. A pace lap is not counted. `Race Time` is
the finish time from the green, in real seconds; for a retirement it holds the
reason instead. [Files from older versions show it too
short](#lap-times-and-the-servers-clock).

The header gives the distance. A timed race has none until it is driven, so it
reads `10 min + 1 lap, 12 laps run`, the laps being the winner's. A lap race
adds `laps run` only when it was stopped short of its distance. An `Ended:` line
says how the session closed (`all drivers finished`, `ended by <admin>`, `the
finish countdown ran out`, `Restarted from the grid by <admin>`).

**Every race that was run gets a file**, kept wherever Save results says.
Reset during a race ends and saves it first, and a cup that fails to score
cannot stop the file being written.

**Race control can still change the results** until the next grid, and can keep them
provisional for a while first: see [After the race](#after-the-race).

#### Restart from grid

**Restart from grid** (beside End Session, admin only, asks first) stops a race
and runs it again without losing qualifying:

- The stopped race is **saved**, its header saying it was restarted. It banks no
  cup round: it is being run again.
- The field goes straight back to the **same grid**, slot for slot, and
  qualifying times are kept. Start Countdown when everyone is ready.
- The rerun's results are **added to the same file** under a `RESTART` banner,
  so the two read as one event and nothing goes missing between them. On the
  server the rerun is added to the stopped race's file (or both are written to a
  new one if that file was deleted in between), and an admin's copy of the
  stopped race is replaced by one holding both.
- In the countdown, before anything has been raced, it just goes back to the
  grid and saves nothing.

Form the grid any other way after it (Generate Grid, Start Quali, Reset) and the
next race is a race of its own with its own file. **Reset** is not a restart: it
clears qualifying too.

Underneath it, two awards:

- **Half-way leader** - whoever completed the half-distance lap first.
- **Hard Charger** - the classified finisher who gained the most places between
  their grid slot and the flag.

```
Pos   Start  Driver                 Best Lap   Laps Led  Laps  Race Time
P1    P3     Cara                   1:30.000   1         5     7:41.200    << RACE WINNER
P2    P1     Alice                  1:32.000   4         5     7:41.300
P3    P2     Dan                    1:33.000   0         5     7:45.900
DNF   P4     Erin                   1:34.000   0         3     DNF - Disconnected (was P3)

 HALF-WAY LEADER: Alice  (led at lap 3 of 5)
 HARD CHARGER: Cara  (P3 -> P1, +2 places)
```

**A DNF records the place the driver was running in when they stopped**, beside
the reason - `(was P3)` above. Whatever ended their race, that is where they
were, and "was P2" and "was P11" are very different afternoons. Finishers are
still listed above every retirement: a driver who stopped on lap two did not
beat one who took the flag. A cup can pay points for that held position - see
[What a DNF is worth](#what-a-dnf-is-worth).

Half distance **rounds up** on an odd number of laps: a 5-lap race is decided at
lap 3, the same as a 6-lap one - that is the lap on which a driver has more of
the race behind them than ahead. A one-lap race has no half way and reports none.

A tie on places gained goes to the **higher finisher**. Drivers who did not
finish are not eligible - there is no finishing position to have gained to - and
if nobody gained a place the line is left out rather than given to whoever lost
the fewest.

**If a cup is running**, the championship round this race just banked comes next:
see [Cup points in the results file](#cup-points-in-the-results-file). The file
ends with **every driver's laps and the lap chart**: see
[Laps in the results file](#laps-in-the-results-file).

#### Where results go

The **Save results** row on the **Admin** panel has two switches for where, lit
when on. They apply to every race, heat, feature, demo derby and drag tournament
as it closes:

| Switch | Default | Keeps |
|---|---|---|
| **On the server** | off | A file in `Resources/Server/PhoenixRM Server/Data/results/`, named `results_<date>_<time>.txt` (`derby_results_…`, `drag_results_…`). Chat announces the path |
| **On admins' PCs** | off | A copy to every admin and moderator logged in, saved in `settings/raceManager/results/` in their BeamNG user folder. **My Results** opens it |

[Posting to Discord](#posting-results-to-discord) is its own row, and attaches
the results file whether or not either switch is on. The third button on the row,
**With every lap**, is about what a race's file holds: see
[Laps in the results file](#laps-in-the-results-file).

**Both are off until an admin turns them on**, so each server keeps what it
wants where it wants it. A session whose results went nowhere (both switches
off and nothing posted to Discord) still closes as normal, and every admin
logged in is told so in chat: those results are gone once the next session
starts.

Only the admin tier can change them; a moderator sees the row and is refused.
They are saved in `config.json` as `saveResultsOnServer` and
`copyResultsToAdmins`, so they survive a restart and can be set there by hand.

**An admin's copy** keeps the server's file name and nothing else: any other
name is replaced by a dated one, so nothing but a results file lands in that
folder. A file over 60 KB goes without its lap times; one that is still too big is
not sent, and chat says so.

> **Upgrading from 0.23.0 or earlier?** Those versions saved every race's
> results in both places, always. After the update both switches are off: turn
> on the ones you want.

Housekeeping:

- **Reset** wipes the session back to Waiting with fresh driver records,
  qualifying included. A race under way is ended and saved first.
- **Clear Results Cache** deletes all saved result `.txt` files on the
  server (chat confirms how many were removed). It asks first: the button is
  replaced by *Delete every saved results file on the server?* with **Yes,
  clear them** and **Cancel**, the same two-press step **End Cup** is behind.
  Once a session is over that file is the only record a league has that the
  race happened, and there is no undo. **Admin only**, for exactly that reason.
- **Clear My Results** deletes the copies saved on **your own PC** when a
  session closed, and nothing else anywhere - the server's files are untouched.
  It asks first in the same way. Open to a **moderator** as well, because a race
  director tidying up after an evening should not need the admin password to do
  it. **My Results** opens that folder; the count of what was removed comes back
  as an on-screen notice.

## Live position tracking

The race leaderboard shows the **actual running order**, not the starting
grid: a **Pos** column (P1, P2, …) sits next to **Start**, and the rows
re-sort themselves leader-first as places change on track.

Positions are decided by three metrics, in this exact order:

1. **Laps completed** - more laps is ahead. This comes from the server's own
   lap counter (`RM_Lap`), never from client telemetry, so a client cannot
   invent a lap.
2. **Checkpoints cleared** - on the current lap, more gates passed is ahead.
3. **Distance to the next checkpoint** - straight-line meters from the car to
   the center of the gate it is driving towards. Shortest is ahead.

Metrics 2 and 3 can only be measured where the physics live, so each client
computes its distance to the next gate every frame and reports
`{ lap, checkpoints, distance }` to the server roughly **3 times a second**
(and immediately after clearing a gate, which is when places actually change).
Reports are validated and stored but **never broadcast on their own** - the
race tick loop re-sorts the field, stamps every driver with their position
integer and pushes the whole ordered array to all clients every **~300 ms**,
so a full grid costs a fixed handful of messages per second no matter how many
cars are running.

Classified finishers hold the top places by finish time, drivers still
circulating follow in running order, and DNF/disqualified drivers sit at the
bottom. The leaderboard flashes a green ▲ or red ▼ next to a driver who has
just gained or lost a place, and your own distance to the next checkpoint is
shown in the app header while you race.

## Time behind

Every board carries a **Gap** column: how far behind this driver is. The
broadcast board adds **Int**, the gap to the car directly ahead rather than to
the leader.

**It is measured, not estimated.** A gap here is the subtraction of two readings
off one clock - the server's `race.time`, which every finish and every lap is
already stamped from - taken at the **last checkpoint both cars have actually
reached**. Nothing is interpolated from speed or distance, so there is no figure
on screen that the mod cannot point at two timestamps for.

That has one consequence worth knowing before you commentate off it: **the gap
refreshes when the follower reaches a checkpoint, not continuously.** On a
twelve-gate circuit at ninety seconds a lap that is roughly every seven seconds.
It is finer than the sector timing a televised race shows, but it is not a
ticking number, and a leader pulling away mid-sector will not move it until the
car behind reaches the same gate.

**It works on branch layouts**, which is the reason it is built this way rather
than from track position. A [branch gate](#branch-gates-two-ways-through-a-checkpoint)
is another way through a checkpoint that already exists, so two cars at opposite
ends of a head-on oval have cleared the same checkpoints and their splits
subtract correctly. A gap built from distance would have them minutes apart.

### What each session measures

- **A race** is scored on the clock, so the gap is the split difference above.
  A finisher's gap is their finish time behind the winner's - the flag is
  stamped as a checkpoint like any other, so the same subtraction produces it.
- **Qualifying** is scored on the best *lap*. Two drivers who set identical
  times ten minutes apart are level, so a clock delta would rank them by when
  they went out; the qualifying gap is the difference between best laps, and the
  server deliberately sends no clock gap for a qualifying session at all.
- **A driver who is lapped** reads `+1 LAP`, not a number of seconds. The split
  subtraction across a lap boundary is a real figure that means nothing, and it
  is the one reading on these boards that would actively mislead. **Lapped means
  the leader is past you on the road**, not that its lap counter is ahead: the
  leader taking the line does not put the whole field a lap down until each car
  crosses it too.
- **A retirement or a disqualification** has no gap. They are classified by a
  ruling rather than by where they got to.

### Accuracy

Displayed to a tenth, and that is the honest limit rather than a display choice.
The server stamps a checkpoint when the client's report **arrives**, so a driver
on a 120 ms connection reads about a tenth behind one on 20 ms. Real clock sync
between clients would be a much larger change than this feature is worth, and
the plugin already settles finish order the same way - by arrival, deliberately,
so that the same input always produces the same result.

A gap is never shown as negative. If the order has changed since a driver's last
checkpoint - they were ahead when they passed it and have been overtaken between
there and here - it reads `+0.0`, which is what "too close to call" looks like.

### Lap times and the server's clock

A lap time is measured in the driver's own game, to the thousandth, and sent to
the server. The server also times every lap itself, line to line, to about a
tenth. **A lap time more than 5 seconds quicker than the server measured is not
counted**: it sets no best lap, qualifying time or lap record. The lap still
counts toward the distance, the driver is told both times, and so is race
control.

- The 5 seconds are for lag as a car crosses the line and for a game that
  stutters, both of which make an honest lap look short to the server. Change
  them with `lapTimeSlack` in `config.json` (0 to 60, `0` turns the check off).
- It catches a time that was not driven. It does **not** catch one shaved by a
  second or two, and it does not check practice times.
- Finishing order never depended on it: that is the server's clock alone.

**The server's clock runs in real time.** Race times, gaps, timed races, timed
qualifying, ghosts, penalty windows, derbies and drag timeouts all go by it.

- **Race times read longer than they did in older versions, because those were
  too short.** The clock used to run slow, by about 9% on the server it was
  measured on: laps adding up to 1:47.8 were filed as a race time of 1:38.2, and
  a ten minute race ran for eleven. Lap times were always right. Results files
  already written are not changed.
- **The lap check above is stricter for the same reason.** The slow clock gave a
  90 second lap about 8 seconds on top of the 5.
- If the server freezes, the clock moves on by 2 seconds at most for each freeze.
  Any more could cost a driver an honest lap time, or use up a countdown at once.

### What it costs

Nothing that shows up on a race night, and it was built to that constraint:

- **No new network traffic in either direction.** The client already fires a
  checkpoint report on the frame after every crossing, because the running order
  needs it; the server simply notes what the clock read when one arrives. The
  broadcast grows by two numbers per driver.
- **No new work per frame or per tick.** The two subtractions happen inside the
  loop that was already stamping positions on the sorted field.
- Measured on a 20-driver, 20-lap, 12-gate race: **3.4 microseconds per
  broadcast**, three broadcasts a second - about a hundred-thousandth of one
  core - and **150 KB** of split times held for the whole race.

## Display names

BeamMP calls a guest something like `Guest_4471`, which makes for an
unreadable leaderboard and a worse results file. An admin can give any driver a
readable name from the **Admin** tab: the panel lists everyone connected with
their real name, a box, **Set**, and **✕** to clear.

The name is **display only**. Timing, checkpoints, scoring and the starting grid
all key on the BeamMP player id exactly as before - an alias is never used as a
lookup, so renaming somebody mid-session moves nothing but the text on screen.

**Names are saved on the server.** Every name an admin sets is written to
`Resources/Server/PhoenixRM Server/Data/roster.json` as a **saved driver** - an id,
the name, the BeamMP name that connection was using at the time and, for a
player logged in to BeamMP, their account id. They live through Start Quali,
Generate Grid, a whole race, **Reset**, a second race after that, and the server
going down and coming back up.

The roster is also what cup points hang off, so a saved driver is an identity
for a whole season, not just an evening.

### Who is who

**A guest is never assigned automatically.** BeamMP gives a guest a fresh random
name - a different one each time the same person joins - so a guest name
identifies nobody. The server cannot tell a returning guest from a stranger, and
it does not try:

> Matching on a guest name would miss a returning driver almost every time, and
> on the occasion two people were ever issued the same one it would hand a
> stranger somebody else's name **and their championship points**. Losing points
> is recoverable; giving them to the wrong person quietly is not.

**A logged-in player is recognized once an admin has assigned them.** Logging in
to BeamMP gives a player an account id that is the same on every join and that
only their account can present. The first time an admin names or assigns a
logged-in player, their saved driver remembers that account. From then on they
get their name, their driver and their cup points back the moment they join,
after a reconnect or a server restart, with nobody touching the panel. Only the
account id is matched, never a name, so somebody else using the same name gets
nothing.

A logged-in player is **not** reattached when somebody connected already holds
their driver (an admin gave it to someone else); they arrive unassigned and the
server console says why.

So after a restart or a reconnect, guests (and logged-in players nobody has
assigned yet) arrive **unassigned** and an admin puts them back. Two ways, both
admin actions:

- **Set their display name again** (Admin tab). A name already in the roster is
  matched rather than duplicated, so typing "Ryder" reattaches that connection
  to the saved Ryder and everything on them. Matching ignores capitalisation.
- **Assign them from the Cup tab's Drivers panel**, which lists everyone
  connected beside a dropdown of saved drivers. This is the better route when
  you cannot remember the exact spelling, or when a driver has no name yet.

**Either one gives a returning guest the session they left**: the laps they had,
their qualifying time, heat and transfer, and their seat in a drag tournament.
Do it before pressing **Put in**. The driver who left stays on both lists,
marked **(left)**, until the next grid; a guest who had no display name can be
given one there first, then the same one on their new connection. Only a guest's
name can be handed on like this: a logged-in driver gets everything back by
their account, and naming somebody else as them is refused while they are in the
session.

The Drivers panel also warns how many connections are **not yet identified**, so
a full grid does not quietly race an entire round as strangers. It marks each
guest connection **(guest)**, and each saved driver tied to an account
**· auto**.

### Display names on the BeamMP nametag

**Show display names on nametags**, in the Display Names panel, appends a
driver's display name to the tag floating over their car:

    guest5961302 (Kestrel)

It is **appended, not substituted**, and that is a limit rather than a choice.
BeamMP has no server-side way to rename anybody - the guest identity comes from
their auth, and the plugin cannot reach it - so what this switches on is BeamMP's
own `setPlayerNickSuffix`, which adds text to a nametag and does nothing else to
it.

**Nothing but the text changes.** Distance fade, hide-behind-objects, color,
alpha, the spectator list, role tags: all of it is still BeamMP's, rendered by
BeamMP, obeying whatever each player has set. There is a way to take the whole
nametag over - hide BeamMP's and draw your own, which is what some mods do - and
it is deliberately not taken here. Owning the render means owning every one of
those settings, and getting any of them slightly wrong is worse for a player than
a guest number is.

The switch is **server-owned and off by default**, so every client agrees on it
and a league that has assigned no names gets nothing it did not ask for. Turning
it off takes every suffix back off, and so does leaving the server. A display
name that is the player's own BeamMP name gets no suffix, so `Ryder (Ryder)`
never appears.

**Only players running PhoenixRM see it.** A nametag is drawn on each machine
from that machine's own player list, so this is a client-side presentation rule.
Everyone connected to a server running the mod has it - BeamMP pushes the client
zip on join - but nothing outside the session is affected.

**Chat, the player list and the server console still show the BeamMP name.**
Only the floating tag changes. That is the same trade the leaderboard already
makes: an admin sees the real name beside the alias precisely so a tag can be
tied back to the session that set the lap times.

**If your server already runs a nametag mod** (BeamJoy, CEI), leave this off. The
suffix is filed under its own tag source so it will not overwrite theirs, but a
mod that replaces BeamMP's rendering entirely will not show it at all.

### Placeholders

A driver who races without being assigned is not dropped - their points go to a
**placeholder** entry named after their BeamMP name and marked as such. It is
somewhere to keep points, not a claim about who they are.

When you assign that connection to a real driver, **the placeholder's points
move with them** and the placeholder is retired. So an admin who only notices
halfway through the evening loses nothing by being late.

A logged-in player is not shown as a placeholder: their BeamMP name is their
own, so their entry is listed under it like any driver and does not count as
unassigned. It remembers their account, so an unnamed regular who rejoins or
comes back next week scores into the same one rather than leaving a trail of
them. It can share a name with a driver you added for the league; **Add to
Roster** allows that, and assigning the player to the named driver still merges
their points in.

Placeholders left behind by drivers who never came back can be deleted with
**✕** in the Saved drivers list. That removes the driver and every cup point
they hold, and is only offered while nobody is connected to them.

### Unassigning

**Unassign** detaches a connection from a driver. The driver, and every point
on them, stays exactly where it is - it just stops being shown against that
connection. Clearing a display name does the same thing. Either one also stops
a logged-in player's account being recognized, or their next join would put
them straight back; assign them again to undo it. A disconnect changes nothing.

**Ending a cup does not clear the roster.** Names are not cup property.

- **Fallback** - a driver with no name set simply shows their BeamMP name. It
  can never render blank.
- **Validation** - 3–20 characters, letters, digits, spaces and `- _ .` only.
  ASCII only, because the results file lays out fixed-width columns and Lua pads
  by bytes, so one accented character would shear every row below it.
- **Collisions and impersonation** - a name already in use, as an alias *or* as
  someone's BeamMP name, is refused; so are `admin`, `server`, `host`,
  `console` and anything starting with `guest`. A BeamMP name cannot be
  refused, though: a player whose account name matches a display name already
  given to somebody else still joins under it, and the two read the same until
  an admin renames one.
- **Every attempt gets an answer** - the name applies, or a notice says why not.
- **A recycled session id never inherits a name or a driver.** BeamMP hands ids
  out again after a disconnect; if a different player turns up on one, the
  display name and the saved driver are dropped rather than passed on.
- **Nor a result.** What a driver did in a session stays theirs after they
  leave, whoever has their id by then: the board, the results, cup points, a
  qualifying time, a heat transfer, a late ruling. Back on another id, they have
  it all again, as on the same one. A guest's name changes with every join, so a
  guest who reconnects is a new driver until an admin
  [names or assigns them](#who-is-who).
- **Race and derby** - names show on the race leaderboard, the derby standings
  and the derby winner announcement.
- **Results files** - both the race and derby exports record the name the driver
  raced under, with their BeamMP name in brackets beside it (left out when the
  two are the same), so a file is readable *and* still traceable back to the
  session that set the times. Results are a snapshot: renaming somebody later
  never rewrites a file already written.

## League regulations

Several rule systems layer on top of the session flow above. All of them are
off by default, so a plain race night behaves exactly as it always did.

### Vehicle reset limits

**Max resets** (Race settings, admin only) decides how many vehicle
resets/repairs each driver gets per session:

| Value | Meaning |
|-------|---------|
| `-1` | Unlimited - the default |
| `0` | No resets at all: the reset button does nothing |
| `N` | `N` resets; every press after that is blocked |

The field applies itself as you type (see [Settings apply
themselves](#settings-apply-themselves)), so an **empty** box means "still
typing" and is never sent - `-1` is how you ask for unlimited.

The BeamMP server never sees a reset happen, so the **client** polices it.
Every reset inside the allowance is counted and reported (the leaderboard
gains an `Rst` column showing `used/allowed`). One press of Recover is one
reset, however long it is held: from BeamNG v0.40 a held Recover resets the
car twice (in place after half a second, then where the rewind ends), and the
pair counts once. Once the allowance is gone the
reset **inputs themselves are switched off** through BeamNG's input action
filter - pressing reset/recover does nothing at all, the car never resets,
and the driver simply keeps racing. As a fallback for reset paths the filter
cannot see, any reset that still slips through is undone: the car is put
straight back on the position and orientation it held a moment earlier.

Blocked attempts are still reported to the server and recorded in the results
file (`3/3+2` for a driver who kept pressing R after running out), but the
live `Rst` counter is clamped - it only ever shows `used/allowed` and can
never exceed the limit. Nobody is disqualified for a blocked attempt. The
limit is locked once a countdown or race starts.

**Reset mode** (Race settings, admin only) decides what a *legal* reset does
while racing:

| Mode | Behavior |
|------|-----------|
| **In place** | BeamNG's normal repair-where-you-stand (the default), turned to face the way you were driving |
| **Last checkpoint** | The car is respawned at the last checkpoint it crossed, facing the direction of travel |

**In place faces the way you were driving.** The mod keeps the direction the car
was last driven in, sampled only while it was moving forward at speed with its
nose along its path, so a spin, a slide or reversing never counts. A car more
than 45 degrees off that is turned where it stands. Before the car has been
driven (or far from where it last was) the next checkpoint decides: along the
road route where the map has one, else straight at the gate.

The turn is made a moment **after** the reset, and checked again for about a
second: BeamNG's recovery (Insert) places the car over several frames and could
put the spun heading back after an immediate turn. It is never applied to a car
that is already moving off, and R and Insert behave the same during a session.

**Only during a race or qualifying session.** Outside one, including practice,
a reset is entirely BeamNG's own: R repairs in place, Insert rewinds.

Last-checkpoint mode applies whether or not resets are limited; before the
first checkpoint of a session it falls back to in-place. Like every
regulation it is locked once the countdown starts.

**Refuel on reset** (beside Reset mode, admin only, on as shipped). BeamNG
refills the tanks on every reset, in place or at the last checkpoint. Switched
off (**Keep fuel**), a reset during a race or qualifying session puts the fuel
back to what the car had just before it: a reset is never a free fill. Fuel is
still taken on at a [pit stop](#pit-services-fuel-tires-and-repair). Locked once the countdown starts,
like the mode. `"resetRefuel": false` in config.json sets the server's default.

The respawn height comes from the road the car drove over when it crossed the
gate, not from the gate's own height. A gate that ended up sitting on an arch,
bridge or sign over the track still respawns cars on the track under it, at the
ride height the car went through at.

Two details keep a spent allowance from turning into a stuck car. BeamNG
reports every teleport as a vehicle reset, including the ones the mod performs
itself, so the car being put back - and being stood on its grid slot - is
recognized as the mod's own doing and never counted, blocked or reported.
And because the reset key repeats while it is held, the block is applied to
every press but the notice, the console line and the server report are limited
to one a second.

#### Reset penalty

**Reset penalty** (beside Refuel on reset, admin only) is off as shipped.
Switched on, a reset in a race costs the driver. It works with or without
**Max resets**: the allowance decides whether a reset happens at all, and this
decides what a reset costs. A blocked reset costs nothing.

| Setting | `config.json` key | Default | What it does |
|---------|-------------------|---------|--------------|
| Reset penalty | `resetPenalty` | `false` | Switches the rule on |
| s | `resetPenaltySeconds` | `5` | Seconds a reset under green costs, 0-60 in steps of 0.5 (0: no time, only the caution rule) |
| Serve | `resetPenaltyServe` | `"required"` | **Required**, **Optional** or **Race time**, as in [Serving penalty seconds in the pits](#serving-penalty-seconds-in-the-pits) |
| within (laps) | `resetPenaltyLaps` | `1` | Laps to serve it in, when required, 1-20 |
| Under caution | `resetPenaltyTail` | `true` | **Tail of lap**, or **Seconds** (the same as under green) |
| Resets before the call (s) | `resetTailBefore` | `10` | With **Tail of lap**: resets this long before a caution is called are treated as resets under it, 0-60 |

It applies only to a race under way, to a car racing: not in qualifying or
practice, not on the grid or the pace lap, and not to a car being put in
mid-race. Like every regulation it is locked once the countdown starts.

**Under green: go to the pits.** The driver gets
`RESET PENALTY: +5.0s - serve it in the pits within 1 lap`, the seconds go on
their time, and race control is told. With **Required** they must stop in a
[pit stall](#pit-stalls) by the end of the next lap: a reset on lap 4 can be
served on laps 4 and 5. The stop holds for its services plus the seconds owed,
exactly as a cut penalty is served. Past the window with the seconds still
owed, the driver is told, the board shows `PIT ✕`, and they are
`Disqualified - Penalty Not Served` at the flag. Each reset adds its seconds and
starts the window again. The server cannot make a car pit "immediately": one
lap, the shortest window, is as close as it gets. **Optional** lets a stop
serve the seconds and puts any left on the race time; **Race time** just adds
them. **Required** needs a layout with pit stalls, and runs as Optional without
one, as the panel warns.

The reset's seconds are kept apart from track-cut seconds: a stop serves the
reset's seconds even when the cut rule's **Serve in pits** is off, and only
the reset's own seconds count toward its window. Race control removing time
(**Remove time**) takes it off the reset's seconds first.

**Under caution: to the tail of your lap.** A reset while a caution is out (or
while the field is racing back to the line) costs no seconds. Instead the car
goes to the back of **its own lap** on the frozen board, as
[taken at the tail](#taken-at-the-tail) works for a lap back. The driver gets
`RESET UNDER CAUTION`, an `OUT OF POSITION: you reset, so drop back behind
Cara` line on the HUD, and **&#9888; reset: to the tail** on the board. Any car
it passes while dropping back owes nothing, and a car that passed it is told
`No need to give the place back`. Once it is there it gets **IN POSITION: you
restart P8 at the tail of your lap**. Not there when the green falls, it gets
the seconds instead, as under green. A car whose place has not locked yet, or
that reset in the pits, goes to the tail once it locks or rejoins. A pit stop
does not undo it: a car sent to the tail that then pits goes back there when it
rejoins. A caution withdrawn before it went official (the green given while the
field was racing back to the line) sends nobody to the tail, so those resets
cost the seconds after all.

**The crash that caused the caution.** Cautions are called by hand, so the cars
in the crash have usually reset before the call: under green, with the
seconds. When the caution is called, every reset in the **Resets before the
call** seconds before it is treated as a reset under caution: its seconds are
taken back (`CAUTION: your reset penalty (5.0s) is taken back`) and the car goes
to the tail of its lap. Several cars go back in the order they reset. Set it to
0 to keep the seconds for those resets. Race control can still put any of them
where it wants with [Placing a car under caution](#placing-a-car-under-caution),
which settles that car: it is no longer watched for the tail.

**The results file** states the rule under the header, for example
`Reset penalty: +5.0s, served in the pits within 1 lap or disqualified; under
caution the tail of their lap (and resets 10s before the call)`. Each reset's
ruling is in the race control block, and a pass on a car that reset is marked
`not owed: reset to the tail`.

### Checkpoint skips (track cuts)

**Checkpoint skips** (admin only, under **Race → Resets and penalties**, beside **Max
resets** and **Reset mode**) is off as shipped. Off, a
driver who cuts the track and crosses a checkpoint ahead of the one they are
due (CP 1 straight to CP 3) gets nothing for it: the car stays armed on the gate
it missed until it drives back through it, exactly as it always has.

Switched on, the cut is seen. The car is moved on past the gate it actually
crossed, so it is not left stuck, and the skip costs a **warning**, then the
**penalty** you chose:

| Penalty | What a penalised skip costs |
|---------|-----------------------------|
| **Time** | Seconds added to the driver's race time. Shown on the board, and counted in the final classification |
| **Lift** | The driver is told to lift off the throttle for a few seconds, then carry on racing. Not served within the serve window, or still owed at the flag, it becomes the seconds instead |
| **Lift + time** | Both: the seconds at once, and a lift to serve as well (an unserved lift adds its seconds on top) |

| Setting | `config.json` key | Default | Range |
|---------|-------------------|---------|-------|
| Checkpoint skips | `enableCheckpointSkipPenalty` | `false` | on / off |
| Warnings | `checkpointSkipWarningsAllowed` | `1` | 0-99. `0` penalises the first skip |
| Penalty | `checkpointSkipPenaltyType` | `"time"` | `"time"`, `"lift"`, `"liftAndTime"` |
| Penalty per skip / If not served (s) | `checkpointSkipPenaltySeconds` | `5` | 0.5-300, in steps of 0.5 |
| Lift (s) | `checkpointSkipLiftSeconds` | `3` | 0.5-30, in steps of 0.5 |
| Serve within (s) | `checkpointSkipLiftWindow` | `30` | 5-300 seconds of green-flag running |
| Serve in pits | `checkpointSkipPitServe` | `"off"` | `"off"`, `"optional"`, `"required"` (see [Serving penalty seconds in the pits](#serving-penalty-seconds-in-the-pits)) |
| within (laps) | `checkpointSkipPitLaps` | `3` | 1-20: laps to serve them in, when required |
| Unserved | `checkpointSkipLiftUnserved` | `"time"` | `"time"` (the seconds), `"black"` (a [black flag](#black-flags)) |
| (not in the panel) | `checkpointSkipMaxGates` | `2` | 1-5: how far ahead, in gates, a crossing still counts as a skip |
| Track limits | `trackLimits` | `false` | `true` makes leaving the paved track with the speed kept cost (see [Track limits](#track-limits)) |
| Warnings | `trackLimitWarnings` | `3` | 0-99. `0` penalises the first time |
| Speed kept (%) | `trackLimitKeep` | `65` | 0-100: how much of its speed a car must keep for it to count, `0` counts every one |
| Pit stops | `pitStopsRequired` | `0` | 0-10 mandatory stops in a race, 0 off (see [Mandatory pit stops](#mandatory-pit-stops)) |
| If missed | `pitStopMissed` | `"dsq"` | `"dsq"` (disqualified at the flag) or `"time"` |
| + s per stop | `pitStopPenaltySeconds` | `30` | 1-600, in steps of 0.5, per missing stop under `"time"` |
| Wrong stall | `pitWrongStallSeconds` | `5` | 0-60, in steps of 0.5: added to a stop in another driver's [assigned stall](#assigned-pit-stalls), 0 off |
| Pit repair | `pitRepairSeconds` | `5` | 0-120, in steps of 0.5: a stop's repair (see [Pit services](#pit-services-fuel-tires-and-repair)), 0 free |
| Tires | `pitTireSeconds` | `1.5` | 0-30, in steps of 0.5: each new tire at a stop, fewer than four, 0 free |
| s a set | `pitTireSetSeconds` | `6` | 0-60, in steps of 0.5: all four tires at a stop, 0 free |
| Drivers may pit for | `pitAllowFuel`, `pitAllowTires`, `pitAllowRepair` | `true` | `false` takes that service off the menu (see [Pit services](#pit-services-fuel-tires-and-repair)) |
| Tire changes | `pitTireChange` | `"single"` | `"set"` (all four only), `"pair"` (all four or a pair) or `"single"` (any, one tire included) |
| Lock strategy | `pitLockPlan` | `false` | `true`: every stop gets every allowed service, all four tires, and drivers cannot change it |
| Pit fuel | `pitFuelSeconds` | `2` | 0-60, in steps of 0.5: a stop's fuel, once any goes in |
| + s a full tank | `pitFuelTankSeconds` | `15` | 0-300, in steps of 0.5: fuel for a whole tank, prorated |
| Pit fuel limit | `pitFuelLimit` | `0` | 0-2000 liters: the most fuel a stop fills a car to, every fuel tank together (see [Pit services](#pit-services-fuel-tires-and-repair)), 0 is no limit |
| Tire wear | `tireWear` | `false` | `true` wears every driver's own tires, in and out of sessions (see [Tire wear](#tire-wear)) |
| Rate | `tireWearRate` | `100` | 10-1000 %: how fast tires wear, 200 twice as fast |
| Worn grip | `tireWearGrip` | `85` | 50-99 %: the grip a worn-out tire keeps |
| Flat when worn out | `tireWearFlat` | `false` | `true`: a tire worn to 0% goes flat (see [Tire wear](#tire-wear)) |
| Crash damage | `crashDamage` | `"auto"` | `"auto"`, `"smooth"` or `"matching"`: how alike a wreck looks on every PC, on a PhoenixMP server only (see [Crash damage](#crash-damage)) |
| Tire warm-up | `tireWarmup` | `false` | `true`: tires start cold and grip less until warm (see [Tire warm-up](#tire-warm-up)) |
| Rate | `tireWarmupRate` | `100` | 25-400 %: how much heat sliding makes, 200 twice as much |
| Cold grip | `tireColdGrip` | `90` | 50-99 %: the grip of a stone-cold tire |
| Brake heat | `tireBrakeHeat` | `false` | `true`: hot brakes warm the tires. Needs warm-up |
| Overheating | `tireOverheat` | `false` | `true`: a tire above its working heat loses grip. Needs warm-up |
| Hot grip | `tireHotGrip` | `85` | 50-99 %: the grip of a tire 40 °C or more over its working window |
| Heat changes wear | `tireHeatWear` | `false` | `true`: overheated tires wear faster. Needs wear and warm-up |
| Reset in a session | `tireResetFresh` | `false` | `true`: a driver's reset in a session or practice fits fresh, cold tires (see [Resets and tires](#resets-and-tires)) |
| Brake cooling | `brakeCooling` | `false` | `true` lets each driver set the front and rear brake cooling of their own car between sessions (see [Brake cooling](#brake-cooling)) |
| Drivers may switch off | `tireOptOut` | `false` | `true` lets each driver switch tire wear, warm-up and brake cooling off for their own car between sessions (see [Switching tires off between sessions](#switching-tires-off-between-sessions)) |
| Extra joker | `jokerExtra` | `"time"` | `"time"` or `"dsq"`: what a second [joker](#rallycross-joker-laps) run costs |
| + s each | `jokerExtraSeconds` | `30` | 0-300, in steps of 0.5, per extra run under `"time"`, 0 none |
| Joker on lap 1 | `jokerLap1` | `false` | `true` opens racing lap 1 to the joker |
| Free start | `freeStart` | `false` | `true` lets the grid go at the first countdown number (see [Free starts and jump starts](#free-starts-and-jump-starts)) |
| Jump start | `jumpStartPenalty` | `"time"` | `"time"` or `"joker"` (the joker owed twice) |
| + s | `jumpStartSeconds` | `5` | 0-60, in steps of 0.5, 0 none; also what `"joker"` falls back to |
| Reset penalty | `resetPenalty` | `false` | `true` makes a reset in a race cost (see [Reset penalty](#reset-penalty)) |
| s | `resetPenaltySeconds` | `5` | 0-60, in steps of 0.5, 0 no time |
| Serve | `resetPenaltyServe` | `"required"` | `"required"`, `"optional"`, `"off"` (race time) |
| within (laps) | `resetPenaltyLaps` | `1` | 1-20: laps to serve it in, when required |
| Under caution | `resetPenaltyTail` | `true` | `true`: the tail of the driver's lap; `false`: the seconds |
| Resets before the call (s) | `resetTailBefore` | `10` | 0-60: resets this long before a caution go to the tail too |

The `config.json` values are what the server starts with; the panel changes
them for the night. Like every regulation they are locked once a countdown or
session starts, and the server clamps every value and rounds the half-second
ones. The line under the setting says the rule in words, for example
`1 warning, then +5.0s per skipped checkpoint` or
`1 warning, then lift 3.0s (serve within 30s or +5.0s)`.

**What counts as a skip.** Only the gate a car is due is ever tested, so a
skip is looked for only when that gate was *not* crossed this frame: the next
`checkpointSkipMaxGates` gates are tested, and the first one crossed is where
the car lands. Two gates skipped at once is two skips.

- **Forward crossings only.** A gate driven against its direction never counts
  as a skip, which keeps figure-8 crossovers, shared straights, head-on ovals
  and the other lane's gates out of it. On a layout with branch gates the panel
  says so: *gates crossed against their direction are not checked for skips*.
- **The start/finish line can be landed on, never skipped**, so there is no wrap
  into the next lap. Cutting the last corner into the line is one skip; it
  completes the lap, which is a cut lap.
- **A grid behind the line** drives over the line straight after GO. Until a
  car has cleared its first gate of the session, the line is never a skip.
- **Never on an out lap**: qualifying's, a grid off the line, or the pace lap.
- **Never a reset or a teleport.** A reset in place, a reset to the last
  checkpoint, a recovery, a respawn or a vehicle switch can move the car
  through a gate in one frame: no skip is read for half a second after one of
  your own resets, or from any frame that moved the car more than 30 m.
- **Never the joker route or the pit lane**, which are not checkpoints.
- Spinning, reversing, or going back through a gate already cleared does
  nothing: gates behind the one due are never tested.

**Warnings first, then the penalty.** Each skip uses a warning while any are
left. Once they are gone every skipped checkpoint is penalised. A cut that
skips two gates with one warning left uses the warning on the first and
penalises the second.

**What the driver is told** (on the HUD, and in chat), and what race control
gets:

| Case | Driver sees |
|------|-------------|
| A warning | `Track Cut Warning (1/2) - next skip: +5.0s` (or `- next skip: lift 3.0s`) |
| The last warning and a penalty in one cut | `Track Cut: last warning used, +5.0s for 1 more checkpoint` |
| Time penalty | `Checkpoint skipped: +5.0s penalty (warnings used up)`, or `2 checkpoints skipped: +10.0s penalty ...` |
| Lift penalty | `Checkpoint skipped: LIFT OFF THE THROTTLE for 3.0s within 30s (warnings used up)` |
| Lift + time | `Checkpoint skipped: +5.0s and LIFT OFF for 3.0s (warnings used up)` |
| Lift served | `LIFT SERVED - carry on` |
| Lift not served | `Lift not served: +5.0s penalty` |

Race control (every logged-in admin and moderator, and the console) gets one
line each time: `[PhoenixRM] Race control: Alice skipped CP 2 on lap 3:
warning 1/2`, `... +5.0s`, `... lift 3.0s owed`, `Alice lift served`,
`Alice lift converted to +5.0s`.

**Serving a lift.** While a lift is owed the HUD holds
`LIFT OFF THE THROTTLE: 3.0s - 22s to serve`, counting down while it is being
served, with the green-flag running left to serve it in. It does not time out
like the other HUD lines: it stays until the lift is served or turned into
time. [PhoenixRM Lights](#race-lights-prm) shows the same as a meter.

- The countdown runs while the throttle is off (5% or less), the car is doing
  at least 5 m/s, the race is green, and the car is not held (a pit stop, the
  grid hold).
- Back on the throttle, the countdown pauses and keeps what is left. Off it
  again, it carries on from there.
- Below 5 m/s, or under a caution, a caution called, a red flag, the pace lap
  or a restart, it pauses the same way.
- Two lifts owed are served one after the other.

The throttle read is the driver's **input**, before the car's own aids, so a
keyboard, a pad and a wheel are all treated the same. The lift is told and
watched, not enforced: nothing cuts the throttle for the driver.

The serve window counts green-flag running only: it pauses under a caution, a
caution called, a red flag and the pace lap. Each new penalty starts the window
again. When it runs out, every lift still owed becomes `penalty seconds` each,
or, with **Unserved** set to **Black flag**, one [black flag](#black-flags).
A black flag needs a stall to be served in, so on a layout with none it is the
seconds, and the panel says so.
A lift still owed when the car takes the flag is turned into time at once,
before its place is worked out. A car that retires (DNF or DSQ) has its owed
lift dropped; its warnings and seconds stay in the results.

#### Serving penalty seconds in the pits

**Serve in pits** (beside the other checkpoint-skip rules) lets a driver clear
penalty seconds by stopping in a [pit stall](#pit-stalls). It is off as shipped.
It covers every second on the driver's time from a skip: a time penalty, the
time half of Lift + time, and a lift turned into time.

| Setting | What happens to penalty seconds |
|---------|--------------------------------|
| **Off** | They go on the race time at the flag, as before |
| **Optional** | A pit stop can serve them. Any not served go on the race time |
| **Required** | They must be served by a pit stop within **N laps** of the penalty, or the driver is **disqualified at the flag** |

**How a stop serves them.** Stop in a stall as usual. With seconds owed, the
hold is the stop's usual length (its [services](#pit-services-fuel-tires-and-repair))
**plus** the seconds owed. The HUD shows `PIT STOP: REPAIR 5s + PENALTY 5.0s`, then
`PENALTY SERVED (5.0s) - GO!`. Serving costs the same time as keeping the seconds,
but the order on the road becomes the real order and the result is no longer
provisional. A stop cut short (the session ends) serves nothing. Seconds added
while the car is held wait for the next stop.

**The window, when required.** A penalty on lap 4 with a 3 lap window can be
served on laps 4 to 7. Each new penalty starts the window again from its own
lap. Past the window with seconds still owed, the driver is told
`PENALTY NOT SERVED IN THE PITS: disqualified at the flag`, the board shows
`PIT ✕`, and a stop no longer serves anything. At the flag that car is
`Disqualified - Penalty Not Served`, ruled the same way as a missed joker. A car
that takes the flag with its window still open keeps the seconds as time.

**Required needs stalls.** It only runs on a saved layout that has pit stalls.
With none loaded it runs as Optional, and the panel says so, so a field is never
disqualified for having nowhere to stop.

What the driver sees:

- The penalty line ends `- serve it in the pits to clear it` (Optional) or
  `- serve it in the pits within 3 laps` (Required).
- The `CUTS` readout shows `+5.0s (PIT TO CLEAR)` or `+5.0s PIT BY LAP 7`.

Race control gets `Alice served 5.0s in the pits` and
`Dan did not serve 5.0s in the pits in time`. The results file states the rule
under the header, and the **Track cuts** column adds `5.0s served in pit` and
`pit stop not served`.

**Cut laps.** A lap with a skip on it still counts toward the distance, but its
time is not used: no best lap, no fastest lap, no qualifying time and so no lap
record, even when the skip only cost a warning. The driver's lap readout marks
it `CUT`.

**Qualifying.** Skips are still detected, so nobody is left stuck, and the lap
is not timed (it still counts as one of the laps allowed). There are no
warnings, penalties or lifts in qualifying.

**Point-to-point stages** follow the same rules. The finish is the last gate,
and a skip that lands on it finishes the stage.

**Classification.** Between cars that finished on the same number of laps,
the order is the flag **plus** the penalty seconds. Laps completed still decide
first, so a penalty never puts a car behind one that completed fewer laps.
Penalties are left out of the order on the road, the gaps, the intervals and
the blue flag, which describe the race as it is being driven. A driver home
with a penalty is told their place as provisional
(`You placed 2nd (provisional: penalty applied)`), because a car still out can
finish inside the penalty. Cup points, heat transfers, awards and Discord all
take the same final order.

**On the board and in the results.** Next to a driver's name the board shows
`+5.0s` for a time penalty (the total, with any seconds for a
[missed mandatory pit stop](#mandatory-pit-stops) added in), `LIFT` while a lift is owed, and `W 1/2` once a
warning has been used; your own header shows `CUTS` with the same. The results
file states the rule under the header, gives each penalised car's race time as
the corrected time with `(+5.0s pen)` beside it, and adds a **Track cuts**
column: skips, warnings used, penalty seconds, lifts served, converted or owed,
and cut laps. Qualifying's lines note laps that were cut. The Discord post uses
the corrected times too.

A cut lap is still a lap completed, so the results say how many set no time for
it: `2 laps cut` beside the name on the qualifying and race boards, `3 (2 cut)`
under Laps in the Discord qualifying post, and a **Cut** column in the Discord
race post when any lap was. The [lap history](#lap-history) marks each one `x`.

### Track limits

A [checkpoint skip](#checkpoint-skips-track-cuts) is seen only when a cut misses
a whole gate. **Track limits** (admin only, under **Race → Resets and penalties**,
below **Checkpoint skips**) sees the rest: running wide, or cutting a corner
between two gates. It is off as shipped.

**It is for paved layouts.** Each driver's game reads the ground under its own
tires. It cannot see paved runoff, which is tarmac like the track, and on a dirt
track the track and the verge are the same ground. Leave it off there.

**What counts.** All of the car's tires off the pavement, on grass, dirt, gravel,
sand, mud, ice or snow, for 0.2 seconds or more, and back on with at least
**Speed kept** of the speed it left with.

- **One tire on the pavement is on the track.** Curbs and concrete are pavement.
- **A mistake that cost time is let off.** A spin or a slide that loses more
  than 35% of the speed has cost enough. A corner cut under braking keeps about
  70%, so a Speed kept much above 65 lets those off. Set it to 0 to count every one.
- A car that left at under 36 km/h (22 mph) is let off too: it is usually one
  recovering from a spin.
- In the air nothing changes: a jump counts from where the tires were before it
  until half of them are down again.
- Two times off less than 0.3 seconds apart are one.
- Off for more than 10 seconds, or past two gates, is taken to be the track
  itself and does not count. That covers a layout with a gravel section.
- **Under green only.** Never under a yellow, a caution called or out, a red
  flag, a restart or the pace lap, nor on an out lap, in the pit lane, on the
  joker route or just after a reset.

**What it costs.** Its own **Warnings** first, 3 as shipped. After those, each one
costs the penalty set under **Checkpoint skips**: the seconds, the lift or both,
with the same [serving in the pits](#serving-penalty-seconds-in-the-pits) and the
same black flag for a lift not served. Those boxes are open with either rule on,
so checkpoint skips can stay off. The lap still counts toward the distance and
sets no time, even when it only cost a warning.

- **Qualifying:** the lap is not timed. There are no warnings or penalties.
- **Practice:** the driver is told, and the lap sets no
  [practice time](#practice-times).

| Case | Driver sees |
|------|-------------|
| A warning | `TRACK LIMITS: warning 1/3` |
| The last warning | `TRACK LIMITS: last warning (3/3), next time: +5.0s` |
| A penalty | `TRACK LIMITS: +5.0s penalty (warnings used up)`, or the lift |
| Qualifying | `TRACK LIMITS: this lap will not be timed` |

[PhoenixRM Lights](#race-lights-prm) flies the black and white flag for five
seconds with the warning or the penalty, then says `NO TIME THIS LAP` until the
line.

Race control gets one line each time: `Alice off the track on lap 3 (1.2s, kept
97% of their speed): warning 1/3`. The board and the driver's `CUTS` readout show
`TL 1/3`. The results file states the rule under the header and adds
`4 off track (W 3/3)` to the **Track cuts** column.

It does not know why a car went off. For one that was pushed, race control can
[take the seconds back](#race-control).

To see why a time off did not count, look in the driver's own `beamng.log` for
`Let off on lap`: it gives the reason, the time off, the speed the car left at and
how much of it was kept. No line means at least one tire stayed on the pavement.

It costs next to nothing to run: each game checks its own car only, and the server
hears from it only when there is something to rule on.

### Black flags

A black flag tells one driver to **stop in a pit stall**. It is raised by race
control (see [Race control](#race-control)), or by a lift not served in its
window when **Unserved** is **Black flag**. Black flags are for races only.

| Setting | `config.json` key | Default | Range |
|---------|-------------------|---------|-------|
| Stop (s) | `blackFlagSeconds` | `10` | 0-120: seconds held on top of the usual 5 s stop. `0` is the usual stop alone |
| within (laps) | `blackFlagLaps` | `3` | 1-20: laps to make the stop in |

They are under **Race → Resets and penalties**, locked once a session starts like every rule,
and kept in [rulesets](#rulesets).

**Serving it.** Stop in a stall as usual. The car is held for the stop's usual
length, plus the penalty seconds it owes if [Serve in pits](#serving-penalty-seconds-in-the-pits)
is on, plus the black flag's seconds: `PIT STOP: REPAIR 5s + BLACK FLAG 10s`, then
`BLACK FLAG SERVED - GO!`. The car is serviced as at any stop. A stop cut short
serves nothing, and one raised while the car is held waits for the next stop.

**The window.** A flag raised on lap 4 with 3 laps can be served on laps 4 to 7.
A second flag adds its seconds to the one out, so one stop serves both, and
starts the window again. Past it, the driver is **disqualified at once**
(`Disqualified - Black Flag Ignored`) and goes to spectate. A car that takes the
checkered flag with its window still open has the stop it did not make put on
its race time: the flag's seconds plus 5.

**It needs stalls.** With no saved layout with pit stalls loaded, race control's
Black flag button is off and says why, and an unserved lift is the seconds.

**What the driver sees.** A black `BLACK FLAG` band saying what to do, by when
and why, the same line on the HUD until the flag is served or withdrawn, a black
flag in the header, `BLACK FLAG` in the driver bar, and black lamps in
[PhoenixRM Lights](#race-lights-prm). The board shows `BLACK` beside the name,
and the [broadcast feed](#broadcast-feed) has `blackFlag`.

### Race control

During a race, admins and moderators get a **Race control** strip under the
session controls (one who is racing presses **Full panel** first, see [Racing as an
admin](#racing-as-an-admin)): pick a driver, then

- **Black flag** raises one, with the seconds typed beside it (empty: the rule's).
- **Clear** withdraws one. The driver is told `Black flag withdrawn`.
- **Disqualify**, then **Yes, disqualify**: nothing undoes it until the race is
  over ([Reinstate](#late-rulings)). A car on track is ruled out and goes to
  spectate, told `DISQUALIFIED` rather than shown the checkered flag. A car
  already home is ruled out where it stands. The last car on track out ends the
  race.
- **Put in** puts a driver in mid-session (races and qualifying): one who
  disconnected and came back, one who retired, or one who joined after the
  start. See [Putting a driver in](#putting-a-driver-in).
- **Give lap** and **Take lap** change one driver's lap count. See
  [Giving and taking laps](#giving-and-taking-laps).
- **Add time** and **Remove time** put seconds on a driver's race time, or take
  them off. See [Time penalties by hand](#time-penalties-by-hand).
- Under a caution, **&#9650;**, **&#9660;** and **Move to P** move a driver
  to another place in the frozen order. See
  [Placing a car under caution](#placing-a-car-under-caution).
- **Contacts**, under the strip, lists who touched whom. See
  [Contacts and incidents](#contacts-and-incidents).
- **Reports**, under it, lists what drivers sent you. See
  [Driver reports](#driver-reports).

Once the race is over, the strip rules on the finished race: see
[After the race](#after-the-race).

#### Contacts and incidents

A list of every contact between two cars in a race, newest first, with the ones
worth a look marked. **Off until an admin turns it on**: Race tab, **Contacts and
incidents**, **List contacts**, between sessions. While it is off no game watches
for contacts.

> **It only lists.** It never gives a penalty, a flag or a score, and no driver is
> told anything. The cause is a *likely* one, worked out from speeds and angles:
> it cannot see a brake check, a block or a mistake two corners earlier. Look,
> then decide.

| Column | |
|---|---|
| **Watch** | Puts your camera on the likely cause's car. Press it again for the other one. Not while you are racing: the camera would leave your car |
| **Lap** | The lap, or both laps when the two cars were not on the same one. Hover for the race time |
| **Where** | Meters to the next checkpoint, or to the line, at the touch |
| **Drivers** | Both, and under them what came of it |
| **Grade** | Light, medium or heavy, by closing speed |
| **Seen by** | *Both games*, or *one game* |
| **Likely cause** | Who, and why: `Alice: closing 25 km/h faster, front into rear`. When neither car clearly caused it, it says *both cars* |

A contact is an **incident**, marked in yellow, when it was medium or heavy, or
when within 5 seconds a car in it:

- **spun**: turned more than 60 degrees and slid sideways or backward;
- **left the track**: every wheel on looser ground than it was on, asphalt to
  dirt or dirt to grass. A track whose edge is the same as its surface never says
  this, and neither does a car that lands on another paved road;
- **stopped** for a second or more. A stop in the pit lane does not count, on a
  layout with a pit entry and a pit exit;
- **reset**;
- **lost a place**, outside the pits.

**Incidents only** hides the rest, and **Hide** folds the list away.

**A contact one game alone saw** is listed in gray and marked *one game*. It is
never an incident and names no cause: with lag, a hit can happen on one screen
and not on the other.

Left out: anything under a caution or a red flag, on the pace lap, in qualifying,
or with a ghosted car. The crash that brings a caution out is listed. The list
stays after the flag until the next race starts. It is not in the results file,
nor on the [race control page](#race-control-page).

| Setting | `config.json` | |
|---|---|---|
| **List contacts** | `incidentList` | Off as shipped |
| **Medium from**, **Heavy from** | `hitMediumKph`, `hitHeavyKph`, 1-300 | Closing speed in km/h, 20 and 45 as shipped. [Hit scores](#hits-and-takedowns) use the same two |
| **Incident within** | `incidentSeconds`, 1-15 | 5 seconds as shipped |

Either admin tier can set them. They are kept in [rulesets](#rulesets), and are
under `prm settings hits` on the [server console](#the-server-console).

It has not been run in the game yet. How often two games agree on a contact under
real lag has not been measured either: see
[Contacts between cars](#contacts-between-cars-test-build).

#### Giving and taking laps

A failsafe for the lap counter, for example a lap back the
[free pass](#the-free-pass-lucky-dog) or [laps back](#laps-back) did not
hand over. Pick the driver, then **Give lap** (+1) or **Take lap** (&minus;1). It
is for a car racing on a circuit, after the pace lap. It is not the race
distance's **+1 lap** and **&minus;1 lap** beside the caution buttons: those
change the race for everyone.

- **Under green the lap counts at once.** The driver's lap counter moves, and
  the board places them by their new race distance. They are told
  `LAP GIVEN BACK BY RACE CONTROL` (or `LAP TAKEN`) with the lap they are on.
  A lap is never taken below lap 1.
- **Under a caution a lap given is taken at the tail, as the free pass's is.**
  A lapped car is wherever it is on the road, often right behind the leader,
  and a lap it never drove would put it in the lead at the green. So the board
  puts it at the tail of its new lap at once, the driver gets the
  **LAP BACK AWARDED** notice and the car to drop behind, and the lap counts
  once the car is there ([Taken at the tail](#taken-at-the-tail)). If it is not
  there by the green, the lap is not credited. Give it again after the green
  and it counts at once.
- **Not while the field is racing back to the line**, nor to a car whose
  caution place has not locked. Wait for the caution to go official.
- **A lap is taken only under green.** The frozen order has no place for a car
  to drop to that the road agrees with.

The whole field is told, with the reason if one was typed, and the results file
lists each change in the race control block (`Lap 12: Cara +1 lap (Free pass
missed)`). A lap given under a caution is also listed with the caution's lap
credits (`Race control, caution 2: Cara +1 lap`), marked `NOT credited` if the
car never reached the tail.

#### Time penalties by hand

Type the seconds in the box beside **Add time** (5 when it is empty), then
**Add time** or **Remove time**. In the race control page the box takes whole
seconds; in the panel, steps of half a second.

- **Added**, the seconds join the driver's other penalty seconds (a checkpoint
  skip's, a jump start's). Everything that shows a penalty includes them: the
  timing table's `+5.0s` badge, the board's order once the driver is home, the
  results file and Discord. With
  [Serve in pits](#serving-penalty-seconds-in-the-pits) on, they can be served
  in a stall like any other penalty seconds, and under **Required** the window
  starts again.
- **Removed**, they come off the driver's penalty seconds, then off a missed
  [mandatory stop](#mandatory-pit-stops)'s, never below none: it is never a
  time bonus. **Remove time** is off for a driver with no penalty on.
- **A driver already home can be penalised** while the race runs, and the board
  places them again on their new time. Once the race is over, use
  [After the race](#late-rulings).

The field is told (`TIME PENALTY for Bob: +10.0s (Unsafe rejoin)`), the driver
gets a penalty notice, race control hears the total, and the results file lists
it in the race control block.

#### Placing a car under caution

While a caution is official, race control can set the restart order by hand: a
car that lost its place in a wreck, or a lock that came out wrong. Pick the
driver, then **&#9650;** or **&#9660;** to move them one place, or type a place and
press **Move to P**.

- **Within the driver's own lap.** The frozen order puts laps first, so a place
  on another lap is refused: give or take a lap to move a car between laps.
- **The cars passed move one place the other way.** Moving P5 to P2 puts the old
  P2, P3 and P4 at P3, P4 and P5.
- **A pass under caution between the car moved and the cars it went past is
  settled.** Race control has ruled on that order, and the results file says
  `not owed: race control placed them`.
- **At the green the board goes back to the road**, as at every restart. The
  field is told the new order, and the driver is told
  `RACE CONTROL: you restart P2. Take that place on the road by the green.` A
  car ahead of them on the road that is now behind them on the board is
  watched as for a pass under caution, and told to give the place.
- **Not** while the field is racing back to the line, to a car whose place has
  not locked, or to a car in the pits ([Pitting under
  caution](#pitting-under-caution)): it is placed as it rejoins.

#### Putting a driver in

A driver who disconnects mid-race is out (DNF). When they reconnect, they and
race control are told they can be put back in; the list in Race control marks
them `out, lap N`, and a driver who never entered `not in`. Once they are in a
car, **Put in**:

- **They carry on from the lap they left** with the laps, resets and joker runs
  they had (a newcomer starts on lap 1), matched by name, whatever player id
  they came back on. A guest comes back under a new name: give them their
  [display name](#who-is-who) first, or they start as a newcomer.
- **Their lap starts at the start/finish line.** They are told `YOU ARE IN` and
  drive to the line; the gates on the way count for nothing. The crossing starts
  the lap: nothing is completed or timed by it. In qualifying it starts a timed
  lap.
- **They drive the same distance as everyone else.** The drive to the line counts
  in place of the pace lap, or of qualifying's out lap: a newcomer has the whole
  race to drive, or the full allowance of timed laps. If the pace lap is still
  running when they cross the line, they are on it, like the field.
- **Their car is a ghost until the line**, and after it is ghosted as after a
  [reset](#reset-ghosting) until clear of the field. The list shows them
  `to the line`.

Refused, with the reason in chat: a point-to-point stage, a driver offline, with
no car, already in, finished, disqualified, spectating or in another heat.

An optional **reason** (40 characters, plain text) goes to the field in chat and
into the results: `Disqualified - Avoidable contact`. Without one it is
`Race Control`. Each ruling is told to the field and to race control, and the
results file lists them under the header:

```
 Race control (black flags: stop 10s, within 3 laps):
   Lap 4: Alice black flag, 10s (Avoidable contact)
   Lap 5: Alice black flag served
   Lap 7: Dan disqualified: Black Flag Ignored
```

A disqualified driver is classified `DSQ`, scores nothing in the cup, sets no lap
record and never transfers from a heat, as any other disqualification. The
server checks every ruling again, and a refusal (no stalls, a driver not on
track) is answered in chat.

### After the race

Race control can still rule on a race once it is over. Results can also stay
**provisional** for a while, and drivers can **report** each other to race
control. This is for races, heats and the feature. Qualifying, derbies and drag
are final as they end, and a race stopped with
[Restart from grid](#restart-from-grid) is left to its rerun.

As shipped, results are final at the flag and drivers cannot report. Ruling on a
finished race needs neither setting. Both are on the Race tab, under **After the
race**:

| Setting | `config.json` | |
|---|---|---|
| **Results provisional for** | `reviewMinutes`, 0-120 | Minutes until a race's results are final. `0` as shipped: final at the flag |
| **Driver reports** | `driverReports` | Off as shipped |

Either admin tier can change them at any time, during a race too. They are kept
in [rulesets](#rulesets), and are `review-minutes` and `driver-reports` on the
[server console](#the-server-console) (`prm settings race`).

#### Late rulings

When a race ends, the **Race control** strip becomes **After the race**. It stays
until the next grid, qualifying or **Reset**. Pick a driver (one who has left
too), type a reason if you like, then:

| Button | |
|---|---|
| **Add time**, **Remove time** | The seconds typed beside it, onto a finisher's race time or off their penalty seconds, never below none |
| **Give lap**, **Take lap** | One lap, for a finisher. Never more than the most laps anyone ran, and not on a point-to-point stage |
| **Disqualify** | Does not ask first, because **Undo** takes it back |
| **Reinstate** | Takes back any disqualification, one from during the race too. A driver it sent off the track is a DNF, not a finisher |
| **Undo** | Beside each ruling: takes it back, as if it had never been made |

Chat tells everyone where it leaves the driver (`After the race: Alice +10.0s time
penalty (Contact). Now P4, was P1.`), the driver gets a notice, and the results
file lists it with race control's other rulings.

**Whatever took the first result gets the new one:**

- **The board and the [results file](#where-results-go).** The file is written
  again under its own name, on the server and on admins' PCs. If somebody edited
  the server's copy by hand, that one is left alone and the new one gets a name of
  its own.
- **The [cup](#cup-points).** The round is scored again, on the points tables it
  was scored on. If the cup was ended or the round dropped since, its points stay
  as they are and race control is told.
- **A heat's transfers**, so the feature's grid is right. Chat says who moved in
  or out.
- **[Lap records](#lap-records).** A disqualified driver's record from that race
  comes off, and the one it beat goes back.
- **[Lap history](#lap-history).** The drivers' order follows. The laps stay as they
  were driven.
- **[Discord](#posting-results-to-discord).** The race's post is edited.
- **The [League Manager](#sending-results-to-the-league-manager)** gets a
  corrected copy: see
  [Provisional and corrected results](#provisional-and-corrected-results).

With **Results provisional for** at 0, the header then says `RESULTS CORRECTED`.

#### Provisional results

With minutes set, a race's results stay provisional that long:

- Every panel counts it down (`PROVISIONAL · FINAL IN 9:46`). Chat, the results
  file, the Discord post and the [overlay](#the-overlay) say provisional too.
- **They are final** when the time runs out, when you press **Make final**, or as
  soon as the next grid or qualifying is called, the session is reset, or a map
  switch or an update starts. A derby or a drag pass does not end it.
- **+5 min** gives race control longer, up to 120 minutes.
- The cup, the lap records and Discord take the results at the flag, and are put
  right by each ruling. Only the League Manager waits until they are final.
- Once final, they can still be corrected until the next grid.

**If the server stops first**, the results stand as they were, and the file and the
Discord post still say provisional.

#### Driver reports

With **Driver reports** on, everyone in the race gets a **Report** button, in the
Race Entry row and in the small bar, until the results are final (until the next
grid, with no minutes set). Pick a driver, say what happened if you like (80
characters), then **Send**. During the race it goes with the lap you are on. After
it, you can type the lap.

**Only race control sees a report**: in chat, and in the **Reports** list under the
strip, with the lap, both drivers, what was written and, while
[List contacts](#contacts-and-incidents) is on, the last contact between them. The
driver reported is not told, and it is not in the results. For each one:

- **Watch** puts your camera on the driver reported.
- **Rule on** picks that driver in the strip. The ruling you make there settles the
  report.
- **No action** settles it without one.

Whoever reported is told what came of it (`YOUR REPORT ON Alice: race control ruled
+5.0s time penalty (Contact).`). Taking a late ruling back with **Undo** opens the
report again. A driver can send 5 reports a race, 10 seconds apart.

### Fastest lap

The quickest lap set by anyone in the session is shown **in gold** in the Best
Lap column, so the whole field can see who holds it and when it changes hands.
The driver who sets it gets a short `FASTEST LAP - 1:31.240` notice, on the same
channel as the reset and joker messages.

The notice fires again whenever the time changes hands **or improves** - beating
your own fastest lap is announced too.

It is per session - a new race starts with nobody holding it - and it is decided
by the server, so every leaderboard agrees. Qualifying highlights the **quali
best** (the time that session is scored on); the race highlights the **race
best**.

### The ready check

Forming a grid (Generate Grid or Start Quali) used to put every entrant on a
slot and freeze them there at once, whatever they were doing: tuning, in a
menu, halfway across the map. Now it **calls** them to the grid instead.

**For a driver:**

- A **READY** button appears in the Race Entry row, with your slot
  (`Grid forming: press Ready to take slot P3`). A HUD notice says the same, so
  you see it with the app closed.
- Press it and your car goes onto your slot and is held for the start. You need
  to be in a car; the button says so if you are not.
- **Not ready** takes you back off the slot, as a ghost so you can drive away
  through the parked field. Press Ready again before the start.
- **Not ready when the session starts** means you sit that one out: you stay a
  ghost and watch, and you are called again for the next grid. Nothing is
  recorded against you; you never started.
- Joining the server while the grid is being called puts you at the **back** of
  it, right behind the last car, with a Ready button of your own. With no start
  position left there you get the rearmost empty one, until there are none.
- **Spectate, then Race again** while the grid is being called gives you your own
  slot back. If somebody has taken it, you go to the back.
- **You need a car for that**: a player who joins with no car, or was left off for
  having none, is not called when they spawn one. They press **JOIN** instead,
  which places them at the back in one press
  (see [No car, no grid](#no-car-no-grid)).

**For an admin or moderator**, beside Start Countdown:

- **Ready 5/7** counts drivers on their slots. It turns green when the grid is
  full, and chat tells you the moment the last driver readies.
- **Ready All** puts everyone still not ready onto their slots now: the old
  behavior, for when you just want to go.
- **Place**, on a driver's row, readies that one driver, for somebody whose
  panel is closed or broken.
- **Start Countdown** (or Start Race) with drivers still not ready asks first:
  *Start without Bob, Cara?* Starting with **nobody** ready is refused.
- Pressing **Generate Grid** again keeps everyone who is already ready.

On the board, a driver waiting on the call shows **Not Ready** with an amber
light, and a driver on their slot shows **Ready**.

**The derby and the drag strip are called the same way.** The READY banner at
the top of the panel is the same one in all three modes.

| | Called by | Ready puts you | Not ready at the start |
|---|---|---|---|
| **Race** | Generate Grid, Start Quali | On your grid slot, held | You sit the session out as a ghost |
| **Derby** | Form Up | On your derby slot, held | You sit the derby out: stood down where you are with driving and the engine off, so nothing loose drives into the arena, and you get control back when it ends |
| **Drag** | Stage, Practice Pass | On your lane (held, or short of the line under roll up) | Your lane is a **no-show** when the tree drops: no time, the bottom of the pass, stood down until it settles |

The admin controls are the same too: **Ready n/m** beside Start Derby or Run,
**Ready All**, **Place** on a driver's row or lane, and a confirm before starting
without somebody. Nothing starts with nobody ready. Under roll up with
automatic starting, the tree waits for every lane to be ready **and** in the
beams; if the courtesy stage runs out with nobody ready, the pass is waved off
and offered again rather than scored as everybody failing to turn up.

A driver who joins during a derby Form Up is added to the field with a Ready
button, the same as joining while a race grid is called.

**Ready check: On / Off** under **Race → Grid and heats**, and `readyCheck` in
`config.json`. One switch for all three modes. Off places everyone at once, the
old way. It applies from the next grid, form-up or pass.

### Holding the grid

Between **Generate Grid** and **GO!** every gridded car is frozen on its start
position. The freeze itself is applied by each client - the server has no
physics - but the server owns the rule and checks that it is actually working.

A car dropped onto a start position first has to fall onto its suspension, and
nothing polices it until it has come to rest - enforcing against settling makes
a car hover at the height it was dropped from, being reset every frame. Where it
settles is then what "on its slot" means.

Distances are measured **across the ground**. Stealing a start is a move
forwards; a car sagging on its suspension has not moved anywhere, and counting
that as movement is what caused the hover.

The two failures get different answers. A car that is merely *moving* on its slot
has lost its freeze and is re-pinned where it stands - no teleport, so nothing is
disturbed. A car that has actually **left** its slot is put back on it.

Each held car reports its position four times a second. A car more than
**0.5 m** from its assigned slot is put back on it, re-frozen, and the
correction is logged with the driver, the distance, the slot and the race
state:

```
[PhoenixRM] HOLD violation: Ryder was 2.50m off grid slot 4 during countdown
              (tolerance 0.50m) - pulled back, correction #1
```

Each client also watches its own car and pulls it back before the server has to,
so in practice a correction that reaches the server means the local guard did not
run. Both are driven by the car *moving*: a car standing still on its slot is
never touched, which is what lets you rev against the hold and pre-select a gear.
Corrections are rate-limited per driver so one shove does not become a storm.

The hold survives things that used to break it: a driver pressing reset on the
grid, a vehicle reloaded or respawned on the grid, and a placement that settles
too slowly all put the car back on its slot, held. A driver who resets on the
grid gets a notice saying so.

**Release is one broadcast to everybody.** No car is released ahead of another by
its position in a loop; the only spread is each client's own network latency.

**On launching:** a driver holding throttle with revs up will out-launch a driver
sitting idle, and that is intended - it is a standing start, and preparing the
launch is part of it. What the hold guarantees is that nobody is *ahead* of their
slot when the lights go out, not that everyone launches identically. One
consequence worth knowing: a car that has to be corrected is re-frozen, and
re-freezing resets the drivetrain, so that driver loses their revs and any
pre-selected gear. Only drivers whose hold actually failed pay that, and the
alternative is letting them creep.

If the server was never told where the grid slots are - an admin who built start
positions live on an older client build, so only a count was reported - it stays
out of it and the client-side guard alone enforces the hold. Loading a saved
layout always gives the server the coordinates.

#### Free starts and jump starts

Switch **Free start** on under **Race → Start** and the grid is held only
until the countdown begins. At the first number every car is let go: hold it on
the brakes, bring the revs up, and go on the green. Launches now differ, so
there are good starts and bad ones.

A car that rolls **more than 1 m forward** of where it was let go before GO has
**jumped the start**. Settling on the suspension and rolling back do not count.
The driver is told at once (`JUMP START: you moved before the green`), and the
server rules on it at GO, under **Jump start**:

| Jump start | What it costs |
|------------|---------------|
| **Time** (default) | The seconds you set (5 as shipped) on the race time, like a [checkpoint-skip](#checkpoint-skips-track-cuts) penalty: servable in the pits when [Serve in pits](#serving-penalty-seconds-in-the-pits) is on. `0` is no penalty |
| **Double joker** | The [joker](#rallycross-joker-laps) owed **twice** (`JUMP START: take the joker twice`). One run of the two at the flag is `Disqualified - Missed Joker`. The seconds apply instead when no joker lap is armed, or the race is too short for two runs (two laps with lap 1 closed) |

Pick **Time** where the joker is the shorter way round: taking it twice would
be no penalty there.

- Races only: qualifying is held as always, and a [pace lap](#pace-lap) start
  has no countdown, so the switch does nothing with one.
- A jump in a countdown that is called off is forgotten.
- Race control is told, and the jump goes in the results file's race control
  block. The header says `Start: free, a jump start +5.0s`.
- `freeStart`, `jumpStartPenalty` (`"time"` or `"joker"`) and
  `jumpStartSeconds` (0-60, in steps of 0.5) in `config.json`. Kept in
  [rulesets](#rulesets), and locked while a session runs.

### Reset ghosting

A driver who resets mid-session used to reappear **solid and stationary**,
often in the middle of the racing line, and whoever arrived next drove into
them. Reset ghosting removes that: for a few seconds after a reset the car has
no vehicle-to-vehicle collisions, in **both** directions - it cannot be hit and
it cannot hit anyone. Collisions with the **world and the terrain are
untouched**, so the car still sits on the road and still hits the scenery.

Everyone else sees the ghosted car go **translucent**, then fade back to solid
over the last second as a warning that contact is about to resume. The ghosted
driver gets a countdown of their own in the app. A player who is only watching
sees it solid: see [Broadcast board](#broadcast-board-spectators).

It is on by default and applies during a race **and** during qualifying
resetting into somebody is the same physical problem in both.

**Every ghost survives a reset.** A reset reloads the car's physics, which
drops the game's ghost switch on that car, on every client. Each client puts it
back the moment it sees any ghosted car reset, its own or a rival's, and checks
every ghosted car again every two seconds. Before this a rival who reset during
ghost qualifying (or while finished, or a bystander) became solid on other
drivers' screens for the rest of the session, while every display still said
ghost.

| Setting | Default | What it does |
|---|---|---|
| `ghostOnReset` | `true` | Master switch. `false` disables reset ghosting entirely |
| `ghostMinSeconds` | `5.0` | How long a ghost lasts, from the moment the car is placed and settled |
| `ghostMaxSeconds` | `15.0` | Ceiling on the timer when a driver resets repeatedly |
| `ghostAlpha` | `0.35` | How translucent a ghosted car looks to everyone else |
| `ghostFadeOutSec` | `1.0` | Seconds spent fading back to solid before contact resumes |
| `ghostOverlapMargin` | `0.25` | Meters of clearance required around a car before it goes solid |
| `ghostOverlapWarnSec` | `10.0` | How long a driver may sit blocked before being told to move clear |

The first three are **server** settings (in
`server/RaceManager/settings.lua`) because they are a league rule - a client running
a five-second ghost in a field running eight is a field where two cars disagree
about whether they can touch, so the server broadcasts them and every client
obeys. The last four are **client** settings (the `TUNE` table in
`lua/ge/extensions/raceManager.lua`): local presentation and local geometry that
no other client has an opinion about.

**Why the timer is not the whole story.** Restoring collisions on two cars that
are *inside each other* welds their node structures together. It ends both
drivers' races instantly and there is no recovery from it. So when the timer
expires the space around the car is measured against every other car on track
a real bounding-box test, not a distance between origins, so a car lying
crossways through another is caught - and collisions come back only on a frame
that is provably clear.

Uncertainty counts as occupied, but it is always a question that can be asked
again rather than a permanent verdict. The space around a car is measured three
ways in order - its oriented bounding box, its axis-aligned world box, then its
own dimensions - so a car is nearly always measured at its true size: a car that cannot be measured precisely is
judged on distance, and one that is far away is not treated as being inside you.
The end of a session clears every ghost regardless - nothing stays intangible
past the flag.

That check has **no time limit and no override** while the session is running. A car parked inside another
stays a ghost indefinitely, is never forced solid, and goes solid the moment the
space clears. If it is blocked for longer than `ghostOverlapWarnSec` the driver
is told to **move clear** and the server logs it - a warning only, never a
penalty. Cars that are themselves ghosts are ignored by the check, because a
ghost cannot weld to anything and counting it would deadlock two overlapping
ghosts against each other forever.

Resetting again while already ghosted **restarts** the timer rather than adding
a second ghost, up to `ghostMaxSeconds`. That cap is on the timer only and
never shortens the occupancy check.

Every ghost is logged server-side with the driver, the race time, their running
order, their lap and how far they were from their next checkpoint, so "reset to
phase through the pack" is answerable from the log. **It is worth knowing that
this is possible:** a ghosted car can drive through traffic for the length of
its ghost, and parking inside another car is a way to stay ghosted. Neither is
penalised - the log is there so an admin can see it and rule on it themselves.

Ghosting is collision and rendering only. Checkpoint, lap and split validation
are completely unaffected. It does not stop [drafting](#drafting): BeamNG's
drafting never asks whether a car is a ghost.

### Drafting

On as shipped. BeamNG's own drafting gives a car close behind or beside another
a tow from its slipstream. Switch it off under **Race → Tires and drafting**,
and no car on the server gets a tow, in a session or not, free roam included.

- **Ghosts too.** The game's drafting ignores ghosting, so with it on a ghost
  still gives and takes a tow: a faded rival in [ghost
  qualifying](#step-5---qualifying), a reset ghost, a finished car. Off is the
  only way to stop that. The exception is [invisible
  ghosts](#invisible-ghosts): those cars are switched off and give no tow.
- **Every driver at once.** Each driver's game works out the tow for their own
  car, which is why it is the server's switch and not a driver's: one driver
  with it off would lose the tow and nobody else would.
- **How.** The game's drafting is its `core_interAero` extension. Off, each
  driver's game unloads it and clears the wind it left on every car, and
  unloads it again whenever a level load brings it back. On again, or leaving
  the server, puts it back.

Locked while a session runs, so a race is driven on the air it started with,
and kept in [rulesets](#rulesets). A race run with it off says
`Drafting: off` in the results file.

### Crash damage

On a PhoenixMP server only; the row is not there on BeamMP. Under **Race → Tires and
drafting**, **Crash damage** says how alike a wreck looks on every driver's screen:

| Setting | What it does |
|---|---|
| **Automatic** (as shipped) | Matching wrecks in a derby, smooth racing everywhere else |
| **Smooth racing** | The same parts break, tires go flat and wheels come off on every PC. How a panel bends may differ a little |
| **Matching wrecks** | Bodies bend the same on every PC too. For bangers and derbies: a little more data after each hit |

Locked while a session runs, and kept in [rulesets](#rulesets), so each event in the
event loop can have its own.

### Picking a track or an arena

Both are in the **Layouts ▾** menu, not in an editor. It lists everything saved
for this map, in four groups:

| Group | What is in it |
|---|---|
| **Race** | Circuits: lapped, start/finish line |
| **P2P** | Point-to-point stages: driven once, first gate to last |
| **Arenas** | Derby arenas |
| **Drag Strip** | Point-to-point layouts saved with the type **Drag** |

Each row says what the layout is (gates, grid, lanes, joker, pits, markers) and
whether it is open for practice. The one the server is on is tagged **LOADED**;
an arena loses the tag once its boundary, grid or wall is edited, because what is
on screen is no longer the saved arena.

**Click a row to load it for everyone.** The panel follows: a race or P2P layout
puts it in race mode, a drag strip in drag mode, an arena in derby mode, so the
right controls and board are there at once. An open admin panel closes first,
because opening the Derby tab is what turns the derby editor on. Rows are greyed
while a race, derby or drag ladder is running, and the tooltip says why.

It is a dropdown, not a panel, on purpose: the board stays up and no editor
opens. Opening an editor swaps the race visuals for the authoring ones, which is
not what you want with a field waiting. Building stays in the editors, and
loading from the menu selects the layout there too, so load, adjust, Overwrite
needs no retyping.

The type is set in the Track editor, beside the route tabs: **Circuit**, **P2P**
or **Drag**. It is saved with the layout. A Drag layout is an ordinary
point-to-point layout in every other way.

### Joining while a session is running

Connecting mid-race does not put you in it. A driver who arrives has no grid
slot, no laps and no out lap behind them, so they are held as a **spectator until
the next grid forms** - which is where entry is decided for everybody. They
arrive with no car, so they are on no board for this session either (see
[No car, no grid](#no-car-no-grid)). With an [event loop](#event-loop) running, **JOIN**
puts a driver into a race that has not reached half way.

**Their car is a ghost to everyone still racing.** They arrive with a vehicle, a
spawn point and no idea a session is running, and without this they can put a
leader into a wall before they have finished reading the message telling them not
to. The ghost lasts exactly as long as they are outside the session; forming the
next grid clears it and puts them in the race properly.

It covers every car they have, from the moment it appears: one they spawn later,
a second one, a trailer on its hitch, and their character on foot. **A barrier or
another prop they spawn stays solid**, and so does a trailer left on its own.
The same goes for everybody else who is out of the session: finished, retired,
sitting it out or waiting for another heat.

**On their own screen, only their car is a ghost.** They see it normally, and
the race stays solid and opaque, so they watch it with its contact and damage.

**None of the race's rules apply to them.** No lap timing, no reset allowance,
no pulling a recovery back onto the track, no pit stops in a stall they park
in, and their teleport keys still work. The same goes for anyone sitting a
session out: Spectate, or waiting for another heat.

### Cars on and off the track

Two things happen automatically so the track only ever holds cars that are
still racing:

- **A driver who takes the flag keeps their car, and it becomes a ghost.** You
  stay exactly where you are, in the car you finished in, and you can drive it
  anywhere on the map to watch the rest of the race.

  **You still see your own car normally.** Everyone else sees it translucent.
  Its collisions are off in both directions: nobody still racing can hit, block,
  push or ram you, and you cannot touch their physics at all. Finished
  cars also pass through **each other**, so nobody can shunt a fellow spectator
  into the racing line. World and terrain collision are untouched, so you sit on
  the map as normal.

  **Nothing is created or destroyed at the flag.** Your car used to be deleted
  and respawned at the end of the race, which is an entity destroy and an entity
  create per driver at the one moment a whole field is coming home. That was the
  worst of it on a low-end machine, and it is gone: finishing is now a change of
  state and nothing else.

  You get a **checkered flag** for the rest of the session, with a count of how
  many drivers you are still waiting on, and a one-off message telling you where
  you placed. Resets still work if you land in the water, they cost you nothing,
  and the car comes back still ghosted.

  The mod never changes your camera *mode*: whatever view you were driving in is
  the view you spectate in, and **tab cycles targets** as it normally does. If a
  car you were watching **disconnects**, the view moves on to the next one still
  moving. A car that merely parks is left alone, and a car you tabbed to yourself
  is never taken off you.
- **The node grabber is switched off for the whole of a derby** - form-up,
  countdown and running. Dragging physics nodes is a debug tool everywhere else
  and a winning move in a demolition derby: it will right your own wreck, or put
  somebody else into a wall without touching them. It comes back when the derby
  ends.
- **When the field comes back, it comes back on the starting grid.** Cars are
  removed as they take the flag, so every one of them is removed within a few
  meters of the start/finish line - putting them all back where they were removed
  is what used to respawn the whole field inside itself. The grid is spaced by
  construction, so that is where they return.
- **When the session ends, every removed car is put back.** The same applies
  to a driver **eliminated in a Demo Derby** - their car returns when the derby
  finishes. The spectator lock is scoped per mode, so a race and a derby can
  never release each other's spectators.

### Caution and restart

A **full-course yellow** called mid-race that **freezes the running order**.
There are two rules for *when* it freezes, set under **Caution** in Race
settings:

- **Race back to the line** (the default): the field races back, and each car's
  place locks as it completes the leader's lap. Described step by step below.
- **Freeze at the call**: the order is frozen where the field is the moment
  Caution is pressed, with no racing back. See
  [Freezing at the call](#freezing-at-the-call).

Either way, **a pass under the yellow never counts**, and it is shown: see
[Passes under caution](#passes-under-caution).

Under **Race back to the line**, press **Caution** while a race is running and:

1. The flag goes yellow and the field is told, in chat and on screen, to **race
   back to the line**. Nothing is frozen yet: on the road the race is still on,
   and the board goes on re-sorting to say so.
2. **The leader dictates the lap.** Their crossing makes the caution official
   and names the lap it was called on.
3. **Every other driver locks their place as they complete that same lap.**
   First back to the line is first. From there the board holds station: closing
   up under the yellow costs and gains nobody a place.
4. **Cars a lap or more down sort to the bottom**, in the order the lapped cars
   came back &mdash; wherever they happen to be on the road.
5. Optionally the **free pass** gives the first car a lap down its lap back
   before the green, or **laps back** gives every lapped car all of its laps
   back.
6. **Restart** is *called*, and the green falls somewhere on the leader's run to
   the line. It can be waved off until it does.

**The freeze is the feature.** The server has no physics access: it cannot close
a gap or line a field up behind the leader. What it *can* do is stop positions
changing &mdash; which is exactly what a real caution does to the timing sheet,
and is a scoring rule rather than a movement one. The speed is held by each
car's own speed limiter, which each driver's game switches on (see
[Caution speed](#caution-speed)).

**Why it is raced back to rather than snapshot at the button.** A snapshot scores
the field at a moment nobody on track can see, and hands a place to whoever
happened to be mid-overtake when a marshal reached for the mouse. Racing back to
the line is the rule drivers already understand and the one they can act on: get
to the line, and where you are when you arrive is where you restart.

It is **not** a ruling on any individual overtake. Nobody is penalised and no
incident is judged &mdash; the board simply stops re-sorting once you are past
the line. A marshal who can see the incident is still better at judging it than a
distance comparison.

#### Freezing at the call

For leagues that do not race back. With **Caution** set to **Freeze at the
call**, pressing Caution makes it official at once:

- The board is frozen in the running order of that instant: laps, then
  checkpoints, then distance to the next checkpoint.
- A car is a lap down if the leader has already gone past it on the road. One
  more lap on the leader's counter is not enough.
- The field is told positions are frozen and to hold their place. Nobody is
  told to race back.
- The free pass or laps back, if it is on, goes out straight away, because the
  whole field is locked at the call.
- Laps under the caution count from the leader's next crossing.

The snapshot is only as exact as the last position reports, which each car
sends about three times a second. Two cars side by side at the moment of the
call are ordered as they last reported. That is the price of not racing back.

The rule can be changed at any time **except while a caution is out**. A caution
runs under the rule it was called under until the green. It is a runtime
setting like the free pass. To make it the server's default, set
`"cautionMode": "call"` (or `"line"`) in
`Resources/Server/PhoenixRM Server/Data/config.json`.

#### Passes under caution

The server cannot slow a car or block a pass: it has no physics access, and
taking control of a driver's car would be worse than the pass. What it does
is make sure a pass gains nothing, and make sure everyone knows about it.

- **While the yellow is out, a pass does not count.** The board holds the
  frozen order whatever happens on the road.
- **Every pass is spotted, at the gates.** Under caution, each car locked
  behind another is compared with it at every checkpoint. Going through one
  half a second or more before that car is a pass, so two cars side by side
  through a gate are not reported. A pass is seen at the first gate after it,
  not the moment it happens. Being nearer the next gate in a straight line is
  never a pass: on a bend that leads away from the gate the car behind can be
  nearer, and a caution pack used to log every car passing every other.
- **The driver is told who to let by**: **LET BOB PASS**, on the panel's flag
  band, on [PhoenixRM Lights](#race-lights-prm) and as a line on the HUD, all
  three up until the place is given back, and a chat message. Passed several
  cars, it names each one still owed.
- **Race control is told**: every logged-in admin and moderator gets a chat
  line naming who passed whom and on which lap. The board marks the passer
  **⚠ owes a place**, and a **Passed under caution** list under the race
  controls shows the passes still owed. The ones given back are a count,
  **N given back**: click it to list them too. The strip scrolls once it is a
  few lines tall, so it never pushes the board off the panel.
- **Letting the car back by is giving it back**, once it is through the next
  gate half a second or more ahead. The driver, race control and the list all
  say so.
- **Only real race passes count.** Cars are compared by race distance, so a
  lead-lap car going by a backmarker, or a backmarker getting ahead on the road,
  is no pass. A car still owed laps back (the free pass, or laps back) is never
  reported, because it is dropping to the tail of the lead lap: it is watched
  for that instead ([Taken at the tail](#taken-at-the-tail)). Once its laps are
  credited it is watched like any other car.
- **Passes while racing back to the line are the rule, not a pass.** Under
  Race back to the line, a car is only watched once its own place has locked.

**At the green the board goes back to the road**, so a place taken under the
yellow and never given back is a place kept. Nothing takes it away
automatically, because there are no penalties to give. Instead, race control
is told about every pass still owed as the green falls, and **the results file
lists every pass under caution**, marked *given back* or *NOT given back*, so
a steward can rule on it afterwards.

#### Pitting under caution

A car that goes through the pits while the order is frozen gives
its place up, and **restarts where it rejoins the field**: behind every car of
its lap that went by while it was in there, ahead of the ones that had not
reached it. That is how the series run it. Under a caution in NASCAR or
IndyCar, the cars that stay out keep the front and the cars that pit line up
behind them in the order they leave the pits. Under a safety car a car simply
rejoins where it comes out. The frozen board used to keep a car that pitted in
its place: every car that drove by it in the pits was told it had passed under
caution and to give the place back, so the car rejoined where it had stopped.

- **In the pits is from Pit In to Pit Out**, on a track with both gates (the
  [In and Out](#mandatory-pit-stops) gates), or from a stop in a stall for a car
  that missed Pit In. Driving through without stopping
  counts, and so does being in there already when the caution is called. The
  pit lane speed does not have to be on. Place Pit In so that only cars
  entering the pits cross it: a gate that reaches over the track puts every car
  driving by in the pits.
- **On a track without both gates** it is from a stop in a
  [pit stall](#pit-stalls) to the first checkpoint cleared after it, and driving
  down the pit lane without stopping is not a stop. The same goes for a driver
  whose game still has an older version of the mod.
- **Until it rejoins, it is out of the pass watch** both ways. A
  car going by a car in the pits passes nobody. A pass on it still owed is owed
  no more: the passer is told `No need to give the place back`, and the results
  file says `not owed: pitted`.
- **It takes its place as it leaves the pits.** It goes
  directly behind the lowest car on the board, of its own lap, that is ahead of
  it on the road there. If none is, it heads its lap. The pits never gain a
  place: out ahead of a car that was in front of it and stayed on the track, it
  is still behind that car, and is told to let it by. Cars on other laps are
  never compared (the board puts laps first), so a lapped car stays below the
  lead lap whatever happens in the pits. With [laps back](#laps-back) on, that
  goes for cars owed laps too: one gains nothing on another.
- **Sometimes a checkpoint later.** Who went by is read from the checkpoints,
  not from distance, which is a straight line and wrong on a bend. If a car that
  was behind it is between the same two checkpoints as it leaves, either could
  be ahead, so it stays **IN PITS** until the next checkpoint, and rejoins in the
  order they cross it.
- **Still in the pits at the green**, it is placed from the road alone, since
  there is no time left to give a place back.
- **The driver is told**: `PITTED UNDER CAUTION` on the way in, and where they
  rejoined (`REJOINED behind Cara`). Race control is told both. The board shows
  **IN PITS** beside the name until the car rejoins.
- **A car still racing back to the line** has nothing to give up: its place
  locks where it crosses, as ever.
- **The results file lists each stop**: `Pitted under caution 2: Bob, lap 14,
  rejoined behind Cara`, or `Drove through the pits under caution 2` for a car
  that did not stop. A stop begun just before the caution is a stop.

#### Caution speed

The speed the pace lap and a caution hold the field to. Set it under
**Caution speed** in Race settings: 50 MPH as shipped, 10 to 200. **Warn** is on
as shipped.

- **Typed in your own units.** The box reads BeamNG's **Units** option
  (Options, Gameplay, Units: the one the speedometer uses), so an admin on
  metric types km/h and one on imperial types MPH. The server keeps the number
  in the unit it was typed in.
- **Shown in every driver's own units, with the other beside it**: `50 MPH (80
  KM/H)` on imperial, `80 KM/H (50 MPH)` on metric. Chat goes to everybody, so
  it carries both, in the unit it was set in first.
- **Who it holds, and when.** The pace lap holds everyone from the release
  (only its leader with **Leader only**, below).
  A caution holds a car **once its own place has locked**:
  - **Race back to the line**: the leader first, as their crossing makes the
    caution official, then each car as it completes that lap. A car still on its
    way back is racing, and is told to race back, not to slow down. Its own
    crossing brings a **PLACE LOCKED** notice with the speed to hold.
  - **Freeze at the call**: every car on track at once.
- **Over it, a car is told to SLOW DOWN** until it is back at the speed: a
  `SLOW DOWN · 68 MPH · LIMIT 50 MPH` badge on the driver bar, a blinking
  **SLOW DOWN** light on PhoenixRM Lights, and the HUD line. It comes on 2 MPH
  over, held for half a second, and goes off at the speed itself, so a car
  riding the number does not flicker.
- **The limiter holds it.** With **Caution limiter** on (as shipped), every car
  held to the speed has its own speed limiter switched on at it by its
  driver's game, the same one as the [pit lane](#pit-lane-speed-limit): the
  throttle is cut there, whatever the driver presses. It goes on exactly when
  the warning would (the pace lap from the release; a caution once the car's
  place locks, so a car still racing back is not slowed) and comes off at the
  green. It never brakes: a car going faster when its place locks coasts down,
  warned until it is there. A car with no limiter is told so and warned.
  **Warning only** tells cars to slow down and slows nobody. The caution call
  in chat adds *Speed limiters hold it.* while they do.
- **On the pace lap the limiter holds every car**, the cars at the back too: a
  gap to the car ahead closes only as fast as the speed allows. **Leader only**
  holds the pace leader alone instead.
- **In the pit lane under a caution**, the lower of the two speeds holds.
- **Safety car** (off as shipped; **Safety car** in Race settings, **Leader
  paces**, needs Warn on). Under a caution only the leader is held to the speed
  at first, so the field can close up, and every other car is held once it has
  caught the car ahead: within 20 m of it along the route, set in the box
  beside the switch (10 to 200). A car still catching up is neither warned nor
  limited, and is shown **SAFETY CAR · CATCH UP TO THE CAR AHEAD**; it gets a
  **CAUGHT UP** notice as it is held. A car that drops three times that far
  back (a pit stop, a spin) is let go to close up again, and the cars behind it
  follow it up rather than being held short of it. If the leader pits and the
  field goes by, the car at the front on the road paces it. The gap is measured
  from the position reports, a third of a second old, so a car arriving fast is
  held a few metres late. With no saved layout loaded there is no route to
  measure along: every locked car is held as usual, and race control is told
  so. The pace lap holds everyone. `"cautionCatchGap": 20` in
  config.json sets the server's default.
- **Leader only** (the third choice of **Caution holds** in Race settings,
  beside **Whole field** and **Safety car**). Under a caution only the leader
  is held to the speed, for the whole caution: every other car is free to close
  up and is never warned or limited, shown **CAUTION · LEADER HELD · CLOSE UP,
  NO OVERTAKING**. The leader is told **YOU LEAD THE FIELD**. Passes under
  yellow still count against a car, as ever. If the leader pits and the field
  goes by, the car at the front on the road is held instead. Unlike the safety
  car it needs no saved layout.
  **On the pace lap too**: only the pace leader (the car that started P1, or
  the leader on the road once it is off the pace lap) is held, and every other
  car is free to close up behind it. The start notice says so, the leader is
  told **YOU LEAD THE FIELD** and the rest see
  **PACE LAP · LEADER HELD · CLOSE UP · NOT SCORED**. No overtaking.
  `"cautionLeaderOnly": true` (with `"cautionSpeedLeader": true`) in config.json
  sets the server's default.
- **Nobody is penalised or reported for speed.** A red flag outranks it (the
  field is stopped), and so does the green that ends the caution.
- **Warn off**, the pace lap still says the speed and nobody is warned or
  limited. A caution then says no speed at all. The limiter needs the warning.
- **Never locked**, a caution included: it scores nothing. It is kept with the
  other race rules. To make it the server's default, set `"cautionSpeed": 50`,
  `"cautionSpeedUnit": "mph"` (or `"kmh"`), `"cautionSpeedWarn": true`,
  `"cautionSpeedLimiter": true`, `"cautionSpeedLeader": false`,
  `"cautionLeaderOnly": false` and `"cautionCatchGap": 20` in
  `Resources/Server/PhoenixRM Server/Data/config.json`.

#### The free pass ("lucky dog")

Off by default; switch **Free pass** on in Race settings. When the last car has
locked, **the highest-placed car a lap down is awarded its lap back** and
restarts at the **tail of the lead lap**. The lap counts once the car is there
([Taken at the tail](#taken-at-the-tail)).

It goes to the *first car a lap down*, not the car furthest back &mdash; the car
that was actually racing the leader when the yellow fell. Handing it to whoever
is deepest in the field would give it to the same slowest car every single
caution, which is not a prize anybody is racing for.

One car per caution. The whole field is told, and so is the driver's own client:
the credited lap has to reach both sides, or the driver's live position and gap
would quietly stop working for the rest of the race.

A lap the free pass or laps back did not hand over can be given by hand: see
[Giving and taking laps](#giving-and-taking-laps).

#### Laps back

The free pass for the whole field, for leagues that want every caution to bring
everyone back into the race. Off by default; switch **Laps back** on in Race
settings. When the last car has locked (at once, if the caution is frozen at the
call), **every car a lap or more down is awarded all of its laps back** and
restarts at the **tail of the lead lap**. A car two laps down gets two. They
count once each car is there ([Taken at the tail](#taken-at-the-tail)).

- **The order does not change, only the lap.** The lapped cars restart behind the
  whole lead lap in the order they locked: a car one down ahead of a car two
  down, then first back to the line first.
- **Every caution, every lapped car.** A car that locks after the field was
  closed, for example one that was off the track, gets its laps back as it locks.
- **It covers the free pass.** The first car a lap down is one of the lapped
  cars, so with both switched on only laps back runs.
- **It is a runtime setting**, like the free pass: it can be switched on or off
  at any time, a caution included. Switched on during a caution, it applies to
  that caution's field, at the latest when the restart is called (the free pass
  too). To make it the
  server's default, set `"lapsBack": true` in
  `Resources/Server/PhoenixRM Server/Data/config.json`.
- **The whole field is told** who got how many laps, and on what condition.
- **The results file lists every lap handed back**, free pass and laps back
  alike, for example `Laps back, caution 2: Cara +1 lap, Dan +2 laps`, and
  `(NOT credited: not at the tail)` after a car that never got there (by the
  green, or before a session ended under the caution). A lead-lap finish that was not all driven says so.

#### Taken at the tail

A lapped car is wherever it was on the road: often right behind the leader, or
just ahead of it with the leader about to lap it again. Laps it never drove,
added there, would put it in the lead by race distance, and **at the green the
board goes back to the road**. So laps back and the free pass are **awarded**
at once and **credited** only where the car restarts. The server does not move
anyone.

- **The board puts the car at the tail of the lead lap at once**, and holds it
  there for the rest of the caution. That is its restart position.
- **The driver is told** the place they restart in and the car to drop behind:
  a **LAP BACK AWARDED** notice, and an **OUT OF POSITION: drop back behind
  Cara. You restart P8** line on the HUD that stays until they are there.
- **The board says who is not there yet.** **&#9888; out of position** beside
  the name in the app, **&#10003; in position** once there, and `OUT OF POS` on
  the [broadcast overlay](#broadcast-feed) (its Status column, or a badge).
- **There** means behind every car ahead of it on the frozen board, on the
  road, counting the laps owed, for a second (reports are a third of a second
  apart). Cars still owed laps themselves, and lapped cars left a lap down by
  the free pass, are not counted: a lead-lap car is ahead of them anyway.
- **Then the laps are credited**: the driver gets an **IN POSITION** notice and
  race control a chat line, and from there the car is watched for passes like
  any other.
- **Calling the restart** tells race control who is still out of position, so
  the restart can wait for them.
- **Not there when the green falls, the laps are not credited.** The car races
  on from its own laps, a lap or more down, where it is on the road; the driver
  and race control are told, and so is the results file. Either way the board
  at the green is the road's order, with nobody jumping up it.

#### No finish under caution

**No caution finish** in Race settings (and `cautionLastLaps` in `config.json`,
0 as shipped: off) takes a number of laps, N. A lap the leader completes under
caution within the last N laps does not count: the race goes a lap further for
each, and everyone is told the new distance in chat. So a race never ends under
the yellow, and it always ends with N green laps after its last caution. The
lap a caution goes official on is not a lap under it; the lap the restart is
taken on is.

With N at 10, a 50 lap race with a caution out for laps 46 to 48 runs to 53,
and laps 49 to 53 plus 41 to 45 are its last 10 green laps. A caution called on
the last lap still ends the race at the line: the field races back to it (or is
frozen at the call), and that lap was green until the call.

Under caution, with the rule on, no car is shown the white or checkered flag
on the approach to the line: the leader's crossing will not end the race, so
the flag would be wrong. When the restart's green falls on the run to the line,
the leader's crossing is still a lap under caution; a green called with
**Green now** mid-lap is not.

#### Green-white-checkered

**Green-white-checkered** in Race settings (and `gwcAttempts` in `config.json`,
0 as shipped: off) takes a number of attempts, 1 to 10. While it is on it
replaces No caution finish.

- **Under caution the race is kept two laps longer than the lap the leader is
  on.** A green at the end of that lap leaves one green lap, the white flag,
  then the checkered. Each lap run under caution near the end adds a lap, and
  chat says the new distance.
- **A green that leaves only those two laps, in a race the rule has extended,
  uses an attempt.** Chat says which attempt, and when it is the last.
- **A caution before the leader takes the white** extends the race again, for
  another attempt.
- **A caution called on the last lap**, after the white, ends the race at the
  line as before: raced back to it, or frozen at the call.
- **With every attempt used**, the next caution does not extend the race: it
  can end under caution, and the white and checkered wave under the yellow.

With 2 attempts, a 10 lap race with a caution out from lap 8 and the green at
the end of lap 10 runs to 12 laps. A caution on lap 11 sends it to 14 with the
second attempt; a caution after that green ends it under caution at 14. The results
file says how many laps green-white-checkered added and how many restarts it
used.

A lap race running, race control can also change its distance by hand: **+1
lap** and **&minus;1 lap** beside the caution buttons (and on the [race control
page](#race-control-page)). Never below the lap the leader is on, and not once
the checkered flag is out. The panel shows the distance with what was added,
the results file says what changed and why, and the next session is back to the
race length set.

#### The restart, and calling it off

**Green now** (beside Restart while a caution is out, and on the race control
page) goes green at once, without waiting for the leader to reach the line: on a
long track that saves a lap of waiting. It is the same green as Restart's, so
laps back and owed passes are settled the same way and the board goes back to
the road at once. While the field is still racing back to the line, it
withdraws the caution instead. Not under a red: lift the red first.

Pressing **Restart** does not go green. It says **the current lap is the
restart**: GET READY as the restart leader nears the line and the green at a
random point before it, as on the pace lap (see [Pace lap](#pace-lap)), so the
field is
packed up and looking at it rather than being waved off round the back of the
circuit at whatever moment the marshal decided.

**Cancel restart** waves the call off. Only the call goes: the race stays
neutralised, the board stays frozen and the caution laps go on counting. Pressing
Caution again would count a second yellow and re-freeze an order that never
thawed, which is why the wave-off is its own control.

Some details worth knowing:

- **In a race, the caution *is* the yellow and the restart *is* the green.** The
  advisory Yellow and Green flag buttons used to sit beside them, so a marshal
  calling a yellow saw two yellow buttons and only one of them neutralised
  anything. They now belong to **qualifying**, which has no running order to
  freeze &mdash; there a yellow really is only a hazard being pointed at.
- **Red is its own instrument, in both sessions.** It means stop where you are;
  the session keeps running. **A red stops the race clock**: a timed race's
  countdown, the elapsed race clock, qualifying's clock and the final-lap grace
  all hold until it is lifted, the header clock turns red with a pause mark, and
  finish times leave the stoppage out. Pressing it again lifts it, and **lifting a red
  returns the field to whatever it was already under** &mdash; a neutralised race
  goes back to its caution rather than being waved off the instant the wreck is
  moved. A red also holds the restart: a leader who rolls the last few meters to
  the line under one does not start the race by arriving.
- **A caution called while a red is out leaves the red out.** The clock stays
  stopped and the field is told to stay stopped. Lifting the red is what puts
  the race under the caution: racing back to the line, or frozen where the
  field stood when it was called. (Pressing Caution under a red used to lift the
  red without saying so.)
- **Passes are watched under a red too.** A car that drives past a stopped field
  while a red is out over a caution is reported like any other pass under
  caution, marked *under the red flag*. The driver is told to stay stopped and
  give the place back once the red is lifted.
- **Under a red, the HUD line says RED FLAG - stop where you are.** It takes
  priority over every caution instruction, so a stopped field is never told to
  race back, get ready for a restart or give a place back while the red is out.
- **A green called by hand is the restart**: **Green now**, and the green from
  any older panel. A green can never leave the race running with the order
  frozen and nothing to unfreeze it.
- **Laps run under the caution count** toward the distance, and are counted
  separately. The first is the leader's *next* crossing: the lap the yellow came
  out on is not a lap run under it.
- **A caution never outlives its session.** Ending or resetting a session drops
  it, the pending call, the restart call and every locked position &mdash; one
  left standing would silently order the *next* race, which is invisible until
  somebody wins a race they ran fourth in.
- **Qualifying cannot be neutralised.** Drivers are on their own laps and the
  board is a list of best times, so there is no running order to freeze.
- **Not during the pace lap.** The field is already under yellow with a green to
  come, which is what a caution would be asking for.
- The results file records **how many cautions there were, how many laps ran
  under them in all, and under which rule**, followed by every pass made under
  them. A race with four yellows in it used to read exactly like a clean one,
  which makes a lap chart impossible to explain afterwards.
- **A green before the leader makes a caution official withdraws it.** Nothing
  was frozen and no lap ran under it, so it is not counted. Lifting a red over
  a caution still being raced back to returns to that caution, not to green.
- **The Yellow flag button is not a caution.** It tells the field there is a
  hazard and to take care. It freezes nothing and asks nobody to race back.

### Where the server keeps its data

**Code and data are two folders**, not two filename conventions in one:

```
Resources/Server/PhoenixRM Server/
    main.lua  derby.lua  ...     the plugin. REPLACED by every deploy.
    Data/                        everything the server owns. Never written by a release.
        Race Layout/<map>.json   every race on that map
        Derby Arena/<map>.json   every arena on that map
        Lap Records/<map>.json   the lap records for that map's layouts
        Lap Records/Practice/<map>.json   their practice times
        mapNames.json            display names for maps
        config.json              server settings
        discord.json             the Discord webhook and what it posts
        cup.json                 the championship
        cups/                    championships that were ended, one file each
        teams.json               teams and car numbers
        rules.json               the race rules in force, and saved rulesets
        loops.json               saved event loops, and the one running
        bots.json                the AI drivers asked for, and their car
        looks.json               overlay looks saved on the server
        practice.json            the auto practice switch, and each map's last track
        dragLadder.json          the drag tournament in progress
        prlm.json                the League Manager link file, if you added one
        roster.json              display names
        garage.json              the allowed vehicles
        results/                 one .txt per session, while Save results is on the server
        mapSwitch.json           a map switch waiting for its restart; gone after it
        mapPin.json              a map chosen in game, where a hosting panel sets its own
        update/last.json         the last update from the game
```

Everything under `Data/` belongs to the server: the tracks an admin built, the
season, the roster. Nothing a release ships ever writes there. It used to sit
beside `main.lua`, with the only thing protecting a league's season being a
deploy script that knew which filenames to avoid &mdash; a rule in the wrong
place, since it has to be re-remembered by anything that ever writes there.

**It migrates itself** on the first start after upgrading: the old files are
copied into `Data/` and **the originals are left where they were** as a backup.
Nothing reads them afterwards, so they are inert; delete `Data/` and the server
recovers from them rather than coming up empty.

**The JSON is written to be read.** One line per checkpoint, keys in a stable
order, and structure broken across lines:

```json
{
  "map": "italy",
  "layouts": [
    {
      "name": "Club",
      "checkpoints": [
        {"hx": 0, "hy": 1, "width": 20, "x": 10, "y": 0, "z": 0},
        {"hx": 1, "hy": 0, "width": 24, "x": 20, "y": 5, "z": 1}
      ]
    }
  ]
}
```

`config.json` gets special care, being the file most likely to be edited by
hand: it is rewritten once, whenever what is on disk is not what the plugin would
write, so it gains **every setting added since it was written** as well as the
layout. A settings file listing only some of the knobs cannot tell you what is
tunable. A key the plugin does not recognise is dropped and named in the
log &mdash; it was already being ignored, so this only makes it visible. A
fraction in a whole-number setting is cut to the whole number: `"totalLaps": 7.8`
is 7 laps.

The root of a file never collapses to one line, however scalar it is. A
checkpoint stays on one line on purpose: fully expanded, a twelve-gate track
would be a hundred lines of one number each and you could not see the track for
the coordinates. Sorted keys matter for a different reason &mdash; Lua's `pairs`
has no order, so the old writer emitted the same data differently on every save,
and a file that rewrites itself each time cannot be diffed.

### Where tracks and arenas are stored

**One file per map, named after the map.** "Which tracks do we have races for" is
a directory listing; editing one track opens one small file instead of scrolling
past every other track on the server; and a save rewrites only the map it
changed, so a diff of one gate is a diff of one gate.

**The old flat files migrate themselves.** On the first start after upgrading,
`layouts.json` and `derbyArenas.json` are read, split per map, and written into
the two folders. Both old files are **kept on disk as a backup and never read
again** &mdash; a migration that deleted the only copy of what it was migrating
would not be one, and a legacy file that went on being merged would resurrect
every layout anybody deleted.

Hand-editing is expected, and two things make it safe:

- **An entry needs no `map` field** in a file named after the map; it is taken
  from the filename. An entry that *does* carry one keeps it, so moving a file
  between folders never silently re-homes the tracks inside it.
- **A map whose last track is deleted loses its file.** Left behind, it would be
  read again on the next restart and hand back the track that was just deleted.

### Sharing layouts as files

Layouts pass between servers as files: posted in Discord, sent in a message,
kept as a backup. There is **one file per map**, `<map>.prm.json`
(`west_coast_usa.prm.json`), holding any number of layouts. Getting them onto a
server goes through BeamMP's own connection, so it works on a rented host with
no file access.

**Nothing is ever overwritten**, in a file or on a server:

- a layout **identical** to one already there (the same gates in the same
  places) is **skipped**;
- a **different** layout whose name is taken goes in as **"Name (2)"**, then
  "(3)", and the one already there is untouched.

**To share layouts:** press **Export…** beside Save As New, tick the layouts
(the selected one is ticked already; **All** ticks every one on this map), and
press **Export**. The server sends full copies, props included, and they are
merged into `<map>.prm.json` in `settings/raceManager/layouts` in your BeamNG
user folder by the rule above. The folder opens. Send that file. Exporting again
later adds what is new and skips what is already in it.

**To use a file someone sent:**

1. Press **Folder** in the Track Layouts panel and put the `.prm.json` file in
   the folder that opens. Folder also shows where that folder is and copies the
   path: if no window appears, paste it into File Explorer. Renamed copies such
   as `west_coast_usa (1).prm.json` are fine: the map is read from inside the
   file.
2. Join your server with that map loaded.
3. Either **Import All**, which adds every shared layout for this map to the
   server, or pick one in the **Shared file or stock track** picker and press
   **Import**. The chat says what was added, renamed and skipped.
4. To look a layout over first, pick it and press **Open** instead: it opens in
   your editor only, and **Save As New** keeps it.

Each layout carries everything Save As New sends: gates and their sizes, the
joker route, branch gates, the grid, the pit lane, direction markers, props,
sectors and the circuit or point-to-point setting. Practice approval does not
travel: an imported layout starts closed, like any new one.

- **Only this map's layouts are listed and imported.** A layout is for the map
  it was exported on; the picker counts the ones for other maps, so a file that
  seems to be missing is explained.
- **A file is somebody else's text.** One over 4 MB, one that is not a PRM
  layout file, or one from a newer PRM is not listed. Only a layout's own fields
  are read, and the server checks every one again before it keeps it.
- **Export never writes over a file it does not recognise.** If
  `<map>.prm.json` is there and is not a PRM layout file for that map, the
  export stops and says so.
- **A layout for a custom map** only lines up on the same version of that map.
  Say which version when you post it.

While a layout opened with **Open** is unsaved it counts as unsaved work, the
same as a stock track (below).

### Opening BeamNG's own races (stock tracks)

The **Shared file or stock track** picker in the **Track Layouts** panel lists
the time trials, AI races and rally stages BeamNG ships for the map you are on,
after any shared files. Pick one and press **Open**: it opens in **your editor
only**, like Open in Editor, with the layout name filled in. Check the gates,
build the grid from slot 1 on the **Grid** tab, then press **Save As New**.
Nothing reaches the server before that.

The tracks are read from your own game, not shipped with the mod, so a game update
brings its changes with it. A mod map that ships races in the same format
(`gameplay/missions/<map>/timeTrial/...`) is listed too.

How a stock race becomes a layout:

- **A race that comes back to its start is a circuit**, with the start as the
  start/finish line. Anything else is a point-to-point stage.
- **Width is the stock radius times two**, and each gate faces the way the stock
  race crosses it. A node with no facing faces along the route, and the message
  says how many.
- **Pole is the stock start**, moved back a car's length. On a stage, pole always
  sits behind the start gate, because the start gate is the first one armed: AI
  races start past it, and a car parked there would never cross it.
- **A second way through** that rejoins the route after the same number of gates
  becomes [branch gates](#branch-gates-two-ways-through-a-checkpoint). Any other
  is left out, and the message says so.
- Barriers and props from the stock race are not brought across.

While it is open and unsaved it counts as unsaved work: a layout someone else
loads does not replace it, and another file or stock track will not open over
it. Save it, or press **Load** to take the server's track back.

### Importing BeamMP scenarii races and derbies

`tools/import_scenarii.py` converts the races and derbies from a BeamMP
**scenarii** folder into PhoenixRM layouts and arenas.

```
python tools/import_scenarii.py ~/Downloads/scenarii --list   # say what it finds
python tools/import_scenarii.py ~/Downloads/scenarii          # write import/
```

It writes `import/Race Layout/<map>.json` and `import/Derby Arena/<map>.json`
&mdash; the same two folders the server reads, so the output can be copied
straight into `Resources/Server/PhoenixRM Server/Data/` &mdash; plus `import/INDEX.md`
listing every race with its gate count and any caveat.

**Nothing is installed.** Those folders are every track an admin has ever built,
so the copy is left to a human.

**`--merge PATH` folds an existing store in first.** PATH can be a flat
`layouts.json`, a `derbyArenas.json`, or a whole `Resources/Server/PhoenixRM Server`
folder (or `Resources/Server/RaceManager`, from before 0.24.0). **A duplicate name renames the IMPORT, never what you built**: the server
resolves a layout by name within a map, so two tracks called "Race" on one map is
one quietly shadowing the other. A colliding import becomes `Race (2)`, `Race (3)`
and so on, and every rename is printed as it happens.

**What converts exactly.** A scenarii race is a list of *steps*, and each step is
a list of waypoints that are alternatives to each other. That is precisely a
PhoenixRM checkpoint plus [branch gates](#branch-gates-two-ways-through-a-checkpoint)
on the same slot: any one of them clears the step. Start positions, names and
`loopable` (which becomes a sprint stage when false) all carry over unchanged.

**What is approximated**, and both are noted per race in the index:

- **A radius becomes a width.** A scenarii waypoint is a sphere; a PhoenixRM
  checkpoint is an upright rectangle with a direction. Width is the same span
  across (`radius * 2`), but a sphere has no facing, so a car that used to clip
  the old gate diagonally can miss the new one. Widen it in the editor if a gate
  turns out to be missable.
- **Headings come from the route, not the stored rotation.** The rotation on a
  scenarii waypoint is wherever the author's car happened to point when they
  dropped it, which at a hairpin can be most of a right angle off the direction
  the field crosses it. The vector from the previous step to the next one is the
  honest answer and is what gets used. Start positions are the exception and do
  use the stored rotation, because there "which way does the car face" is the
  whole content of the slot.

Circular derby arenas become 16-sided polygons, which is what the mod polices
against; they stay in polygon mode so the rectangle editor's sliders cannot
silently square off a round arena.

Imported tracks are **not** approved for practice. Practice lets a non-admin load
a track on their own, and an import nobody has driven yet is not something to
hand the whole server unreviewed.

### AI drivers

The **AI** button in the panel's top row, for admins and on a PhoenixMP server only: BeamMP has no way for a server to add
drivers. Each AI driver joins as a player, so qualifying, the grid, cautions, pit
stops, the joker, black flags, results and cup points treat it like anybody. The
board and the lobby mark it **AI**.

| Setting | What it does |
|---|---|
| **AI drivers** | How many, up to 15. *Fill the field up to this* counts people too: at 10, seven people race three AI drivers |
| **Skill** | From and to, in percent. The drivers are spread between the two |
| **Aggression** | How close they follow, and how small a gap they go for |
| **Road width** | The most road they use, in meters. Lower it where they run wide or touch a wall |
| **Cars** | *Use my car* copies the car you sit in, parts and tuning, for all of them. The first *Apply* does the same if no car was chosen yet. *Garage List* gives them its cars in turn |
| **Run by** | *My PC*, *Everyone's PCs* (even shares), or *Automatic* (performance-weighted shares). Apply redistributes existing AI drivers between sessions. Each PC computes its assigned drivers for everybody. If its player leaves, the AI driver leaves too |
| **Names** | One per line. Empty: AI Alder, AI Bexley and so on |

**Automatic** asks each PhoenixMP client for a small sample every two seconds.
The admin panel and `prm ai` show frame rate, simulation speed, slow frames (p99),
ping and active vehicle counts. Simulation below real time carries the most weight.
A PC waiting on its graphics card gets no frame-rate penalty. Reports expire after
ten seconds. A client with no usable reports starts at the normal equal weight.
Drivers only change PCs between sessions. After a transfer the load settles for
20 seconds. Small differences of one seat are ignored. Choose another mode to stop reporting.

**Learning.** A driver slows down where it has struggled and earns back two
percentage points after two clean passes at pace. Traffic, bumps, cautions and
detours cannot earn a speed increase. The original speed plan is the ceiling.
After laps the PC saves up to 96 local profiles in
`/settings/phoenixRM-driving-v1.json` under the BeamNG user folder. Each belongs
to a driver name, map, course, recorded pace and car setup. It remembers corner
penalties, clean passes, grip and steering response. The same driver on another
PC uses that PC's own experience. To start over, remove this file with the game closed.

**Racecraft** defaults to Classic. Mixed personalities assigns each name a stable
style. Choose a specific style to use it for the entire field.

| Style | Passing decision |
|---|---|
| Aggressive | Takes smaller speed advantages |
| Patient | Waits for a clearer opening |
| Defensive | Holds the line when a faster car is close behind |
| Technical | Avoids starting a pass into a bend or braking zone |
| Opportunistic | Takes advantage of an opponent running wide or losing speed |
| Rookie | Varies the opening it needs and learns more slowly |

Adaptive drivers remember successful passing sides and time lost in failed
attempts by track section. Close calls add caution around that opponent, and
closing too quickly adds following distance. These decisions respect existing
clearance and braking limits. Opponent and passing experience stays in that
car for the race and resets on the next grid. Skill and aggression still apply.

**Keep driver learning on this server** is an opt-in alternative under AI drivers.
Choose it between sessions and press Apply. It works with all three hosting modes.
On the next grid, each driver starts from this server's history for that name,
car setup and course. Existing private files stay on their PCs. A fresh server
starts with no history. Select the surface (dry, wet, loose or snow) to keep
different conditions separate. This labels experience and does not change the
weather or detect it automatically.

When a driver has no personal history, up to 15 other drivers with the same
setup, surface and course can supply a starting estimate. At least three must
agree on grip and steering. Only corners reported by a majority of those
drivers can slow a newcomer, by at most 5%. Personal experience takes priority.

A timed lap outside caution lets the assigned PC update
the profile once. A cut lap or an untimed formation lap earns no update.
The next PC running that driver can use the saved experience when it forms up.
A reply arriving after the start cannot change the car mid-race.

The server keeps the latest 256 profiles in `Data/bot-learning-v1.json`.
Turning off the option returns to local learning and leaves the server file
available for later. To clear server history, remove that file with the server stopped.


**Derby.** Add AI before **Form Up** and give each entrant a start inside the
arena. AI drivers ready themselves, wait for GO and aim at other surviving cars.
They use reverse when a target is behind them or they get stuck. The arena and
stopped timers apply to them, and a driver with another life returns to its slot.

**Drag racing.** Add AI before building the ladder. Point each lane straight
through the finish gate (the last checkpoint). AI drivers stage automatically
with either **Hold** or **Roll Up**. Each waits for its own green, including
its dial-in delay. Skill affects reaction time. The car has to cross the gate
for a time. Neither derby nor drag needs a recorded lap.

**Circuit racing.** They need a layout with checkpoints and grid slots. **Record a lap as well**: without
one they guess the road between the checkpoints, and how fast it can be driven.

1. Sit in the car they will drive, load the layout, and press **Record Map** on the
   **Track** tab.
2. Drive two laps without stopping, as fast as you can without mistakes. Each lap you
   finish replaces the one before, so the second one, with a flying start, is the one
   that is kept.
3. Press **Stop Map**. The next grid drives it.

They then follow your line, to about a meter, at your speed: they brake, lift for a jump
and get on the throttle where you did. Skill is how much of your speed they manage, all
of it at 100 percent, a fifth less at 0. In a car with less grip than yours they find
that out and slow down. Where one of them is put back on the track, or slides off, it is
slower at that place from then on. A pit lane or a joker is driven by their own
reckoning. *Road width* is how much of the road they use to pass, and to cut corners
where no lap is recorded. It ends at a wall in any case. The AI tab says what the loaded
track has. A lap recorded before this kept no speed: drive it once more.

Every checkpoint has to be wide enough to take in the pit lane or the joker where those
go past it.

They are added and sent home between sessions only. Each one costs its PC as much as
another car on the track, so eight on one PC is a good first try.

What they leave alone: lap records, League Manager files, and map votes. [Track limits](#track-limits) do not judge them. Their tires do not
wear, and a stop changes nothing on the car.

On the console: `prm ai 6` for six, `prm ai 6 60 90` with a skill range, `prm ai off`.

### Multi-class racing

Two car types on one grid, scored as two races. There was no class concept
anywhere before this: a league running GT3 and GT4 together either scored them
in one list or ran two separate events, and locking the Garage List to a single
car was the workaround.

**A class is a property of the car**, so it is tagged on the **Garage List entry**
rather than assigned to a driver. Open the **Garage** tab, whitelist the cars as
usual, and type a class into the box on each row &mdash; `GT3`, `GT4`, whatever
your league calls them. Every driver in that car is in that class, for every race,
with no per-driver bookkeeping and nothing to remember when somebody switches car.

Keeping a [garage set](#garage-sets) per class and pressing **+ Add Set** for
each one builds the combined field without whitelisting it again. The class tags
travel on the entries, so the merged list is already grouped.

Leave every box blank and nothing changes: no class on any driver, no Class
column, no per-class section. That is what a single-class night is.

What you get once a class is set:

- **A Class column on the leaderboard**, showing the class and the driver's
  position *within* it &mdash; `GT4 P1` on a car running third overall.
- **Per-class positions** everywhere the board is drawn, counted within the
  class, so the leading GT4 is P1 in class while still being P3 on the road.
- **Per-class sections in the results file**, each with its own finishing order
  and its own class winner, under the overall table.

Details:

- **The overall order never changes.** A class is a way of reading the race, not
  a change to it: the GT4 winner did not beat the GT3 field, and the overall
  table still says so with the real race winner at the top of it.
- **Classes work with enforcement OFF.** "What class is this car" and "is this
  car legal" are different questions, and a league that wants two classes scored
  without policing anybody's setup is an ordinary thing to want. Tagging a class
  does not switch enforcement on.
- **Tagging an entry re-classes everyone in that car immediately**, on the next
  broadcast rather than the next time each driver happens to touch their setup
  &mdash; which for a driver already sitting on the grid is never.
- **A class survives a disconnect**, like a heat does. Generate Grid purges every
  record that is not a connected player, so the class is mirrored into the driver
  roster: a driver who drops out between two races comes back in their class.
- **A class name is capped at twelve characters** and stripped to plain ASCII.
  The results file is a fixed-width text table, and a longer or multi-byte name
  would shear every row after it.
- **Not idle-locked.** Unlike the lap count, a class can be changed mid-session:
  it changes how the board is *grouped*, not the distance under cars already
  running, and correcting an entry tagged wrong is exactly what an admin needs to
  be able to do the moment they notice.
- **Cup points are still scored on the overall order.** A per-class championship
  is a separate decision about how a season is scored, and it is not made here.

### The blue flag

Lapped traffic was displayed and never signalled. The board read `+1 LAP` and
neither driver was told anything: the backmarker got no blue flag, and the car
closing on them got no warning that the car ahead was not racing it.

Now, when a car a lap or more up comes within a couple of seconds of a
backmarker:

- **the backmarker is shown the blue flag** in the header, and gets a notice
  telling them to hold their line and let the faster car by;
- **the car doing the lapping is told there is a backmarker ahead**, on the
  app's notice strip only (not the HUD) rather than as a flag, because no
  series waves anything at the car doing the passing.

**Blue flags** in Race settings (and on the [race control
page](#race-control-page)) turns them off for the whole field, any time, a race
included: the flag showing goes at once. `blueFlags` in `config.json` sets the
server's default (on as shipped).

**The classification is the wrong list to read this off**, and that is the whole
of why it needed writing rather than reading. A lapped car sorts *below* the
entire lead lap, so the car directly above it on the timing screen is another
backmarker &mdash; while the car physically behind it on the road, the one
actually about to come past, is somewhere near the top of the sheet. Adjacency on
the board and adjacency on the track stop being the same question the moment
anybody is lapped. So the server sorts a second list by how far round the lap
each car is, ignoring *which* lap that is, and two cars next to each other in
that list are next to each other on the road.

**The gap is measured at a point both cars have physically passed**, on each
car's own lap: the backmarker went through checkpoint 7 of lap 4 at 214.6s, the
lapping car went through checkpoint 7 of *lap 5* at 216.1s, so it is 1.5s behind
them on the road. That is the same subtraction the gap column is built from, with
each stamp taken on the lap its driver was actually running. Nothing is
estimated and nothing depends on how many checkpoints a lap has.

Details:

- **Two thresholds, not one.** The flag comes out inside `blueFlagWithin` (2.0s)
  and does not go away until the gap opens past `blueFlagClear` (4.0s). A single
  threshold makes a flag that strobes: a car hovering either side of it turns the
  flag on and off several times a second, and a flag that blinks is one a driver
  learns to ignore. Both live in `config.json`, and a file with them crossed over
  gets the clear distance pushed clear rather than the pair swapped.
- **It clears the moment it stops being true.** Let the car by, pit, or watch the
  car chasing you retire, and the flag is gone on the next broadcast. Nothing
  holds it open.
- **Then it rests.** Once down, a car's flag is not lit again for
  `blueFlagRearm` seconds (8 as shipped, `config.json`), so two cars side by side
  swapping places on the road do not light it with every swap.
- **Told once, shown throughout.** The notice, its HUD line and the Lights app's
  moment come at most once every 30 seconds, and the backmarker heads-up as
  seldom; the flag itself stays in the header and on the Lights app for as long as
  it is out.
- **A caution outranks it.** Nobody is letting anybody by under a yellow, and a
  blue flag next to a yellow is two instructions that contradict each other. The
  server stops setting it under caution and on the pace lap, and the client ranks
  yellow above blue, so the two agree rather than one overriding the other.
- **Below the white flag.** A driver on their own last lap is being told their
  race is ending, which outranks being told to move over.
- **Not in qualifying.** Drivers are on their own laps and a car "a lap down" is
  just a car that went out later. There is nothing to let by.
- **It is a signal, not a ruling.** Nobody is penalised for ignoring it, and the
  classification does not change. It is the same choice the flags have always
  made here: a marshal who can see the incident is better at judging it than a
  distance comparison.

### Heats and transfers

Run the night as several short **heats** and then a **feature**, with the heat
results setting the feature grid &mdash; the format most oval and dirt leagues
actually run.

Set it up under **Race → Grid and heats**:

1. **Heats** &mdash; how many the night is split into. 0 turns the program off.
2. **Transfer** &mdash; how many drivers get out of each heat. They start the
   feature ahead of everyone who did not.
3. **Heat laps** &mdash; how long a heat is. 0 runs them over the race distance.
4. **Draw heats** &mdash; splits the field.
5. **Next up** &mdash; pick a heat, or the feature. This decides who **Generate
   Grid** puts on the track.
6. Set **Grid order** to **Heats** for the feature.

**Heats get their own lap count** because heats are short and features are long
&mdash; eight-lap heats into a thirty-lap feature is the ordinary shape of a heat
night. With one shared lap box the number had to be retyped between every session
of the evening, which is a thing to forget once and run the feature over eight
laps. Set **Heat laps** and the feature keeps the **Laps** box in Race settings;
leave it at 0 and both run the same distance, exactly as before.

**The draw is a serpentine**, which is how heat racing has always drawn them:
1st to heat 1, 2nd to heat 2, ... Nth to heat N, and then *back along the row*
&mdash; (N+1)th to heat N, (N+2)th to heat N-1. A straight round-robin would put
the four fastest drivers on four different poles and the four slowest all at the
back of their own heats, which makes the heats incomparable and a transfer worth
more out of one than another. The serpentine gives every heat a comparable
spread.

**What the serpentine walks is the Seed**, set beside the Draw heats button.
This decides which *heat* a driver is in, not where they start in it &mdash;
starting positions come from **Grid order** when you press Generate Grid, and
the two are separate questions.

| Seed | Order |
|---|---|
| **Quali** (default) | Qualifying best lap, fastest first. The right answer whenever qualifying was run: the draw exists to spread the quick drivers evenly and has to know who they are. Drivers with no time sort last. |
| **Random** | A shuffle, for a night with no qualifying behind it. |
| **Points** | Championship standings, leader first, for a league whose season decides the seeding. |

Two refusals rather than silent fallbacks, because a draw that looks deliberate
and is not is worse than one that says so:

- **A Points draw with nobody scored is refused outright.** It would otherwise
  fall through to join order &mdash; the order people happened to connect in.
- **A Quali draw with no times says so in chat** and draws in join order, which
  is what it has always done. The behaviour is unchanged so a league that has
  always drawn this way keeps what it had; the admin is simply told, and the
  other two seeds are there to take instead.

**A heat is an ordinary race run by a subset of the field.** Everything else
works exactly as it always did &mdash; the grid, the hold, the countdown or pace
lap, the flags, the results file. Generate Grid simply forms a grid of that
heat's drivers, and the entrant count reads the heat rather than the night.

**The drivers waiting for a later heat keep their cars and their controls, and
become ghosts.** They are not teleported, not frozen and not sent to a spectator
camera: they can drive the map, park on the hill and watch, or tab between the
cars in the race, for as long as the heat lasts. What they cannot do is touch it.
From the moment the grid forms until the flag, every client ghosts them, their
own included, so a bored driver on the racing line is scenery rather than a
race-ending accident. On their own screen it is only their car: the heat stays
solid, contact and damage included. The panel says which heat they are in and which one is
running, and a notice on screen says the same in words.

Their cars go solid again at the flag, along with everyone else's &mdash; the
un-ghost at the end of a session is one rule for the whole field.

**A heat's results are the heat's.** The results file, the session awards and the
cup round are built from the drivers who actually started it, so a twelve-car
night run as three heats writes three four-driver result files rather than three
twelve-driver ones with eight DNFs in each. The qualifying table at the top of
the file is still the whole night's field, because that is what the draw was made
from and qualifying is never split.

**The feature grid is the transfer order:** the heat winners on the front row,
then all the seconds, then all the thirds, with heat number breaking the tie
inside each row. So a three-heat night lines up 1st-of-H1, 1st-of-H2, 1st-of-H3,
2nd-of-H1... which is what makes a heat win worth having and stops one strong
heat filling the whole front of the grid.

**Drivers who did not transfer still race**, lining up behind everyone who did,
in their own heat order. Excluding them outright is the other reading of a
transfer and it is the wrong default for a league night &mdash; it sends half the
server to the spectator seats for the main event. An admin who wants a strict
transfer has **Sit Out** for exactly that.

Details:

- **A disqualification never transfers**, whatever place the sort left it in.
  The heat result is recorded after the joker ruling has run, so a driver
  excluded from a heat does not take a front-row start out of it.
- **Transfers survive a disconnect.** Generate Grid purges every record that is
  not a connected player, so heat results are mirrored into the driver roster:
  a driver who drops out between heat two and the feature comes back with the
  heat they were drawn into and the transfer they earned, on another player id
  too. A new draw, no heats, or Reset forgets them.
- **Qualifying is never split.** The draw is made *from* qualifying times, so a
  qualifying session that only let one heat out would be drawing heats from
  times set by the drivers it had already drawn. Qualifying always grids the
  whole field, even with a heat selected.
- **Setting the heat count to 0 ends the program** and forgets every draw and the
  heat distance with it, so a half-configured heat night can always be cleared.
  Reset Session does the same &mdash; a new evening starts with an undrawn field.
- **The heat distance is enforced on both sides.** The server ends the heat at
  it, and every client waves its own white and checkered flags off the same
  number &mdash; a heat whose length only the server knew would be flagged at the
  feature's lap count on every screen.

### Pace lap

Start the race **behind a pace car** instead of from the lights. Switch
**Pace lap** on in Race settings and **Start Countdown** is replaced by
**Start Race** on the grid.

Press it and:

1. The field is released **immediately**, with no countdown, under a **yellow
   flag**. Chat and the on-screen notice both say: *maintain position and limit
   your speed to 50 MPH (80 KM/H)*, and the driver bar carries a
   `PACE LAP · HOLD · 50 MPH (80 KM/H)` badge for as long as it lasts. The
   speed is the [caution speed](#caution-speed), 50 MPH unless an admin changes
   it, and each driver reads it in their own units first. With **Caution
   holds** set to **Leader only**, only the leader is held and the rest close
   up behind it.
2. The field runs a **formation lap**.
3. **GET READY** is called as the **car that started P1** comes within
   **50 m** of the line. It is a **statement, not a signal**: the notice and the
   badge change to say *GET READY: hold position until the green flag falls*,
   in the yellow the field is still under. Nothing flashes, blinks or beeps, and
   the Lights app keeps its pace lap lamps: drivers took the old amber flash
   for the green and jumped the start. No distance is shown.
4. The **green flag falls automatically** at a **random point between 5 and
   15 m** before the line, drawn fresh for every pace lap so the field cannot
   learn the spot and jump it. The point is never sent to any client.

   Both distances are to the **line itself**, wherever across it the car is
   heading, not to its middle. So a wide line works like a narrow one.

   **The pole-sitter runs the start**, whatever the running order says: a car
   that gets ahead of P1 on the formation lap does not call GET READY or the
   green. If P1 is no longer on the pace lap (retired, sat out, or already
   across the line), the leader on the road takes over, so the green still
   falls.

   Both only happen once that car has cleared the **last checkpoint before
   the line**: distance alone cannot be trusted earlier, because a back
   straight can pass close to the line mid-lap. So on a final sector shorter
   than 50 m, GET READY comes as P1 clears that checkpoint, and the green point
   is kept inside the sector. Place the last checkpoint at least 50 m out for
   the full warning.
5. Every driver's own crossing of the line then starts **their** lap 1. The
   green is one event for the whole field, but the field is strung out, so the
   lap each driver is on is still decided at the line by that driver.

**The formation lap is not one of your laps.** It is driven and not scored, so a
5-lap race behind the pace car is a formation lap **plus** 5 racing laps -- six
crossings in total. It sets no lap time and cannot take fastest lap.

**The leaderboard counts racing laps, not crossings.** During the formation lap
the Lap cell reads `PACE`, and after it the leader on the last lap of a five-lap
race reads `5/5`. It used to read `6/5`: the numerator was counting crossings
while the denominator counted laps of the race, which are only the same number
when no lap is given away. Qualifying's out lap has always been counted out the
same way. The results file still says so in its header, because
`Race distance: 5 laps` above a Laps column is worth settling on the page.

This is the one place the pace lap differs from the out lap a
[head-on grid](#branch-gates-two-ways-through-a-checkpoint) owes. That one is a
*racing* lap that merely sets no time, so it comes **out** of the distance; a
formation lap is not a racing lap at all, so it goes **on top**.

**The race clock starts at the green**, not at the release. Ninety seconds of
forming up still leaves the full ten minutes of a timed race, the header reads
0:00 through the formation lap, and finish times in the results are measured from
the green.

Two things stop a pace lap from hanging:

- **A red flag holds the green.** Red means stop where you are and wait, so a
  leader who coasts the last few meters to the line under one does not start the
  race by arriving. **Lifting the red resumes the formation lap** rather than
  ending it -- whatever the field was under before the stoppage, it is under it
  again afterwards. Call the green separately when the track is clear.
- **The Green now button ends it at any time.** A field that has crashed,
  spun or simply stopped never brings its leader back to the line, and rather
  than guess how long a formation lap may take, the marshal who can see the
  track calls it with the same button they use to go green early under a
  caution. If every driver has already crossed the line, the green falls on
  its own: a yellow that nothing can lift is worse than an early green.

**Races only, and circuits only.** Qualifying has no field to form up -- drivers
go out when they choose and the lap that matters is a solo one -- so a grid
formed by *Start Quali* keeps its countdown even with the rule armed. A
point-to-point sprint stage is driven once from the first gate to the last and
has no lap to form up on, so the switch is grayed out there, the server refuses
it if asked anyway, and loading a sprint stage switches it back off.

The distances are server settings in `Data/config.json` beside the plugin:
`paceReadyAt` (50 m, GET READY), `paceGreenNear` and `paceGreenFar` (5 and 15 m,
the green range; set them equal for a fixed point). Edit them with the server
stopped, or restart it after: the file is read at startup. GET READY is kept at
least as far out as `paceGreenFar`. A restart after a caution uses the same
three, measured off the car leading the frozen caution order: the one
restarting in P1. On
a track built in the editor and never saved, the server has no checkpoint count
to find the final sector with, so there is no GET READY and the green falls at
`paceGreenAt` (10 m) once the leader has first got `paceArmAt` (50 m) away from
the line.

### Rallycross joker laps

A **joker route** is a second, independent set of checkpoint gates describing
the alternate rallycross line. Build it in the editor with the **Joker**
tab and **+ Joker Gate Here** (gates are drawn violet in the world), and it is
saved and loaded together with the track layout - one layout carries both routes.

**The joker lap cannot be armed on a track that has no joker gates.** The rule
reclassifies anyone who did not complete the route exactly once, so with no route
that is every driver who finishes - disqualified for missing something that was
never there, and not told why until the results file is written. The toggle is
grayed out until gates are placed, the server refuses it if asked anyway, and
loading a track without a joker route switches it back off.

Switch **Joker lap** to **✓ Enabled** under **Race → Joker lap** and the rule is
enforced:

- The joker route must be completed **exactly once per race**, or twice after
  a [jump start](#free-starts-and-jump-starts) ruled as a double joker.
- **Lap 1 is closed** as shipped: any joker attempt on the opening lap is
  invalidated by the client on the spot - the progress is thrown away and
  nothing is reported. **Joker on lap 1** under the Joker lap switch opens it
  (`jokerLap1` in `config.json`, kept in rulesets). The pace lap is always
  closed.
- **A second run is penalised.** The driver is warned at its first gate
  (`JOKER ALREADY TAKEN: a second run is +30s penalty`), and **Extra joker**
  under the Joker lap switch decides what completing it costs:

  | Extra joker | What a second run costs |
  |-------------|-------------------------|
  | **Time** (default) | The seconds you set (30 as shipped) on the race time **at once**, for each run after the first, like a [checkpoint-skip](#checkpoint-skips-track-cuts) penalty: on the board's penalty badge, in the final classification, and servable in the pits when [Serve in pits](#serving-penalty-seconds-in-the-pits) is on. `0` is no penalty |
  | **Disqualify** | `Disqualified - Extra Joker` at the flag |

  `jokerExtra` (`"time"` or `"dsq"`) and `jokerExtraSeconds` (0-300, in steps
  of 0.5) in `config.json`. Kept in [rulesets](#rulesets), and locked while a
  session runs.
- At the flag the **server rules on every finisher**. Anyone who never took
  the joker is reclassified as **`Disqualified - Missed Joker`**, which goes
  straight into the results `.txt` alongside a `Joker` column showing the lap
  each driver used (`lap 4`, or `lap 4 x2` for a driver who took it twice).

#### Seeing the checkpoints

A driver gets **two poles** at the gate they are aiming at and two more, dimmed,
at the one after it - drawn by the mod in its own colors rather than BeamNG's
markers, which could not be made bright enough to see.

**No text on them.** The poles say where the gate is and the color says which
one is next; "CP 3" read at racing speed tells a driver nothing they can act on,
and it is one more thing painted across the racing line. Pit stalls are the same:
amber boxes, unlabeled, drawn as the box they test.

**The joker is marked out, but not with words either.** It is the one gate whose
state changes what you should *do* - owed, taken, or forbidden on lap 1 - and
getting it wrong is a disqualification, so it gets a faint violet fill between
its poles and a **symbol** on the gate face: a translucent red **cross** while it
is shut, a green **tick** once it has been taken, a faded **arrow** while it is
open. A sentence read at racing speed is a sentence a driver has no attention
for; a cross is not.

It used to carry the wording as well, and that came off once the symbols were
doing the work - `JOKER 1/2 (lap 1: closed)` is a second copy of what the cross
had already said, in the form nobody can read at speed. **The editor still
numbers and labels everything, joker included**: that is where the words are
worth reading, and where there is time to read them.

**Hiding gates is each player's own choice.** The gate button (two posts,
beside 🔊 on the menu bar and on the driver bar) opens a small menu with three
ticks, each on its own:

| Tick | Hides |
|---|---|
| **Checkpoints** | the armed and next checkpoint poles |
| **Pit lane** | the Pit In sign (its big **P**) |
| **Joker gate** | the joker gate, its fill and its symbol |

Each one changes your screen only, never the server or anyone else's, and is
remembered like the sound setting. The button's posts turn grey with a slash
while anything is hidden, and its tooltip names what. Hiding changes nothing
else: a hidden checkpoint still has to be driven through, still counts the lap
and still catches a track cut; a hidden joker gate still counts the joker, or
refuses it on lap 1. **Pit lane** never hides the stalls or PIT OUT: they keep
the 200 m rule (see [Pit stalls](#pit-stalls)), so you can always find your
stop. Direction markers have no tick and always stay. The ticks are separate
from the editor's **Hide/Show Gates**, so hiding gates to race never hides a
track you are building.

Two gates ahead and nothing else - a whole lap's worth of numbered rectangles
across the racing line is clutter, but a checkpoint nobody can see is worse.

The poles cannot simply be made wider to fix visibility: **their spacing is the
gate's width**, so poles further apart than the trigger would show a target that
does not score, and the first thing a driver would do is aim between them and be
told they missed. If a gate is genuinely too narrow to see, widen the **gate**
click it in the editor and raise its Width - and the poles follow.

**On track the joker stays violet**, painted the same violet the editor uses
rather than BeamNG's stock alternate-route orange - which sits close enough to
the main route's color that the joker read as more of the same lap, and this is
the one route where that mistake is a disqualification. The pole stays up after
the joker has been taken, dimmed and wearing its tick - *"you have taken it"* is
as much a thing a driver needs to know as *"you still owe it"*.

The symbol is drawn by the mod rather than by BeamNG's own gate markers, which
render **no text or shapes at all** - a stock marker can say where the joker is
and never what state it is in, which for the joker is the half that matters.

### Branch gates (two ways through a checkpoint)

A **branch gate** is another way through a checkpoint that already exists. Drive
through **either** gate and that checkpoint is cleared. That is the whole rule.

A branch gate never adds a checkpoint, so a lap is the same number of them
however you got round, and **the whole field is scored together**: one clock, one
running order, one results table.

Nothing records which gate you took, and nothing has to. There is no lane to be
on, no direction to be assigned, and no way to end up on the wrong one. Each
checkpoint is decided on its own, so a car that spins and turns round simply
clears the next checkpoint by whichever of its gates it drives through.

**The track follows the session, not the moment you loaded it.** A layout is
re-sent to any client that joins afterwards and to the whole field again when a
grid forms, so an admin no longer has to wait for everyone to spawn before
pressing Load. If two admins load different layouts, the last one the server
processes wins and is announced in chat - it is one server-side state, so
everybody ends up on the same track either way.

Build them in the editor's **Branch** tab. Pick which checkpoint the next gate
belongs to, drive to where the other way through it crosses, and place it. Both
gates are drawn on track and both light up green together, so a driver can see
the choice rather than having to know about it.

**Gates score in both directions**, which is what makes shared corners work. A
checkpoint everybody passes - a back stretch, a start/finish line - is crossed one
way by half the field and the other way by the rest, and counts for both. This
also fixes something older: a driver who **missed a checkpoint** and turned round
used to have to drive through it, carry on past, turn round again and come back
through. Now the way back through counts. Where direction really is the only
thing separating two legs of a track - a hairpin, or a figure-8 crossover - mark
that gate **one-way**.

A checkpoint can hold **as many branch gates as you place**. Three ways through
one corner is three gates on `CP 4`.

#### A head-on "suicide" oval

The field starts in two blocks facing opposite ways and races the same oval in
opposite directions.

1. **Main route, clockwise.** `CP 1` at turn 1, `CP 2` on the back stretch,
   `CP 3` at turn 2, and the **start/finish** line.
2. **Branch** tab. Set **Next gate is another** to `CP 1`, drive to **turn 2
   facing anti-clockwise**, and place it. Then set it to `CP 3`, drive to **turn 1
   facing anti-clockwise**, and place that.
3. Leave `CP 2` and the start/finish alone. Both directions cross them, from
   opposite sides, and both are credited.
4. **Grid** tab - place the grid, then turn half of it round: set **Slots 7 to
   12** and press **↻ Turn Around**.

That last step is the only thing that splits the field, because the way a start
position points is the only thing deciding which way a driver goes. A car facing
anti-clockwise reaches the anti-clockwise gate for `CP 1` first and clears the
checkpoint on it; a car facing clockwise reaches the other one. Neither is told
anything.

Both directions clear CP 1, then 2, then 3, then the line: same lap, same count,
directly comparable on the leaderboard the whole way round.

#### The out lap

A grid that is **not on the start/finish line** - which a head-on layout cannot
be, since two directions will not share one row of slots - gives its **first lap
away**, exactly as qualifying does. The run from the grid to the first crossing
is a fraction of a lap, and timed it would take fastest lap off every driver who
ever set an honest one. It is detected from the track and travels with the
layout, so there is nothing to remember on the night.

**A race's first lap counts - it just is not timed.** It is run off a standing
start, so it carries the launch and the scramble to the first corner and is not
the same measurement as a flying lap. A **one-lap** race is the exception: there
the standing lap is the only lap there is, so it keeps its time. So a 10-lap race is **10 crossings**, and
the first of them sets no lap time. That is the difference from **qualifying's out
lap**, which is a lap given *away*: not timed *and* not one of the laps you were
promised, so it is added on top of the allowance.

**The checkpoints are armed and drawn on the first lap like any other lap** - it is
the lap a driver least knows the circuit, and the worst one to hide the gates on.
It ends on the start/finish line like any lap, with the route driven: crossing
the line with checkpoints still owing does not end it.

#### Starting part way round: the first checkpoint

By default the out lap arms **CP 1**. On a grid part way round the circuit CP 1
is behind the field, past the line, so the run to the line has nothing lit and
the out lap then carries on all the way round to CP 1 and back.

In the editor's **Grid** tab, set **First checkpoint** to the first gate ahead
of the grid. A grid between CP 2 and CP 3 set to `CP 3` lights CP 3 at the green,
then CP 4, CP 5 and the line. The line ends the out lap, and the next lap starts
at CP 1 like any other. Pick `Start/finish` for a grid between the last
checkpoint and the line.

- It is saved with the layout and applies to every out lap on it: a race's,
  qualifying's, and the pace lap.
- Anything past CP 1 also marks the grid as off the line, so a short circuit
  that grids part way round within 250 m of the line still gets its out lap.
- A sprint stage has no out lap, so the picker is not offered there.
- Inserting, deleting or reordering checkpoints keeps it on the same gate.

#### Building the grid

Placing slots one car at a time is the tedious part, so the **Grid** tab
does it in bulk.

**Generate N slots, W abreast, from** either **My car** or a **start position you
have already placed**, then press **Generate Slots**. Pole is then a decision you
make once, by standing on it everything behind it is arithmetic. Generating from a placed slot rebuilds the
grid from there and leaves every slot before it alone.

**Rows can be any width from single file to eight abreast.** Two is a road-race
grid and an oval's, three and four are short-track and dirt formats, and one is a
stage start. Each row is **centerd on the anchor**, so an odd width puts a car on
the spot you stood and the rest either side, and an even width straddles it
changing the width never walks the grid sideways off the track.

Once a grid has been generated, three **sliders** appear: how far apart the rows
sit, how much room each car has beside the next, and how many are abreast. Drag
them and the grid moves under you - no driving back to pole to try a different
shape. They only ever touch slots the generator laid out; anything placed by hand
is left where you put it, and moving or deleting a slot by hand hands the block
back so the sliders stop claiming it.

**Slots sit on the road, and no slot goes under the map.** A slot is a level box
one car long, drawn on the ground the car stands on. On a hill or a banking its
centre can be on the ground with one end buried, so every slot the editor
places, generates, respaces, drags or turns stands on the highest ground under
its **whole footprint**, centre and corners, and the generator walks the ground
out from pole a few meters at a time, so a road that climbs or banks away from
pole is followed. A car is placed by its own size: its lowest point starts
0.1 m over the slot, so it barely drops. On a slope the downhill end sits a
little higher than the road.

**▼ Down** puts a floating slot on the ground in one press, then lowers it
0.1 m at a time, up to **1 m** under the ground found, for when a kerb, cone or
barrier under a corner holds a slot up. Held, it stops on the ground; going
under takes another press. **▲ Up** brings it back, but never off the ground.
Shift+scroll does the same. A slot saved by an earlier version, when
slots sat half a meter up, still puts the car on the ground, and is redrawn on
the road the next time it is moved, lowered or generated.

**Moving several slots at once.** Tick slots in the list (or press **All**), or
**shift+click** them in Place mode; picked slots draw magenta. In Place mode a
drag, turn or raise on any picked slot moves them all as one block. **Move
Picked Here** does it from the driver's seat: the first picked slot lands where
your car is, facing the way it faces, and the rest keep their places around it.

**↻ Turn Around** turns a range of slots through 180°, and on a head-on layout it
is the entire split: the way a slot points is the only thing deciding which
direction that driver races.

**Headings survive a respace**, which is what makes the head-on flow work:
**Generate** the block, **Turn Around** the back half, and *then* spread the grid
out - the turned-around half stays turned around. That holds when the **width**
changes too: the heading follows the slot, not the row, so "slots 7 to 12 go the
other way" stays true whether those twelve cars are in six rows of two or four
rows of three.

Every placed gate and grid slot also has **✕** (delete just this one),
**+ Before** (insert at your car) and **▲ ▼** (reorder). Editing the main route
renumbers the branch gates and sectors with it; deleting a checkpoint drops the
branch gates that belonged to it, and says so.

### Sectors

A **sector** is a stretch of the lap timed on its own. A sector is not a
checkpoint: you name the two gates it runs between, so a circuit with thirty
checkpoints can have three sectors, for example **S1** from the start/finish to
**CP 3**, **S2** from **CP 3** to **CP 6**, and **S3** from **CP 6** back to the
line.

On the editor's **Main** tab, under **Sectors**:

- **+ Add Sector** adds one that starts where the last one ends. Set its two
  ends with the pickers, and remove it with **✕**. The ones after it move up a
  number. A layout can have up to 20 sectors.
- Each end is a checkpoint or the **Start/finish** (**Start** or **Finish** on a
  point-to-point stage). An end on the line stays on the line when you place
  more gates after it, because the last gate is always the line.
- The gate list shows where each sector ends and starts, such as
  `S1 ends · S2 starts`.
- Sectors are saved with the layout and reach every driver with it.

**What drivers see:** when a car crosses a sector's end gate, that driver gets
**S2 0:21.4** beside the lap time, with the gap to their own best for that
sector. Green is quicker, and a personal best is drawn purple. The time runs
from that car's last crossing of the sector's start gate, so sectors can meet,
overlap, or run across the line into the next lap. Sector times are display only
and score nothing. The out lap is not timed.

**With no sectors defined, every checkpoint closes a sector of its own**,
numbered by the gate. Layouts saved before sectors existed keep working this way.

- A sector that starts and ends at the same gate times nothing. The editor
  flags it, and the layout will not save until you fix it.
- Inserting, deleting or reordering checkpoints keeps each end on the same gate.
  An end on a deleted checkpoint moves to the gate before it.
- Sectors cannot be changed while a session is running.
- The server refuses a save whose sectors do not fit the route. Saving over a
  layout that has sectors with none (from an older client, say) is held for
  the admin to confirm, like every other section.

### Vehicle & setup locking (the Garage List)

The **Garage** panel (admin only) locks the session down to approved cars:

1. Drive the car you want to allow and press **+ Whitelist Current Vehicle**.
   The client fingerprints it (jbeam model + every part in the part config +
   every tuning variable) and sends it to the server.
2. Repeat to build a Garage List of allowed cars. The list persists in
   `Resources/Server/PhoenixRM Server/garage.json` across restarts.
3. Pick what a capture **Locks** (below), then flip the toggle to **Enforcing**.

### What a capture locks

| Mode | Model | Parts | Tuning | Paint |
|---|---|---|---|---|
| **Model** | locked | free | free | free |
| **Parts** (default) | locked | locked | free | free |
| **Strict** | locked | locked | locked | free |

Paint is not matched under any mode: it has never been part of the signature.

**Model** is for a series that chooses the car and leaves the build to the
drivers: any parts and any tune of an approved model are allowed, and only a
different vehicle is refused. Capture one of each model you want to allow.
Further entries of the same model change nothing under Model. The first one
on the list gives the car its class and name.

One switch for the whole session, not per entry. **Several allowed builds of
the same car (a choice of engine, a choice of gearbox) are several entries
under Parts**, one per build. Capture each variant you want to permit.

A Garage Set remembers its mode, and sets in different modes cannot be added
together, because the two would rule the same cars differently.

Refusals name the mode in force, so a driver is told whether the thing to undo
is a part swap or a tune.

While the list is enforced, **Choose a car** in [the lobby](#step-1---open-the-app) shows
drivers only what it allows: under **Model** every build of a listed model, otherwise the
listed cars that are saved configurations on the driver's PC. A car built in the session,
or from a file the driver does not have, is in no vehicle selector. The lobby lists it
with **Take** instead. The game's own way into the selector still shows every car, so an
admin can fetch a new one to add.

### Car names

An entry is listed under the label the game gave the car when it was captured,
which is often a model and a config name rather than what your league calls it.
**✎** on a row gives it a name to show instead; **Default** puts the captured
label back. Hovering a renamed entry shows the captured label.

The name is what everyone sees: the Garage tab, a driver's *cars you may run*
list, the messages about that entry, and the car column of the lap records for
laps set in it. **It changes nothing about matching.** The
model, parts and tuning signatures are untouched, so a rename never makes a car
legal or illegal, and it travels with **Save Current** and comes back with
**Load Set** and **+ Add Set**.

Either tier can rename, at any time. If the list changes while you are typing
(somebody removes an entry above it), the rename is refused rather than landing
on the wrong car.

It is kept in `garage.json` as a `name` beside the captured `label`. Edit it
there if you like; delete the `name` to go back to the label.

### Garage sets

A night that runs two series should not mean whitelisting both fields between
them. A **set** is the approved list saved under a name, in
`Resources/Server/PhoenixRM Server/Data/Garage/`, one file per set.

- **Save Current** writes the list above under the name you type, along with
  whether it is Parts or Strict. That mode is part of the series and comes back
  with it.
- **Load Set** replaces the list with that set.
- **+ Add Set** merges it into the list instead of replacing it.
- **Delete Set** removes the file. **Admin only**, like deleting a layout: a set
  is a whole field captured car by car and nothing puts a deleted one back.
  Clear Garage next to it stays open to a moderator, because that empties the
  live list and any saved set puts it straight back.

**Loading never turns Enforcing on or off.** A set that carried the switch would
start or stop policing the grid as a side effect of swapping series, which is a
much bigger action than the button says. Loading and adding are both refused
while a session is running: changing who is legal under cars already on track is
how a driver gets deleted mid race.

#### Adding sets together

**+ Add Set** is how a multi-class field is built out of the sets you already
keep. Load your GT3 set, add your Touring set, and the list is both. Correct
either of the real sets later and the combination is rebuilt from the corrected
ones, which is what keeping a hand-built third set could never do.

Three rules, and each of them refuses out loud rather than doing something
quietly:

- **Both sets must be the same Parts/Strict mode.** The two rule cars
  differently, not just list them differently. Adopting the incoming set's mode
  would re-rule every car already approved under the other one, and keeping the
  current mode would re-rule the cars arriving. Load the set on its own, or
  re-save one of them in the other mode.
- **Cars already on the list are not added twice.** The test is whether it is the
  same entry, on the full signature. Two *tunes* of the same parts stay two
  entries, because the list is also the menu a driver spawns a car from and
  collapsing them takes a choice away.
- **A merge that would pass the 60-entry cap adds nothing at all.** A field that
  looks loaded and is four cars short gets found when a driver is deleted on a
  race night.

Adding to an **empty** list behaves exactly like Load Set, mode included. There
is nothing to disagree with and nothing to merge into, so the first Add of an
evening is a load.

A **Load** still crosses modes freely. It replaces everything, so no half of the
field is left behind under the old rule.

### How it is enforced

Enforcement runs on two layers, because the server has no vehicle
introspection of its own:

- BeamMP's `onVehicleSpawn` / `onVehicleEdited` hooks cancel any car whose
  **model** is not on the list before it exists for other players.
- Each client reports its configuration signature on spawn and whenever its
  setup changes. One that the current mode does not match gets the vehicle
  **deleted**, and the driver told through three channels: the panel banner,
  the notice strip, and BeamNG's own **Messages** HUD app (which needs nothing
  open, so it reaches a driver running without the app or the chat).

The deletion happens **on the client**, which is not where it looks like it
should. `MP.RemoveVehicle` wants BeamMP's own per-player vehicle id, and the id
traveling on the config report is `veh:getID()` - a BeamNG game object id from
an unrelated numbering space. The client knows which car is its own without any
id, so it is sent the order instead.

**A client can lie.** The parts live on the client, so this is a rule for a
league running in good faith, not anti-cheat: what it costs a driver is
modifying the mod, rather than opening the parts menu.

### Admins, and the grid audit

**Nobody is exempt, admins included.** An admin in a car that is not on the list
is refused and has it deleted on exactly the same terms as any driver.

**So build the list with Enforcing switched off.** With it on, an unapproved car
is deleted a second or two after it spawns, which is before there is time to
press capture. The panel warns about this next to the switch. An admin without a
car can always still reach the panel to turn enforcement back off, so this
cannot lock anybody out of their own server.

An empty list never enforces anything either, so the first capture of a session
needs no special handling.

Non-compliant drivers appear in the panel's **Not on the list** block, and are
named in the line **Start Countdown** sends to whoever pressed it. That audit
**reports and does not act**: taking a car off the grid during the countdown
does more damage to the race than starting with one wrong setup in it.

### When a car that should be allowed is refused

The refusal a driver sees names the rule, which is all a driver can act on. The
**server console** prints the two signatures side by side - what the driver is
in, and what the list holds for that model - which is the comparison that
actually failed. Start there.

The usual causes are a BeamNG update that renamed parts (the rejection says so
if the entry recorded a different build) and a capture that was never stored,
which now reports itself rather than failing quietly.

### Upgrading an existing garage.json

Nothing to re-capture. A file written before parts and tuning were split loads
in **Parts** mode - the looser of the two, so an upgrade cannot silently start
rejecting tunes that were already being allowed - and the parts half of every
entry is recovered from the signature already on disk.

### Settings apply themselves

**Laps**, **Max resets** and the qualifying **Laps / Minutes** boxes have no Set
button. Type a number and it applies - half a second after you stop typing, or
immediately if you click away from the box. The value the server actually holds
is displayed beside each field, so what is in force is always readable.

A Set button earns its place when an edit is several fields that only make sense
applied together, which is why the **cup points tables keep theirs**. A single
number that is cheap to send and trivially changed again is not that, and
forgetting to press the button is a silent failure that turns up as the wrong
race distance.

Two consequences worth knowing:

- **An empty box is never sent.** It means "still typing", not zero and not
  unlimited - clearing `5` to type `12` must not spend the moment in between
  running an open session or an unlimited reset allowance. Type `-1` for
  unlimited resets, or `0` for an unlimited qualifying session.
- **Settings stay put for the whole event.** They live on the server, not in
  the app, and nothing but changing them again moves them: they survive Start
  Quali, Generate Grid, a countdown and **Reset**, and every admin's panel
  shows the same values because all of them are reading the server's. They are
  written to `Data/rules.json` too, so a map switch that restarts the server, a
  crash or a restart by hand comes back on the same rules. See
  [Rulesets](#rulesets).

### Rulesets

**The rules in force survive a restart.** Every rule in the Race tab
is written to `Data/rules.json` as it changes and put back when the
server starts. A map switch to a map the server did not have loaded used to
restart it on `config.json`'s rules.

Three things do not come back, because what they need is gone:

- **The heat draw.** The heat program (heats, transfers, heat laps, the draw's
  seeding) comes back; which driver is in which heat does not, since the drivers
  left with the restart. Press **Draw heats** again.
- **Custom grid order.** Its slots belong to the drivers connected when they
  were typed, so it comes back as Quali order.
- **A joker lap with no Joker Route.** The track is not loaded after a restart,
  so the joker lap is off until a track with a route is, the same refusal its
  switch gives.

**`config.json` still wins where you edit it.** The file keeps the defaults it
was written against. Change `totalLaps` in `config.json` and restart, and the
race runs to the new number; every rule you did not touch there comes back from
`rules.json`.

**A ruleset is every one of those rules under a name**, so a night that runs a
sprint, then a heat program, then an endurance recalls each in one click. The
**Rulesets** row is the first line of the Race tab:

- **Save** stores the rules in force under the name you type. A name already
  kept (in any case) says **Update** and replaces that set.
- Pick a set, then **Load**: every rule in the Race tab is replaced and
  the field is told in chat. Refused while a session is running, as each rule's
  own switch is. A set that arms the joker lap or the pace lap leaves it off on
  a track that cannot run it, and says so.
- **Server defaults**, picked and loaded the same way, puts `config.json`'s
  rules back.
- The set the rules in force match is ticked. Change one rule by hand and no
  set is ticked until you save or load one.
- **Delete** is **admin only**, like a garage set: nothing puts a deleted one
  back. Saving and loading are open to a moderator.

Up to 30 rulesets, names up to 32 characters. They live in `rules.json` beside
the rules in force. A `rules.json` that does not parse is never written over:
the rules still change for the night, but are not kept over a restart, and
rulesets cannot be changed until the file is fixed or removed.

### Race setup in the lobby

Admins and moderators have a **Race setup** page in [the lobby](#step-1---open-the-app),
beside **Lobby** at the top. It does what the Race tab does, with room to read it:

- **Tracks** lists the layouts saved for this map, with what each has, and the derby
  arenas under them. **Load** loads one, **Reload** puts the loaded one back as it was
  saved. Not while a grid, a session or a derby is on.
- **Rulesets** loads and saves [rulesets](#rulesets), and puts the server defaults
  back. Saving over a name asks first. Deleting one is still in the Race tab.
- **Every race rule**, in the same groups as the [server console](#the-server-console):
  race, grid and start, qualifying, heats, resets, cuts and limits, cautions, pits,
  tires, joker lap, hits and contacts. A rule that only matters with another one on
  shows once that one is.

Each rule is one line. A number or a choice has an arrow either side of it, and a choice
shows only the option in use, with what that option does under the rule's name. On a
controller, with the d-pad or the stick, up and down pick the rule and left and right
change it: left is off and right is on for a switch. The shoulder buttons go through the
groups.

A switch is sent as you flip it. A number or a choice goes just after you stop changing
it, so the options you pass on the way are never set, and starting an event from the
lobby sends it first. What you see is what the server
holds, so a rule another admin changes, or the console, changes on your page too, and
one the server refuses goes back to what it was and says why.

While a session runs only the rules that may change then can be changed, as in the Race
tab. With an [event loop](#event-loop) running the page says so: the loop sets the track
and rules of each event itself.

Choosing a timed race or an endurance with no race time set starts it at 20 minutes.

Still only in the PhoenixRM App: typing a grid order by hand, drawing the heats,
building tracks and arenas, and switching the map.

### What a checkpoint looks like

Two different drawings of the same checkpoint, for two different jobs:

- **In the editor** - the flat rectangle the crossing test actually uses, with
  its number and a direction arrow, drawn for the whole route at once so a
  layout can be checked. White is the start/finish line, orange the rest of the
  route, green your next target, violet the joker, amber a pit stall.
- **On track during a session** - BeamNG's own **gate poles**, two columns
  either side of the racing line, on the gate you are heading for and the one
  after it. Only those two: a whole circuit wearing poles is a wall of gates.

Both are as bright as their color allows. The poles take BeamNG's palette and
lift each color to the luminous version of itself - the hue is the engine's,
and the meanings a BeamNG driver already knows still hold, but a marker that was
a dark silhouette against a pale road or a low sun is now plainly a marker. The
one pole that is not merely brightened is **the gate after the one you are on**:
the engine ships that mode black, because in its own races it is not your
concern yet. This mod puts a marker there specifically so the line through the
corner reads before you arrive, so it is painted the orange of the route ahead
instead - visible, and a shade under the gate actually being aimed at.

### Driver UI (non-admins)

- **Checkpoint gates are drawn for everyone.** During a countdown, qualifying
  session or race the 3D oriented bounding boxes are visible on every
  connected client; the Hide/Show Gates toggle now only applies outside a
  session, where it exists to keep the editor view tidy.
- **Minimal mode.** A player who is not logged in as an admin (or is one and is
  racing, see [Racing as an admin](#racing-as-an-admin)) sees *only the
  leaderboard* while a session is live - header, session controls, editor,
  derby panel, login bar and all panel backgrounds are removed from the DOM.
  During a derby the leaderboard shows the derby standings instead.
- **Collapse it when you are not using it.** The **▲** button in the header
  or on the driver bar, mid-session - folds the whole app down to that one
  line, and **▼** brings it back. The bar that stays still shows the phase, the
  clock and your own lap, so a collapsed HUD is a status strip rather than
  nothing at all.

  **Alerts are not collapsed away.** A countdown, an out-of-bounds timer, a
  rejected vehicle, a pit or ghost readout and the regulation notices all keep
  showing: collapsing hides the panels you go looking for, never the messages
  that come to find you.

  **And the ones that matter leave the app entirely.** Every surface above is
  drawn by PhoenixRM, and the server's chat lines need the chat window open,
  so a driver running with the app minimised and chat closed saw none of it.
  Notices a driver would have to **act** on are mirrored to BeamNG's own
  **Messages** HUD app, which needs nothing open: the flags, the out lap, being
  put out of a session, running out of resets, a refused car, a joker ruling,
  where you start, a pit call and the derby.

  The running commentary is deliberately *not* mirrored - a reset count, a
  fastest lap, a ghost state, a name change. Pushing everything through is how a
  channel that has to be read becomes one that is not. Each kind gets its own
  icon and its own slot there, so a repeat replaces rather than stacks and a pit
  call cannot wipe a red flag.

  The state is remembered in `localStorage` like the size and the opacity, so
  it survives the pause menu and the next session.
- **Resize & fade - everywhere the app renders.** Drag the grip in the
  bottom-right corner to resize the panel, and use the ◑ slider to set its
  background opacity so it does not obstruct the view. In minimal mode the
  grip and slider sit on the leaderboard and the driver bar; everywhere else
  (admins on any tab, and drivers between sessions) they sit on the whole app
  panel and in the header, with ⤢ to undo a drag. The rows above the driver bar
  (login, Ready, the map vote, notices, pit and ghost clocks) have the bar's
  background and the board's width.

  The opacity is one shared setting, so fading the HUD means the same thing in
  every view. The two sizes are stored separately - the leaderboard alone and
  the full panel with its chrome are different things to measure, so resizing
  one never disturbs the other. Everything is remembered in `localStorage`.

  **The grip sizes the panel inside the app window, it does not resize the
  window.** BeamNG paints every HUD app into a fixed-size box
  (`.ui-app-host`, `overflow: hidden`) whose size belongs to the HUD app
  layout editor - *Pause → System → HUD Apps*, edit mode, drag the app's
  corner - and an app has no supported way to grow its own box. So the grip
  stops at that edge rather than dragging into clipped, unreachable space.
  **To make PhoenixRM bigger, enlarge the window in the layout editor
  first, then drag the grip out to fill it.** Shrinking the window in the
  editor pulls an oversized stored panel back in automatically.

  The driver bar also shows live joker/reset status and keeps a 🔒 button so
  the login prompt is always reachable.
- **A− / A+ size the bar's text.** Beside the ◑ slider on the driver bar, and in
  the admin header, where it sizes the timing run (the clocks, checkpoint, lap
  time). Remembered like the opacity. The countdowns (`LEFT`, `Q`, `ENDS`) are
  white and outlined so they read over the road at any fade.
- **The status bars have a fixed layout in all three panels.** The first row is
  the live status run - phase, checkpoint, distance, clocks - and the flag and the
  two window controls (the size reset and the collapse) are **pinned to its
  right-hand corner**, in the same place at every panel width and in every state. Everything else sits **below it, left aligned**, and takes a
  third row only when it will not fit on the second: the rules in force
  (`JOKER`, `RESETS`, the out-lap notice), the states, the badges, and the admin
  controls with the fade slider.

  The split is not cosmetic. Every readout on the run changes width as it changes
  value, so with the controls immediately after them the buttons moved while you
  were reaching for one, and the wide text decided where the row broke.
  Collapsing does not rearrange it: that removes the panels *below* the header,
  and the header keeps the same layout folded or not, so the corner pair is in
  the corner in every view.
- **One slider fades every surface.** The ◑ control drives the panel fill, the
  header's tint and its bottom rule together. It used to drive the fill alone, so
  a HUD faded to nothing still had a solid orange band across it.

### Racing as an admin

An admin or moderator who is in the race gets the drivers' view, from the countdown
until they are home or out: the driver bar, the leaderboard, and one thin row of
race control between them.

| On the row | |
|---|---|
| **Caution**, then **Restart** or **Cancel restart**, and **Green now** | In a race |
| **Yellow**, **Green** | In qualifying |
| **Red flag** / **Lift red** | In both |
| **End** | Ends the session or the derby for everyone. Asks first |
| **2 incidents, 1 report** | What has come in since you last had the lists on screen, and the reports still open. Press it to see them. They can wait: you can [rule on a race after it](#after-the-race), too |
| **Full panel** | The whole panel, until this session ends. **Race view**, at its top, goes back |

The whole panel comes back by itself when you finish, retire or are put out, and you
have it throughout when you spectate. On the grid and at a derby's Form Up it is
still there too, for the start buttons. A panel left open with **Keep open** on also
stays: close it, or press **Race view**.

### Broadcast board (spectators)

A board for someone **watching rather than driving**: the whole field at once,
who is out and why, the championship, and a camera you steer by clicking a name.
It is not another view of the leaderboard - the questions are different. A
driver's HUD answers *where am I, what lap, how many resets left*; a
broadcaster has none of those.

**Getting to it.** Sit the session out with **👁 Spectate** (or finish the race
- a driver whose car has been taken is a spectator too), then press **📺
Broadcast**. The button is in the header between sessions and on the driver bar
during one, and it is offered to **admins as well**: the person running the race
night is usually the person streaming it, and spectating is an entry decision
that has nothing to do with rights.

**The race is solid on your screen.** Only your own car is a ghost: you see it
normally, everyone else sees it translucent, and nobody can touch it. Every
other car is solid and opaque, so contact and damage show.

**Ghosts look solid while you watch.** A car that is a ghost for a reason of its
own (a reset, ghosted practice, ghost qualifying, a finisher, a placement) is
still a ghost in the physics on every screen, yours included, but it is not
drawn see-through on yours while you are spectating, out of the race (finished,
retired, out of the derby), sitting out a running session, or have no car at
all. See-through means "you will pass through this car", which only tells a
driver anything. The moment you are back in the field, ghosts fade again. A grid forming no
longer moves your camera: whoever you were watching, you stay on them.

**It is the whole app while it is on.** The header, the session controls, both
editors, the derby panel, the login bar, the leaderboard and every alert overlay
come off the screen - a broadcaster is not in the session, so a pit readout or
an out-of-bounds timer belongs to somebody else and would go out over the
stream. Everything worth keeping is on the board's own strip: phase, race clock
or qualifying clock, the lap the leader is on, the session flag, and who holds
the fastest lap. **✕** on that strip is the way back.

**The board does not outlive the spell that showed it.** Being out of the field
is two things wearing one name: pressing **Spectate** is a decision that lasts,
while taking the checkered flag makes you a spectator for the few seconds
between your finish and the results. So the switch is cleared when you rejoin
the field - press **📺** once per session you sit out, and merely finishing a
race never puts you in the board.

It *is* remembered while a spell lasts, which is why the setting is stored at
all: BeamNG rebuilds this app whenever the HUD layer goes (opening the pause
menu does it), and without that the board would vanish every time you paused.

**Click a name, get the camera.** Clicking any driver switches to their car and
puts you in **orbit**. That is the one place in the mod that sets a camera
*mode* - everywhere else the view is the driver's own business and is left
alone - and it is deliberate here, because a chase camera on that car is exactly
what the click was asking for. The row you are actually watching is marked with
a 👁 and a highlight; that comes back from the game rather than from the click,
so a name whose car is not loaded on your machine yet leaves the marker where it
was rather than claiming a camera it never got.

Drivers who are **out** get their own block under the field, with the ruling
that put them there - the same text the results file records - and the place
they were running in when they stopped. Their names are clickable too: the car
is still where it stopped, and the wreck is often the shot. Drivers who are
merely **sitting the session out** are counted at the foot of the board rather
than listed, because a board that puts them among the runners is claiming a
bigger field than the one on track.

**Gap and interval.** `Gap` is seconds behind the leader, `Int` seconds behind
the car directly ahead. Both are read at *this driver's own last checkpoint* -
see [Time behind](#time-behind) for what that means and what it costs. Beside
the position you also get **places gained or lost since the grid** - a green
`+2` or a red `-1` - which answers a different question: not how far away the
car ahead is, but how the race has moved since the lights. An `Int` inside a
second of the car ahead, on the same lap, is picked out in orange: that is a
fight.

**Who is who.** With [teams and car numbers](#teams-and-car-numbers) set, each
name carries the car number on a chip in the driver's color (their own, else
their team's) and a bar of that color.

**Last lap and tags.** `Last` is each driver's last lap: gold when it is the
session's fastest (as `Best` marks it), green when it is their own best. The last column carries
tags for what a commentator mentions once it has happened: **J** for the joker
taken, **P2** for pit stops made, **+5s** for penalty seconds, **BLACK** for a
black flag out.

**Race control.** Under the field, the latest five things that happened, with
the race clock: the lead changing hands, a new fastest lap, a car out and the
ruling, pit stops, jokers, penalties and black flags, and the flags (green,
caution, red, checkered). It starts afresh with each session, and says nothing
about what happened before the board was open.

**Derbies get their own view.** A [Demo Derby](#demo-derby-parallel-game-mode)
is a parallel game mode with its own field, its own clock and its own way of
going out, and the racing field is untouched by one - so while an arena is
running the board shows the derby and not the race that happened before it.
The cars still in come first, with their numbers and colors, a deathmatch's
lives as pips, and resets used when resets are limited. The cars out follow in
the order they went, latest first, with the place they finished, when and why.
The strip carries the derby clock, how many are still in and the format (last
man standing, or deathmatch and its lives), and an **Arena** log under the
field says who went out and why, who lost a life, and who won. A derby the board
sees decided stays up with its **WINNER** until a race session or a drag ladder
goes live. Names click through the same way; the wreck is usually the shot.

**A drag ladder gets its own view too.** While a
[ladder](#drag-racing-parallel-game-mode) is built and no race session is live,
the board shows it instead of the last race, and a decided ladder stays up until
it is cleared. A live race session takes the board back while it runs, and a
derby under way comes first. Top to bottom:

- **The pass on the strip**: a small christmas tree (the ambers stepping down,
  the green, the red light), the round and which pass of it, and each lane with
  its prestage and stage bulbs, seed, driver, dial-in when the ladder runs one,
  reaction time, ET and trap speed as they land, then the winner or why a lane
  lost (red light, breakout, DNF). Between passes it is the pass called next,
  marked **Up next**.
- **The bracket**: a column a round, a card a pass with seeds, names and ETs,
  lines following each driver to their next pass (the ladder is reseeded every
  round, so they cross), the rounds still to be drawn dashed, the losers
  bracket under the winners, the pass on the strip outlined, and the winner at
  the end. A long ladder scrolls sideways inside the board.
- **The field**: seed, record (or points), best ET, RT and speed, and status.

The strip shows the round and pass, how many drivers are still in, and the low
ET where a race shows its fastest lap; once the ladder is decided, the winner.
Every name clicks through to the camera.

**Points.** With a [cup](#cup-points) running, a **Race / Points** pair appears
on the strip. The points view is the championship as the server ranks it -
position, driver, rounds scored, wins and total - and it computes nothing
itself, which is the same split the admin cup panel keeps. A standings row is a
*roster* identity rather than a connection, so it is clickable only while the
driver it is bound to is on the server. Opening the board (or switching to
points) pulls the standings, so a board opened halfway through a race night
shows the real table rather than an empty one.

The board is resizable and fades with the ◑ slider like every other panel, and
it keeps **its own stored size**: a stream graphic and a driver's leaderboard
are not the same thing to measure.

## Broadcast feed

Live race data for your stream's overlay software: the running order, the
starting grid, laps and lap times, gaps, who has taken the joker, pit stops,
flags, and what just happened. Your own game serves it **on your own PC**, so a
browser source in OBS, a vMix data source, or a page you wrote yourself can read
it as the race runs.

A [Demo Derby](#demo-derby-parallel-game-mode) and a
[drag ladder](#drag-racing-parallel-game-mode) are in it too: who is still in
the arena and how each car went out, the ladder round by round with every
pass's times, and the tree on the strip. The overlay switches to them by itself
while one runs, and has two views of its own for the ladder: a
[bracket](#derby-and-drag-on-the-overlay) and the pass on the strip.

**It works on a rented server.** Nothing runs on the server for it. Every player's
game already receives the whole race about three times a second over BeamMP's
own connection; that is how the leaderboard works. The feed takes that copy and
serves it from your game on `http://127.0.0.1:8128`. The server opens no port,
starts no process and never goes online by itself (compare
[Online features](#online-features), which do, and are off on game hosts for
that reason). Any game connected to the server can run the feed, the race
director's or a commentator's spectating from another PC.

**It runs while your game is connected to the server.** Leaving the server
unloads the mod with it, and the feed with it; your overlay shows "waiting"
until you are back, and picks up again by itself.

### Turning it on

Open **Feed** on the menu bar (everyone has it: it is your own PC's port) and
press **Turn on**. It stays on, across sessions and game restarts, until you
turn it off; the setting is kept in your BeamNG user folder
(`settings/raceManager/feed.json`), not on the server.

- **Port.** 8128 unless you change it. Anything from 1024 to 65535; change it
  if another program has 8128, and the panel says so if one does.
- **Other PCs.** Off: only this PC can read the feed. **Allow** lets a second
  streaming PC on your network read it too, and asks first: Windows will ask to
  let BeamNG through its firewall (allow **Private** networks). The panel then
  shows the address the other PC uses.
- **The links.** Once it is running the panel lists the overlay and data links;
  click one to select it, ready to copy. It also counts what is reading it.
- **The overlay's look.** **Copy editor link** copies the
  [style editor](#styling-the-overlay)'s link, to paste into your browser's
  address bar (the game will not open a page on your own PC); **Overlay folder** opens
  the folder its logos and fonts are kept in; **Show link** shows the editor's
  link to paste into a browser yourself; **New key** makes the old links stop
  working.
- **Race control page** (admins). The race-night buttons on a page of their
  own, for a second screen or a phone. See [Race control page](#race-control-page).

### Race control page

Spectating as race director, you may want the game's screen clear and the
controls somewhere else: a second monitor, a tablet or a phone. The **race
control page** puts the session buttons there, served by your own game from the
same port as the feed.

**Turning it on.** It is off as shipped and only an admin's panel offers it. With
the feed running, open **Feed** and press **Turn on** beside **Race control
page**. It asks first: anyone with its link can run the race as you while your
game is logged in. Then:

- **Copy link** copies this PC's link (`http://127.0.0.1:8128/control#key=...`),
  for a browser on a second monitor.
- **Copy network link** copies the link for a phone or another PC
  (`http://192.168.x.x:8128/control#key=...`). It appears once **Other PCs** is
  allowed above. The phone has to be on the same network as this PC.
- **Show link** shows both, to copy by hand. **New key** makes the old links stop
  working, and **Turn off** takes the page down until you turn it on again (the
  same key comes back).

Paste the link into the browser's address bar. Keep the links off stream.

**What it has.** The panel's race control, shown in the same phases and locked
the same way:

| Group | What |
|-------|------|
| Session | **Start Quali**, **Generate Grid**, then **Start Countdown** (or **Start Race** with a pace lap) and **Ready All** with the ready count |
| Flags | **Red flag** / **Lift red**; in qualifying **Yellow** and **Green**; on the pace lap **Green now** to end it |
| Caution | **Caution**, then **Restart** or **Cancel restart**, and **Green now** to go green at once |
| End | **End Session**, **Restart from grid** and **Reset**, each a second tap to confirm |
| Steward | During a race: pick a driver, then **Black flag** (with the stop's seconds and a reason), **Clear**, **Disqualify** (a second tap), **Give lap** or **Take lap**, and **Add time** or **Remove time** (with the seconds). Under a caution, **Up**, **Down** and **Move to P** |
| After the race | In the same place once a race is over: the time left with **+5 min** and **Make final** (a second tap), **Add time**, **Remove time**, **Give lap**, **Take lap**, **Disqualify** (a second tap), **Reinstate**, and **Undo** on each ruling. See [After the race](#after-the-race) |
| Reports | What drivers reported: **Watch**, **Rule on**, **No action** |
| Passed under caution | The passes still owed; **Show** lists the ones given back |
| Field | Place, name, lap and gap. **Watch** puts your game's camera on that driver, as clicking a name on the broadcast board does. On the grid, **Place** puts a called driver on their slot; **Remove** takes back an Add |
| Not in the field | Drivers left off a grid or with no car: **Place** (has a car, on the grid), **Add** or **Remove** |
| Caution rules | **Race back to the line** or **Freeze at the call**, **Free pass**, **Laps back** |
| Between sessions | **Track** (load a saved layout), **Race length**, **Qualifying**, **Grid order** (and **Pin** a driver to a slot under Custom), **Heats** (seed, draw, next up), **Ready check**, **Pace lap**, **Black flags** |

The header shows the phase, lap, clock and flag, and **Admin** or **Moderator**.
**Between sessions** is locked from the countdown or qualifying until the
session ends, as in the panel. A box you are typing in keeps your value until
you press **Apply**. Switching **Laps**, **Timed** or **Endurance** applies at
once, with the minutes in the box.

**It runs as your game.** Every button sends the name of an action to your game,
which runs the same function as the panel's button, so the server sees your login
and nothing new. If your game is not logged in as an admin the page says so and
shows only the field and **Watch**. It works while your game is running,
connected to the server, with the feed on.

**What it refuses.** Its key is its own: the style editor's key does not work
here, and this key does not work there. Requests from another web page are
refused, and ten wrong keys in a minute shut it for a minute. Only the actions
above exist, each value is checked (a whole number in its range, a mode on its
list, a layout on this map's list, a reason of 40 characters), and anything else
is refused. The server checks it all again, as it does the panel's.

### What it serves

| Link | What it is |
|---|---|
| `/overlay` | The ready-made overlay page (below). For an OBS Browser Source. |
| `/live.json` | Everything, one JSON document. Poll it as often as you like. |
| `/stream` | The same document pushed as it changes ([Server-Sent Events](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events)): event `state`, about three a second while a session runs. Also `event: style`, the overlay's look, first thing on connecting and again whenever it changes. `/stream?map=1` adds `event: track` and `event: cars` for a [track map](#the-track-map). |
| `/drivers.json` | Just the running order, a list at the top level (vMix, Companion). |
| `/grid.json` | Just the starting grid, a list. |
| `/session.json` | Just the session: lap, clock, flag. |
| `/events.json` | Just the last 30 events, a list. |
| `/teams.json` | Just the league's teams, a list (see [Teams and car numbers](#teams-and-car-numbers)). |
| `/camera.json` | Just the driver this PC's camera is on, or `null`. |
| `/derby.json` | Just the [derby](#derby-and-drag-in-the-data), always there (`phase` `idle` with none). |
| `/drag.json` | Just the [drag ladder](#derby-and-drag-in-the-data), always there (`phase` `idle` with none). |
| `/track.json` | The loaded track's shape, for a [track map](#the-track-map). |
| `/cars.json` | Where every car is, for the same map. |
| `/style` | The style editor for the overlay's look. Open it from the Feed panel: saving takes the key. |
| `/style.json` | The overlay's look, as last saved. |
| `/assets.json` | The files in the overlay folder (logos, fonts, a stylesheet), with the limits. |
| `/assets/<name>` | One of those files. |
| `/looks.json` | The [looks saved on the race server](#saved-looks-on-the-server), by name. |
| `/` | A page with all of these as links. |

Every answer carries `Access-Control-Allow-Origin: *` and `Cache-Control:
no-store`, so a page from anywhere can read it and nothing caches it. Nothing
here changes anything in the game. The one thing that can be written is the
overlay's own look ([Styling the overlay](#styling-the-overlay)), and only with
the style key; with the key and the game's admin or moderator login, a look can
also be [kept on the race server](#saved-looks-on-the-server).

### OBS, vMix and your own graphics

**OBS.** Add a **Browser** source, untick *Local file*, and paste
`http://127.0.0.1:8128/overlay?view=tower`. Width and height to taste (the page
is transparent). One source per view you want on screen.

**vMix.** *Data Sources* → *JSON*, URL `http://127.0.0.1:8128/drivers.json`,
refresh every second, then bind a GT Title's fields to `name`, `posText`,
`gapText` and so on. Every field has a ready-formatted text version (the ones
ending in `Text`), so no scripting is needed. For an "on board" title, use
`http://127.0.0.1:8128/camera.json` the same way. Or add the overlay page as a
*Web Browser* input.

**Your own page.** Listen to the stream, and fall back to polling:

```js
const feed = new EventSource('http://127.0.0.1:8128/stream');
feed.addEventListener('state', (e) => {
  const race = JSON.parse(e.data);
  // race.session.lapText, race.drivers[0].name, race.events ...
});
```

```js
const race = await (await fetch('http://127.0.0.1:8128/live.json', { cache: 'no-store' })).json();
```

### The overlay

`/overlay` is a ready-made page you can use as it is. It reads `/stream` and
falls back to polling `/live.json`. Pick what it shows with the address:

| Address | Shows |
|---|---|
| `?view=tower` | The running order: position, name, gap, and badges for the fastest lap (**FL**), the joker (**J**, **J×2**), pit stops (**PIT**, **PIT×2**) and penalties. With [mandatory pit stops](#mandatory-pit-stops) every car carries **PIT 1/2**, outlined until all its stops are made. Rows flash green or red when they move. Add last lap, best lap, places gained and more: see [tower columns](#tower-columns). |
| `?view=grid` | The starting grid, two by two. Before a grid is called, the provisional grid from qualifying. |
| `?view=banner` | One line: flag, session, lap, clock or time left, fastest lap. Or what you choose, a page at a time: see [the banner](#the-banner). |
| `?view=results` | The classification: gap, best lap and places gained. Titled *Provisional result* while the results are [provisional](#provisional-results), as the tower is. |
| `?view=ticker` | What just happened, a few lines at a time: laps, the joker, pit stops, flags, the lead. |
| `?view=map` | The track from above with every car on it, each in its bar color with its place. The car this PC's camera is on is ringed in the accent color. Size the source to the shape you want: the map fills it. See [the track map](#the-track-map). |
| `?view=bracket` | The drag ladder, round by round: see [derby and drag](#derby-and-drag-on-the-overlay). |
| `?view=pass` | The drag pass on the strip: the tree, and each lane's reaction time, ET and speed. |

Add any of: `&rows=10` (how many drivers), `&gap=interval` (to the car ahead
rather than the leader), `&class=GT4` (one class), `&scale=1.5`, `&theme=light`,
`&poll=1` (no stream), `&src=http://192.168.1.20:8128` (another PC's feed),
`&demo=1` (a sample race that moves, to set up a scene with no session running;
`&demo=derby` and `&demo=drag` for a sample derby or ladder).
Names are drawn as text, never as HTML: a driver called `<script>` is just a name.

A driver's **team** colors the bar beside their name and the chip with their
**car number**, and the team's logo sits next to it (see
[Teams and car numbers](#teams-and-car-numbers)). The colors, logos, font and
words are yours to change: next.

#### Tower columns

The tower always shows each driver's place, color bar, car number, team logo
and name. What comes right of the name is yours to choose: name the columns in
the order you want them, with a comma between them.

- **In the style editor**, the **Tower columns** card: click a column to add it,
  or type the names. That sets every tower you have open.
- **In the link**, `&cols=` does the same for that one browser source, so a
  second tower can show something else:
  `/overlay?view=tower&cols=gap,last,best,pits,badges`. A name the link does not
  know is left out.

| Column | Shows |
|---|---|
| `gap` | The gap to the leader, or to the car ahead with `&gap=interval`. LEADER on the top row (its time once home), the best lap in qualifying, and DNF or DSQ for a car out. |
| `interval` | The gap to the car ahead, whatever `&gap=` says. |
| `last` | The last lap time. Blank for a lap that set none (a standing start, a cut lap). |
| `best` | The best lap time, in the fastest-lap color for the session's fastest. |
| `lap` | The lap each driver is on: `3/10`, `PACE`, `OUT`. |
| `gained` | Places gained since the start, `+2` in the gained color, `-1` in the lost color. Races only. |
| `led` | Laps led. |
| `pits` | Pit stops made, or `1/2` with [mandatory pit stops](#mandatory-pit-stops). |
| `joker` | The joker lap, `L4`, or `×2!` when taken twice. |
| `resets` | Resets used. |
| `status` | Finished, DNF, DSQ, Waiting... Blank while a driver is simply racing. |
| `team` | The team's name. |
| `class` | The class. |
| `badges` | The badges: fastest lap, joker, pit stops, penalty, black flag. Off everywhere with the `badges` setting. |

Shipped, it is `gap,badges`: the tower as it always was. With any column other
than those two, each column's name shows above it (the `labels.col...` words in
the **Words** card; an empty one leaves that name out). Every column is as wide
as its widest cell, so the columns line up down the tower however long a team
name or how many badges a row has. For a stylesheet of your own, each column is
`.col` with `data-col` (`gap`, `last`...), and the names above them are
`.colheads`.

#### The banner

The banner is one line, and you choose what is on it. Name the items in the
order you want them, with a comma between them. A `|` starts a new **page**: the
banner then turns through its pages, a few seconds each, like a TV ticker.

- **In the style editor**, the **Banner** card: click an item to add it, or
  type the names; **New page** starts another page; **Seconds a page** is how
  long each one stays up. That sets every banner you have open.
- **In the link**, `&show=` does the same for that one browser source, so a
  second banner can show something else:
  `/overlay?view=banner&show=logo,flag,session,lap,time|leader,margin,fastest|order`.
  `&cycle=6` sets the seconds a page (`&cycle=0` puts every page on the one line,
  no turning), and `&per=5` how many drivers a page of the running order shows.
  A name the link does not know is left out.

| Item | Shows |
|---|---|
| `logo` | The league logo. Always first, on every page. |
| `flag` | The flag color stripe. After the logo, on every page. |
| `session` | The session (Session, or Qualifying) and its phase, or the flag's words while one is out: CAUTION, RED FLAG... |
| `title` | Your title, with the line under it above it. |
| `track` | The layout's name. |
| `lap` | The lap: `3/10`, `PACE`. Races only. |
| `togo` | Laps to go, counting this one (`1` on the last lap). Races only. |
| `time` | Time left in a timed race or qualifying, else the race clock. |
| `clock` | The race clock (qualifying's clock in qualifying). |
| `left` | Time left, in a timed race or qualifying. |
| `countdown` | The start countdown, while it runs. |
| `fastest` | The fastest lap: who, and the time. |
| `leader` | The leader (provisional pole in qualifying), with their number and team logo. |
| `margin` | The leader's margin over second: a time, or `+1 LAP`. |
| `order` | The running order: place, number, name and gap, and each driver's badges as on the tower (fastest lap, joker, pit stops, penalty, black flag). On a turning banner it steps through the field `&per` drivers at a time (5 unless the link says), up to `&rows`, before the next page. |
| `onboard` | The driver this PC's camera is on (see `camera`, below), with their place. |
| `heat` | The heat running, `2/3`, in a heat program. |
| `field` | How many drivers are in the session. |
| `joker` | How many of the cars still running have taken the joker: `5/8`. Only while the joker is in force. |
| `pits` | The pit stops the field has made, `6`. With [mandatory pit stops](#mandatory-pit-stops), how many of the cars still running have made all of theirs instead: `5/8`. Races only. |
| `latest` | What just happened: the newest line of the [ticker](#the-overlay). |
| `pass` | The drag pass on the strip, or called next: its round, and each lane's driver and ET once home. Only during a ladder. |
| `sponsor` | The sponsor. Always last, on every page. |

Shipped, it is `logo,flag,session,lap,time,countdown,fastest,sponsor`: one
page, which never turns. An item with nothing to say right now (no fastest lap
yet, no countdown running) is left out, and a page with nothing on it at all is
passed over for the next. One page with `order` on it still turns, through the
field. The words beside each value are in the style editor's **Words** card.
For a stylesheet of your own, the banner has `data-page` (1, 2...), each of its
cells `data-item` (`lap`, `order`...), and the part that turns is `.page`.

**Turning it by key.** Bind the keys in the game's **Options → Controls →
Bindings**, under **Gameplay**:

| Binding | What it does |
|---|---|
| **PRM banner: next page** | Turns now, as the timer would: the next drivers of the running order while there are more, else the next page |
| **PRM banner: previous page** | Back: the drivers before while there are, else the page before |
| **PRM banner: page 1** to **page 8** | Straight to that page. A banner with fewer pages ignores it |

Every banner the feed serves turns at once, each through its own pages (a link's
`&show=` included), and the page it lands on stays up for a whole cycle before
the timer moves on. The keys work in the game the feed runs in, while the feed is
on; the banner keeps its own timer either way. For pages that only turn by key,
give the link a long `&cycle=` (`&cycle=600`).

#### Derby and drag on the overlay

The views follow the feed's `show`: while a Demo Derby forms up or runs, or a
drag ladder is on, the tower, grid, banner, results and map show it instead of
the last race, and go back once a race session starts. A finished derby or a
decided ladder stays up until something else starts. `&mode=race`,
`&mode=derby` or `&mode=drag` pins a source to one, for a scene of its own.

| View | In a derby | In a ladder |
|---|---|---|
| Tower | The arena, the derby clock, and how many are still in. Cars still in have a dot for a place (a running derby has no order yet); the ones out are below in the order they went, with why (Demolished, Disqualified) and when. A deathmatch shows each car's lives. The winner gets the **WINNER** badge. | The entrants in standings order: record (`2-1`, or points), best ET, and Out (R2) once knocked out. |
| Grid | The arena's slots, with Ready or Not ready while it forms up. | The pass on the line, by lane, with each dial-in on a bracket night. |
| Results | Where each car finished and when it went out. | Record, best ET, best reaction time and best speed. |
| Banner | `session` says Demo Derby and its phase, `track` the arena, `time` the derby clock, `countdown` the start, `leader` the winner once there is one, `field` how many are still in, and `order` steps through the cars still in. | `session` says the round, `fastest` the low ET, `leader` the winner, `field` how many are still in, `order` the standings with each record, and `pass` the pass on the strip. |
| Ticker | Each car out, a life lost, the winner. | Each round, each pass's result, the winner. |
| Map | Every car; the ones out carry their place. | Every car. |

**The bracket** (`?view=bracket`) is the ladder as it is run: a column a round,
a card a pass with each lane's seed, driver and ET, the winner of each pass
bright and the rest faded, and **BYE** for a pass of one. Lines follow every
driver from the pass they won to the one they race next. The ladder is seeded
again every round, so the lines cross where the seeding moved someone. In
single elimination the rounds still to come are sketched in, dashed, so the
bracket reads to the final; a double elimination's losers bracket is under the
winners, with the final drawing from both. The pass on the strip glows, and the
winner's card ends the line. `&rounds=3` shows only the latest three rounds,
for a long ladder in a small source. A points night has no lines: everybody
runs every round.

**The pass** (`?view=pass`) is the pass on the strip or called next. Two lanes
face each other across the tree: each lane's prestage and stage bulbs, the
ambers (stepping down on a sportsman tree, all three together on a pro tree),
the green, and a red light for a lane that left early. Under each driver, the
reaction time, ET and speed as they come in, and the dial-in on a bracket
night; the winner gets **WINNER**, and **RED LIGHT**, **BREAKOUT** or **DNF**
say why a lane lost. Three lanes or more go one under another, under a strip of
ambers. The ambers and the green are the tree the game serving the feed shows
(every game connected gets it, driving or watching), so they keep time with the
strip; the stage bulbs and red lights are each lane's, from the server.

Both drag views show the ladder whatever `show` says, and `&demo=1` on them is
a sample ladder. For a stylesheet of your own, a derby or ladder tower has
`data-mode` and a `.sub` line; the bracket is `.bk`, `.bk-col` (with
`data-side`: `w`, `l`, or `f` for a final), `.bk-rhead`, `.match`, `.mlane` (with
`data-seed`; `.win` and `.lose`), `.mtag`, `.bk-lines` and `.bk-champ`; the pass is
`.vs`, `.vlane`, `.tree`, `.bulb`, `.vstat` and, with more lanes, `.prow` and
`.treebar`.

### Styling the overlay

**The style editor.** On the Feed panel, **Copy editor link**, then paste it
into your browser's address bar. BeamNG only opens websites it knows, never a
page on your own PC, so the game cannot open it for you. In your browser: every
setting on the left, and on the right the five views previewing
what you are doing, on a sample race (or **Live**, the session itself) over a
checker, a track, dark or light. Start from a **preset** (Phoenix, Midnight,
Paddock, Neon, Mono, Carbon) and change what you like. Nothing changes on stream
until **Save**; then every open overlay takes the new look within a second,
without a refresh (they get `event: style` on the stream; one that polls sees
`styleSeq` move and fetches `/style.json` again). **Revert** goes back to what
is saved, **Start over** to the defaults. **Export** and **Import** pass a look
between streamers as a file, to keep a league's broadcasts alike; send the logos
and fonts it uses along with it. Or keep it on the race server, next.

#### Saved looks on the server

The **Saved looks** card keeps looks on the race server by name, **Formula**,
**Rallycross**, for every streamer who joins it:

- **Save to server** keeps the look the editor shows now (saved or not) under
  the name you type. A name already kept (in any case) asks, then replaces it.
  It takes an **admin or moderator login in the game**.
- **Load** puts a saved look in the editor, checked like any save: nothing
  changes on stream until you press **Save**. Anyone connected may load one.
- **Delete** is **admin only**, like a ruleset: nothing puts it back.
- Up to 30 looks, each at most 16 KB (a whole look is about 4 KB). They are in
  `Data/looks.json` on the server and come back after a restart.

A look names its logos and fonts (`asset:logo.png`), and those files stay on
each PC: copy them into each streamer's overlay folder too. The card needs the
editor's key and the game connected to the server; the list refreshes by
itself.

From a script: `GET /looks.json` is the list (`looks`: `name`, `by`, `at`),
`canSave`, `canDelete`, `connected` and `broken` (why the server's file cannot be
written, or `null`). A `POST` to `/looks` with the style key, `{"op": "get",
"name": "Formula"}` (or `"save"` with a `style`, or `"delete"`), answers with a
`ticket`; the server's answer then arrives on `GET /looks.json?ticket=N` as
`reply`: `ok`, `op`, `name`, `error`, and for a load the checked `style` and the
`rejected` keys.

**The style key.** Saving and uploading take a key. The Feed panel's editor link
carries it after `#key=`, a part of an address no browser ever sends anywhere,
and the page takes it out of the address bar as soon as it opens. Without it the
page still shows and previews, but cannot save. **Show link** shows the same
link in the panel, to copy by hand (it also appears if copying fails). It can
change what your stream shows, so keep it, and that panel, off stream. **New key** makes a
new one; links already given out stop working. Ten wrong keys in a minute shut
writes for a minute.

**Your files.** Logos, sponsor art, fonts and a stylesheet live in the overlay
folder in your BeamNG user folder, `settings/raceManager/overlay/` (**Overlay
folder** on the Feed panel opens it), next to the look itself, `style.json`.
Upload them in the editor (it gives them a plain name), or copy them in.

- Images: PNG, JPG, GIF, WebP, SVG (an SVG with script in it is refused).
- Fonts: WOFF2, WOFF, TTF, OTF.
- One kind of stylesheet: CSS.
- Names are lower-case letters, digits, dot, dash and underscore.
- At most 64 files, 4 MB each and 32 MB in all. A file whose contents are not
  what its name says is refused.

A setting names one of these files as `asset:<name>`; an image may also be an
`https://` link.

**Every setting.** Each is checked when saved: anything that does not fit is
refused, named in the answer, and keeps its old value.

| Key | What it does | Default |
|---|---|---|
| `colors.bg`, `colors.bgAlt` | The panel, and every other row | `#0c0e14`, `#1a1d26` |
| `colors.fg`, `colors.muted` | Text, and the quiet text: gaps, labels | `#f2f4f8`, `#9aa3b2` |
| `colors.accent` | The leader's place, the joker badge, and a bar or number chip with no team or class color | `#ff7a1a` |
| `colors.fastest` | The fastest lap | `#b06cff` |
| `colors.gain`, `colors.loss` | Places gained and lost, and a moving row's flash | `#3ddc84`, `#ff5c5c` |
| `colors.pit` | The pit badge | `#3b82f6` |
| `colors.flagGreen`, `colors.flagYellow`, `colors.flagRed`, `colors.flagWhite` | The flag stripe and the flag line | `#1db954`, `#ffd400`, `#e53935`, `#f5f5f5` |
| `opacity` | The panel's opacity, 0 to 1 | `0.86` |
| `scale` | Size, 0.5 to 3. A link's `&scale=` wins | `1` |
| `radius` | Corner rounding, 0 to 1 (em) | `0.3` |
| `rowHeight` | Row height, 1.4 to 2.8 (em) | `1.85` |
| `nameWidth` | The widest a name gets, 6 to 20 (em) | `11` |
| `font` | `system`, `condensed`, `mono`, `serif`, `rounded`, or a font of yours (`asset:<name>`) | `system` |
| `weight` | `regular`, `bold` or `black` | `bold` |
| `uppercase` | Names in capitals | `false` |
| `bar` | The color bar: `team` (the team's, else the class's), `class`, `accent` or `none` | `team` |
| `classColors` | A color for each class, like `{"GT3": "#e11d48"}`; at most 16 | none |
| `nameFormat` | `full`, `last`, `code` (three letters, `CAR`) or `initialLast` (`A. Carter`) | `full` |
| `numbers` | Car numbers: `chip` (in the team's color), `plain` or `off` | `chip` |
| `teamLogos` | Team logos beside names | `true` |
| `teamLogoOverrides` | A file of yours for a team's logo, by its short code, like `{"PHX": "asset:phx.png"}`; at most 32 | none |
| `badges` | The fastest-lap, joker, pit and penalty badges, on the tower and in the banner's running order | `true` |
| `gained` | Places gained, in the results | `true` |
| `flash` | A row flashes when it moves | `true` |
| `flagStripe` | The flag-colored stripe | `true` |
| `towerColumns` | What [the tower](#tower-columns) shows right of each name: columns by name, `,` between them, each once. A name it does not know refuses the whole value | `gap,badges` |
| `logo` | The league's logo: above the tower, grid and results, and first on the banner | none |
| `sponsor` | Under them, and last on the banner | none |
| `title`, `subtitle` | Beside the logo; up to 40 and 60 characters | none |
| `banner` | What [the banner](#the-banner) shows: items by name, `,` between them, `\|` between pages (at most 8). A name it does not know refuses the whole value | `logo,flag,session,lap,time,countdown,fastest,sponsor` |
| `bannerCycle` | Seconds a banner page stays up, 2 to 60. A link's `&cycle=` wins | `8` |
| `css` | A stylesheet of yours (`asset:<name>`), loaded after the overlay's own | none |

And every word the overlay shows, 24 characters each: `labels.leader`
(LEADER), `labels.lap` (LAP), `labels.noTime` (NO TIME), `labels.race` (Race,
when the layout has no name), `labels.qualifying`, `labels.qualiResult`,
`labels.result`, `labels.provisional` (Provisional result), `labels.standings`,
`labels.startingGrid`, `labels.provisionalGrid`, `labels.noGrid`, the banner's `labels.session`,
`labels.timeLeft`, `labels.time`, `labels.start`, `labels.fastestLap`,
`labels.track` (Track), `labels.toGo` (To go), `labels.margin` (Margin),
`labels.order` (Running order), `labels.onBoard` (On board), `labels.heat`
(Heat), `labels.field` (Field), `labels.latest` (Latest), `labels.jokers`
(Jokers taken), `labels.pits` (Pit stops) and `labels.pitsDone` (All stops
made), the tower's column names `labels.colGap` (Gap), `labels.colInterval`
(Int.), `labels.colLast` (Last), `labels.colBest` (Best), `labels.colLap` (Lap),
`labels.colGained` (Gained), `labels.colLed` (Led), `labels.colPits` (Pits),
`labels.colJoker` (Joker), `labels.colResets` (Resets), `labels.colStatus`
(Status), `labels.colTeam` (Team) and `labels.colClass` (Class), the
badges' `labels.pit` (PIT), `labels.fl` (FL) and `labels.joker` (J), the
derby's and the ladder's `labels.derby` (Demo Derby), `labels.standing` (Still
in), `labels.lives` (Lives), `labels.winner` (WINNER), `labels.drag` (Drag
racing), `labels.pass` (Pass), `labels.upNext` (Up next), `labels.bye` (BYE),
`labels.et` (ET), `labels.rt` (RT), `labels.speed` (MPH), `labels.dial` (Dial)
and `labels.lowET` (Low ET), and `labels.waiting` (60 characters), shown while
there is no session. An empty badge word hides that badge.

**From a Stream Deck, Companion or a script.** A `POST` to `/style.json`
changes the saved look, merged with it: `colors` and `labels` key by key,
anything else replaced whole. `{"reset": true}` starts from the defaults. The
key goes in an `X-PRM-Key` header (or `?key=`):

```
curl -X POST http://127.0.0.1:8128/style.json -H "X-PRM-Key: YOUR_KEY" -d "{\"colors\":{\"accent\":\"#e10600\"}}"
```

The answer is `ok`, the `rejected` settings (a list, empty when all went in) and
the whole `style`. Files: a `POST` to `/assets/` and the file's name (`/assets/logo.png`), with
the file as the body, and a `DELETE` to the same address to remove one. Writes are refused from other web pages,
taken one at a time, and must say their length; a style is 64 KB at most.

**A stylesheet of your own** reaches every part. The page's root has
`data-view` (`tower`, `grid`...); tower, grid and results rows have `data-pos`,
`data-class` and `data-team` (the short code); the parts are `.panel`, `.brand`,
`.head`, `.flag`, `.title`, `.meta`, `.rows`, `.row`, `.pos`, `.bar`, `.carno`,
`.tlogo`, `.name`, `.gap`, `.badges`, `.badge`, `.slot`, `.banner`, `.results`,
`.toast` and `.sponsor`; the tower's columns are
`.col` with `data-col`, under `.colheads`. The bracket's and the pass's parts
are under [derby and drag](#derby-and-drag-on-the-overlay). The editor's colors are
set on the page itself, so a stylesheet's own wins over them only with
`!important`.

### The data

Everything below is **always there**: a value that is not known is `null`, a
count with nothing in it is `0`, and a list with nothing in it is `[]`. Times
are seconds. Every field ending in `Text` is the same value formatted the way
the app shows it (`1:23.456`, `+1.2`, `+1:02.3`, `+1 LAP`, `+2 LAPS`, `3/10`,
`PACE`), or `""` when there is nothing to show.

**The document.** `feed` is the schema version, `1`. `source` is
`"Phoenix Race Manager"`, `build` the client's version and `serverBuild` the
server's. `seq` goes up by one with every change, and `epoch` is when the feed
started (a new `epoch` means `seq` started again). `ts` is when this copy was
made. `connected` is `false` until the race arrives and after leaving the
server. `styleSeq` goes up whenever the overlay's look changes. `banner` is the
last [banner key](#the-banner) pressed in the game, `{"seq": 3, "go": "next"}`
(`go` is `"next"`, `"prev"` or a page number), or `null`: act on a `seq` you have
not seen. `show` is what the broadcast is about now: `race`, `derby` or `drag`
(see [derby and drag](#derby-and-drag-in-the-data)). Then `session`, `drivers`,
`grid`, `teams`, `camera`, `derby`, `drag` and `events`.

**`session`**

| Field | Meaning |
|---|---|
| `phase` | `waiting`, `grid`, `countdown`, `qualifying`, `racing`, `finished`, or `offline` when not connected. `phaseText` is the app's word for it. |
| `kind` | `race` or `quali`. |
| `mode` | A race's `laps`, `timed` or `endurance`; `null` in qualifying. |
| `pointToPoint` | A sprint stage rather than a circuit. |
| `layout` | The loaded layout's name. |
| `lap`, `lapTarget`, `lapText` | The lap the leader is on, the lap the race ends on (`null` in a timed race until the last lap is known), and both as text (`3/10`, `PACE`). Blank in qualifying. |
| `lapsToGo` | Laps still to run counting this one: `1` on the last lap. |
| `clock`, `clockText` | The race clock from the green (qualifying's clock in qualifying). |
| `timeLimit`, `timeLeft`, `timeLeftText` | A timed race's or qualifying's limit and what is left. |
| `clockStopped` | The clock is stopped under red. |
| `flag`, `flagText` | The flag the broadcast should show: `none`, `green`, `yellow`, `red`, `white` (the leader's last lap) or `checkered`. `flagText` says why: `CAUTION`, `PACE LAP`, `FINAL LAP`, `RED FLAG`... |
| `caution`, `cautionPending`, `cautionLaps` | A caution is out (positions frozen), called but not yet official, and the laps run under it. |
| `pacing`, `restartPending`, `greenReady` | Behind the pace car; a restart called; GET READY is out. |
| `finalLap`, `raceExpired`, `finishCloseIn` | The final lap called; a timed race's clock ran out; seconds until the finish closes. |
| `countdown` | 3, 2, 1 during the start countdown, otherwise `null`. |
| `jokerEnabled` | The joker lap is in force. |
| `pitStopsRequired` | The [mandatory pit stops](#mandatory-pit-stops) each driver must make in this race; `0` when there are none (and in qualifying). |
| `heat` | In a heat program, the heat running (`current`) and how many there are (`count`); otherwise `null`. |
| `fastestLap` | The session's fastest lap: the driver's `id` and `name`, the `time` and its `text`; or `null`. |
| `entrants`, `spectators` | Drivers in the session, and players watching (counted, never listed). |
| `gridSource` | `locked` once the grid is called, `quali` for a provisional grid from qualifying times, otherwise `null`. |
| `results` | [After a race](#after-the-race): `provisional`, `final` or `corrected`. `null` before that, and for results that were final at the flag and never changed. |

**`drivers`**, in running order (qualifying: by best lap). Spectators are left
out, and so is anyone not in the field for want of a car
([No car, no grid](#no-car-no-grid)).

| Field | Meaning |
|---|---|
| `id` | The player's id on the server, the key to everything else. |
| `name`, `account` | The display name (the alias, if one is set) and the BeamMP account name. |
| `position`, `posText` | Place, and `P3` (or `-` once out). |
| `class`, `classPos` | Class and place in it, when classes are used. |
| `status`, `statusText` | `racing`, `qualifying`, `finished`, `dnf`, `dsq`, `gridded`, `called`, `waiting`, and the app's word for it. |
| `out`, `outReason` | Retired or disqualified, and the ruling. |
| `gridPos`, `gained`, `gainedText` | Starting slot, and places gained since (`+2`, `-1`). |
| `lap`, `lapText` | The lap this driver is on (`3/10`, `PACE`, `OUT`). |
| `lapsLed` | Laps led. |
| `lastLap`, `lastLapText` | The lap just completed. `null` when it set no time: a race's standing-start lap, a cut lap. |
| `bestLap`, `bestLapText` | Best lap this session (the qualifying lap in qualifying). |
| `qualiBest`, `qualiBestText` | Best qualifying lap. |
| `fastest` | Holds the session's fastest lap. |
| `gap`, `gapText` | Behind the leader. In qualifying, best lap to pole's. |
| `interval`, `intervalText` | Behind the car ahead. |
| `lapsDown` | Laps behind the leader. |
| `jokerTaken`, `jokerLap`, `jokerText` | How many times the joker was taken, the lap, and `L4` (or `×2!` twice). |
| `pitStops` | Pit stops this session. |
| `pitStopsCounted`, `pitStopsText` | The stops that count toward the [mandatory ones](#mandatory-pit-stops) (one per lap), and `1/2` while that rule is on (otherwise the stops made, `2`, or `""`). |
| `finishTime`, `finishText` | Race time at the flag. |
| `penalty` | Time penalties, in seconds: checkpoint skips, [track limits](#track-limits) and [missed mandatory pit stops](#mandatory-pit-stops) added up. |
| `blackFlag` | A black flag is out for this driver (see [Black flags](#black-flags)). |
| `resets` | Resets used. |
| `lapsOwed`, `outOfPosition` | Under a caution, laps back awarded and not yet credited (`0` when none), and whether the car is still not at the tail of the lead lap (see [Laps back](#laps-back)). The overlay shows `OUT OF POS` in its Status column, or as a badge. |
| `number` | The car number, as text (`"07"` is not `"7"`), or `null`. |
| `team`, `teamName`, `teamShort`, `teamColor`, `teamLogo` | The driver's team: its id, name, short code (`PHX`), color (`#ff7a1a`) and logo link; `null` with no team. |
| `color` | The driver's color: their own (Teams tab), else their team's; `null` with neither. Use this one to color a driver. |
| `onCamera` | This PC's camera is on this driver's car (see `camera`, below). |

**`grid`**: `slot`, `id`, `name`, `class`, `qualiBest`, `qualiBestText`, and the
same `number`, `team`, `teamName`, `teamShort`, `teamColor`, `teamLogo` and
`color`, in slot order.

**`teams`**: the league's teams, each with `id`, `name`, `short` (2 to 4
capitals or digits), `color` (`#rrggbb`) and `logo` (a web link, or `null`).
`[]` when the league has none.

**`camera`**: the driver the camera is on, with their `id`, `name`, `position`,
`posText`, `class`, `number`, `team`, `teamName`, `teamShort`, `teamColor`,
`teamLogo` and `color`, as on their row. It follows a camera move within a fifth of a
second, session or not. It is `null` in free camera, and on a car that is not
in the field (a spectator's, or one the server has no row for). While `show` is
`derby` or `drag`, a player in it is taken from their row there (their place in
the derby or the ladder), with the same keys.

It is the camera of **the PC serving the feed**. If one PC drives and another
films, run the feed on the one that films.

**`events`**: the last 30 things that happened, oldest first. Each has `seq`
(rising; use it to tell new from seen), `type`, `ts`, `clock` (the race clock),
the driver's `id` and `name` (`null` for the session's own), and a ready-made
`text` line. None are made from the first copy after the feed starts, so a feed
turned on mid-race does not replay the race as news.

| `type` | Also carries | When |
|---|---|---|
| `session` | `from`, `to`, `kind` | The phase changes. |
| `countdown` | `count` | Each number of the start countdown. |
| `go` | | The start. |
| `abort` | | The start is called off. |
| `flag` | `flag`, `from` | The flag changes. |
| `caution` | `state` (`called`, `out`, `withdrawn`, `ended`), `laps` | A caution is called, made official, withdrawn or over. |
| `lap` | `lap`, `time`, `timeText`, `pb` | A driver completes a lap; `pb` when it is their best. |
| `fastest` | `time`, `timeText` | A new fastest lap of the session. |
| `joker` | `lap`, `count` | A driver takes the joker. |
| `pit` | `stops`, `lap` | A driver pits. |
| `leader` | `prevId`, `prevName` | The lead changes (in qualifying, provisional pole). |
| `finish` | `position`, `time`, `timeText` | A driver takes the flag. |
| `out` | `status`, `reason` | A driver retires or is disqualified. |
| `penalty` | `seconds`, `total` | A time penalty: what was added, and the total. |
| `derby` | `state` (`forming`, `running`, `decided`, `finished`, `cancelled`) | A derby forms up, starts, is down to its last car, is over, or is called off. Its start countdown comes as `countdown`, `go` and `abort`, the same as a race's. |
| `derbyOut` | `reason`, `position`, `standing` | A car is out of the derby: why, where it finished, and how many are left. |
| `derbyLife` | `lives` | A car is counted out in a deathmatch and keeps going on its next life. |
| `derbyWinner` | | The last car standing. |
| `dragRound` | `round`, `roundLabel` | The ladder moves to a new round. |
| `dragPass` | `round`, `roundLabel`, `pass`, `et`, `etText`, `speed`, `speedText` | A pass settles: the winner, with their ET and speed, and why the other lane lost if it fouled (`Semifinal: Alex Carter beats Mia Lindqvist, 7.612 @ 176.4 mph`). |
| `dragChampion` | | The ladder is won. |

#### Derby and drag in the data

**`show`** follows the broadcast board: `race` while a race session is on the
grid, counting down, racing or qualifying; else `derby` while a derby forms up,
counts down or runs; else `drag` while a ladder is under way (from the first
pass called to the last result); else `race`. A finished derby or a complete
ladder keeps `show` on it until something else starts.

**`derby`**, also `/derby.json`. With no derby it is there all the same, with
`phase` `idle` and `players` `[]`.

| Field | Meaning |
|---|---|
| `phase`, `phaseText` | `idle`, `forming`, `countdown`, `running` or `finished`; `phaseText` is No derby, Forming up, Countdown, Live (Decided once one car is left), Finished. |
| `format`, `formatText` | `lms` (Last man standing) or `dm` (Deathmatch). |
| `lives` | Lives each car has in a deathmatch; `1` otherwise. |
| `time`, `timeText` | The derby clock from the start; `null` before it. |
| `over` | One car is left: the derby is decided, the server just has not ended it yet. |
| `countdown` | 3, 2, 1 during the start countdown, otherwise `null`. |
| `arena` | The arena's name, or `null`. |
| `entrants`, `standing` | Cars in the derby, and how many are still in. |
| `winner`, `winnerId` | The winner's name and id once there is one, else `null`. |
| `oobLimit`, `stopLimit` | Seconds out of bounds, and stopped, before a car is counted out. |
| `players` | The cars, below: the winner, then the cars still in, then the ones out, the last out first. |

Each of `players`:

| Field | Meaning |
|---|---|
| `id`, `name`, `account` | As in `drivers`. |
| `position`, `posText` | Place in the list. `posText` is `""` for a car still in while it runs (there is no order until a car goes out), `P3` once placed. |
| `slot` | Where it starts in the arena. |
| `status`, `statusText` | `alive`, `eliminated` or `winner`; and WINNER, the reason, Ready or Not ready while forming up, or In arena. |
| `out`, `outReason`, `outAt`, `outAtText` | Out of the derby, why (`Demolished`, `Disqualified`), and when on the derby clock. |
| `lives`, `resets` | Lives left (`0` once out), and resets used. |
| `ready` | While forming up, whether the car is ready; otherwise `null`. |

Plus `number`, `team`, `teamName`, `teamShort`, `teamColor`, `teamLogo`,
`color` and `onCamera`, as in `drivers`.

**`drag`**, also `/drag.json`. With no ladder, `phase` is `idle`, `entrants` and
`rounds` are `[]` and `current` is `null`.

| Field | Meaning |
|---|---|
| `phase`, `phaseText` | `idle` (No ladder), `ready` (a pass called), `staging`, `tree` (the lights are coming down), `running` (On the strip), `result` (a pass just settled) or `complete`. |
| `format`, `formatText` | `single`, `double` or `points` (Single elimination, Double elimination, Points). |
| `lanes`, `advance` | Lanes a pass, and how many go through from each. |
| `tree` | `sportsman` or `pro`. |
| `dialIn` | A bracket night: each driver runs to a dial-in. |
| `practice` | The pass on the strip is a practice pass, not on the ladder. |
| `round`, `roundLabel`, `roundCount` | The round running (`Semifinal`, `Final`, `Losers Round 3`), and how many rounds are drawn so far. |
| `passIndex`, `passCount`, `passText` | The pass in that round, of how many, and `2/4`. |
| `champion`, `championId` | The winner once the ladder is decided. |
| `lights` | The tree as the game serving the feed shows it: `off`, `staged`, `amber1`, `amber2`, `amber3`, `green` or `red`. |
| `entrants` | Everyone on the ladder, in standings order, below. |
| `rounds` | The bracket: every round drawn so far, below. |
| `current` | The pass on the strip or called next, below; `null` with none. |

Each of `entrants`:

| Field | Meaning |
|---|---|
| `id`, `name`, `seed` | As in `drivers`, and their seed. |
| `position`, `posText` | Place in the standings (`-` once withdrawn). |
| `status`, `statusText` | `in`, `out`, `champion` or `withdrawn`; and In, Out (R2), WINNER, Withdrawn, or Offline for one not connected. |
| `out`, `online`, `outRound` | Out of the ladder (or withdrawn), connected, and the round they went out in. |
| `wins`, `losses`, `points`, `recordText`, `passes` | Their record, `2-1` (or `12 pts` on a points night), and passes run. |
| `dial`, `dialText` | Their dial-in on a bracket night. |
| `bestET`, `bestRT`, `bestSpeed` | Their best ET, reaction time and trap speed, each with its `...Text` (`bestETText` `7.612`, `bestRTText` `0.048`, `bestSpeedText` `176.4`). |
| `lastET`, `lastRT`, `lastSpeed` | Their last pass's, with `lastETText`, `lastRTText` and `lastSpeedText`. |

Plus `number`, `team`, `teamName`, `teamShort`, `teamColor`, `teamLogo`,
`color` and `onCamera`, as in `drivers`.

Each of `rounds`: `n` (from 1), `side` (`w`, the winners side or the only one;
`l`, the losers bracket; `f`, a final where they meet), `label`, `done`, `live`
(the round running) and `passes`. The ladder is drawn a round at a time and
seeded again every round, so follow a driver by `seed` from one round to the
next. Each of `passes`: `index` (from 1), `bye` (one car, through on its own),
`done`, `live` (the pass on the strip), `winner` (a name, once done) and `lanes`.
Each of `lanes`:

| Field | Meaning |
|---|---|
| `lane`, `seed`, `id`, `name` | The lane, and who is in it. |
| `dial`, `dialText` | Their dial-in, on a bracket night. |
| `rt`, `rtText`, `et`, `etText`, `speed`, `speedText` | Reaction time, elapsed time and trap speed (mph). |
| `foul`, `brokeOut`, `dnf` | A red light, ran under the dial-in, no time. |
| `pos`, `through` | Place in the pass, and whether it took them through. |
| `note` | NOT READY, RED LIGHT, BREAKOUT or DNF; `""` otherwise. |

Plus `number`, `team`, `teamName`, `teamShort`, `teamColor`, `teamLogo` and
`color`. A live pass's lanes are `current`'s until it settles.

**`current`**: `round`, `roundLabel`, `index`, `count`, `practice`, `time` (the
pass clock) and `lanes`, each a lane as above plus `delay` (a handicap start, in
seconds), `ready` (`null` until asked), `prestaged`, `staged` and `home`
(across the finish).

#### The track map

The map has two documents of its own, so the race document is never rebuilt
because a car moved. Neither is in `/live.json`.

**`/track.json`**, and `event: track` on `/stream?map=1` when it connects and
whenever the shape changes:

| Field | Meaning |
|---|---|
| `feed` | The schema version, `1`. |
| `rev` | Goes up whenever the shape changes (a layout loaded, a route recorded). |
| `layout` | The loaded layout's name, or `null`. |
| `recorded` | `true` for a lap recorded with [Record Map](#track-map-prm); `false` when the shape is the layout's gates joined in order. |
| `closed` | `true` for a circuit (join the last point to the first); `false` for a point-to-point stage. |
| `points` | The shape, flat: `[x1, y1, x2, y2, ...]`, world meters to a tenth. North is `+y`, so a screen draws `-y` downwards. A recorded lap comes with its corners already rounded, ready to draw as straight lines. `[]` with no track loaded. |
| `line` | The start/finish line (a stage's finish): `x`, `y`, where the drawn lap crosses the gate, and `hx`, `hy`, the gate's own facing (a unit vector, the way cars cross it), so a tick drawn across that facing lies along the gate. Without a recorded lap, the gate as placed. `width` is the gate's, in meters. `null` with no track. |
| `paths` | The extra routes, a list, `[]` with none. No joker while the joker is switched off. Each has `kind` (`pit`, `joker` or `branch`), `points` (flat, as above, never closed: only where the route leaves the lap, its ends on the lap), `recorded` (`false`: sketched from its gates until someone drives it) and, for a branch, `slot` (the checkpoint it is another way through) and `alt` (which of that checkpoint's branch gates, from 1); `null` otherwise. Draw them under the lap. |

**`/cars.json`**, and `event: cars` on `/stream?map=1` five times a second:

| Field | Meaning |
|---|---|
| `feed` | `1`. |
| `seq` | Goes up with every scan. |
| `ts` | When it was taken. |
| `cars` | Every car on the map: `id` (the player, the same `id` as in `drivers`; `null` for a car nobody owns), `x` and `y` in world meters. A car within 20 m of the lap or an extra route is placed on it, so it sits on the line you draw; further out it is where it really is. Join on `id` for the name, place and colors. |

The positions are read from the streamer's own game, five times a second, and
only while somebody wants them: a reader on `/stream?map=1`, or a poll of
`/cars.json` in the last five seconds. Draw between two scans if you want the
cars to glide; the overlay eases each one over a quarter of a second.

**What is never in it.** The feed is built from the lists above and nothing
else. Anything that only an admin's game receives (passwords, the results folder
on the server, the Discord webhook, update state) never reaches it, even when
the game serving it is an admin's.

**Changes.** New fields may be added without a new `feed` number; a field is
never renamed, removed or changed in meaning without one. Read the fields you
use and ignore the rest.

### Troubleshooting

- **"Port 8128 is in use by another program."** Pick another port in the panel
  and use it in your links.
- **"Port N is reserved on this PC."** Windows keeps some port ranges for
  Hyper-V and WSL. Pick another, well away from it (8128, 9128, 18128...).
- **Use `127.0.0.1`, not `localhost`.** Some PCs try `localhost` as IPv6 first,
  and the feed listens on IPv4.
- **The overlay says "Waiting for Phoenix Race Manager...".** The game is not
  connected to a PhoenixRM server, or the feed is off. It reconnects by
  itself.
- **Another PC cannot reach it.** **Allow** must be on, Windows must have let
  BeamNG through its firewall on a **Private** network, and the address is the
  one the panel shows, not `127.0.0.1`.
- **A page on the internet gets 403.** The feed only answers requests addressed
  to this PC or the local network, which keeps a web page from reading it
  through a borrowed name.
- **Many OBS sources stall.** A browser holds about six connections to one
  address. Use fewer overlay sources, or add `&poll=1` to some.
- **The style editor says Read only, or Save says the key is wrong.** Open it
  from the Feed panel again: after **New key**, older links stop working.
- **"Too many wrong keys".** Ten wrong keys in a minute shut writes for a
  minute. Wait, then open the editor from the Feed panel.
- **Nothing opens when I copy the editor link.** It is not meant to: paste it
  into your browser's address bar. If the panel shows the link instead of
  "Copied", select it and copy it yourself.
- **A team logo does not show.** A logo appears only once it has loaded, and a
  link that fails is left out. Discord attachment links stop working within a
  day: put the logo somewhere lasting, or upload it in the style editor and pick
  it under **Team logos**.
- **A new look shows on one PC's overlay but not another's.** The look is kept
  on the PC whose feed serves the overlay. Export it there, Import it on the
  other, and copy the files across.

## Teams and car numbers

Admins give the league its **teams** and its drivers their **car numbers** and
**pit stalls**, once, on the server. Every streamer's
[broadcast overlay](#broadcast-feed) then shows a driver's team color, logo and
number, and the [feed](#the-data) carries them for graphics of your own. The
stalls are for the race itself: see [Assigned pit stalls](#assigned-pit-stalls).
Open **Teams** on the menu bar; either admin tier may edit.

**Teams.** A name (1 to 32 characters), a short code (2 to 4 letters or digits,
like `PHX`, one team each), a color (a hex value, or one from the palette), and
optionally a logo link (`https://`, 256 characters at most) and a **pit stall**
(1 to 99) its drivers share. Up to 32 teams. Removing a team leaves its drivers
their numbers and their own stalls.

A logo link has to keep working for the whole season: a Discord attachment link
stops working within a day, so the panel refuses one. Use your league's site or
an image host, or give streamers the file to upload in their
[style editor](#styling-the-overlay), where it takes the team's place.

**Drivers and car numbers.** One row for each driver who is connected, saved in
the cup roster, or already listed, and a box to add anyone else by name. A
**color** of the driver's own (the swatch: the palette, a hex value, or **Team
color** for none) is theirs on the overlay and the [Mini-Map](#track-map-prm),
over their team's, so a league that only wants each driver in a color of their
own needs no teams at all. A car
number is 1 to 3 digits and belongs to one driver: `07` and `7` are different
numbers, both allowed. A **pit stall** (1 to 99) is the driver's own; empty,
they use their team's (the box shows it greyed). Pick a team from the list,
then **Save** the row. A row with no team, color, number or stall is taken off
the list. Up to 200 drivers.

**Who is who.** A driver is matched by their display name first (see
[Display names](#display-names)), then their BeamMP name, either case. Give
someone a display name and their team and number follow it at once.

**Where it is kept.** `Data/teams.json` on the server, so it survives restarts
and updates. If that file is broken (hand-edited, say), the server leaves it
alone and refuses changes until it is fixed or deleted, rather than writing over
a league's list.

## Cup points

A **cup** is a championship run across several events. It can be **all races,
all derbies, or a mixture of both** - points accumulate per driver and nothing
but ending the cup clears them.

It is **off by default and entirely optional** - with no cup running, races
behave exactly as they do without the feature. Everything below lives on the
**Cup** panel on the menu bar.

### Running a cup

1. Give every driver a **display name** first (Admin tab). Points attach to the
   saved driver, not to a connection - see [Display names](#display-names).
2. **After any reconnect or server restart, assign the guests again.** BeamMP
   reissues guest names at random, so a guest is never recognized; a player
   logged in to BeamMP is, once assigned (see [Who is who](#who-is-who)). The
   Cup tab's **Drivers** panel warns you how many are unidentified. A driver who
   races unassigned still scores, into a placeholder; assigning them afterwards
   moves those points onto them, so being late costs nothing. A guest who left
   during a race gets that race back with it.
3. Press **Start New Cup**, optionally naming it: letters, digits, spaces and
   `- _ .` only. Any other name is refused, and chat says so.
4. Run races and derbies as normal. Each finished event banks a **round**.
5. Watch the standings on the same tab.
6. **End Cup** clears every point in it. It asks twice, needs the **admin**
   password once anything has been scored, and [keeps a copy](#cups-that-were-ended)
   first. **Start New Cup** over a paused cup ends that one the same way.

**Pause without losing anything** with the Scoring toggle: a race finished while
it is off scores nothing, and the standings are untouched.

### Scoring

Points come off the **finishing position**. A driver who did not finish - DNF or
disqualified - scores nothing rather than being paid for last place.

Five presets ship. Loading one **fills** the table so you can then edit it; a
preset is a starting point, not a mode.

| Preset | P1 | P2 | P3 | P4 | P5 | … | Pays down to |
|---|---|---|---|---|---|---|---|
| 30P Aggressive | 30 | 27 | 25 | 23 | 20 | … | P24 |
| 25P Aggressive | 25 | 18 | 15 | 12 | 10 | … | P10 |
| 25P Moderate | 25 | 20 | 16 | 11 | 10 | … | P14 |
| 24P Linear | 24 | 23 | 22 | 21 | 20 | … | P24 |
| 35P Folk Race | 35 | 30 | 25 | 20 | 18 | … | P21 |

A position past the last non-zero entry scores **nothing**, which is what makes
a short table legal: 25P Aggressive simply pays no-one from P11 back.

**Save system** keeps the race table under a name of your own, in the same
picker, and **End Cup** leaves it alone. A saved name reaches every admin's
panel, so it is held to the cup name's rule: letters, digits, spaces and
`- _ .`, anything else refused.

### What a DNF is worth

**A retirement is not always a nil score.** A driver taken out of second place
has not had the same afternoon as one who never turned up, and which of those a
series pays for is a league decision - so it is a setting.

The place a driver was **running in when they stopped** is recorded whatever
ended their race - a disconnection, the admin closing the session, anything
added later. It appears in the results file beside the reason (`DNF -
Disconnected (was P2)`), and three rules decide what it is worth:

| Setting | A DNF scores |
|---|---|
| **Nothing** (default) | 0, as it always did |
| **Classified place** | its place in the final order, below everyone who finished |
| **Place when they stopped** | the position it was actually running in |

**Place when they stopped** can pay two drivers for the same position - a
retirement from second and a finish in second both score second. That is exactly
what the option is for; pick one of the other two if it isn't what you want.

A DNF is **never counted as a win**, however it is scored, and a
**disqualification always scores nothing** - that is what the penalty is.

### Qualifying points

Off by default. Give the quali table some values and qualifying starts scoring,
ordered by **best lap** - not by grid slot, which at the end of a qualifying
session is only where each driver started it.

Qualifying points are **held, not banked immediately**: they belong to the race
that follows and are added to that round when it finishes. The panel shows how
many results are waiting. Run a qualifying session with no race after it and
they are simply superseded by the next one.

### Derby points

Derbies score on a **table of their own**, because a cup may be all races, all
derbies or a mixture, and lasting eight minutes in a banger is not the same
achievement as winning a ten-lap race. It uses the same five presets and starts
out matching the race table, so an all-derby cup scores sensibly the moment you
start it.

Position is **survival order**: the last driver running, then whoever lasted
longest, and so on. The one place derby scoring genuinely differs from a race:

> **Everybody scores.** In a race, a driver who did not finish scores nothing
> not finishing is a failure to produce a result. In a derby, being eliminated
> *is* the result, and the position it produces is worth points.

**Turn derby points off** and derbies are simply not part of the cup: no round
is banked and no derby bonus is paid. Races go on scoring normally.

**Winning is not the same as finishing first.** A derby an admin ends early is
topped by whoever was still running, but nobody was the last one standing - so
that driver takes P1 points without it counting as a win, and without the
last-man-standing bonus.

### Bonus points

Bonuses belong to a **discipline**: race bonuses are only ever paid on a race
and derby bonuses only on a derby, so a derby can never collect a fastest-lap
bonus. Each is worth whatever you set it to and **worth nothing at zero**.

**Races:**

- **Fastest Lap** - the quickest lap of the race.
- **Halfway Led** - first to complete the half-distance lap. A one-lap race has
  no half way and awards none.
- **Hard Charger** - the classified finisher who gained the most places from
  their grid slot.

These are the same three the results file already reports; the cup consumes that
answer rather than working it out a second time.

**Fastest lap rule** - by default the fastest lap bonus is withheld from a driver
who did not finish. Switch it to *Any driver* if you would rather not.

**Derbies:**

- **Last Man Standing** - awarded only when somebody actually survived. A derby
  ended early by an admin has no winner and pays none.

Bonuses are defined as data on the server and the panel builds itself from that
list, so more can be added later without redesigning anything.

### What points survive

Everything except ending the cup:

| | Points kept? |
|---|---|
| Start Qualifying | ✅ |
| Generate Grid | ✅ |
| A countdown / phase change | ✅ |
| **Reset** (session reset) | ✅ |
| Server restart | ✅ |
| **End Cup**, or **Start New Cup** over a paused one | ❌ - but a copy is kept |

Cup state lives in `Resources/Server/PhoenixRM Server/Data/cup.json`, written on every
change. It is deliberately **not** in the `results/` folder, because
[Clear Results Cache](#step-7---results) deletes everything there.

#### Cups that were ended

Ending a cup first writes it to a file of its own, `Data/cups/<date>_<time>_<name>.json`:
every driver, round and adjustment, and the scoring. Chat tells the admin where.
If the file cannot be written, the cup is **not** ended. Nothing in the game
deletes these files.

To put one back: stop the server, copy the file over `Data/cup.json`, and start it.

### Standings

**Race and derby are kept separate, and summarized together.** The default
**Combined** table shows events scored, wins, race points, derby points, manual
adjustments and the grand total - so a total can always be accounted for.

Once a cup has held **both** kinds of event, two more tabs appear:

- **Races** - races scored, race wins, position points, qualifying points and
  race bonuses, ranked on the race total alone.
- **Derbies** - derbies scored, derbies won outright, survival points and derby
  bonuses, ranked on the derby total alone.

A mixed cup therefore contains a race championship and a derby championship as
well as an overall one, and you can read any of the three. A cup that only ever
held one kind shows just the combined table, without an empty column for the
discipline it never ran.

### Cup points in the results file

When a cup is running, every results file has the round that event banked under
its results - so the standings leave the game with the result, instead of being
retyped off a screenshot by whoever compiles them. **Derby results files carry
the same section**, in the same layout: a league reading two files from one
evening should not have to learn two formats, or find the championship in only
one of them.

```
--- CUP: Winter Series (round 4) ---
 Scoring: 30P Aggressive to P24, qualifying to P3 | DNF: none
Pos   Driver                 Race   Quali  Bonus  Round   Total
P1    Ryder                  25     0      0      25      110
P2    Phoenix                27     0      0      27      108
P3    Falcon                 30     0      8      38      91
P4    Nomad                  23     0      0      23      77

 BONUSES THIS ROUND
 Fastest Lap: Falcon (+5)
 Hard Charger: Falcon (+3)
```

- **Pos** is the championship position *after* this round, not the finishing
  position - the table is the standings, with what each driver scored today
  broken out beside their total.
- **Race / Quali / Bonus** are the parts of this round's score; **Round** is
  their sum. A driver who was not in this round shows `-` in all four rather
  than `0`: not scoring and not being there are different facts.
- Bonuses are **listed by name and recipient** underneath. A `+8` in a column
  does not say what it was for, which is the question somebody checking a
  championship a month later actually has.
- Manual adjustments, if any, are listed the same way - a total nobody can take
  apart is a total nobody can check.
- The numbers come from the cup's own tables, so the file and the Cup panel can
  never disagree about a total.

- A **Hits** column joins them when a round paid
  [hit points](#hit-points-in-the-cup).

A race night with no cup running produces exactly the results file it always
did; the section is simply absent. Qualifying does not get one either - its
points are [held, not banked](#qualifying-points), and they appear in the
**Quali** column of the race that banks them. Nor does an event that scored
nothing (a cup that is switched off, one at its round cap, or a derby in a cup
whose derby points are off): the file reports the round that was actually
banked, never "the round the cup is on".

Ties break on wins. Manual adjustments sit outside both disciplines - a penalty
applies to a driver's standing in the cup, not to one half of it.

Drivers who are not admins see a read-only copy between sessions. It is hidden
during a live session, where the leaderboard is what matters.

### Adjusting points by hand

Drivers disconnect, races get administered badly, penalties are agreed after the
fact. Press **±** on any standings row to open that driver's adjustment panel.

- Type a number and a reason, then **Apply**. A negative number takes points
  away.
- Or use the **quick buttons** (−1, −5, −10, +1, +5, +10) with the reason still
  in the box.
- Every adjustment is kept as its own **ledger entry** with its reason, who made
  it and when. The standings show earned points and adjustments as separate
  columns, so a total can always be accounted for.
- **✕** removes an adjustment outright rather than posting an opposite one: a
  mistake in the ledger is not an event that happened.

Adjustments are keyed to the driver's **cup entry**, not to their connection, so
they survive a reconnect and a server restart like everything else.

> **To fix a race that was scored wrongly**, rule on it before the next grid
> ([After the race](#after-the-race)) and the round is scored again. Later than
> that, drop that round and run it again
> rather than posting a compensating adjustment - the breakdown should describe
> what actually happened. The cup's round count is deliberately left alone;
> renumbering later rounds to close the gap would hide the correction.

## Event loop

**A race night with no admin.** A loop is a list of races and derbies on one map.
The server runs them in order by itself: practice, qualifying, the grid and the
race, each on a timer, all scored as one cup. At the end it resets the points and
starts over, goes on to another loop you saved, or stops.

### Making one

Open **Loop** in the menu bar and press **New loop**. It uses the tracks and
arenas already saved on this map, so save those first. A drag strip cannot be in
a loop.

| For the loop | What it does | As it starts |
|---|---|---|
| **Name** | The loop's, and its cup's. Letters, digits, spaces and `- _ .` | |
| **Drivers needed** | A session is not called with fewer. The loop waits for them | 2 |
| **Grid wait** | How long the grid waits for everyone to press Ready | 90 s |
| **Results** | How long an event's results stand before the next one is loaded | 60 s |
| **At the end** | **Start over**, **Another loop**, or **Stop** | Start over |

| For a race | What it does | As it starts |
|---|---|---|
| **Practice** | Time on the track before the first grid, to drive it and to join. 30 seconds at least | 5 min |
| **Qualifying** | Its length. 0 is none, and the grid is drawn at random | 5 min |
| **Race** | A number of laps, a time, or whatever the rules say | From the rules |
| **Rules** | One of your saved [rulesets](#rulesets), or the server's own | Server rules |

| For a derby | What it does | As it starts |
|---|---|---|
| **Wait** | Time before it is called, to join. 30 seconds at least | 2 min |
| **Lives** | 1 is last one standing. More is a deathmatch | 1 |
| **Time limit** | A derby nobody has won by then is ended | 10 min |

A server keeps 30 loops of up to 30 events each, in `Data/loops.json`.

### Joining and leaving

**Nobody is in a loop until they press JOIN**, on the bar at the top of the
panel. The same bar shows the event, what is happening now and how long is left.
Everyone else keeps their car, as a ghost while a session runs, and can drive
about and watch.

**Join at any time:**

| When you press JOIN | You are in |
|---|---|
| Practice, or between events | The next session |
| A grid being called, or a derby forming up | That one, at the back |
| Qualifying | At once |
| A race on a circuit, before half way | At once, from lap 1. Drive to the start/finish line |
| A race past half way, a point-to-point race, or a derby | The next session |

**Leave** at any time too. In a race it is a retirement, so it asks first. You
stay in the loop through every event until you leave, and through the next one
when it starts over.

- **Press Ready when the grid is called.** Whoever has not when the time runs out
  is out of the loop until they press JOIN again, so one driver away from the
  keyboard does not hold up the night.
- **Lost your connection?** Come back during the race and you are put back in it
  with your laps.
- **Retiring stands.** Joining again puts you in the next session.

### Running one

**Start** begins at event 1 with a new cup, which resets the points. With points
on the board it asks first and needs the admin password; the old standings are
kept in `Data/cups/`. Without points a moderator can start one.

- **Skip ahead** goes to the next step: calls the grid, places everyone and
  starts, ends the session, or loads the next event.
- **Stop** lets a session on track finish without the loop, keeps the cup's
  points and puts everyone back in the field as usual. **Resume** goes on from the
  start of that event, or from the next one if its results are in. After the last
  event there is nothing to resume: **Start** it again.
- **You can still run things by hand.** Every button works as before, and the
  loop goes on from whatever you did.
- **Your rules come back.** An event's ruleset and length last for that event.
  Change a rule while an event runs on the server's own rules, and the change
  stays.
- **Edits to a running loop** apply from its next event.
- **Reset Session**, **Clear Everything** and a map change stop it. Drivers
  cannot call a [map vote](#switching-maps) while it runs. Admins can.
- **A restart goes on** from the start of the event it was on, with the cup as it
  was, if the server comes back on the same map. An event whose results are in is
  not run again.

### What it does when nobody is there

- Too few drivers: it waits, and gives 30 seconds more once there are enough.
- Nobody ready on the grid: the grid is stood down, those drivers are out, and it
  waits for some to join.
- Nobody passes a checkpoint for 3 minutes in a race: the race is closed. Not
  under a red flag.
- The rules have no finish countdown: a loop's race uses 2 minutes.
- [Heats](#heats-and-transfers) are drawn and started by hand, so a loop's race
  has none.
- A track or an arena that is not saved any more: that event is skipped, and the
  server's console says so.

## The menu bar

One row under the title bar holds everything that is not the race in front of
you. Each item opens its panel right under the row, and the board and the
session controls step aside until it is closed (**✕**, or the same item again).
A closed panel is not built at all, so the app does less work than it did when
these were collapsed sections.

| Item | Who | What it opens |
|---|---|---|
| **Lobby** | everyone | The lobby page (see [Step 1](#step-1---open-the-app)). F3 does the same |
| **Race** | admins | Every race rule, in groups that fold to a one-line summary: **Qualifying**, **Grid and heats**, **Distance**, **Resets and penalties**, **Start**, **Pits**, **Tires and drafting**, **Cautions and flags**, **Joker lap** |
| **Layouts ▾** | admins | Every saved track, strip and arena on this map; click one to load it (see [Picking a track or an arena](#picking-a-track-or-an-arena)) |
| **Track** | admins | Saved layouts, the checkpoint editor, the starting-grid builder and practice approval |
| **Garage** | everyone | Admins: the Garage List. Drivers: the cars they may run, with Take and + New |
| **Cup** | everyone | Admins: scoring, bonuses and standings. Drivers: the standings, while a cup runs |
| **Loop** | admins | Races and derbies the server runs in order by itself (see [Event loop](#event-loop)) |
| **Teams** | admins | League teams (name, code, color, logo), car numbers and pit stalls (see [Teams and car numbers](#teams-and-car-numbers)) |
| **Derby** | admins | Demo Derby rules, entry and the arena editor |
| **Drag** | admins | The drag tournament: format, lanes, the tree, dial-ins and the bracket |
| **Practice** | everyone | Timed laps on your own, on an approved track (see [Free practice](#free-practice)) |
| **Records** | everyone | The lap records and practice board for each layout on this map |
| **Laps** | everyone | Every lap of the last eight sessions: the lap chart, each driver's pace, and laps side by side (see [Lap history](#lap-history)) |
| **Feed** | everyone | The broadcast feed: race data for your stream's overlay, served on this PC (see [Broadcast feed](#broadcast-feed)) |
| **Map** | drivers | Call a vote to switch maps, while voting is open |
| **Admin** | admins | Master passwords, results housekeeping, the map switch, display names |
| Gates (two posts) ▾ | everyone | Checkpoints, pit lane and joker gate, each on or off, on your screen only (see [Seeing the checkpoints](#seeing-the-checkpoints)) |
| 🔊 | everyone | Start sounds on or off (see [PhoenixRM Lights](#race-lights-prm)) |

**Never behind the menu:** the header (phase, clock, flag), the READY banner, a
map vote in progress, and the banners for spectating, the pit box, ghosting and
notices. The **session controls** (Start Quali, Generate Grid, Start Countdown,
the flags, End Session, Reset) sit under the menu with the board, and come back
the moment a panel closes.

**Modes.** Opening **Derby** or **Drag** puts the panel in that mode: the session
controls become that mode's controls and the board becomes that mode's board.
The mode stays after its panel closes, and its menu item is underlined. Open any
**Race** item to go back. Loading from **Layouts** moves the mode too.

**A session going live closes the open panel**, so the board is what an admin
sees once the lights go out. **Keep open** on the panel's title row stops that,
and is remembered. A driver's panel always closes: their HUD takes over, and so
does an admin's who is racing (see [Racing as an admin](#racing-as-an-admin)).

**The editors draw in the world only while their panel is open.** The Track and
Derby editors put authoring furniture on the ground (numbered gates, slot
outlines); closing the panel takes it away.

A **driver's** leaderboard follows the session, not the menu. Once a derby forms
up, their board is the derby standings, through the countdown and the derby.

## Free practice

Timed laps on your own, between sessions. Open **Practice** on the menu bar, pick
a track and press **Start Practice**. The list has the server's loaded track
first, tagged **SERVER**, then the tracks an admin has opened for practice
(**Practice: OPEN** in the Track panel). You are put on the
track's first start position and timed from the line. Your laps are listed in
the panel, the best in gold, and your best lap on a circuit goes on its
[practice board](#practice-times). Nothing else is scored.

- **Laps.** 0 is unlimited. With a target, practice ends at the line on the last
  lap and the panel keeps your laps up until **Close**.
- **Ghost: ON**, the default, makes you a ghost to everybody while you practise.
  You pass through other cars and they pass through you; they see your car
  faded, you see it solid. **Ghost: off** keeps you solid, for drivers who want
  to run together. Both have to turn it off: one ghost in a pair is enough to
  pass through. It can be switched mid-practice and is remembered. A car goes
  solid again only once nothing is inside it.
- **A session starting ends practice**: a grid forming or a derby forming up,
  with a notice. Practice laps are not session laps, so laps driven in practice
  mode would not count.
- **Pit stalls work in practice**: stop in one and the car is held, serviced
  and released, as in a race.
- **Reset laps** clears the list and your best. The lap you are on keeps its
  clock and becomes lap 1, and a lap target counts again from there. Not on a
  drag strip, which numbers its own passes.
- **End Practice** stops timing. The track stays drawn.

### Auto practice

**Between sessions every driver is timed on the track on their screen without
pressing anything.** On by default; an admin switches it with **Auto practice:
ON** at the bottom of the Practice panel. The track is whichever circuit the
driver has: the one the server is on (tagged **LOADED** in the Layouts menu),
whether or not it is open for practice, or one they pulled up with Start
Practice and kept after **End Practice**.

- **Timed from the line.** Nobody is moved: a driver can be anywhere on the map,
  so the clock starts the first time they cross the line the right way, and the
  HUD says **PRACTICE STARTED**. Until then no lap clock shows.
- **Lighter than Start Practice.** Solid (the Ghost switch is kept for Start
  Practice), no pit stops or pit lane limiter, so a car parked in a stall
  between sessions is left alone, and no lap target.
- **Picking a track loads it.** With auto practice on, choosing a track in the
  Practice panel's list puts it on your screen at once, for you only, and the
  line times it. **Start Practice** is still there for a grid start, ghost mode,
  pit stops and a lap target. Practice tracks are per driver, so two layouts of
  one map can be practised at the same time. **End Practice** on that run hands
  the track back to auto practice, timed from the line again.
- **The server's track and yours.** The server's loaded track is first in the
  list, tagged **SERVER**, whether or not it is open for practice, so you can
  always go back to it. When an admin loads a track while you are on one of
  your own, yours stays and the panel asks: **Load it** takes the server's
  (ending a Start Practice run), **Keep mine** stays put and is not asked
  again for that track. Clearing the server's track leaves yours too. A grid
  forming puts everyone on the server's track, as before.
- **When it starts and stops.** It runs whenever there are gates on screen and
  no session: after a session ends, when a track is loaded, when a driver joins
  and when the switch is turned on. It stops when a grid forms, a derby forms
  up or a drag pass is staged, when the track is cleared, and while the layout
  editor is open. **End Practice** on an auto run ends that run: cross the line
  again and the next one starts, with an empty list.
- **The panel** stays out of the way until you have a lap to show, then lists
  your laps as practice does.
- **On a drag strip, pull up and go.** Nobody is moved and there is no button:
  drive up behind one of the strip's lanes facing down it, creep into the beams
  until **PRE** and **STAGE** are lit, and sit still. The tree drops by itself
  on the ladder's tree, and the pass is timed for you alone (RT, ET, trap
  speed), listed in the Practice panel as passes. Drive back round for the next
  one: it arms once the car has left the lanes, so a car that timed out in the
  beams does not loop. Only the lanes count (start positions 1 to the ladder's
  **Lanes**); the spots behind them are the [drag grid](#the-drag-grid). It
  stops while a pass is on the strip and while your car is held on the grid.
- **Not on a sprint stage**, which has no line to lap: use Start Practice on
  one.
- **The loaded track is kept over a restart.** While auto practice is on, the
  server loads the track each map was last on again at boot and on a map switch,
  so there is something to time. Clearing the track, or deleting its layout,
  forgets it. Kept in `Data/practice.json` with the switch.

<a id="race-lights-prm"></a>

## PhoenixRM Lights

An optional second app in the same mod: the start lights, the flags and the drag tree in a
box of their own, so a driver can put them where they already look. Add
**PhoenixRM Lights** from the game's HUD Apps list (UI Apps before v0.39), under
**Racing**, and place and size it like any other app. It is invisible until it
has something to show, and shows itself for six seconds when it loads so you
can see where it went.

There is no box behind the lamps. Each lamp has its own dark hood, so it reads
over sky, tarmac or snow, and a lit lamp is drawn as a bulb: a hot center, a
highlight on the glass and a glow past the hood. The main app's start lights,
drag tree, flag and status lights use the same colors.

| Lamps | Caption | When |
|---|---|---|
| Unlit | ON THE GRID | The grid is formed |
| Red, filling in | 3, 2, 1 | The countdown |
| Green | GO | The start. Not shown for a start behind the pace car |
| Yellow, 1st, 3rd and 5th | PACE LAP | The formation lap |
| Unchanged (the pace lap or restart lamps), steady | GET READY · HOLD | The leader is on the run to the green. Nothing moves until it falls |
| Green | GREEN FLAG | The green falls: end of the pace lap, a restart, a red lifted |
| Yellow, flashing | CAUTION · RACE BACK | A caution is called |
| Yellow | CAUTION | The caution is official, positions frozen |
| Yellow, flashing | LET BOB PASS | You passed Bob under the caution. Up until you give the place back |
| The seconds left, in place of the lamps | PIT STOP | Your car is held in a pit stall |
| GO! in green, in place of the lamps | PIT STOP DONE | The stop is over: drive |
| Yellow, middle dark | RESTART THIS LAP | A restart is called |
| Yellow, flashing | YELLOW FLAG | An advisory yellow (qualifying) |
| Red | RED FLAG | A red flag |
| White / checkered / blue | LAST LAP / CHECKERED FLAG / BLUE FLAG | Your own white, checkered and blue flags |
| The lift meter (see below) | LIFT 1.8s · 22s | A [lift](#checkpoint-skips-track-cuts) owed: served so far, and the time left to serve it |
| Green | LIFT SERVED | The lift is served |
| Black, white rims | BLACK FLAG · PIT BY LAP 7 | Your own [black flag](#black-flags) |
| Black and white, flashing | TRACK LIMITS · WARNING 1/3 | You left the track: see [Track limits](#track-limits). Or `LAST WARNING`, `+5s PENALTY`, `LIFT OFF`, and in qualifying `NO TIME LAP 2` |
| Black and white, the middle one | NO TIME THIS LAP | The lap was cut, so its time will not count. Up until the line |
| Green | SERVED · GO | The black flag is served |
| Black | DISQUALIFIED | Race control ruled you out, or you ran out of time outside a derby arena |
| The seconds left in red, in place of the lamps | OUT OF BOUNDS | You left the derby arena: get back in |
| The seconds left in orange, in place of the lamps | VEHICLE STOPPED | You are stopped in a derby: get moving |
| Black | DEMOLISHED | The stopped timer ran out and you are out of the derby |

GO, the green and your own flags show for a few seconds and go out; the rest stay
up for as long as they are true. A red flag or a caution always wins over a flag
of your own.

**Black and white is a warning, black is a stop.** The black and white flag is
the one racing uses for track limits, and nothing is asked of you. A black flag
means stop in the pits. `NO TIME THIS LAP` is shown for a
[checkpoint skip](#checkpoint-skips-track-cuts) too, and not in a race on a
sprint stage, whose one run keeps its time. Both make no sound.

**The lift meter.** While a lift is owed, the five lamps are a meter that fills
green as it is served, the lamp being filled blinking, and unlit lamps wear a
white rim. The caption says what is left and how long you have:

| Caption | You are |
|---|---|
| `LIFT OFF 3.0s · 22s` | On the throttle: held where it is (here, nothing served yet) |
| `LIFT 1.8s · 22s` | Off the throttle: 1.8 s to go, 22 s to serve it in |
| `LIFT PAUSED · 1.8s · 22s` | Paused: too slow, held, or the race neutralised |

` · +1` is a second lift owed after this one. The window counts green-flag
running, as the server's does, so it stops under a caution. There is no red or
amber in the meter: red is the red flag and amber the drag tree. In a tall box
it fills from the bottom.

Every light about the whole field (a red, a caution, the pace lap, a restart, a
hazard yellow) takes the box over from the meter and from a black flag, and the
green that ends it shows, with its tone, before they come back. The HUD line
keeps counting a lift down under a hazard yellow.

**The pit stop countdown.** While your car is held in a stall the lamps give way
to the seconds left, as big as the box: tenths in a wide box, whole seconds in a
tall one. Penalty seconds in the stop are in the number, and the caption says
how many (`PIT STOP · +5s PENALTY`). It shows over a caution, but not over a red
flag, and in practice too. Make the box bigger in the HUD editor for a bigger
number.

**The derby countdowns** work the same way: the same two the PhoenixRM App shows
as a band, on the same clocks. Out of bounds is the one shown when both are
running. They are silent. A stopped car that still has
[lives](#demo-derby-parallel-game-mode) goes back to its slot, so DEMOLISHED shows only on the
last one.

**Drag racing.** During a pass the box becomes the tree: PRE and STAGE bulbs,
three ambers, green and red. Unlit lenses keep a tint and a rim of their own
color, so you can see which one is next, the staging bulbs included. After your
run it shows your RT, ET and speed until the slip expires.

**Wide or tall.** Size the box wider than it is tall (the default) and the lamps
run across it, the tree laid on its side. Size it taller than it is wide and
they stand up: the lights become a column and the tree stands as it does
at a strip. It switches as you resize it in the HUD editor.

**Sounds** play whether or not the Lights app is on screen: a beep for each
count and for each amber on the drag tree (GET READY is silent); the start tone for GO,
the green and the drag green; a stop tone for a red flag. They are the game's own
race sounds. 🔊 on the menu bar or the driver bar mutes them, and the setting is
remembered.

**Cost.** The app binds nothing: the client pushes one small event when the
light changes, a handful of times a race, and the app sets classes on its lamps.
The lift meter and the countdowns (a pit stop's and the derby's) are the
exceptions, pushed up to ten times a second while one is running and only when
what they show moved. It adds nothing to the work
the main panel does on each timing update.

<a id="radar-prm"></a>

## PhoenixRM Radar

An optional third app in the same mod: the cars around you and how close they are. Add
**PhoenixRM Radar** from the game's HUD Apps list (under **Racing**) and place
and size it like any other app. It fades away when nobody is within range and
comes back the moment somebody is; it shows itself for six seconds when it loads
so you can see where it went.

- **Heading up, your car in the middle**: solid white, on a crosshair with a
  tick every 5 m. There is no background, so it can sit in the middle of the
  screen; every line has a dark edge so it reads over sky and snow. Other cars
  are drawn in the same car shape at their real size and angle out to **25 m**,
  and fade in from just beyond that rather than popping up.
- **Color is closeness**, measured between the cars' outlines rather than their
  centers: **red** under 2 m, **amber** under 6 m, **green** beyond. Cars within
  6 m carry the gap in meters.
- **The spotter bars** at the left and right edges light where a car overlaps you
  side by side, red or amber like the car itself. They span your car and 4 m
  either end of it.
- **Ghosts are dashed outlines**: finished drivers, reset ghosts and parked
  spectators cannot hit you, so they never turn red.
- **In a race**, each car carries its position, and a car a lap or more up or
  down on you is **blue** unless it is close. Qualifying shows neither: its order
  is best laps, not who you are racing.

Walking characters, trailers, props and cars the game has pooled away are left
off, and so is anything around a car that has been taken off you or parked as a
finished ghost. If the app stops hearing from the game for a second while it is
drawing cars, it clears them rather than leaving the last picture up.

**Cost.** Alone, nothing is sent to the UI at all and the client checks for cars
four times a second. With a car in range it sends a short list of the nearby
cars twenty times a second, and the app moves a fixed set of shapes with no
Angular bindings, so it adds nothing to the work the main panel does.

<a id="track-map-prm"></a>

## PhoenixRM Mini-Map

An optional fourth app in the same mod: the loaded track from above, north up,
with every car on it. Add **PhoenixRM Mini-Map** from the game's HUD Apps list
(under **Racing**) and place and size it like any other app. Your car is
orange; the others carry their team color, and their place while a session
runs (their car number otherwise). The orange tick is the start/finish gate,
at its own angle, where the lap crosses it. The joker is drawn only while it
is switched on for the race.
The same map is on the broadcast feed as [`?view=map`](#the-overlay).

**The shape.** A layout's gates joined in order is a rough outline: a hairpin
between two gates is a straight line. **Record Map** gives a layout its real
shape, and its pit lane, joker and branches their own lines:

1. Load the saved layout in your game (Load Layout, or Open in Editor). Save it
   first if you have changed it: the map is kept with the saved layout.
2. On the **Track** tab, press **Record Map**. It stays on until you press
   **Stop Map**, and shows what it is recording and what it has kept.
3. Drive any of these, in any order, as many as you like:

| Route | Drive | Kept when |
|---|---|---|
| The lap | Through the start line, every checkpoint in order, and the line again. On a point-to-point stage, checkpoint 1 to the finish. | You cross the line (the finish) |
| The pit lane | In at the pit entry and out at the pit exit. | You cross the next checkpoint after the exit |
| The joker | Through every joker gate in order. | You cross the next checkpoint after the last joker gate |
| A branch | Through the branch gate instead of its checkpoint. | You cross the next checkpoint |

Each route is thinned to its corners, sent to the server and kept in the
layout the moment it is finished (a lap's two ends, a few meters apart across
the line, are eased together first), and everyone on the server gets it at once,
without their lap being touched, even mid-race. An extra route is recorded from
the checkpoint before it to the one after it, but drawn only where it leaves
the lap (more than 8 m off it, and always between its own gates), starting and
ending on the lap, so the run to and from it is not a second line beside the
lap. **Drive a route again to redo it**: the newest replaces the old one. So to
fix only the pit lane, press Record Map, drive the pit lane, and press Stop.

A reset, a teleport or a change of car throws away whatever is half driven;
drive it again. Taking an extra route mid-lap starts the lap over at the next
pass of the line, because that lap was not the checkpoints alone, and so does
missing a checkpoint. Drive the racing line: each route is where you drove. The lap is
kept with the speed you drove it at, which [AI drivers](#ai-drivers) go by. The map draws each
corner of it rounded, over up to 10 m either side.

Until a route is recorded it is sketched from its gates, fainter, and joined
to the lap within 50 m: the pit lane from its entry to its exit (not through
the stalls, which can be placed in any order), the joker through its gates, a
branch from the checkpoint before it to the one after.

**Cars sit on the lines.** One driver's line is narrower than the road, so a car
within 20 m of the lap or an extra route is drawn on the nearest point of it. A
car further out than that is drawn where it really is, off the map's roads.

In qualifying with [invisible ghosts](#invisible-ghosts) a driver's map shows
only their own car. A spectator's map, and the overlay from a spectating PC,
still show the whole field.

Moved the route? Record it again: re-saving keeps the old map (a branch route
goes with its checkpoint), and the track preview on the Track tab draws the
map and the recorded routes under the gates so you can see what no longer fits.
A shared layout file carries its map with it, and the lap's speed.

**Cost.** The app pings the game every two seconds while it is on screen; the
game reads every car's position five times a second while it hears the pings,
and stops a few seconds after they stop. Each push is a short list of
positions, and the app moves a fixed set of markers with no Angular bindings.
With the app closed and no map overlay open, nothing is read or sent at all.

<a id="tires-prm"></a>

## PhoenixRM Tire Wear

An optional fifth app in the same mod, for drivers who want more than the
`TIRES` readout in the driver bar: your car from above, front up, with a tire
at each corner. Add **PhoenixRM Tire Wear** from the game's HUD Apps list (under
**Racing**) and place and size it like any other app; it is drawn to be read
small, 200 by 150 as it comes. It shows while the server has
[tire wear](#tire-wear) or [tire warm-up](#tire-warm-up) on, and is invisible
otherwise. Added, it shows sample tires for a few seconds so you can see where
it went.

| On each tire | What it means |
|---|---|
| Three bands of rubber, filled from the bottom | Tread left on the inner, center and outer third, and with warm-up on the heat of each: blue cold, amber warming, green in the window, red over it |
| The number on the tire | The core's temperature |
| The outline | The whole tire's heat, in the same colors |
| The big figure | Tread left in percent: green, amber under 50%, red under 25% (the tire's °C with wear off) |
| The figure under it | The whole tire's °C, with both on |
| Three small figures | The thirds' °C, in the order they sit on the car |
| `GRIP` | The grip the tire has now against a new, warm one: wear and heat together |
| `FLAT`, a dashed red outline | A flat. Only a repair fixes it |
| `GONE`, a dotted gray outline | No tire there: the wheel broke off, or the tire tore off it |
| A dashed white box | Your next pit stop changes this tire. The line under the car says which: `NEXT STOP: FRONTS` |

The words on the car are what else race control has on: `BRAKES` (hot brakes
warm the tires), `OVERHEAT` (too hot loses grip), `HOT WEAR` (too hot wears
faster), `RESETS` (a reset in a session fits fresh tires) and `COOLING` (you may
set your brake cooling).

With wear off the bands are full. With warm-up off they take the big figure's
color. A corner with more than one tire (duals, a second rear axle) shows its
worst one, a lost tire first, then a flat, then the least grip, with `x2` under it.

**Details**, a button beside your pit plan in the main panel, swaps the car for a
card a tire, scaled to the app's box. At the size the app comes in they would be
too small to read, so the app keeps the car and asks for a bigger box: make it
about 400 by 320. Each card has the tread left, of the tire and of each third, what
wear and heat leave of its grip, the ground it is on, its camber, load and brake
temperature, its working window, and the watts each source of heat puts into or
takes out of every zone. Only you see it, and it stays as you left it.
[TIRE_MODEL.md](TIRE_MODEL.md) says what each row is.

**Cost.** None of its own: it hears the same two updates a second that feed the
driver bar's readout, and writes them into a fixed drawing with no Angular
bindings.

## Switching maps

The **Map** row on the **Admin** panel changes the map the server runs. How
depends on whether the map is **already loaded**:

**Already loaded: no restart.** A stock level, or a map whose zip was in
`Resources/Client/` when the server started, is marked **no restart** in the map
menus. BeamMP hands every joining player the map in its settings, and PhoenixRM
changes that setting in the running server:

1. A 10 second countdown, shown to everyone. **Stop** cancels it.
2. The server's map is set, then everyone is disconnected with a message to
   rejoin now. They rejoin straight onto the new map; the server list shows it
   within a few seconds.
3. The old map's track, start grid, derby arena and qualifying times are
   cleared, as a restart would have cleared them. Load a layout for the new map
   as usual.

**Not loaded yet: a restart.** BeamMP lists and hashes the client mods once, at
startup, so a map waiting in `custom_maps/` cannot be offered to players until
the server starts again:

1. The same countdown.
2. Everyone is disconnected with a message saying which map is coming and to
   rejoin in about a minute. New joins are turned away until the restart.
3. The map zips move, the `Map` line in `ServerConfig.toml` is rewritten, and
   the server restarts (see [How the server restarts](#how-the-server-restarts)).
4. After the restart the Map row says whether the switch took, and on a game
   panel how long the server was down.

**The [hosted version](#which-zip) never restarts the server**, so it switches
only to maps that are loaded, and the map menu marks the rest **not loaded**. To
load one without a restart, upload its zip to `Resources/Client/` and type
`reloadmods` on the server console (BeamMP 3.9 or newer). Restarting the server
does the same. The full version counts a map loaded with `reloadmods` too.

A switch with no restart needs BeamMP-Server 3.6 or newer. A host can turn it
off (`BEAMMP_PROVIDER_DISABLE_MP_SET`, see [Game hosts](#game-hosts)); the Map
row then says every switch restarts.

Either admin tier can switch: switching back undoes it, and choosing the
night's venue is part of running it. Nothing is switched while a race,
qualifying, a derby or a drag pass is running.

### Where the maps come from

The list is the stock levels plus every map zip the server can see, read from
inside the zips (the level name is often not the zip name:
`DardsBarkRiverInternational.zip` holds `bark_river_sc`). It uses the BeamMP
Server Management Tool's folders, so the tool and PhoenixRM agree:

| Folder | Holds |
|---|---|
| `custom_maps/` beside `BeamMP-Server.exe` | Map zips that are not running. Put new maps here. |
| `Resources/Client/` | The running map's zip, with your vehicle mods |

On a switch that restarts, the old map's zip moves to `custom_maps/` and the new
one moves into `Resources/Client/`. Vehicle mods are never touched, and other map
zips in `Resources/Client/` stay where they are. If a move fails, everything is
put back and the server keeps running the old map.

**Keep the maps you switch between often in `Resources/Client/`** and they all
switch with no restart. The cost: a player downloads every zip in that folder the
first time they join (the launcher keeps them after that), so a few maps there is
fine, a whole library is a long first join. A switch with no restart moves no
zips at all.

Map zips anywhere else, such as a `Resources/Maps/` folder, are not listed. Move
them into `custom_maps/`.

### Map display names

A map zip is listed by the level inside it, which is often all it has to go by:
`bark_river_sc` rather than *Bark River International*. **Rename** on the Map row
gives a map a name to show instead. It acts on the map chosen in the menu, or on
the current map when nothing is chosen. **Default** puts the level name back.

The name shows everywhere a map is named: both map menus, the vote banner, the
switch countdown and its kick message, the Track and Arena headers, and the lap
records. In the admin menu a renamed map also shows its level name, so you can
still tell which zip it is.

**Display only.** The zip, `ServerConfig.toml` and every per-map file in `Data/`
keep the level name, so renaming a map loses no layouts, arenas or records.
Either admin tier can rename, because renaming it back undoes it.

The names are kept in `Data/mapNames.json`, level name to label:

```json
{
  "bark_river_sc": "Bark River International",
  "italy": "Italy GP"
}
```

Edit it by hand if you like: it is read again whenever the map list is built, so
**Refresh** shows a change. A file that does not parse is never written over;
the map list shows level names until it is fixed. Renaming the last map back to
its default removes the file.

### Map votes

Any driver can call a vote from **Map** on the menu bar: choose a map and press
**Start Vote**.
Everyone gets 30 seconds and a Yes / No bar at the top of the app, and it passes
when the yes votes reach the pass mark **of everyone connected**. Not voting
counts as no, so a few keen drivers cannot move a lobby that is not paying
attention. A driver alone on the server passes their own vote, which is how
someone gets onto a different map to practice.

A vote settles as soon as it can: it passes the moment enough have said yes, and
fails the moment the drivers who have not voted could no longer carry it. A
passed vote starts the normal countdown, which an admin can still **Stop**.
After a driver's vote fails, drivers wait 60 seconds before calling another.

The **Map votes** row on the **Admin** panel is the race director's control:

- **Open / Locked**: locked stops drivers calling votes, and stops a driver's
  vote that is already running. Admins can always call one.
- **Pass at N%**: the share of everyone connected who must vote yes (default
  60).
- **Start Vote** on the Map row calls one for the chosen map, and **Stop Vote**
  ends a vote in progress. **Switch Map** overrides a running vote.

Both settings are saved to `config.json` (`mapVoting`, `mapVotePercent`), so a
lock survives the restart the next switch causes.

### How the server restarts

The full version only: the [hosted version](#which-zip) never restarts it.

Set by `mapRestart` in `config.json`:

| Value | What happens |
|---|---|
| `auto` (default) | `watch` if the Management Tool started the server, `exit` in a container (a game panel such as Pterodactyl or Pelican, Docker, Podman), `relaunch` otherwise |
| `watch` | Waits for the Management Tool's config check to restart the server, up to `mapRestartGrace` seconds (default 90), then relaunches it itself |
| `relaunch` | Starts a small helper script, stops the server, and the helper starts it again in the same folder with the same command line once the old one has exited |
| `exit` | Stops the server. For a service manager, hosting panel or restart loop that starts it again on its own |
| `manual` | Moves the files and rewrites the config, then waits. Restart the server yourself |

**With the BeamMP Server Management Tool (v3.1):** open **Auto Restart Timers**,
tick **Check for config update and restart** and set **Seconds between config
checks** (10 to 20 is plenty), then **Save**. The tool keeps that setting. It
restarts the server whenever `ServerConfig.toml` changes, which is exactly what a
switch does, and the server stays under the tool's control.

The tool can miss a change made just after one of its checks. So while it
waits, PhoenixRM changes the config again once per check interval (plus 2
seconds), by respelling `UpdateReminderTime` as described under updates. It
waits two intervals plus 15 seconds in all before it restarts the server
itself.

PhoenixRM reads the tool's saved settings, so it knows when that check is
off. It then restarts the server itself instead of waiting, and says so on the
Map row. That works, but the new server runs in its own console window outside
the tool: the tool shows it as stopped, and its scheduled restarts and console
no longer apply until you stop that window and start the server from the tool
again.

After a switch from the game, press **Reload** in the Management Tool before
saving anything there. The tool's main window still shows the old map, and
saving it would put the old map back and try to move zips that have already
moved.

**Started by hand** (double-clicking `BeamMP-Server.exe`): `auto` relaunches. The
old console window closes and a new one opens on the new map. The helper is
`Data/relaunch.cmd` (`relaunch.sh` on Linux); it waits up to five minutes for the
old server to exit and stays in `Data/` until the next restart writes over it
(BeamMP warns about a plugin file deleted while it runs). An old server still exiting
after about a minute is stopped hard: everyone is off and the files are in by
then.

**On a game panel** (Pterodactyl, Pelican and the hosts built on them):

- **The panel starts the server again.** A server that stops by itself counts
  as crashed, and the panel's crash restart brings it back, usually within
  seconds. Some hosts turn that off; then the server stays down until you start
  it from the panel. The kick message says so, and after the next start the Map
  row says how long it was down.
- **Not twice in a minute.** A panel does not restart a server that stopped
  again less than a minute after its last restart. So a switch or an update
  right after the server started waits until it has run 75 seconds, and the
  countdown says why.
- **The map you chose is kept.** A panel writes its own **Map** setting into
  `ServerConfig.toml` every time it starts the server. PhoenixRM remembers a
  map chosen in game (`Data/mapPin.json`) with the map the server started on,
  and at the next start, if the panel put that one back, sets the chosen map
  again. The Map row says it did, and that the panel's setting still differs:
  set it there to make the choice permanent. If you change the panel's Map
  setting yourself, that wins and the remembered choice is dropped.

**Linux:** `relaunch` works for a server started from a shell. In a container,
`auto` already picks `exit`: when the server stops, the container stops with it
and takes the helper along, so the host has to start it again. On a game panel
that is its crash restart; if the server stays off after a switch, start it
from the panel. PhoenixRM spots a container from Pterodactyl's and Pelican's
`P_SERVER_UUID`, a home of `/home/container`, Docker's `/.dockerenv` or
Podman's `/run/.containerenv`. Under systemd, set `mapRestart` to `exit` and let
the service manager bring it back; a second copy started by the helper would
fight it for the port.


## Which zip

Each release has two. They hold the same player mod and the same racing, and
read the same `Data/` folder, so you can move from one to the other.

| | `PhoenixRM-vX.Y.Z-hosted.zip` | `PhoenixRM-vX.Y.Z.zip` |
|---|---|---|
| **For** | A rented server | Your own machine, or a host that allows it |
| **Starts other programs on the server** | Never | Yes: to restart the server, update itself and post to Discord |
| **Racing, tracks, results, cup, votes, console** | Yes | Yes |
| **Switch to a map that is loaded** | Yes | Yes |
| **Switch to a map in `custom_maps/`** | No: load it first ([Switching maps](#switching-maps)) | Yes, with a restart |
| **Update from the game** | No: [by hand](#updating-by-hand) | Yes |
| **Results to Discord** | No | Yes, with **Online features** on |
| **Results to the League Manager** | From an admin's PC | From the server or an admin's PC |

A host that checks mods may refuse any that can start programs, whether or not it
ever does. The hosted version has no code that could: `hosttools.lua`,
`update.lua` and `discord.lua` are left out, and it needs nothing else changed.
Its `README.txt` says what the server files do and do not do, for the host's
staff, and [PRM for game hosts](GAME-HOSTS.md) has what they need to add it to a
plugin catalog. The host decides, so ask them if they still refuse it.

The same zip is also in each release as `PhoenixRM-hosted.zip`, with no version
in the name, so
[one link](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest/download/PhoenixRM-hosted.zip)
always gets the newest.

**From the full version to the hosted one:** extract the hosted zip over it with
the server stopped, then delete those three files from
`Resources/Server/PhoenixRM Server/`. While `hosttools.lua` is there the server
still runs as the full version. The other two do nothing without it, and the
console asks you to delete them.

**From the hosted version to the full one:** extract the full zip over it, or run
an installer.

## The server console

Type `prm` and a command on the server's own console: the window BeamMP-Server
runs in, or the console page of your hosting panel. It works in both versions,
with nobody connected. Only the console can use it. Players cannot, and chat is not read.

| Command | What it does |
|---|---|
| `prm help` | The list of commands |
| `prm status` | The version, map, track, session and players |
| `prm settings` | The groups of settings. `prm settings pits` lists one group: each value, and what it takes |
| `prm set laps 25` | Changes a setting |
| `prm admins` | The BeamMP accounts signed in as they join |
| `prm admin add NAME` | Lets a BeamMP account in as an admin. `remove` takes it off. `prm moderator` does the same for moderators |
| `prm password NEW` | Changes the admin password. Hosting panels keep a console log, so an account is safer |
| `prm tracks`, `prm track NAME` | The tracks saved for this map, and loading one for everyone |
| `prm maps`, `prm map NAME` | The maps, and switching to one. `prm map stop` calls it off |
| `prm loops`, `prm loop NAME` | The [event loops](#event-loop) saved for this map, and starting one. `prm loop stop`, `skip` and `resume` do what the buttons do |
| `prm quali`, `prm grid`, `prm start`, `prm end` | Forms the qualifying or race grid, starts the countdown, ends the session |
| `prm update` | How to update. In the full version with **Online features** on, `prm update check` and `prm update install` |

**First admin on a new server:** `prm admin add YourBeamMPName`, then join. No
password needed.

**It follows the same rules as the Admin tab.** Every race rule is there, values
are saved the same way, what is locked during a session on the tab is locked here,
and admins in game see the change. A value out of range is refused and the old one
stays. Times can be `90`, `90s`, `20m`, `1h` or `1:30`. Part of a track or map name is
enough when only one has it.

**"Unknown command" under an answer** is BeamMP before 3.9.3. The command still
worked.

## Updating from the Admin tab

The [hosted version](#which-zip) updates [by hand](#updating-by-hand) only, with
the hosted zip. The full version has three ways, all from the **Updates** row on
the **Admin** panel:

- **[Install from this PC](#installing-from-your-pc)**: you download the
  release, your game sends it to the server, and the server installs it and
  restarts. The server never goes online, so this is the one for a rented
  server.
- **[Update and restart](#updating-from-the-game)**: the server downloads the
  release itself. Off unless the owner turns **Online features** on, because
  some game hosts cut a server off the internet when it goes online by itself
  (see [Game hosts](#game-hosts)).
- **[By hand](#updating-by-hand)**: stop, upload, extract, start.

### Updating by hand

1. Download `PhoenixRM-vX.Y.Z.zip`, or `PhoenixRM-vX.Y.Z-hosted.zip` for the
   [hosted version](#which-zip), from
   [Releases](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest).
2. Stop the server.
3. Upload the zip into the server's `Resources/` folder and extract it there,
   replacing the old files.
4. Delete the zip and start the server.

Tracks, results and settings in `Data/` are kept, and players get the new
version as they rejoin. If a release removes a file from
`Resources/Server/PhoenixRM Server/`, delete it there too: BeamMP runs every
`.lua` in that folder.

Upload with the server stopped. BeamMP reloads plugin files the moment they
change, so files uploaded into a running server take effect at once, beside a
client mod that is still the old one: the console asks for a restart.

### Installing from your PC

For a server you cannot reach the files of, or one that must not go online by
itself. Admin password only, from 0.28.0 on both ends (the first move to 0.28.0
is by hand or with an installer).

1. Download `PhoenixRM-vX.Y.Z.zip` from the release page on your own PC.
2. On the **Updates** row, **Open folder** opens `settings/raceManager/update/`
   in your BeamNG user folder. Put the zip there and press **Refresh**.
3. **Send to server.** Your game checks the zip first, then sends it over
   BeamMP's own connection, a piece at a time (about 16 seconds for a release).
   Nothing is installed yet, and nobody is disconnected.
4. The server checks it the way it checks a download: every file's checksum,
   the client zip and the plugin, that every plugin file compiles, and that the
   version in its name is the one inside. Then the row shows the version, the
   size and its **SHA-256**. Compare that with the one on the release page.
5. **Install and restart** asks first, then runs the same countdown, swap and
   restart as [Update and restart](#updating-from-the-game): the old files go to
   `_attic/`, and on a game panel the panel starts the server again. **Discard**
   drops it.

A release that is not newer than the server needs **Install anyway**. The
upload is held in the server's memory only, and nothing is written until you
press Install. It is let go after ten minutes, after 30 seconds without a piece
arriving, or if you stop it. It works with **Online features** off.

**From 0.23.x or older, the folders are renamed.** Until 0.24.0 the plugin was
`Resources/Server/RaceManager/` and the client mod `Resources/Client/RaceManager.zip`;
they are now `Resources/Server/PhoenixRM Server/` (which also holds the
LICENSE) and `Resources/Client/PhoenixRM Client.zip`, so a server owner can see
what is installed. Unzipped over an old install, both copies are there at the
first start, and BeamMP loads every plugin folder and sends players every client
zip. So the new plugin, as it starts:

- moves the old `Data` folder (tracks, cup, garage, settings, results) into
  `Resources/Server/PhoenixRM Server/Data`, if that has none yet;
- moves the old plugin's `.lua` files and `RaceManager.zip` to
  `_attic/PhoenixRM-rename_<date>/`;
- tells the console, and every admin who logs in, to **restart the server
  once**, because that start ran both copies.

The installers do the same before the server starts, so no restart is needed
after them. **Update and restart** from the game cannot make this jump: the
updater in 0.24.0 and older does not know the new folders and refuses the
release, changing nothing. Update by hand or with an installer once. On your own machine, `PRM-Setup.exe` (Windows) or
`PRM-Install.sh` (Linux) does all of this and keeps the old files in `_attic/`.

### Updating from the game

On a server you run on your own machine, turn **Online features** on (see
[Online features](#online-features) below), or set `"onlineFeatures": true` in
`Resources/Server/PhoenixRM Server/Data/config.json` and restart the server.
Then, when the server starts, it asks GitHub for the newest Phoenix Race Manager
release, once, in the background. If that release is newer than the one the server runs:

- The server console says so.
- An admin who logs in is asked, in a band at the top of the app: **Update and
  restart**, **Release notes** or **Not now**. Not now hides it until the app
  next loads. The band never appears while a race, qualifying, a derby or a drag
  pass is running.
- The **Updates** row on the **Admin** panel shows the version running, the
  newest one and **Update and restart**. **Check now** asks GitHub again.

Installing is the admin tier's alone: a moderator sees the row but not the
button, because nothing in the game can undo it.

**Update and restart** asks first, then:

1. Downloads the release zip from GitHub and checks it: the SHA-256 GitHub lists
   for it, every file's checksum, that it holds the client zip and the plugin,
   that its `main.lua` is the version offered, and that every plugin file
   compiles. A failure stops here: nobody is disconnected and nothing changes.
2. A 10 second countdown, shown to everyone. **Stop** cancels it.
3. Everyone is disconnected, with a message to rejoin in about a minute. New
   joins are turned away until the restart.
4. The files it replaces are copied to `_attic/update-<old>-to-<new>_<date>/`
   in the server folder, then `Resources/Client/PhoenixRM Client.zip` and the plugin's
   `.lua` files are replaced. A plugin file the new release no longer has is
   moved out too, because BeamMP runs every `.lua` in the folder. If any file
   cannot be written, every file is put back and the server keeps running.
5. The server restarts, and players download the new client as they rejoin.
6. After the restart the Updates row shows **Last update: vA to vB, done**.

Nothing in `Data/` is touched: tracks, arenas, the cup, the roster, the garage,
settings, records and results all carry over.

**How it restarts.** The way a map switch does (see [How the server
restarts](#how-the-server-restarts)). An update has no Map line to change, so
for the Management Tool's config check to see one it rewrites
`UpdateReminderTime` in `ServerConfig.toml` as another spelling of the same
time: `"30s"` becomes `"30.0s"`, and the next update turns it back. BeamMP keeps
that spelling when it rewrites the file at startup, so the tool restarts the
server once and still shows it running. A config without that line (BeamMP
before it had one), or the tool's config check switched off, leaves PhoenixRM
to restart the server itself, outside the tool, which then shows it as stopped.
With `mapRestart` set to `manual`, or on a BeamMP server too old to stop itself
(before 3.1), it does not install: it says so and gives the release page to
install by hand.

**Rolling back.** Copy the files from the `_attic` folder back into
`Resources/` and restart the server.

**Settings** in `config.json`:

| Setting | Default | What it does |
|---|---|---|
| `onlineFeatures` | `false` | `true` lets the server go online by itself: update checks, **Update and restart** and Discord posts. Also the **Online features** row on the **Admin** tab, which writes it here ([Online features](#online-features)). Leave it off on a rented game server ([Game hosts](#game-hosts)) |
| `updateCheck` | `true` | With `onlineFeatures` on, `false` still keeps updates off GitHub: no check, no band, no button |
| `updateRepo` | `Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP` | Where to look, as owner/name. A fork can point it at its own releases. A `config.json` naming one of the repo's old names is updated to this one when the server starts |

A release must be tagged `vX.Y.Z` and carry `PhoenixRM-vX.Y.Z.zip` laid out
the way the package workflow builds it. Anything else is refused, with the
reason on the Updates row. That includes the hosted zip: installing it would take
in-game updates away.

**What it needs.** `curl` (part of Windows 10 1803 and later) or, on Linux,
`curl` or `wget`, and outbound HTTPS to `api.github.com` and `github.com`.
GitHub allows 60 unsigned requests an hour from one address; the server asks at
each start, when an admin presses **Check now**, and when an admin logs in to a
server that has not looked for six hours. The first release with the updater is
installed with `PRM-Setup.exe`, `PRM-Install.sh` or by hand; each release after
it can be installed from the game. Servers on 0.25.0 to 0.36.1 look for the zip
under the name it had then, so each release carries a second copy of it under
that name. It is the same file: for anything else, use the PhoenixRM one.

**What it trusts.** The SHA-256 check proves the download is the file the repo
published, not who published it. So an update only ever starts when an admin
presses the button, and nothing in GitHub's reply is run as a command: the
download address is rebuilt from `updateRepo` and a checked version number.

### Game hosts

Some game hosts cut a server off the internet when it goes online by itself.
On one Pterodactyl host, PhoenixRM's update check at startup was enough:
from then on BeamMP could not reach its own login service, every player who
joined, admins included, was kicked with **Invalid key! Please restart your
game**, and the server dropped off the server list until it was restarted. The
console shows `Resolving timed out` on a `POST to
https://auth.beammp.com/pkToUser`.

Nothing tells such a host apart from one that is fine, so `onlineFeatures` is
off as shipped. Turn it on, from the Admin tab or in `config.json`, only on a
machine you run yourself. If that error shows up with it on, set it back to
`false` in `config.json` and restart the server: once players are being kicked,
nobody can get in to turn it off from the game.

**Some hosts refuse a mod that can start other programs.** Give them the
[hosted version](#which-zip), which cannot.

**On a rented server with the full version, everything still works without
Online features.** Update with
[Install from this PC](#installing-from-your-pc). Switch maps from the Map row:
maps already loaded switch with no restart, and the others restart through the
panel's crash restart, with the map you chose kept even though the panel writes
its own (see [How the server restarts](#how-the-server-restarts)).

**`BEAMMP_PROVIDER_DISABLE_MP_SET`.** A host can stop plugins changing server
settings (BeamMP 3.9.2 and later). Then no map switches without a restart, and on
a game panel the panel's own **Map** setting decides the map: the Map row says
so, and a switch to a map in `custom_maps/` is refused with that advice.

### Online features

The **Online features** row on the **Admin** tab turns `onlineFeatures` on and
off without editing `config.json`. Everyone logged in sees whether it is on;
changing it needs the **admin** password, as installing an update does.

- **Turn on** asks first, and says why: only for a server on your own machine,
  because some game hosts cut a server off the internet when it goes online by
  itself ([Game hosts](#game-hosts)).
- **Turning it on reaches nothing by itself.** The server next goes online when
  an admin presses **Check now** or logs in, when a session closes with a
  Discord webhook set, or when the server next starts.
- **Turn off** works at once, except while the updater is on the network (a
  check, or a download): stop it on the **Updates** row first. An upload from an
  admin's PC uses no network and does not stand in the way. A Discord post
  waiting to go out is dropped.
- **It is saved to `config.json`**, so it survives a restart, and every admin
  logged in is told who changed it. If the server cannot write the file, the
  admins are told it reverts on restart.

If turning it on gets the server cut off, players are kicked with **Invalid
key** and cannot rejoin to turn it off again. Set `"onlineFeatures": false` in
`config.json` through the host's file manager, and restart the server.

Saving results is not affected: the server's copy is a file in `Data/results/`
and an admin's copy travels over BeamMP's own connection.


## Lap records

Every saved layout on every map has a **lap records board**: the fastest lap each
driver has set on it, fastest first, kept on the server across restarts.

**Anyone can look.** **Lap records** is a band above the session controls, folded
by default. Open it and it shows the board for the loaded layout; the menu lists
every layout on this map that has times. Each row is the driver, the time, the
gap to the record, the car it was set in and the date. Hovering the car says
whether it was qualifying or a race.

### What goes on the board

At the end of every **qualifying** and **race** session, each driver's best lap
of that session is compared with their row on the loaded layout's board. A
faster lap replaces it; a slower one is ignored. One row per driver.

- **Only timed laps.** A qualifying out lap and a race's standing first lap
  never set a time, so they never set a record either.
- **A disqualified driver sets nothing** (the joker ruling, for example). One
  disqualified [after the race](#after-the-race) loses what they set in it.
- **A saved layout only.** A route built in the editor and raced without saving
  has no name to keep records under.
- **As saved.** A circuit run point to point, or a sprint run as a circuit,
  times something else and sets nothing.
- **Practice does not count here.** It has boards of its own: see
  [Practice times](#practice-times).
- **Reset sets nothing.** It throws the session away; End Session keeps it.
- **Rows are matched by display name**, so give drivers their names before the
  session. A guest name is new on every join; a logged-in player's is not.

A new outright record is announced in chat. Everyone else who improved is told
their new time and place, privately.

Changing a layout's gates keeps its board. If the change makes the old times
meaningless, clear it.

### Clearing

With the **admin** password, each row has a **✕** to take one time off, and
**Clear Board** deletes every time on the layout shown. Both ask first and both
are announced. A moderator cannot do either: there is no undo.

### Editing the file

The boards live in `Data/Lap Records/<map>.json`, one file per map, one line per
time:

```json
{
  "layouts": {
    "Club": [
      {"car": "ETK 800", "date": "2026-10-02", "driver": "Bob", "session": "race", "time": 83.5},
      {"date": "2026-10-01", "driver": "Cara", "session": "quali", "time": 85}
    ]
  },
  "map": "italy",
  "version": 1
}
```

`time` is in seconds. Only `driver` and `time` are required; any other field you
add (a `"note"`, say) is kept. Rename a `driver` to merge rows: two rows with the
same name keep the faster. Delete a layout's entry to clear its board.

**The file is the board.** It is read every time somebody opens the board, and
read again before every write, so a hand edit shows at once and is never written
over by an older copy. While a file does not parse, nothing is written to it:
the board says so, and that session's times on that map are not saved. A map
whose last board is cleared loses its file.

### Practice times

Beside every layout's board is a **practice board**: each driver's fastest lap
in practice on it, fastest first, one row per driver, kept across restarts.
Open **Records** and press **Practice** at the top; **Sessions** goes back to
the qualifying and race board. The menu lists every layout with practice times,
and the loaded one.

- **Every practice lap counts**, auto practice included: each lap is sent to the
  server at the line, and one faster than the driver's row replaces it. Nothing
  is announced in chat; the board updates for everyone who has it open.
- **A saved circuit only, as the server has it.** A sprint, a drag strip, a
  track built or changed in the editor, and a shared or stock track opened from
  the library set nothing.
- **Between sessions only.** A grid forming ends practice, and a lap that
  reaches the server while a session runs is dropped.
- **Race control's tires.** A lap driven with [tire wear or warm-up switched
  off](#switching-tires-off-between-sessions) by the driver sets nothing.
- **Clearing** works as on the sessions' board: the admin's **✕** and **Clear
  Board**, on the practice board shown.

The boards live in `Data/Lap Records/Practice/<map>.json`, in the same format as
the sessions' file, with `"session": "practice"` on every row.

## Lap history

Every lap of qualifying and of each race, written down by the server as it is
driven: its time, the place at the end of it, and what was on it.

**Open Laps on the menu.** Anyone can, between sessions; an admin with **Keep
open** on can follow a race on it. The menu at the top of the panel has the last
eight sessions, each heat on its own.

- **The lap chart** (races) is each car's place at the end of every lap, starting
  from the grid. Shaded laps were under a caution or a flag, a dot on a picked
  driver's line is a lap through the pits, and a line that stops is a car that
  went out. Hover over it for the places and times on a lap, and click a line to
  pick its driver.
- **The drivers**, in finishing order (qualifying: by best lap), with their laps,
  best lap, average, spread and pit stops. Click one to pick them, up to three at
  once. Your own car is picked to start with, or the leader if you were not in it.
- **The picked drivers' laps**, side by side, each with the place and what was on
  it.

**Average** and **spread** are of the *clean* laps: timed, with nothing from the
table below on them. The spread is how far one of those laps was from the average,
on average, so a small one is a steady driver. It needs three clean laps.

| On a lap | In the results file | It means |
|---|---|---|
| first lap | `s` | The first lap off a standing grid, which sets no lap time |
| track cut | `x` | A [checkpoint skipped](#checkpoint-skips-track-cuts) or a time off the [track](#track-limits), so the lap set no time |
| time not accepted | `?` | The driver's game sent a time [far quicker than the server measured](#lap-times-and-the-servers-clock) |
| caution | `c` | A yellow or red flag was out for some of it |
| pit lane | `p` | Some of it was in the pit lane, or there was a pit stop on it |
| reset | `r` | The driver reset their car |
| lap given | `g` | A free pass, laps back or race control gave it: it was not driven |

A lap that set no time shows the server's own measure of it, to a tenth. A lap
race control took away is gone, and the one driven instead stands. An out lap and
a pace lap are not laps, here as in the results, and practice laps are not kept.

**The panel's laps are kept until the server restarts.** The results file keeps
them for good.

### Laps in the results file

A race's results file ends with every driver's laps and the lap chart. The first
one after a qualifying has the qualifying laps too. A race of one lap adds
nothing.

```
--- LAP TIMES ---
 Average and spread are of clean laps: timed, and with none of the marks below.
 The spread is how far a clean lap was from the average, on average.
Driver                 Laps  Clean  Best       Average    Spread
Dan                    7     5      1:01.774   1:01.867   0.046
Alice                  7     5      1:00.871   1:00.992   0.101
Cara                   7     5      1:00.655   1:00.975   0.198

 Marks: s first lap, p pit lane, r reset.
 A time to a tenth is from the server's clock: that lap set no lap time.
Dan
  1:   1:04.9 s    1:01.774    1:02.301 r  1:01.905    1:01.880    1:01.932    1:01.846
Alice
  1:   1:03.4 s    1:00.912    1:01.204    1:00.871    1:24.310 p  1:01.033    1:00.940
Cara
  1:   1:02.8 s    1:01.140    1:00.655    1:01.093    1:01.187    1:25.220 p  1:00.802

--- LAP CHART ---
 Each driver's place over the line at the end of each lap.
Lap                    Grid    1   2   3   4   5   6   7
Dan                    P3      3   3   3   3   2   1   1
Alice                  P1      2   2   2   2   3   2   2
Cara                   P2      1   1   1   1   1   3   3
```

**With every lap**, on the **Save results** row of the Admin panel, leaves them out
when it is off. It is on as shipped, saved in `config.json` as `lapsInResults`,
and is `results-laps` on the [server console](#the-server-console). The panel has
the laps either way.

An admin's copy that the laps would push over 60 KB is sent without them, and says
so; the server's file always has them. A server linked to the
[League Manager](#sending-results-to-the-league-manager) sends each driver's laps
with the results, whatever the switch says.

## Posting results to Discord

An optional add-on: as each session closes, the server posts its results to a
Discord channel through a webhook. **It is off until
[Online features](#online-features) is turned on (or `"onlineFeatures": true` in
`config.json`), and then until a webhook is set.**
Until both, the server never contacts Discord. Leave it off on a rented game
server: a post goes online the same way the update check that got a server cut
off did (see [Game hosts](#game-hosts)).

On a PhoenixMP server there is no such switch. Its owner puts
`web = ["discord.com/api/webhooks"]` in `server.toml` and restarts it; the League
Manager needs its own site in the same list.

**Setting it up.** In Discord, open the channel's settings: **Integrations**,
**Webhooks**, **New Webhook**, then **Copy Webhook URL**. Posts show
**Phoenix Race Manager** and its logo, whatever the webhook is called; to show
the webhook's own name and picture instead, set `"useWebhookName": true` in
`Data/discord.json` (below). In the game, log in as the
admin, open the **Admin** panel and press **Set webhook** on the **Discord**
row, paste the URL and **Save**. **Send test** posts a short message to check it
works. To post into a thread or a forum post, add `?thread_id=<the thread's id>`
to the end of the URL.

**What is posted**, chosen on the **Post** row (lit means on):

| Button | Default | Posts |
|---|---|---|
| Races | on | Every race, heat and feature: the finishing order with best laps and gaps, the winner, the fastest lap, the pole and the hard charger |
| Qualifying | off | Qualifying on its own post, by best lap. The race post always names the pole |
| Derbies | on | Each demo derby: who went out, how and when, and the winner |
| Drag | on | Each drag tournament: the final order with records, best ET and RT, and the winner |
| Results file | on | The full results `.txt` attached to each race, derby and drag post, whether or not [Save results](#where-results-go) keeps it anywhere else |

A post lists the first 20 drivers; the attached file has everyone. A race
stopped with **Restart from grid** posts nothing, and its rerun posts with both
races in its file. Driver names cannot ping anybody: a driver called
`@everyone` is shown as text.

**A race's post is edited, not posted again**, when race control
[rules on the race afterwards](#after-the-race) or its results become final. The
title says `(provisional)`, `(final)` or `(corrected)`, and the late rulings are
listed under the results. If the post was deleted, or never got there, the next
version is posted as a new one.

**Who can change it.** Setting, changing or removing the webhook, the toggles
and **Send test** are the admin tier's. A moderator sees the row and can
**Retry** a post that failed. The URL is typed into a password field and the
server never sends it back: the row shows only the last four digits of the
webhook id.

**When a post fails** the admins logged in are told in chat, the row says why
(a deleted webhook, no connection, Discord refusing it) and **Retry** sends it
again. A post Discord asks to slow down, or that could not connect, is tried
twice more on its own. Saving on the server and on admins' PCs is set on its
own row, [Save results](#where-results-go), and happens either way.

**The file.** Settings live in `Data/discord.json`, beside `config.json`, and
can be edited by hand; a change applies to the next post:

```json
{
  "attach": true,
  "post": {"derby": true, "drag": true, "quali": false, "race": true},
  "useWebhookName": false,
  "webhook": "https://discord.com/api/webhooks/<id>/<token>"
}
```

An empty `webhook` is off. `useWebhookName` is only in the file, not on the
panel: `false` posts as Phoenix Race Manager, `true` as the webhook's own name
and picture from Discord. While the file does not parse nothing is posted, the
row says so, and the panel will not write over it.

**What it needs.** `curl` (part of Windows 10 1803 and later; on Linux, install
it if `curl --version` finds nothing) and outbound HTTPS to `discord.com`. Each
post runs curl in a process of its own, so a slow answer never holds up the
server.

**Turning it off for good.** Remove the webhook. Deleting
`Resources/Server/PhoenixRM Server/discord.lua` also turns it off, but the next
update puts the file back, still off until a webhook is set.

## Sending results to the League Manager

For a league that runs on **Phoenix Racing League Manager** (phoenixrlm.com):
each race, heat, feature, demo derby and drag tournament goes to the league's
review inbox there as it closes. **Per league, and invisible until linked**: a
server with no link file shows no League Manager row, writes no extra file and
never contacts the site. A league that does not use the League Manager sees
nothing of this.

**Linking a server.** In the League Manager, a league Admin opens **League
Setup**, **BeamMP Race Manager** (shown for leagues that race BeamNG), makes a
link for this server ("Thursday server") and downloads its **link file**,
`prlm.json`. Put it in the server's `Data` folder, beside `config.json`, as
`Data/prlm.json`. Every admin then sees a **League Manager** row on the Admin
tab (**Save results** section) naming the league. To unlink, delete the file, or
revoke the link in League Setup.

**How results get there** depends on whether the server goes online by itself
([Online features](#online-features)):

| Server | What happens |
|---|---|
| Your own machine, Online features on | The server sends each session itself, from an outbox in `Data/prlm/outbox`. **Test** on the row asks the League Manager which league the key belongs to. A send that fails is tried again; **Retry** sends what is still waiting. A restart loses nothing; a file is dropped after 7 days unsent |
| A rented host (Online features off) | Each session's file goes to the logged-in admins' PCs, beside the text copy. On one of those PCs, turn on the [broadcast feed](#broadcast-feed), then **Copy link** on the **League Manager page** row of the Feed panel and open it in a browser. Drop the same `prlm.json` into the page once; it lists this PC's results with **Send**, and can send new ones automatically while it is open. The server never goes online |

**What is sent.** The session as `prm-results/1` JSON (the format is in
`docs/plans/PRLM-LINK.md`): the finishing order with each driver's racing name,
BeamMP name and account id, start, laps, laps led, best lap, time, gap in laps,
penalties, resets, joker and pit stops, team, number, class and car; every lap,
with its place and [what was on it](#lap-history), unless the laps make the file
too large to send; the awards; the track.
Qualifying rides with the race it set the grid for. A race stopped
with **Restart from grid** sends nothing; its rerun is marked as a restart. No
IP address is ever sent. When results are saved on the server, the same JSON is
written beside the `.txt`, and Smart Import in the League Manager takes that
file too.

**Tonight's race.** **Load tonight's race** on the row (full admins; a server
with Online features on) asks the League Manager for the league's next BeamNG
race and shows it: *Tonight: Round 5 at Gridmap Club (2026-12-14), Beam Cup S1,
14 entered*. Every session the server sends for the next 18 hours names that
race, so it arrives in the inbox with the race chosen. **Clear** sends without
one. On a rented server, the League Manager page has the same button: files
from that night that name no race are sent naming it (untick *Send this PC's
results from that night to it* to stop).

**Nothing is scored on its own.** Results wait in the league's inbox until
staff open them in Smart Import and press Save. A league can turn on **saving
automatically** in League Setup: then a file that names its race, holds a
qualifying and one race (not heats, class-split results, a demo derby or a
drag tournament), and whose every driver is exactly one driver on the roster
saves itself, as long as that session has no results yet. Anything else waits
in the inbox with the reason.

**The key is a secret.** It is never sent to a game, never printed and never on
curl's command line; the row shows its last four characters. Whoever has the
link file can put results in the league's inbox, so treat it like the
password. A file the League Manager refuses for good (too large, unreadable) is
kept in `Data/prlm/refused` for Smart Import.

**What it needs** on a self-hosted server: `curl` and outbound HTTPS to the
League Manager, as for [Discord](#posting-results-to-discord).

#### Provisional and corrected results

The inbox keeps every send as an entry of its own and never replaces one, so each
race is sent as few times as it can be:

- **[Provisional results](#provisional-results) wait on the server** and go once,
  when they are final. No JSON file goes to admins' PCs before then either.
- **A ruling on results already sent** sends one more, with `(corrected)` after the
  race's name in the inbox. It goes two minutes after the last ruling, or when the
  next grid is called, so several rulings make one entry. Save that one and discard
  the first.
- **With saving automatically on, set a review time.** Once a race has results
  there, a correction to it waits in the inbox for staff.

If the server stops while results are provisional, their file stays in
`Data/prlm/held`. A server that sends by itself sends it at the next start. On a
rented one the console says it is there: use Smart Import.

## Hits and takedowns

Points for hitting other cars, in a [Demo Derby](#demo-derby-parallel-game-mode)
or in a race. **All of it is off until an admin turns it on**, and while it is
off no game watches for contacts.

| Switch | Where | |
|---|---|---|
| **Score hits** | Derby panel | Hits and takedowns in a derby |
| **Winner** | Derby panel | *Last standing* as always, or *Most points* |
| **Score hits** | Race tab, **Hits (banger race)** | Hits in a race. The finishing order does not change |
| **Count in the cup** | Race tab, under it | Adds each driver's hit points to their cup round |
| **Driver's door foul** | Both | A nose or a tail into the driver's door scores nothing |

Either admin tier can set them, between sessions. They survive a restart, are
kept in [rulesets](#rulesets), and are `prm settings hits` on the
[server console](#the-server-console). The `config.json` keys are `hitsDerby`,
`hitDerbyWinner`, `hitsRace`, `hitCup` and `hitDoorFoul`, all `false` as shipped.

> **Only a hit both cars' games saw scores.** See
> [Contacts between cars](#contacts-between-cars-test-build) for how a hit is
> found and graded. How often two games agree under real lag has not been
> measured yet. The results file says how many contacts both games saw, and
> admins are told when that is under 80%: many real hits then went unscored.

### What a hit is worth

One set of numbers for derbies and races, all adjustable:

| Event | Points | Setting | `config.json` |
|---|---|---|---|
| Light, medium, heavy hit, to the attacker | 1, 3, 5 | **Light**, **Medium**, **Heavy** | `hitLight`, `hitMedium`, `hitHeavy`, 0-100 in steps of 0.5 |
| Mutual hit | half each | **Mutual hit**, the percent each car gets | `hitMutual`, 0-100 |
| Takedown (derby only) | 10 | **Takedown** | `hitTakedown`, 0-100 in steps of 0.5 |
| Hitting a car already out | 0 | **Car already out** | `hitOut`, 0-100 in steps of 0.5 |
| A hit is medium from 20 km/h and heavy from 45 | | **Medium from**, **Heavy from** | `hitMediumKph`, `hitHeavyKph`, 1-300 |
| The same car hitting the same car again within 5 s | 0 | **Same car again** | `hitRepeatSeconds`, 0-60 |

A car that is out scores nothing itself, and *out* means at the moment of the
touch. In a race nothing scores under a caution, a red flag or on the pace lap;
the crash that brought the caution out still does. In a derby nothing scores
once it is decided.

### Takedowns

**The last car to land a confirmed hit on a car that was still moving**, no more
than 5 seconds (**Takedown within**, `hitTakedownSeconds`, 1-30) before it stopped
for good. It counts back
from when the car *stopped*, not from when it was counted out, which is 20
seconds later as shipped.

- **Hitting a car that is already standing never takes the credit.** That holds
  if the shove rolls it and starts its stopped timer again: the stop then goes
  back to when it first stood.
- **Out of bounds** is the same, counted from when the car left the arena.
- **Deathmatch**: every life lost counts, and no hit counts for two of them.
- A mutual hit can be a takedown for the other car. A car's own attack on
  somebody is nobody's takedown.
- Leaving the server is not a takedown, and neither is a car that was out itself
  by then.

It is settled a few seconds after the hit, once both games have reported, so on
a quick disqualification the credit follows a moment behind.

### The driver's door

Off as shipped. On, a **nose or tail into the driver's door** scores 0 points,
is flagged to the admins, and is no takedown. Two cars rubbing side by side is
not one. The side comes from where the car's own driver sits, so right-hand-drive
cars are covered. A car with no driver's seat has no driver's door.

### Where the scores show

- **The boards**: Hits and Pts in a race; Hits, TD (takedowns) and Pts in a
  derby, and on the broadcast view.
- **Chat**: each takedown, and at the end **Most Lethal** (the most takedowns in
  a derby) or **Best Wrecker** (the most hit points in a race).
- **The results file**: the points, takedowns and grades of every driver, the
  award, who took out whom and when, and the share of contacts both games saw.
- **The League Manager**: hits, hit points and takedowns for each driver, and
  who wrecked whom.

They are not on the OBS overlay or in the Discord post.

### Deciding a derby on points

With **Winner** on *Most points* the derby still ends when one car is left, or
when an admin ends it. The most points win, even if that car went out, and the
rest are placed on points, ties by who lasted longer. With no points scored at
all, the last car standing wins after all.

In a [cup](#cup-points), derby places are then points places. The **Last Man
Standing** bonus still goes to the car that survived.

### Hit points in the cup

With **Count in the cup** on, a race adds its hit points to the round, rounded to
whole points (a half goes up), in a **Hits** column of their own in the standings
and the results file. Derbies pay their places only.

## Contacts between cars (test build)

Can PhoenixRM tell when two cars touch, who hit whom, and how hard? This is the
detection that [hits and takedowns](#hits-and-takedowns) score from, and that
race control's [contacts list](#contacts-and-incidents) is built on. There are two
ways to test it, both in the **Contacts (test)**
section of the Admin tab, for full admins, and both off until one starts them:

- the **contacts log**, with other players, to a file;
- the **Contact Lab**, alone, with cars of your own.

**Neither changes anything about a race**, and only one runs at a time. The log
can run beside a session that scores hits or lists its contacts.

### What is measured

Each game watches **its own** car and sends the server one message for each car
it touches:

- **Closing speed**, and how much of it each car brought, from the moment just
  *before* the touch: a hit has already changed both cars' speeds by the time
  it can be seen.
- **Where each car was hit**: front, rear, left or right.
- **The damage our car took from this hit**, read once it stops climbing (half a
  second to a second and a half). Flat tires are left out (the game adds 1000
  for each), and a reset sends what the hit had done so far.

It also says how long our car had been standing, whether it was hit on its
driver's door, and where on the lap it was. If our car then spins, leaves the
track, stops or resets, that goes with the position report it sends anyway, so
there is still one message for each contact.

A long rub is **one** contact. The same car counts again after a second apart.
A car that resets while touching another has to be seen apart from it first.
Ghosted cars, trailers, props, walls and traffic are not contacts.

A game that lists no collisions says so once (*Cannot tell* on the row). It then
works from the cars' outlines overlapping while the damage jumps, and marks
those contacts **inferred**.

### What the server makes of it

| | |
|---|---|
| **Confirmed** | Both cars' reports, about each other, within a second. **Only a confirmed contact ever scores** |
| **Unconfirmed** | One car's report that the other never matched. Written down, worth nothing, held against nobody |
| **Attacker** | The car that brought at least 65% of the closing speed. Otherwise the hit is **mutual** |
| **Light, medium, heavy** | Closing at under 20 km/h, 20 km/h or more, 45 km/h or more. Damage of 5000 or 30000 on the worse car can raise that by one step |

The two speeds are settings, **Medium from** and **Heavy from**. The rest is one
table, `M.GRADES` in `server/RaceManager/contacts.lua`. They are all **starting
values**, to be set from what the lab and the log measure.

A message is refused if it is not exactly what a game sends: another player's
car, a car that is not spawned, a side or speed that cannot be. More than ten a
second from one player are dropped. The lab shows how many, and why the last one
was refused.

### The Contact Lab

For testing alone, on **your own server**, with BeamMP set to allow you several
cars (`MaxCars` in `ServerConfig.toml`). Not while a session, a derby or a drag
pass is under way: one starting closes it. It keeps its own scoreboard and
**writes nothing** to results, the cup, Discord or the League Manager.

1. Spawn two cars, or three for the pile-up and *Ram each other*, then get back
   into your own. **Car 1 is the one you sit in.**
2. Park car 1 on flat, open ground with about 50 m clear ahead.
3. Admin tab, **Contacts (test)**, Contact Lab: **Open**.

Each car is its own competitor, scored by the [hit rules](#what-a-hit-is-worth)
in force: 1, 3 or 5 to the attacker as shipped, and the door foul if it is on.
There are no takedowns here.

**Race control would see** is what the [contacts list](#contacts-and-incidents)
would make of each contact: incident or not, the likely cause, and what became of
the cars. The lab stops the cars after every run, so nearly all of them say
*stopped*. There is no race here, so nobody loses a place.

**The other cars** are driven by the game's own AI:

| Button | |
|---|---|
| **Hold still** | They stand on the parking brake |
| **Ram me** | They drive at you, back off and come again, at **Speed** |
| **Ram each other** | The same, at each other. Needs two besides yours |
| **Stop** | They stop where they are, and a scenario under way is given up |

**Scenarios** put the cars in place, run them, and say PASS or FAIL. Hands off
the controls while one runs: it drives your car too. A pass needs the right
number of contacts, every one confirmed, with the right attacker and sides.

| Scenario | Expected |
|---|---|
| Head-on | 1 contact: mutual, front into front |
| Rear-end | 1 contact: car 1 hits car 2, front into rear |
| T-bone | 1 contact: car 1 hits car 2, front into right |
| Driver's door | 1 contact: car 1 hits car 2, front into the driver's door, on whichever side that is |
| Long side rub | 1 contact: car 1 hits car 2, right into left |
| Parked car | 1 contact: car 1 hits car 2, front into front (parked facing you) |
| Three-car pile-up | 2 contacts: car 1 into car 2, then car 2 into car 3, both front into rear |

They run from where car 1 stood at the first one, so each repeats the same way.
**Use this spot** moves them to where it is now.

**Lag on car 2** holds back or loses that car's reports, to see what a bad
connection does: **Delay** and **Jitter** in milliseconds, **Drop %**. More than
a second late, or dropped, and the contact stays unconfirmed. A scenario then
fails, as it should.

**Every scenario is saved** as a trace: each frame the detector saw, and the
verdict. **Traces** opens the folder (`settings/raceManager/contactLab` in your
BeamNG user folder). Put one in `tests/traces/contacts/` and
`tests/contact_lab_test.lua` plays it back through the same code.

> **What the lab cannot show.** Alone, one game simulates every car. So the lab
> proves detection, who hit whom, and scoring. **It cannot prove that two games
> agree under real lag.** That takes a session with two or more players, and the
> log.

The driving needs BeamNG 0.41 or later. Without it the lab still measures cars
you drive yourself.

### The contacts log

Two or more players, racing close. A full admin presses **Start**; every game
then reports its own car. **Stop** prints the totals and how often both games
saw the same contact, which is the number that decides whether contacts can be
scored at all.

Each run is a CSV in `Data/contacts` (`contacts_<date>_<time>.csv`), a line for
each contact: time (UTC), lap, both cars and drivers, seen by *both* or *one*,
attacker, sides, closing speed and the first car's share of it, each car's
damage, grade, inferred or not, and how far apart the two reports were. Send it
to the developers with a note of what happened on track.

## Drag racing (parallel game mode)

A tournament ladder run down a drag strip: its own server events, its own
panel, its own board and its own results file. Like the Demo Derby it is
isolated from the circuit racing systems above, so running a ladder never
touches qualifying or race state and vice versa. Open **Drag** on the menu bar.

### The strip is a point-to-point layout

There is no separate strip editor, and that is deliberate. A drag strip is
already something the Track editor builds:

- a **point-to-point** layout, which is driven once from the first gate to the
  last rather than lapped;
- its **last gate is the finish line** - the client detects the crossing with
  the same test it uses for a lap;
- its **start positions are the lanes** - one per lane, in lane order. Start
  positions past the ladder's **Lanes** setting are the
  [drag grid](#the-drag-grid), where the next pairs wait.

So: build a sprint stage in **Track** with a start line, a finish line and two
to eight start positions, set its type to **Drag**, save it, and load it from
**Layouts**. The type only files it under **Drag Strip** in that menu and puts
the panel in drag mode when it loads; the ladder itself runs on any loaded
point-to-point layout with lanes, and a Drag layout can still be raced as an
ordinary sprint stage.

The panel refuses to build a ladder until a layout is loaded and says which
half is missing. Eight lanes on a four-lane strip is reduced to four rather
than stacking cars on top of each other.

### Formats

| Format | How it narrows |
|---|---|
| **Single elimination** | One loss and you are out |
| **Double elimination** | Losing once drops you into a losers bracket; losing there is the end of it |
| **Points shootout** | Nobody is knocked out by one pass. Every entrant runs every round, scores by finishing position, and the **cut** takes the bottom off the board between rounds |

Two more settings shape all three:

- **Lanes** (2-8): cars on the line at once. Two is a drag race; eight is a
  shootout.
- **Through** (ladders only): how many come out of each pass still in it. One
  with two lanes is the classic ladder. **Four with eight lanes is "top half of
  the shootout goes through"**, which is the shape most club nights want.

**The pass that decides the tournament always advances exactly one**, whatever
Through says: once the whole remaining field fits in one pass, that pass is the
final and the winner takes it.

**Byes are drawn automatically.** Five cars over two lanes is three passes, and
the first of them holds one seed - the top seed, which is the rule every bracket
sheet uses. A bye is a real pass: the entrant stages, runs and puts an elapsed
time on the board, and advances whatever happens, including a run they never
finish.

**Double elimination gets its reset.** If the entrant who reaches the final
undefeated does not win it, they have spent the second life the format promised
them rather than lost the tournament, and the two of them go again in a
**Final (reset)**.

### Seeding

| Seed | The draw |
|---|---|
| **Random** | A shuffle |
| **Join order** | Connection order |
| **Qualifying** | Fastest qualifying time first, no time last |

A point-to-point layout timed once **is** a qualifying pass, so running an
ordinary qualifying session on the strip first and then seeding the ladder from
it needs nothing new: the ladder draws itself off the times.

### Running a pass

1. **Stage** calls this pass's drivers, and each one's car goes onto the strip
   when they press **Ready** (see [The ready check](#the-ready-check)).
2. The tree comes down, by itself or on **Run**, depending on the settings
   below.
3. The result settles itself when every lane is home, or when the pass limit
   runs out under whoever is left.

**Wave Off** cancels a pass without scoring it and offers the same pass again.

**Out of running order.** Stage runs the round's passes in order. Each pass
still to run has its own **Stage** button on the ladder (admins, between
passes), which stages that one next instead: a driver who is not back yet, a
car being fixed.

**Rerun a pass.** **Rerun Pass** (beside Wave Off while a result is up) voids
the result just in and offers the pair again; between passes each run pass of
the current round has a **Rerun** button on the ladder. Every record the pass
changed goes back as it was: the win and the loss, a knockout, points, best and
last numbers. The last pass of a round can only be rerun while its result is
up, because the next round is drawn from it when the result hold ends.

### The drag grid

Start positions **1 to Lanes** are the strip. Any start positions past them
are the **drag grid**: a group of Lanes spots per pass (spots 3 and 4, 5 and 6,
and so on on a two-lane strip), where the pairs still to run wait, held, beside
the opponent they face.

- **Generate Drag Grid** (between passes) puts every pass of the round on the
  start positions, paired, in running order: the next pass on the lanes, the
  one after it on the next group, as far as the strip has spots for whole
  passes. Each driver is told their spot and who they face. Drivers left over
  keep their cars where they are.
- **Stage** takes the pass onto the strip and moves every pair behind it up a
  group, so the next pair is always waiting at the front of the grid. With
  spare spots the next pairs wait on the grid instead of standing down; drivers
  past the last spot stand down as before.
- **Re-pairing.** On the ladder, an admin clicks a driver in a pass still to
  run, then another: the two trade places, a lane in the same pass or an
  opponent in another. The pass on the strip cannot be re-paired. The grid
  follows at once. The first round's pairs come from **Seeding** (Qualifying
  seeds the classic 1 v 8, 2 v 7 ladder); re-pairing is for everything else.
- The ladder shows which spots each pass of the round takes (**lanes 1-2**,
  **grid 3-4**), and the standings show each driver's grid spot.
- The grid places cars with the ready check on too: Ready is what moves a
  driver from the grid onto the strip.
- A **Practice Pass** uses the lanes only, never the grid.

### Repair and refuel

Putting a car on the strip or the grid is a teleport, and a teleport in BeamNG
is a vehicle reset: the car arrives repaired and refuelled. **On the strip:
Repair / Refuel** (both on by default) switch that:

| Repair | Refuel | The car arrives |
|---|---|---|
| on | on | Fixed and refuelled, as before |
| off | off | As it left the last pass: damage and fuel carry through the night |
| off | on | With its damage, tanks filled |
| on | off | Fixed, with the fuel it had |

With repair off the car is moved without a reset, the way the game's own
"drop vehicle at camera without reset" does: a part that has fallen off stays
where it fell. Solo drag practice follows the same switches.

**No resets in the ladder.** From the moment a ladder is built until it is
complete, a driver still in it has the reset and recover keys (and Home and
drop-at-camera) switched off, waiting on the grid or stood down for a pass
alike: a reset repairs and refuels, which would undo the switches above. Each
driver is told once when their ladder starts. A reset from somewhere the key
filter cannot reach, such as the Pause menu, puts the car back where it was,
but the repair it made stands. A driver knocked out or withdrawn has their keys
back, and so does everybody once the ladder is complete or cleared. The rule
holds whatever the switches are set to.

### Staging: roll up, or hold

| Mode | What Stage does |
|---|---|
| **Roll up** (default) | The car is placed a few metres **short** of the line and left free. The driver creeps forward into the beams themselves. |
| **Hold** | The car is placed **on** the line and frozen. Staged the moment it lands. |

Roll up is what a drag strip actually does, and it is what makes the two stage
bulbs mean something: creep forward and the **pre-stage** bulb catches, creep a
little further and you are **staged**. Roll too far and you drop out of the
beams again, so overshooting is fixed by backing up rather than by waving the
pass off.

**Each step is said in the game's Messages app**, for drivers new to it: roll
up, pre-staged, staged (go on the green), too far, and a red light if you leave
early. Each message replaces the one before. Add the stock **Messages** app from
HUD Apps to see them.

Hold is quicker, and it is the right choice for an eight-wide shootout where
waiting for eight people to creep into the beams is most of the evening.

### Who drops the tree

Under roll up, **Start** picks between two answers and both are useful:

- **Automatic** drops the tree by itself once every lane is in the beams, after
  a short settle so the last car in gets the same moment everybody else got.
  This is what a starter does, and it takes the admin out of the loop for a
  forty-pass evening.
- **Manual** leaves it to **Run**, which is what you want the first time on a
  new strip, or while somebody is still explaining the rules.

**Run works either way.** Under automatic it is the override for the driver who
will not stage, which is the job the courtesy stage rule does at a real strip.

**Courtesy stage** is the backstop: after that many seconds the tree drops on
whoever is in the beams. A car still creeping is late, which is a result rather
than a deadlock, and an unattended server must not be able to sit on one pass
for ever.

A car that rolls **out** of the beams cancels the pending tree, and the settle
starts again when it returns. Nobody gets a green dropped on them mid-manoeuvre.

### The tree, and the red light

Two patterns. The **sportsman** tree steps three ambers half a second apart and
greens half a second after the last; the **pro** tree drops all three together
and greens four tenths later. Every pass gets a randomised pre-roll of 1.0 to
2.5 seconds before the first light, so the tree cannot be anticipated.

**The hold comes off at the first light, not at the green.** A staged driver is
free to go whenever they like, and going early is a **red light** - a foul that
loses the pass - rather than something the game prevents. A car frozen until
the green cannot foul, which would delete half of what a drag race is. The run
still counts: a red light still puts an elapsed time on the board, and still
loses to anybody who left legally.

**The lights run on each driver's own machine.** A reaction time is decided in
the third decimal place, and timing that against a server tick would measure the
network instead - whoever sat furthest from the box would post the worst light
however well they drove. The server sends the shape of the tree (the pattern,
the pre-roll it drew, and this lane's head start) and every client runs the same
lights against its own clock, the same trade the lap timer already makes. What
it costs is that two cars are not exactly level on screen; what it buys is that
every number the pass is decided on was measured the same way.

### What a pass measures

| | |
|---|---|
| **RT** | Reaction time: the green to the car moving. Negative is a red light. |
| **ET** | Elapsed time: leaving the line to the finish gate. |
| **MPH** | Trap speed at the finish line. |

A lane is ranked on **who got there first**, which is its head start plus its
reaction plus its elapsed time. With no dial-ins the head start is zero for
everybody and that is simply reaction plus ET.

Four tiers, and no run in a lower tier ever beats one above it: a clean run, a
breakout, a red light, then no time at all.

### Bracket racing (dial-ins)

Switch **Dial-in** on and every entrant declares the elapsed time they expect to
run. The **slower car leaves first**, by exactly the difference between the two
dials, so both should arrive together and the pass is decided by who drove
better rather than by who brought more engine. A street car and a race car can
meet on equal terms.

The handicap is the **whole tree**, not a hold after the green: a driver with a
head start owed to them simply sees their own tree start later, and launches on
their own green like anybody else.

**Breakout** (on by default) makes running quicker than your own dial a loss,
however fast it was. Between two breakouts the one who broke out by less takes
it, which is the real rule rather than a tie-break.

A driver sets their own dial in the **My dial-in** box above the drag
standings, which every driver still in the ladder sees; an admin can set one
for somebody who has not opened the app with **Set for seed** in the Drag tab.
Neither can be changed for a car already on the line. With **Qualifying** seeding the dial is pre-filled from that driver's
qualifying time, which is the only number anybody has yet.

### The board

The **Drag** tab shows the ladder round by round, pass by pass, with each lane's
time and whether they went through. The leaderboard underneath becomes the
standings: seed, status, record, best ET, best RT and best trap speed. Drivers
get the standings without asking - they have no Drag panel to open, so the board
appears when a ladder is built and stays until it is cleared.

### What survives a restart

The ladder is written to `Resources/Server/PhoenixRM Server/Data/dragLadder.json` on
every change and comes back at boot. A tournament is an evening, not a session,
and losing four rounds of it to a restart means running the whole thing again.

**The pass in front of you is not saved.** A pass interrupted by a restart has
to be run again: the cars are no longer staged and the tree is no longer
running. The ladder comes back at the pass boundary before it. The drag grid is
not saved either: Generate Drag Grid again after a restart.

What each run pass changed is saved with it, so a pass can still be rerun after
a restart. A pass run on a server from before reruns existed cannot be.

Entrants come back **by name**, because a BeamMP session id is not one, and a
logged-in driver by their account too. They have their seat again as they join,
after a restart or a dropped connection; a guest has it once an admin has given
them their display name. A restored entrant nobody on the server answers to is
kept, shown offline, and can be withdrawn by hand - a ladder full of holes an
admin cannot fix would be worse. Matching a name is a narrow, deliberate
exception to the rule that a name is never an identity here; no championship
points hang on it (see *Display names*).

### Results

When a tournament finishes the server announces the winner in chat and builds
`drag_results_YYYY-MM-DD_HH-MM-SS.txt`, kept wherever
[Save results](#where-results-go) says: the rules it ran under, the
finishing order for the whole field with each driver's best numbers, then the
whole ladder round by round with every lane's run and every red light.

### Cup points

A finished tournament banks a cup round like a race or a derby, on a **points
table of its own** (Cup tab, under *Drag*). A drag meeting is not a ten-lap
race: the field is whoever turned up, the winner made four passes and the
driver knocked out first made one. What that is worth is a league decision, so
it gets its own table, its own preset picker and its own **Turn drag points
off**.

Points are scored on the **finishing order** the ladder produced, which is the
whole field and not just the drivers who reached the final. Going out in round
one is a result.

Two bonuses, and they are routinely won by different people:

| Bonus | Paid to |
|---|---|
| **Event Win** | The driver who actually took the ladder |
| **Low ET** | Whoever made the quickest single pass of the meeting |

Low ET is the strip's answer to Fastest Lap, and like Fastest Lap it is what a
quick car that went out early can still take home. **A red light still counts
for it**: the car went down the strip and the clocks caught it, and leaving
early lost that pass without saying anything about the time.

**An empty drag table means drag racing is not part of this cup**, and it means
it completely. No round is banked and no drag bonus is paid, which is the same
rule qualifying and the derby already follow.

A cup started before drag racing existed carries no drag table. It falls back
to the **race** table rather than to nothing, because loading it as "drag is
worth zero" would decide something the admin never said.

The standings gain a **Drag** column once a meeting has been scored, and a
drag-only view beside the race and derby ones.

### A practice pass

**One pass down the strip that scores nothing.** Press **Practice Pass** and
everybody eligible, up to the ladder's **Lanes** (never more than the strip
has), is staged, held,
given the tree and timed exactly as a real pass. Two presses instead of three:
Practice puts them on the line, Run drops the tree.

**It works with one driver**, which is most of why it exists. A bracket needs a
field, and until one turns up there is otherwise no way to find out whether the
finish line is where you think it is, whether the lanes are the right way
round, or whether the tree feels right.

It writes nothing down. No win, no loss, no elimination, no best-ever number,
and no round on the ladder. Run one between rounds and the tournament does not
notice.

The other reason it exists is the **dial-in**. Declaring the time you expect to
run, on a strip you have never seen, is a guess until you have made a pass down
it. After a practice pass the dial-in box offers a **Use 11.250** button that
takes the elapsed time you just ran.

### Who has to stay off the strip

**While a pass is on the strip, everybody who is not in it stands down** - the
drivers waiting for a later pass, the ones already knocked out, and anybody who
wandered over to watch. They get their car and their camera back the moment the
pass settles. The exception is a pair waiting on the
[drag grid](#the-drag-grid): they stay in their cars, held on their spots.

**Being knocked out does not cost you your car.** That is where a ladder differs
from a derby: a derby ends within minutes of your elimination, so standing you
down until it does costs nothing, while a ladder runs for an hour and losing in
round one should not mean forty minutes in freecam. Somebody who is out is
simply never called for another pass.

### Other things worth knowing

- **A driver who disconnects mid-pass is DNF at once** rather than holding the
  pass open until the limit expires. Their lane still appears on the board. Back
  on the server, they are called for the passes they have left; **Wave Off**
  before that one has run offers it to them again.
- **Withdraw** pulls an entrant out for good; whoever else is in their remaining
  passes gets the walkover.
- **The entry list is snapshotted when the ladder is built** and never re-read.
  A bracket that redrew itself every time somebody joined to watch would not be
  a bracket.

## Demo Derby (parallel game mode)

A completely separate last-man-standing mode, isolated from the circuit
racing systems above (own server events, own UI panel, own results files
running a derby never touches qualifying/race state). Open **Derby** on the
menu bar; its controls take the place of the race controls, and its arena
editor is in the same panel. Race controls are not shown while the panel is in
derby mode, and derby controls are not shown anywhere else - see
[The menu bar](#the-menu-bar).

1. **Set the rules** at the top of the panel. There is no Set button: each
   value applies as you change it.
   - *Mode*: **LMS** (last man standing, one life) or **DM** (deathmatch,
     where the stopped timer spends a life instead; see step 5).
   - *OOB timer*: seconds allowed outside the arena, default 5.
   - *Demolished timer*: seconds a car may sit stopped before elimination,
     default 10.
   - *Lives* (DM only): 1 to 9.

   - *Score hits*: points for hits and takedowns, and a derby won on points. Off
     as shipped. See [Hits and takedowns](#hits-and-takedowns).

   **Vehicle resets are off in a derby.** The panel always sends a reset limit
   of none, enforced exactly the way the race reset limit is, dead reset keys
   included.
2. **Build the arena** in the arena editor, under the rules in the same
   **Derby** panel. There are two editors
   for it, and they produce the same thing - an ordered perimeter every client
   polices against - so pick whichever suits the ground:

   **▭ Rectangle.** Stand your car where the middle of the arena should be and
   the four corners are pulled out around you. **Set Center Here** re-centers it
   on your car at any time, keeping the size. Three sliders do the rest, each
   with a number box beside it, the same pairing the per-gate size editor uses:

   - **Width** and **Length**, 10–500 m, the full span across the arena.
     **▣ Square** links the two so one slider drives both.
   - **Rotation**, 0–90°, to line the arena up with the ground it sits on. A
     rectangle repeats every quarter turn - 90° just swaps width and length.

   The four corners all sit at the **center's height**, so on a slope the arena
   is a flat plane cut through the hill rather than a boundary that climbs it.
   That matches the rule being enforced: the out-of-bounds test has always
   ignored height, so a corner drawn further up the slope would not change who
   is in or out. The walls are drawn tall enough to cut into the ground rather
   than hover over it.

   **✎ Drive & Place.** The original editor, and still the only way to build an
   arena that is not a rectangle: drive to each corner and press
   **+ Boundary Marker**. Markers connect in order into a closed perimeter
   (3+ required). Any shape works, including non-convex ones.

   **Switching between them keeps your work.** A rectangle becomes four ordinary
   markers you can then drag anywhere; a hand-driven arena becomes the rectangle
   that bounds it. **Clear Boundary** throws the arena away and starts over with
   an empty drive-and-place one.

   **Wall height** (2 to 30 m) and **Wall depth** (0 to 30 m) belong to both and
   are **visual only**: how far the walls are drawn up from the boundary and down
   below it, never what they enclose. The out-of-bounds test is flat, so neither
   changes who is in or out. Height decides how easily a driver sees the edge
   from inside a car; depth decides whether the wall still reaches the ground
   where the ground drops away, which on uneven terrain it previously could not,
   the drop being fixed at 1.5 m with no way to change it.

   Optionally place a **starting grid**: drive to each slot facing the way the
   car should point and press **+ Start Position** (slot 1 first;
   **Clear Start Grid** starts over). **Hide/Show Arena** keeps the setup view
   clean.

   A rectangle's corners are **derived** from its center and extents, so they are
   not individually editable - the sliders are how it is changed, and the marker
   list is only shown for a drive-and-place arena. Those markers are listed under
   the controls - `M1…Mn`, with `P1…Pn` for the start slots - and every entry
   stays editable, exactly the way the
   [starting grid](#placing-the-starting-grid) does. Click one to open its
   controls:

   - **Go** puts your car on that entry. A start slot uses its own facing; a
     boundary marker has none, so you keep the heading you already had.
   - **Move Here** moves that one entry to where your car is standing now.
   - **✕** deletes it; the perimeter (or the grid) closes up around the gap and
     everything else keeps its number.

   Fixing marker 2 of twelve no longer means clearing the arena and driving the
   whole perimeter again. Deleting can take the arena under three markers - it is
   then simply not a polygon yet, the same state it is in before the third marker
   is first placed. All of it is **refused from Form Up onward**, like every other
   setup control: the arena cannot move under a field standing on it, so during a
   derby the lists stay readable but nothing in them can be changed.

   Arenas are **saved and loaded** the same way track layouts are. Type a name
   in **Arena name…** under **Saved Arenas** and press **Save As New**
   (**Overwrite** puts an edited arena back under its own name): the boundary
   polygon, both timers, the reset limit *and* the starting grid are stored on
   the server in
   `Resources/Server/PhoenixRM Server/Data/Derby Arena/`, one file per map,
   so a prepped arena survives a restart. **Load Arena** here, or a click on it
   under **Arenas** in the **Layouts ▾** menu, pushes it to every connected client
   at once; **✕** deletes it. Loading is refused while a derby is running - the
   arena cannot move under the drivers.

   A rectangle is stored as **both** its shape and the four corners it produced,
   so it loads back editable by slider - and stays readable by anything that only
   understands the polygon. **Arenas saved before rectangles existed load exactly
   as they always have**, as drive-and-place arenas: there is no migration step
   and nothing is lost.

   **The arena is drawn two different ways**, because laying one out and driving
   in one are different jobs - the same split the checkpoint editor already makes
   between an authoring gate and a race one:

   | | Derby panel open (admin) | During a derby (everyone) |
   |---|---|---|
   | Walls | Solid enough to read as a surface | **Translucent** - you can see the car on the other side of one |
   | Corner posts and rails | Full height, bright | A dim ground rail and a short post |
   | Floor | The enclosed area filled in, so the limits are exact - *rectangles only; filling an arbitrary polygon safely means triangulating it, and the cheap way paints outside a concave shape* | None |
   | Labels, corner numbers, center crosshair, size readout | Shown | **None** |
   | Start slots | All of them, numbered | Only your own, and only until the derby starts |

   The **boundary itself is always drawn** during a derby - leaving it is what
   eliminates you, so you have to be able to see it - but nothing authoring-only
   is. Closing the Derby panel is enough to get the driving view: you do not
   have to start a derby to see what your drivers will see.
3. **Entry** is the same one switch the circuit races use: every connected
   player in a car is in the field unless they have pressed **Spectate**, which
   is how the derby has always behaved by default. A player with no car spawned
   at Form Up is left out, unless an admin added them (see
   [No car, no grid](#no-car-no-grid)). Somebody who only wants to watch
   sits out both modes with one press - worth knowing that being entered means
   losing your car to freecam the moment you are eliminated. The counter shows
   how many would be in a derby started right now, and the field is locked from
   Form Up onward.
4. **Form Up**, then **Start Derby** - the same two steps a circuit race uses.
   **Form Up** calls every participant: each presses **Ready** and is stood on
   a start slot and **held there** (see [The ready check](#the-ready-check));
   the header reads *Formed up - held*. **Start Derby** then runs a synchronised
   3‑2‑1‑**GO!**, and that same broadcast releases every car at once, so nobody
   can creep away early. A driver with no slot placed for them is held where
   they are rather than getting a free run at the field. A driver who
   disconnects before **GO!** is out of the field. **Abort Start** puts
   everyone back if you formed up by mistake - no result is recorded.

   The arena, the timers and the entry mode are all **locked from Form Up
   onward**, not just once the derby is running: cars are already standing on
   their slots by then and the ground must not move under them. Set the rules
   before you form up.
5. Once the lights go out each client polices **itself**, checking its own
   vehicle against the arena polygon (ray-casting point-in-polygon) and its own
   speed:
   - Both countdowns also show on [PhoenixRM Lights](#race-lights-prm).
   - Leaving the arena brings up **OUT OF BOUNDS! RETURN IN X.Xs** - return in
     time or you're **Disqualified**.
   - Sitting still brings up **VEHICLE STOPPED! DEMOLISHED IN X.Xs** - get
     moving or you're **Demolished**. Disconnecting counts as Disqualified.
   - **In DM mode with Lives above 1**, the stopped timer spends a life instead of
     ending your derby: you go back to the slot you started from and keep
     playing, and both timers arm again as you land. Only the stopped timer
     spends a life - out of bounds is still an outright elimination.

     The returning car is **ghosted on every client** for four seconds, long
     enough to land, settle and drive off a slot that may well have somebody
     else's wreck parked on it by now. It waits longer if it has to: a car with
     another inside it does not get its collisions back until the space is
     clear.
   - An eliminated driver's car **stays in the arena as a rolling chassis**.
     Their driving inputs are filtered and every one of them is zeroed -
     throttle, brake, steering, clutch - so a driver knocked out mid-corner does
     not leave the engine screaming at a throttle nobody can lift. The **parking
     brake is released, not applied**: a wreck is meant to be an obstacle the
     survivors can shove and pile into, and one bolted to the floor is a wall.
     **The engine is switched off** - a car disqualified for leaving the arena
     was driving a second ago, and zeroed pedals still leave an engine that
     idles an automatic forward - so it coasts to a halt and stays where it
     stops. It is started again when the derby releases everyone. The car stays
     solid and free to roll; the only thing taken away is the driver's own
     ability to move it.
     The driver stays **in** it, and the camera is not touched - tab moves them
     around the arena like any other spectator. Nothing is removed and nothing is
     respawned: an elimination is a change of state, not an entity destroyed and
     rebuilt. (It used to delete the car and force freecam, which in BeamMP
     deleted it for *everyone* and re-asserted the camera once a second, so
     watching anybody was undone within the second.)
6. The driver table shows who's still in, who's out (with reason and
   elimination time) and the winner - under their **display name** if an admin
   set one (see *Display names* above), in both the standings and the exported
   results. When exactly one driver remains the
   server ends the derby, announces the **winner** in chat, and builds
   `derby_results_YYYY-MM-DD_HH-MM-SS.txt` (winner first, then everyone else
   in reverse elimination order), kept wherever
   [Save results](#where-results-go) says. **End Derby** force-ends a running derby;
   pressing it again after the finish resets the mode for the next round.
