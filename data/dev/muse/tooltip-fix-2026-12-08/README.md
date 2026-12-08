# Character screen equip-slot tooltips — 2026-12-08

Fix for Jeremy's report: hovering an equipped item slot on the character screen showed
no tooltip, while Inventory and Magic screens worked.

## Root cause

The equip slots already built the tooltip text when hovered (`UI_DrawEquipSlots`,
cl_hud.qc: `tt_contents = tt_cache`), but `Player_Screen` (cl_player.qc) only called
`Draw_ToolTip()` in the Inventory, Magic and Buy/Sell branches — never in the
`MENU_CHARACTER` branch. The text was set and never drawn.

## What changed

- `data/dev/src/client/cl_player.qc` (`Player_Screen`, `MENU_CHARACTER` branch):
  added `Draw_ToolTip()`, and a stale-tooltip clear (`if (tt_clear_finished < time)
  tt_contents = "";`) before it. The clear is needed because, unlike the inventory /
  magic screens, nothing on the character screen clears `tt_contents` when the mouse
  leaves a slot — without it the last tooltip would stay on screen forever. The 0.1s
  hold matches the other screens.

## Note

Client code: rebuild `csprogs.dat` after pulling. Not pushed to GitHub yet.
