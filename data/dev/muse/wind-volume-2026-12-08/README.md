# Wind sound volume +35% (2026-12-08)

Jeremy asked for the wind sound to be raised by 35% (it was too quiet at the original
level).

## Change

One line in `data/dev/src/client/cl_wind.qc`:

```
#define WIND_SND_VOLUME 0.18   ->   0.243   (0.18 * 1.35)
```

That is the volume at full dry wind, outdoors. Indoors it is still muffled to 35% of
that (about 0.085), and `tremor_wind_volume` still scales it on the client. The wind
sound file itself (`data/sound/ambience/wind.wav`) is untouched — the volume lives in
the code, not the audio.

For reference: the rain plays at 0.7 at full intensity, so the wind at 0.243 is still
about a third of the rain — louder than before, still clearly the quieter of the two.

## Files

- `data/dev/src/client/cl_wind.qc` — one define changed (+ a comment noting the old value).
- Backup copy + `wind-volume.patch` in this folder.

## Verification (2026-12-08)

- Diff is exactly the one line (+ comment). Balance paired (the comment's parentheses
  add one `(` and one `)`).
- Compiled with the Linux fteqcc build against a pristine-`fb93fa88` baseline, scratch
  copies: server exit 0, menu exit 0, client exit 1 with the same 2 pre-existing errors
  in both; all three compile logs byte-identical baseline vs merged.
- Not run in-game.

## Push

Client-only: pull, rebuild `csprogs.dat` only. (Subject to the cumulative note: if
Jeremy has not rebuilt both `.dat` files since the windy-weather protocol change
`4952d3e`, both are still owed from that batch.)
