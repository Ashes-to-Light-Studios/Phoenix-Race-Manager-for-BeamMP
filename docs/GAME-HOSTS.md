# Phoenix Race Manager for game hosts

For a host's staff: how to add Phoenix Race Manager (PRM), a free race management
mod for BeamMP, to a plugin catalog, and keep it up to date.

## The short version

| | |
|---|---|
| **Download, always the newest** | [`PhoenixRM-hosted.zip`](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest/download/PhoenixRM-hosted.zip) |
| **Install** | Extract it into the server's `Resources/` folder |
| **Update** | The same again, with the server stopped |
| **Keep on every update** | `Resources/Server/PhoenixRM Server/Data/` |
| **License** | [MIT](../LICENSE): free to host and distribute |
| **Needs** | BeamMP-Server. No database, other plugin, extra port or setup file |

This is the **hosted version**, made for rented servers. It starts no other
programs. Please do not offer `PhoenixRM-vX.Y.Z.zip` in a catalog: that is the full
version, which can.

## The catalog listing

Please list it as **PhoenixRM**, without "hosted". The file name has that word only
to tell the two zips apart on the release page.

| | |
|---|---|
| **Name** | PhoenixRM |
| **Full name** | Phoenix Race Manager |
| **Short description** | Run full race events on your BeamMP server: qualifying, grids, live timing, flags, pit stops and results. |
| **Made by** | Ashes to Light Studios |
| **Website** | <https://phoenixracemanager.com/> |
| **Logo** | <https://phoenixracemanager.com/logo.jpg> |

## Keep the Data folder

The customer's tracks, results, settings and admins are in
`Resources/Server/PhoenixRM Server/Data/`. The zip has no `Data` folder, so
extracting it over the old files never touches them.

**An updater that deletes the plugin folder first must put `Data/` back**, or the
customer loses everything they made.

## What it installs

| In the zip and in `Resources/` | What it is |
|---|---|
| `Client/PhoenixRM Client.zip` | The mod players get. BeamMP sends it to them as they join. Leave it zipped |
| `Server/PhoenixRM Server/` | The server plugin: Lua files, `LICENSE` and `README.txt` |

Those names never change between versions, so an update overwrites the old files.
Always update both parts together.

## Update

1. Stop the server. BeamMP reloads plugin files the moment they change, so an
   update into a running server mixes two versions.
2. Extract the new zip into `Resources/`, over the old files.
3. Delete any `.lua` file in `Resources/Server/PhoenixRM Server/` that the new zip
   does not have. BeamMP runs every one it finds there.
4. Start the server. Players get the new version as they join.

## Check for a new version

GitHub answers this without an account:

```
https://api.github.com/repos/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/releases/latest
```

- `tag_name` is the newest version, such as `v1.2.3`.
- In `assets`, the entry named `PhoenixRM-hosted.zip` has the download address
  (`browser_download_url`) and its SHA-256 (`digest`).

The installed version is on the `Version` line of `README.txt` in the plugin
folder. Each release also has the same file with the version in its name,
`PhoenixRM-vX.Y.Z-hosted.zip`, for a catalog that pins one.

To be told by email instead, press **Watch**, **Custom**, **Releases** on the
[GitHub page](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP).

## First login

The customer types this on the server console, then joins:

```
prm admin add TheirBeamMPName
```

With no console, the first password is `phoenix`, on the Admin tab in game. They
should change it there.

## What the server files do

- They are plain Lua, not packed or obfuscated.
- They keep their data in their own `Data` folder.
- They change the map while the server runs, with BeamMP's `MP.Set`. If
  `BEAMMP_PROVIDER_DISABLE_MP_SET` is set, the customer changes it in your panel
  instead.
- If an install from before version 0.24.0 is found, they move its files to
  `_attic` at the first start.

They do not start programs or run shell commands, open network connections,
download or update anything, stop or restart the server, or change
`ServerConfig.toml`.

## Remove

Stop the server, then delete `Resources/Client/PhoenixRM Client.zip` and
`Resources/Server/PhoenixRM Server/`. Keep a copy of `Data/` if the customer may
come back to it.

## Questions

If something here breaks one of your rules, open an
[issue](https://github.com/Ashes-to-Light-Studios/Phoenix-Race-Manager-for-BeamMP/issues) that names the file and the rule.
