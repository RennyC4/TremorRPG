# Bug-fix batch 4 — nits (2026-12-08)

Six nits from the "Nits" section of `~/workspace/tremor-rpg-bug-audit-2026-12-08.md`.
Base: GitHub main `2b17f1a0` (bug-fix batch 3). 8 files, +34/−52.

## The six fixes

### 1. ENT_DECOR client reader removed (dead code) — `data/dev/src/client/cl_main.qc`
`CSQC_Ent_Update` had a full `ENT_DECOR` reader (origin/angles/modelindex/scale/
skin/alpha/effects/colormod/frame fields). Verified exhaustively before removing:
no server code anywhere sends `ENT_DECOR` — the string appears server-side only in
the `enums.qc` define, there is no `Decor_SendEntity` function (only mentioned in
client comments), `misc_model` (`sv_misc.qc`) is engine-networked, `misc_barrel`
has no `SendEntity`, and the server's `WriteByte(MSG_ENTITY, ...)` type bytes are
only DLIGHT/FOUNTAIN/WALLTORCH1/2/RESNODE. The 40-line reader block is gone.
Left in place, harmless: the `ENT_DECOR` define (`enums.qc:17`) and
`Decor_PreDraw` (`cl_misc.qc:452`, now unreferenced) — removing them was outside
the nit's scope. If a sender is ever added, the reader will need to be restored
(the fields it expected are listed in the audit).

### 2. Monster stuck detection: own baseline + real-time clock — `data/dev/src/server/sv_enemy_ai.qc`
Stuck detection compared movement against `last_origin`, which
`Monster_SendFlags` (`sv_enemy.qc`) only updates when a network update is
actually sent — so the test was "movement since last sent position", not
"movement since last think". It also added 0.05 per `monster_ai_move` call
while the think runs every 0.1 s, so the 0.5 s threshold really meant ~1.0 s.
Fix: a dedicated `.vector stuck_origin` field, updated at the end of every
`monster_ai_move` call, and a time-based clock (`stuck_time` is now the time
the monster first stopped moving; unstick fires when `time - stuck_time > 0.5`).
`stuck_time` is only used in this block and reset in `monster_respawn`, so the
meaning change (accumulator → timestamp, 0 = moving in both cases) is safe.
`monster_ai_move` returns early while blocking/staggered, so the stuck code
never runs in those states. The `last_origin` init line is kept (it also
initialises the network baseline).

### 3. Duplicate jump-attack re-check removed — `data/dev/src/server/sv_combat.qc`
In `DoRadiusDamage`, the per-target loop already skips any target with
`targ.jumpattack_hit_finished > time` before the traceline. The later
"Jump attack per-target timer" check (`if (jumpattack && ...) continue;`)
could therefore never trigger. Removed (4 lines). The first check, the
1.75x bonus, and the 2 s per-target timer are unchanged.

### 4. Three "Required Level: 0" descriptions now say 1 — `data/data/itm/*.txt`
`brokensword.txt`, `brokenbuckler.txt`, `shortbow.txt` all have
`required_level=1` but their descriptions said `^6Required Level:^7 0`.
Descriptions now say 1. Text only; new characters start at level 1 so the
gate never bites either way. (`brokensword.txt` keeps its batch-2
`attack_length=64`. The Short Bow "Speed/Stamina" description fiction is a
different nit and was NOT touched.)

### 5. Player_EquipItem now checks HasItem — `data/dev/src/server/sv_items.qc`
`Player_EquipItem` trusted its caller; `RemoveFromInventory` silently no-ops
when the item is absent, so a future caller could equip from thin air. It now
refuses with "You don't have that item" when the player doesn't own the item.
`HasItem` is already visible here (forward-declared in `sv_combat.qc:9`, and
already used in this file at `:411` and `:466`). The only server caller is
`CSEv_UseItem_s` (`sv_inventory.qc:682`, already gated by `HasItem`), and
character creation does not call `Player_EquipItem`, so normal equipping is
unaffected.

### 6. Zero-price items sell for 0 — `data/dev/src/server/sv_inventory.qc`
`Shop_SellUnitPrice` added `ceil(haggle * 0.5)` to the base price even when
the base price was 0 (item file with no `price=` line), so haggle created
gold from a worthless item. It now returns 0 immediately when
`baseprice <= 0`. Priced items are unchanged, including the Scrap Arrows
anti-arbitrage case (their unit buy floors to 0 through the existing cap).

## Verification
- Full diff reviewed: 8 files, +34/−52, only the six nits.
- Brace/paren/bracket balance matches HEAD on all 8 files.
- Compiled with the Linux fteqcc build (`/tmp/fteqw/engine/qclib/fteqcc.bin`,
  reused from batch 3) against a pristine-HEAD baseline and the merged tree:
  server exit 0 (only the pre-existing `tick_heal` warning), menu exit 0
  (0 warnings), client exit 1 with the same 2 pre-existing errors in both
  (`DrawFloatingText` and `renderscene_helper` have no body — Jeremy
  compiles the client fine on Windows with fteqccgui, so this is a toolchain
  difference, not this batch). All three compile logs are byte-identical
  between baseline and merged: no new errors or warnings.
- Not run in-game — Jeremy needs to test as usual.

## Testing
- Chop nothing: no gameplay change except the stuck-detection timing (a
  genuinely stuck monster now random-turns after ~0.5 s instead of ~1.0 s)
  and zero-price items selling for 0.
- Equip an item you own: works as before. (There is no in-game way to equip
  an item you don't own; the HasItem check is defense in depth.)
- No recompile note: this batch changes client (`cl_main.qc`) and server
  code, so both `qwprogs.dat` and `csprogs.dat` need rebuilding from the same
  commit after pulling (no protocol change).
