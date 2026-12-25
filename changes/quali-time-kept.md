#### Fixed

- **A driver who disconnects after qualifying keeps their time.** Dropping out
  between qualifying and the grid lost it, and they started last. Now they have
  it again when they are back, whichever slot they come back on, and so do the
  results file and the League Manager. That also goes for a driver who misses a
  race and is back for the next one, and for a whole server that drops out and
  returns in another order. A guest has it once an admin sets their display name
  or assigns them on the Cup tab.
- **An old qualifying time no longer orders a new night's grid.** On a server
  that is never restarted, a driver could come back days later, or on another
  map, with the last qualifying's time. A map switch now clears every time, and
  a driver who comes back more than six hours after qualifying has none.
