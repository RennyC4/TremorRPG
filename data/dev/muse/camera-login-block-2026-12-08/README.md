# Block the camera toggle on the login screen (2026-12-08)

Jeremy's camera toggle is bound to "r" and his login is RenegadeC, so he
sometimes started in third person after logging in.

## What was actually going on

Tracing the input path showed the "r" keypress on the login screen was already
consumed: `CSQC_InputEvent` (cl_main.qc) sends login-screen input to the UI and
returns TRUE, so the `toggle_camera` bind never runs; `Camera_ToggleMode`
already refused when a menu was open; and the server (`CSEv_CameraToggle_f`,
sv_player.qc) refuses the toggle unless the menu is off. So typing the login
name could not toggle the camera.

The real cause of "sometimes I start in third person" was that the client's
`camera_mode` is a global that is never reset: a player who logged out in
third person came back in third person, because the client kept the mode for
the whole session — while the server starts a fresh character in first person
(`camera_toggle` is FALSE on a new entity), so the two disagreed. It only
happened "sometimes" because it depended on which mode he was in when he
logged out.

## The fix (client-only, cl_camera.qc)

1. **Reset to first person on login.** `CameraOrbit_Update` runs every frame
   (cl_main.qc:495, in the same update as `Player_Screen`, so it runs on the
   login screen too). It now tracks whether the login screen was up last frame
   (`camorbit_was_login`); on the first frame after leaving it, if the client
   was in third person, it sets `camera_mode = FALSE` and sends the
   `CameraToggle` event so the server stays in sync (it accepts it now that
   the menu is off). This matches the server's fresh-character state and stops
   the "I start in third person" surprise.
2. **Belt-and-braces block in `Camera_ToggleMode`.** It now returns early when
   not logged in (`!getstatf(STAT_LOGGEDIN)`). That is a second, independent
   signal from `STAT_MENU`, so even a stale menu stat can't let a toggle
   through on the login screen.

No server change, no protocol change, no save change. Rebuild `csprogs.dat`
only after pulling.

## Files

- `data/dev/src/client/cl_camera.qc` — the two changes above (+29 lines).
- Backup copy + `camera-login-block.patch` in this folder.

## Verification (2026-12-08)

- Full diff reviewed. File balanced.
- Compiled with the Linux fteqcc build against a pristine-`40d6ffb1` baseline,
  scratch copies: server exit 0, menu exit 0, client exit 1 with the same 2
  pre-existing errors in both. All three compile logs byte-identical to baseline.
- Verified `CameraOrbit_Update` runs on the login screen (it shares the update
  function with `Player_Screen`, which draws the login screen), so
  `camorbit_was_login` is set before the transition.
- Not run in-game.

## Test (in game)

1. Go third person, log out, log back in: you spawn in first person.
2. On the login screen, press "r" (and type the login name): the camera does
   not toggle, and you still spawn in first person.
3. In-game, "r" still toggles first / third person, and hold + mouse still
   orbits.
