# Tremor RPG — credits and asset licensing manifest

Inventory taken 2027-01-01 from the repository tree at `300a465`
(release v2027.01.01.7). Counts are files in the repo, not files
loaded in any one session. This file ships with the game
(`tools/make_release.py` requires it); the per-folder credit files it
points at ship too.

**Rule for this file: a licence is only stated where repo evidence
states it. Everything else is marked UNKNOWN / VERIFY. Do not
"tidy" an UNKNOWN into a licence without a source.** Unknown does
not mean infringing — most of this was made for Tremor or taken from
free packs — but the public-ship blocker from the 2026-12-31 audit
stays open until each UNKNOWN group below is confirmed by whoever
added it (Jeremy / Claude / DeepSeek batches).

## Engine and code origin

- Engine: FTEQuake (FTEQW) — `tremorrpg.exe` + `fteplug_*.dll`
  (11 plugins). Licence text is **not in this repo: UNKNOWN here**,
  confirm the FTE licence/attribution requirement and add it.
- Game code started from SUI (https://github.com/shpuld/sui-qc, per
  `README.md`). SUI's licence is **not in this repo: UNKNOWN here**.
- QuakeC source: `data/dev/src/` (not shipped in releases).
- Character rigs/animations use Mixamo bone names (`mixamorig:*`,
  see `cl_anim.qc`; `pack_credits.txt` says zombie/skeleton were
  "retargeted to player Mixamo anims"). Mixamo terms for the
  animation set: **UNKNOWN / VERIFY** in repo evidence.

## Models — `data/models/` (538 files: 532 .glb, 5 .iqm, 1 credits)

Evidence: `data/models/pack_credits.txt` (13 lines; the only model
credits file). It covers, with licences stated there:

- `weapon_*.glb`: Quaternius Medieval Weapons Pack, CC0 1.0 — note
  **no `weapon_*.glb` files exist any more** (weapons are now
  `sword_*`/`dagger_*`/`bow_*`/`maul_*`/`whip_*`/`shield_*`); whether
  the current weapon models derive from that pack is **VERIFY**.
- `wolf.glb`: "Fantasy Creatures" / Beasts by danielgruginski, CC0 1.0.
  The other wolves (`wolf_dusk/highland/moor.glb`) are not named:
  presumably recolours, **VERIFY**.
- `cat.glb`: "Maine Coon Cat" by Grab3D, CC0 1.0 (AI-assisted source
  disclosed there).
- `prop_anvil/weaponstand/dummy/cauldron/marketstall/signpost/
  grindstone/well.glb`: "50 Medieval Props" by agentonair, CC0 1.0
  (an earlier line also calls some of these original Blender builds
  replacing a Quaternius kit — the two lines conflict for
  anvil/weaponstand/dummy/cauldron; **VERIFY which is current**).
- `prop_crate.glb`: "Wooden Crate 01" by James Ray Cock, Poly Haven,
  CC0 1.0.
- `barbersign.glb`, `helmet_padded/iron/steel/mithril/sunstone.glb`
  (male set): original Blender models made for Tremor RPG.
