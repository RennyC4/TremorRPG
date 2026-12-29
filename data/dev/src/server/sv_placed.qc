// sv_placed.qc - LOCAL live entity placement for CSAddon (2026-12-17)
//
// World editing is done locally only (Jeremy): the editor palette places real
// server entities on the Elderfen heightmap, persisted to
// data/data/area_ents/placed.ent so they survive restarts and can be
// committed with the rest of the world. QC fopen is sandboxed under
// <gamedir>/data/ (QC_FixFileName prefixes "data/"), so writing
// "area_ents/placed.ent" lands in repo data/data/area_ents/... and
// reading it finds that shadow first, falling back to the repo seed at
// data/area_ents/placed.ent. Commit the data/data/ copy.
//
// Gate: server developer > 0 only. The live server never runs developer, so
// placement is inert there. Client developer state is never trusted. The
// client only sends template id + origin + angles; templates (classname + full
// key set) live here server-side, never as a client-supplied entity string.
//
// Protocol (client editor_ents.qc):
//   sendevent PlaceEnt    "fvv"  template, origin, angles (pitch yaw roll)
//   sendevent PlaceMove   "fvv"  placed_id, origin, angles
//   sendevent PlaceDelete "f"    placed_id
//   sendevent PlaceSetKey "fss"  placed_id, key, value (whitelisted keys
//                only, see Placed_KeyCheck; edits rec keys, respawns the
//                entity at full health, saves placed.ent)
//   sendevent PlaceList   ""     request ack + full placed list
//   sendevent PlaceBatch  "fs"   nonce, lines; one line per ent:
//                "tmpl src_id x y z pitch yaw roll" (src_id > 0 clones the
//                key text of that placed ent, tmpl must match it or be -1;
//                src_id 0 uses the template keys). Cap 128 lines, all
//                validated before any spawn, one save + one list. Ack is
//                the CSQC_PLACED ack string:
//                "PlacedBatch <nonce> <n> <id1> ... <idn>" on success,
//                "PlacedBatch <nonce> 0 <reason>" on refusal.
//   sendevent PlaceBatchMove   "fs" nonce, lines "id x y z pitch yaw roll"
//                (cap 128, validate-all, one save + list; ack
//                "PlacedBatchMove <nonce> <n>" / "... 0 <reason>")
//   sendevent PlaceBatchDelete "fs" nonce, lines "id" (cap 128,
//                validate-all, one save + list; ack
//                "PlacedBatchDelete <nonce> <n>" / "... 0 <reason>")
//   sendevent PlaceRestore "s"   backup name "placed-YYYYMMDD-HHMMSS-r<rev>"
//                (see Placed_Backup; developer + overworld gate, reloads
//                the backup as the live placed set and saves it)
//   sendevent EditorTeleport "vv" origin, angles (developer + client gate
//                only, NOT overworld-only: works in dungeons too; moves
//                the editor body, acked by sprint "EditorTeleport ok")
//   CSQC_PLACED: string ack, short chunk_index, short chunk_count,
//                byte count, then per ent: float id, byte template,
//                coord x/y/z (actual origin), float yaw, float pitch,
//                float roll, string keys (inner .ent key text, inspector)
//
// Backups: Placed_Save snapshots the pre-save placed.ent at most every
// 300s (and PlaceRestore always snapshots first) to
// editor_backups/placed-<ts>-r<rev>/placed.ent under the QC data/ sandbox
// (repo data/data/editor_backups/...), with editor_backups/index.txt as
// the SHARED manifest ("<name> <rev> <count> <sha256>" per line, newest
// last; terrain-* rows belong to editor_terrain.qc). Pruning keeps the
// newest 10 PLACED rows and every non-placed row; pruned placed.ent
// files are deleted, their now-empty directories cannot be removed.
//
// Records keep the full inner key text of their .ent block, so hand-edited
// custom keys in placed.ent survive move/rotate (despawn + respawn from the
// record). origin/angles/angle/placed_id/placed_template lines are managed
// by this file and rewritten on every save.

#define PLACED_FILE "area_ents/placed.ent"
#define PLACED_MAX 1000
#define PLACED_CHUNK 16 // keys text rides along per ent now; keep packets small
// FTE reliable/backbuf messages are capped at ~1024-1200 bytes including
// the QW svcfte_cgamepacket wrapper. Keep every list packet under 1000
// bytes (conservative wire accounting below), truncate long keys/ack text
// so even one maximum-size record + header fits, and pace at most ONE
// list chunk per client per server frame: injecting more than one large
// reliable packet per frame grows the 16-entry backbuf queue faster than
// the engine drains it (one per send) and drops the client. Shared pump
// lives in sv_areaedit.qc (Editor_ListPump).
#define PLACED_PACKET_BUDGET 1000
#define PLACED_WIRE_KEYS 640
#define PLACED_WIRE_ACK 96
// Conservative wire-size constants: 24 covers SVC+event, the extra 2-byte
// svcfte_cgamepacket_sized wrapper, a possible 2-byte split wrapper,
// shorts/byte and margin; 34 covers a record's float/byte/coords/floats
// fixed fields plus the keys NUL and margin. Coords budgeted as 4-byte
// floats even though QW may use 2-byte coords.
#define PLACED_LIST_HEADER_BASE 24
#define PLACED_REC_BASE 34

