# Fishing line colour: brownish (2026-12-08)

The fishing line drawn from the rod tip to the bobber was near-white, which clashed
with the brown wooden fishing rod.

## Change

One place in `data/dev/src/client/cl_misc.qc`, `FishingLine_Segment` (the strip drawn
by `FishingLines_Draw`): the vertex colour on all four corners of every line segment
changed from `0.85 0.85 0.8` (light grey, near-white) to `0.61 0.35 0.13` (brown).

## How the brown was chosen

`models/fishrod.glb` has a single material with one embedded base-colour texture
(`woodenfishingrod3dmodel_basecolor`, 2048x2048 JPEG). That texture is 95.8% warm
brown pixels; the mean of those brown pixels is RGB 0.61 0.35 0.13, and the single
most common brown bin is 0.63 0.31 0.06. The line colour is the mean, so it matches
the rod's wood rather than a guess at brown. The rod model itself is untouched — it
was already brown; only the drawn line was the wrong colour.

Nothing else about the line changed: same 12 segments, same 0.25 half-width, same
0.7 alpha, same sag, same fade near the network culling edge.

## Files

- `data/dev/src/client/cl_misc.qc` — colour + a comment noting the old value and the source.
- Backup copy + `fishline-colour.patch` in this folder.

## Verification (2026-12-08)

- Diff is exactly the colour on all four vertices + the comment. Balance paired (the
  comment adds two parenthesis pairs).
- Compiled with the Linux fteqcc build against a pristine-`7abcbdba` baseline, scratch
  copies: server exit 0, menu exit 0, client exit 1 with the same 2 pre-existing errors
  in both; all three compile logs byte-identical baseline vs merged.
- Not run in-game.

## Push

Client-only: pull, rebuild `csprogs.dat` only.
