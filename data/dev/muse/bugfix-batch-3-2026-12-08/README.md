# Audit edge-case fixes, batch 3 (2026-12-08)

Third batch from the 2026-12-08 bug/edge-case audit
(`~/workspace/tremor-rpg-bug-audit-2026-12-08.md`). Fixes 33 edge cases
(E1–E15, E17–E19, E21–E26, E28–E31, E33, E34, E36, E37, E41).

Deliberately NOT touched, per Jeremy: E16, E20, E27, E32, E35 (archer
monsters getting zero bow damage is intentional), E38 (shop/item price
spread is intentional), E39 (quest giver=/turnin=/zone=/type=/target=/
count= fields — do not touch), E40, E42, E43. None of those appear in
the patch.

15 files, +1353/−213 vs `8e2375e`. No protocol change, no new CSQC
event — but client (`cl_login.qc`) and server both changed, so rebuild
**both** `qwprogs.dat` and `csprogs.dat` from the same commit after
pulling.

## Verification done by the coordinator (not just the workers)
- Full merged diff reviewed hunk by hunk (82 hunks); every hunk maps to
  an assigned finding, and a grep of the diff for the skipped findings'
  identifiers (Quest_Find, quest giver/turnin/zone/type/target/count,
  bow_power/projectile_power, shop price sources, Cast_Levitate, stagger
  durations) came back clean.
- Built Linux `fteqcc` from the FTEQW repo (`engine/qclib`) and
  compiled all three targets against a pristine-HEAD baseline and the
  merged tree:
  - Server: exit 0 both times. Baseline had 1 pre-existing warning
    (`tick_heal` duplicate); merged had 1 extra warning at first
    (`sv_combat.qc:940` `credit` duplicate definition, from the E23
    DoDeath rewrite) — fixed by hoisting `entity credit;` to a single
    declaration in `DoDeath` (the two branches are mutually exclusive,
    but fteqcc's handling of the duplicate was ambiguous, so it had to
    go). After the fix the merged server build is warning-identical to
    baseline: only the pre-existing `tick_heal` warning.
  - Client: exit 1 both times with the same 2 pre-existing errors
    (`DrawFloatingText` and `renderscene_helper` have no body) — no new
    client errors from this batch.
  - Menu: exit 0, 0 warnings, both times.
- Brace/paren/bracket balance matches HEAD on all 15 files
  (`sv_player.qc` parens −1 and `sv_saveload.qc` brackets +3 are
  pre-existing at HEAD — a paren in a string and `'['` char literals).
- Backup copies verified byte-identical to the working tree.

## Per-finding changes

### E1 — Missing logged-in / alive / flood checks on client-triggered events
Guard pattern from `CSEv_UseItem_s` / `CSEv_EquipSpell_s`
(`!loggedin || health <= 0 || deadflag == DEAD_DEAD`) added to:
buy/sell/drop (`sv_inventory.qc`), `npc_use` / quest accept / turn-in
(`sv_npc.qc`), quest preview / description / abandon (`sv_quest.qc`),
all four bank handlers (`sv_bank.qc`), magic attack (`sv_magic.qc`,
added classname + `loggedin`), `Player_Use` and `CSEv_User_StartAttack_`
(`sv_player.qc`, start-attack only needed the missing `loggedin` check),
and `CSEv_User_AddSkillPoint_f` (`sv_expsys.qc`).
New `Quest_FloodOk` + `QUEST_ACTION_DELAY 0.25` + per-player
`quest_next_action` (`sv_quest.qc`) rate-limits quest accept/turn-in/
preview/description/abandon (each does a full file write + log/marker
resend). `CSEv_QuestPreview_s` now also requires near-NPC + offered
quest (via new `NPC_OffersQuest` in `sv_npc.qc`); `CSEv_QuestTurnIn_s`
only sends dialogue when the turn-in gate passed. Description/abandon
deliberately have no near-NPC check (sent from the quest log, away from
NPCs). No flood limit added to buy/sell (gold-limited).
Test: die next to an NPC and try to shop/quest/bank from the corpse;
spam quest buttons and watch the server log/file writes.

