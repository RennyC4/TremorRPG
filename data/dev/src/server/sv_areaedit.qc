// sv_areaedit.qc - LOCAL editing of EXISTING Elderfen .ent entities (2026-12-17)
//
// Companion to sv_placed.qc (which owns placed.ent). This file owns the
// repo Elderfen entity files: structs/trees/monsters/mining/fish/decor/
// bonfires .ent. sv_areaload.qc registers every block here (file_id, raw
// file text, block span, normalized keys) BEFORE its spawnfunc runs, and
// stamps .area_id on the live entity. Edits are spliced into the raw
// text at the block span and the COMPLETE file is written back to the QC
// data/ sandbox shadow (repo data/data/area_ents/elderfen/<file>.ent),
// preserving the file's existing style and comments outside the edited
// value; the repo seed at data/area_ents/... is never written directly.
// Commit the data/data/ shadow copy, same workflow as placed.ent.
//
// Gate/trust model is identical to sv_placed.qc: server developer > 0
// only (never on the live server) + a real client sender + overworld
// only. The client never supplies an entity string: one whitelisted
// key/value (Placed_KeyCheck + noise* sounds), one origin/yaw move, or
// delete/undelete of a registered record. set_prop records are READ-ONLY
// (BSP sub-entities have no parent link; move/delete would orphan them,
// same reason placed template 9 is not placeable live).
//
// Protocol (client editor_ents.qc):
//   sendevent AreaList     ""     request ack + full area list
//   sendevent AreaSetKey   "ffss" rev, area_id, key, value
//   sendevent AreaMove     "ffvf" rev, area_id, origin, yaw
//                (pitch/roll of the record are preserved; only yaw turns)
//   sendevent AreaDelete   "ff"   rev, area_id (block spliced out of the
//                shadow file, record kept as a tombstone for undelete)
//   sendevent AreaUndelete "ff"   rev, area_id (tombstone block spliced
//                back at its original position, entity respawned)
//   CSQC_AREA (55): string ack, string files_csv, float rev,
//                byte chunk_index, byte chunk_count, byte count, then per
//                ent: float area_id, byte file_id, string classname,
//                coord x/y/z (live origin if spawned, else record),
//                float pitch, float yaw, float roll,
//                byte flags (1 = read-only set_prop, 2 = deleted),
//                string keys (normalized inner key text: "key" "value"
//                lines, keys lowercased, comments stripped)
//   files_csv is the file_id -> name map in order, e.g.
//   "structs.ent,trees.ent,monsters.ent,mining.ent,fish.ent,decor.ent,bonfires.ent"
//
// Rev guard: every mutation must carry the rev from the last CSQC_AREA
// list the client saw; area_rev increments on every successful mutation
// (and on a stale-digest reload). A stale rev is refused and a fresh
// list is sent, so two editor views cannot silently overwrite each other.
//
// Digest stale guard: the SHA-256 of each file's raw text is kept from
// load / last write. Before any write the file is re-read (shadow first,
// seed fallback, exactly as load) and digests compared; a mismatch means
// a hand edit landed under us, so the mutation is refused, that file's
// records + live entities are reloaded from disk, and a fresh list is
// sent for the client to retry against. Writes are atomic (temp file +
// SaveFile_AtomicReplace, keeping a .bak), like every other save here.
//
// Flood limit is separate from Place* (.area_next, 0.15s).

#define AREA_FILES 7
#define AREA_MAX 512 // ~71 ents in the current files; each record is ~16 globals, keep the table lean
#define AREA_CHUNK 16
// sv.multicast is a 2900-byte sizebuf in FTE (SZ_GetSpace overflow aborts
// the engine). Keep every list packet well under that, including the
// truncation note added to long keys and the ack/files header.
#define AREA_PACKET_BUDGET 2600
#define AREA_WIRE_KEYS 1024
#define AREA_WIRE_ACK 1200

