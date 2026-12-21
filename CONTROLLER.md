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
| **Hold LT** + Back / View | Chat box with the on-screen keyboard |

In menus the D-pad moves the focus, A confirms and B goes back.

## On-screen keyboard

A on a text field opens the shared on-screen keyboard, so a controller alone can type everywhere:
chat, login and character create / delete, Social fields, guild bank tab names and amounts, the personal
bank amount, and the server address / port in the server menu. While it is open it is modal:

| | |
|---|---|
| D-pad / left stick | Move between keys |
| A | Type the selected key / activate the action key |
| X | Backspace |
| Y | Space |
| LB / RB | Previous / next layout (abc / ABC / 123 symbols) |
| Start | Done - closes and submits the field where it has a submit action |
| B / physical Escape / mouse1 | Cancel - closes without submitting (chat closes too) |

While it is open the sticks don't move or look. A physical keyboard still works alongside it. The
on-screen keyboard lives in `data/dev/src/sui_keyboard.qc` and is compiled into both `csprogs.dat` and
`menu.dat`, right after `sui_sys.qc`.

Chat opens with **LT + Back**; the keyboard is up straight away, Done sends the line, and a command
like `/g` keeps the box open (A or Start opens the keyboard again). B or Back closes the box.

## Function keys

F1-F12 are reserved: `data/default.cfg` no longer binds them (F1 help and F12 screenshot are gone),
old configs are unbound at startup (`DefaultBinds_Migrate` in `cl_main.qc`), and the input hooks swallow
them everywhere outside the terrain editor. F9 still works in developer mode as the editor playtest
return.

## Where things live

- `data/tremor-gamepad.cfg` - stick setup and button binds (rebind with `bind gp_a "..."` etc.).
- `data/dev/src/client/cl_gamepad.qc` - what a config can't do: the LT layer (including LT + Back chat),
  keeping pad buttons away from the world binds while a menu is open, and right-stick rules (lock-on,
  bonfire, camera orbit).
- `data/dev/src/sui_keyboard.qc` - the shared on-screen keyboard used by SUI text fields and the chat
  box (compiled into both `csprogs.dat` and `menu.dat`).
- `data/default.cfg` - XInput was switched off here; it is on now. F1-F12 are unbound.

After changing any `.qc`, recompile `csprogs.dat` from `data/dev/src/cl_progs.src` (and `menu.dat` from
`data/dev/src/m_progs.src` when the shared SUI / keyboard files or menus changed) as usual.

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
