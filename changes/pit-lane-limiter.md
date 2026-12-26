#### Fixed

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
