// editor_ents.qc - CSAddon entity editor (Tremor RPG Batch A+B, UI Phase 1)
//
// UI: left panel = searchable grouped spawn palette / entity list tabs,
// right panel = grouped inspector (Identity/Transform/Stats) + Advanced
// raw-keys toggle. Panel clicks are swallowed by the ca_ui rect registry
// (wrap_InputEvent) and never fall through to select/place in the world.
// Tab toggles panels, ? opens the shortcut overlay (shell, csaddon.qc).
//
// Keys (ENTITIES mode, not editing text):
//   LMB            select entity (click inspector field to edit that key)
//   P              spawn palette tab (overworld: ghost live placement, click places,
//                  Shift+click stamps, Esc cancels; elsewhere inserts into map list)
//   M / I          move selected to mouse point / clone selected to mouse point
//   , / .          rotate yaw -15 / +15 deg (syncs angles + angle)
//   Arrows         nudge XY by grid step      PgUp/PgDn  nudge Z (panel hover: scroll list)
//   G / Shift+G    toggle grid snap / cycle grid size 1,8,16,32,64
//   Backspace/Del  delete (two-press confirm within 3s; Esc/other key disarms)
//   Ctrl+Z/Ctrl+Y  undo / redo (aliases U / Shift+U), 64-step ring
//   X / Shift+X    export all / selected only to data/data/csaddon_<map>.ent (fopen sandbox)
//                  (existing file: press again within 5s to overwrite)
//   Mouse wheel    scroll key list (panel hovered)
//   Esc            cancel edit / close palette / disarm delete / deselect
// Text editing is buffered: typing never multicasts or precaches. Enter (or
// clicking another field) commits once, Esc reverts. Quote/backslash/newline
// in a key or value are rejected on commit: the .ent/tokenize round-trip
// cannot represent them reliably, so they would corrupt the entity.
// selectedent -1 = no map entity selected (0 is worldspawn, never a
// selection). worldspawn can never be moved/cloned/deleted/selected.

#define EE_PANELW 260
#define EE_MAXKEYS 160
#define EE_UNDO_MAX 64

var int selectedent = -1;	//map entity index, -1 = none (never 0/worldspawn)
static entity tempent;		//preview/trace scratch ent; spawn via ee_ensure_tempent()
static string editkey;		//original key being edited ("" = new key not yet named)
static string editbuf;		//buffered text; the entity is untouched until commit
static int editfieldtype;	//0 = not editing. 1 = editing the fieldname. 2 = editing the value
static int editcursor;		//cursor position inside editbuf
static string editbefore;	//snapshot taken when text editing started (for undo)
var int editbeforeent = -1;
static float ee_edit_dirty;	//entity mutated mid-edit (key rename) and not yet committed
static int panel_scroll;
static float palette_open;
float editor_ents_dirty;	//unsaved map-entity edits; cleared by export/reload
static float ee_left_tab;	//0 = palette, 1 = entity list
static float ee_advanced;	//inspector: raw keys instead of grouped fields
static float ee_pal_scroll;
static float ee_list_scroll;
static float ee_insp_scroll;
static string ee_pal_search_seen;
static string ee_list_search_seen;
var int delete_armed_ent = -1;	//entity index armed for delete, -1 = none
static float delete_armed_until;
var float grid_snap = 1;
var float grid_size = 16;
static string statusmsg;
static float status_until;
static string ee_lastmap;
static string ee_dlg_cache_name;
static float ee_dlg_cache_ok;
static float ee_export_armed_until;	//overwrite confirm window for ee_export
static string ee_export_armed_name;
static string ee_model_warn_seen;	//last model path warned about (dedupe)

float() ee_finish_edit;		//defined with the text-editing code below
void() ee_cancel_edit;

//--- LOCAL live placement (sv_placed.qc): ghost + placed markers ---
// Placed entities are real server entities persisted to
// data/area_ents/elderfen/placed.ent; they are NOT part of the map entity
// list above, so selection/undo/delete for them is a separate namespace.
var int ee_ghost_tmpl = -1;		// palette template being ghost-placed, -1 = none
static float ee_ghost_yaw;
static vector ee_ghost_pos;
static float ee_ghost_valid;
var int ee_placed_sel = -1;		// server placed_id selected, -1 = none
var int ee_placed_delete_armed = -1;
static float ee_placed_delete_until;
static string ee_placed_map;	// map the placed list was requested for
static float ee_placed_move_due;	// debounce deadline for nudge/rotate PlaceMove
static int ee_pending_tmpl;		// last PlaceEnt sent, for undo once acked
static vector ee_pending_org;
static float ee_pending_yaw;
static float ee_pending_valid;

typedef struct
{
	int id;
	int tmpl;
	vector org;
	float yaw;
	string keys;	//inner .ent key text from server (inspector values)
} ee_placed_t;
static ee_placed_t ee_placed[1000];
static int ee_nplaced;

//placed undo: kind 1 = placed (undo deletes), 2 = deleted (undo re-places),
//3 = moved/rotated (undo moves back to org/yaw),
//4 = key edited (undo re-sends PlaceSetKey with the old value)
typedef struct
{
	int kind;
	int id;
	int tmpl;
	vector org;
	float yaw;
	string key;
	string value;
} ee_pundo_t;
static ee_pundo_t ee_pundo[64];
static int ee_pundo_count;

typedef struct
{
	//quick access for rendering.
	float modelindex;
	float isbsp;
	float alpha;
	vector colourmod;
	vector org;
	vector ang;
	vector mins;
	vector maxs;
	float scale;

	trisoup_simple_vert_t bboxverts[8];

	//full data
	hashtable fields;
} entedit_t;

int bbox_line_idxs[] =
{
	0,2, 2,3, 3,1, 1,0,
	4,6, 6,7, 7,5, 5,4,
	0,4, 3,7, 2,6, 1,5
};

static entedit_t *editents;
static int numents;
static int editents_cap;

