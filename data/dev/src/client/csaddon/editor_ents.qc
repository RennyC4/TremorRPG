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
//   Ctrl+D / I     duplicate placed/group (PlaceBatch clone) / clone to mouse
//   B              scatter brush (sliders in inspector, hold LMB, release commits)
//   N / Shift+N    snap selected / whole group to terrain (+align-normal if on)
//   Ctrl+A         select all placed+area+map    Shift+click add, Ctrl+click toggle
//   LMB drag       box select (Shift additive)   J cycle places, Shift+J bookmark here
//   Left tabs: Palette / Entities (map+placed+existing area) / Prefabs / Places.
//   Existing area ents (sv_areaedit.qc) edit live into the data/data shadow
//   .ent files; set_prop rows are read-only, deleted rows can be undeleted.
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
#define EE_UNDO_MAX 256	//>= EE_SEL_MAX so one group op fits whole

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
// data/area_ents/placed.ent; they are NOT part of the map entity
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
static vector ee_pending_ang;	//pitch yaw roll (PlaceEnt fvv)
static float ee_pending_valid;
static float ee_pending_no_undo;	//re-place from undo: ack must not push a new undo
static vector ee_ghost_ang;	//pitch yaw roll, align-normal fills pitch/roll
//PlaceEnt queue: ghost stamps can click faster than the 0.15s server
//flood limit (a flooded PlaceEnt is refused SILENTLY, no ack), so sends
//are paced through here and acks matched FIFO against the sent queue.
//The old single ee_pending_* slot misattributed rapid stamps: the first
//ack took the second click's org/template and the second got no undo.
typedef struct
{
	int tmpl;
	vector org;
	vector ang;
	float no_undo;
	int gid;
	int seq;
	float sent_at;
} ee_placeent_t;
static ee_placeent_t ee_placeent_out[16];
static int ee_placeent_out_head;
static int ee_placeent_out_count;
static ee_placeent_t ee_placeent_sent[16];
static int ee_placeent_sent_head;
static int ee_placeent_sent_count;
var float ee_snap_terrain = 1;	//settle ghost/group on terrain (N, scatter, stamp)
static float ee_align_normal;	//align pitch/roll to surface normal
var float ee_align_blend = 1;	//0 = upright, 1 = full normal alignment
var vector ee_last_trace_normal = '0 0 1';
static int ee_undo_domain;	//1 = map list, 2 = live placed/area (Ctrl+Z routing)
static int ee_gid_counter;
static int ee_cur_gid;		//group id stamped on undo entries while > 0
static int ee_undo_seq_counter;	//chronology across map/live undo domains
static int ee_cur_undo_seq;	//seq override while an async ack pushes undo
static float ee_place_next_send;	//shared Place* server flood window (0.15s)
static float ee_placed_list_due;	//deferred PlaceList (flood window was shut)
static float ee_area_list_due;	//deferred AreaList (its own flood window)
static float ee_area_rev_stale;	//area op timed out: no pump until fresh list
static float ee_world_stale;	//CSQC_WorldLoaded fired: reload on next ents use
static int ee_group_delete_sig;	//selection signature the delete arm covers
var int ee_prefab_delete_armed = -1;
static float ee_prefab_delete_until;
var int ee_bookmark_delete_armed = -1;
static float ee_bookmark_delete_until;
static float ee_prefabs_retry_after;
var int ee_placed_expect = -1;	//next list chunk expected, -1 = idle
static int ee_placed_list_chunks;
var int ee_area_expect = -1;
static int ee_area_list_chunks;
static float ee_bookmarks_retry_after;

typedef struct
{
	int id;
	int tmpl;
	vector org;
	float yaw;	//== ang[1], kept for legacy callers
	vector ang;	//pitch yaw roll
	string keys;	//inner .ent key text from server (inspector values)
} ee_placed_t;
static ee_placed_t ee_placed[1000];
static int ee_nplaced;

//live undo (placed + area), grouped by gid: one Ctrl+Z pops every
//contiguous entry sharing the top gid (batch/group ops = one step).
//kind 1 = placed (undo deletes), 2 = deleted (undo re-places),
//3 = moved/rotated (undo moves back), 4 = placed key edited,
//5 = batch placed (lines = ids, undo PlaceBatchDelete),
//6 = batch deleted (lines = PlaceBatch lines, undo re-places; template
//    keys only - the cloned key text dies with the deleted records),
//7 = batch moved (lines = PlaceBatchMove lines with the OLD transforms),
//10 = area key edited, 11 = area moved, 12 = area deleted (undo
//    undelete), 13 = area undeleted (undo delete). Area undo replays
//    through the rev queue like any other area mutation.
typedef struct
{
	int kind;
	int id;
	int tmpl;
	vector org;
	float yaw;
	vector ang;
	string key;
	string value;
	string lines;
	int gid;
	int seq;
} ee_pundo_t;
static ee_pundo_t ee_pundo[256];
static int ee_pundo_count;

//--- unified multi-selection: kind 1 placed id, 2 area id, 3 map index ---
#define EE_SEL_MAX 256
static int ee_sel_kind[EE_SEL_MAX];
static int ee_sel_id[EE_SEL_MAX];
static int ee_sel_count;
static int ee_sel_primary_kind;	//last primary mirrored into the legacy vars
static int ee_sel_primary_id;
var int ee_area_sel = -1;	//server area_id selected (primary), -1 = none
static float ee_group_delete_armed_until;
static float ee_placed_batch_move_due;	//debounce for group nudge/rotate
static string ee_placed_batch_move_old;	//old-transform lines for undo
static string ee_placed_batch_move_ids;	//ids snapshot parallel to _old
static int ee_placed_batch_move_gid;

//--- existing area entities (sv_areaedit.qc, CSQC_AREA 55) ---
typedef struct
{
	int id;
	int file_id;
	string classname;
	vector org;
	vector ang;	//pitch yaw roll
	int flags;	//1 = read-only set_prop, 2 = deleted tombstone
	string keys;
} ee_area_t;
static ee_area_t ee_area[512];
static int ee_narea;
static float ee_area_rev;	//rev from last CSQC_AREA; mutations must carry it
static string ee_area_files_csv;
static string ee_area_file[16];
static int ee_area_nfiles;
static string ee_area_map;
var int ee_area_delete_armed = -1;
static float ee_area_delete_until;
static float ee_area_awaiting;	//an area mutation is in flight (rev will change)
static float ee_area_next_send;
static float ee_area_await_since;
//area mutation queue: rev changes on every mutation, so group/undo area
//ops must go one at a time, each with the rev from the previous ack list.
typedef struct
{
	int op;		//1 setkey, 2 move, 3 delete, 4 undelete
	int id;
	vector org;
	float yaw;
	string key;
	string value;
	int gid;
	float no_undo;	//undo replay: ack must not push a fresh undo entry
	int undo_kind;	//pundo kind to push on success (10..13)
	vector undo_org;
	float undo_yaw;
	string undo_value;
	int seq;
} ee_area_op_t;
static ee_area_op_t ee_area_queue[256];
static int ee_area_qhead;
static int ee_area_qcount;

//--- batch placement pending acks (PlaceBatch/Move/Delete, nonce-matched) ---
typedef struct
{
	int nonce;
	int kind;	//1 place, 2 delete, 3 move
	string undo_lines;	//delete: re-place lines; move: old lines
	int gid;
	float no_undo;
	float select_new;	//place: select the acked ids
	string label;
	string lines;	//sent lines (undo-replay refusal re-push)
	float sent_at;
	int seq;
} ee_pending_batch_t;
static ee_pending_batch_t ee_pending_batch[16];
static int ee_npending_batch;
//batch outbox: chunks/ops are paced past the server 0.15s flood limit
//(a flooded batch is refused whole), one send per 0.2s
typedef struct
{
	int kind;
	string lines;
	string undo_lines;
	int gid;
	float no_undo;
	float select_new;
	string label;
	int seq;
} ee_batch_out_t;
static ee_batch_out_t ee_batch_out[32];
static int ee_batch_out_head;
static int ee_batch_out_count;
static float ee_batch_next_send;
var int ee_nonce_counter = 1000;

//--- scatter brush (B) ---
static float ee_scatter_on;
var int ee_scatter_tmpl = -1;
static int ee_scatter_src;	//placed id to clone keys from, 0 = template
var float ee_scatter_radius = 256;
var float ee_scatter_spacing = 64;
var float ee_scatter_randyaw = 180;	//+/- degrees
var float ee_scatter_slope = 35;	//max slope degrees, steeper rejected
static float ee_scatter_stroking;
#define EE_SCATTER_MAX 128
static vector ee_scatter_org[EE_SCATTER_MAX];
static vector ee_scatter_ang[EE_SCATTER_MAX];
static int ee_scatter_count;
static vector ee_scatter_center;
static float ee_scatter_center_valid;

//--- box select / deferred click (mouse-up hook in csaddon.qc) ---
static float ee_box_active;
static vector ee_box_start;
static float ee_box_shift;
static float ee_box_ctrl;
static float ee_mouse_held_ents;

//--- prefabs (data/data/csaddon_prefabs.txt, placed-only) ---
#define EE_PREFAB_MAX 64
#define EE_PREFAB_ITEM_MAX 128
typedef struct
{
	string name;
	int count;
	int tmpl[EE_PREFAB_ITEM_MAX];
	int src[EE_PREFAB_ITEM_MAX];	//placed id cloned at stamp time
	vector rel[EE_PREFAB_ITEM_MAX];	//relative to prefab centroid
	vector ang[EE_PREFAB_ITEM_MAX];
} ee_prefab_t;
//dynamically allocated: a static ee_prefabs[64] of nested [128] arrays
//generates a named globaldef per element (~33k defs, ~0.8MB of string
//table) and blew fteqcc's -max_strings limit. Same for ee_area_ent and
//ee_tmpl_ent below - keep big struct arrays behind memalloc.
static ee_prefab_t *ee_prefabs;
void() ee_prefabs_ensure =
{
	if (!ee_prefabs)
	{
		ee_prefabs = memalloc(sizeof(ee_prefab_t) * EE_PREFAB_MAX);
		memfill8((__variant*)ee_prefabs, 0, sizeof(ee_prefab_t) * EE_PREFAB_MAX);
	}
};
static int ee_nprefabs;
static float ee_prefabs_loaded;
var int ee_prefab_sel = -1;
var int ee_prefab_ghost = -1;	//prefab being stamp-placed, -1 = none
static float ee_prefab_ghost_yaw;
static vector ee_prefab_ghost_pos;
static float ee_prefab_ghost_valid;
static float ee_prefab_scroll;

//--- places / bookmarks (data/data/csaddon_bookmarks.txt) ---
#define EE_BOOKMARK_MAX 64
typedef struct
{
	string name;
	string map;
	vector org;
	float yaw;
} ee_bookmark_t;
static ee_bookmark_t ee_bookmarks[EE_BOOKMARK_MAX];
static int ee_nbookmarks;
static float ee_bookmarks_loaded;
var int ee_bookmark_sel = -1;
var int ee_place_cycle = -1;
static float ee_places_scroll;

//--- playtest packet stub (shell stage owns the playtest UI) ---
static float ee_playtest_state;
static string ee_playtest_msg;
static vector ee_playtest_org;
static float ee_playtest_yaw;

//prototypes for the live-entity block defined after ee_parse_placed
void() ee_sel_clear;
void(int kind, int id) ee_sel_set_single;
void(int kind, int id) ee_sel_remove;
int(int kind) ee_sel_count_kind;
void(int kind) ee_sel_prune_kind;
float(int kind, int id) ee_sel_contains;
void() ee_sel_reconcile;
void() ee_area_request;
float(int op, int id, vector org, float yaw, string key, string value, int gid, float no_undo) ee_area_enqueue;
void(string ack) ee_batch_ack;
void() ee_live_undo;
void() ee_flush_batch_move_now;
void() ee_prefabs_load;
void() ee_bookmarks_load;
int() ee_next_gid;
float(string lines, int gid, float no_undo, float select_new, string label) ee_batch_place_send;
void() ee_live_pump;
float() ee_left_w;
float() ee_right_w;
void() ee_world_loaded;
float() ee_place_flood_open;
void() ee_place_flood_stamp;
void(int tmpl, vector org, vector ang, float no_undo, int gid) ee_placeent_enqueue;
float(string ids, string undo_lines, int gid, float no_undo) ee_batch_delete_send;
float(string lines, string undo_lines, int gid, float no_undo) ee_batch_move_send;
int(int id) ee_area_index;
string(string keys, string key) ee_keys_get;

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

static entedit_t *ee_area_ent;	//preview model/bbox per area record (memalloc, see ee_prefabs)
void() ee_area_ent_ensure =
{
	if (!ee_area_ent)
	{
		ee_area_ent = memalloc(sizeof(entedit_t) * 512);
		memfill8((__variant*)ee_area_ent, 0, sizeof(entedit_t) * 512);
	}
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
	{"func_bob",			0,				'0 0.8 0.8',	'-32 -32 0',	'32 32 32'}, //brush entity: bobbing platform (sv_funcs.qc)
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
	{"trigger_teleport",		0,				'0.5 0.5 0.5',	'-32 -32 -32',	'32 32 32'},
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
	{"Teleport destination",	"classname info_teleport_destination targetname tp1 angle 0"},
	{"Teleport trigger",		"classname trigger_teleport target tp1 spawnflags 0 angle 0"},
	{"func_bob (brush platform)",	"classname func_bob angle -1 height 32 count 4"}, //id 32: map-list insert only, like set_prop (brush geometry lives in the .map)
};

