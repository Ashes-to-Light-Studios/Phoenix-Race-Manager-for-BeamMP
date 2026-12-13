**Updating PRM**

An update never touches your tracks, arenas, settings, cup, roster, garage, lap records or results. They all live in Resources/Server/PhoenixRM Server/Data/, and a release has no Data folder in it. Players install nothing: BeamMP sends them the new version when they join after the restart.

Pick the way that fits your server.

**Hosting panel: from inside the game (0.28.0 and later)**
1. Download RaceManager-vX.Y.Z.zip from the release page.
2. Log in with the admin password. On the Admin tab, in the Updates row, press Open folder, put the zip there and press Refresh.
3. Press Send to server. Nobody is disconnected.
4. Check the SHA-256 the row shows against the release page, then press Install and restart.
No stopping, no uploading, and it works with Online features off.

**Your own machine**
Run the installer again: PRM-Setup.exe on Windows, or PRM-Install.sh in the server's folder on Linux. Stop the server first: the installers will not run while it is up. Anything they replace is kept in _attic/.

Or turn on Online features on the Admin tab. The server then checks for a new release each time it starts, and Update and restart installs it. Leave it off on a rented server: some hosts cut off a server that goes online by itself.

**By hand**
1. Stop the server.
2. Upload the zip into Resources/ itself, not Resources/Server/.
3. Extract it there and let it replace the old files.
4. Delete the zip and start the server.
Use this for the first move to 0.28.0.

**Coming from 0.23 or older?**
The folders were renamed in 0.24. Update by hand or with an installer, not from the game. After a by-hand update, restart the server once more when the console asks.
