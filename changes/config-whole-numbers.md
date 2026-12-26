#### Changed

- **A fraction in a whole-number setting in `config.json` is cut to the whole
  number.** `"totalLaps": 7.8` is 7 laps. Some settings kept the fraction and
  some rounded it. Half-second settings still take halves.
