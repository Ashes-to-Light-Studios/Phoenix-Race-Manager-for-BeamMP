**Broadcast Feed: live race data for your stream**

Phoenix Race Manager feeds live race data to OBS, vMix or your own page: running order, grid, laps, gaps, pit stops, flags and what just happened, and the demo derby and drag ladder too. Your own game serves it, so it works on a rented server. Anyone can run it: a streamer, or a commentator spectating from another PC.

**Turn it on**
Open Feed on the menu bar and press Turn on. It stays on until you turn it off. The port is 8128 unless you change it.

**OBS**
Add a Browser source, untick Local file, and paste:
`http://127.0.0.1:8128/overlay?view=tower`
The page is transparent. Add one source per view:
- `view=tower` the running order
- `view=grid` the starting grid
- `view=banner` flag, lap and clock
- `view=results` the classification
- `view=ticker` what just happened
- `view=map` the track with every car on it
- `view=bracket` the drag ladder
- `view=pass` the drag pass on the strip
During a derby or a ladder the views show it. Add `&demo=1` (or `&demo=derby`, `&demo=drag`) to set up a scene on a sample.

**vMix**
Data Sources, JSON, URL `http://127.0.0.1:8128/drivers.json`, refresh every second. The fields ending in Text are ready to show.

**Make it yours**
In the Feed panel press Copy editor link and paste it into your browser (the game cannot open it for you). Start from a preset, change the colors, logos, fonts and tower columns, then Save. Admins and moderators can save a look on the server so every streamer in the league matches.

**Streaming from another PC**
Allow Other PCs in the Feed panel, let BeamNG through the Windows firewall on Private networks, and use the address the panel shows instead of 127.0.0.1.

**Race directors**
Turn on the Race control page in the Feed panel to run the session from a second screen or a phone. Keep its link off stream.

**Says Waiting?**
Your game is not connected to the server, or the feed is off. It reconnects by itself. Use 127.0.0.1, not localhost.
