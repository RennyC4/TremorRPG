# Wedding Band icon wiring (2026-12-08)

**Status: wiring implemented and verified; push pending on the PNG landing
first.** Client-only, one line in `cl_icons.qc`: rebuild `csprogs.dat` only
after pulling.

## Why this is a separate push

The icon itself, `data/gfx/icons/item_weddingband.png` (64x64 RGBA, Jeremy's
gold-ring image with the black background made transparent), is a binary
file. The snapshot push route only accepts UTF-8 text, so it cannot carry
the PNG. The PNG is being uploaded to GitHub through the GitHub web UI
instead (commit "Wedding Band icon", on main). The wiring must land AFTER
the PNG: `Icon_ItemPic` returns the PNG path for any key in
`ICON_ITEM_PICS`, so wiring it in before the file exists would make the
band show nothing instead of the generic unknown icon.

## Change

- `data/dev/src/client/cl_icons.qc`: added `weddingband` to
  `ICON_ITEM_PICS` (alphabetical spot, between `tatteredcape` and
  `woodclub`). The band now uses `gfx/icons/item_weddingband.png` instead
  of `gfx/icons/item_unknown.png` in inventory rows, the paper doll, and
  hotbar slots. No other file changed.

## Verification (2026-12-08)

- Full diff reviewed: exactly the one-word addition, nothing else.
- Compiled with `~/workspace/tools/fteqcc.bin` in scratch copies, pristine
  HEAD (f2866dd2) baseline vs merged tree: server exit 0, menu exit 0,
  client exit 1 with exactly the same 2 pre-existing errors in both
  (`DrawFloatingText`, `renderscene_helper` have no body). All three logs
  byte-identical.
- Backup copy verified byte-identical to the working tree;
  `icon-wire.patch` is the `git diff HEAD` of the change.
- Not run in-game.

## How Jeremy can test it

1. Pull once the wiring push lands, rebuild `csprogs.dat` only, restart.
2. Buy a Wedding Band from Keldran: its inventory icon is the gold ring,
   not the generic unknown icon. Equipping it shows the ring in the paper
   doll.
