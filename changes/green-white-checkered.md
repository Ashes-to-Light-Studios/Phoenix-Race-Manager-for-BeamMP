#### Added

- **Green-white-checkered.** A **Green-white-checkered** setting in Race
  settings takes a number of attempts (off as shipped). A race that would end
  under caution goes on: after the restart, one green lap, the white flag, the
  checkered. A caution before the white is another attempt; once they are used
  up the race can end under caution. A caution after the white still ends the
  race. While on it replaces **No caution finish**. See
  [Green-white-checkered](docs/REFERENCE.md#green-white-checkered).

#### Fixed

- **No checkered flag on a caution lap that will not count.** With **No caution
  finish** on, the leader was shown the checkered flag at the line on every lap
  under caution near the end. The white and checkered are now held while the
  crossing cannot end the race.
- **A restart no longer ends the race at the green.** When the green fell on
  the run to the line, the leader's crossing counted as a green lap, so a race
  in its last laps under **No caution finish** ended right at the restart. That
  crossing is a lap under caution, as it already was when the green fell at the
  line.
- **Freeze at the call: the lap a caution is called on is not a lap under it**
  for **No caution finish**, as the docs said. A caution frozen on the last lap
  no longer extends the race.
