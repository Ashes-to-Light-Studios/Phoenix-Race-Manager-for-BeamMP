#### Added

- **No finish under caution.** **No caution finish** in Race settings takes a
  number of laps: a lap the leader completes under caution within the last that
  many does not count, and the race goes a lap further for each, so it always
  ends green. Off as shipped (`cautionLastLaps` in `config.json`). See
  [No finish under caution](docs/REFERENCE.md#no-finish-under-caution).
- **+1 lap / −1 lap.** While a lap race runs, an admin adds laps to it or takes
  them off, beside the caution buttons and on the race control page. Never
  below the lap the leader is on, and not once the checkered flag is out.
