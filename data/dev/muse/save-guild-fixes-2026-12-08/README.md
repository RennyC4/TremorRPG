# Save / guild / mana / level-up / arrow fixes — 2026-12-08

Backup of the six-bug batch Jeremy asked for on 2026-12-08. All files in this folder are
copies of the changed sources at the time of the change; `save-guild-fixes.patch` is the full
diff against GitHub `main` at `0b32c98`. Nothing here has been compiled yet — pull and recompile
with fteqcc to regenerate `data/qwprogs.dat`, then test before trusting it on the live server.

## What changed

- **Saves are now atomic (`sv_saveload.qc`)** — every `.chr` write (full save, inventory-only,
  hotbar-only) goes to a temp file, gets a `CHECKSUM=` line (SHA2-256 over the file content),
  then swaps in via rename, keeping the previous good copy as `.chr.bak`. A crash can no longer
  truncate a live character file. Quest (`.qst`) and friends (`.fri`) files use the same
  temp-file + rename swap (no checksum).
- **The loader refuses damaged saves (`sv_saveload.qc`)** — a save missing its `[CHARACTER]` /
  `[STATS]` / `[SECURITY]` sections or its login name, or with a mismatched checksum, falls back
  to the `.bak` and refuses the login if that fails too. This closes the hole where a truncated
  save fell into the "new character" branch and let anyone set a new password for the character.
  Legacy saves without a checksum line are still accepted (their sections are still required).
- **Loaded stats are validated (`sv_saveload.qc`, `Save_ValidatePlayer`)** — level >= 1,
  health 1..max_health, mana 0..max_mana, gold/exp/skillpoints >= 0, `exp_next` > 0 (recomputed
  from level if not), attack_speed > 0, attack_type 0..4, all skills and armour values >= 0,
  tool durability 0..100. Inventory lines with qty <= 0 or an item with no item file are skipped
  ("Debug ..." cheat items are exempt); spells that aren't Thorn / Light Heal / Levitate are skipped.
- **Map-transfer parms are advisory (`sv_player.qc`, `SetCheckParms`)** — each parm is only
  applied if in range, otherwise the value loaded from the save stands. `Save_ValidatePlayer`
  runs once more after the parms, so no parm can leave the player in a state the loader would
  have rejected. Dying also clears a charged spell now.
- **Charged-spell mana (`sv_magic.qc`, `Player_CastMagic`)** — Light Heal and Levitate re-check
  mana at fire time (the cast-start check was 3 / 6 seconds ago); a cast without enough mana
  fizzles and costs nothing, and mana is clamped at 0. A cast that outlived its caster fizzles
  instead of firing from a corpse. Thorn is unchanged (check, cast and deduct happen in one call).
- **Level-up loop (`sv_expsys.qc`, `Player_CheckLevelUp`)** — at most 5 levels per call, and the
  sound / event log / particles / NPC marker scan run once for the final level instead of once
  per level. Leftover XP stays as overflow and levels on the next XP gain, so no XP is lost.
- **Arrows (`sv_combat.qc`, `arrow_touch`)** — the damage section's block subtraction now only
  runs when the block handler didn't already apply it (`if (!blocked)`). The already-staggered,
  out-of-stamina case still gets its block reduction from that second check.
- **Guild / guild-bank races (`sv_social.qc`, `sv_guildbank.qc`)** — both files are written
  atomically (temp file + rename) and carry a `REV=` line. The save re-reads the revision just
  before the swap and refuses instead of silently overwriting another node's change; bank
  actions already refund the player and say to retry on a failed save. `Guild_Commit` only
  broadcasts / refreshes on success (on failure it reloads the true state). The two silent
  level bookkeeping saves now broadcast `tr_gsync` on success. `GBank_Wipe` reads the current
  revision first, so an in-flight deposit fails its check and refunds instead of resurrecting
  items into a deleted guild's bank. Residual limit, noted in the code: two nodes can still
  both pass the check in the same instant and the last rename wins, but the window is
  microseconds instead of a whole action. A real lock file is not buildable with this file API
  (no exclusive create, no mtime).

## Behaviour notes / things to test

- Existing saves have no `CHECKSUM=` line and load as before; they gain one on their next save.
- A save whose live file is damaged but whose `.bak` is good logs "Character save was damaged,
  restored from backup" on the server console and loads the backup.
- A failed guild action now shows the true guild state after a refresh instead of the assumed one;
  the player just retries the action.
- Level-ups from a huge XP gain now cap at 5 levels per XP event; the rest come with the next
  XP gain. Normal play (one level at a time) is unchanged.
- Block against arrows now subtracts `blockvalue` once instead of twice; melee and cleave paths
  were already correct and are untouched.

## Compile fix — 2026-12-08

The first push did not compile: `SaveFile_ChecksumDigest` / `SaveFile_VerifyChecksum`
used `save_lines[]` / `save_line_count` before they were defined (QuakeC needs globals
defined before use). The four checksum/integrity functions were moved to after the
`FILE PARSER` section in `sv_saveload.qc`; nothing else changed. Recompile after pulling.
