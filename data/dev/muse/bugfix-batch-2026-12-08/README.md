# Bug-fix batch (2026-12-08) — audit findings 1–9

Implements fixes for the top 9 findings of `~/workspace/tremor-rpg-bug-audit-2026-12-08.md`
(the Critical one plus the first eight Likely bugs). Finding #10 (monsters having
infinite block stamina) is INTENTIONAL per Jeremy, 2026-12-08, and was not touched.

Not compiled or run in-game (no compiler on this machine). Verified by re-reading,
brace/paren balance (clean relative to HEAD — sv_player.qc parens −1 and
sv_saveload.qc brackets +3 are pre-existing in HEAD, from a paren in a string and
`'['` char literals), and full diff review. 8 files, +1070/−89.

Server + client both changed, but no protocol change: no CSQC event was added or
reordered, and no payload changed shape. Rebuild **both** `qwprogs.dat` and
`csprogs.dat` from the same commit after pulling (the client clamp in cl_main.qc
needs csprogs.dat; everything else needs qwprogs.dat).

## The fixes

### #1 (Critical) — .bak fallback when the live .chr is missing — sv_saveload.qc
`CSEv_ResumeCharacter_ss` used to print "Character doesn't exist" as soon as
`LoadCharacterFile` failed, even though `SaveFile_AtomicReplace` creates exactly
that window (live file moved aside, crash before the temp rename). It now tries
`chr/<name>.chr.bak` first; only if the backup also fails to load is the character
reported missing. The completeness/checksum checks below run unchanged on the
loaded backup lines. A restored backup is renamed back to the live file immediately
(and a token login on the same day is forced to save), so a later failed login or
failed save can't leave the character with no live file.
`SaveFile_AtomicReplace` also no longer deletes the .bak when there is no live file
to rotate — previously it removed the only good copy before attempting the rename.
Test: rename a `.chr` away (keep its `.bak`), log in — the character should load
and the live file should be back afterwards.

### #2 — Unequipping destroys the item on a full inventory — sv_items.qc
The main-hand, off-hand, armor and helmet unequip handlers (`CSEv_User_Unequip*`)
ignored `AddToInventory`'s return value and cleared the slot anyway. They now
match the other eight slots: `if (!AddToInventory(...)) return;`, so the item stays
equipped. `AddToInventory` itself prints "Inventory full!" to the player.
Test: fill all 32 inventory slots with distinct items, unequip a sword / shield /
armor / helmet you don't already carry — it should stay equipped.

### #3 — Marriage_Repair never told the client — sv_social.qc
`Marriage_Repair` cleared the spouse server-side but never sent state, so the
Social screen kept showing "Married to <old spouse>" while the HUD cleared.
`Marriage_Repair` now returns TRUE when it voided a marriage, and `Social_Think`
calls `Marriage_SendState(p)` in that case. The login path still sends state
unconditionally (a legitimately married player needs their spouse name on login),
so there is no double-send.
Test: delete a spouse's character (or have them divorce unilaterally) while the
other spouse is online; within 60 s the Social screen should show "Not married"
and the Marry option should come back in the right-click menu.

