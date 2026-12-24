# func_bob — bobbing brush geometry

Brush entity that gently bobs back and forth on a smooth sine, progs_dump
style (adapted from Arcane Dimensions). Implemented in
`data/dev/src/server/sv_funcs.qc`. It is a `MOVETYPE_PUSH` pusher, so a
player standing on it is carried up and down. It never deals crush
damage: a body blocking it just stalls it until the sine reverses.

Works in three places:

- **Dungeon / standalone maps** — a normal brush entity in the `.map`.
- **Overworld buildings** — a brush entity inside a `set_prop` BSP
  (town, mill, vista…); its bob direction rotates with the building.
- **Model key** — `"model" "bsps/<name>.bsp"` bobs a whole BSP prop.

## Map keys (progs_dump compatible)

| Key | Default | Meaning |
|---|---|---|
| `angle` | `-1` (up) | Direction of travel. `-1` up, `-2` down, `360` east (+x), any other value is a yaw in degrees for horizontal travel. Use `360`, not `0`, for east — absent/`0` means up/down. |
| `height` | `4` | Peak displacement from the placed position, in units. Total travel is `2 * height`. |
| `count` | `2` (min `1`) | Seconds for one full back-and-forth cycle. |
| `delay` | `0` | Starting delay in seconds before motion begins. `-1` = random phase, to desync neighbours. |
| `waitmin` | — | Speed-up scale (progs_dump default `1`). |
| `waitmin2` | `0.75` | Slow-down scale. When `waitmin` is set, `waitmin2/waitmin` shapes the sine: below 1 dwells near the extremes, above 1 dwells near the centre. Unset `waitmin` = pure sine. |
| `spawnflags 4` | — | NONSOLID: decor only, carries nobody. |

## Tremor extras

| Key | Meaning |
|---|---|
| `speed` | Alias for `count` (cycle period in seconds), used only when `count` is not set. |
| `phase` | Starting point in the cycle, `0..1`: `0` placed position moving toward `+height`, `0.25` peak, `0.5` placed moving back, `0.75` trough. Give neighbouring bobbers different phases to ripple them. |
| `axis` | `"x"`, `"y"` or `"z"` travel axis; overrides `angle`. |
| `start_off 1` / `spawnflags 1` | Start stopped. Trigger it via `targetname` to toggle on/off; toggling resumes the cycle where it froze. |

## Examples

Floating platform, ±32u, 4-second cycle (stand on it — it carries you):

```
{
"classname" "func_bob"
"angle" "-1"
"height" "32"
"count" "4"
// brushes here
}
```

Gentle decor plank on water, desynced from its neighbours:

```
{
"classname" "func_bob"
"height" "4"
"count" "3"
"delay" "-1"
"spawnflags" "4"
}
```

Horizontal shuttle, ±64u east-west, starts at the east extreme:

```
{
"classname" "func_bob"
"angle" "360"
"height" "64"
"count" "6"
"phase" "0.25"
}
```

Rippling row of stepping stones: same keys, `phase` `0`, `0.125`,
`0.25`, … on each stone.

## Editor

The CSAddon palette has **func_bob (brush platform)** (template 32).
Like `set_prop` it is a local map-list insert + export only — brush
geometry lives in the `.map`, so it cannot be placed live on the
overworld. Insert it, export, then give the entity its brushes in
TrenchBroom. `height`/`count`/`phase`/`waitmin`/`waitmin2`/`start_off`
are recognised numeric keys in the inspector.

## Notes

- Leave clearance of at least `height` on both sides of the travel
  axis, or the brush will stall against geometry each cycle (harmless,
  but it will not reach its peak).
- A rider is carried by pusher physics; very fast cycles (short
  `count`, large `height`) can still throw a rider off at the peak —
  that is the sine's real velocity, keep `height * 2π / count` modest
  for platforms meant to be stood on.
- Rebuild `qwprogs` after pulling; no client rebuild needed for the
  entity itself (the palette entry needs `csprogs`).