### E2 — REV check skipped when the file does not exist yet
`Guild_Save` / `GBank_Save` now verify after the swap when the
pre-commit REV check was skipped (no file yet): the live file is
re-read and confirmed to hold what was just written (guild names AND
member names; bank NAME + GOLD + every filled slot/count). On mismatch
the save returns FALSE without touching the live file (the winner's
valid file); callers reload and the player retries/refunds as before.
Residual window, stated in code: the pure two-node case where the loser
commits last verifies its own file and passes — the loser's file
survives in the `.bak` (rotate, not destroy) for admin recovery, but
is not merged back. A full fix needs atomic compare-and-swap or a
`.bak` merge. (The audit's `SaveFile_AtomicReplace` sub-claim is stale:
current code only rotates the `.bak` when a live file exists.)
Test: hard to trigger live — two nodes creating the same guild at the
same instant.

### E3 — Map-transfer parms range-checked only from below
`SetCheckParms` (`sv_player.qc`) now caps every parm to batch 1's
caps (max_health 1300, max_mana 525, level 100, gold 10M, skillpoints
1525, exp 50M, exp_next 1.15M, job skills 1000, power 100, attack_speed
floor 0.1, stamina 100, length 200, block 100), and `parm3`/`parm5`
(health/mana) are checked against the *loaded* maxima, not the
parm-supplied ones. Batch 1's `Save_ValidatePlayer` after resume already
clamped the end state; this is defense-in-depth in the parm handler
itself. `parm18` (armorvalue) left uncapped — batch 1's equipment
cross-check caps it.
Test: transfer maps with tampered parms (modified client) — values come
back clamped.

### E4 — Shared-global parsers are fragile
Smallest safe hardening, `sv_saveload.qc` only: `SaveFile_CommitChr`
now delegates to `SaveFile_CommitFile`, which digests the temp file
directly instead of reloading it into `save_lines[]` — committing a
save can no longer clobber a caller's loaded data (side benefit: the
commit checksum now covers the whole temp file, not just its first 4096
lines). A `savefile_loading` tripwire in `LoadCharacterFile` refuses/
logs a nested call. Still unhardened (stated in code): the load→read
window can't be guarded from inside this function; `resume_*` globals
and the `sv_social.qc`/`sv_guildbank.qc` guild/bank globals are still
comment-only and would need caller bracketing.
Test: code-review only — no live trigger was ever found.

### E5 — `LoadCharacterFile` silently truncates at 4096 lines
An over-cap file now logs a warning, clears the partial load, and
returns `FALSE` instead of truncating silently — engaging the existing
`.bak` fallback on login, and making `SaveInventory`/`SaveHotbar` skip
the save and keep the pending flag. Safe: a normal `.chr` is ~200 lines.
Test: hand a `.chr` with >4096 lines to the loader; login should fall
back to the backup instead of loading a truncated file.

### E6 — `.bak` is only one generation deep; backup-loaded character not repaired until next save
Batch 1 already covered the main case (restored backup renamed back to
live immediately). What was still open: when the live file exists but is
corrupt, `frename` refuses to overwrite, so a login failing at the
password/GUID-lock check left the live file corrupt. Fix: on rename
failure, `fremove` the known-corrupt live file (the in-memory backup is
already verified complete + checksum-valid) and retry the rename.
Residual risk, noted in code: if the retry `frename` itself failed after
the `fremove`, both files would be gone — but the character still loads
from memory and the end-of-login save rewrites the live file. Second
backup generation declined: rotation lives in shared
`SaveFile_AtomicReplace` (also used by guild/bank/quest/friends), and
the fallback chain would need `.bak2` attempts at 3 resume sites.
Test: corrupt a live `.chr`, log in, fail the GUID lock, check the live
file is the restored backup.

### E7 — Round-trip losses: lantern / camera / spawn location are parms-only
New `LANTERN`/`CAMERA`/`SPAWNLOC` keys in `[CHARACTER]`, loaded with
defaults 0/0/0 (old saves load fine: lantern off, first person, default
spawn). Parms path untouched — on transfer `SetCheckParms` still
overwrites them. On a plain login the restored state is applied after
`PlayerSpawn(1)` (lantern → `EF_BRIGHTLIGHT`, camera → `stuffcmd
"toggle_camera"`), guarded by `!resume_is_transfer` (sending it again
on a transfer would toggle the camera straight back).
Test: log out with lantern lit / in third person, log back in — state
is kept.

