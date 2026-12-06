#### Added

- **Lap records: a Practice tab.** Records now has Sessions and Practice at the
  top. Practice shows each driver's best practice lap on every saved circuit,
  auto practice included, kept across restarts in
  `Data/Lap Records/Practice/<map>.json`. A lap on a track changed in the
  editor, or driven with tires switched off, sets nothing. The admin clears it
  as the sessions' board.
- **Tire wear: Flat when worn out.** Off as shipped. With it on, a tire worn to
  0% goes flat instead of running on at the worn grip. In a session or practice
  only new tires at a pit stop fix it, which needs Repair allowed. Set under
  Race, Tires, and kept in rulesets.
