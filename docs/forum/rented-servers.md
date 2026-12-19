**Rented servers and the server console**

Each release has two zips. They race the same and keep the same data.

**PhoenixRM-vX.Y.Z-hosted.zip** is for a rented server. It never starts other programs on the server, which some hosts refuse to allow.
**PhoenixRM-vX.Y.Z.zip** is the full version, for your own machine or a host that allows it. It can also restart the server, update from inside the game and post results to Discord.

**Install on a rented server**
1. Stop the server.
2. Download the newest hosted zip, upload it into Resources/ and extract it there:
<https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest/download/PhoenixRM-hosted.zip>
3. Delete the zip and start the server.
If your host installs mods for you, send them the hosted zip. The README.txt inside says what the server files do.

**Let yourself in**
On the server's console, type:
`prm admin add YourBeamMPName`
Then join. You are signed in as an admin.

**More console commands**
`prm help` lists them all.
`prm settings` shows the groups of settings, `prm settings pits` one group.
`prm set laps 25` changes one.
`prm tracks` and `prm track NAME` load a track.
`prm maps` and `prm map NAME` switch the map.
`prm grid`, `prm start` and `prm end` run a race.
No console? Everything here is on the Admin tab too.

**Add a map**
1. Upload its zip to Resources/Client.
2. Type `reloadmods` on the console (BeamMP 3.9 or newer), or restart the server.
3. Switch to it from the Admin tab or with `prm map NAME`.
Everyone is asked to rejoin, and the server does not restart.