//undo/redo: snapshot = reforment() text of the entity, "" = slot empty/deleted
typedef struct
{
	int ent;
	string before;
	string after;
	int gid;
	int seq;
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

int() ee_next_undo_seq =
{
	if (ee_cur_undo_seq)
		return ee_cur_undo_seq;
	ee_undo_seq_counter++;
	return ee_undo_seq_counter;
};

//All Place* events share one 0.15s server flood timer; a flooded
//PlaceEnt/Move/Delete/SetKey/List is dropped with NO ack, so every
//sender must check/stamp this window (batch pump included).
float() ee_place_flood_open =
{
	return gettime(0) >= ee_place_next_send;
};
void() ee_place_flood_stamp =
{
	ee_place_next_send = gettime(0) + 0.2;
};

//bounded yaw wrap (while-loops hang on huge/NaN input from files/sliders)
float(float yaw) ee_norm_yaw =
{
	if (yaw != yaw)
		return 0;
	yaw = yaw - floor(yaw / 360) * 360;
	if (yaw >= 360)
		yaw -= 360;
	if (yaw < 0)
		yaw += 360;
	return yaw;
};

//signature of the current selection: a group-delete arm only confirms
//for the exact selection it was armed on
int() ee_sel_sig =
{
	local int i, sig;
	sig = ee_sel_count * 1000003;
	for (i = 0; i < ee_sel_count; i++)
		sig = sig * 31 + ee_sel_kind[i] * 100003 + ee_sel_id[i];
	return sig;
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
	if (key == "dodge_style") return TRUE;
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
	if (key == "height") return TRUE; //func_bob
	if (key == "count") return TRUE;
	if (key == "phase") return TRUE;
	if (key == "waitmin") return TRUE;
	if (key == "waitmin2") return TRUE;
	if (key == "start_off") return TRUE;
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
	if (need > 65536)
		return;	//implausible slot/count: never memalloc on a bad packet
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

int() ee_next_gid =
{
	ee_gid_counter++;
	return ee_gid_counter;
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
	//evict whole oldest gid groups, never split one: a split group
	//would undo only part of a group op and claim success
	while (ee_undo_count >= EE_UNDO_MAX)
	{
		local int drop;
		drop = 0;
		while (drop < ee_undo_count)
		{
			if (ee_undo_stack[drop].gid != ee_undo_stack[0].gid)
				break;
			drop++;
		}
		if (drop <= 0)
			drop = 1;
		for (i = drop; i < ee_undo_count; i++)
			ee_undo_stack[i - drop] = ee_undo_stack[i];
		ee_undo_count -= drop;
	}
	ee_undo_stack[ee_undo_count].ent = idx;
	ee_undo_stack[ee_undo_count].before = before;
	ee_undo_stack[ee_undo_count].after = after;
	ee_undo_stack[ee_undo_count].gid = ee_cur_gid ? ee_cur_gid : ee_next_gid();
	ee_undo_stack[ee_undo_count].seq = ee_next_undo_seq();
	ee_undo_count++;
	ee_redo_count = 0;
	ee_undo_domain = 1;
};

void() ee_undo =
{
	local ee_undo_t u;
	local int gid, n;
	ee_ensure_tempent();
	if (editfieldtype)
		ee_cancel_edit();
	if (ee_undo_count <= 0)
	{
		ee_status("Nothing to undo");
		return;
	}
	//one Ctrl+Z pops the whole gid group (group move/delete/clone)
	gid = ee_undo_stack[ee_undo_count - 1].gid;
	n = 0;
	while (ee_undo_count > 0)
	{
		if (ee_undo_stack[ee_undo_count - 1].gid != gid)
			break;
		ee_undo_count--;
		u = ee_undo_stack[ee_undo_count];
		while (ee_redo_count >= EE_UNDO_MAX)
		{
			local int drop, j;
			drop = 0;
			while (drop < ee_redo_count)
			{
				if (ee_redo_stack[drop].gid != ee_redo_stack[0].gid)
					break;
				drop++;
			}
			if (drop <= 0)
				drop = 1;
			for (j = drop; j < ee_redo_count; j++)
				ee_redo_stack[j - drop] = ee_redo_stack[j];
			ee_redo_count -= drop;
		}
		ee_redo_stack[ee_redo_count] = u;
		ee_redo_count++;
		ee_apply_snapshot(u.ent, u.before);
		n++;
	}
	ee_placed_sel = -1;
	ee_area_sel = -1;
	delete_armed_ent = -1;
	if (n == 1 && ee_valid(u.ent) && u.ent > 0)
		selectedent = u.ent;
	else
		selectedent = -1;
	ee_sel_clear();
	if (selectedent > 0)
		ee_sel_set_single(3, selectedent);
	ee_status(n > 1 ? sprintf("Undo %i map entities", n) : sprintf("Undo ent %i", u.ent));
};

void() ee_redo =
{
	local ee_undo_t u;
	local int gid, n;
	ee_ensure_tempent();
	if (editfieldtype)
		ee_cancel_edit();
	if (ee_redo_count <= 0)
	{
		ee_status("Nothing to redo (live placed/area undo has no redo)");
		return;
	}
	gid = ee_redo_stack[ee_redo_count - 1].gid;
	n = 0;
	while (ee_redo_count > 0)
	{
		if (ee_redo_stack[ee_redo_count - 1].gid != gid)
			break;
		ee_redo_count--;
		u = ee_redo_stack[ee_redo_count];
		while (ee_undo_count >= EE_UNDO_MAX)
		{
			local int drop, j;
			drop = 0;
			while (drop < ee_undo_count)
			{
				if (ee_undo_stack[drop].gid != ee_undo_stack[0].gid)
					break;
				drop++;
			}
			if (drop <= 0)
				drop = 1;
			for (j = drop; j < ee_undo_count; j++)
				ee_undo_stack[j - drop] = ee_undo_stack[j];
			ee_undo_count -= drop;
		}
		ee_undo_stack[ee_undo_count] = u;
		ee_undo_count++;
		ee_apply_snapshot(u.ent, u.after);
		n++;
	}
	ee_placed_sel = -1;
	ee_area_sel = -1;
	delete_armed_ent = -1;
	if (n == 1 && ee_valid(u.ent) && u.ent > 0)
		selectedent = u.ent;
	else
		selectedent = -1;
	ee_sel_clear();
	if (selectedent > 0)
		ee_sel_set_single(3, selectedent);
	ee_status(n > 1 ? sprintf("Redo %i map entities", n) : sprintf("Redo ent %i", u.ent));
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
	if (ee_sel_count <= 1 && ee_sel_contains(3, idx))
		ee_sel_remove(3, idx);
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

//Drop every piece of live placed/area state. Map switch and
//disconnect/reconnect (even to the same mapname, where ee_check_mapchange
//sees no change) must never let queued ops, pending acks or undo entries
//from the old world fire against ids in the new one - placed/area ids
//collide across worlds. Prefabs/bookmarks (files) and slider prefs stay.
void() ee_reset_live_state =
{
	ee_nplaced = 0;
	ee_narea = 0;
	ee_placed_expect = -1;
	ee_area_expect = -1;
	ee_placed_map = "";
	ee_area_map = "";
	ee_area_rev = 0;
	ee_area_awaiting = FALSE;
	ee_area_qhead = 0;
	ee_area_qcount = 0;
	ee_area_rev_stale = FALSE;
	ee_area_list_due = 0;
	ee_placed_list_due = 0;
	ee_npending_batch = 0;
	ee_batch_out_head = 0;
	ee_batch_out_count = 0;
	ee_placeent_out_head = 0;
	ee_placeent_out_count = 0;
	ee_placeent_sent_head = 0;
	ee_placeent_sent_count = 0;
	ee_pending_valid = FALSE;
	ee_pending_no_undo = FALSE;
	ee_pundo_count = 0;
	ee_undo_domain = 0;
	ee_cur_gid = 0;
	ee_cur_undo_seq = 0;
	ee_ghost_tmpl = -1;
	ee_ghost_valid = FALSE;
	ee_prefab_ghost = -1;
	ee_prefab_ghost_valid = FALSE;
	ee_scatter_on = FALSE;
	ee_scatter_stroking = FALSE;
	ee_scatter_count = 0;
	ee_scatter_center_valid = FALSE;
	ee_box_active = FALSE;
	ee_mouse_held_ents = FALSE;
	ee_placed_move_due = 0;
	ee_placed_batch_move_old = "";
	ee_placed_batch_move_ids = "";
	ee_placed_batch_move_due = 0;
	ee_group_delete_armed_until = 0;
	ee_group_delete_sig = 0;
	ee_sel_count = 0;
	ee_sel_primary_kind = 0;
	ee_sel_primary_id = -1;
	ee_placed_sel = -1;
	ee_area_sel = -1;
	ee_placed_delete_armed = -1;
	ee_area_delete_armed = -1;
	delete_armed_ent = -1;
	ee_export_armed_until = 0;
	ee_export_armed_name = "";
};

//CSQC_WorldLoaded (cl_main.qc): a new world (map switch, cluster
//transfer, reconnect) invalidates live state immediately; the map
//entity list reloads lazily on next ents use, when terrain_edit data
//and tempent are known-good.
void() ee_world_loaded =
{
	ee_reset_live_state();
	ee_world_stale = TRUE;
};

void() editor_ents_reload =
{
	local entedit_t *nent;
	local string field;
	local int id, f, fcount, count;

	count = terrain_edit(TEREDIT_ENT_COUNT);
	if (count < 0)
		count = 0;
	if (count > 65536)
		count = 65536;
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
	ee_reset_live_state();
	editor_ents_dirty = FALSE;
	ee_undo_count = 0;
	ee_redo_count = 0;
	ee_world_stale = FALSE;
	ee_lastmap = mapname;
};

//called when another client has edited an entity.
void(int idx, string new) CSQC_MapEntityEdited =
{
	local entedit_t *ent;
	local int f, fcount;
	if (idx < 0)
		return;
	if (idx > 65536)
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
		if (ee_sel_contains(3, idx))
			ee_sel_remove(3, idx);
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
	if (ee_world_stale)
	{
		editor_ents_reload();
		ee_status(sprintf("Entity list reloaded for map %s", mapname));
		return;
	}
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
		//selected = every selected MAP ent (multi-select included),
		//not just the primary; placed/area have no .ent export here
		if (!ee_valid(selectedent) && ee_sel_count_kind(3) <= 0)
		{
			ee_status("Export: no map entity selected (placed/area export via their shadow files)");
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
		{
			local int si;
			if (ee_sel_count_kind(3) > 0)
			{
				for (si = 0; si < ee_sel_count; si++)
				{
					if (ee_sel_kind[si] == 3 && ee_valid(ee_sel_id[si]))
						print(ee_export_ent(&editents[ee_sel_id[si]]));
				}
			}
			else
				print(ee_export_ent(&editents[selectedent]));
		}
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
		local int sj;
		if (ee_sel_count_kind(3) > 0)
		{
			for (sj = 0; sj < ee_sel_count; sj++)
			{
				if (ee_sel_kind[sj] == 3 && ee_valid(ee_sel_id[sj]))
				{
					fputs(fh, ee_export_ent(&editents[ee_sel_id[sj]]));
					count++;
				}
			}
		}
		else
		{
			fputs(fh, ee_export_ent(&editents[selectedent]));
			count = 1;
		}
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
	if (vlen(t - o) < 0.001)
		return FALSE;	//degenerate ray: normalize() would NaN the origin
	if (vlen(t - o) > 8192)
		t = o + normalize(t - o) * 8192;
	traceline(o, t, TRUE, world);
	if (trace_fraction >= 1)
		return FALSE;
	if (trace_allsolid)
		return FALSE;
	hit = trace_endpos;
	nrm = trace_plane_normal;
	ee_last_trace_normal = nrm;
	//floor: snap XY first, then settle Z on the floor under the
	//snapped point. Snapping Z afterwards sank entities into floors.
	//Snap-terrain OFF keeps the exact ray hit (no XY grid, no settle).
	if (nrm[2] > 0.5 && ee_snap_terrain)
	{
		snapped = ee_snapxy(hit);
		traceline(snapped + '0 0 32', snapped - '0 0 512', TRUE, world);
		if (trace_fraction < 1)
		{
			if (!trace_allsolid)
			{
				hit = trace_endpos;
				ee_last_trace_normal = trace_plane_normal;
			}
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
		pos = (vlen(t - o) < 0.001) ? o : o + normalize(t - o) * 256;
		pos = ee_snapxy(pos);
		ee_status("Palette: no surface under mouse, placed 256u ahead");
	}
	ee_set(ent, "origin", sprintf("%v", pos));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_commit(idx, "");
	ee_sel_set_single(3, idx);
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

entedit_t *ee_tmpl_ent;	//memalloc'd in ee_template_ent (see ee_prefabs)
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
		return 0;	//ee_tmpl_ent capacity
	if (!ee_tmpl_ent)
	{
		ee_tmpl_ent = memalloc(sizeof(entedit_t) * 64);
		memfill8((__variant*)ee_tmpl_ent, 0, sizeof(entedit_t) * 64);
	}
	if (!ee_tmpl_built[tmpl])
	{
		ee_ensure_tempent();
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
	//evict whole oldest gid groups, never split one (see ee_commit)
	while (ee_pundo_count >= 256)
	{
		local int drop;
		drop = 0;
		while (drop < ee_pundo_count)
		{
			if (ee_pundo[drop].gid != ee_pundo[0].gid)
				break;
			drop++;
		}
		if (drop <= 0)
			drop = 1;
		for (i = drop; i < ee_pundo_count; i++)
			ee_pundo[i - drop] = ee_pundo[i];
		ee_pundo_count -= drop;
	}
	ee_pundo[ee_pundo_count].kind = kind;
	ee_pundo[ee_pundo_count].id = id;
	ee_pundo[ee_pundo_count].tmpl = tmpl;
	ee_pundo[ee_pundo_count].org = org;
	ee_pundo[ee_pundo_count].yaw = yaw;
	ee_pundo[ee_pundo_count].ang = [0, yaw, 0];
	ee_pundo[ee_pundo_count].key = "";
	ee_pundo[ee_pundo_count].value = "";
	ee_pundo[ee_pundo_count].lines = "";
	ee_pundo[ee_pundo_count].gid = ee_cur_gid ? ee_cur_gid : ee_next_gid();
	ee_pundo[ee_pundo_count].seq = ee_next_undo_seq();
	ee_pundo_count++;
	ee_undo_domain = 2;
	ee_redo_count = 0;	//a new live op invalidates map redo, like ee_commit
};

void() ee_placed_request =
{
	//PlaceList shares the Place* flood timer and a flooded request is
	//dropped silently: defer until the window opens (ee_live_pump)
	if (!ee_place_flood_open())
	{
		ee_placed_list_due = ee_place_next_send;
		return;
	}
	ee_placed_list_due = 0;
	ee_place_flood_stamp();
	sendevent("PlaceList", "");
};

//queue one PlaceEnt; sends are paced past the flood limit and acks
//matched FIFO (ee_parse_placed), so rapid Shift-stamps all land and
//each gets its own undo entry with its own org/template
void(int tmpl, vector org, vector ang, float no_undo, int gid) ee_placeent_enqueue =
{
	local int tail;
	if (ee_placeent_out_count + ee_placeent_sent_count >= 16)
	{
		ee_status("Placing: too many unacked placements - wait a moment");
		return;
	}
	tail = (ee_placeent_out_head + ee_placeent_out_count) % 16;
	ee_placeent_out[tail].tmpl = tmpl;
	ee_placeent_out[tail].org = org;
	ee_placeent_out[tail].ang = ang;
	ee_placeent_out[tail].no_undo = no_undo;
	ee_placeent_out[tail].gid = gid ? gid : ee_next_gid();
	ee_undo_seq_counter++;
	ee_placeent_out[tail].seq = ee_undo_seq_counter;
	ee_placeent_out_count++;
};

void() ee_placeent_pump =
{
	local ee_placeent_t pe;
	local int tail;
	//an ack that never arrives (server refused silently / disconnect
	//mid-flight) must not wedge or misattribute the FIFO forever
	while (ee_placeent_sent_count > 0)
	{
		if (gettime(0) - ee_placeent_sent[ee_placeent_sent_head].sent_at <= 5)
			break;
		ee_placeent_sent_head = (ee_placeent_sent_head + 1) % 16;
		ee_placeent_sent_count--;
		ee_status("Placing: a placement was never acked (flood/server?) - dropped from queue");
	}
	if (ee_placeent_out_count <= 0)
		return;
	if (!ee_place_flood_open())
		return;
	pe = ee_placeent_out[ee_placeent_out_head];
	ee_placeent_out_head = (ee_placeent_out_head + 1) % 16;
	ee_placeent_out_count--;
	pe.sent_at = gettime(0);
	tail = (ee_placeent_sent_head + ee_placeent_sent_count) % 16;
	ee_placeent_sent[tail] = pe;
	ee_placeent_sent_count++;
	ee_place_flood_stamp();
	sendevent("PlaceEnt", "fvv", (float)pe.tmpl, pe.org, pe.ang);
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
	ee_prefab_ghost = -1;	//one ghost at a time (prefab handler eats clicks)
	ee_ghost_tmpl = tmpl;
	ee_ghost_yaw = 0;
	ee_ghost_ang = '0 0 0';
	ee_ghost_valid = FALSE;
	palette_open = FALSE;
	ee_placed_request();
	ee_area_request();
	if (ee_scatter_on)
	{
		ee_scatter_tmpl = tmpl;
		ee_scatter_src = 0;
		ee_status(sprintf("Scatter %s: hold LMB to paint, release commits one batch, B/Esc exits", ee_templates[tmpl].label));
		return;
	}
	ee_status(sprintf("Placing %s: click to place, Shift+click stamp, ,/. rotate, B scatter, Esc cancel", ee_templates[tmpl].label));
};

//palette pick: live ghost on the overworld, local map-list insert elsewhere
//(dungeons are self-contained; set_prop cannot be placed live, see sv_placed.qc)
void(int tmpl, vector o, vector t) ee_palette_pick =
{
	ee_ensure_tempent();
	if (editfieldtype)
		ee_finish_edit();
	if (tmpl == 9 || tmpl == 32) //set_prop / func_bob: brush entities, local insert only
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
	ee_placeent_enqueue(ee_ghost_tmpl, ee_ghost_pos, ee_ghost_ang, FALSE, 0);
	ee_placeent_pump();
	if (!shiftdown)
		ee_ghost_tmpl = -1;
};

void() ee_placed_send_move =
{
	local int i;
	i = ee_placed_index(ee_placed_sel);
	if (i < 0)
		return;
	if (!ee_place_flood_open())
	{
		ee_placed_move_due = ee_place_next_send;	//retry when window opens
		return;
	}
	ee_place_flood_stamp();
	sendevent("PlaceMove", "fvv", (float)ee_placed[i].id, ee_placed[i].org, ee_placed[i].ang);
	ee_placed_move_due = 0;
};

void(vector delta, float dyaw) ee_placed_adjust =
{
	local int i;
	i = ee_placed_index(ee_placed_sel);
	if (i < 0)
		return;
	//coalesce an arrow-key burst into one undo step: only the first
	//adjust of a burst (no debounced move already pending) pushes
	if (ee_placed_move_due <= 0)
	{
		ee_pundo_push(3, ee_placed[i].id, ee_placed[i].tmpl, ee_placed[i].org, ee_placed[i].yaw);
		ee_pundo[ee_pundo_count - 1].ang = ee_placed[i].ang;
	}
	ee_placed[i].org = ee_snapxy(ee_placed[i].org + delta);
	//snapxy leaves Z exact, so PgUp/PgDn steps are not grid-rounded
	ee_placed[i].yaw = ee_norm_yaw(ee_placed[i].yaw + dyaw);
	ee_placed[i].ang[1] = ee_placed[i].yaw;
	ee_placed_move_due = gettime(0) + 0.3; // debounce: one PlaceMove per burst
};

//live undo: pops the whole top gid group. Batch kinds replay through
//PlaceBatch*; area kinds replay through the rev queue (no_undo, so the
//ack does not push a fresh entry and break the chain).
void() ee_live_undo =
{
	local ee_pundo_t u;
	local int i, gid, n, failed;
	failed = 0;
	if (ee_pundo_count <= 0)
	{
		ee_status("Nothing to undo (placed/area)");
		return;
	}
	gid = ee_pundo[ee_pundo_count - 1].gid;
	//direct PlaceDelete/SetKey/Move sends are flood-dropped silently:
	//wait for the window instead of popping the undo entry into void
	if (ee_pundo[ee_pundo_count - 1].kind == 1 || ee_pundo[ee_pundo_count - 1].kind == 3 || ee_pundo[ee_pundo_count - 1].kind == 4)
	{
		if (!ee_place_flood_open())
		{
			ee_status("Undo: waiting for the placement flood window - Ctrl+Z again in a moment");
			return;
		}
	}
	n = 0;
	while (ee_pundo_count > 0)
	{
		if (ee_pundo[ee_pundo_count - 1].gid != gid)
			break;
		ee_pundo_count--;
		u = ee_pundo[ee_pundo_count];
		n++;
		{
			local int failed_before;
			failed_before = failed;
		if (u.kind == 1)
		{
			ee_place_flood_stamp();
			sendevent("PlaceDelete", "f", (float)u.id);
		}
		else if (u.kind == 2)
		{
			ee_placeent_enqueue(u.tmpl, u.org, u.ang, TRUE, gid);
			ee_placeent_pump();
		}
		else if (u.kind == 4)
		{
			ee_place_flood_stamp();
			sendevent("PlaceSetKey", "fss", (float)u.id, u.key, u.value);
		}
		else if (u.kind == 5)
		{
			//lines = ids placed by the batch
			if (!ee_batch_delete_send(u.lines, "", gid, TRUE)) failed++;
		}
		else if (u.kind == 6)
		{
			//lines = PlaceBatch re-place lines (template keys)
			if (!ee_batch_place_send(u.lines, gid, TRUE, FALSE, "undo delete")) failed++;
		}
		else if (u.kind == 7)
		{
			if (!ee_batch_move_send(u.lines, "", gid, TRUE)) failed++;
		}
		else if (u.kind == 10)
		{
			if (!ee_area_enqueue(1, u.id, '0 0 0', 0, u.key, u.value, gid, TRUE)) failed++;
		}
		else if (u.kind == 11)
		{
			if (!ee_area_enqueue(2, u.id, u.org, u.yaw, "", "", gid, TRUE)) failed++;
		}
		else if (u.kind == 12)
		{
			if (!ee_area_enqueue(4, u.id, '0 0 0', 0, "", "", gid, TRUE)) failed++;
		}
		else if (u.kind == 13)
		{
			if (!ee_area_enqueue(3, u.id, '0 0 0', 0, "", "", gid, TRUE)) failed++;
		}
		else
		{
			i = ee_placed_index(u.id);
			if (i >= 0)
			{
				ee_placed[i].org = u.org;
				ee_placed[i].yaw = u.yaw;
				ee_placed[i].ang = u.ang;
			}
			ee_place_flood_stamp();
			sendevent("PlaceMove", "fvv", (float)u.id, u.org, u.ang);
		}
		if (failed > failed_before)
		{
			//queue refused it: restore the undo entry for a later retry
			local int save_gid, save_seq;
			save_gid = ee_cur_gid;
			save_seq = ee_cur_undo_seq;
			ee_cur_gid = u.gid;
			ee_cur_undo_seq = u.seq;
			ee_pundo_push(u.kind, u.id, u.tmpl, u.org, u.yaw);
			ee_pundo[ee_pundo_count - 1].ang = u.ang;
			ee_pundo[ee_pundo_count - 1].key = u.key;
			ee_pundo[ee_pundo_count - 1].value = u.value;
			ee_pundo[ee_pundo_count - 1].lines = u.lines;
			ee_cur_gid = save_gid;
			ee_cur_undo_seq = save_seq;
			break;	//rest of the group stays queued below the restored entry
		}
		}
	}
	if (failed > 0)
		ee_status(sprintf("Undo: %i op(s) could not queue - kept for Ctrl+Z retry", failed));
	else
		ee_status(n > 1 ? sprintf("Undo %i live entities (one group)", n) : "Undo live entity");
};

void() ee_placed_undo =
{
	ee_live_undo();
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
		{
			if (substring(line, strlen(line) - 1, 1) == "\"")
				return substring(line, strlen(prefix), strlen(line) - strlen(prefix) - 1);
			return substring(line, strlen(prefix), -1);	//malformed: no closing quote
		}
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
		key == "dodge_chance" || key == "dodge_style" || key == "block_chance" || key == "canbackstab" ||
		key == "sight_range" || key == "ai_leash_dist" || key == "ai_move_dist" ||
		key == "scale" || key == "alpha" || key == "light_lev" ||
		key == "style" || key == "spawnflags" || key == "color" ||
		key == "part_vfx" || key == "blockvalue" || key == "spell_name" ||
		key == "spell_power_min" || key == "spell_power_max" ||
		key == "spell_range" || key == "spell_cooldown" || key == "spell_cast_time" ||
		key == "target" || key == "targetname")
		return TRUE;
	return FALSE;
};

void(string key) ee_begin_placed_edit =
{
	local int pi;
	if (editfieldtype)
		ee_finish_edit();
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
	//mirror the server checks client-side so a refusal cannot leave a
	//bogus undo entry (quote/backslash/newline, 96-char cap)
	if (ee_has_badchars(editbuf) || strlen(editbuf) > 96)
	{
		ee_status("Rejected: value contains quote/backslash/newline or exceeds 96 chars - Esc cancels");
		return FALSE;
	}
	if (!ee_place_flood_open())
	{
		ee_status("Placement flood window - Enter again in a moment");
		return FALSE;
	}
	ee_pundo_push(4, ee_placed[pi].id, ee_placed[pi].tmpl,
		ee_placed[pi].org, ee_placed[pi].yaw);
	ee_pundo[ee_pundo_count - 1].ang = ee_placed[pi].ang;
	ee_pundo[ee_pundo_count - 1].key = editkey;
	ee_pundo[ee_pundo_count - 1].value = ee_placed_get(pi, editkey);
	ee_place_flood_stamp();
	sendevent("PlaceSetKey", "fss", (float)ee_placed[pi].id, editkey, editbuf);
	ee_status(sprintf("Setting #%i %s = %s...", ee_placed[pi].id, editkey, editbuf));
	editfieldtype = 0;
	return TRUE;
};

//CSQC_PLACED packet (sv_placed.qc): ack + chunked placed list.
//Per ent: float id, byte tmpl, coord xyz, float yaw, float pitch,
//float roll, string keys. Batch acks ride the ack string (ee_batch_ack).
void() ee_parse_placed =
{
	local string ack;
	local int chunk, chunks, count, i, hashpos, newid, store, complete;
	ack = readstring();
	chunk = readshort();
	chunks = readshort();
	count = readbyte();
	//chunk bounds: server packs records by wire bytes (16 max per chunk,
	//short chunk/count; up to 1000 records can need >255 chunks), in
	//order on the reliable channel. Anything else is a corrupt/stale
	//packet: still read every record (stream sync), store nothing, and
	//never prune the selection against a partial list.
	store = TRUE;
	if (chunks < 1 || chunks > 32767 || chunk < 0 || chunk >= chunks || count < 0 || count > 255)
		store = FALSE;
	if (store)
	{
		if (chunk == 0)
		{
			ee_nplaced = 0;
			ee_placed_expect = 0;
			ee_placed_list_chunks = chunks;
		}
		if (chunk != ee_placed_expect || chunks != ee_placed_list_chunks)
			store = FALSE;	//out-of-order/duplicate/interleaved list
	}
	for (i = 0; i < count; i++)
	{
		local float pid, pyaw, ppitch, proll;
		local int ptmpl;
		local vector porg;
		local string pkeys;
		pid = readfloat();
		ptmpl = readbyte();
		porg_x = readcoord();
		porg_y = readcoord();
		porg_z = readcoord();
		pyaw = readfloat();
		ppitch = readfloat();
		proll = readfloat();
		pkeys = readstring(); //always read: skipping desyncs the packet
		if (!store)
			continue;
		if (pid <= 0 || pid != floor(pid))
			continue;
		if (ptmpl < 0 || ptmpl >= ee_templates.length)
			continue;	//unknown template: never index ee_templates[] with it
		if (ee_placed_index(pid) >= 0)
			continue;	//duplicate id in one list
		if (ee_nplaced < 1000)
		{
			ee_placed[ee_nplaced].id = pid;
			ee_placed[ee_nplaced].tmpl = ptmpl;
			ee_placed[ee_nplaced].org = porg;
			ee_placed[ee_nplaced].yaw = pyaw;
			ee_placed[ee_nplaced].ang = [ppitch, pyaw, proll];
			ee_placed[ee_nplaced].keys = pkeys;
			ee_nplaced++;
		}
	}
	complete = FALSE;
	if (store)
	{
		ee_placed_expect = chunk + 1;
		if (chunk + 1 >= chunks)
		{
			complete = TRUE;
			ee_placed_expect = -1;
		}
	}
	else
		ee_placed_expect = -1;
	if (ack != "")
	{
		ee_batch_ack(ack);
		ee_status(ack);
	}
	//PlaceEnt ack FIFO: "Placed <label> #id" success, "Placed: ..."
	//refusal. Other acks (Moved/Deleted/Set/List/batch) never pop it.
	if (ee_placeent_sent_count > 0 && chunk == 0)
	{
		if (substring(ack, 0, 7) == "Placed " || substring(ack, 0, 7) == "Placed:")
		{
			local ee_placeent_t pe;
			pe = ee_placeent_sent[ee_placeent_sent_head];
			ee_placeent_sent_head = (ee_placeent_sent_head + 1) % 16;
			ee_placeent_sent_count--;
			if (substring(ack, 0, 7) == "Placed ")
			{
				hashpos = strstrofs(ack, "#", 0);
				newid = (hashpos >= 0) ? stof(substring(ack, hashpos + 1, 12)) : 0;
				if (newid > 0)
				{
					delete_armed_ent = -1;
					ee_sel_set_single(1, newid);
					if (!pe.no_undo)
					{
						local int save_gid, save_seq;
						save_gid = ee_cur_gid;
						save_seq = ee_cur_undo_seq;
						ee_cur_gid = pe.gid;
						ee_cur_undo_seq = pe.seq;
						ee_pundo_push(1, newid, pe.tmpl, pe.org, pe.ang[1]);
						ee_pundo[ee_pundo_count - 1].ang = pe.ang;
						ee_cur_gid = save_gid;
						ee_cur_undo_seq = save_seq;
					}
				}
			}
			else if (pe.no_undo)
			{
				//undo re-place refused: re-push so Ctrl+Z can retry it
				local int save_gid2, save_seq2;
				save_gid2 = ee_cur_gid;
				save_seq2 = ee_cur_undo_seq;
				ee_cur_gid = pe.gid;
				ee_cur_undo_seq = pe.seq;
				ee_pundo_push(2, 0, pe.tmpl, pe.org, pe.ang[1]);
				ee_pundo[ee_pundo_count - 1].ang = pe.ang;
				ee_cur_gid = save_gid2;
				ee_cur_undo_seq = save_seq2;
			}
		}
	}
	if (complete)
		ee_sel_prune_kind(1);
};

//=====================================================================
// Live entity features: multi-selection, existing area entities,
// batch ops, group transforms, snap/align. (Scatter/prefabs/places/
// picking follow.) Kinds: 1 placed, 2 area, 3 map-list.
//=====================================================================

void() ee_sel_disarm_delete =
{
	//any selection change invalidates a pending delete confirm:
	//an arm must never confirm against a different selection
	ee_group_delete_armed_until = 0;
	ee_group_delete_sig = 0;
	delete_armed_ent = -1;
	ee_placed_delete_armed = -1;
	ee_area_delete_armed = -1;
};

void() ee_sel_clear =
{
	ee_flush_batch_move_now();	//pending group move belongs to old selection
	ee_sel_disarm_delete();
	ee_sel_count = 0;
	ee_sel_primary_kind = 0;
	ee_sel_primary_id = -1;
};

float(int kind, int id) ee_sel_contains =
{
	local int i;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] == kind && ee_sel_id[i] == id)
			return TRUE;
	}
	return FALSE;
};

//mirror the primary (last clicked/added, still selected) into the
//legacy single vars the inspector / single-entity ops read. Falls back
//to the first entry when the primary was pruned/removed.
void() ee_sel_sync_primary =
{
	if (ee_sel_count <= 0)
	{
		ee_sel_primary_kind = 0;
		ee_sel_primary_id = -1;
		ee_placed_sel = -1;
		ee_area_sel = -1;
		selectedent = -1;
		return;
	}
	if (!ee_sel_contains(ee_sel_primary_kind, ee_sel_primary_id))
	{
		ee_sel_primary_kind = ee_sel_kind[0];
		ee_sel_primary_id = ee_sel_id[0];
	}
	ee_placed_sel = (ee_sel_primary_kind == 1) ? ee_sel_primary_id : -1;
	ee_area_sel = (ee_sel_primary_kind == 2) ? ee_sel_primary_id : -1;
	selectedent = (ee_sel_primary_kind == 3) ? ee_sel_primary_id : -1;
};

void(int kind, int id) ee_sel_set_single =
{
	ee_flush_batch_move_now();
	ee_sel_disarm_delete();
	ee_sel_count = 1;
	ee_sel_kind[0] = kind;
	ee_sel_id[0] = id;
	ee_sel_primary_kind = kind;
	ee_sel_primary_id = id;
	ee_sel_sync_primary();
};

//returns TRUE if actually added (box/select-all count + cap reporting)
float(int kind, int id, float quiet) ee_sel_add_q =
{
	if (kind < 1 || kind > 3)
		return FALSE;
	if (kind == 3 && id <= 0)
		return FALSE;	//worldspawn is never a selection
	if (kind != 3 && id <= 0)
		return FALSE;
	if (ee_sel_contains(kind, id))
	{
		ee_sel_primary_kind = kind;
		ee_sel_primary_id = id;
		ee_sel_sync_primary();
		return FALSE;
	}
	if (ee_sel_count >= EE_SEL_MAX)
	{
		if (!quiet)
			ee_status(sprintf("Selection capped at %i", (int)EE_SEL_MAX));
		return FALSE;
	}
	ee_flush_batch_move_now();	//pending group move belongs to old selection
	ee_sel_disarm_delete();
	ee_sel_kind[ee_sel_count] = kind;
	ee_sel_id[ee_sel_count] = id;
	ee_sel_count++;
	ee_sel_primary_kind = kind;
	ee_sel_primary_id = id;
	ee_sel_sync_primary();
	return TRUE;
};

void(int kind, int id) ee_sel_add =
{
	ee_sel_add_q(kind, id, FALSE);
};

void(int kind, int id) ee_sel_remove =
{
	local int i, w;
	ee_flush_batch_move_now();
	ee_sel_disarm_delete();
	w = 0;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] == kind && ee_sel_id[i] == id)
			continue;
		ee_sel_kind[w] = ee_sel_kind[i];
		ee_sel_id[w] = ee_sel_id[i];
		w++;
	}
	ee_sel_count = w;
	ee_sel_sync_primary();
};