### E8 — Hotbar entries and `SPELL_EQUIPPED` loaded without existence checks
`Hotbar_ReadEntries` now validates `I:` entries with
`Save_LoadItemStats` (cache-safe direct file read, same `"Debug "`
exemption as the inventory loader) and `S:` entries with
`Save_IsKnownSpell` on `"Spell - " + name`; dangling entries are
dropped (slot stays empty). `SPELL_EQUIPPED` needed no change — batch 1
already validates it via `Save_ValidateSpellEquipped`.
Test: delete/rename an item or spell, log in with it bound — the hotbar
slot comes up empty instead of dangling.

### E9 — Type-1 save falls back to the *current* (old-map) position
When the live file is unreadable or has no position keys,
`CSEv_Player_SaveChar(type=1)` now falls back to **this map's default
spawn point** (the `info_player_start` matching `targ.spawnloc`, else
the first one — mirroring `get_spawn_point()`), not the old map's
coordinates. If the map has no spawn point at all, the keys stay empty
so the login path uses its (0,0,0) default. Unchanged when the live
file has a position (only missing angles are filled from current).
Test: transfer maps with a missing/corrupt `.chr` — spawn lands on a
valid spawn point, not out of bounds.

### E10 — Outgoing proposals not cleared when the proposer marries
New `Marriage_ClearOutgoing(p, spouse)` (`sv_social.qc`), called from
`Marriage_Marry`: scans online players for `mpropose_from == proposer`,
excludes both spouses, notifies the third party the proposer "is now
married to someone else" and clears via `Marriage_ClearProposal` so
their dialog hides.
Test: A proposes to C, then marries B — C's dialog disappears instead
of lingering 60 s.

### E11 — Map transfer / login silently drops pending proposals and divorce requests
`Social_PlayerLoaded` now clears pending proposal/divorce via
`Marriage_ClearProposal`/`ClearDivorce` (dialog hidden) with a
"withdrawn" notify to the proposer/requester, instead of direct zeroing.
`Social_SendAll` resends a live pending `CSQC_SOCIAL_PROPOSE`/`DIVORCE`
event, mirroring the guild-invite resend. `Social_PlayerLeft` also
zeroes the fields on leave, so a reused client slot can't inherit a
dead request.
Test: propose, have the target change map within 60 s — the proposer is
told it was withdrawn instead of it dying silently.

