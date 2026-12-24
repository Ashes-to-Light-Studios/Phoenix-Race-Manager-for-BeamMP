#### Fixed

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
