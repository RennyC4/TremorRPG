# Backstab fix — 2026-12-08

## What changed
One line in `data/dev/src/server/sv_combat.qc`, in `DoRadiusDamage()`, line 1038:

```diff
- bs_damage += ceil(attacker.skill_pierce * (dmg / 1.5));
+ bs_damage += ceil(attacker.skill_pierce * (howmuch / 1.5));
```

This makes the slash-cleave backstab pierce bonus match the direct-hit path
(`sv_combat.qc:319`), where `howmuch = 0.1`.

## Why
`dmg` is the per-target cleave damage (typically ~20, after distance falloff,
jump and step-dodge multipliers). The intended factor was `0.1`, not `dmg`.
With Pierce 50 and `dmg` 20, the buggy line gave
`ceil(50 * (20 / 1.5)) = 667` bonus damage, instead of `ceil(50 * (0.1 / 1.5)) = 4`.

Caveat: the buggy line was gated by `attack_type == 2`, while
`DoRadiusDamage()` is only called for slash (`attack_type == 1`), so it was
latent/dead code in the live game, not an active one-shot. The fix removes
the landmine for any future caller that lets a pierce weapon cleave.

## Files in this backup
- `sv_combat.qc` — full fixed copy of `data/dev/src/server/sv_combat.qc`
- `backstab-fix.patch` — git diff for the one-line change
- `README.md` — this file

## How to apply / revert
Apply the patch from the repo root:
```
git apply data/dev/muse/backstab-fix-2026-12-08/backstab-fix.patch
```
Or copy `sv_combat.qc` over `data/dev/src/server/sv_combat.qc`.

Revert:
```
git checkout -- data/dev/src/server/sv_combat.qc
```

## Still needed after applying
Recompile with fteqcc (`progs.src`) to regenerate `data/qwprogs.dat` —
the server runs the compiled `.dat`, not the `.qc` source.
