#### Added

- **Wrong passwords lock the login.** Five of them lock that player out of the
  admin login for a minute, and longer each time after, up to 15 minutes.
  Reconnecting does not get round it, and race control is told who it was. See
  [Wrong passwords](docs/REFERENCE.md#wrong-passwords).
- **A warning while the admin password is still the default.** On the server
  console at every start, and to full admins in chat and on the panel, with a
  button to the box that changes it.
- **Ended cups are kept.** End Cup writes the final standings to a file in
  `Data/cups/` first, and does not end the cup if it cannot. See
  [Cups that were ended](docs/REFERENCE.md#cups-that-were-ended).
- **Lap times are checked against the server's clock.** One more than 5 seconds
  quicker than the server measured sets no best lap, qualifying time or record.
  The lap still counts, and the driver and race control are told. `lapTimeSlack`
  in `config.json` changes the 5 seconds, and 0 turns it off. See
  [Lap times and the server's clock](docs/REFERENCE.md#lap-times-and-the-servers-clock).

#### Changed

- **Ending a cup needs the admin password** once anything has been scored, and so
  does Start New Cup over a paused one. A moderator could do both.