// Template ids MUST match ee_templates[] in client/csaddon/editor_ents.qc.
// id 9 (set_prop) is deliberately not placeable live: set_prop spawns BSP
// sub-entities with no parent link, so move/delete would orphan children.
// It stays available as a local map-list insert + export in the editor.
// id 32 (func_bob) is likewise map-only: its brush geometry lives in
// the .map, so it is a local map-list insert + export, never placed live.
struct
{
	string label;
	string classname;
	string keys; // inner .ent lines, no origin/angles/placed_* (injected)
} placed_templates[] =
{
	{"NPC shopkeeper (type 0)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/merchant_m.glb\"\n\"netname\" \"Keldran\"\n\"type\" \"0\"\n"},
	{"NPC banker (type 1)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/banker_m.glb\"\n\"netname\" \"Chadvar\"\n\"type\" \"1\"\n"},
	{"NPC lumber (type 2)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/lumberjack_m.glb\"\n\"netname\" \"Halvar\"\n\"type\" \"2\"\n"},
	{"NPC barber (type 3)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/barber_m.glb\"\n\"netname\" \"Barber\"\n\"type\" \"3\"\n"},
	{"NPC blacksmith (type 4)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/smith_m.glb\"\n\"netname\" \"Bram\"\n\"type\" \"4\"\n"},
	{"Monster bandit", "set_monster",
		"\"classname\" \"set_monster\"\n\"model\" \"models/bandit_m.glb\"\n\"displayname\" \"Bandit\"\n\"monster_id\" \"bandit\"\n\"max_health\" \"19\"\n\"level\" \"2\"\n\"exp\" \"50\"\n\"exp_min\" \"25\"\n\"gold\" \"10\"\n\"gold_min\" \"3\"\n\"attack_power_min\" \"5\"\n\"attack_power_max\" \"10\"\n\"respawn_finished\" \"20\"\n\"speed\" \"25\"\n\"noise\" \"monsters/sight1.wav\"\n\"noise1\" \"monsters/attack1.wav\"\n\"noise2\" \"monsters/pain1.wav\"\n\"noise3\" \"monsters/death1.wav\"\n\"attack_speed\" \"0.8\"\n\"attack_length\" \"55\"\n\"turn_speed\" \"30\"\n\"canbackstab\" \"1\"\n\"gender\" \"Male\"\n\"main_hand\" \"Rusty Dagger\"\n\"attack_type\" \"2\"\n\"dodge_chance\" \"0.35\"\n\"loottable\" \"bandit2\"\n"},
	{"Monster goblin", "set_monster",
		"\"classname\" \"set_monster\"\n\"model\" \"models/goblin_m.glb\"\n\"displayname\" \"Goblin\"\n\"monster_id\" \"goblin\"\n\"max_health\" \"80\"\n\"level\" \"9\"\n\"exp\" \"115\"\n\"exp_min\" \"80\"\n\"gold\" \"32\"\n\"gold_min\" \"18\"\n\"attack_power_min\" \"31\"\n\"attack_power_max\" \"43\"\n\"respawn_finished\" \"720\"\n\"speed\" \"18\"\n\"noise\" \"monsters/goblin_sight1.wav\"\n\"noise1\" \"monsters/goblin_attack1.wav\"\n\"noise2\" \"monsters/goblin_pain1.wav\"\n\"noise3\" \"monsters/goblin_death1.wav\"\n\"attack_speed\" \"2\"\n\"attack_length\" \"64\"\n\"turn_speed\" \"30\"\n\"canbackstab\" \"1\"\n\"gender\" \"Male\"\n\"main_hand\" \"Broken Sword\"\n\"attack_type\" \"1\"\n\"dodge_chance\" \"0.1\"\n\"loottable\" \"goblin\"\n\"ai_leash_dist\" \"320\"\n\"ai_move_dist\" \"128\"\n\"sight_range\" \"1020\"\n"},
	{"Ally guard", "set_ally",
		"\"classname\" \"set_ally\"\n\"model\" \"models/guard.glb\"\n\"displayname\" \"Elderfen Guard\"\n\"max_health\" \"500\"\n\"level\" \"50\"\n\"exp\" \"1000\"\n\"exp_min\" \"500\"\n\"gold\" \"5000\"\n\"gold_min\" \"2500\"\n\"attack_power_min\" \"200\"\n\"attack_power_max\" \"400\"\n\"speed\" \"25\"\n\"respawn_finished\" \"120\"\n\"attack_speed\" \"1.5\"\n\"attack_length\" \"90\"\n\"turn_speed\" \"20\"\n\"canbackstab\" \"1\"\n\"attack_type\" \"1\"\n\"off_hand\" \"Epic Guard Shield\"\n"},
	{"Treasure chest", "set_chest",
		"\"classname\" \"set_chest\"\n\"gold\" \"150\"\n\"gold_min\" \"75\"\n\"loottable\" \"chest_mines\"\n\"respawn_finished\" \"900\"\n"},
	{"Bonfire", "set_bonfire",
		"\"classname\" \"set_bonfire\"\n"},
	{"Prop (BSP rocks)", "set_prop",
		"\"classname\" \"set_prop\"\n\"model\" \"bsps/rocks1.bsp\"\n"},
	{"Tree", "misc_tree",
		"\"classname\" \"misc_tree\"\n"},
	{"Dead tree", "misc_tree2",
		"\"classname\" \"misc_tree2\"\n"},
	{"Copper ore", "misc_ore_copper",
		"\"classname\" \"misc_ore_copper\"\n"},
	{"Fishing node", "misc_fishing_node",
		"\"classname\" \"misc_fishing_node\"\n\"level\" \"0\"\n"},
	{"Barrel", "misc_barrel",
		"\"classname\" \"misc_barrel\"\n"},
	{"Misc model (candle)", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/candle.glb\"\n"},
	{"Wall torch 1", "misc_walltorch1",
		"\"classname\" \"misc_walltorch1\"\n"},
	{"Wall torch 2", "misc_walltorch2",
		"\"classname\" \"misc_walltorch2\"\n"},
	{"Dynamic light", "set_dlight",
		"\"classname\" \"set_dlight\"\n\"style\" \"1\"\n\"color\" \"1 0.333 0\"\n\"light_lev\" \"300\"\n\"spawnflags\" \"0\"\n"},
	{"Fountain particles", "part_fountain",
		"\"classname\" \"part_fountain\"\n"},
	{"Monster goblin chief", "set_monster",
		"\"classname\" \"set_monster\"\n\"model\" \"models/goblin_chief_m.glb\"\n\"displayname\" \"Goblin Chief\"\n\"monster_id\" \"goblin_chief\"\n\"max_health\" \"240\"\n\"level\" \"16\"\n\"exp\" \"320\"\n\"exp_min\" \"220\"\n\"gold\" \"140\"\n\"gold_min\" \"90\"\n\"attack_power_min\" \"48\"\n\"attack_power_max\" \"64\"\n\"respawn_finished\" \"3600\"\n\"speed\" \"17\"\n\"noise\" \"monsters/goblin_chief_sight1.wav\"\n\"noise1\" \"monsters/goblin_chief_attack1.wav\"\n\"noise2\" \"monsters/goblin_chief_pain1.wav\"\n\"noise3\" \"monsters/goblin_chief_death1.wav\"\n\"attack_speed\" \"1.4\"\n\"attack_length\" \"64\"\n\"turn_speed\" \"30\"\n\"canbackstab\" \"1\"\n\"gender\" \"Male\"\n\"main_hand\" \"Wood Club\"\n\"off_hand\" \"Broken Buckler\"\n\"attack_type\" \"3\"\n\"dodge_chance\" \"0.15\"\n\"block_chance\" \"0.25\"\n\"blockvalue\" \"4\"\n\"loottable\" \"goblin_chief\"\n\"ai_leash_dist\" \"384\"\n\"ai_move_dist\" \"64\"\n\"sight_range\" \"1020\"\n\"spell_name\" \"thorn\"\n\"spell_power_min\" \"16\"\n\"spell_power_max\" \"24\"\n\"spell_range\" \"460\"\n\"spell_cooldown\" \"10\"\n\"spell_cast_time\" \"1.6\"\n"},
	{"NPC wizard (Sarzac)", "set_npc",
		"\"classname\" \"set_npc\"\n\"model\" \"models/wizard_f.glb\"\n\"netname\" \"Sarzac\"\n\"part_vfx\" \"1\"\n"},
	{"Chair", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/chair1.glb\"\n"},
	{"Table", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/table1.glb\"\n"},
	{"Bed", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/bed.glb\"\n"},
	{"Stone bench", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/stonebench.glb\"\n"},
	{"Sign", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/sign.glb\"\n"},
	{"Candelabra", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/candelabra.glb\"\n"},
	{"Ceiling lantern", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/lanternceil.glb\"\n"},
	{"Ceiling chain", "misc_model",
		"\"classname\" \"misc_model\"\n\"model\" \"models/chainceil.glb\"\n"},
	{"Teleport destination", "info_teleport_destination",
		"\"classname\" \"info_teleport_destination\"\n\"targetname\" \"tp1\"\n"},
	{"Teleport trigger", "trigger_teleport",
		"\"classname\" \"trigger_teleport\"\n\"target\" \"tp1\"\n\"spawnflags\" \"0\"\n"},
	{"func_bob (brush platform)", "func_bob",
		"\"classname\" \"func_bob\"\n\"angle\" \"-1\"\n\"height\" \"32\"\n\"count\" \"4\"\n"},
};

typedef struct
{
	float id;
	float tmpl;
	vector org;		// requested origin (pre-drop), as persisted
	vector ang;		// pitch yaw roll, as persisted ("angles" %v; "angle" = yaw)
	string keys;	// inner .ent lines (managed lines stripped)
	entity ent;		// live entity, world if despawned
} placed_rec_t;

static placed_rec_t placed_recs[PLACED_MAX];
static float placed_count;
static float placed_next_id; // 0 until Placed_Load, then >= 1
static float placed_rev;
static float placed_loaded;
static float placed_last_backup; // server time of last editor_backups snapshot, 0 = none this run

float() Area_IsOverworld; // sv_areaload.qc
void() ore_idle_check; // sv_job_mining.qc

float(float tmpl) Placed_TemplateOk =
{
	if (tmpl != floor(tmpl))
		return FALSE; // fractional template from a hand-edited file
	if (tmpl < 0)
		return FALSE;
	if (tmpl >= placed_templates.length)
		return FALSE;
	if (tmpl == 9 || tmpl == 32)
		return FALSE; // set_prop/func_bob: local insert/export only (see header)
	return TRUE;
};

string(float tmpl) Placed_Label =
{
	if (tmpl < 0 || tmpl >= placed_templates.length)
		return "placed entity";
	return placed_templates[tmpl].label;
};

float(string classname) Placed_ClassOk =
{
	float i;
	for (i = 0; i < placed_templates.length; i++)
	{
		if (!Placed_TemplateOk(i))
			continue;
		if (placed_templates[i].classname == classname)
			return TRUE;
	}
	return FALSE;
};

// One .ent key line, quoted or unquoted key/value. Results in globals
// (QC has no string refs). The value span includes its quotes when quoted,
// so SetKey can replace just the value and keep style + trailing comment.
static string placed_tok_key;
static string placed_tok_val;
static float placed_tok_val_start;
static float placed_tok_val_end;
float(string line) Placed_ParseLine =
{
	float i;
	float n;
	float start;
	n = strlen(line);
	i = 0;
	while (i < n && (line[i] == ' ' || line[i] == '\t'))
		i++;
	if (i >= n || line[i] == '{' || line[i] == '}')
		return FALSE;
	if (line[i] == '/' && i + 1 < n && line[i + 1] == '/')
		return FALSE;
	if (line[i] == '"')
	{
		i++;
		start = i;
		while (i < n && line[i] != '"')
			i++;
		if (i >= n)
			return FALSE;
		placed_tok_key = substring(line, start, i - start);
		i++;
	}
	else
	{
		start = i;
		while (i < n && line[i] != ' ' && line[i] != '\t' && line[i] != '"')
			i++;
		placed_tok_key = substring(line, start, i - start);
	}
	if (placed_tok_key == "")
		return FALSE;
	while (i < n && (line[i] == ' ' || line[i] == '\t'))
		i++;
	if (i >= n)
		return FALSE;
	placed_tok_val_start = i;
	if (line[i] == '"')
	{
		i++;
		start = i;
		while (i < n && line[i] != '"')
			i++;
		if (i >= n)
			return FALSE;
		placed_tok_val = substring(line, start, i - start);
		i++;
	}
	else
	{
		start = i;
		while (i < n && line[i] != ' ' && line[i] != '\t' && line[i] != '\r')
			i++;
		placed_tok_val = substring(line, start, i - start);
	}
	placed_tok_val_end = i;
	return TRUE;
};

// Strip the managed lines (origin/angles/angle/placed_id/placed_template)
// and the braces from a raw .ent block, leaving the inner key text.
// Matching is by parsed key, never substring: a value that merely equals
// "origin" must survive. CRLF hand edits are normalized to LF, otherwise
// the "{\r" / "}\r" brace lines would be kept as keys and the next save
// would nest braces inside the block, truncating it on reload.
string(string block) Placed_StripManaged =
{
	string out;
	string line;
	string key;
	float pos;
	float nl;
	out = "";
	pos = 0;
	while (pos < strlen(block))
	{
		nl = strstrofs(block, "\n", pos);
		if (nl < 0)
		{
			line = substring(block, pos, -1);
			pos = strlen(block);
		}
		else
		{
			line = substring(block, pos, nl - pos);
			pos = nl + 1;
		}
		if (substring(line, -1, 1) == "\r")
			line = substring(line, 0, strlen(line) - 1);
		if (line == "{" || line == "}" || line == "")
			continue;
		if (Placed_ParseLine(line))
		{
			key = strtolower(placed_tok_key);
			if (key == "origin" || key == "angles" || key == "angle" ||
				key == "placed_id" || key == "placed_template")
				continue;
		}
		out = strcat(out, line, "\n");
	}
	return out;
};

