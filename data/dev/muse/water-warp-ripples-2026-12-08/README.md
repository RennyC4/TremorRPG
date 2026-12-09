# Water: fix the warping, add rain ripples on High (2026-12-08)

Two things Jeremy asked for: the water shader warped at random times, and on the
highest water setting it should show ripples when it rains.

## 1. The warping — cause and fix

The shader scrolled its wave normal maps with `fract(e_time * speed)`, where
`speed = 1.0 + rough * 0.8` rose with the rain. Changing a time multiplier while
running makes the whole pattern jump — and the jump grows with uptime, because
`e_time` is in the thousands after an hour. Worked out on paper: one hour in, while
the rain fades in over 20 s, the phase jumps **1.56 full tiles per frame** — the
water spins. That's the warping, and it happens exactly when the weather changes
(rain starting/stopping), which is why it looked random. The wind code already knew
this: `cl_wind.qc` says `tremor_wind_speed` "is deliberately never changed here:
the shader multiplies the time by it, so changing it while running would make every
leaf jump". The water did exactly what the wind code avoids.

The fix, same principle as the wind: accumulate the phase on the client instead of
multiplying the time in the shader.

- `cl_water.qc` (`Water_Update`, every frame): two new phases,
  `tremor_water_phase` (wave scroll, advances at `1 + rough*0.8` per second) and
  `tremor_water_foamphase` (foam lines, advances at `0.28 + 0.14*rough` per second).
  A speed change now only changes how fast the phase advances, never where it is.
  The wave phase wraps at 1000, which is invisible because 1000 times every scroll
  rate the shader uses (0.011, 0.007, -0.016, 0.021, 0.027, -0.019) is a whole
  number of cycles. Both phases advance even with `tremor_water_auto 0`, so a
  hand-tuner's waves keep moving (the rate then comes from the `tremor_water_rough`
  cvar they set). They are written every frame, not through the 10 Hz throttle the
  lighting cvars use — the shader needs them at frame rate.
- `tremor_water.glsl`: the three wave layers now scroll with
  `fract(cvar_tremor_water_phase * rate)`, and the foam lines with
  `fract(shoredist/30 + cvar_tremor_water_foamphase + ...)`. `e_time` is still used,
  but only at fixed rates (foam noise drift, the surge sine, the ripples below),
  where it can't jump anything.

The waves still move faster in rain, exactly as before — they just don't teleport
while doing it. Nothing about the look, the lighting, or the foam changed.

## 2. Rain ripples on High

New in `tremor_water.glsl`, inside the `#if r_tremor_water_detail > 1` block (High
only), after the third wave layer: expanding rings where raindrops hit.

- One drop per grid cell (16 units), one per 1.5 s cycle, each cell dropping at its
  own phase so the rings aren't in lockstep; the drop lands somewhere new in the
  cell each cycle. A ring expands to 14 units over its life, a couple of
  oscillations around the front, fading to nothing by the end of its life so the
  next cycle's drop landing elsewhere never pops in.
- The fragment checks its own cell and the eight around it (unrolled — this shader
  uses no `for` loops anywhere). A drop two cells away is at least 16 units off and
  a ring reaches 14 plus a ~2 unit band, so the 3x3 neighbourhood is enough.
- Density was checked by simulation (same hash/ring math, in Python): about **0.9
  rings visible per point** at any moment, so the surface reads as rippled without
  turning into a solid mess. The first version (24-unit cells) simulated at only
  0.2 and was thickened to 16-unit cells for this reason.
- The timing is a pure function of `e_time` at fixed rates, so the rain starting
  or stopping never jumps the pattern — `rough` (the rain amount) only scales how
  strong the rings are, and they fade out with distance (same 200–1400 unit range
  as the fine wave layer). The block is skipped entirely when it's dry
  (`rough <= 0.01`), so High costs nothing extra in clear weather.
- The rings perturb the same `slope` the wave layers do, so they show up in the
  reflection, the fresnel, and the sun highlight, and they flip correctly when the
  camera is under water. They apply to the terrain plane and the BSP waters alike
  (same program, shared code path).

Note: raindrop ripple *particles* already exist (`tremor_rain_ripple`, spawned by
`cl_weather.qc` on water cells). These shader ripples are in addition, on the
surface itself, on High only.

## Files

- `data/dev/src/client/cl_water.qc` — phase accumulation + two new cvar registrations.
- `data/glsl/tremor_water.glsl` — phase cvars, wave/foam scroll off the phases,
  `water_hash` hoisted out of the HQ_SHORE block so the ripples can use it, new
  `water_ripple_cell` helper + the ripple block in main().
- Backup copies + `water-warp-ripples.patch` in this folder.

## Verification (2026-12-08)

- Full diff reviewed. `cl_water.qc` balanced; `tremor_water.glsl` balanced
  (braces 14/14, parens 267/267), no duplicate `water_hash`, no leftover `speed`
  or `t * speed`, no variable shadowing (the foam phase is `fph`, distinct from
  the wave phase `ph`).
- The warping math was verified numerically: the old code jumps 1.56 tiles/frame
  an hour in during a rain fade-in (1872 cycles over the 20 s fade); the new
  phases advance continuously, and the 1000 wrap is exact for every scroll rate.
- The ripple density was verified by simulating the same hash/ring math in Python
  (0.9 rings visible per point; the first 24-unit-cell version simulated at 0.2
  and was thickened).
- Compiled with the Linux fteqcc build against a pristine-`f4a43825` baseline,
  scratch copies: server exit 0, menu exit 0, client exit 1 with the same 2
  pre-existing errors in both; all three compile logs byte-identical baseline vs
  merged.
- The GLSL itself could **not** be compiled offline: no GLSL validator on this
  machine, and FTE's shader preprocessor (`!!ver`, `!!cvarf`, `r_tremor_water_detail`,
  `s_normalmap` etc.) is engine-specific. The shader change is reviewed and
  simulated, not compiled — it needs an in-game check. If the engine reports a
  shader error, the water will fall back to its previous look; the game still runs.
- Not run in-game.

## Push

Client code + a shader (data) file: pull, rebuild `csprogs.dat` only, restart the
game (the shader is read at runtime).

## Test (in game)

1. Set Water Detail to High. Wait for rain (or force it: `sv_weather_force 0.65`
   on the server). The water near the camera should show small expanding rings
   that fade in with the rain and vanish when it stops.
2. Watch the water through a whole rain shower starting and stopping (or force
   `sv_weather_force 0` then `0.65` then `0`): the wave pattern should keep
   flowing without any jump or spin, at any point in a long session.
3. Check Low/Medium water still look as before (no ripples, waves unchanged), and
   that `tremor_water_auto 0` + a hand-set `tremor_water_rough` still animates the
   waves.