struct
{
	string classn;
	string model;
	vector colour;
	vector mins, maxs;
	float spawnflags_match;
	float spawnflags_mask;
} entclasses[] =
{
	//--- Tremor RPG classes (real models/bboxes from server spawn funcs) ---
	{"set_npc",			"models/merchant_m.glb",	'0 0.8 1',	'-16 -16 0',	'16 16 56'},
	{"set_monster",			"models/bandit_m.glb",		'1 0.2 0.2',	'-16 -16 0',	'16 16 56'},
	{"set_ally",			"models/guard.glb",		'0.2 1 0.4',	'-16 -16 0',	'16 16 56'},
	{"set_chest",			"models/treasure_chest.glb",	'1 0.8 0',	'-22 -16 0',	'22 16 32'},
	{"set_bonfire",			"models/bonfire.glb",		'1 0.5 0',	'-16 -16 0',	'16 16 80'},
	{"set_prop",			0,				'0.6 0.3 1',	'-32 -32 0',	'32 32 64'},
	{"misc_tree",			"models/tree.glb",		'0 0.7 0',	'-16 -16 0',	'16 16 100'},
	{"misc_tree2",			"models/tree2.glb",		'0.4 0.6 0.2',	'-12 -12 0',	'12 12 100'},
	{"misc_ore_copper",		"models/ore_copper.glb",	'0.8 0.5 0.2',	'-16 -16 0',	'16 16 48'},
	{"misc_fishing_node",		"models/fishschool.glb",	'0 0.5 1',	'-64 -64 -64',	'64 64 64'},
	{"misc_barrel",			"models/barrel.glb",		'0.7 0.45 0.2',	'-14 -14 0',	'14 14 28'},
	{"misc_model",			0,				'1 1 1',	'-16 -16 0',	'16 16 32'},
	{"misc_walltorch1",		"models/walltorch1.glb",	'1 0.6 0.1',	'-8 -8 -16',	'8 8 16'},
	{"misc_walltorch2",		"models/walltorch2.glb",	'1 0.6 0.1',	'-8 -8 -16',	'8 8 16'},
	{"set_dlight",			0,				'1 1 0',	'-8 -8 -8',	'8 8 8'},
	{"part_fountain",		0,				'0 0.7 1',	'-16 -16 0',	'16 16 32'},
	{"trigger_zone",		0,				'0.5 0.5 0.5',	'-32 -32 -32',	'32 32 32'},
	{"trigger_changelevel",		0,				'0.5 0.5 0.5',	'-32 -32 -32',	'32 32 32'},
	{"worldspawn",			0,				'0 0 0',	'-32 -32 -32',	'32 32 32'},
	//--- vanilla Quake classes ---
	{"info_player_start", 			"progs/player.mdl",	'0 1 0',	'-16 -16 -24',	'16 16 32'},
	{"info_player_start", 			"progs/player.mdl",	'1 0 0',	'-16 -16 -24',	'16 16 32'},
	{"info_player_start2",			"progs/player.mdl",	'1 0 0',	'-16 -16 -24',	'16 16 32'},
	{"info_player_deathmatch",		"progs/player.mdl",	'1 0 1',	'-16 -16 -24',	'16 16 32'},
	{"info_player_coop", 			"progs/player.mdl",	'1 0 1',	'-16 -16 -24',	'16 16 32'},

	{"item_armor1", 			"progs/armor.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"item_armor2", 			"progs/armor.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"item_armorInv", 			"progs/armor.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},

	{"weapon_supershotgun", 		"progs/g_shot.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"weapon_nailgun", 			"progs/g_nail.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"weapon_supernailgun", 		"progs/g_nail2.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"weapon_grenadelauncher",		"progs/g_rock.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"weapon_rocketlauncher", 		"progs/g_rock2.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},
	{"weapon_lightning", 			"progs/g_light.mdl",	'0 0.5 0.8',	'-16 -16 0',	'16 16 56'},

	{"item_key1", 				"progs/w_s_key.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},
	{"item_key2", 				"progs/w_g_key.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},
	{"item_sigil", 				"progs/end1.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},

	{"item_artifact_invulnerability", 	"progs/invulner.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},
	{"item_artifact_envirosuit", 		"progs/suit.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},
	{"item_artifact_invisibility", 		"progs/invisibl.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},
	{"item_artifact_super_damage", 		"progs/quaddama.mdl",	'0 0.5 0.8',	'-16 -16 -24',	'16 16 32'},



//	{"func_button",				"*",			'0 .5 .8', 	?
//	{"trigger_changelevel",			"*",			'0.5 0.5 0.5'	? //NO_INTERMISSION
//	{"func_door",				"*",			'0 .5 .8,'		? //START_OPEN x DOOR_DONT_LINK GOLD_KEY SILVER_KEY TOGGLE
//	{"func_door_secret",			"*",			'0 .5 .8',		? //open_once 1st_left 1st_down no_shoot always_shoot
//	{"trigger_portaldespawn",		"*",			'.5 .5 .5',	?
//	{"func_wall",				"*",			'0 .5 .8', 	?
//	{"func_illusionary",			"*",			'0 .5 .8',		?
//	{"func_episodegate",			"*",			'0 .5 .8',		? //E1 E2 E3 E4
//	{"func_bossgate",			"*",			'0 .5 .8',		?
//	{"func_plat",				"*",			'0 .5 .8'		? PLAT_LOW_TRIGGER
//	{"func_train",				"*",			'0 .5 .8'		?
//	{"trigger_multiple",			"*",			'.5 .5 .5' 	? notouch
//	{"trigger_once",			"*",			'.5 .5 .5' 	? notouch
//	{"trigger_secret",			"*",			'.5 .5 .5' 	?
//	{"trigger_counter",			"*",			'.5 .5 .5' 	? nomessage
//	{"trigger_teleport",			"*",			'.5 .5 .5' 	? PLAYER_ONLY SILENT
//	{"trigger_setskill",			"*",			'.5 .5 .5' 	?
//	{"trigger_onlyregistered",		"*",			'.5 .5 .5' 	?
//	{"trigger_hurt",			"*",			'.5 .5 .5' 	?
//	{"trigger_push",			"*",			'.5 .5 .5' 	? PUSH_ONCE
//	{"trigger_monsterjump",			"*",			'.5 .5 .5', 	?
//	{"trigger_motionsickness",		"*",			'.5 .5 .5', 	?
//	{"worldspawn",				"*",			'0 0 0) ?

	{"path_corner",				0,			'0.5 0.3 0', 	'-8 -8 -8',	'8 8 8'},
	{"event_lightning",			0,			'0 1 1', 	'-16 -16 -16',	'16 16 16'},
	{"info_intermission",			0,			'1 0.5 0.5', 	'-16 -16 -16',	'16 16 16'},
	{"misc_portalspawn",			0,			'.5 .5 .5', 	'-8 -8 -8',	'8 8 8'},
	{"noclass",				0,			'0 0 0', 	'-8 -8 -8',	'8 8 8'},
	{"item_health",				"maps/b_bh25.bsp",	'.3 .3 1', 	'0 0 0',	'32 32 32'}, //rotten megahealth
	{"item_shells",				"maps/b_shell0.bsp",	'0 .5 .8', 	'0 0 0',	'32 32 32'}, //big
	{"item_spikes",				"maps/b_nail0.bsp",	'0 .5 .8', 	'0 0 0',	'32 32 32'}, //big
	{"item_rockets",			"maps/b_rock0.bsp",	'0 .5 .8', 	'0 0 0',	'32 32 32'}, //big
	{"item_cells",				"maps/b_batt0.bsp",	'0 .5 .8', 	'0 0 0',	'32 32 32'}, //big
	{"item_weapon",				0,			'0 .5 .8', 	'0 0 0',	'32 32 32'}, //shotgun rocket spikes big
	{"info_null",				0,			'0 0.5 0', 	'-4 -4 -4',	'4 4 4'},
	{"info_notnull",			0,			'0 0.5 0', 	'-4 -4 -4',	'4 4 4'},
	{"light",				0,			'0 1 0', 	'-8 -8 -8',	'8 8 8'}, //START_OFF
	{"light_fluoro",			0,			'0 1 0', 	'-8 -8 -8',	'8 8 8'},//START_OFF
	{"light_fluorospark",			0,			'0 1 0', 	'-8 -8 -8',	'8 8 8'},
	{"light_globe",				0,			'0 1 0', 	'-8 -8 -8',	'8 8 8'},
	{"light_torch_small_walltorch",		0,			'0 .5 0', 	'-10 -10 -20',	'10 10 20'},
	{"light_flame_large_yellow",		0,			'0 1 0', 	'-10 -10 -12',	'12 12 18'},
	{"light_flame_small_yellow",		0,			'0 1 0', 	'-8 -8 -8',	'8 8 8'}, //START_OFF
	{"light_flame_small_white",		0,			'0 1 0', 	'-10 -10 -40',	'10 10 40'}, //START_OFF
	{"misc_fireball",			0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'},
	{"misc_explobox",			0,			'0 .5 .8', 	'0 0 0',	'32 32 64'},
	{"misc_explobox2",			0,			'0 .5 .8', 	'0 0 0',	'32 32 64'},
	{"trap_spikeshooter",			0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'}, //superspike laser
	{"trap_shooter",			0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'}, //superspike laser
	{"air_bubbles",				0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'},
	{"viewthing",				0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'},
	{"ambient_suck_wind",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_drone",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_flouro_buzz",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_drip",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_comp_hum",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_thunder",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_light_buzz",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_swamp1",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"ambient_swamp2",			0,			'0.3 0.1 0.6', 	'-10 -10 -8',	'10 10 8'},
	{"misc_noisemaker",			0,			'1 0.5 0', 	'-10 -10 -10',	'10 10 10'},
	{"misc_teleporttrain",			0,			'0 .5 .8', 	'-8 -8 -8',	'8 8 8'},
	{"trigger_relay",			0,			'.5 .5 .5', 	'-8 -8 -8', 	'8 8 8'},
	{"info_teleport_destination",		0,			'.5 .5 .5', 	'-8 -8 -8', 	'8 8 32'},

	{"monster_boss",			"progs/boss.mdl",	'1 0 0', 	'-128 -128 -24','128 128 256'},
	{"monster_hell_knight",			"progs/hknight.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 40'}, //Ambush
	{"monster_demon1",			"progs/demon.mdl",	'1 0 0', 	'-32 -32 -24',	'32 32 64'}, //Ambush
	{"monster_dog",				"progs/dog.mdl",	'1 0 0', 	'-32 -32 -24',	'32 32 40'}, //Ambush
	{"monster_enforcer",			"progs/enforcer.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 40'}, //Ambush
	{"monster_fish",			"progs/fish.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 24'}, //Ambush
	{"monster_ogre",			"progs/ogre.mdl",	'1 0 0', 	'-32 -32 -24', 	'32 32 64'}, //Ambush
	{"monster_oldone",			"progs/oldone.mdl",	'1 0 0', 	'-16 -16 -24', 	'16 16 32'},
	{"monster_knight",			"progs/knight.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 40'}, //Ambush
	{"monster_shalrath",			"progs/shalrath.mdl",	'1 0 0', 	'-32 -32 -24',	'32 32 48'}, //Ambush
	{"monster_shambler",			"progs/shambler.mdl",	'1 0 0', 	'-32 -32 -24',	'32 32 64'}, //Ambush
	{"monster_army",			"progs/soldier.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 40'}, //Ambush
	{"monster_tarbaby",			"progs/tarbaby.mdl",	'1 0 0', 	'-16 -16 -24',	'16 16 24'}, //Ambush
	{"monster_wizard",			"progs/wizard.mdl",	'1 0 0', 	'-16 -16 -24', 	'16 16 40'}, // Ambush
	{"monster_zombie",			"progs/zombie.mdl",	'1 0 0', 	'-16 -16 -24', 	'16 16 32'} //Crucified ambush
};

//Spawn palette templates: tokenized key/value pairs, origin filled in on insert.
//Monster defaults copied from elderfen bandit / mines goblin placements.
struct
{
	string label;
	string keys;
} ee_templates[] =
{
	{"NPC shopkeeper (type 0)",	"classname set_npc model models/merchant_m.glb netname Keldran type 0 angle 0"},
	{"NPC banker (type 1)",		"classname set_npc model models/banker_m.glb netname Chadvar type 1 angle 0"},
	{"NPC lumber (type 2)",		"classname set_npc model models/lumberjack_m.glb netname Halvar type 2 angle 0"},
	{"NPC barber (type 3)",		"classname set_npc model models/barber_m.glb netname Barber type 3 angle 0"},
	{"Monster bandit",		"classname set_monster model models/bandit_m.glb angles \"0 0 0\" displayname Bandit monster_id bandit max_health 19 level 2 exp 50 exp_min 25 gold 10 gold_min 3 attack_power_min 5 attack_power_max 10 respawn_finished 20 speed 25 noise monsters/sight1.wav noise1 monsters/attack1.wav noise2 monsters/pain1.wav noise3 monsters/death1.wav attack_speed 0.8 attack_length 55 turn_speed 30 canbackstab 1 gender Male main_hand \"Rusty Dagger\" attack_type 2 dodge_chance 0.35 loottable bandit2"},
	{"Monster goblin",		"classname set_monster model models/goblin_m.glb angles \"0 0 0\" displayname Goblin monster_id goblin max_health 80 level 9 exp 115 exp_min 80 gold 32 gold_min 18 attack_power_min 31 attack_power_max 43 respawn_finished 720 speed 18 noise monsters/goblin_sight1.wav noise1 monsters/goblin_attack1.wav noise2 monsters/goblin_pain1.wav noise3 monsters/goblin_death1.wav attack_speed 2 attack_length 64 turn_speed 30 canbackstab 1 gender Male main_hand \"Broken Sword\" attack_type 1 dodge_chance 0.1 loottable goblin ai_leash_dist 320 ai_move_dist 128 sight_range 1020"},
	{"Ally guard",			"classname set_ally model models/guard.glb angle 0 displayname \"Elderfen Guard\" max_health 500 level 50 exp 1000 exp_min 500 gold 5000 gold_min 2500 attack_power_min 200 attack_power_max 400 speed 25 respawn_finished 120 attack_speed 1.5 attack_length 90 turn_speed 20 canbackstab 1 attack_type 1 off_hand \"Epic Guard Shield\""},
	{"Treasure chest",		"classname set_chest angles \"0 0 0\" gold 150 gold_min 75 loottable chest_mines respawn_finished 900"},
	{"Bonfire",			"classname set_bonfire angles \"0 0 0\""},
	{"Prop (BSP rocks)",		"classname set_prop model bsps/rocks1.bsp angles \"0 0 0\""},
	{"Tree",			"classname misc_tree angles \"0 0 0\""},
	{"Dead tree",			"classname misc_tree2 angles \"0 0 0\""},
	{"Copper ore",			"classname misc_ore_copper"},
	{"Fishing node",		"classname misc_fishing_node level 0"},
	{"Barrel",			"classname misc_barrel angle 0"},
	{"Misc model (candle)",		"classname misc_model model models/candle.glb angle 0"},
	{"Wall torch 1",		"classname misc_walltorch1 angle 0"},
	{"Wall torch 2",		"classname misc_walltorch2 angle 0"},
	{"Dynamic light",		"classname set_dlight style 1 color \"1 0.333 0\" light_lev 300 spawnflags 0"},
	{"Fountain particles",	"classname part_fountain"},
	{"Monster goblin chief",	"classname set_monster model models/goblin_chief_m.glb angles \"0 0 0\" displayname \"Goblin Chief\" monster_id goblin_chief max_health 240 level 16 exp 320 exp_min 220 gold 140 gold_min 90 attack_power_min 48 attack_power_max 64 respawn_finished 3600 speed 17 noise monsters/goblin_chief_sight1.wav noise1 monsters/goblin_chief_attack1.wav noise2 monsters/goblin_chief_pain1.wav noise3 monsters/goblin_chief_death1.wav attack_speed 1.4 attack_length 64 turn_speed 30 canbackstab 1 gender Male main_hand \"Wood Club\" off_hand \"Broken Buckler\" attack_type 3 dodge_chance 0.15 block_chance 0.25 blockvalue 4 loottable goblin_chief ai_leash_dist 384 ai_move_dist 64 sight_range 1020 spell_name thorn spell_power_min 16 spell_power_max 24 spell_range 460 spell_cooldown 10 spell_cast_time 1.6"},
	{"NPC wizard (Sarzac)",	"classname set_npc model models/wizard_f.glb netname Sarzac part_vfx 1 angle 0"},
	{"Chair",		"classname misc_model model models/chair1.glb angle 0"},
	{"Table",		"classname misc_model model models/table1.glb angle 0"},
	{"Bed",		"classname misc_model model models/bed.glb angle 0"},
	{"Stone bench",		"classname misc_model model models/stonebench.glb angle 0"},
	{"Sign",		"classname misc_model model models/sign.glb angle 0"},
	{"Candelabra",		"classname misc_model model models/candelabra.glb angle 0"},
	{"Ceiling lantern",		"classname misc_model model models/lanternceil.glb angle 0"},
	{"Ceiling chain",		"classname misc_model model models/chainceil.glb angle 0"},
};

//undo/redo: snapshot = reforment() text of the entity, "" = slot empty/deleted
typedef struct
{
	int ent;
	string before;
	string after;
} ee_undo_t;
static ee_undo_t ee_undo_stack[EE_UNDO_MAX];
static ee_undo_t ee_redo_stack[EE_UNDO_MAX];
static int ee_undo_count;
static int ee_redo_count;

void(string msg) ee_status =
{
	statusmsg = msg;
	status_until = gettime(0) + 4;
	print(msg);
	print("\n");
};

//tempent must be a real spawned entity before any setmodel/setorigin/
//addentity/trace use: the null entity is world, and mutating world would
//corrupt the map. Returns FALSE if spawn failed (tempent is still world),
//in which case callers must not touch tempent at all.
float() ee_ensure_tempent =
{
	if (!tempent)
		tempent = spawn();
	if (tempent == world)
		return FALSE;
	return TRUE;
};

void() ee_clear_edit =
{
	editfieldtype = 0;
	editkey = "";
	editbuf = "";
	editcursor = 0;
	editbefore = "";
	editbeforeent = -1;
	ee_edit_dirty = FALSE;
};

//characters the quoted key/value round-trip (reforment -> tokenize,
//export -> parseentitydata) cannot represent reliably
float(string txt) ee_has_badchars =
{
	local int i, n;
	local float c;
	n = strlen(txt);
	for (i = 0; i < n; i++)
	{
		c = txt[i];
		if (c == '"')
			return TRUE;
		if (c == 92)
			return TRUE;	//backslash
		if (c < 32)
			return TRUE;	//newline/tab/cr/other control
	}
	return FALSE;
};

//best-effort escaping for pre-existing map data that already contains
//bad chars; new edits reject them instead (see ee_has_badchars)
string(string txt) ee_escape =
{
	txt = strreplace("\\", "\\\\", txt);
	txt = strreplace("\"", "\\\"", txt);
	txt = strreplace("\n", "\\n", txt);
	txt = strreplace("\t", "\\t", txt);
	txt = strreplace("\r", "\\r", txt);
	return txt;
};

//key names: letters, digits, underscore, dot, dash (no spaces/quotes)
float(string key) ee_keyname_ok =
{
	local int i, n;
	local float c;
	n = strlen(key);
	if (n == 0)
		return FALSE;
	for (i = 0; i < n; i++)
	{
		c = key[i];
		if (c >= 'a')
		{
			if (c <= 'z')
				continue;
		}
		if (c >= 'A')
		{
			if (c <= 'Z')
				continue;
		}
		if (c >= '0')
		{
			if (c <= '9')
				continue;
		}
		if (c == '_')
			continue;
		if (c == '.')
			continue;
		if (c == '-')
			continue;
		return FALSE;
	}
	return TRUE;
};

string(entedit_t *ent, string key) ee_get =
{
	local __variant v;
	local string s;
	if (!ent)
		return "";
	if (!ent->fields)
		return "";
	v = hash_get(ent->fields, key);
	if (v == __NULL__)
		return "";
	s = v;
	return s;
};

void(entedit_t *ent, string key, string value) ee_set =
{
	if (!ent)
		return;
	if (!ent->fields)
		ent->fields = hash_createtab(12, EV_STRING);
	hash_delete(ent->fields, key);
	hash_add(ent->fields, key, value);
};

float(int idx) ee_valid =
{
	if (idx < 0)
		return FALSE;
	if (idx >= numents)
		return FALSE;
	if (!editents[idx].fields)
		return FALSE;
	return TRUE;
};

float(int idx) ee_is_worldspawn =
{
	if (idx == 0)
		return TRUE;
	if (!ee_valid(idx))
		return FALSE;
	if (ee_get(&editents[idx], "classname") == "worldspawn")
		return TRUE;
	return FALSE;
};

float(string classn) ee_known_class =
{
	local int i;
	if (classn == "")
		return FALSE;
	for (i = 0; i < entclasses.length; i++)
	{
		if (classn == entclasses[i].classn)
			return TRUE;
	}
	//brush/trigger classes are valid map entities even without a preview entry
	if (substring(classn, 0, 5) == "func_")
		return TRUE;
	if (substring(classn, 0, 8) == "trigger_")
		return TRUE;
	if (substring(classn, 0, 5) == "info_")
		return TRUE;
	if (substring(classn, 0, 6) == "light_")
		return TRUE;
	return FALSE;
};

float(string key) ee_numeric_key =
{
	if (key == "origin") return TRUE;
	if (key == "angles") return TRUE;
	if (key == "angle") return TRUE;
	if (key == "type") return TRUE;
	if (key == "level") return TRUE;
	if (key == "health") return TRUE;
	if (key == "max_health") return TRUE;
	if (key == "exp") return TRUE;
	if (key == "exp_min") return TRUE;
	if (key == "gold") return TRUE;
	if (key == "gold_min") return TRUE;
	if (key == "speed") return TRUE;
	if (key == "attack_power_min") return TRUE;
	if (key == "attack_power_max") return TRUE;
	if (key == "attack_speed") return TRUE;
	if (key == "attack_length") return TRUE;
	if (key == "attack_type") return TRUE;
	if (key == "turn_speed") return TRUE;
	if (key == "respawn_finished") return TRUE;
	if (key == "dodge_chance") return TRUE;
	if (key == "block_chance") return TRUE;
	if (key == "blockvalue") return TRUE;
	if (key == "canbackstab") return TRUE;
	if (key == "sight_range") return TRUE;
	if (key == "ai_leash_dist") return TRUE;
	if (key == "ai_move_dist") return TRUE;
	if (key == "scale") return TRUE;
	if (key == "alpha") return TRUE;
	if (key == "spawnflags") return TRUE;
	if (key == "light") return TRUE;
	if (key == "light_lev") return TRUE;
	if (key == "style") return TRUE;
	if (key == "music") return TRUE;
	if (key == "pvp") return TRUE;
	if (key == "spawnloc") return TRUE;
	if (key == "part_vfx") return TRUE;
	if (key == "frame") return TRUE;
	if (key == "wait") return TRUE;
	if (key == "delay") return TRUE;
	return FALSE;
};

//true if every char could be part of a number/vector (digits, sign, dot, exp, spaces)
float(string s) ee_is_numeric =
{
	local int i, n, digits;
	local float c;
	n = strlen(s);
	if (n == 0)
		return FALSE;
	for (i = 0; i < n; i++)
	{
		c = s[i];
		if (c >= '0')
		{
			if (c <= '9')
			{
				digits++;
				continue;
			}
		}
		if (c == '-')
			continue;
		if (c == '+')
			continue;
		if (c == '.')
			continue;
		if (c == ' ')
			continue;
		if (c == 'e')
			continue;
		if (c == 'E')
			continue;
		return FALSE;
	}
	if (!digits)
		return FALSE;
	return TRUE;
};

float(float v) ee_snap1 =
{
	if (!grid_snap)
		return v;
	if (grid_size <= 0)
		return v;
	return floor(v / grid_size + 0.5) * grid_size;
};

//snap XY only: snapping Z after settling on a floor sinks the entity
//into it (floor 100, grid 16 -> origin 96). Z comes from the floor
//trace or an explicit PgUp/PgDn step, never from the grid.
vector(vector v) ee_snapxy =
{
	return [ee_snap1(v[0]), ee_snap1(v[1]), v[2]];
};

void(int need) ee_grow =
{
	local entedit_t *newents;
	local int newcap;
	if (need <= 0)
		return;
	if (need <= editents_cap)
		return;
	newcap = need + 16;
	newents = memalloc(sizeof(entedit_t) * newcap);
	memfill8((__variant*)newents, 0, sizeof(entedit_t) * newcap);
	if (editents)
	{
		if (numents > 0)
			memcpy((__variant*)newents, (__variant*)editents, sizeof(entedit_t) * numents);
		memfree((__variant*)editents);
	}
	editents = newents;
	editents_cap = newcap;
};

string(entedit_t *ent) reforment =
{
	local string n = "";
	local string key, value;
	local int i;

	if (!ent)
		return n;
	if (!ent->fields)
		return n;

	for (i = 0; ; i++)
	{
		key = hash_getkey(ent->fields, i);
		if isnull(key)
			break;
		value = ee_get(ent, key);
		n = strcat(n, "\"", ee_escape(key), "\" \"", ee_escape(value), "\"\n");
	}
	return n;
};

void(entedit_t *ent) editor_ents_edited =
{
	editor_ents_dirty = TRUE;
	terrain_edit(TEREDIT_ENT_SET, ent - editents, reforment(ent));
};

//exists-ish check before precache: sane path + known extension, then
//fopen through the VFS. Precaching a half-typed or bogus path every
//keystroke was the old behaviour; now this only runs on commit/reload.
float(string mdl) ee_model_syntax_ok =
{
	local string ext;
	local int n;
	n = strlen(mdl);
	if (n < 5)
		return FALSE;
	if (substring(mdl, 0, 1) == "/")
		return FALSE;
	if (strstrofs(mdl, "..", 0) >= 0)
		return FALSE;
	if (ee_has_badchars(mdl))
		return FALSE;
	if (strstrofs(mdl, " ", 0) >= 0)
		return FALSE;
	ext = strtolower(substring(mdl, n - 4, 4));
	if (ext == ".glb")
		return TRUE;
	if (ext == ".mdl")
		return TRUE;
	if (ext == ".bsp")
		return TRUE;
	if (ext == ".spr")
		return TRUE;
	if (ext == ".md3")
		return TRUE;
	if (ext == ".iqm")
		return TRUE;
	return FALSE;
};

void(string mdl, string why, float quiet) ee_model_warn =
{
	if (ee_model_warn_seen == mdl)
		return;
	ee_model_warn_seen = mdl;
	if (quiet)
		print(sprintf("CSAddon ents: model %s %s, preview skipped\n", mdl, why));
	else
		ee_status(sprintf("Model %s %s - preview skipped, key kept", mdl, why));
};

//modelindex without touching tempent (getmodelindex precaches itself),
//so no caller can setmodel(world) by forgetting to spawn the scratch ent
float(string mdl, float quiet) modelindexforname =
{
	local float idx;
	local filestream fh;
	if (mdl == "")
		return 0;
	if (substring(mdl, 0, 1) == "*")
		return getmodelindex(mdl);	//inline BSP submodel, no file to check
	idx = getmodelindex(mdl, TRUE);	//already precached: no file check needed
	if (idx)
		return idx;
	if (!ee_model_syntax_ok(mdl))
	{
		ee_model_warn(mdl, "is not a plausible model path", quiet);
		return 0;
	}
	fh = fopen(mdl, FILE_READ);
	if (fh < 0)
	{
		ee_model_warn(mdl, "not found", quiet);
		return 0;
	}
	fclose(fh);
	idx = getmodelindex(mdl);
	if (!idx)
		ee_model_warn(mdl, "failed to load", quiet);
	return idx;
};

void(entedit_t *nent) editor_ents_updated =
{
	local string s, classn;
	local float ang, cs, sn, lx, ly;
	local int i, found;

	if (!nent)
		return;
	if (!nent->fields)
	{
		nent->modelindex = 0;
		nent->mins = '-8 -8 -8';
		nent->maxs = '8 8 8';
		return;
	}

	s = ee_get(nent, "alpha");
	if (s == "")
		nent->alpha = 0;
	else
		nent->alpha = stof(s);

	s = ee_get(nent, "scale");
	if (s == "")
		nent->scale = 1;
	else
	{
		nent->scale = stof(s);
		if (nent->scale == 0)
			nent->scale = 1;
	}

	//origin
	s = ee_get(nent, "origin");
	if (s != "")
		nent->org = stov(s);
	else
		nent->org = '0 0 0';

	//angles wins, angle is the fallback (most Tremor placements use one or the other)
	s = ee_get(nent, "angles");
	if (s != "")
		nent->ang = stov(s);
	else
	{
		ang = stof(ee_get(nent, "angle"));
		if (ang == -1)
			nent->ang = [90, 0, 0];
		else if (ang == -2)
			nent->ang = [-90, 0, 0];
		else
			nent->ang = [0, ang, 0];
	}

	//classname defaults for bbox/colour, and preview model if no model key
	classn = ee_get(nent, "classname");
	nent->mins = '-16 -16 0';
	nent->maxs = '16 16 32';
	nent->colourmod = '1 0 1';	//magenta = unknown classname fallback cube
	found = FALSE;
	for (i = 0; i < entclasses.length; i++)
	{
		if (classn == entclasses[i].classn)
		{
			nent->colourmod = entclasses[i].colour;
			nent->mins = entclasses[i].mins;
			nent->maxs = entclasses[i].maxs;
			found = TRUE;
			break;
		}
	}

	//model key: any non-empty string is a model (no stof gate - "models/x.glb" is not numeric)
	nent->modelindex = 0;
	nent->isbsp = FALSE;
	s = ee_get(nent, "model");
	if (s != "")
	{
		nent->modelindex = modelindexforname(s, FALSE);
		if (substring(s, 0, 1) == "*")
			nent->isbsp = TRUE;
		else if (strlen(s) >= 4)
		{
			if (substring(s, strlen(s) - 4, 4) == ".bsp")
				nent->isbsp = TRUE;
		}
	}
	else if (found)
	{
		if (entclasses[i].model)
		{
			nent->modelindex = modelindexforname(entclasses[i].model, TRUE);
			if (nent->alpha == 0)
				nent->alpha = 0.7;
		}
	}

	//inline BSP submodels are already in world space; placed .bsp props keep their yaw
	if (substring(ee_get(nent, "model"), 0, 1) == "*")
		nent->ang = '0 0 0';

	//bbox verts, yaw-rotated so the box matches facing
	cs = cos(nent->ang[1] * 3.14159265 / 180);
	sn = sin(nent->ang[1] * 3.14159265 / 180);
	for (i = 0; i < 8; i++)
	{
		lx = (i & 1i) ? nent->maxs[0] : nent->mins[0];
		ly = (i & 2i) ? nent->maxs[1] : nent->mins[1];
		nent->bboxverts[i].st = (vec2){0, 0};
		nent->bboxverts[i].rgba = (vec4){nent->colourmod[0], nent->colourmod[1], nent->colourmod[2], nent->alpha ? nent->alpha : 1};
		nent->bboxverts[i].xyz[0] = nent->org[0] + lx * cs - ly * sn;
		nent->bboxverts[i].xyz[1] = nent->org[1] + lx * sn + ly * cs;
		nent->bboxverts[i].xyz[2] = nent->org[2] + ((i & 4) ? nent->maxs[2] : nent->mins[2]);
	}
};

//--- undo/redo -------------------------------------------------------------
void(int idx, string snap) ee_apply_snapshot =
{
	local entedit_t *ent;
	local int f, fcount;
	if (idx < 0)
		return;
	if (idx == 0)
	{
		if (snap == "")
			return;	//never delete worldspawn, even via undo
	}
	ee_grow(idx + 1);
	if (idx >= numents)
		numents = idx + 1;
	ent = &editents[idx];
	if (snap == "")
	{
		if (ent->fields)
			hash_destroytab(ent->fields);
		ent->fields = 0;
		ent->modelindex = 0;
		editor_ents_dirty = TRUE;
		terrain_edit(TEREDIT_ENT_SET, idx, __NULL__);
		if (selectedent == idx)
			selectedent = -1;
		if (delete_armed_ent == idx)
			delete_armed_ent = -1;
		return;
	}
	if (ent->fields)
		hash_destroytab(ent->fields);
	ent->fields = hash_createtab(12, EV_STRING);
	fcount = tokenize(snap);
	for (f = 0; f + 1 < fcount; f += 2)
		ee_set(ent, argv(f), argv(f + 1));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
};

void(int idx, string before) ee_commit =
{
	local string after;
	local int i;
	if (idx < 0)
		return;
	if (!ee_valid(idx))
		after = "";
	else
		after = reforment(&editents[idx]);
	if (after == before)
		return;
	if (ee_undo_count >= EE_UNDO_MAX)
	{
		for (i = 1; i < EE_UNDO_MAX; i++)
			ee_undo_stack[i - 1] = ee_undo_stack[i];
		ee_undo_count = EE_UNDO_MAX - 1;
	}
	ee_undo_stack[ee_undo_count].ent = idx;
	ee_undo_stack[ee_undo_count].before = before;
	ee_undo_stack[ee_undo_count].after = after;
	ee_undo_count++;
	ee_redo_count = 0;
};

void() ee_undo =
{
	local ee_undo_t u;
	ee_ensure_tempent();
	if (editfieldtype)
		ee_cancel_edit();
	if (ee_undo_count <= 0)
	{
		ee_status("Nothing to undo");
		return;
	}
	ee_undo_count--;
	u = ee_undo_stack[ee_undo_count];
	if (ee_redo_count < EE_UNDO_MAX)
	{
		ee_redo_stack[ee_redo_count] = u;
		ee_redo_count++;
	}
	ee_apply_snapshot(u.ent, u.before);
	ee_placed_sel = -1;
	delete_armed_ent = -1;
	if (ee_valid(u.ent))
	{
		if (u.ent > 0)
			selectedent = u.ent;
		else
			selectedent = -1;
	}
	else
		selectedent = -1;
	ee_status(sprintf("Undo ent %i", u.ent));
};

void() ee_redo =
{
	local ee_undo_t u;
	ee_ensure_tempent();
	if (editfieldtype)
		ee_cancel_edit();
	if (ee_redo_count <= 0)
	{
		ee_status("Nothing to redo");
		return;
	}
	ee_redo_count--;
	u = ee_redo_stack[ee_redo_count];
	if (ee_undo_count < EE_UNDO_MAX)
	{
		ee_undo_stack[ee_undo_count] = u;
		ee_undo_count++;
	}
	ee_apply_snapshot(u.ent, u.after);
	ee_placed_sel = -1;
	delete_armed_ent = -1;
	if (ee_valid(u.ent))
	{
		if (u.ent > 0)
			selectedent = u.ent;
		else
			selectedent = -1;
	}
	else
		selectedent = -1;
	ee_status(sprintf("Redo ent %i", u.ent));
};

//--- entity lifecycle ------------------------------------------------------
//returns 0 on failure; callers must check before dereferencing.
//ADD must never hand back 0 (worldspawn) or a live slot: overwriting
//either would wipe an existing entity's keys.
entedit_t*() editor_ents_new =
{
	local int nent;
	local entity oself;
	ee_ensure_tempent();
	oself = self;
	self = world;
	nent = terrain_edit(TEREDIT_ENT_ADD, "");
	self = oself;
	if (nent <= 0)
	{
		ee_status("Insert failed: terrain_edit ENT_ADD returned no slot");
		return 0;
	}
	if (nent > 100000)
	{
		ee_status("Insert failed: implausible entity slot from terrain_edit");
		return 0;
	}
	ee_grow(nent + 1);
	if (nent < numents)
	{
		if (editents[nent].fields)
		{
			ee_status(sprintf("Insert failed: slot %i already in use, left untouched", nent));
			return 0;
		}
	}
	if (nent >= numents)
		numents = nent + 1;
	if (editents[nent].fields)
		hash_destroytab(editents[nent].fields);
	editents[nent].fields = hash_createtab(12, EV_STRING);
	editents[nent].modelindex = 0;
	editents[nent].alpha = 0;
	editents[nent].scale = 1;
	return &editents[nent];
};

void(float num) editor_ents_delete =
{
	local string before;
	local int idx;
	idx = num;
	if (!ee_valid(idx))
		return;
	if (ee_is_worldspawn(idx))
	{
		ee_status("worldspawn cannot be deleted");
		return;
	}
	before = reforment(&editents[idx]);
	hash_destroytab(editents[idx].fields);
	editents[idx].fields = 0;
	editents[idx].modelindex = 0;
	editor_ents_dirty = TRUE;
	terrain_edit(TEREDIT_ENT_SET, idx, __NULL__);
	if (selectedent == idx)
		selectedent = -1;
	ee_clear_edit();
	delete_armed_ent = -1;
	ee_commit(idx, before);
	ee_status(sprintf("Deleted ent %i (Ctrl+Z undoes)", idx));
};

entedit_t*(entedit_t *o) editor_ents_clone =
{
	local int i, srcidx;
	local string key;
	local entedit_t *n;
	if (!o)
		return 0;
	if (!o->fields)
		return 0;
	//editor_ents_new may grow editents and memfree the old array, so
	//the source pointer dangles across the call: keep the index and
	//re-derive the pointer afterwards
	srcidx = o - editents;
	if (srcidx < 0)
		return 0;
	if (srcidx >= numents)
		return 0;
	n = editor_ents_new();
	if (!n)
		return 0;
	o = &editents[srcidx];
	if (!o->fields)
		return 0;
	for (i = 0; ; i++)
	{
		key = hash_getkey(o->fields, i);
		if isnull(key)
			break;
		ee_set(n, key, ee_get(o, key));
	}
	editor_ents_updated(n);
	return n;
};

void() editor_ents_reload =
{
	local entedit_t *nent;
	local string field;
	local int id, f, fcount, count;

	count = terrain_edit(TEREDIT_ENT_COUNT);
	if (count < 0)
		count = 0;
	ee_grow(count);
	//drop stale hashes beyond / inside the new list
	for (id = 0; id < numents; id++)
	{
		if (editents[id].fields)
			hash_destroytab(editents[id].fields);
		editents[id].fields = 0;
		editents[id].modelindex = 0;
	}
	numents = count;
	for (id = 0; id < numents; id++)
	{
		field = terrain_edit(TEREDIT_ENT_GET, id);
		nent = &editents[id];
		if (field == __NULL__)
			continue;
		nent->fields = hash_createtab(12, EV_STRING);
		fcount = tokenize(field);
		for (f = 0; f + 1 < fcount; f += 2)
			ee_set(nent, argv(f), argv(f + 1));
		editor_ents_updated(nent);
	}
	selectedent = -1;
	ee_clear_edit();
	panel_scroll = 0;
	ee_insp_scroll = 0;
	ee_pal_scroll = 0;
	ee_list_scroll = 0;
	palette_open = FALSE;
	ee_ghost_tmpl = -1;
	ee_placed_sel = -1;
	ee_placed_delete_armed = -1;
	ee_pending_valid = FALSE;
	delete_armed_ent = -1;
	ee_export_armed_until = 0;
	ee_export_armed_name = "";
	editor_ents_dirty = FALSE;
	ee_undo_count = 0;
	ee_redo_count = 0;
	ee_lastmap = mapname;
};

//called when another client has edited an entity.
void(int idx, string new) CSQC_MapEntityEdited =
{
	local entedit_t *ent;
	local int f, fcount;
	if (idx < 0)
		return;
	if (idx > 100000)
		return;
	ee_ensure_tempent();
	if (!new)
	{
		if (idx == 0)
			return;	//worldspawn is never deleted
		if (idx >= numents)
			return;	//deleting an ent that doesn't exist
	}
	if (editfieldtype)
	{
		if (editbeforeent == idx)
		{
			//remote edit under our buffered edit: drop the buffer
			//rather than committing over their change on Enter
			ee_clear_edit();
			ee_status(sprintf("Ent %i changed remotely - edit cancelled", idx));
		}
	}
	ee_grow(idx + 1);	//grow first: never write past the array
	if (idx >= numents)
		numents = idx + 1;
	ent = &editents[idx];
	if (ent->fields)
		hash_destroytab(ent->fields);
	ent->fields = 0;
	ent->modelindex = 0;
	if (!new)
	{
		if (selectedent == idx)
			selectedent = -1;
		if (delete_armed_ent == idx)
			delete_armed_ent = -1;
		return;
	}
	ent->fields = hash_createtab(12, EV_STRING);
	fcount = tokenize(new);
	for (f = 0; f + 1 < fcount; f += 2)
		ee_set(ent, argv(f), argv(f + 1));
	editor_ents_updated(ent);
};

void() ee_check_mapchange =
{
	if (ee_lastmap == "")
	{
		ee_lastmap = mapname;
		return;
	}
	if (ee_lastmap != mapname)
	{
		editor_ents_reload();
		ee_status(sprintf("Entity list reloaded for map %s", mapname));
	}
};

//--- sorted key list -------------------------------------------------------
static string ee_keys[EE_MAXKEYS];
static int ee_nkeys;
static int ee_keys_total;	//all keys on the ent, ee_nkeys is capped at EE_MAXKEYS

float(string key) ee_keyrank =
{
	if (key == "classname") return 0;
	if (key == "origin") return 1;
	if (key == "angles") return 2;
	if (key == "angle") return 3;
	if (key == "model") return 4;
	return 5;
};

float(string a, string b) ee_keyless =
{
	local float ra, rb;
	ra = ee_keyrank(a);
	rb = ee_keyrank(b);
	if (ra != rb)
		return ra < rb;
	return strcasecmp(a, b) < 0;
};

int(entedit_t *ent) ee_collect_keys =
{
	local int i, j;
	local string key, tmp;
	ee_nkeys = 0;
	ee_keys_total = 0;
	if (!ent)
		return 0;
	if (!ent->fields)
		return 0;
	for (i = 0; ; i++)
	{
		key = hash_getkey(ent->fields, i);
		if isnull(key)
			break;
		ee_keys_total++;
		if (ee_nkeys < EE_MAXKEYS)
		{
			ee_keys[ee_nkeys] = key;
			ee_nkeys++;
		}
	}
	for (i = 1; i < ee_nkeys; i++)
	{
		tmp = ee_keys[i];
		j = i - 1;
		while (j >= 0)
		{
			if (!ee_keyless(tmp, ee_keys[j]))
				break;
			ee_keys[j + 1] = ee_keys[j];
			j--;
		}
		ee_keys[j + 1] = tmp;
	}
	return ee_nkeys;
};

//--- .ent export -----------------------------------------------------------
string() ee_mapbase =
{
	local string base;
	local int i, n;
	base = mapname;
	//strip directory
	for (i = strlen(base) - 1; i >= 0; i--)
	{
		if (base[i] == '/')
		{
			base = substring(base, i + 1, -1);
			break;
		}
	}
	//strip extension (.bsp/.hmp)
	n = strlen(base);
	for (i = n - 1; i > 0; i--)
	{
		if (base[i] == '.')
		{
			base = substring(base, 0, i);
			break;
		}
	}
	if (base == "")
		base = "map";
	return base;
};

static int ee_export_bad;	//values/keys with quote/backslash/control in this export
static int ee_export_big;	//entities over EE_MAXKEYS in this export

//one entity in area_ents .ent format: { "key" "value" ... } sorted keys.
//Over EE_MAXKEYS the sorted list would truncate, so fall back to hash
//order and export every key (counted in ee_export_big for the warning).
string(entedit_t *ent) ee_export_ent =
{
	local string out, value, key;
	local int i;
	out = "{\n";
	ee_collect_keys(ent);
	if (ee_keys_total > EE_MAXKEYS)
	{
		ee_export_big++;
		for (i = 0; ; i++)
		{
			key = hash_getkey(ent->fields, i);
			if isnull(key)
				break;
			value = ee_get(ent, key);
			if (ee_has_badchars(key))
				ee_export_bad++;
			else if (ee_has_badchars(value))
				ee_export_bad++;
			out = strcat(out, "\"", ee_escape(key), "\" \"", ee_escape(value), "\"\n");
		}
	}
	else
	{
		for (i = 0; i < ee_nkeys; i++)
		{
			value = ee_get(ent, ee_keys[i]);
			if (ee_has_badchars(ee_keys[i]))
				ee_export_bad++;
			else if (ee_has_badchars(value))
				ee_export_bad++;
			out = strcat(out, "\"", ee_escape(ee_keys[i]), "\" \"", ee_escape(value), "\"\n");
		}
	}
	out = strcat(out, "}\n");
	return out;
};

void(float selectedonly) ee_export =
{
	local string fname, path, msg;
	local filestream fh;
	local int e, count;
	if (editfieldtype)
		ee_finish_edit();
	if (selectedonly)
	{
		if (!ee_valid(selectedent))
		{
			ee_status("Export: nothing selected");
			return;
		}
		fname = strcat("csaddon_", ee_mapbase(), "_selected.ent");
	}
	else
		fname = strcat("csaddon_", ee_mapbase(), ".ent");
	path = strcat("data/data/", fname);	//fopen sandbox: writes land in <gamedir>/data/ = repo data/data/
	//overwrite confirm: an existing export is only replaced on a
	//second press of the same export within 5 seconds
	fh = fopen(fname, FILE_READ);
	if (fh >= 0)
	{
		fclose(fh);
		if (ee_export_armed_name != fname)
		{
			ee_export_armed_name = fname;
			ee_export_armed_until = gettime(0) + 5;
			ee_status(sprintf("%s exists - press export again within 5s to overwrite", path));
			return;
		}
		if (gettime(0) > ee_export_armed_until)
		{
			ee_export_armed_until = gettime(0) + 5;
			ee_status(sprintf("%s exists - press export again within 5s to overwrite", path));
			return;
		}
	}
	ee_export_armed_name = "";
	ee_export_armed_until = 0;
	ee_export_bad = 0;
	ee_export_big = 0;
	fh = fopen(fname, FILE_WRITE);
	if (fh < 0)
	{
		ee_status(sprintf("Export FAILED: cannot open %s - dumping to console (all keys kept, bad chars escaped)", path));
		if (selectedonly)
			print(ee_export_ent(&editents[selectedent]));
		else
		{
			for (e = 0; e < numents; e++)
			{
				if (ee_valid(e))
					print(ee_export_ent(&editents[e]));
			}
		}
		return;
	}
	count = 0;
	if (selectedonly)
	{
		fputs(fh, ee_export_ent(&editents[selectedent]));
		count = 1;
	}
	else
	{
		for (e = 0; e < numents; e++)
		{
			if (ee_valid(e))
			{
				fputs(fh, ee_export_ent(&editents[e]));
				count++;
			}
		}
	}
	fclose(fh);
	if (!selectedonly)
		editor_ents_dirty = FALSE;
	msg = sprintf("Exported %i entities to %s", count, path);
	if (ee_export_big > 0)
		msg = strcat(msg, sprintf(" - WARNING %i ent(s) over %i keys exported unsorted, all keys kept", ee_export_big, (int)EE_MAXKEYS));
	if (ee_export_bad > 0)
		msg = strcat(msg, sprintf(" - WARNING %i key/value(s) contain quote/backslash/newline, escaped - verify round-trip", ee_export_bad));
	ee_status(msg);
};

//--- placement -------------------------------------------------------------
//mouse trace point, floor-snapped; returns FALSE if the ray hits nothing sane
float(vector o, vector t, entedit_t *ent, vector *outpos) ee_trace_place =
{
	local vector hit, nrm, ext, snapped;
	if (vlen(t - o) > 8192)
		t = o + normalize(t - o) * 8192;
	traceline(o, t, TRUE, world);
	if (trace_fraction >= 1)
		return FALSE;
	if (trace_allsolid)
		return FALSE;
	hit = trace_endpos;
	nrm = trace_plane_normal;
	//floor: snap XY first, then settle Z on the floor under the
	//snapped point. Snapping Z afterwards sank entities into floors.
	if (nrm[2] > 0.5)
	{
		snapped = ee_snapxy(hit);
		traceline(snapped + '0 0 32', snapped - '0 0 512', TRUE, world);
		if (trace_fraction < 1)
		{
			if (!trace_allsolid)
				hit = trace_endpos;
		}
		nrm = '0 0 1';
	}
	ext = [0, 0, 0];
	if (ent)
	{
		ext = [
			(nrm[0] < 0) ? ent->mins[0] : ent->maxs[0],
			(nrm[1] < 0) ? ent->mins[1] : ent->maxs[1],
			(nrm[2] < 0) ? ent->mins[2] : ent->maxs[2]
		];
		//only lift off the surface by the bbox underside, not the full extent
		*outpos = hit - [0, 0, ent->mins[2] < 0 ? ent->mins[2] : 0];
		if (nrm[2] <= 0.5)
			*outpos = hit + nrm * (nrm * ext);
	}
	else
		*outpos = hit;
	//walls keep the exact hit XY (snapping could push into the wall);
	//floors already snapped XY above. Z is never grid-snapped here.
	return TRUE;
};

void(int tmpl, vector o, vector t) ee_insert_template =
{
	local entedit_t *ent;
	local vector pos;
	local int f, fcount, idx;
	if (tmpl < 0)
		return;
	if (tmpl >= ee_templates.length)
		return;
	if (editfieldtype)
		ee_finish_edit();
	ent = editor_ents_new();
	if (!ent)
		return;
	idx = ent - editents;
	fcount = tokenize(ee_templates[tmpl].keys);
	for (f = 0; f + 1 < fcount; f += 2)
		ee_set(ent, argv(f), argv(f + 1));
	editor_ents_updated(ent);	//bbox known before placement
	if (!ee_trace_place(o, t, ent, &pos))
	{
		pos = o + normalize(t - o) * 256;
		pos = ee_snapxy(pos);
		ee_status("Palette: no surface under mouse, placed 256u ahead");
	}
	ee_set(ent, "origin", sprintf("%v", pos));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(idx, "");
	selectedent = idx;
	ee_placed_sel = -1;
	delete_armed_ent = -1;
	panel_scroll = 0;
	palette_open = FALSE;
	ee_status(sprintf("Inserted %s as ent %i at %v", ee_templates[tmpl].label, idx, pos));
};


//--- LOCAL live placement ---------------------------------------------------
float() ee_client_overworld =
{
	if (strstrofs(mapname, "mines", 0) >= 0)
		return FALSE;
	if (strstrofs(mapname, "world", 0) >= 0)
		return TRUE;
	return FALSE;
};

entedit_t ee_tmpl_ent[64];
static float ee_tmpl_built[64];

//preview ent (model/bbox/colour) for a palette template, built once
entedit_t*(int tmpl) ee_template_ent =
{
	local int f, fcount;
	if (tmpl < 0)
		return 0;
	if (tmpl >= ee_templates.length)
		return 0;
	if (tmpl >= 64)
		return 0;	//ee_tmpl_ent[] size
	if (!ee_tmpl_built[tmpl])
		ee_ensure_tempent();
	{
		ee_tmpl_built[tmpl] = TRUE;
		fcount = tokenize(ee_templates[tmpl].keys);
		for (f = 0; f + 1 < fcount; f += 2)
			ee_set(&ee_tmpl_ent[tmpl], argv(f), argv(f + 1));
		ee_set(&ee_tmpl_ent[tmpl], "origin", "0 0 0");
		editor_ents_updated(&ee_tmpl_ent[tmpl]);
	}
	return &ee_tmpl_ent[tmpl];
};

int(int id) ee_placed_index =
{
	local int i;
	for (i = 0; i < ee_nplaced; i++)
	{
		if (ee_placed[i].id == id)
			return i;
	}
	return -1;
};

void(int kind, int id, int tmpl, vector org, float yaw) ee_pundo_push =
{
	local int i;
	if (ee_pundo_count >= 64)
	{
		for (i = 0; i + 1 < ee_pundo_count; i++)
			ee_pundo[i] = ee_pundo[i + 1];
		ee_pundo_count = 63;
	}
	ee_pundo[ee_pundo_count].kind = kind;
	ee_pundo[ee_pundo_count].id = id;
	ee_pundo[ee_pundo_count].tmpl = tmpl;
	ee_pundo[ee_pundo_count].org = org;
	ee_pundo[ee_pundo_count].yaw = yaw;
	ee_pundo[ee_pundo_count].key = "";
	ee_pundo[ee_pundo_count].value = "";
	ee_pundo_count++;
};

void() ee_placed_request =
{
	sendevent("PlaceList", "");
};

void(int tmpl) ee_ghost_begin =
{
	if (tmpl < 0)
		return;
	if (tmpl >= ee_templates.length)
		return;
	ee_ensure_tempent();
	if (editfieldtype)
		ee_finish_edit();
	delete_armed_ent = -1;
	ee_ghost_tmpl = tmpl;
	ee_ghost_yaw = 0;
	ee_ghost_valid = FALSE;
	palette_open = FALSE;
	ee_placed_request();
	ee_status(sprintf("Placing %s: click to place, Shift+click stamp, ,/. rotate, Esc cancel", ee_templates[tmpl].label));
};

//palette pick: live ghost on the overworld, local map-list insert elsewhere
//(dungeons are self-contained; set_prop cannot be placed live, see sv_placed.qc)
void(int tmpl, vector o, vector t) ee_palette_pick =
{
	ee_ensure_tempent();
	if (editfieldtype)
		ee_finish_edit();
	if (tmpl == 9)
	{
		ee_insert_template(tmpl, o, t);
		return;
	}
	if (!ee_client_overworld())
	{
		ee_insert_template(tmpl, o, t);
		return;
	}
	ee_ghost_begin(tmpl);
};

void() ee_ghost_place =
{
	if (ee_ghost_tmpl < 0)
		return;
	if (!ee_ghost_valid)
	{
		ee_status("Placing: no surface under mouse");
		return;
	}
	ee_pending_tmpl = ee_ghost_tmpl;
	ee_pending_org = ee_ghost_pos;
	ee_pending_yaw = ee_ghost_yaw;
	ee_pending_valid = TRUE;
	sendevent("PlaceEnt", "fvf", (float)ee_ghost_tmpl, ee_ghost_pos, ee_ghost_yaw);
	if (!shiftdown)
		ee_ghost_tmpl = -1;
};

void() ee_placed_send_move =
{
	local int i;
	i = ee_placed_index(ee_placed_sel);
	if (i < 0)
		return;
	sendevent("PlaceMove", "fvf", (float)ee_placed[i].id, ee_placed[i].org, ee_placed[i].yaw);
	ee_placed_move_due = 0;
};

void(vector delta, float dyaw) ee_placed_adjust =
{
	local int i;
	i = ee_placed_index(ee_placed_sel);
	if (i < 0)
		return;
	ee_pundo_push(3, ee_placed[i].id, ee_placed[i].tmpl, ee_placed[i].org, ee_placed[i].yaw);
	ee_placed[i].org = ee_snapxy(ee_placed[i].org + delta);
	//snapxy leaves Z exact, so PgUp/PgDn steps are not grid-rounded
	ee_placed[i].yaw += dyaw;
	while (ee_placed[i].yaw >= 360)
		ee_placed[i].yaw -= 360;
	while (ee_placed[i].yaw < 0)
		ee_placed[i].yaw += 360;
	ee_placed_move_due = gettime(0) + 0.3; // debounce: one PlaceMove per burst
};

void() ee_placed_undo =
{
	local ee_pundo_t u;
	local int i;
	if (ee_pundo_count <= 0)
	{
		ee_status("Nothing to undo (placed)");
		return;
	}
	ee_pundo_count--;
	u = ee_pundo[ee_pundo_count];
	if (u.kind == 1)
	{
		sendevent("PlaceDelete", "f", (float)u.id);
		ee_status(sprintf("Undo placed #%i (delete)", u.id));
	}
	else if (u.kind == 2)
	{
		ee_pending_tmpl = u.tmpl;
		ee_pending_org = u.org;
		ee_pending_yaw = u.yaw;
		ee_pending_valid = TRUE;
		sendevent("PlaceEnt", "fvf", (float)u.tmpl, u.org, u.yaw);
		ee_status("Undo delete (re-place)");
	}
	else if (u.kind == 4)
	{
		sendevent("PlaceSetKey", "fss", (float)u.id, u.key, u.value);
		ee_status(sprintf("Undo #%i %s = %s", u.id, u.key, u.value));
	}
	else
	{
		i = ee_placed_index(u.id);
		if (i >= 0)
		{
			ee_placed[i].org = u.org;
			ee_placed[i].yaw = u.yaw;
		}
		sendevent("PlaceMove", "fvf", (float)u.id, u.org, u.yaw);
		ee_status(sprintf("Undo move #%i", u.id));
	}
};

//--- placed inspector key editing ------------------------------------------
//editfieldtype 3 = editing a placed entity's key value (editkey/editbuf/
//editcursor shared with map-entity editing; commit sends PlaceSetKey,
//server validates against its whitelist, respawns + saves placed.ent).

//value of key in a placed record's key text, "" if absent
string(int pi, string key) ee_placed_get =
{
	local string keys, prefix, line;
	local float pos, nl;
	if (pi < 0)
		return "";
	keys = ee_placed[pi].keys;
	prefix = strcat("\"", key, "\" \"");
	pos = 0;
	while (pos < strlen(keys))
	{
		nl = strstrofs(keys, "\n", pos);
		if (nl < 0)
		{
			line = substring(keys, pos, -1);
			pos = strlen(keys);
		}
		else
		{
			line = substring(keys, pos, nl - pos);
			pos = nl + 1;
		}
		if (substring(line, 0, strlen(prefix)) == prefix)
			return substring(line, strlen(prefix), strlen(line) - strlen(prefix) - 1);
	}
	return "";
};

//mirror of the server whitelist (sv_placed.qc Placed_KeyCheck): only these
//rows are clickable in the placed inspector
float(string key) ee_placed_editable =
{
	if (key == "displayname" || key == "netname" || key == "monster_id" ||
		key == "loottable" || key == "main_hand" || key == "off_hand" ||
		key == "gender" || key == "model" || key == "max_health" ||
		key == "level" || key == "type" || key == "exp" || key == "exp_min" ||
		key == "gold" || key == "gold_min" || key == "attack_power_min" ||
		key == "attack_power_max" || key == "attack_speed" ||
		key == "attack_length" || key == "attack_type" || key == "speed" ||
		key == "turn_speed" || key == "respawn_finished" ||
		key == "dodge_chance" || key == "block_chance" || key == "canbackstab" ||
		key == "sight_range" || key == "ai_leash_dist" || key == "ai_move_dist" ||
		key == "scale" || key == "alpha" || key == "light_lev" ||
		key == "style" || key == "spawnflags" || key == "color" ||
		key == "part_vfx" || key == "blockvalue" || key == "spell_name" ||
		key == "spell_power_min" || key == "spell_power_max" ||
		key == "spell_range" || key == "spell_cooldown" || key == "spell_cast_time")
		return TRUE;
	return FALSE;
};

void(string key) ee_begin_placed_edit =
{
	local int pi;
	pi = ee_placed_index(ee_placed_sel);
	if (pi < 0)
		return;
	editkey = key;
	editbuf = ee_placed_get(pi, key);
	editcursor = strlen(editbuf);
	editfieldtype = 3;
};

float() ee_commit_placed_value =
{
	local int pi;
	pi = ee_placed_index(ee_placed_sel);
	if (pi < 0)
	{
		editfieldtype = 0;
		return FALSE;
	}
	if (editbuf == ee_placed_get(pi, editkey))
	{
		editfieldtype = 0;
		return TRUE; //unchanged: nothing sent
	}
	ee_pundo_push(4, ee_placed[pi].id, ee_placed[pi].tmpl,
		ee_placed[pi].org, ee_placed[pi].yaw);
	ee_pundo[ee_pundo_count - 1].key = editkey;
	ee_pundo[ee_pundo_count - 1].value = ee_placed_get(pi, editkey);
	sendevent("PlaceSetKey", "fss", (float)ee_placed[pi].id, editkey, editbuf);
	ee_status(sprintf("Setting #%i %s = %s...", ee_placed[pi].id, editkey, editbuf));
	editfieldtype = 0;
	return TRUE;
};

//CSQC_PLACED packet (sv_placed.qc): ack + chunked placed list
void() ee_parse_placed =
{
	local string ack;
	local int chunk, chunks, count, i, hashpos, newid;
	ack = readstring();
	chunk = readbyte();
	chunks = readbyte();
	count = readbyte();
	if (chunk == 0)
		ee_nplaced = 0;
	for (i = 0; i < count; i++)
	{
		local float pid, pyaw;
		local int ptmpl;
		local vector porg;
		local string pkeys;
		pid = readfloat();
		ptmpl = readbyte();
		porg_x = readcoord();
		porg_y = readcoord();
		porg_z = readcoord();
		pyaw = readfloat();
		pkeys = readstring(); //always read: skipping desyncs the packet
		if (ptmpl < 0)
			continue;
		if (ptmpl >= ee_templates.length)
			continue;	//unknown template: never index ee_templates[] with it
		if (ee_nplaced < 1000)
		{
			ee_placed[ee_nplaced].id = pid;
			ee_placed[ee_nplaced].tmpl = ptmpl;
			ee_placed[ee_nplaced].org = porg;
			ee_placed[ee_nplaced].yaw = pyaw;
			ee_placed[ee_nplaced].keys = pkeys;
			ee_nplaced++;
		}
	}
	if (ack != "")
		ee_status(ack);
	//select + undo-record a just-placed entity from its ack ("Placed X #id")
	if (ee_pending_valid)
	{
		if (substring(ack, 0, 7) == "Placed ")
		{
			hashpos = strstrofs(ack, "#", 0);
			if (hashpos >= 0)
			{
				newid = stof(substring(ack, hashpos + 1, 12));
				if (newid > 0)
				{
					ee_placed_sel = newid;
					selectedent = -1;
					delete_armed_ent = -1;
					ee_pundo_push(1, newid, ee_pending_tmpl, ee_pending_org, ee_pending_yaw);
				}
			}
			ee_pending_valid = FALSE;
		}
		else if (substring(ack, 0, 7) == "Placed:")
			ee_pending_valid = FALSE;
	}
	if (ee_placed_sel >= 0)
	{
		if (ee_placed_index(ee_placed_sel) < 0)
			ee_placed_sel = -1;
	}
};

void(float dyaw) ee_rotate =
{
	local entedit_t *ent;
	local string before;
	local vector ang;
	local float yaw;
	if (!ee_valid(selectedent))
		return;
	if (ee_is_worldspawn(selectedent))
	{
		ee_status("worldspawn cannot be rotated");
		return;
	}
	ent = &editents[selectedent];
	before = reforment(ent);
	ang = ent->ang;
	yaw = ang[1] + dyaw;
	while (yaw >= 360)
		yaw -= 360;
	while (yaw < 0)
		yaw += 360;
	ang[1] = yaw;
	ee_set(ent, "angles", sprintf("%v", ang));
	ee_set(ent, "angle", sprintf("%g", yaw));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(selectedent, before);
};

void(vector delta) ee_nudge =
{
	local entedit_t *ent;
	local string before;
	local vector pos;
	if (!ee_valid(selectedent))
		return;
	if (ee_is_worldspawn(selectedent))
	{
		ee_status("worldspawn cannot be moved");
		return;
	}
	ent = &editents[selectedent];
	before = reforment(ent);
	pos = ee_snapxy(ent->org + delta);
	pos[2] = ent->org[2] + delta[2];	//Z steps exactly, XY snaps
	ee_set(ent, "origin", sprintf("%v", pos));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(selectedent, before);
};

void() editor_ents_addentities =
{
	local int e;
	local string shadername;
	local float first;
	first = FALSE;
	if (!tempent)
		first = TRUE;
	if (!ee_ensure_tempent())
		return;	//no scratch ent: never setorigin/addentity on world
	if (first)
		editor_ents_reload();
	ee_check_mapchange();

	shaderforname("entbox",
		"{"
			"cull disable\n"
			"{\n"
				"map $whiteimage\n"
				"blendfunc add\n"
				"rgbgen vertex\n"
				"alphagen vertex\n"
			"}\n"
		"}");
	shaderforname("entboxsel",
		"{"
			"cull disable\n"
			"{\n"
				"map $whiteimage\n"
				"blendfunc add\n"
				"rgbgen vertex\n"
				"alphagen vertex\n"
				"sort nearest\n"
				"nodepthtest\n"
			"}\n"
		"}");

	for (e = 1; e < numents; e++)
	{
		if (!editents[e].fields)
			continue;
		if (e == selectedent)
		{
			if ((gettime(0) * 5f) & 1)
				continue;
			tempent.effects |= EF_NODEPTHTEST;
			shadername = "entboxsel";
		}
		else
		{
			tempent.effects &= ~EF_NODEPTHTEST;
			shadername = "entbox";
		}

		if (editents[e].modelindex)
		{
			tempent.modelindex = editents[e].modelindex;
			tempent.alpha = editents[e].alpha;
			tempent.scale = editents[e].scale;
			tempent.angles = editents[e].ang;
			tempent.colormod = editents[e].colourmod;
			setorigin(tempent, editents[e].org);
			addentity(tempent);
			if (e == selectedent)
				addtrisoup_simple(shadername, 0x800, &editents[e].bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
		}
		else
			addtrisoup_simple(shadername, 0x800, &editents[e].bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
	}

	//--- placed markers + ghost (live placement, sv_placed.qc) ---
	if (ee_placed_map != mapname)
	{
		ee_placed_map = mapname;
		ee_nplaced = 0;
		ee_placed_sel = -1;
		ee_placed_delete_armed = -1;
		ee_pending_valid = FALSE;
		ee_ghost_tmpl = -1;
		ee_placed_request();
	}
	if (ee_placed_move_due > 0)
	{
		if (gettime(0) >= ee_placed_move_due)
			ee_placed_send_move();
	}
	for (e = 0; e < ee_nplaced; e++)
	{
		local entedit_t *te;
		local float sel;
		te = ee_template_ent(ee_placed[e].tmpl);
		if (!te)
			continue;
		sel = (ee_placed[e].id == ee_placed_sel);
		if (sel)
		{
			if ((gettime(0) * 5f) & 1)
				continue;
			tempent.effects |= EF_NODEPTHTEST;
		}
		else
			tempent.effects &= ~EF_NODEPTHTEST;
		if (te->modelindex)
		{
			tempent.modelindex = te->modelindex;
			tempent.alpha = 0.85;
			tempent.scale = te->scale;
			tempent.angles = [0, ee_placed[e].yaw, 0];
			//cyan tint distinguishes live placed ents from map-list previews
			tempent.colormod = sel ? '0.4 1 1' : '0.55 0.85 1';
			setorigin(tempent, ee_placed[e].org);
			addentity(tempent);
		}
	}
	tempent.effects &= ~EF_NODEPTHTEST;
	if (ee_ghost_tmpl >= 0)
	{
		local entedit_t *te;
		te = ee_template_ent(ee_ghost_tmpl);
		ee_ghost_valid = ee_trace_place(mousenear, mousefar, te, &ee_ghost_pos);
		if (te)
		{
			if (te->modelindex)
			{
				tempent.modelindex = te->modelindex;
				tempent.alpha = 0.5;
				tempent.scale = te->scale;
				tempent.angles = [0, ee_ghost_yaw, 0];
				tempent.colormod = ee_ghost_valid ? '0.5 1 0.5' : '1 0.3 0.3';
				setorigin(tempent, ee_ghost_pos);
				addentity(tempent);
			}
		}
	}
	tempent.modelindex = 0;
	tempent.effects &= ~EF_NODEPTHTEST;
};

//--- buffered text editing -------------------------------------------------
//Typing only touches editbuf: no ee_set, no editor_ents_updated (model
//precache), no editor_ents_edited (multicast) per keystroke. Commit
//(Enter, or clicking another field) applies once; Esc reverts. The one
//mid-edit mutation is a key rename, flagged ee_edit_dirty so Esc knows
//it must restore the snapshot (and a plain value edit needs no restore
//traffic at all).

//start text editing on the selected entity; captures the undo snapshot.
//Caller sets editkey first: the key being edited, or "" for a new key.
void(int fieldtype) ee_begin_edit =
{
	if (!ee_valid(selectedent))
	{
		ee_clear_edit();
		return;
	}
	editfieldtype = fieldtype;
	editbeforeent = selectedent;
	editbefore = reforment(&editents[selectedent]);
	ee_edit_dirty = FALSE;
	if (fieldtype == 1)
		editbuf = editkey;
	else
		editbuf = ee_get(&editents[selectedent], editkey);
	editcursor = strlen(editbuf);
};

//apply editbuf as the value of editkey. from_enter keeps the editor
//open on a rejected value so it can be fixed; a blur commit reverts.
float(float from_enter) ee_commit_value =
{
	local entedit_t *ent;
	local string stored;
	if (!ee_valid(editbeforeent))
	{
		ee_clear_edit();
		return FALSE;
	}
	if (editkey == "")
	{
		ee_clear_edit();
		return FALSE;
	}
	ent = &editents[editbeforeent];
	stored = ee_get(ent, editkey);
	if (editbuf == stored)
	{
		if (!ee_edit_dirty)
		{
			if (hash_get(ent->fields, editkey) == __NULL__)
				ee_status(sprintf("Empty value: key %s not created", editkey));
			ee_clear_edit();	//unchanged: no multicast, no undo step
			return TRUE;
		}
	}
	else if (ee_has_badchars(editbuf))
	{
		ee_status("Rejected: quote/backslash/newline cannot round-trip in entity data - fix it or Esc to cancel");
		if (from_enter)
			return FALSE;
		ee_cancel_edit();
		return FALSE;
	}
	ee_set(ent, editkey, editbuf);
	editor_ents_updated(ent);	//model precache/validation happens here, once
	editor_ents_edited(ent);
	ee_commit(editbeforeent, editbefore);
	ee_clear_edit();
	return TRUE;
};

//commit whatever is being edited (blur / click-away path)
float() ee_finish_edit =
{
	if (!editfieldtype)
		return TRUE;
	if (editfieldtype == 3)
		return ee_commit_placed_value();
	if (editfieldtype == 2)
		return ee_commit_value(FALSE);
	//key name not confirmed with Enter: abandon it, entity untouched
	//unless a rename already happened, which the snapshot restores
	ee_cancel_edit();
	return TRUE;
};

void() ee_cancel_edit =
{
	local int idx;
	local string snap;
	local float dirty;
	if (!editfieldtype)
	{
		ee_clear_edit();
		return;
	}
	if (editfieldtype == 3)
	{
		ee_clear_edit(); //placed value edit: nothing was sent yet
		return;
	}
	idx = editbeforeent;
	snap = editbefore;
	dirty = ee_edit_dirty;
	ee_clear_edit();
	if (dirty)
		ee_apply_snapshot(idx, snap);
	if (ee_valid(idx))
	{
		if (idx > 0)
			selectedent = idx;
	}
};

//Enter while editing a key name: validate, rename or create, then
//switch to editing the value in the same undo step
void() ee_commit_keyname =
{
	local entedit_t *ent;
	local string value;
	if (!ee_valid(editbeforeent))
	{
		ee_clear_edit();
		return;
	}
	if (!ee_keyname_ok(editbuf))
	{
		ee_status("Key name must be letters/digits/_/./- only - fix it or Esc to cancel");
		return;
	}
	ent = &editents[editbeforeent];
	if (editbuf == editkey)
	{
		editfieldtype = 2;
		editbuf = ee_get(ent, editkey);
		editcursor = strlen(editbuf);
		return;
	}
	if (hash_get(ent->fields, editbuf) != __NULL__)
	{
		ee_status(sprintf("Key %s already exists on this entity", editbuf));
		return;
	}
	if (editkey == "")
	{
		//new key: nothing written until the value commits
		editkey = editbuf;
		editfieldtype = 2;
		editbuf = "";
		editcursor = 0;
		return;
	}
	//rename: move the value now (preview follows), multicast on commit
	value = ee_get(ent, editkey);
	hash_delete(ent->fields, editkey);
	ee_set(ent, editbuf, value);
	editkey = editbuf;
	ee_edit_dirty = TRUE;
	editor_ents_updated(ent);
	editfieldtype = 2;
	editbuf = value;
	editcursor = strlen(editbuf);
};

float(float key, float unic, vector mousepos) editor_ents_key =
{
	local vector t, o, pos;
	local entedit_t *ent;
	local entedit_t *te;
	local string before;
	local int e, idx, pi;
	local float bestfrac, step, wallfrac, was_armed;
	local int bestent;

	t = mousefar;
	o = mousenear;
	ee_check_mapchange();
	was_armed = FALSE;

	//any key other than the confirming Backspace/Del disarms a pending
	//delete; Esc then only disarms, it does not also deselect
	if (delete_armed_ent >= 0)
	{
		if (gettime(0) > delete_armed_until)
			delete_armed_ent = -1;
		else if (key != K_BACKSPACE)
		{
			if (key != K_DEL)
			{
				delete_armed_ent = -1;
				was_armed = TRUE;
			}
		}
	}

	//--- mouse wheel scrolls whichever panel list is hovered ---
	if (key == K_MWHEELUP || key == K_MWHEELDOWN)
	{
		if (!ca_over_panel(mousepos))
			return FALSE;
		ca_ui_wheel((key == K_MWHEELUP) ? -1 : 1);
		return TRUE;
	}

	//--- palette hotkeys (P opened the palette tab; panel clicks are
	//handled by the palette widgets in the overlay, never here).
	//While text editing, digits/letters are typed, never hotkeys. ---
	if (palette_open)
	{
		if (!editfieldtype)
		{
			if (key == K_ESCAPE || unic == 'p' || unic == 'P')
			{
				palette_open = FALSE;
				return TRUE;
			}
			if (unic >= '1')
			{
				if (unic <= '9')
				{
					ee_palette_pick(unic - '1', o, t);
					return TRUE;
				}
			}
			if (unic == '0')
			{
				ee_palette_pick(9, o, t);
				return TRUE;
			}
		}
		//other keys fall through (nudge/snap/etc still work with palette up)
	}

	//--- ghost live placement input ---
	if (ee_ghost_tmpl >= 0)
	{
		if (key == K_MOUSE2)
			return FALSE;	//RMB mouse-look still works while placing
		if (key == K_ESCAPE || unic == 'p' || unic == 'P')
		{
			ee_ghost_tmpl = -1;
			ee_status("Placement cancelled");
			return TRUE;
		}
		if (key == K_MOUSE1)
		{
			if (!ca_over_panel(mousepos))
				ee_ghost_place();
			return TRUE;
		}
		if (unic == ',')
		{
			ee_ghost_yaw -= 15;
			if (ee_ghost_yaw < 0)
				ee_ghost_yaw += 360;
			return TRUE;
		}
		if (unic == '.')
		{
			ee_ghost_yaw += 15;
			if (ee_ghost_yaw >= 360)
				ee_ghost_yaw -= 360;
			return TRUE;
		}
		if (unic == 'g' || unic == 'G')
		{
			if (unic == 'g')
			{
				grid_snap = !grid_snap;
				ee_status(sprintf("Grid snap %s (size %g)", grid_snap ? "ON" : "OFF", grid_size));
			}
			else
			{
				if (grid_size < 8)
					grid_size = 8;
				else if (grid_size < 16)
					grid_size = 16;
				else if (grid_size < 32)
					grid_size = 32;
				else if (grid_size < 64)
					grid_size = 64;
				else
					grid_size = 1;
				grid_snap = TRUE;
				ee_status(sprintf("Grid size %g (snap ON)", grid_size));
			}
			return TRUE;
		}
		return TRUE; //ghost swallows other keys (RMB mlook is not a key here)
	}

	//--- mouse select (panel clicks never reach here: wrap_InputEvent
	//swallows them via the ca_ui registry; this is the belt-and-braces).
	//Candidates are traced with MOVE_OTHERONLY against tempent, which
	//ignores the world, so a world trace caps the range: nothing behind
	//a wall/floor can be selected. Clicking empty space keeps the
	//current selection (Esc deselects). ---
	if (key == K_MOUSE1)
	{
		if (ca_over_panel(mousepos))
			return TRUE;
		if (editfieldtype)
			ee_finish_edit();
		if (!ee_ensure_tempent())
			return TRUE;
		if (vlen(t - o) > 8192)
			t = o + normalize(t - o) * 8192;
		traceline(o, t, TRUE, world);	//MOVE_NOMONSTERS: world + brush ents
		wallfrac = trace_fraction;
		bestfrac = wallfrac;
		bestent = -1000000;	//sentinel: nothing hit (placed encodes -1-e)
		other = tempent;
		for (e = 1; e < numents; e++)
		{
			if (!editents[e].fields)
				continue;
			if (editents[e].isbsp)
				tempent.solid = SOLID_BSP;
			else
				tempent.solid = SOLID_BBOX;
			tempent.modelindex = editents[e].modelindex;
			tempent.alpha = editents[e].alpha;
			tempent.scale = editents[e].scale;
			tempent.angles = editents[e].ang;
			tempent.mins = editents[e].mins;
			tempent.maxs = editents[e].maxs;
			setorigin(tempent, editents[e].org);
			traceline(o, t, 256, tempent);
			if (trace_fraction < bestfrac)
			{
				bestfrac = trace_fraction;
				bestent = e;
			}
		}

		//placed markers compete with map entities for the click
		for (e = 0; e < ee_nplaced; e++)
		{
			te = ee_template_ent(ee_placed[e].tmpl);
			if (!te)
				continue;
			tempent.solid = SOLID_BBOX;
			tempent.modelindex = te->modelindex;
			tempent.alpha = te->alpha;
			tempent.scale = te->scale;
			tempent.angles = [0, ee_placed[e].yaw, 0];
			tempent.mins = te->mins;
			tempent.maxs = te->maxs;
			setorigin(tempent, ee_placed[e].org);
			traceline(o, t, 256, tempent);
			if (trace_fraction < bestfrac)
			{
				bestfrac = trace_fraction;
				bestent = -1 - e; //placed marker, encoded
			}
		}
		tempent.modelindex = 0;
		tempent.solid = SOLID_NOT;
		if (bestent == -1000000)
			return TRUE;	//empty space: selection unchanged
		delete_armed_ent = -1;
		ee_placed_delete_armed = -1;
		if (bestent < 0)
		{
			ee_placed_sel = ee_placed[-1 - bestent].id;
			selectedent = -1;
			ee_status(sprintf("Selected placed #%i %s (arrows nudge, ,/. rotate, M move, Backspace x2 delete)",
				ee_placed_sel, ee_templates[ee_placed[-1 - bestent].tmpl].label));
		}
		else
		{
			ee_placed_sel = -1;
			if (bestent != selectedent)
			{
				panel_scroll = 0;
				ee_insp_scroll = 0;
			}
			selectedent = bestent;
		}
		return TRUE;
	}

	//--- text editing (buffered: editbuf only, commit on Enter) ---
	if (editfieldtype)
	{
		if (editfieldtype != 3)
		{
			if (!ee_valid(editbeforeent))
			{
				ee_clear_edit();
				return TRUE;
			}
		}
		if (editcursor > strlen(editbuf))
			editcursor = strlen(editbuf);
		if (editcursor < 0)
			editcursor = 0;
		if (key == K_ESCAPE)
		{
			ee_cancel_edit();
			return TRUE;
		}
		if (key == K_LEFTARROW)
		{
			if (editcursor > 0)
				editcursor--;
			return TRUE;
		}
		if (key == K_RIGHTARROW)
		{
			if (editcursor < strlen(editbuf))
				editcursor++;
			return TRUE;
		}
		if (key == K_HOME)
		{
			editcursor = 0;
			return TRUE;
		}
		if (key == K_END)
		{
			editcursor = strlen(editbuf);
			return TRUE;
		}
		if (key == K_BACKSPACE)
		{
			if (editcursor > 0)
			{
				editbuf = strcat(substring(editbuf, 0, editcursor - 1), substring(editbuf, editcursor, -1));
				editcursor--;
			}
			else if (editbuf == "")
			{
				if (editfieldtype == 3)
				{
					//placed keys cannot be deleted live; empty commits
					//are refused server-side for string keys
				}
				else if (editfieldtype == 1)
				{
					if (editkey == "")
						ee_cancel_edit();
				}
				else if (hash_get(editents[editbeforeent].fields, editkey) == __NULL__)
				{
					//new key, empty value: back to naming it
					editbuf = editkey;
					editkey = "";
					editfieldtype = 1;
					editcursor = strlen(editbuf);
				}
				else
				{
					//Backspace on an empty value deletes the key (one commit)
					ent = &editents[editbeforeent];
					hash_delete(ent->fields, editkey);
					editor_ents_updated(ent);
					editor_ents_edited(ent);
					ee_commit(editbeforeent, editbefore);
					ee_status(sprintf("Deleted key %s (Ctrl+Z undoes)", editkey));
					ee_clear_edit();
				}
			}
			return TRUE;
		}
		if (key == K_DEL)
		{
			if (editcursor < strlen(editbuf))
				editbuf = strcat(substring(editbuf, 0, editcursor), substring(editbuf, editcursor + 1, -1));
			return TRUE;
		}
		if (key == K_ENTER)
		{
			if (shiftdown)
			{
				ee_status("Newline rejected: it cannot round-trip in entity data");
				return TRUE;
			}
			if (editfieldtype == 1)
				ee_commit_keyname();
			else if (editfieldtype == 3)
				ee_commit_placed_value();
			else
				ee_commit_value(TRUE);
			return TRUE;
		}
		if (unic)
		{
			if (unic >= 32)
			{
				if (unic == '"')
				{
					ee_status("Quote rejected: it cannot round-trip in entity data");
					return TRUE;
				}
				if (unic == 92)
				{
					ee_status("Backslash rejected: it cannot round-trip in entity data");
					return TRUE;
				}
				if (editfieldtype == 1)
				{
					if (!ee_keyname_ok(chr2str(unic)))
					{
						ee_status("Key names: letters/digits/_/./- only");
						return TRUE;
					}
				}
				editbuf = strcat(substring(editbuf, 0, editcursor), chr2str(unic), substring(editbuf, editcursor, -1));
				editcursor++;
			}
			return TRUE;
		}
		return FALSE;
	}

	//--- placed entity ops (selection is a live placed entity, not map list) ---
	if (ee_placed_sel >= 0)
	{
		if (ctrldown)
		{
			if (unic == 'z' || unic == 'Z' || key == 'z' || unic == 26)
			{
				ee_placed_undo();
				return TRUE;
			}
		}
		if (unic == 'u')
		{
			ee_placed_undo();
			return TRUE;
		}
		if (key == K_ESCAPE)
		{
			if (ee_placed_delete_armed >= 0)
			{
				if (gettime(0) <= ee_placed_delete_until)
				{
					ee_placed_delete_armed = -1;
					return TRUE;	//Esc disarms first, deselects next press
				}
			}
			ee_placed_delete_armed = -1;
			ee_placed_sel = -1;
			return TRUE;
		}
		if (unic == ',')
		{
			ee_placed_adjust('0 0 0', -15);
			return TRUE;
		}
		if (unic == '.')
		{
			ee_placed_adjust('0 0 0', 15);
			return TRUE;
		}
		step = grid_size;
		if (shiftdown)
			step *= 4;
		if (key == K_LEFTARROW)
		{
			ee_placed_adjust([-step, 0, 0], 0);
			return TRUE;
		}
		if (key == K_RIGHTARROW)
		{
			ee_placed_adjust([step, 0, 0], 0);
			return TRUE;
		}
		if (key == K_UPARROW)
		{
			ee_placed_adjust([0, step, 0], 0);
			return TRUE;
		}
		if (key == K_DOWNARROW)
		{
			ee_placed_adjust([0, -step, 0], 0);
			return TRUE;
		}
		if (key == K_PGUP || key == K_PGDN)
		{
			if (!ca_over_panel(mousepos))
			{
				if (key == K_PGUP)
					ee_placed_adjust([0, 0, step], 0);
				else
					ee_placed_adjust([0, 0, -step], 0);
				return TRUE;
			}
		}
		if (key == K_BACKSPACE || key == K_DEL)
		{
			pi = ee_placed_index(ee_placed_sel);
			if (pi < 0)
			{
				ee_placed_sel = -1;
				return TRUE;
			}
			if (ee_placed_delete_armed == ee_placed_sel)
			{
				if (gettime(0) <= ee_placed_delete_until)
				{
					ee_pundo_push(2, ee_placed[pi].id, ee_placed[pi].tmpl, ee_placed[pi].org, ee_placed[pi].yaw);
					sendevent("PlaceDelete", "f", (float)ee_placed_sel);
					ee_placed_delete_armed = -1;
					return TRUE;
				}
			}
			ee_placed_delete_armed = ee_placed_sel;
			ee_placed_delete_until = gettime(0) + 3;
			ee_status(sprintf("Press Backspace again to delete placed #%i", ee_placed_sel));
			return TRUE;
		}
		if (unic == 'm' || unic == 'M')
		{
			pi = ee_placed_index(ee_placed_sel);
			if (pi < 0)
				return TRUE;
			te = ee_template_ent(ee_placed[pi].tmpl);
			if (!ee_trace_place(o, t, te, &pos))
			{
				ee_status("Move placed: no surface under mouse");
				return TRUE;
			}
			ee_pundo_push(3, ee_placed[pi].id, ee_placed[pi].tmpl, ee_placed[pi].org, ee_placed[pi].yaw);
			ee_placed[pi].org = pos;
			ee_placed_send_move();
			return TRUE;
		}
		//other keys (P palette, X export, G snap) fall through to map handling
	}

	//--- command keys (not editing) ---
	if (ctrldown)
	{
		if (unic == 'z' || unic == 'Z' || key == 'z' || unic == 26)
		{
			if (shiftdown)
				ee_redo();
			else
				ee_undo();
			return TRUE;
		}
		if (unic == 'y' || unic == 'Y' || key == 'y' || unic == 25)
		{
			ee_redo();
			return TRUE;
		}
	}
	if (unic == 'u')
	{
		ee_undo();
		return TRUE;
	}
	if (unic == 'U')
	{
		ee_redo();
		return TRUE;
	}
	if (key == K_ESCAPE)
	{
		if (was_armed)
			return TRUE;	//this Esc only disarmed the delete
		if (ee_export_armed_name != "")
		{
			ee_export_armed_name = "";
			ee_export_armed_until = 0;
			ee_status("Export overwrite disarmed");
			return TRUE;
		}
		if (selectedent >= 0)
		{
			selectedent = -1;
			return TRUE;
		}
		return FALSE;
	}
	if (unic == 'p' || unic == 'P')
	{
		ca_panels_visible = TRUE;
		ee_left_tab = 0;
		palette_open = TRUE;
		ee_placed_request();
		ee_status("Palette: click a template (or 1-9/0), Esc closes hotkeys");
		return TRUE;
	}
	if (unic == 'x')
	{
		ee_export(FALSE);
		return TRUE;
	}
	if (unic == 'X')
	{
		ee_export(TRUE);
		return TRUE;
	}
	if (unic == 'g')
	{
		grid_snap = !grid_snap;
		ee_status(sprintf("Grid snap %s (size %g)", grid_snap ? "ON" : "OFF", grid_size));
		return TRUE;
	}
	if (unic == 'G')
	{
		if (grid_size < 8)
			grid_size = 8;
		else if (grid_size < 16)
			grid_size = 16;
		else if (grid_size < 32)
			grid_size = 32;
		else if (grid_size < 64)
			grid_size = 64;
		else
			grid_size = 1;
		grid_snap = TRUE;
		ee_status(sprintf("Grid size %g (snap ON)", grid_size));
		return TRUE;
	}
	if (unic == ',')
	{
		ee_rotate(-15);
		return TRUE;
	}
	if (unic == '.')
	{
		ee_rotate(15);
		return TRUE;
	}
	step = grid_size;
	if (shiftdown)
		step *= 4;
	if (key == K_LEFTARROW)
	{
		ee_nudge([-step, 0, 0]);
		return TRUE;
	}
	if (key == K_RIGHTARROW)
	{
		ee_nudge([step, 0, 0]);
		return TRUE;
	}
	if (key == K_UPARROW)
	{
		ee_nudge([0, step, 0]);
		return TRUE;
	}
	if (key == K_DOWNARROW)
	{
		ee_nudge([0, -step, 0]);
		return TRUE;
	}
	if (key == K_PGUP || key == K_PGDN)
	{
		if (ca_over_panel(mousepos))
		{
			if (key == K_PGUP)
				ee_insp_scroll -= ca_row_h() * 10;
			else
				ee_insp_scroll += ca_row_h() * 10;
			if (ee_insp_scroll < 0)
				ee_insp_scroll = 0;
			return TRUE;
		}
		if (key == K_PGUP)
			ee_nudge([0, 0, step]);
		else
			ee_nudge([0, 0, -step]);
		return TRUE;
	}
	if (key == K_BACKSPACE || key == K_DEL)
	{
		if (!ee_valid(selectedent))
			return TRUE;
		if (ee_is_worldspawn(selectedent))
		{
			ee_status("worldspawn cannot be deleted");
			return TRUE;
		}
		if (delete_armed_ent == selectedent)
		{
			if (gettime(0) <= delete_armed_until)
			{
				editor_ents_delete(selectedent);
				return TRUE;
			}
		}
		delete_armed_ent = selectedent;
		delete_armed_until = gettime(0) + 3;
		ee_status(sprintf("Press Backspace again to delete ent %i (%s)", selectedent, ee_get(&editents[selectedent], "classname")));
		return TRUE;
	}
	if (unic == 'm' || unic == 'M' || unic == 'i' || unic == 'I')
	{
		if (!ee_valid(selectedent))
			return TRUE;
		if (ee_is_worldspawn(selectedent))
		{
			ee_status("worldspawn cannot be moved or cloned");
			return TRUE;
		}
		ent = &editents[selectedent];
		if (!ee_trace_place(o, t, ent, &pos))
		{
			ee_status("Move/clone: no surface under mouse (trace hit sky)");
			return TRUE;
		}
		if (unic == 'i' || unic == 'I')
		{
			ent = editor_ents_clone(ent);
			if (!ent)
				return TRUE;
			idx = ent - editents;
			ee_set(ent, "origin", sprintf("%v", pos));
			editor_ents_updated(ent);
			editor_ents_edited(ent);
			ee_commit(idx, "");
			selectedent = idx;
			ee_placed_sel = -1;
			delete_armed_ent = -1;
			panel_scroll = 0;
			ee_insp_scroll = 0;
			ee_status(sprintf("Cloned to ent %i at %v", idx, pos));
		}
		else
		{
			before = reforment(ent);
			ee_set(ent, "origin", sprintf("%v", pos));
			editor_ents_updated(ent);
			editor_ents_edited(ent);
			ee_commit(selectedent, before);
		}
		return TRUE;
	}
	return FALSE;
};

//--- validation warnings ---------------------------------------------------
static string ee_warn[8];
static int ee_nwarn;

void(string msg) ee_addwarn =
{
	if (ee_nwarn < 8)
	{
		ee_warn[ee_nwarn] = msg;
		ee_nwarn++;
	}
};

void(entedit_t *ent) ee_validate =
{
	local string classn, netname, value;
	local int i;
	local filestream fh;
	ee_nwarn = 0;
	if (!ent)
		return;
	if (!ent->fields)
		return;
	classn = ee_get(ent, "classname");
	if (!ee_known_class(classn))
		ee_addwarn(sprintf("! unknown classname \"%s\"", classn));
	if (ee_get(ent, "origin") == "")
	{
		if (classn != "worldspawn")
		{
			if (substring(classn, 0, 8) != "trigger_")
			{
				if (substring(classn, 0, 5) != "func_")
					ee_addwarn("! no origin key");
			}
		}
	}
	if (ee_get(ent, "model") == "")
	{
		if (classn == "set_npc" || classn == "set_monster" || classn == "set_ally")
			ee_addwarn("! no model key (preview uses class default)");
		else if (classn == "set_prop" || classn == "misc_model")
			ee_addwarn("! no model key (required)");
	}
	if (classn == "set_npc")
	{
		value = ee_get(ent, "type");
		if (value != "")
		{
			if (stof(value) < 0 || stof(value) > 3)
				ee_addwarn(sprintf("! npc type %s outside 0-3", value));
		}
		netname = ee_get(ent, "netname");
		if (netname == "")
			ee_addwarn("! npc has no netname (no dialogue)");
		else if (netname != "Barber" && netname != "Chadvar" && netname != "Halvar" && netname != "Keldran" && netname != "Sarzac")
		{
			//cached existence check for data/npc/<netname>_d.txt (server reads npc/<netname>_d.txt)
			if (ee_dlg_cache_name != netname)
			{
				ee_dlg_cache_name = netname;
				fh = fopen(strcat("npc/", netname, "_d.txt"), FILE_READ);
				if (fh >= 0)
				{
					fclose(fh);
					ee_dlg_cache_ok = TRUE;
				}
				else
					ee_dlg_cache_ok = FALSE;
			}
			if (!ee_dlg_cache_ok)
				ee_addwarn(sprintf("! no dialogue file npc/%s_d.txt", netname));
		}
	}
	ee_collect_keys(ent);
	if (ee_keys_total > EE_MAXKEYS)
		ee_addwarn(sprintf("! %i keys: inspector shows first %i, export keeps all", ee_keys_total, (int)EE_MAXKEYS));
	value = ee_get(ent, "model");
	if (value != "")
	{
		if (substring(value, 0, 1) != "*")
		{
			if (!ee_model_syntax_ok(value))
				ee_addwarn(sprintf("! model \"%s\" is not a plausible model path", value));
			else if (ee_model_warn_seen == value)
				ee_addwarn(sprintf("! model \"%s\" not found / failed to load", value));
		}
	}
	for (i = 0; i < ee_nkeys; i++)
	{
		value = ee_get(ent, ee_keys[i]);
		if (ee_has_badchars(ee_keys[i]))
			ee_addwarn(sprintf("! key \"%s\" contains quote/backslash/control", ee_keys[i]));
		else if (ee_has_badchars(value))
			ee_addwarn(sprintf("! %s contains quote/backslash/newline (export escapes it)", ee_keys[i]));
		if (ee_numeric_key(ee_keys[i]))
		{
			if (value != "")
			{
				if (!ee_is_numeric(value))
					ee_addwarn(sprintf("! %s = \"%s\" is not numeric", ee_keys[i], value));
			}
		}
	}
};

//--- UI Phase 1 panels (ca_ui.qc widgets) -----------------------------------
//Left: palette / entity list tabs. Right: inspector. Shell (top/bottom
//bars, ? overlay) lives in csaddon.qc; status/hint text is exposed below.

float() ee_is_editing =
{
	return editfieldtype != 0;
};

//bottom-bar status: delete confirm (red) beats transient status (green)
string() ee_bottom_status =
{
	if (delete_armed_ent >= 0)
	{
		if (gettime(0) <= delete_armed_until)
			return sprintf("Press Backspace again to delete ent %i", delete_armed_ent);
	}
	if (ee_placed_delete_armed >= 0)
	{
		if (gettime(0) <= ee_placed_delete_until)
			return sprintf("Press Backspace again to delete placed #%i", ee_placed_delete_armed);
	}
	if (statusmsg != "")
	{
		if (gettime(0) <= status_until)
			return statusmsg;
	}
	return "";
};
float() ee_bottom_status_kind =	//0 none, 1 ok, 2 destructive
{
	if (delete_armed_ent >= 0)
	{
		if (gettime(0) <= delete_armed_until)
			return 2;
	}
	if (ee_placed_delete_armed >= 0)
	{
		if (gettime(0) <= ee_placed_delete_until)
			return 2;
	}
	if (ee_bottom_status() != "")
		return 1;
	return 0;
};
string() ee_bottom_hint =
{
	if (ca_search_focus >= 0)
		return "Search: type to filter, Esc/Enter done";
	if (ee_ghost_tmpl >= 0)
		return sprintf("Placing %s (yaw %g): click place, Shift+click stamp, ,/. rotate, G snap, Esc cancel",
			ee_templates[ee_ghost_tmpl].label, ee_ghost_yaw);
	if (editfieldtype == 1)
		return "Editing key name: Enter edits its value, Esc cancels (nothing sent yet)";
	if (editfieldtype == 3)
		return sprintf("Editing placed %s: Enter commits (respawns + saves), Esc cancels", editkey);
	if (editfieldtype == 2)
		return sprintf("Editing %s: Enter commits once, Esc cancels, Backspace on empty deletes key", editkey);
	if (palette_open)
		return "Palette hotkeys live: 1-9/0 pick, Esc/P close - or click a template";
	if (ee_placed_sel >= 0)
		return "Placed: click a value to edit (max_health, level...), arrows nudge, ,/. rotate, M move, Backspace x2 delete";
	if (ee_valid(selectedent))
		return "M move  I clone  ,/. rotate  arrows nudge  PgUp/Dn Z  G snap  Backspace x2 delete  X export";
	return "Click an entity to select - P palette - Tab panels - ? shortcuts";
};

float() ee_left_w =
{
	local float w;
	w = 300 * ca_scale_f;
	if (w > vidsize_x * 0.34)
		w = vidsize_x * 0.34;
	return w;
};
float() ee_right_w =
{
	local float w;
	w = 340 * ca_scale_f;
	if (w > vidsize_x * 0.38)
		w = vidsize_x * 0.38;
	return w;
};

//palette display order, grouped (template indices into ee_templates)
static int ee_pal_order[] = {0, 1, 2, 3, 21, 6, 4, 5, 20, 10, 11, 12, 13, 7, 8, 9, 14, 15, 22, 23, 24, 25, 26, 27, 28, 29, 16, 17, 18, 19};
static string ee_pal_groups[] = {"NPCs", "Monsters", "Nature", "Props", "Lights / FX"};
static int ee_pal_group_first[] = {0, 6, 9, 13, 26};
static int ee_pal_group_count[] = {6, 3, 4, 13, 4};

float(string hay, string needle) ee_match =
{
	if (needle == "")
		return TRUE;
	return strstrofs(strtolower(hay), strtolower(needle), 0) >= 0;
};

void(vector pos, vector size) ee_draw_palette =
{
	local float g, i, idx, col, y, content_h, rowh, btnh, gap, bw;
	local string label, badge;
	local vector o, t;
	rowh = ca_row_h();
	btnh = ca_btn_h();
	gap = 4 * ca_scale_f;
	bw = (size_x - 16 * ca_scale_f - gap - 12 * ca_scale_f) * 0.5;
	//content height (filtered)
	content_h = 0;
	for (g = 0; g < ee_pal_groups.length; g++)
	{
		local float shown;
		shown = 0;
		for (i = 0; i < ee_pal_group_count[g]; i++)
		{
			idx = ee_pal_order[ee_pal_group_first[g] + i];
			if (ee_match(ee_templates[idx].label, ca_search_text[0]))
				shown += 1;
		}
		if (shown > 0)
			content_h += rowh + ceil(shown / 2) * (btnh + gap);
	}
	if (ca_search_text[0] != ee_pal_search_seen)
	{
		ee_pal_search_seen = ca_search_text[0];
		ee_pal_scroll = 0;
	}
	ca_list_begin("ee_palette", pos, size, content_h, ee_pal_scroll);
	y = pos_y - ee_pal_scroll;
	for (g = 0; g < ee_pal_groups.length; g++)
	{
		local float shown;
		shown = 0;
		for (i = 0; i < ee_pal_group_count[g]; i++)
		{
			idx = ee_pal_order[ee_pal_group_first[g] + i];
			if (ee_match(ee_templates[idx].label, ca_search_text[0]))
				shown += 1;
		}
		if (shown == 0)
			continue;
		ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh, ee_pal_groups[g], CA_GOLD);
		drawfill([pos_x + 8 * ca_scale_f, y + rowh - 1, 0],
			[size_x - 28 * ca_scale_f, 1, 0], CA_BORDER, 0.7, 0);
		y += rowh;
		col = 0;
		for (i = 0; i < ee_pal_group_count[g]; i++)
		{
			idx = ee_pal_order[ee_pal_group_first[g] + i];
			if (!ee_match(ee_templates[idx].label, ca_search_text[0]))
				continue;
			badge = "";
			if (idx < 9)
				badge = sprintf("%i", (int)(idx + 1));
			else if (idx == 9)
				badge = "0";
			if (badge != "")
				label = strcat("[", badge, "] ", ee_templates[idx].label);
			else
				label = ee_templates[idx].label;
			if (y + btnh > pos_y + size_y)
			{
				col += 1;
				if (col >= 2)
				{
					col = 0;
					y += btnh + gap;
				}
				continue;
			}
			if (ca_button([pos_x + 8 * ca_scale_f + col * (bw + gap), y, 0],
				[bw, btnh, 0], label, ee_ghost_tmpl == idx, FALSE))
			{
				if (editfieldtype)
					ee_finish_edit();
				ca_search_focus = -1;
				palette_open = FALSE;
				//insert (non-ghost) placement uses the centre ray, not
				//the ray through the panel the user just clicked
				o = unproject(vidsize * 0.5);
				t = unproject((vidsize * 0.5) + '0 0 8192');
				ee_palette_pick(idx, o, t);
			}
			if (ca_hovered([pos_x + 8 * ca_scale_f + col * (bw + gap), y, 0], [bw, btnh, 0]))
				ca_tooltip(sprintf("%s - click to place", ee_templates[idx].label));
			col += 1;
			if (col >= 2)
			{
				col = 0;
				y += btnh + gap;
			}
		}
		if (col > 0)
			y += btnh + gap;
	}
	if (content_h == 0)
		ca_text([pos_x + 8 * ca_scale_f, pos_y + 4 * ca_scale_f, 0], rowh,
			"No templates match the search", CA_TEXT_2);
	ca_list_end(pos, size, content_h, ee_pal_scroll);
};

//entity list rows: map ents, then live placed (encoded -1-i like selection)
#define EE_LIST_MAX 4096
static int ee_list_idx[EE_LIST_MAX];
static int ee_list_count;

void(vector pos, vector size) ee_draw_entlist =
{
	local float e, i, y, content_h, rowh;
	local string classn, label;
	rowh = ca_row_h();
	if (ca_search_text[1] != ee_list_search_seen)
	{
		ee_list_search_seen = ca_search_text[1];
		ee_list_scroll = 0;
	}
	ee_list_count = 0;
	for (e = 1; e < numents; e++)
	{
		if (!editents[e].fields)
			continue;
		if (ee_list_count >= EE_LIST_MAX)
			break;
		classn = ee_get(&editents[e], "classname");
		if (!ee_match(classn, ca_search_text[1]))
		{
			if (!ee_match(ee_get(&editents[e], "netname"), ca_search_text[1]))
			{
				if (!ee_match(ee_get(&editents[e], "displayname"), ca_search_text[1]))
					continue;
			}
		}
		ee_list_idx[ee_list_count] = e;
		ee_list_count += 1;
	}
	for (e = 0; e < ee_nplaced; e++)
	{
		if (ee_list_count >= EE_LIST_MAX)
			break;
		if (!ee_match(ee_templates[ee_placed[e].tmpl].label, ca_search_text[1]))
			continue;
		ee_list_idx[ee_list_count] = -1 - e;
		ee_list_count += 1;
	}
	content_h = ee_list_count * rowh;
	ca_list_begin("ee_entlist", pos, size, content_h, ee_list_scroll);
	y = pos_y - ee_list_scroll;
	for (i = 0; i < ee_list_count; i++)
	{
		e = ee_list_idx[i];
		if (y >= pos_y)
		{
			if (y + rowh <= pos_y + size_y)
			{
				if (e >= 0)
				{
					classn = ee_get(&editents[e], "classname");
					label = sprintf("%i  %s", (int)e, classn);
					if (ee_get(&editents[e], "netname") != "")
						label = strcat(label, "  ", ee_get(&editents[e], "netname"));
					else if (ee_get(&editents[e], "displayname") != "")
						label = strcat(label, "  ", ee_get(&editents[e], "displayname"));
					if (ca_row([pos_x + 4 * ca_scale_f, y, 0],
						[size_x - 20 * ca_scale_f, rowh, 0], label,
						(e == selectedent) && (ee_placed_sel < 0)))
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						selectedent = e;
						ee_placed_sel = -1;
						delete_armed_ent = -1;
						ee_placed_delete_armed = -1;
						ee_insp_scroll = 0;
						ee_status(sprintf("Selected ent %i %s at %v", (int)e, classn,
							editents[e].org));
					}
				}
				else
				{
					local int pi;
					pi = -1 - e;
					label = sprintf("#%i  %s (placed)", ee_placed[pi].id,
						ee_templates[ee_placed[pi].tmpl].label);
					if (ca_row([pos_x + 4 * ca_scale_f, y, 0],
						[size_x - 20 * ca_scale_f, rowh, 0], label,
						ee_placed[pi].id == ee_placed_sel))
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						ee_placed_sel = ee_placed[pi].id;
						selectedent = -1;
						delete_armed_ent = -1;
						ee_placed_delete_armed = -1;
						ee_status(sprintf("Selected placed #%i %s at %v",
							ee_placed[pi].id,
							ee_templates[ee_placed[pi].tmpl].label,
							ee_placed[pi].org));
					}
				}
			}
		}
		y += rowh;
	}
	if (ee_list_count == 0)
		ca_text([pos_x + 8 * ca_scale_f, pos_y + 4 * ca_scale_f, 0], rowh,
			"No entities match the filter", CA_TEXT_2);
	ca_list_end(pos, size, content_h, ee_list_scroll);
};

void(vector pos, vector size) ee_draw_left =
{
	local float tabw, y;
	if (ca_search_focus >= 0)
	{
		if (editfieldtype)
			ee_finish_edit();
	}
	ca_panel(pos, size, "");
	tabw = size_x * 0.5;
	if (ca_tab(pos, [tabw, ca_tab_h(), 0], "Palette", ee_left_tab == 0))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 0;
	}
	if (ca_tab(pos + [tabw, 0, 0], [tabw, ca_tab_h(), 0],
		sprintf("Entities (%i)", (int)(numents > 0 ? numents - 1 : 0) + ee_nplaced), ee_left_tab == 1))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 1;
	}
	y = pos_y + ca_tab_h() + 6 * ca_scale_f;
	if (ee_left_tab == 0)
	{
		ca_search_field(0, [pos_x + 8 * ca_scale_f, y, 0],
			[size_x - 16 * ca_scale_f, ca_btn_h(), 0], "Search templates...");
		y += ca_btn_h() + 6 * ca_scale_f;
		ee_draw_palette([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
	}
	else
	{
		ca_search_field(1, [pos_x + 8 * ca_scale_f, y, 0],
			[size_x - 16 * ca_scale_f, ca_btn_h(), 0], "Filter classname / name...");
		y += ca_btn_h() + 6 * ca_scale_f;
		ee_draw_entlist([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
	}
};

//--- inspector rows ---
//kind: 0 group header, 1 field, 2 warning, 3 new-key, 4 info line
#define EE_ROW_MAX 220
static int ee_row_kind[EE_ROW_MAX];
static string ee_row_key[EE_ROW_MAX];
static string ee_row_text[EE_ROW_MAX];
static int ee_nrows;

void(int kind, string key, string txt) ee_addrow =
{
	if (ee_nrows >= EE_ROW_MAX)
		return;
	ee_row_kind[ee_nrows] = kind;
	ee_row_key[ee_nrows] = key;
	ee_row_text[ee_nrows] = txt;
	ee_nrows += 1;
};

static string ee_grp_identity[] = {"classname", "netname", "displayname", "type", "model"};
static string ee_grp_transform[] = {"origin", "angles", "angle", "scale", "alpha"};
static string ee_grp_stats[] = {
	"level", "max_health", "exp", "exp_min", "gold", "gold_min",
	"attack_power_min", "attack_power_max", "attack_speed", "attack_length",
	"speed", "turn_speed", "respawn_finished", "dodge_chance", "sight_range",
	"ai_leash_dist", "ai_move_dist", "loottable", "monster_id", "gender",
	"main_hand", "off_hand", "attack_type", "canbackstab"
};

float(string key) ee_in_groups =
{
	local float i;
	for (i = 0; i < ee_grp_identity.length; i++)
	{
		if (ee_grp_identity[i] == key)
			return TRUE;
	}
	for (i = 0; i < ee_grp_transform.length; i++)
	{
		if (ee_grp_transform[i] == key)
			return TRUE;
	}
	for (i = 0; i < ee_grp_stats.length; i++)
	{
		if (ee_grp_stats[i] == key)
			return TRUE;
	}
	return FALSE;
};

float(float gid) ee_group_count =
{
	if (gid == 0)
		return ee_grp_identity.length;
	if (gid == 1)
		return ee_grp_transform.length;
	return ee_grp_stats.length;
};
string(float gid, float i) ee_group_key =
{
	if (gid == 0)
		return ee_grp_identity[i];
	if (gid == 1)
		return ee_grp_transform[i];
	return ee_grp_stats[i];
};
void(entedit_t *ent, string title, float gid) ee_add_group =
{
	local float i, shown, nkeys;
	nkeys = ee_group_count(gid);
	shown = 0;
	for (i = 0; i < nkeys; i++)
	{
		if (ee_get(ent, ee_group_key(gid, i)) != "")
			shown += 1;
	}
	if (shown == 0)
		return;
	ee_addrow(0, "", title);
	for (i = 0; i < nkeys; i++)
	{
		if (ee_get(ent, ee_group_key(gid, i)) != "")
			ee_addrow(1, ee_group_key(gid, i), "");
	}
};

void(entedit_t *ent) ee_build_rows =
{
	local float i, other;
	ee_nrows = 0;
	ee_validate(ent);
	for (i = 0; i < ee_nwarn; i++)
		ee_addrow(2, "", ee_warn[i]);
	if (ee_advanced)
	{
		ee_addrow(0, "", "All keys (click label to rename)");
		ee_collect_keys(ent);
		for (i = 0; i < ee_nkeys; i++)
			ee_addrow(1, ee_keys[i], "");
		ee_addrow(3, "", "");
		return;
	}
	ee_add_group(ent, "Identity", 0);
	ee_add_group(ent, "Transform", 1);
	ee_add_group(ent, "Stats", 2);
	ee_collect_keys(ent);
	other = 0;
	for (i = 0; i < ee_nkeys; i++)
	{
		if (!ee_in_groups(ee_keys[i]))
			other += 1;
	}
	if (other > 0)
		ee_addrow(4, "", sprintf("%i more key(s) under Advanced", (int)other));
	if (ee_nrows == 0)
		ee_addrow(4, "", "No keys - turn on Advanced to add some");
};

//delete button behaviour, mirrors the Backspace two-press confirm
void() ee_delete_click =
{
	local int pi;
	if (editfieldtype)
		ee_cancel_edit();
	if (ee_placed_sel >= 0)
	{
		pi = ee_placed_index(ee_placed_sel);
		if (pi < 0)
			return;
		if (ee_placed_delete_armed == ee_placed_sel)
		{
			if (gettime(0) <= ee_placed_delete_until)
			{
				ee_pundo_push(2, ee_placed[pi].id, ee_placed[pi].tmpl,
					ee_placed[pi].org, ee_placed[pi].yaw);
				sendevent("PlaceDelete", "f", (float)ee_placed_sel);
				ee_placed_delete_armed = -1;
				return;
			}
		}
		ee_placed_delete_armed = ee_placed_sel;
		ee_placed_delete_until = gettime(0) + 3;
		ee_status(sprintf("Click Delete again to delete placed #%i", ee_placed_sel));
		return;
	}
	if (!ee_valid(selectedent))
		return;
	if (ee_is_worldspawn(selectedent))
	{
		ee_status("worldspawn cannot be deleted");
		return;
	}
	if (delete_armed_ent == selectedent)
	{
		if (gettime(0) <= delete_armed_until)
		{
			editor_ents_delete(selectedent);
			return;
		}
	}
	delete_armed_ent = selectedent;
	delete_armed_until = gettime(0) + 3;
	ee_status(sprintf("Click Delete again to delete ent %i", selectedent));
};

void(vector pos, vector size) ee_draw_inspector =
{
	local float y, rowh, btnh, i, content_h, labelw, armed, newediting;
	local entedit_t *ent;
	local string title, sub, value;
	local float gv;
	rowh = ca_row_h();
	btnh = ca_btn_h();
	ca_panel(pos, size, "");
	ent = 0;
	if (ee_valid(selectedent))
		ent = &editents[selectedent];

	//header
	if (ee_ghost_tmpl >= 0)
	{
		title = sprintf("Placing: %s", ee_templates[ee_ghost_tmpl].label);
		sub = ee_ghost_valid ? "Ghost on surface - click to place" : "No surface under mouse";
	}
	else if (ee_placed_sel >= 0)
	{
		local int pi;
		pi = ee_placed_index(ee_placed_sel);
		if (pi >= 0)
		{
			title = sprintf("Placed #%i  %s", ee_placed[pi].id,
				ee_templates[ee_placed[pi].tmpl].label);
			sub = sprintf("at %v  yaw %g  (%i placed)", ee_placed[pi].org,
				ee_placed[pi].yaw, ee_nplaced);
		}
		else
		{
			title = "Placed entity";
			sub = "";
		}
	}
	else if (ent)
	{
		title = sprintf("Ent %i/%i  %s", selectedent, (int)(numents - 1),
			ee_get(ent, "classname"));
		sub = sprintf("grid %g snap %s   undo %i redo %i", grid_size,
			grid_snap ? "ON" : "OFF", ee_undo_count, ee_redo_count);
	}
	else
	{
		title = "Inspector";
		sub = "Nothing selected - click an entity in the world or list";
	}
	ca_text([pos_x + 8 * ca_scale_f, pos_y + 4 * ca_scale_f, 0], rowh, title, CA_GOLD);
	ca_text([pos_x + 8 * ca_scale_f, pos_y + 4 * ca_scale_f + rowh, 0], rowh,
		ca_clip(sub, size_x - 16 * ca_scale_f),
		(ee_ghost_tmpl >= 0 && !ee_ghost_valid) ? CA_WARN : CA_TEXT_2);
	y = pos_y + 4 * ca_scale_f + rowh * 2 + 4 * ca_scale_f;
	if (ent)
	{
		if (ee_placed_sel < 0)
		{
			if (ee_ghost_tmpl < 0)
			{
				if (ca_toggle([pos_x + 8 * ca_scale_f, y, 0],
					[size_x - 16 * ca_scale_f, rowh, 0], "Advanced (raw keys)", ee_advanced))
				{
					if (editfieldtype)
						ee_finish_edit();
					ee_advanced = !ee_advanced;
					ee_insp_scroll = 0;
				}
				y += rowh + 4 * ca_scale_f;
			}
		}
	}
	drawfill([pos_x + 8 * ca_scale_f, y, 0], [size_x - 16 * ca_scale_f, 1, 0],
		CA_BORDER, 0.7, 0);
	y += 5 * ca_scale_f;

	//toolbar pinned to the panel bottom
	{
		local float ty, bw, gap;
		gap = 4 * ca_scale_f;
		ty = pos_y + size_y - (rowh + rowh + btnh + 14 * ca_scale_f);
		if (ca_toggle([pos_x + 8 * ca_scale_f, ty, 0],
			[size_x - 16 * ca_scale_f, rowh, 0], "Grid snap", grid_snap))
		{
			grid_snap = !grid_snap;
			ee_status(sprintf("Grid snap %s (size %g)", grid_snap ? "ON" : "OFF", grid_size));
		}
		gv = grid_size;
		ca_slider("ee_grid", [pos_x + 8 * ca_scale_f, ty + rowh, 0],
			[size_x - 16 * ca_scale_f, rowh, 0], "Grid size", gv, 1, 64, 0);
		if (gv != grid_size)
		{
			//snap the slider to the allowed grid sizes
			if (gv < 4.5)
				grid_size = 1;
			else if (gv < 12)
				grid_size = 8;
			else if (gv < 24)
				grid_size = 16;
			else if (gv < 48)
				grid_size = 32;
			else
				grid_size = 64;
			grid_snap = TRUE;
		}
		bw = (size_x - 16 * ca_scale_f - gap * 3) * 0.25;
		ty += rowh * 2 + 6 * ca_scale_f;
		if (ca_button([pos_x + 8 * ca_scale_f, ty, 0], [bw, btnh, 0], "Undo", FALSE, FALSE))
		{
			if (ee_placed_sel >= 0)
				ee_placed_undo();
			else
				ee_undo();
		}
		if (ca_hovered([pos_x + 8 * ca_scale_f, ty, 0], [bw, btnh, 0]))
			ca_tooltip("Undo (Ctrl+Z) - cancels any uncommitted edit first");
		if (ca_button([pos_x + 8 * ca_scale_f + (bw + gap), ty, 0], [bw, btnh, 0],
			"Redo", FALSE, FALSE))
			ee_redo();
		if (ca_hovered([pos_x + 8 * ca_scale_f + (bw + gap), ty, 0], [bw, btnh, 0]))
			ca_tooltip("Redo (Ctrl+Y)");
		if (ca_button([pos_x + 8 * ca_scale_f + (bw + gap) * 2, ty, 0], [bw, btnh, 0],
			"Export", FALSE, FALSE))
			ee_export(shiftdown ? TRUE : FALSE);
		if (ca_hovered([pos_x + 8 * ca_scale_f + (bw + gap) * 2, ty, 0], [bw, btnh, 0]))
			ca_tooltip("Export all entities (Shift: selected only) - X / Shift+X");
		armed = FALSE;
		if (delete_armed_ent >= 0)
		{
			if (gettime(0) <= delete_armed_until)
				armed = TRUE;
		}
		if (ee_placed_delete_armed >= 0)
		{
			if (gettime(0) <= ee_placed_delete_until)
				armed = TRUE;
		}
		if (ca_button([pos_x + 8 * ca_scale_f + (bw + gap) * 3, ty, 0], [bw, btnh, 0],
			armed ? "Confirm?" : "Delete", FALSE, TRUE))
			ee_delete_click();
		if (ca_hovered([pos_x + 8 * ca_scale_f + (bw + gap) * 3, ty, 0], [bw, btnh, 0]))
			ca_tooltip(armed ? "Click again to delete (Esc disarms)" : "Delete selected (two clicks, Ctrl+Z undoes)");
	}

	//toolbar Undo/Redo can grow editents and memfree the old array:
	//never carry the ent pointer captured above across it
	ent = 0;
	if (ee_valid(selectedent))
		ent = &editents[selectedent];

	//scrollable body between header and toolbar
	{
		local float body_h;
		body_h = (pos_y + size_y - (rowh + rowh + btnh + 18 * ca_scale_f)) - y;
		if (body_h < rowh * 2)
			body_h = rowh * 2;
		if (ee_ghost_tmpl >= 0)
		{
			ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
				"Click in the world to place.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh, 0], rowh,
				"Shift+click stamps copies.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh * 2, 0], rowh,
				", / . rotate, Esc cancels.", CA_TEXT_1);
			if (ca_button([pos_x + 8 * ca_scale_f, y + rowh * 3 + 6 * ca_scale_f, 0],
				[120 * ca_scale_f, btnh, 0], "Cancel placement", FALSE, TRUE))
			{
				ee_ghost_tmpl = -1;
				ee_status("Placement cancelled");
			}
			return;
		}
		if (ee_placed_sel >= 0)
		{
			//editable key rows from the server-sent key text; commit
			//respawns the entity (full health) and saves placed.ent
			local int pi, nrows, r;
			local string keys, line, kname;
			local float pos2, nl2, q2;
			pi = ee_placed_index(ee_placed_sel);
			if (pi < 0)
				return;
			ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
				"Live placed entity - click a value to edit.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh, 0], rowh,
				"Enter commits: respawns + saves placed.ent.", CA_TEXT_2);
			y += rowh * 2 + 4 * ca_scale_f;
			body_h -= rowh * 2 + 4 * ca_scale_f;
			//collect editable keys in file order into the row arrays
			ee_nrows = 0;
			keys = ee_placed[pi].keys;
			pos2 = 0;
			while (pos2 < strlen(keys))
			{
				nl2 = strstrofs(keys, "\n", pos2);
				if (nl2 < 0)
				{
					line = substring(keys, pos2, -1);
					pos2 = strlen(keys);
				}
				else
				{
					line = substring(keys, pos2, nl2 - pos2);
					pos2 = nl2 + 1;
				}
				if (substring(line, 0, 1) != "\"")
					continue;
				q2 = strstrofs(line, "\"", 1);
				if (q2 < 0)
					continue;
				kname = substring(line, 1, q2 - 1);
				if (ee_placed_editable(kname))
					ee_addrow(1, kname, "");
			}
			nrows = ee_nrows;
			content_h = nrows * rowh;
			ca_list_begin("ee_pinsp", [pos_x, y, 0], [size_x, body_h, 0],
				content_h, ee_insp_scroll);
			labelw = 118 * ca_scale_f;
			for (r = 0; r < nrows; r++)
			{
				local float ry, editing;
				ry = y + r * rowh - ee_insp_scroll;
				if (ry < y)
					continue;
				if (ry + rowh > y + body_h)
					continue;
				value = ee_placed_get(pi, ee_row_key[r]);
				editing = FALSE;
				if (editfieldtype == 3)
				{
					if (editkey == ee_row_key[r])
						editing = TRUE;
				}
				if (editing)
					value = editbuf;
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(ee_row_key[r], labelw - 12 * ca_scale_f),
					editing ? CA_GOLD : CA_TEXT_2);
				if (ca_field([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0],
					value, editing, editcursor, ""))
				{
					if (!editing)
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						ee_begin_placed_edit(ee_row_key[r]);
					}
				}
				if (ca_hovered([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0]))
					ca_tooltip("Click to edit - Enter commits (respawns + saves), Esc cancels");
			}
			if (ca_consume_click([pos_x, y, 0], [size_x - 12 * ca_scale_f, body_h]))
			{
				if (editfieldtype)
					ee_finish_edit();
			}
			ca_list_end([pos_x, y, 0], [size_x, body_h, 0], content_h, ee_insp_scroll);
			return;
		}
		if (!ent)
		{
			ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
				"Pick a template on the left to place,", CA_TEXT_2);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh, 0], rowh,
				"or click an entity to inspect it.", CA_TEXT_2);
			return;
		}
		ee_build_rows(ent);
		content_h = ee_nrows * rowh;
		ca_list_begin("ee_insp", [pos_x, y, 0], [size_x, body_h, 0],
			content_h, ee_insp_scroll);
		labelw = 118 * ca_scale_f;
		for (i = 0; i < ee_nrows; i++)
		{
			local float ry;
			ry = y + i * rowh - ee_insp_scroll;
			if (ry < y)
				continue;
			if (ry + rowh > y + body_h)
				continue;	//no half-hidden rows clickable under the toolbar
			if (ee_row_kind[i] == 0)
			{
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ee_row_text[i], CA_GOLD);
			}
			else if (ee_row_kind[i] == 2)
			{
				drawfill([pos_x + 4 * ca_scale_f, ry + 1, 0],
					[size_x - 20 * ca_scale_f, rowh - 2, 0], '0.20 0.14 0.02', 0.85, 0);
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(ee_row_text[i], size_x - 28 * ca_scale_f), CA_WARN);
			}
			else if (ee_row_kind[i] == 4)
			{
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(ee_row_text[i], size_x - 28 * ca_scale_f), CA_TEXT_2);
			}
			else if (ee_row_kind[i] == 3)
			{
				newediting = FALSE;
				if (editfieldtype == 1)
				{
					if (editkey == "")
						newediting = TRUE;
				}
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh, "+ new key", CA_TEXT_2);
				if (ca_field([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0],
					newediting ? editbuf : "",
					newediting, editcursor, "click, type key, Enter"))
				{
					if (!newediting)
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						editkey = "";
						ee_begin_edit(1);
					}
				}
				if (ca_hovered([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0]))
					ca_tooltip("Add a key: type its name, Enter, then its value, Enter");
			}
			else
			{
				local vector labcol;
				local float editing;
				value = ee_get(ent, ee_row_key[i]);
				labcol = CA_TEXT_2;
				if (ee_numeric_key(ee_row_key[i]))
				{
					if (value != "")
					{
						if (!ee_is_numeric(value))
							labcol = CA_WARN;
					}
				}
				editing = FALSE;
				if (editfieldtype == 2)
				{
					if (editkey == ee_row_key[i])
						editing = TRUE;
				}
				if (editing)
					value = editbuf;	//buffered text, entity not yet touched
				if (editfieldtype == 1)
				{
					if (editkey == ee_row_key[i])
					{
						if (editkey != "")
							labcol = CA_GOLD;
					}
				}
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip((editfieldtype == 1 && editkey == ee_row_key[i] && editkey != "") ? strcat(editbuf, "_") : ee_row_key[i],
						labelw - 12 * ca_scale_f), labcol);
				if (ee_advanced)
				{
					//click the label to rename the key (existing cursor logic)
					if (ca_consume_click([pos_x + 4 * ca_scale_f, ry, 0],
						[labelw - 8 * ca_scale_f, rowh, 0]))
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						editkey = ee_row_key[i];
						ee_begin_edit(1);
					}
				}
				if (ca_field([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0],
					value, editing, editcursor, ""))
				{
					if (!editing)
					{
						if (editfieldtype)
							ee_finish_edit();
						ca_search_focus = -1;
						editkey = ee_row_key[i];
						ee_begin_edit(2);
					}
				}
				if (ca_hovered([pos_x + labelw, ry + 1, 0],
					[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0]))
				{
					if (ee_advanced)
						ca_tooltip("Click value to edit (Enter commits, Esc cancels); click label to rename key");
					else
						ca_tooltip("Click to edit - Enter commits, Esc cancels");
				}
			}
		}
		//click in the body below/between rows: commit the buffered
		//edit, never start a hidden one. Row widgets above consume
		//their clicks first, so this only fires on empty body space.
		if (ca_consume_click([pos_x, y, 0], [size_x - 12 * ca_scale_f, body_h]))
		{
			if (editfieldtype)
				ee_finish_edit();
		}
		ca_list_end([pos_x, y, 0], [size_x, body_h, 0], content_h, ee_insp_scroll);
	}
};

void(vector mousepos) editor_ents_overlay =
{
	local float top, ph;
	local string line;
	ee_check_mapchange();
	top = ca_top_h();
	ph = vidsize_y - top - ca_bottom_h();
	if (ca_panels_visible)
	{
		ee_draw_left([0, top, 0], [ee_left_w(), ph, 0]);
		ee_draw_inspector([vidsize_x - ee_right_w(), top, 0], [ee_right_w(), ph, 0]);
	}
	//ghost banner stays visible even with panels hidden (Tab)
	if (ee_ghost_tmpl >= 0)
	{
		line = sprintf("PLACING %s  yaw %g", ee_templates[ee_ghost_tmpl].label, ee_ghost_yaw);
		drawfill([(vidsize_x - stringwidth(line, FALSE, ca_font()) - 24 * ca_scale_f) * 0.5,
			top + 8 * ca_scale_f, 0],
			[stringwidth(line, FALSE, ca_font()) + 24 * ca_scale_f, ca_row_h(), 0],
			CA_BG_DARK, 0.85, 0);
		ca_text_c([(vidsize_x - stringwidth(line, FALSE, ca_font()) - 24 * ca_scale_f) * 0.5,
			top + 8 * ca_scale_f, 0],
			[stringwidth(line, FALSE, ca_font()) + 24 * ca_scale_f, ca_row_h(), 0],
			line, ee_ghost_valid ? CA_OK : CA_DANGER);
	}
};