typedef struct
{
	string path;
	string name;
	string raw;		// complete current file text (as last read/written)
	string digest;	// SHA-256 hex of raw
	float loaded;
} area_file_t;

// file_id order MUST match LoadArea_Elderfen in sv_areaload.qc:
// 0 structs, 1 trees, 2 monsters, 3 mining, 4 fish, 5 decor, 6 bonfires.
// (No initializer: an initialized struct array is const in fteqcc, and
// raw/digest must be writable. Path/name are filled by AreaEdit_FileBegin
// from the filename sv_areaload actually loaded.)
static area_file_t area_files[AREA_FILES];

typedef struct
{
	float id;		// global area_id, >= 1, never reused this run
	float file_id;
	float start;	// block span [start, end) in area_files[file_id].raw;
	float end;		// deleted: start == end == reinsertion point
	string classname;
	vector org;		// record origin (as in the block)
	vector ang;		// record angles pitch yaw roll (as in the block)
	string keys;	// normalized inner key text (see header)
	string block;	// raw block text, style/comments intact, no trailing \n
	entity ent;		// live entity, world if despawned/deleted
	float deleted;
	float readonly;	// set_prop
} area_rec_t;

static area_rec_t area_recs[AREA_MAX];
static float area_count;
static float area_next_id; // 0 until first register, then >= 1
static float area_rev;

//--- key/value line parsing -------------------------------------------------
// One .ent line in either style:  classname "set_monster" // comment
// or "classname" "misc_tree". Results in globals (QC has no string refs).
static string area_tok_key;
static string area_tok_val;
static float area_tok_val_start; // value token span within the line,
static float area_tok_val_end;	 // quotes included, for style-preserving splice
static float area_tok_quoted;	 // key was quoted

float(string line) Area_ParseLine =
{
	float i;
	float n;
	float start;
	n = strlen(line);
	i = 0;
	while (i < n && (line[i] == ' ' || line[i] == '\t'))
		i++;
	if (i >= n)
		return FALSE;
	if (line[i] == '{' || line[i] == '}')
		return FALSE;
	if (line[i] == '/' && i + 1 < n && line[i + 1] == '/')
		return FALSE;
	area_tok_quoted = FALSE;
	if (line[i] == '"')
	{
		area_tok_quoted = TRUE;
		i++;
		start = i;
		while (i < n && line[i] != '"')
			i++;
		if (i >= n)
			return FALSE;
		area_tok_key = substring(line, start, i - start);
		i++;
	}
	else
	{
		start = i;
		while (i < n && line[i] != ' ' && line[i] != '\t' && line[i] != '"')
			i++;
		area_tok_key = substring(line, start, i - start);
	}
	if (area_tok_key == "")
		return FALSE;
	while (i < n && (line[i] == ' ' || line[i] == '\t'))
		i++;
	if (i >= n)
		return FALSE;
	area_tok_val_start = i;
	if (line[i] == '"')
	{
		i++;
		start = i;
		while (i < n && line[i] != '"')
			i++;
		if (i >= n)
			return FALSE;
		area_tok_val = substring(line, start, i - start);
		i++;
	}
	else
	{
		start = i;
		while (i < n && line[i] != ' ' && line[i] != '\t' && line[i] != '\r')
			i++;
		area_tok_val = substring(line, start, i - start);
	}
	area_tok_val_end = i;
	return TRUE;
};

// Normalized inner key text of a raw block: "key" "value" lines, keys
// lowercased, comments/braces stripped. This is what the inspector sees;
// the raw block (style/comments) is kept separately for write-back.
string(string block) Area_NormalizeKeys =
{
	string out;
	string line;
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
		if (Area_ParseLine(line))
			out = strcat(out, "\"", strtolower(area_tok_key), "\" \"", area_tok_val, "\"\n");
	}
	return out;
};

