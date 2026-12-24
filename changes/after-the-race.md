#### Added

- **Penalties after the race.** Once a race is over, the Race control strip becomes
  **After the race** until the next grid: add or remove time, give or take a lap,
  disqualify or reinstate a driver, each with an **Undo**. The board, the results
  file, the cup, heat transfers, lap records, **Laps**, the Discord post and the
  League Manager all follow. See [After the race](docs/REFERENCE.md#after-the-race).
- **Provisional results.** Off by default: Race tab, **After the race**, **Results
  provisional for**. Set how many minutes race control has before a race's results
  are final. Every panel counts it down, and the results file, Discord and the
  overlay say provisional. **Make final** ends it early, **+5 min** adds to it, and
  the next grid ends it too. The League Manager gets the race once it is final.
- **Driver reports.** Off by default, in the same place. Drivers in a race get a
  **Report** button, and race control gets a list with **Watch**, **Rule on** and
  **No action**. Nobody else sees a report, and whoever sent it is told the outcome.
- The [race control page](docs/REFERENCE.md#race-control-page) has all of it, and
  the broadcast feed's `session` has `results`: provisional, final or corrected.
