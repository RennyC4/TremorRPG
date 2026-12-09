# Marriage level pace, orbit camera height, Guild Edit alignment (2026-12-08)

**Status: implemented and verified, not yet pushed.** Client-only batch
(2 files, +7/−5). No protocol change, no server change: rebuild
`csprogs.dat` only after pulling.

## Changes

1. **Marriage level now takes 365 days to reach 100** (was 100 days).
   `cl_social.qc`, `Social_DrawMarriageTab`: level is
   `min(100, floor(days married * 100 / 365))`. Day 0 still shows Level 0;
   day 182 shows Level 49; day 365 shows Level 100. The thin progress bar
   under the line is driven by the level, so it now fills over 365 days
   instead of 100. Display only — no bonus changes, no server change (the
   server still sends days married; the client derives the level).
2. **Orbit camera lowered by 40% more.** `cl_camera.qc`:
   `CAMORBIT_ZOOM_HEIGHT` 0.6 → 0.36, so holding the camera key in orbit
   mode now puts the camera 7.2 units above the eye origin instead of 12
   (20 → 7.2, 64% lower than normal; was 20 → 12). The distance is
   unchanged (100 → 75 units back). The easing, hold thresholds,
   tap-to-toggle, wall trace, and model-intrusion check are untouched; the
   height multiplier feeds the same `height_mult` interpolation.
3. **Guild tab Edit button aligned with Refresh.** `cl_social.qc`,
   `Social_DrawGuild`: the MOTD Edit button (and the Cancel button, which
   occupies the same slot while editing) moved from literal `UI(378)` to
   `wsize_x - UI(80)` — the same X expression the window's Refresh button
   uses (`wsz_x - UI(80)`), and the tab is drawn with `wsize == wsz`, so
   both buttons now start at x = 380. Their widths still differ (60 vs 70),
   so only the left edges line up; the right edges differ by the width
   difference. The Save button (UI(318)) was left alone.

## Verification (2026-12-08)

- Full diff reviewed: exactly the five intended edits, nothing else.
- Brace/paren/bracket counts: both changed files internally balanced.
- Compiled with `~/workspace/tools/fteqcc.bin` in scratch copies, pristine
  HEAD (e4fc166c) baseline vs merged tree: server exit 0, menu exit 0,
  client exit 1 with exactly the same 2 pre-existing errors in both
  (`DrawFloatingText`, `renderscene_helper` have no body). All three logs
  byte-identical.
- Backup copies verified byte-identical to the working tree.
- Not run in-game.

## How Jeremy can test it

1. Pull, rebuild `csprogs.dat` only, restart.
2. Marriage tab: the level for a marriage of N days is now
   floor(N * 100 / 365); the bar fills over a year.
3. Hold the camera key in orbit mode: the camera sits noticeably lower
   (7.2 above the eye origin instead of 12) while staying 75 units back.
4. Guild tab (as an officer): the Edit button's left edge lines up with the
   Refresh button at the top right.
