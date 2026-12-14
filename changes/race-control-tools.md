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

#### Fixed

- **A car that pits under caution restarts where it rejoins the field.** The
  frozen order used to keep it in its place, so every car that drove by it in the
  pits was told it had passed under caution and to give the place back, and it
  rejoined where it had stopped. Now it is out of the order from the stop, a car
  going by it passes nobody, and it goes back in behind every car of its lap that
  went by, at the first checkpoint after the stop. See
  [Pitting under caution](docs/REFERENCE.md#pitting-under-caution).
