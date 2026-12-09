# Minimap on Character/Magic/Social, Wedding Band protection, remove Debug items (2026-12-08)

**Status: pushed as 237ecd8, then corrected (see below).** 8 code files, +79/−65.
Client + server + shared `enums.qc` changed: rebuild **both** `qwprogs.dat`
and `csprogs.dat` from the same commit after pulling. No protocol change.

**Correction (2026-12-08, after 237ecd8, not yet pushed):** the unequip
block was removed again — a married player CAN take the band off the ring
slot. Unequipping only moves it into the inventory, which is where the band
must stay. The correction is 2 code files (`sv_items.qc`, `enums.qc`
comment) plus this README and the updated backup copies; see
`band-unequip-correction.patch` (applies cleanly to 237ecd8).
`fixes-minimap-band-debug.patch` is unchanged — it still describes the
batch as pushed in 237ecd8.

## 1. Minimap stays up on every menu except login

`cl_player.qc`, `Player_Screen`: the menu branch now draws the minimap on
every menu except the login screen — the same draw as regular gameplay
(minimap cvar check, overworld-only `.hmp` check, centred on the compass
anchor, UI-scaled), placed just before `Compass_Draw` to mirror the
gameplay order, under the menu panels. The block sits in the non-login
branch, so the login screen never draws it.

History: the first version gated the draw to Character / Magic / Social,
then Inventory was added (Jeremy reported `show_inventory` still hid it),
then Jeremy asked for the NPC screens too (buy/sell, dialogue, guild
bank, personal bank, etc.) — at which point the gate was dropped entirely
rather than growing a longer list. The all-menus change (2026-12-08, not
yet pushed) is `minimap-all-menus.patch`, which applies cleanly to
f0886c44. It also fixed a naming mix-up from the first version: the
earlier rename had landed on the gameplay branch's locals instead of the
menu branch's, so the menu branch used `mm_*` and the gameplay branch
used `menu_mm_*` with a comment that read backwards. Now the menu branch
uses `menu_mm_*` (with the comment) and the gameplay branch is back to
its original `mm_*` names. Functionally nothing changed in that rename —
both branches assign before use and the compile was clean either way.

QuakeC gotcha found during verification: locals are function-scoped, not
block-scoped, so reusing the gameplay branch's `mm_scale` / `mm_half` /
`mm_center` names in the menu branch produced Q207 duplicate-definition
warnings. The menu-branch locals are named `menu_mm_scale` /
`menu_mm_half` / `menu_mm_center` instead; the gameplay block is untouched.

## 2. Married players can't drop, sell, or deposit their Wedding Band

`MARRIAGE_BAND` (`"Wedding Band"`) moved from `sv_social.qc` to `enums.qc`
next to the other `MARRIAGE_` defines, so the inventory/bank files can use
it (they compile before `sv_social.qc`).

- Drop: `CSEv_DropItem_s` (`sv_inventory.qc`) refuses after the `HasItem`
  check: "You can't drop your Wedding Band while you're married."
- Sell: `Shop_SellItems` (`sv_inventory.qc`) refuses after the `HasItem`
  check, so both the Sell button and Sell All are covered: "You can't sell
  your Wedding Band while you're married."
- Deposit: `CSEv_GBankDeposit_sf` (`sv_guildbank.qc`) refuses after the
  `HasItem` check, since any guild member could withdraw a banked band:
  "You can't deposit your Wedding Band while you're married."

Unequipping is ALLOWED: taking the band off the ring slot just moves it
into the player's inventory, which is where it must stay while married.
(The first version of this batch blocked unequip too; Jeremy corrected
that on 2026-12-08 and the two ring-unequip blocks were removed.)

All three checks are `self.spouse != ""` (married). After a divorce (or an
auto-void), `spouse` is `""` and the band can be dropped, sold, or
deposited again. There is no player-trade or item-destroy system, so these
three paths cover every way a band can leave a player's possession. The
marriage gate itself is unchanged: the band is still required to propose
and to accept, and still not consumed.

## 3. Debug items removed

`sv_player.qc`, `Player_DeveloperBind` (the `sv_cheats` block): the 30
`AddToInventory(self, "Debug ...", 1)` lines ("Inventory scroll test":
Debug Sword, Shield, Helmet, Boots, Ring, Amulet, Ruby, Emerald, Sapphire,
Scroll, Torch, Rope, Key, Map, Gem, Crystal, Artifact, Relic, Coin, Medal,
Crown, Staff, Axe, Bow, Dagger, Hammer, Orb, Stone, Feather, Claw) are
gone. The cheat's other grants are untouched: skill points, gold, level,
mana/health refill, Health/Mana Potions, and Small Fish (a real item, not a
"Debug ..." item). The duplicated potion/fish block above the Debug lines
was also left alone — out of scope.

Existing Debug items are cleaned up on next login, because the three
`"Debug "` exemptions that used to let them through are gone:

- `sv_saveload.qc` inventory loader: a "Debug ..." entry no longer skips
  the `Save_LoadItemStats` file check, so it is dropped like any other
  item with no file.
- `sv_saveload.qc` hotbar loader (`Hotbar_ReadEntries`, E8): same, a
  "Debug ..." hotbar entry is dropped on load.
- `sv_guildbank.qc` `GBank_Load`: a "Debug ..." bank entry no longer skips
  the `ItemCache_Index` check, so it is dropped on load.

No ` "Debug "` string literal remains anywhere in the code. Debug items
were never equippable (no slot mapping, no item file), so nothing equipped
is affected.

## Verification (2026-12-08)

- Full diff reviewed: exactly the intended edits, nothing else.
- Brace/paren/bracket counts: every changed file internally balanced, with
  the two known pre-existing imbalances preserved exactly (`sv_player.qc`
  parens −1, `sv_saveload.qc` brackets +3).
- Compiled with `~/workspace/tools/fteqcc.bin` in scratch copies, pristine
  HEAD (ae123ed2) baseline vs merged tree: server exit 0, menu exit 0,
  client exit 1 with exactly the same 2 pre-existing errors in both
  (`DrawFloatingText`, `renderscene_helper` have no body). Client and menu
  logs byte-identical; the server log differs only in the line numbers of
  the one pre-existing `tick_heal` Q207 warning, shifted by the 31 removed
  lines in `sv_player.qc` — same warning, no new one. (An earlier draft of
  the minimap block reused the gameplay branch's local names and produced
  three new Q207 warnings; it was renamed and re-verified clean.)
- Backup copies verified byte-identical to the working tree;
  `fixes-minimap-band-debug.patch` applies cleanly to pristine HEAD.
- Not run in-game.

## How Jeremy can test it

1. Pull, rebuild **both** `.dat` files from the same commit, restart the
   server.
2. Minimap: open any in-game screen on the overworld — Character, Magic,
   Social, Inventory, Dialogue, Buy/Sell, Banking, Guild Bank, Quest Log,
   Quest Preview — the minimap stays visible top-right. The login screen
   never shows it. Turn the minimap off (`minimap off`) and it hides
   everywhere.
3. Band: marry, then try to drop the band (refused), sell it to Keldran
   (refused), and deposit it in the guild bank (refused). Taking it off
   the ring slot works and leaves it in the inventory. Divorce, and all
   three work again. An unmarried player can drop/sell/deposit a band
   freely.
4. Debug items: turn on `sv_cheats` and use the developer bind — no Debug
   items appear (potions and Small Fish still do). Log in a character that
   already has Debug items: they are gone from the inventory, hotbar, and
   guild bank.
