# Bug-fix batch 2 (2026-12-08)

Second batch of fixes for the 2026-12-08 bug/edge-case audit
(`~/workspace/tremor-rpg-bug-audit-2026-12-08.md`). Fixes audit findings
L10, L11, L12, L13, L14, L18, L20, L21, L22, L23, L24, L25, L26, L27, L28,
L30, L31, L33. L15, L16, L17, L19, L29, L32 were NOT requested and are NOT
fixed here. Audit finding #10 (monster block stamina) is intentional per
Jeremy and is also NOT fixed.

Base commit: `d07502b` (bug-fix batch 1). 11 files, +518/−104.
Not compiled or run in-game — Jeremy needs to compile and test.
Both `qwprogs.dat` AND `csprogs.dat` need rebuilding from the same commit
after pulling (client + server both changed, though no protocol change).

## What changed

### L10 — Crafted save poisoning the shared item cache
- `sv_saveload.qc`: the inventory loader now validates each name with
  `Save_LoadItemStats(item)` (direct `itm/<name>.txt` read, the same helper
  batch 1 added for equipment validation) instead of `ItemCache_Index(item)`.
  Bogus names are skipped and never occupy one of the shared cache's 64
  slots. Real items load identically; a login just no longer pre-warms the
  cache (equip/sell populate it on demand). The now-unused `ItemCache_Index`
  forward declaration was removed. `sv_itemcache.qc` was deliberately NOT
  edited: negative caching stays for its legitimate callers.
- Test: log in with a hand-edited `.chr` containing dozens of bogus
  inventory names, then equip/sell a real item that was never cached before
  — it should work. (Don't do this on a live character you care about.)

### L11 — Block cost used the attacker's Endurance in melee/cleave
- `sv_combat.qc`: melee (`:341`) and cleave (`:1114`) now use
  `targ.skill_endurance` (the defender), matching arrows (`:586`).
- Test: PvP with mismatched Endurance — a high-Endurance defender's blocks
  should now cost less; a low-Endurance defender's blocks cost more.

### L12 — Backstab was armor-mitigated in cleave, bonus damage in direct melee
- `sv_combat.qc`: cleave no longer adds `bs_damage` before armor
  subtraction; it is now added after all ten armor subtractions (`:1171`),
  mirroring the direct path. Backstab amounts themselves unchanged.
- Test: backstab an armored target with a slash weapon vs a pierce weapon —
  the backstab portion should now be the same.

### L13 — Arrow not removed on PvP-blocked or monster-vs-monster hits
- `sv_combat.qc` (`arrow_touch`): `remove(self)` added before the `return`
  in the monster-vs-monster branch (`:550`) and the PvP-not-enabled branch
  (`:570`), matching the guard-arrow and successful-hit branches.
- Test: shoot at a target with another player/monster behind it (PvP off,
  or as a monster archer) — the arrow should stop at the first hit.

### L14 — Quest kill credit ignored the 10% damage rule
- `sv_combat.qc` (`DoDeath`): quest kill credit now fires only if the
  killer dealt >=10% of the target's total damage (same threshold and same
  `attackers[]`/`attacker_damage[]` tracking as `MonsterReward`). The share
  is computed BEFORE `MonsterReward` wipes the tracking. The guard-kill path
  (top-damage player) is unchanged.
- Test: tag a monster once for 1 damage, let another player do 99% — you
  should get no quest-kill credit (and no XP/gold, as before).

### L18 — Quest reward gold got the +3% "monster gold" spouse bonus
- `sv_expsys.qc` (`GiveGold`): the `*1.03` multiplier now applies only
  when `monster != world`. Monster gold passes the dead monster; quest
  rewards pass `world`, so they never get the bonus. Quest XP was already
  excluded (separate `GiveQuestExperience`).
- Test: turn in a quest with a gold reward while your spouse is within
  2000 units — the gold should be exactly the listed reward.

### L20 — A divorce request could be re-sent forever, so it never expired
- `sv_social.qc` (`CSEv_SocialDivorceRequest`): re-send is blocked while a
  divorce request from you is already pending and still live (mirrors the
  proposal handler). An expired request may be sent again.
- Test: click Request Divorce repeatedly — the second click should be
  refused with "already has your divorce request waiting."

### L21 — A spell scroll for an already-known spell was consumed for nothing
- `sv_items.qc` (`Player_UseItem` id 3): the scroll is now removed only
  when `self.spell_count` actually increased (i.e. a new spell was learned).
  A duplicate ("is already known!") or a full spell list now keeps the
  scroll. `LearnSpell` itself was not changed (it returns void and has one
  caller).
- Test: use a second copy of a spell scroll you already know — the scroll
  should stay in your inventory.