string(placed_rec_t *rec) Placed_BlockText =
{
	string s;
	vector ang;
	ang = rec->ang;
	s = "{\n";
	s = strcat(s, rec->keys);
	s = strcat(s, sprintf("\"origin\" \"%v\"\n", rec->org));
	s = strcat(s, sprintf("\"angles\" \"%v\"\n", rec->ang));
	s = strcat(s, sprintf("\"angle\" \"%g\"\n", ang_y));
	s = strcat(s, sprintf("\"placed_id\" \"%g\"\n", rec->id));
	s = strcat(s, sprintf("\"placed_template\" \"%g\"\n", rec->tmpl));
	s = strcat(s, "}\n");
	return s;
};

// Exact backup-name shape: placed-<...>-r<rev>[-<seq>], lowercase/digits/
// hyphens only, so no path separator or ".." can ever reach fopen/fremove
// (client-supplied restore names and manifest rows alike).
float(string name) Placed_BackupNameOk =
{
	float i;
	if (strlen(name) < 22 || strlen(name) > 40)
		return FALSE;
	if (substring(name, 0, 7) != "placed-")
		return FALSE;
	for (i = 0; i < strlen(name); i++)
	{
		if (!((name[i] >= '0' && name[i] <= '9') || (name[i] >= 'a' && name[i] <= 'z') || name[i] == '-'))
			return FALSE;
	}
	return TRUE;
};

// Snapshot the placed.ent currently on disk (the pre-save state) into
// editor_backups/, at most every 300s unless forced (PlaceRestore).
// The manifest is SHARED with terrain backups: pruning keeps the newest
// 10 placed-* rows and every other row (terrain-* rows and their files
// are editor_terrain.qc's to prune). Rev/count in the name + manifest
// describe the file being snapshotted (its own header), not the pending
// mutation. Best-effort: a backup failure never blocks the save itself.
void(float force) Placed_Backup =
{
	string data;
	string name;
	string base;
	string path;
	string manifest;
	string line;
	string out;
	string oldname;
	float f;
	float pos;
	float nl;
	float placed_lines;
	float skip;
	float seen;
	float seq;
	float brev;
	float bcount;
	float i;
	if (!force)
	{
		if (placed_last_backup > 0 && time - placed_last_backup < 300)
			return;
	}
	data = ReadFileToString(PLACED_FILE);
	if (data == "")
		return; // nothing on disk to lose yet (throttle not started)
	brev = placed_rev;
	bcount = placed_count;
	i = strstrofs(data, "REV=", 0);
	if (i >= 0)
		brev = stof(substring(data, i + 4, 16));
	i = strstrofs(data, "COUNT=", 0);
	if (i >= 0)
		bcount = stof(substring(data, i + 6, 16));
	base = strcat("placed-", strftime(TRUE, "%Y%m%d-%H%M%S"), sprintf("-r%g", brev));
	name = base;
	path = strcat("editor_backups/", name, "/placed.ent");
	seq = 1;
	while (fexists(path) && seq < 100)
	{
		seq++;
		name = strcat(base, sprintf("-%g", seq));
		path = strcat("editor_backups/", name, "/placed.ent");
	}
	if (fexists(path))
	{
		print(strcat("Placed: backup failed, name collision at ", path, "\n"));
		return;
	}
	f = fopen(path, FILE_WRITE);
	if (f < 0)
	{
		print(strcat("Placed: backup failed, cannot open ", path, "\n"));
		return;
	}
	fputs(f, data);
	fclose(f);
	placed_last_backup = time;
	// manifest: existing rows + this one; prune PLACED rows to newest 10,
	// preserve every non-placed row exactly (shared with terrain)
	manifest = ReadFileToString("editor_backups/index.txt");
	placed_lines = 0;
	pos = 0;
	while (pos < strlen(manifest))
	{
		nl = strstrofs(manifest, "\n", pos);
		if (nl < 0)
		{
			line = substring(manifest, pos, -1);
			pos = strlen(manifest);
		}
		else
		{
			line = substring(manifest, pos, nl - pos);
			pos = nl + 1;
		}
		if (substring(line, 0, 7) == "placed-")
			placed_lines++;
	}
	skip = placed_lines + 1 - 10;
	if (skip < 0)
		skip = 0;
	out = "";
	pos = 0;
	seen = 0;
	while (pos < strlen(manifest))
	{
		nl = strstrofs(manifest, "\n", pos);
		if (nl < 0)
		{
			line = substring(manifest, pos, -1);
			pos = strlen(manifest);
		}
		else
		{
			line = substring(manifest, pos, nl - pos);
			pos = nl + 1;
		}
		if (line == "")
			continue;
		if (substring(line, 0, 7) == "placed-")
		{
			seen++;
			if (seen <= skip)
			{
				// pruned: delete its placed.ent, but only for a name
				// of the exact backup shape (a hand-edited manifest
				// row must never aim fremove outside editor_backups)
				float sp;
				sp = strstrofs(line, " ", 0);
				oldname = (sp > 0) ? substring(line, 0, sp) : line;
				if (Placed_BackupNameOk(oldname))
					fremove(strcat("editor_backups/", oldname, "/placed.ent"));
				continue;
			}
		}
		out = strcat(out, line, "\n");
	}
	out = strcat(out, sprintf("%s %g %g %s\n", name, brev, bcount, digest_hex("SHA2-256", data)));
	f = fopen(SaveFile_TempName("editor_backups/index.txt"), FILE_WRITE);
	if (f < 0)
	{
		print(strcat("Placed: backup ", name, " written but manifest temp cannot open\n"));
		return;
	}
	fputs(f, out);
	fclose(f);
	if (!SaveFile_AtomicReplace("editor_backups/index.txt"))
		print(strcat("Placed: backup ", name, " written but manifest replace failed\n"));
	else
		print(strcat("Placed: backup ", name, "\n"));
};

// Preflight for every mutation: the save target must be writable BEFORE
// any record/live entity changes, so a read-only shadow dir refuses the
// edit instead of leaving live state that the next successful save would
// silently persist. (Atomic-replace failure after this is still possible
// and is acked as SAVE FAILED by the callers.)
float() Placed_SaveWritable =
{
	float f;
	f = fopen(SaveFile_TempName(PLACED_FILE), FILE_WRITE);
	if (f < 0)
		return FALSE;
	fclose(f);
	return TRUE;
};

float() Placed_Save =
{
	string body;
	string header;
	float i;
	float f;
	float newrev;
	body = "";
	for (i = 0; i < placed_count; i++)
		body = strcat(body, Placed_BlockText(&placed_recs[i]));
	newrev = placed_rev + 1;
	header = "// Tremor placed entities v1 - written by CSAddon live placement (sv_placed.qc).\n";
	header = strcat(header, "// Local world editing only: place/move/delete in the editor, then commit this file.\n");
	header = strcat(header, "// origin/angles/angle/placed_id/placed_template are managed; other keys may be hand-edited.\n");
	header = strcat(header, sprintf("// REV=%g NEXT_ID=%g COUNT=%g\n", newrev, placed_next_id, placed_count));
	header = strcat(header, strcat("// CHECKSUM=", digest_hex("SHA2-256", body), "\n"));
	Placed_Backup(FALSE); // throttled 300s snapshot of the pre-save file
	f = fopen(SaveFile_TempName(PLACED_FILE), FILE_WRITE);
	if (f < 0)
	{
		print(strcat("Placed: cannot open temp file for ", PLACED_FILE, " (data/data/area_ents/placed.ent)\n"));
		return FALSE;
	}
	fputs(f, header);
	fputs(f, body);
	fclose(f);
	if (!SaveFile_AtomicReplace(PLACED_FILE))
	{
		print(strcat("Placed: atomic replace failed for ", PLACED_FILE, "\n"));
		return FALSE;
	}
	placed_rev = newrev; // rev only advances on a save that landed
	return TRUE;
};

// Spawn (or respawn) one record's live entity from its stored keys.
entity(placed_rec_t *rec) Placed_SpawnRec =
{
	entity e;
	entity oself;
	string block;
	block = Placed_BlockText(rec);
	e = spawn();
	if (parseentitydata(e, block, 0) <= 0)
	{
		removeinstant(e);
		return world;
	}
	if (!Placed_ClassOk(e.classname))
	{
		print(strcat("Placed: refusing classname ", e.classname, "\n"));
		removeinstant(e);
		return world;
	}
	// requested placement wins over anything in the stored keys
	e.origin = rec->org;
	e.angles = rec->ang;
	e.placed_id = rec->id;
	e.placed_template = rec->tmpl;
	oself = self;
	self = e;
	callfunction(e.classname);
	self = oself;
	// spawnfuncs that randomize yaw / start hidden: placed means as-placed
	if (rec->tmpl == 12 && e.classname == "copper ore")
	{
		// copper ore spawns hidden (classname check too: a hand-edited
		// placed_template must never put ore think/state on another ent) on a respawn timer; force visible now
		e.effects = 0;
		e.alpha = 1;
		e.solid = SOLID_SLIDEBOX;
		e.takedamage = DAMAGE_AIM;
		e.health = e.max_health;
		e.cnt = FALSE;
		e.ore_nodrop = FALSE;
		e.ore_idle_expire = time + (180 + random() * 300);
		setmodel(e, e.mdl);
		setsize(e, e.rn_mins, e.rn_maxs);
		e.angles = rec->ang;
		e.SendFlags |= RN_SEND_INIT;
		ResNode_SetState(e, RN_STANDING);
		e.think = ore_idle_check;
		e.nextthink = time + 5;
	}
	// as-placed wins over spawnfuncs that randomize/reset angles (fishing
	// node yaw, ore handled above): re-assert the full placed angles, and
	// the AI ideal facing (set_monster randomizes idealangles_y, so the
	// monster would otherwise turn away from its placed yaw at once)
	e.angles = rec->ang;
	e.idealangles = rec->ang;
	rec->ent = e;
	return e;
};

