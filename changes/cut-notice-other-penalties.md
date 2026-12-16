#### Fixed

- **Only a track cut is announced as one.** With the checkpoint-skip rule on,
  seconds from anything else (race control's **Add time**, a jump start, an
  extra joker run, a black flag not served, a reset penalty) also popped up on
  the driver's HUD as `Checkpoint skipped: +Xs penalty`. The HUD notice now
  counts only the seconds the skip rule added; the others are still told in
  their own words.
