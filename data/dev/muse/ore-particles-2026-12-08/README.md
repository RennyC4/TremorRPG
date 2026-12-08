# Ore-destruction particle optimization (2026-12-08)

## What was slow

When a mining ore is destroyed, the server fires one `pointparticles(PART_OREDIE, ...)`
(`sv_job_mining.qc`, `ore_remove`). The `oredie` effect in `data/haze.cfg` is a big
one-shot burst, and two of its parts were far more expensive than they look:

1. **The flash light casts shadows.** `r_part oredie // light` had
   `lightshadows 1` with `lightradius 200` — the largest shadow-casting light in
   the whole file (every other one is radius 5–40). A shadow light makes the
   engine render shadow maps for it, for a flash that only lasts 0.5 seconds.
2. **The rock fragments each drag a trail.** The `fragments` block spawns 25–50
   `models/ore_fragment.glb` chunks with `trail=ore_trail`. That trail spawns a
   sparkle every 5 units the fragment travels and a smoke puff every 2 units,
   so one ore death could add hundreds to low-thousands of extra trail
   particles on top of the ~155–250 in the burst itself.

## What changed (data/haze.cfg, 3 numbers)

- `oredie` light: `lightshadows 1` -> `0`. The flash is unchanged — same
  `lighttime 0.5`, `lightradius 200`, `lightrgb 0.8 0.8 0.8`. It just no longer
  renders shadow maps for half a second, which is not something the eye can
  pick out of a bright flash.
- `ore_trail` sparkles: `step 5` -> `step 20`. The sparkle streak behind each
  fragment is still there, ~4x fewer sparkles per fragment.
- `ore_trail` dust/smoke: `step 2` -> `step 10`. Still a smoke trail behind
  each fragment, ~5x fewer puffs.

Deliberately NOT touched, because they are the visible burst: the 30–50 + 50–100
sparks, the 25–50 model fragments themselves, and the 50 big dust sprites.
If the burst still feels heavy, the fragment count is the next lever, but it
would visibly thin the rock chunks.

Note: `ore_trail` is shared with the per-swing hit effect (`orehit_sparks`
fragments, 2–4 small chunks), so mining swings get cheaper too — same subtle
trail change, and the hit fragments themselves are untouched.

## One unrelated byte

`data/haze.cfg` had a single non-UTF-8 byte (0x90, a Quake colour-code glyph)
in the dev-mode echo on line 1, and that one byte blocked the GitHub push
(the snapshot route only takes UTF-8, and the byte cannot be pushed back
byte-for-byte through any of the available routes). It was deleted; the echo
now prints the same message. It was not part of any particle definition. The
original file is recoverable from git history (`git show eb55d17:data/haze.cfg`)
if the byte ever needs to come back.

## Testing

No recompile — `haze.cfg` is engine data, read at startup. Pull, restart the
game, break an ore. It should look the same: same white flash, same orange
sparks, same rock chunks with a sparkle/smoke streak, same lingering dust.
If anything looks thinner than before, it is the trail — say so and the steps
can go back down.