//drop selection entries of one kind that no longer exist (full list
//just arrived), keeping primary/legacy vars in sync
void(int kind) ee_sel_prune_kind =
{
	local int w, r, exists;
	w = 0;
	for (r = 0; r < ee_sel_count; r++)
	{
		if (ee_sel_kind[r] == kind)
		{
			exists = FALSE;
			if (kind == 1 && ee_placed_index(ee_sel_id[r]) >= 0)
				exists = TRUE;
			if (kind == 2 && ee_area_index(ee_sel_id[r]) >= 0)
				exists = TRUE;
			if (kind == 3 && ee_valid(ee_sel_id[r]))
				exists = TRUE;
			if (!exists)
				continue;
		}
		ee_sel_kind[w] = ee_sel_kind[r];
		ee_sel_id[w] = ee_sel_id[r];
		w++;
	}
	if (w != ee_sel_count)
		ee_sel_disarm_delete();
	ee_sel_count = w;
	ee_sel_sync_primary();
};

//click semantics: plain = replace, Shift = additive, Ctrl = toggle
void(int kind, int id, float additive, float toggle) ee_sel_click =
{
	if (toggle)
	{
		if (ee_sel_contains(kind, id))
			ee_sel_remove(kind, id);
		else
			ee_sel_add(kind, id);
		return;
	}
	if (additive)
	{
		ee_sel_add(kind, id);
		return;
	}
	ee_sel_set_single(kind, id);
};

//legacy code paths assign selectedent/ee_placed_sel directly (undo,
//delete, insert...). If the primary no longer matches the selection
//array and we are not in a multi-selection, rebuild from the primary.
void() ee_sel_reconcile =
{
	local int kind, id;
	if (ee_sel_count > 1)
		return;
	kind = 0;
	id = -1;
	if (ee_placed_sel >= 0)
	{
		kind = 1;
		id = ee_placed_sel;
	}
	else if (ee_area_sel >= 0)
	{
		kind = 2;
		id = ee_area_sel;
	}
	else if (selectedent > 0)
	{
		kind = 3;
		id = selectedent;
	}
	if (kind == ee_sel_primary_kind && id == ee_sel_primary_id)
	{
		if (kind == 0 || ee_sel_count == 1)
			return;
	}
	if (kind == 0)
		ee_sel_clear();
	else
		ee_sel_set_single(kind, id);
};

int(int kind) ee_sel_count_kind =
{
	local int i, n;
	n = 0;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] == kind)
			n++;
	}
	return n;
};

int(int id) ee_area_index =
{
	local int i;
	for (i = 0; i < ee_narea; i++)
	{
		if (ee_area[i].id == id)
			return i;
	}
	return -1;
};

//origin of a selection entry, FALSE if it no longer exists
float(int kind, int id, vector *out) ee_sel_org =
{
	local int i;
	if (kind == 1)
	{
		i = ee_placed_index(id);
		if (i < 0)
			return FALSE;
		*out = ee_placed[i].org;
		return TRUE;
	}
	if (kind == 2)
	{
		i = ee_area_index(id);
		if (i < 0)
			return FALSE;
		*out = ee_area[i].org;
		return TRUE;
	}
	if (!ee_valid(id))
		return FALSE;
	*out = editents[id].org;
	return TRUE;
};

vector() ee_sel_centroid =
{
	local vector sum, org;
	local int i, n;
	sum = '0 0 0';
	n = 0;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_org(ee_sel_kind[i], ee_sel_id[i], &org))
		{
			sum += org;
			n++;
		}
	}
	if (n <= 0)
		return '0 0 0';
	return sum * (1.0 / n);
};

string(int kind, int id) ee_sel_label =
{
	local int i;
	if (kind == 1)
	{
		i = ee_placed_index(id);
		if (i < 0)
			return sprintf("placed #%i (gone)", id);
		return sprintf("placed #%i %s", id, ee_templates[ee_placed[i].tmpl].label);
	}
	if (kind == 2)
	{
		i = ee_area_index(id);
		if (i < 0)
			return sprintf("area #%i (gone)", id);
		return sprintf("area #%i %s (%s)", id, ee_area[i].classname,
			(ee_area[i].file_id >= 0 && ee_area[i].file_id < ee_area_nfiles) ? ee_area_file[ee_area[i].file_id] : "?");
	}
	if (ee_valid(id))
		return sprintf("map ent %i %s", id, ee_get(&editents[id], "classname"));
	return sprintf("map ent %i (gone)", id);
};

//value of key in quoted key text ("key" "value" lines), "" if absent
string(string keys, string key) ee_keys_get =
{
	local string prefix, line;
	local float pos, nl;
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
		{
			if (substring(line, strlen(line) - 1, 1) == "\"")
				return substring(line, strlen(prefix), strlen(line) - strlen(prefix) - 1);
			return substring(line, strlen(prefix), -1);	//malformed: no closing quote
		}
	}
	return "";
};

//--- existing area entities -------------------------------------------
void() ee_area_request =
{
	if (!ee_client_overworld())
		return;
	if (ee_area_awaiting)
		return;	//the in-flight ack brings a fresh list anyway
	//AreaList shares the area flood timer; a flooded request is dropped
	//silently, so defer until the window opens (ee_live_pump)
	if (gettime(0) < ee_area_next_send)
	{
		ee_area_list_due = ee_area_next_send;
		return;
	}
	ee_area_list_due = 0;
	ee_area_next_send = gettime(0) + 0.2;
	sendevent("AreaList", "");
};

string(int file_id) ee_area_shadow_path =
{
	if (file_id < 0 || file_id >= ee_area_nfiles)
		return "data/data/area_ents/elderfen/<unknown>.ent";
	return strcat("data/data/area_ents/elderfen/", ee_area_file[file_id]);
};

//mirror of server Area_KeyCheck whitelist (Placed_KeyCheck + noise*)
float(string key) ee_area_editable =
{
	if (key == "noise" || key == "noise1" || key == "noise2" || key == "noise3")
		return TRUE;
	return ee_placed_editable(key);
};

void(int ai) ee_area_build_preview =
{
	local entedit_t *ent;
	local int f, fcount;
	if (ai < 0 || ai >= 512)
		return;
	ee_area_ent_ensure();
	ent = &ee_area_ent[ai];
	if (ent->fields)
		hash_destroytab(ent->fields);
	ent->fields = hash_createtab(12, EV_STRING);
	fcount = tokenize(ee_area[ai].keys);
	for (f = 0; f + 1 < fcount; f += 2)
		ee_set(ent, argv(f), argv(f + 1));
	ee_set(ent, "classname", ee_area[ai].classname);
	ee_set(ent, "origin", sprintf("%v", ee_area[ai].org));
	ee_set(ent, "angles", sprintf("%v", ee_area[ai].ang));
	editor_ents_updated(ent);
};

//CSQC_AREA (55): ack, files_csv, rev, chunk, chunks, count; per ent
//float id, byte file_id, string classname, coord xyz, float pitch,
//float yaw, float roll, byte flags, string keys.
void() ee_parse_area =
{
	local string ack, csv;
	local int chunk, chunks, count, i, store, complete;
	local float rev_in;
	ack = readstring();
	csv = readstring();
	rev_in = readfloat();
	chunk = readshort();
	chunks = readshort();
	count = readbyte();
	//chunk bounds/sequencing as ee_parse_placed; rev only from chunk 0
	//so a stale later chunk cannot roll the rev backwards
	store = TRUE;
	if (chunks < 1 || chunks > 32767 || chunk < 0 || chunk >= chunks || count < 0 || count > 255)
		store = FALSE;
	if (store)
	{
		if (chunk == 0)
		{
			ee_narea = 0;
			ee_area_expect = 0;
			ee_area_list_chunks = chunks;
			ee_area_rev = rev_in;
			ee_area_rev_stale = FALSE;	//fresh list: queue may pump again
		}
		if (chunk != ee_area_expect || chunks != ee_area_list_chunks)
			store = FALSE;
	}
	if (csv != ee_area_files_csv && chunk == 0)
	{
		local float pos, comma;
		ee_area_files_csv = csv;
		ee_area_nfiles = 0;
		pos = 0;
		while (pos < strlen(csv) && ee_area_nfiles < 16)
		{
			comma = strstrofs(csv, ",", pos);
			if (comma < 0)
			{
				ee_area_file[ee_area_nfiles] = substring(csv, pos, -1);
				ee_area_nfiles++;
				break;
			}
			ee_area_file[ee_area_nfiles] = substring(csv, pos, comma - pos);
			ee_area_nfiles++;
			pos = comma + 1;
		}
	}
	for (i = 0; i < count; i++)
	{
		local float aid, apitch, ayaw, aroll;
		local int afile, aflags;
		local string aclass, akeys;
		local vector aorg;
		aid = readfloat();
		afile = readbyte();
		aclass = readstring();
		aorg_x = readcoord();
		aorg_y = readcoord();
		aorg_z = readcoord();
		apitch = readfloat();
		ayaw = readfloat();
		aroll = readfloat();
		aflags = readbyte();
		akeys = readstring();	//always read: skipping desyncs the packet
		if (!store)
			continue;
		if (aid <= 0 || aid != floor(aid))
			continue;
		if (afile < 0 || afile >= 16)
			continue;
		if (ee_area_index(aid) >= 0)
			continue;	//duplicate id in one list
		if (ee_narea < 512)
		{
			ee_area[ee_narea].id = aid;
			ee_area[ee_narea].file_id = afile;
			ee_area[ee_narea].classname = aclass;
			ee_area[ee_narea].org = aorg;
			ee_area[ee_narea].ang = [apitch, ayaw, aroll];
			ee_area[ee_narea].flags = aflags & 3;
			ee_area[ee_narea].keys = akeys;
			ee_area_build_preview(ee_narea);
			ee_narea++;
		}
	}
	complete = FALSE;
	if (store)
	{
		ee_area_expect = chunk + 1;
		if (chunk + 1 >= chunks)
		{
			complete = TRUE;
			ee_area_expect = -1;
		}
	}
	else
		ee_area_expect = -1;
	if (ack != "")
		ee_status(ack);
	if (chunk == 0 && ee_area_awaiting && ack != "")
	{
		//only a mutation ack consumes the queue head: an AreaList ack
		//("Area: N existing...") arriving here must not eat a queued op
		local float is_list_ack;
		is_list_ack = (strstrofs(ack, "existing entities", 0) >= 0);
		if (!is_list_ack && ee_area_qcount > 0)
		{
			local ee_area_op_t op;
			local float success;
			ee_area_awaiting = FALSE;
			op = ee_area_queue[ee_area_qhead];
			ee_area_qhead = (ee_area_qhead + 1) % 256;
			ee_area_qcount--;
			//success must match THIS op and id, not any area ack
			success = FALSE;
			if (op.op == 1 && substring(ack, 0, 9) == "Area: set")
				success = TRUE;
			if (op.op == 2 && substring(ack, 0, 11) == "Area: moved")
				success = TRUE;
			if (op.op == 3 && substring(ack, 0, 13) == "Area: deleted")
				success = TRUE;
			if (op.op == 4 && substring(ack, 0, 15) == "Area: undeleted")
				success = TRUE;
			if (success && strstrofs(ack, sprintf("#%i ", op.id), 0) < 0)
				success = FALSE;
			if (success && !op.no_undo && op.undo_kind)
			{
				local int save_gid, save_seq;
				save_gid = ee_cur_gid;
				save_seq = ee_cur_undo_seq;
				ee_cur_gid = op.gid;
				ee_cur_undo_seq = op.seq;
				ee_pundo_push(op.undo_kind, op.id, 0, op.undo_org, op.undo_yaw);
				ee_pundo[ee_pundo_count - 1].key = op.key;
				ee_pundo[ee_pundo_count - 1].value = op.undo_value;
				ee_cur_gid = save_gid;
				ee_cur_undo_seq = save_seq;
			}
			else if (!success && op.no_undo && op.undo_kind)
			{
				//undo replay refused (stale rev etc): re-push for retry
				local int save_gid2, save_seq2;
				save_gid2 = ee_cur_gid;
				save_seq2 = ee_cur_undo_seq;
				ee_cur_gid = op.gid;
				ee_cur_undo_seq = op.seq;
				ee_pundo_push(op.undo_kind, op.id, 0, op.undo_org, op.undo_yaw);
				ee_pundo[ee_pundo_count - 1].key = op.key;
				ee_pundo[ee_pundo_count - 1].value = op.undo_value;
				ee_cur_gid = save_gid2;
				ee_cur_undo_seq = save_seq2;
			}
		}
	}
	if (complete)
		ee_sel_prune_kind(2);
};

void() ee_area_pump =
{
	local ee_area_op_t *op;
	if (ee_area_awaiting)
	{
		//flood refusals send no ack: never wedge the queue on one
		if (gettime(0) - ee_area_await_since > 2)
		{
			//the op may still have landed: drop it, but do not pump the
			//next op against a possibly-stale rev, and do not let a late
			//ack consume the next op. Fresh list clears rev_stale.
			ee_area_awaiting = FALSE;
			if (ee_area_qcount > 0)
			{
				ee_area_qhead = (ee_area_qhead + 1) % 256;
				ee_area_qcount--;
			}
			ee_area_rev_stale = TRUE;
			ee_status("Area: op timed out (flood?) - dropped, refreshing list before more area ops");
			ee_area_request();
		}
		return;
	}
	if (ee_area_qcount <= 0)
		return;
	if (ee_area_rev_stale)
		return;	//waiting for the fresh list that carries the true rev
	if (gettime(0) < ee_area_next_send)
		return;
	op = &ee_area_queue[ee_area_qhead];
	ee_area_awaiting = TRUE;
	ee_area_await_since = gettime(0);
	ee_area_next_send = gettime(0) + 0.2;	//server flood limit is 0.15s
	if (op->op == 1)
		sendevent("AreaSetKey", "ffss", ee_area_rev, (float)op->id, op->key, op->value);
	else if (op->op == 2)
		sendevent("AreaMove", "ffvf", ee_area_rev, (float)op->id, op->org, op->yaw);
	else if (op->op == 3)
		sendevent("AreaDelete", "ff", ee_area_rev, (float)op->id);
	else
		sendevent("AreaUndelete", "ff", ee_area_rev, (float)op->id);
};

//enqueue one area mutation; undo snapshot is captured from the record
//NOW (callers may optimistically move the local copy afterwards)
float(int op, int id, vector org, float yaw, string key, string value, int gid, float no_undo) ee_area_enqueue =
{
	local int ai, tail;
	local ee_area_op_t *q;
	ai = ee_area_index(id);
	if (ai < 0)
	{
		ee_status(sprintf("Area #%i no longer exists - refreshing list", id));
		ee_area_request();
		return FALSE;
	}
	//coalesce arrow-key bursts: an unsent tail move/setkey for the same
	//entity just takes the newest target; its undo snapshot stays the
	//original, and the rev queue does not grow per key repeat
	if (ee_area_qcount > 0 && (op == 2 || op == 1))
	{
		local int last;
		last = (ee_area_qhead + ee_area_qcount - 1) % 256;
		if (!(ee_area_awaiting && ee_area_qcount == 1))
		{
			if (ee_area_queue[last].op == op && ee_area_queue[last].id == id)
			{
				if (op == 2 || ee_area_queue[last].key == key)
				{
					ee_area_queue[last].org = org;
					ee_area_queue[last].yaw = yaw;
					ee_area_queue[last].value = value;
					return TRUE;
				}
			}
		}
	}
	if (ee_area_qcount >= 256)
	{
		ee_status("Area op queue full - wait for acks");
		return FALSE;
	}
	tail = (ee_area_qhead + ee_area_qcount) % 256;
	q = &ee_area_queue[tail];
	q->op = op;
	q->id = id;
	q->org = org;
	q->yaw = ee_norm_yaw(yaw);
	q->key = key;
	q->value = value;
	q->gid = gid ? gid : ee_next_gid();
	q->no_undo = no_undo;
	ee_undo_seq_counter++;
	q->seq = ee_undo_seq_counter;
	q->undo_org = ee_area[ai].org;
	q->undo_yaw = ee_area[ai].ang[1];
	q->undo_value = ee_keys_get(ee_area[ai].keys, key);
	if (op == 1)
		q->undo_kind = 10;
	else if (op == 2)
		q->undo_kind = 11;
	else if (op == 3)
		q->undo_kind = 12;
	else
		q->undo_kind = 13;
	ee_area_qcount++;
	ee_area_pump();
	return TRUE;
};

//editfieldtype 4 = editing an area entity's key value
void(string key) ee_begin_area_edit =
{
	local int ai;
	if (editfieldtype)
		ee_finish_edit();
	ai = ee_area_index(ee_area_sel);
	if (ai < 0)
		return;
	if (ee_area[ai].flags & 1)
	{
		ee_status("Read-only: set_prop BSP children cannot be edited live (hand-edit the .ent)");
		return;
	}
	if (ee_area[ai].flags & 2)
	{
		ee_status("Deleted area entity - undelete it before editing");
		return;
	}
	editkey = key;
	editbuf = ee_keys_get(ee_area[ai].keys, key);
	editcursor = strlen(editbuf);
	editfieldtype = 4;
};

float() ee_commit_area_value =
{
	local int ai;
	ai = ee_area_index(ee_area_sel);
	if (ai < 0)
	{
		editfieldtype = 0;
		return FALSE;
	}
	if (editbuf == ee_keys_get(ee_area[ai].keys, editkey))
	{
		editfieldtype = 0;
		return TRUE;
	}
	if (ee_has_badchars(editbuf) || strlen(editbuf) > 96)
	{
		ee_status("Rejected: value contains quote/backslash/newline or exceeds 96 chars - Esc cancels");
		return FALSE;
	}
	if (!ee_area_enqueue(1, ee_area[ai].id, '0 0 0', 0, editkey, editbuf, 0, FALSE))
		return FALSE;
	ee_status(sprintf("Setting area #%i %s = %s (rev %g)...", ee_area[ai].id, editkey, editbuf, ee_area_rev));
	editfieldtype = 0;
	return TRUE;
};

//--- batch send/ack -----------------------------------------------------
//one PlaceBatch line; split sprintf (varargs >8 params warns/truncates)
string(int tmpl, int src, vector org, vector ang) ee_batch_line =
{
	return strcat(sprintf("%i %i %g %g %g ", tmpl, src, org[0], org[1], org[2]),
		sprintf("%g %g %g\n", ang[0], ang[1], ang[2]));
};

float(int kind, string lines, string undo_lines, int gid, float no_undo, float select_new, string label, int seq) ee_batch_send =
{
	local int tail;
	if (lines == "")
		return FALSE;
	if (ee_batch_out_count >= 32)
	{
		ee_status("Batch queue full - wait for acks");
		return FALSE;
	}
	tail = (ee_batch_out_head + ee_batch_out_count) % 32;
	ee_batch_out[tail].kind = kind;
	ee_batch_out[tail].lines = lines;
	ee_batch_out[tail].undo_lines = undo_lines;
	ee_batch_out[tail].gid = gid ? gid : ee_next_gid();
	ee_batch_out[tail].no_undo = no_undo;
	ee_batch_out[tail].select_new = select_new;
	ee_batch_out[tail].label = label;
	ee_batch_out[tail].seq = seq;
	ee_batch_out_count++;
	return TRUE;
};

void() ee_batch_pump =
{
	local ee_batch_out_t out;
	local int nonce, i, w;
	//a pending batch whose ack never arrives must not stall the outbox
	//forever (flood refusals DO ack n=0; this is disconnect/server loss)
	i = 0;
	while (i < ee_npending_batch)
	{
		if (gettime(0) - ee_pending_batch[i].sent_at > 10)
		{
			ee_status(sprintf("%s: batch ack timed out - dropped (refresh list to verify)", ee_pending_batch[i].label));
			for (w = i + 1; w < ee_npending_batch; w++)
				ee_pending_batch[w - 1] = ee_pending_batch[w];
			ee_npending_batch--;
		}
		else
			i++;
	}
	if (ee_batch_out_count <= 0)
		return;
	if (gettime(0) < ee_batch_next_send)
		return;
	if (!ee_place_flood_open())
		return;	//Place* share one flood timer (ghost/delete/setkey/list)
	if (ee_npending_batch >= 16)
		return;
	out = ee_batch_out[ee_batch_out_head];
	ee_batch_out_head = (ee_batch_out_head + 1) % 32;
	ee_batch_out_count--;
	ee_batch_next_send = gettime(0) + 0.2;
	ee_place_flood_stamp();
	ee_nonce_counter++;
	if (ee_nonce_counter > 100000000)
		ee_nonce_counter = 1000;	//float nonce precision / wrap
	nonce = ee_nonce_counter;
	ee_pending_batch[ee_npending_batch].nonce = nonce;
	ee_pending_batch[ee_npending_batch].kind = out.kind;
	ee_pending_batch[ee_npending_batch].undo_lines = out.undo_lines;
	ee_pending_batch[ee_npending_batch].gid = out.gid;
	ee_pending_batch[ee_npending_batch].no_undo = out.no_undo;
	ee_pending_batch[ee_npending_batch].select_new = out.select_new;
	ee_pending_batch[ee_npending_batch].label = out.label;
	ee_pending_batch[ee_npending_batch].lines = out.lines;
	ee_pending_batch[ee_npending_batch].sent_at = gettime(0);
	ee_pending_batch[ee_npending_batch].seq = out.seq;
	ee_npending_batch++;
	if (out.kind == 1)
		sendevent("PlaceBatch", "fs", (float)nonce, out.lines);
	else if (out.kind == 2)
		sendevent("PlaceBatchDelete", "fs", (float)nonce, out.lines);
	else
		sendevent("PlaceBatchMove", "fs", (float)nonce, out.lines);
};

int(string lines) ee_count_lines =
{
	local float pos, nl;
	local int n;
	pos = 0;
	n = 0;
	while (pos < strlen(lines))
	{
		nl = strstrofs(lines, "\n", pos);
		if (nl < 0)
		{
			n++;
			break;
		}
		if (nl > pos)
			n++;
		pos = nl + 1;
	}
	return n;
};