// Raw block with key set to value. The first matching line keeps its
// exact style and trailing comment (only the value token is replaced);
// later duplicate lines for the key are dropped (parseentitydata applies
// fields in order, so a surviving duplicate would win and undo the edit).
// A missing key is appended before the closing brace in the block's own
// key style.
string(string block, string key, string value) Area_BlockSetKey =
{
	string line;
	string out;
	float pos;
	float nl;
	float line_start;
	float quoted_style;
	float done;
	quoted_style = FALSE;
	done = FALSE;
	out = "";
	pos = 0;
	while (pos < strlen(block))
	{
		line_start = pos;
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
		if (Area_ParseLine(line) && strtolower(area_tok_key) == key)
		{
			if (area_tok_quoted)
				quoted_style = TRUE;
			if (!done)
			{
				out = strcat(out, substring(block, line_start, area_tok_val_start),
					"\"", value, "\"", substring(line, area_tok_val_end, -1));
				if (nl >= 0)
					out = strcat(out, "\n");
				done = TRUE;
			}
			continue; // duplicate: dropped
		}
		if (Area_ParseLine(line) && area_tok_quoted)
			quoted_style = TRUE;
		out = strcat(out, line);
		if (nl >= 0)
			out = strcat(out, "\n");
	}
	if (done)
		return out;
	// append before the closing brace
	out = block;
	if (substring(out, -1, 1) == "}")
		out = substring(out, 0, strlen(out) - 1);
	if (substring(out, -1, 1) != "\n")
		out = strcat(out, "\n");
	if (quoted_style)
		out = strcat(out, "\"", key, "\" \"", value, "\"\n");
	else
		out = strcat(out, key, " \"", value, "\"\n");
	out = strcat(out, "}");
	return out;
};

//--- registration (sv_areaload.qc hooks) ------------------------------------

void(float file_id, string filename, string data) AreaEdit_FileBegin =
{
	if (file_id < 0 || file_id >= AREA_FILES)
		return;
	area_files[file_id].path = filename;
	if (area_files[file_id].name == "")
	{
		float i;
		float slash;
		slash = -1;
		for (i = 0; i < strlen(filename); i++)
		{
			if (filename[i] == '/')
				slash = i;
		}
		area_files[file_id].name = substring(filename, slash + 1, -1);
	}
	area_files[file_id].raw = data;
	area_files[file_id].digest = digest_hex("SHA2-256", data);
	area_files[file_id].loaded = TRUE;
};

// Called with the parsed-but-not-yet-spawned entity, before callfunction.
void(float file_id, entity e, float start, float end, string data) AreaEdit_Register =
{
	area_rec_t *rec;
	if (file_id < 0 || file_id >= AREA_FILES)
		return;
	if (start < 0 || end < start || end > strlen(data))
	{
		print("Area: refusing record with out-of-bounds block span\n");
		return;
	}
	if (area_count >= AREA_MAX)
	{
		print("Area: AREA_MAX reached, extra .ent entities are not editable\n");
		return;
	}
	if (area_next_id < 1)
		area_next_id = 1;
	rec = &area_recs[area_count];
	rec->id = area_next_id;
	area_next_id++;
	rec->file_id = file_id;
	rec->start = start;
	rec->end = end;
	rec->classname = e.classname;
	rec->org = e.origin;
	rec->ang = e.angles;
	rec->block = substring(data, start, end - start);
	rec->keys = Area_NormalizeKeys(rec->block);
	rec->ent = e;
	rec->deleted = FALSE;
	rec->readonly = (e.classname == "set_prop");
	e.area_id = rec->id;
	area_count++;
};

area_rec_t*(float id) Area_Find =
{
	float i;
	for (i = 0; i < area_count; i++)
	{
		if (area_recs[i].id == id)
			return &area_recs[i];
	}
	return 0;
};

//--- list / gate / flood ----------------------------------------------------

string() Area_FilesCsv =
{
	string s;
	float i;
	s = "";
	for (i = 0; i < AREA_FILES; i++)
	{
		if (i)
			s = strcat(s, ",");
		s = strcat(s, area_files[i].name);
	}
	return s;
};

