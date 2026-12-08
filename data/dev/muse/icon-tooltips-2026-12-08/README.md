# Icon tooltips — show_character / show_magic (2026-12-08)

Jeremy: "Putting the cursor over an items / magic spells icon in the show_character /
show_magic should also show the tooltip text like it does when putting the cursor
over the items text."

Base: GitHub main `be170342` (nits batch 4). 1 file, +12/−0. Client-only:
rebuild `csprogs.dat` only after pulling (no protocol change, no server changes).

## What was broken

- **Magic screen** (`User_MagicScreen`, `cl_hud.qc:2782-2785`): each spell row drew
  `List_DrawIcon` (icon box at the left) and then `sui_tooltip` over ONLY the
  spell name text (rect starts at `LIST_ICON_TEXT_X` = 24). Hovering the icon
  showed nothing; hovering the name showed the spell tooltip.
- **Inventory screen** (`User_InventoryScreen`, `cl_hud.qc:2941-2944`): same shape —
  icon drawn, `sui_tooltip` over only the item name text. Same bug, fixed too.
  (The inventory list lives on the show_inventory screen, which shares the
  summary header with show_character / show_magic.)

Root cause: `sui_tooltip` (`cl_sui.qc:227-263`) registers ONE action element over
the rect it is given, and `sui_is_hovered` (`sui_sys.qc:282`) only reports the
topmost hovered element. The icon was never inside any tooltip rect, so it never
reported a hover. The tooltip rect could not simply be widened left over the
icon: `sui_tooltip` also fills that rect with a dark background and draws the
name text at its left edge, so widening it would paint over the icon and move
the name.

## The fix — `data/dev/src/client/cl_hud.qc` (2 hunks)

After each `List_DrawIcon` call, register a second action element over exactly
the icon box, with the SAME id as the name's tooltip (`desc/<name>`):

```c
sui_action_element(row + [UI(2), UI(1)], [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)], desc, sui_noop);
```

- Same id means the tooltip text is identical to the name hover's (same
  `Tooltip_ItemText` lookup, same cache entry) — no text changed anywhere.
- The icon rect (x 2–20, y 1–19 in row space) and the name rect (x 24+, y 5–15)
  don't overlap, so only one of them is ever the topmost hovered element.
- `sui_action_element` does not dedupe ids; a second registration is a separate
  element, so this is safe.
- Inventory list: the drag handle (registered before the icon) still starts drags
  from the icon — `InvDrag_Check` uses `sui_hold_index(drag_id)`, not the topmost
  element, and the hold list contains both ids when the cursor is over the icon.
- No change to `sui_tooltip`, `List_DrawIcon`, or `sui_sys.qc`, so no other
  screen is affected. `sui_tooltip` has only these two callers.

## Paper-doll equip slots — already worked, left alone

`UI_DrawEquipSlots` (`cl_hud.qc:2264-2373`) registers an action element over the
WHOLE slot and sets `tt_contents` when `sui_is_hovered(id)`, so icon hover there
should already show the tooltip. Verified nothing breaks it:

- The Skills/Magic/Inventory panels start at x ≈ 175 in main-window coords;
  the rightmost slot ends at x ≈ 164 — no overlap, so nothing registered later
  can steal the slot hover (the "+" buttons and close button are far right/top).
- The 3D doll registers no action elements; the info text lines are `sui_text`
  only; `InvDrag_Update` registers none; the list scrollbar sits inside the
  panel.
- Slot tooltips are only suppressed while a drag is in progress
  (`!invdrag_active`), which is intended.

The summary text lines (Main Hand / Off Hand / Magic Spell) in
`UI_DrawPlayerSummary` are plain `sui_text` with no tooltip registration at
all — Jeremy's reference point ("like it does when putting the cursor over the
items text") is the list rows, where the name shows the tooltip, so no tooltips
were added to the summary lines.

Note, observed but out of scope: the guild-bank rows (`cl_guildbank.qc:461,503`)
and the buy/sell rows (`cl_npc.qc:950,1023`) also use `List_DrawIcon`. Buy/sell
already shows a tooltip on icon hover (row-wide hover element + `Shop_Tooltip`);
guild-bank rows have no tooltip at all. Neither was changed.

## Verification (2026-12-08)

- Full diff reviewed: only the two hunks above, no unrelated changes.
- Brace/paren/bracket balance matches HEAD on `cl_hud.qc` (braces 169/169;
  parens/brackets up by the balanced pairs the two new calls add).
- Compiled with the Linux fteqcc build (`/tmp/fteqw/engine/qclib/fteqcc.bin`)
  against a pristine-HEAD baseline and the merged tree: server exit 0 (only the
  pre-existing `tick_heal` warning), menu exit 0 (0 warnings), client exit 1
  with the same 2 pre-existing errors in both (`DrawFloatingText` and
  `renderscene_helper` have no body). All three compile logs are byte-identical
  between baseline and merged — no new errors or warnings from this batch.
- Not run in-game — Jeremy needs to test as usual.

## How to test (after pulling and rebuilding `csprogs.dat`)

1. Open the Magic screen (show_magic): hover a spell's ICON (left of its name).
   The same tooltip as hovering the spell name should appear (spell description).
   Hovering the name still works the same as before.
2. Open the Inventory screen: hover an item's ICON. The same tooltip as hovering
   the item name should appear (item description, plus the equip-comparison block
   for equippable items, exactly as the name hover shows).
3. Dragging an item from its icon to a paper-doll slot (or to the vendor) still
   works, and the Equip / Bind / Use / Drop buttons are unaffected.
4. Paper-doll slots: hover an equipped item's slot icon — its tooltip should
   already have been showing (unchanged behaviour); hover an empty slot — the
   "Drag an item here to equip it" tip shows.
