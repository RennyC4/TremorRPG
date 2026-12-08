# Crouch camera smoothing — 2026-12-08

## Problem
Crouching / standing up snapped the camera 24 units in one frame, in 1st and 3rd
person. The server sets `view_ofs` to 48 standing / 24 crouched (`sv_player.qc`),
and `STAT_VIEWHEIGHT` carries that to the client, where `CSQC_UpdateView` put it
straight into `VF_ORIGIN`.

## Fix (client only, `cl_main.qc`)
`LocalPlayer_ViewHeightSmooth()` eases a smoothed eye height toward
`STAT_VIEWHEIGHT` with the same exponential easing as the existing step smoothing
(half-life 0.06 s, so it settles in ~0.3 s), and `VF_ORIGIN` uses the smoothed
value. 1st person uses it directly; 3rd person (`Camera_Third`) and the idle
orbit build on `VF_ORIGIN`, so they smooth too. Only the camera is smoothed —
the player model and hitbox still change instantly.

Edge cases: snaps to the target on the first frame with a local player (and waits
for the stat to arrive instead of snapping to 0), and snaps again after a
logout / map transfer, when there is briefly no local player. Death sets
`view_ofs` to 4, but the death camera overrides `VF_ORIGIN` anyway, and the
smoothed height eases back to 48 while it is active.

## Notes
- Client code only: rebuild `csprogs.dat`. No server change, no protocol change.
- Not pushed to GitHub yet.
