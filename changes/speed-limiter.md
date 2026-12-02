#### Added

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
- **PIT LIMITER · 40 MPH** on the driver bar while a limiter holds the car, and
  *PIT LANE* / *PIT EXIT* notices on the way in and out. A car with no limiter
  (a mod car with its own controller, or a game older than v0.40) is told to
  hold the speed itself and is warned as before.
- `config.json` keys `cautionSpeedLimiter`, `pitSpeed`, `pitSpeedUnit`,
  `pitSpeedLimiter` and `pitLaneRadius`, kept in `Data/rules.json` and rulesets.
