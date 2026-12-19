#### Added

- **A hosted version for rented servers.** Each release now has a second zip,
  `RaceManager-vX.Y.Z-hosted.zip`: the same mod without the server files that
  start other programs, for game hosts that refuse them. It races, saves results
  and switches between loaded maps the same. It does not restart the server,
  update from the game or post to Discord, and the Admin tab shows what to do
  instead.
- **`prm` commands on the server console.** `prm help` lists them: change any race
  rule, add an admin by BeamMP account, load a track, switch the map, and form,
  start or end a session. They work on your own server window and on a hosting
  panel's console, with nobody connected.
- **Load a new map without a restart.** Upload its zip to `Resources/Client`, type
  BeamMP's own `reloadmods` on the console (3.9 or newer), and it can be switched
  to at once.

#### Changed

- Everything that starts another program for a map switch, a restart or the
  League Manager is in one server file, `hosttools.lua`. The full version works as
  before.
- The in-game updater refuses the hosted zip, which would take in-game updates
  away, and says which one to use.
- The console line about a map found in two zips names the folders, and shows
  once.
