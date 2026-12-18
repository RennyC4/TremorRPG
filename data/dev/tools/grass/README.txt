Tremor RPG ground clutter (grass) - tools
=========================================

The grass is drawn by client/cl_grass.qc + glsl/tremor_grass.glsl + scripts/tremor_grass.shader.
It only grows where the terrain is painted "grass" or "grass2", and the shader reads where that is from two
textures made from the terrain. Those textures have to be rebuilt when the terrain changes.

Needs Python 3 with numpy and Pillow:   pip install numpy pillow


grass_bake.py   (run after EVERY terrain edit)
-------------
Rebuilds textures/tremor_grass_height.png and textures/tremor_grass_mask.png from maps/world.hmp and its
terrain blocks (loose files in data/maps/world/ if FTE saved any there, otherwise the ones in world.pk3).

Run it again after you:
  - raise / lower / smooth terrain        (otherwise grass floats or sinks)
  - paint terrain textures                (otherwise grass is on the old grass areas)
  - add or remove terrain holes
  - add, move or turn a set_prop .bsp (buildings, rocks, bridges) in world.hmp or area_ents/*/*.ent
    (grass is kept out from under and inside them)

    cd data\dev\tools\grass
    python grass_bake.py

Then restart the game (or vid_reload). Add  --preview preview.png  to also get a small map of where grass is.

In CSAddon terrain mode, painting grass/grass2 (or any other texture) previews the grass change live,
and the Grass + / Grass - tools add/remove grass WITHOUT changing the terrain texture (e.g. clear it
under a placed building, or a patch on dirt). Grass +/- strokes are recorded to
data/data/grass_strokes.txt (the editor's fopen sandbox) and this bake applies them over the
terrain-derived mask; copy that file to data/grass_strokes.txt to commit it (the shadow wins while
both exist). Strokes are a permanent override layer, not consumed by the bake: undo with the opposite
tool, or delete the line and rebake. They still cannot grow grass in water, holes, on steep slopes,
or under BSP props. Workflow: paint -> Save terrain -> python grass_bake.py -> vid_reload.

Settings at the top of the script: which textures grow grass (GRASS_TEXTURES), how steep a slope can be before
grass stops (SLOPE_FULL / SLOPE_NONE), how far above the water grass starts, how much room props get.


grass_assets.py   (only to change the look of the tufts)
---------------
Rebuilds models/tremor_grass.iqm (the field of tufts), models/tremor_grass_far.iqm (the far ring, every 4th tuft,
drawn only when the grass distance is above 1280) and textures/tremor_grass_blades.png (the blade clumps).
Settings at the top: tuft spacing, size, quads per tuft, and VARIANTS: the 8 clumps of the texture atlas
(classic, sparse, tall, turf, broad leaves, seed heads, arching, dry), each with its share of the tufts and its
tuft width / height. Each tile holds an exact share of every clump, and so do the tufts the far ring keeps.
Tuft positions don't depend on the clumps (SEED vs VARIANT_SEED), so changing VARIANTS never moves the grass.
If you change GRASS_TILE, TUFTS_PER_SIDE, GRASS_RADIUS,
FAR_RADIUS or FAR_EVERY, change the matching values in cl_grass.qc (GRASS_TILE, GRASS_NEARDIST, GRASS_FARDIST),
tremor_grass.glsl (GRASS_TILE, GRASS_CELL, GRASS_NEARDIST, GRASS_MAXDIST, grass_lodkeep) and the Grass Distance
slider's maximum in menus/m_menu.qc too.

    python grass_assets.py

You can also replace textures/tremor_grass_blades.png with your own art: 2048 x 1024, a 4 x 2 grid of 512 x 512
cells in VARIANTS order (left to right, top row first). Only the inner 488 x 488 of each cell is used (a 12 pixel
empty border keeps mip levels from mixing clumps): feet on its bottom edge, tips at the top, alpha = blade
coverage (alpha tested at 50%), and the colour about half brightness and roughly grey - the shader tints it with
tremor_grass_tint / tremor_grass_tint2 and makes some patches a little drier (GRASS_DRYNESS in tremor_grass.glsl).
Keep the size: the models' texture coordinates are made for this layout.


In-game cvars (no restart needed)
---------------------------------
  tremor_grass 0/1            off / on
  tremor_grass_density 0..1   fraction of tufts drawn (lower = faster)
  tremor_grass_distance       draw distance, 64 .. 4096 (default 1024). Settings menu: Grass Distance (256 .. 4096).
                              Above 1280 the far ring is drawn as well, which costs more GPU time
  tremor_grass_tint  "r g b"  colour on the "grass" texture   (default 0.31 0.31 0.11)
  tremor_grass_tint2 "r g b"  colour on the "grass2" texture  (default 0.57 0.53 0.36)
  tremor_wind / tremor_wind_speed   the same wind as the trees
