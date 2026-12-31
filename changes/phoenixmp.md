#### Added

- **Runs on PhoenixMP.** PRM works on our own multiplayer server, with a package of its
  own: `python tools/deploy.py --phoenixmp`.
  Admins of the server are signed in on their own, display names follow a player's
  key the way they follow a BeamMP account, and the password PRM ships with opens
  nothing there. A name an admin approves while its driver is on the server is on the
  board, the grid and the cup at once. BeamMP servers work as before.
- **Crash damage, per event, on a PhoenixMP server.** Smooth racing, matching wrecks, or
  automatic: matching in a derby and smooth in a race. Kept in rulesets.
- **AI drivers go as fast as you do.** *Record Map* keeps how fast the lap was driven,
  and they brake, lift and accelerate where you did. Skill is how much of your speed they
  manage. They slow down for good where they slid off or were put back.
- **AI drivers keep off walls.** They measure the room beside their line, and a recorded
  lap is driven where you drove it. *Road width* used to move it by several meters, into
  a wall if there was one.
- **AI drivers on dirt.** They turn in harder, spin their wheels and slide as loose ground
  wants it. All of that used to make them lift.
- **AI drivers are in the cup once**, however often they leave and come back. The entries
  that doubled before are put together, points and all.
- **Discord and League Manager posts from a PhoenixMP server.** The server sends them
  itself, to the sites its owner lists as `web` in `server.toml`.
