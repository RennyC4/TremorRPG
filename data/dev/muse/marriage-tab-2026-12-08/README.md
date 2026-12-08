# Marriage tab in the Social window (2026-12-08)

**Status: COMPLETE, not yet pushed.** Client and server halves are both
implemented and verified together. Ready to push when Jeremy approves.

## What it does

- New **Marriage tab** in the Social window (`SOCIAL_TAB_MARRIAGE 3`). Greyed
  out (label drawn grey, no button registered, not clickable) when unmarried;
  works like the other tabs when married.
- The **Divorce button**, the **"Married to <name>"** line, and the **spouse
  bonus text** moved from the Friends tab into the Marriage tab. The Friends
  tab is back to just friends (list at fixed [UI(10), UI(86)] / UI(170)).
- The tab shows: "Married to <name>" header, **days married** and **marriage
  level** (level = min(100, days), 1 level per day, max 100 — display only,
  it changes no bonus) with a thin progress bar, the **spouse perks** list
  (+5% EXP, +3% monster gold, −2% damage, +5% mana regen, each tagged Active
  / Out of range while within 2000 units), the **spouse location** (online +
  zone + distance, or "Spouse is offline"), a **Teleport button**, and
  "Request Divorce" at the bottom.
- **Teleport to spouse**: once an hour, overworld only, PvP off on both ends.
  The server enforces everything; the client button is only a request.
- Untouched: Character/Magic/Inventory header "Married to", name tags, Spouse
  Bond buff icon, propose/divorce dialogs, right-click "Propose Marriage" row,
  the 7-day divorce rule, proposal/divorce flows, and all four bonus values.

## Files changed (4 files, +378/−21 vs f33a659a)

- `data/dev/src/client/cl_social.qc` (+161/−19): the tab, its contents, the
  teleport button, the 6-field marriage event reader, the Friends tab cleanup,
  the fall-back to Friends if the marriage ends while the tab is open.
- `data/dev/src/server/sv_customdefs.qc` (+5): `.float marry_day`,
  `.float marry_tp_day`, `.float marry_tp_sec`, plus forward declarations for
  `Marriage_DaysMarried` and `Marriage_TeleportCooldownLeft`.
- `data/dev/src/server/sv_saveload.qc` (+18): `MARRY_DAY`, `MARRY_TP_DAY`,
  `MARRY_TP_SEC` saved/loaded in the [CHARACTER] section; validation clamps
  (marry_day never negative or in the future, tp seconds 0..86399).
- `data/dev/src/server/sv_social.qc` (+196): extended `Marriage_SendState`,
  `Marriage_DaysMarried`, `Marriage_TeleportCooldownLeft`,
  `Marriage_IsOverworld`, marry_day set/cleared in Marry/Divorce/
  DivorceOffline/Repair (with rollback restore in Marry/Divorce), stale-value
  clears in `Social_NewCharacter`/`Social_PlayerLeft`, and the new
  `CSEv_SocialMarriageTeleport` handler.

## The contract (client and server agree on this)

`CSQC_SOCIAL_MARRIAGE` (42) payload, in this order:
1. string spouse name ("" = unmarried)
2. float days married
3. float teleport cooldown remaining (seconds)
4. float spouse online (1/0)
5. string spouse zone ("" if none/offline)
6. float spouse distance in units (-1 if offline)

Client event for the button: `sendevent("SocialMarriageTeleport", "")` →
server `CSEv_SocialMarriageTeleport` (FTE name convention, like the propose
handler — no registration table).

**Protocol change: rebuild BOTH `qwprogs.dat` and `csprogs.dat` from the
same commit after pulling.**

## Design decisions

- **Marriage level = min(100, days married)**, 1 level per day, max 100.
  Day 0 honestly shows Level 0. Display only; no bonus scaling.
- **MARRY_DAY fallback**: a marriage recorded before the key existed counts
  from `MARRIAGE_TRACKING_START` (20795, 2026-12-08) — no marriage can
  predate the marriage system, and every marriage so far began that day.
