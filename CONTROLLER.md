# Controller support

Xbox / XInput controllers work out of the box. Plug one in, start the game and **press any button once**
(FTE only activates a pad when it sees input).

| | |
|---|---|
| Left stick | Move (8-way, same as WASD) |
| Right stick | Turn / look |
| RT | Attack |
| LB / RB | Lock on / off, next target |
| A | Jump / dodge |
| B | Block (hold) |
| X | Use / interact |
| Y | Cast |
| D-pad | Hotbar 1 (up) 2 (right) 3 (down) 4 (left) |
| L3 (left stick click) | Crouch |
| R3 (right stick click) | Camera: tap = first/third person, hold + right stick = orbit |
| Start | Menu |
| Back / View | Cursor mode on / off |
| **Hold LT** + D-pad | Hotbar 5 (up) 6 (right) 7 (down) 8 (left) |
| **Hold LT** + LB / RB | Hotbar 9 / 10 |
| **Hold LT** + A / B / X / Y | Inventory / Character / Magic / Quest log |
| **Hold LT** + Start | Social |

In menus the D-pad moves the focus, A confirms and B goes back. Chat, the login screen and text fields still
need a keyboard.

## Where things live

- `data/tremor-gamepad.cfg` - stick setup and button binds (rebind with `bind gp_a "..."` etc.).
- `data/dev/src/client/cl_gamepad.qc` - what a config can't do: the LT layer, keeping pad buttons away from the
  world binds while a menu is open, and right-stick rules (lock-on, bonfire, camera orbit).
- `data/default.cfg` - XInput was switched off here; it is on now.

After changing any `.qc`, recompile `csprogs.dat` from `data/dev/src/cl_progs.src` as usual.

## Why the left stick is digital

Jump and dodge choose their direction from the `+forward / +back / +moveleft / +moveright` key binds
(`button_up` etc. in `cl_main.qc`). An analog stick never sets those, so every jump would be a step dodge.
The left stick is therefore mapped to those four binds through the engine's `gp_lthumb_*` keys and its analog
axes are blanked. If you want analog walking you'd have to feed the stick into `button_*` from
`CSQC_InputEvent` (`IE_JOYAXIS`, axes 0 and 1) as well.

## Gotchas

- `in_skipplayerone` defaults to 1, which gives the first pad to splitscreen player **2**. The cfg sets it to 0.
  It isn't saved, so it has to be set every launch.
- The legacy `joystick` cvar stays 0; with `in_xinput 1` a pad would show up twice.
- PlayStation / generic pads go through a different path and are not covered here.