// Clear every reference other entities hold to e before it is removed:
// a freed edict is reused, so a stale .enemy/.attackers[]/etc would alias
// whatever spawns next (an ally could aggro a player, kill credit could
// land on a fresh entity). Shared with sv_areaedit.qc / sv_playtest.qc.
void(entity e) Placed_ClearRefs =
{
	entity child;
	entity next;
	float ai;
	child = nextent(world);
	while (child)
	{
		next = nextent(child);
		if (child != e)
		{
			if (child.enemy == e)
				child.enemy = world;
			if (child.oldenemy == e)
				child.oldenemy = world;
			if (child.goalentity == e)
				child.goalentity = world;
			if (child.npc_last_talk == e)
				child.npc_last_talk = world;
			if (child.user == e)
				child.user = world;
			if (child.onfire_attacker == e)
				child.onfire_attacker = world;
			if (child.poison_attacker == e)
				child.poison_attacker = world;
			if (child.spar_with == e)
				child.spar_with = world;
			for (ai = 0; ai < 8; ai++)
			{
				if (child.attackers[ai] == e)
					child.attackers[ai] = world;
				if (child.overflow_attackers[ai] == e)
					child.overflow_attackers[ai] = world;
			}
			if (child.classname == "chestloot" && child.owner == e)
				remove(child); // chest loot children are owned by the chest
			else if (child.owner == e)
				child.owner = world;
		}
		child = next;
	}
};

void(placed_rec_t *rec) Placed_DespawnRec =
{
	entity e;
	e = rec->ent;
	rec->ent = world;
	if (!e || e == world)
		return;
	Placed_ClearRefs(e);
	remove(e);
};

placed_rec_t*(float id) Placed_Find =
{
	float i;
	for (i = 0; i < placed_count; i++)
	{
		if (placed_recs[i].id == id)
			return &placed_recs[i];
	}
	return 0;
};

float(vector org) Placed_OrgOk; // defined with the gate helpers below
float(vector ang) Placed_AngOk;
vector(vector ang) Placed_NormAng;

// Parse placed.ent text into records (placed_count must be 0 / records
// already despawned by the caller) and spawn them. Shared by Placed_Load
// and PlaceRestore. placed_next_id / placed_rev only ever move forward,
// so restoring an old backup cannot reissue ids used since. Blocks are
// scanned with parseentitydata (engine parser: quoted braces and comments
// cannot truncate a block the way a naive first-"}" scan did), and every
// record is validated: integer id in exact-float range, template that
// matches the classname, bounded origin/angles. Invalid blocks are
// skipped with a print, never spawned half-parsed.
void(string data) Placed_ParseText =
{
	string block;
	string want_sum;
	float pos;
	float start;
	float end;
	float next;
	float i;
	float v;
	entity probe;
	if (placed_next_id < 1)
		placed_next_id = 1;
	// header: NEXT_ID / CHECKSUM are advisory (hand edits are expected
	// locally), but a huge/NaN header value must not poison id issuance
	i = strstrofs(data, "NEXT_ID=", 0);
	if (i >= 0)
	{
		v = stof(substring(data, i + 8, 16));
		if (v > placed_next_id && v <= 16777216 && v == floor(v))
			placed_next_id = v;
	}
	i = strstrofs(data, "REV=", 0);
	if (i >= 0)
	{
		v = stof(substring(data, i + 4, 16));
		if (v > placed_rev && v <= 16777216 && v == floor(v))
			placed_rev = v;
	}
	pos = 0;
	while (pos < strlen(data))
	{
		probe = spawn();
		next = parseentitydata(probe, data, pos);
		if (next <= pos)
		{
			removeinstant(probe);
			break;
		}
		// block span: first '{' at a line start at/after pos (a '{' inside
		// a leading comment is not the block), clamped to the closing '}'
		start = strstrofs(data, "{", pos);
		while (start >= 0 && start < next && start > pos &&
			substring(data, start - 1, 1) != "\n")
			start = strstrofs(data, "{", start + 1);
		if (start < pos || start >= next)
			start = pos;
		end = next;
		while (end > start && substring(data, end - 1, 1) != "}")
			end--;
		block = substring(data, start, end - start);
		pos = next;
		if (!probe.classname)
		{
			removeinstant(probe);
			continue;
		}
		if (placed_count >= PLACED_MAX)
		{
			print("Placed: placed.ent exceeds PLACED_MAX, extra entities ignored\n");
			removeinstant(probe);
			break;
		}
		if (!Placed_ClassOk(probe.classname))
		{
			print(strcat("Placed: skipping non-placeable classname ", probe.classname, " in placed.ent\n"));
			removeinstant(probe);
			continue;
		}
		if (!Placed_OrgOk(probe.origin) || !Placed_AngOk(probe.angles))
		{
			print(strcat("Placed: skipping ", probe.classname, " with out-of-bounds origin/angles in placed.ent\n"));
			removeinstant(probe);
			continue;
		}
		if (probe.placed_id <= 0)
			probe.placed_id = placed_next_id;
		if (probe.placed_id != floor(probe.placed_id) || probe.placed_id > 16777216)
		{
			print(sprintf("Placed: skipping bad placed_id %g in placed.ent\n", probe.placed_id));
			removeinstant(probe);
			continue;
		}
		if (Placed_Find(probe.placed_id))
		{
			print(sprintf("Placed: duplicate placed_id %g in placed.ent, skipping\n", probe.placed_id));
			removeinstant(probe);
			continue;
		}
		placed_recs[placed_count].id = probe.placed_id;
		placed_recs[placed_count].tmpl = probe.placed_template;
		if (!Placed_TemplateOk(placed_recs[placed_count].tmpl) ||
			placed_templates[placed_recs[placed_count].tmpl].classname != probe.classname)
		{
			// hand-edited/missing/mismatched placed_template: infer from
			// classname (a mismatched template would mislabel the record
			// and could put template-specific spawn forcing on the wrong ent)
			for (i = 0; i < placed_templates.length; i++)
			{
				if (Placed_TemplateOk(i))
				{
					if (placed_templates[i].classname == probe.classname)
					{
						placed_recs[placed_count].tmpl = i;
						break;
					}
				}
			}
		}
		placed_recs[placed_count].org = probe.origin;
		placed_recs[placed_count].ang = Placed_NormAng(probe.angles);
		placed_recs[placed_count].keys = Placed_StripManaged(block);
		placed_recs[placed_count].ent = world;
		if (probe.placed_id >= placed_next_id)
			placed_next_id = probe.placed_id + 1;
		removeinstant(probe);
		Placed_SpawnRec(&placed_recs[placed_count]);
		placed_count++;
	}
	// checksum is a tripwire only: warn, never refuse (hand edits are normal)
	i = strstrofs(data, "CHECKSUM=", 0);
	if (i >= 0)
	{
		want_sum = substring(data, i + 9, 64);
		data = "";
		for (i = 0; i < placed_count; i++)
			data = strcat(data, Placed_BlockText(&placed_recs[i]));
		if (digest_hex("SHA2-256", data) != want_sum)
			print("Placed: placed.ent checksum differs (hand-edited or older format), loaded anyway\n");
	}
	print(sprintf("Placed: %g entities loaded from placed.ent text\n", placed_count));
};

// Load placed.ent after the repo Elderfen ents (overworld only, caller gates).
void() Placed_Load =
{
	string data;
	if (placed_loaded)
		return;
	placed_loaded = TRUE;
	data = ReadFileToString(PLACED_FILE);
	if (data == "")
	{
		print("Placed: no placed.ent yet (data/data/area_ents/placed.ent), starting empty\n");
		if (placed_next_id < 1)
			placed_next_id = 1;
		return;
	}
	Placed_ParseText(data);
};

string(string keys) Placed_WireKeys =
{
	if (strlen(keys) > PLACED_WIRE_KEYS)
		keys = strcat(substring(keys, 0, PLACED_WIRE_KEYS), "\n// (keys truncated for list packet)\n");
	return keys;
};

float(placed_rec_t *rec) Placed_WireRecBytes =
{
	return PLACED_REC_BASE + strlen(Placed_WireKeys(rec->keys));
};

float(string ack) Placed_ListHeaderBytes =
{
	return PLACED_LIST_HEADER_BASE + strlen(ack) + 1;
};

float(string ack, float total) Placed_ListChunks =
{
	float chunks;
	float idx;
	float n;
	float bytes;
	float size;

	chunks = 0;
	idx = 0;
	while (idx < total)
	{
		bytes = Placed_ListHeaderBytes((chunks == 0) ? ack : "");
		n = 0;
		while (idx + n < total && n < PLACED_CHUNK)
		{
			size = Placed_WireRecBytes(&placed_recs[idx + n]);
			if (n > 0 && bytes + size > PLACED_PACKET_BUDGET)
				break;
			n++;
			bytes += size;
		}
		if (n == 0)
			n = 1; // caps above should make this impossible; never stall the loop
		idx += n;
		chunks++;
	}
	if (chunks < 1)
		chunks = 1; // empty list still sends one ack/metadata chunk
	return chunks;
};