//split a lines blob into <=128-line batches (server cap), same gid.
//undo_lines (move/delete) is split in parallel so every chunk carries
//its own undo slice; select_new chunks after the first append (mode 2).
//Atomic: if the outbox cannot hold every chunk, nothing is queued and
//FALSE returns, so callers never lose half a scatter/prefab silently.
float(int kind, string lines, string undo_lines, int gid, float no_undo, float select_new, string label) ee_batch_send_chunked =
{
	local float pos, nl, start, upos, ustart;
	local int count, first, total, chunks_needed, seq;
	total = ee_count_lines(lines);
	if (total <= 0)
		return FALSE;
	if (undo_lines != "" && ee_count_lines(undo_lines) != total)
	{
		//misaligned undo slices would undo the wrong entities
		ee_status("Batch: undo lines do not match batch lines - sending without undo");
		undo_lines = "";
	}
	chunks_needed = (total + 127) / 128;
	if (ee_batch_out_count + chunks_needed > 32)
	{
		ee_status(sprintf("Batch queue full (%i/%i chunks used, need %i) - wait for acks, nothing sent", ee_batch_out_count, (int)32, chunks_needed));
		return FALSE;
	}
	if (!gid)
		gid = ee_next_gid();
	ee_undo_seq_counter++;
	seq = ee_undo_seq_counter;
	pos = 0;
	start = 0;
	upos = 0;
	ustart = 0;
	count = 0;
	first = TRUE;
	while (pos < strlen(lines))
	{
		nl = strstrofs(lines, "\n", pos);
		if (nl < 0)
			break;
		count++;
		pos = nl + 1;
		if (undo_lines != "")
		{
			nl = strstrofs(undo_lines, "\n", upos);
			if (nl >= 0)
				upos = nl + 1;
		}
		if (count >= 128)
		{
			ee_batch_send(kind, substring(lines, start, pos - start),
				undo_lines != "" ? substring(undo_lines, ustart, upos - ustart) : "",
				gid, no_undo, (select_new && !first) ? 2 : select_new, label, seq);
			first = FALSE;
			start = pos;
			ustart = upos;
			count = 0;
		}
	}
	if (start < strlen(lines))
		ee_batch_send(kind, substring(lines, start, -1),
			undo_lines != "" ? substring(undo_lines, ustart, -1) : "",
			gid, no_undo, (select_new && !first) ? 2 : select_new, label, seq);
	ee_batch_pump();
	return TRUE;
};

float(string lines, int gid, float no_undo, float select_new, string label) ee_batch_place_send =
{
	return ee_batch_send_chunked(1, lines, "", gid, no_undo, select_new, label);
};
float(string ids, string undo_lines, int gid, float no_undo) ee_batch_delete_send =
{
	return ee_batch_send_chunked(2, ids, undo_lines, gid, no_undo, FALSE, "delete");
};
float(string lines, string undo_lines, int gid, float no_undo) ee_batch_move_send =
{
	return ee_batch_send_chunked(3, lines, undo_lines, gid, no_undo, FALSE, "move");
};

//"PlacedBatch <nonce> <n> <ids...>" / "PlacedBatchMove <nonce> <n>" /
//"PlacedBatchDelete <nonce> <n>", n=0 + reason on refusal.
void(string ack) ee_batch_ack =
{
	local string verb;
	local int nonce, n, i, fcount, found, want_kind;
	local ee_pending_batch_t pb;
	fcount = tokenize(ack);
	if (fcount < 3)
		return;
	verb = argv(0);
	want_kind = 0;
	if (verb == "PlacedBatch")
		want_kind = 1;
	else if (verb == "PlacedBatchDelete")
		want_kind = 2;
	else if (verb == "PlacedBatchMove")
		want_kind = 3;
	if (!want_kind)
		return;
	nonce = stof(argv(1));
	n = stof(argv(2));
	found = -1;
	for (i = 0; i < ee_npending_batch; i++)
	{
		if (ee_pending_batch[i].nonce == nonce && ee_pending_batch[i].kind == want_kind)
			found = i;
	}
	if (found < 0)
		return;	//stale/foreign ack, or verb/kind mismatch
	pb = ee_pending_batch[found];
	for (i = found + 1; i < ee_npending_batch; i++)
		ee_pending_batch[i - 1] = ee_pending_batch[i];
	ee_npending_batch--;
	if (n <= 0)
	{
		//refusal: ack text already shown as status. A refused first
		//select_new chunk promotes the next append chunk to replace,
		//and a refused undo replay re-pushes its undo entry for retry.
		if (pb.select_new == 1)
		{
			for (i = 0; i < ee_npending_batch; i++)
			{
				if (ee_pending_batch[i].gid == pb.gid && ee_pending_batch[i].select_new == 2)
				{
					ee_pending_batch[i].select_new = 1;
					break;
				}
			}
			for (i = 0; i < ee_batch_out_count; i++)
			{
				local int oi;
				oi = (ee_batch_out_head + i) % 32;
				if (ee_batch_out[oi].gid == pb.gid && ee_batch_out[oi].select_new == 2)
				{
					ee_batch_out[oi].select_new = 1;
					break;
				}
			}
		}
		if (pb.no_undo && pb.lines != "")
		{
			local int save_gid, save_seq, rkind;
			rkind = (pb.kind == 1) ? 6 : (pb.kind == 2) ? 5 : 7;
			save_gid = ee_cur_gid;
			save_seq = ee_cur_undo_seq;
			ee_cur_gid = pb.gid;
			ee_cur_undo_seq = pb.seq;
			ee_pundo_push(rkind, 0, 0, '0 0 0', 0);
			ee_pundo[ee_pundo_count - 1].lines = pb.lines;
			ee_cur_gid = save_gid;
			ee_cur_undo_seq = save_seq;
			ee_status("Undo replay refused - Ctrl+Z retries it");
		}
		return;
	}
	if (n > 128)
		n = 128;
	if (pb.kind == 1)
	{
		local string ids;
		local int got;
		ids = "";
		got = 0;
		for (i = 0; i < n && 3 + i < fcount; i++)
		{
			if (stof(argv(3 + i)) <= 0)
				continue;
			ids = strcat(ids, argv(3 + i), "\n");
			got++;
		}
		if (got != n)
			ee_status(sprintf("%s: ack listed %i of %i ids - undo covers listed ids only", pb.label, got, n));
		if (!pb.no_undo && ids != "")
		{
			local int save_gid1, save_seq1;
			save_gid1 = ee_cur_gid;
			save_seq1 = ee_cur_undo_seq;
			ee_cur_gid = pb.gid;
			ee_cur_undo_seq = pb.seq;
			ee_pundo_push(5, 0, 0, '0 0 0', 0);
			ee_pundo[ee_pundo_count - 1].lines = ids;
			ee_cur_gid = save_gid1;
			ee_cur_undo_seq = save_seq1;
		}
		if (pb.select_new && ids != "")
		{
			local float pos, nl;
			if (pb.select_new == 1)
				ee_sel_clear();
			pos = 0;
			while (pos < strlen(ids))
			{
				nl = strstrofs(ids, "\n", pos);
				if (nl < 0)
					break;
				ee_sel_add_q(1, stof(substring(ids, pos, nl - pos)), TRUE);
				pos = nl + 1;
			}
			delete_armed_ent = -1;
			ee_placed_delete_armed = -1;
		}
		ee_status(sprintf("%s: placed %i (Ctrl+Z undoes the batch)", pb.label, n));
	}
	else if (pb.kind == 2)
	{
		if (!pb.no_undo && pb.undo_lines != "")
		{
			local int save_gid2, save_seq2;
			save_gid2 = ee_cur_gid;
			save_seq2 = ee_cur_undo_seq;
			ee_cur_gid = pb.gid;
			ee_cur_undo_seq = pb.seq;
			ee_pundo_push(6, 0, 0, '0 0 0', 0);
			ee_pundo[ee_pundo_count - 1].lines = pb.undo_lines;
			ee_cur_gid = save_gid2;
			ee_cur_undo_seq = save_seq2;
		}
	}
	else
	{
		if (!pb.no_undo && pb.undo_lines != "")
		{
			local int save_gid3, save_seq3;
			save_gid3 = ee_cur_gid;
			save_seq3 = ee_cur_undo_seq;
			ee_cur_gid = pb.gid;
			ee_cur_undo_seq = pb.seq;
			ee_pundo_push(7, 0, 0, '0 0 0', 0);
			ee_pundo[ee_pundo_count - 1].lines = pb.undo_lines;
			ee_cur_gid = save_gid3;
			ee_cur_undo_seq = save_seq3;
		}
	}
};

//--- snap / align -------------------------------------------------------
//angles for yaw facing, up blended toward the surface normal
vector(float yaw, vector normal) ee_align_ang =
{
	local vector fwd, up;
	local float cs, sn;
	if (!ee_align_normal)
		return [0, yaw, 0];
	yaw = ee_norm_yaw(yaw);
	if (vlen(normal) < 0.001)
		return [0, yaw, 0];
	normal = normalize(normal);
	cs = cos(yaw * 3.14159265 / 180);
	sn = sin(yaw * 3.14159265 / 180);
	fwd = [cs, sn, 0];
	up = '0 0 1' * (1 - bound(0, ee_align_blend, 1)) + normal * bound(0, ee_align_blend, 1);
	if (vlen(up) < 0.001)
		return [0, yaw, 0];	//blend cancelled out (ceiling normal)
	up = normalize(up);
	fwd = fwd - up * (fwd * up);
	if (vlen(fwd) < 0.001)
		return [0, yaw, 0];
	return vectoangles(normalize(fwd), up);
};

//ground under (x,y) searching down from startz; FALSE = no floor
float(vector at, float startz, vector *out, vector *outnormal) ee_ground_at =
{
	traceline([at[0], at[1], startz], [at[0], at[1], startz - 2048], TRUE, world);
	if (trace_fraction >= 1)
		return FALSE;
	if (trace_allsolid)
		return FALSE;
	*out = trace_endpos;
	*outnormal = trace_plane_normal;
	return TRUE;
};

//--- group transforms ---------------------------------------------------
//apply delta + yaw rotation about the selection centroid to every
//selected entity. Placed go as one PlaceBatchMove (debounced when
//immediate==FALSE, for arrow-key bursts), area ops queue one by one
//(rev), map ents commit locally under one gid.
void(vector delta, float dyaw, float immediate) ee_group_transform =
{
	local int i, pi, ai, gid, skipped;
	local vector centroid, org, rel;
	local float cs, sn, yaw;
	local string move_lines, old_lines, id_lines;
	ee_sel_reconcile();
	if (ee_sel_count <= 0)
		return;
	if (immediate)
		ee_flush_batch_move_now();	//burst undo snapshot must not be discarded
	centroid = ee_sel_centroid();
	cs = cos(dyaw * 3.14159265 / 180);
	sn = sin(dyaw * 3.14159265 / 180);
	//arrow-key burst on the same selection = one undo group across
	//placed (debounced) + area (coalesced) + map commits
	{
		static int burst_sig;
		static int burst_gid;
		static float burst_until;
		if (!immediate && burst_sig == ee_sel_sig() && gettime(0) <= burst_until && burst_gid)
			gid = burst_gid;
		else
			gid = ee_next_gid();
		burst_sig = ee_sel_sig();
		burst_gid = gid;
		burst_until = gettime(0) + 0.5;
	}
	skipped = 0;
	move_lines = "";
	old_lines = "";
	id_lines = "";
	//placed: capture old transforms before mutating (undo lines)
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] != 1)
			continue;
		pi = ee_placed_index(ee_sel_id[i]);
		if (pi < 0)
			continue;
		old_lines = strcat(old_lines, sprintf("%i %g %g %g %g %g %g\n",
			ee_placed[pi].id, ee_placed[pi].org[0], ee_placed[pi].org[1], ee_placed[pi].org[2],
			ee_placed[pi].ang[0], ee_placed[pi].ang[1], ee_placed[pi].ang[2]));
		id_lines = strcat(id_lines, sprintf("%i\n", ee_placed[pi].id));
		rel = ee_placed[pi].org - centroid;
		org = centroid + [rel[0] * cs - rel[1] * sn, rel[0] * sn + rel[1] * cs, rel[2]] + delta;
		if (ee_sel_count == 1)
			org = ee_snapxy(org);
		yaw = ee_norm_yaw(ee_placed[pi].yaw + dyaw);
		ee_placed[pi].org = org;
		ee_placed[pi].yaw = yaw;
		ee_placed[pi].ang[1] = yaw;
		move_lines = strcat(move_lines, sprintf("%i %g %g %g %g %g %g\n",
			ee_placed[pi].id, org[0], org[1], org[2],
			ee_placed[pi].ang[0], yaw, ee_placed[pi].ang[2]));
	}
	if (move_lines != "")
	{
		if (immediate)
		{
			if (!ee_batch_move_send(move_lines, old_lines, gid, FALSE))
				ee_status("Group move: batch not sent (queue full) - local preview will resync on refresh");
			ee_placed_batch_move_due = 0;
			ee_placed_batch_move_old = "";
			ee_placed_batch_move_ids = "";
		}
		else
		{
			//burst: keep the FIRST old-transform snapshot + ids + gid,
			//send the latest positions once the keys stop (addentities)
			if (ee_placed_batch_move_old == "")
			{
				ee_placed_batch_move_old = old_lines;
				ee_placed_batch_move_ids = id_lines;
				ee_placed_batch_move_gid = gid;
			}
			ee_placed_batch_move_due = gettime(0) + 0.3;
		}
	}
	//area: queue each (readonly/deleted skipped), optimistic local move
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] != 2)
			continue;
		ai = ee_area_index(ee_sel_id[i]);
		if (ai < 0)
			continue;
		if (ee_area[ai].flags != 0)
		{
			skipped++;
			continue;
		}
		rel = ee_area[ai].org - centroid;
		org = centroid + [rel[0] * cs - rel[1] * sn, rel[0] * sn + rel[1] * cs, rel[2]] + delta;
		if (ee_sel_count == 1)
			org = ee_snapxy(org);
		yaw = ee_norm_yaw(ee_area[ai].ang[1] + dyaw);
		if (ee_area_enqueue(2, ee_area[ai].id, org, yaw, "", "", gid, FALSE))
		{
			ee_area[ai].org = org;
			ee_area[ai].ang[1] = yaw;
			ee_area_build_preview(ai);
		}
		else
			skipped++;
	}
	//map ents: local snapshot commits under the same gid
	ee_cur_gid = gid;
	for (i = 0; i < ee_sel_count; i++)
	{
		local entedit_t *ent;
		local string before;
		if (ee_sel_kind[i] != 3)
			continue;
		if (!ee_valid(ee_sel_id[i]) || ee_is_worldspawn(ee_sel_id[i]))
		{
			skipped++;
			continue;
		}
		ent = &editents[ee_sel_id[i]];
		before = reforment(ent);
		rel = ent->org - centroid;
		org = centroid + [rel[0] * cs - rel[1] * sn, rel[0] * sn + rel[1] * cs, rel[2]] + delta;
		if (ee_sel_count == 1)
			org = ee_snapxy(org);
		yaw = ee_norm_yaw(ent->ang[1] + dyaw);
		ee_set(ent, "origin", sprintf("%v", org));
		ee_set(ent, "angles", sprintf("%v", [ent->ang[0], yaw, ent->ang[2]]));
		ee_set(ent, "angle", sprintf("%g", yaw));
		editor_ents_updated(ent);
		editor_ents_edited(ent);
		ee_commit(ee_sel_id[i], before);
	}
	ee_cur_gid = 0;
	if (skipped > 0)
		ee_status(sprintf("Moved group (%i skipped: read-only/deleted/worldspawn)", skipped));
};

//flush a debounced placed group move with the latest local transforms
void() ee_flush_batch_move =
{
	local int pi;
	local string move_lines, old_lines;
	local float pos, nl, opos, onl;
	if (ee_placed_batch_move_due <= 0)
		return;
	if (gettime(0) < ee_placed_batch_move_due)
		return;
	ee_placed_batch_move_due = 0;
	//build from the SNAPSHOT ids, never the current selection: the
	//selection may have changed since the burst, and move/undo lines
	//must stay parallel or the undo moves the wrong entities
	move_lines = "";
	old_lines = "";
	pos = 0;
	opos = 0;
	while (pos < strlen(ee_placed_batch_move_ids))
	{
		local int id;
		nl = strstrofs(ee_placed_batch_move_ids, "\n", pos);
		if (nl < 0)
			break;
		id = stof(substring(ee_placed_batch_move_ids, pos, nl - pos));
		pos = nl + 1;
		onl = strstrofs(ee_placed_batch_move_old, "\n", opos);
		if (onl < 0)
			break;
		pi = ee_placed_index(id);
		if (pi >= 0)
		{
			move_lines = strcat(move_lines, sprintf("%i %g %g %g %g %g %g\n",
				ee_placed[pi].id, ee_placed[pi].org[0], ee_placed[pi].org[1], ee_placed[pi].org[2],
				ee_placed[pi].ang[0], ee_placed[pi].ang[1], ee_placed[pi].ang[2]));
			old_lines = strcat(old_lines, substring(ee_placed_batch_move_old, opos, onl - opos + 1));
		}
		opos = onl + 1;
	}
	if (move_lines != "")
	{
		if (!ee_batch_move_send(move_lines, old_lines, ee_placed_batch_move_gid, FALSE))
			ee_status("Group move: batch not sent (queue full) - local preview will resync on refresh");
	}
	ee_placed_batch_move_old = "";
	ee_placed_batch_move_ids = "";
};

void() ee_flush_batch_move_now =
{
	if (ee_placed_batch_move_old == "")
		return;
	ee_placed_batch_move_due = gettime(0);
	ee_flush_batch_move();
};

void() ee_group_delete =
{
	local int i, pi, ai, gid, skipped, nmap;
	local string ids, undo_lines;
	ee_sel_reconcile();
	if (ee_sel_count <= 0)
		return;
	gid = ee_next_gid();
	skipped = 0;
	nmap = 0;
	ids = "";
	undo_lines = "";
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] != 1)
			continue;
		pi = ee_placed_index(ee_sel_id[i]);
		if (pi < 0)
			continue;
		ids = strcat(ids, sprintf("%i\n", ee_placed[pi].id));
		undo_lines = strcat(undo_lines, sprintf("%i 0 %g %g %g %g %g %g\n",
			ee_placed[pi].tmpl, ee_placed[pi].org[0], ee_placed[pi].org[1], ee_placed[pi].org[2],
			ee_placed[pi].ang[0], ee_placed[pi].ang[1], ee_placed[pi].ang[2]));
	}
	if (ids != "")
	{
		if (!ee_batch_delete_send(ids, undo_lines, gid, FALSE))
		{
			ee_status("Group delete aborted: batch queue full - nothing deleted");
			return;
		}
	}
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] != 2)
			continue;
		ai = ee_area_index(ee_sel_id[i]);
		if (ai < 0)
			continue;
		if (ee_area[ai].flags != 0)
		{
			skipped++;
			continue;
		}
		if (!ee_area_enqueue(3, ee_area[ai].id, '0 0 0', 0, "", "", gid, FALSE))
			skipped++;
	}
	ee_cur_gid = gid;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] != 3)
			continue;
		if (!ee_valid(ee_sel_id[i]) || ee_is_worldspawn(ee_sel_id[i]))
		{
			skipped++;
			continue;
		}
		editor_ents_delete(ee_sel_id[i]);
		nmap++;
	}
	ee_cur_gid = 0;
	ee_placed_batch_move_old = "";	//delete supersedes a pending move
	ee_placed_batch_move_ids = "";
	ee_placed_batch_move_due = 0;
	ee_sel_clear();
	ee_placed_sel = -1;
	ee_area_sel = -1;
	selectedent = -1;
	ee_status(sprintf("Deleting group%s (Ctrl+Z undoes)", skipped ? sprintf(", %i skipped read-only/deleted", skipped) : ""));
};

//duplicate placed (+map clones locally) by delta; area ents cannot be
//cloned live (no server op) and are reported, not silently dropped
void(vector delta, string label) ee_duplicate =
{
	local int i, pi, gid, narea, nmap;
	local string lines;
	ee_sel_reconcile();
	if (ee_sel_count <= 0)
	{
		ee_status("Duplicate: nothing selected");
		return;
	}
	if (!ee_client_overworld() && ee_sel_count_kind(1) > 0)
	{
		ee_status("Duplicate placed: overworld only (dungeons are self-contained)");
		return;
	}
	gid = ee_next_gid();
	lines = "";
	narea = 0;
	nmap = 0;
	for (i = 0; i < ee_sel_count; i++)
	{
		if (ee_sel_kind[i] == 2)
			narea++;
		if (ee_sel_kind[i] != 1)
			continue;
		pi = ee_placed_index(ee_sel_id[i]);
		if (pi < 0)
			continue;
		lines = strcat(lines, ee_batch_line(ee_placed[pi].tmpl, ee_placed[pi].id,
			ee_placed[pi].org + delta, ee_placed[pi].ang));
	}
	if (lines != "")
	{
		if (!ee_batch_place_send(lines, gid, FALSE, TRUE, label))
			ee_status("Duplicate: placed clones NOT sent (batch queue full)");
	}
	//map clones (local list, one gid)
	ee_cur_gid = gid;
	for (i = 0; i < ee_sel_count; i++)
	{
		local entedit_t *ent;
		local int idx;
		if (ee_sel_kind[i] != 3)
			continue;
		if (!ee_valid(ee_sel_id[i]) || ee_is_worldspawn(ee_sel_id[i]))
			continue;
		ent = editor_ents_clone(&editents[ee_sel_id[i]]);
		if (!ent)
			continue;
		idx = ent - editents;
		ee_set(ent, "origin", sprintf("%v", ent->org + delta));
		editor_ents_updated(ent);
		editor_ents_edited(ent);
		ee_commit(idx, "");
		nmap++;
	}
	ee_cur_gid = 0;
	if (narea > 0)
		ee_status(sprintf("Duplicate: %i area ent(s) NOT cloned (no live clone op - place a template copy instead)%s",
			narea, lines != "" ? ", placed clones sent" : ""));
	else if (lines == "" && nmap == 0)
		ee_status("Duplicate: nothing duplicable selected");
	else if (lines == "")
		ee_status(sprintf("Cloned %i map ent(s) (Ctrl+Z undoes)", nmap));
};

//N / Shift+N: settle selection (or whole group) on the terrain;
//align-normal also rewrites pitch/roll for placed/map (AreaMove only
//carries yaw server-side, so area pitch/roll are preserved there).
void(float group) ee_snap_selection =
{
	local int i, pi, ai, gid, done, missed;
	local vector org, ground, normal, ang;
	local string move_lines, old_lines;
	ee_sel_reconcile();
	if (ee_sel_count <= 0)
	{
		ee_status("Snap: nothing selected");
		return;
	}
	gid = ee_next_gid();
	done = 0;
	missed = 0;
	move_lines = "";
	old_lines = "";
	for (i = 0; i < ee_sel_count; i++)
	{
		if (!group && ee_sel_kind[i] != ee_sel_primary_kind)
			continue;
		if (!group && ee_sel_id[i] != ee_sel_primary_id)
			continue;
		if (!ee_sel_org(ee_sel_kind[i], ee_sel_id[i], &org))
			continue;
		if (!ee_ground_at(org, org[2] + 256, &ground, &normal))
		{
			missed++;
			continue;
		}
		if (ee_sel_kind[i] == 1)
		{
			pi = ee_placed_index(ee_sel_id[i]);
			if (pi < 0)
				continue;
			old_lines = strcat(old_lines, sprintf("%i %g %g %g %g %g %g\n", ee_placed[pi].id,
				ee_placed[pi].org[0], ee_placed[pi].org[1], ee_placed[pi].org[2],
				ee_placed[pi].ang[0], ee_placed[pi].ang[1], ee_placed[pi].ang[2]));
			//align off preserves existing pitch/roll; on rewrites them
			ang = ee_align_normal ? ee_align_ang(ee_placed[pi].yaw, normal) : ee_placed[pi].ang;
			ee_placed[pi].org = [org[0], org[1], ground[2]];
			ee_placed[pi].ang = ang;
			ee_placed[pi].yaw = ang[1];
			move_lines = strcat(move_lines, sprintf("%i %g %g %g %g %g %g\n", ee_placed[pi].id,
				org[0], org[1], ground[2], ang[0], ang[1], ang[2]));
			done++;
		}
		else if (ee_sel_kind[i] == 2)
		{
			ai = ee_area_index(ee_sel_id[i]);
			if (ai < 0 || ee_area[ai].flags != 0)
			{
				missed++;
				continue;
			}
			if (ee_area_enqueue(2, ee_area[ai].id, [org[0], org[1], ground[2]],
				ee_area[ai].ang[1], "", "", gid, FALSE))
			{
				ee_area[ai].org = [org[0], org[1], ground[2]];
				ee_area_build_preview(ai);
				done++;
			}
			else
				missed++;
		}
		else
		{
			local entedit_t *ent;
			local string before;
			if (!ee_valid(ee_sel_id[i]) || ee_is_worldspawn(ee_sel_id[i]))
			{
				missed++;
				continue;
			}
			ent = &editents[ee_sel_id[i]];
			before = reforment(ent);
			ang = ee_align_normal ? ee_align_ang(ent->ang[1], normal) : ent->ang;
			ee_set(ent, "origin", sprintf("%v", [org[0], org[1], ground[2]]));
			ee_set(ent, "angles", sprintf("%v", ang));
			ee_set(ent, "angle", sprintf("%g", ang[1]));
			editor_ents_updated(ent);
			editor_ents_edited(ent);
			ee_cur_gid = gid;
			ee_commit(ee_sel_id[i], before);
			ee_cur_gid = 0;
			done++;
		}
	}
	//one batch for every placed ent (per-ent sends overflowed the
	//32-entry outbox on a large selection and dropped the rest)
	if (move_lines != "")
	{
		if (!ee_batch_move_send(move_lines, old_lines, gid, FALSE))
			ee_status("Snap: placed batch not sent (queue full) - local preview will resync on refresh");
	}
	ee_status(sprintf("Snapped %i to terrain%s%s", done,
		ee_align_normal ? " + aligned to normal" : "",
		missed ? sprintf(" (%i no ground/read-only)", missed) : ""));
};