- **VERIFY (stated in pack_credits.txt itself):** `zombie_m.glb`
  ("Zombie (NormalDemon) free pack"), `skeleton_m.glb` ("fgc skeleton
  free pack"), `spider.glb` ("spider free pack") — licence/source
  unconfirmed. Their variants presumably derive from them and inherit
  the question: `zombie_*` 6 files, `skeleton_*` 11, `spider*` 3.

**UNKNOWN — no repo evidence at all** (the bulk of the 532 .glb):
player/folk/NPC bodies (`folk_*` 6, named NPCs, `guard`, `merchant`,
`banker`, …), hair (32), armour sets and variants (`armor*` 22,
`helmet_*` 24 incl. female/Ascendant, `gloves*`, `boots*`,
`greaves*`, `shoulders*`, `cape*` 13), weapons (sword 12, dagger 11,
bow 7, maul 12, whip/whiph 22, shield 11), signs (60), trees (10) and
nature props, monsters beyond the VERIFY trio (goblin 7, bandit 2,
marauder/raider/warden/werewolf 2, bat, raven, dog 2, horse 3),
Duskmarch/castle set (`dusk_*` 14, `dracula_*` 4, `vamp_*` 4,
`bride_*` 3, ghoul/wraith/gargoyle/gatekeeper/archivist/unfinished/
quazzon/ionel/magda/petru/renfield, …), giants (`giant_*` 4:
boulder/dragon/ogre/spirit), herbs/ores/crystals, furniture/props
beyond the credited `prop_*` subset (15 total, 6 uncredited:
barbottles/barrack/bedroll/milestone/mug/stool), and the 5 .iqm
(`dusk_far`, `mist_field`, `tremor_grass`, `tremor_grass_far`,
`tremor_rocks` — names suggest generated for Tremor, **VERIFY**).

## Sound — `data/sound/` (694 files: 664 .wav, 27 .ogg, 3 credits)

Credited in repo (details and URLs in the files themselves):

- `guard/` 15 wav + `CREDITS.txt`: CC0 recordings (HaelDB,
  MrFossy via OpenGameArt/Freesound).
- `horse/` 8 wav + `CREDITS.txt`: CC0 real-horse recordings
  (Max_Headroom, D4XX, TheKingOfGeeks360 via Freesound), 2027-01-01.
- `monsters/` 380 wav + `CREDITS.txt`: CC0 packs (artisticdude,
  ArcadeParty, Breviceps, spookymodem, cribbler, qubodup, pauliuw,
  Paresh, TheKingOfGeeks360, taure, SecureSubset, rubberduck,
  Ogrebane) plus pitch/layer variants made from them. That file also
  covers the Duskmarch voice sets and states: bells/choir/organ in
  `sound/dusk/` and music in `sound/music/{dusk,harrow,castle,
  dracula}/` are **FluidR3 GM (MIT)** — the MIT attribution text
  itself is not in the repo, add it. Pre-existing bandit/goblin *1
  clips are noted there as "provenance unchanged": **UNKNOWN**.

**UNKNOWN — no credits file:** root combat/item/UI wavs (86),
`ambience/` 6, `animals/` 3, `birds/` 15, `door/` 2, `giants/` 29,
`item/` 5, `magic/` 12, `menu/` 8, `misc/` 1, `npc/` 44
(greet/bye voices), `wargames/` 5, and `dusk/` 45 beyond the
FluidR3 statement above (which names bells/choir/organ, not e.g.
the dracula/beast/wolf-howl clips). Some of these are likely
synthesised/generated by `data/dev/tools/` scripts — if so, saying
so per group closes them; until then they are UNKNOWN.

## Music — `data/sound/music/` (27 .ogg, all referenced by code)

- `dusk/` 2, `harrow/` 1, `castle/` 3, `dracula/` 3: FluidR3 GM
  (MIT) per `sound/monsters/CREDITS.txt` (see above).
- **UNKNOWN:** `town/` 5 (Elderfen 1–2, dunewatch, frosthaven,
  aetherion), `overworld/` 5, `combat/` 4, `dungeon/` 2,
  `login.ogg`, `title.ogg` (18 tracks). `cl_music.qc` mentions
  `tools/audio/town_music.py` for the three town themes, suggesting
  generated in-house: **VERIFY** and record it here if so.

## Textures, graphics, fonts, sky

- `data/textures/` 646 files. Credited: Aetherion city textures
  (ambientCG Rock029, CC0 — `city_credits.txt`) and Sunscar desert
  (ambientCG Ground097/Ground031/Rock029, CC0 —
  `desert_credits.txt`). The other ~640 (incl. `town1/` 44,
  `particles/` 194, `pad/` 23): **UNKNOWN**.
- `data/gfx/` 307 (icons 293): **UNKNOWN**.
- `data/env/` 12 skybox faces (`nightsky_*`, `skyworld_*`): **UNKNOWN**.
- `data/fonts/trpg.ttf` 1: **UNKNOWN — fonts are the classic
  licence trap; identify this one before public ship.**
- `data/progs/` 18 (HUD png, `flame.mdl`, `s_light.spr`,
  `targetdot.spr`): **UNKNOWN** (`.mdl`/`.spr` formats suggest
  possible Quake-era origin: VERIFY).
- `data/particles/` 4, `data/scripts/` 24 `.shader`,
  `data/glsl/` 51: presumed Tremor-authored, **VERIFY** no
  third-party shader code is embedded.

## World geometry

- `data/bsps/` 87 .bsp + `data/maps/` 5 .bsp, terrain pk3s
  (`world.pk3`, `world2.pk3`, `world3.pk3`, `wargames.pk3`):
  Tremor-authored maps/terrain (sources in `data/dev/bsps/`), but
  BSPs embed textures — texture provenance above applies inside
  them too.
- `data/vulkan/` 330 `.fvb` compiled shader blobs: built from
  `data/glsl/` by the engine toolchain; no separate licence, but
  see the glsl VERIFY above.

## Closing the unknowns (checklist for Jeremy / Claude)

1. zombie/skeleton/spider model packs (20 files with variants).
2. The uncredited model bulk (~495 .glb) — original vs pack, per group.
3. Mixamo animation terms; FTE engine + SUI licence texts into repo.
4. `trpg.ttf` font identity/licence.
5. Uncredited sound groups (216 wav + the non-FluidR3 part of `dusk/` 45) + 18 music tracks — generated
   in-house (name the tool/script) or sourced (name licence).
6. Textures/gfx/env/progs provenance; FluidR3 MIT attribution text.
7. Resolve the `prop_*` double-credit and stale `weapon_*.glb` line
   in `pack_credits.txt`.

Until then: **licensing is inventoried, not cleared. Do not ship
publicly on the strength of this file.**