// Arm a paced list transfer (Editor_ListPump in sv_areaedit.qc sends at
// most one reliable chunk per client per frame). A newer request replaces
// the pending snapshot; if placed_rev changes mid-transfer the pump
// restarts at chunk 0 so the client never mixes revisions. When the gate
// would refuse (developer off / not overworld) an EMPTY list is armed:
// gate refusals are reachable by any client on the live server, and they
// must neither leak the placed set nor amplify one small event into dozens
// of list packets.
void(entity player, string ack) Placed_SendList =
{
	float total;
	if (!Net_IsClient(player))
		return;
	if (strlen(ack) > PLACED_WIRE_ACK)
		ack = substring(ack, 0, PLACED_WIRE_ACK);
	total = placed_count;
	if (cvar("developer") <= 0 || !Area_IsOverworld())
		total = 0;
	player.placed_list_ack = ack;
	player.placed_list_total = total;
	player.placed_list_rev = placed_rev;
	player.placed_list_chunk = 0;
	player.placed_list_idx = 0;
	player.placed_list_chunks = Placed_ListChunks(ack, total);
	player.placed_list_active = TRUE;
};

// Send at most one CSQC_PLACED chunk for this player. Returns TRUE if a
// packet was written.
float(entity player) Placed_SendChunk =
{
	float c;
	float n;
	float i;
	float idx;
	float total;
	float chunks;
	float bytes;
	float size;
	placed_rec_t *rec;
	vector org;
	string ack;
	string keys;

	if (!player.placed_list_active)
		return FALSE;

	// Data changed under a paced transfer: restart from chunk 0.
	if (player.placed_list_rev != placed_rev)
	{
		total = placed_count;
		if (cvar("developer") <= 0 || !Area_IsOverworld())
			total = 0;
		player.placed_list_total = total;
		player.placed_list_rev = placed_rev;
		player.placed_list_chunk = 0;
		player.placed_list_idx = 0;
		player.placed_list_chunks = Placed_ListChunks(player.placed_list_ack, total);
	}

	total = player.placed_list_total;
	c = player.placed_list_chunk;
	idx = player.placed_list_idx;
	chunks = player.placed_list_chunks;
	if (c >= chunks)
	{
		player.placed_list_active = FALSE;
		return FALSE;
	}
	ack = (c == 0) ? player.placed_list_ack : "";
	bytes = Placed_ListHeaderBytes(ack);
	n = 0;
	while (idx + n < total && n < PLACED_CHUNK)
	{
		size = Placed_WireRecBytes(&placed_recs[idx + n]);
		if (n > 0 && bytes + size > PLACED_PACKET_BUDGET)
			break;
		n++;
		bytes += size;
	}
	if (n == 0 && idx < total)
		n = 1; // invariant above should prevent this; guarantee progress

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_PLACED);
	WriteString(MSG_MULTICAST, ack);
	WriteShort(MSG_MULTICAST, c);
	WriteShort(MSG_MULTICAST, chunks);
	WriteByte(MSG_MULTICAST, n);
	for (i = 0; i < n; i++)
	{
		rec = &placed_recs[idx + i];
		org = rec->org;
		if (rec->ent)
		{
			if (rec->ent != world)
				org = rec->ent.origin;
		}
		keys = Placed_WireKeys(rec->keys);
		WriteFloat(MSG_MULTICAST, rec->id);
		WriteByte(MSG_MULTICAST, rec->tmpl);
		WriteCoord(MSG_MULTICAST, org_x);
		WriteCoord(MSG_MULTICAST, org_y);
		WriteCoord(MSG_MULTICAST, org_z);
		WriteFloat(MSG_MULTICAST, rec->ang.y);
		WriteFloat(MSG_MULTICAST, rec->ang.x);
		WriteFloat(MSG_MULTICAST, rec->ang.z);
		WriteString(MSG_MULTICAST, keys);
	}
	multicast('0 0 0', MULTICAST_ONE_R);

	idx += n;
	c++;
	player.placed_list_idx = idx;
	player.placed_list_chunk = c;
	if (c >= chunks)
		player.placed_list_active = FALSE;
	return TRUE;
};

// Gate shared by every placement op. Returns "" if allowed, else the reason.
// NOTE: no classname/loggedin check here, unlike gameplay CSEv handlers.
// Local editing runs with server developer > 0, and PutClientInServer
// returns immediately in developer mode (sv_player.qc), so PlayerSpawn
// never runs: the editor client keeps its engine-default classname and
// loggedin == 0. Requiring "player"/loggedin made placement impossible
// in exactly the setup it exists for ("Placed: not a player"). The trust
// boundary is server developer (never on live) + a real client sender.
string(entity player) Placed_Gate =
{
	if (!Net_IsClient(player))
		return "Placed: not a player";
	if (cvar("developer") <= 0)
		return "Placed: server developer is 0 (local editing only)";
	if (!Area_IsOverworld())
		return "Placed: overworld only, dungeons are self-contained";
	return "";
};

float(entity player) Placed_FloodOk =
{
	// a stale timestamp from before a map restart (time resets, the
	// client entity/field may not) must not lock the editor out
	if (player.place_next > time && player.place_next < time + 1)
		return FALSE;
	player.place_next = time + 0.15;
	return TRUE;
};

float(vector org) Placed_OrgOk =
{
	if (org_x != org_x || org_y != org_y || org_z != org_z)
		return FALSE; // NaN
	if (org_x < -30000 || org_x > 64000 || fabs(org_y) > 30000 || fabs(org_z) > 10000)
		return FALSE;
	return TRUE;
};

float(float yaw) Placed_NormYaw =
{
	while (yaw >= 360)
		yaw -= 360;
	while (yaw < 0)
		yaw += 360;
	return yaw;
};

// pitch/roll into [-180, 180), yaw into [0, 360)
vector(vector ang) Placed_NormAng =
{
	while (ang_x >= 180)
		ang_x -= 360;
	while (ang_x < -180)
		ang_x += 360;
	while (ang_z >= 180)
		ang_z -= 360;
	while (ang_z < -180)
		ang_z += 360;
	ang_y = Placed_NormYaw(ang_y);
	return ang;
};

float(vector ang) Placed_AngOk =
{
	if (ang_x != ang_x || ang_y != ang_y || ang_z != ang_z)
		return FALSE; // NaN
	if (fabs(ang_x) > 3600 || fabs(ang_y) > 3600 || fabs(ang_z) > 3600)
		return FALSE;
	return TRUE;
};

// Warnings (not blocks) for NPC templates: duplicate netname / no dialogue.
string(float tmpl) Placed_NpcWarning =
{
	string npcname;
	entity e;
	float f;
	if (tmpl > 3)
		return "";
	npcname = "Keldran";
	if (tmpl == 1)
		npcname = "Chadvar";
	if (tmpl == 2)
		npcname = "Halvar";
	if (tmpl == 3)
		npcname = "Barber";
	f = fopen(strcat("npc/", npcname, "_d.txt"), FILE_READ);
	if (f < 0)
		return strcat(" (warning: no dialogue file npc/", npcname, "_d.txt)");
	fclose(f);
	e = find(world, classname, "npc");
	while (e)
	{
		if (e.netname == npcname)
			return strcat(" (warning: another ", npcname, " already exists)");
		e = find(e, classname, "npc");
	}
	return "";
};

void(float tmpl, vector org, vector ang) CSEv_PlaceEnt_fvv =
{
	string why;
	placed_rec_t *rec;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	tmpl = floor(tmpl);
	if (!Placed_TemplateOk(tmpl))
	{
		Placed_SendList(self, "Placed: that template cannot be placed live (prop = local insert/export)");
		return;
	}
	if (!Placed_OrgOk(org) || !Placed_AngOk(ang))
	{
		Placed_SendList(self, "Placed: origin/angles out of bounds");
		return;
	}
	// no distance-from-body check: editor camera flies independently of the
	// unspawned developer body; Placed_OrgOk bounds + developer gate apply
	if (placed_count >= PLACED_MAX)
	{
		Placed_SendList(self, "Placed: placed.ent is full (1000)");
		return;
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, "Placed: placed.ent is not writable, nothing placed");
		return;
	}
	rec = &placed_recs[placed_count];
	rec->id = placed_next_id;
	placed_next_id++;
	rec->tmpl = tmpl;
	rec->org = org;
	rec->ang = Placed_NormAng(ang);
	rec->keys = placed_templates[tmpl].keys;
	rec->ent = world;
	placed_count++;
	if (!Placed_SpawnRec(rec))
	{
		placed_count--;
		Placed_SendList(self, "Placed: spawn failed");
		return;
	}
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("Placed %s #%g but SAVE FAILED - check data/data/area_ents/placed.ent is writable", placed_templates[tmpl].label, rec->id));
		return;
	}
	print(sprintf("Placed: %s #%g at %v angles %v\n", placed_templates[tmpl].label, rec->id, org, rec->ang));
	Placed_SendList(self, strcat(sprintf("Placed %s #%g", placed_templates[tmpl].label, rec->id), Placed_NpcWarning(tmpl)));
};

