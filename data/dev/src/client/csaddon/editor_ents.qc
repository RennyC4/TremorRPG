// editor_ents.qc - CSAddon entity editor (Tremor RPG Batch A+B)
//
// Keys (ENTITIES mode, not editing text):
//   LMB            select entity (click panel row to edit that key)
//   P              spawn palette (overworld: ghost live placement, click places,
//                  Shift+click stamps, Esc cancels; elsewhere inserts into map list)
//   M / I          move selected to mouse point / clone selected to mouse point
//   , / .          rotate yaw -15 / +15 deg (syncs angles + angle)
//   Arrows         nudge XY by grid step      PgUp/PgDn  nudge Z (panel hover: scroll list)
//   G / Shift+G    toggle grid snap / cycle grid size 1,8,16,32,64
//   Backspace/Del  delete (two-press confirm within 3s; Esc/other key disarms)
//   Ctrl+Z/Ctrl+Y  undo / redo (aliases U / Shift+U), 64-step ring
//   X / Shift+X    export all entities / selected only to data/csaddon_<map>.ent
//   Mouse wheel    scroll key list (panel hovered)
//   Esc            close palette / disarm delete / deselect
// Text editing: Left/Right/Home/End cursor, Backspace/Delete, Enter commit, Esc cancel.
// worldspawn (ent 0) can never be moved/cloned/deleted.

#define EE_PANELW 260
#define EE_MAXKEYS 160
#define EE_UNDO_MAX 64

static int selectedent;
static entity tempent;
static string editkey;
static int editfieldtype;	//0 = not editing. 1 = editing the fieldname. 2 = editing the value
static int editcursor;		//cursor position inside the edited key name / value
static string editbefore;	//snapshot taken when text editing started (for undo)
static int editbeforeent;
static int panel_scroll;
static float palette_open;
var int delete_armed_ent = -1;	//entity index armed for delete, -1 = none
static float delete_armed_until;
var float grid_snap = 1;
var float grid_size = 16;
static string statusmsg;
static float status_until;
static string ee_lastmap;
static string ee_dlg_cache_name;
static float ee_dlg_cache_ok;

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
} ee_placed_t;
static ee_placed_t ee_placed[1000];
static int ee_nplaced;

//placed undo: kind 1 = placed (undo deletes), 2 = deleted (undo re-places),
//3 = moved/rotated (undo moves back to org/yaw)
typedef struct
{
	int kind;
	int id;
	int tmpl;
	vector org;
	float yaw;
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

vector(vector v) ee_snapvec =
{
	return [ee_snap1(v[0]), ee_snap1(v[1]), ee_snap1(v[2])];
};

void(int need) ee_grow =
{
	local entedit_t *newents;
	local int newcap;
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
		value = strreplace("\\", "\\\\", value);
		value = strreplace("\"", "\\\"", value);
		value = strreplace("\n", "\\n", value);
		value = strreplace("\t", "\\t", value);
		value = strreplace("\r", "\\r", value);
		n = strcat(n, "\"", key, "\" \"", value, "\"\n");
	}
	return n;
};

void(entedit_t *ent) editor_ents_edited =
{
	terrain_edit(TEREDIT_ENT_SET, ent - editents, reforment(ent));
};

inline float(string model) modelindexforname =
{
	precache_model(model);
	setmodel(tempent, model);
	return tempent.modelindex;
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
		nent->modelindex = modelindexforname(s);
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
			nent->modelindex = modelindexforname(entclasses[i].model);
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
		terrain_edit(TEREDIT_ENT_SET, idx, __NULL__);
		if (selectedent == idx)
			selectedent = 0;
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
	if (ee_valid(u.ent))
		selectedent = u.ent;
	ee_status(sprintf("Undo ent %i", u.ent));
};

void() ee_redo =
{
	local ee_undo_t u;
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
	if (ee_valid(u.ent))
		selectedent = u.ent;
	ee_status(sprintf("Redo ent %i", u.ent));
};

