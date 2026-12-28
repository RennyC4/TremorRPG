Map generators (2026-12-25)
===========================
These scripts write and compile the overworld props, towns, vistas and the mine dressing.

Needs: Python 3 with numpy, scipy, Pillow (moderngl only for the previewer), and ericw-tools 2.x (qbsp, vis, light).
qbsp needs ericw-qbsp.patch (for tag 2.0.0-alpha10, only the target qbsp): the stock one leaves out faces that are narrower than 0.2 or lie 0.1
beside every brush side: hairline holes in rocks and thin columns, and leaks in the dungeons.
Set ERICW to the folder with the tools if they aren't on PATH. Output goes to ./build; copy .bsp to data/bsps.

  python small.py  [bridge1 house sr_house sr_ruins windmill]
  python vistas.py [vista_arch vista_isle1 vista_isle2 vista_isle3 vista_spires vista_tree vista_falls]
  python towns.py  [dunewatch frosthaven aetherion banditcamp]
  python mines.py          dresses data/dev/bsps/mines.map: everything above the line "dressing added by" is the hand-made map and stays
  python mktex.py <dir>    rebuilds the tr_* textures

Good to know
- The .map files in data/dev/bsps also open in TrenchBroom. Hand edits there are lost if a generator is run again.
- Props are compiled with -wrbrushesonly: FTE collides with the BRUSHLIST lump, so there are no clipnodes (aetherion would be 120 MB with them).
- Always pass qbsp -maxnodesize 0, or the face count doubles.
- FTE expands acute brushes for collision: keep pointed solid brushes out of head height, or make them non-solid.
- Foliage is in func_illusionary models so that it doesn't cut up the solid geometry.
- "light" entities with _tremor_dome are the sky light (props have no sky brushes, so _sunlight does nothing). They are stripped from the BSP.
- After moving or resizing a prop, re-bake grass (tools/grass) and stones (tools/rocks).

2026-12-26
- mktex_elder.py <textures>  Elderfen's gate banner ({tr_elder) and doors (tr_gothdoor, tr_irondoor, tr_studded).
- M.rock(root=...) lets a boulder run on below the ground: use it for anything that is placed on slopes.
- Leaf textures need a block in scripts/tremor_plants.shader, or lights draw the whole card.
- ../checks has the scripts that look for floating, blocked or wall-stuck things. Run them after a rebuild.

2026-12-27
- trades.py  the smithies and restaurants (bsps/smithy_*, tavern_*): e = Elderfen, d = Dunewatch, f = Frosthaven, a = Aetherion.
  Fire is client/cl_smoke.qc (forge / oven flames, chimney smoke), not in the map.

Dungeons (2026-12-27)
- mktex_dungeon.py <textures>    tr_glyphs, tr_tracery, tr_sanddrift, tr_scarab, {tr_web
- dungeons.py [crypt] [tomb]     maps/crypt.bsp, maps/tomb.bsp: rooms, light, monsters, chests, all in one file. -fast = quick test compile.
  dgrid.py is the shell: rooms are cut out of a grid of 32 unit cells, so a map can't leak. Monster numbers: BASE and TPL.
- dcheck.py <name.map>           walks the finished map with the player's box; prints what can't be reached. No output below the first line = fine.
- dungeon_gates.py               bsps/gate_crypt.bsp, gate_tomb.bsp: the entrances (area_ents/elderfen/structs.ent). dungeon_ground.py clears their grass.
- ../terrain/dungeon_signs.py    their signposts.  Rules (func_gate, summon, guards): src/server/sv_dungeon.qc
- Copy the results to data/maps and data/bsps. Return points: info_player_start with spawnloc 2 (crypt) and 3 (tomb) in structs.ent.

The Titan's Forge (2026-12-27)
  mktex_forge.py <textures>       tr_basalt, tr_basaltf, tr_fplate, tr_rune (+ _luma, glows), tr_lava (data for glsl/tremor_lava.glsl), tr_sod
  dungeon_forge.py [forge] [gate_forge]   the dungeon and its gate. Lava: lava() fills every cell of a rectangle that lies 32 under the floor
                                  with *lava_forge (burns, sv_player.qc Lava_Burn), pool() digs a natural one, shore() lays stones round it.
                                  fall() / pour() are only to look at (tr_lavafall).
  highland_props.py               barrow, stones1, basalt1, vent1 for the Greymoor and the Cinder Reach
  ../terrain/high_lands.py        everything that stands in those two regions; rewrites its own block in the .ent files
  After dungeon_forge.py or high_lands.py: ../balance/rewards.py write (experience and gold), dcheck.py, ../quests/check.py

Texture alignment (2026-12-27 evening)
- bl.py lays the pictures itself: whole courses of stone on every trim, courses level from wall to wall and round corners, one board along a beam and
  its cut ends as log ends, roofs in whole rows from the eave, wedge stones one picture stone each. Tables ROWS, PLANK, ROOFS, ROCKY at its top say
  how a picture is built: add a new texture there. hull() explains the options (uv, wrap, axis, cyl, trim, stack, merge).
- Rock, snow, sod and leaf masses take no alignment at all: scripts/tremor_rock.shader + glsl/tremor_rock.glsl project the picture from three sides, with
  smooth normals from light -wrnormals. Moss, grass and snow lie on top by themselves. One texture for the whole rock (tr_cliffm, tr_cliffs, tr_mesa ...).
- organic.py: roots, limbs, crowns of leaf cards, hanging ivy, rock rings. mktex_foliage.py: {tr_leafd, {tr_ivyt.
- town1.py lays the pictures on the old hand-made brushes of Elderfen again (align()).  M.own(n): random numbers of its own, so a changed thing
  doesn't move everything that is placed after it.
- checks after a rebuild: ../checks/texalign.py (jumps at joins), holes.py (see-through spots), cover.py (facets that were dropped).
