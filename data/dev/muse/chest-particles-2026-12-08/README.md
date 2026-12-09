# Chest particles removed (2026-12-08)

Dropping several chests tanked the framerate. The cause was the chest particle effect,
not the chest itself.

## Cause

`data/haze.cfg` attached a continuous gold-sparkle effect to the chest model:

```
r_effect "models/chest.glb" chest 0
```

The `chest` effect (`r_part chest`, haze.cfg) spawns **100-200 gold sparkle particles per
emission** (die 0.2-0.6 s, so they have to be respawned constantly to stay visible), plus
a small light (`r_part +chest`, radius 50). Every chest on screen — dropped items
(`CSEv_DropItem_s` in `sv_inventory.qc` spawns `models/chest.glb`) and monster loot chests
(`Spawn_LootChest` in `sv_enemy.qc`) — ran that emitter. Ten chests meant 1000-2000 extra
particles a frame, which is what killed the framerate.

The chest entity itself has no particle code: `itemchest_think` (`sv_inventory.qc`) only
sets the touch function and the 30-second expiry, and no server code calls
`particleeffectnum("chest")`. The effect came purely from the `r_effect` line.

## Fix

One line deleted from `data/haze.cfg`:

```
r_effect "models/chest.glb" chest 0
```

Chests now render as just the model (still rotating, still openable/lootable/pickable-up).
Nothing else about chests changed.

## Deliberately left alone

- The `r_part chest` effect definition and its `+chest` light stay in `haze.cfg`: the same
  effect is still attached to two other models, `models/lumberbundle.glb` and
  `models/ore_copper.glb` (lines 16-17). Those are not chests, so they keep their sparkle.
  If they ever cause the same problem, delete those two `r_effect` lines as well — and
  only then can the `r_part chest` / `r_part +chest` blocks be deleted too.
- No code change: nothing in `sv_inventory.qc` / `sv_enemy.qc` needed touching.

## Files

- `data/haze.cfg` — one line removed.
- Backup copy + `chest-particles.patch` in this folder.

## Verification (2026-12-08)

- Diff is exactly the one line; braces 260/260, parens 26/26; file is valid UTF-8
  (82,997 bytes — the bad 0x90 byte from the ore batch is long gone).
- Confirmed no code references the `chest` particle effect, and the two remaining
  `r_effect ... chest` lines (lumberbundle, ore_copper) are untouched.
- No compile involved (`haze.cfg` is data, read by the engine at startup). Not run in-game.

## Push

Data-only: pull, restart the game, no `.dat` rebuild needed.

## Test steps (in game)

1. Drop 10+ items: the chests sit there with no gold sparkles, and the framerate stays up.
2. Kill a monster that drops a loot chest: it opens and loots as before, no sparkles.
3. Lumber bundles and copper ore nodes still sparkle (unchanged).
