World terrain generator (2026-12-25)

These scripts built maps/world/*.hms, area_ents/elderfen/*.ent, the signposts and the scenery models.
They ran in a cloud Linux workspace, so the paths at the top of each file need changing before you run them here.
Order: gen1 (erosion) -> gen2 (settlements, pads, bridges, roads, summit trails) -> gen3 (caves, paint, light, .hms)
       -> gen4 (entities, signs, forests, treasure) -> pack -> grass_bake.py, rocks_bake.py, water_bake.py
sp.c       erosion, talus and route finder:  gcc -O3 -march=native -ffast-math -shared -fPIC -o sp.so sp.c -lm
layout.py  every mountain range, summit, river and lake with its position. roads.py: junctions, roads, bridges, trails.
props.py   palms, cacti, pines, crystals, bones (mdl.py writes the .glb).  ../maps/world2.py: stone props (.bsp).
walkall.py walks every road, trail and cave in the engine with the player's box (walktest_sv.qc).

WARNING: running this again replaces the terrain. Anything sculpted by hand since then in the editor is lost.

engine_cave_winding.patch: gl_heightmap.c draws the smooth cave mesh inside out. scripts/tremor_terrain.shader works
around it with "cull disable"; with the patch in, that line can go.
