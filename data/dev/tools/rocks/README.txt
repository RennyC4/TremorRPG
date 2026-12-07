Tremor RPG ground clutter (stones and gravel) - tools
=====================================================

Small stones, pebbles and gravel lie on the sandy and barren parts of the overworld: ground painted with dirt,
sand or rock (cliff / cliff2), plus a few spilling into the grass along its edges. They're drawn by
client/cl_rocks.qc + glsl/tremor_rocks.glsl + scripts/tremor_rocks.shader, the same way as the grass
(see ../grass/README.txt): one repeating model around the camera, placed on the terrain by the vertex shader.

Needs Python 3 with numpy and Pillow:   pip install numpy pillow
rocks_bake.py uses ../grass/grass_bake.py (the terrain reader), so keep both folders.


rocks_bake.py   (run after EVERY terrain edit, after grass_bake.py)
-------------
Rebuilds textures/tremor_rocks_mask.png from maps/world.hmp and its terrain blocks. The stones also use the
grass height texture (textures/tremor_grass_height.png), so after editing the terrain run both:

    cd data\dev\tools\grass
    python grass_bake.py
    cd ..\rocks
    python rocks_bake.py

Then restart the game (or vid_reload). Add  --preview preview.png  to also get a small map of where stones lie.

Settings at the top of the script: which textures get stones and how many (ROCK_TEXTURES), the stone colour per
texture (STONE_HUE: 0 grey, 0.5 warm brown, 1 pale sandy), how much grass-painted ground thins them out
(GRASS_CUT: 0.9 = mostly-grass ground keeps a tenth of its stones), how far they spill into the grass
(EDGE_BOOST / EDGE_RADIUS), how steep a slope can be (SLOPE_FULL / SLOPE_NONE), how far above the water they
start, and how much room props get.


rocks_assets.py   (only to change the stones themselves)
---------------
Rebuilds models/tremor_rocks.iqm: one 256 x 256 tile of stones repeated around the camera. Per tile there are
256 bits of gravel, 128 pebbles, 64 stones and 16 bigger rocks (the shader shows only some, in clumps, where the
ground is stony). Smaller ones are only in the model out to a shorter distance (REACH): gravel 448, pebbles 640,
stones 1024, rocks 1536. Settings at the top: CLASSES (sides, rings, sizes, heights), REACH, SEED.
If you change ROCK_TILE or REACH, change the matching values in cl_rocks.qc (ROCK_TILE) and tremor_rocks.glsl
(ROCK_REACH0..2, ROCK_MAXDIST) too.

    python rocks_assets.py

About 192k vertices; hidden stones are moved out of view by the shader and cost no pixels.


Look (glsl/tremor_rocks.glsl, #defines, restart to apply)
---------------------------------------------------------
ROCK_SOIL / ROCK_WARM / ROCK_SAND   stone colours on soil, red rock and sand ground
ROCK_RUST / ROCK_SLATE              some stones are iron-stained or dark grey
ROCK_FACETS                         0 = smooth pebbles .. 1 = sharp chipped faces (default 0.65)
ROCK_KEY                            direction of the soft side light that brings out the faces


In-game cvars (no restart needed)
---------------------------------
  tremor_rocks 0/1            off / on
  tremor_rocks_density 0..1   fraction of stones drawn (lower = fewer)
  tremor_rocks_distance       draw distance, 64 .. 1536 (default 1536); gravel and pebbles stop sooner
  tremor_rocks_debug 0/1      1 = every stone within 600 units, ignoring where the ground is stony

Like the grass, the stones switch off (one console message) if gl_compress is on, d_mipcap doesn't start at 0 or
gl_max_size is below 2048.
