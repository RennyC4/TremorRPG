# Windy weather (2026-12-08)

Random windier weather with a quiet wind sound. Windy spells can happen with no rain at all,
and windy rain and windy thunderstorms are stronger still. Trees and grass sway more in wind,
most of all in a storm.

## What was already there (no change needed)

- The leaf shader (`glsl/tremor_foliage.glsl`) and the grass shader (`glsl/tremor_grass.glsl`)
  both read `tremor_wind` (x y strength) and scale their sway linearly with the strength, with
  no cap. Raising the wind strength automatically sways both more.
- Storm sway was already implemented: `cl_wind.qc` adds `WIND_STORM_ADD 0.35` plus gusts at
  full `storm_level`, and the rain drifts twice as hard in a storm (`RAIN_STORM_WIND`).
  So a storm already swayed the trees and grass most — this batch adds dry wind on top of it.

## Server: a second, independent weather schedule (`sv_weather.qc`)

- New global stat `STAT_WIND 133` (`enums.qc`, next free number after 132; verified unused).
  `wind_stat` is the target dry-wind strength, 0 = calm, registered with
  `globalstat(STAT_WIND, EV_FLOAT, "wind_stat")`. Stats are delta-compressed and re-sent to
  anyone who joins, so a player joining mid-gale sees the wind straight away, like the rain.
- `Wind_Think`, called from `Weather_Think` on the same 1-second think, runs the same shape
  of schedule as the rain but never looks at it: windy spells (default 120-420 s) alternate
  with calm spells (default 600-1800 s), so wind is up roughly 15-25% of the time. The
  strength shifts every 60-150 s during a spell (light 0.45 / steady 0.7 / strong 1.0,
  light most common, same split as the rain). The first windy spell after a map start comes
  after 60 s .. `sv_wind_calm_max`, like the rain.
- Because the two schedules are independent, a windy spell can start, run, and end while it
  is raining, clear, or storming — windy + rain is normal, not special-cased.
- Cvars (defaults ensured in `Weather_Init`): `sv_wind` (1 = random wind, 0 = never),
  `sv_wind_force` (-1 = off, 0 = force calm, 0.01-1 = force wind), `sv_wind_min/max`,
  `sv_wind_calm_min/max`. Forcing then releasing resumes the random schedule from the current
  state for a fresh random duration, mirroring `sv_weather_force`. `sv_wind 0` stops the wind
  and waits a full calm spell before it can return, mirroring `sv_weather 0`.
- Overworld only (same `.hmp` guard as the rain: the weather entity never spawns elsewhere,
  so `wind_stat` stays 0 in dungeons).

## Client: dry wind + wind sound (`cl_wind.qc`)

- `wind_level` eases towards `STAT_WIND` over 20 s (`WIND_FADE_TIME`, same as the rain), with
  a 5 s snap on joining so a player joining mid-gale sees it straight away.
- Each windy spell picks a new random direction (`wind_dry`), like the rain picks
  `weather_wind` per shower. The foliage wind turns towards it only to the extent it isn't
  raining (`wind_level * (1 - rain)`), so the trees never bend one way while the rain slants
  another.
- Strength: `+ wind_level * (WIND_DRY_ADD 0.75 + WIND_DRY_GUST 0.1 * slow wobble)`. It adds
  to the rain term (up to +0.55) and the storm term (+0.35 + gusts), so the total wind
  strength is roughly: calm 0.25, full dry wind 1.0, windy rain up to ~1.55, windy storm
  up to ~2.0. The gust wobble uses different frequencies from the storm's so they don't sync.
- Wind sound: a looped `ambience/wind.wav` on its own channel (13; the rain uses 12),
  same shape as `Rain_Sound` (NOREPLACE loop, `soundupdate` for volume). Volume is
  `wind_level * indoor-muffle * 0.18 * tremor_wind_volume`, muffled indoors with the same
  `weather_exposure` and `WIND_SND_INDOOR 0.35` as the rain. 0.18 at full wind outdoors is
  about a quarter of the rain's 0.7 — deliberately quiet, as asked. `tremor_wind_volume`
  (default 1, 0..1) turns it down or off on this client.
