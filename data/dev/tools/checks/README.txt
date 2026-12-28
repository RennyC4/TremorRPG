World checks (2026-12-26): what floats, what blocks a path, what stands in a wall
================================================================================
Python 3 with numpy, scipy, Pillow, matplotlib, osqp. They read dev/bsps/*.map, area_ents/elderfen/*.ent and
textures/tremor_grass_height.png (so run grass_bake.py after a terrain edit, before these).

  python audit.py [props]        groups of brushes that touch neither the ground nor anything that does
  python under.py [props]        foundations and overhangs whose underside shows above the terrain
  python models_audit.py         scenery models (.glb) above the ground
  python roadaudit.py town1 dunewatch frosthaven     anything standing on a street
  python furn.py  town1 dunewatch frosthaven ...     furniture and trees that stick into walls
  python folk.py                 town folk waypoints and stand spots that are blocked

These two CHANGED the world on 2026-12-26 and are kept as a record; they start from the files of git commit 037034d:
  terrfix.py    terrain under the town floors, Elderfen's paths / walls / mill, summit tops (world*.pk3, heights only)
  reseat.py     boulders, plants, trees, ore, monsters, bonfires (area_ents/elderfen/*.ent). FIRE rule: no monster within 2500.

After placing a new monster or bonfire by hand: keep them 2500 (plus the monster's ai_move_dist) apart.
Order after any of this: grass_bake.py, rocks_bake.py.

netsize.py   the longest message every list can make: run it after adding items, quests, vendors or spells (a reliable message over about
             1200 bytes throws the player off the server)
