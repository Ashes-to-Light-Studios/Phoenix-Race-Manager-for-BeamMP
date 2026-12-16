#### Added

- **Reset penalty.** An optional rule, off as shipped, under **Race → Resets
  and penalties**. A reset in a race under green costs seconds (5 by default)
  that must be served in the pits within a lap (configurable), or the driver
  is disqualified at the flag; Optional and Race time serving work as they do
  for track cuts. A reset under caution costs no time: the car goes to the tail
  of its own lap, and gets the seconds only if it is not there at the green.
  Resets in the seconds before a caution is called (10 by default), the crash
  that caused it, go to the tail too, in the order they reset, with their
  seconds taken back. Race control can still place any of them by hand. Every
  value is configurable in the panel, rulesets and `config.json`.
