# Changelog

Notable changes per release. The version here is the same number as the git
tag, the packaged zip, and the build stamp the app shows - see the note in
`server/RaceManager/main.lua` for why those four have to agree.

[← Back to the README](README.md)

<!-- New entries go in changes/<topic>.md, not here (changes/README.md). -->

## 0.39.0 - Penalties after the race, derby hit scoring, lap charts

#### Added

- **Penalties after the race.** Once a race is over, the Race control strip becomes
  **After the race** until the next grid: add or remove time, give or take a lap,
  disqualify or reinstate a driver, each with an **Undo**. The board, the results
  file, the cup, heat transfers, lap records, **Laps**, the Discord post and the
  League Manager all follow. See [After the race](docs/REFERENCE.md#after-the-race).
- **Provisional results.** Off by default: Race tab, **After the race**, **Results
  provisional for**. Set how many minutes race control has before a race's results
  are final. Every panel counts it down, and the results file, Discord and the
  overlay say provisional. **Make final** ends it early, **+5 min** adds to it, and
  the next grid ends it too. The League Manager gets the race once it is final.
- **Driver reports.** Off by default, in the same place. Drivers in a race get a
  **Report** button, and race control gets a list with **Watch**, **Rule on** and
  **No action**. Nobody else sees a report, and whoever sent it is told the outcome.
- The [race control page](docs/REFERENCE.md#race-control-page) has all of it, and
  the broadcast feed's `session` has `results`: provisional, final or corrected.
- **Contact Lab (test).** A full admin can test contact detection alone, on their
  own server, with two or more cars they spawned: Admin tab, Contacts (test).
  The other cars hold still, ram you or ram each other, and six scenarios
  (head-on, rear-end, T-bone, side rub, parked car, three-car pile-up) run
  themselves and say PASS or FAIL. Lag can be simulated on one car. Every
  contact is listed with its attacker, sides, closing speed, damage, grade and
  points. It writes nothing to results, the cup, Discord or the League Manager.
- **Contacts and incidents, for race control.** Off by default: Race tab,
  **Contacts and incidents**, **List contacts**. Every contact between two cars in
  a race is listed under Race control with the lap, where on the track, both
  drivers, how hard, whether both games saw it, and the likely cause with its
  reason ("closing 25 km/h faster, front into rear"). It is marked as an incident
  when it was medium or heavy, or when within 5 seconds a car in it spun, left the
  track, stopped, reset or lost a place. **Watch** puts your camera on the car. It
  never gives a penalty and tells drivers nothing: you decide.
- **Medium from** and **Heavy from** set the closing speeds that grade a contact,
  20 and 45 km/h as shipped, for the hit scores and this list.
- Contact Lab: a column with what race control would see.
- **Hits and takedowns in a derby.** Off by default: Derby panel, **Score hits**.
  A light, medium or heavy hit is 1, 3 or 5 points to the car that did it, a
  mutual one half each, and a takedown 10. A takedown is the last hit on a car
  while it was still moving, up to 5 seconds before it stopped for good or left
  the arena, so nobody steals one by hitting a wreck. In deathmatch every life
  counts. The board, the results file and the League Manager get the hits,
  takedowns and points, and the most takedowns is **Most Lethal**.
- **A derby won on points.** Off by default: Derby panel, **Winner**, *Most
  points*. The derby still ends with one car left.
- **Hits in a banger race.** Off by default: Race tab, **Hits (banger race)**. A
  score beside the race, with a **Best Wrecker**; the finishing order does not
  change. **Count in the cup** adds the points to the cup, and is off too.
- **Driver's door foul.** Off by default, for both. A nose or a tail into the
  driver's door scores nothing and is flagged to the admins. It knows
  right-hand-drive cars.
- Every number above can be changed, is kept in rulesets, and is `prm settings
  hits` on the server console. Only a hit both cars' games saw scores, and the
  results say how many of the contacts that was.
- Contact Lab: a seventh scenario, **Driver's door**.
- **Every lap is kept, and there is a lap chart.** **Laps** on the menu, for
  everyone, has the last eight qualifying and race sessions: each car's place lap
  by lap from the grid on, every driver's average pace and how steady it was, and
  up to three drivers' laps side by side. Cautions, pit stops, resets and skipped
  checkpoints are marked, and left out of the averages. See
  [Lap history](docs/REFERENCE.md#lap-history).
- **Laps in the results file.** A race's file ends with every driver's laps and the
  lap chart, and so does the copy sent to admins and to Discord. **With every
  lap** on the Save results row turns that off. See
  [Laps in the results file](docs/REFERENCE.md#laps-in-the-results-file).
- **Laps in the League Manager's results.** Each driver's laps go with the results,
  with the place and what was on each. The League Manager does not show them yet.
- **Wrong passwords lock the login.** Five of them lock that player out of the
  admin login for a minute, and longer each time after, up to 15 minutes.
  Reconnecting does not get round it, and race control is told who it was. See
  [Wrong passwords](docs/REFERENCE.md#wrong-passwords).
- **A warning while the admin password is still the default.** On the server
  console at every start, and to full admins in chat and on the panel, with a
  button to the box that changes it.
- **Ended cups are kept.** End Cup writes the final standings to a file in
  `Data/cups/` first, and does not end the cup if it cannot. See
  [Cups that were ended](docs/REFERENCE.md#cups-that-were-ended).
- **Lap times are checked against the server's clock.** One more than 5 seconds
  quicker than the server measured sets no best lap, qualifying time or record.
  The lap still counts, and the driver and race control are told. `lapTimeSlack`
  in `config.json` changes the 5 seconds, and 0 turns it off. See
  [Lap times and the server's clock](docs/REFERENCE.md#lap-times-and-the-servers-clock).

#### Changed

- **A fraction in a whole-number setting in `config.json` is cut to the whole
  number.** `"totalLaps": 7.8` is 7 laps. Some settings kept the fraction and
  some rounded it. Half-second settings still take halves.
- **Contacts log (test).** Each contact now says which car hit which, where, how
  fast they closed, the damage from that hit alone, and light, medium or heavy.
  It tells apart several cars of one player, and works on games that list no
  collisions, marking those contacts inferred. The CSV has new columns.
- **Ending a cup needs the admin password** once anything has been scored, and so
  does Start New Cup over a paused one. A moderator could do both.

#### Fixed

- **The green falls before a wide start/finish line too.** After a pace lap, and
  at a restart, it falls at a random point 5 to 15 m before the line. That was
  measured to the middle of the line, so on a wide one, crossed well off the
  middle, the green only came as the leader crossed it. It is measured to the
  line itself now, and so are GET READY and the white and checkered flags shown
  on the approach. See [Pace lap](docs/REFERENCE.md#pace-lap).
- **And ahead of a fast leader.** At more than about 60 km/h (37 MPH) the leader
  could go past a green point 5 m out before the server saw them there, and the
  green came at the line. Cars on the run to the green now report often enough
  for well over 200 km/h (125 MPH).
- **The car of somebody who joins mid-race is a ghost.** They were told it was,
  but it was solid for everyone racing. Now it is a ghost from the moment it
  appears. See
  [Joining while a session is running](docs/REFERENCE.md#joining-while-a-session-is-running).
- **Every car of a driver who is out of the race is one.** Finished, retired,
  sitting out or waiting for another heat: only one car each was a ghost, so a
  second car, a car they swapped to, a trailer hitched up later and their
  character on foot were solid.
- **Joining mid-race, you no longer hit those cars.** On the newcomer's own
  screen they were all solid.
- **A barrier stays solid while its owner sits out.** A prop could be made the
  ghost in place of their car.
- **A driver who disconnects keeps their own result.** BeamMP gives a free
  player slot to the next player who joins. If that happened before the next
  grid, the newcomer took over the leaver's place: their laps, their DNF, their
  cup points and their League Manager entry, and the driver who raced was in
  none of them. Now the result stays with the driver who drove it, and the
  newcomer starts with nothing.
- **Drivers who reconnect in another order no longer swap results.** After a
  dropout during a session, each driver gets their own laps, qualifying time,
  heat transfer or disqualification back, whichever slot they come back on.
  **Put in** then carries on from their own lap.
- **A guest who reconnects can have their race back.** BeamMP gives a guest a new
  name on every join, so the server cannot know them. Set their display name
  again, or assign them on the Cup tab, and they have the laps they left with;
  then **Put in**. Both lists mark who has left, and the Cup tab's **Drivers**
  list now keeps up as players join and leave.
- **Drag: an entrant who reconnects is called to their lane again**, after a
  server restart too. They stayed offline on the ladder and lost every pass they
  had left.
- **Derby and drag: the same for a driver who has left.** A derby result no
  longer takes the display name or cup entry of whoever has the slot now, or
  their number and color on the broadcast board. A drag tournament that somebody
  left before the end is scored for the cup again: the whole round was lost. A
  winner who left still gets the win.
- **Derby: a driver who drops out in the 3-2-1 is out of the derby.** They stayed
  In Arena with no car, were never counted out, and could win as the last one
  standing.
- **Race control's lists follow the driver.** Contacts, Reports and After the
  race point at the right driver after a slot changes hands, and only somebody
  who was in the race can report.
- **Deadlines after a pace lap name the lap the board shows.** A black flag, and
  penalty seconds to be served in the pits, gave a lap one too high: a driver
  told "by lap 6" was disqualified as they started lap 6. Only the number was
  wrong. When a driver is disqualified has not changed.
- **So do the other messages.** After a pace lap these were one too high too: a
  lap given or taken by race control, the lap a caution came out on, passes and
  pit stops under caution (the results file included), contacts, a timed race's
  final lap, and the lap number beside a driver's own lap time, in qualifying as
  well.
- **Take lap stops at lap 1 after a pace lap.** It could take a driver back below
  it. Without a pace lap it was already refused.
- **Pit In works however long a car has been out.** On a track with a Pit In and
  a Pit Out, a car that had driven more than a lap since it last left the pits
  was not counted in as it crossed Pit In: no pit limiter, no PIT LANE notice,
  and under a caution race control did not have it in the pits. Pitting again
  within a lap worked, so the limiter seemed to come and go.
- **No false green flag in the pit lane.** A car over the pit lane speed that
  slowed down to it, or left the pits still over it, was shown GREEN FLAG on
  PhoenixRM Lights and heard the start tone. Now SLOW DOWN just goes out. A real
  green that falls while SLOW DOWN is up is heard as it falls.
- **The pit limiter also comes on after a stop when Pit In was missed.** A driver
  who went by the end of the Pit In gate and cut across to a stall got the stop,
  but no limiter on the way out, and race control's caution rules did not count
  them as in the pits. A stop in a stall now counts, until Pit Out. The limiter
  still only cuts the throttle, so brake for the pit entry.
- **A driver put in after a pace lap drives the race distance.** They had to
  drive one lap more than everyone else, and could be credited with a lap led
  that they never led. In qualifying they got one timed lap too many. See
  [Putting a driver in](docs/REFERENCE.md#putting-a-driver-in).
- **A driver put back in is told the lap the board shows.** After a pace lap, and
  in qualifying, it was one too high in chat, on their screen and in the Race
  control list. So was the lap on race control's rulings in the results file.
- **Flags for a driver put back in.** On the way to the line they could be shown
  the white flag with two laps to go, or the checkered flag with one. One who had
  retired was not told their place at the finish.
- **A driver who disconnects after qualifying keeps their time.** Dropping out
  between qualifying and the grid lost it, and they started last. Now they have
  it again when they are back, whichever slot they come back on, and so do the
  results file and the League Manager. That also goes for a driver who misses a
  race and is back for the next one, and for a whole server that drops out and
  returns in another order. A guest has it once an admin sets their display name
  or assigns them on the Cup tab.
- **An old qualifying time no longer orders a new night's grid.** On a server
  that is never restarted, a driver could come back days later, or on another
  map, with the last qualifying's time. A map switch now clears every time, and
  a driver who comes back more than six hours after qualifying has none.
- **Race times were too short.** The server's clock ran slow, by about 9% on the
  server it was measured on, so a race whose laps add up to 1:47.8 was filed as
  1:38.2. It now runs in real time. **Race times will read longer than before:
  the old ones were short.** Lap times were always right, and results already
  saved are not changed. See
  [Lap times and the server's clock](docs/REFERENCE.md#lap-times-and-the-servers-clock).
- **Everything else on that clock is real seconds too:** gaps, the length of a
  timed race and of timed qualifying (ten minutes ran for eleven), the finish
  countdown, reset ghosts, penalty windows, derby times and the timeout of a
  drag pass.
- **The check for a lap time that is too quick is as strict as it says.** The
  slow clock let a 90 second lap be about 13 seconds too quick, not 5.
- **A drag pass staged by rolling in timed out in half the time it was given.**
  Its clock ran at double speed from the tree on.
- **A car that is gone leaves PhoenixRM Radar at once.** When the last car near
  you vanished (reset or teleported away, spectating, left the server), it
  stayed drawn where it had been for up to a second, its red or amber spotter
  bar lit with it, and the radar faded a second late. The app failed on every
  "nobody near" message, up to eight each time, and logged an error for each.
- **The Track editor counts an empty track as Main (0)**, not Main (). The same
  mistake in the main app, which also stopped it partway through reading the
  game's state offline.

## 0.38.1 - Pit stops under caution, big pit countdown, who to let by

#### Added

- **A big pit stop countdown on PhoenixRM Lights.** While your car is held in a
  stall, the lamps give way to the seconds left, as big as the box you gave the
  app, then **GO!**. Penalty seconds in the stop are included and named.
- **LET BOB PASS.** Pass a car under caution and the panel's band, PhoenixRM
  Lights and the HUD line now name who to let by, and stay up until the place
  is given back.

#### Changed

- **Under caution, cars in the pits can be passed from Pit In to Pit Out.** It
  used to start at the stop in the stall and end at the next checkpoint. Driving
  through without stopping now gives the place up too, and coming out ahead of a
  car that stayed on the track gains nothing. If a car that was behind you is
  between the same two checkpoints as you leave, your place is set at the next
  one. A track without both gates works as before. Works with the pit lane speed off. If your Pit In gate reaches over
  the track, move it: cars driving by would count as in the pits. See
  [Pitting under caution](docs/REFERENCE.md#pitting-under-caution).
- **A limiter switched on with a car already in the pit lane holds that car**,
  where the track has Pit In and Pit Out gates.
- **Missing the Pit Out gate no longer leaves you in the pit lane.** Going by up
  to 60 m to the side of it is out, on a track with one Pit Out. It was 10 m.

#### Fixed

- **With laps back on, pitting under caution no longer moves a lapped car ahead
  of the other lapped cars in front of it.**

## 0.38.0 - Tire temperatures, brake cooling, choose your fuel

#### Added

- **Choose how much fuel a pit stop puts in.** A new button beside Fuel in the
  PIT buttons steps through 100, 75, 50 and 25% of the tank, 100% to begin
  with, and a new key does the same (**PRM pit stop: fuel amount**). Less fuel
  is a shorter stop. A car already holding more keeps it and pays no fuel time.
  Race control's **Pit fuel limit** still caps the fill, and **Lock strategy**
  fills to 100%.
- **Resets that fit fresh tires.** **Race → Tires and drafting → Reset in a
  session** (`tireResetFresh`) makes a driver's reset during a session or
  practice fit a new, cold set. Off as shipped: wear and heat stay, as before. A
  refused reset and a Repair pit stop never fit tires.
- **Tires wear across the tread.** The inner, center and outer thirds wear apart:
  negative camber wears the inner third first. A tire's tread is still one figure,
  the three together, and wears at the rate it did. The Tire Wear app shows each
  third.
- **Heat can change wear** (**Heat changes wear**, `tireHeatWear`, off as shipped,
  needs wear and warm-up): an overheated tire wears up to three times as fast, a
  cold one a little faster.
- **Overheated tires can lose grip** (**Overheating**, `tireOverheat`, off as shipped,
  needs warm-up): down to **Hot grip** (`tireHotGrip`, 85% as shipped) 40 °C over the
  tire's window, and back as it cools.
- **Hot brakes can warm the tires** (**Brake heat**, `tireBrakeHeat`, off as
  shipped, needs warm-up): the core, and the inner third a little. Cars without
  brake temperatures are not affected.
- **Drivers can set their brake cooling** (**Brake cooling**, `brakeCooling`, off as
  shipped): a front and a rear slider for their own car beside the pit plan, 50 to
  150% of stock, with the discs' temperature. Locked while a session runs, and kept on
  the driver's PC for each model of car.
- **Details and a log for your own tires.** Two buttons beside the pit plan while
  wear or warm-up is on. **Details** turns the Tire Wear app into a table, once the
  app is big enough to read it: what wear and heat leave of the grip, camber, load,
  brake temperature, the ground, and where each tire's heat comes from and goes.
  **Log to file** writes it all to a spreadsheet file in
  `settings/raceManager/tirelogs/`, ten rows a second for each tire.

#### Changed

- **The HUD apps have new names, and all start with "PhoenixRM".** PhoenixRM App
  (the main window), PhoenixRM Lights (was Race Lights), PhoenixRM Radar,
  PhoenixRM Mini-Map (was Track Map) and PhoenixRM Tire Wear (was Tires) sit
  together in the game's alphabetical HUD Apps list. Search *PhoenixRM* to see all
  five; *PRM* still finds them. Apps already on your layout stay where they are.
- **Chat and on-screen messages name the app as the list does**: "press Ready in
  the PhoenixRM App".
- **Tire warm-up has real temperatures.** Each tire has an inner, center and
  outer tread temperature and a core, in °C, in place of one heat figure. The
  tread moves in seconds and the core over a lap, negative camber heats the inner
  third, and corners heat the outer third of the loaded tires. Tires start at the
  map's air temperature and reach their window after one to two laps
  at race pace, so **a server already running warm-up will feel different**.
- **The kind of tire counts.** The working window goes by the tire's own tread: 85
  to 105 °C for a race slick, 68 to 88 for a standard road tire, 64 to 84 for an
  off-road one.
- **Soft rubber wears faster.** Against a sport tire, which wears as before, a race
  slick wears 20% faster, a standard road tire 10% slower and the hardest about half
  as fast.
- **The ground counts.** Dirt, sand, grass, gravel, mud and snow take part of a
  slide, so tires heat and **wear less off the pavement than before**.
- **Warm-up's Rate scales the heat from sliding**, so a high rate now also makes
  tires run hotter, not only warm sooner.
- **The Tire Wear app shows all four temperatures**: three colored bands a tire, the
  core's number on it, and red above the window.

#### Fixed

- **The game's Edit Layout screen listed the apps as `raceManager`,
  `raceManagerRadar` and so on.** It now shows their names.
- **Update and restart works again from 0.36.1 and older.** Those servers said
  "Could not check: release v0.37.0 has no" and the old zip name, because 0.37.0
  renamed the release zip. Each release, 0.37.0 included, now also has the same
  zip under the old name, so servers on 0.25.0 or newer update from the Admin tab
  with no update by hand first.
- **A lost tire shows GONE.** With a wheel broken off or its tire torn away, the
  Tire Wear app and the `TIRES` readout kept showing its last wear.
- **A reset between sessions fits fresh tires again.** With a circuit loaded,
  auto practice counted as a practice, so a reset or a vehicle reload kept the
  wear and heat. It now does so only in a session or a practice you started.
- **A worn-out flat stays fixed after a reset.** With **Flat when worn out** on, a
  reset that fitted fresh tires could leave the tire flat with full tread.

## 0.37.0 - Hosted version for rented servers, console commands

#### Added

- **A hosted version for rented servers.** Each release now has a second zip,
  `PhoenixRM-vX.Y.Z-hosted.zip`: the same mod without the server files that
  start other programs, for game hosts that refuse them. It races, saves results
  and switches between loaded maps the same. It does not restart the server,
  update from the game or post to Discord, and the Admin tab shows what to do
  instead.
- **`prm` commands on the server console.** `prm help` lists them: change any race
  rule, add an admin by BeamMP account, load a track, switch the map, and form,
  start or end a session. They work on your own server window and on a hosting
  panel's console, with nobody connected.
- **Load a new map without a restart.** Upload its zip to `Resources/Client`, type
  BeamMP's own `reloadmods` on the console (3.9 or newer), and it can be switched
  to at once.
- **One link for the newest hosted version.** Each release also has
  `PhoenixRM-hosted.zip`, the hosted zip under a name that never changes, so a
  link to it always gets the newest. Its `README.txt` says which version it is.
- **A page for game hosts.** `docs/GAME-HOSTS.md` has what a host needs to add PRM
  to its plugin catalog: the listing, the link, how to update, and which folder to
  keep.

#### Changed

- **PhoenixRM everywhere.** The release zips are now `PhoenixRM-vX.Y.Z.zip` and
  `PhoenixRM-vX.Y.Z-hosted.zip`, and chat, kick messages, the server console and the
  panel say PhoenixRM where they said RaceManager or Race Manager.
- **Update and restart needs one update by hand.** On 0.36.1 or older it looks for
  the old zip name and says the release has no such file. Update once with
  PRM-Setup.exe, PRM-Install.sh, **Install from this PC** or by hand, and it works
  again from then on. Servers with Online features off are not affected.
- Everything that starts another program for a map switch, a restart or the
  League Manager is in one server file, `hosttools.lua`. The full version works as
  before.
- The in-game updater refuses the hosted zip, which would take in-game updates
  away, and says which one to use.
- The console line about a map found in two zips names the folders, and shows
  once.

## 0.36.1 - Reset penalty, drag dial-in for drivers

#### Added

- **Reset penalty.** An optional rule, off as shipped, under **Race → Resets
  and penalties**. A reset in a race under green costs seconds (5 by default)
  that must be served in the pits within a lap (configurable), or the driver
  is disqualified at the flag; Optional and Race time serving work as they do
  for track cuts. A reset under caution costs no time: the car goes to the tail
  of its own lap, and gets the seconds only if it is not there at the green.
  Resets in the seconds before a caution is called (10 by default), the crash
  that caused it, go to the tail too, in the order they reset, with their
  seconds taken back. Race control can still place any of them by hand. Every
  value is configurable in the panel, rulesets and `config.json`.

#### Fixed

- **Only a track cut is announced as one.** With the checkpoint-skip rule on,
  seconds from anything else (race control's **Add time**, a jump start, an
  extra joker run, a black flag not served, a reset penalty) also popped up on
  the driver's HUD as `Checkpoint skipped: +Xs penalty`. The HUD notice now
  counts only the seconds the skip rule added; the others are still told in
  their own words.
- **Drivers can set their own dial-in.** On a bracket night the **My dial-in**
  box was in the admin-only Drag tab, so only the host could declare a dial.
  It now sits above the drag standings for every driver still in the ladder,
  and stays usable while other cars are on the strip: it locks only while your
  own car is on the line. **Set for seed** stays in the Drag tab for admins.

## 0.36.0 - Silent invisible qualifying, pit fuel limit, BeamNG v0.41

#### Added

- **North Cascades.** BeamNG v0.41's new map is in the map switcher and map
  votes. Its three time trials and rally stage are under Stock tracks. Every
  driver needs BeamNG v0.41 and BeamMP v4.23.2 to join, on any map: BeamMP
  switches itself off on any other game version. See
  [Game version compatibility](docs/COMPATIBILITY.md#beamngdrive-v041).
- **Pit fuel limit.** Under Race → Pits, admins set the most fuel, in liters, a
  pit stop fills a car to (`pitFuelLimit`, off as shipped). All of a car's fuel
  tanks count together; a car already over the limit keeps what it has, and a
  repair's reset cannot get round it. Batteries still charge to full. Kept in
  rulesets.

#### Changed

- **Invisible ghosts are silent too.** In qualifying with **Invisible ghosts**
  on, rival cars are now switched off on each driver's screen instead of only
  undrawn: no engine, tire or crash sounds, no nametags, no tow from a car you
  cannot see, and fewer cars for each PC to simulate. They also leave that
  driver's Track Map and Radar. Spectators still see and hear everyone. When
  qualifying ends rivals come back see-through for about two seconds, then go
  solid once clear of other cars. See [Invisible
  ghosts](docs/REFERENCE.md#invisible-ghosts).

#### Fixed

- **Invisible ghosts could show up anyway.** With BeamMP's *Fade out vehicles as
  they get closer* option on, BeamMP drew the rivals again every frame.

## 0.35.0 - Race control tools, League Manager link, contacts log

#### Added

- **Green now.** One button to go green without waiting for the leader to reach
  the line: beside Restart while a caution is out (on a long track it saves a lap
  of waiting), and on the pace lap, where it replaces the old Green flag button.
  While the field is still racing back to the line it withdraws the caution. On
  the race control page too. See
  [The restart, and calling it off](docs/REFERENCE.md#the-restart-and-calling-it-off).
- **Give lap and Take lap.** Race control can fix one driver's lap count, for
  example a lap back the free pass or laps back did not hand over. Under green it
  counts at once. Under a caution a lap given is taken at the tail of the lead
  lap, as the free pass's is. See
  [Giving and taking laps](docs/REFERENCE.md#giving-and-taking-laps).
- **Time penalties by hand.** **Add time** and **Remove time** put seconds on a
  driver's race time or take them off, never below none. They join the driver's
  other penalty seconds, so the board, the results, Discord and Serve in pits
  all count them. A driver already home is placed again on their new time. See
  [Time penalties by hand](docs/REFERENCE.md#time-penalties-by-hand).
- **Placing a car under caution.** Race control can move a driver up, down or to
  a given place in the frozen order, within their own lap, to set the restart
  order. See
  [Placing a car under caution](docs/REFERENCE.md#placing-a-car-under-caution).
- **More from Ashes to Light Studios.** The download page has a strip with the
  studio's other projects (the League Manager, the Sim Racing Multiplayer
  Career Mode, the Prodigy Racing Association) and a link to all of them.
- **Results into the League Manager.** A league that runs on Phoenix Racing
  League Manager links its server with a link file made in League Setup
  (`Data/prlm.json`), and each race, heat, feature, derby and drag tournament
  goes to the league's review inbox as it closes. A server that goes online
  sends them itself; on a rented host, the feed's new League Manager page sends
  them from an admin's PC. A server with no link file shows nothing of it.
- **Results as JSON.** A linked server writes each session's results as
  `prm-results/1` JSON beside the text file, and sends it to admins' PCs with
  the text copy. The League Manager's Smart Import reads it.
- **Tonight's race from the League Manager.** A linked server's admin row has
  **Load tonight's race**: results sent afterwards name that race, so they
  arrive in the league's inbox with it chosen (and, where the league saves
  automatically, can save themselves). The League Manager page on the feed has
  the same button for rented servers.
- **Contacts log (test build).** Full admins can start a log of when cars
  touch: each game reports its own car's contacts, and the server writes a CSV
  in `Data/contacts` saying which contacts both games saw. Log only; nothing
  about a race changes. It is there to find out whether contact detection is
  reliable enough for stewards and results.

#### Fixed

- **A car that pits under caution restarts where it rejoins the field.** The
  frozen order used to keep it in its place, so every car that drove by it in the
  pits was told it had passed under caution and to give the place back, and it
  rejoined where it had stopped. Now it is out of the order from the stop, a car
  going by it passes nobody, and it goes back in behind every car of its lap that
  went by, at the first checkpoint after the stop. See
  [Pitting under caution](docs/REFERENCE.md#pitting-under-caution).

## 0.34.1 - Derby and drag on the broadcast, invisible ghosts, drafting switch

#### Added

- **The broadcast feed carries the Demo Derby and the drag ladder.** `/live.json`
  and the stream gain `derby` (phase, clock, format, lives, who is still in,
  and each car out with why and when) and `drag` (the standings with records
  and best ET, RT and speed, the bracket round by round with every pass's
  lanes and times, the pass on the strip with its staging, and the tree as
  this game shows it), also on their own at `/derby.json` and `/drag.json`.
  `show` says whether the broadcast is about the race, the derby or the
  ladder, following the broadcast board's rule, and the camera follows the
  derby's or the ladder's row while it is. New ticker events: a car out, a
  deathmatch life lost, the derby's winner, a new round, each settled pass
  (`Final: Ace beats Bob, 7.512 @ 177.0 mph`) and the ladder's champion. See
  [Derby and drag in the data](docs/REFERENCE.md#derby-and-drag-in-the-data).
- **The overlay follows the derby and the ladder.** While one runs, the tower,
  grid, banner, results and map show it instead of the last race: the derby's
  cars still in and the ones out in order with why, a deathmatch's lives, the
  ladder's standings with each record and best ET. `&mode=` pins a source to
  one. The banner has a `pass` item, and its other items say the derby's and
  the ladder's own things (the low ET, how many are still in).
- **A drag bracket for the stream.** `/overlay?view=bracket` draws the ladder
  round by round: a card a pass with seeds, names and ETs, lines following
  each driver from the pass they won to their next (the ladder is reseeded
  every round), the rounds still to come sketched in, the losers bracket under
  the winners, the live pass glowing, and the champion at the end. `&rounds=3`
  keeps a long ladder to its latest rounds.
- **The pass on the strip.** `/overlay?view=pass` puts the two lanes face to
  face across the christmas tree (stage bulbs, ambers, green, red light) with
  each lane's reaction time, ET and speed as they come in, the winner, and why
  a lane lost; three lanes or more stack under a strip of ambers. See
  [Derby and drag on the overlay](docs/REFERENCE.md#derby-and-drag-on-the-overlay).
- **Sample derby and ladder.** `&demo=derby` and `&demo=drag` run a moving
  sample of each, and the style editor previews the bracket and the pass. The
  words they use (Demo Derby, Still in, WINNER, ET, RT, MPH, Low ET...) are in
  the editor's Words card.
- **The ladder on the in-game Broadcast board.** A spectator's board shows a
  running drag ladder the way it shows a derby, in place of the last race: the
  pass on the strip with a small tree, each lane's stage bulbs and its RT, ET
  and speed as they land, then the bracket with its lines and the field with
  each record. The strip carries the round, how many are still in and the low
  ET. Names click through to the camera. See
  [Broadcast board (spectators)](docs/REFERENCE.md#broadcast-board-spectators).
- **A richer race on the Broadcast board.** Car numbers on chips in each
  driver's color, a team color bar, a Last lap column (gold for the
  session's fastest, green for a personal best), an interval inside a second
  picked out as a fight, and tags for the joker, pit stops, penalty seconds and
  a black flag. Under the field, **Race control** lists the latest five
  events with the race clock: lead changes, fastest laps, cars out and why,
  stops, jokers, penalties and flags.
- **A richer derby on the Broadcast board.** The cars still in, with numbers,
  colors, a deathmatch's lives as pips and resets used, then the cars out in
  the order they went with place, time and reason. The strip shows how many are
  still in and the format; an **Arena** log tells who went out, who lost a
  life and who won, and a decided derby stays up with its winner until a race
  or a ladder starts. See
  [Broadcast board (spectators)](docs/REFERENCE.md#broadcast-board-spectators).
- **Invisible ghosts in qualifying.** Under **Race → Qualifying**, with
  **Ghost quali** on: each driver sees no rival cars at all, not even faded
  ones. Off by default. Spectators still see every car, and a rival still
  ghosted when qualifying ends is drawn faded again. Kept in rulesets. See
  [Step 5 - Qualifying](docs/REFERENCE.md#step-5---qualifying).
- **Drafting switch.** BeamNG's own slipstream tow, on by default, can be
  switched off for every driver under **Race → Tires and drafting** (the Tires
  group, renamed). Locked while a session runs, kept in rulesets, and a race run
  with it off says so in the results file. See
  [Drafting](docs/REFERENCE.md#drafting).

#### Changed

- **Leader only covers the pace lap too.** With Caution holds set to Leader only, the pace lap holds only its leader (the pole sitter, or the leader on the road once P1 is off the pace lap) to the caution speed. Every other car is free to close up behind it, no overtaking. The start notice says so, the leader is told it leads the field, and the rest see **PACE LAP · LEADER HELD · CLOSE UP · NOT SCORED**. Whole field and Safety car still hold every car on the pace lap.

#### Fixed

- **The Broadcast board's fastest lap and flag stand down for a derby.** The
  strip showed the previous race's fastest lap and flag while an arena was
  running.
- **The docs said nobody can draft off a finished car.** They can while
  drafting is on: the game's drafting ignores ghosts. Switch drafting off to
  stop it.

## 0.34.0 - Drag grid, drag auto practice, caution fixes

#### Added

- **Drag strip auto practice.** With auto practice on, a driver pulls up behind a lane, creeps into the beams and sits still: the tree drops by itself and the pass is timed, with no button and no teleport. Drive back round for the next one. It pauses while a pass is on the strip or the car is held on the grid.
- **Drag grid.** Start positions past the ladder's Lanes are the drag grid, a group of spots per pass. **Generate Drag Grid** puts every pass of the round on its spots, paired, in running order, and tells each driver who they face. Each Stage moves the pairs up a group; with spare spots the next pairs wait on the grid instead of standing down.
- **Re-pair the ladder.** Admins click a driver in a pass still to run, then another, and the two trade places. The grid follows at once. The ladder shows which spots each pass takes, and the standings show each driver's grid spot.
- **Stage a pass out of order.** Each pass still to run has its own Stage button on the ladder.
- **Rerun a pass.** Rerun Pass voids the result just in and offers the pair again, restoring every record the pass changed. Between passes, each run pass of the round has a Rerun button. The last pass of a round can only be rerun while its result is up.
- **Repair and refuel switches for drag.** "On the strip: Repair / Refuel" (both on by default) decide whether a car put on the strip or the grid arrives fixed, refuelled, both or neither. With repair off the car is moved without a reset, so damage carries through the night.
- **No resets in a live drag ladder.** A driver still in the ladder has the reset and recover keys off until it is complete, on the grid or stood down alike, since a reset would repair and refuel the car. Knocked out or withdrawn, they get them back.

#### Changed

- **A practice pass fills the ladder's Lanes**, not every lane the strip has, now that extra start positions are the grid.

#### Fixed

- **Passes under caution are judged at the gates.** A car is reported for
  passing only when it goes through a checkpoint half a second or more before
  the car it was locked behind, and the place is given back the same way. The
  watch used to compare cars by straight-line distance to the next gate, which
  on a bend leading away from the gate puts the car behind ahead. A caution
  pack logged every car passing every other and giving it back, several times
  a lap, and told each driver to give back a place they never took. See
  [Passes under caution](docs/REFERENCE.md#passes-under-caution).
- **The Passed under caution list no longer hides the leaderboard.** The
  admin panel lists only the passes still owed and counts the ones given back
  (click the count to list them). The strip scrolls once it is a few lines
  tall, so a long caution cannot push the race control row and the board off
  the panel. The web control page collapses its list the same way.
- **No RESTART flash after a race ends under caution.** A race that took the
  checkered under yellow flashed **RESTART - GREEN FLAG** over the results, as
  if the caution had been lifted mid-race. The end of the session no longer
  reads as a restart.

## 0.33.4 - Leader-only caution, refuel switch, put in mid-race

#### Added

- **Leader only caution.** A third choice for **Caution holds** in Race settings: under a caution only the leader is held to the caution speed, and the rest of the field is free to close up (no overtaking). Needs no saved layout.
- **Refuel on reset.** A switch beside Reset mode. Off, a reset in place or at the last checkpoint keeps the fuel the car had instead of BeamNG's free refill.
- **Put in mid-session.** **Put in**, under Race control, puts a driver in during a race or qualifying: one who disconnected and came back, one who retired, or a late arrival. They carry on from the lap they left (lap 1 for a newcomer), ghosted until they cross the start/finish line, where that lap starts.

#### Fixed

- **A reconnect on the same player id wiped a DNF or a finish.** The driver came back as racing with nothing to drive; their result is now kept.
- **Guests see the race board during a race again.** A derby left formed up behind a race (its whole field gone) replaced every non-admin's leaderboard with an empty "No participants recorded." on the race grid. A live race or qualifying session now owns a driver's board, and the broadcast board, ahead of a derby or a drag ladder.
- **A derby is no longer left formed up with nobody in it.** When the last driver in a formed-up derby leaves, it stands down as End Derby would.
- **One session at a time.** Generate Grid and Start Qualifying are refused while a derby is formed up or running, or a drag pass is on the strip, and Form Up is refused while a race session is on. The admin is told what to press first.

## 0.33.3 - Practice times and flat tires

#### Added

- **Lap records: a Practice tab.** Records now has Sessions and Practice at the
  top. Practice shows each driver's best practice lap on every saved circuit,
  auto practice included, kept across restarts in
  `Data/Lap Records/Practice/<map>.json`. A lap on a track changed in the
  editor, or driven with tires switched off, sets nothing. The admin clears it
  as the sessions' board.
- **Tire wear: Flat when worn out.** Off as shipped. With it on, a tire worn to
  0% goes flat instead of running on at the worn grip. In a session or practice
  only new tires at a pit stop fix it, which needs Repair allowed. Set under
  Race, Tires, and kept in rulesets.

## 0.33.2 - Practice on any track

#### Added

- **Practice: pick a track to drive it.** With auto practice on, choosing a
  track in the Practice panel's list loads it for you at once and the line
  times it. Start Practice is still there for a grid start, ghost mode, pit
  stops and a lap target.
- **Practice: your track or the server's.** The practice list has the server's
  loaded track first, tagged SERVER, open for practice or not. When an admin
  loads a track while you are on one of your own, yours stays and the panel
  asks Load it or Keep mine. A grid still puts everyone on the server's track.
- **Practice: Reset laps.** Clears the lap list and your best without ending
  the session. The lap you are on carries on as lap 1.

#### Changed

- **A shorter server startup log.** What the plugin read at startup is now one
  line: `Server plugin loaded (build ..., map: ...)` followed by the number of
  settings, layouts, derby arenas, saved rulesets, approved vehicles and display
  names. The separate lines for each, the race settings summary, "Track state
  cleared: server startup" and the teams count are gone. Anything that needs
  reading (a file that does not parse, a migration, rules edited in
  config.json, a restart that took too long) still gets its own line.

#### Fixed

- **Auto practice times the track on your screen.** It waited for the server to
  have a track loaded, so on a server with none, or with a practice track kept
  after End Practice, driving through the gates timed nothing. Between sessions
  any circuit a driver has is now timed from the line, and the HUD says
  PRACTICE STARTED as it is crossed, not OUT LAP DONE. End Practice ends the
  run, and crossing the line again starts the next. It pauses while the layout
  editor is open.
- **Resizing the panel.** Letting go of the resize grip could drop the last
  bit of the drag and put a `Cannot read properties of null` error in the game
  log. The panel now keeps the size it had when you let go.
- **Update and restart, or a map switch, could leave the Management Tool
  showing the server as stopped.** The tool's config check misses a change
  made just after one of its checks. Race Manager then waited, gave up, and
  restarted the server itself, outside the tool. While it waits it now changes
  the config again once per check interval, so the tool restarts the server
  and keeps it. For an update this takes effect from the update *after* this
  one: an update runs the updater of the version being replaced.
- **A restart from Race Manager could hang for minutes.** When Race Manager
  restarts the server itself, it waits for the old server to exit. An old
  server still exiting after about a minute is now stopped hard, so the new
  one starts.
- **BeamMP warnings after a restart.** `File ... couldn't be accessed, so it
  was removed from plugin hot reload monitor` for `lastStop.json` and
  `relaunch.cmd` no longer appears. Race Manager now keeps those files instead
  of deleting them at startup, so BeamMP has nothing to warn about.

## 0.33.1 - Tires group, dropdowns, driver tire switch

#### Added

- **Drivers may switch tires off between sessions.** Under **Race → Tires**,
  **Drivers may switch off** lets each driver turn tire wear and warm-up off
  for their own car while no session or started practice is running, to test
  alone. Their switch is in the Race Entry row and on the driver bar. Every
  session and started practice still runs on race control's rules. Off as
  shipped.

#### Changed

- **Tires have their own group.** Race Rules has a **Tires** group under
  **Pits** with Tire wear, Tire warm-up, the pit tire times (**Pit tires**, a
  tire and a set) and Tire changes. It starts folded, so a league that does not
  use tires never has to scroll past them. **Pits** keeps the required stops,
  what drivers may pit for, the repair and fuel times, the wrong stall and the
  pit lane speed.
- **Dropdowns instead of rows of buttons.** Every pick-one setting is now a
  dropdown that shows only what is picked: Grid order, Next up, the heat Seed,
  Quali length, Race length, Reset mode, the checkpoint skip Penalty, Unserved
  and Serve in pits, Jump start, the Start in pits order, If missed, Tire
  changes, Caution, Extra joker, the Garage's Locks, and the Drag Format, Tree,
  Seed and Staging. Hover an option for what it does. A press anywhere else
  closes the menu.
- **One switch for an on/off.** Ready check and Joker on lap 1 are a single
  switch like the others, not an On and an Off button.

#### Fixed

- **Race Rules at a narrow panel.** A row that does not fit now breaks between
  its groups instead of squeezing them: labels and buttons such as `Lock
  strategy` no longer fold onto two lines, and the tire Rate and Grip boxes no
  longer overlap.

## 0.33.0 - Pit services, tire wear and warm-up

#### Added

- **Pit services: fuel, tires and repair.** Each driver picks what their next
  pit stop does: Fuel, Tires, Repair, any mix or none, from the Race Entry
  row, the driver bar or three new keys (PRM pit stop: fuel, tires, repair
  on/off). The stop holds for just that. Repair (`pitRepairSeconds`, 5 s) is
  BeamNG's reset, and so are Tires (`pitTireSeconds`, 1.5 s a tire) with tire
  wear off, so a stop pays for what the reset fixed: a reset on a damaged car
  pays the repair, a repair with a flat pays that tire. Fuel fills every tank in place for
  `pitFuelSeconds` (2 s) plus `pitFuelTankSeconds` (15 s) for a whole tank,
  prorated, so a nearly full tank is a short stop. All three are on to begin
  with, all four tires. The plan is read as the car stops, so a change on the
  way down the pit lane counts for that stop, and the PIT LANE notice at the
  entry says what the stop will do. Admins set the times under Race, Pits;
  they are kept in rulesets.
- **What drivers may pit for.** Admins turn Fuel, Tires and Repair on or off
  under **Drivers may pit for** (`pitAllowFuel`, `pitAllowTires`,
  `pitAllowRepair`, all on). A service that is off is not offered or done.
  With Repair off nothing at a stop resets the car, so damage and flats stay;
  with everything off a stop is a stop and go.
- **Lock strategy.** Admins can lock the pit strategy beside those switches
  (`pitLockPlan`, off): every stop then gets every allowed service, all four
  tires included, and drivers cannot change it.
- **Tire wear.** Off to begin with; admins switch it on under Race, Pits.
  Every driver's tires wear as they are worked (wheelspin, sliding, locking a
  wheel, hard cornering) and lose grip, down to **Worn grip** (85%) when worn
  out, at **Rate** (100%). It applies whenever it is on, in a session or not.
  The driver bar shows the tread left on each tire. Fresh tires at the start
  of each session, at a pit stop with Tires, and on a reset outside a session;
  in a session the wear stays through a reset or a vehicle reload. Each
  driver's game wears only their own car, so nothing about it crosses the
  network. Kept in rulesets (`tireWear`, `tireWearRate`, `tireWearGrip`).
- **Tire warm-up.** Off to begin with, its own switch under Race, Pits, with or
  without wear. Tires start cold with **Cold grip** (90%) and gain grip as they
  are driven up to working heat, fastest when sliding or spinning, slowly when
  rolling, and cool when not worked. The driver bar shows each tire's
  temperature. Fresh tires are cold. Kept in rulesets (`tireWarmup`,
  `tireWarmupRate`, `tireColdGrip`).
- **Tires (PRM), a fifth HUD app, optional.** For drivers who want more than
  the driver bar's readout: your car from above with a tire at each corner,
  filled with the tread left and outlined in its heat, with tread, temperature
  and grip beside each, and the tires your next pit stop changes boxed. Made to
  be read small. Shows while the server has tire wear or warm-up on. The
  welcome window lists it with the other apps.
- **Tire sets at a pit stop.** With tire wear on, a stop changes all four
  tires, a pair (fronts, rears, lefts, rights) or one tire, picked with a new
  button beside Tires or a new key (PRM pit stop: tire set), where the car
  stands and with no reset. All four take **s a set** (`pitTireSetSeconds`,
  6 s); fewer take the per-tire time. A flat still needs the reset, so it is
  changed too and charged a tire. Admins pick the smallest change allowed
  under **Tire changes**: whole set, pairs or single tires (`pitTireChange`).

#### Changed

- **Discord posts come from Phoenix Race Manager.** Results and test posts show
  the name Phoenix Race Manager and its logo, instead of the webhook's own name
  (a new Discord webhook is called "Captain Hook"). To keep the webhook's name
  and picture, set `"useWebhookName": true` in `Data/discord.json`.
- **A repair no longer refuels.** A stop's repair used to put the tanks back
  to the car's starting fuel. Now the car keeps the fuel it came in with
  unless the stop includes Fuel, which is on to begin with, so a stop that
  takes fuel is longer than the old flat 5 s. Tires are on to begin with too:
  with tire wear off they are a whole set at the set time (6 s), so turn
  Tires off under Drivers may pit for, or set the tire times to 0, to keep
  stops as short as before.
- **The stop says what it does:** `PIT STOP: REPAIR 5s + FUEL 9.5s` instead of
  `PIT STOP: 5s`.

## 0.32.2 - Auto practice

#### Added

- **Auto practice.** Between sessions every driver is timed on the server's
  loaded track without pressing Start Practice, from the first time they cross
  the line. It is solid, with no pit stops and nothing scored, and stops when
  a grid forms. Drivers can still pick any track open for practice. On by
  default; admins switch it at the bottom of the Practice panel. While it is
  on, the server loads the track it was on again after a restart or a map
  switch. See [Auto practice](docs/REFERENCE.md#auto-practice).

## 0.32.1 - Waving flag band, safety car catch distance

#### Changed

- **Flags no longer flash the whole HUD.** A flag used to cover the Race
  Manager panel and blink it twice a second, and the checkered flag hid the
  board and your lap time just as you crossed the line. Flags now come up as a
  band above the board, with a waving flag in the flag's colors (a real
  checkerboard for the checkered) and the instruction beside it. The board,
  the header and your lap time stay in view, and the band slides open and shut
  so the board eases down and back rather than jumping. A fastest lap and
  running out of resets use the same band, without the flag. The derby's
  **OUT OF BOUNDS** and **VEHICLE STOPPED** countdowns are the same band too (a
  red flag and an amber one), instead of blinking the whole panel for as long
  as a car is stuck.

#### Fixed

- **The safety car held the whole field at once.** A car counted as caught up within 50 m of the car ahead, and a close field already is, so every car was held as its place locked and nobody closed up. It is 20 m now, and set in Race settings beside the **Safety car** switch (10 to 200 m). The `config.json` key is `cautionCatchGap`: a server that wrote the old `cautionPackGap` of 50 drops it and takes the new default.
- **Safety car with no saved layout.** It has no route to measure the gaps along, so every locked car is held; race control is now told so instead of the switch seeming to do nothing.

## 0.32.0 - Pit lane limiter, green-white-checkered, folding rules

#### Added

- **Green-white-checkered.** A **Green-white-checkered** setting in Race
  settings takes a number of attempts (off as shipped). A race that would end
  under caution goes on: after the restart, one green lap, the white flag, the
  checkered. A caution before the white is another attempt; once they are used
  up the race can end under caution. A caution after the white still ends the
  race. While on it replaces **No caution finish**. See
  [Green-white-checkered](docs/REFERENCE.md#green-white-checkered).
- **Pit lane speed limit, enforced.** A **Pit lane speed** setting in Race
  settings (40 MPH, typed in your own units) holds every car to it from the
  **Pit In** gate to the **Pit Out** gate. Each driver's game switches on the
  car's own speed limiter, the one BeamNG v0.40 builds into its vehicle
  controller: the throttle is cut at the speed whatever the driver presses. It
  never brakes, so a car arriving fast coasts down to it and is told **SLOW
  DOWN** until it does. A layout without both gates uses a radius round the
  stalls instead (15 m, set beside the speed). Off as shipped: switch on
  **Limiter**. See
  [Pit lane speed limit](docs/REFERENCE.md#pit-lane-speed-limit).
- **The limiter survives resets.** A pit stop's repair, a stop serving penalty
  seconds or a black flag, and a driver's own reset all reload the car and take
  its limiter off. It is put back on the next frame, and every quarter second
  while the car is held. A field gridded in the stalls starts limited.
- **Caution limiter.** The caution speed is now held by the same limiter, not
  only warned: on the pace lap, and under a caution once a car's place locks,
  off at the green. In the pit lane under a caution, the lower speed holds.
  **Caution limiter** in Race settings (on as shipped) switches it back to a
  warning only.
- **Safety car.** Under a caution only the leader is held to the caution
  speed at first, so the pack can close up, and each car is held once it has
  caught the car ahead (within 50 m along the route). A car still catching up
  is not warned or limited and is told **SAFETY CAR · CATCH UP TO THE CAR
  AHEAD**, then **CAUGHT UP** as it is held. A car that drops 150 m back (a pit
  stop, a spin) is let go to close up again, and if the leader pits, the car
  that goes by paces the field. Off as shipped: **Safety car** in Race
  settings, which needs the caution speed warning on. See
  [Caution speed](docs/REFERENCE.md#caution-speed).
- **PIT LIMITER · 40 MPH** on the driver bar while a limiter holds the car, and
  *PIT LANE* / *PIT EXIT* notices on the way in and out. A car with no limiter
  (a mod car with its own controller, or a game older than v0.40) is told to
  hold the speed itself and is warned as before.
- `config.json` keys `cautionSpeedLimiter`, `cautionSpeedLeader`, `pitSpeed`,
  `pitSpeedUnit`, `pitSpeedLimiter` and `pitLaneRadius`, kept in
  `Data/rules.json` and rulesets, and `cautionPackGap` (the safety car's gap in
  metres, 50).

#### Changed

- **Race rules fold into groups, and the Race menu is one tab.** Qualifying
  and Grid and heats are no longer tabs behind a **Race ▾** dropdown: **Race**
  opens every rule on one page, which is what a ruleset saves. The rules sit
  under eight headings that open and close, in the order of a race night:
  **Qualifying**, **Grid and heats**, **Distance**, **Resets and penalties**,
  **Start**, **Pits**, **Cautions and flags** and **Joker lap**. A closed
  group sums itself up in one line (*Freeze at the call · held at 40 MPH ·
  blue flags*), and still says so when something in it needs you: heats not
  drawn, no start positions placed, required pit stops on a layout with no
  stalls. Rulesets stay at the top, always open. **Pit lane speed** moved into
  Pits.
- **The Admin tab folds the same way**: **Access**, **Map**, **Online and
  updates**, **Results and Discord** and **Drivers**. A closed group still
  shows what needs you: a map vote running, a build mismatch, an update ready
  to install, a Discord post that failed. **Log out** moved to the top, and
  **Build** sits with Updates.
- Which groups are open is remembered. Grid and heats (its **Next up** is
  touched between races), Distance and Drivers are open the first time.
- **Recorded maps are drawn round.** A recorded route was drawn as the long
  straight pieces it is thinned to, with an angle at every corner. Each corner
  is now rounded over up to 10 m either side, on the Track Map, the broadcast
  map and the Track tab's preview. Straights stay straight.

#### Fixed

- **No checkered flag on a caution lap that will not count.** With **No caution
  finish** on, the leader was shown the checkered flag at the line on every lap
  under caution near the end. The white and checkered are now held while the
  crossing cannot end the race.
- **A restart no longer ends the race at the green.** When the green fell on
  the run to the line, the leader's crossing counted as a green lap, so a race
  in its last laps under **No caution finish** ended right at the restart. That
  crossing is a lap under caution, as it already was when the green fell at the
  line.
- **Freeze at the call: the lap a caution is called on is not a lap under it**
  for **No caution finish**, as the docs said. A caution frozen on the last lap
  no longer extends the race.
- **The start/finish tick sits on the gate.** On a recorded map it is drawn at
  the gate's own angle, where the lap crosses the gate. It was squared to the
  short piece joining the lap's two ends, which ran across the road, so the
  tick lay along the track.
- **No step in the lap at the line.** A recorded lap starts and ends just past
  the start/finish gate, a few meters apart across the road. The two ends are
  now eased together over 30 m. Maps recorded before are drawn joined too; the
  Track tab's preview shows the join once the lap is recorded again.
- **A joker switched off is not on the Track Map** or the broadcast map. It
  comes back when the joker is switched on.

## 0.31.2 - Laps back taken at the tail

#### Added

- **Out of position, told and shown.** A driver awarded laps back is told the
  place they restart in and the car to drop behind (a notice, and a HUD line
  until they are there), then **IN POSITION** when the laps count. The app's
  board marks them **out of position** or **in position**, the broadcast overlay
  shows `OUT OF POS` (feed fields `lapsOwed` and `outOfPosition`), and calling
  the restart tells race control who is still not there.
- **Laps back and the free pass are awarded by the restart call** at the latest,
  not at the green, so a lapped car always has the run to the green to get to the
  tail.

#### Fixed

- **A car given laps back jumped up the order at the green.** Laps back and the
  free pass credited the laps at once, wherever the car was on the road, and the
  board held it at the tail only until the green. Then the board went back to the
  road, and a lapped car that had been right behind the leader, or just ahead of
  it, restarted in the lead. The laps are now **awarded** at once and
  **credited** only where the car restarts: behind every car ahead of it on the
  frozen board. Not there when the green falls, they are not credited, so the
  board at the green is right either way. Nobody is moved by the server.
  [Taken at the tail](docs/REFERENCE.md#taken-at-the-tail).

## 0.31.1 - No caution finish, quieter blue flags, driver colors

#### Added

- **Blue flags switch.** **Blue flags** in Race settings, and on the race
  control page, turns them off for the whole field at any time, mid-race
  included. `blueFlags` in `config.json` sets the default (on). See
  [The blue flag](docs/REFERENCE.md#the-blue-flag).
- **No finish under caution.** **No caution finish** in Race settings takes a
  number of laps: a lap the leader completes under caution within the last that
  many does not count, and the race goes a lap further for each, so it always
  ends green. Off as shipped (`cautionLastLaps` in `config.json`). See
  [No finish under caution](docs/REFERENCE.md#no-finish-under-caution).
- **+1 lap / −1 lap.** While a lap race runs, an admin adds laps to it or takes
  them off, beside the caution buttons and on the race control page. Never
  below the lap the leader is on, and not once the checkered flag is out.
- **A color for each driver, no team needed.** On the Teams tab every driver
  row has a color swatch: pick from the palette or type a hex value, and that
  driver is in it on every streamer's overlay and on the Track Map, over their
  team's color. **Team color** goes back to the team's. The feed carries it as
  `color` on driver, grid and camera rows. See
  [Teams and car numbers](docs/REFERENCE.md#teams-and-car-numbers).

#### Changed

- **Blue flags are quieter.** A backmarker dicing with a faster car got a
  flash, a HUD line and a light every time the two swapped places. The notice
  now comes at most once every 30 seconds (the flag itself still shows while it
  is out), a flag that went down rests 8 seconds before it can be lit again
  (`blueFlagRearm` in `config.json`), and the "backmarker ahead" heads-up stays
  in the app instead of the HUD.

#### Fixed

- **Track map extras no longer trail off the track.** The pit lane, joker and
  branches were drawn from the checkpoint before them to the one after, so the
  run to and from them showed as a second line beside the lap that stopped
  mid-straight. Each is now drawn only where it leaves the lap and starts and
  ends on it, maps recorded before included. A pit lane not recorded yet is
  sketched from its entry to its exit instead of zigzagging through the stalls.

## 0.31.0 - Track map, caution speed, account sign-in

#### Added

- **Track Map (PRM).** An optional fourth app: the loaded track from above, north
  up, with every car on it, your own in orange and the others in their team
  colors with their place. It costs nothing while it is closed, and the
  welcome window on joining lists it with the other apps. See
  [Track Map (PRM)](docs/REFERENCE.md#track-map-prm).
- **Record Map.** On the Track tab, an admin drives the loaded layout's lap,
  pit lane, joker and branches, in any order, and each becomes part of its map
  the moment it is finished: kept with the layout and sent to everyone at once
  without touching anyone's lap. Drive a route again to redo it, alone if you
  like. Until a route is recorded, the map sketches it from its gates. Cars
  within 20 m of a line are drawn on it. Shared layout files carry the map with
  them.
- **A track map on the broadcast feed.** `?view=map` on the overlay, and for your
  own graphics `/track.json`, `/cars.json` and `/stream?map=1` (events `track`
  and `cars`, five times a second while a map is open). See
  [the track map](docs/REFERENCE.md#the-track-map).
- **Caution speed.** A **Caution speed** setting in Race settings (50 MPH as
  shipped) replaces the pace lap's fixed 50 MPH. Type it in your own units:
  the box follows BeamNG's Units option, and every driver sees it in theirs
  with the other beside it, `50 MPH (80 KM/H)` or `80 KM/H (50 MPH)`.
- **SLOW DOWN warning.** On the pace lap, and under a caution once a car's own
  place has locked, a car over the caution speed is told to slow down: a badge
  on the driver bar with its speed, a blinking light on Race Lights (PRM) and
  the HUD line. Under Race back to the line that is the leader first and each
  car at its own crossing; frozen at the call, the whole field at once. A
  warning only: nothing slows the car. **Warn** switches it off. See
  [Caution speed](docs/REFERENCE.md#caution-speed).
- **Signed in by BeamMP account.** `admins` and `moderators` in `config.json`
  list BeamMP account names or ids that are signed in on join with no password.
  Guests never match. An edit counts from the next join. Turning the moderator
  login off signs every moderator out and asks whether to delete the listed
  names too. See
  [Signed in by BeamMP account](docs/REFERENCE.md#signed-in-by-beammp-account).
- **More on the race control page.** The steward strip (black flag, clear,
  disqualify), Place, Add and Remove for each driver, passes under caution, the
  caution rules, and between sessions the track, race length, qualifying, grid
  order and pinned slots, heats, ready check, pace lap and black flag rule. See
  [Race control page](docs/REFERENCE.md#race-control-page).

#### Changed

- **A car still racing back is told to race back.** Once the leader made a
  caution official, every car was told places were frozen, including the ones
  still on their way to the line. Until its own crossing a car now keeps the
  race back badge, light and HUD line, and gets a **PLACE LOCKED** notice when
  it crosses.
- **A password login puts you on the list.** Logging in with the admin or
  moderator password from a BeamMP account adds your account name to `admins`
  or `moderators` in `config.json`, so you are signed in on join from then on.
  Guests are never added. Changing a password takes nobody off the lists.
- **Admins & moderators on the Admin tab.** A full admin adds a BeamMP account
  name or id as an admin or moderator, moves it between the two, or takes it
  off, without editing `config.json`. Whoever is connected on that account
  changes tier at once.
- **Logged-in players are not placeholders.** A player signed in to BeamMP
  with no display name was listed as "(placeholder)" and counted as unassigned
  on the Cup tab, though their BeamMP name is their own and their entry follows
  their account. Only guests are marked now. Assigning a logged-in player to a
  named driver still merges their points.

## 0.30.4 - Free starts, joker on lap 1

#### Added

- **Free starts and jump starts.** **Free start** under Race Rules lets the
  grid go at the first countdown number instead of at the green, so drivers
  hold the car on the brakes and launches differ. Rolling more than a meter
  forward before GO is a jump start: **Time** (5 s on the race time as shipped)
  or **Double joker** (the joker owed twice, the seconds where there is no
  joker lap or too few laps for two). See
  [Free starts and jump starts](docs/REFERENCE.md#free-starts-and-jump-starts).
- **Joker on lap 1.** Under the Joker lap switch, **Open** lets the joker be
  taken on racing lap 1. The pace lap stays closed. See
  [Rallycross joker laps](docs/REFERENCE.md#rallycross-joker-laps).

#### Changed

- **Back on the throttle pauses a lift** instead of restarting it from the top.
  Off the throttle again, it carries on from where it stopped.

## 0.30.3 - Banner keys, saved looks, extra joker

#### Added

- **Banner keys.** Bind **PRM banner: next page**, **previous page** and
  **page 1** to **page 8** in the game's Controls (Gameplay) to turn every
  overlay banner the feed serves, each through its own pages. The page landed
  on stays up a whole cycle. See [the banner](docs/REFERENCE.md#the-banner).
- **Saved looks on the server.** The style editor's new **Saved looks** card
  keeps overlay looks on the race server by name (Formula, Rallycross...), for
  every streamer on it. Anyone loads one into their editor; saving takes an
  admin or moderator login in the game, deleting the admin login. See
  [Saved looks on the server](docs/REFERENCE.md#saved-looks-on-the-server).
- **A second joker run is penalised.** **Extra joker** under the Joker lap
  switch: **Time** (30 s on the race time per extra run as shipped, 0 for none)
  or **Disqualify** at the flag. The driver is warned at the joker's first gate.
  A second run used to be ignored. See
  [Rallycross joker laps](docs/REFERENCE.md#rallycross-joker-laps).

## 0.30.2 - Assigned pit stalls, grid on the ground

#### Added

- **Assigned pit stalls.** Give each driver a pit stall, or a team one its
  drivers share, on the **Teams** panel; a driver's own wins over the team's.
  A stop in your own stall, or one nobody has, is the usual 5 seconds. A
  driver with a stall who stops in another driver's is held **5 seconds
  longer** (**Wrong stall** in the Race settings, 0 to turn it off), in the race
  and in qualifying. Drivers are told their stall at the green, the stop bar
  points at it, and each assigned stall is labeled on track (`PIT 3 (YOURS)`,
  `PIT 2: #12`, `PIT 4: PHX`). See
  [Assigned pit stalls](docs/REFERENCE.md#assigned-pit-stalls).
- **Start in pits: Grid order or Assigned.** Beside each **Start in pits**
  switch: stall 1 is pole as before, or each car lines up in its own assigned
  stall (the first free one for a car with none). The assigned stalls stand for
  the race either way. See
  [Starting from the pit stalls](docs/REFERENCE.md#starting-from-the-pit-stalls).

#### Changed

- **Up and Down move 0.1 m, and go faster when held.** The Place mode arrows
  and shift+scroll move gates, props and grid slots 0.1 m a click or notch (a
  gate's arrow was 2 m). Hold an arrow and it keeps going, faster the longer
  you hold it.

#### Fixed

- **Start positions floated, and dropped cars hard enough to damage them.**
  Every grid slot sat at least half a meter over the ground and Down would not
  take it lower. Slots now sit on the road, and a car is placed by its own
  size, its lowest point 0.1 m over the slot. Down lands a floating slot on the
  ground, then lowers it up to 1 m under, for a kerb or cone under a corner.
  Grids saved before this still put cars on the ground. Generating a grid still
  keeps every corner of every slot out of the map. See
  [Building the grid](docs/REFERENCE.md#building-the-grid).

## 0.30.1 - Banner ticker and tower columns

#### Added

- **Choose what the broadcast banner shows, and let it turn like a ticker.**
  `?view=banner` can show any of twenty-two items in the order you name them:
  session, track, lap, laps to go, clock, time left, countdown, fastest lap,
  leader, the leader's margin, the running order, the driver on camera, heat,
  field size, jokers taken (`5/8`), pit stops (or, with stops required, how
  many cars have made them all), what just happened, your title, logo, flag
  and sponsor. A `|` starts a new page, and the banner turns through its pages
  every few seconds; the running order steps through the field five drivers at
  a time, each with the tower's badges (fastest lap, joker, pit, penalty). Set it in
  the style editor's new **Banner** card (click the items, preview live), or per
  browser source with `&show=`, `&cycle=` and `&per=`. The Feed panel has a
  ready-made **banner ticker** link. As shipped, the banner looks as it did. See
  [The banner](docs/REFERENCE.md#the-banner).

- **Choose the overlay tower's columns.** Right of each driver's name, any of:
  gap, interval to the car ahead, last lap, best lap, the driver's lap, places
  gained, laps led, pit stops, the joker lap, resets, status, team, class and
  the badges, in the order you name them. Their names show above them, and
  every column lines up down the tower. Set it in the style editor's new
  **Tower columns** card, or per browser source with `&cols=`, for example
  `?view=tower&cols=gap,last,best,pits,badges`. As shipped, the tower looks as
  it did. See [Tower columns](docs/REFERENCE.md#tower-columns).
- **Mandatory pit stops on the broadcast.** With stops required, every car on
  the overlay's tower carries `PIT 1/2`, outlined until all its stops are made,
  as in the timing table. The feed has the number required
  (`pitStopsRequired`) and each car's counted stops (`pitStopsCounted`,
  `pitStopsText`). See [The data](docs/REFERENCE.md#the-data).

#### Changed

- **A missed pit stop's penalty adds to the checkpoint penalties.** The race
  time already counted both, but each place showed them apart. Now the driver
  is told the total at the flag, the timing table has one penalty badge with
  the total (hover it for each part), the results file and the Discord post say
  `(+35.0s pen incl. 30.0s pit)`, and the broadcast feed's `penalty` (and the
  overlay's badge) includes the pit stop seconds. See
  [Mandatory pit stops](docs/REFERENCE.md#mandatory-pit-stops).

#### Fixed

- **Spectators saw ghosted cars see-through.** Spectating open practice, every
  driver practising ghosted drove past translucent, and so did any car ghosted
  after a reset, in ghost qualifying or after the flag. While you spectate, are
  out of the race, sit out a session or have no car, ghosts are now drawn solid
  on your screen. They are still ghosts in the physics, and fade again as soon
  as you are back in the field. See
  [Broadcast board](docs/REFERENCE.md#broadcast-board-spectators).

## 0.30.0 - Black flags, pit stops and rulesets

#### Added

- **Lift meter in Race Lights.** While a lift is owed, the lamps fill green as it
  is served and the caption says how much is left and how long you have to
  serve it (`LIFT 1.8s · 22s`), when the throttle is back on, and when it is
  paused. The HUD line gives the time left too. See
  [Race Lights (PRM)](docs/REFERENCE.md#race-lights-prm).
- **Black flags.** A black flag is served by stopping in a pit stall for the
  usual stop plus its seconds (10 by default) within its laps (3), or the driver
  is disqualified. Still open at the flag, the stop goes on the race time. A
  lift not served in its window can be a black flag instead of seconds
  (**Unserved**). Needs a layout with pit stalls. See
  [Black flags](docs/REFERENCE.md#black-flags).
- **Race control.** Admins and moderators can black flag a driver, withdraw it,
  or disqualify a driver from the race, with an optional reason that goes to the
  field and into the results file's new race control block. See
  [Race control](docs/REFERENCE.md#race-control).

- **Mandatory pit stops.** **Pit stops** in the Race settings requires every
  driver to make that many stops, and only one counts per lap. A driver who
  takes the flag short is disqualified, or, with **If missed: Time**, gets the
  seconds you set (30 by default) per missing stop on their race time. Drivers
  are told the rule at GO and after every stop, the timing table shows
  `PIT 1/2`, and the results file has a Pits column. It needs pit stalls on the
  layout, as Required serving does. The defaults are `pitStopsRequired`,
  `pitStopMissed` and `pitStopPenaltySeconds` in `config.json`. See
  [Mandatory pit stops](docs/REFERENCE.md#mandatory-pit-stops).

- **Qualifying and the race can start from the pit stalls.** **Start in pits**
  in the Qualifying settings and again in the Race settings, each its own
  switch, so qualifying can line up in the pits and the race on the grid.
  Stall 1 is pole. The first lap is an untimed out lap: extra in qualifying,
  lap 1 in a race. A car standing in its stall at the green is not making a pit
  stop. Every car is sent to the same first checkpoint (CP 1, or **Pit start**
  in the editor's Stalls tab), and the field only lines up in the stalls when
  no gate of that checkpoint runs between two stalls in use, so nobody starts
  past it and drives an extra lap. Otherwise, or with fewer stalls than
  drivers, the session uses the grid and chat says why. The Stalls tab warns
  about such a gate while you build the layout. See
  [Starting from the pit stalls](docs/REFERENCE.md#starting-from-the-pit-stalls).

- **Not in the field**, for admins, under Race Entry: everyone the board leaves
  out. **Place** puts a left-off driver who now has a car on the back of the
  grid. **Add** puts a driver in with or without a car until they leave the
  server, and **Remove** takes that back. An added driver is tagged **ADDED**
  in the driver table.

- **Rulesets.** Save every rule in the Race, Quali and Grid tabs under a name
  and load it back in one click between sessions: a sprint, a heat night, an
  endurance. **Server defaults** puts `config.json`'s rules back, and the set
  the rules in force match is ticked. Deleting one is admin only. See
  [Rulesets](docs/REFERENCE.md#rulesets).

#### Fixed

- **Pit stalls vanished at a checkpoint in the pits.** With a Pit In gate
  placed, the stalls showed once you crossed it and went again at Pit Out or at
  the next checkpoint you cleared, so a driver who missed Pit Out did not keep
  them all race. A checkpoint inside the pit lane (a branch gate through the
  pits, or a start/finish line that spans them) counted as leaving, and the
  stalls disappeared on the way to one. Stalls are now drawn whenever you are
  within 200 m of them, whatever you have crossed, and not drawn at all from
  farther away. See [Pit stalls](docs/REFERENCE.md#pit-stalls).

- **Switching map reset the race rules.** A map switch that restarts the
  server (any map it did not have loaded), a crash or a restart by hand put
  every rule in the Race, Quali and Grid tabs back to `config.json`. They are
  kept in `Data/rules.json` now and come back as they were. A rule you change
  in `config.json` itself still wins at the next start. The heat draw, custom
  grid slots and a joker lap with no track loaded do not come back, since what
  they need left with the restart. See [Rulesets](docs/REFERENCE.md#rulesets).

#### Changed

- **Pit In and Pit Out are signs only.** They no longer show or hide the
  stalls. Pit In keeps its big P and is drawn all race; PIT OUT is drawn within
  200 m, like the stalls. Layouts that have them keep them, and layouts without
  them lose nothing.

- **Hide the Pit In sign and the joker gate too.** The pillar button beside
  🔊 now opens a small menu with three ticks: **Checkpoints**, **Pit lane**
  (the Pit In sign) and **Joker gate**. Each is on your screen only and
  remembered; a choice to hide pillars from before carries over. The pit
  stalls and PIT OUT still show whenever your car is near them, so you can
  always find your stop. Hidden gates still count: laps, pit stops and the
  joker work as before. See
  [Seeing the checkpoints](docs/REFERENCE.md#seeing-the-checkpoints).

- **No car, no grid.** A player with no car spawned is no longer put in the
  field. When a grid forms (race or qualifying), a heat draw is made, a derby
  forms up or a drag ladder is drawn, they are left off, told why, and the
  admins are told who. Spawning a car afterwards **does not** put them in: a
  **JOIN** banner appears instead, which starts them from the back of the grid.
  A player who never joins is on no board: not the driver tables, the
  broadcast board, the overlay feed or the results file. Walking (BeamMP's
  unicycle) is not a car. Deleting and respawning your car on the grid keeps
  your slot. See
  [No car, no grid](docs/REFERENCE.md#no-car-no-grid).

## 0.29.1 - Layouts folder path

#### Fixed

- **Folder in Track Layouts could seem to do nothing.** On some PCs BeamNG
  opens no window and shows no error. Folder now also shows where the folder
  is on your PC and copies that path, so you can paste it into File Explorer
  when no window opens. See
  [Sharing layouts as files](docs/REFERENCE.md#sharing-layouts-as-files).

## 0.29.0 - Stock tracks and layout files

#### Added

- **Share layouts as files.** **Export…** in the Track Layouts panel writes
  the layouts you tick (or **All** of them) to one file per map,
  `<map>.prm.json`, with their grids, pit lanes, branch gates, markers, props
  and sectors, and opens the folder. On another server, put the file in the
  folder (**Folder**) and press **Import All**, or **Import** one. It goes
  through BeamMP's own connection, so a rented host works too. **Nothing is
  ever overwritten**, in a file or on a server: an identical layout is
  skipped, and a different one whose name is taken is added as "Name (2)". See
  [Sharing layouts as files](docs/REFERENCE.md#sharing-layouts-as-files).
- **BeamNG's own races as a starting point.** The same picker lists the time
  trials, AI races and rally stages BeamNG ships for the map you are on (222
  across the stock maps). **Open** puts one in your editor only, with its
  gates, its pole and the layout name filled in. Check it, build the grid,
  and **Save As New**. The tracks are read from your own game rather than
  shipped with the mod, and a mod map that ships its own races in BeamNG's
  format is listed too. See
  [Opening BeamNG's own races](docs/REFERENCE.md#opening-beamngs-own-races-stock-tracks).

## 0.28.4 - Spectators see the race

#### Fixed

- **Spectating, every car was a ghost.** Sitting a session out (Spectate,
  waiting for your heat, or joining mid-race) made every other car a ghost on
  your screen: translucent, passing through each other, no contact and no
  damage. Now only your own car is a ghost. You see it normally, everyone else
  sees it translucent, and nobody can touch it. The race is solid on your
  screen, so crashes and damage show. See
  [Broadcast board (spectators)](docs/REFERENCE.md#broadcast-board-spectators).
- **A grid forming took the camera off a spectator.** With a car parked
  somewhere, forming the grid put your camera back in it, whoever you were
  watching. It stays where it is now. A driver placed on a slot is still put in
  their own car.
- **Leaving a server while spectating left a ghost behind.** The spectator flag
  outlived the server and ghosted cars again after you left. It is cleared when
  you leave.
- **The race's rules reached drivers who were not in it.** Sitting a session
  out, your own client still timed your laps, counted your resets against the
  race allowance (and killed the reset key once it ran out), undid your
  recovery teleports, blocked the teleport keys, ran the radar, and froze and
  repaired your car if you parked in a pit stall. The server already ignored
  all of it. None of it applies to you now until you are back in the field.

#### Changed

- **The repository is now Phoenix-Race-Manager-for-BeamMP.** In-game updates
  look for releases there, and a `config.json` that names the old
  `Phoenix-Race-Manager-for-BeamNG` is updated to the new name when the server
  starts. A fork's own `updateRepo` is kept. Links in the README, the reference
  and the website point at the new name.
- **A client with no car of its own stops searching for one every frame.** A
  spectator without a car walked every vehicle in the world sixty times a
  second looking for theirs. "None" is now remembered for a quarter of a
  second, and any spawn or car switch looks again at once.
- **The test suite runs in about a minute, down from four.** `scope_test` was
  most of it: it matched a pattern per declared name per line, and re-scanned
  the whole extension for every name a module declared. It indexes each file
  once now and finds the same things (checked against the old scanner on every
  file), plus a self-test for the orphan check. `stress_test`'s JSON decoder
  reads strings a run at a time instead of a character at a time.

## 0.28.3 - Race control, pit penalties and the pillar switch

#### Added

- **Hide the checkpoint pillars for yourself.** A pillar button beside 🔊, on
  the menu bar and on the driver bar, turns the checkpoint poles off on your
  screen only, and is remembered. Gates still have to be driven through and
  still count; the joker gate, the pit lane and direction markers stay. See
  [Seeing the checkpoints](docs/REFERENCE.md#seeing-the-checkpoints).
- **Serve track-cut penalties in the pits.** A new **Serve in pits** rule beside
  the checkpoint-skip settings. **Optional**: a driver who owes penalty seconds
  and stops in a pit stall is held that much longer and the seconds come off.
  **Required**: they must do it within the laps you set, or they are
  disqualified at the flag. Off as shipped, and Required runs as Optional on a
  layout with no stalls. See
  [Serving penalty seconds in the pits](docs/REFERENCE.md#serving-penalty-seconds-in-the-pits).
- **Race control on a second screen or a phone.** Admins can turn on a race
  control page in the Feed panel: start, flags, caution, restart and end, the
  field with a button to put your camera on any driver, in a browser on this PC
  or on a phone on your network. It runs through your own game's login, has its
  own key, and is off as shipped. See
  [Race control page](docs/REFERENCE.md#race-control-page).

## 0.28.2 - The style editor link

#### Fixed

- **The style editor button did nothing.** BeamNG only opens websites it knows
  and refuses a page on your own PC, so **Open style editor** never reached
  your browser. It is now **Copy editor link**: it copies the editor's link,
  the panel says "Copied", and you paste it into your browser's address bar. If
  the copy fails, the panel shows the link to copy by hand.

## 0.28.1 - Broadcast feed: who the camera is on

#### Added

- **The broadcast feed says who the camera is on.** A new `camera` in the feed
  names the driver your camera is on, with their place, class, number and team,
  and their row in `drivers` has `onCamera: true`. `/camera.json` has it alone,
  for an "on board" title in vMix or OBS. It follows a camera move within a
  fifth of a second and is `null` in free camera or on a car not in the field.
  It is the camera of the PC serving the feed, so run the feed on the PC that
  films. See [The data](docs/REFERENCE.md#the-data).

## 0.28.0 - Hosted servers, and broadcast styling

#### Added

- **Style the broadcast overlay: colors, logos, fonts and words.** **Open style
  editor** on the Feed panel opens a page in your browser with every setting
  and a live preview of the five views, on a sample race or the session itself.
  Six presets to start from; panel colors and opacity, corner rounding, row
  height, font (yours too), weight and capitals; the color bar by team or
  class, name formats (full, last, three-letter code, initial and last), car
  number chips; the league's logo, a title and a sponsor; every word the
  overlay shows. Save, and every open overlay changes within a second, in OBS
  too, with no refresh. Logos and fonts are uploaded from the page into your
  user folder. Export and Import share a look between streamers. Saving takes a
  key that only the Feed panel's link carries, so nothing else can change what
  your stream shows. A Stream Deck or Companion can change a color too. See
  [Styling the overlay](docs/REFERENCE.md#styling-the-overlay).
- **Teams and car numbers.** A new **Teams** item for admins: the league's
  teams (name, short code, color, logo link) and each driver's team and car
  number, kept on the server for everyone. The overlay colors a driver's bar and
  number chip in their team color and puts the team's logo by their name, and
  the feed carries `number`, `team`, `teamName`, `teamShort`, `teamColor` and
  `teamLogo` on every driver and grid row, plus the team list
  (`/teams.json`). See [Teams and car numbers](docs/REFERENCE.md#teams-and-car-numbers).
- **A sample race for the overlay.** `&demo=1` on an overlay link shows eight
  cars racing in two classes, so a scene can be set up in OBS with no session
  running.

- **Map switches with no restart.** A map that is already loaded (a stock level,
  or a map zip that was in `Resources/Client` when the server started) now
  switches without restarting the server: after the countdown the server's map
  is set, everyone is disconnected and rejoins straight onto it, and the old
  map's track, grid and derby arena are cleared. The map menus mark these **no
  restart**. Any other map still moves in from `custom_maps` and restarts the
  server. Needs BeamMP-Server 3.6 or newer, and a host can turn it off
  (`BEAMMP_PROVIDER_DISABLE_MP_SET`); the Map row then says every switch
  restarts. See [Switching maps](docs/REFERENCE.md#switching-maps).
- **Install from this PC.** An update for any server, rented ones included: put
  the release zip from the release page in the folder the **Updates** row opens,
  press **Send to server**, and your game sends it over BeamMP's own connection.
  The server checks it as it checks a download, shows its SHA-256 to compare
  with the release page, and installs it and restarts when you press **Install
  and restart**. The server never goes online, so it works with online features
  off. Admin password only. See [Installing from your
  PC](docs/REFERENCE.md#installing-from-your-pc).
- **Game panels keep the map you chose.** A Pterodactyl or Pelican panel writes
  its own **Map** setting at every start, so a switch that restarted the server
  could come back on the old map. The map chosen in game is now remembered and
  set again at the next start, as long as the panel's setting is still the one
  the server had; change it in the panel and that wins. The Map row says when
  this happened. See [How the server restarts](docs/REFERENCE.md#how-the-server-restarts).
- **A game panel's restart, reported.** After a switch or an update that
  restarted the server, the Map row says how long it was down, and if the panel
  did not start it again by itself, says to start it from the panel. The kick
  message says the same. A switch or an update right after the server started
  waits until it has run 75 seconds, because a panel does not restart a server
  that stopped again within a minute.

#### Fixed

- **The Feed panel's port box could show empty.** It is a text box now, and
  takes the same ports.
- **Uploading plugin files to a running server doubled the race clock.** BeamMP
  reloads a changed plugin file at once and runs its start-up again, and the
  race timer was started a second time beside the first: every clock in a race
  ran at double speed. The timer is now stopped before it is started, and the
  console says the files changed and asks for a restart when the version did.

#### Changed

- **Online features can be turned off during an upload.** Only a check or a
  download from GitHub, which use the network, hold it on now.

## 0.27.0 - Broadcast feed

#### Added

- **Broadcast feed: live race data for your stream's overlay.** **Feed** on the
  menu bar serves the race from your own game to overlay software on your PC
  (OBS, vMix, a page of your own): the running order, the starting grid, laps
  and last laps, best laps, gaps and intervals, who has taken the joker and
  when, pit stops, flags, the caution and the countdown. It comes as one JSON
  document (`/live.json`), the same pushed as it changes (`/stream`,
  Server-Sent Events), and lists for tools that want them (`/drivers.json`,
  `/grid.json`, `/session.json`, `/events.json`). Every value has a ready
  formatted text version, so a vMix title binds it with no scripting. An event
  list says what just happened (a lap and its time, the joker, a pit stop, a
  new leader, the fastest lap, a flag, a finish), each with a sequence number.
  **It works on a rented server**: nothing runs on the server for it. Every
  game already receives the race over BeamMP's own connection, and yours serves
  that copy on `http://127.0.0.1:8128`, so the server opens no port and never
  goes online. Off until you turn it on; the port is yours to change, and
  **Allow** lets a second streaming PC on your network read it. Nothing only an
  admin's game receives is ever in it. See
  [Broadcast feed](docs/REFERENCE.md#broadcast-feed).
- **A ready-made overlay.** `/overlay` on the same feed, for an OBS Browser
  Source: the running order with badges for the fastest lap, the joker and pit
  stops (`?view=tower`), the starting grid (`?view=grid`), a one-line banner
  with the flag, lap and clock (`?view=banner`), the classification
  (`?view=results`) and a ticker of what just happened (`?view=ticker`).
  Transparent, scalable, one class at a time if you want, and it reconnects on
  its own. See [The overlay](docs/REFERENCE.md#the-overlay).

#### Changed

- **Each driver row now carries the last lap and pit stops.** `lastLap` (the
  lap just completed, to the millisecond, or none when it set no time: a race's
  standing-start lap, a cut lap), `lastLapOn` (the crossing it was) and
  `pitStops` ride the state broadcast for every client, for the feed. Zero pit
  stops go out as nothing, like the other tallies.

## 0.26.0 - Laps back, and online features from the Admin tab

#### Added

- **Laps back.** A new caution rule in Race settings, beside the free pass and
  off unless you turn it on. Under a caution, **every** lapped car takes **all**
  of its laps back and restarts at the tail of the lead lap: a car two laps down
  gets two. The lapped cars keep the order they locked in among themselves, so
  the rule changes which lap they are on, never who is ahead of whom. It covers
  the free pass, so with both on only laps back runs. The field is told who got
  how many, credited cars are never reported for passing under caution on their
  way to the tail, and the results file lists every lap handed back (free pass
  included), so a lead-lap finish that was not all driven says so. Set the
  server default with `"lapsBack": true` in `config.json`. See
  [Laps back](docs/REFERENCE.md#laps-back).
- **Online features on the Admin tab.** `onlineFeatures` (update checks,
  **Update and restart** and Discord posts) can now be turned on and off from
  the **Online features** row, not only in `config.json`. It is still off as
  shipped. Changing it needs the admin password, turning it on asks first and
  says why (some game hosts cut a server off the internet when it goes online by
  itself), and turning it on reaches nothing by itself. It is saved to
  `config.json`. See [Online features](docs/REFERENCE.md#online-features).

#### Fixed

- **The free pass was lost when the lapped car closed the field.** Racing back
  to the line, the free pass is handed out as the last car locks, and that is
  usually the lapped car itself. Its own crossing then set its lap from the lap
  it had just completed, which threw the credit away: the driver was told FREE
  PASS and stayed a lap down. The crossing now counts on from the credited lap,
  and the driver's client is told the lap it ends on.

## 0.25.0 - Checkpoint skip warnings and penalties

#### Added

- **Checkpoint skips (track cuts).** A new rule in Race settings, off unless you
  turn it on. Off, nothing changes: a driver who cuts the track and crosses a
  checkpoint ahead of the one they are due stays armed on the gate they missed
  until they drive back through it. On, the cut is seen and the car is moved on
  past the gate it crossed, and each skipped checkpoint costs one of the
  **warnings** you allow, then the **penalty** you choose:
  - **Time**: seconds added to the driver's race time, shown on the board and
    counted in the final classification.
  - **Lift**: the driver is told to lift off the throttle for a few seconds and
    then carry on. The HUD counts it down while they do it. Not served within
    the serve window, or still owed at the flag, it becomes the seconds.
  - **Lift + time**: both.

  Only forward crossings up to two gates ahead count (`checkpointSkipMaxGates`
  in `config.json`), and the start/finish line can be landed on but never
  skipped. Out laps, the pace lap, resets, recoveries, teleports, the joker
  route and the pit lane are never skips, and neither is a grid behind the line
  driving over it at the start. A lap with a skip on it counts toward the
  distance but sets no best lap, fastest lap, qualifying time or lap record. In
  qualifying a skip only costs the lap time. Drivers see `+5.0s`, `LIFT` and
  `W 1/2` on the board, race control is told every ruling, and the results file
  shows each corrected time with its penalty and a **Track cuts** column. All
  the settings are also in `config.json`. See
  [Checkpoint skips](docs/REFERENCE.md#checkpoint-skips-track-cuts).

## 0.24.0 - Sectors, a caution frozen at the call, and a Model lock

#### Added

- **Sectors you define.** Every checkpoint used to be a sector, so a thirty-gate
  circuit showed S1 to S30. The editor's **Main** tab now has a **Sectors**
  section: **+ Add Sector**, then pick where each one starts and ends, for
  example S1 from the start/finish to CP 3 and S2 from CP 3 to CP 6. Drivers
  see each sector's time against their own best, as before. Sectors are saved
  with the layout, and keep their gates when checkpoints are added, removed or
  reordered. A layout with none defined still times every checkpoint.
- **Caution rule: Freeze at the call.** In Race settings, **Caution** is either
  **Race back to the line** (the default, unchanged) or **Freeze at the call**,
  for leagues that do not race back. Frozen at the call, the order is locked
  where the field is the moment Caution is pressed. Set the server default with
  `"cautionMode": "call"` in `config.json`.
- **Passes under caution are shown.** The board already ignored them during the
  yellow, but the green handed the place back to the road. Now a car that gets
  past one it is frozen behind is told to **give the place back**, race control
  is told who passed whom, the board marks the passer, and a list under the race
  controls shows every pass. Giving it back is noticed too. Anything still owed
  at the green is reported, and the results file lists every pass.
- **Garage List: lock the Model only.** **Locks** now has **Model**, beside
  Parts and Strict: any parts and any tune of an approved vehicle are allowed,
  and only a different vehicle is refused.

#### Changed

- **The install folders are renamed**, so you can see what is installed:
  `Resources/Client/PhoenixRM Client.zip` and `Resources/Server/PhoenixRM
  Server/`, which now also holds the LICENSE. They were `RaceManager.zip` and
  `Resources/Server/RaceManager/`. **Your data comes with you:**
  - The installers move the old `Data` folder (tracks, cup, garage, settings,
    results) into the new folder, and the old copy to `_attic/`.
  - Unzipped by hand, the new plugin does the same at its first start, then asks
    you to **restart once**, because that start ran both copies.
  - **Update and restart** from the game cannot make this jump: the 0.23.x
    updater refuses the new layout and changes nothing. Use the zip or an
    installer this once.

#### Fixed

- **The Branch tab's "+ Branch Gate" button was always greyed out**, so branch
  gates could only be placed with Ctrl+click.
- **Calling a caution under a red flag lifted the red** without saying so: the
  clock ran again and a stopped field was told to race back. The red now stays
  out, and lifting it puts the race under the caution. Passes made under a red
  over a caution are caught too, and the HUD says RED FLAG over any caution
  instruction.
- **The results file counted only the last caution's laps.** It now totals every
  caution, and names the rule each ran under.
- **A green before a caution went official left it armed**, so the leader's next
  crossing froze the board under a green flag. That green now withdraws it.
- **The Yellow flag button told the field to race back to the line** while
  freezing nothing. It is a hazard warning now.

## 0.23.4 - Safe on game hosts: online features are opt-in

#### Fixed

- **On a game host, every player was kicked with "Invalid key! Please restart
  your game".** On a Pterodactyl host, the update check Race Manager ran at
  startup was enough for the host to cut the server off the internet. BeamMP
  could then not reach its own login service (`Resolving timed out` on
  `auth.beammp.com` in the console), refused every join, admins included, and
  dropped off the server list until a restart. Nothing tells such a host apart,
  so **Race Manager no longer goes online by itself unless the server's owner
  turns it on**: set `"onlineFeatures": true` in
  `Resources/Server/RaceManager/Data/config.json`. The Admin panel cannot
  change it.

#### Changed

- **In-game updates and Discord posts are off until `onlineFeatures` is on.**
  Without it the server never checks GitHub, **Check now** and **Update and
  restart** are gone, and no results are posted to Discord, even with a
  webhook set. The **Updates** row shows how to update by hand instead: download
  the release zip, stop the server, extract it over the old files in
  `Resources/`, delete the zip and start the server. **If you run the server on
  your own machine and use either feature, set `onlineFeatures` to `true` after
  this update.** Saving results is unchanged: it never went online.
- **On Linux, the results folder no longer runs `pwd`.** Its path for the Admin
  panel comes from where BeamMP was started, so a game host sees no process.
- **In a container, a map switch or an update leaves the restart to the
  host.** On a game panel (Pterodactyl, Pelican), Docker or Podman, `mapRestart`
  `auto` now means `exit`. The helper process Race Manager used to start went
  down with the container the moment the server stopped, so the restart was
  always the host's anyway. The Map row says so, and if the server stays off,
  start it from the panel.

## 0.23.3 - Updates restart through the Management Tool

#### Fixed

- **After Update and restart, the Management Tool showed the server as
  stopped.** Race Manager restarted the server itself, outside the tool, so
  the tool lost track of it. With the tool's **Check for config update and
  restart** on, an update now leaves the restart to the tool, as a map switch
  does: it rewrites `UpdateReminderTime` in `ServerConfig.toml` as another
  spelling of the same time (`"30s"` and `"30.0s"`), which the tool notices
  and BeamMP keeps. If nothing has restarted the server once the check's
  interval plus 15 seconds have passed, Race Manager restarts it itself, as
  before. This takes effect from the update *after* this one: an update runs
  the updater of the version being replaced.

## 0.23.2 - Drag strip practice, and a Vehicle Selector button

#### Added

- **Practise a drag strip as drag passes.** Practice on a layout whose type
  is **Drag** used to time laps. It now runs passes the way race night does:
  you are put on lane 1 with the server's drag settings (roll-up or held, the
  sportsman or pro tree), and the tree drops by itself once you have sat
  staged for a moment. Each pass shows your reaction time, ET and trap speed,
  and goes on the practice list with your best ET and a **RED** tag for a red
  light. **Next pass** puts you back on the line. A target counts passes. As
  with lap practice, nothing is scored, reported or saved. A strip with no
  start position or finish gate still practises as laps.
- **Vehicle Selector** on the **Garage** tab, for admins and drivers alike,
  opens the game's own vehicle selector: the one the **E** key opens.

#### Changed

- A drag pass being staged ends free practice, the same way a derby forming
  already did.

#### Fixed

- **A Drag layout read POINT TO POINT** in the header, the same as a P2P
  stage, so choosing Drag looked like it did nothing. It now says
  **DRAG STRIP**. The type was always saved.
- **Practice could lose its track type.** While you practised, every update
  from the server set the type to that of the server's own loaded track. A
  practice track now keeps its own.

## 0.23.1 - You choose where results are saved

#### Changed

- **The repo moved** to Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamNG,
  since renamed
  [Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP),
  and the download page with it, now
  <https://ashes-to-light-studios.github.io/Phoenix-Race-Manager-for-BeamMP/>.
  The old page addresses no longer work. Update checks look in the new repo; a
  server whose `config.json` still names the old one in `updateRepo` is
  switched over at boot. One pointed at a fork keeps its own.

- **You choose where results are saved.** Every results file used to be
  written to the server's `Data/results/` folder and sent to the PC of every
  admin logged in, with no way to stop either. The new **Save results** row on
  the **Admin** panel has a switch for each, **On the server** and **On admins'
  PCs**, for races, derbies and drag tournaments alike; Discord keeps its own
  row. **Both are off until you turn them on**, on a server that updates as
  well as a new one, so turn on the ones you want before the next race you mean
  to keep. When a session's results are kept nowhere at all, every admin logged
  in is told in chat. Copies to admins' PCs now include derbies and drag
  tournaments, and Discord attaches the results file whether or not the server
  keeps one. A rerun after **Restart from grid** still shares one file with the
  race it replaced, wherever that file is kept. The admin tier's only;
  `saveResultsOnServer` and `copyResultsToAdmins` in `config.json`.

#### Fixed

- **A Discord post with more than 20 drivers** said the rest were in the file
  attached even when attaching was switched off. It now says where they are:
  attached, on the server, or neither.

## 0.23.0 - Results on Discord

#### Added

- **Post results to a Discord channel.** An optional add-on: paste a channel's
  webhook URL on the new **Discord** row of the **Admin** panel and every race,
  heat, feature, demo derby and drag tournament posts its results there as it
  closes. Each post has the finishing order (first 20 drivers), the winner,
  fastest lap, pole and hard charger, and the full results file attached.
  Qualifying can post on its own too (off by default). The **Post** row picks
  what goes; **Send test** checks the webhook. A failed post tells the admins
  in chat and offers **Retry**; one that could not connect, or that Discord
  asked to wait, is tried twice more on its own. Driver names cannot ping the
  channel. The URL stays on the server: the panel shows the last digits of the
  webhook id. Setting it up is the admin tier's; a moderator can retry.
  Settings are in `Data/discord.json`. Needs `curl`. Off until a webhook is
  set, and the server never contacts Discord until then.

## 0.22.0 - One-file installers, and updates from the Admin tab

#### Added

- **Download, open, installed.** Each release now carries **PRM-Setup.exe**
  for Windows and **PRM-Install.sh** for Linux, each holding the whole release.
  The Windows one is a single window: it finds the BeamMP server (the folder it
  installed into last time, a running server, or a search of the drives),
  shows what is installed there, and **Install** does the rest. Both stop if
  the server is running, copy anything they replace to `_attic/` in the server
  folder, move out a plugin file the release no longer has, a second copy of
  the PRM client zip and another Race Manager plugin folder, follow a renamed
  `ResourceFolder`, put every file back if a write fails, and never touch
  `Data/`. The README links straight to the newest of each. The zip is still
  on every release, for hosting panels with no shell and for the in-game
  updater.

- **The server updates Phoenix Race Manager from the game.** At startup it asks
  GitHub for the newest release, in the background. When that release is newer,
  an admin who logs in is asked in a band at the top of the app, and the new
  **Updates** row on the **Admin** panel has **Update and restart**. It
  downloads the release zip, checks it against the SHA-256 GitHub lists and that
  every plugin file compiles, gives everyone a 10 second countdown, copies the
  files it replaces to `_attic/` in the server folder, swaps in the client zip
  and the plugin, and restarts the server the way a map switch does. Players
  download the new client as they rejoin. A plugin file the new release no
  longer has is moved out, because BeamMP runs every `.lua` in the folder.
  Nothing in `Data/` is touched. A failed check stops before anyone is
  disconnected, and a failed write puts every file back. The admin tier's only;
  never while a session, derby or drag pass runs. `updateCheck` (on) and
  `updateRepo` in `config.json`. This release is installed with an installer
  or by hand; the ones after it can be installed from the game.

## 0.21.0 - Move grid slots together, none under the map, and two security fixes

#### Added

- **Pick several start positions and move them as one.** In the editor's
  **Grid** tab, tick slots in the list (**All** and **None** are there too), or
  **shift+click** them in Place mode. A drag, a scroll or **▲ Up** / **▼ Down**
  on any picked slot then moves all of them as one block, and scrolling turns
  the block about its centre. **Move Picked Here** moves the block from the
  driver's seat: the first picked slot lands on your car, facing your way.
  **Delete picked** removes them all. Picked slots draw magenta.

#### Fixed

- **Generated start positions went under the map where the ground tilts.** A
  slot is a level box one car long, and it was only lifted clear of the ground
  at its centre, so on a hill or a banking one end sat in the terrain, and the
  spacing sliders made it worse as they spread the grid onto steeper ground. A
  road climbing away from pole could also be missed altogether. Every slot now
  clears the ground under its whole footprint whenever it is placed, generated,
  respaced, dragged, turned or lowered, and the generator follows the road out
  from pole a few meters at a time. A dragged slot now follows the ground down
  a hill too, rather than being left in the air.
- **"Results saved to your own copy" showed when nothing was saved.** BeamNG's
  `writeFile` returns nil on failure rather than raising, and the check only
  caught a raise. A failed save now says so.

#### Security

- **A saved scoring system's name could run code on another admin's game.**
  The cup panel pasted a saved system's key straight into the Lua it runs on
  **Load**, and the picker preselects whatever was last applied, so a name with
  a quote in it closed the string and ran the rest on whoever pressed Load. A
  moderator can save one. Preset and bonus keys, and the drag and derby modes,
  now reach Lua escaped like every typed name, a saved name is held to the cup
  name's rule (letters, digits, spaces and `- _ .`), and names an older build
  stored in `cup.json` are cleaned when it loads, rather than lost.
- **The results copy keeps only the server's file name.** Anything else is
  saved under a dated `results_<date>_<time>.txt` instead, so a name like
  `results.txt.cmd` cannot land in the folder **My Results** opens: Explorer
  hides known extensions, and **Clear My Results** only deletes `.txt`. A copy
  over 64 KB, more than the server ever sends, is refused.

## 0.20.4 - Start the out lap part way round

#### Added

- **First checkpoint, for a grid part way round.** A grid away from the line
  gives its first lap away as an out lap, and that lap always armed CP 1. With
  the grid past CP 1, the run to the line had nothing lit, and the out lap then
  went all the way round to CP 1 and back before lap 2. In the editor's
  **Grid** tab, **First checkpoint** names the first gate ahead of the grid: set
  it to `CP 3` and the green lights CP 3, then CP 4, CP 5 and the line. The line
  ends the out lap, untimed as before.

  Saved with the layout and used by every out lap on it: a race's, qualifying's
  and the pace lap. Anything past CP 1 also marks the grid as off the line, so
  the out lap is owed even within 250 m of it. Inserting, deleting or reordering
  checkpoints keeps it on the same gate. A layout that never set it runs as
  before.

#### Fixed

- **The out-lap section of the reference described two removed rules.** It said
  the line ends an out lap from wherever you have got to, a shortcut taken out
  in 0.15.0, and that a race on an off-the-line grid adds the out lap on top of
  the distance. It comes out of the distance: a 10-lap race is 10 crossings.

## 0.20.3 - BeamNG v0.40 and BeamMP v4.23.1

Reviewed against BeamNG.drive v0.40 and BeamMP v4.23.1; see
[Compatibility](docs/COMPATIBILITY.md). Everything the mod calls is still
there. One break, fixed below.

#### Fixed

- **A held Recover cost two resets on BeamNG v0.40.** The game now resets the
  car in place half a second into the hold and again on release, and each
  counted against the allowance and was reported to the server. One press is
  one reset again. When that press spends the last reset, the reset keys are
  switched off after the release rather than while Recover is still held, and
  the release is no longer refused as an over-allowance reset.

#### Note

- **Re-capture the Garage List.** v0.40 adds an occupant slot to every seat,
  so every entry captured on v0.39 stops matching. Drivers are told the entry
  is from an older build.
- Every driver needs BeamNG v0.40 with BeamMP v4.23.x: BeamMP v4.23 will not
  load on any other game version.

## 0.20.2 - Logged-in drivers recognized, a board that keeps its size

#### Added

- **Logged-in players are recognized on join.** Once an admin names or assigns
  a player who is logged in to BeamMP, their saved driver remembers the account,
  and from then on they get their name, driver and cup points back as soon as
  they join, after a reconnect or a restart. Only the account id is matched,
  never a name. Guests work exactly as before: an admin assigns them.
- The Cup tab's **Drivers** panel marks guest connections **(guest)** and saved
  drivers tied to an account **· auto**.

#### Changed

- **Unassigning a driver, or clearing their display name, also stops their
  account being recognized**, so the next join does not undo it.
- **No more `Ryder (Ryder)`.** When a display name is the player's own BeamMP
  name, the nametag gets no suffix and the results file leaves out the bracketed
  name.
- **Add to Roster accepts a name a placeholder already has.** A logged-in
  player's placeholder is named after their account, which is often the league
  name too.

#### Fixed

- **An unnamed logged-in driver kept getting new placeholders**, one per join,
  all with the same name and the points split between them. They now keep one.
- **A new connection could inherit a departed driver.** Scoring a driver who had
  already left bound their old session id to their saved driver, and nothing
  cleared it, so whoever BeamMP gave that id to next raced as them and scored
  into their points. Scoring no longer binds a departed driver, and Generate
  Grid clears what the purge leaves.
- **A driver who dropped mid-race and was assigned again before it ended** had
  the race they left scored into a new placeholder, and could be refused their
  own name because their old record still held it. For a logged-in player both
  now follow the account.
- **The driver leaderboard and the broadcast board snapped back to an old size**
  when the ◑ opacity slider moved, and lost their size on a rejoin. Their corner
  belonged to the browser's own resizer, which beat the app's grip to the press
  and changed the size without saving it; it also could not make the board
  taller than the last saved height. The app's grip is now the only resizer, so
  a drag is saved, stays inside the HUD window, and survives the slider.

## 0.20.1 - The PRM logo

#### Changed

- **The welcome window shows the Phoenix Race Manager logo** above its text,
  sized so Dismiss stays on screen.
- **New previews in HUD Apps.** The app picker shows each preview at 2:1 and
  crops it to fill, so the old square images were cut to a stripe. All three
  are redrawn at that shape: the PRM logo for the main app, and the radar and
  race lights as they look today.

## 0.20.0 - A finish countdown, restarts from the grid, a readable HUD

#### Added

- **A finish countdown.** Once a set number of cars have completed the race
  (1 by default), the race closes a set number of seconds later (60 by
  default), shown as `ENDS 0:45` on the header and the driver bar. Lapped cars
  race on until then instead of being flagged off at their next crossing, and
  anyone still out is classified on the laps they completed. Set it under
  **Race end** in Race settings; 0 seconds waits for every car. End Race after a
  car is home cuts the countdown short with the same classification.
- **Restart from grid.** Stops a race and lines the same field up on the same
  grid with qualifying kept. The stopped race is saved, marked restarted and not
  scored in the cup, and the rerun is added to the same results file under a
  `RESTART` banner. Reset was the only way to run a race again, and it saved
  nothing and wiped qualifying.
- **Results files say how the session ended** (`Ended: ...` in the header).
- **A− / A+ on the driver bar** to size its text, and in the admin header for the
  timing run. Remembered per player.
- **The driver bar shows the qualifying clock** and the race-end states
  (`FINAL LAP`, `FLAG OUT`, `ENDS`). Racers could not see the time left.

#### Changed

- **Countdown clocks are white and outlined**, with `LEFT` or `Q` in front. The
  timed race clock was pale blue and the qualifying clock violet, both hard to
  read over the road with the HUD faded.
- **An In Place reset faces the way you were driving**, sampled only while the
  car was moving forward at speed, so a spin or a slide never counts. The next
  checkpoint decides only before the car has been driven. The turn now lands
  just after BeamNG finishes its own reset and is checked again, because
  Insert's recovery could put the spun heading back after it.
- **Resets outside a race are BeamNG's own.** Practice resets are no longer
  turned, so R and Insert behave as they do anywhere else.
- **Radar cars that are not close are green**, not gray, with a stronger outline.
- **GET READY is a statement, not a signal.** It flashed the panel amber,
  blinked five amber lamps in Race Lights, beeped the countdown beep and wore a
  green badge, and drivers took it for the green and jumped the start. It is now
  a steady yellow notice and badge, *GET READY: hold position until the green
  flag falls*; Race Lights keep the pace lap or restart lamps and change only
  the caption; no sound. The green flag is the first thing that flashes.

#### Fixed

- **Lapped cars no longer outrank the cars that lapped them.** After the winner
  was home, a lapped car crossing the line was classified by when it crossed.
  The leaderboard and results now sort by laps completed first, and a car a lap
  down shows `+1 lap` in the results.
- **A rival who resets stays a ghost.** A reset reloads the car's physics and
  drops the ghost, and only practice ghosts were put back; in ghost qualifying
  (and for finished cars and bystanders) a rival who had reset was solid on
  other drivers' screens for the rest of the session. Every ghosted car is now
  restored on any reset and re-checked every two seconds.
- **The pace lap is not a lap led.** The formation lap counted, so the
  pole-sitter showed LED 1 on lap 1 and the half-way leader was decided a lap
  early behind a pace car.
- **Retire is gone once you are out.** It stayed on screen after retiring or
  finishing, and pressing it did nothing.
- **The last car out retiring ends the race.** It stayed RUNNING with nobody
  left on track until an admin pressed End Session; a disconnect already ended it.
- **Reset during a race saves it first.** It cleared the field without writing a
  results file. A cup that fails to score can no longer stop the file either.
- **No more `+1 LAP` for the whole field** each time the leader takes the line.
  A car is shown a lap down once the leader is past it on the road.
- **A driver who sits a race out takes no result into it.** The last race's
  winner, spectating the next, was ranked P1 on its live board and every gap
  was measured from them; in a heat night, heat 1's finishers did the same to
  heat 2, including its results and cup round.
- **The radar no longer sticks on screen** or shows a car that is not there. The
  all-clear is repeated rather than sent once, the app clears a picture it has
  stopped hearing about, and cars the game has pooled away are left off.

## 0.19.1 - A welcome window, the PRM names, pit stops in practice

#### Added

- **A welcome window on join.** Racers who have never added the apps are told
  the server runs Phoenix Race Manager, which apps it has and which one is
  required, and get an **Open HUD Apps** button that lands on the app screen
  with the picker's search filled in. It points a new server owner at the
  README for the default admin password, the same on every server, so no racer
  can tell whether yours still uses it. Dismiss is always on screen; *Don't show
  this again* is remembered.
- **Pit stalls work in practice.** Stop in a stall while practising and the car
  is held, repaired and released as in a race. Practice is local, so the stop is
  not reported and adds no ghost.

#### Changed

- **The mod is now Phoenix Race Manager (PRM).** The HUD apps are now
  **Phoenix Race Manager (PRM)**, **Race Lights (PRM)** and **Radar (PRM)**.
  Each description says whether the app is required or optional. Search *PRM*
  in HUD Apps to find all three. The game keeps apps you already placed, so
  nobody has to re-add them.
- **A reset faces the checkpoint you need next, wherever you are.** It follows
  BeamNG's road route to that gate where the map has one, so a reset before a
  hairpin faces on round the road; off the road it points straight at the gate.
  Practice resets do this too.

#### Fixed

- **Opening a menu mid-race no longer loses your lap.** Closing the radial menu
  or opening HUD Apps reloads the UI, which asked the server for the track
  again, and re-applying it put the driver back on checkpoint 1: no lap counted
  until they came round, and a reset faced checkpoint 1, often backwards. The
  same track re-sent is now left alone, and the server no longer sends the track
  to a client that already has one, so a UI reload cannot swap a practice track
  for the public one either.
- **No red "deprecated" popup when joining.** The mod's startup script called
  `queueExtensionToLoad`, which BeamMP replaces with a version that shows every
  joining player a red error toast. It now calls only `setExtensionUnloadMode`,
  which is all that ever loaded the mod.
- **No `LUA ERROR` in the server console when a player joins.** The state
  request is usually empty, and the server tried to decode it as JSON.

## 0.19.0 - Props

#### Added

- **Props.** The editor's new Props tab places cones, barriers, signs, chevrons
  and more, saved with the layout and loaded for every player. Solid props stop
  cars; set one to Ghost for a guide that does not. They are ghosts while the
  tab is open, so you can drive through them while building, and they never
  turn solid during a session. See *Props* in the reference.

#### Fixed

- **A pit lane marker keeps its symbol.** The server did not know the Pit lane
  symbol, so a saved one came back as a chevron, and its button in the editor
  showed "?".
- **Saving can no longer quietly drop a layout's direction markers.** Like the
  joker route and the grid, a save that would remove every one is held for the
  admin to confirm.

## 0.18.5 - Ghosted practice, glowing lights, a clearer radar

#### Fixed

- **An "In Place" reset faces the right way.** A car that spun and then reset
  came back still facing back up the track, because the game keeps whatever
  direction the car was pointing. It is now turned to face the course, the same
  as "Last Checkpoint" already did. A car already roughly facing the right way
  is left alone.
- **Practice ends when a session starts.** A driver still practising when the
  grid formed had every lap of the session timed as practice and never sent to
  the server, so their race was never scored. A grid forming or a derby forming
  up now ends practice, with a notice saying why.
- **A practice lap target ends practice.** It used to be shown and nothing else.
  Practice now stops at the line on the last lap, and the panel keeps your laps
  up until you press Close.
- **Practising cars are ghosts.** Practice ran only on each driver's PC and no
  other client knew who was practising, so a practising car was solid to
  everybody.
- **The radar goes quiet while you spectate**, for example while stood down
  during a drag pass. The check meant to hide it could never be true.
- **Deleting the loaded layout unloads it.** The server lost track of which
  saved layout it was on after any load, so the deleted track stayed on every
  driver's screen.

#### Added

- **A Layouts menu.** Every saved track, strip and arena on the map, grouped
  as Race, P2P, Arenas and Drag Strip, with gates, grid, lanes, joker and pits
  on each row and a LOADED tag on the one the server is on. Click a row to load
  it for everyone; the panel switches to race, derby or drag mode to match.
- **A layout type in the Track editor: Circuit, P2P or Drag.** It is saved with
  the layout and decides where it is listed. Tag an existing strip by opening
  it, choosing Drag and pressing Overwrite.

- **Ghost: ON / off in the Practice panel.** Ghosted by default: you pass through
  other cars and they pass through you, faded on their screens and solid on
  yours. Off keeps you solid, for drivers who want to run together; both have
  to turn it off. It can be switched mid-practice and is remembered.
- **Staging, step by step, in the game's Messages app.** Roll up, pre-staged,
  staged (go on the green), too far, and a red light, each replacing the last,
  for drivers new to drag racing.
- **Race Manager Lights stands up in a tall box.** Size it taller than it is
  wide and the race lights become a column and the drag tree stands upright. It
  switches as you resize it.

#### Changed

- **The Track and Arena rows are gone** from under the session controls. Loading
  is in the Layouts menu, and the Track editor has its own layout picker for
  Open in Editor, Overwrite, Delete and Practice.
- **Race Manager Lights has no box behind it.** Each lamp has its own dark hood
  so it reads over any background, and a lit lamp is drawn as a bulb: a hot
  center, a highlight on the glass and a glow past the hood. The drag tree's
  unlit lenses keep a tint of their color.
- **Practice is refused while a derby or a drag pass is running**, as it already
  was during a race.
- **The main app's lights match the Lights app.** The start lights count down
  in red, as the Lights app does, then go green; the drag tree, the flag in the
  header, the status lights on the board and the flag banners use the same
  colors, and the lamps and the tree are drawn as the same bulbs.
- **The drag tree's PRE and STAGE bulbs are bigger** in the Lights app and
  carry a warm tint and rim before they light, in both apps. They were small and
  close to black, and hard to see. Both apps' staging bulbs are warm white; the
  main app's were blue.
- **The radar has no background**, so it can sit in the middle of the screen.
  Every line has a dark edge so it reads over sky and snow, and your car's
  center lines cross it with a tick every 5 m.
- **Every car on the radar is car-shaped**, with mirrors, a windscreen and a
  rear window, so you can see which way each one faces. Yours is solid white; it
  was an orange outline, the same color as a car close to you. A car that is
  not close is gray, not white.
- **Lighter on the game.** Dragging a gate in the editor updates the panel ten
  times a second rather than every frame, the radar skips cars out of range
  before asking the game anything else about them, and the pit lane check no
  longer creates garbage every frame.

## 0.18.4 - Radar

#### Added

- **Race Manager Radar, a third app.** The cars around you out to 25 m, heading
  up with your car in the middle, each at its real size and angle. Red under
  2 m and amber under 6 m, measured between the cars' outlines, with the gap
  shown in meters inside 6 m. Spotter bars at the edges light where a car
  overlaps you side by side. Ghosts are dashed outlines. In a race each car
  carries its position, and a car a lap or more up or down on you is blue
  unless it is close. Walking characters, trailers and props are left off.
  Add it from HUD Apps, under Racing.
- **It fades away when nobody is near**, 1.5 seconds after the last car leaves,
  and shows itself for six seconds when it loads. Alone, nothing is sent to the
  UI; with a car in range, a short list twenty times a second, drawn without
  Angular bindings.

## 0.18.3 - The pole-sitter brings them to the green

#### Changed

- **The car that started P1 runs the pace lap's start.** GET READY and the
  green come off the pole-sitter, whatever the running order says: a car that
  got ahead of P1 on the formation lap was calling them for the field. If P1 is
  no longer on the pace lap (retired, sat out, or already across), the leader
  on the road takes over so the green still falls. A restart is still run by
  the car leading the frozen caution order, the one restarting in P1.
- **GET READY at 50 m, the green at a random point 5 to 15 m out**, down from
  100 m and 1 to 50 m. Still `paceReadyAt`, `paceGreenNear` and `paceGreenFar`
  in `config.json`; a server that already has the file keeps its own numbers.
- **No distances in the messages.** GET READY, the pace lap and the restart call
  say the green is coming without saying where.
- **The pace speed reads 50 MPH or 80 KMH**, was 40 mph / 64 km/h.

## 0.18.2 - Lights you can see, a menu, and laps in the results

#### Added

- **Race Manager Lights, a second app.** The start lights, the flags and the
  drag tree in a box of their own, placed and sized anywhere on screen from HUD
  Apps (under Racing). Red lamps fill in for the countdown and go green for GO;
  yellow for the pace lap and the caution; **GET READY flashes amber**; green
  for the green flag; red for a red flag; and your own white, checkered and blue
  flags. During a drag pass it becomes the tree on its side, with the staging
  bulbs, and shows your RT, ET and speed after the run. Invisible until there
  is something to show; it shows itself for six seconds when it loads. It binds
  nothing, so it adds no work to the panel's timing updates.
- **Start sounds**, the game's own race beeps: one for each count, for GET READY
  and for each amber on the drag tree; the start tone for GO, the green and the
  drag green; a stop tone for a red flag. They play with or without the Lights
  app. 🔊 on the menu bar or the driver bar mutes them, remembered.
- **The menu bar.** One row under the title: Race (Rules, Qualifying, Grid),
  Track, Garage, Cup, Derby, Drag, Practice, Records, Map, Admin and the sound
  switch. Each opens its panel under the row and the board steps aside until it
  is closed. It replaces the admin tab row and the Practice, Lap records, Cup,
  Garage and map vote sections that stacked down the panel. READY, a map vote
  in progress and the pit, ghost, spectating and notice banners stay on screen.
  A session going live closes the open panel unless **Keep open** is on.
- **Laps in the results file.** A **Laps** column with each driver's racing laps,
  retirements included, so a DNF shows how far they got. A pace lap is not
  counted.

#### Changed

- **"Finish" is "Race Time"** in the race and class results tables.
- **A timed race's results say how far it went**: `10 min + 1 lap, 12 laps run`
  rather than the lap setting the clock replaced. A lap race adds `laps run` only
  when it was stopped short. Heat results give the heat's own distance.
- **GET READY flashes amber**, and the restart call yellow; both were green.
- **A flag replaces the flag before it** on the panel instead of queuing behind
  it, so the green no longer waits out GET READY.
- **No PIT IN text over the pit entry.** The big P stays; the editor still labels
  the gate.
- **The track and arena editors draw in the world only while their panel is
  open**, not whenever their tab was the last one picked.
- **Gray text stays readable with the panel faded.** The grays lighten as the
  opacity slider goes down, and below 0.6 every line gets a dark outline.

#### Fixed

- **Every flag flashed gray.** The panel never read the color a flag notice
  carried, so green, yellow, red, white, blue and checkered all looked the same.
  Server flag notices now carry a color too.

## 0.18.1 - Name the cars too

#### Added

- **Garage car names.** **✎** on a Garage List row gives the entry a name to
  show instead of the label it was captured with; **Default** puts the label
  back. The name shows on the Garage tab, a driver's list of cars they may run,
  messages about the entry and the lap records' car column. Matching is
  untouched: a rename never changes which cars are legal. Names travel with
  garage sets and are kept in `garage.json` beside the captured label. Either
  admin tier; a rename is refused if the list changed while it was being typed.

#### Changed

- **The Garage List no longer rides every timing update.** It went to every
  player with each status push, about three times a second during a session,
  and at a full 60-car list it was half of every push. It is now sent on its own
  when it changes, and to each player when they join. At 60 cars that is about
  250 KB/s less from the server during a race, and the timing push is the same
  size whatever the garage holds.

#### Fixed

- **A long map name could be cut inside a character.** A display name over 40
  characters was cut by bytes, which can split an accented letter and leave
  bytes BeamMP's JSON encoder refuses. Names are now cut on a character, and a
  byte that is not valid text is dropped.

## 0.18.0 - Name the map, keep the records

#### Added

- **Map display names.** **Rename** on the Map row gives any map a name to show
  instead of its level name, so `bark_river_sc` can read *Bark River
  International*. It shows in both map menus, the vote, the switch countdown,
  the Track and Arena headers and the lap records. Display only: the zip,
  `ServerConfig.toml` and every per-map file keep the level name. Either admin
  tier can rename. Kept in `Data/mapNames.json`, which can be edited by hand.
- **Lap records, per map and layout.** Each driver's best lap from every
  qualifying and race session goes on the loaded layout's board, one row per
  driver with the car and the date, and stays across restarts. A new record is
  announced; everyone else who improved is told their time and place.
- **Anyone can open the board** from the **Lap records** band above the session
  controls, and pick any layout on the map that has times.
- **Clearing is the admin tier's.** Take one time off with **✕**, or **Clear
  Board** for a whole layout. Both ask first and both are announced.
- **The board is a plain JSON file**, `Data/Lap Records/<map>.json`, read fresh
  every time it is opened, so a hand edit shows at once and is never written
  over. A file that does not parse is left alone.

#### Changed

- A moderator pressing an admin-only control is now told that clearing lap
  records needs the admin password too.

## 0.17.3 - The derby and the strip wait for you too

#### Added

- **The ready check reaches the derby and the drag strip.** Form Up calls the
  derby field and Stage (or Practice Pass) calls a pass's lane drivers; each
  car goes onto its slot or lane when its driver presses Ready, and Not ready
  takes it off again.
- **One READY banner** at the top of the panel for all three modes, in every
  panel layout, so the button is in the same place whatever is being run.
- **The admin's side matches the race:** Ready n/m, Ready All, Place on a
  row or lane, and a confirm before Start Derby or Run without somebody.
  Nothing starts with nobody ready.
- **Not ready at the start:** a derby driver sits it out, stood down where
  they are with driving and the engine off so nothing loose drives into the
  arena, and gets control back at the end. A drag lane is a no-show: no time,
  bottom of the pass. A courtesy stage that runs out with nobody ready waves
  the pass off instead of scoring it.
- **Joining during a derby Form Up** adds you to the field with a Ready
  button. Leaving during Form Up takes you out of it, instead of leaving a
  car-less entry in the derby.
- **Pit stalls are boxes you can see.** Each stall is a car-sized box on the
  ground with its own width and length (3.5 x 6 m by default, set per stall in
  the editor), see-through walls on the sides and front, and a white stop bar
  with a chevron pointing at it. The box turns green as soon as your car is in
  it. Stalls from older layouts took a checkpoint's width, 20 m or more across
  the lane; they load at the default size, so resize any that need it and save.
- **The pit entry is signed.** The Pit In gate carries a large P and the words
  PIT IN; the exit gate reads PIT OUT.
- **A red flag stops the race clock.** The timed-race countdown, the elapsed
  race clock, qualifying's clock and the final-lap grace all hold until the red
  is lifted, and the header clock turns red with a pause mark.
- **GET READY, then a green at a random point.** On a pace lap or a restart,
  GET READY is called as the leader comes within 100 m of the line on the final
  sector, and the green falls at a secret point 1 to 50 m out, drawn fresh each
  time so the field cannot learn it. `paceReadyAt`, `paceGreenNear` and
  `paceGreenFar` in config.json set the three distances.

#### Fixed

- **A controller that only had pedals after a garage Take or + New.** Joining
  a remote server, BeamNG's UI can time out entering driving mode and keep
  thinking a menu is open, so the stick and buttons go to menu navigation and
  only the triggers reach the car. Spawning from the game's vehicle selector
  cleared it; a garage spawn now does the same when the UI is stuck.
- **A Last Checkpoint reset under an arch put the car on top of it.** A gate
  that ended up on an overhead structure stood reset cars wherever the gate
  was. The respawn height now comes from the road the car drove over at that
  gate, at the car's own ride height.
- **The race clock ran through the pace lap.** The header's elapsed clock and
  every finish time in the results included the formation lap. Both start at
  the green now; a timed race's countdown already did.
- **"A session is already running" as soon as the grid was called.** With the
  ready check on, a called driver is a ghost until they press Ready, and that
  ghost was announced as though the race had started without them. It is only
  said once the session is actually running.
- **The pit stop's messages lagged the pit stop.** "Stop in the box", the hold
  and GO each waited nine seconds behind the last, so GO arrived long after the
  car had left. Each pit message now replaces the one before it, and the IN THE
  PITS countdown runs down instead of sitting on its starting value.

## 0.17.2 - Ready when you are

#### Added

- **The ready check.** Generate Grid and Start Quali no longer teleport every
  entrant onto a slot and freeze them there. They CALL the grid: each driver
  gets their slot and a READY button (and a HUD notice), and their car goes onto
  the slot when they press it. Not ready takes a driver back off, as a ghost.
- **Who is ready, on the board.** Not Ready (amber) and Ready, per driver, and a
  Ready 5/7 count beside Start Countdown for the admin, who is told in chat the
  moment the last driver readies.
- **The admin's way past it.** Ready All places everyone still not ready; Place
  on a driver's row readies one. Starting with drivers not ready asks first
  (Start without Bob, Cara?), and they sit that session out as ghosts. Starting
  with nobody ready is refused.
- **Arriving during the call** (joining, or Race after Spectate) is a slot at
  the back of the grid with a Ready button, instead of watching a race you
  turned up in time for.
- **Ready check: On / Off** in the Grid settings, and `readyCheck` in
  `config.json`. Off forms the grid the old way.

## 0.17.1 - The restarted server gets its port back

#### Fixed

- **A server Race Manager restarted after a map switch shut straight down**
  with `UDPServer bind() failed` in its log, leaving nothing running. The
  helper that starts the new server was launched with cmd's `start`, which
  hands it every socket the old server had open, and it passed them on to the
  new server: so the new server held the old UDP socket and could not bind its
  own port. It is launched through PowerShell's `Start-Process` now, which
  passes nothing on, and it also waits until the UDP port is free before
  starting the server.

- **The helper calls `find`, `tasklist` and `netstat` by full path.** With Git
  or Cygwin on the PATH, `find` is the Unix one, every check read as "the old
  server is gone", and the new server started on top of the old.

This only affected the restart Race Manager does itself. The Management Tool's
own config check restarts the server from the tool and never had the problem.

## 0.17.0 - Switch the map, or let the lobby vote for one

#### Added

- **Map switching from the Admin tab.** Pick a map and press Switch Map: a 10
  second countdown everyone can see, then everyone is disconnected, the map zips
  move, `ServerConfig.toml` gets the new `Map`, and the server restarts onto it.
  The list is the stock levels plus every map zip in `custom_maps/` and
  `Resources/Client/`, named by the level inside each zip. Either admin tier can
  switch; nothing switches while a session, derby or drag pass is running.

- **Map votes.** Any driver can call a vote. It passes when the yes votes reach
  a pass mark (default 60%) of everyone connected, so not voting counts as no.
  A driver alone on the server passes their own, which is how somebody gets onto
  another map to practice. Admins can call a vote, stop one, switch over one,
  and lock voting for drivers while race directing. The lock and the pass mark
  are saved in `config.json`.

- **The restart happens on its own**, under the BeamMP Server Management Tool or
  without it. Under the tool, its "Check for config update and restart" does
  it, and Race Manager reads the tool's settings to know when that check is off.
  Started by hand, Race Manager starts the server again itself. `mapRestart` in
  `config.json` picks the method, including `exit` for a service manager.

#### Notes

- The switch code is its own module, `maps.lua`, on both sides. It costs
  `main.lua` and `raceManager.lua` no top-level locals.
- `maps.lua` sorts after `main.lua`, and BeamMP runs every `.lua` in the plugin
  folder on its own, so its handlers are installed by `init()` rather than at
  file scope. `tests/maps_test.lua` checks it.

## 0.16.1 - Overwrite a saved arena

#### Added

- **Overwrite, for saved derby arenas.** It sits beside Load Arena and replaces
  the arena selected in the picker with the one on screen, so the edit an admin
  makes most -- load an arena, adjust it, put it back -- needs no name typed.
  It asks first, because nothing puts the old version back.

#### Fixed

- **Saving an arena under a name that already existed destroyed the old one
  without a word.** The server replaces a same-named arena by design, and that
  was the only way to overwrite one: retype its name exactly and press Save. So
  the button meant for new arenas was also a silent overwrite for any name typed
  again. It is now Save As New, and a name that is already taken asks before it
  replaces anything. The name match is case-insensitive, like the server's, so
  "Pit" is recognised as the arena called "pit" rather than looking new.

- **Deleting a saved arena now asks first**, the same as deleting a track layout.

This is the track layouts' Save As New and Overwrite split, which they have had
for a long time, brought across to the arena panel for the same reasons.

## 0.16.0 - Place mode reaches the arena

#### Added

- **The derby editor gets the race editor's mouse.** Boundary markers, start
  positions and the rectangle's center can be placed, moved, turned and deleted
  by clicking, instead of driving to each spot and pressing a button. Ctrl+click
  open ground adds one, drag moves it, shift+scroll raises and lowers it, and on
  a start position scroll turns it.

  It is the SAME Place mode, not a second copy: one implementation of the mouse,
  the raycast and the picking, with the editor target saying which list a click
  means. The arena panel gets its own toggle and a three-way target picker,
  because both editors are never on screen at once but only one thing can be
  being edited at a time.

  One difference runs through all of it, and it is why the derby's half is four
  small functions rather than a fork: THE SERVER OWNS THE ARENA. A track gate is
  this client's own and is edited in place; a marker is a request. So nothing is
  added, moved or deleted locally and called done, and a drag sends exactly once
  when it is released rather than once a frame, because a request a frame would
  be a broadcast to the whole lobby a frame to describe a marker being slid a
  few meters.

  In rectangle mode the four corners stay underivable by hand, as they always
  were, and the center is the handle instead: dragging it moves the whole arena
  and deliberately sends only the center, so the extents and the rotation that
  the sliders own are untouched.

  The picked point is marked in the world so it is clear what the mouse has hold
  of. It is drawn over the arena rather than by recolouring it, because the
  arena's geometry is cached on the boundary's identity and a selection that
  changed colour would rebuild the whole perimeter every time it moved.

## 0.15.6 - Reading the paint off the right fields

0.15.5 carried the paint and stored none: the capture wrote an entry with no
colour in it and the only symptom was a car still coming back in the model's
default, which looks exactly like the feature not existing.

#### Fixed

- **The paint capture read a colour accessor that answered with nothing.** It
  went through the vehicle's colour table, which is what the game uses when it
  saves a .pc. Nothing came back, the guard treated that as "no paint", and the
  entry was stored without any.

  It now reads veh.color, veh.colorPalette0 and veh.colorPalette1, which is the
  exact inverse of what the spawn writes when it applies a paint, so the values
  round trip by construction. The two readers in the game do not even agree on
  the shape of a colour between them, one indexing an entry by name and the
  other by number, so a guard written against either is wrong for the other.
  These three fields carry what createVehiclePaint actually reads, with no
  conversion in between to get wrong.

- **It cannot fail silently again.** Whitelisting now logs how many parts and
  how many paint layers were captured, and says plainly when no colour could be
  read and the car will therefore spawn in the model default.
  raceManager.diagnoseVehicleConfig() reports each of the three colour fields
  separately, so "this build does not expose it" and "the read returned
  something unexpected" stop looking identical.

## 0.15.5 - The paint comes with the car

#### Fixed

- **A car taken off the Garage List came back in the model's default colour.**
  Everything else about it was right: the parts, the tuning, the livery part.
  Only the paint was missing.

  Paint is not in a vehicle's configuration table at all. The game captures it
  off the LIVE CAR when a config is saved, out of getColorFTable and the
  metallic paint field, and writes it into the .pc under its own `paints` key.
  So an entry rebuilt from the parts had no colour in it to apply.

  The capture now reads the paint the same way core_vehicle_partmgmt does, every
  colour layer with its metallic data, and it rides in the entry alongside the
  parts. Taking a car passes it BOTH inside the config, where a .pc keeps it,
  and as the spawn options paint / paint2 / paint3 -- which is the only place
  spawn.setVehicleObject actually reads it from, and passing it in one place
  only is what made this look like it was working.

  Entries captured before this release have no paint stored. Re-capturing fills
  it in, the same way it fills in the parts.

  The paint is not part of any signature and this does not change that: both
  lock modes deliberately leave the livery and the colour free, so carrying the
  paint cannot make a car fail enforcement.

## 0.15.4 - A trailer is not a race car

Follow-up to 0.15.3, from the same night. Everyone on this server owns two
vehicles, because the admin places donor cars and donor trailers and the field
clones from them. "A vehicle this player owns" was being used to mean "this
player's race car", and for half the grid those are two different things.

#### Fixed

- **A driver's trailer teleported onto the grid slot and exploded.** Resolving
  our own car fell back to searching for any owned vehicle and taking the first
  one the engine listed, which for anybody towing something was as likely to be
  the trailer. It was then placed on the start slot while the car it was coupled
  to stayed where it was, and the coupler between them spanned the gap.

  Our car is now the one the driver was last SEATED in, remembered rather than
  searched for, and never a trailer.

- **Tabbing to your own trailer moved other people's cameras.** The camera-cycle
  key does not point at a vehicle, it puts you in it, so every "is this ours?"
  test answered yes and the trailer became that driver's race car. The
  configuration poll then declared the TRAILER to the server; a trailer is on
  nobody's Garage List, so with enforcement on the server refused it and deleted
  it. A vehicle being deleted takes the camera of everyone watching it.

  A towed vehicle is now recognised as one. BeamNG tags every model with a Type,
  and Trailer and Prop are never treated as a race car however the camera is
  pointed. A model with no Type at all is still treated as raceable, so nothing
  modded changes behaviour.

- **A spectator could be handed somebody's trailer to watch.** The "move to the
  next moving car" search ranked on speed alone, and a trailer is moving exactly
  as fast as the car towing it. It skips towed vehicles now.

- **Half a rig ghosted while the other half stayed solid.** Only the reset ghost
  covered a coupled trailer. The pit-stop ghost, the finished ghost and the
  derby respawn ghost each applied to the car alone, so from another client a
  finished driver was a fully opaque, fully solid trailer being towed by a car
  faded to a third of its alpha that everything drove straight through.
  Reported as not being able to see the car attached to somebody's trailer,
  just the trailer driving around.

  All four now go through the rig-wide path, which already existed and whose own
  note warns about exactly this: half a rig passing through a rival while the
  other half hits them is worse than no ghost at all.

- **The grid re-coupled trailers that were never uncoupled, and could latch a
  car to its neighbour doing it.** After every placement the mod spent three
  seconds firing the game's coupler-attach at anyone who had a trailer, on the
  written assumption that re-attaching an attached coupler does nothing.

  It does plenty. beamstate.attachCouplers walks EVERY coupler node on the
  vehicle and arms each one to latch anything with a matching tag inside its
  capture radius, at a strength of 1,000,000, with no already-attached test
  anywhere in it. On a formed grid the next car is a couple of meters away, so
  this was an invitation to latch onto a neighbour, eight times over, and two
  cars joined at that strength come apart violently the moment the countdown
  releases them.

  The premise was wrong as well. BeamNG keeps a coupled pair together through a
  reset or a recovery by itself, which this mod already knew and relied on for
  driver resets; the engine-side trailer respawn handling is live in 0.36, which
  is why the vehicle-collection path in the game's own core/vehicles.lua sits
  commented out with a TODO saying exactly that. And the game's recovery
  teleports through the same setPositionRotation call this mod makes, so there
  was never a reason the grid teleport would uncouple a rig when the recover key
  does not.

  The retry is kept and guarded rather than removed: it now has to be true that
  the rig is actually loose, and the window closes the instant it is not.

## 0.15.3 - The camera stopped deciding whose car this is

Four reports from one multiplayer night. Three of them are the same mistake in
different clothes, and the fourth is the garage handing out a file that only one
person had.

#### Fixed

- **A driver watching another car was credited with that car's laps.** Tab the
  camera onto a rival mid race and the leaderboard moved you up the order while
  your own car sat still, which also pushed everybody you passed down a place.

  `getPlayerVehicle` answers "what is the camera attached to", and the per-frame
  sample every measurement is taken from was reading it. So the gate crossings,
  the progress report, the pit lane gates and the flag proximity check were all
  measuring WHOEVER WAS BEING WATCHED. The sample now resolves ownership through
  BeamMP instead, which is a narrowing rather than a switch-off: a driver may
  perfectly well watch a rival while their own car is still running, and their
  own laps still count.

- **A car freezing or exploding for everyone except its own driver.** The same
  mistake, in the half of the mod that WRITES to a vehicle rather than reading
  one.

  Nine places aimed a teleport or a freeze at the attached vehicle: the grid
  hold, the start-position placement, the blocked-reset restore, the checkpoint
  relocate, the recovery undo, the last-good-position snapshot, the derby stand
  down, the derby's out-of-bounds watch, and every editor placement. Any of them
  landing while the camera was on somebody else pinned or dragged THAT car on
  this client, while BeamMP went on syncing its real position into it. The two
  fight, and the car tears itself apart -- for this client, and for every other
  one whose camera was pointed the same way. Reported as a car revving to the
  limiter and detonating for everybody but its driver.

  All nine now take the driver's own car. `tests/tabbed_camera_test.lua` pins
  both halves: a watched car's laps belong to its own driver, and a watched car
  is never frozen or moved.

- **Garage configs spawned the stock car for everyone except the admin who
  saved them.** A whitelisted entry carried the saved config's PATH, and BeamNG
  takes a path verbatim -- `prepareConfigData` calls `FS:fileExists`, and a
  config it cannot find does not fail, it falls back to the MODEL'S DEFAULT. So
  the file resolved on exactly one machine. Everyone else took an approved car
  and got a stock one, and then, with enforcement on, that stock car did not
  match the entry it was spawned from and was deleted.

  An entry now stores the car's PARTS AND TUNING, which need no file anywhere:
  `buildConfigFromString` takes a table and returns it as the configuration
  directly, the same door an in-session edit goes through.

  The parts do NOT ride the state broadcast -- that carries the whole garage
  list three times a second, and a parts table per entry would be kilobytes a
  tick to describe a list nobody is reading. The broadcast carries a flag saying
  an entry has a car behind it; the car itself is fetched one entry at a time,
  when somebody presses Take.

  **Existing lists need re-capturing.** An entry saved before this release has
  no stored parts and still falls back to its path, which still only works for
  whoever has the file. Driving each car and pressing Whitelist Current Vehicle
  again fills it in -- a re-capture of a car already on the list is no longer
  refused as a duplicate when it has parts to add. Saved garage sets carry the
  parts too, so a series only has to be done once.

- **The drag leaderboard and bracket were invisible to non-admins.** Two
  separate failures under one name.

  The bracket sat inside the Drag tab, which is inside the admin panel, which is
  `ng-if="isAdmin"` -- so the one thing everybody in the tournament wants to look
  at was the one thing only the admin could see. It now renders with the drag
  standings, on the same gate: an admin gets it in drag mode, a driver gets it
  whenever a ladder is running. Nothing about the bracket itself changed.

  The standings were already reachable but never had a field to show. The ladder
  is pushed only when it CHANGES, and the only pull was behind the admin tab
  row, which a driver does not have -- so the phase arrived on the next pass
  broadcast and the entrants never did. The ladder is now pulled on app mount
  and again on joining a server, so a driver arriving three rounds into a
  meeting sees the board they are racing in.

#### Changed

- The two "no strip loaded" / "no ladder yet" empty states on the drag board are
  admin-only now. They are instructions to press buttons a driver does not have.

## 0.15.2 - A way to ask why the inputs are dead

#### Added

- **`raceManager.inputDiag()` in the console**, for a report that has now come in
  twice and cannot be reproduced on demand: steering and reset dead on a
  controller while the keyboard has full control.

  It prints the session and derby state, which of the five action-filter groups
  this mod believes it has armed, and SEPARATELY what the engine reports as
  blocked for every action those groups cover. Then it names steering, throttle
  and the three reset actions one line each, split into the pad name and the
  keyboard name, because a dead controller beside a live keyboard IS that split
  and the two halves are different actions.

  Three answers come out of it and they are different bugs in different places. A
  group this mod has armed is this mod. A group it has NOT armed whose actions
  the engine still blocks is somebody else's filter -- BeamNG has its own and so
  does BeamMP. And a build with no `isActionBlocked` to ask is one where every
  filter call this mod makes may have been doing nothing all along, which is its
  own answer.

  Worth writing down, because it is what the first investigation got wrong: every
  one of the five groups is recomputed from live state on EVERY FRAME. None of
  them can be left armed by a missed broadcast, because the next frame releases
  it. So when inputs are dead the question is never "did a filter stick", it is
  "which piece of state is wrong" -- and the report that prompted this was of
  inputs that came back after spawning through the vehicle selector, which no
  per-frame filter of ours could have survived.

## 0.15.1 - The wreck stays a wreck, and the pace lap waits for the line

#### Fixed

- **The pace lap dropped its green at checkpoint 1.** A regression from 0.15.0,
  and the mistake is worth more than the fix. On an out lap the client reports
  its distance to the START/FINISH LINE while the checkpoint count beside it
  reports progress along the route, which reads like two halves of one payload
  disagreeing. It was "corrected" to measure the armed gate like every other lap.

  It is not a disagreement. A pace lap is mechanically an out lap, and
  `paceLapWatch` waves the green off that number as metres-to-the-line. Measuring
  the armed gate instead, the arming latch tripped on the run to checkpoint 1 and
  the green fell there: a formation lap that ended at the first corner.

  Reverted, and both sides now say why the field is what it is.
  `tests/out_lap_line_test.lua` asserts the number rather than leaving the only
  statement of it in a comment -- the server-side pace test feeds the telemetry
  in by hand, so it could never have seen which gate the client measured.

- **An eliminated derby car got its handbrake back.** Elimination releases it on
  purpose: a wreck is meant to be an obstacle the survivors can shove, and one
  bolted to the arena floor is a wall instead. The END-OF-DERBY stand-down
  applies it, also on purpose, so a settled result cannot be driven into while
  the arena stays up for the cool-down. The stand-down went to every client,
  including the drivers already out.

  Worst on the LAST elimination, which is the one that decides the derby: the
  same broadcast says "you are out" and "the derby is over", so the release and
  the re-application landed within a frame of each other and the handbrake looked
  like it came back on its own.

  The stand-down now skips a driver who is out, and it is called BELOW the block
  that reads this driver's status out of that same payload rather than above it.
  It used to run first, so on the one broadcast where it mattered it was deciding
  against the previous tick's answer.

- **The engine went on revving after an out-of-bounds timeout.** The two derby
  timers are identical on the server and nearly identical on the client, and what
  separates them is physical: a car put out for NOT MOVING has nobody holding
  anything down, so zeroing the pedals once settles it. A car put out for leaving
  the arena was being driven a second ago with a foot on the floor.

  A filtered action keeps the value it had when the filter armed, so setting the
  throttle to zero once cannot beat a pedal that is still held -- only the
  propulsion filter can, and it was armed for the end-of-derby stand-down alone.
  The one case with a held pedal was the one case not filtered. It is armed for a
  derby elimination now, and lifts with the spectator lock.

- **The ignition cut was guarded one level too shallow**, on the same path. It
  tested for `setEngineIgnition` and reached it through
  `controller.mainController`, so on the very vehicle the guard was written to
  protect -- one with no main controller -- the guard itself threw on the index
  before it could refuse. `queueLuaCommand` posts a string into the vehicle's own
  Lua VM, so the error surfaces there and the pcall on this side sees nothing:
  the ignition silently stayed on.

- **The release workflow could not finalize its own build artifact.** An explicit
  permissions block sets every scope it does not name to none. `contents: write`
  is enough to push the tag and create the release, which is why the release
  always worked and the run went red anyway for the optional step after it.
  Finalizing an artifact needs `actions: write`.

#### Added

- **`tests/derby_wreck_test.lua`**, because nothing looked at the car. derby_test
  covers who is out and why; derby_lives_test covers the client's timers and what
  they report. What a driver actually experiences when they are knocked out -- is
  it frozen, is it on its handbrake, is the engine still running -- had no test at
  all, and both of the derby bugs above lived in that gap.

## 0.15.0 - A password for running the night, and one for owning the server

#### Added

- **Two permission tiers, and one login box that still takes either.** Running
  a race night and owning the server stopped being the same job. A league hands
  its race directors a password so somebody other than the owner can run a
  Tuesday; until now that password was the whole of the security model, and
  whoever could start a race could also rotate the master password, wipe every
  results file on the server and delete a layout that took an evening to drive.

  Three things, none of them undoable, all of them one mis-click from a control
  sitting in the same panel as Log out.

  | | Admin | Moderator |
  |---|---|---|
  | Sessions, grids, flags, cautions | yes | yes |
  | Race, quali, reset and garage settings | yes | yes |
  | Build, save and load layouts | yes | yes |
  | Cup, derby, drag ladder | yes | yes |
  | Clear your OWN copies of the results | yes | yes |
  | Change either password | yes | **no** |
  | Clear Results Cache (the server's files) | yes | **no** |
  | Delete a track layout, derby arena or garage set | yes | **no** |

  What an admin keeps is exactly what has no undo. **Delete Garage Set** is on
  that list for the same reason deleting a layout is: a set is a whole field
  captured car by car. **Clear Garage** is not, and that is not an
  inconsistency -- it empties the live list, which any saved set puts straight
  back. **End Cup** stays open to a moderator too.

  The server enforces all of it rather than trusting the panel to hide the
  buttons, and the refusal goes down a channel of its own: reusing
  `RM_LoginResult` would have carried the client's admin flag with it and logged
  a moderator out of a session they are entitled to, mid evening, for pressing a
  button.

  The header badge says which you are: green ADMIN, amber MODERATOR, and the
  panel explains in a sentence why three controls are missing rather than
  leaving a director to conclude it is broken.

- **Nothing changes on a server that never asks for it.** The moderator
  password ships EMPTY, which means off, and the password already in
  `config.json` is the admin one and keeps every right it had. Nobody is locked
  out of their own password field by an update.

  To hand out the narrower one, log in as admin and fill in **Moderator
  password** in the ⚙ tab. Leaving the box empty and pressing Set Moderator
  turns the tier off again -- an empty password never matches, including when
  the login box is submitted blank, which is the case a plain string compare
  says yes to. An empty ADMIN password is still refused: there is no way back
  from that one short of editing `config.json` by hand.

  Turning the tier off signs out anybody currently at it. A ROTATION still
  does not, and that asymmetry is deliberate: an admin changing a password mid
  evening must not boot the race director out of the race they are running,
  but a session sitting at a tier that no longer exists is the one reading of
  an emptied box nobody meant.

  Already handed your password to your race directors? They now hold the admin
  one. Set a new admin password, then put the old one in the moderator box, and
  the people who already have it drop a tier without being sent anything new.

- **+ Add Set** in the Garage panel: a saved garage set MERGED into the approved
  list instead of replacing it. A league running two classes together had to
  whitelist the combined field car by car and then keep that combination as a
  third set, which goes stale the moment either of the real two is corrected.
  Load GT3, add Touring, and the field is built out of the sets already being
  maintained. Class tags ride on the entries, so the merged list is already
  grouped.

  Three rules, each of which refuses out loud rather than doing something
  quietly. **Both sets must be the same Parts/Strict mode** -- the two rule cars
  differently, so adopting either one would silently re-rule half the field.
  **Cars already listed are not added twice**, tested on the full signature, so
  two tunes of the same parts stay two entries rather than being collapsed into
  one and taking a car off the menu a driver spawns from. **A merge that would
  pass the 60-entry cap adds nothing at all**, because a field that looks loaded
  and is four cars short is found when a driver gets deleted on a race night.

  Adding to an empty list is a load, mode included: there is nothing to disagree
  with and nothing to merge into. A plain Load still crosses modes freely, since
  it replaces everything and leaves no half of the field under the old rule.

- **Clear My Results**, next to Clear Results Cache and deliberately not behind
  the same tier. The server's copy is the league's record and this never
  touches it: it deletes the copies written to THIS PC when a session closed,
  counts what actually went, and says so. A race director tidying up after an
  evening should not need the admin password to do it.

  Two presses, like its neighbour. For a director without server access those
  copies are the only results file they have.

#### Fixed

- **A qualifying out lap ended on a bare start/finish crossing.** Start
  qualifying, clear slot 1, turn round, cross the line, and the out lap was
  announced complete with ten gates never driven. Timing then started on a lap
  the driver had not lined up for.

  This is the second time around for this rule and the reason there is no
  version of it left. The line used to end an out lap from wherever the driver
  had got to, on the reasoning that a lap nobody scores has nothing to police:

  - the first version accepted it unconditionally, so on an ordinary circuit,
    where the grid sits just behind the line and the line is therefore the FIRST
    gate a car meets, out laps ended seconds after the green with nothing
    driven. From a live log: 2.1s, 2.4s, 4.4s, 5.6s. A formation lap is
    mechanically an out lap, so the same crossing dropped the green the instant
    the leader rolled over the line;
  - the second required one cleared checkpoint first, which fixed those and left
    the same bug one gate further along. That is the one reported here.

  The shortcut is gone rather than tightened again. What made it wrong was never
  the threshold: it ended a lap on a gate the driver was not being sent to, and
  the renderer lights `armedWp`, so the lap ended on a gate that was not lit.
  That mismatch is how it was spotted, and it is a mismatch at any threshold.

  Nobody is stranded without it. A car gridded past slot 1, which a head-on
  layout does, clears nothing on its way to the line and simply runs on to slot
  1 to start its lap there. A longer out lap, never a backwards one. A sprint
  stage cannot reach the rule at all, because point-to-point owes no out lap.

- **The out lap's distance report was pointed at the armed gate.** On an out lap
  it measures metres to the START/FINISH LINE while the checkpoint count beside
  it measures progress along the route, which reads like two halves of one
  payload disagreeing, so it was changed to measure the armed gate like every
  other lap.

  **This was wrong and it broke the pace lap.** See 0.15.1, where it is reverted
  and the reason is written down on both sides of the wire.

#### Changed

- **The seven names the tiers needed became one `auth` table.**
  `server/RaceManager/main.lua` compiles within a handful of slots of Lua's
  200-local ceiling and the one past it does not warn -- the plugin simply
  fails to load. Two passwords, two role names and three predicates as separate
  top-level locals spent most of what was left; as one table they cost a single
  slot, and the file has the same headroom it started the release with.
  `authenticatedPlayers`, `isAuthenticated` and `requireAuth` keep their own
  names, because a hundred and twenty call sites and two modules already say
  them.

- **`authenticatedPlayers` holds a role string instead of `true`.** Worth
  saying out loud because of how the near miss fails: a role is truthy but is
  not `true`, so an `== true` comparison left behind in `isAuthenticated`
  refuses every command from everybody -- the whole mod dead, behind a login
  that reports success. `tests/permissions_test.lua` opens with that case.

## 0.14.2 - The Drag panel stops greeting everybody who joins

#### Fixed

- **The Drag panel was shown to everybody, logged in or not.** Every driver
  joining a server got the format buttons, the lane count, the staging rules
  and Build Ladder, without ever pressing Login.

  `isAdminTab()` answers WHICH TAB IS OPEN and nothing else. What carries
  `ng-if="isAdmin"` is the `.rm-admin-body` wrapper every other panel sits
  inside, and this one had been placed after that wrapper closed. Nothing
  about the markup looks wrong at either end -- the only thing separating a
  gated panel from an ungated one is a closing div two hundred lines away.

  **Nothing was actually reachable.** Every admin handler in the drag module
  calls `requireAuth` on arrival, so the buttons were refused by the server;
  this was controls on screen that should not have been, not a way in.

  `tests/ui_bindings_test.lua` now checks that every `isAdminTab` panel falls
  between the wrapper opening and closing, and names the ones that do not.

## 0.14.1 - The time slip stops outliving the pass

#### Changed

- **The pass result in chat carries the trap speed.** It is the third of the
  three numbers a pass produces and the one people call out to each other, and
  it was the only one that never left the driver's own screen. The three are
  labelled now rather than slash-separated: "0.137 / 8.446 / 162.4" needs you
  to know the order before it means anything, and two of the three are seconds.

#### Fixed

- **The time slip outlived the pass, the ladder and the tab.** It was written
  as a state and it is a result: pushed once when the pass ended and then left
  on screen. An admin on the Race tab was still being shown an elapsed time
  from twenty minutes earlier, over a panel that had nothing to do with it.

  It has a lifetime now, and every path that means "there is no run to show"
  takes it down early: a new pass staging, a waved-off pass, and the ladder
  going idle. That last one is the path that matters, because after a practice
  pass the phase IS idle, which is exactly where the Clear Ladder button is
  disabled and so could never have been the thing that tidied up.

- **A red light was visible for one frame.** The lights block re-asserted the
  staged bulb on every frame of the pre-roll, painting over the red one the
  launch had just lit. A red light stays red for the rest of the run now,
  which is what a tree at a strip does.

- **A car that left during the pre-roll could not foul, and was timed from a
  rolling start.** The launch anchor was taken when the lights started, which
  is right under hold staging -- the car is frozen until then and cannot have
  moved -- and wrong under roll-up, where it has been free since it was
  placed. The anchor is the stage beam now, taken when the car rolls into it
  and kept current while it sits there, so staging deeper still works and
  leaving early is seen.

#### Added

- **`tests/drag_client_test.lua`**, because the client half had no coverage at
  all and has now produced three bugs. Every other suite here tests the
  server, which is where the rules live -- but the client is where the tree,
  the beams and the timing are, and none of that needs a vehicle to
  demonstrate. The module takes everything it touches through `init(host)`, so
  it loads headlessly against four stubbed globals and a position this test
  moves by hand.

## 0.14.0 - A drag strip with a bracket on it, and the drivers waiting for their heat stop being an obstacle

#### Added

- **Drag racing: a tournament ladder, run down the strip you already built.**
  A third game mode beside the races and the Demo Derby, isolated the same way -
  its own server events (`RM_Drag*`), its own broadcast channel, its own panel,
  its own board and its own results file. A ladder never touches qualifying or
  race state, and nothing racing does can disturb a pass.

  **The strip is a point-to-point layout, and that is the whole of it.** A
  sprint stage is already driven once from the first gate to the last; its last
  gate is a finish line the client detects with the same test it uses for a lap,
  and its start positions are the lanes. So there is no second track editor:
  build a two-gate sprint stage in **Track** with one start position per lane,
  save it, load it, and it is a drag strip. The same file still races as an
  ordinary sprint stage.

  **Three tournament formats.** *Single elimination* sends you home on one loss.
  *Double elimination* drops you into a losers bracket instead, and gives the
  entrant who reaches the final undefeated the reset they are owed if they lose
  it. *Points shootout* knocks nobody out on a single pass: everyone runs every
  round, scores by finishing position, and a configurable **cut** takes the
  bottom off the board between rounds.

  **Two to eight cars on the line, and any number of them through.** One
  through from two lanes is the classic ladder. **Four through from eight is
  "top half of the shootout goes on"**, which is the shape a club night actually
  runs. The pass that decides the tournament advances exactly one whatever the
  setting says, so the ladder always ends.

  **The draw is a bracket sheet, byes included.** Seeds are distributed
  serpentine, so two lanes produce exactly 1 v 8, 2 v 7, 3 v 6, 4 v 5, and eight
  lanes spread the quick cars across the shootouts instead of stacking them into
  one. An odd field gives the bye to the top seed, and a bye is a real pass: the
  entrant stages, runs and puts a number on the board, and advances whatever
  happens to them on the way down.

  **Seeded at random, on join order, or off qualifying** - and the last of those
  needs nothing new, because a point-to-point layout timed once *is* a
  qualifying pass. Run a qualifying session on the strip and the ladder draws
  itself off the times.

  **A christmas tree, and a red light that means something.** Sportsman or pro,
  with a randomised pre-roll so the lights cannot be anticipated. **The hold
  comes off at the first amber, not at the green**: a staged driver is free to
  go whenever they like, and going early is a foul that loses the pass rather
  than something the game prevents. A car frozen until green cannot red-light,
  which would quietly delete half of what a drag race is. The run still counts -
  a red light still puts an elapsed time on the board, and still loses to
  anybody who left legally.

  **The lights run on each driver's own machine.** A reaction time is decided in
  the third decimal place, and timing one against a server tick measures the
  network: whoever sat furthest from the box would post the worst light however
  well they drove. The server sends the *shape* of the tree - the pattern, the
  pre-roll it drew, this lane's head start - and every client runs the same
  lights against its own clock. Same trade the lap timer already makes. It costs
  two cars being a few tens of milliseconds out of step on screen, and buys
  every number the pass is decided on having been measured the same way.

  **Reaction time, elapsed time and trap speed** per lane, ranked on who got
  there first. Four tiers, and no run in a lower one ever beats a run above it:
  a clean pass, a breakout, a red light, then no time at all.

  **Bracket racing, in the sense the strip means it.** Switch dial-ins on and
  every entrant declares the time they expect to run; the slower car leaves
  first by exactly the difference, so both should arrive together and the pass
  is decided by driving rather than by engine. The handicap is the *whole tree*
  and not a hold after the green - a driver with a head start simply sees their
  own tree start later and launches on their own green, because showing somebody
  three ambers and then not letting them go is the one thing a staged driver
  cannot be asked to ignore. **Breakout** makes running under your own dial a
  loss however quick it was, and between two of them the smaller mistake wins.

  **The ladder survives a restart.** It is written to `dragLadder.json` on every
  change and comes back at boot with every record and every round. The pass in
  front of you deliberately is not: the cars are no longer staged and the tree is
  no longer running, so it comes back at the pass boundary before it and gets
  run again. Entrants are rebound **by name**, a narrow and deliberate exception
  to the rule that a BeamMP name is never an identity - inside a tournament
  already running, the alternative is a driver who reconnected and can no longer
  race the ladder they are in. No championship points hang on it.

  **You roll up into the beams.** Stage puts the car a few metres short of the
  line and leaves it free; the driver creeps forward until the pre-stage bulb
  catches and then the stage bulb, which is what staging actually is. Roll too
  far and you drop out of the beams again, so an overshoot is fixed by backing
  up rather than by waving the pass off. It is also what makes the two blue
  bulbs mean anything: they used to light the instant the tree appeared, which
  made them decoration on a car that was frozen on the line anyway.

  **Hold** is still there for an eight-wide shootout, where waiting for eight
  people to creep is most of the evening: placed on the line, frozen, staged on
  arrival.

  **The tree comes down by itself, or on Run, and that is a setting** because
  both are useful. Automatic fires once every lane is in the beams, after a
  short settle so the last car in gets the moment everybody else got -- the
  starter's job, and the right answer for a forty-pass evening. Manual is what
  you want on a strip nobody has run yet. **Run works either way**: under
  automatic it is the override for the driver who will not stage, which is the
  job the courtesy stage rule does at a real strip. A courtesy stage timeout
  drops the tree on whoever is in the beams, so an unattended server cannot sit
  on one pass for ever, and a car rolling back OUT of the beams cancels the
  pending tree rather than having a green dropped on it mid-manoeuvre.

  **The strip closes for a pass, and only for a pass.** Everybody not in the
  one being run stands down while cars are on it, and has their car back the
  moment it settles. Being knocked out costs nothing: a derby ends minutes after
  your elimination so standing you down until it does is free, but a ladder runs
  for an hour and losing round one should not mean forty minutes in freecam.

  **A finished tournament writes `drag_results_*.txt`**: the rules it ran under,
  the finishing order for the whole field with each driver's best ET, best light
  and best trap speed, then the ladder round by round with every lane's run.

  **A finished tournament banks a cup round**, on a points table of its own
  beside the race and derby ones. A drag meeting is not a ten-lap race -- the
  field is whoever turned up, the winner made four passes and the driver
  knocked out first made one -- so what it is worth is a league decision rather
  than an assumption. The whole finishing order scores, not just the drivers
  who reached the final. Two bonuses come with it and they are routinely won by
  different people: **Event Win** to whoever took the ladder, and **Low ET** to
  whoever made the quickest single pass of the meeting, red light or not.

  An empty drag table means drag racing is not part of that cup and means it
  completely, bonuses included -- the rule qualifying and the derby already
  follow. A cup started before this existed falls back to its race table rather
  than to nothing, because reading a missing table as "worth zero" would decide
  something nobody said.

  **A practice pass**, for the two occasions a bracket cannot help you. One run
  down the strip that scores nothing: everybody eligible, up to the lanes the
  strip has, staged and timed exactly as a real pass. It works with **one
  driver**, which is most of the point -- a bracket needs a field, and until one
  turns up there is otherwise no way to find out whether the finish line is
  where you think it is. And it is where a dial-in comes from: declaring the
  time you expect to run on a strip you have never seen is a guess, so the
  dial-in box offers to take the elapsed time you just ran.

  It writes nothing down -- no win, no loss, no elimination, no best-ever
  number, no round on the ladder -- so one can be run between rounds without the
  tournament noticing.

  Two new files, one each side, on the derby's pattern:
  `server/RaceManager/drag.lua` and
  `lua/ge/extensions/raceManager/drag.lua`. The server plugin's main chunk pays
  **no** locals for it - the three names that cross the boundary hang off
  `race`, and the module handle lives inside a `do ... end` block - which
  matters, because that chunk had five free slots and going over does not warn:
  the file stops compiling and the whole plugin is gone.


#### Fixed

- **The christmas tree covered the controls.** It was built as a full-window
  overlay like the countdown, and that is wrong for this one: a countdown lasts
  three seconds with nothing to press, while a tree is up from the moment the
  cars stage until the moment they leave, with Run and Wave Off underneath it
  the whole time. `pointer-events: none` made it worse rather than better --
  the buttons were clickable and invisible. It is a strip down the right edge
  now, and covers nothing.

- **Every car staged for a drag pass was placed against an empty table.**
  `track.startPositions` is REASSIGNED when a layout loads rather than cleared
  in place, so the reference the drag module captured at init stayed pointing
  at the table the mod booted with. It reads as "Start position 1 is not placed
  on this track" on a strip that plainly has two, which sends you looking at
  the track editor. It comes through a getter now, as the route already did.

  The derby is handed the same table the same way and always has been. It never
  reads it -- an arena carries its own start slots -- so that was a trap rather
  than a bug, and it is a getter too now.

  **`tests/wiring_test.lua` checks this class of mistake from now on**: a module
  init may not take a `track` field by reference if the extension reassigns it.
  It reads the reassignment sites out of the source rather than trusting the
  comment beside them, which is exactly what was wrong here -- the comment
  asserted the table was cleared in place.

- **A driver waiting for a later heat was solid, and could end somebody's race.**
  A heat grids its own drivers and leaves everybody else exactly where they are,
  with a car, full controls and nothing to do for eight laps. Nothing ghosted
  them, so the racing line was open to anyone in heats two and three.

  They are ghosts now, both ways: `finishedRoster` &mdash; the authoritative list
  every client ghosts &mdash; names every `waiting` driver, and the grid marks
  them `bystander` so the race is intangible to them as well. Nothing is taken
  away: they keep the car, the controls and the run of the map, and can drive,
  park and watch as they like for the whole heat. The list is built from the
  `grid` phase now rather than from the countdown, because the hold can stand for
  minutes and a shove there costs a front-row start.

  **The same hole covered Sit Out and mid-session joins.** Both set `bystander`,
  which ghosts the field on that driver's own client and did nothing on anyone
  else's &mdash; so they could not be hit, and could still hit. Naming them in
  the roster makes all three mutual.

- **A heat's results file listed the whole server.** The race classification is
  built from every connected record, so heat 1's file carried the eight drivers
  waiting for heats 2 and 3 as DNFs, and the session awards were computed over
  them. It is built from the drivers who started the session now. The qualifying
  table above it is unchanged: heats are drawn from it and qualifying is never
  split.

- **A cup banked a round against drivers who watched the heat.** `cupEntryFor`
  creates an entry for anyone in the classification, so one heat enrolled the
  whole server and filled the standings with people who had not raced. Under a
  DNF rule of **Classified** or **Held** it was worse than untidy: a driver
  waiting for heat 3 scored championship points for heat 1, at their place in a
  classification they were only in by accident.

## 0.13.2 - The Garage List rules on the car you are actually in

**Re-capture your Garage List after updating.** Every stored entry was captured
from a source that could not hold still, so the signatures on disk describe
something no car reliably reports. Clear the list and whitelist again.

#### Fixed

- **The approved car was deleted and the unapproved one was not.** Two separate
  faults pointing opposite ways, which is why it read as the list simply not
  working.

- **A car's identity wandered, so Take could not stick.** `core_vehicle_partmgmt`
  was asked for the parts first, and it answers about whichever car it considers
  CURRENT, from the parts UI's view of it rather than the spawned car's. Since
  this code learned to read `partsTree` that source always answered, so the
  per-vehicle store underneath it was never reached: twenty four declarations in
  one session, every one from the part manager.

  What it cost, off that session: one untouched wendover declaring
  `pd=116:3577:3532314344:715134229` and `pd=116:3577:3265219531:1357188818`
  alternately. Same 116 parts, same 3577 bytes, two hashes, back and forth. A
  car whitelisted on one answer is refused on the other, and re-capturing cannot
  help, which is what the "THE SIGNATURE MOVED" line has been reporting for two
  sessions. `getVehicleData` is asked BY ID now, so it cannot drift onto another
  car or onto the menu's pending state. The part manager stays as the fallback
  for builds where the per-vehicle store is empty.

- **Swapping the Garage List left the cars already out there alone.**
  `garageRejudge` worked out each driver's new verdict and stopped: every removal
  lived in the declaration and spawn handlers, and a client only re-declares when
  its OWN car changes. So loading a series that did not cover somebody left them
  driving it, legally, while the panel promised "unapproved cars are deleted for
  everyone, admins included". It now acts on the verdict it reaches.

  **Once, on the transition**, because that function also runs on every capture,
  removal and mode switch, and a driver already refused has had their car deleted
  and been told why. **Not mid-session**: loading a set is already refused while a
  session runs, and pulling cars out from under a running field is worse than the
  offence, which is what the countdown audit is for.

## 0.13.1 - Saving one track stops rewriting every track

#### Fixed

- **A save wrote every map's file, not the one that changed.** 29 files and
  700 KB on a real server, every save, every one stamped the same second so
  nothing showed which track had actually been touched. Each map is serialised
  and compared against the bytes on disk now, and only the ones that differ are
  written.

  These files are meant to be opened and hand edited, so the writer stays in
  text mode on both sides rather than switching to binary: on Windows they keep
  CRLF like every other Windows text file, and reading converts it back, so the
  comparison is still exact. Binary would have stripped the line endings off all
  29 files on the first save after upgrading, for nothing.

- **One corrupt track file could delete another track, permanently.** The
  cleanup at the end of a save removes any track file with no layouts in memory,
  because that is how a map whose last layout was deleted loses its file. A file
  that fails to PARSE is also absent from memory, for an entirely different
  reason, and the same rule deleted it. One unreadable file plus one save on an
  unrelated map destroyed a track for good.

  Deletion is now limited to files this process actually read and understood.
  An unreadable file is left byte for byte alone, and the log says so, so it can
  be repaired and its tracks come back.

- **A write no longer truncates the live file before it has anything to put
  back.** `io.open(path, 'w')` empties the file first, so a crash or a full disk
  in that window left a truncated file, which does not parse, which used to be
  deleted by the rule above. The whole loss began with a mode character. New
  text goes to a `.tmp`, is read back to prove it landed whole (a short write
  from a full disk does not raise, it just produces a shorter file), and only
  then replaces the file. A `.tmp` left behind is a write that failed and is
  kept deliberately: at that point it holds the only good copy.

## 0.13.0 - The pit lane, a Quali tab, and a cup you can pause

*Rolls up everything since 0.12.1. The numbers 0.12.2 through 0.12.9 have
sections in this file and commits in the history but were never tagged, so
no artifact ever carried them; they are folded in here rather than left
looking like releases somebody could go and download.*

#### Added

- **A pit entrance gate, and the lane behind it.** While racing a driver sees
  one gate at the lane's mouth: two poles, a translucent panel and an up arrow,
  the joker gate's own shape because that is a shape drivers have already
  learned. Crossing it brings the stalls on screen; an exit gate takes them away
  again, and is drawn only from inside so it is never furniture on the racing
  line.

  On a twelve-stall lane that is pit furniture down from **36 draws a frame,
  all race**, to **3** until somebody actually pits.

  **Missing the exit gate is harmless.** Clearing any route checkpoint also
  leaves the lane: a driver back on the racing line has plainly left, and
  without that they would carry a lane of markers to the flag with no way to be
  rid of them.

  The three pit lists are boxed as one category in the track editor, **PIT:
  Stalls / In / Out**, because they are one feature and read as three peers of
  Branch and Marker when they were not.

  Place both in the editor under **In** and **Out**. Both are
  optional, and a track with no entry gate draws every stall for the whole race
  exactly as before, so existing layouts are untouched.

- **A pit lane marker symbol**: a drawn letter P, for signage on the approach.
  Drawn rather than written, for the reason the other symbols are: debugDrawer
  text does not shrink with distance, so a glyph readable in the editor is a
  speck where a sign actually has to work.

- **Show Results Path**, beside Clear Results Cache. The server resolves where
  it keeps its results and reports it to admins, so the folder can be pasted
  into a file manager.

  It reports rather than opens, and that is measured. `Engine.Platform.exploreFolder`
  resolves through BeamNG's virtual filesystem and refuses anything outside it:
  `Failed to get real path for: C:/BeamNG Server/.../Data/results`. It fails
  internally rather than raising, so a `pcall` around it returns true and the
  first version of this logged "opened" for something that had not happened.
  The call is gone; it only bought a red engine error per press.

  Clear Results Cache has no such limit because it is the opposite shape: it
  asks the server to delete its own files and never touches a path client-side.

- **Every admin gets their own copy of the results.** A league's race admins are
  often not the people with the box: no console, no filesystem, no way to read
  the one file the night produced. The server still writes its own copy and that
  stays the record; the same text now also goes to whoever is logged in as an
  admin, and their client saves it under BeamNG's own folder.

  **My Results** opens that folder, and it genuinely opens: it is inside the
  game's user folder, which is the only kind of folder BeamNG will open. Capped
  at 60 KB, because this crosses BeamMP as one event and a results file grows
  with the field; over the cap the admin is told to use the server's copy.

- **Pit stalls are two poles and a stop line, and every stall is drawn.** A
  stall used to be a walled box with a translucent floor, and only the nearest
  one was drawn in full. Over tarmac that floor read as tarmac, so a driver
  found each stall by arriving at it.

  Poles read down a pit lane. They stand on the stall's centre line, which is
  where the car is meant to come to rest, so the marker points at the answer
  rather than outlining the room. `pit.inside` still tests the full width and
  depth: what changed is the drawing, not the rule.

  Cheaper per stall too, three draws against eleven; the whole lane now costs
  less than twice what one box did. The frame budget reads "24 plus three per
  stall", so putting the box back on every stall fails it by more than double.

#### Changed

- **Qualifying gets its own tab.** The Grid tab was holding three separate
  things: how qualifying runs, how heats run, and how the grid is filled. The
  first of those was filed under a tab named for the thing it feeds rather than
  the thing it configures. Quali now carries Ghost quali and the lap-or-time
  allowance; Grid keeps heats, transfers, seeding and the starting order,
  because those all answer "who lines up where".

- **The gear tab is called Admin.** It was a gear to save width at 560px, but a
  gear is where people look for app settings and this tab is the server's: the
  password, the results, the session. The row wraps rather than clipping, so the
  cost is a second line at the narrowest widths.

#### Fixed

- **The shape symbols were unreadable, and it was the stroke, not the drawing.**
  The U turn, both forks and the new P came out as cyan smears with a ragged
  black edge. Mark thickness is a fraction of the mark's own size, which is
  right for the tiled chevrons and wrong for these four: a shape is drawn as ONE
  symbol at `min(width, span) * 0.42`, several times the size of a 3 m chevron
  cell, so its outline scaled with it. On a twelve metre board that outline was
  **3.2 m thick** inside a ten metre symbol, wider than the gaps the symbol is
  made of. Shapes take their own thinner ratio now and land near the chevron's
  weight in metres rather than in fractions of themselves.

  The U turn is also square rather than arced. Every stroke is a filled quad
  with both ends extended by half its thickness so mitres do not open up, and
  the old arc was four segments each SHORTER than its own extension, so each was
  drawn near three times its true length and the four overlapped into one blob.

  **Nothing above caught this.** The marker checks counted triangles, proved
  they had area, proved both passes were present and proved the cache held, and
  all of it passed while the symbol was illegible in game. `draw_test` now
  measures outline area against the symbol's OWN bounding box, which needs no
  assumption about how large the board made it and is the same number at every
  size. At the old ratio the four carry 105% to 133% of their footprint in ink:
  more ink than symbol, with nothing left to see through.

- **Pit poles can be raised.** They took their height from `TUNE.PIT_WALL_H`, a
  fixed 1.4 m that was the right size for the WALLS of the box they replaced and
  far too short for a pole: the markers lay on the ground with nothing on the
  layout able to lift them. The height comes from `gateDims` now, the same call
  every checkpoint uses, so the track's height control raises a stall too.

- **Dropdown menus no longer run off the bottom of the app.** They open downward
  from their trigger, and the practice picker sits on the last row, so its list
  was cut off with nothing to scroll into. They now flip above the trigger when
  there is no room below and more room above. Fixed in the shared helper, so all
  five pickers get it.

- **A freshly logged-in admin now receives a targeted state.** The per-player
  fields ride targeted sends only, and the app asks for one when it MOUNTS,
  which is before anybody logs in. So an admin never received one while
  authenticated: Show Results Path stayed hidden on a server that had the path
  all along. Any future per-player field would have hit the same trap.

- **Pausing cup scoring no longer reads as ending the cup** (shipped in 0.12.2,
  which was not released).

- **Pausing cup scoring no longer reads as ending the cup.** The Scoring button
  clears one flag and keeps every point, which is what it is for: switch it off,
  run a one-off race that scores nothing, switch it back on. But the whole panel
  was gated on that flag, so a paused cup was indistinguishable from no cup at
  all. The standings went off screen, the header read "No cup running", and the
  only action left was **Start New Cup**, which discards the season that had
  just been paused. The way back looked exactly like the way to lose it.

  The header now says `PAUSED, points kept` with the cup's name and rounds, the
  standings stay on screen, a **Resume Scoring** button appears, and Start New
  Cup over an existing cup is behind a confirm that names what it would delete.

  Nothing about the data changed: a paused cup was always intact, and pressing
  Scoring again always brought it back.

#### Worth knowing (no change)

- **Cup results are already saved.** Each race's results `.txt` carries that
  round's points and the running standings, and Clear Results Cache clears them
  with everything else.
- **Resetting a race banks nothing.** Points are banked only when a session
  finishes. Reset does not finish one, so start a race, reset it, and the cup is
  untouched. End Session *does* finish it, so End Session then Reset leaves the
  round banked; the manual adjustment ledger is the way to correct that.

## 0.12.1 - A release that contains the version it is named after

**Supersedes v0.12.0, which does not.** That tag was applied one commit early,
onto a tree still stamped 0.11.0, so the release published under it is a 0.11.0
build: none of 0.12.0's work is in it. Use this one.

#### Fixed

- **The release workflow can no longer name a release after a version it does
  not contain.** It used to bump a tag with `github-tag-action`, which computes
  the next number from the newest existing tag and applies it to whatever commit
  the run is on, while the five build stamps in the source are edited by hand.
  Nothing compared the two. The source is the authority now: the release is
  named by `RM_BUILD`, all five stamps must agree before anything is built, and
  a tag that already exists on a different commit is a hard stop rather than a
  silent overwrite. The version dropdown is gone with it, because there is
  nothing left to choose.

- **The rest of the out lap messaging is out of a race.** 0.12.0 removed the
  notices and the chat lines; this removes the readouts that were still saying
  the same thing elsewhere on screen: the `NOT TIMED` and `TIMING FROM HERE`
  chips in the header and the driver bar, the `LAP 1: NOT TIMED` badge, the
  `OUT LAP` cell on a race grid, and the lap-cell tooltip. Qualifying keeps all
  of them, because there the lap genuinely does not count.

  The `PACE LAP - HOLD - 40 MPH` badge and `PACE` in the Lap column stay: those
  are pace-lap instructions and per-driver state, not "your lap was not counted".

## 0.12.0 - The Garage List that works, a server roster, and the out lap

### The Garage List

- **The parts lock finally locks.** It had refused every car it was ever shown
  on a live client, and the panel said why in four numbers:
  `[partmgmt=0, vehData=0, car=0, pc=31]`. Nothing was missing. BeamNG keeps a
  vehicle's parts in `config.partsTree`, and `config.parts` on that same table
  is empty; this mod only ever read `parts`. Confirmed against BeamJoy, which
  reads `partsTree` off the same call and works in production.

  Two more had to move before it worked, and either alone still reads as "the
  lock blocks nothing": the vehicle VM answers `0:0:0:0` for its parts, and that
  empty answer was discarded too late, so it outranked a full parts list; and
  BeamMP's spawn record is a snapshot taken when the car appeared, applied
  unconditionally, so a part swapped afterwards was invisible.

  **Paint Design, License Plate Design and paint are free in every mode.**
  Parts blocks parts and allows tuning. Strict blocks both.

  Existing `garage.json` entries no longer match: the signature changed shape,
  so the list needs clearing and re-capturing once.

- **Named garage sets.** Save the approved list under a name and load it back,
  so a night running several series is a click between them rather than
  re-whitelisting each field. Stored one file per set in `Data/Garage/`, the way
  a map's tracks are. A set carries the lock mode, because that is a property of
  the series; it never carries the Enforcing switch, because a load that quietly
  started or stopped policing the grid would be a far bigger action than the
  button says. Loading is refused while a session is running.

- **Drivers can take an approved car.** An entry now carries the saved config's
  path, and BeamNG spawns straight from one, so a driver picks an eligible car
  instead of building it by hand and hoping it matches. Open to non-admins.
  Take replaces the car you are in; + New adds one. An entry with no saved
  config behind it is never offered, because BeamNG would hand back the model's
  default wearing the approved car's name.

### The roster

- **A server roster.** Drivers can be added by name without being connected, so
  a league's entry list can be typed in days before the night. Duplicates are
  refused case-insensitively: two entries for one driver means two separate
  points totals, and nobody notices until standings night.

- **Pick a saved driver.** Display Names gets a picker of roster entries with
  Unassign beside it. The bind existed, but its only UI was in the Cup panel
  behind a running cup, and the roster only reached the client when the Cup tab
  was open.

### Racing

- **The out lap ends when a lap ends.** Crossing the start/finish used to end it
  from wherever the driver had got to. On an ordinary circuit the grid sits
  behind the line, so the line is the first gate a driver meets: out laps
  "completed" in 2.1s, 2.4s, 4.4s and 5.6s in a live log. The formation lap is
  mechanically an out lap, so the same crossing dropped the green the instant
  the leader rolled over the line. It now takes a cleared checkpoint: reaching a
  line you have not driven a route to is not a completed lap.

- **A saved layout stops vanishing from the admin's own dropdown.** Saving sent
  the list twice to an admin, and the two are not ordered against each other. A
  live log caught the wrong order twice in three saves, which left the admin who
  had just pressed Save reading "no layouts saved for this map" with their
  selection cleared. Every player is now sent one addressed list.

- **Every pit stall is drawn**, not just the nearest one, so a driver can see
  where they may pit rather than discovering each stall by arriving at it.

- **Practice shows its laps.** Lap number, time and delta to the previous lap,
  newest first, with the best highlighted. Client-side and session-local:
  nothing is sent up, nothing is written down.

- The out lap's "not timed" messages are gone from a race, where the lap is
  scored either way. Qualifying keeps them, because there the lap really does
  not count.

## 0.11.0 - Race control: the pace lap, the caution, and heats into a feature

Everything below shipped as one release. The pace lap, the caution and
heats came first; the blue flag, multi-class, the per-map layout store
and the championship seeding all followed before anything was
published, so they are one entry rather than five versions nobody ever
ran.

### Race control: the pace lap, the caution, and heats into a feature

Three ways to run a race night that this mod could not run before, and they are
meant to be run together: heats into a feature, started behind the pace car,
neutralised by a caution the field races back to the line for.

#### Added

- **The pace lap.** Switch **Pace lap** on in Race settings and **Start
  Countdown** becomes **Start Race** on the grid. The field is released
  immediately under a **yellow flag** -- no countdown -- and told, in chat and on
  screen, to maintain position at **40 mph / 64 km/h**. It runs a formation lap,
  and the **green flag falls automatically** as the leader comes back within
  **10 m** of the start/finish line: waved on the approach, which is what a
  marshal does, rather than once the leader is already past.

  **The two start buttons are alternatives and only one is ever on screen.**
  Counting a field down to GO and then telling it to hold position at 40 mph is
  two instructions for the same moment, and a driver obeys whichever of them they
  read. The server refuses whichever button the session is not set up for.

  **Mechanically the formation lap is an out lap**, which is a rule this plugin
  already had -- a lap that is driven and not scored, ending at the line for each
  driver in turn. That is what settles the awkward part on its own: the green
  falls once, for everybody, while the field is strung out around the circuit,
  and each driver's own crossing is still what starts their lap 1.

  It is **not one of your laps**, and this is the one place it differs from the
  out lap a head-on grid owes. That one is a *racing* lap that merely sets no
  time, so it comes out of the distance; a formation lap is not a racing lap at
  all, so it goes on top. A 5-lap race behind the pace car is a formation lap
  plus 5 racing laps -- six crossings.

  **The board counts racing laps, not crossings.** The Lap cell reads `PACE`
  while the formation lap runs, and the leader on the last lap of a five-lap race
  reads `5/5`. Counting the crossing would have read `6/5`: the numerator
  counting crossings against a denominator counting laps of the race, which are
  only the same number when no lap is given away. Qualifying's out lap has always
  been counted out the same way. The leaderboard, the broadcast strip and the
  results table go through the same two helpers, so a commentator never reads out
  a lap the table does not show. The results file still names the distance in its
  header, because `Race distance: 5 laps` above a Laps column is worth settling
  on the page.

  **A timed race's clock starts at the green, not at the release.** Ninety
  seconds of forming up still leaves the full ten minutes of racing, and the
  header's countdown does not move until the green falls. The *session* clock
  keeps running underneath it and is never wound back -- reset-ghost end times
  are expressed on it, and a client that re-anchored to a clock that had gone
  backwards would show a car ghosted with a countdown that never reached zero.

  **Two things stop it hanging.** A red flag holds the green, so a leader who
  coasts the last few meters to the line under one does not start the race by
  arriving; and the **Green flag** button ends the pace lap at any time, which is
  why there is no timeout to guess at -- a field that has crashed or stopped
  never brings its leader back to the line, and the marshal who can see the track
  is better at judging that than a clock. If every driver has already crossed the
  line the green falls on its own: a yellow nothing can lift is worse than an
  early green.

  **Races on circuits only.** Qualifying has no field to form up, so a grid
  formed by *Start Quali* keeps its countdown with the rule still armed for the
  race after it. A point-to-point sprint stage has no lap to form up on: the
  switch is grayed out, the server refuses it, and loading a sprint stage
  switches it back off and says so -- a switch reading ENABLED above a button
  that has silently changed back is worse than either state.

- **The caution, and the field races back to the line.** A full-course yellow
  called mid-race, in two halves:

  1. **Caution** puts the yellow out and tells the field to **race back to the
     line**. Nothing is frozen: the board goes on re-sorting, because on the road
     the race is still on.
  2. **The leader's crossing makes it official** and names the lap it was called
     on. Every other driver locks their own place as they complete that same lap.
     First back to the line is first.

  Freezing the board at the button instead would score the field at a moment
  nobody on track can see, and hand a place to whoever happened to be
  mid-overtake when a marshal reached for the mouse. Racing back to the line is
  the rule drivers already understand and the one they can act on.

  **The freeze is the feature**, and it is the only half of a caution this plugin
  can enforce. The server has no physics: it cannot slow a car, close a gap or
  line a field up behind the leader. What it *can* do is stop positions changing
  -- which is exactly what a real caution does to the timing sheet, and is a
  scoring rule rather than a movement one. Without it, a driver who obeys the
  instruction to close up is shown **gaining places for obeying it**.

  **Lapped cars go to the bottom**, in the order the lapped cars came back,
  however close behind they are sitting. Laps down at the caution lap is the
  first key the frozen order compares, so a car a lap down cannot appear to be
  running third because it is physically third in the queue. That is how a
  caution board reads everywhere.

  It is deliberately **not** a ruling on any individual overtake -- nobody is
  penalised and no incident is judged. The flag note in `main.lua` said an
  automatic ruling would need "a second running order that survives the caution
  and reconciles on green"; this is that order, and it does only that.

  **The restart is called, not taken.** Pressing **Restart** says *the current
  lap is the restart*, and the green falls as the **leader reaches the line** --
  so the field is packed up and looking at it rather than being waved off round
  the back of the circuit at whatever moment the marshal decided. Two paths drop
  it, and the second exists because the first can be starved: a distance watch
  ten meters short of the line, and the leader's crossing as the backstop for a
  track whose length the server never learned or telemetry that never landed near
  the line.

  **Cancel restart** waves the call off. Only the call goes -- the race stays
  neutralised, the board stays frozen and the caution laps go on counting.
  Pressing Caution again would count a second yellow and re-freeze an order that
  never thawed, which is why the wave-off is its own control.

  Three header badges rather than one, because **RACE BACK TO THE LINE**,
  **POSITIONS FROZEN** and **RESTART THIS LAP** are three different instructions
  to a driver, each with its own on-screen notice on the edge it happens.

  A caution never outlives its session: one frozen position left standing is the
  first thing the comparator reads, so it would silently order the next race,
  which is invisible until somebody wins a race they ran fourth in. The results
  file records **how many cautions there were and how many laps ran under them**
  -- a race with four yellows in it used to read exactly like a clean one.

- **The free pass ("lucky dog").** Off by default; switch **Free pass** on in
  Race settings. When the last car has locked, the **highest-placed car a lap
  down** takes its lap back and restarts at the **tail of the lead lap**.

  It goes to the *first car a lap down* rather than the car furthest back -- the
  car that was actually racing the leader when the yellow fell. Handing it to
  whoever is deepest in the field would give it to the same slowest car every
  single caution, which is not a prize anybody is racing for.

  The credited lap is sent to that driver's client as well as counted on the
  server. That is not decoration: the server drops any progress report whose lap
  number disagrees with its own, so a lap credited on one side only would quietly
  kill that driver's live position and gap for the rest of the race.

- **Heats and transfers.** Run the night as several short heats and then a
  feature, with the heat results setting the feature grid.

  **The draw is a serpentine off qualifying time** -- 1st to heat 1, 2nd to heat
  2, ... Nth to heat N, then *back along the row*. A straight round-robin puts
  the four fastest drivers on four different poles and the four slowest all at
  the back of their own heats, which makes the heats incomparable and a transfer
  worth more out of one than another.

  **A heat is an ordinary race run by a subset of the field**, and one function
  carries the whole idea: `isEntrant` returns false for a driver who is not in
  the heat being run. Everything downstream -- forming the grid, the online
  purge, the respawn, the garage audit, the entrant count -- already routes
  through it and needed no idea heats exist. A server with no heat program
  configured is untouched by every line of it.

  **Heats get a lap count of their own.** **Heat laps** in the Grid tab, 0
  meaning "the same as the race". Heats are short and features are long --
  eight-lap heats into a thirty-lap feature is the ordinary shape of a heat night
  -- and one shared lap box would mean retyping the number between every session
  of the evening, which is a thing to forget once and run the feature over eight
  laps. Enforced on both sides: the client waves its own white and checkered
  flags off its copy of the lap target, so a heat whose length only the server
  knew would be flagged at the feature's distance on every screen.

  The feature grid is the transfer order: **heat winners on the front row, then
  all the seconds**, interleaved by heat, which is what makes a heat win worth
  having and stops one strong heat filling the whole front. Drivers who did not
  transfer still race, behind those who did -- excluding them is the other
  reading and it is the wrong default for a league night, because it sends half
  the server to the spectator seats for the main event.

  A disqualification never transfers, whatever place the sort left it in: the
  heat result is recorded after the joker ruling runs. Heat results are mirrored
  into the driver roster, so a driver who drops out between heat two and the
  feature comes back with the transfer they earned rather than a back-row start
  and no explanation. Qualifying is never split -- the draw is made *from*
  qualifying times, so a qualifying session that let one heat out would be
  drawing heats from times set by the drivers it had already drawn.

- **Three new suites**, and each one tests the thing that would otherwise pass by
  accident.

  **`tests/pace_test.lua`** (84 checks): the arming latch, the ticks before any
  client has reported a position (a leader search that skipped those drivers
  finds nobody, reads it as "the field has all crossed" and answers with an
  instant green), the distance arithmetic, the timed-race clock, the red-flag
  hold, the manual green, qualifying declining to pace, and Reset Session
  dropping the running pace lap while keeping the league setting that armed it.

  **`tests/caution_test.lua`** (104 checks): that calling the caution freezes
  *nothing*, that a lapped car back to the line first is still classified last,
  that a red holds both restart paths, and that no pending call or locked
  position outlives its session. The freeze itself is tested by making the field
  *overtake* under the yellow and asserting the board does not move -- a test
  that only checked the flag colour would pass against a caution that froze
  nothing at all.

  **`tests/heats_test.lua`** (106 checks): three full heats and a feature, which
  is what caught the position bug below. A single-heat test passes either way.

#### Changed

- **One instrument per instruction.** The advisory Yellow and Green flag buttons
  used to show throughout a race. Beside the Caution and Restart buttons that
  meant a marshal calling a yellow saw two yellow buttons, with only one of them
  neutralising anything, and going green saw two greens with only one of them
  unfreezing the board. In a race the caution *is* the yellow and the restart
  *is* the green, so the advisory pair now belongs to **qualifying**, which has
  no running order to freeze -- there a yellow really is only a hazard being
  pointed at. The pace lap keeps its own manual green: that override is the
  reason a formation lap needs no timeout.

- **Red is one button that lifts what it threw**, in both sessions, and lifting
  it returns the field to whatever it was already under: a neutralised race goes
  back to its caution, a formation lap goes back to forming up. Clearing a red
  used to be a plain green, which on a paced field ended the formation lap
  outright -- waving the race off in the same keystroke that moved the wreck.

- **The release path is shared.** There are two start procedures now -- the
  lights and the pace car -- and everything they have in common (one release,
  one clock reset, one wipe of every per-driver counter) is one function rather
  than two copies. A second release path that forgot a line of it would be a
  race carrying last week's lap counts. The garage audit went the same way, for
  the same reason: an audit that ran on only one of the two buttons would be an
  audit that silently stopped happening for every race started behind the pace
  car.

#### Fixed

- **A rival's trailer stayed a ghost for the rest of the session.** When another
  driver reset, their reset ghost was applied to their whole rig -- the car and
  whatever was coupled to it -- but lifted from the **car alone**. The trailer
  kept a `reset` reason nothing would ever clear: `reset` is only cleared in two
  places, the owner's own restore (already rig-wide) and this one. So on every
  client except its owner's, that trailer was intangible for the rest of the
  session -- you drove straight through it -- while its owner saw it solid.

  The two halves had drifted apart because they were different calls,
  `reasonRig` to apply and `reason` to lift. They are the same call now:
  whatever a ghost is applied to is what it comes off. The un-ghost still goes
  through the weld gate per vehicle, so nothing is handed its collisions back
  with a car inside it.

- **Three checks in `ghost_test` had been failing since the trailer support
  landed**, and they were failing on the harness rather than on the mod. The
  stubbed BeamMP vehicle map filed *anything it did not recognise* under the
  rival's player id. That was harmless until the trailer was added to the test
  world -- from then on two vehicles answered to `RIVAL_PID`, `vehicleForPid`
  returned whichever `pairs` reached first, and a rival's reset ghost landed on
  the trailer instead of their car.

  So the three checks that exist to prove a remote rig ghost works were reading
  as broken while it worked perfectly -- and, worse, they were the checks that
  should have caught the real bug above. The map is an explicit table now and an
  unmapped vehicle belongs to nobody rather than silently to the rival.

  The lift is now asserted **with the coupling still in place**, which is the
  real case: a trailer is on the hitch when the ghost expires just as it was
  when it began. The old test dropped the coupling first, so there was no rig
  left to lift the ghost off and nothing to catch.

- **Heat positions were taken from the whole field's classification.** The
  result walk indexed into `raceClassification()`, which is every record the
  server holds -- so by heat 2 the drivers who had already raced heat 1 sorted
  above it, every position was wrong, and because that index was then compared
  against "top 2", **nobody transferred at all**. Counted within the heat now.

  Heat 1 alone passed either way, which is the whole reason the test runs three.

- **`M.setGridMode` would have silently rewritten the new Heats order.** The
  client sanitises the mode on the way out against a list that has to name every
  mode the server accepts, and a mode missing from it is normalised to `quali`
  before the server ever sees it. That is exactly how Reverse shipped as a dead
  button once already; `ui_bindings_test` now derives the list from the template
  and checks the client names every one of them.

#### Config

Four new settings in `config.json`, beside the lap count:

- `paceGreenAt` (10 m) -- where the green falls, and `paceArmAt` (50 m), how far
  the leader must first get *away* from the line before that means anything. The
  second is not a tuning knob but a correctness one: **the field starts the pace
  lap standing on the line**, so "the leader is within ten meters of the line" is
  true at the release as well as at the end of the lap. Without it the green
  falls on the tick the cars are let go, and it would look like a working feature
  to anyone testing with a car already circulating. The two are kept in order at
  load: a file with them crossed over gets the arming distance pushed clear
  rather than the pair swapped, because swapping would produce a working pace lap
  the admin never asked for.
- `luckyDog` (false) -- the free pass rule as a server default.
- `heatLaps` (0) -- the heat distance as a server default.

### Lapped traffic gets signalled, not just displayed

#### Added

- **The blue flag.** The board has always read `+1 LAP` and neither driver was
  ever told anything about it. Now, when a car a lap or more up comes within a
  couple of seconds of a backmarker, the backmarker is shown **blue** in the
  header with a notice to hold their line and let them by, and the car doing the
  lapping is told there is a backmarker ahead.

  The second half is a notice rather than a flag on purpose: no series waves
  anything at the car doing the passing.

  **The classification was the wrong list to read this off**, which is the whole
  of why it needed writing rather than reading. A lapped car sorts *below* the
  entire lead lap, so the car directly above it on the timing screen is another
  backmarker -- while the car physically behind it on the road, the one actually
  about to come past, is somewhere near the top of the sheet. The server sorts a
  second list by how far round the lap each car is and ignores which lap that is;
  two cars adjacent in it are adjacent on the track.

  **The gap is the gap column's own subtraction**, with one difference that
  matters: each stamp is taken on the lap its driver was actually running, so a
  pair a lap apart compares at the checkpoint they have both physically passed.
  Nothing is estimated and nothing depends on how many checkpoints a lap has.

  Two thresholds, not one: out inside `blueFlagWithin` (2.0s) and not away again
  until the gap opens past `blueFlagClear` (4.0s). A single threshold makes a
  flag that strobes, and a flag that blinks is one a driver learns to ignore.

  It clears the moment it stops being true, a caution outranks it (nobody is
  letting anybody by under a yellow), the white flag outranks it (a driver on
  their last lap is being told something that matters more), and qualifying never
  raises it -- a car "a lap down" there is just a car that went out later.

- **`tests/blue_flag_test.lua`** (31 checks), and it is written against the two
  ways this goes wrong rather than against the happy path. Reading the board
  instead of the road passes a naive test and fails here: two cars nose to tail
  on the same lap get nothing, a lapped car on the far side of the circuit gets
  nothing, and the flag lands on the car being caught rather than the one below
  it in the classification.

  The hysteresis check is the other one worth having. "A wide gap keeps the flag"
  passes against a merely wide threshold; the test is that the *same* three-second
  gap does different things depending on whether the flag was already out. It
  caught both real bugs below.

#### Fixed

- **The hysteresis could never see its own previous state.** `assignPositions`
  clears every driver's flag before recomputing -- it has to, or a flag would
  outlive the moment that earned it -- so the "is this flag already out" test was
  reading a field that had just been set to nil, and the wider band was dead
  code. The previous answer is moved aside rather than dropped.

- **A negative gap was being clamped to zero, and it meant the opposite.**
  `progress.delta` clamps, which is right for the gap column -- a minus sign in a
  column headed "behind" reads as a bug -- and exactly wrong here. A negative
  means the car on the higher lap reached that point *before* the backmarker,
  which is to say it is ahead of them and not closing on anything. Clamped to
  zero it read as nose to tail, and the flag came out for a pair that had been
  drawing apart since they crossed. Subtracted directly now, with the sign kept.

#### Config

- `blueFlagWithin` (2.0s) and `blueFlagClear` (4.0s). A file with them crossed
  over gets the clear threshold pushed clear rather than the pair swapped, for
  the reason the pace lap's two distances get the same treatment: swapping would
  silently invert what the admin typed.

### Two classes on one grid

#### Added

- **Multi-class racing.** There was no class concept anywhere: no field on a
  driver record, no per-class positions, no per-class results section. A league
  running two car types either scored them together or ran two separate events,
  with the Garage List locked to a single car as the workaround.

  **A class is a property of the car**, so it is tagged on the **Garage List
  entry** rather than assigned to a driver. Type `GT3` into the box on a garage
  row and every driver in that car is GT3, for every race, with no per-driver
  bookkeeping -- and a driver who switches car switches class by doing so, with
  nobody having to remember. The alternative, assigning a class to each driver at
  each event, is a list somebody has to maintain and eventually gets wrong.

  It gives a **Class column** on the leaderboard carrying the class and the place
  within it, **per-class positions** counted inside the class, and a **section
  per class** in the results file with its own finishing order and its own class
  winner. The overall table is untouched and still names the real race winner: a
  class is a way of reading the race, not a change to it.

  Leave every box blank and nothing changes at all -- no class, no column, no
  section. Class positions cost one table and no second sort: the classification
  is already in order, and a class is a subset of it.

  Classes work with **enforcement off**, because "what class is this car" and "is
  this car legal" are different questions. Tagging an entry re-classes everyone
  in that car on the next broadcast rather than the next time each driver happens
  to touch their setup. A class survives a disconnect, mirrored into the driver
  roster the way a heat is.

- **`tests/class_test.lua`** (28 checks), including the two that keep the feature
  out of a season that never asked for it: a garage with no class on any entry
  produces no class and no class position, and the overall order is asserted
  unchanged while the leading car of the slower class reads P1 in class. The
  suite clears the garage on the way in and out, because `garage.json` is real
  persisted state that outlives a test run -- without that the first checks pass
  or fail depending on whether anybody has run it before.

#### Fixed

- **The pace lap broke the joker lap's "not on lap 1" rule.** The rule is
  enforced against the driver's own lap counter, and that counter counts
  CROSSINGS: behind the pace car the first crossing ends the formation lap, so
  the rule closed the joker on the lap run under yellow -- where nobody was going
  to take it anyway -- and left it wide open on the first racing lap, which is
  the one lap it exists to close.

  The joker now measures the racing lap, exactly as the leaderboard does. The lap
  it REPORTS is the racing lap too, so the results file no longer prints "joker:
  lap 4" beside a board that said lap 3 at the moment it happened; the server's
  fallback for a payload without a lap in it was moved onto the same footing.

- **`tests/joker_test.lua`** (10 checks) covers both, and is written so that
  reintroducing the bug fails it: the paced case asserts that racing lap 1 is
  refused even though the raw crossing counter reads 2 there.

- **The results header was four characters out of line with its own columns.**
  `Finish` was written through a bare `%s` in the header row and `%-10s` in the
  data rows, so every optional column after it -- Joker, Resets, and now Class --
  sat left of its own values. Padded only when something follows it, so a plain
  race still exports byte-for-byte the table it always did rather than gaining
  trailing spaces.

### A folder per kind, a file per map

#### Changed

- **Tracks and arenas are stored one file per map**, in `Race Layout/` and
  `Derby Arena/` under `Resources/Server/RaceManager/`.

  `layouts.json` had grown to every track ever built on the server in one blob:
  to see which maps had races you parsed it, to hand-edit one gate you scrolled
  past three hundred KB of others, and every save rewrote the lot so a diff of
  one track moved the whole file. A folder answers all three at once.

  **The migration runs itself** on the first start after upgrading: both flat
  files are read, split per map and written into the folders. They are then
  **kept on disk and never read again**. Both halves of that matter -- a
  migration that deleted the only copy of the data would not be one, and a
  legacy file that went on being merged would resurrect every layout anybody
  ever deleted.

  Hand-editing is expected, so an entry in a file named after its map needs no
  `map` field of its own; one that carries a map keeps it, and moving a file
  between folders never silently re-homes the tracks in it. A map whose last
  track is deleted loses its file, which is the one bug a per-map store can have
  that a single file cannot.

- **`tools/import_scenarii.py` writes the same two folders**, so its output can
  be copied straight into place, and **`--merge` now takes a whole server
  folder** as well as a flat file. A duplicate name renames the IMPORT and never
  what you built: the server resolves a layout by name within a map, so two
  tracks called "Race" on one map is one quietly shadowing the other.

#### Added

- **`tests/layout_store_test.lua`** (24 checks), which is about the migration,
  because that is the half that can lose a league's season. The check that took
  two attempts to get right: an EMPTY folder is not a MISSING folder. "No
  folder" means migrate; "a folder with nothing in it" means somebody deleted
  their last layout and must not have it handed back. The first version of the
  test never drove the folder all the way to empty, so the naive implementation
  passed it -- the failure only appears on the boot after the last track on the
  last map is deleted.

### The season can seed the night

#### Added

- **The heat draw has a Seed.** It decides what the serpentine walks, which is
  which HEAT a driver lands in -- a different question from where they start in
  it, and that is still Grid order at Generate Grid.

  | Seed | Order |
  |---|---|
  | Quali (default) | Qualifying best lap, fastest first. Unchanged behaviour. |
  | Random | A shuffle, for a night with no qualifying behind it. |
  | Points | Championship standings, leader first. |

  Before this the draw always sorted on qualifying times and fell back, with no
  times to sort on, to **join order** -- the order people happened to connect in,
  which is not a draw and does not look like one from the outside.

  **Two refusals rather than silent fallbacks.** A Points draw with nobody scored
  is refused outright, naming the alternatives, instead of quietly becoming join
  order. A Quali draw with no times still draws in join order -- the behaviour is
  left alone so a league that has always drawn that way keeps what it had -- but
  now says so in chat.

- **Points and Points rev as grid orders.** The championship as a starting grid:
  the leader takes pole, or starts last of the drivers who have scored.

  **An unscored driver lines up at the BACK in both directions**, which is the
  half worth stating. Reversing them onto pole would make "never race a round"
  the quickest route to the front row -- the same trap the quali reverse grid
  documents, and the same answer. A driver on zero points has raced and scored
  nothing; one with no cup entry has not raced at all, and the first still starts
  ahead of the second.

  `cupSeasonPoints` reads the standings without creating anything, deliberately:
  the cup's own `cupEntryFor` opens an entry for a driver who has none, which is
  right when banking a round and wrong when building a grid -- it would enrol
  every connected driver in the season and fill the standings with people who
  have never scored.

### The HUD gets the driver's messages, and holds the ones that last

#### Added

- **A channel the field can actually read.** A regular client has no multiplayer
  chat app, so every `SendChatMessage(-1, ...)` in the plugin was an announcement
  to the admins and to nobody else. That is fine for a results path or an audit
  line; it is useless for "your first lap is not timed", which is an instruction
  to the person driving.

  Messages now pick an audience. `notifyField()` reaches every driver through
  BeamNG's own HUD, over the road, where they are already looking; a refusal or
  an audit line still goes to the admin who pressed something, because they have
  chat and are sitting at a desk. Broadcast chat survives only where a message is
  genuinely for everyone AND is a record rather than an instruction.

  Six moved in this pass: TIME EXPIRED, FINAL LAP, the pace-lap instruction, both
  forms of GO, and the green that ends a formation lap.

- **Sticky HUD state for conditions, as opposed to events.** Some things are not
  moments, they are situations: the field is forming up, the race is neutralised,
  the green is coming at the line. A driver who looks up four seconds after the
  flash has missed it and the fact is still true.

  BeamNG replaces a HUD message sharing a category, so a condition is held on
  screen by re-asserting it -- no second message system, and transient notices go
  on flashing over the top.

  **It expires after a lap or two, counted in LAPS**, because that is the unit
  the thing it describes is measured in. A caution that has run two laps is one
  everybody has seen; leaving it up turns the HUD into furniture and teaches
  drivers to stop reading it. A seconds cap backs it up for a driver who is
  stationary and completing no laps at all. The panel's badge stays for as long
  as the condition really lasts, which is what a badge is for.

#### Changed

- **Every notice lasts longer.** The game HUD's messages go from six seconds to
  ten, the panel's flashes from 2.6 to 4.5, and its strip from six to nine. The
  old figures were set when this was mostly an admin's screen with chat carrying
  the rest; it is the primary channel now, and a driver reads it at speed while
  deciding what to do about the corner in front of them.

### Live-server fixes: the Home key, a sprint stage's board, and a busy header

#### Fixed

- **The Home key teleported a driver to their spawn point mid-race.** It calls
  `loadHome`, which moves the car without ever reporting a reset -- so the undo
  that already makes the RECOVERY key behave like the in-place one never saw it,
  and a driver who pressed the key they press every other day of the week was at
  the far end of the map, still classified and still being timed.

  `loadHome` and `dropPlayerAtCamera` are now switched off for the length of a
  session, in a filter group of their own: they are blocked whether or not a
  driver has resets left, because this is not a reset being rationed but a move
  with no place in a race. Drivers out of the session keep them.

  **Two attempts at making Home DO the reset were shipped and both reverted.**
  Recorded because the reason is a property of the game, not a bug in the
  attempts:

      "loadHome": obj:queueGameEngineLua('extensions.hook("trackVehReset")')
                  recovery.loadHome()

  `queueGameEngineLua` QUEUES the hook for a later engine frame while
  `recovery.loadHome()` runs immediately in the vehicle's own VM. So the hook
  routinely arrives after the reset AND the teleport, and a pose captured when it
  lands is the pose of the spawn point -- which put drivers back sideways when
  the race was close and left them at their spawn when it was not.

  Worse, `trackVehReset` fires for the ordinary reset keys too, so the second
  attempt broke R and Insert, which had always worked. Reverted the same day it
  was reported.

  A fix has to sample the pose CONTINUOUSLY while the car is driving and let the
  hook only authorise the undo, never supply the pose. That is a bigger change
  than it looks and it is not shipped: `loadHome` stays blocked for the length of
  a session, which cannot strand anybody.

- **A point-to-point stage showed a lap count, a lap time and laps led.** All
  three are lap figures on a stage driven once: the Lap column read "1/5"
  against a lap box the server ignores, Best Lap is empty for everybody by
  design, and Led is 1 for whoever is in front. The Lap column becomes **CP** and
  counts checkpoints cleared of the stage's total; the other two are hidden. Gap
  stays -- it is a real time behind the leader and the most useful number on a
  stage the field runs together.

#### Changed

- **The formation lap said itself three times.** "LAP 1: NOT TIMED", "PACE LAP:
  NOT SCORED" and "PACE LAP 40 MPH / 64 KM/H" all at once, in the one place a
  driver has least room to read. One badge now carries what it is, what to do and
  that it does not count; the lap clock's slot says only **NOT TIMED**, which is
  the one thing that belongs where a time would be.

### Code and data in two folders, and JSON you can read

#### Changed

- **The server's own data moved to `Resources/Server/RaceManager/Data/`.** The
  tracks, the championship, the roster, the garage, the settings and the results
  all live there; the plugin's `.lua` stay above it and are what a release
  replaces.

  They used to share one folder, and the only thing keeping a deploy off a
  league's season was a deploy script that knew which filenames to avoid. That is
  a rule in the wrong place: it has to be re-remembered by anything that ever
  writes there, and a season is not the thing to protect with a list of
  exceptions. A folder says it once, to everything.

  It migrates itself on the first start, copying the old files across and
  **leaving the originals** as a backup. Nothing reads them afterwards, so they
  are inert -- and deleting `Data/` recovers from them rather than coming up
  empty. Keyed on `Data/` being absent rather than empty, so a server that was
  migrated and then had everything deleted stays deleted.

- **The JSON files are written to be read.** One line per checkpoint, structure
  broken across lines, and **keys in a stable order**.

  A checkpoint stays on one line deliberately: fully expanded, a twelve-gate
  track is a hundred lines of one number each and the track disappears into the
  coordinates. The sorting is the part that is not cosmetic -- Lua's `pairs` has
  no order, so the old writer emitted the same data in a different key order on
  every save, and a file that rewrites itself differently each time cannot be
  diffed, which is most of the point of laying it out at all.

  The parser already skipped whitespace between tokens, so every existing file
  still loads and so does one somebody has reformatted by hand.

- **config.json rewrites itself once, complete and laid out.** It is the file an
  admin is most likely to open and the one least likely to be rewritten: every
  other store is saved by ordinary use, while this one is written on exactly two
  occasions -- a fresh server's first boot, and a password change. A server that
  has done neither keeps a one-line file forever.

  It is now rewritten whenever what is on disk is not what the plugin would
  write, which happens once and then never again. The formatting is the smaller
  half: the file also gains **every setting added since it was written**. One
  listing eight of the twenty-two knobs is a file an admin cannot use to find out
  what is tunable, because the missing ones are silently on their defaults with
  nothing on the page to say they exist.

  A key the plugin does not know is dropped and **named in the log**. It was
  already being ignored, so the rewrite only makes that visible -- which is the
  kindest moment to learn a hand-typed setting was a typo.

- **The root of a file never collapses onto one line**, however scalar it is.
  The compact-leaf rule that keeps a checkpoint on one line had swallowed the
  whole of config.json, which is precisely backwards: a value inside a list is
  something you read across, and the root of a file is something you read down.

### A frame that builds nothing, and a test that was measuring an empty track

#### Fixed

- **The pit lane was never on the circuit the frame budget measured.**
  `tests/perf_test.lua` sent its stalls as `pit`; `onApplyLayout` reads `pits`.
  So `track.pitRoute` stayed empty for the life of that file, and `paint.pitBox`
  sat outside the allocation budget three of its own checks claim to enforce.

  That matters because the pit box is **not editor furniture**. A driver gets the
  nearest stall drawn every frame of every session, and it was fourteen fresh
  vectors a frame: the largest uncached allocator in the mod, on the racing path,
  invisible to the one test whose entire job is noticing cost. The budget read
  `1 alloc/frame` and the truth was fifteen.

  The joker was unmeasured on the same terms -- `jokerEnabled` only ever arrives
  on the state broadcast, which the harness never sent -- and the editor was
  never opened at all, so the whole authoring path was unbudgeted. The fixture
  now asserts what it loaded, so a renamed payload key fails with the reason
  instead of quietly making every budget below it cheaper.

- **A steady frame now allocates nothing at all**, driver or admin, where it used
  to allocate 19 and 304. The gate cache pattern was extended to the three places
  that never got it: the start slots, the pit box and the joker glyph, each keyed
  on the thing it describes and rebuilt only when that moves. The four authoring
  labels join the ones already cached, and `drawStartPosition` stopped building a
  `'P' .. index` string per slot per frame.

  The carry-over position the crossing detector keeps is a plain table now rather
  than a fresh `vec3` per frame. Every consumer reads `.x/.y/.z` and none of them
  keeps the reference, so the last allocation on a driver's path was one nobody
  needed. The budget is **0** and pinned there.

- **The driver's HUD stopped forcing a layout flush fifteen times a second.** The
  board's measured width was read inside a `$watch` EXPRESSION, so every digest
  iteration did two `querySelector` calls and three `offsetWidth`/`offsetHeight`
  reads against a DOM Angular was midway through mutating. A digest walks its
  watch list at least twice to prove it settled, and the lap ticker alone runs
  ten a second.

  It is a `ResizeObserver` now, reading the layout the browser was going to do
  anyway. The worst part was the timing: `minimalMode()` armed this **for drivers
  during a live session only**, which is exactly when the browser process is
  already competing with physics for the frame.

- **The class column stopped scanning the field once per row.** `classesInUse()`
  was bound to two `ng-if`s, one of them inside the driver `ng-repeat`, so it was
  N+1 watchers each walking every driver, twice a digest -- quadratic, for an
  answer that changes when a broadcast lands three times a second. It is set on
  the broadcast now, beside the two helpers that already worked that way. Worst
  on a night running **no** classes, where the scan can never short-circuit.

- **The panel background stopped being rebuilt per binding per digest.**
  `panelStyle()` returned a fresh object and a fresh `rgba(...)` string on every
  call, through `ng-style` at five places, for inputs that move when a human
  drags a grip or a slider.

- **Dead work removed:** a marker label added `gateDims(wp) * 0` -- three clamps
  and several table reads per marker per frame, multiplied by zero -- and the
  per-frame `pcall(function () ... end)` wrappers on the vehicle walk allocated a
  closure per car per frame where `pcall(veh.getID, veh)` does the same job.

#### Note

- **A marker board costs ~170 draw calls a frame**, which the code comment
  beside it ("a few segments and two posts each") does not prepare you for. It is
  bounded by `MARKER_MAX_MARKS`, so it is a density choice rather than a leak,
  and it is left as it is. The triangles are counted separately in the budget now
  so they cannot swamp the gate numbers and hide something that is a leak.

### Two dead controls, and neither of them was the control

#### Fixed

- **The joker lap is drawn shut on the pace lap AND on racing lap 1**, which is
  the rule it has always been enforced by. Behind the pace car it was drawn
  OPEN for the whole of racing lap 1.

  The rule and the picture had drifted apart. The crossing test subtracts the
  formation lap -- it is a crossing nobody is scored for, so `localLap` 2 is
  racing lap 1 -- and the two gate-drawing sites in `render.lua` did not. So the
  gate showed no cross and no "closed" in its label, on the one lap where taking
  it throws the run away. A driver who read the gate and drove through it lost
  their joker; the notice told them afterwards.

  Both halves now read one function. `joker_test.lua` had thorough coverage of
  the RULE and none at all of the PICTURE, which is how they were able to
  disagree: it now checks the drawn label at the same three moments it checks
  the enforcement.

- **"+ Whitelist Current Vehicle" had nowhere to say what it had done.**
  Reported as a dead button, and the button was fine: the car was being
  captured, sent, and answered for the whole time.

  `editorMsg` is the shared admin-panel message channel. Thirty-four places in
  the client write to it -- every refusal, every confirmation, and the server's
  own reply to a whitelist -- and it was rendered in exactly ONE panel, the
  track editor. The Garage tab had no message element at all, so pressing the
  button produced a complete round trip and not one changed pixel, whether it
  succeeded, refused, or found the car already on the list.

  The Derby tab had the same gap for its nineteen messages, so both are fixed.
  `ui_bindings_test.lua` now checks that a panel able to RAISE a message is also
  able to SHOW one.

#### Note

- **A `pcall` optimization from the previous entry was wrong and is reverted.**
  Rewriting `pcall(function () return veh:getID() end)` as
  `pcall(veh.getID, veh)` looks like the same call without the closure. It is
  not. `veh.getID` is an INDEX on the vehicle, and as an argument it is
  evaluated before `pcall` runs -- so a vehicle deleted out from under the
  caller, whose `__index` raises, throws past the very `pcall` written to
  contain it. That is the only case the wrapper exists for.

  Every other test in the repo stubs a vehicle as a plain Lua table whose index
  cannot fail, which is why nothing caught it. `tests/vehicle_access_test.lua`
  pins it now against an object that behaves like the real one.

## 0.10.0 - A car shoved on the grid no longer floods the UI

### Fixed

- **A held car off its slot pushed 120 UI updates a second.** The grid hold
  corrects a drifting car every frame, deliberately: landing on the same slot is
  idempotent, and a car whose freeze will not take must not ratchet forward
  between corrections. Only the *talking about it* is meant to be rationed, and
  on two of the three correction paths it was not.

  The settle-window branch had no throttle at all, and it is the one a car being
  shoved actually sits in - `hold.restore` re-arms the settle window every time
  it runs, so the car never leaves that window and the notice fired on **every
  frame**. The drift branch had a throttle it never armed.

  That cost doubled when notices started reaching BeamNG's Messages HUD app in
  0.9.1: one notice is two crossings of the Lua/CEF boundary now, and each wakes
  an AngularJS digest over the whole template. 120 pushes a second, on the grid,
  at the one moment a panel most needs to be responsive.

  **Measured: 120/sec before, 6/sec after.** The corrections themselves are
  unchanged - a car still gets put back every frame.

  Drift corrections are also counted in `hold.corrections` now. They were
  missing from the tally reported to the server, so a car being pushed around on
  the grid reported none of it.

### Added

- **A frame-cost budget for the held grid.** `perf_test` measured a racing frame
  and a countdown frame; the grid hold is the one steady state with a notice
  inside a per-frame function, and nothing was watching it. Two budgets now: 12
  pushes a second, and 4 of them to the Messages app.

  `ui_message` is deliberately left unstubbed in that harness, so `hudMessage`
  falls through to `guihooks.trigger` and the HUD channel is counted inside
  every budget in the file rather than being invisible to all of them.

## 0.9.10 - The race clock stays put

### Fixed

- **The race clock moved between the first and second rows of the bar while it
  was being read.** Every readout beside it is conditional - the checkpoint
  counter, the distance to the next gate, the lap and sector holds all come and
  go mid-session - and they shared one wrapping line with the title, the phase
  and the mode badge. So the line broke in a different place depending on which
  of them happened to be showing, and the clock went with it. A clock you have
  to find is not a clock.

  Two changes, and both are needed:

  - **The live timing run owns a line.** Not a break marker, which only says
    "break here" and cannot stop the run being pulled up onto the line above
    when the things before it are narrow enough that frame. A container with
    `flex-basis: 100%` can never share a line with anything.
  - **The clock leads the run.** Everything that appears and disappears is now
    downstream of the one number that has to stay put, so it no longer slides
    sideways either. It also gets a reserved width, so ticking from 9:59 to
    10:00 does not shove the readouts after it.

  **Both panels, same order.** The admin header and the driver bar carry the
  same run, and `ui_bindings_test` compares them - switching between them must
  not move a number.

### Note

That test had gone quietly blind to this field. It matched the clock by
`formatRaceTime(raceTime)`, and 0.9.6 renamed the readout to `sessionClock()`
when it learned to count down - so the pattern matched nothing, the clock
dropped out of *both* orders, and the two panels went on agreeing about a field
neither of them was checking. Repaired, and the new ordering is
mutation-tested: putting the clock back behind the checkpoint counter fails
three assertions.

## 0.9.9 - The setup actually folds away now

### Fixed

- **The setup panels did not fold away during a session.** 0.9.8 gated the tab
  row and the collapsed strip on `setupHidden()` and left the body they open
  gated on nothing, so the settings stayed on screen. Folding the tabs without
  the panel they belong to is worse than not folding at all.

  If it still does not fold after this, it is BeamNG's UI cache serving a stale
  `app.js` alongside the new `app.html` - `setupHidden` resolves to undefined,
  which reads as "not hidden". The build stamps on the admin tab disagree when
  that happens; a restart clears it.

### Changed

- **A control that is disabled during a race is now hidden during a race.**
  Graying a button out is how a panel says "not now, and here is why" while you
  are setting up. Mid-race it is a row of dead buttons over the one thing being
  watched. **Start Quali**, **Generate Grid**, **Start Countdown**, **Load
  Layout** and the **Race / Spectate** pair all go while a session runs.

  Every condition is the `ng-disabled` one it replaces, unchanged, so nothing
  became reachable or unreachable that was not already. **Retire stays** - it is
  the one entry control that means anything mid-race - and so do the flags,
  End Session and Reset.

  What is left on an admin's screen once the lights go out: the header, the
  flags, End Session, Reset, the board, and a one-line strip.

## 0.9.8 - One tab row, and the board above the setup

### Changed

- **The admin panel has one tab row instead of two.** A mode bar (Race / Derby /
  Admin) sat over a per-mode sub-tab strip, and both rows were answering the same
  question - which panel am I looking at. An admin picked twice to reach one
  place and paid a row of height for each question.

  | Now | Was |
  |---|---|
  | Race · Grid · Track · Garage · Cup · Derby · ⚙ | 🏁 Race / 💥 Derby / ⚙ Admin, then Race · Quali & Grid · Cup · Garage · Race Editor |

  Two duplications went with the fold. **Cup** was listed under Race *and* Derby
  purely because it had to exist in both modes. And **Editor** meant the
  checkpoint editor or the arena editor depending on which mode you were in,
  which is a name that only works while something else carries the meaning - the
  race editor is under **Track** now, the arena editor under **Derby**.

  Selecting Derby still swaps the session controls and the board, exactly as the
  mode did; the mode is a consequence of the tab rather than a second choice.
  Opening **⚙** no longer takes the race controls off screen, which making it a
  third mode used to do.

- **The leaderboard sits above the setup panels.** It was the last child in the
  DOM, after every admin panel, so it took whatever was left - about a tenth of
  the app with a race running in it. Done with flex `order` rather than moving
  180 lines of table markup: every one of those blocks is already a direct child
  of the panel's flex column, so the stack changes and no binding, guard or
  editor wiring has to know.

- **Setup folds away while a session runs.** Admins get what drivers have had
  since practice shipped: once the lights go out the panel is the board. A
  one-line strip replaces the settings, with **Show** for this session and
  **Keep open** to turn it off permanently. Remembered, like the collapse and
  the opacity.

- **The CONFIG / ON GRID / RUNNING badge moved to the header.** It is status, not
  a destination, and at tab size in the tab row it read as a selected tab.

- **Free practice moved to the bottom of an admin's panel.** It sat between the
  race entry bar and the controls an admin reaches for during setup. Drivers are
  untouched - they have no tabs and it is their only control, so it stays exactly
  where it was for them.

### Note

The **Track layout picker keeps its row** above the tabs. The mockup put it
under the Track tab and the comment sitting on the code argued the opposite,
convincingly: picking a saved layout is part of starting a race, not authoring
one, and behind a tab it would cost a click on the critical path of every race.
It is the one row the fold did not reclaim.

## 0.9.7 - No more "lap 8 of 5", and American spelling throughout

### Fixed

- **A timed race no longer reads `8/5` on the leaderboard.** The Lap column was
  dividing by the lap box, which is inert in a timed race - so a driver eight
  laps into a ten minute race was shown as being on lap 8 of a 5 that nothing
  was counting towards.

  There is no denominator when there is no target. Once the leader has been
  past, the **final lap number** is the target and the column counts against
  that instead. Endurance and Laps races are unchanged.

  That is the third copy of this rule (the server's `sessionLapTarget`, the
  client's `effectiveLapTarget`, and now the panel's `raceLapTarget`), and all
  three name it deliberately: three copies that disagree is how a driver gets
  told two different distances.

### Changed

- **American spelling throughout**, in code and prose alike: **checkered**,
  color, center, meter, gray, behavior, honor, recognize, initialize, practice.
  513 lines across 40 files.

  **Identifiers moved with the prose.** `colour` was a field on the notice
  payload crossing the Lua bridge into the Angular app, and `grey` was a CSS
  class and the default notice color; leaving those British while everything
  around them changed is the half-measure that reads as an oversight. Every side
  of each lives in this repo, so they moved together, and the flash classes
  still cover every value the bridge can send.

  Historical CHANGELOG entries were reworded too, so the file does not switch
  dialect halfway down.

## 0.9.6 - A timed race stops counting laps, and the clock counts down

### Fixed

- **A timed race waved two white flags and two checkered flags.** Reported from a
  live session, and the cause was on the client: both flags are per-driver
  events, so only the client can wave them, and both were being waved off
  `session.totalLaps` alone.

  In a timed race that number is **inert** - the server drops the lap target
  entirely, because nobody knows how many laps ten minutes is - but it was still
  being broadcast and still being counted against. So the lap box waved its own
  pair of flags, on a limit nothing was enforcing, alongside the pair the clock
  waved.

  The client now works out the **effective** lap target the same way the server
  does: the final lap number once the leader has been past, no target at all in a
  timed race before that, and the lap count in a Laps or Endurance race. The
  enforcement mode rides on the state broadcast so the client can tell.

### Changed

- **The race clock counts DOWN in a timed or endurance race**, and up in a lap
  race. "How long is left" is the question every driver in a timed race is
  actually asking, and making them subtract the number on screen from ten
  minutes at racing speed is not an answer. It is tinted while counting down, so
  which direction it is running is visible at a glance rather than inferred from
  two readings a second apart.

  **Elapsed time comes back at the flag.** A finished race frozen on 0:00 says
  nothing, and the elapsed time is what a result is read against.

  This replaces the separate `R 4:12` readout added in 0.9.4, which put the same
  number on screen twice.

## 0.9.5 - Endurance: the distance or the clock, whichever comes first

### Added

- **An Endurance race length.** **Race length** is now three modes rather than
  two, and Endurance is the one that runs to **both** limits at once: a
  distance *and* a clock, whichever arrives first. Both boxes are shown, because
  both are live.

  - **The distance arrives first** - the flag falls on the car that completes it,
    and everyone still out is classified as they come past. A car a lap down is
    not made to keep circulating after the race has been won.
  - **The clock arrives first** - the `+1 LAP` / `FINAL LAP` ending from 0.9.4,
    with the lap target still armed underneath it. A 50-lap-or-60-minute race
    that runs out of time on lap 31 ends on lap 32.

  Which limits are live is now carried as a **named mode** rather than inferred
  from which number happens to be non-zero. That reading stopped being safe the
  moment a mode existed with both of them set, and inferring it is how a
  50-lap-or-60-minute race quietly becomes a 60-minute one.

  Picking **Laps** clears the clock on the server rather than trusting the panel
  to send a zero: a lap race with a live time limit underneath it ends when
  nobody expects it to.

### Note

The flag-falls-on-the-winner rule is **Endurance only**. A plain **Laps** race is
unchanged - every driver runs the full distance, and a lapped car goes on
circulating until it has. That is long-standing behavior a league's results are
built on, and changing it is a decision about how races are scored rather than a
detail of this mode. Say the word if you want the two unified.

## 0.9.4 - Timed races: ten minutes plus a lap

### Added

- **A race can be run to a clock instead of a lap count.** **Race length** is now
  a **Laps / Timed** toggle, the same shape and the same rule as the qualifying
  control below it: one or the other, never both. Picking one sends the other as
  zero, so they cannot both be armed by accident.

  The format is **"10 minutes + 1 lap"**, and the whole of it is in what does
  *not* happen when the clock runs out. Nothing does. A driver watching it reach
  zero still has **two** laps to run:

  | State | Header | What it means |
  |---|---|---|
  | Clock running | `R 4:12` | Time remaining. |
  | Expired | `+1 LAP` | Time is up. The final lap starts when **the leader** next takes the line. |
  | Leader past | `FINAL LAP` | The lap everyone still running finishes on. |
  | Winner home | `FLAG OUT` | Checkered. Your next crossing is your last. |

  **Everyone still running gets the whole final lap.** Not "your next crossing" -
  that is qualifying's rule, and it would flag off a car two seconds behind the
  leader a full lap early while the leader ran a complete one. A lapped car,
  which will never reach the final lap number, is classified on its next crossing
  once the winner is home, exactly as a real checkered flag classifies it.

  **The leader is the car that reaches a lap number first**, not the first car
  past the line after expiry. Those differ precisely when a backmarker comes
  round, and the second rule would hand the final lap to one.

  If no lead-lap crossing arrives within the 3 minute grace - the leader retired,
  the field is stopped - the flag goes out anyway. The race cannot hang waiting
  on a crossing that is never coming.

  The lap count is remembered underneath a timed race, not discarded, so
  switching back to Laps returns the distance that was set.

## 0.9.3 - Free practice gets the timing screen it was already generating

### Fixed

- **Sector times and the running lap clock now show while practising.** A
  practising driver saw one sector per lap, at the line, alongside the completed
  lap time, and nothing in between.

  The sectors were never missing. `checkGates` runs in practice - that is what
  makes practice timed - and every crossing was being stamped and pushed. What
  was missing was the **lap clock**: it ran on `sessionRunning()`, and practice
  is deliberately not a session.

  That mattered more than a missing clock should, because the app draws the
  sector readout **inside** the lap-time block, and that block only appears when
  a clock is running or a lap time is being held. With no clock, the single
  moment anything could appear was the instant a lap completed and parked a time
  there - by which point the sector on hold was the last one of the lap. Hence
  "only the final sector and the lap time, at the line".

  Fixed at both ends: the lap clock runs in free practice, and a held sector time
  is now reason enough on its own to show the readout. The ticker underneath was
  always written to keep a lone sector on screen and expire it; the test in front
  of it was never letting one through.

  The lap counter follows **practice** laps. `session.localLap` does not move in
  practice, so the readout would otherwise have said LAP 1 all afternoon.

## 0.9.2 - The Garage List stops refusing the car it was built from

### Fixed

- **A car was refused the moment it spawned, including the exact one the list
  had just been captured from.** `onVehicleSpawned` declared the setup on the
  frame the vehicle object appeared, and at that instant BeamNG has not finished
  loading its parts: `getConfig()` answers with nothing, the signature comes out
  as `model=X|parts=`, and that matches no entry on any list.

  It had been doing this all along and cost nothing, because the deletion was
  broken (0.9.1's other fix). The moment the client started honoring the
  removal order, the same spurious rejection deleted the car.

  Fixed on both sides, because either alone would do: the client will not report
  a configuration with an empty part list, and the server will not rule on one.
  A spawn now arms the poll instead of answering immediately.

- **The model is matched on the bare jbeam name.** The list stores whatever
  `veh:getJBeamFilename()` returned and the spawn packet carries `jbm`, and
  nothing promises those agree on case, on a leading path, or on the `.jbeam`
  extension. A disagreement refused a car that was plainly listed, with a
  message blaming the model.

- **A capture refused for size now says so.** An oversized configuration
  signature printed to the server console and returned, so the button did
  nothing visible and the car was believed to be on a list it had never reached.

### Changed

- **Nobody is exempt from the Garage List any more, admins included.** This
  reverses 0.9.1, where an admin was told and listed but kept the car.

  **Build the list with Enforcing switched off.** That is the whole of the
  workaround for the case the exemption existed for, and an empty list never
  enforces anything, so the first capture of a session needs no special case.
  The panel says this next to the switch rather than leaving it to the docs, and
  an admin without a car can always still reach the panel to switch enforcement
  back off.

  Admins still appear in the grid audit.

### Added

- **A refusal prints both signatures to the server console.** A driver is told
  the rule they broke, which is all a driver can act on. An admin looking at a
  car that ought to be on the list needs the two signatures side by side, and
  there was nowhere to get them.

## 0.9.1 - The Garage List learns the difference between parts and tuning

### Added

- **The Garage List locks parts and tuning separately.** A capture used to mean
  one thing: this car, these parts, this exact tune. That is one of the two
  rules a league actually runs, and the panel now carries both under **Locks**:

  - **Parts** (the default) matches the model and the part config. Tuning is the
    driver's business.
  - **Strict** matches the tune as well.

  Paint was never matched and still is not, under either mode.

  Several allowed builds of the same car - a choice of engine, say - is **not** a
  third mode. It is several entries under Parts, one per build, which is the same
  thing the capture button has always done.

  The mode is one switch for the whole session, persists in `garage.json`, and is
  named in every refusal: a driver is told whether the thing to undo is a part
  swap or a tune, because those are different evenings.

- **Admins in an unapproved car are flagged and listed, never removed.** An admin
  has to be able to drive an unapproved setup - it is how a car gets captured -
  but an admin quietly starting a race in one used to be invisible everywhere.
  They now get the same message every driver gets, appear in a **Not on the list**
  block in the Garage panel, and are named in the line **Start Countdown** sends
  to whoever pressed it.

  The audit **reports and does not act**. Pulling a car off the grid during the
  countdown does more damage to the race than starting with one wrong setup in
  it, and it is the admin's call either way.

- **Driver notices reach BeamNG's Messages HUD app.** Every surface this mod had
  was its own: the notice strip, the full-panel flash and the red vehicle banner
  are drawn by the Race Manager app, and the server's chat lines need the chat
  window open. A driver running with the app minimised and chat closed saw none
  of them, and **"RED FLAG: stop where you are"** is not a message that can
  depend on which windows somebody happens to have up.

  Every driver-facing notice already passes through one funnel, so the HUD copy
  is decided there by kind rather than bolted onto forty call sites. What goes
  out is what a driver would have to **act** on: the flags, the out lap, being
  put out of a session, running out of resets, a refused car, a joker ruling,
  where you start, a pit call, and the derby. The running commentary (a reset
  count, a fastest lap, a ghost state, a name change) does not - pushing that
  through as well is how a channel that must be read becomes one that is not.

  Each kind gets its own icon and its own message slot, so a repeat replaces
  rather than stacks, and a pit call cannot wipe a red flag.

  **The chat lines stay.** They are the scrollback an admin reads after the
  fact; this is the copy that reaches a driver at the wheel.

### Fixed

- **A refused setup is now actually deleted.** This is why the Garage List could
  be walked straight past: spawn a listed car, change whatever you liked, and the
  server noticed within two seconds, said so, and did nothing at all.

  `MP.RemoveVehicle` wants BeamMP's own per-player vehicle id. The id the client
  was reporting is `veh:getID()`, a BeamNG game object id from an unrelated
  numbering space, so the call matched nothing and failed silently inside its
  `pcall`. The client knows which car is its own without any id, so it is sent
  the order and does the deletion. The old call is kept on the one path that
  does carry a real BeamMP id (the spawn hook).

- **A race that owes an out lap now says so on screen.** `onOutLap()` dropped its
  qualifying-only test when a race gridded away from the start/finish line
  started owing one too, but the notice at GO kept it - so for a race the
  message existed **only** as the server's chat line, on the reasoning that chat
  "reaches a driver who has not opened the app". It does not reach one who has
  not opened chat, which is most of them.

- **A driver's setup is only reported while they are in their own car.** The
  capture read whatever vehicle the client was ATTACHED to, and in multiplayer
  that comes apart the moment somebody spectates - filing a rival's parts under
  their own name, or whitelisting a rival's car when an admin pressed capture.
  Nothing is reported while the camera is on somebody else's car, which leaves
  the last good declaration standing.

### Upgrading

**No re-capture needed.** A `garage.json` written by an earlier release has no
mode and no per-entry parts signature; it loads in **Parts** mode (the looser of
the two, so an upgrade cannot silently start rejecting tunes a league was
already allowing) and the parts half of every entry is recovered from the
signature already on disk.

## 0.9.0 - A board for the person holding the camera, and how far back everyone is

### Added

- **Display names can go on the BeamMP nametag.** A switch in the Display Names
  panel appends a driver's display name to the tag over their car, so
  `guest5961302` reads `guest5961302 (Kestrel)`.

  **Appended, not substituted**, which is a limit and not a preference: BeamMP
  has no server-side way to rename anyone -- the guest identity comes from their
  auth and the plugin cannot reach it.

  **Nothing but the text changes.** It goes through BeamMP's own
  `setPlayerNickSuffix`, so distance fade, hide-behind-objects, color, alpha,
  the spectator list and role tags are all still BeamMP's, obeying whatever each
  player has set. Hiding BeamMP's nametags and drawing our own would have allowed
  a full replacement, and was rejected: owning the render means owning every
  setting a player has already chosen, and getting one of them slightly wrong is
  worse for them than a guest number.

  The suffix is filed under its own tag source, so a server also running BeamJoy
  or CEI keeps both tags rather than one clobbering the other. The switch is
  server-owned and **off by default**; turning it off removes every suffix, and
  so does leaving the server.

- **The status bars have a deliberate layout now, in all three panels.** Every
  readout changes width as it changes value -- a lap clock crossing 0:09.9 to
  0:10.0, a checkpoint counter reaching double figures, a fastest-lap holder
  called `guest5961302` replacing one called `Ana` -- and the controls sat
  immediately after them. So the buttons moved while you were reaching for one,
  and how many ended up on a second row depended on the width of a number.

  **The first row is the live status run, and the flag and the two window
  controls are PINNED to its right-hand corner** -- out of the flex flow
  entirely, so they are in the same place at every panel width, in every state,
  and wrapping cannot reach them.

  They were pushed there first, with a greedy flex item, and that turned out to
  be a bug waiting for a busy bar. A push distributes space only *after* the
  browser has decided where the lines break, so a bar that is marginally too wide
  wraps its last button onto row two and only then inflates the push on row one:
  one control stranded on its own line, and a lake of empty space after the lap
  clock, from the same cause -- and it shows up exactly when a race is running and
  the bar is fullest. The space the pinned group needs is reserved in each bar's
  own padding shorthand, because as a separate `padding-right` rule it lost to
  whichever `padding:` came later in the stylesheet.

  **Everything else is below, left aligned**, and flows: it takes a third row
  only when it will not fit on the second. That is where the wide, wordy things
  live now -- `JOKER PENDING`, `RESETS 0/3`, the out-lap notice, `WAITING ON n`,
  the grid slot, the badges, and the admin controls with the fade slider. They
  come and go mid-session and they are the widest things on the bar, which is
  exactly what was shoving the corner controls around.

  The rows below **used to be right aligned**, which was not deliberate either:
  `.rm-btn-tab` and `.rm-admin-tag` each carried a `margin-left: auto`, so the
  first of them in a row went hard right and dragged everything after it along --
  the buttons on one row, and `ADMIN`, `Log out` and the fade slider on the
  next.

  **Collapsing does not rearrange the bar.** It removes the panels below the
  header; the header itself is laid out the same way folded or not, so the corner
  pair is in the corner in every state. An earlier pass stood the break and the
  push down while collapsed, on the reasoning that collapsing exists to leave one
  line -- but the header carries its badges and its admin controls either way, so
  that did not produce one line. It produced one long wrapping run with the
  corner buttons adrift in the middle of it.

  The size reset lost its `!hudCollapsed` guard for the same reason: with it, the
  corner held two buttons expanded and one folded, so the collapse toggle moved
  sideways at the moment it was pressed.

- **Time behind the leader, on every board.** A **Gap** column on the race
  table, the qualifying table and the broadcast board, plus an **Int** column on
  the broadcast board for the gap to the car directly ahead.

  **It is measured rather than estimated.** The server now stamps `race.time`
  when each driver reaches each checkpoint, and a gap is the subtraction of two
  of those stamps at the last checkpoint both cars have actually reached. No
  speed, no track-distance model, nothing interpolated: every figure on screen
  has two timestamps behind it.

  **Which means it works on branch layouts**, and that is why it is built from
  splits rather than from track position. A branch gate is another way through a
  checkpoint that already exists, so two cars at opposite ends of a head-on oval
  have cleared the same checkpoints and their splits subtract correctly. A gap
  built from distance would put them minutes apart.

  **The trade is that it refreshes per checkpoint, not continuously** - about
  every seven seconds on a twelve-gate, ninety-second lap. Finer than the sector
  timing a televised race shows, but a leader pulling away mid-sector does not
  move it until the car behind reaches the same gate.

  **Qualifying gets a different gap on purpose.** That session is scored on the
  best *lap*, so two drivers who set identical times ten minutes apart are level
  and a clock delta would rank them by when they went out. The qualifying gap is
  the difference between best laps, and the server sends no clock gap for a
  qualifying session at all.

  **A lapped driver reads `+1 LAP`**, never a number of seconds - the split
  subtraction across a lap boundary is a real figure that means nothing, and it
  is the one reading here that would actively mislead. A retirement has no gap:
  it is classified by a ruling rather than by where it got to. And a gap is
  never negative - if the order has changed since a driver's last checkpoint it
  reads `+0.0`, which is what too close to call looks like.

  **It costs nothing on a race night, and was built to that constraint.** No new
  network traffic in either direction: the client already fires a checkpoint
  report on the frame after every crossing because the running order needs one,
  and the server just notes what the clock read when it arrives. No new work per
  frame or per tick - the two subtractions happen inside the loop already
  stamping positions on the sorted field. Measured on a 20-driver, 20-lap,
  12-gate race: 3.4 microseconds per broadcast at three broadcasts a second, and
  150 KB of split times held for the whole race.

- **A broadcast board for spectators.** Sit a session out with **👁 Spectate**
  (or finish the race - a driver whose car has been taken is a spectator too) and
  a **📺 Broadcast** button appears, in the header between sessions and on the
  driver bar during one. It is offered to **admins as well**: the person running
  the race night is usually the person streaming it, and spectating is an entry
  decision that has nothing to do with rights.

  It is not another view of the leaderboard. A driver's HUD answers *where am I,
  what lap, how many resets left*, and a broadcaster has none of those questions.
  Theirs is the whole field at once, who is out and why, the championship, and a
  camera they can steer.

  **Click a name and the camera goes to that car, in orbit.** That is the one
  place in the mod that sets a camera *mode* - everywhere else the view is the
  driver's own business and is deliberately left alone - and it is the exception
  because here the view *is* the request: a chase camera on that car is exactly
  what the click asked for. The row actually being watched is marked, and the
  mark comes back from the game rather than from the click, so a name whose car
  is not loaded on this machine yet leaves the marker where it was instead of
  claiming a camera it never got.

  **Drivers who are out get their own block**, with the ruling that put them
  there - the same text the results file records - and the place they were
  running in when they stopped. Their names are clickable too: the car is still
  where it stopped, and the wreck is often the shot. Drivers merely sitting the
  session out are counted at the foot of the board rather than listed, because a
  board that puts them among the runners claims a bigger field than the one on
  track.

  It carries the **Gap** and **Int** columns described above, and keeps the
  places-gained-since-the-grid marker beside the position: one says how far away
  the car ahead is, the other how the race has moved since the lights.

  **A derby gets its own table.** It is a parallel game mode with its own field
  and its own clock, and the racing field is untouched by one - so a board that
  simply kept rendering `drivers` while an arena was running would be showing the
  race that happened before it. Names click through the same way.

  **With a cup running, a Race / Points pair appears.** The points view is the
  championship as the server ranks it - position, driver, rounds, wins, total -
  and computes nothing itself, the same split the admin cup panel keeps. Opening
  the board pulls the standings, so a board opened halfway through a race night
  shows the real table instead of an empty one; a standings row is a roster
  identity rather than a connection, so it is clickable only while the driver it
  is bound to is on the server.

  **The board does not outlive the spell that showed it.** Being out of the field
  is two things wearing one name: pressing Spectate is a decision that lasts,
  while taking the checkered flag makes you a spectator for the few seconds
  between your finish and the results. The switch is cleared when you rejoin the
  field, so a driver who merely finished is never thrown into a stream graphic
  and back out again -- press it once per session you sit out. It is still
  remembered *within* a spell, which is the reason it is stored at all: BeamNG
  rebuilds the app whenever the HUD layer goes, and the pause menu does that.

  **The board is the whole app while it is on.** Header, session controls, both
  editors, the derby panel, the login bar, the leaderboard and every alert
  overlay come off the screen - a broadcaster is not in the session, so a pit
  readout or somebody else's out-of-bounds timer would simply go out over the
  stream. Everything worth keeping is on the board's own strip: phase, clock, the
  lap the leader is on, the session flag and the fastest lap. It drops itself the
  moment you rejoin the field, because you cannot broadcast from a car you are
  racing, and it remembers the preference for the next session you sit out.

### Fixed

- **An eliminated derby car sat there revving at full throttle.** Blocking a
  driver's inputs stops new ones arriving; it does nothing about the ones already
  there. BeamNG's action filter suppresses an action's `onChange`, so whatever
  the value was at the instant the filter armed is the value it keeps -- knock
  somebody out mid-corner and the throttle stays exactly where their foot left
  it, with neither them nor anyone else able to do a thing about it.

  Every input the filter covers is now zeroed once, after it arms. Once is
  enough: with the action filtered nothing can move it again.

  **The ignition goes with them**, and the out-of-bounds case is why rather than
  the stopped one. A car counted out by the idle timer is by definition sitting
  still; one disqualified for leaving the arena was driving a second ago, and
  zeroed pedals leave an engine that still idles, still walks an automatic
  forward and still lets the car be nudged along under its own power. It is put
  back when the derby releases them, so nobody is handed a car that will not
  start for the next session.

  **The parking brake is released, not applied**, which is the deliberate
  difference from the end-of-derby stand-down. A wreck is meant to be an obstacle
  the survivors can shove, pile into and use -- one bolted to the floor by its
  handbrake is a wall instead. It stays solid and unfrozen for the same reason,
  and a car disqualified at speed therefore coasts to a halt rather than
  anchoring itself mid-arena. The only thing taken away is the driver's own
  ability to move it.

- **A derby driver who lost a life stopped being policed for the rest of it.**
  After one life was spent the idle timer and the out-of-bounds timer both went
  dead for that driver, and the derby then ran on with no winner until an admin
  pressed **End Derby**.

  Both symptoms are one cause. The client's `out` flag meant two things at once
  -- *the server says I am not in this derby* and *I have reported something, do
  not report it twice* -- and the timer-expiry path set it. That was true while a
  stopped timer meant elimination. Lives made it false: the server can now answer
  with a life and put the car back, and nothing cleared the latch. And a field
  that cannot report cannot be eliminated, which is where the derby that never
  ends comes from.

  The two meanings are separate flags now. `out` is the server's ruling and only
  a broadcast sets it; `pending` is the hold-off while a report is in flight, and
  it is cleared by the ruling whichever way that goes. The grace period is
  re-armed on both paths, because the life message and the broadcast are sent one
  after the other and nothing guarantees which lands first -- if the broadcast
  wins, the car has not been moved yet and is still sitting exactly where the
  timer expired.

- **A car coming back on a life is now ghosted on every client, not just its
  own.** The placement queue ghosts the *rivals* on the respawning driver's
  machine, which is right for a form-up where everyone is landing at once. A
  single respawn is one-sided: the returning car passes through everybody on its
  own screen and lands solid on everyone else's, which is the side the weld comes
  from. The server broadcasts, each client ghosts that one car for four seconds,
  and going solid still passes through the weld gate -- so the four seconds are a
  floor, not a promise: a car with somebody inside it at the end of them waits
  until the space is actually clear.

  Timed locally rather than on the shared race clock, which does not run during a
  derby -- an end time computed from it would never arrive and the car would stay
  a ghost for the rest of the arena.


- **The joker gate no longer carries its wording on track.** `JOKER 1/2
  (lap 1: closed)` was a sentence to read at racing speed, and the glyph beside
  it had already said the same thing: a red cross while the joker is shut, a
  green tick once taken, a faded arrow while it is open. The fill and the symbol
  stay, the words go.

  **The editor still numbers and labels everything, joker included.** That is
  where the words are worth reading, and where there is time to read them.

- **The opacity slider now fades everything with a background.** It drove the
  panel fill and nothing else, so the header's orange band and its bottom rule
  kept their own fixed alpha: fade the HUD all the way out and a solid orange
  stripe stayed painted across the middle of the view. Both are driven from the
  same watcher now.

  The driver bar was mixing its own fill at 0.8x the slider as well, so it sat
  visibly lighter than the board directly beneath it at every setting but zero.
  One slider, one value, every surface.

- **The leaderboard stopped clipping its last column.** The panel scrolled
  vertically only, so a wide row -- the race table runs to ten columns with the
  joker and reset ones armed -- had its right-hand end cut off at the panel edge
  with no way to reach it. It scrolls horizontally too now. There is a lot in
  those rows and a narrow HUD window cannot show all of it at once, but reaching
  it beats not having it.

- **A quarter of `ui_bindings_test` was running after its own summary.** The
  pass/fail block sat a hundred lines from the end of the file, so twenty-eight
  checks below it ran, printed their FAIL lines into the middle of a run that had
  already reported "0 failures", and exited 0. A build could go out red. The
  summary is last now and those checks are counted; the suite goes from 511 to
  539.

  One of its checks was also matching `===`. `$scope.spectating` may only ever be
  assigned twice -- the initializer and the server's own `youSpectating` -- and
  the counter looked for `$scope.spectating` followed by an `=`, which a
  comparison begins with too. The first predicate to *read* the flag made the
  count say three.

- **The driver bar's Race / Spectate buttons never showed which one was on.**
  The "this one is active" style was written as `.rm-btn.rm-flag-on`, and the
  driver bar's buttons are `.rm-driverbar-btn` -- a different class that does not
  contain the other -- so the pair wore a state class nothing answered to. Both
  classes carry the style now, which is also what makes the board's Race /
  Points toggle readable.

## 0.8.4 - Derby lives, and an editor that keeps hold of your gates

### Added

- **Derby lives.** A driver counted out by the stopped timer now spends a life
  and goes back to the slot they started from, instead of being out of the derby
  on the first mistake. Set **Lives** in the derby rules; 1 is exactly the
  behavior that existed before.

  The respawn goes through the same placement queue the form-up uses, so the car
  is ghosted on the way in and gets its collisions back only once it has settled
  and the space around it is provably clear -- a driver cannot be dropped into
  the middle of a scrum and welded to it. The stopped countdown is cleared and
  the start grace re-armed before the car moves, so nobody lands already counting
  down toward the next life.

  Lives are snapshotted at form-up, so an admin raising the setting mid-derby
  cannot hand the survivors more chances than the drivers already knocked out
  got. Remaining lives show on the derby board when the rule is in use.

  **Out of bounds still eliminates outright.** Leaving the arena is a choice in a
  way that being wrecked is not, and a driver with lives in hand could otherwise
  use the boundary as a free teleport back into the middle of the fight.

### Fixed

- **Checkpoints no longer fly into the sky, and can be brought back if they
  have.** The ground probe added in 0.8.3 started fifty meters *above* a gate and
  took the first surface on the way down. That is not the ground: it is whatever
  is highest in that column, so a gate under a bridge got the bridge deck, one
  beside a building got the roof, one under trees got the canopy -- and the gate
  was duly teleported up onto it. Because the lift only ever raises, that bogus
  surface then became the floor shift+scroll clamped against, so the gate could
  not be brought back down either.

  The probe now looks *down from the gate itself* first, which is the only
  surface that has any claim to be its ground. A genuinely buried gate is still
  rescued, by walking upward in short steps so the lowest surface above it wins
  and overhead geometry is never reached.

- **Clicking a gate no longer moves it.** Dragging moved the gate *to* wherever
  the cursor ray landed, and the ray does not stop on a gate -- a debug drawing
  has no collision -- so it carried on to the ground behind, which from any
  raised camera is meters away and at whatever height was under *there*. Picking
  a gate therefore teleported it, reported as "I clicked it and it went all the
  way under the map".

  A drag now moves the gate **by** how far the cursor has travelled since it was
  grabbed, never to where the ray currently lands. A click that does not move the
  mouse is a zero delta and moves nothing, so "click picks, drag moves" is
  finally true rather than merely written on the panel.

- **Nothing moves a gate DOWN into ground it cannot see.** A failed ground probe
  used to leave the requested drop already applied, so every press of Down or
  click of the wheel sank the gate further with no floor under it. Downward moves
  now probe first and refuse outright when there is no answer.

- **Pressing a movement button no longer deselects the gate.** The HUD app is a
  CEF overlay and ImGui's mouse-capture flag knows nothing about it, so pressing
  Up, Down or a turn button also registered as a click on the world. The ray
  behind the panel hit no gate, the miss cleared the selection, and the buttons
  grayed out -- pressing Up disabled Up.

  A click that picks nothing now leaves the selection alone, which is the better
  rule anyway: a miss is ambiguous (the panel, a mis-aim, a gate hidden behind
  another) and none of those mean "forget what I was editing". A panel press also
  suppresses world picking and dragging for a few frames, so a button whose ray
  happens to land on another gate cannot steal the selection or start dragging it.

- **A drag is now purely horizontal, and follows the cursor across a plane at the
  gate's own height.** It used to follow the raycast against the world, which
  jumps: drag across a treeline and the hit flips between the ground and a canopy
  twenty meters up, so a centimeter of mouse movement reads as meters of travel
  in a direction nobody asked for, and the height came out wrong at the end --
  first climbing the trees, then dropping to the floor. A plane has none of that.
  It ignores trees, roofs and terrain completely, and it makes a drag mean the
  one thing it should: move this gate around at the height it is already at.

  Height belongs to the wheel and the Up/Down buttons now. The only height change
  a drag can make is the floor at the end, which can only ever lift a gate out of
  a hillside it was dragged into.

- **Dragging a gate across trees no longer climbs them.** The cursor raycast
  stops at the first thing it meets, which over woodland is the canopy, and the
  gate took its new height from that hit -- so hovering a drag over a group of
  trees lifted it to treetop level. The destination ground is now probed from the
  gate's own height, which is already under the canopy, so the trees are never in
  the ray at all. Same class of mistake as the sky bug above: trusting whatever a
  ray met first to be the ground.

- **Raising and lowering is faster, and has buttons.** Shift+scroll moves in
  bigger steps, and **▲ Up** / **▼ Down** sit beside the turn controls for a
  mouse with no wheel, or for digging a gate out of a hillside without spinning
  the wheel. Both floor at ground clearance, so neither can bury a gate.

- **A drag that catches the horizon no longer flings a gate out of sight.** The
  cursor ray lands on whatever it hits, and aimed near the skyline that is
  terrain kilometers away. A drag beyond reach is now ignored rather than
  followed, so the gate stays where you last had control of it.

- **Start position markers now say which way they face.** The direction line
  down the middle of a slot was a plain cylinder, which draws the axis and not
  the direction: tail-to-head looked identical to head-to-tail, so a slot facing
  down the track was indistinguishable from one facing back up it until you drove
  onto it. It has an arrowhead now, the same shape the joker gate's arrow uses.

## 0.8.3 - Finishing without despawning, and placement that stays above ground

### Fixed (placement on uneven terrain)

- **A generated grid now follows the ground.** Every slot used to be handed the
  height of wherever the car generating it was standing, which is a flat plane
  laid through a hill: rows behind a car on a crest ended up inside the slope and
  rows behind one in a dip floated above it. Each slot now finds the terrain
  under itself. What is preserved is the anchor's height *above ground*, so a
  grid laid out on a bridge stays on the bridge.
- **Ctrl+click no longer places gates in the dirt.** A gate placed by driving
  takes the car's origin, about half a meter up; a clicked one took the raycast
  hit, which is the terrain surface itself. Clicked gates therefore sat lower
  than driven ones on the same road, far enough to disappear into a slope.
- **Shift+scroll raises and lowers the selected gate in nudge mode.** There was
  no control that moved a gate vertically at all: the Gate size sliders set
  height and depth, which is a gate's *extent*, not its position, so a buried
  gate was permanent. It clamps at ground clearance, so the control that digs a
  gate out cannot be used to bury one.
- **A Last Checkpoint reset no longer spawns the car underground**, which was the
  same bug seen from the other end: the respawn put the car's origin exactly at
  the gate's height, so a gate sitting on the surface left the car half buried.
  Respawns are now clamped above the ground whatever the gate claims, which also
  rescues layouts saved before this.
- **A gate inserted mid-route no longer faces the wrong way.** The heading for a
  clicked gate is taken from the gate before it, but with a gate selected the
  click is an *insert* and the code read the last gate on the route instead. A
  gate inserted into the middle of a lap was therefore aimed at wherever the lap
  finished, which is what stood a car sideways across the track on a reset.

### Fixed (from live testing)

- **A race's first lap no longer sets a lap time.** It is run off a standing
  start, so it carries the launch and the scramble to the first corner and is not
  the same measurement as a flying lap. The rule existed and was gated on the
  grid sitting *away* from the start/finish line, so on an ordinary circuit the
  standing lap went on the board like any other and could take fastest lap. The
  crossing still counts in every other way; only the time is dropped. A **one-lap
  race is exempt**, because there the standing lap is the only lap there is.

  `docs/REFERENCE.md` already described the corrected behavior, so the code and
  the docs had been disagreeing.

- **The last lap no longer lights CP 1 ahead of the finish.** The look-ahead gate
  wraps -- the gate after the start/finish is CP 1 -- so on the final lap it drew
  a gate for a lap nobody was going to drive. Only the wrap is suppressed: the
  second gate is still shown everywhere else on the last lap.

- **A five second hold at the flag.** A race no longer closes on the tick the
  last car crosses. It announces the hold in chat, waits (`race.endDelay`), then
  writes results and releases the field -- so finished drivers stay ghosted long
  enough to actually see the finish. Races only; qualifying closes immediately,
  because there is no flag, no placement and nothing ghosted to look at. The
  derby has had the same hold since it was built.

### Changed (finishing)

- **Taking the flag no longer despawns your car.** It is ghosted in place
  instead, and you go on driving it to watch the rest of the race.

  The old behavior deleted the finisher's vehicle and respawned the whole field
  on the grid when the race ended. That is an entity destroy and an entity create
  per driver, plus the network sync churn each drags behind it, all landing at
  the one moment a field is coming home together and hitting hardest on the
  machines least able to absorb it. Finishing is now a state change and nothing
  else: no entity is created, no entity is destroyed, and no reset routine runs.

  **The ghost is asymmetric on purpose.** You see your own car exactly as before;
  everyone else sees it translucent. Collision is dropped on *every* client
  including your own, which is what makes the race provably unaffected: in BeamMP
  your car is simulated on your machine, so leaving it collidable locally would
  bounce you off a racer whose own simulation felt nothing, and your position is
  what gets synced.

  **Finished cars pass through each other too**, so spectating drivers cannot
  shunt one another into the racing line. World and terrain collision are
  untouched, so nobody falls through the map.

  A finisher gets a **checkered flag** for the rest of the session, a count of
  the drivers they are still waiting on, and a one-off "you placed 3rd" message.
  Their place is locked at the crossing. Resets still work, still cost nothing,
  and the car comes back still ghosted -- a reset reloads the vehicle's Lua VM,
  which is where the collision toggle lives, so it is re-asserted on the way out.

  DNF and DSQ drivers get the same treatment. At the flag every ghost is lifted
  together and nothing is teleported: drivers are released wherever they drove
  to.

- **`spectate.attachToRunner` no longer runs on finishing.** It existed because
  deleting the car left BeamNG to hand the view to whatever vehicle was nearest,
  which with a field finishing together put every client on the same arbitrary
  driver. It still covers a car that **disconnects** out from under the view.

## 0.8.2 - Branch gates: two ways through one checkpoint

### Changed (branching)

- **A branch gate is now another way through a checkpoint, and that is the whole
  feature.** Drive through either gate and the checkpoint is cleared. Nothing
  records which one you took, and each checkpoint is decided on its own.

  What this replaces is the **lane** system: a named line, built in a Lanes tab,
  whose gates *replaced* the main route's at the slots you gave them, and which
  drivers were assigned to by a tag on their grid slot. It worked, and it was
  more machinery than the job needed. The concept a race night actually wants is
  "this is CP 1, and so is that one", and everything else was scaffolding around
  saying it.

  Gone with it: lane names and ids, the Lanes tab, **Set Lane** and **Alternate
  Lanes** in Start Grid, the lane tag on a start position, the per-driver lane on
  the wire, the **LINE** badge on the driver bar, and the **Line** column in the
  leaderboard and the results file. A track with branch gates now exports exactly
  the results table an ordinary race does.

  **Splitting a head-on field is now just ↻ Turn Around.** The way a start
  position points is the only thing deciding which direction a driver races,
  because every gate for the next checkpoint is armed for everybody: a car facing
  anti-clockwise reaches the anti-clockwise gate for CP 1 first and clears the
  checkpoint on it. Nothing has to be told, so nothing can be told wrong.

  **Both gates are drawn on track and light up green together.** The old drawing
  showed a driver only their own lane's gate, which meant the choice was
  something you had to know about rather than see.

  Two things this can now express that lanes could not: **as many branch gates on
  one checkpoint as you place** (three ways through a corner is three gates, where
  a third route used to need a third lane), and a driver who spins and turns round
  is no longer stuck on a line they can no longer reach.

  **Saved layouts with lanes will not load their branch gates.** The stored shape
  changed from a list of named lanes to a flat list of gates, each carrying its
  checkpoint. Rebuild the branch gates on affected tracks; the main route, joker
  route, pit stalls and grid are untouched.

- **`tests/branch_test.lua` is rewritten** around the new rule, and in passing a
  drift was fixed: its mirror of `checkGates` armed only the start/finish line on
  the out lap, which the real code stopped doing some releases ago. It now arms
  the checkpoints like any other lap, and the test says so.

## 0.8.1 - One switch for race entry, start lights and flags, joker and pit visuals

### Changed (race entry)

- **Race entry is one switch, and it belongs to the driver.** Everyone connected
  is in the field; a driver who would rather watch presses **Spectate**, and
  **Race** puts them back. The admin-set entry mode (Everyone races / Opt-in) and
  the per-driver **Join Race** and **Leave Race** buttons are gone. There were
  three ways to answer "am I in this race", they could disagree, and the one that
  broke was a driver who sat out and then had no way back in. Spectating covers
  what opt-in was for: a one on one is two people racing and everybody else
  spectating, with no mode to set first.

  The demo derby shares it. It had its own entry mode that resolved by reading
  the *racing* opt-in flag, so a driver had to join a race to be put in a derby.
  Sitting out now sits you out of both.

  Spectate is settled before the lights. Once a session is running the field is
  fixed and the controls disable in place rather than disappearing; the way out
  of a race you are already in is **Retire**. Sitting out survives a reconnect,
  and **Reset** puts the whole field back in.

- **Retire**, for pulling out of a session you are already in. It is a classified
  retirement, not a disappearance: the driver keeps a position, appears in the
  results and scores like any other DNF. A retirement classifies **behind the
  last car that can still finish**, which is how motorsport has always ordered
  them, so stopping later classifies higher. Asked for before it happens, because
  it cannot be undone.

### Added (visuals)

- **Start lights and flags.** A three-lamp gantry counts the field down, amber to
  green. A flag reports the session at a glance in both panels: green racing,
  yellow caution, white on the last lap, red while the grid is held or a red flag
  is out. A caution is a **condition, not a phase** -- the session keeps running
  underneath it, and red goes to yellow, then back to green.
- **The joker and the pit stall wear their state.** The pit stall is drawn as the
  box it actually tests, with semi-transparent walls. The joker shows an arrow
  while it is open, a cross when it is closed and a tick once it has been taken,
  so it reads at speed without stopping to think.
- **Height and depth are separate.** A gate used to be one measurement centerd on
  the placement point, so half of every gate hung under the road and making one
  tall enough to see buried an equal amount. Height raises the top bar, depth
  lowers the bottom. The derby arena walls got the same split.

### Fixed

- **Spectating had no way back.** Three separate faults, each of which alone was
  enough: the entry decision was written to the record but never the identity
  registry, so the online purge undid it; the wire could express "you are
  spectating" but not "you are not", because `rec and x == true or nil` cannot
  return false; and the panel's single toggle took both its label and its action
  from its own belief about the state, so one stale broadcast left the driver
  holding a button for the state they were already in. Entry is now **two
  buttons sending absolute values**, and a redundant request resyncs the panel
  rather than being answered with silence.
- **Racing twice without a Reset left the grid hold asleep.** The hold's rate
  limiter kept a stamp from the previous race's clock, which read as "corrected a
  moment ago" and swallowed the first correction of the new session -- the one
  that matters, with the field stood on the grid. Reset Session had been hiding
  it by dropping the records outright.
- **On the grid, the two highlighted gates were the ones behind the field**: the
  finish line and checkpoint 1, instead of checkpoints 1 and 2.
- **Loading a layout told the panel nothing**, so a joker track had to be loaded
  twice before the joker lap setting unlocked.
- **The flag never changed color.** It was a glyph the font renders as an emoji,
  which carries its own color and ignores CSS. It asks for the text form now.
- **The Race Entry row did not render at all** on account of an apostrophe inside
  a single-quoted Angular string, which is a parse error rather than a warning.
- Ending a derby put everyone on the last race's start line; a ghost timer
  stacked when a ghosted driver reset; full-window overlays escaped the panel in
  minimal mode; and a refused admin command now says so instead of failing quiet.

### Internal

- **The Demo Derby is its own module** (`lua/ge/extensions/raceManager/derby.lua`),
  the first split out of the client. This matters more than it sounds: Lua allows
  200 active locals per function, the top level of a file **is** a function, and
  going over does not warn -- the file silently fails to compile and the mod is
  simply absent. Both large files were at zero headroom.
- **The deploy script grew two guards.** It refuses to write the server plugin
  while BeamMP is running, because the server hot-reloads a changed plugin
  immediately and that ends any live session -- which happened, and was reported
  as a joker bug until the log said otherwise. It also detects a rival copy of
  the plugin loaded from another folder: BeamMP loads *every* folder under
  `Resources/Server`, so one called `deactivated_plugins` is not deactivated, and
  two copies had been registering the same events and stealing the admin login.
- **A frame-cost budget** (`tests/perf_test.lua`) measures what the client costs
  per frame rather than only whether it is correct: UI pushes per second, draw
  calls and allocations, with the draw calls held flat as the circuit grows.

## 0.8.0 - Branching routes, mouse track editing, the qualifying out lap

### Added (track building)

- **Branching routes: two ways round one track, scored together.** A lane is a
  set of per-slot gate *overrides*. It replaces the gate at a checkpoint rather
  than adding one, so every lane has the same number of slots and the whole
  field runs one lap count on one leaderboard. That covers a left/right split,
  and it covers the head-on "suicide" oval where two halves of the field race in
  opposite directions and still finish the same race. Gates score in **either
  direction** now unless marked one-way, so a driver who missed a checkpoint can
  turn round and take it rather than driving the whole loop again.
- **A race whose grid sits away from the start/finish line gives its first lap
  away**, for the same reason qualifying does: a lap is only a lap if it starts
  where it ends. A head-on layout always trips it, because two directions cannot
  share one row of slots. It travels with the track, not with the session.
- **Nudge mode: build and fix a track with the mouse.** Turn it on in the editor
  and the cursor is released from the camera. **Click** a gate to pick it,
  **drag** to move it along the ground, **scroll** to turn it, **ctrl+click**
  open ground to place a new one. Works on whichever editor tab you are on, so
  checkpoints, joker gates, pit stalls, lane gates and start positions are all
  movable. A placed gate faces the way the route is already traveling, so
  clicking along a road in order gives gates that face the way the road goes.
  With a gate picked, a placement goes in *after* it, which is how a gap noticed
  halfway round gets filled. Driving to a gate and pressing the button is
  unchanged and still the way a track gets built: it puts a gate where a car
  actually fits, facing the way one actually travels.
- **Grid tools.** Generate a block of start positions from an anchor, respace
  them, set how many abreast, flip half of them 180 degrees for a head-on grid,
  and deal lanes across the slots one at a time. Checkpoints and start positions
  can be reordered and deleted individually.
- **Pit stalls.** Drive into one during a race and the car is stopped, repaired
  and released. Not checkpoints: they never affect laps or splits.

### Fixed (this one lost work)

- **A save could quietly empty the layout it was overwriting.** Loading a track
  with a joker route, a pit stall and a grid, adjusting a pole height and saving
  under the same name could return a layout with none of them, silently. A save
  writes whatever the sending client holds, so any path that emptied one
  collection while leaving the route alone made the next same-name save a
  permanent loss. The server now **refuses a save that would empty a section the
  stored layout has** and says exactly what would go; the panel asks and
  re-sends if that is really the intent. The editor's separate local Save/Load
  pair, which rebuilt the route while emptying the joker route and the grid, is
  gone. **Save As New**, **Overwrite** and **Delete** replace the duplicate
  buttons, and Overwrite and Delete act on the layout selected in the Track
  picker, so putting an edited track back needs no retyping.

### Changed (settings and visibility)

- **Session settings apply themselves - the Set buttons are gone.** **Laps**,
  **Max resets** and the qualifying **Laps / Minutes** boxes now apply half a
  second after you stop typing, or immediately when you click away from the
  box. Forgetting to press Set is a silent failure that turns up as the wrong
  race distance, and a commit button only earns its place when an edit is
  several fields that must land together - which is why the cup points tables
  keep theirs. An **empty box is never sent**: it means "still typing", so
  clearing `5` to type `12` cannot spend the moment in between running an open
  session. Unlimited resets is `-1` (a blank box used to mean it too, which
  cannot survive auto-apply).
- **Every checkpoint is brighter, in both of the ways one is drawn.** The hues
  are unchanged throughout - what a color means here is learned, and a driver
  who has learned that green is the gate they are heading for should not have to
  learn it twice.
  - **The editor rectangles** (white line, orange route, green next target,
    violet joker, amber pit) are each now at full value and near-full opacity
    instead of being that hue mixed with black. A gate at 70% alpha two thirds
    of the way to black is legible against tarmac at noon and close to invisible
    against snow, sand or a low sun. They are thin edges rather than fills, so a
    brighter gate still shows the track through the middle of itself.
  - **The race poles** are BeamNG's own markers, and its palette is built for
    its own races: `default` is a deep red-orange that reads as a silhouette
    against a bright map. Every mode is now lifted to the luminous version of
    the same color as the marker is created - once, on its own private copy of
    the table, so re-pointing a marker at the next gate can never wash it out
    further.
  - **The gate after the one you are on is no longer invisible.** The engine
    ships that mode black, because in its own races that gate is not your
    concern yet. This mod puts a marker there deliberately, so the line through
    the corner reads before the driver arrives - a job a black pole cannot do.
    It is painted the orange of the route ahead, a shade under the gate actually
    being aimed at.
  - The joker's on-track pole color moved with its editor color, and a test
    now pins the two together - a comment had claimed for a long time that they
    were the same color with nothing checking it.

### Changed (defaults)

- **Everyone on the server races by default.** Race entry used to default to
  opt-in, so a server nobody had configured started with a field of nobody. That
  is the setting that fails unsafe: an admin who has not realized it exists
  presses Generate Grid and forms an empty grid, leaving every driver standing
  while the one person who could fix it works out that a button they have never
  needed was the problem. The other way round, the mistake is that somebody who
  wanted to watch is put on the grid, and they undo it with one press of Leave.
  **Opt-in entry** is unchanged and one click away; the demo derby has defaulted
  to "everyone" since it was written, so this is the racing side agreeing with
  it.

### Added

- **Reverse grids.** A fourth **Grid order**: slowest qualifier on pole, fastest
  at the back, so the quick drivers have to come through the field. It inverts
  the *times* and nothing else - a driver who set no time still starts at the
  back, behind everyone who did. A literal reversal would put them on pole, and
  then the quickest way to start first is to sit in the pits and set nothing; a
  reverse grid is meant to reward the slow, not the absent.
- **The qualifying table stops calling its first column "Grid" when the grid is
  not going to match it.** Under a reverse, random or custom order that column
  is the qualifying position and now says so - it promised a slot the grid was
  about to contradict, which reverse grids made obvious but random and custom
  had been doing all along.
- **Every results file ends with the cup round it banked**, when a cup is
  running: the standings after the round, what each driver scored in it broken
  into race, qualifying and bonus points, the bonuses listed by name and
  recipient, and any manual adjustments. A championship that only exists inside
  the game leaves whoever compiles the standings retyping numbers off a
  screenshot. Derby results files carry the same section in the same layout
  a derby banks a round exactly as a race does, and a league reading two files
  from one evening should not have to learn two formats. The numbers come from
  the cup's own tables, so a file and the Cup panel cannot disagree about a
  total. The round is the one the event actually banked rather than "the round
  the cup is on", so an event that scored nothing prints nothing instead of the
  previous one's points; a race night with no cup running produces exactly the
  file it always did.
- **Qualifying is run to laps OR to a clock, and the panel now asks which.** The
  lap allowance and the time limit used to sit side by side as two boxes, and
  the server takes both numbers - so "3 laps and 10 minutes" was a state it
  could hold, and two boxes side by side is how it got armed by accident. A
  **Quali length** toggle picks Laps or Timed, only that box is shown, and the
  one not in use is sent as `0`. Switching applies immediately, so the limit the
  panel has stopped showing is never left armed underneath it. Whichever is
  picked, `0` still means unlimited. The panel lands on the mode the session is
  actually running when it is opened onto one somebody else set up.
- **Clear Results Cache asks first.** It now takes two presses, the same step
  End Cup is behind, and for the same reason: it deletes every saved results
  file on the server, there is no undo, and once a session is over that file is
  the only record a league has that the race happened. The button sits one row
  under Set Password in a panel an admin opens for other things.

### Changed

- **The first lap of a qualifying session is now an out lap: not timed, not
  scored, and not counted against the lap allowance.** Qualifying starts from a
  standing grid, so that lap measured a launch rather than a car and a driver
  over a circuit - and on any track with a slow first corner it set a time
  nobody could beat later in the session for reasons that had nothing to do with
  pace. The clock starts as a driver crosses the line for the first time.

  **The lap allowance is unchanged in meaning: three qualifying laps still means
  three timed laps**, now run after the out lap rather than including it. The
  session target counts crossings, so a 3 lap session ends on the fourth.

  This is not a return to the out-lap this mod removed. That one existed because
  qualifying had no defined start at all - drivers began from wherever they were
  parked, so the first crossing arrived at a different point of the circuit for
  everybody and a "3 lap" session took five or six laps to get through. This one
  starts on the grid with everyone else's and is counted separately from the
  allowance, so nothing is taken out of a driver's session.

- **A point-to-point stage has no out lap.** A sprint is driven once, first gate
  to last: a lap given away there is the whole session given away, and there is
  no line to come back past to start a timed one.

- **The out lap is never the crossing that ends a driver's session.** When a
  timed session's clock expires the next crossing is terminal for everyone still
  out - but a driver still on their out lap would have been stood down with no
  time at all, eliminated by the one lap the session had already promised not to
  score. They complete it, start their flying lap, and take the flag on that:
  the same one timed lap every other driver on track gets.

### Added

- **Drivers are told, rather than left to infer it from a time that never
  appears.** The lap readout shows `OUT LAP - NOT TIMED` in place of the running
  clock, then `OUT LAP DONE - TIMING` as they cross the line - a ticking clock
  on a lap that is not being timed is worse than no readout at all, because it
  is a number a driver will drive to. Chat announces the rule at GO and confirms
  each driver's out lap as they complete it, so it reaches a driver with no app
  open. The timing table shows `OUT LAP` in the Best Lap column for everyone
  still on theirs, so a blank is never mistaken for a lap gone wrong, and an
  **OUT LAP RULE** badge sits in the header for the session.
- **The results file records it.** The qualifying format line carries
  `out lap not timed`, so a lap count read months later by somebody who was not
  there still adds up against the number of times a driver crossed the line.

## 0.7.0 - Cup points, persistent names, derby arenas

### Added

- **Display names are now saved on the server and survive a restart.** Every
  name an admin sets is written to `Resources/Server/RaceManager/roster.json`
  as a saved driver, and cup points attach to that driver rather than to a
  connection. This reverses a documented limitation; see
  [Display names](docs/REFERENCE.md#display-names).
- **Who is who is an admin decision, never a guess.** BeamMP issues a fresh
  random guest name on every join, so a guest name identifies nobody: matching
  on one would miss a returning driver almost every time, and on the occasion
  two people were ever issued the same name it would hand a stranger somebody
  else's identity and their championship points. Nothing is assigned
  automatically. After a reconnect or a restart an admin either sets the name
  again or picks the driver from the Cup tab's new **Drivers** panel, which also
  warns how many connections are still unidentified.
- **Nobody loses points by being identified late.** A driver who races
  unassigned scores into a **placeholder**; assigning them afterwards moves
  those points onto the real driver and retires the placeholder. Placeholders
  left by drivers who never returned can be deleted outright.
- **The live timing broadcast is about 20% smaller.** A player record carries
  audit counters and comparator scratch that no client renders, and all of it
  was being serialised for the whole field three times a second. The broadcast
  now sends only what the app reads: ~4.7 KB instead of ~5.9 KB for a 20-car
  field. The saving is **bandwidth** - roughly 3.5 Mbit/s instead of 4.4 for a
  full grid, which is what a home-hosted server's uplink notices. Client-side
  the difference is immaterial (measured at hundredths of a millisecond per
  second), and CPU was never the constraint here.
- **The leaderboard no longer re-sorts itself.** It was ordering the driver
  array by a position integer that *is* that array's index, so the sort could
  never change anything. Removed as dead work rather than as an optimisation:
  the measured saving is 0.004 ms per second, which is nothing. The invariant it
  was guarding against is now checked directly, on every broadcast the stress
  test makes, in every phase.
- **A DNF keeps the place it was running in**, whatever ended the race - a
  disconnection, the admin closing the session, anything else. The results file
  records it beside the reason (`DNF - Disconnected (was P2)`).
- **A DNF is not always a nil score.** Three settings decide what one is worth:
  nothing (the default, as before), its place in the final classification, or
  the place it was actually running in when it stopped. The last of those can
  pay two drivers for the same position, which is what a series choosing it is
  asking for. A DNF is never counted as a win, and a disqualification still
  scores nothing.
- **Manual point adjustments.** Press ± on any standings row to add or remove
  points by hand, with a reason. Adjustments are kept as a ledger beside the
  points a driver earned and never folded into them, each with its reason and
  author, so a total can always be taken apart and checked - and removing one
  deletes it rather than posting an opposite entry. A whole round can be dropped
  from a driver's record when a race was scored wrongly.
- **Derbies score into the cup too.** A cup can be all races, all derbies or a
  mixture. Derbies score on a points table of their own (same presets, starting
  out matching the race table) on survival order - and unlike a race, *every*
  driver scores, because being eliminated is the result of a derby rather than a
  failure to produce one. Bonuses now belong to a discipline, so a derby can
  never collect a fastest-lap bonus; **Last Man Standing** is the derby one, and
  it pays only when somebody actually survived. Turning derby points off leaves
  derbies out of the cup entirely.
- **Standings keep race and derby apart and summarize them together.** The
  Combined table totals both; once a cup has held both kinds of event, Races and
  Derbies tabs show each championship on its own, each ranked on its own total.
- **Cup points.** A cup scores a championship across several races: position
  points for the race and optionally for qualifying, configurable bonus points
  for Fastest Lap, Halfway Led and Hard Charger, and standings that only an
  admin ending the cup can clear. Points survive Start Qualifying, Reset
  Session, a phase change and a server restart, because cup state lives in its
  own module and its own file (`cup.json`, kept out of the results directory so
  Clear Results Cache cannot reach it). Five scoring presets ship: 30P
  Aggressive, 25P Aggressive, 25P Moderate, 24P Linear and 35P Folk Race
  loading one fills the table, which you can then edit. With no cup running a
  race behaves exactly as it did. See [Cup points](docs/REFERENCE.md#cup-points).
- **A Cup tab**, under Race, with the scoring editor collapsed behind a toggle
  so the panel is one row until you want it. Drivers who are not admins see the
  standings read-only between sessions, and never during a live one.
- **Bonus points are configured, not coded.** The server ships a registry of
  bonus achievements and the panel builds a control per entry from it, so
  adding another kind of bonus later needs no UI work.

- **Rectangle arenas.** A derby boundary can now be pulled out from a center
  instead of driven corner by corner: stand where the middle should be, then set
  Width, Length and Rotation on sliders (with **Square** linking the first two).
  The four corners are derived from the shape and all sit at the center's
  height - the out-of-bounds test has always ignored height, so a flat plane is
  what the rule actually is.
- **The drive-and-place editor is unchanged and still there**, as the other half
  of a mode toggle. It remains the only way to build a non-rectangular arena.
  Switching between the two keeps the work: a rectangle becomes four ordinary
  markers, and a hand-driven arena becomes the rectangle that bounds it.
- **Wall height**, 2–30 m, for either kind of arena. Visual only.

### Changed

- **No car is handed its collisions back while another car is inside it - for
  any ghosted condition.** Previously only the driver's own reset ghost waited
  for a clear space; the field-wide ghosts (mass respawn, ghost qualifying) and
  the pit ghost were released on a timer, so cars could go solid still
  overlapping. And the clear check deliberately ignored cars that were
  themselves ghosts, which made it useless exactly where it is needed most:
  after a race the whole field is respawned at once, so every car was a ghost
  and every car looked clear to every other one. Every ghost now returns through
  one gate that asks one question, and a car that cannot go solid yet is retried
  until it can. Two overlapping ghosts cannot deadlock - being intangible is
  what lets them drive apart.
- **Loading a scoring preset fills the boxes.** The editors were re-seeded from
  the server "unless the buffer differs from it" - but pressing Load is exactly
  a case where the server's value changes, which that rule reads as an edit in
  progress. The boxes kept the old preset, and pressing Apply then posted those
  stale numbers back and turned the table into a hand-edited "Custom" one. The
  panel now re-seeds when the *server's* value has moved, so Load lands and
  typing is still safe from a broadcast arriving mid-edit. Both tables affected;
  both fixed.
- **The cup's dropdowns open.** The scoring presets and the driver picker were
  native `<select>` elements. In BeamNG's UI - Chromium Embedded Framework - a
  select popup is a separate OS window that never renders over the game, so the
  box showed its value and clicking it did nothing at all, with no error
  anywhere. They are now the same custom menu the track-layout picker has always
  used, and `ui_bindings_test` fails if a native `<select>` reappears.

- **The release package now spells the two folders `Client/` and `Server/`.**
  They map straight onto a BeamMP server's `Resources/Client` and
  `Resources/Server`, and Linux - where a good share of servers are hosted
  cares about the difference: the old lowercase folders dropped into
  `Resources/` looked installed and were simply never read, with no error to go
  on. It matched on Windows, which is why it survived this long. Upgrading on a
  Linux host, delete any leftover lowercase `Resources/client` or
  `Resources/server`. The packaging workflow now prints the layout on every run
  and refuses to publish a package missing either folder.

- **The derby arena is drawn as walls, not poles and rope** - a translucent
  panel per edge, drawn from both sides so it is there from inside the arena as
  well as outside it.
- **An active derby no longer looks like an editor.** Authoring visuals - the
  filled floor, corner numbers, the arena label, the center crosshair, the full
  set of numbered start slots - belong to an admin with the Derby Editor open.
  Everyone else, including that admin once a field has formed up, gets faint
  walls and a ground rail. The boundary itself is still always drawn during a
  derby; leaving it is what eliminates you. Start slots used to be drawn for
  every driver on the server whether or not a derby was near starting; now you
  see your own slot as you are placed on it, and nothing after GO.
- **Race and Derby are separated by mode.** A mode bar (🏁 Race · 💥 Derby ·
  ⚙ Admin) sits above the tab strip, and each mode carries its own controls and
  its own Editor sub-tab. The race session controls and the **Track layout
  picker used to render over the Derby tab**, offering a Load Layout button for a
  race nobody was setting up. Nothing was removed - every control is still there
  under the mode it belongs to, and the last sub-tab per mode is remembered.
- **The leaderboard follows the mode as well.** An admin in Derby mode was
  looking at a race table below the derby panel - and since a derby never
  touches race state, that table was the *last race's* field (or the last
  qualifying times), presented as though it were live. Derby mode now shows the
  derby standings there, on both derby sub-tabs, so the field is visible while
  an arena is being built. The duplicate copy of the standings inside the Derby
  panel is gone; there is one board, not two.

### Fixed

- **A car could be left ghosted for the rest of a race, and no reset would fix
  it.** The field-wide ghost reasons ("rivals are ghosts" during a mass respawn
  or qualifying) skip your own car when applying - but your car is identified by
  asking BeamMP who owns it, and a respawn opens a window where that question
  has no answer yet. The re-assert sweep fires inside that window and the reason
  lands on your own car; lifting it later skipped your car, because by then
  ownership *had* resolved. Nothing could take it off after that. A reset ghost
  layered on top came and went, and the car underneath stayed held - so it
  flashed solid as the timer ended and went straight back to being a ghost.
  Lifting a reason now skips nothing.
- **Reset Session clears the ghost roster.** A ghost ends when the client that
  owns it reports its car is clear, and a client that has been through a session
  reset has no such report to give - so a stuck ghost survived the reset and
  every other client kept seeing that car as intangible.
- **A car left parked in a pit stall no longer serves stop after stop.** The
  cooldown was meant to stop the box you are standing in re-triggering, but a
  timer only delays that: a car still in the stall when it expires is caught
  again, and again. Each stop freezes and ghosts it, so the car appears stuck as
  a ghost for the rest of the race - the reset ghost would count down, flash
  solid, and go straight back. Resetting in the pits is how a driver ends up
  parked there, since a reset in place leaves the car exactly where it stood.
  A stall now re-arms when the car **leaves** it, which is what "live on the
  next visit" always meant. Driving out and coming back still works normally.

- **A derby is now "live" for the UI from Form Up, not from GO.** Both the
  driver's minimal mode and their derby board keyed on `phase === 'running'`,
  which predates the two-step start - so a driver held on the derby grid through
  the countdown kept the full spectator chrome and the previous race's
  leaderboard until the field was released.
- **The joker route is violet again on track, and keeps its wording.** The
  checkpoint refactor moved drivers onto BeamNG's gate poles, whose stock
  alternate-route mode is *orange* - close enough to the main route's red-orange
  that the joker stopped reading as a separate route, on the one route where
  that mistake is a disqualification. The pole is now painted the same violet the
  editor uses, and the editor's own label sits above it: `JOKER 2/3`,
  `(lap 1: closed)`, `(used)`. The label is drawn separately because the engine's
  gate markers render no text whatsoever. A joker already taken now stays
  signposted, dimmed, instead of vanishing.
- **A pit stop is something you perform again, not something that happens to
  you.** The stall triggered on its box alone, so clipping a corner of one at
  racing speed seized the car and froze it mid-lane. You now have to bring the
  car to a stop inside the box; run through without stopping and you simply miss
  it, with no cooldown spent, so the stall is live on the next lap.
- **A car serving a pit stop is ghosted for the stop.** It is frozen, so it
  cannot move out of the way, and it is parked where everyone else arrives slowly
  and off-line. The ghost is re-asserted after the repair - that reloads the
  vehicle VM, which silently dropped it, the same way it drops the freeze - and
  it rides the server's reset-ghosting switch so every client agrees about which
  cars are ghosts.

### Compatibility

- **Saved arenas from earlier builds load unchanged**, as drive-and-place
  arenas. `derbyArenas.json` moves to `version: 2` by adding three optional
  fields; a v1 entry simply has none of them, so there is no migration step. A
  rectangle is stored as *both* its shape and the polygon it produced, so it
  loads back editable by slider and stays readable by anything that only
  understands the polygon.
- Gameplay reads `boundary` and nothing else, in both modes - the out-of-bounds
  test, the broadcast and the results export are untouched.
- Mixed client/server versions degrade cleanly: an older client ignores the new
  fields and reads the four corners as an ordinary polygon; an older server
  ignores the two new events.

## 0.6.0 - Checkpoint refactor

### Added

- **Race checkpoints now look like race checkpoints.** During a session a driver
  sees BeamNG's own gate poles on the next two gates rather than the whole
  circuit drawn as numbered rectangles. The rectangles are the editor's view and
  only an admin with the editor open sees them - filled, translucent, numbered,
  with an arrow showing which way through each gate counts.
- **Point-to-point stages.** A toggle on the Main Route row switches a track
  between a circuit and a sprint driven once from first gate to last. Saved with
  the layout; the gates relabel to START/FINISH, the header carries a badge, and
  the Laps field says "driven once" instead of accepting a number.
- **Pit stalls.** An optional pit lane: drive into a stall and the car is held,
  repaired in place and released. Stalls live outside the checkpoint list, so
  they can never affect laps or splits, and a pit stop is not a driver reset.
- **Every gate owns its size.** The first gate of a route takes the standard
  default and each one after inherits from the gate placed before it, so a
  creator sets it once and drives the route. The global width/height that every
  gate without an override read *live* is gone: nudging it resized the whole
  circuit retroactively with no way back. Existing layouts are unaffected
  each gate is given the size it was drawn with as the layout loads.
- Layout selection moved out of the editor into the session controls, so running
  a saved race never means opening the editor.

## 0.5.1 - Ghost release fix

### Fixed

- **A reset ghost could still last most of a race.** The occupancy check that
  decides when collisions come back has three ways to measure a car, and 0.5.0
  had only two of them plus a blunt fallback: if neither bounding box answered,
  the check fell through to a flat radius wide enough to contain the largest
  pair of vehicles. In a full field somebody is nearly always inside a radius
  that size, so the ghost stayed up. Between the boxes and that radius there is
  now a real measurement - the car's own dimensions, oriented by where it is
  facing - which every vehicle can answer for even when neither bounding box
  will say where it is. The radius is a genuine last resort again rather than
  the common path.

- **`raceManager.ghostStatus()`**, for the in-game Lua console. Reports whether
  a car is ghosted, WHICH of the three sources is measuring the space around it,
  and what is blocking the restore. There was previously no way to tell a field
  where the bounding boxes resolve from one where they never do, which is
  exactly the difference that produced this bug.

## 0.5.0 - Reset ghosting

### Added

- **Reset ghosting.** A driver who resets, recovers or teleports mid-session no
  longer reappears as a solid, stationary obstacle in the middle of the track.
  Their car loses vehicle-to-vehicle collisions for five seconds - in both
  directions, so it can neither be hit nor hit anyone - while world and terrain
  collision are untouched. Other drivers see the car go translucent and fade
  back to solid over the final second as a warning that contact is resuming;
  the ghosted driver gets their own countdown in the app. On by default, in
  races and in qualifying. See
  [Reset ghosting](docs/REFERENCE.md#reset-ghosting) for the seven settings.

- **An occupancy check before collisions come back.** Restoring collisions on
  two overlapping cars welds their node structures together, ends both races and
  cannot be undone. So the ghost does not simply expire: when the timer runs out
  the space around the car is measured against every other car - a real
  oriented-bounding-box test, so a car lying crossways through another is caught
  where a distance between origins would call it clear - and collisions return
  only on a frame that is provably clear. The check has no time limit and no
  override. A car parked inside another stays a ghost indefinitely and goes
  solid the moment the space clears. Every way of failing to *know* the space is
  clear counts as occupied.

- **Server-side ghost logging.** Every ghost records the driver, the race time,
  their running order, their lap and their distance to the next checkpoint, so
  reset-to-phase-through-a-pack is answerable from the log. A driver blocked
  inside another car for more than ten seconds is told to move clear and the
  block is logged. Both are warnings - nothing here penalises anyone.

- **The session's fastest lap is shown in gold** on every leaderboard, and the
  driver who set it is told so on the existing notice channel. The server owns
  which lap is fastest - it is tracked as laps are scored, not derived by
  scanning the field, and it rides on a broadcast that was already going out, so
  there is no extra per-frame or per-tick work. It belongs to the session: a new
  race starts with nobody holding it. Qualifying highlights the quali best,
  the race highlights the race best.

- **The results file records where each driver started.** A `Start` column
  between Pos and Driver, so a finishing position means something - "P2" reads
  very differently when the driver qualified eighth.

- **Half-way leader in the results.** Whoever completed the half-distance lap
  first, rounded **up** on an odd number of laps - a 5-lap race is decided at
  lap 3, the same as a 6-lap one. It is a lookup of the lap-leader table the
  Laps Led count already maintains, so it costs nothing. A one-lap race has no
  half way and reports none.

- **Hard Charger in the results.** The classified finisher who gained the most
  places between their grid slot and the flag, named at the foot of the race
  table with the gain. A tie goes to the higher finisher. Drivers who did not
  finish are not eligible, and if nobody gained a place the line is omitted
  rather than awarded to whoever went backwards least.

### Fixed

- **Cars could creep forward during the grid hold.** The hold was a single
  fire-and-forget freeze issued at placement, with nothing verifying it and
  nothing re-asserting it - and BeamNG reports the placement teleport back as a
  vehicle reset, which reloads the vehicle's Lua VM and takes the freeze with
  it. The re-apply only ran when that report was recognized as the mod's own
  echo, inside a 0.6 s window, so three ordinary things left a car free for the
  whole countdown: the report arriving late (likelier the more loaded the
  client), the driver pressing reset on the grid, and the driver reloading their
  vehicle on the grid. Because nothing re-asserted the freeze, any one of them
  was permanent.

  The hold is now **verified and server-authoritative**. Each client watches its
  own held car and puts it back on its slot if it moves or starts moving; each
  held car reports its position to the server, which judges it against the real
  slot coordinates and corrects anything more than 0.5 m off, logging the driver,
  distance, slot and race state. Reset-on-grid and respawn-on-grid put the driver
  back on their slot, still held. A car standing still is never touched, so
  revving against the hold and pre-selecting a gear still work. See
  [Holding the grid](docs/REFERENCE.md#holding-the-grid).

- **A car placed on the grid hovered and reset every frame** (regression, found
  in live testing). The hold guard treated a car settling onto its suspension as
  a car creeping off its slot, teleported it back up to the height it was
  dropped from, and the teleport was reported as a vehicle reset - every frame,
  spamming the console. Placement is now left alone until the car comes to rest,
  the resting position is what drift is measured from, distances are measured
  across the ground rather than in three dimensions, and a car that is merely
  moving is re-pinned where it stands instead of being teleported. The settle
  grace is not a window in which the hold is off: a car that drives away before
  it settles is still put back.

- **A reset ghost could last the whole race, and outlive it** (regression, found
  in live testing). The occupancy check answered "occupied" on *any* uncertainty,
  including a car it simply could not measure - and that was a verdict nothing
  could revisit, so one unmeasurable vehicle anywhere on the map kept a driver
  ghosted indefinitely. `getSpawnWorldOOBB` returns nil more often than assumed;
  BeamNG's own code nil-guards it.

  Uncertainty is still resolved conservatively, but it now always resolves.
  Bounds fall back to the axis-aligned world box (the same one BeamNG's spawn
  occupancy test uses), and a car that still cannot be measured is judged on
  distance instead of being assumed to be inside us - conservative, but finite.
  Waiting for a car to report a bounding box before starting its timer is capped
  too, since that was a second way to wait forever. The block reason is logged,
  so a ghost that does persist says why. Separately, the end of a session now
  clears every car in the world rather than only the ones this client believes it
  ghosted: a session ending leaves nothing intangible, whatever the bookkeeping
  thinks.

- **The end-of-session respawn only ghosted the drivers being respawned.** A
  driver still running when the session ended never lost their car, so their
  client ignored the release and they sat solid in the middle of a field
  materialising around them. Every client now ghosts for the respawn window, and
  a car that appears during one is ghosted immediately rather than waiting up to
  two seconds for the re-assert sweep.

- **Beating your own fastest lap said nothing.** The notice was keyed on who
  held the lap, so a driver improving their own best - the case they most want
  to hear about - saw nothing because the holder had not changed. It is keyed on
  the time as well now.

- **Ghost qualifying never actually removed collisions.** It probed
  `MPVehicleGE` for `setGhostMode` / `setGhosts` / `enableGhostMode`, none of
  which exist on any BeamMP build, and fell back to fading rival cars while
  leaving them solid - so the rule looked as though it worked and did not. The
  collision toggle is BeamNG's own vehicle-side `obj:setGhostEnabled`, reached
  through `queueLuaCommand`. Ghost qualifying now does what it has always said
  it does. `docs/COMPATIBILITY.md` recorded the wrong conclusion and has been
  corrected.

- **Field placement no longer skips a rival's car when your own has been
  deleted.** The placement ghost excluded "the car this client is attached to",
  and the moment your car is removed the game attaches you to somebody else's
  so the one car you were about to be respawned next to was the only solid thing
  on track. It now asks which car is genuinely *ours*.

### Changed

- Ghosting is refcounted **per vehicle** rather than as one global flag, so
  simultaneous ghosts are independent and none can end another's. Qualifying,
  field placement and reset ghosting all share that one mechanism.

- Ghost state is broadcast keyed by **player id**, not vehicle id: a vehicle id
  is a local scene-object id and refers to a different car on every client.
  The authoritative roster rides on the ordinary state broadcast, so a client
  joining or reconnecting mid-ghost sees it correctly, with a one-shot event
  alongside it so the ghost applies immediately rather than on the next state
  push.

- Remaining ghost time travels as an absolute end time on the server clock, so
  latency makes a ghost *shorter* on a late client rather than longer, and every
  client agrees on the instant the fade completes.
