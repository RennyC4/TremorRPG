Tremor RPG water - tools
========================

The water is drawn by client/cl_water.qc + glsl/tremor_water.glsl + scripts/tremor_water.shader.

Settings > Water Detail sets r_tremor_water_detail:
  Low     (0)  one layer of waves
  Medium  (1)  two layers of waves + near-camera detail, plus shore/edge effects:
               foam along the shore, lines of foam rolling in to the beach, lighter and clearer
               shallows, a soft edge where the water meets the ground, and a subtle skybox
               reflection
  High    (2)  Medium + fine ripples near the camera, rain ripples, player wake ripples, distant
               sun/moon sparkle, geometric waves in a 2048-unit patch around the player, and
               screen-space refraction of the scene behind the water (the default)
The skybox reflection samples the engine's reflectcube cubemap (the same one the skybox draws), so
it costs one cubemap read and no extra scene render. That is the map's skyworld cubemap
(data/env/skyworld_*). At night the skybox is the six-face night sky (data/textures/night_*), so the
water shader adds a pass for data/env/nightsky_* (copies of the same faces at 1024x1024, kept
separate from data/env/night_* because that name would replace the night skybox itself) and
cross-fades the two cubemaps with tremor_sky_blend (cl_daynight.qc), the same weight the blended
skybox shader uses. VF_ENVMAP stays empty; cl_water.qc only eases the reflection weight in or out.
Wind and weather feed tremor_water_wave (0..1, default 0.12), set by cl_water.qc from the wind
strength (cl_wind.qc), rain (weather_level) and thunderstorms (storm_level). Higher values speed up
and strengthen the normal-map chop on every water detail level and make the High-only geometric
swells taller and faster, with broken whitecap foam on the crests in strong weather.
tremor_water_auto 0 stops cl_water.qc writing tremor_water_refl / tremor_water_rough /
tremor_water_wave (and the lighting/tint cvars), for tuning by hand.
The default is set in data/default.cfg (seta r_tremor_water_detail "2") so it exists before the shader
script parses; keep the menu autocvar and the shader's !!cvardf at 2 as well.
Changing it rebuilds the shaders straight away (no restart). The console works too:
    seta r_tremor_water_detail 2

The shore effects (Medium and High) read two textures made from the terrain:
  textures/tremor_grass_height.png   terrain heights   (dev/tools/grass/grass_bake.py, shared with the grass)
  textures/tremor_water_shore.png    distance to shore (water_bake.py, this folder)


water_bake.py   (run after EVERY terrain edit, together with grass_bake.py)
-------------
Rebuilds textures/tremor_water_shore.png from maps/world.hmp and its terrain blocks (loose files in
data/maps/world/ if FTE saved any there, otherwise the ones in world.pk3). It uses the terrain reader in
../grass/grass_bake.py, so keep both folders.

Needs Python 3 with numpy, Pillow and scipy:   pip install numpy pillow scipy

    cd data\dev\tools\water
    python water_bake.py

Then restart the game (or vid_reload). Add  --preview preview.png  to also get a small map of the shore.

If the terrain grows past the area the texture covers, the script stops and says so: move SHORE_ORIGIN or
grow SHORE_W / SHORE_H at the top of the script, and change the SHORE_* defines in glsl/tremor_water.glsl
to the same values.
