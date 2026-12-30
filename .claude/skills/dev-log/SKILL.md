---
name: dev-log
description: Write the Discord dev-log post for a Phoenix Race Manager release, short and ready to paste. Use with every release, unasked, and when asked for a dev-log, dev log, devlog, or a Discord post about what a version changed.
---

# Write a PRM dev-log

For players and admins, not developers. The user pastes it: never post it.
(Publishing a release already posts the raw changelog to Discord. This is the
readable version.)

1. **Version.** The one named, else the newest `## X.Y.Z` in `CHANGELOG.md`.
   Unreleased work: the `changes/*.md` files, and say it is not out yet.
2. **Read** that section. Check each fact against the code or
   `docs/REFERENCE.md`, not memory: the default, and the setting's label and
   group as `ui/modules/apps/RaceManager/panel/*.html` spells them now (menus get
   renamed, so older dev-logs can be wrong).
3. **Write** `Claude outputs/devlog-YYYY-MM-DD.md` (gitignored; add `-X.Y.Z`
   if that date is taken). The last few there show the tone.
4. **Check:** `python .claude/skills/dev-log/check.py "Claude outputs/devlog-YYYY-MM-DD.md"`
5. **Hand over** the whole post in a `text` code block, ready to copy. Below
   it, outside the post, name anything in it not yet tested in the game.

## Shape

```text
Phoenix Race Manager X.Y.Z: dev log

Worn-out tires go flat
With Flat when worn out on, a tire that reaches 0% goes flat, and only new tires at a pit stop fix it. Off by default; turn it on under Race rules, Tires and drafting.
```

- A plain heading per change, biggest first. Join small related ones.
- 1 to 4 short sentences each: what a driver or admin will notice, the default
  ("Off by default"), and where the setting is.
- Last, if needed: what everyone must do (game or BeamMP version, Garage List).
- Leave out code, file and setting-key names, test counts, PR numbers and fixes
  nobody would have noticed.
- Plain text only: no emojis, bold, bullets, links, em dashes or sign-off.
- One Discord message, 2,000 characters at most. Aim for 800 to 1,400, and cut
  detail before going over.
