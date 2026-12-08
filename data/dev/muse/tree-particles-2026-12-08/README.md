# Tree-fall particle optimization (2026-12-08)

Same idea as the ore-destruction optimization, for when a tree is chopped down.
The server fires one `pointparticles(PART_TREEFALL, ...)` (`sv_job_wood.qc`,
`tree_remove`). The `treefall` effect in `data/haze.cfg` is:

- dust: 50 huge smoke sprites, 3–4s
- little floaty bits: 50–100 sprites, 3–5s
- falling branches: 3–5 `models/wood_stick_07.glb` models, 5s, with `shadow`
  and a `tree_trail` dust trail
- falling wood chips: **200–300 `models/woodchip.glb` models**, 5s
- falling leaves: 50–100 sprites, 5s

The wood chips are the cost: 200–300 model draw calls in one burst, each
living 5 seconds. (There is no dynamic light in this effect, unlike `oredie`,
so there was no light to fix.)

## What changed (data/haze.cfg, 3 numbers/flags)

- Wood chips: `count 200 300` -> `100 150`. Half the model draw calls. The
  chip cloud is dense and saturated, so ~125 chips still reads as a full
  burst — the eye cannot count them in a 5-second explosion. If it looks
  thin, bump the count back up; it is one number.
- Branches: dropped `shadow` from the `wood_stick_07.glb` model line. Model
  particles do not cast shadows by default (FTE `p_script.c`: `RF_NOSHADOW`
  is the default, `shadow` clears it); 3–5 tiny branches (scalemax 0.1) do
  not need to cast them.
- `tree_trail` dust: `step 10` -> `step 20`. The branches fall a long way
  (gravity 400, 5s, `cliptype none` — they fall through the ground), so the
  trail was spawning dust puffs along a long path, much of it out of sight.
  Halves the trail puffs; the visible streak while the branches are above
  ground is still there.

Deliberately NOT touched: the 50 dust sprites, the floaty bits, and the
leaves — the visible aftermath cloud. `flurry` on those blocks is only a
periodic random velocity wobble (FTE `p_script.c`: a `flurrytime` timer every
~0.1–0.4s adds `crandom() * flurry` to horizontal velocity), not extra
particles, so there was no hidden multiplier to fix there.

The per-swing hit effect (`treehit`, 20–30 wood-chip models per axe swing)
was left alone — it is spread over the chopping session, not a single-frame
spike like the fall. Say so if that one should be trimmed too.

## Testing

No recompile — `haze.cfg` is engine data, read at startup. Pull, restart the
game, chop a tree down. It should look the same: same dust cloud, same
shower of wood chips, same few branches tumbling with a dust trail, same
leaves. If the chip burst looks thinner than before, it is the count — say
so and it goes back up.
