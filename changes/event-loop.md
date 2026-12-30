#### Added

- **Event loops: a race night with no admin.** Make a list of races and derbies on
  the new **Loop** tab. The server runs practice, qualifying, the grid and the race
  on a timer, one event after another, and scores them as one cup. At the end it
  resets the points and starts over, goes on to another loop you saved, or stops.
- **Drivers join a loop when they like.** Nobody is in it until they press
  **JOIN** on the bar at the top of the panel. That works during qualifying and up
  to half way through a race on a circuit; later than that, they are in from the
  next session. **Leave** works at any time. Whoever is not ready when the grid
  time runs out is out until they join again.
- **Each event has its own length and rules**, from a saved ruleset if you pick
  one. The server's own rules come back after it.
- **Skip ahead, Stop and Resume**, and after a restart the loop goes on from the
  event it was on, or the next one if its results were in. On the server console: `prm loops`, `prm loop NAME`, and
  `prm loop stop`, `skip` or `resume`.