- The level easing and sound run before the `tremor_wind_auto` check, so the sound follows
  the weather even when the player hand-sets `tremor_wind`.

## Wind audio (`data/sound/ambience/wind.wav`)

- There was no wind sound in the repo (ambience had only fountain, rain, thunder). This one
  was generated procedurally: brown noise (1/f) for the low rumble plus a quiet bandpass
  rustle near 800 Hz, both filtered in the frequency domain so the 12 s loop is exactly
  periodic, with slow gust swells (1, 2, 3 whole cycles in 12 s, so the modulation loops too).
- Format matches `rain.wav`: mono, 44100 Hz, 16-bit PCM, 12.0 s, 1,058,444 bytes.
- Verified on generation: peak 0.5, RMS 0.094, 52% of the energy below 1 kHz, loop seam
  |last - first| 0.0034 (smoother than the average sample step 0.0068), max sample jump
  0.048 — no click at the loop point.
- The generator script is not in the repo (one-off, `/tmp/make_wind.py` on the dev VM).
  Regenerating it exactly needs that script (seed 20261208); the file itself is the deliverable.
- Binary, so it cannot go through the snapshot push: it was uploaded through the GitHub
  web UI first (like the Wedding Band icon), then the code was snapshot-pushed on top.

## Files

- `data/dev/src/enums.qc` — `STAT_WIND 133`.
- `data/dev/src/server/sv_weather.qc` — wind schedule, cvars, globalstat.
- `data/dev/src/client/cl_wind.qc` — dry wind level/direction/gusts, wind sound.
- `data/sound/ambience/wind.wav` — new, uploaded via the web UI (not in this backup folder:
  the snapshot push cannot carry binary files).
- Backup copies of the three code files + `windy-weather.patch` in this folder.

## Verification (2026-12-08)

- Full diff reviewed (3 code files, +272/-6).
- Balance: all three files paired; `sv_weather.qc` brace count +13 (new functions), all paired.
- Compiled with the Linux fteqcc build against a pristine-`bd3038cc` baseline, scratch copies:
  server exit 0, menu exit 0, client exit 1 with the same 2 pre-existing errors in both;
  all three compile logs byte-identical baseline vs merged.
- Caught in review: `WIND_FIRST_MIN` was defined but the first windy spell was never
  initialised, so `wind_spell_end` started at 0 and the first gale would have begun 1 s
  after map start. Fixed by initialising it in `Weather_Init` like the rain's first spell,
  then re-verified (logs still byte-identical).
- Channel 13 verified free (only the rain's 12 and the wind's 13 exist as named channels).
- `weather_exposure` is visible in `cl_wind.qc`: `cl_weather.qc` compiles at line 44 of
  `cl_progs.src`, `cl_wind.qc` at line 47.
- Not run in-game.

## Push order (both `.dat` files need rebuilding from the same commit)

1. Upload `data/sound/ambience/wind.wav` via the GitHub web UI (binary).
2. Snapshot-push the 3 code files + this backup folder.
3. Pull, rebuild **both** `qwprogs.dat` and `csprogs.dat` from the same commit (server +
   client both changed; `enums.qc` is shared, and the new stat changes the protocol).

## Test steps (in game)

1. `sv_wind_force 1` — trees and grass lean hard in a new random direction, quiet wind
   sound fades in over ~20 s. `sv_wind_force 0` — it dies down over ~20 s, sound stops.
2. `sv_wind_force 0.5` + `sv_weather_force 0.65` — windy rain: trees lean harder than
   either alone, rain slants with the rain drift, wind sound still quiet.
3. `sv_wind_force 1` + `sv_weather_force 2` — windy thunderstorm: the strongest sway
   (trees + grass), lightning as normal.
4. Stand under a roof during wind: the sound drops to about a third.
5. `tremor_wind_volume 0` — the wind sound stops; the trees keep swaying.
6. Leave it running: windy spells come and go on their own (2-7 min windy, 10-30 min calm).