### L22 — `Guild_Commit()` returned void; callers announced success on a lost race
- `sv_social.qc`: `Guild_Commit` now returns float (FALSE on failed save,
  TRUE on success). All 11 callers check it (create, join-answer, leave,
  disband, kick, promote, demote, set-leader, MOTD, plus `Social_NewCharacter`
  bookkeeping) and tell the player the action didn't happen instead of
  announcing success. Follow-on: `Guild_Delete` wiped the bank file BEFORE
  the commit, so a lost race would have left a live guild with an empty
  bank even with the return check. New `Guild_DeleteKeepBank` (delete
  without the wipe); the wipe now runs only after a successful commit in
  create, leave-last-member, disband, and the purge path. `Guild_Delete`
  itself is kept as the delete+bank primitive but currently has no callers.
- Test: hard to trigger without two nodes racing; check that normal
  join/leave/create/disband/kick/promote still announce correctly.

### L23 — Deferred saves cleared their pending flag before the write succeeded
- `sv_saveload.qc` (`SaveInventory`, `SaveHotbar`): the flag is no longer
  cleared at entry; `SaveFile_CommitChr()`'s return is checked, and on
  failure the player is told and the flag stays set. `Player_FlushPendingSaves`
  now re-arms `save_pending_time` while any of `inv/hotbar/quest_save_pending`
  is still set (so a failed flush retries instead of dropping the change).
- `sv_quest.qc` (`Quest_SavePlayer`): same fix — flag cleared only after a
  successful `SaveFile_CommitFile`; on failure the flag is set back to TRUE.
- `sv_social.qc` (`Friends_Save`): now returns float; the commit result is
  checked and failure is reported to the player (there is no friends
  pending flag, so the in-memory list is kept and the next friends save
  rewrites it from memory).
- Test: make a save temp file unwritable, pick up an item / change the
  hotbar / complete a quest step / add a friend, wait for the flush — the
  change should stay pending and retry, and the player should be told.

### L24 — `Guild_Load()` silently dropped data over caps, and dropped a nameless guild (and its bank) on load
- `sv_social.qc` (`Guild_Load`): (a) drops over `GUILD_MAX` (128) /
  `GUILD_SLOTS` (4096) are now counted and printed once as a summary
  warning; (b) the post-load cleanup no longer calls `Guild_Delete` — it
  frees members and clears the slot inline, so a load path can never wipe a
  bank; (c) duplicate `MEMBER=` lines for the same player and duplicate
  guild names are deduped (first wins).
- NOTE: part (b) did not hold up as written. The cleanup only called
  `Guild_Delete(g)` when `guild_name[g] == ""`, and `Guild_Delete` only
  wipes when the name is non-empty (and `GBank_Wipe("")` early-returns) —
  mutually exclusive — so a nameless guild from a damaged file could not
  actually lose its bank through the load cleanup. The defense-in-depth was
  implemented anyway, since it is cheap and removes the dependence on that
  guard. The rest of L24 (silent cap drops, no dedupe) held up exactly.
- Test: hand-edit `guilds.gld` with a duplicate member and a duplicate
  guild name, load, and check the server log for the warning and that the
  roster has no duplicates.

### L25 — Guild-bank load had no validation of daily-use, counts, or item existence
- `sv_guildbank.qc` (`GBank_Load`): `USED` values are now
  `bound(0, …, GBANK_GOLD_MAX)` (a negative value used to *increase* the
  remaining daily allowance); `SLOT` counts are capped at `GBANK_GOLD_MAX`
  (no per-slot stack cap exists in the code — stacks are unlimited by
  design — so the largest sane value the bank already uses was reused);
  empty item names are skipped; duplicate `SLOT` lines for the same tab/slot
  are deduped (first wins); `SLOT` item names are checked against
  `ItemCache_Index` and phantom items are skipped (with a `"Debug "` name
  exemption, mirroring the save loader).
- Caveat: a legitimately farmed stack over 10,000,000 of one item would be
  clamped to 10M on the next load; that seems unreachable in practice.
- NOTE: `GBank_Load`'s `ItemCache_Index` check can itself consume cache
  slots for phantom names (the same exposure as L10, but per bank load).
  The direct `fopen` approach from the save loader avoids it, if this ever
  matters.
- Test: hand-edit a `.gbk` with a negative `USED=` line and a bogus `SLOT`
  item — the daily allowance should not increase and the phantom item
  should not persist.