//--- entity lifecycle ------------------------------------------------------
entedit_t*() editor_ents_new =
{
	local int nent;
	nent = terrain_edit(TEREDIT_ENT_ADD, "");
	ee_grow(nent + 1);
	if (nent >= numents)
		numents = nent + 1;
	if (editents[nent].fields)
		hash_destroytab(editents[nent].fields);
	editents[nent].fields = hash_createtab(12, EV_STRING);
	editents[nent].modelindex = 0;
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
	terrain_edit(TEREDIT_ENT_SET, idx, __NULL__);
	if (selectedent == idx)
		selectedent = 0;
	editfieldtype = 0;
	editkey = "";
	delete_armed_ent = -1;
	ee_commit(idx, before);
	ee_status(sprintf("Deleted ent %i (Ctrl+Z undoes)", idx));
};

entedit_t*(entedit_t *o) editor_ents_clone =
{
	local int i;
	local string key;
	local entedit_t *n;
	n = editor_ents_new();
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
	selectedent = 0;
	editfieldtype = 0;
	editkey = "";
	panel_scroll = 0;
	delete_armed_ent = -1;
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
	if (!new)
	{
		if (idx >= numents)
			return;	//deleting an ent that doesn't exist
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
			selectedent = 0;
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
	if (!ent)
		return 0;
	if (!ent->fields)
		return 0;
	for (i = 0; ; i++)
	{
		key = hash_getkey(ent->fields, i);
		if isnull(key)
			break;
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

//one entity in area_ents .ent format: { "key" "value" ... } sorted keys
string(entedit_t *ent) ee_export_ent =
{
	local string out, value;
	local int i;
	out = "{\n";
	ee_collect_keys(ent);
	for (i = 0; i < ee_nkeys; i++)
	{
		value = ee_get(ent, ee_keys[i]);
		value = strreplace("\\", "\\\\", value);
		value = strreplace("\"", "\\\"", value);
		value = strreplace("\n", "\\n", value);
		out = strcat(out, "\"", ee_keys[i], "\" \"", value, "\"\n");
	}
	out = strcat(out, "}\n");
	return out;
};

void(float selectedonly) ee_export =
{
	local string fname, path;
	local filestream fh;
	local int e, count;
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
	path = strcat("data/", fname);	//fopen writes land in <gamedir>/data/
	fh = fopen(fname, FILE_WRITE);
	if (fh < 0)
	{
		ee_status(sprintf("Export FAILED: cannot open %s - dumping to console", path));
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
	ee_status(sprintf("Exported %i entities to %s", count, path));
};

//--- placement -------------------------------------------------------------
//mouse trace point, floor-snapped; returns FALSE if the ray hits nothing sane
float(vector o, vector t, entedit_t *ent, vector *outpos) ee_trace_place =
{
	local vector hit, nrm, ext;
	if (vlen(t - o) > 8192)
		t = o + normalize(t - o) * 8192;
	traceline(o, t, TRUE, world);
	if (trace_fraction >= 1)
		return FALSE;
	if (trace_allsolid)
		return FALSE;
	hit = trace_endpos;
	nrm = trace_plane_normal;
	//settle onto the floor below the hit (walls/ceilings keep the hit point)
	if (nrm[2] > 0.5)
	{
		traceline(hit + '0 0 32', hit - '0 0 512', TRUE, world);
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
	*outpos = ee_snapvec(*outpos);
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
	ent = editor_ents_new();
	idx = ent - editents;
	fcount = tokenize(ee_templates[tmpl].keys);
	for (f = 0; f + 1 < fcount; f += 2)
		ee_set(ent, argv(f), argv(f + 1));
	editor_ents_updated(ent);	//bbox known before placement
	if (!ee_trace_place(o, t, ent, &pos))
	{
		pos = o + normalize(t - o) * 256;
		pos = ee_snapvec(pos);
		ee_status("Palette: no surface under mouse, placed 256u ahead");
	}
	ee_set(ent, "origin", sprintf("%v", pos));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(idx, "");
	selectedent = idx;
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

entedit_t ee_tmpl_ent[16];
static float ee_tmpl_built[16];

//preview ent (model/bbox/colour) for a palette template, built once
entedit_t*(int tmpl) ee_template_ent =
{
	local int f, fcount;
	if (tmpl < 0 || tmpl >= ee_templates.length)
		return 0;
	if (!ee_tmpl_built[tmpl])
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
	ee_pundo_count++;
};

void() ee_placed_request =
{
	sendevent("PlaceList", "");
};

void(int tmpl) ee_ghost_begin =
{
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
	ee_placed[i].org = ee_snapvec(ee_placed[i].org + delta);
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
		local float id, yaw;
		local int tmpl;
		local vector org;
		id = readfloat();
		tmpl = readbyte();
		org_x = readcoord();
		org_y = readcoord();
		org_z = readcoord();
		yaw = readfloat();
		if (ee_nplaced < 1000)
		{
			ee_placed[ee_nplaced].id = id;
			ee_placed[ee_nplaced].tmpl = tmpl;
			ee_placed[ee_nplaced].org = org;
			ee_placed[ee_nplaced].yaw = yaw;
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
					selectedent = 0;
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
	pos = ee_snapvec(ent->org + delta);
	ee_set(ent, "origin", sprintf("%v", pos));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(selectedent, before);
};

void() editor_ents_addentities =
{
	local int e;
	local string shadername;
	if (!tempent)
	{
		tempent = spawn();
		editor_ents_reload();
	}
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

//start text editing on the selected entity; captures the undo snapshot
void(int fieldtype) ee_begin_edit =
{
	editfieldtype = fieldtype;
	editbeforeent = selectedent;
	if (ee_valid(selectedent))
		editbefore = reforment(&editents[selectedent]);
	else
		editbefore = "";
	if (fieldtype == 1)
		editcursor = strlen(editkey);
	else
		editcursor = strlen(ee_get(&editents[selectedent], editkey));
};

void() ee_finish_edit =
{
	editfieldtype = 0;
	ee_commit(editbeforeent, editbefore);
};

void() ee_cancel_edit =
{
	editfieldtype = 0;
	ee_apply_snapshot(editbeforeent, editbefore);
	if (ee_valid(editbeforeent))
		selectedent = editbeforeent;
};

float(float key, float unic, vector mousepos) editor_ents_key =
{
	local vector t, o, pos;
	local entedit_t *ent;
	local string value, before;
	local int e, row, idx;
	local float bestfrac, step;
	local int bestent;

	t = mousefar;
	o = mousenear;
	ee_check_mapchange();

	//any key other than the confirming Backspace/Del disarms a pending delete
	if (delete_armed_ent >= 0)
	{
		if (key != K_BACKSPACE)
		{
			if (key != K_DEL)
				delete_armed_ent = -1;
		}
		if (gettime(0) > delete_armed_until)
			delete_armed_ent = -1;
	}

	//--- mouse wheel scrolls the key list when the panel is hovered ---
	if (key == K_MWHEELUP || key == K_MWHEELDOWN)
	{
		if (mousepos_x >= EE_PANELW)
			return FALSE;
		if (key == K_MWHEELUP)
			panel_scroll -= 3;
		else
			panel_scroll += 3;
		if (panel_scroll < 0)
			panel_scroll = 0;
		return TRUE;
	}

	//--- palette input ---
	if (palette_open)
	{
		if (key == K_ESCAPE || unic == 'p' || unic == 'P')
		{
			palette_open = FALSE;
			return TRUE;
		}
		if (key == K_MOUSE1)
		{
			if (mousepos_x >= EE_PANELW + 8)
			{
				if (mousepos_x < EE_PANELW + 248)
				{
					row = (mousepos_y - 32) / 12;
					if (row >= 0)
					{
						if (row < ee_templates.length)
						{
							ee_palette_pick(row, o, t);
							return TRUE;
						}
					}
				}
			}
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
		return TRUE;	//palette swallows other keys
	}


	//--- ghost live placement input ---
	if (ee_ghost_tmpl >= 0)
	{
		if (key == K_ESCAPE || unic == 'p' || unic == 'P')
		{
			ee_ghost_tmpl = -1;
			ee_status("Placement cancelled");
			return TRUE;
		}
		if (key == K_MOUSE1)
		{
			if (mousepos_x >= EE_PANELW)
				ee_ghost_place();
			return TRUE;
		}
		if (unic == ',')
		{
			ee_ghost_yaw -= 15;
			return TRUE;
		}
		if (unic == '.')
		{
			ee_ghost_yaw += 15;
			return TRUE;
		}
		if (unic == 'g' || unic == 'G')
		{
			//fall through to the snap toggle below by clearing ghost check:
			//handled inline here to keep ghost mode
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

	//--- mouse select / panel click ---
	if (key == K_MOUSE1)
	{
		if (mousepos_x < EE_PANELW)
		{
			if (mousepos_y < 32)
				return TRUE;
			if (!ee_valid(selectedent))
				return TRUE;
			if (editfieldtype)
				ee_finish_edit();
			ee_collect_keys(&editents[selectedent]);
			row = (mousepos_y - 32) / 8 + panel_scroll;
			if (mousepos_y >= 32)
			{
				if (row >= 0)
				{
					if (row < ee_nkeys)
					{
						editkey = ee_keys[row];
						ee_begin_edit(2);
						return TRUE;
					}
				}
			}
			editkey = "";
			ee_begin_edit(1);
			return TRUE;
		}
		if (editfieldtype)
			ee_finish_edit();
		if (vlen(t - o) > 8192)
			t = o + normalize(t - o) * 8192;
		bestfrac = 1;
		bestent = selectedent;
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
			if (bestfrac > trace_fraction)
			{
				bestfrac = trace_fraction;
				bestent = e;
			}
		}

		//placed markers compete with map entities for the click
		for (e = 0; e < ee_nplaced; e++)
		{
			local entedit_t *te;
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
			if (bestfrac > trace_fraction)
			{
				bestfrac = trace_fraction;
				bestent = -1 - e; //placed marker, encoded
			}
		}
		tempent.modelindex = 0;
		if (bestent < 0)
		{
			ee_placed_sel = ee_placed[-1 - bestent].id;
			selectedent = 0;
			ee_status(sprintf("Selected placed #%i %s (arrows nudge, ,/. rotate, M move, Backspace x2 delete)",
				ee_placed_sel, ee_templates[ee_placed[-1 - bestent].tmpl].label));
		}
		else
		{
			ee_placed_sel = -1;
			if (bestent != selectedent)
				panel_scroll = 0;
			selectedent = bestent;
		}
		return TRUE;
	}

	//--- text editing (key name) ---
	if (editfieldtype == 1)
	{
		if (!ee_valid(selectedent))
		{
			editfieldtype = 0;
			return FALSE;
		}
		if (key == K_ESCAPE)
			ee_cancel_edit();
		else if (key == K_LEFTARROW)
		{
			if (editcursor > 0)
				editcursor--;
		}
		else if (key == K_RIGHTARROW)
		{
			if (editcursor < strlen(editkey))
				editcursor++;
		}
		else if (key == K_HOME)
			editcursor = 0;
		else if (key == K_END)
			editcursor = strlen(editkey);
		else if (key == K_BACKSPACE)
		{
			if (editcursor > 0)
			{
				editkey = strcat(substring(editkey, 0, editcursor - 1), substring(editkey, editcursor, -1));
				editcursor--;
			}
			else if (editkey == "")
				ee_cancel_edit();
		}
		else if (key == K_DEL)
		{
			if (editcursor < strlen(editkey))
				editkey = strcat(substring(editkey, 0, editcursor), substring(editkey, editcursor + 1, -1));
		}
		else if (key == K_ENTER)
		{
			if (editkey != "")
			{
				ent = &editents[selectedent];
				if (ee_get(ent, editkey) == "")
					ee_set(ent, editkey, "");
				editor_ents_edited(ent);
				editfieldtype = 2;
				editcursor = strlen(ee_get(ent, editkey));
			}
		}
		else if (unic)
		{
			if (unic >= 32)
			{
				editkey = strcat(substring(editkey, 0, editcursor), chr2str(unic), substring(editkey, editcursor, -1));
				editcursor++;
			}
		}
		else
			return FALSE;
		return TRUE;
	}

	//--- text editing (value) ---
	if (editfieldtype == 2)
	{
		if (!ee_valid(selectedent))
		{
			editfieldtype = 0;
			return FALSE;
		}
		ent = &editents[selectedent];
		value = ee_get(ent, editkey);
		if (editcursor > strlen(value))
			editcursor = strlen(value);
		if (key == K_ESCAPE)
		{
			ee_cancel_edit();
			return TRUE;
		}
		else if (key == K_LEFTARROW)
		{
			if (editcursor > 0)
				editcursor--;
			return TRUE;
		}
		else if (key == K_RIGHTARROW)
		{
			if (editcursor < strlen(value))
				editcursor++;
			return TRUE;
		}
		else if (key == K_HOME)
		{
			editcursor = 0;
			return TRUE;
		}
		else if (key == K_END)
		{
			editcursor = strlen(value);
			return TRUE;
		}
		else if (key == K_BACKSPACE)
		{
			if (editcursor > 0)
			{
				value = strcat(substring(value, 0, editcursor - 1), substring(value, editcursor, -1));
				editcursor--;
			}
			else if (value == "")
			{
				hash_delete(ent->fields, editkey);
				editor_ents_updated(ent);
				editor_ents_edited(ent);
				ee_finish_edit();
				return TRUE;
			}
		}
		else if (key == K_DEL)
		{
			if (editcursor < strlen(value))
				value = strcat(substring(value, 0, editcursor), substring(value, editcursor + 1, -1));
		}
		else if (key == K_ENTER)
		{
			if (shiftdown)
			{
				value = strcat(substring(value, 0, editcursor), "\n", substring(value, editcursor, -1));
				editcursor++;
			}
			else
			{
				ee_finish_edit();
				return TRUE;
			}
		}
		else if (unic)
		{
			if (unic >= 32)
			{
				value = strcat(substring(value, 0, editcursor), chr2str(unic), substring(value, editcursor, -1));
				editcursor++;
			}
			else
				return TRUE;
		}
		else
			return FALSE;
		ee_set(ent, editkey, value);
		editor_ents_updated(ent);
		editor_ents_edited(ent);
		return TRUE;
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
			if (mousepos_x >= EE_PANELW)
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
			local int pi;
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
			local int pi;
			local entedit_t *te;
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
		if (selectedent)
		{
			selectedent = 0;
			return TRUE;
		}
		return FALSE;
	}
	if (unic == 'p' || unic == 'P')
	{
		palette_open = TRUE;
		ee_placed_request();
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
		if (mousepos_x < EE_PANELW)
		{
			if (key == K_PGUP)
				panel_scroll -= 10;
			else
				panel_scroll += 10;
			if (panel_scroll < 0)
				panel_scroll = 0;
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
			idx = ent - editents;
			ee_set(ent, "origin", sprintf("%v", pos));
			editor_ents_updated(ent);
			editor_ents_edited(ent);
			ee_commit(idx, "");
			selectedent = idx;
			panel_scroll = 0;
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
	for (i = 0; i < ee_nkeys; i++)
	{
		if (ee_numeric_key(ee_keys[i]))
		{
			value = ee_get(ent, ee_keys[i]);
			if (value != "")
			{
				if (!ee_is_numeric(value))
					ee_addwarn(sprintf("! %s = \"%s\" is not numeric", ee_keys[i], value));
			}
		}
	}
};

static string ee_help[] =
{
	"P palette  M move  I clone  ,/. rotate",
	"Arrows nudge XY  PgUp/Dn Z (panel:scroll)",
	"G snap toggle  Shift+G grid size",
	"Backspace x2 delete  Esc deselect",
	"Ctrl+Z/Y undo/redo (U / Shift+U)",
	"X export all  Shift+X export selected",
	"Wheel scroll keys  click row to edit",
	"Edit: Left/Right/Home/End, Enter ok,",
	"      Esc cancel, Shift+Enter newline",
};

void(vector mousepos) editor_ents_overlay =
{
	local int i, row, visible, maxscroll, hoverrow, off;
	local vector pos, col;
	local string key, value, line, classn;
	local entedit_t *ent;

	ee_check_mapchange();
	drawfill('0 16 0', [EE_PANELW, vidsize_y - 16, 0], '0 0 0', 0.45);

	ent = 0;
	if (ee_valid(selectedent))
		ent = &editents[selectedent];

	if (ent)
	{
		classn = ee_get(ent, "classname");
		drawstring('0 16 0', sprintf("ENT %i/%i %s", selectedent, (int)(numents - 1), classn), '8 8 0', '1 1 0.4', 1, 0);
	}
	else
		drawstring('0 16 0', sprintf("ENT -/%i (click to select)", (int)(numents - 1)), '8 8 0', '1 1 0.4', 1, 0);
	drawstring('0 24 0', sprintf("grid %g snap %s  undo %i redo %i", grid_size, grid_snap ? "ON" : "OFF", ee_undo_count, ee_redo_count), '8 8 0', '0.6 0.9 1', 1, 0);

	if (ent)
		ee_validate(ent);
	else
		ee_nwarn = 0;

	//key rows between y=32 and the warnings/help block at the bottom
	visible = (vidsize_y - 32 - (ee_help.length + 1) * 8 - ee_nwarn * 8) / 8;
	if (visible < 3)
		visible = 3;
	if (ent)
		ee_collect_keys(ent);
	else
		ee_nkeys = 0;
	maxscroll = ee_nkeys - visible;
	if (maxscroll < 0)
		maxscroll = 0;
	if (panel_scroll > maxscroll)
		panel_scroll = maxscroll;
	if (panel_scroll < 0)
		panel_scroll = 0;

	hoverrow = -1;
	if (!editfieldtype)
	{
		if (mousepos_x < EE_PANELW)
		{
			if (mousepos_y >= 32)
				hoverrow = (mousepos_y - 32) / 8 + panel_scroll;
		}
	}

	pos = '0 32 0';
	for (row = 0; row < visible; row++)
	{
		i = row + panel_scroll;
		if (i >= ee_nkeys)
			break;
		key = ee_keys[i];
		value = ee_get(ent, key);
		col = '1 1 1';
		if (i == hoverrow)
			col = '1 0.4 0.4';
		if (editfieldtype == 2)
		{
			if (key == editkey)
			{
				//editing row: raw text with cursor, scrolled to keep cursor visible
				line = strcat(key, ": ", substring(value, 0, editcursor), "|", substring(value, editcursor, -1));
				off = strlen(key) + 2 + editcursor - 30;
				if (off < 0)
					off = 0;
				line = substring(line, off, 32);
				drawrawstring(pos, line, '8 8 0', '0.4 0.8 1', 1, 0);
				pos_y += 8;
				continue;
			}
		}
		value = strreplace("^", "^^", value);
		value = strreplace("\\", "^5\\\\^7", value);
		value = strreplace("\"", "^5\\\"^7", value);
		value = strreplace("\n", "^5\\n^7", value);
		line = sprintf("%s: %s", key, value);
		if (strlen(line) > 32)
			line = strcat(substring(line, 0, 31), ">");
		drawstring(pos, line, '8 8 0', col, 1, 0);
		pos_y += 8;
	}
	if (editfieldtype == 1)
	{
		line = strcat(substring(editkey, 0, editcursor), "|", substring(editkey, editcursor, -1), ": <new key, Enter>");
		drawrawstring(pos, substring(line, 0, 32), '8 8 0', '0.4 0.8 1', 1, 0);
		pos_y += 8;
	}
	else if (ee_nkeys > visible)
		drawstring(pos, sprintf("  (%i-%i of %i, wheel/Pg to scroll)", (int)(panel_scroll + 1), (int)(panel_scroll + row), ee_nkeys), '8 8 0', '0.6 0.6 0.6', 1, 0);

	//warnings + help pinned to the bottom of the panel
	pos = [0, vidsize_y - (ee_help.length + 1 + ee_nwarn) * 8, 0];
	for (i = 0; i < ee_nwarn; i++)
	{
		drawstring(pos, substring(ee_warn[i], 0, 32), '8 8 0', '1 0.75 0.2', 1, 0);
		pos_y += 8;
	}
	for (i = 0; i < ee_help.length; i++)
	{
		drawstring(pos, ee_help[i], '8 8 0', '0.55 0.75 0.55', 1, 0);
		pos_y += 8;
	}

	//spawn palette
	if (palette_open)
	{
		drawfill([EE_PANELW + 4, 24, 0], [248, ee_templates.length * 12 + 16, 0], '0 0 0', 0.6);
		drawstring([EE_PANELW + 8, 24, 0], "SPAWN PALETTE (click or 1-9/0, Esc)", '8 8 0', '1 1 0.4', 1, 0);
		for (i = 0; i < ee_templates.length; i++)
		{
			col = '1 1 1';
			if (mousepos_x >= EE_PANELW + 8)
			{
				if (mousepos_x < EE_PANELW + 248)
				{
					if ((mousepos_y - 32) / 12 == i)
						col = '1 0.4 0.4';
				}
			}
			if (i < 9)
				line = sprintf("%i %s", (int)(i + 1), ee_templates[i].label);
			else if (i == 9)
				line = sprintf("0 %s", ee_templates[i].label);
			else
				line = strcat("  ", ee_templates[i].label);
			drawstring([EE_PANELW + 8, 32 + i * 12, 0], line, '8 8 0', col, 1, 0);
		}
	}


	//ghost / placed selection hint, persistent while active
	if (ee_ghost_tmpl >= 0)
	{
		line = sprintf("PLACING %s yaw %g - click place, Shift+click stamp, ,/. rotate, Esc cancel",
			ee_templates[ee_ghost_tmpl].label, ee_ghost_yaw);
		drawstring([(vidsize_x - strlen(line) * 8) / 2, 32, 0], line, '8 8 0',
			ee_ghost_valid ? '0.5 1 0.5' : '1 0.4 0.4', 1, 0);
	}
	else if (ee_placed_sel >= 0)
	{
		local int pi;
		pi = ee_placed_index(ee_placed_sel);
		if (pi >= 0)
		{
			line = sprintf("PLACED #%i %s at %v yaw %g (%i placed total)",
				ee_placed[pi].id, ee_templates[ee_placed[pi].tmpl].label,
				ee_placed[pi].org, ee_placed[pi].yaw, ee_nplaced);
			drawstring([(vidsize_x - strlen(line) * 8) / 2, 32, 0], line, '8 8 0', '0.55 0.9 1', 1, 0);
		}
	}
	//status / delete-confirm prompt, centre top
	if (delete_armed_ent >= 0)
	{
		if (gettime(0) <= delete_armed_until)
		{
			line = sprintf("Press Backspace again to delete ent %i", delete_armed_ent);
			drawstring([(vidsize_x - strlen(line) * 8) / 2, 16, 0], line, '8 8 0', '1 0.25 0.25', 1, 0);
		}
	}
	else if (statusmsg != "")
	{
		if (gettime(0) <= status_until)
			drawstring([(vidsize_x - strlen(statusmsg) * 8) / 2, 16, 0], statusmsg, '8 8 0', '0.5 1 0.5', 1, 0);
	}
};
