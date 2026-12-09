# Renown (remort, Tribes RPG) (2026-12-08)

A level-100 player can start over stronger: level and all point-bought skills
return to 0, the Renown count goes up by 1, and every skill point spent from then
on is worth 1 + 0.1 per Renown (1.1 at Renown 1, 1.5 at Renown 5, 2.0 at Renown 10).

## How it works

- The **Renown** button is at the bottom of the skills panel on the character
  screen (`show_character`). It only appears at level 100, like the "+" buttons,
  which only appear when they can be used.
- Clicking it opens a confirm dialog: level and skills return to 0, job skills
  are kept, Renown becomes N, each point is then worth 1 + 0.1*N, and it can't be
  undone. **Confirm** sends the renown to the server; **Cancel** closes the box.
  Closing the character screen also clears the dialog, so it doesn't reopen.
- **Renown** shows in the player stats (the shared Character / Magic / Inventory
  header, under Skill Points): `Renown: 0 (Level 100 to Renown)` before it
  unlocks, `Renown: 1 (1.1 per skill point)` after.

## What resets, and what doesn't

Reset (a fresh start, matching a new character in `sv_player.qc`):

- level 1, exp 0, exp_next 100, exp_oldnext 0
- 25 skill points (the same as a new character — so the renown is immediately
  usable, and banked points from before the renown do NOT survive: banking
  points, renowning, and dumping them all with the bonus would defeat the reset)
- max health 100, health 100, max mana 25, mana 25, stamina 100
- all 18 point-bought skills to 0: Unarmed, Slash, Pierce, Bash, Stealth,
  Backstab, Offensive / Defensive / Neutral Magic, Endurance, Spell Resist,
  Archery, Health / Mana Regen, Haggle, Climb, Swim, Acrobatics

Kept:

- job skills (Mining, Woodcutting, Fishing) — they grow +0.1 per action, not
  from skill points, and they're kept
- gear, gold, spells, quests, guild, marriage, friends
- the Renown count itself (it only ever goes up)

The reset is saved immediately (a full save, `CSEv_Player_SaveChar(p, 0)`), so it
survives a crash or a logout right after it. The player gets the level-up sound
and particles, an event-log line, and the quest markers are re-sent (level-locked
quests hide their "!" again at level 1).

## The +0.1 bonus

In `CSEv_User_AddSkillPoint_f` (sv_expsys.qc) a point now gives
`1 + 0.1 * self.renown` instead of 1. Skills are floats, like the job skills
(+0.1 per action), so the fraction shows in the skill list and feeds the combat
formulas. The level-based cap (`level * 10 + 10`, plus the per-skill hard caps)
is unchanged: the bonus only helps you reach it faster, and a point spent just
below the cap can land a little past it (up to `cap + 1 + 0.1*renown`). That
overshoot is the bonus working, and `Save_SkillCap` leaves that headroom so a
load doesn't trim a legitimate skill back — the headroom is ~1-2 points against
caps in the hundreds, so the anti-tamper bound is barely weakened.

The Renown count travels as a new stat, `STAT_RENOWN` 134 (`clientstat` in
sv_main.qc, read with `getstatf` in cl_hud.qc). A new client reading it from an
old server gets 0, and an old client ignores the extra stat, so this is NOT a
protocol change like the admin ESF_SOCIAL payload was. Still, rebuild both
`qwprogs.dat` and `csprogs.dat` from the same commit: the server and the client
both changed.

## Files

- `data/dev/src/server/sv_defs.qc` — `.float renown` (player stats).
- `data/dev/src/enums.qc` — `STAT_RENOWN` 134, `RENOWN_MIN_LEVEL` 100 (shared,
  so the server and the client agree on the threshold).
- `data/dev/src/server/sv_main.qc` — `clientstat(STAT_RENOWN, EV_FLOAT, renown)`.
- `data/dev/src/server/sv_customdefs.qc` — forward declaration for
  `CSEv_Player_SaveChar` (sv_expsys.qc is compiled before sv_saveload.qc).
- `data/dev/src/server/sv_expsys.qc` — the +0.1 bonus in
  `CSEv_User_AddSkillPoint_f`, `Renown_Do` and the `CSEv_User_Renown` event.
- `data/dev/src/server/sv_saveload.qc` — `RENOWN=` save key (STATS section),
  load with default 0, clamp to `SAVE_MAX_RENOWN` 100, `Save_SkillCap` renown
  headroom.
- `data/dev/src/client/cl_hud.qc` — Renown line in `UI_DrawPlayerSummary`, the
  Renown button and the confirm dialog in `User_SkillsScreen`.
- Backup copies + `renown.patch` in this folder.

## Verification (2026-12-08)

- Full diff reviewed. Every changed file balanced; the two known pre-existing
  imbalances are preserved exactly (`sv_defs.qc` parens −3, `sv_saveload.qc`
  brackets +3).
- Compiled with the Linux fteqcc build against a pristine-`7f4774f0` baseline,
  scratch copies: server exit 0, menu exit 0, client exit 1 with the same 2
  pre-existing errors in both. All three compile logs byte-identical to baseline.
- One real bug caught by that compile: the `LINE` macro is two statements, so
  using it as the body of an `if` without braces left the `else` with no `if`
  (`cl_hud.qc:2579: error: Unknown value "else"`). Fixed with braces and
  re-verified (the second compile is the clean one above).
- The dialog lines were reworded and split after measuring: at
  `MENU_TEXT_SMALL` (8x8) a 320-wide box fits ~37 characters per line, and the
  first draft's lines (51-58 chars) would have run past the box. Every line is
  now at most 30 characters (240 units in a 300-unit inner width).
- The renown math was simulated in Python: exp_next(1)=115, exp_next(100)=
  1,150,000, total XP to 100 = 37,760,250 (matches the `SAVE_MAX_*` comments);
  per-point value 1.1 / 1.5 / 2.0 at Renown 1 / 5 / 10; the cap overshoot is
  always inside the load-clamp headroom.
- Not run in-game. In particular the button position (bottom of the skills
  panel, UI(258)) and the dialog layout need an in-game look.

## Push

Pull, rebuild **both** `qwprogs.dat` and `csprogs.dat` from the same commit.
Old saves load with Renown 0 (the key defaults to 0), so nobody needs a wipe.

## Test (in game)

1. On a level-99 character the character screen shows `Renown: 0 (Level 100 to
   Renown)` and no Renown button.
2. On a level-100 character the Renown button appears at the bottom of the
   skills panel. Click it: the warning pops up with the right numbers (Renown
   becomes 1, each point worth 1.1). Cancel closes it and nothing changes.
3. Confirm: the level drops to 1, all 18 skills read 0, Mining / Woodcutting /
   Fishing are unchanged, skill points read 25, health 100, mana 25, and the
   stats line reads `Renown: 1 (1.1 per skill point)`. Gear, gold, spells,
   quests, guild and marriage are untouched. Log out and back in: it all sticks.
4. Spend a skill point at a bonfire: the skill goes up by 1.1, not 1.
5. Renown a second time (after re-levelling to 100): each point is worth 1.2.
