# Controller support

Xbox / XInput controllers work out of the box. Plug one in, start the game and **press any button once**
(FTE only activates a controller when it sees input). Settings > Controller has every option, a live view of
both sticks and the button list.

| | |
|---|---|
| Left stick | Move. A light tilt walks, full tilt runs |
| Right stick | Turn / look. **Locked on: flick left / right = next target on that side** |
| RT | Attack |
| LB | Block (hold) |
| RB | Lock on / off |
| A | Jump (stick forward) / dodge (any other direction). Dead: respawn |
| B | Next target |
| X | Use / interact |
| Y | Cast |
| D-pad | Hotbar 1 (up) 2 (right) 3 (down) 4 (left) |
| L3 (left stick click) | Sprint until you stop (or hold, Settings > Controller) |
| R3 (right stick click) | Camera: tap = first/third person, hold + right stick = orbit |
| Start | Menu |
| Back / View | Cursor on / off |
| **Hold LT** + D-pad | Hotbar 5 (up) 6 (right) 7 (down) 8 (left) |
| **Hold LT** + LB / RB | Hotbar 9 / 10 |
| **Hold LT** + A / B / X / Y | Inventory / Character / Magic / Quest log |
| **Hold LT** + L3 | Sneak |
| **Hold LT** + Start | Social |
| **Hold LT** + Back / View | Chat box with the on-screen keyboard |

Holding LT shows this list on screen, and the hotbar lights up slots 5-10.

In menus:

| | |
|---|---|
| D-pad / left stick | Select. Hold to repeat |
| A / B | Confirm / back |
| Right stick | Pointer, for anything the D-pad can't reach. Hold A to drag |
| LT / RT | Scroll up / down (the list under the pointer) |
| LB / RB | Previous / next screen: Character, Inventory, Magic, Quest Log, Social |
| X | Right mouse button: player menu, friend menu, clear a hotbar slot |

In a shop the D-pad walks the item rows, with the item's description and comparison beside them:

| | |
|---|---|
| A | Buy one / sell one |
| X | Sell the whole stack |
| LB / RB | Between your bags and the wares |
| Y | Back to talking |

The game switches between key names and button pictures by itself, whichever was used last.

## On-screen keyboard

A on a text field opens the shared on-screen keyboard, so a controller alone can type everywhere:
chat, login and character create / delete, Social fields, guild bank tab names and amounts, the personal
bank amount, and the server address / port in the server menu. While it is open it is modal:

| | |
|---|---|
| D-pad / left stick | Move between keys. Hold to repeat |
| A | Type the selected key / activate the action key |
| X | Backspace |
| Y | Space |
| LB / RB | Previous / next layout (abc / ABC / 123 symbols) |
| Start | Done - closes and submits the field where it has a submit action |
| B / physical Escape / mouse1 | Cancel - closes without submitting (chat closes too) |

A physical keyboard still works alongside it. It lives in `data/dev/src/sui_keyboard.qc` and is compiled into
both `csprogs.dat` and `menu.dat`.

## Function keys

F1-F12 use hotbar slots 11-22, the second row (`Hotbar_MigrateBinds` in `cl_hotbar.qc` moves old configs over once).
Any key can be given to any slot in Settings. In the terrain editor the function keys keep their editor meaning,
and F9 is still the way back from an editor playtest. With a controller the second row is reached with the pointer.

## Where things live

- `data/tremor-gamepad.cfg` - device setup and button binds (rebind with `bind gp_a "..."`, or Settings > Controls).
- `data/default.cfg` - defaults of the `tremor_pad_*` settings.
- `data/dev/src/sui_pad.qc` - shared by the game and the main menu: which device is in use, stick values, menu
  navigation, pointer, button pictures. What each setting does is listed at the top.
- `data/dev/src/client/cl_gamepad.qc` - gameplay: movement, look, target flick, LT layer, rumble, on-screen help.
- `data/dev/src/menus/m_menu.qc` - the settings page (`controller_menu`).
- `data/textures/pad/` - button pictures, drawn by `data/dev/tools/padicons.py`.

After changing any `.qc`, recompile `csprogs.dat` from `data/dev/src/cl_progs.src` and, when a shared (`sui_*`) or
menu file changed, `menu.dat` from `data/dev/src/m_progs.src`.

## How it works (read before changing it)

- **The sticks never press keys.** Their raw values come in as `IE_JOYAXIS` and are read live. The engine also turns
  them into `gp_lthumb_up` etc. key presses; those are swallowed. Two reasons:
  - on Windows the engine has up and down the wrong way round in those keys (`in_win.c`; the axes are right)
  - a key press sent with `localcmd("+forward")` outlives a map change: the client code restarts, forgets it was
    holding it, and the character walks on by itself. **Never hold a +command from QC for a stick.**
- Movement: `Gamepad_InputFrame` writes the stick into the movement command (`CSQC_Input_Frame`), scaled by the current
  top speed, so sprinting, sneaking and slowdowns work as usual.
- Jump and dodge choose their direction from `button_up / down / left / right`. The stick sets those too. "Forward" is
  wider than the other directions (32 degrees either side), so a running jump doesn't turn into a dodge.
- Look: the engine does the turning; `Gamepad_ApplySettings` translates the player's settings into its `joy*` cvars.
  Don't set those by hand, they are overwritten.
- Rumble on Windows: the engine sends the cvars `xinput_leftvibrator` / `xinput_rightvibrator` to the motors every frame.
  `Gamepad_Rumble(low, high, seconds)` is the way in; add effects with it.
- Stick axes arrive every frame even at rest, so they only count as player activity (idle camera) when tilted.

## Gotchas

- `in_skipplayerone` defaults to 1, which gives the first pad to splitscreen player **2**. The cfg sets it to 0.
  It isn't saved, so it has to be set every launch.
- The legacy `joystick` cvar stays 0; with `in_xinput 1` a pad would show up twice.
- PlayStation / generic pads go through a different path and are not covered here (Steam Input or DS4Windows make them
  look like an Xbox controller).
