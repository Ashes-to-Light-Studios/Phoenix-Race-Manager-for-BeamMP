#### Fixed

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
