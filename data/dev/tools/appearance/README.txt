Skin / hair colour tools (2026-12-15)

body_mask_bake.py <models dir> <textures dir>
    Bakes tremor_body_mask_{m,f}.png (R = skin, G = hair, same UVs as the body texture) and
    tremor_eyelid_mask_{1,2}_{m,f}.png for the four eyelid patch models. Needs numpy, scipy, Pillow.
    Run it again after the player_m / player_f textures or the eyelid models change, then restart the game.
    The hair / skin decision per texel is made from the bones a triangle is skinned to, the 3D position of the texel and its
    colour (the body texture is a projected photo, so skin, hair and clothes share UV islands). The rules are per gender at the
    bottom of gender_params(). To fix a spot by hand, edit the G (hair) or R (skin) channel of the png.
    It prints SKINREF / HAIRREF, which must match SKINREF / HAIRLUM in make_body_shaders.py.

make_body_shaders.py <FTE engine/shaders/glsl> <data/glsl>
    Writes glsl/tremor_body.glsl and tremor_body_rtlight.glsl from FTE's own defaultskin.glsl / rtlight.glsl. It only adds the
    BODYTINT recolour code and the palette. The palette (SKIN / HAIR) lives at the top of this file.

make_palette_qc.py <data/dev/src/enums.qc> [--check <data/glsl>]
    Writes the same palette into enums.qc (the picker and the server read it). --check verifies enums.qc and both glsl files.

Changing the palette: edit SKIN / HAIR in make_body_shaders.py, then run make_body_shaders.py and make_palette_qc.py, rebuild
both progs. Index 0 is always "Natural" (no recolouring); saved indexes stay valid while the palette only grows at the end.

v6 mask cleanup (mask_cleanup_v6.py)
------------------------------------
Run once, AFTER body_mask_bake.py:
    python mask_cleanup_v6.py ../../../models ../../../textures
Post-processes tremor_body_mask_m.png / _f.png only (diffuse textures and models are untouched):
  - smooths the stair-stepped skin|hair boundaries (per UV island, eyes/brows/lips never touched)
  - female: the loose lock on +X was skin, which left a pale wedge beside the cheek with dark/red/white hair
  - male: neck/collar band rebuilt from colour (saw-tooth edge, hard cut and two unrecoloured corner blocks)
It is a smoothing step and not idempotent - always start from a fresh bake.
If you change the baker's output, re-run this after it; if you hand-edit a mask, do it after this.

fix_boot_tint.py (boots)
------------------------
    python fix_boot_tint.py ../../../models          (writes player_m.glb / player_f.glb in place; run ONCE)
The body textures are projected photos, so around a boot shaft the colour depended on which way a surface faces:
female front/inner faces khaki tan vs red-brown back, male inner faces ~3x brighter than outer. In the dim Idle stance
that read as a pale band down the shin. The script removes the facing-dependent tint (per 5 degrees around each leg,
Lab, lightness multiplicative) and keeps creases and stitching. Only the embedded texture changes; geometry, weights and
animations stay bit-identical (checked accessor by accessor). Needs mask_cleanup_v6.py in the same folder (shared
geometry helpers). body_mask_bake.py gives byte-identical masks before and after.

2026-12-27: the bodies are bald now
-----------------------------------
models/player_m.glb and player_f.glb are made by ../hair/bald.py from dev/models/player_*_hair.glb (the old bodies with their
hair on). The scripts above belong to those: run them there, then bald.py, then ../hair/hair.py (the hair styles).
