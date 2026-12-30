#### Added

- **Runs on PhoenixMP.** PRM works on our own multiplayer server, with a package of its
  own: `python tools/deploy.py --phoenixmp`.
  Admins of the server are signed in on their own, display names follow a player's
  key the way they follow a BeamMP account, and the password PRM ships with opens
  nothing there. A name an admin approves while its driver is on the server is on the
  board, the grid and the cup at once. BeamMP servers work as before.
- **Crash damage, per event, on a PhoenixMP server.** Smooth racing, matching wrecks, or
  automatic: matching in a derby and smooth in a race. Kept in rulesets.
- **Discord and League Manager posts from a PhoenixMP server.** The server sends them
  itself, to the sites its owner lists as `web` in `server.toml`.
