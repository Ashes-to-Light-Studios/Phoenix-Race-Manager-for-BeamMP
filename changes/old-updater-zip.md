#### Fixed

- **Update and restart works again from 0.36.1 and older.** Those servers said
  "Could not check: release v0.37.0 has no" and the old zip name, because 0.37.0
  renamed the release zip. Each release, 0.37.0 included, now also has the same
  zip under the old name, so servers on 0.25.0 or newer update from the Admin tab
  with no update by hand first.
