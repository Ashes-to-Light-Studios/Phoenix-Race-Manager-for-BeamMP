#### Added

- **Blue flags switch.** **Blue flags** in Race settings, and on the race
  control page, turns them off for the whole field at any time, mid-race
  included. `blueFlags` in `config.json` sets the default (on). See
  [The blue flag](docs/REFERENCE.md#the-blue-flag).

#### Changed

- **Blue flags are quieter.** A backmarker dicing with a faster car got a
  flash, a HUD line and a light every time the two swapped places. The notice
  now comes at most once every 30 seconds (the flag itself still shows while it
  is out), a flag that went down rests 8 seconds before it can be lit again
  (`blueFlagRearm` in `config.json`), and the "backmarker ahead" heads-up stays
  in the app instead of the HUD.
