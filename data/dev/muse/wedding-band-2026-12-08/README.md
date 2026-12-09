# Wedding Band item (2026-12-08)

**Status: implemented and verified, not yet pushed.** 2 code files, 2 data
files. The code changes are in shared `enums.qc` and server `sv_social.qc`,
so rebuild **both** `qwprogs.dat` and `csprogs.dat` from the same commit
after pulling. The data files are read at runtime (server restart picks them
up; the item/shop caches are per-run).

## What it does

- New item **Wedding Band**, sold by **Keldran for 2500 gold** (list price;
  haggle can lower it like any other shop item).
- **Both partners must carry one to marry.** The proposal is refused if
  either player lacks a band, and acceptance re-checks both bands, so
  spending, selling, or dropping one after proposing still blocks the
  marriage. The bands are **not consumed** — proposing and accepting only
  check they are carried, so the couple keeps (and can wear) them.
- The band is a **ring**: it equips into the first empty ring slot (Ring 1,
  then Ring 2; both full replaces Ring 1), like any other ring. It has no
  stats (armor 0) — it is symbolic.

## Files changed

- `data/data/itm/weddingband.txt` (new): price=2500, name=Wedding Band,
  armor=0, required_level=1, description lines in the same style as the
  other items. The `name=` line matters: the ring equip path takes the
  equipped name from the file, so without it the ring would equip as "".
- `data/data/npc/Keldran_i.txt`: stock count 17 → 18, "Wedding Band / 2500"
  appended. The item-file price and the shop price agree at 2500 (no E38-style
  mismatch). File keeps its existing no-trailing-newline ending.
- `data/dev/src/enums.qc`: `Item_EquipSlot` now returns `EQUIP_RING1` for
  "Wedding Band" — the first ring ever registered (the slot's comment said
  "none yet"). This is what makes the band equippable and what keeps a saved
  equipped band from being stripped on login (`Save_ValidateArmorSlot`
  requires the slot to match).
- `data/dev/src/server/sv_social.qc`: `#define MARRIAGE_BAND "Wedding Band"`;
  `CSEv_SocialMarriagePropose_s` refuses when the proposer or the target
  lacks a band (clear message naming Keldran and the 2500 gold price);
  `CSEv_SocialMarriageAnswer_f` re-checks both bands before `Marriage_Marry`,
  mirroring the existing failure pattern (reason to the acceptor, "could not
  accept your marriage proposal" to the proposer). `HasItem` was already
  visible (defined in sv_inventory.qc, before sv_social.qc in sv_progs.src).

## Deliberately not changed

- No client change: the right-click "Propose Marriage" row stays as it is;
  the server refuses with a clear message, the same as the same-gender and
  already-married refusals. The client never needs to know the rule.
- No icon: the band shows the generic `gfx/icons/item_unknown.png` until a
  real picture is made. To give it one, add `gfx/icons/item_weddingband.png`
  via `data/dev/tools/icons/make_icons.py` and add `weddingband` to
  `ICON_ITEM_PICS` in `cl_icons.qc` (do not add the key without the picture).
- No divorce interaction: divorce does not touch the bands.
- No stat bonus: the band gives no armor or bonus; the marriage bonuses are
  unchanged.

## Verification (2026-12-08)

- Full diff reviewed: exactly the intended edits, nothing else.
- Brace/paren/bracket counts: both changed code files internally balanced.
- Item file simulated through the cache parse: price 2500, name "Wedding
  Band", armor 0, required_level 1; all 30 item files parse.
- Shop file validated: count 18 matches 18 name/price pairs, every listed
  name has an item file, band priced 2500.
- Compiled with `~/workspace/tools/fteqcc.bin` in scratch copies, pristine
  HEAD (59543868) baseline vs merged tree: server exit 0, menu exit 0,
  client exit 1 with exactly the same 2 pre-existing errors in both
  (`DrawFloatingText`, `renderscene_helper` have no body). All three logs
  byte-identical.
- Backup copies verified byte-identical to the working tree;
  `wedding-band.patch` applies cleanly to pristine HEAD.
- Not run in-game.

## How Jeremy can test it

1. Pull, rebuild **both** `.dat` files from the same commit, restart the
   server.
2. Visit Keldran: Wedding Band is in his shop at 2500 gold. Buy one (the
   generic unknown icon is expected for now).
3. Try to propose without a band: refused, message names Keldran and the
   price. Try with only one partner holding a band: refused.
4. Both hold a band: proposal and acceptance work as before.
5. Propose, then drop/sell your band before the other accepts: acceptance
   is refused.
6. Equip the band: it goes into a ring slot and stays equipped across a
   relog.
