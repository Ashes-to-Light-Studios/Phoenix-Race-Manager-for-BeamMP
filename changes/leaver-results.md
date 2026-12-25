#### Fixed

- **A driver who disconnects keeps their own result.** BeamMP gives a free
  player slot to the next player who joins. If that happened before the next
  grid, the newcomer took over the leaver's place: their laps, their DNF, their
  cup points and their League Manager entry, and the driver who raced was in
  none of them. Now the result stays with the driver who drove it, and the
  newcomer starts with nothing.
- **Drivers who reconnect in another order no longer swap results.** After a
  dropout during a session, each driver gets their own laps, qualifying time,
  heat transfer or disqualification back, whichever slot they come back on.
  **Put in** then carries on from their own lap.
- **A guest who reconnects can have their race back.** BeamMP gives a guest a new
  name on every join, so the server cannot know them. Set their display name
  again, or assign them on the Cup tab, and they have the laps they left with;
  then **Put in**. Both lists mark who has left, and the Cup tab's **Drivers**
  list now keeps up as players join and leave.
- **Drag: an entrant who reconnects is called to their lane again**, after a
  server restart too. They stayed offline on the ladder and lost every pass they
  had left.
- **Derby and drag: the same for a driver who has left.** A derby result no
  longer takes the display name or cup entry of whoever has the slot now, or
  their number and color on the broadcast board. A drag tournament that somebody
  left before the end is scored for the cup again: the whole round was lost. A
  winner who left still gets the win.
- **Derby: a driver who drops out in the 3-2-1 is out of the derby.** They stayed
  In Arena with no car, were never counted out, and could win as the last one
  standing.
- **Race control's lists follow the driver.** Contacts, Reports and After the
  race point at the right driver after a slot changes hands, and only somebody
  who was in the race can report.