void(float id, vector org, vector ang) CSEv_PlaceMove_fvv =
{
	string why;
	placed_rec_t *rec;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	rec = Placed_Find(id);
	if (!rec)
	{
		Placed_SendList(self, sprintf("Placed: no placed entity #%g", id));
		return;
	}
	if (!Placed_OrgOk(org) || !Placed_AngOk(ang))
	{
		Placed_SendList(self, "Placed: origin/angles out of bounds");
		return;
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, "Placed: placed.ent is not writable, not moved");
		return;
	}
	// no distance-from-body check: editor camera flies independently of the
	// unspawned developer body; Placed_OrgOk bounds + developer gate apply
	rec->org = org;
	rec->ang = Placed_NormAng(ang);
	Placed_DespawnRec(rec);
	if (!Placed_SpawnRec(rec))
	{
		Placed_Save();
		Placed_SendList(self, sprintf("Moved #%g (saved) but RESPAWN FAILED - it will return on restart", id));
		return;
	}
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("Moved #%g but SAVE FAILED", id));
		return;
	}
	Placed_SendList(self, sprintf("Moved %s #%g", Placed_Label(rec->tmpl), id));
};

void(float id) CSEv_PlaceDelete_f =
{
	string why;
	placed_rec_t *rec;
	float idx;
	float i;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	rec = Placed_Find(id);
	if (!rec)
	{
		Placed_SendList(self, sprintf("Placed: no placed entity #%g", id));
		return;
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, "Placed: placed.ent is not writable, not deleted");
		return;
	}
	idx = rec - placed_recs;
	Placed_DespawnRec(rec);
	for (i = idx; i + 1 < placed_count; i++)
		placed_recs[i] = placed_recs[i + 1];
	placed_count--;
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("Deleted #%g but SAVE FAILED", id));
		return;
	}
	Placed_SendList(self, sprintf("Deleted placed #%g", id));
};

//--- inspector key editing (PlaceSetKey) -----------------------------------
// Whitelist: the client never supplies an entity string, only one key/value
// pair, and only keys that are safe + meaningful to tweak live. classname /
// origin / angles / placed_* are managed and refused. Numeric ranges are
// generous (a 300hp bandit, a level 50 guard) but bounded so a typo cannot
// save NaN/huge values into placed.ent.

float(string s) Placed_IsNumber =
{
	float i;
	float digits;
	float dots;
	if (s == "")
		return FALSE;
	for (i = 0; i < strlen(s); i++)
	{
		if (s[i] >= '0' && s[i] <= '9')
		{
			digits++;
			continue;
		}
		if (s[i] == '.' && dots == 0 && i > 0)
		{
			dots++;
			continue;
		}
		if (s[i] == '-' && i == 0)
			continue;
		return FALSE;
	}
	return digits > 0;
};

// "" if key/value may be set, else the refusal reason.
string(string key, string value) Placed_KeyCheck =
{
	float v;
	float lo;
	float hi;
	float numeric;
	float i;
	if (strlen(key) > 32)
		return "Placed: key too long";
	if (strlen(value) > 96)
		return "Placed: value too long";
	// braces would truncate the block for any brace-scanning reader and
	// control chars cannot round-trip either; refuse the lot
	if (strstrofs(value, "\"", 0) >= 0 || strstrofs(value, "\\", 0) >= 0 ||
		strstrofs(value, "{", 0) >= 0 || strstrofs(value, "}", 0) >= 0)
		return "Placed: quote/backslash/brace cannot round-trip in entity data";
	for (i = 0; i < strlen(value); i++)
	{
		if (value[i] < 32 || value[i] == 127)
			return "Placed: control characters cannot round-trip in entity data";
	}
	// string keys
	if (key == "displayname" || key == "netname" || key == "monster_id" ||
		key == "loottable" || key == "main_hand" || key == "off_hand" ||
		key == "gender" || key == "model" || key == "spell_name" || key == "color" ||
		key == "target" || key == "targetname")
	{
		if (value == "")
			return strcat("Placed: ", key, " cannot be empty");
		if (key == "loottable")
		{
			// becomes ltb/<name>.ltb at loot time: bare name only
			if (strstrofs(value, "/", 0) >= 0 || strstrofs(value, "\\", 0) >= 0 ||
				strstrofs(value, "..", 0) >= 0)
				return "Placed: loottable must be a bare table name";
		}
		if (key == "color")
		{
			// dynamic-light colour: three numbers 0-2 (values >1 are HDR-ish, town uses 1 0.333 0)
			vector c;
			c = stov(value);
			if (tokenize(value) != 3 || !Placed_IsNumber(argv(0)) || !Placed_IsNumber(argv(1)) || !Placed_IsNumber(argv(2)))
				return "Placed: color must be three numbers, e.g. 1 0.333 0";
			if (c_x < 0 || c_x > 2 || c_y < 0 || c_y > 2 || c_z < 0 || c_z > 2)
				return "Placed: color components must be 0-2";
		}
		if (key == "model")
		{
			if (substring(value, 0, 7) != "models/" && substring(value, 0, 5) != "bsps/")
				return "Placed: model must start with models/ or bsps/";
			if (strstrofs(value, "..", 0) >= 0)
				return "Placed: model must not contain ..";
		}
		return "";
	}
	// numeric keys: key -> [lo, hi]
	numeric = TRUE;
	lo = 0;
	hi = 0;
	if (key == "max_health") { lo = 1; hi = 100000; }
	else if (key == "level") { lo = 0; hi = 200; }
	else if (key == "type") { lo = 0; hi = 3; }
	else if (key == "exp" || key == "exp_min" || key == "gold" || key == "gold_min") { lo = 0; hi = 1000000; }
	else if (key == "attack_power_min" || key == "attack_power_max") { lo = 0; hi = 10000; }
	else if (key == "attack_speed") { lo = 0.05; hi = 10; }
	else if (key == "attack_length") { lo = 1; hi = 500; }
	else if (key == "attack_type") { lo = 0; hi = 5; }
	else if (key == "speed") { lo = 0; hi = 200; }
	else if (key == "turn_speed") { lo = 0; hi = 360; }
	else if (key == "respawn_finished") { lo = 0; hi = 86400; }
	else if (key == "dodge_chance" || key == "block_chance") { lo = 0; hi = 0.95; }
	else if (key == "canbackstab" || key == "dodge_style") { lo = 0; hi = 1; }
	else if (key == "sight_range" || key == "ai_leash_dist" || key == "ai_move_dist") { lo = 0; hi = 10000; }
	else if (key == "scale") { lo = 0.1; hi = 10; }
	else if (key == "light_lev") { lo = 0; hi = 4000; }
	else if (key == "style") { lo = 0; hi = 11; }
	else if (key == "spawnflags") { lo = 0; hi = 3; }
	else if (key == "part_vfx") { lo = 0; hi = 1; }
	else if (key == "blockvalue") { lo = 0; hi = 1000; }
	else if (key == "spell_power_min" || key == "spell_power_max") { lo = 0; hi = 10000; }
	else if (key == "spell_range") { lo = 0; hi = 10000; }
	else if (key == "spell_cooldown" || key == "spell_cast_time") { lo = 0; hi = 600; }
	else if (key == "alpha") { lo = 0; hi = 1; }
	else
		numeric = FALSE;
	if (!numeric)
		return strcat("Placed: key ", key, " is not editable live (hand-edit placed.ent instead)");
	if (!Placed_IsNumber(value))
		return strcat("Placed: ", key, " must be a number");
	v = stof(value);
	// whole-number keys: a fractional type/level/spawnflags would save
	// fine and then fall through every == comparison in the spawnfuncs
	if (key == "level" || key == "type" || key == "exp" || key == "exp_min" ||
		key == "gold" || key == "gold_min" || key == "attack_power_min" ||
		key == "attack_power_max" || key == "attack_type" ||
		key == "respawn_finished" || key == "canbackstab" || key == "dodge_style" ||
		key == "light_lev" || key == "style" || key == "spawnflags" ||
		key == "part_vfx" || key == "blockvalue" ||
		key == "spell_power_min" || key == "spell_power_max")
	{
		if (v != floor(v))
			return strcat("Placed: ", key, " must be a whole number");
	}
	if (v != v || v < lo || v > hi)
		return sprintf("Placed: %s must be %g-%g", key, lo, hi);
	return "";
};

// current value of key in a rec's key text, "" if absent. The LAST line
// wins, matching parseentitydata applying fields in order, so a
// hand-edited duplicate cannot make the inspector/min-max check read a
// stale first value while the spawn uses the second.
string(string keys, string key) Placed_GetKey =
{
	string line;
	string out;
	float pos;
	float nl;
	out = "";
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
		if (Placed_ParseLine(line))
		{
			if (strtolower(placed_tok_key) == key)
				out = placed_tok_val;
		}
	}
	return out;
};

// key text with key set to value: the first matching line keeps its style
// and trailing comment (only the value token is replaced), later duplicate
// lines for the key are dropped (they would win at parse time and undo
// the edit), a missing key is appended.
string(string keys, string key, string value) Placed_SetKeyText =
{
	string out;
	string line;
	float pos;
	float nl;
	float done;
	out = "";
	done = FALSE;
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
		if (line == "")
			continue;
		if (Placed_ParseLine(line) && strtolower(placed_tok_key) == key)
		{
			if (!done)
			{
				out = strcat(out, substring(line, 0, placed_tok_val_start),
					"\"", value, "\"", substring(line, placed_tok_val_end, -1), "\n");
				done = TRUE;
			}
			continue; // duplicate: dropped
		}
		out = strcat(out, line, "\n");
	}
	if (!done)
		out = strcat(out, "\"", key, "\" \"", value, "\"\n");
	return out;
};

