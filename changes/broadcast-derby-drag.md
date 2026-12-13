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

#### Fixed

- **The Broadcast board's fastest lap and flag stand down for a derby.** The
  strip showed the previous race's fastest lap and flag while an arena was
  running.
