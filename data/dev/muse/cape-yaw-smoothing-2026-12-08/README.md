# Cape positioning: smooth the yaw (2026-12-08)

Jeremy reported the cape was somewhat jittery with player movement, while the cape
physics themselves looked fine, and guessed it needed player origin smoothing or
something. It turned out the origin was already smoothed — the yaw wasn't.

## What was actually wrong

Other players' origins are interpolated in `Player_PreDraw` (`cl_player.qc`): the
client eases between the last two network snapshots over each 50 ms server interval
(`SERVER_FRAME_INTERVAL = 0.05`), plus a little velocity extrapolation. But the yaw
(`angles_y`) was never interpolated at all — the entity parse (`CSQC_Ent_Update`,
`cl_main.qc`) wrote it straight from the network, so it jumped in 20 Hz steps.

The cape's collar is pinned to the chest bones (Neck / Spine2 / shoulders, read live
from the skeleton in `Cloth_CapeFrame`), so every yaw step swung the whole cape: a
player turning at 90 degrees a second jumps 4.5 degrees per update — about 2 cm at
the shoulders and 8 cm at the hem, 20 times a second. The player model mostly hides
it (the turn-in-place system smooths the legs, and the chest is a small target), but
the cape is a metre-long lever hanging off those same bones, so it shuddered. The
hang direction was already smoothed (`CAPE_HANG_SMOOTH`, 0.3 s in `cl_cloth.qc`) — the
collar positions weren't.

Monsters and allies don't have this problem: they go through the generic
`entity_interpolate` (`cl_defs.qc`), which interpolates origin AND angles with
`LerpAngle`. Players are the odd ones out — they use their own manual origin
interpolation in `Player_PreDraw` and never touched the angles.

## Changes (2 files)

**`data/dev/src/client/cl_player.qc`** — `Player_PreDraw`, other-players branch:
the yaw is now interpolated with the same factor as the origin, from the history
the entity parse already keeps (`prev_angles` / `last_angles`, via
`entity_state_update`):

```
self.angles_y = LerpAngle(self.prev_angles_y, self.last_angles_y, flInterpFactor);
```

When no update has arrived for over two server intervals, the yaw snaps to
`last_angles_y`, exactly like the origin snaps to `last_origin`. `LerpAngle` takes
the shortest way round the -180/180 seam, so a player turning through north doesn't
spin the cape backwards.

**`data/dev/src/client/cl_main.qc`** — `CSQC_Ent_Update`, player branch: the
pre-delta restore now also restores the angles (`self.angles = self.last_angles`),
mirroring what the monster branch already does. Without it, an origin-only update
would store the half-interpolated yaw as the new `last_angles` in
`entity_state_update`, and the interpolation would chase a moving target. The
comment above the restore already states this rationale for origin/velocity; angles
were the same bug.

## What this does and doesn't change

- Other players' capes now turn smoothly with their bodies, and their models turn
  smoothly too (same lag as the origin already had: up to one 50 ms server interval,
  no more).
- The local player is untouched: `Player_PreDraw` still faces the view yaw every
  frame, and the parse restore is overwritten by it immediately.
- Monsters, allies, the hood (rigid, follows the head bone), the cape simulation
  itself (Verlet, constraints, wind, `CAPE_HANG_SMOOTH`), and the collar's
  within-frame interpolation are all untouched. No protocol or network change.
- The yaw now behaves exactly like the origin already did, including on first sight
  (both start from the stored history the same way).

## Files

- `data/dev/src/client/cl_main.qc` — one line in the player parse restore.
- `data/dev/src/client/cl_player.qc` — yaw interpolation in `Player_PreDraw`.
- Backup copies + `cape-yaw-smoothing.patch` in this folder.

## Verification (2026-12-08)

- Diff is exactly the two changes above (+ comments). Balance paired (the new
  comment's parentheses add 5 `(` and 5 `)`).
- Compiled with the Linux fteqcc build against a pristine-`067f7c6d` baseline,
  scratch copies: server exit 0, menu exit 0, client exit 1 with the same 2
  pre-existing errors in both; all three compile logs byte-identical baseline vs
  merged.
- Not run in-game. Test: watch another player run and turn (especially a sharp
  turn while running) — the cape should follow without shuddering; also check the
  model still turns with the player and the legs still shuffle when standing and
  turning.

## Push

Client-only: pull, rebuild `csprogs.dat` only.
