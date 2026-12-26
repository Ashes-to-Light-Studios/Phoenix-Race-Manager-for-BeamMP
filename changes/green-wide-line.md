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
