Monster, ore and Sarzac models (2026-12-26). Python 3 with numpy, scipy, Pillow. Run from data/.
  python3 dev/tools/monsters/fix_skeleton.py dev/models/skeleton_m_original.glb models/skeleton_m.glb   (first: the captain is built on it)
  python3 dev/tools/monsters/make_monsters.py models preview.png [name,name]
  python3 dev/tools/monsters/make_voices.py sound/monsters      (keeps files that exist)
  python3 dev/tools/ores/make_ores.py models preview.png
  python3 dev/tools/npc/fix_wizard_face.py dev/models/wizard_f_original.glb models/player_f.glb models/wizard_f.glb
glbkit.py: GLB reader / writer, preview renderer and shapes used by all of them.
New monster look: add a function to make_monsters.py, its id to Monster_ModelFor (server/sv_enemy.qc) and a precache in sv_main.qc.
2026-12-27: skeleton_crypt / sister / abbot / tomb / king and zombie_tomb (the dungeons). Their model is set in maps/dungeons.py, not in Monster_ModelFor.

make_high_monsters.py <models> [preview.png] [names]   the 11 models for level 41 to 60 (parts and skin that glow: *ember, *hot, *blue, emissive())
../anim/make_whip_clips.py <models> [names]            whip swings (Whip, WhipSide). Run it again after making a model that carries a whip