string(string keys) Area_WireKeys =
{
	if (strlen(keys) > AREA_WIRE_KEYS)
		keys = strcat(substring(keys, 0, AREA_WIRE_KEYS), "\n// (keys truncated for list packet)\n");
	return keys;
};

// Chunked by count AND bytes (keys text rides per ent; a hand-edited
// block can carry arbitrarily long keys). Per-ent keys truncate for the
// wire at AREA_WIRE_KEYS and the packet budget stays below the engine's
// multicast sizebuf limit. Gate refusals (developer off / not overworld,
// reachable by any live client) send only the ack + an EMPTY list: no
// area data leak, no one-event-to-many-packets amplification. See
// Placed_SendList.
void(entity player, string ack) Area_SendList =
{
	float chunks;
	float c;
	float i;
	float n;
	float idx;
	float bytes;
	float size;
	float total;
	float flags;
	area_rec_t *rec;
	vector org;
	string keys;
	string csv;
	if (!Net_IsClient(player))
		return;
	if (strlen(ack) > AREA_WIRE_ACK)
		ack = substring(ack, 0, AREA_WIRE_ACK);
	total = area_count;
	csv = Area_FilesCsv();
	if (cvar("developer") <= 0 || !Area_IsOverworld())
	{
		total = 0;
		csv = "";
	}
	chunks = 1;
	n = 0;
	bytes = strlen(ack) + strlen(csv) + 24;
	for (i = 0; i < total; i++)
	{
		size = 64 + strlen(Area_WireKeys(area_recs[i].keys)) + min(strlen(area_recs[i].classname), 64);
		if (n >= AREA_CHUNK || (n > 0 && bytes + size > AREA_PACKET_BUDGET))
		{
			chunks++;
			n = 0;
			bytes = strlen(csv) + 24;
		}
		n++;
		bytes += size;
	}
	idx = 0;
	for (c = 0; c < chunks; c++)
	{
		n = 0;
		bytes = ((c == 0) ? strlen(ack) : 0) + strlen(csv) + 24;
		while (idx + n < total && n < AREA_CHUNK)
		{
			size = 64 + strlen(Area_WireKeys(area_recs[idx + n].keys)) + min(strlen(area_recs[idx + n].classname), 64);
			if (n > 0 && bytes + size > AREA_PACKET_BUDGET)
				break;
			n++;
			bytes += size;
		}
		msg_entity = player;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_AREA);
		WriteString(MSG_MULTICAST, (c == 0) ? ack : "");
		WriteString(MSG_MULTICAST, csv);
		WriteFloat(MSG_MULTICAST, area_rev);
		WriteByte(MSG_MULTICAST, c);
		WriteByte(MSG_MULTICAST, chunks);
		WriteByte(MSG_MULTICAST, n);
		for (i = 0; i < n; i++)
		{
			rec = &area_recs[idx + i];
			org = rec->org;
			if (rec->ent)
			{
				if (rec->ent != world)
					org = rec->ent.origin;
			}
			flags = 0;
			if (rec->readonly)
				flags |= 1;
			if (rec->deleted)
				flags |= 2;
			keys = Area_WireKeys(rec->keys);
			WriteFloat(MSG_MULTICAST, rec->id);
			WriteByte(MSG_MULTICAST, rec->file_id);
			WriteString(MSG_MULTICAST, substring(rec->classname, 0, 64));
			WriteCoord(MSG_MULTICAST, org_x);
			WriteCoord(MSG_MULTICAST, org_y);
			WriteCoord(MSG_MULTICAST, org_z);
			WriteFloat(MSG_MULTICAST, rec->ang.x);
			WriteFloat(MSG_MULTICAST, rec->ang.y);
			WriteFloat(MSG_MULTICAST, rec->ang.z);
			WriteByte(MSG_MULTICAST, flags);
			WriteString(MSG_MULTICAST, keys);
		}
		multicast('0 0 0', MULTICAST_ONE_R);
		idx += n;
	}
};