### L26 — Quest file load had no validation
- `sv_quest.qc` (`Quest_LoadPlayer`): status clamped to 0–4; progress
  clamped to >= 0 and <= each objective's target count (values past a
  quest's own objective count ignored); completions / done_day / done_sec
  clamped (a future turn-in date is pulled back to now, so the cooldown
  can't be bypassed); duplicate quest ids across the 64 slots are skipped;
  `player_quest_objective_progress[512]` is zeroed before loading so stale
  progress can't survive. Removed/renamed definitions: the quest is now
  KEPT in the player's list with its clamped progress, and
  `Quest_SavePlayer` writes it back verbatim instead of dropping it — if
  the definition is ever re-added, the quest resumes with its progress
  intact. (All quest consumers NULL-check the definition, so an orphaned
  quest is inert while its definition is gone.)
- Test: hand-edit a `.qst` with status 99, negative progress, and a future
  done_day — on login the quest should be clamped to valid values and the
  cooldown should still apply.

### L27 — Login had no flood limit / lockout; each guess costs 1000x SHA-256
- `sv_saveload.qc`: per-client fields `login_attempts` /
  `login_last_attempt` / `login_locked_until` plus `Login_ThrottleOk`,
  `Login_FailedAttempt`, `Login_ClearAttempts` (mirroring the
  `Social_FloodOk` shape). 5 failures → 60 s lockout; 300 s of quiet resets
  the counter; a successful login clears it. The check runs BEFORE any file
  load or password hash in `CSEv_ResumeCharacter_ss` (password and token
  paths both count failures), and in `CSEv_CreateNewCharacter_sss`
  (`sv_player.qc`: a taken name counts as a wasted attempt; a successful
  creation clears).
- Limitation: the counter lives on the client entity, so reconnecting
  resets it — but each reconnect only buys 5 more guesses, and a reconnect
  is far slower than firing login events.
- Test: fail a password 5 times in a row — the 6th attempt (even with the
  right password) should be refused for a minute; one typo should not
  lock anyone out.

### L28 — Guild-bank / disband check-then-act race
- `sv_social.qc` (`CSEv_SocialGuildLeave` last-member path and
  `CSEv_SocialGuildDisband`): `GBank_HasContents` is re-checked immediately
  before the wipe (which now runs only after a successful commit). If the
  bank refilled, the wipe is aborted and the deposit survives in the
  orphaned bank file; the player is told the guild disbanded but the bank
  was left alone. This narrows the window but cannot fully eliminate a
  cross-node race without a lock the codebase doesn't have.
- Test: hard to trigger without two nodes; the leave/disband paths should
  otherwise behave exactly as before.

### L30 — Broken Sword reach is 75, description says 64
- `data/data/itm/brokensword.txt`: `attack_length` 75 → 64. Jeremy
  confirmed the range should be 64. Description untouched (it already
  says 64).
- Test: equip a Broken Sword — it should now hit at up to 64 units, not 75.

### L31 — Wood Club reach is 95, description says 75
- `data/data/itm/woodclub.txt`: description `^5Length:^7 75` → 95. Jeremy
  confirmed the reach is 95. `attack_length` untouched (stays 95).
- Test: equip a Wood Club — the tooltip should now say 95, matching the
  real reach.

### L33 — Buff-icon tooltips drawn on only 4 of 10 menu branches
- `data/dev/src/client/cl_player.qc` (`Player_Screen`): the per-branch
  `Draw_ToolTip()` calls (CHARACTER, INVENTORY, MAGIC, BUYSELL) and the
  CHARACTER stale-clear were removed; a single stale-clear +
  `Draw_ToolTip()` now runs once after the per-menu dispatch, so tooltips
  work on MENU_DIALOGUE, MENU_BANKING, MENU_QUESTLOG, MENU_QUESTPREVIEW,
  MENU_GUILDBANK and MENU_SOCIAL too. The gameplay branch is untouched
  (its own clear + draw remain, no double-draw). `cl_social.qc` needed no
  changes.
- Test: open the Quest Log or Social screen while married (spouse near) or
  levitating, hover the buff icon at the left edge — the tooltip should
  appear.

## Verification done
- Full diff reviewed hunk by hunk: 11 files, +518/−104, only the assigned
  findings (L10, L11, L12, L13, L14, L18, L20, L21, L22, L23, L24, L25,
  L26, L27, L28, L30, L31, L33).
- Brace/paren/bracket balance clean relative to HEAD on all 11 files
  (sv_saveload.qc brackets +1 is pre-existing in HEAD — a `'['` char
  literal in the spell loader).
- Definition-before-use checked for every new identifier:
  `Quest_PlayerHas` (fwd-decl :96, def :816), `Quest_UpdateNow` (def :159),
  `Save_LoadItemStats` (def sv_saveload.qc:867, used :1929),
  `Guild_Find` (:563) / `Guild_MemberSlot` (:581) before `Guild_Load`,
  `Login_ThrottleOk` etc. (sv_saveload.qc, compiled before sv_player.qc),
  `ItemCache_Index` (sv_itemcache.qc before sv_guildbank.qc),
  `GBank_HasContents`/`GBank_Wipe` (fwd-declared in sv_customdefs.qc:311-312),
  `SaveFile_CommitFile` (fwd-declared in sv_quest.qc:8-10).
- No `&&`/`||` short-circuit reliance introduced (the one `||` in
  `Player_FlushPendingSaves` reads only plain fields; L20's `&&` has
  side-effect-free operands).
- No protocol change, no new CSQC event. Client change is display-only
  (L33). `Guild_Delete` now has no callers but is kept as the delete+bank
  primitive.
- Not compiled or run in-game — no QuakeC compiler on this machine.
