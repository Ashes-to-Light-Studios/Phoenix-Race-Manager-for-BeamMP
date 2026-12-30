#### Added

- **Track limits.** Leaving the paved track with every tire and keeping the speed
  now costs a warning, then the same penalty as a checkpoint skip: seconds, a lift
  or both. The lap sets no time, in qualifying and practice too. Curbs are part of
  the track, and a spin that already cost time is let off. Off as shipped, under
  **Race, Resets and penalties**, with 3 warnings and 65% of the speed kept as the
  mark. It reads the ground under each driver's own tires, so it is for paved
  layouts: it cannot see paved runoff or the edge of a dirt track.
- **PhoenixRM Lights shows track limits.** A flashing black and white flag with the
  warning or the penalty, then `NO TIME THIS LAP` until the line. A lap cut by a
  checkpoint skip shows that too.

#### Changed

- **The penalty boxes under Checkpoint skips are open with either rule on**, since
  track limits use the same penalty. The lap history and the results file now call
  the mark on such a lap a track cut.
- **The results show the laps completed that set no time for a track cut**:
  `2 laps cut` beside the name on the qualifying and race boards, and a count in
  the Discord post. Only the results file said so before.