// "" if setting key=value keeps its min/max pair sane against the other
// half already in keys, else the refusal. Both directions (raising a min
// past the max AND lowering a max under the min), all four pairs.
// Shared with sv_areaedit.qc.
string(string keys, string key, string value) Placed_PairCheck =
{
	string minkey;
	string maxkey;
	string other;
	minkey = "";
	maxkey = "";
	if (key == "attack_power_min" || key == "attack_power_max")
	{
		minkey = "attack_power_min";
		maxkey = "attack_power_max";
	}
	else if (key == "gold_min" || key == "gold")
	{
		minkey = "gold_min";
		maxkey = "gold";
	}
	else if (key == "exp_min" || key == "exp")
	{
		minkey = "exp_min";
		maxkey = "exp";
	}
	else if (key == "spell_power_min" || key == "spell_power_max")
	{
		minkey = "spell_power_min";
		maxkey = "spell_power_max";
	}
	else
		return "";
	other = Placed_GetKey(keys, (key == minkey) ? maxkey : minkey);
	if (other == "")
		return "";
	if (key == minkey && stof(value) > stof(other))
		return sprintf("Placed: %s cannot exceed %s (%s)", key, maxkey, other);
	if (key == maxkey && stof(value) < stof(other))
		return sprintf("Placed: %s cannot be below %s (%s)", key, minkey, other);
	return "";
};

void(float id, string key, string value) CSEv_PlaceSetKey_fss =
{
	string why;
	string oldkeys;
	placed_rec_t *rec;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	rec = Placed_Find(id);
	if (!rec)
	{
		Placed_SendList(self, sprintf("Placed: no placed entity #%g", id));
		return;
	}
	why = Placed_KeyCheck(key, value);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	why = Placed_PairCheck(rec->keys, key, value);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, "Placed: placed.ent is not writable, key not set");
		return;
	}
	oldkeys = rec->keys;
	rec->keys = Placed_SetKeyText(rec->keys, key, value);
	Placed_DespawnRec(rec);
	if (!Placed_SpawnRec(rec))
	{
		rec->keys = oldkeys;
		Placed_SpawnRec(rec);
		Placed_SendList(self, sprintf("Placed: setting %s broke spawn, reverted", key));
		return;
	}
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("Set #%g %s = %s but SAVE FAILED", id, key, value));
		return;
	}
	print(sprintf("Placed: #%g %s = %s\n", id, key, value));
	Placed_SendList(self, sprintf("Set %s #%g %s = %s (respawned, saved)", Placed_Label(rec->tmpl), id, key, value));
};

void() CSEv_PlaceList =
{
	string why;
	why = Placed_Gate(self);
	if (why != "")
	{
		// still send the list shape so the client markers clear / status shows
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	Placed_SendList(self, sprintf("Placed: %g live entities (data/data/area_ents/placed.ent)", placed_count));
};

//--- batch placement / move / delete --------------------------------------
// One CSEv carries up to 128 lines; every line is validated before any
// record changes, then the whole batch spawns/moves/deletes with ONE
// Placed_Save + ONE Placed_SendList. The ack rides the list ack string:
// "PlacedBatch <nonce> <n> <ids...>" / "PlacedBatchMove <nonce> <n>" /
// "PlacedBatchDelete <nonce> <n>", or "<Verb> <nonce> 0 <reason>" on
// refusal (including gate/flood refusals, so the client never waits on a
// batch that will not land). Nonce is echoed with %g: keep it an integer
// below 2^24 for exact float round-trip.

#define PLACED_BATCH_MAX 128
static float batch_tmpl[PLACED_BATCH_MAX];
static float batch_src[PLACED_BATCH_MAX]; // src placed_id to clone keys from, 0 = template keys
static float batch_id[PLACED_BATCH_MAX];
static vector batch_org[PLACED_BATCH_MAX];
static vector batch_ang[PLACED_BATCH_MAX];
static string batch_why;

// Next non-empty line of s at/after pos; returns "" and sets batch_pos to
// strlen(s) at the end. (QC has no string refs, hence the global cursor.)
static float batch_pos;
string(string s) Placed_BatchLine =
{
	string line;
	float nl;
	while (batch_pos < strlen(s))
	{
		nl = strstrofs(s, "\n", batch_pos);
		if (nl < 0)
		{
			line = substring(s, batch_pos, -1);
			batch_pos = strlen(s);
		}
		else
		{
			line = substring(s, batch_pos, nl - batch_pos);
			batch_pos = nl + 1;
		}
		if (line != "")
			return line;
	}
	return "";
};

// Parse "a b c ..." numeric tokens of one line into batch_* slot n.
// mode 0 = place (tmpl src_id x y z pitch yaw roll, 8 tokens),
// mode 1 = move (id x y z pitch yaw roll, 7 tokens),
// mode 2 = delete (id, 1 token). FALSE + batch_why on any bad token.
float(string line, float n, float mode) Placed_BatchParseLine =
{
	float want;
	float i;
	float v[8];
	if (strlen(line) > 256)
	{
		batch_why = sprintf("line %g: too long", n + 1);
		return FALSE;
	}
	want = 8;
	if (mode == 1)
		want = 7;
	if (mode == 2)
		want = 1;
	if (tokenize(line) != want)
	{
		batch_why = sprintf("line %g: want %g numbers", n + 1, want);
		return FALSE;
	}
	for (i = 0; i < want; i++)
	{
		if (!Placed_IsNumber(argv(i)))
		{
			batch_why = sprintf("line %g: '%s' is not a number", n + 1, substring(argv(i), 0, 32));
			return FALSE;
		}
		v[i] = stof(argv(i));
	}
	if (mode == 0)
	{
		if (v[0] != floor(v[0]) || v[1] != floor(v[1]) || v[1] < 0)
		{
			batch_why = sprintf("line %g: tmpl/src_id must be integers, src_id >= 0", n + 1);
			return FALSE;
		}
		batch_tmpl[n] = v[0];
		batch_src[n] = v[1];
		batch_org[n] = [v[2], v[3], v[4]];
		batch_ang[n] = [v[5], v[6], v[7]];
	}
	else if (mode == 1)
	{
		if (v[0] != floor(v[0]) || v[0] <= 0)
		{
			batch_why = sprintf("line %g: id must be a positive integer", n + 1);
			return FALSE;
		}
		batch_id[n] = v[0];
		batch_org[n] = [v[1], v[2], v[3]];
		batch_ang[n] = [v[4], v[5], v[6]];
	}
	else
	{
		if (v[0] != floor(v[0]) || v[0] <= 0)
		{
			batch_why = sprintf("line %g: id must be a positive integer", n + 1);
			return FALSE;
		}
		batch_id[n] = v[0];
	}
	if (mode != 2)
	{
		if (!Placed_OrgOk(batch_org[n]) || !Placed_AngOk(batch_ang[n]))
		{
			batch_why = sprintf("line %g: origin/angles out of bounds", n + 1);
			return FALSE;
		}
		batch_ang[n] = Placed_NormAng(batch_ang[n]);
	}
	return TRUE;
};

// Parse all lines; returns count, or -1 with batch_why set.
float(string lines, float mode) Placed_BatchParse =
{
	string line;
	float n;
	n = 0;
	batch_pos = 0;
	batch_why = "";
	while (1)
	{
		line = Placed_BatchLine(lines);
		if (line == "")
			break;
		if (n >= PLACED_BATCH_MAX)
		{
			batch_why = sprintf("batch over %g lines", PLACED_BATCH_MAX);
			return -1;
		}
		if (!Placed_BatchParseLine(line, n, mode))
			return -1;
		n++;
	}
	if (n == 0)
	{
		batch_why = "empty batch";
		return -1;
	}
	return n;
};

void(float nonce, string lines) CSEv_PlaceBatch_fs =
{
	string why;
	string ack;
	float n;
	float i;
	float base;
	placed_rec_t *rec;
	placed_rec_t *src;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, sprintf("PlacedBatch %g 0 %s", nonce, why));
		return;
	}
	if (!Placed_FloodOk(self))
	{
		Placed_SendList(self, sprintf("PlacedBatch %g 0 flood, retry", nonce));
		return;
	}
	n = Placed_BatchParse(lines, 0);
	if (n < 0)
	{
		Placed_SendList(self, sprintf("PlacedBatch %g 0 %s", nonce, batch_why));
		return;
	}
	if (placed_count + n > PLACED_MAX)
	{
		Placed_SendList(self, sprintf("PlacedBatch %g 0 placed.ent is full (1000)", nonce));
		return;
	}
	// validate all before spawning any
	for (i = 0; i < n; i++)
	{
		if (batch_src[i] > 0)
		{
			src = Placed_Find(batch_src[i]);
			if (!src)
			{
				Placed_SendList(self, sprintf("PlacedBatch %g 0 line %g: no placed entity #%g to clone", nonce, i + 1, batch_src[i]));
				return;
			}
			if (batch_tmpl[i] >= 0 && batch_tmpl[i] != src->tmpl)
			{
				Placed_SendList(self, sprintf("PlacedBatch %g 0 line %g: tmpl %g does not match src #%g tmpl %g", nonce, i + 1, batch_tmpl[i], batch_src[i], src->tmpl));
				return;
			}
			batch_tmpl[i] = src->tmpl;
		}
		if (!Placed_TemplateOk(batch_tmpl[i]))
		{
			Placed_SendList(self, sprintf("PlacedBatch %g 0 line %g: template %g cannot be placed live", nonce, i + 1, batch_tmpl[i]));
			return;
		}
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, sprintf("PlacedBatch %g 0 placed.ent is not writable", nonce));
		return;
	}
	base = placed_count;
	ack = sprintf("PlacedBatch %g %g", nonce, n);
	for (i = 0; i < n; i++)
	{
		rec = &placed_recs[placed_count];
		rec->id = placed_next_id;
		placed_next_id++;
		rec->tmpl = batch_tmpl[i];
		rec->org = batch_org[i];
		rec->ang = batch_ang[i];
		if (batch_src[i] > 0)
			rec->keys = Placed_Find(batch_src[i])->keys; // clone keys from src
		else
			rec->keys = placed_templates[batch_tmpl[i]].keys;
		rec->ent = world;
		placed_count++;
		ack = strcat(ack, sprintf(" %g", rec->id));
		if (!Placed_SpawnRec(rec))
		{
			// roll the whole batch back; ids stay consumed (never reissued)
			float j;
			for (j = base; j < placed_count; j++)
				Placed_DespawnRec(&placed_recs[j]);
			placed_count = base;
			Placed_SendList(self, sprintf("PlacedBatch %g 0 line %g: spawn failed, batch rolled back", nonce, i + 1));
			return;
		}
	}
	if (!Placed_Save())
	{
		Placed_SendList(self, strcat(ack, " SAVE FAILED"));
		return;
	}
	print(sprintf("Placed: batch of %g placed (nonce %g)\n", n, nonce));
	Placed_SendList(self, ack);
};

