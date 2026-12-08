# Orbit camera zoom (2026-12-08)

While the player holds the camera key in orbit mode, the third-person camera
moves 25% closer and 40% lower, smoothly — it glides in when the hold starts
and glides back out when released, never snapping.

## Interpretation

"25% closer" = effective forward distance `thirdcam_dist * 0.75`.
"Down by 40%" = effective height `thirdcam_distz * 0.6`.

At full third person (`thirdcam_dist` 100, `thirdcam_distz` 20) while orbiting,
the camera sits **75 units back and 12 above the eye origin** instead of
100 back / 20 up. The same absolute position results when holding the key
from first person, since holding also pulls the camera out to full third
person distance. If Jeremy meant something else (e.g. 40% of the distance,
or a pitch change), the two constants below are the only numbers to change.

## What changed (1 file, +25/-1)

`data/dev/src/client/cl_camera.qc` only. Client-only change: rebuild
`csprogs.dat` only after pulling. No protocol change, no server changes.

- New constants: `CAMORBIT_ZOOM_DIST 0.75`, `CAMORBIT_ZOOM_HEIGHT 0.6`.
- New globals: `camorbit_zoom` (1 = normal, 0 = fully zoomed) and
  `camorbit_zoom_have`.
- `Camera_Third` eases `camorbit_zoom` toward 0 while `camorbit_active`
  (target 1 when not orbiting) with the same half-life easing as the orbit
  return (`pow(0.5, frametime / CAMORBIT_RETURN_HALFLIFE)`, 0.06 s, so it
  settles in ~0.3 s), snapping to the target within 0.01. The multipliers
  are applied to the values used for `cam_pos` only:
  `thirdcam_dist * dist_mult`, `thirdcam_distz * height_mult`.
- Driven off `camorbit_active` (the orbit view actually showing), not the
  key, so the zoom starts with the orbit, not the press: a hold under
  0.25 s / 2 deg of mouse movement is still a tap (toggle), with no zoom.

## Deliberate non-changes

- `thirdcam_dist` / `thirdcam_distz` and their animation in `cl_main.qc`
  are completely untouched, as are the orbit angles, the hold thresholds,
  the return easing, the tap-to-toggle behaviour, the wall trace, and the
  model-intrusion check.
- `Camera_IdleOrbit` and `Camera_DeathCam` are untouched.

## Notes / gotchas

- A global with an initialiser is a **constant** in fteqcc: the first
  version of this change wrote `float camorbit_zoom = 1;` and the Linux
  compile failed with `werror Q106: Assignment to const`. The factor is
  therefore a plain global starting at 0, initialised to 1 on the first
  `Camera_Third` call via `camorbit_zoom_have` — the same pattern as
  `LocalPlayer_ViewHeightSmooth` (`view_height_have` in `cl_main.qc`).
  Login / map transfer never starts zoomed.
- Player-model intrusion check: in open space the camera is ~75 units
  back while orbiting, well clear of the `< 24` hide-the-model threshold,
  so the player model stays visible. A wall behind the player still pulls
  the camera in via the trace, exactly as before.
- Nothing else reads `thirdcam_dist` / `thirdcam_distz` in a way the
  multipliers could affect: `cl_player.qc` only reads `thirdcam_dist`
  for its `< 30` first-person check, and the globals themselves are
  never modified by this change.

## Verification (2026-12-08)

- Full diff reviewed: only `cl_camera.qc`, no unrelated changes.
- Brace/paren/bracket balance matches HEAD (one extra balanced brace
  pair for the new init block).
- Compiled with the Linux fteqcc build at `~/workspace/tools/fteqcc.bin`
  against a pristine-HEAD baseline and the merged tree (scratch copies,
  repo `.dat` files untouched): server exit 0 (only the pre-existing
  `tick_heal` Q207 warning), menu exit 0 (0 warnings), client exit 1
  with exactly the same 2 pre-existing errors in both (`DrawFloatingText`
  and `renderscene_helper` have no body). All three compile logs are
  byte-identical baseline vs merged after normalising the scratch paths.
- Not run in-game — Jeremy needs to test.

## How to test

1. In third person, hold the camera key (past 0.25 s or move the mouse
   2 deg): the camera should glide closer and lower over ~0.3 s, ending
   noticeably nearer your character. Release: it glides back out.
2. In first person, hold the camera key: the camera pulls out and glides
   to the same closer/lower orbit position. Release: it glides back in.
3. Tap the camera key (quick press): it still toggles first/third person
   with no zoom effect.
4. Hold the key and swing the mouse: orbit angles work exactly as before,
   only the distance/height changed.
5. Stand with your back close to a wall and hold the key: the camera
   still stops at the wall instead of clipping through it.
