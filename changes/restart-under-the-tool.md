#### Fixed

- **Update and restart, or a map switch, could leave the Management Tool
  showing the server as stopped.** The tool's config check misses a change
  made just after one of its checks. Race Manager then waited, gave up, and
  restarted the server itself, outside the tool. While it waits it now changes
  the config again once per check interval, so the tool restarts the server
  and keeps it. For an update this takes effect from the update *after* this
  one: an update runs the updater of the version being replaced.
- **A restart from Race Manager could hang for minutes.** When Race Manager
  restarts the server itself, it waits for the old server to exit. An old
  server still exiting after about a minute is now stopped hard, so the new
  one starts.