### #4 — Cleave hits through walls and behind the attacker — sv_combat.qc
`DoRadiusDamage` checked only 3D distance. It now also traces attacker → target
(`MOVE_NOMONSTERS`, same pattern as `visible()` — world geometry blocks, other
monsters don't) and requires the target to be in the attacker's front half-plane
(yaw only, dot > 0, same convention as `check_block`). Both call sites were
checked: player/monster slash (`sv_combat.qc:274`) and guard cleave
(`sv_ally_ai.qc:795`) — both `attack_type == 1` only, no spells or explosions use
it. Sphere centre/radius, damage falloff and the 30% minimum are unchanged.
Test: slash at a monster through a thin wall / standing directly behind you — no
damage. A monster at your side should still get hit.

### #5 — Guild / guild-bank / quest / friends files have no checksum or .bak — sv_saveload.qc, sv_social.qc, sv_guildbank.qc, sv_quest.qc
The four file types got the same class of protection the `.chr` got, via two new
generic helpers in sv_saveload.qc (they read the file directly and never touch the
`save_lines[]` parser globals, which the .chr helpers use):
- `SaveFile_VerifyFileChecksum(filename)`: TRUE for a legacy file with no CHECKSUM
  line (accepted on contents), TRUE on digest match, FALSE on mismatch/unopenable.
- `SaveFile_CommitFile(filename)`: digests the already-written temp file, appends
  `CHECKSUM=<sha256>`, then `SaveFile_AtomicReplace`.
Each loader verifies before parsing: live verifies → parse it; live missing/fails
and the .bak verifies → parse the .bak and immediately re-save it back to the live
file (adopting the live REV first for guild/bank, so later saves aren't refused);
neither verifies → refuse the load and block the next save that would overwrite
the corrupt file (guild/bank: `guild_rev`/`gb_rev = -1`, which the existing REV
check enforces; quest/friends: `quest_load_failed_name` /
`friends_load_failed_name`, cleared by a later good load of the same name or, for
friends, by `Social_NewCharacter`). A missing file with no backup is still normal
(no guilds / empty bank / no quests / no friends), not an error. None of the four
formats has a natural terminator line, so the checksum IS the completeness check.
`Friends_Load` also skips `CHECKSUM=` lines while parsing (its loop treats every
line as a friend name). Existing files on disk have no checksum today: they load
fine as legacy files and gain a checksum on their next save.
Test: truncate `chr/guilds.gld` (or a `.gbk` / `.qst` / `.fri`) mid-file, then do a
guild/bank/quest/friends action — the data should come back from the `.bak` and
the server log should say so. Corrupt BOTH copies and the load should refuse
instead of wiping the file.

### #6 — A new character can inherit a deleted character's marriage — sv_player.qc, sv_social.qc
`.spouse` and `.lastlogin_days` are now cleared at character creation (before the
creation save, so the fresh `.chr` has no SPOUSE), in `Social_NewCharacter`, and
in `Social_PlayerLeft` (which `ClientDisconnect` calls after its save, so the
on-disk 7-day tracking is not corrupted). `PlayerSpawn` was deliberately LEFT
ALONE: spawn runs after the `.chr` load for in-game spawns, so clearing there
would wipe legitimately married players on every spawn.
Test: delete a married character's `.chr` externally, create a new character with
the same name — it should start unmarried.

### #7 — Save validation has no upper bounds — sv_saveload.qc
`Save_ValidatePlayer` now caps level (100), skill points (1525), gold / bank gold
(10,000,000, same as `GBANK_GOLD_MAX`), exp (50,000,000), exp_next (1,150,000),
max health (1300) and max mana (525); point-bought skills are capped at
`level*10+10` with the per-skill hard caps from `CSEv_User_AddSkillPoint_f`
(stealth 225, endurance 400, health/mana regen 240, climb/swim/acrobatic 300);
job skills (mining/fishing/woodcutting) get a flat 1000. Equipment is validated
against the item's real file values (read directly from `itm/<name>.txt` — the
item-cache arrays aren't visible from this file, and using `ItemCache_Index`
would poison the shared cache with bogus names, audit L10): unknown, wrong-slot
or over-level items are unequipped to the slot's empty sentinel; armor values are
capped DOWN to the item's real armor; main-hand power/length capped down, speed
and stamina forced UP to the file's values (a lower cooldown/cost is the exploit
direction — bows always speed 2); attack_type forced exactly. `SPELL_EQUIPPED`
must be Thorn / Light Heal / Levitate / None AND in the learned-spell list, else
cleared; spell power is reset to the spell's fixed values. Defense-in-depth
backstops: power/spell/projectile ≤ 100, length ≤ 200, stamina ≤ 100, speed ≥ 0.1,
block ≤ 100. All caps are deliberately generous and derived from the codebase —
see the `SAVE_MAX_*` comments. One legit deviation is preserved: fresh characters
store Broken Sword length 64 while the file says 75 (capped down only, never up).
On keying, honestly: NO secret was added. The checksum is plain unkeyed SHA-256
and this code is open source with a distributed server binary, so any hardcoded
key in the repo is public and provides zero security. These bounds are the real
defense now. True keying would need a server-side secret kept outside the repo.
Test: hand-edit a `.chr` to level 9999 / 99999 skill points / huge gold with a
recomputed checksum, log in — values should be clamped to the caps above and
equipment reset to real item values. Legitimate characters must be unaffected
(caps are above anything reachable in play).

