Map generators (2026-12-25)
===========================
These scripts write and compile the overworld props, towns, vistas and the mine dressing.

Needs: Python 3 with numpy, scipy, Pillow (moderngl only for the previewer), and ericw-tools 2.x (qbsp, vis, light).
Set ERICW to the folder with the tools if they aren't on PATH. Output goes to ./build; copy .bsp to data/bsps.

  python small.py  [bridge1 house sr_house sr_ruins windmill]
  python vistas.py [vista_arch vista_isle1 vista_isle2 vista_isle3 vista_spires vista_tree vista_falls]
  python towns.py  [dunewatch frosthaven aetherion banditcamp]
  python mines.py          dresses data/dev/bsps/mines_base.map (your map, untouched) -> mines.map / maps/mines.bsp
  python mktex.py <dir>    rebuilds the tr_* textures

Good to know
- The .map files in data/dev/bsps also open in TrenchBroom. Hand edits there are lost if a generator is run again.
- Props are compiled with -wrbrushesonly: FTE collides with the BRUSHLIST lump, so there are no clipnodes (aetherion would be 120 MB with them).
- Always pass qbsp -maxnodesize 0, or the face count doubles.
- FTE expands acute brushes for collision: keep pointed solid brushes out of head height, or make them non-solid.
- Foliage is in func_illusionary models so that it doesn't cut up the solid geometry.
- "light" entities with _tremor_dome are the sky light (props have no sky brushes, so _sunlight does nothing). They are stripped from the BSP.
- After moving or resizing a prop, re-bake grass (tools/grass) and stones (tools/rocks).