### E12 — Expiry notifies only the target, never the proposer, and never fires offline
`Social_Think` expiry now also `Social_NotifyName`s the
proposer/requester. The offline-target case is handled at leave time:
`Social_PlayerLeft` tells the other party "withdrawn" the moment the
target leaves (logout or map transfer), instead of waiting for an expiry
that can't fire. Design decision: true proposer-side expiry would need
proposer-side state (a new entity field in `sv_customdefs.qc`, outside
this batch's files) — leave-time notification is the substitute.
Residual gap: if the proposer is offline when the target leaves, they
never learn (nothing to notify).
Test: propose to someone who logs out — you get told it was withdrawn.

### E13 — Unilateral divorce vs. a spouse in a long session
`Social_Think`'s once-a-minute married check now refreshes
`lastlogin_days` (and saves) when it differs from today — at most one
extra save per married player per day — so a spouse in a 7+ day
continuous session is not treated as absent. Clock-jump caveat noted in
the comment: a server clock jump forward still misfires; nothing in
code can tell a jump from a real absence.
Test: stay logged in across the day boundary; the 7-day rule should not
fire against you.

### E14 — `Marriage_Repair` / `Marriage_SpouseOverdue` trust a spouse `.chr` without integrity checks
New `Marriage_LoadSpouseFile` (`sv_social.qc`), used by both: mirrors
the login path exactly (live file must pass `SaveFile_IsComplete` +
`SaveFile_VerifyChecksum`, else the `.bak` if it verifies); only when
neither copy is usable does it count as gone. A damaged-but-recoverable
spouse file no longer voids a legitimate marriage. A recovered `.bak`
is NOT promoted to live — the spouse's next login does that.
Test: damage a spouse's live `.chr` (keep the `.bak` good) — the
marriage survives instead of voiding.

### E15 — Marry/divorce saves are two sequential writes with no failure check
Key point: `CSEv_Player_SaveChar` returns void, so there is no result
to check — verification is read-back. New `Marriage_FileMatches` +
`Marriage_SavePair`: after both saves, each live `.chr` is re-read and
its `SPOUSE` (+ `LOGINNAME`, so a wrong/missing file can't false-pass)
compared to memory, with one retry of any miss. Only after both files
agree are clients told / third-party proposers notified. On failure,
in-memory spouses roll back to the pre-change values, state is re-sent,
both players are told the marriage/divorce "could not be saved. Please
try again.", and the rolled-back state is re-saved once best-effort (so
a one-sided stuck save is repaired when possible; if that also fails,
`Marriage_Repair` self-heals on next login and the players were
warned). `Marriage_DivorceOffline` / `Marriage_Repair` single saves
were left alone (no pair disagreement possible there).
Test: make the second `.chr` unwritable, marry — both players are told
it didn't save instead of the game announcing a marriage that isn't on
disk.

### E17 — `PlayerDeath` does not cancel fishing; respawn does not reset fishing timers
`PlayerDeath` now calls `Fishing_ForceOff(self)` (same call
`ClientDisconnect` already makes); the respawn reset sets
`fishcast_finished`/`fishing_finished = time`. `Fishing_ForceOff` was
deliberately NOT called in the respawn branch — it would reset
`melee_finished` to `time`, undoing the anti-attack-on-respawn guard.
Test: die while a cast is out via a non-`DoDamage` path, respawn —
weapon changes and dodge/jump work again immediately.

### E18 — Monster loot chests bypass the 2-potion cap
The loot-chest branch of `Item_Touch` now refuses Health/Mana Potion
loot when `GetItemCount + amount > 2`, exactly like the ground-pickup
path; the loot entity stays in the chest and the player gets "Can only
hold 2 <name>s". The generic "Your inventory is full." now only prints
when an `AddToInventory` actually failed. Whole stack refused, not
partial — matching the ground path. Latent: no live loot table contains
potions today.
Test: add a potion to a loot table, loot a chest while holding 2 — the
excess stays in the chest.

### E19 — Vendor stock file truncation / overflow silently corrupts stock until restart
`VendorCache_Load` now parses before marking loaded; on failure it rolls
`vendorcache_count` back, `dprint`s a warning (throttled to one per
10 s, since a broken file is retried on every lookup), and leaves the
vendor unloaded so a fixed file is picked up on retry. EOF/missing name
or price line, empty count line, and negative count all count as
truncation; hitting `VENDORCACHE_MAX` mid-file counts as overflow.
Missing file still marks loaded (negative cache, unchanged). Well-formed
files load identically.
Test: truncate an `_i.txt` (count line higher than actual lines) — the
server logs a warning instead of selling phantom `""` items at 0g.

### E21 — `AddToInventory` counts a fresh stack as 1 quest "collect"
The new-item path now passes the full `count` to `Quest_Event
("collect", …)` instead of `1`, matching the stacking path. Safe for NPC
stock loads: `Quest_Event` returns early for non-players and clamps
`amount <= 0` to 1.
Test: pick up a bundle of 10 Scrap Arrows as a new stack — collect quest
credits 10, not 1.

### E22 — Selling equipped arrows leaves a stale `main_hand`
`Shop_SellItems` now, after the stack is removed, clears `main_hand`
(unequips) when the sold item is arrow-type, is `main_hand`, and is no
longer owned — via `CSEv_User_UnequipMainhand_()`, the same call the
arrow-fire path makes on empty. Partial sales leave `main_hand` alone.
Test: equip Scrap Arrows, sell the whole stack — the paper doll no
longer shows arrows you don't own.

### E23 — Kill credit is killing-blow only; environmental deaths credit nobody
Design decision: credit the **top-damage living attacker**, mirroring
the guard-kill path. New helpers `Combat_TotalDamage`,
`Combat_AttackerDamage`, `Combat_TopLivingAttacker` (top-damage living,
logged-in player, must meet the batch-2 ≥10% rule, else `world`).
`DoDeath` rewritten: a living player killer keeps the old behaviour
(reward all qualifiers via `MonsterReward`, quest credit only if the
killer did ≥10%, computed before `MonsterReward` wipes tracking); a
guard/ally/environment killing blow credits the top-damage living
attacker with both reward and quest kill. Coordinator fix: the first
version declared `entity credit` twice in `DoDeath` (fteqcc Q207
duplicate-definition warning, ambiguous initializer handling) — hoisted
to a single declaration with plain assignments in each branch.
Test: two players on one bandit, guard lands the killing blow — the
top-damage player still gets XP/gold/quest credit.

### E24 — Lumber can be sold to any NPC, not just Halvar
`CSEv_PlayerSellLumber` now also requires `npc_last_talk.type == 2 &&
netname == "Halvar"`. Verified in `data/dev/bsps/mill.map` that Halvar
is the only type-2 NPC (Keldran/Sarzac have no type key → 0, Chadvar is
type 1), so both checks agree today; the name check guards against a
future non-Halvar type-2 NPC. Also added the dead/alive guard to this
handler for consistency.
Test: talk to Keldran, send Sell Lumber near him — refused.

### E25 — (skipped, intentional — left alone)
Two players using the same NPC within 0.1 s. Not touched.

### E26 — Monster `respawn_finished` has no default in `set_monster()`
`if (!self.respawn_finished) self.respawn_finished = 20;` in
`set_monster()` — exactly as the audit prescribed.
Test: add a monster without `respawn_finished` — it respawns after
20 s instead of instantly.

### E28 — `monster_respawn` doesn't reset combat/AI state
Respawn now also resets `stagger_finished`, `melee_finished`,
`godmode_finished`, `ai_doattack`, `ai_attacktriggered`, `ai_dodge`,
`dodge_angle/cooldown/checked/finished`, `dodgedir`, `stuck_time`, and
`last_origin`. Deliberately NOT reset: `dodge_chance`/`block_chance`/
`blockvalue` (spawn-defined stats, not state).
Test: instant-respawn monster (see E26) no longer respawns mid-stagger.

### E29 — 9th+ attacker on a monster gets nothing
`attackers[8]`/`attacker_damage[8]` are fixed in read-only
`sv_defs.qc`, so damage was NOT merged into existing slots (that would
misattribute credit). Instead added `.entity overflow_attackers[8]` /
`.float overflow_damage[8]` — attackers 9–16 — declared identically in
both `sv_combat.qc` and `sv_expsys.qc`, following the existing
duplicate-declaration precedent (`.vector last_origin` in
`sv_enemy_ai.qc` and `sv_defs.qc`). `RegisterAttacker` falls through to
the overflow array; all loops in `DoDeath`/`MonsterReward` iterate 16
slots; `sharelist` is now `[16]`. A 17th+ attacker still drops, as
before. The duplicate declarations compile clean (server exit 0).
Test: 9–16 players on one monster — the 9th+ now gets a share.

### E30 — Attacker tracking never cleared on disconnect/leash; dead killers still get rewarded
Two parts. Disconnect: `ClientDisconnect` iterates
`find(world, classname, "monster")` and clears any `attackers[i] ==
self` slots (`attackers[i] = world`, `attacker_damage[i] = 0`);
`MonsterReward` and both `DoDeath` branches skip empty slots, and
`RegisterAttacker` treats an empty slot as free. Only monsters are
swept — guards' `attackers[]` are never read by any reward path.
Dead killer: `DoDeath` gives a killer with `health <= 0` or
`deadflag != DEAD_NO` nothing; reward + quest credit fall to the
top-damage living attacker. `MonsterReward` sharelist collection now
skips non-players, not-logged-in, and dead attackers, so a corpse can't
level up via `Player_CheckLevelUp`. The attacker-tracking wipe also
moved to *before* the `count <= 0` early return — previously a death
with no qualifying attacker left stale damage behind for the monster's
next life. PvP branch untouched. Leash/runback still preserves
`attackers[]` (damage before a flee still counts — arguably correct,
noted in the audit).
Test: kill a monster, have a contributor disconnect before it dies —
their slot is free for the next attacker.

### E31 — XP/gold split rounds up per player, minting extra
Rule: `floor(total/count)` per player, remainder (at most `count-1`)
goes to the top-damage qualifying attacker — so the pre-bonus total
paid out never exceeds the total (100 XP / 3 → 33, 33, 34). Per-player
bonuses inside `GiveExperience`/`GiveGold` (level modifier, spouse
bonus) still apply on top of the share, as before.
Test: group kill with a total not divisible by the attacker count —
payout sums to the total, not more.

### E33 — Step-Dodge counter uses `>=` instead of `==`; cleave reads the wrong entity
Direct melee: `>=` → `== ANISTATE_STEPCOUNTER`. Cleave:
`self.anistate >=` → `attacker.anistate == ANISTATE_STEPCOUNTER`.
Cleave block knockback: `targ.origin - self.origin` →
`targ.origin - attacker.origin`. Direct-melee knockbacks left alone
(`self` is the attacker there).
Test: step-dodge then attack — the 1.5× applies only in the step-dodge
state, not in IMPACT/JUMP/FISHCAST.

### E34 — Arrows ceil each armor piece separately; melee/cleave ceil once at the end
`arrow_touch` now subtracts raw armor values per slot; the existing
`damage = ceil(max(damage, 1))` at the end is the single ceil, matching
melee/cleave. Block handling untouched. The other arrow differences
noted in the audit (no backstab/jump/step-counter bonus, no
`cast_finished` extension) were left as plausible design.
Test: shoot an armored target with fractional armor values — damage
matches the melee formula now.

### E36 — Login/map-transfer uses stale `sparms` when the file is missing or short
`User_ResumeCharacter_MapTransfer` (`cl_login.qc`) now clears
`Send_LastLogin` / `Send_Token` to `""` BEFORE reading the file, and
fires `sendevent("ResumeCharacterMapTransfer", …)` only when BOTH a
name and a token were actually read (nested ifs, not `&&`). The
following `LOGIN_NAME`/`LOGIN_TOKEN` assignments were left
unconditional — they now assign `""` on a missing/short file instead of
stale values. Server resume handling untouched (client-only).
Test: map transfer with a deleted/truncated `sparms` file — no resume
with the previous session's credentials.

### E37 — Login screen shares one cursor position between Name and Password
Two per-field globals (`login_cur_name`, `login_cur_password`) at the
top of `cl_login.qc`, following the Social screen pattern; Name passes
one, Password passes the other. No other use of the shared `cursor`
remains in this file. `cl_defs.qc` / `cl_sui.qc` read only.
Test: click between the Name and Password fields — the caret no longer
carries across.

### E41 — Loot tables are never validated; a typo'd item becomes a permanent phantom item
`Loot_FillChest` (`sv_enemy.qc`) now validates each line via
`ItemCache_Index` (returns −1 for a missing `itm/` file; missing names
are negatively cached, so no per-kill file reopen) and skips + `dprint`s
unknown items instead of spawning phantoms. Also logs (was silent): a
missing `.ltb` file, a line without `%`, and a bad chance (`chance <=
0` — covers non-numeric via `stof`→0, literal 0, and negative).
`sv_inventory.qc` untouched. No live loot table contains a bad item
today — this is latent protection.
Test: typo an item name in a `.ltb` — the server logs it and no phantom
item appears in the chest.

## Known limitations / residuals to pass on
- E2: the pure two-node simultaneous-create window remains (see E2).
- E4: `resume_*` globals and the guild/bank parser globals are still
  comment-only; only the `sv_saveload.qc` side was hardened.
- E6: second backup generation declined (see E6).
- E12: if the proposer is offline when the target leaves, they never
  learn the proposal was withdrawn (nothing to notify).
- E13: a server clock jump forward still misfires the 7-day rule.
- E28/E26 interaction: with the E26 default, instant respawns should no
  longer happen; the E28 reset covers the case anyway.
- E29: a 17th+ attacker still drops (arrays are 8+8).
- E30: leash/runback still preserves `attackers[]` by design.
- E1: no flood limit was added to buy/sell (gold-limited by design).
- The client still has the 2 pre-existing "function has no body" errors
  (`DrawFloatingText`, `renderscene_helper`) at HEAD — untouched by
  this batch; Jeremy's Windows fteqcc build evidently tolerates them
  (or they only bite this Linux build).