- **Teleport cooldown** (3600 s) uses the quest wall clock (UTC, no DST
  jumps): the stamp is UTC day + seconds of the last teleport, stored in the
  `.chr` and written with an immediate full save on teleport, so a crash or
  relog cannot refund it. Same elapsed math and clock-jump guard as
  `Quest_CooldownLeft`. The cooldown is **per player, not per marriage**: it
  is kept across divorce/remarry, and it is cleared only for a brand-new
  character or a reused client slot.
- **PvP off** means `.pvp != 1`: pvp 1 is PvP enabled, pvp 2 is PvP disabled
  by toggle, pvp 0 is a safe zone. (Checked against the PvP toggle code in
  sv_player.qc and the zone triggers.)
- **Overworld** means the current map model ends in `.hmp` (same test as the
  zone triggers and the client button). Both spouses are on this node by the
  same-node design, so one check covers both ends.
- **Spouse location** comes from the server: `Social_FindPlayer` + the
  spouse's `.zonename` (set by trigger_zone) + `floor(vlen(...))` distance.
  Offline / other-node spouses show as offline with distance -1.
- **Teleport landing**: 64 units from the spouse, on their side towards the
  requester (never stacked on top of them), with a tracebox using the
  requester's hull (run 24 units above the feet so it starts clear of flat
  ground) that stops at a wall instead of landing inside it. Velocity zeroed.
- **No spouse consent** for teleport (Jeremy did not ask for one). The spouse
  gets a message and the marriage sound when someone teleports to them.
- **No new perks, no level scaling**, no change to the 7-day/divorce rules,
  proposal flow, name tag, or shared header.
- **No flood bypass**: the handler uses `Social_CanAct` + `Social_FloodOk`
  like the propose handler, plus an alive check (`health <= 0 ||
  deadflag != DEAD_NO`, the hotbar pattern).
- The teleport sound is the existing marriage sound (`menu/btn_login.wav`)
  for both players; no new assets.
- The state is re-sent on login, when the Social screen opens/refreshes
  (there is already a periodic refresh while the screen is open), on every
  marriage change, and right after a teleport — no new periodic traffic.

## Verification (2026-12-08)

- Full diff reviewed hunk by hunk; every hunk maps to the feature.
- Brace/paren/bracket counts: every changed file is internally balanced;
  the known pre-existing `sv_saveload.qc` bracket imbalance (+3) is preserved
  exactly.
- Compiled with `~/workspace/tools/fteqcc.bin` in scratch copies, pristine
  HEAD baseline vs merged tree: server exit 0 (only the pre-existing
  `tick_heal` Q207 warning), menu exit 0 (0 warnings), client exit 1 with
  exactly the same 2 pre-existing errors in both (`DrawFloatingText`,
  `renderscene_helper` have no body). All three logs byte-identical.
- Backup copies verified byte-identical to the working tree;
  `marriage-tab.patch` applies cleanly to pristine HEAD.
- Not run in-game.

## How Jeremy can test it

1. Pull, rebuild **both** `.dat` files from the same commit, restart.
2. Marry two characters (right-click → Propose Marriage, accept).
3. Open Social: the Marriage tab is now clickable; Friends no longer shows
   "Married to" or the divorce button.
4. Marriage tab shows days married 0, Level 0/100, the four perks, and the
   spouse's location.
5. Teleport: with both players in the overworld and PvP off, the button
   works and lands you beside your spouse; the spouse gets a message. The
   button then shows the cooldown ("Teleport ready in N minutes"). Relog and
   confirm the cooldown is still there.
6. Refusals: spouse offline (button greyed, "Spouse is offline"); PvP on at
   either end (server message); not in the overworld (server message);
   teleport again within the hour (server message with the remaining time).
7. Divorce while the tab is open: the tab falls back to Friends and greys out.
8. A fresh character (same name as a deleted married one) starts unmarried
   with no cooldown.
