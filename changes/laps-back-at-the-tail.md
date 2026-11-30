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
