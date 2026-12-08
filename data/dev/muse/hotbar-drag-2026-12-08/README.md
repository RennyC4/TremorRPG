# Drag-and-drop binding to the hotbar (2026-12-08)

Jeremy: drag a spell / item onto a hotbar slot to bind it, as an alternative to
the existing click flow (Bind button → click a slot). The click flow is untouched.

Base: GitHub main `0e84d33e` (icon-tooltips push). 3 files, +181/−52.
Client-only: rebuild `csprogs.dat` only after pulling (no protocol change, no
server changes — `sv_hotbar.qc` already accepts everything this sends).

## What it does

- **Magic screen** (`User_MagicScreen`): drag a spell row onto a hotbar slot to
  bind the spell. The spell list holds prefixed names ("Spell - Thorn");
  the bind strips the prefix exactly like the Bind button does.
- **Character screen** (`User_SkillsScreen`): drag an equipped item from the
  paper doll onto a hotbar slot to bind it. (No item/spell list on this screen,
  so the paper doll is the only draggable source there. The magic screen shares
  the same player summary, so paper-doll dragging works there too.)
- **Inventory screen** (`User_InventoryScreen`): drag an inventory row onto a
  hotbar slot to bind it. This is a new drop target for the existing inventory
  drags; equip/unequip drags are unchanged.
- While dragging, the hotbar slot under the cursor fills and is outlined (the
  same highlight style as the equip-slot targets), and the dragged item/spell
  icon follows the cursor. Dropping plays `menu/menu_next.wav`, like the other
  drag drops.
- If a Bind pick is in progress (Bind button clicked, waiting for a slot) and
  you start dragging something instead, the pick is cancelled — the drag wins.

## What changed

### `data/dev/src/client/cl_hotbar.qc`

- **`Hotbar_Bind(type, name, slot)`** (new): the shared bind operation. Strips
  the "Spell - " prefix for spells (`Hotbar_SpellName`), sends
  `sendevent("HotbarSet", "ffs", slot, type, name)`, and does the optimistic
  local assign (type/name/count/flash) exactly as `Hotbar_Assign` did. The
  server owns the bar and re-sends the real one, so a refused bind reverts
  client-side the same way as in the click flow.
- **`Hotbar_Assign(slot)`** refactored to cancel the pick and call
  `Hotbar_Bind`. No behaviour change to the click flow.
- **Slot geometry for drags** (new, `DRAG AND DROP` section after
  `Hotbar_Layout`): `Hotbar_SlotUnderCursor()` (slot 0–9 under
  `_cursor_position`, or −1; uses `hotbar_origin` / `hotbar_slotsize` /
  `hotbar_gap` + `is_2dpoint_in_bbox`), `Hotbar_SlotPos(i)` (top-left of slot
  i), `Hotbar_SlotSize()`. They read **last frame's layout** — `Hotbar_Draw`
  runs after the screens, and the bar doesn't move between frames. Note
  `hotbar_shown` deliberately does NOT guard this: `Hotbar_BeginFrame` clears
  it before the screens draw, so it is FALSE when `InvDrag_Update` runs.
  The globals stay in cl_hotbar.qc; nothing is shared across files.
- No dedupe: the server overwrites only the target slot, and the click flow
  also allows the same binding on two slots — the drag path matches that.

### `data/dev/src/client/cl_hud.qc`

- **New drag kind `INVDRAG_SPELL 3`** for spells from the magic list.
  Forward declarations added at the top (next to the other `Hotbar_*` protos):
  `Hotbar_CancelPick`, `Hotbar_Bind`, `Hotbar_SlotUnderCursor`,
  `Hotbar_SlotPos`, `Hotbar_SlotSize`.
- **Spell-row drag source** (`User_MagicScreen` list loop, before
  `List_DrawIcon`, mirroring the inventory rows so the tooltip elements
  registered later stay topmost for hover): drag handle `spellrow_<list_index>`
  over `[spell_size_x - UI(130), UI(LIST_ICON_ROW)]`, then
  `InvDrag_Check(drag_id, INVDRAG_SPELL, s, EQUIP_NONE)`. The spell-list name
  is passed unchanged (prefix included); `Icon_Draw` handles the prefix
  itself and `Hotbar_Bind` strips it. The icon-tooltips second action element
  is untouched.
