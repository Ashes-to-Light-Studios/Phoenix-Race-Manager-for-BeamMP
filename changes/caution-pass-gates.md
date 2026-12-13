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
