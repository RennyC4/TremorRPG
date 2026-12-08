# Character screen: trim the equipment list — 2026-12-08

Backup of the `show_character` screen change Jeremy asked for on 2026-12-08.
`character-screen.patch` is the full diff against GitHub `main` at `aacd58e`.

## What changed

- `data/dev/src/client/cl_hud.qc` (`UI_DrawPlayerSummary`, the `show_character` screen):
  removed the `Armor:`, `Helmet:`, `Shoulders:`, `Greaves:`, `Cape:`, `Gloves:`, `Boots:`
  and `Neck:` / `Rings:` text lines from the equipment list.
- What remains: Skill Points, Gold, Main Hand (+ DPS), Off Hand, `Total Armor:`, Magic Spell,
  Reaper Marks. All the removed slots still feed `Total Armor:`, and the equipment itself is
  still shown and unequipped in the paper doll slots next to the character.
- The inspect screen (`cl_social.qc`) still shows Armor / Helmet etc. for other players —
  only the own-character screen changed.

## Note

This is client code: recompile the client progs (`csprogs.dat`), not just the server
(`qwprogs.dat`), for the change to show up. Not pushed to GitHub yet (Jeremy said "not yet"
on 2026-12-08).