//--- scatter brush ------------------------------------------------------
//B with a ghost template (or a placed entity selected) arms the brush;
//hold LMB to paint preview markers, release commits ONE PlaceBatch
//(one undo). Candidates are rejected on steep slopes (slider), inside
//the spacing of an accepted marker, or with no ground under them.
void() ee_scatter_toggle =
{
	local int pi;
	if (ee_scatter_on)
	{
		ee_scatter_on = FALSE;
		ee_scatter_stroking = FALSE;
		ee_scatter_count = 0;
		ee_status("Scatter brush OFF");
		return;
	}
	if (!ee_client_overworld())
	{
		ee_status("Scatter: overworld only (placed entities live in placed.ent)");
		return;
	}
	ee_scatter_on = TRUE;
	ee_scatter_count = 0;
	ee_prefab_ghost = -1;
	if (ee_ghost_tmpl < 0 && ee_placed_sel < 0)
	{
		ee_scatter_tmpl = -1;	//never silently reuse a stale template
		ee_scatter_src = 0;
	}
	if (ee_ghost_tmpl >= 0)
	{
		ee_scatter_tmpl = ee_ghost_tmpl;
		ee_scatter_src = 0;
	}
	else if (ee_placed_sel >= 0)
	{
		pi = ee_placed_index(ee_placed_sel);
		if (pi < 0)
		{
			ee_scatter_tmpl = -1;
			ee_scatter_src = 0;
		}
		if (pi >= 0)
		{
			ee_scatter_tmpl = ee_placed[pi].tmpl;
			ee_scatter_src = ee_placed[pi].id;
			ee_ghost_tmpl = ee_scatter_tmpl;
			ee_ghost_yaw = ee_placed[pi].yaw;
		}
	}
	if (ee_scatter_tmpl < 0)
	{
		ca_panels_visible = TRUE;
		ee_left_tab = 0;
		palette_open = TRUE;
		ee_status("Scatter ON: pick a template, then hold LMB to paint (sliders in inspector)");
		return;
	}
	if (ee_ghost_tmpl < 0)
		ee_ghost_tmpl = ee_scatter_tmpl;
	ee_status(sprintf("Scatter %s: hold LMB paint, release commits, ,/. base yaw, B/Esc exits",
		ee_templates[ee_scatter_tmpl].label));
};

void() ee_scatter_sample =
{
	local entedit_t *te;
	local vector center, cand, ground, normal;
	local float i, tries, ang, dist, minnz, yaw;
	if (ee_scatter_tmpl < 0)
		return;
	te = ee_template_ent(ee_scatter_tmpl);
	if (!ee_trace_place(mousenear, mousefar, te, &center))
	{
		ee_scatter_center_valid = FALSE;
		return;
	}
	ee_scatter_center = center;
	ee_scatter_center_valid = TRUE;
	if (!ee_scatter_stroking)
		return;
	ee_scatter_radius = bound(32, ee_scatter_radius, 1024);
	ee_scatter_spacing = bound(8, ee_scatter_spacing, 256);
	ee_scatter_randyaw = bound(0, ee_scatter_randyaw, 180);
	ee_scatter_slope = bound(0, ee_scatter_slope, 80);
	minnz = cos(ee_scatter_slope * 3.14159265 / 180);
	for (tries = 0; tries < 24; tries++)
	{
		local float ok;
		if (ee_scatter_count >= EE_SCATTER_MAX)
			return;
		ang = random() * 360;
		dist = sqrt(random()) * ee_scatter_radius;
		cand = center + [cos(ang * 3.14159265 / 180) * dist,
			sin(ang * 3.14159265 / 180) * dist, 0];
		if (!ee_ground_at(cand, center[2] + 512, &ground, &normal))
			continue;
		if (normal[2] < minnz)
			continue;	//slope reject
		ok = TRUE;
		for (i = 0; i < ee_scatter_count; i++)
		{
			local vector d;
			d = ee_scatter_org[i] - ground;
			d[2] = 0;
			if (vlen(d) < ee_scatter_spacing)
			{
				ok = FALSE;
				break;
			}
		}
		if (!ok)
			continue;
		yaw = ee_norm_yaw(ee_ghost_yaw + (random() * 2 - 1) * ee_scatter_randyaw);
		ee_scatter_org[ee_scatter_count] = ground;
		ee_scatter_ang[ee_scatter_count] = ee_align_ang(yaw, normal);
		ee_scatter_count++;
	}
};

void() ee_scatter_commit =
{
	local string lines;
	local int i;
	ee_scatter_stroking = FALSE;
	if (ee_scatter_count <= 0)
	{
		ee_status("Scatter: nothing painted (slope/spacing/no ground?)");
		return;
	}
	lines = "";
	for (i = 0; i < ee_scatter_count; i++)
	{
		lines = strcat(lines, ee_batch_line(ee_scatter_tmpl, ee_scatter_src,
			ee_scatter_org[i], ee_scatter_ang[i]));
	}
	if (!ee_batch_place_send(lines, 0, FALSE, TRUE,
		sprintf("Scatter %s", ee_templates[ee_scatter_tmpl].label)))
	{
		ee_status(sprintf("Scatter: batch queue full - %i markers kept, release LMB again to retry", ee_scatter_count));
		ee_scatter_stroking = TRUE;	//next mouse-up retries the commit
		return;
	}
	ee_status(sprintf("Scatter: committing %i in one batch (one Ctrl+Z undoes)", ee_scatter_count));
	ee_scatter_count = 0;
};

//--- prefabs ------------------------------------------------------------
//Placed-only groups saved to data/data/csaddon_prefabs.txt (fopen
//sandbox). Stamp clones each item's source placed entity by src_id, so
//custom keys survive - but if a source is deleted the stamp is refused
//by the server; re-save the prefab from live entities then.
//Format:  prefab "Name" <count>
//         item <tmpl> <src_id> <dx> <dy> <dz> <pitch> <yaw> <roll>
//text copy without fcopy (upstream fcopy truncates its source)
float(string src, string dst) ee_copy_text_file =
{
	local filestream in, out;
	local string line;
	in = fopen(src, FILE_READ);
	if (in < 0)
		return FALSE;
	out = fopen(dst, FILE_WRITE);
	if (out < 0)
	{
		fclose(in);
		return FALSE;
	}
	while (1)
	{
		line = fgets(in);
		if (!line)
			break;
		fputs(out, line);
		fputs(out, "\n");
	}
	fclose(in);
	fclose(out);
	return TRUE;
};

void() ee_prefabs_save_file =
{
	local filestream fh;
	local int i, j;
	//write tmp + copy over: a crash/full disk mid-write must not
	//truncate the only prefab file
	fh = fopen("csaddon_prefabs.txt.tmp", FILE_WRITE);
	if (fh < 0)
	{
		ee_status("Prefabs: cannot write data/data/csaddon_prefabs.txt");
		return;
	}
	fputs(fh, "# CSAddon prefabs - placed-entity groups, stamp clones src_id keys\n");
	for (i = 0; i < ee_nprefabs; i++)
	{
		fputs(fh, sprintf("prefab \"%s\" %i\n", ee_escape(ee_prefabs[i].name), ee_prefabs[i].count));
		for (j = 0; j < ee_prefabs[i].count; j++)
		{
			fputs(fh, strcat("item ", ee_batch_line(ee_prefabs[i].tmpl[j], ee_prefabs[i].src[j],
				ee_prefabs[i].rel[j], ee_prefabs[i].ang[j])));
		}
	}
	fclose(fh);
	ee_copy_text_file("csaddon_prefabs.txt.tmp", "csaddon_prefabs.txt");
	fremove("csaddon_prefabs.txt.tmp");
};

void() ee_prefabs_load =
{
	local filestream fh;
	local string line;
	local int cur, fcount, declared, skipped;
	ee_prefabs_ensure();
	if (ee_prefabs_loaded)
		return;
	if (gettime(0) < ee_prefabs_retry_after)
		return;
	fh = fopen("csaddon_prefabs.txt", FILE_READ);
	if (fh < 0)
	{
		//not loaded: retry later (file may be created externally),
		//throttled so the Prefabs tab does not fopen every frame
		ee_prefabs_retry_after = gettime(0) + 2;
		return;
	}
	ee_prefabs_loaded = TRUE;
	ee_nprefabs = 0;
	cur = -1;
	declared = 0;
	skipped = 0;
	while (1)
	{
		line = fgets(fh);
		if (!line)
			break;
		fcount = tokenize(line);
		if (fcount < 1)
			continue;
		if (argv(0) == "prefab" && fcount >= 3)
		{
			if (ee_nprefabs >= EE_PREFAB_MAX)
			{
				cur = -1;
				skipped++;
				continue;
			}
			cur = ee_nprefabs;
			ee_nprefabs++;
			ee_prefabs[cur].name = argv(1);
			ee_prefabs[cur].count = 0;
			declared = stof(argv(2));
			if (declared < 0)
				declared = 0;
			if (declared > EE_PREFAB_ITEM_MAX)
				declared = EE_PREFAB_ITEM_MAX;
		}
		else if (argv(0) == "item" && fcount >= 9 && cur >= 0)
		{
			local int n, tmpl, src;
			local vector rel, ang;
			n = ee_prefabs[cur].count;
			//declared count is authoritative: extra item lines are
			//corruption/truncation, never silently appended
			if (n >= declared || n >= EE_PREFAB_ITEM_MAX)
			{
				skipped++;
				continue;
			}
			tmpl = stof(argv(1));
			src = stof(argv(2));
			rel = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
			ang = [stof(argv(6)), stof(argv(7)), stof(argv(8))];
			//validate like the server batch check: a bad tmpl/src or
			//huge rel/ang would refuse the whole stamp at click time
			if (tmpl < 0 || tmpl >= ee_templates.length || tmpl == 9 || tmpl == 32 || src <= 0)
			{
				skipped++;
				continue;
			}
			if (fabs(rel[0]) > 30000 || fabs(rel[1]) > 30000 || fabs(rel[2]) > 10000)
			{
				skipped++;
				continue;
			}
			if (fabs(ang[0]) > 3600 || fabs(ang[1]) > 3600 || fabs(ang[2]) > 3600)
			{
				skipped++;
				continue;
			}
			ee_prefabs[cur].tmpl[n] = tmpl;
			ee_prefabs[cur].src[n] = src;
			ee_prefabs[cur].rel[n] = rel;
			ee_prefabs[cur].ang[n] = [ang[0], ee_norm_yaw(ang[1]), ang[2]];
			ee_prefabs[cur].count = n + 1;
		}
	}
	fclose(fh);
	if (skipped > 0)
		ee_status(sprintf("Prefabs: skipped %i invalid/over-cap item(s) in csaddon_prefabs.txt", skipped));
};

//save the placed part of the selection as a prefab; name from the
//Prefabs-tab field (ca_search_text[5]) or auto-named
void() ee_prefab_save_selection =
{
	local int i, pi, n, notplaced;
	local vector centroid;
	local string name;
	ee_prefabs_load();
	ee_prefabs_ensure();	//load may bail on missing file before allocating readers expect
	ee_sel_reconcile();
	n = ee_sel_count_kind(1);
	notplaced = ee_sel_count - n;
	if (n <= 0)
	{
		ee_status("Prefab: select placed entities first (area/map ents cannot be prefabbed - stamp clones placed src_ids)");
		return;
	}
	if (ee_nprefabs >= EE_PREFAB_MAX)
	{
		ee_status(sprintf("Prefab: file full (%i)", (int)EE_PREFAB_MAX));
		return;
	}
	if (n > EE_PREFAB_ITEM_MAX)
	{
		ee_status(sprintf("Prefab: capped at %i items, %i selected", (int)EE_PREFAB_ITEM_MAX, n));
		return;
	}
	//centroid of the PLACED part only: area/map entries in a mixed
	//selection must not shift the prefab origin
	centroid = '0 0 0';
	{
		local int ci, cn, cpi;
		cn = 0;
		for (ci = 0; ci < ee_sel_count; ci++)
		{
			if (ee_sel_kind[ci] != 1)
				continue;
			cpi = ee_placed_index(ee_sel_id[ci]);
			if (cpi < 0)
				continue;
			centroid += ee_placed[cpi].org;
			cn++;
		}
		if (cn > 0)
			centroid = centroid * (1.0 / cn);
	}
	name = ca_search_text[5];
	if (name == "" || ee_has_badchars(name))
		name = sprintf("Prefab %i (%i ents)", (int)(ee_nprefabs + 1), n);
	i = ee_nprefabs;
	ee_prefabs[i].name = name;
	ee_prefabs[i].count = 0;
	for (pi = 0; pi < ee_sel_count; pi++)
	{
		local int idx, m;
		if (ee_sel_kind[pi] != 1)
			continue;
		idx = ee_placed_index(ee_sel_id[pi]);
		if (idx < 0)
			continue;
		m = ee_prefabs[i].count;
		ee_prefabs[i].tmpl[m] = ee_placed[idx].tmpl;
		ee_prefabs[i].src[m] = ee_placed[idx].id;
		ee_prefabs[i].rel[m] = ee_placed[idx].org - centroid;
		ee_prefabs[i].ang[m] = ee_placed[idx].ang;
		ee_prefabs[i].count = m + 1;
	}
	ee_nprefabs++;
	ee_prefab_sel = i;
	ee_prefabs_save_file();
	ee_status(sprintf("Prefab \"%s\" saved (%i placed%s) to data/data/csaddon_prefabs.txt",
		name, ee_prefabs[i].count,
		notplaced ? sprintf(", %i area/map skipped", notplaced) : ""));
};

void() ee_prefab_stamp =
{
	local string lines;
	local int i;
	local float cs, sn;
	local vector rel, org, ground, normal;
	if (ee_prefab_ghost < 0 || ee_prefab_ghost >= ee_nprefabs)
		return;
	if (!ee_prefab_ghost_valid)
	{
		ee_status("Prefab stamp: no surface under mouse");
		return;
	}
	cs = cos(ee_prefab_ghost_yaw * 3.14159265 / 180);
	sn = sin(ee_prefab_ghost_yaw * 3.14159265 / 180);
	lines = "";
	for (i = 0; i < ee_prefabs[ee_prefab_ghost].count; i++)
	{
		rel = ee_prefabs[ee_prefab_ghost].rel[i];
		org = ee_prefab_ghost_pos + [rel[0] * cs - rel[1] * sn, rel[0] * sn + rel[1] * cs, rel[2]];
		if (ee_snap_terrain)
		{
			if (ee_ground_at(org, org[2] + 256, &ground, &normal))
				org[2] = ground[2] + rel[2];	//settle on terrain, keep relative height
		}
		lines = strcat(lines, ee_batch_line(ee_prefabs[ee_prefab_ghost].tmpl[i],
			ee_prefabs[ee_prefab_ghost].src[i], org,
			[ee_prefabs[ee_prefab_ghost].ang[i][0],
			 ee_norm_yaw(ee_prefabs[ee_prefab_ghost].ang[i][1] + ee_prefab_ghost_yaw),
			 ee_prefabs[ee_prefab_ghost].ang[i][2]]));
	}
	if (lines == "")
	{
		ee_status("Prefab stamp: prefab is empty - re-save it from live entities");
		return;
	}
	if (!ee_batch_place_send(lines, 0, FALSE, TRUE,
		sprintf("Prefab \"%s\"", ee_prefabs[ee_prefab_ghost].name)))
	{
		ee_status("Prefab stamp: batch queue full - ghost kept, click again to retry");
		return;
	}
	if (!shiftdown)
		ee_prefab_ghost = -1;
};

//--- places / bookmarks -------------------------------------------------
//data/data/csaddon_bookmarks.txt:
//  bookmark "Name" "map" <x> <y> <z> <yaw>
//Presets are hardcoded from map/spawn data; a preset for another map is
//greyed (EditorTeleport cannot change maps).
struct
{
	string name;
	string map;
	vector org;
	float yaw;
} ee_place_presets[] =
{
	//world.hmp info_player_start -3321 -1460 85 yaw -30 (town spawn)
	{"Town spawn", "world", '-3321 -1460 181', -30},
	//structs.ent set_prop bsps/mill.bsp at -2142 -4028 70
	{"Mill", "world", '-2142 -4028 230', 0},
	//world.hmp mines entrance prop -2096 8145 458, exit spawn yaw 90
	{"Mines entrance", "world", '-2096 8060 570', 90},
	//mines.map info_player_start 208 3680 -24 (other map from overworld)
	{"Mines interior", "mines", '208 3680 72', 0},
};

string() ee_current_mapbase =
{
	local string m;
	m = ee_mapbase();
	if (m == "world")
		return "world";
	return m;
};

void() ee_bookmarks_save_file =
{
	local filestream fh;
	local int i;
	fh = fopen("csaddon_bookmarks.txt.tmp", FILE_WRITE);
	if (fh < 0)
	{
		ee_status("Places: cannot write data/data/csaddon_bookmarks.txt");
		return;
	}
	fputs(fh, "# CSAddon bookmarks - J cycles, Shift+J adds here\n");
	for (i = 0; i < ee_nbookmarks; i++)
	{
		fputs(fh, sprintf("bookmark \"%s\" \"%s\" %g %g %g %g\n",
			ee_escape(ee_bookmarks[i].name), ee_escape(ee_bookmarks[i].map),
			ee_bookmarks[i].org[0], ee_bookmarks[i].org[1], ee_bookmarks[i].org[2],
			ee_bookmarks[i].yaw));
	}
	fclose(fh);
	ee_copy_text_file("csaddon_bookmarks.txt.tmp", "csaddon_bookmarks.txt");
	fremove("csaddon_bookmarks.txt.tmp");
};

void() ee_bookmarks_load =
{
	local filestream fh;
	local string line;
	local int fcount;
	if (ee_bookmarks_loaded)
		return;
	if (gettime(0) < ee_bookmarks_retry_after)
		return;
	fh = fopen("csaddon_bookmarks.txt", FILE_READ);
	if (fh < 0)
	{
		ee_bookmarks_retry_after = gettime(0) + 2;
		return;
	}
	ee_bookmarks_loaded = TRUE;
	ee_nbookmarks = 0;
	while (1)
	{
		line = fgets(fh);
		if (!line)
			break;
		fcount = tokenize(line);
		if (fcount < 7)
			continue;
		if (argv(0) != "bookmark")
			continue;
		if (ee_nbookmarks >= EE_BOOKMARK_MAX)
			break;
		ee_bookmarks[ee_nbookmarks].name = argv(1);
		ee_bookmarks[ee_nbookmarks].map = argv(2);
		ee_bookmarks[ee_nbookmarks].org = [stof(argv(3)), stof(argv(4)), stof(argv(5))];
		ee_bookmarks[ee_nbookmarks].yaw = stof(argv(6));
		ee_nbookmarks++;
	}
	fclose(fh);
};

void(string name, string map, vector org, float yaw) ee_place_go =
{
	if (map != ee_current_mapbase())
	{
		ee_status(sprintf("Place \"%s\" is on map %s (you are on %s) - teleport cannot change maps",
			name, map, ee_current_mapbase()));
		return;
	}
	sendevent("EditorTeleport", "vv", org, [0, yaw, 0]);
	setviewprop(VF_ORIGIN, org);
	setviewprop(VF_ANGLES, [0, yaw, 0]);
	ee_status(sprintf("Teleporting to %s at %v yaw %g", name, org, yaw));
};

void() ee_bookmark_add_here =
{
	local vector org, ang;
	local string name;
	ee_bookmarks_load();
	if (ee_nbookmarks >= EE_BOOKMARK_MAX)
	{
		ee_status(sprintf("Places: bookmark file full (%i)", (int)EE_BOOKMARK_MAX));
		return;
	}
	org = getproperty(VF_ORIGIN);
	ang = getproperty(VF_ANGLES);
	name = ca_search_text[5];
	if (name == "" || ee_has_badchars(name))
		name = sprintf("Place %i (%g %g)", (int)(ee_nbookmarks + 1), org[0], org[1]);
	ee_bookmarks[ee_nbookmarks].name = name;
	ee_bookmarks[ee_nbookmarks].map = ee_current_mapbase();
	ee_bookmarks[ee_nbookmarks].org = org;
	ee_bookmarks[ee_nbookmarks].yaw = ang[1];
	ee_bookmark_sel = ee_nbookmarks;
	ee_nbookmarks++;
	ee_bookmarks_save_file();
	ee_status(sprintf("Bookmarked \"%s\" on %s at %v (J cycles)", name, ee_current_mapbase(), org));
};

//J: cycle presets + bookmarks that are on the current map
void() ee_place_cycle_next =
{
	local int total, i, idx;
	ee_bookmarks_load();
	total = ee_place_presets.length + ee_nbookmarks;
	for (i = 0; i < total; i++)
	{
		ee_place_cycle = (ee_place_cycle + 1) % total;
		idx = ee_place_cycle;
		if (idx < ee_place_presets.length)
		{
			if (ee_place_presets[idx].map != ee_current_mapbase())
				continue;
			ee_place_go(ee_place_presets[idx].name, ee_place_presets[idx].map,
				ee_place_presets[idx].org, ee_place_presets[idx].yaw);
			return;
		}
		idx -= ee_place_presets.length;
		if (ee_bookmarks[idx].map != ee_current_mapbase())
			continue;
		ee_place_go(ee_bookmarks[idx].name, ee_bookmarks[idx].map,
			ee_bookmarks[idx].org, ee_bookmarks[idx].yaw);
		return;
	}
	ee_status("Places: nothing bookmarked on this map (Shift+J adds one)");
};

