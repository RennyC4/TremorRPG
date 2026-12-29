# GEAR of the Duskmarch (job: story) - names, slots, levels, power, source, line. Not made yet: item files, icons and models are for the gear helper.
Loot tables (ltb), quest rewards and Tibor's shop already use exactly these names; Loot_FillChest skips an unknown name with a line in the console, but a **quest reward that does not exist can never be handed in**:

**Needed for quests:** Bloodforged Boots, Bloodforged Gloves, Bloodforged Shoulders, Firebeard Maul, Garlic Tonic, Huntsman Tally, Kindred Ring, Mere Glass, Nightsteel Boots, Nightsteel Bow, Nightsteel Dagger, Nightsteel Gloves, Nightsteel Greaves, Nightsteel Helmet, Nightsteel Shield, Nightsteel Shoulders, Ninth Chapter, Oathkeeper Ring, Red Thread, Signet of the Count, Stitched Gloves, Vial of Blood. (Vial of Blood and Garlic Tonic come from the infection job.)

Power measured against: Titan (50) sword 34 - 54, armor set 110; Aether (60) sword 38 - 60, set 123; giants (90) Cinderfang 48 - 74, Hillbreaker 106 - 150, Starfall 40 - 64, Cinderwing Cape 20. Proportions as in tools/balance/weapons.py: dagger 41 %, whip 47 %, maul 215 %, bow 76 % of a sword's average hit; speeds, stamina and lengths as in the tier before.
Keep the words Maul, Whip, Dagger, Sword, Bow, Shield in the names: the code looks for them (Is_Maul, Is_Whip). Minute Hand is a sword without the word: attack_type=1, check Item_EquipSlot.

## Tier Nightsteel, level 80 (road, Harrow, Field of Stakes, cliff)
Look: near black steel with silver inlay and silver edges, moonlight blue sheen, small crosses and thorns; Petru's work. price= (what a shop pays) sword 7000, armor 21000, others in the proportions of Aether. Set 139 armor.

| item | power | line |
|---|---|---|
| Nightsteel Sword | 43 - 68 | Black iron with old silver folded into it. It sings a little when it gets dark. |
| Nightsteel Dagger | 11 - 34 | For one of them, from close up. |
| Nightsteel Whip | 16 - 35 | Silver barbs, one for every name on a wall in Harrow. |
| Nightsteel Maul | 97 - 141 | Petru calls it a door knocker. |
| Nightsteel Bow | 32 - 51 | It was strung by candlelight. There is no other kind. |
| Nightsteel Shield | block 54 | Polished like a mirror. Some of them stop to look, and there is nothing there. |
| Nightsteel Armor | armor 35 | Silver over the heart, twice as thick at the neck. |
| Nightsteel Helmet | armor 26 | With a high collar, for obvious reasons. |
| Nightsteel Greaves | armor 27 | They have knelt in a great many graveyards. |
| Nightsteel Shoulders | armor 27 | A silver nail in every rivet. |
| Nightsteel Boots | armor 16 | Quiet, for iron. |
| Nightsteel Gloves | armor 8 | Good for holding things that would rather not be held. |

## Tier Bloodforged, level 95 (Castle Dracula only)
Look: black plate with deep red enamel and gold edges, bat wing shapes, a faint red glow in the seams; the castle's own work. price= (what a shop pays) sword 11000, armor 33000, others in the proportions of Aether. Set 155 armor.

| item | power | line |
|---|---|---|
| Bloodforged Sword | 48 - 76 | It is never quite dry, and it never rusts. |
| Bloodforged Dagger | 12 - 38 | It was made to be polite with. |
| Bloodforged Whip | 18 - 40 | The leather is not leather. |
| Bloodforged Maul | 109 - 157 | The castle smith had all the time in the world. |
| Bloodforged Bow | 38 - 62 | The string hums when somebody nearby is frightened. |
| Bloodforged Shield | block 60 | The dragon on it looks the other way every time. |
| Bloodforged Armor | armor 39 | It fits everybody. It has had practice. |
| Bloodforged Helmet | armor 29 | You can hear your own heart in it. |
| Bloodforged Greaves | armor 30 | Made for walking up to a throne. |
| Bloodforged Shoulders | armor 30 | The wings on them were folded by hand. |
| Bloodforged Boots | armor 18 | No sound on any stair but the third. |
| Bloodforged Gloves | armor 9 | Red to the wrists. It does not come out. |

