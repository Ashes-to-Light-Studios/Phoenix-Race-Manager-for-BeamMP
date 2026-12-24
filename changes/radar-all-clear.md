#### Fixed

- **A car that is gone leaves PhoenixRM Radar at once.** When the last car near
  you vanished (reset or teleported away, spectating, left the server), it
  stayed drawn where it had been for up to a second, its red or amber spotter
  bar lit with it, and the radar faded a second late. The app failed on every
  "nobody near" message, up to eight each time, and logged an error for each.
- **The Track editor counts an empty track as Main (0)**, not Main (). The same
  mistake in the main app, which also stopped it partway through reading the
  game's state offline.