//--- picking / box select -----------------------------------------------
//trace candidates (map + placed + area) against the mouse ray; the
//world trace caps range so nothing behind a wall can be picked
void(float additive, float toggle) ee_pick =
{
	local vector o, t;
	local entedit_t *te;
	local int e, bestkind, bestid;
	local float bestfrac, wallfrac;
	o = mousenear;
	t = mousefar;
	if (editfieldtype)
		ee_finish_edit();
	if (!ee_ensure_tempent())
		return;
	if (vlen(t - o) > 8192)
		t = o + normalize(t - o) * 8192;
	traceline(o, t, TRUE, world);
	wallfrac = trace_fraction;
	bestfrac = wallfrac;
	bestkind = 0;
	bestid = -1;
	other = tempent;
	for (e = 1; e < numents; e++)
	{
		if (!editents[e].fields)
			continue;
		tempent.solid = editents[e].isbsp ? SOLID_BSP : SOLID_BBOX;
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
			bestkind = 3;
			bestid = e;
		}
	}
	for (e = 0; e < ee_nplaced; e++)
	{
		te = ee_template_ent(ee_placed[e].tmpl);
		if (!te)
			continue;
		tempent.solid = SOLID_BBOX;
		tempent.modelindex = te->modelindex;
		tempent.alpha = te->alpha;
		tempent.scale = te->scale;
		tempent.angles = ee_placed[e].ang;
		tempent.mins = te->mins;
		tempent.maxs = te->maxs;
		setorigin(tempent, ee_placed[e].org);
		traceline(o, t, 256, tempent);
		if (trace_fraction < bestfrac)
		{
			bestfrac = trace_fraction;
			bestkind = 1;
			bestid = ee_placed[e].id;
		}
	}
	for (e = 0; e < ee_narea; e++)
	{
		te = &ee_area_ent[e];
		tempent.solid = SOLID_BBOX;
		tempent.modelindex = te->modelindex;
		tempent.alpha = te->alpha;
		tempent.scale = te->scale;
		tempent.angles = ee_area[e].ang;
		//deleted tombstones get a generous box so they stay clickable
		tempent.mins = (ee_area[e].flags & 2) ? '-24 -24 -8' : te->mins;
		tempent.maxs = (ee_area[e].flags & 2) ? '24 24 64' : te->maxs;
		setorigin(tempent, ee_area[e].org);
		traceline(o, t, 256, tempent);
		if (trace_fraction < bestfrac)
		{
			bestfrac = trace_fraction;
			bestkind = 2;
			bestid = ee_area[e].id;
		}
	}
	tempent.modelindex = 0;
	tempent.solid = SOLID_NOT;
	if (bestkind == 0)
		return;	//empty space: selection unchanged (Esc deselects)
	delete_armed_ent = -1;
	ee_placed_delete_armed = -1;
	ee_area_delete_armed = -1;
	ee_group_delete_armed_until = 0;
	ee_sel_click(bestkind, bestid, additive, toggle);
	panel_scroll = 0;
	ee_insp_scroll = 0;
	if (ee_sel_count > 1)
		ee_status(sprintf("%i selected (%i placed, %i area, %i map) - arrows/,/. group, Ctrl+D duplicate",
			ee_sel_count, ee_sel_count_kind(1), ee_sel_count_kind(2), ee_sel_count_kind(3)));
	else
		ee_status(sprintf("Selected %s", ee_sel_label(bestkind, bestid)));
};

void(vector start, vector end, float additive) ee_box_select =
{
	local float x0, x1, y0, y1;
	local int e, n, capped;
	local vector scr;
	x0 = min(start[0], end[0]);
	x1 = max(start[0], end[0]);
	y0 = min(start[1], end[1]);
	y1 = max(start[1], end[1]);
	if (!additive)
		ee_sel_clear();
	ee_sel_disarm_delete();
	n = 0;
	capped = 0;
	for (e = 0; e < ee_nplaced; e++)
	{
		scr = project(ee_placed[e].org + '0 0 24');
		if (scr[2] <= 0)
			continue;
		if (scr[0] >= x0 && scr[0] <= x1 && scr[1] >= y0 && scr[1] <= y1)
		{
			if (ee_sel_add_q(1, ee_placed[e].id, TRUE))
				n++;
			else if (ee_sel_count >= EE_SEL_MAX && !ee_sel_contains(1, ee_placed[e].id))
				capped++;
		}
	}
	for (e = 0; e < ee_narea; e++)
	{
		scr = project(ee_area[e].org + '0 0 24');
		if (scr[2] <= 0)
			continue;
		if (scr[0] >= x0 && scr[0] <= x1 && scr[1] >= y0 && scr[1] <= y1)
		{
			if (ee_sel_add_q(2, ee_area[e].id, TRUE))
				n++;
			else if (ee_sel_count >= EE_SEL_MAX && !ee_sel_contains(2, ee_area[e].id))
				capped++;
		}
	}
	for (e = 1; e < numents; e++)
	{
		if (!editents[e].fields)
			continue;
		scr = project(editents[e].org + '0 0 24');
		if (scr[2] <= 0)
			continue;
		if (scr[0] >= x0 && scr[0] <= x1 && scr[1] >= y0 && scr[1] <= y1)
		{
			if (ee_sel_add_q(3, e, TRUE))
				n++;
			else if (ee_sel_count >= EE_SEL_MAX && !ee_sel_contains(3, e))
				capped++;
		}
	}
	if (ee_sel_count > 0)
		ee_sel_sync_primary();
	ee_status(sprintf("Box select: %i added, %i selected total%s", n, ee_sel_count,
		capped ? sprintf(" (%i over the %i cap NOT selected)", capped, (int)EE_SEL_MAX) : ""));
};

void() ee_select_all =
{
	local int e, capped;
	ee_sel_clear();
	capped = 0;
	for (e = 0; e < ee_nplaced; e++)
	{
		if (!ee_sel_add_q(1, ee_placed[e].id, TRUE))
			capped++;
	}
	for (e = 0; e < ee_narea; e++)
	{
		if (!ee_sel_add_q(2, ee_area[e].id, TRUE))
			capped++;
	}
	for (e = 1; e < numents; e++)
	{
		if (editents[e].fields)
		{
			if (!ee_sel_add_q(3, e, TRUE))
				capped++;
		}
	}
	if (ee_sel_count > 0)
		ee_sel_sync_primary();
	ee_status(sprintf("Selected all: %i (%i placed, %i area, %i map)%s",
		ee_sel_count, ee_sel_count_kind(1), ee_sel_count_kind(2), ee_sel_count_kind(3),
		capped ? sprintf(" - %i over the %i cap NOT selected", capped, (int)EE_SEL_MAX) : ""));
};

//mouse-up hook, called from csaddon.qc wrap_InputEvent (IE_KEYUP)
void(vector mousepos) editor_ents_mouse_up =
{
	local float dx, dy;
	ee_mouse_held_ents = FALSE;
	if (ee_scatter_stroking)
	{
		ee_scatter_commit();
		return;
	}
	if (!ee_box_active)
		return;
	ee_box_active = FALSE;
	dx = mousepos[0] - ee_box_start[0];
	dy = mousepos[1] - ee_box_start[1];
	if (dx * dx + dy * dy > 36)
	{
		//drag ending over a panel: clamp the box to the world area
		//between the panels instead of selecting through the panel
		if (ca_panels_visible)
		{
			mousepos[0] = bound(ee_left_w(), mousepos[0], vidsize_x - ee_right_w());
		}
		ee_box_select(ee_box_start, mousepos, ee_box_shift);
	}
	else
	{
		//click released over a panel never picks through it
		if (ca_over_panel(mousepos))
			return;
		ee_pick(ee_box_shift, ee_box_ctrl);
	}
};

void() editor_ents_mouse_cancel =
{
	ee_mouse_held_ents = FALSE;
	ee_box_active = FALSE;
	ee_scatter_stroking = FALSE;
	ee_scatter_count = 0;
};

//CSQC_PLAYTEST (56): byte state, string msg, coord xyz, float yaw.
//Recorded here; the shell (csaddon.qc, included after this file) owns
//the playtest state machine and is forwarded every ack.
void(float state, string msg, vector org, float yaw) ca_playtest_ack;
void() ee_parse_playtest =
{
	ee_playtest_state = readbyte();
	if (ee_playtest_state > 1)
		ee_playtest_state = 0;	//only 0=ended/refused, 1=spawned exist
	ee_playtest_msg = readstring();
	ee_playtest_org_x = readcoord();
	ee_playtest_org_y = readcoord();
	ee_playtest_org_z = readcoord();
	ee_playtest_yaw = readfloat();
	if (ee_playtest_msg != "")
		ee_status(ee_playtest_msg);
	ca_playtest_ack(ee_playtest_state, ee_playtest_msg,
		ee_playtest_org, ee_playtest_yaw);
};

var int ee_burst_ent = -1;
static int ee_burst_gid;
static float ee_burst_until;
int(int idx) ee_burst_gid_for =
{
	if (ee_burst_ent == idx && gettime(0) <= ee_burst_until && ee_burst_gid)
	{
		ee_burst_until = gettime(0) + 0.5;
		return ee_burst_gid;
	}
	ee_burst_ent = idx;
	ee_burst_gid = ee_next_gid();
	ee_burst_until = gettime(0) + 0.5;
	return ee_burst_gid;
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
	yaw = ee_norm_yaw(ang[1] + dyaw);
	ang[1] = yaw;
	ee_set(ent, "angles", sprintf("%v", ang));
	ee_set(ent, "angle", sprintf("%g", yaw));
	editor_ents_updated(ent);
	editor_ents_edited(ent);
	ee_cur_gid = ee_burst_gid_for(selectedent);
	ee_commit(selectedent, before);
	ee_cur_gid = 0;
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
	ee_cur_gid = ee_burst_gid_for(selectedent);
	ee_commit(selectedent, before);
	ee_cur_gid = 0;
};

