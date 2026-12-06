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

Settings at the top of the script: which textures grow grass (GRASS_TEXTURES), how steep a slope can be before
grass stops (SLOPE_FULL / SLOPE_NONE), how far above the water grass starts, how much room props get.


grass_assets.py   (only to change the look of the tufts)
---------------
Rebuilds models/tremor_grass.iqm (the field of tufts) and textures/tremor_grass_blades.png (the blade clumps).
Settings at the top: tuft spacing, size, quads per tuft. If you change GRASS_TILE or GRASS_RADIUS, change the
matching values in cl_grass.qc (GRASS_TILE) and tremor_grass.glsl (GRASS_MAXDIST) too.

    python grass_assets.py

You can also replace textures/tremor_grass_blades.png with your own art: two square clumps side by side
(left half / right half), tips at the top, alpha = blade coverage (alpha tested at 50%), and the colour about
half brightness and roughly grey - the shader tints it with tremor_grass_tint / tremor_grass_tint2.


In-game cvars (no restart needed)
---------------------------------
  tremor_grass 0/1            off / on
  tremor_grass_density 0..1   fraction of tufts drawn (lower = faster)
  tremor_grass_distance       draw distance, up to 1280 (default 1024)
  tremor_grass_tint  "r g b"  colour on the "grass" texture   (default 0.31 0.31 0.11)
  tremor_grass_tint2 "r g b"  colour on the "grass2" texture  (default 0.57 0.53 0.36)
  tremor_wind / tremor_wind_speed   the same wind as the trees