- **`InvDrag_OverTarget`**: the hotbar takes every drag kind
  (`Hotbar_SlotUnderCursor() >= 0` checked first, so even a non-equippable
  inventory item counts as over-target when it's above a hotbar slot).
  INVDRAG_ITEM keeps its equip-slot/doll targets; INVDRAG_SLOT keeps the
  inventory panel, but the panel counts **only when
  `getstatf(STAT_MENU) == MENU_INVENTORY`** — its rect is stale from the last
  inventory visit on other screens and must never count there.
  INVDRAG_SPELL is hotbar-only.
- **Drop (`InvDrag_Update`, release branch)**: the hotbar slot is checked
  FIRST — if over one, `Hotbar_Bind` with (HOTBAR_ITEM, `invdrag_item`) for
  INVDRAG_ITEM/INVDRAG_SLOT or (HOTBAR_SPELL, `invdrag_item`) for
  INVDRAG_SPELL, plus the sound. Otherwise the existing equip/unequip logic
  runs unchanged. The hotbar wins over the equip/inventory targets (they can't
  overlap on screen, but the order is explicit).
- **Highlights while dragging**: the hotbar slot under the cursor fills +
  outlines for all three drag kinds. The equip-slot fill is now gated on
  actually being over the equip slot or the doll (before, it also filled when
  over any target, which would have included the hotbar); the ring outlines
  and doll outline are unchanged. The inventory-panel fill/outline for
  INVDRAG_SLOT is gated on MENU_INVENTORY, same as the target test.
- **Pick interaction**: the pick is cancelled when a drag BECOMES active (in
  `InvDrag_Update`, at the `invdrag_active` FALSE→TRUE flip), NOT at claim
  time in `InvDrag_Check` — a plain click on an equip slot must not cancel a
  pick, and claiming happens on press before anyone knows it becomes a drag.
- **`InvDrag_Draw`**: passes `is_spell = (invdrag_from == INVDRAG_SPELL)` to
  `Icon_Draw`, so a dragged spell shows its spell icon.
- **Drags enabled on the Skills/Magic screens**: `User_SkillsScreen` and
  `User_MagicScreen` now do the stale-drag reset +
  `invdrag_enabled = TRUE;` at the start, call `InvDrag_Update()` near the end
  (after the list/panel, before the close button — mirroring the inventory
  screen), and set `invdrag_enabled = FALSE;` at the very end. The stale
  comments on the inventory screen's `invdrag_enabled` lines were updated.
  `InvDrag_Check` on the paper-doll slots already ran on every screen the
  summary is drawn on; it was a no-op outside the inventory screen because
  `invdrag_enabled` was FALSE there.

### `data/dev/src/client/cl_player.qc`

- `InvDrag_Draw()` calls added after `Hotbar_Draw` for MENU_CHARACTER and
  MENU_MAGIC (mirroring MENU_INVENTORY), so the dragged icon draws over the
  hotbar on those screens too.

### Not changed

- No server change. `CSEv_HotbarSet_ffs` (`sv_hotbar.qc:77`) already accepts
  items in the inventory OR equipped (`HasItem` or `Hotbar_IsEquipped`) and
  spells that are known, applies `RemoveSpellPrefix` server-side, refuses
  anything else, and re-sends the real bar so a refused bind reverts.
  The drag path sends the exact same `HotbarSet` event with the same
  (slot, type, name).
- Click Bind flow, tooltips, equip/unequip drags, and what the hotbar accepts
  are unchanged.
- **Right-click clearing is out of scope**: `Hotbar_RightClick` handles
  MENU_INVENTORY and MENU_MAGIC only; the character screen is not in its list
  and was not added.

## Why no click-suppression code was needed (verified)

`_sui_mouse1_up` (`sui_sys.qc:433-475`) only registers a click for an element
that was held at mouse-down AND still under the cursor at mouse-up, and
`sui_is_clicked(id)` only matches the topmost such element. A drag's press is
on a list row / equip slot and its release is over a hotbar slot, so the slot
was never held and `sui_is_clicked("hotbar_slot<i>")` is FALSE on the release
frame — `Hotbar_Activate` cannot fire from a drag release. The source element
isn't clicked either (the cursor left it), and the equip slot's
`sui_is_clicked(id) && !invdrag_active` unequip check is doubly safe:
`invdrag_active` is still TRUE until `InvDrag_Update`'s release branch resets
it. No suppression hack was added.

## Verification (2026-12-08)

- Full diff reviewed: only the three files above, no unrelated changes.
- Brace/paren/bracket balance matches on all three files (cl_hud.qc 173/173
  braces, 1554/1554 parens; cl_hotbar.qc 58/58, 274/274; cl_player.qc 210/210,
  780/780).
- Compiled with a fresh Linux fteqcc build from upstream source
  (`/tmp/fteqw-src/engine/release/fteqcc`, git-30-f09ac7c; the old
  `/tmp/fteqw/...` binary from batches 3/4 is gone — `/tmp` was wiped. A copy
  is kept at `~/workspace/tools/fteqcc.bin` so it survives the next wipe).
  Baseline (pristine HEAD `0e84d33e`, `data/dev/src` only) vs merged tree,
  client + server + menu: **all three compile logs are byte-identical**.
  Server exit 0, menu exit 0, client exit 1 with the same 2 pre-existing
  errors in both (`DrawFloatingText` and `renderscene_helper` have no body —
  Jeremy compiles the client fine on Windows with fteqccgui, so this is a
  toolchain difference, not this batch). No new errors or warnings.
- Not run in-game — Jeremy needs to test as usual.

## Testing

Rebuild `csprogs.dat` only — this batch is client-only, so the server .dat is
untouched.

1. **Magic screen**: open Magic, drag a spell row (icon or name, not the
   buttons) onto a hotbar slot. The slot should fill/outline while hovering,
   the spell icon should follow the cursor, and on release the spell's icon
   appears in the slot. Pressing the slot's key (or clicking it) should
   memorize the spell. Dragging the same spell to a second slot should also
   work (no dedupe — matches the click flow).
2. **Character screen**: drag an equipped item from the paper-doll column onto
   a hotbar slot — it should bind. A plain click on a doll slot (no drag)
   should still unequip as before.
3. **Inventory screen**: drag an inventory item onto a hotbar slot — it should
   bind. Dragging the same item onto its equip slot / the doll should still
   equip it, and dragging an equipped slot onto the inventory list should
   still unequip it. A non-equippable item (e.g. a potion) dragged to the
   hotbar should bind fine.
4. **Click flow still works**: Bind button on an inventory row or spell row,
   then click a hotbar slot (or press its key) — binds as before. Esc /
   right-click still cancels a pick.
5. **Pick vs drag**: click Bind on something, then drag a different row to a
   slot — the drag should bind and the pick prompt should disappear (the pick
   was cancelled when the drag started). Clicking Bind and then plain-clicking
   a doll slot (no drag) should NOT cancel the pick — the slot unequips and
   the pick prompt stays.
6. **Refused bind reverts**: bind a spell, then (if you can arrange it) drop
   something the server would refuse — e.g. drag an item to the hotbar and
   drop it / sell it before the bind lands, or bind from a stale row. The slot
   should briefly show the optimistic bind, then revert to the real bar when
   the server answers. (Hard to arrange deliberately; the server-revert path
   is the same code as the click flow's, which already works this way.)
7. **No accidental activation**: drag a row across the hotbar and release on a
   slot that already has a usable item/spell bound — the bound thing must NOT
   fire (no click). Releasing a drag over empty space must do nothing.
8. **Tooltips**: hovering spell/item icons and names should still show the
   same tooltips as before (the icon-tooltips fix is untouched).
9. **Right-click**: right-clicking a hotbar slot on the inventory/magic
   screens still clears it; on the character screen right-click does nothing
   to the hotbar (unchanged, out of scope).