## Single pieces
| name | slot | level | power | compare | from | line |
|---|---|---|---|---|---|---|
| Red Thread | necklace | 5 | health regeneration +12 % | Bone Necklace 10 % | quest night_03_daughter | It was tied round her wrist. A lady gave it to her. |
| Kindred Ring | ring | 36 | melee +7 %, health regeneration +15 % | between Tidebell Ring and Sunless Signet | quest blood_04_ask (vampires) | Warm for you, cold for everybody else. |
| Huntsman Tally | necklace | 70 | ranged +10 %, stamina +15 % | Barrow Seal 9 / 20 | Ulfgrim, quest night_12_howl | Eleven notches, and a smooth place. |
| Huntsman Cape | cape | 70 | armor 17 | Titanforged 14, Cinderwing 20 | Ulfgrim | Somebody has sewn small pockets inside, at the height of a child. |
| Mere Glass | necklace | 78 | spells +12 %, mana regeneration +25 % | Heart of the Forge / Star of Ysmere | Mother Vesna, quest night_14_vesna | Whatever it shows, it is not you. |
| Oathkeeper Ring | ring | 84 | defense +7 %, health regeneration +25 % | Knuckle of Grumhold 8 / 30 | Sir Karel, quest night_15_karel | He asked for help once. |
| Stakewall Shield | shield | 84 | block 57 | Nightsteel 54, Bloodforged 60 | Sir Karel | Cut from the field. Do not lean on it. |
| Porter Ring | ring | 92 | gold +12 %, melee +8 % | Fortune Ring 8 | The Gatekeeper | Paid in full. |
| Gatekeeper Maul | maul | 92 | 104 - 150, 1.9 s, 48 stamina, length 80 | Hillbreaker 106 - 150 | The Gatekeeper | Made for doors. It works on visitors. |
| Ninth Chapter | necklace | 95 | spells +13 %, experience +5 % |  | The Archivist, quest night_18_library | One page in a silver case. It is about you. |
| Stitched Gloves | gloves | 95 | armor 10 | Bloodforged 9 | The Unfinished, quest night_19_cellar | Eleven fingers. Nobody knows why. |
| Minute Hand | sword | 96 | 50 - 78, 1 s, 25 stamina, length 68 | Cinderfang 48 - 74 | The Bell Reaper | For once, it is four minutes early. |
| Lexxi Crown | helmet | 95 | armor 31 | Bloodforged 29 | the brides | She came for it. She would do it again. |
| Mircalla Dagger | dagger | 95 | 13 - 40, .4 s, 10 stamina, length 40 | Bloodforged 12 - 38 | the brides | She won the bet. |
| Bloodline Whip | whip | 98 | 20 - 43, .55 s, 13 stamina, length 110 | Bloodforged 18 - 40 | Dracula | Every barb is an ancestor. |
| Cape of the Count | cape | 98 | armor 23 | Cinderwing 20 | Dracula | Black outside, red inside. It hangs still in any wind. |
| Signet of the Count | ring | 98 | melee +12 %, health regeneration +30 % | Embergrip 9 / 20 | Dracula, quest night_22_count | He always kept his word. That was the worst of it. |
| Heart of the Night | necklace | 98 | defense +9 %, stamina +25 % | Knuckle of Grumhold 8 / 30 | Dracula | It beats once a day, at four minutes to sunrise. |
| Firebeard Maul | maul | 98 | 112 - 160, 1.9 s, 48 stamina, length 82 | Hillbreaker 106 - 150 | quest night_23_warm | There is a pale mark on the handle, where a ribbon used to be. |

Looks: Red Thread and Huntsman Tally are plain things on a string. Mere Glass: a drop shaped hand mirror, dark red glass. Signet of the Count: black stone, dragon. Heart of the Night: a small clock without a face.
Firebeard Maul: the hammer of quazzon_m.glb without the ribbon and without fire. Gatekeeper Maul: an iron bound beam. Minute Hand: the clock's hand, as long as a sword, with a filigree tip. Cape of the Count: high collar.
Jewelry: add the lines to Jewel_Effect and Item_EquipSlot (enums.qc). Best case for one player with the pieces here: rings melee +20 %, together with Embergrip instead of the Porter Ring +21 %.
Smithing (idea, not needed): Petru's forge makes Nightsteel at smithing 250 from Titan Ore + 1 Tarnished Locket (the silver); Bloodforged only drops, like the Titan weapons.
