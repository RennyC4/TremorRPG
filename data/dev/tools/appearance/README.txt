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