void(float nonce, string lines) CSEv_PlaceBatchMove_fs =
{
	string why;
	float n;
	float i;
	float j;
	float failed;
	placed_rec_t *rec;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, sprintf("PlacedBatchMove %g 0 %s", nonce, why));
		return;
	}
	if (!Placed_FloodOk(self))
	{
		Placed_SendList(self, sprintf("PlacedBatchMove %g 0 flood, retry", nonce));
		return;
	}
	n = Placed_BatchParse(lines, 1);
	if (n < 0)
	{
		Placed_SendList(self, sprintf("PlacedBatchMove %g 0 %s", nonce, batch_why));
		return;
	}
	for (i = 0; i < n; i++)
	{
		if (!Placed_Find(batch_id[i]))
		{
			Placed_SendList(self, sprintf("PlacedBatchMove %g 0 line %g: no placed entity #%g", nonce, i + 1, batch_id[i]));
			return;
		}
		for (j = 0; j < i; j++)
		{
			if (batch_id[j] == batch_id[i])
			{
				Placed_SendList(self, sprintf("PlacedBatchMove %g 0 line %g: duplicate id #%g", nonce, i + 1, batch_id[i]));
				return;
			}
		}
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, sprintf("PlacedBatchMove %g 0 placed.ent is not writable", nonce));
		return;
	}
	failed = 0;
	for (i = 0; i < n; i++)
	{
		rec = Placed_Find(batch_id[i]);
		rec->org = batch_org[i];
		rec->ang = batch_ang[i];
		Placed_DespawnRec(rec);
		if (!Placed_SpawnRec(rec))
			failed++;
	}
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("PlacedBatchMove %g %g SAVE FAILED", nonce, n));
		return;
	}
	if (failed)
		Placed_SendList(self, sprintf("PlacedBatchMove %g %g (%g respawn failed)", nonce, n, failed));
	else
		Placed_SendList(self, sprintf("PlacedBatchMove %g %g", nonce, n));
};

void(float nonce, string lines) CSEv_PlaceBatchDelete_fs =
{
	string why;
	float n;
	float i;
	float j;
	float w;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 %s", nonce, why));
		return;
	}
	if (!Placed_FloodOk(self))
	{
		Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 flood, retry", nonce));
		return;
	}
	n = Placed_BatchParse(lines, 2);
	if (n < 0)
	{
		Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 %s", nonce, batch_why));
		return;
	}
	for (i = 0; i < n; i++)
	{
		if (!Placed_Find(batch_id[i]))
		{
			Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 line %g: no placed entity #%g", nonce, i + 1, batch_id[i]));
			return;
		}
		for (j = 0; j < i; j++)
		{
			if (batch_id[j] == batch_id[i])
			{
				Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 line %g: duplicate id #%g", nonce, i + 1, batch_id[i]));
				return;
			}
		}
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, sprintf("PlacedBatchDelete %g 0 placed.ent is not writable", nonce));
		return;
	}
	for (i = 0; i < n; i++)
		Placed_DespawnRec(Placed_Find(batch_id[i]));
	w = 0;
	for (i = 0; i < placed_count; i++)
	{
		float drop;
		drop = FALSE;
		for (j = 0; j < n; j++)
		{
			if (batch_id[j] == placed_recs[i].id)
				drop = TRUE;
		}
		if (!drop)
		{
			placed_recs[w] = placed_recs[i];
			w++;
		}
	}
	placed_count = w;
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("PlacedBatchDelete %g %g SAVE FAILED", nonce, n));
		return;
	}
	Placed_SendList(self, sprintf("PlacedBatchDelete %g %g", nonce, n));
};

//--- editor teleport + backup restore -------------------------------------

// Move the editor body. Developer + real client only; deliberately NOT
// overworld-gated (unlike Placed_Gate) so the body can be positioned in a
// dungeon too. Trust model unchanged: server developer never runs live.
void(vector org, vector ang) CSEv_EditorTeleport_vv =
{
	if (!Net_IsClient(self))
		return;
	if (!Placed_FloodOk(self))
		return;
	if (cvar("developer") <= 0)
	{
		sprint(self, PRINT_HIGH, "EditorTeleport: server developer is 0 (local editing only)\n");
		return;
	}
	if (!Placed_OrgOk(org) || !Placed_AngOk(ang))
	{
		sprint(self, PRINT_HIGH, "EditorTeleport: origin/angles out of bounds\n");
		return;
	}
	setorigin(self, org);
	self.angles = Placed_NormAng(ang);
	self.fixangle = TRUE;
	self.velocity = '0 0 0';
	sprint(self, PRINT_HIGH, "EditorTeleport ok\n");
};

// Restore a Placed_Backup snapshot as the live placed set. Name is
// validated to the exact backup shape (no path separators possible),
// the backup text is pre-validated before anything is despawned, the
// pre-restore state is force-backed-up first, then the restored set is
// saved as the live placed.ent.
static float restore_ids[PLACED_MAX];
void(string name) CSEv_PlaceRestore_s =
{
	string why;
	string data;
	float i;
	float j;
	float pos;
	float next;
	float blocks;
	entity probe;
	why = Placed_Gate(self);
	if (why != "")
	{
		Placed_SendList(self, why);
		return;
	}
	if (!Placed_FloodOk(self))
		return;
	if (!Placed_BackupNameOk(name))
	{
		Placed_SendList(self, "Placed: bad backup name (want placed-YYYYMMDD-HHMMSS-r<rev>)");
		return;
	}
	data = ReadFileToString(strcat("editor_backups/", name, "/placed.ent"));
	if (data == "")
	{
		Placed_SendList(self, strcat("Placed: no such backup ", name));
		return;
	}
	if (!Placed_SaveWritable())
	{
		Placed_SendList(self, "Placed: placed.ent is not writable, backup not restored");
		return;
	}
	// pre-validate every block before touching the live set: a restore
	// must land whole or not at all, so anything Placed_ParseText would
	// skip (bad classname/id/template/origin, duplicate id) refuses here
	// instead of silently restoring a subset and saving over the rest
	blocks = 0;
	pos = 0;
	while (pos < strlen(data))
	{
		probe = spawn();
		next = parseentitydata(probe, data, pos);
		if (next <= pos)
		{
			removeinstant(probe);
			break;
		}
		pos = next;
		if (!probe.classname)
		{
			removeinstant(probe);
			continue;
		}
		blocks++;
		if (blocks > PLACED_MAX)
		{
			removeinstant(probe);
			Placed_SendList(self, strcat("Placed: backup ", name, " exceeds PLACED_MAX, not restored"));
			return;
		}
		if (!Placed_ClassOk(probe.classname) ||
			!Placed_OrgOk(probe.origin) || !Placed_AngOk(probe.angles))
		{
			removeinstant(probe);
			Placed_SendList(self, strcat("Placed: backup ", name, " has an unplaceable block, not restored"));
			return;
		}
		if (probe.placed_id <= 0 || probe.placed_id != floor(probe.placed_id) ||
			probe.placed_id > 16777216)
		{
			removeinstant(probe);
			Placed_SendList(self, strcat("Placed: backup ", name, " has a bad placed_id, not restored"));
			return;
		}
		for (j = 0; j < blocks - 1; j++)
		{
			if (restore_ids[j] == probe.placed_id)
			{
				removeinstant(probe);
				Placed_SendList(self, strcat("Placed: backup ", name, " has duplicate placed_id, not restored"));
				return;
			}
		}
		restore_ids[blocks - 1] = probe.placed_id;
		removeinstant(probe);
	}
	Placed_Backup(TRUE); // pre-restore state is always snapshotted first
	for (i = 0; i < placed_count; i++)
		Placed_DespawnRec(&placed_recs[i]);
	placed_count = 0;
	Placed_ParseText(data);
	if (!Placed_Save())
	{
		Placed_SendList(self, sprintf("Restored %s (%g entities) but SAVE FAILED", name, placed_count));
		return;
	}
	print(sprintf("Placed: restored backup %s (%g entities)\n", name, placed_count));
	Placed_SendList(self, sprintf("Restored backup %s (%g entities, saved)", name, placed_count));
};
