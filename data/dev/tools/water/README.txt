Tremor RPG water - tools
========================

The water is drawn by client/cl_water.qc + glsl/tremor_water.glsl + scripts/tremor_water.shader.

Settings > Water Detail sets r_tremor_water_detail:
  Low     (0)  one layer of waves
  Medium  (1)  two layers of waves + near-camera detail  (the default)
  High    (2)  Medium + fine ripples near the camera, and on the terrain water: foam along the shore,
               lines of foam rolling in to the beach, lighter and clearer shallows, and a soft edge where
               the water meets the ground
Changing it rebuilds the shaders straight away (no restart). The console works too:
    seta r_tremor_water_detail 2

The High shore effects read two textures made from the terrain:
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