### #8 — Client writes inventory[] / spell[] from unclamped counts — cl_main.qc
`CSQC_INVENTORY` (full + delta), `CSQC_INVENTORY_NPC` and `CSQC_MAGIC` now read
every entry but store only the first `MAX_INVENTORY` (32) / `MAX_SPELLS` (64),
and clamp the `*_count` variables afterwards — mirroring the existing read-and-drop
guards in the same function (NPC markers, `CSQC_QUESTENTRY`). The stream stays in
sync because every field is still consumed in wire order. No wire-format change.
Test: no visible change in normal play (the current server never sends over-long
lists); this is a latent guard against a buggy/corrupt/future server.

### #9 — Quest item reward silently lost on a full inventory — sv_quest.qc
`Quest_TurnIn` now delivers the item reward FIRST and checks `AddToInventory`'s
return: on failure it aborts before any exp/gold is granted, before the quest is
marked TURNEDIN and before the cooldown is stamped — the quest stays COMPLETE so
the player can free space and turn it in again, and is told "Your inventory is
full! Free up some space, then turn in the quest again." Stacking items are
unaffected (`AddToInventory` returns TRUE when the item stacks). The only
behavioral difference on success is event-log ordering ("Acquired ..." now prints
before "... completed").
Test: fill all 32 inventory slots, turn in Bandit Problem at Sarzac — the quest
should stay completable and no hood should be promised. Free a slot, turn in
again — hood arrives, quest completes.

## Known limitations (not fixed here)
- Guild_Load still clears the in-memory guild list before verifying (friends were
  changed to clear after); on a refused load the screen briefly shows no guilds
  until the next Guild_Load, but saves are blocked by guild_rev = -1, so nothing
  is lost. Same shape as before, just worth knowing.
- `quest_load_failed_name` / `friends_load_failed_name` are single global slots:
  two players failing at once keeps only the latest name. A brand-new character
  reusing a name whose both quest copies are corrupt stays blocked until an admin
  repairs the file.
- `GBank_Wipe` (disband/leave) re-reads the disk REV and bypasses the -1 guard by
  design; a refused bank load reports the bank as empty, so a disband could still
  wipe a corrupt bank file — but both copies are unverifiable then, so nothing
  recoverable is lost. (Audit L28 territory.)
- The level-100 cap is load-time only: `Player_CheckLevelUp` has no cap, so a
  player grinding past 100 in-game would be clamped back to 100 on next login.
  Unreachable in practice (~38M XP in a 1-zone game).
- Deleting a character should remove both `.chr` and `.chr.bak`: with fix #1, an
  admin deleting only the `.chr` will see the character resurrected from the
  `.bak` on next login.

## Files in this backup
- `sv_saveload.qc`, `sv_social.qc`, `sv_player.qc`, `sv_quest.qc`,
  `sv_guildbank.qc`, `sv_items.qc`, `sv_combat.qc`, `cl_main.qc` — copies of the
  changed files as pushed-pending (base: GitHub main `d3b5f2b`).
- `bugfix-batch.patch` — the full diff of the batch against `d3b5f2b`.
- `README.md` — this file.
