Phoenix Race Manager (PRM), hosted version
==========================================
Version @VERSION@

A BeamMP mod for running races. This version is for rented servers. It is the
same mod as the full version, without the server files that start other programs.

INSTALL
  1. Stop the server.
  2. Extract the zip into the server's Resources folder, so you have:
       Resources/Client/PhoenixRM Client.zip
       Resources/Server/PhoenixRM Server/main.lua (and the files beside it)
  3. Start the server.
  If you had the full version, delete hosttools.lua, update.lua and discord.lua
  from Resources/Server/PhoenixRM Server.

FIRST LOGIN
  On the server console, type:   prm admin add YourBeamMPName
  You are then signed in whenever you join. "prm help" lists the rest.
  Without a console: the first password is "phoenix", on the Admin tab in game.
  Change it there.

UPDATE
  Do the same again with the newer zip. Keep the Data folder inside
  Resources/Server/PhoenixRM Server: it holds the tracks, results and settings.
  The zip has no Data folder, so extracting it over the old files never touches
  them. Newest version, always at this address:
  https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest/download/PhoenixRM-hosted.zip

FOR THE HOST'S STAFF
  Adding PRM to a catalog:
      https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/blob/main/docs/GAME-HOSTS.md
  What the server files do:
    - Lua source only, not packed or obfuscated. Source and issues:
      https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP
    - They keep their data in Resources/Server/PhoenixRM Server/Data.
    - If an install from before version 0.24.0 is found, its files are moved to
      the _attic folder at the first start.
    - They can change the map while the server runs, with BeamMP's own MP.Set.
  What they do not do:
    - Start other programs or run shell commands.
    - Open network connections, or download or update anything.
    - Stop or restart the server, or change ServerConfig.toml.