// Same trust model as Placed_Gate (sv_placed.qc): server developer only,
// real client, overworld only. See that comment for why there is no
// classname/loggedin check in developer mode.
string(entity player) Area_Gate =
{
	if (!Net_IsClient(player))
		return "Area: not a player";
	if (cvar("developer") <= 0)
		return "Area: server developer is 0 (local editing only)";
	if (!Area_IsOverworld())
		return "Area: overworld only, dungeons are self-contained";
	return "";
};

float(entity player) Area_FloodOk =
{
	// stale pre-map-restart timestamp must not lock the editor out
	if (player.area_next > time && player.area_next < time + 1)
		return FALSE;
	player.area_next = time + 0.15;
	return TRUE;
};

//--- live entity despawn / respawn ------------------------------------------

void(area_rec_t *rec) Area_DespawnRec =
{
	entity e;
	e = rec->ent;
	rec->ent = world;
	if (!e || e == world)
		return;
	Placed_ClearRefs(e); // sv_placed.qc: enemy/attackers/user/... sweep
	remove(e);
};

// Spawn (or respawn) one record's live entity from its raw block, exactly
// as LoadEntityFile did at map load.
entity(area_rec_t *rec) Area_SpawnRec =
{
	entity e;
	entity oself;
	e = spawn();
	if (parseentitydata(e, rec->block, 0) <= 0)
	{
		removeinstant(e);
		rec->ent = world;
		return world;
	}
	e.area_id = rec->id;
	oself = self;
	self = e;
	callfunction(e.classname);
	self = oself;
	if (rec->classname == "misc_ore_copper")
	{
		// ore spawns hidden on a respawn timer; an editor respawn must be
		// visible now (same forcing as Placed_SpawnRec template 12)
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
	// editor respawn is as-recorded: spawnfuncs that randomize yaw
	// (fishing node) or AI ideal facing (monster) must not override the
	// record the editor just moved/edited
	e.angles = rec->ang;
	e.idealangles = rec->ang;
	rec->ent = e;
	return e;
};

// Refresh record org/ang/keys/classname from its raw block (after an edit).
void(area_rec_t *rec) Area_RefreshRec =
{
	entity probe;
	probe = spawn();
	if (parseentitydata(probe, rec->block, 0) > 0)
	{
		rec->classname = probe.classname;
		rec->org = probe.origin;
		rec->ang = probe.angles;
	}
	removeinstant(probe);
	rec->keys = Area_NormalizeKeys(rec->block);
	rec->readonly = (rec->classname == "set_prop");
};

//--- splice write-back ------------------------------------------------------

// TRUE if the file on disk still matches what we last read/wrote. On a
// mismatch the file is reloaded from disk (records + live entities) and
// FALSE returned: the caller refuses the mutation and sends a fresh list.
float(float file_id) Area_DigestOk;
void(float file_id) Area_ReloadFile =
{
	string data;
	float i;
	float w;
	float pos;
	float start;
	float end;
	float next;
	entity e;
	entity oself;
	// despawn + drop this file's records (ids are never reused; tombstones
	// for this file go too - the file on disk is the new truth)
	for (i = 0; i < area_count; i++)
	{
		if (area_recs[i].file_id == file_id)
			Area_DespawnRec(&area_recs[i]);
	}
	w = 0;
	for (i = 0; i < area_count; i++)
	{
		if (area_recs[i].file_id != file_id)
		{
			area_recs[w] = area_recs[i];
			w++;
		}
	}
	area_count = w;
	data = ReadFileToString(area_files[file_id].path);
	AreaEdit_FileBegin(file_id, area_files[file_id].path, data);
	// same engine-parser scan as LoadEntityFile (sv_areaload.qc): quoted
	// braces / comments cannot truncate a block or invent one
	pos = 0;
	while (pos < strlen(data))
	{
		e = spawn();
		next = parseentitydata(e, data, pos);
		if (next <= pos)
		{
			removeinstant(e);
			break;
		}
		start = strstrofs(data, "{", pos);
		while (start >= 0 && start < next && start > pos &&
			substring(data, start - 1, 1) != "\n")
			start = strstrofs(data, "{", start + 1);
		if (start < pos || start >= next)
			start = pos;
		end = next;
		while (end > start && substring(data, end - 1, 1) != "}")
			end--;
		pos = next;
		if (!e.classname || !isfunction(e.classname))
		{
			removeinstant(e);
			continue;
		}
		AreaEdit_Register(file_id, e, start, end, data);
		oself = self;
		self = e;
		callfunction(e.classname);
		self = oself;
	}
	area_rev++;
	print(sprintf("Area: %s reloaded from disk (%g records total)\n", area_files[file_id].name, area_count));
};

float(float file_id) Area_DigestOk =
{
	string data;
	data = ReadFileToString(area_files[file_id].path);
	if (digest_hex("SHA2-256", data) == area_files[file_id].digest)
		return TRUE;
	print(sprintf("Area: %s changed on disk under the editor, reloading\n", area_files[file_id].name));
	Area_ReloadFile(file_id);
	return FALSE;
};

// Splice replacement over [start, end) of a file's raw text, write the
// complete shadow file atomically, and shift the spans of every later
// record in that file. The edited record's own span is the caller's job
// (it knows the replacement length). Returns FALSE without changing any
// state if the digest guard trips or the write fails; batch_why-style
// reason in area_write_why.
static string area_write_why;
float(area_rec_t *rec, float start, float end, string replacement) Area_SpliceWrite =
{
	float file_id;
	string newraw;
	float f;
	float delta;
	float i;
	file_id = rec->file_id;
	area_write_why = "";
	if (start < 0 || end < start || end > strlen(area_files[file_id].raw))
	{
		// a corrupt span must never splice-truncate the shadow file
		area_write_why = sprintf("Area: #%g block span is out of bounds in %s, not written", rec->id, area_files[file_id].name);
		return FALSE;
	}
	if (!Area_DigestOk(file_id))
	{
		area_write_why = sprintf("Area: %s changed on disk, reloaded - retry against the fresh list", area_files[file_id].name);
		return FALSE;
	}
	newraw = strcat(substring(area_files[file_id].raw, 0, start), replacement, substring(area_files[file_id].raw, end, -1));
	f = fopen(SaveFile_TempName(area_files[file_id].path), FILE_WRITE);
	if (f < 0)
	{
		area_write_why = sprintf("Area: cannot open temp file for %s (data/data/ shadow)", area_files[file_id].name);
		return FALSE;
	}
	fputs(f, newraw);
	fclose(f);
	if (!SaveFile_AtomicReplace(area_files[file_id].path))
	{
		area_write_why = sprintf("Area: atomic replace failed for %s", area_files[file_id].name);
		return FALSE;
	}
	delta = strlen(replacement) - (end - start);
	area_files[file_id].raw = newraw;
	area_files[file_id].digest = digest_hex("SHA2-256", newraw);
	for (i = 0; i < area_count; i++)
	{
		if (area_recs[i].file_id != file_id)
			continue;
		if (&area_recs[i] == rec)
			continue;
		if (area_recs[i].start >= end)
		{
			area_recs[i].start += delta;
			area_recs[i].end += delta;
		}
		else if (area_recs[i].deleted && area_recs[i].start > start)
		{
			// tombstone insertion point inside the edited span: park it
			// at the end of the replacement
			area_recs[i].start = start + strlen(replacement);
			area_recs[i].end = area_recs[i].start;
		}
	}
	area_rev++;
	return TRUE;
};

// Shared mutation prologue: gate, flood, rev, record, read-only.
// Returns the record, or 0 after sending the refusal list.
area_rec_t*(float rev, float id) Area_MutationRec =
{
	string why;
	area_rec_t *rec;
	why = Area_Gate(self);
	if (why != "")
	{
		Area_SendList(self, why);
		return 0;
	}
	if (!Area_FloodOk(self))
		return 0;
	if (rev != area_rev)
	{
		Area_SendList(self, sprintf("Area: stale rev %g (current %g), list refreshed - retry", rev, area_rev));
		return 0;
	}
	rec = Area_Find(id);
	if (!rec)
	{
		Area_SendList(self, sprintf("Area: no area entity #%g", id));
		return 0;
	}
	if (rec->readonly)
	{
		Area_SendList(self, sprintf("Area: #%g %s is read-only (set_prop BSP children cannot be moved/deleted live)", id, rec->classname));
		return 0;
	}
	return rec;
};

// Whitelist: Placed_KeyCheck plus the monster noise* sound keys.
string(string key, string value) Area_KeyCheck =
{
	if (strlen(key) > 32)
		return "Area: key too long";
	if (key == "noise" || key == "noise1" || key == "noise2" || key == "noise3")
	{
		if (value == "" || strlen(value) > 96)
			return strcat("Area: ", key, " must be a sound path");
		if (strstrofs(value, "\"", 0) >= 0 || strstrofs(value, "\\", 0) >= 0 ||
			strstrofs(value, "{", 0) >= 0 || strstrofs(value, "}", 0) >= 0 ||
			strstrofs(value, "..", 0) >= 0 ||
			substring(value, 0, 1) == "/")
			return strcat("Area: ", key, " must be a relative sound path");
		if (substring(value, -4, 4) != ".wav" && substring(value, -4, 4) != ".ogg")
			return strcat("Area: ", key, " must end in .wav or .ogg");
		return "";
	}
	return Placed_KeyCheck(key, value);
};

//--- editor events ----------------------------------------------------------

void() CSEv_AreaList =
{
	string why;
	why = Area_Gate(self);
	if (why != "")
	{
		Area_SendList(self, why);
		return;
	}
	if (!Area_FloodOk(self))
		return;
	Area_SendList(self, sprintf("Area: %g existing entities in %g files (rev %g)", area_count, AREA_FILES, area_rev));
};

void(float rev, float id, string key, string value) CSEv_AreaSetKey_ffss =
{
	area_rec_t *rec;
	string why;
	string newblock;
	rec = Area_MutationRec(rev, id);
	if (!rec)
		return;
	if (rec->deleted)
	{
		Area_SendList(self, sprintf("Area: #%g is deleted, undelete it first", id));
		return;
	}
	key = strtolower(key);
	why = Area_KeyCheck(key, value);
	if (why != "")
	{
		Area_SendList(self, why);
		return;
	}
	why = Placed_PairCheck(rec->keys, key, value);
	if (why != "")
	{
		Area_SendList(self, why);
		return;
	}
	newblock = Area_BlockSetKey(rec->block, key, value);
	if (!Area_SpliceWrite(rec, rec->start, rec->end, newblock))
	{
		Area_SendList(self, area_write_why);
		return;
	}
	rec->end = rec->start + strlen(newblock);
	rec->block = newblock;
	Area_RefreshRec(rec);
	Area_DespawnRec(rec);
	if (!Area_SpawnRec(rec))
	{
		Area_SendList(self, sprintf("Area: set #%g %s %s = %s (%s saved) but RESPAWN FAILED - it will return on restart", id, rec->classname, key, value, area_files[rec->file_id].name));
		return;
	}
	print(sprintf("Area: #%g %s %s = %s (%s)\n", id, rec->classname, key, value, area_files[rec->file_id].name));
	Area_SendList(self, sprintf("Area: set #%g %s %s = %s (respawned, %s saved)", id, rec->classname, key, value, area_files[rec->file_id].name));
};

void(float rev, float id, vector org, float yaw) CSEv_AreaMove_ffvf =
{
	area_rec_t *rec;
	string newblock;
	vector ang;
	rec = Area_MutationRec(rev, id);
	if (!rec)
		return;
	if (rec->deleted)
	{
		Area_SendList(self, sprintf("Area: #%g is deleted, undelete it first", id));
		return;
	}
	if (!Placed_OrgOk(org) || yaw != yaw || fabs(yaw) > 3600)
	{
		Area_SendList(self, "Area: origin/yaw out of bounds");
		return;
	}
	ang = rec->ang;
	ang_y = Placed_NormYaw(yaw);
	newblock = Area_BlockSetKey(rec->block, "origin", sprintf("%v", org));
	newblock = Area_BlockSetKey(newblock, "angles", sprintf("%v", ang));
	if (Placed_GetKey(rec->keys, "angle") != "")
		newblock = Area_BlockSetKey(newblock, "angle", sprintf("%g", ang_y));
	if (!Area_SpliceWrite(rec, rec->start, rec->end, newblock))
	{
		Area_SendList(self, area_write_why);
		return;
	}
	rec->end = rec->start + strlen(newblock);
	rec->block = newblock;
	Area_RefreshRec(rec);
	Area_DespawnRec(rec);
	if (!Area_SpawnRec(rec))
	{
		Area_SendList(self, sprintf("Area: moved #%g %s (%s saved) but RESPAWN FAILED - it will return on restart", id, rec->classname, area_files[rec->file_id].name));
		return;
	}
	Area_SendList(self, sprintf("Area: moved #%g %s to %v yaw %g (%s saved)", id, rec->classname, org, ang_y, area_files[rec->file_id].name));
};

void(float rev, float id) CSEv_AreaDelete_ff =
{
	area_rec_t *rec;
	float end;
	rec = Area_MutationRec(rev, id);
	if (!rec)
		return;
	if (rec->deleted)
	{
		Area_SendList(self, sprintf("Area: #%g is already deleted", id));
		return;
	}
	// splice the block plus its trailing newline out of the shadow file;
	// the record stays as a tombstone holding the raw block for undelete
	end = rec->end;
	if (substring(area_files[rec->file_id].raw, end, 2) == "\r\n")
		end += 2;
	else if (substring(area_files[rec->file_id].raw, end, 1) == "\n")
		end++;
	if (!Area_SpliceWrite(rec, rec->start, end, ""))
	{
		Area_SendList(self, area_write_why);
		return;
	}
	rec->end = rec->start;
	rec->deleted = TRUE;
	Area_DespawnRec(rec);
	Area_SendList(self, sprintf("Area: deleted #%g %s (%s saved, undelete to restore)", id, rec->classname, area_files[rec->file_id].name));
};

void(float rev, float id) CSEv_AreaUndelete_ff =
{
	area_rec_t *rec;
	string insertion;
	float at;
	rec = Area_MutationRec(rev, id);
	if (!rec)
		return;
	if (!rec->deleted)
	{
		Area_SendList(self, sprintf("Area: #%g is not deleted", id));
		return;
	}
	at = rec->start;
	if (at > strlen(area_files[rec->file_id].raw))
		at = strlen(area_files[rec->file_id].raw);
	insertion = strcat(rec->block, "\n");
	if (!Area_SpliceWrite(rec, at, at, insertion))
	{
		Area_SendList(self, area_write_why);
		return;
	}
	rec->start = at;
	rec->end = at + strlen(rec->block);
	rec->deleted = FALSE;
	Area_RefreshRec(rec);
	if (!Area_SpawnRec(rec))
	{
		Area_SendList(self, sprintf("Area: undeleted #%g %s (%s saved) but RESPAWN FAILED - it will return on restart", id, rec->classname, area_files[rec->file_id].name));
		return;
	}
	Area_SendList(self, sprintf("Area: undeleted #%g %s (%s saved)", id, rec->classname, area_files[rec->file_id].name));
};
