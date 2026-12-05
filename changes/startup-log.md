#### Changed

- **A shorter server startup log.** What the plugin read at startup is now one
  line: `Server plugin loaded (build ..., map: ...)` followed by the number of
  settings, layouts, derby arenas, saved rulesets, approved vehicles and display
  names. The separate lines for each, the race settings summary, "Track state
  cleared: server startup" and the teams count are gone. Anything that needs
  reading (a file that does not parse, a migration, rules edited in
  config.json, a restart that took too long) still gets its own line.

#### Fixed

- **BeamMP warnings after a restart.** `File ... couldn't be accessed, so it
  was removed from plugin hot reload monitor` for `lastStop.json` and
  `relaunch.cmd` no longer appears. Race Manager now keeps those files instead
  of deleting them at startup, so BeamMP has nothing to warn about.