//pump every live queue; called from addentities (Entities mode) and
//from cl_main CSQC_UpdateView while the editor is open in ANY mode, so
//queued area/batch ops do not stall (and time out) on a tab switch
void() ee_live_pump =
{
	ee_area_pump();
	ee_batch_pump();
	ee_placeent_pump();
	ee_flush_batch_move();
	if (ee_placed_list_due > 0 && gettime(0) >= ee_placed_list_due)
		ee_placed_request();
	if (ee_area_list_due > 0 && gettime(0) >= ee_area_list_due)
		ee_area_request();
	if (ee_placed_move_due > 0 && gettime(0) >= ee_placed_move_due)
		ee_placed_send_move();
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
		if (ee_sel_contains(3, e))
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
			if (ee_sel_contains(3, e))
				addtrisoup_simple(shadername, 0x800, &editents[e].bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
		}
		else
			addtrisoup_simple(shadername, 0x800, &editents[e].bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
	}

	//--- placed markers + ghost (live placement, sv_placed.qc) ---
	if (ee_placed_map != mapname || ee_area_map != mapname)
	{
		//map changed under us (ee_check_mapchange already reloaded the
		//map list): no live state from the old map may survive
		ee_reset_live_state();
		ee_placed_map = mapname;
		ee_area_map = mapname;
		ee_placed_request();
		ee_area_request();
	}
	ee_sel_reconcile();
	ee_live_pump();
	for (e = 0; e < ee_nplaced; e++)
	{
		local entedit_t *te;
		local float sel;
		te = ee_template_ent(ee_placed[e].tmpl);
		if (!te)
			continue;
		sel = ee_sel_contains(1, ee_placed[e].id);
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
			tempent.angles = ee_placed[e].ang;
			//cyan tint distinguishes live placed ents from map-list previews
			tempent.colormod = sel ? '0.4 1 1' : '0.55 0.85 1';
			setorigin(tempent, ee_placed[e].org);
			addentity(tempent);
		}
	}
	//--- existing area markers (orange; purple read-only prop, red deleted) ---
	for (e = 0; e < ee_narea; e++)
	{
		local entedit_t *te;
		local float sel;
		te = &ee_area_ent[e];
		sel = ee_sel_contains(2, ee_area[e].id);
		if (sel)
		{
			if ((gettime(0) * 5f) & 1)
				continue;
			tempent.effects |= EF_NODEPTHTEST;
		}
		else
			tempent.effects &= ~EF_NODEPTHTEST;
		if (te->modelindex && !(ee_area[e].flags & 2))
		{
			tempent.modelindex = te->modelindex;
			tempent.alpha = 0.85;
			tempent.scale = te->scale;
			tempent.angles = ee_area[e].ang;
			if (sel)
				tempent.colormod = '0.4 1 1';
			else if (ee_area[e].flags & 1)
				tempent.colormod = '0.85 0.6 1';
			else
				tempent.colormod = '1 0.75 0.45';
			setorigin(tempent, ee_area[e].org);
			addentity(tempent);
			if (sel)
				addtrisoup_simple("entboxsel", 0x800, &te->bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
		}
		else
		{
			//deleted tombstone / model-less: bbox only (red when deleted)
			local int v;
			for (v = 0; v < 8; v++)
			{
				if (ee_area[e].flags & 2)
					te->bboxverts[v].rgba = (vec4){1, 0.25, 0.25, 0.9};
				else
					te->bboxverts[v].rgba = (vec4){1, 0.75, 0.45, 0.9};
			}
			addtrisoup_simple(sel ? "entboxsel" : "entbox", 0x800, &te->bboxverts[0], bbox_line_idxs, bbox_line_idxs.length);
		}
	}
	tempent.effects &= ~EF_NODEPTHTEST;
	//--- scatter preview markers ---
	if (ee_scatter_on)
	{
		local entedit_t *ste;
		ee_scatter_sample();
		ste = ee_scatter_tmpl >= 0 ? ee_template_ent(ee_scatter_tmpl) : 0;
		if (ste && ste->modelindex)
		{
			for (e = 0; e < ee_scatter_count; e++)
			{
				tempent.modelindex = ste->modelindex;
				tempent.alpha = 0.55;
				tempent.scale = ste->scale;
				tempent.angles = ee_scatter_ang[e];
				tempent.colormod = '0.5 1 0.5';
				setorigin(tempent, ee_scatter_org[e]);
				addentity(tempent);
			}
			//brush centre marker
			if (ee_scatter_center_valid)
			{
				tempent.alpha = 0.3;
				tempent.angles = [0, ee_ghost_yaw, 0];
				tempent.colormod = '1 1 0.4';
				setorigin(tempent, ee_scatter_center);
				addentity(tempent);
			}
		}
	}
	//--- prefab ghost group ---
	if (ee_prefab_ghost >= 0 && ee_prefab_ghost < ee_nprefabs)
	{
		local float cs, sn;
		local vector rel, org;
		ee_prefab_ghost_valid = ee_trace_place(mousenear, mousefar, 0, &ee_prefab_ghost_pos);
		cs = cos(ee_prefab_ghost_yaw * 3.14159265 / 180);
		sn = sin(ee_prefab_ghost_yaw * 3.14159265 / 180);
		for (e = 0; e < ee_prefabs[ee_prefab_ghost].count; e++)
		{
			local entedit_t *pte;
			pte = ee_template_ent(ee_prefabs[ee_prefab_ghost].tmpl[e]);
			if (!pte || !pte->modelindex)
				continue;
			rel = ee_prefabs[ee_prefab_ghost].rel[e];
			org = ee_prefab_ghost_pos + [rel[0] * cs - rel[1] * sn, rel[0] * sn + rel[1] * cs, rel[2]];
			tempent.modelindex = pte->modelindex;
			tempent.alpha = 0.5;
			tempent.scale = pte->scale;
			tempent.angles = [ee_prefabs[ee_prefab_ghost].ang[e][0],
				ee_prefabs[ee_prefab_ghost].ang[e][1] + ee_prefab_ghost_yaw,
				ee_prefabs[ee_prefab_ghost].ang[e][2]];
			tempent.colormod = ee_prefab_ghost_valid ? '0.5 1 0.5' : '1 0.3 0.3';
			setorigin(tempent, org);
			addentity(tempent);
		}
	}
	if (ee_ghost_tmpl >= 0 && !ee_scatter_on)
	{
		local entedit_t *te;
		te = ee_template_ent(ee_ghost_tmpl);
		ee_ghost_valid = ee_trace_place(mousenear, mousefar, te, &ee_ghost_pos);
		ee_ghost_ang = ee_align_ang(ee_ghost_yaw, ee_last_trace_normal);
		if (te)
		{
			if (te->modelindex)
			{
				tempent.modelindex = te->modelindex;
				tempent.alpha = 0.5;
				tempent.scale = te->scale;
				tempent.angles = ee_ghost_ang;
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
	if (editfieldtype == 4)
		return ee_commit_area_value();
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
	if (editfieldtype == 3 || editfieldtype == 4)
	{
		ee_clear_edit(); //placed/area value edit: nothing was sent yet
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

//Ctrl+Z routing: whichever domain was edited last undoes first
void() ee_undo_route =
{
	local int map_gid, live_gid, map_seq, live_seq;
	map_gid = 0;
	live_gid = 0;
	if (ee_undo_count > 0)
		map_gid = ee_undo_stack[ee_undo_count - 1].gid;
	if (ee_pundo_count > 0)
		live_gid = ee_pundo[ee_pundo_count - 1].gid;
	//one group op spanning map+live (group move/delete/clone) undoes
	//as ONE Ctrl+Z, both domains, never half now and half later
	if (map_gid && map_gid == live_gid)
	{
		ee_live_undo();
		ee_undo();
		return;
	}
	//otherwise whichever op was initiated last (seq is stamped at
	//send/enqueue time for async acks, not ack-arrival time)
	map_seq = 0;
	live_seq = 0;
	if (ee_undo_count > 0)
		map_seq = ee_undo_stack[ee_undo_count - 1].seq;
	if (ee_pundo_count > 0)
		live_seq = ee_pundo[ee_pundo_count - 1].seq;
	if (live_seq > map_seq)
	{
		ee_live_undo();
		return;
	}
	if (ee_undo_count > 0)
	{
		ee_undo();
		return;
	}
	if (ee_pundo_count > 0)
	{
		ee_live_undo();
		return;
	}
	ee_status("Nothing to undo");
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

	//Esc cancels an in-progress box drag before anything else, so the
	//mouse-up after it cannot select what Esc just cancelled
	if (key == K_ESCAPE && ee_box_active)
	{
		ee_box_active = FALSE;
		ee_mouse_held_ents = FALSE;
		ee_status("Box select cancelled");
		return TRUE;
	}
	//any key other than the confirming Backspace/Del disarms a pending
	//delete (map, placed and group arms alike); Esc then only disarms
	if (key != K_BACKSPACE && key != K_DEL)
	{
		if (ee_placed_delete_armed >= 0 && key != K_ESCAPE)
			ee_placed_delete_armed = -1;
		if (ee_group_delete_armed_until > 0 && key != K_ESCAPE)
		{
			ee_group_delete_armed_until = 0;
			ee_group_delete_sig = 0;
		}
	}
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

	//--- prefab stamp ghost input ---
	if (ee_prefab_ghost >= 0)
	{
		if (key == K_MOUSE2)
			return FALSE;
		if (key == K_ESCAPE)
		{
			ee_prefab_ghost = -1;
			ee_status("Prefab stamp cancelled");
			return TRUE;
		}
		if (key == K_MOUSE1)
		{
			if (!ca_over_panel(mousepos))
				ee_prefab_stamp();
			return TRUE;
		}
		if (unic == ',')
		{
			ee_prefab_ghost_yaw = ee_norm_yaw(ee_prefab_ghost_yaw - 15);
			return TRUE;
		}
		if (unic == '.')
		{
			ee_prefab_ghost_yaw = ee_norm_yaw(ee_prefab_ghost_yaw + 15);
			return TRUE;
		}
		if (unic == 'n' || unic == 'N')
		{
			ee_snap_terrain = !ee_snap_terrain;
			ee_status(sprintf("Snap terrain %s (prefab items settle individually)", ee_snap_terrain ? "ON" : "OFF"));
			return TRUE;
		}
		return TRUE;
	}

	//--- ghost live placement / scatter brush input ---
	if (ee_ghost_tmpl >= 0)
	{
		if (key == K_MOUSE2)
			return FALSE;	//RMB mouse-look still works while placing
		if (key == K_ESCAPE || unic == 'p' || unic == 'P')
		{
			ee_ghost_tmpl = -1;
			ee_scatter_on = FALSE;
			ee_scatter_stroking = FALSE;
			ee_scatter_count = 0;
			ee_status("Placement cancelled");
			return TRUE;
		}
		if (unic == 'b' || unic == 'B')
		{
			ee_scatter_toggle();
			return TRUE;
		}
		if (key == K_MOUSE1)
		{
			if (!ca_over_panel(mousepos))
			{
				if (ee_scatter_on)
				{
					ee_mouse_held_ents = TRUE;
					ee_scatter_stroking = TRUE;
					ee_scatter_count = 0;
					ee_scatter_sample();
				}
				else
					ee_ghost_place();
			}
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

	//--- mouse select: deferred to mouse-up (editor_ents_mouse_up) so a
	//drag becomes a box select; Shift additive, Ctrl toggle. Panel
	//clicks never reach here (wrap_InputEvent swallows them). ---
	if (key == K_MOUSE1)
	{
		if (ca_over_panel(mousepos))
			return TRUE;
		if (editfieldtype)
			ee_finish_edit();
		ee_mouse_held_ents = TRUE;
		ee_box_active = TRUE;
		ee_box_start = mousepos;
		ee_box_shift = shiftdown;
		ee_box_ctrl = ctrldown;
		return TRUE;
	}

	//--- text editing (buffered: editbuf only, commit on Enter) ---
	if (editfieldtype)
	{
		if (editfieldtype != 3 && editfieldtype != 4)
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
				if (editfieldtype == 3 || editfieldtype == 4)
				{
					//placed/area keys cannot be deleted live; empty
					//commits are refused server-side for string keys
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
			else if (editfieldtype == 4)
				ee_commit_area_value();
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
					if (strlen(editbuf) >= 64)
					{
						ee_status("Key name capped at 64 chars");
						return TRUE;
					}
				}
				else if (strlen(editbuf) >= 512)
				{
					ee_status("Value capped at 512 chars (placed/area live values: 96)");
					return TRUE;
				}
				editbuf = strcat(substring(editbuf, 0, editcursor), chr2str(unic), substring(editbuf, editcursor, -1));
				editcursor++;
			}
			return TRUE;
		}
		return FALSE;
	}

	//--- global live-entity commands + group/area ops ---
	ee_sel_reconcile();
	if (ctrldown)
	{
		if (unic == 'z' || unic == 'Z' || key == 'z' || unic == 26)
		{
			if (shiftdown)
				ee_redo();
			else
				ee_undo_route();
			return TRUE;
		}
		if (unic == 'y' || unic == 'Y' || key == 'y' || unic == 25)
		{
			ee_redo();
			return TRUE;
		}
		if (unic == 'd' || unic == 'D' || key == 'd' || unic == 4)
		{
			local float off;
			off = grid_size < 32 ? 32 : grid_size;
			ee_duplicate([off, off, 0], "Duplicate");
			return TRUE;
		}
		if (unic == 'a' || unic == 'A' || key == 'a' || unic == 1)
		{
			ee_select_all();
			return TRUE;
		}
	}
	if (unic == 'b' || unic == 'B')
	{
		ee_scatter_toggle();
		return TRUE;
	}
	if (unic == 'J')
	{
		ee_bookmark_add_here();
		return TRUE;
	}
	if (unic == 'j')
	{
		ee_place_cycle_next();
		return TRUE;
	}
	if (unic == 'N')
	{
		ee_snap_selection(TRUE);
		return TRUE;
	}
	if (unic == 'n')
	{
		ee_snap_selection(FALSE);
		return TRUE;
	}
	//group (multi) or single area entity: unified ops. Single placed /
	//single map fall through to their legacy handlers below.
	if (ee_sel_count > 1 || (ee_sel_count == 1 && ee_sel_kind[0] == 2))
	{
		step = grid_size;
		if (shiftdown)
			step *= 4;
		if (key == K_ESCAPE)
		{
			if (gettime(0) <= ee_group_delete_armed_until || gettime(0) <= ee_area_delete_until)
			{
				ee_group_delete_armed_until = 0;
				ee_area_delete_armed = -1;
				ee_status("Delete disarmed");
				return TRUE;
			}
			ee_sel_clear();
			ee_placed_sel = -1;
			ee_area_sel = -1;
			selectedent = -1;
			return TRUE;
		}
		if (unic == ',')
		{
			ee_group_transform('0 0 0', -15, FALSE);
			return TRUE;
		}
		if (unic == '.')
		{
			ee_group_transform('0 0 0', 15, FALSE);
			return TRUE;
		}
		if (key == K_LEFTARROW) { ee_group_transform([-step, 0, 0], 0, FALSE); return TRUE; }
		if (key == K_RIGHTARROW) { ee_group_transform([step, 0, 0], 0, FALSE); return TRUE; }
		if (key == K_UPARROW) { ee_group_transform([0, step, 0], 0, FALSE); return TRUE; }
		if (key == K_DOWNARROW) { ee_group_transform([0, -step, 0], 0, FALSE); return TRUE; }
		if (key == K_PGUP || key == K_PGDN)
		{
			if (!ca_over_panel(mousepos))
			{
				ee_group_transform([0, 0, key == K_PGUP ? step : -step], 0, FALSE);
				return TRUE;
			}
		}
		if (key == K_BACKSPACE || key == K_DEL)
		{
			//single deleted area ent: Backspace undeletes it
			if (ee_sel_count == 1 && ee_sel_kind[0] == 2)
			{
				local int ai;
				ai = ee_area_index(ee_sel_id[0]);
				if (ai >= 0 && (ee_area[ai].flags & 2))
				{
					ee_area_enqueue(4, ee_area[ai].id, '0 0 0', 0, "", "", 0, FALSE);
					ee_status(sprintf("Undeleting area #%i %s...", ee_area[ai].id, ee_area[ai].classname));
					return TRUE;
				}
				if (ai >= 0 && (ee_area[ai].flags & 1))
				{
					ee_status("Read-only: set_prop cannot be deleted live (hand-edit the .ent)");
					return TRUE;
				}
			}
			if (gettime(0) <= ee_group_delete_armed_until && ee_group_delete_sig == ee_sel_sig())
			{
				ee_group_delete_armed_until = 0;
				ee_group_delete_sig = 0;
				ee_group_delete();
				return TRUE;
			}
			ee_group_delete_armed_until = gettime(0) + 3;
			ee_group_delete_sig = ee_sel_sig();
			ee_status(sprintf("Press Backspace again to delete %i selected (read-only/deleted area skipped)", ee_sel_count));
			return TRUE;
		}
		if (unic == 'm' || unic == 'M')
		{
			if (!ee_trace_place(o, t, 0, &pos))
			{
				ee_status("Move group: no surface under mouse");
				return TRUE;
			}
			ee_group_transform(pos - ee_sel_centroid(), 0, TRUE);
			return TRUE;
		}
		if (unic == 'i' || unic == 'I')
		{
			if (!ee_trace_place(o, t, 0, &pos))
			{
				ee_status("Clone group: no surface under mouse");
				return TRUE;
			}
			ee_duplicate(pos - ee_sel_centroid(), "Clone to mouse");
			return TRUE;
		}
		if (unic == 'u')
		{
			ee_undo_route();
			return TRUE;
		}
		//other keys (P palette, X export, G snap) fall through
	}
	//single placed clone-to-mouse via batch (keys preserved by src_id)
	if (ee_placed_sel >= 0 && (unic == 'i' || unic == 'I'))
	{
		if (!ee_trace_place(o, t, 0, &pos))
		{
			ee_status("Clone placed: no surface under mouse");
			return TRUE;
		}
		pi = ee_placed_index(ee_placed_sel);
		if (pi >= 0)
			ee_duplicate(pos - ee_placed[pi].org, "Clone to mouse");
		return TRUE;
	}

	//--- placed entity ops (selection is a live placed entity, not map list) ---
	if (ee_placed_sel >= 0)
	{
		if (unic == 'u')
		{
			ee_undo_route();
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
					if (!ee_place_flood_open())
					{
						ee_status("Placement flood window - Backspace again in a moment");
						return TRUE;
					}
					ee_pundo_push(2, ee_placed[pi].id, ee_placed[pi].tmpl, ee_placed[pi].org, ee_placed[pi].yaw);
					ee_pundo[ee_pundo_count - 1].ang = ee_placed[pi].ang;
					ee_place_flood_stamp();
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
			ee_pundo[ee_pundo_count - 1].ang = ee_placed[pi].ang;
			ee_placed[pi].org = pos;
			ee_placed_send_move();
			return TRUE;
		}
		//other keys (P palette, X export, G snap) fall through to map handling
	}

	//--- command keys (not editing) ---
	if (unic == 'u')
	{
		ee_undo_route();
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
		if (ee_sel_count > 0 || selectedent >= 0 || ee_area_sel >= 0)
		{
			ee_sel_clear();
			selectedent = -1;
			ee_placed_sel = -1;
			ee_area_sel = -1;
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
		ee_area_request();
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
			ee_sel_set_single(3, idx);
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
	if (gettime(0) <= ee_group_delete_armed_until)
		return sprintf("Press Backspace again to delete %i selected", ee_sel_count);
	if (ee_scatter_stroking)
		return sprintf("Scatter: %i markers painted - release to commit one batch", ee_scatter_count);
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
	if (gettime(0) <= ee_group_delete_armed_until)
		return 2;
	if (ee_bottom_status() != "")
		return 1;
	return 0;
};
string() ee_bottom_hint =
{
	if (ca_search_focus >= 0)
		return "Search/name: type, Esc/Enter done";
	if (ee_prefab_ghost >= 0 && ee_prefab_ghost < ee_nprefabs)
		return sprintf("Stamping prefab \"%s\" (%i): click stamp, Shift+click repeat, ,/. rotate, Esc cancel",
			ee_prefabs[ee_prefab_ghost].name, ee_prefabs[ee_prefab_ghost].count);
	if (ee_scatter_on && ee_scatter_tmpl >= 0)
		return sprintf("Scatter %s: hold LMB paint (%i), release commits, sliders in inspector, B/Esc exits",
			ee_templates[ee_scatter_tmpl].label, ee_scatter_count);
	if (ee_ghost_tmpl >= 0)
		return sprintf("Placing %s (yaw %g): click place, Shift+click stamp, ,/. rotate, B scatter, Esc cancel",
			ee_templates[ee_ghost_tmpl].label, ee_ghost_yaw);
	if (editfieldtype == 1)
		return "Editing key name: Enter edits its value, Esc cancels (nothing sent yet)";
	if (editfieldtype == 3)
		return sprintf("Editing placed %s: Enter commits (respawns + saves), Esc cancels", editkey);
	if (editfieldtype == 4)
		return sprintf("Editing area %s: Enter commits to shadow .ent (respawns), Esc cancels", editkey);
	if (editfieldtype == 2)
		return sprintf("Editing %s: Enter commits once, Esc cancels, Backspace on empty deletes key", editkey);
	if (palette_open)
		return "Palette hotkeys live: 1-9/0 pick, Esc/P close - or click a template";
	if (ee_sel_count > 1)
		return sprintf("%i selected: arrows nudge, ,/. rotate about centroid, M move, I/Ctrl+D duplicate, N snap, Del x2", ee_sel_count);
	if (ee_area_sel >= 0)
		return "Area: click a value to edit, arrows nudge, ,/. yaw, M move, N snap, Backspace x2 delete/undelete";
	if (ee_placed_sel >= 0)
		return "Placed: click a value to edit, arrows nudge, ,/. rotate, M move, I clone, Ctrl+D duplicate, B scatter";
	if (ee_valid(selectedent))
		return "M move  I clone  ,/. rotate  arrows nudge  PgUp/Dn Z  G snap  Backspace x2 delete  X export";
	return "Click/drag-box select (Shift add, Ctrl toggle) - P palette - Ctrl+A all - J places - ? shortcuts";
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
static int ee_pal_order[] = {0, 1, 2, 3, 21, 6, 4, 5, 20, 10, 11, 12, 13, 7, 8, 9, 14, 15, 22, 23, 24, 25, 26, 27, 28, 29, 16, 17, 18, 19, 30, 31};
static string ee_pal_groups[] = {"NPCs", "Monsters", "Nature", "Props", "Lights / FX", "Teleporters"};
static int ee_pal_group_first[] = {0, 6, 9, 13, 26, 30};
static int ee_pal_group_count[] = {6, 3, 4, 13, 4, 2};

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

//entity list rows: map ents (>=0), live placed (-1-e), area (-100000-e)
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
	for (e = 0; e < ee_narea; e++)
	{
		if (ee_list_count >= EE_LIST_MAX)
			break;
		if (!ee_match(ee_area[e].classname, ca_search_text[1]))
		{
			if (!ee_match(ee_keys_get(ee_area[e].keys, "netname"), ca_search_text[1]))
			{
				if (!ee_match(ee_keys_get(ee_area[e].keys, "displayname"), ca_search_text[1]))
					continue;
			}
		}
		ee_list_idx[ee_list_count] = -100000 - e;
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
	content_h = ee_list_count * rowh;
	ca_list_begin("ee_entlist", pos, size, content_h, ee_list_scroll);
	y = pos_y - ee_list_scroll;
	for (i = 0; i < ee_list_count; i++)
	{
		e = ee_list_idx[i];
		if (y >= pos_y && y + rowh <= pos_y + size_y)
		{
			local int kind, id;
			if (e >= 0)
			{
				kind = 3;
				id = e;
				classn = ee_get(&editents[e], "classname");
				label = sprintf("%i  %s (map)", (int)e, classn);
				if (ee_get(&editents[e], "netname") != "")
					label = strcat(label, "  ", ee_get(&editents[e], "netname"));
				else if (ee_get(&editents[e], "displayname") != "")
					label = strcat(label, "  ", ee_get(&editents[e], "displayname"));
			}
			else if (e <= -100000)
			{
				local int ai;
				ai = -100000 - e;
				kind = 2;
				id = ee_area[ai].id;
				label = sprintf("#%i  %s (%s)%s%s", ee_area[ai].id, ee_area[ai].classname,
					(ee_area[ai].file_id >= 0 && ee_area[ai].file_id < ee_area_nfiles) ? ee_area_file[ee_area[ai].file_id] : "?",
					(ee_area[ai].flags & 1) ? " [read-only]" : "",
					(ee_area[ai].flags & 2) ? " [deleted]" : "");
				if (ee_keys_get(ee_area[ai].keys, "netname") != "")
					label = strcat(label, "  ", ee_keys_get(ee_area[ai].keys, "netname"));
				else if (ee_keys_get(ee_area[ai].keys, "displayname") != "")
					label = strcat(label, "  ", ee_keys_get(ee_area[ai].keys, "displayname"));
			}
			else
			{
				local int pi;
				pi = -1 - e;
				kind = 1;
				id = ee_placed[pi].id;
				label = sprintf("#%i  %s (placed)", ee_placed[pi].id,
					ee_templates[ee_placed[pi].tmpl].label);
			}
			if (ca_row([pos_x + 4 * ca_scale_f, y, 0],
				[size_x - 20 * ca_scale_f, rowh, 0], label,
				ee_sel_contains(kind, id)))
			{
				if (editfieldtype)
					ee_finish_edit();
				ca_search_focus = -1;
				ee_sel_click(kind, id, shiftdown, ctrldown);
				delete_armed_ent = -1;
				ee_placed_delete_armed = -1;
				ee_area_delete_armed = -1;
				ee_insp_scroll = 0;
				ee_status(sprintf("Selected %s%s", ee_sel_label(kind, id),
					ee_sel_count > 1 ? sprintf(" (%i total)", ee_sel_count) : ""));
			}
			if (ca_hovered([pos_x + 4 * ca_scale_f, y, 0], [size_x - 20 * ca_scale_f, rowh, 0]))
				ca_tooltip("Click select - Shift add - Ctrl toggle");
		}
		y += rowh;
	}
	if (ee_list_count == 0)
		ca_text([pos_x + 8 * ca_scale_f, pos_y + 4 * ca_scale_f, 0], rowh,
			"No entities match the filter", CA_TEXT_2);
	ca_list_end(pos, size, content_h, ee_list_scroll);
};

void(vector pos, vector size) ee_draw_prefabs =
{
	local float y, rowh, btnh, i, content_h, bw, gap;
	rowh = ca_row_h();
	btnh = ca_btn_h();
	gap = 4 * ca_scale_f;
	ee_prefabs_load();
	y = pos_y;
	ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
		"Placed-only groups (stamp clones src keys)", CA_TEXT_2);
	y += rowh;
	ca_search_field(5, [pos_x + 8 * ca_scale_f, y, 0],
		[size_x - 16 * ca_scale_f, btnh, 0], "Prefab name (blank = auto)...");
	y += btnh + gap;
	bw = (size_x - 16 * ca_scale_f - gap) * 0.5;
	if (ca_button([pos_x + 8 * ca_scale_f, y, 0], [bw, btnh, 0],
		"Save selection", FALSE, FALSE))
		ee_prefab_save_selection();
	if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [bw, btnh, 0]))
		ca_tooltip("Save selected PLACED ents as a prefab (area/map skipped, explained)");
	if (ca_button([pos_x + 8 * ca_scale_f + bw + gap, y, 0], [bw, btnh, 0],
		"Rename", FALSE, FALSE))
	{
		if (ee_prefab_sel >= 0 && ee_prefab_sel < ee_nprefabs && ca_search_text[5] != "" && !ee_has_badchars(ca_search_text[5]))
		{
			ee_prefabs[ee_prefab_sel].name = ca_search_text[5];
			ee_prefabs_save_file();
			ee_status(sprintf("Prefab renamed to \"%s\"", ca_search_text[5]));
		}
		else
			ee_status("Rename: select a prefab and type a name first");
	}
	y += btnh + gap;
	bw = (size_x - 16 * ca_scale_f - gap) * 0.5;
	if (ca_button([pos_x + 8 * ca_scale_f, y, 0], [bw, btnh, 0],
		"Stamp ghost", ee_prefab_ghost >= 0, FALSE))
	{
		if (ee_prefab_sel >= 0 && ee_prefab_sel < ee_nprefabs)
		{
			if (!ee_client_overworld())
				ee_status("Prefab stamp: overworld only");
			else
			{
				ee_prefab_ghost = ee_prefab_sel;
				ee_prefab_ghost_yaw = 0;
				ee_ghost_tmpl = -1;
				ee_scatter_on = FALSE;
				ee_status(sprintf("Stamping \"%s\": click place, Shift+click repeat, ,/. rotate, Esc cancel",
					ee_prefabs[ee_prefab_sel].name));
			}
		}
		else
			ee_status("Stamp: select a prefab first");
	}
	if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [bw, btnh, 0]))
		ca_tooltip("Ghost-place the whole group; each item clones its source placed ent");
	if (ca_button([pos_x + 8 * ca_scale_f + bw + gap, y, 0], [bw, btnh, 0],
		(ee_prefab_delete_armed == ee_prefab_sel && gettime(0) <= ee_prefab_delete_until) ? "Confirm delete?" : "Delete prefab", FALSE, TRUE))
	{
		if (ee_prefab_sel >= 0 && ee_prefab_sel < ee_nprefabs)
		{
			local int j;
			if (ee_prefab_delete_armed != ee_prefab_sel || gettime(0) > ee_prefab_delete_until)
			{
				ee_prefab_delete_armed = ee_prefab_sel;
				ee_prefab_delete_until = gettime(0) + 3;
				ee_status(sprintf("Click Delete prefab again to delete \"%s\"", ee_prefabs[ee_prefab_sel].name));
			}
			else
			{
			ee_prefab_delete_armed = -1;
			ee_status(sprintf("Prefab \"%s\" deleted", ee_prefabs[ee_prefab_sel].name));
			for (j = ee_prefab_sel + 1; j < ee_nprefabs; j++)
				ee_prefabs[j - 1] = ee_prefabs[j];
			ee_nprefabs--;
			ee_prefab_sel = -1;
			ee_prefab_ghost = -1;
			ee_prefabs_save_file();
			}
		}
	}
	y += btnh + gap;
	ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
		"data/data/csaddon_prefabs.txt", CA_TEXT_2);
	y += rowh;
	content_h = ee_nprefabs * rowh;
	ca_list_begin("ee_prefabs", [pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0],
		content_h, ee_prefab_scroll);
	for (i = 0; i < ee_nprefabs; i++)
	{
		local float ry;
		ry = y + i * rowh - ee_prefab_scroll;
		if (ry < y || ry + rowh > pos_y + size_y)
			continue;
		if (ca_row([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0],
			sprintf("%s  (%i ents)", ee_prefabs[i].name, ee_prefabs[i].count),
			i == ee_prefab_sel))
		{
			ee_prefab_sel = i;
			ca_search_text[5] = ee_prefabs[i].name;
			ca_search_cursor[5] = strlen(ca_search_text[5]);
		}
	}
	if (ee_nprefabs == 0)
		ca_text([pos_x + 8 * ca_scale_f, y + 4 * ca_scale_f, 0], rowh,
			"No prefabs yet - select placed ents, Save selection", CA_TEXT_2);
	ca_list_end([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0],
		content_h, ee_prefab_scroll);
};

void(vector pos, vector size) ee_draw_places =
{
	local float y, rowh, btnh, i, content_h, bw, gap, total;
	rowh = ca_row_h();
	btnh = ca_btn_h();
	gap = 4 * ca_scale_f;
	ee_bookmarks_load();
	y = pos_y;
	ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
		"J cycles this map - Shift+J bookmarks here", CA_TEXT_2);
	y += rowh;
	ca_search_field(5, [pos_x + 8 * ca_scale_f, y, 0],
		[size_x - 16 * ca_scale_f, btnh, 0], "Bookmark name (blank = auto)...");
	y += btnh + gap;
	bw = (size_x - 16 * ca_scale_f - gap * 2) / 3;
	if (ca_button([pos_x + 8 * ca_scale_f, y, 0], [bw, btnh, 0], "Add here", FALSE, FALSE))
		ee_bookmark_add_here();
	if (ca_button([pos_x + 8 * ca_scale_f + bw + gap, y, 0], [bw, btnh, 0], "Rename", FALSE, FALSE))
	{
		if (ee_bookmark_sel >= 0 && ee_bookmark_sel < ee_nbookmarks && ca_search_text[5] != "" && !ee_has_badchars(ca_search_text[5]))
		{
			ee_bookmarks[ee_bookmark_sel].name = ca_search_text[5];
			ee_bookmarks_save_file();
			ee_status(sprintf("Bookmark renamed to \"%s\"", ca_search_text[5]));
		}
		else
			ee_status("Rename: select a bookmark and type a name first");
	}
	if (ca_button([pos_x + 8 * ca_scale_f + (bw + gap) * 2, y, 0], [bw, btnh, 0],
		(ee_bookmark_delete_armed == ee_bookmark_sel && gettime(0) <= ee_bookmark_delete_until) ? "Confirm?" : "Delete", FALSE, TRUE))
	{
		if (ee_bookmark_sel >= 0 && ee_bookmark_sel < ee_nbookmarks)
		{
			local int j;
			if (ee_bookmark_delete_armed != ee_bookmark_sel || gettime(0) > ee_bookmark_delete_until)
			{
				ee_bookmark_delete_armed = ee_bookmark_sel;
				ee_bookmark_delete_until = gettime(0) + 3;
				ee_status(sprintf("Click Delete again to delete bookmark \"%s\"", ee_bookmarks[ee_bookmark_sel].name));
			}
			else
			{
			ee_bookmark_delete_armed = -1;
			ee_status(sprintf("Bookmark \"%s\" deleted", ee_bookmarks[ee_bookmark_sel].name));
			for (j = ee_bookmark_sel + 1; j < ee_nbookmarks; j++)
				ee_bookmarks[j - 1] = ee_bookmarks[j];
			ee_nbookmarks--;
			ee_bookmark_sel = -1;
			ee_bookmarks_save_file();
			}
		}
	}
	y += btnh + gap;
	ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
		"Presets + data/data/csaddon_bookmarks.txt", CA_TEXT_2);
	y += rowh;
	total = ee_place_presets.length + ee_nbookmarks;
	content_h = total * rowh;
	ca_list_begin("ee_places", [pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0],
		content_h, ee_places_scroll);
	for (i = 0; i < total; i++)
	{
		local float ry, other_map;
		local string label;
		ry = y + i * rowh - ee_places_scroll;
		if (ry < y || ry + rowh > pos_y + size_y)
			continue;
		if (i < ee_place_presets.length)
		{
			other_map = ee_place_presets[i].map != ee_current_mapbase();
			label = sprintf("%s  [preset, %s]%s", ee_place_presets[i].name,
				ee_place_presets[i].map, other_map ? " (other map)" : "");
			if (other_map)
			{
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(label, size_x - 28 * ca_scale_f), CA_TEXT_2);
				if (ca_consume_click([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0]))
					ee_place_go(ee_place_presets[i].name, ee_place_presets[i].map,
						ee_place_presets[i].org, ee_place_presets[i].yaw);
			}
			else if (ca_row([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0], label, FALSE))
				ee_place_go(ee_place_presets[i].name, ee_place_presets[i].map,
					ee_place_presets[i].org, ee_place_presets[i].yaw);
			if (ca_hovered([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0]))
				ca_tooltip(other_map ? "Other map - teleport cannot change maps" : "Click to teleport (EditorTeleport)");
		}
		else
		{
			local int bi;
			bi = i - ee_place_presets.length;
			other_map = ee_bookmarks[bi].map != ee_current_mapbase();
			label = sprintf("%s  [%s]%s", ee_bookmarks[bi].name, ee_bookmarks[bi].map,
				other_map ? " (other map)" : "");
			if (other_map)
			{
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(label, size_x - 28 * ca_scale_f), CA_TEXT_2);
				if (ca_consume_click([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0]))
				{
					ee_bookmark_sel = bi;
					ca_search_text[5] = ee_bookmarks[bi].name;
					ee_place_go(ee_bookmarks[bi].name, ee_bookmarks[bi].map,
						ee_bookmarks[bi].org, ee_bookmarks[bi].yaw);
				}
			}
			else if (ca_row([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0],
				label, bi == ee_bookmark_sel))
			{
				ee_bookmark_sel = bi;
				ca_search_text[5] = ee_bookmarks[bi].name;
				ca_search_cursor[5] = strlen(ca_search_text[5]);
				ee_place_go(ee_bookmarks[bi].name, ee_bookmarks[bi].map,
					ee_bookmarks[bi].org, ee_bookmarks[bi].yaw);
			}
			if (ca_hovered([pos_x + 4 * ca_scale_f, ry, 0], [size_x - 20 * ca_scale_f, rowh, 0]))
				ca_tooltip(other_map ? "Other map - click selects for rename/delete" : "Click to teleport (EditorTeleport)");
		}
	}
	ca_list_end([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0],
		content_h, ee_places_scroll);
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
	tabw = size_x * 0.25;
	if (ca_tab(pos, [tabw, ca_tab_h(), 0], "Palette", ee_left_tab == 0))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 0;
	}
	if (ca_tab(pos + [tabw, 0, 0], [tabw, ca_tab_h(), 0],
		sprintf("Ents (%i)", (int)(ee_narea + ee_nplaced + (numents > 0 ? numents - 1 : 0))), ee_left_tab == 1))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 1;
		ee_placed_request();
		ee_area_request();
	}
	if (ca_tab(pos + [tabw * 2, 0, 0], [tabw, ca_tab_h(), 0], "Prefabs", ee_left_tab == 2))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 2;
	}
	if (ca_tab(pos + [tabw * 3, 0, 0], [tabw, ca_tab_h(), 0], "Places", ee_left_tab == 3))
	{
		if (editfieldtype)
			ee_finish_edit();
		ee_left_tab = 3;
	}
	y = pos_y + ca_tab_h() + 6 * ca_scale_f;
	if (ee_left_tab == 0)
	{
		ca_search_field(0, [pos_x + 8 * ca_scale_f, y, 0],
			[size_x - 16 * ca_scale_f, ca_btn_h(), 0], "Search templates...");
		y += ca_btn_h() + 6 * ca_scale_f;
		ee_draw_palette([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
	}
	else if (ee_left_tab == 1)
	{
		ca_search_field(1, [pos_x + 8 * ca_scale_f, y, 0],
			[size_x - 16 * ca_scale_f, ca_btn_h(), 0], "Filter classname / name...");
		y += ca_btn_h() + 4 * ca_scale_f;
		//shadow-path status: area edits land in data/data shadows, commit those
		ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
			ca_clip(sprintf("%i area (rev %g) + %i placed - edits save to data/data/ shadows",
				ee_narea, ee_area_rev, ee_nplaced), size_x - 16 * ca_scale_f), CA_TEXT_2);
		y += ca_row_h();
		if (ca_button([pos_x + 8 * ca_scale_f, y, 0],
			[size_x - 16 * ca_scale_f, ca_btn_h(), 0], "Refresh placed + area lists", FALSE, FALSE))
		{
			ee_placed_request();
			ee_area_request();
		}
		if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [size_x - 16 * ca_scale_f, ca_btn_h(), 0]))
			ca_tooltip("Re-request PlaceList + AreaList from the server");
		y += ca_btn_h() + 4 * ca_scale_f;
		ee_draw_entlist([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
	}
	else if (ee_left_tab == 2)
		ee_draw_prefabs([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
	else
		ee_draw_places([pos_x, y, 0], [size_x, pos_y + size_y - y - 4 * ca_scale_f, 0]);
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
	"speed", "turn_speed", "respawn_finished", "dodge_chance", "dodge_style", "sight_range",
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
	ee_sel_reconcile();
	if (ee_sel_count > 1 || (ee_sel_count == 1 && ee_sel_kind[0] == 2))
	{
		if (ee_sel_count == 1 && ee_sel_kind[0] == 2)
		{
			local int ai;
			ai = ee_area_index(ee_sel_id[0]);
			if (ai >= 0 && (ee_area[ai].flags & 2))
			{
				ee_area_enqueue(4, ee_area[ai].id, '0 0 0', 0, "", "", 0, FALSE);
				ee_status(sprintf("Undeleting area #%i %s...", ee_area[ai].id, ee_area[ai].classname));
				return;
			}
			if (ai >= 0 && (ee_area[ai].flags & 1))
			{
				ee_status("Read-only: set_prop cannot be deleted live (hand-edit the .ent)");
				return;
			}
		}
		if (gettime(0) <= ee_group_delete_armed_until && ee_group_delete_sig == ee_sel_sig())
		{
			ee_group_delete_armed_until = 0;
			ee_group_delete_sig = 0;
			ee_group_delete();
			return;
		}
		ee_group_delete_armed_until = gettime(0) + 3;
		ee_group_delete_sig = ee_sel_sig();
		ee_status(sprintf("Click Delete again to delete %i selected", ee_sel_count));
		return;
	}
	if (ee_placed_sel >= 0)
	{
		pi = ee_placed_index(ee_placed_sel);
		if (pi < 0)
			return;
		if (ee_placed_delete_armed == ee_placed_sel)
		{
			if (gettime(0) <= ee_placed_delete_until)
			{
				if (!ee_place_flood_open())
				{
					ee_status("Placement flood window - click Delete again in a moment");
					return;
				}
				ee_pundo_push(2, ee_placed[pi].id, ee_placed[pi].tmpl,
					ee_placed[pi].org, ee_placed[pi].yaw);
				ee_pundo[ee_pundo_count - 1].ang = ee_placed[pi].ang;
				ee_place_flood_stamp();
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

	ee_sel_reconcile();
	//header
	if (ee_prefab_ghost >= 0 && ee_prefab_ghost < ee_nprefabs)
	{
		title = sprintf("Prefab: %s", ee_prefabs[ee_prefab_ghost].name);
		sub = sprintf("%i ents - click stamp, Shift+click repeat, ,/. yaw %g",
			ee_prefabs[ee_prefab_ghost].count, ee_prefab_ghost_yaw);
	}
	else if (ee_scatter_on && ee_scatter_tmpl >= 0)
	{
		title = sprintf("Scatter: %s", ee_templates[ee_scatter_tmpl].label);
		sub = sprintf("%i markers - hold LMB paint, release commits one batch", ee_scatter_count);
	}
	else if (ee_ghost_tmpl >= 0)
	{
		title = sprintf("Placing: %s", ee_templates[ee_ghost_tmpl].label);
		sub = ee_ghost_valid ? sprintf("Ghost at %v angles %v", ee_ghost_pos, ee_ghost_ang) : "No surface under mouse";
	}
	else if (ee_sel_count > 1)
	{
		title = sprintf("%i selected", ee_sel_count);
		sub = sprintf("%i placed, %i area, %i map - centroid %v",
			ee_sel_count_kind(1), ee_sel_count_kind(2), ee_sel_count_kind(3), ee_sel_centroid());
	}
	else if (ee_area_sel >= 0)
	{
		local int ai;
		ai = ee_area_index(ee_area_sel);
		if (ai >= 0)
		{
			title = sprintf("Area #%i  %s%s%s", ee_area[ai].id, ee_area[ai].classname,
				(ee_area[ai].flags & 1) ? " [read-only]" : "",
				(ee_area[ai].flags & 2) ? " [deleted]" : "");
			sub = sprintf("at %v angles %v rev %g", ee_area[ai].org, ee_area[ai].ang, ee_area_rev);
		}
		else
		{
			title = "Area entity";
			sub = "";
		}
	}
	else if (ee_placed_sel >= 0)
	{
		local int pi;
		pi = ee_placed_index(ee_placed_sel);
		if (pi >= 0)
		{
			title = sprintf("Placed #%i  %s", ee_placed[pi].id,
				ee_templates[ee_placed[pi].tmpl].label);
			sub = sprintf("at %v  angles %v  (%i placed)", ee_placed[pi].org,
				ee_placed[pi].ang, ee_nplaced);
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
	if (ent && ee_sel_count <= 1)
	{
		if (ee_placed_sel < 0 && ee_area_sel < 0)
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
		ty = pos_y + size_y - (rowh * 4 + btnh + 14 * ca_scale_f);
		{
			local float hw;
			hw = (size_x - 16 * ca_scale_f - gap) * 0.5;
			if (ca_toggle([pos_x + 8 * ca_scale_f, ty, 0], [hw, rowh, 0],
				"Snap terrain", ee_snap_terrain))
			{
				ee_snap_terrain = !ee_snap_terrain;
				ee_status(sprintf("Snap terrain %s (ghost/scatter/prefab settle, N)", ee_snap_terrain ? "ON" : "OFF"));
			}
			if (ca_hovered([pos_x + 8 * ca_scale_f, ty, 0], [hw, rowh, 0]))
				ca_tooltip("Settle ghost/scatter/prefab items on terrain; N snaps selection");
			if (ca_toggle([pos_x + 8 * ca_scale_f + hw + gap, ty, 0], [hw, rowh, 0],
				"Align normal", ee_align_normal))
			{
				ee_align_normal = !ee_align_normal;
				ee_status(sprintf("Align to surface normal %s (blend %g)", ee_align_normal ? "ON" : "OFF", ee_align_blend));
			}
			if (ca_hovered([pos_x + 8 * ca_scale_f + hw + gap, ty, 0], [hw, rowh, 0]))
				ca_tooltip("Pitch/roll follow the surface normal (ghost, scatter, N; area yaw-only)");
		}
		ty += rowh;
		ca_slider("ee_align_blend", [pos_x + 8 * ca_scale_f, ty, 0],
			[size_x - 16 * ca_scale_f, rowh, 0], "Align blend", ee_align_blend, 0, 1, 2);
		ty += rowh;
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
			ee_undo_route();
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
		if (gettime(0) <= ee_group_delete_armed_until)
			armed = TRUE;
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
		body_h = (pos_y + size_y - (rowh * 4 + btnh + 18 * ca_scale_f)) - y;
		if (body_h < rowh * 2)
			body_h = rowh * 2;
		if (ee_prefab_ghost >= 0 && ee_prefab_ghost < ee_nprefabs)
		{
			ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
				"Click in the world to stamp the group.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh, 0], rowh,
				"Shift+click repeats. , / . rotate.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh * 2, 0], rowh,
				ca_clip("Items clone their source placed ents (keys kept); deleted sources refuse the stamp.", size_x - 16 * ca_scale_f), CA_TEXT_2);
			if (ca_button([pos_x + 8 * ca_scale_f, y + rowh * 3 + 6 * ca_scale_f, 0],
				[140 * ca_scale_f, btnh, 0], "Cancel stamp", FALSE, TRUE))
			{
				ee_prefab_ghost = -1;
				ee_status("Prefab stamp cancelled");
			}
			return;
		}
		if (ee_scatter_on && ee_scatter_tmpl >= 0)
		{
			local float sy;
			sy = y;
			ca_text([pos_x + 8 * ca_scale_f, sy, 0], rowh,
				sprintf("Hold LMB to paint - %i markers", ee_scatter_count), CA_TEXT_1);
			sy += rowh;
			ca_text([pos_x + 8 * ca_scale_f, sy, 0], rowh,
				"Release commits ONE batch (one undo).", CA_TEXT_2);
			sy += rowh + 4 * ca_scale_f;
			ca_slider("ee_scat_radius", [pos_x + 8 * ca_scale_f, sy, 0],
				[size_x - 16 * ca_scale_f, rowh, 0], "Radius", ee_scatter_radius, 32, 1024, 0);
			sy += rowh;
			ca_slider("ee_scat_spacing", [pos_x + 8 * ca_scale_f, sy, 0],
				[size_x - 16 * ca_scale_f, rowh, 0], "Spacing", ee_scatter_spacing, 8, 256, 0);
			sy += rowh;
			ca_slider("ee_scat_randyaw", [pos_x + 8 * ca_scale_f, sy, 0],
				[size_x - 16 * ca_scale_f, rowh, 0], "Rand yaw", ee_scatter_randyaw, 0, 180, 0);
			sy += rowh;
			ca_slider("ee_scat_slope", [pos_x + 8 * ca_scale_f, sy, 0],
				[size_x - 16 * ca_scale_f, rowh, 0], "Max slope", ee_scatter_slope, 0, 80, 0);
			sy += rowh + 4 * ca_scale_f;
			ca_text([pos_x + 8 * ca_scale_f, sy, 0], rowh,
				ca_clip(sprintf("Base yaw %g (,/.), slope > %g deg rejected, cap %i/stroke",
					ee_ghost_yaw, ee_scatter_slope, (int)EE_SCATTER_MAX), size_x - 16 * ca_scale_f), CA_TEXT_2);
			sy += rowh + 6 * ca_scale_f;
			if (ca_button([pos_x + 8 * ca_scale_f, sy, 0],
				[140 * ca_scale_f, btnh, 0], "Exit scatter (B)", FALSE, TRUE))
				ee_scatter_toggle();
			return;
		}
		if (ee_ghost_tmpl >= 0)
		{
			ca_text([pos_x + 8 * ca_scale_f, y, 0], rowh,
				"Click in the world to place.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh, 0], rowh,
				"Shift+click stamps copies. B = scatter brush.", CA_TEXT_1);
			ca_text([pos_x + 8 * ca_scale_f, y + rowh * 2, 0], rowh,
				", / . rotate, Esc cancels.", CA_TEXT_1);
			if (ca_button([pos_x + 8 * ca_scale_f, y + rowh * 3 + 6 * ca_scale_f, 0],
				[140 * ca_scale_f, btnh, 0], "Scatter brush (B)", FALSE, FALSE))
				ee_scatter_toggle();
			if (ca_button([pos_x + 8 * ca_scale_f + 148 * ca_scale_f, y + rowh * 3 + 6 * ca_scale_f, 0],
				[120 * ca_scale_f, btnh, 0], "Cancel", FALSE, TRUE))
			{
				ee_ghost_tmpl = -1;
				ee_status("Placement cancelled");
			}
			return;
		}
		if (ee_sel_count > 1)
		{
			local float msy, mbw, mgap;
			local int mr;
			msy = y;
			mgap = 4 * ca_scale_f;
			mbw = (size_x - 16 * ca_scale_f - mgap * 2) / 3;
			ca_text([pos_x + 8 * ca_scale_f, msy, 0], rowh,
				sprintf("%i placed, %i area, %i map", ee_sel_count_kind(1), ee_sel_count_kind(2), ee_sel_count_kind(3)), CA_TEXT_1);
			msy += rowh;
			ca_text([pos_x + 8 * ca_scale_f, msy, 0], rowh,
				ca_clip("Arrows nudge, ,/. rotate about centroid, M move to mouse, Shift+N snap group.", size_x - 16 * ca_scale_f), CA_TEXT_2);
			msy += rowh + 6 * ca_scale_f;
			if (ca_button([pos_x + 8 * ca_scale_f, msy, 0], [mbw, btnh, 0], "Duplicate", FALSE, FALSE))
				ee_duplicate([grid_size < 32 ? 32 : grid_size, grid_size < 32 ? 32 : grid_size, 0], "Duplicate");
			if (ca_hovered([pos_x + 8 * ca_scale_f, msy, 0], [mbw, btnh, 0]))
				ca_tooltip("Ctrl+D - placed clone by batch, map clone local, area cannot clone live");
			if (ca_button([pos_x + 8 * ca_scale_f + mbw + mgap, msy, 0], [mbw, btnh, 0], "Snap group", FALSE, FALSE))
				ee_snap_selection(TRUE);
			if (ca_hovered([pos_x + 8 * ca_scale_f + mbw + mgap, msy, 0], [mbw, btnh, 0]))
				ca_tooltip("Shift+N - settle every selected ent on terrain (+align if on)");
			if (ca_button([pos_x + 8 * ca_scale_f + (mbw + mgap) * 2, msy, 0], [mbw, btnh, 0], "Save prefab", FALSE, FALSE))
			{
				ee_left_tab = 2;
				ee_prefab_save_selection();
			}
			if (ca_hovered([pos_x + 8 * ca_scale_f + (mbw + mgap) * 2, msy, 0], [mbw, btnh, 0]))
				ca_tooltip("Save the placed part of the selection as a prefab");
			msy += btnh + 8 * ca_scale_f;
			for (mr = 0; mr < ee_sel_count && mr < 14; mr++)
			{
				ca_text([pos_x + 8 * ca_scale_f, msy, 0], rowh,
					ca_clip(ee_sel_label(ee_sel_kind[mr], ee_sel_id[mr]), size_x - 16 * ca_scale_f), CA_TEXT_2);
				msy += rowh;
			}
			if (ee_sel_count > 14)
				ca_text([pos_x + 8 * ca_scale_f, msy, 0], rowh,
					sprintf("... and %i more", (int)(ee_sel_count - 14)), CA_TEXT_2);
			return;
		}
		if (ee_area_sel >= 0)
		{
			local int aai, anrows, ar;
			local string akeys2, aline, akname;
			local float apos2, anl2, aq2, asy, abw, agap;
			aai = ee_area_index(ee_area_sel);
			if (aai < 0)
				return;
			asy = y;
			agap = 4 * ca_scale_f;
			abw = (size_x - 16 * ca_scale_f - agap * 2) / 3;
			ca_text([pos_x + 8 * ca_scale_f, asy, 0], rowh,
				ca_clip(sprintf("Saves to %s (commit the shadow)", ee_area_shadow_path(ee_area[aai].file_id)), size_x - 16 * ca_scale_f), CA_TEXT_1);
			asy += rowh;
			if (ee_area[aai].flags & 1)
				ca_text([pos_x + 8 * ca_scale_f, asy, 0], rowh,
					"Read-only prop: BSP children have no parent link - hand-edit the .ent.", CA_WARN);
			else if (ee_area[aai].flags & 2)
				ca_text([pos_x + 8 * ca_scale_f, asy, 0], rowh,
					"Deleted (tombstone kept) - undelete restores the original block.", CA_WARN);
			else
				ca_text([pos_x + 8 * ca_scale_f, asy, 0], rowh,
					sprintf("Existing entity, rev %g - click a value to edit.", ee_area_rev), CA_TEXT_2);
			asy += rowh + 6 * ca_scale_f;
			if (ca_button([pos_x + 8 * ca_scale_f, asy, 0], [abw, btnh, 0],
				(ee_area[aai].flags & 2) ? "Undelete" : "Delete", FALSE, TRUE))
				ee_delete_click();
			if (ca_button([pos_x + 8 * ca_scale_f + abw + agap, asy, 0], [abw, btnh, 0], "Snap (N)", FALSE, FALSE))
				ee_snap_selection(FALSE);
			if (ca_button([pos_x + 8 * ca_scale_f + (abw + agap) * 2, asy, 0], [abw, btnh, 0], "Refresh", FALSE, FALSE))
				ee_area_request();
			asy += btnh + 6 * ca_scale_f;
			body_h -= (asy - y);
			y = asy;
			ee_nrows = 0;
			akeys2 = ee_area[aai].keys;
			apos2 = 0;
			while (apos2 < strlen(akeys2))
			{
				anl2 = strstrofs(akeys2, "\n", apos2);
				if (anl2 < 0)
				{
					aline = substring(akeys2, apos2, -1);
					apos2 = strlen(akeys2);
				}
				else
				{
					aline = substring(akeys2, apos2, anl2 - apos2);
					apos2 = anl2 + 1;
				}
				if (substring(aline, 0, 1) != "\"")
					continue;
				aq2 = strstrofs(aline, "\"", 1);
				if (aq2 < 0)
					continue;
				akname = substring(aline, 1, aq2 - 1);
				if (akname == "classname" || akname == "origin" || akname == "angles" || akname == "angle")
					continue;
				ee_addrow(1, akname, "");
			}
			anrows = ee_nrows;
			content_h = anrows * rowh;
			ca_list_begin("ee_ainsp", [pos_x, y, 0], [size_x, body_h, 0],
				content_h, ee_insp_scroll);
			labelw = 118 * ca_scale_f;
			for (ar = 0; ar < anrows; ar++)
			{
				local float ry, editing, editable;
				ry = y + ar * rowh - ee_insp_scroll;
				if (ry < y || ry + rowh > y + body_h)
					continue;
				editable = ee_area_editable(ee_row_key[ar]) && ee_area[aai].flags == 0;
				value = ee_keys_get(ee_area[aai].keys, ee_row_key[ar]);
				editing = (editfieldtype == 4 && editkey == ee_row_key[ar]);
				if (editing)
					value = editbuf;
				ca_text([pos_x + 8 * ca_scale_f, ry, 0], rowh,
					ca_clip(ee_row_key[ar], labelw - 12 * ca_scale_f),
					editing ? CA_GOLD : CA_TEXT_2);
				if (editable)
				{
					if (ca_field([pos_x + labelw, ry + 1, 0],
						[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0],
						value, editing, editcursor, ""))
					{
						if (!editing)
						{
							if (editfieldtype)
								ee_finish_edit();
							ca_search_focus = -1;
							ee_begin_area_edit(ee_row_key[ar]);
						}
					}
					if (ca_hovered([pos_x + labelw, ry + 1, 0],
						[size_x - labelw - 20 * ca_scale_f, rowh - 2, 0]))
						ca_tooltip("Click to edit - Enter commits to shadow .ent + respawns, Esc cancels");
				}
				else
				{
					ca_text([pos_x + labelw + 5 * ca_scale_f, ry, 0], rowh,
						ca_clip(value, size_x - labelw - 28 * ca_scale_f), CA_TEXT_2);
					if (ca_hovered([pos_x + labelw, ry, 0],
						[size_x - labelw - 20 * ca_scale_f, rowh, 0]))
						ca_tooltip(ee_area[aai].flags ? "Read-only/deleted - see note above" : "Not editable live (server whitelist) - hand-edit the shadow .ent");
				}
			}
			if (ca_consume_click([pos_x, y, 0], [size_x - 12 * ca_scale_f, body_h]))
			{
				if (editfieldtype)
					ee_finish_edit();
			}
			ca_list_end([pos_x, y, 0], [size_x, body_h, 0], content_h, ee_insp_scroll);
			return;
		}
		if (ee_placed_sel >= 0)
		{
			//editable key rows from the server-sent key text; commit
			//respawns the entity (full health) and saves placed.ent
			local int nrows, r;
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
			{
				local float pbw, pgap;
				pgap = 4 * ca_scale_f;
				pbw = (size_x - 16 * ca_scale_f - pgap * 2) / 3;
				if (ca_button([pos_x + 8 * ca_scale_f, y, 0], [pbw, btnh, 0], "Duplicate", FALSE, FALSE))
					ee_duplicate([grid_size < 32 ? 32 : grid_size, grid_size < 32 ? 32 : grid_size, 0], "Duplicate");
				if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [pbw, btnh, 0]))
					ca_tooltip("Ctrl+D - batch clone, custom keys preserved");
				if (ca_button([pos_x + 8 * ca_scale_f + pbw + pgap, y, 0], [pbw, btnh, 0], "Snap (N)", FALSE, FALSE))
					ee_snap_selection(FALSE);
				if (ca_button([pos_x + 8 * ca_scale_f + (pbw + pgap) * 2, y, 0], [pbw, btnh, 0], "Scatter (B)", FALSE, FALSE))
					ee_scatter_toggle();
				y += btnh + 6 * ca_scale_f;
				body_h -= btnh + 6 * ca_scale_f;
			}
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
	local float line_ok;
	ee_check_mapchange();
	top = ca_top_h();
	ph = vidsize_y - top - ca_bottom_h();
	if (ca_panels_visible)
	{
		ee_draw_left([0, top, 0], [ee_left_w(), ph, 0]);
		ee_draw_inspector([vidsize_x - ee_right_w(), top, 0], [ee_right_w(), ph, 0]);
	}
	//box-select rectangle while dragging
	if (ee_box_active && ee_mouse_held_ents)
	{
		local float x0, x1, y0, y1;
		x0 = min(ee_box_start[0], mousepos[0]);
		x1 = max(ee_box_start[0], mousepos[0]);
		y0 = min(ee_box_start[1], mousepos[1]);
		y1 = max(ee_box_start[1], mousepos[1]);
		if ((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0) > 36)
		{
			drawfill([x0, y0, 0], [x1 - x0, 1, 0], CA_GOLD, 0.9, 0);
			drawfill([x0, y1, 0], [x1 - x0, 1, 0], CA_GOLD, 0.9, 0);
			drawfill([x0, y0, 0], [1, y1 - y0, 0], CA_GOLD, 0.9, 0);
			drawfill([x1, y0, 0], [1, y1 - y0, 0], CA_GOLD, 0.9, 0);
		}
	}
	//mode banner stays visible even with panels hidden (Tab)
	line = "";
	line_ok = TRUE;
	if (ee_prefab_ghost >= 0 && ee_prefab_ghost < ee_nprefabs)
	{
		line = sprintf("STAMPING PREFAB %s (%i)  yaw %g", ee_prefabs[ee_prefab_ghost].name,
			ee_prefabs[ee_prefab_ghost].count, ee_prefab_ghost_yaw);
		line_ok = ee_prefab_ghost_valid;
	}
	else if (ee_scatter_on && ee_scatter_tmpl >= 0)
	{
		line = sprintf("SCATTER %s  %i markers  radius %g spacing %g", ee_templates[ee_scatter_tmpl].label,
			ee_scatter_count, ee_scatter_radius, ee_scatter_spacing);
		line_ok = ee_scatter_center_valid;
	}
	else if (ee_ghost_tmpl >= 0)
	{
		line = sprintf("PLACING %s  yaw %g%s%s", ee_templates[ee_ghost_tmpl].label, ee_ghost_yaw,
			ee_snap_terrain ? "  snap" : "", ee_align_normal ? "  align" : "");
		line_ok = ee_ghost_valid;
	}
	if (line != "")
	{
		drawfill([(vidsize_x - stringwidth(line, FALSE, ca_font()) - 24 * ca_scale_f) * 0.5,
			top + 8 * ca_scale_f, 0],
			[stringwidth(line, FALSE, ca_font()) + 24 * ca_scale_f, ca_row_h(), 0],
			CA_BG_DARK, 0.85, 0);
		ca_text_c([(vidsize_x - stringwidth(line, FALSE, ca_font()) - 24 * ca_scale_f) * 0.5,
			top + 8 * ca_scale_f, 0],
			[stringwidth(line, FALSE, ca_font()) + 24 * ca_scale_f, ca_row_h(), 0],
			line, line_ok ? CA_OK : CA_DANGER);
	}
};
