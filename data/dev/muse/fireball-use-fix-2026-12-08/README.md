# Fireball "Use to learn" fix (2026-12-08)

## The bug Jeremy reported

"I can't 'Use' the Fireball spell to learn it in my magic screen."

## Root cause

The Fireball batch added the spell to the learn path (`sv_inventory.qc`
`CSEv_UseItem_s` -> `Player_UseItem(3, ...)` -> `LearnSpell`) and to the
equip handler (`sv_magic.qc` `CSEv_EquipSpell_s`, power 14-28), but it did
NOT add it to the two hardcoded spell lists in `sv_saveload.qc`. So:

- `Save_IsKnownSpell` returned FALSE for "Spell - Fireball". That function
  is the anti-tamper filter used when a character is LOADED:
  - the SPELLS section loader (line ~2207) skips any spell it does not
    know, so a learned Fireball was silently stripped from the character
    on login / map transfer (and the next save then wrote the stripped
    list, losing it permanently);
  - the hotbar loader (line ~528) drops a hotbar Fireball entry the same way.
- `Save_ValidateSpellEquipped` only knew Thorn / Light Heal / Levitate, so
  if Fireball was the equipped spell it was reset to "None" with power 0/0
  on load.

Net effect: Jeremy could learn Fireball and see it in the magic screen, but
the next login or map transfer wiped it (and the 1000g scroll was already
consumed by the learn). Re-buying and re-learning just repeated the cycle.

## The fix (1 file, server-only)

`data/dev/src/server/sv_saveload.qc` (+13/-1):

- `Save_IsKnownSpell`: added `if (s == "Spell - Fireball") return TRUE;`
  (fixes the SPELLS load filter and the hotbar spell load filter).
- `Save_ValidateSpellEquipped`: added a Fireball branch to the
  learned-check (`Save_HasLearnedSpell("Spell - Fireball")`, else "None")
  and to the power block (`spell_power_min = 14`, `spell_power_max = 28`,
  matching `CSEv_EquipSpell_s`).
- Comment updated: "one of the 3 known spells" -> "one of the 4 known spells".

No client change. The magic screen already lists whatever `spell[]` the
server sends, and the inventory Use button is shown for every item row.

## Why the "Use" click itself may also have done nothing

The learn path in the repo is correct, but it only runs if the SERVER is
built from the Fireball commit. If the server (`qwprogs.dat`) was still
built from before `fc256830`, `CSEv_UseItem_s` has no "Spell - Fireball"
branch and clicking Use silently does nothing. The client rebuild alone is
not enough. After pulling this fix, rebuild BOTH `qwprogs.dat` and
`csprogs.dat` from the same commit (this fix is server-only, but the
Fireball batch changed both sides, so both must be current).

## Recovery for Jeremy's character

If the scroll was consumed and the spell was stripped on a reload, the
character has no Fireball and no scroll. After pulling + rebuilding, buy a
fresh "Spell - Fireball" from Sarzac (1000g) and Use it from the inventory;
this time it will survive logins and map transfers. If the scroll is still
in the inventory (server was never rebuilt), just Use that one after the
rebuild — no new purchase needed.

## Verification

Compiled with the Linux fteqcc build (`~/workspace/tools/fteqcc.bin`)
against a pristine `fc256830` baseline, source-only scratch copies
(`/tmp` is a 512M tmpfs; a full-repo worktree does not fit):

- server exit 0, menu exit 0, client exit 1 (same 2 pre-existing HEAD
  errors: `DrawFloatingText` and `renderscene_helper` have no body);
- all three compile logs byte-identical to baseline.

Not run in game — Jeremy needs to test: buy, Use to learn, equip Fireball,
log out and back in, and confirm the spell is still learned and still
equipped with power 14-28.

## Files

- `fireball-use-fix.patch` — the diff (1 file).
- `DIFFSTAT.txt` — diffstat.
- `data/dev/src/server/sv_saveload.qc` — copy of the fixed file.
- `README.md` — this file.
