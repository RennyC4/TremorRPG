// sv_areaedit.qc - LOCAL editing of EXISTING Elderfen .ent entities (2026-12-17)
//
// Companion to sv_placed.qc (which owns placed.ent). This file owns the
// repo Elderfen entity files: structs/trees/monsters/mining/fish/decor/
// bonfires .ent. sv_areaload.qc registers every block here (file_id, raw
// file text, block span) BEFORE its spawnfunc runs, and stamps .area_id
// on the live entity. The raw block text and normalized keys are NOT
// built at load (7527 substring copies + 55.7k lines of key parsing on
// every map load, editor or not): Area_Materialize slices/parses them
// from the retained raw text on first editor use, so toggling developer
// on mid-map still gets the full editor, and a load that never opens
// the editor never pays for it. Edits are spliced into the raw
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
//                short chunk_index, short chunk_count, byte count, then per
//                ent: float area_id, byte file_id, string classname,
//                coord x/y/z (live origin if spawned, else record),
//                float pitch, float yaw, float roll,
//                byte flags (1 = read-only set_prop, 2 = deleted),
//                string keys (normalized inner key text: "key" "value"
//                lines, keys lowercased, comments stripped)
//   files_csv is the file_id -> name map in order, e.g.
//   "structs.ent,trees.ent,monsters.ent,mining.ent,fish.ent,decor.ent,bonfires.ent,dusk.ent,herbs.ent"
//
// Rev guard: every mutation must carry the rev from the last CSQC_AREA
// list the client saw; area_rev increments on every successful mutation
// (and on a stale-digest reload). A stale rev is refused and a fresh
// list is sent, so two editor views cannot silently overwrite each other.
//
// Digest stale guard: the SHA-256 of each file's raw text is computed
// lazily on the first write check (not at load). Before any write the
// file is re-read (shadow first,
// seed fallback, exactly as load) and digests compared; a mismatch means
// a hand edit landed under us, so the mutation is refused, that file's
// records + live entities are reloaded from disk, and a fresh list is
// sent for the client to retry against. Writes are atomic (temp file +
// SaveFile_AtomicReplace, keeping a .bak), like every other save here.
//
// Flood limit is separate from Place* (.area_next, 0.15s).

#define AREA_FILES 11 // structs..wargames (sv_areaload.qc file_ids 0-10); was 9, so stable/wargames never registered
#define AREA_MAX 16384 // seed .ent files total 9990 ents (trees alone 5055, 2027-01-01 count); cap must cover all or editor registration drops the rest (loudly, area_max_warned)
#define AREA_CHUNK 16
// FTE reliable/backbuf messages are capped at ~1024-1200 bytes including
// the QW svcfte_cgamepacket wrapper. Keep every list packet under 1000
// bytes (conservative wire accounting below), truncate long keys/ack text
// so even one maximum-size record + the chunk-0 header fits, and pace at
// most ONE list chunk per client per server frame: injecting more than one
// large reliable packet per frame grows the 16-entry backbuf queue faster
// than the engine drains it (one per send) and drops the client.
#define AREA_PACKET_BUDGET 1000
#define AREA_WIRE_KEYS 640
#define AREA_WIRE_CLASS 64
#define AREA_WIRE_ACK 96
// Conservative per-packet/per-record wire-size constants (see
// Area_ListHeaderBytes / Area_WireRecBytes): 32 covers SVC+event, the
// extra 2-byte svcfte_cgamepacket_sized wrapper, a possible 2-byte split
// wrapper, rev float, shorts/byte and a little margin; 36 covers a
// record's float/byte/coords/floats/byte fixed fields plus both string
// NUL terminators and margin. Coordinates are budgeted as 4-byte floats
// even though QW may use 2-byte coords.
#define AREA_LIST_HEADER_BASE 32
#define AREA_REC_BASE 36

typedef struct
{
	string path;
	string name;
	string raw;		// complete current file text (as last read/written)
	string digest;	// SHA-256 hex of raw, "" = not computed yet (lazy, Area_DigestOk)
	float loaded;
} area_file_t;

// file_id order MUST match LoadArea_Elderfen in sv_areaload.qc:
// 0 structs, 1 trees, 2 monsters, 3 mining, 4 fish, 5 decor, 6 bonfires,
// 7 dusk, 8 herbs, 9 stable, 10 wargames.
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
	string keys;	// normalized inner key text (see header), "" until materialized
	string block;	// raw block text, style/comments intact, no trailing \n; "" until materialized
	entity ent;		// live entity, world if despawned/deleted
	float deleted;
	float readonly;	// set_prop
} area_rec_t;

// Memalloc'd, NOT a static array: 16384 records as globals blew
// -max_globals (259556) and Jeremy's fteqcc.ini only raises
// -max_strings. Allocated once on first register (CSAddon lesson).
static area_rec_t *area_recs;
static float area_count;
static float area_max_warned;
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
	float blocklen;
	out = "";
	pos = 0;
	blocklen = strlen(block);
	while (pos < blocklen)
	{
		nl = strstrofs(block, "\n", pos);
		if (nl < 0)
		{
			line = substring(block, pos, -1);
			pos = blocklen;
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
		float n;
		slash = -1;
		n = strlen(filename);
		for (i = 0; i < n; i++)
		{
			if (filename[i] == '/')
				slash = i;
		}
		area_files[file_id].name = substring(filename, slash + 1, -1);
	}
	area_files[file_id].raw = data;
	// No SHA-256 here: hashing 869KB of .ent text at every map load for
	// an editor-only stale check. Area_DigestOk computes the baseline
	// from raw on first use; "" is the not-computed sentinel (a hex
	// digest is never empty).
	area_files[file_id].digest = "";
	area_files[file_id].loaded = TRUE;
};

// Called with the parsed-but-not-yet-spawned entity, before callfunction.
// Only the numeric record is stored: no block substring copy and no key
// normalization at load (see header). datalen is the whole file length,
// for the span bounds check. Area_Materialize builds block/keys from
// area_files[file_id].raw + [start,end) on first editor use; a real
// block/keys is never "" (the block holds at least the classname line),
// so "" is a safe not-materialized sentinel.
static float area_materialized; // block/keys built for all current records
void(float file_id, entity e, float start, float end, float datalen) AreaEdit_Register =
{
	area_rec_t *rec;
	if (file_id < 0 || file_id >= AREA_FILES)
		return;
	if (start < 0 || end < start || end > datalen)
	{
		print("Area: refusing record with out-of-bounds block span\n");
		return;
	}
	if (!area_recs)
		area_recs = memalloc(sizeof(area_rec_t) * AREA_MAX);
	if (!area_recs)
		return; // spawning never depends on registration
	if (area_count >= AREA_MAX)
	{
		if (!area_max_warned)
		{
			area_max_warned = TRUE;
			print(sprintf("Area: ERROR AREA_MAX %g reached, extra .ent entities are not editable (spawning unaffected)\n", AREA_MAX));
		}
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
	rec->block = "";
	rec->keys = "";
	rec->ent = e;
	rec->deleted = FALSE;
	rec->readonly = (e.classname == "set_prop");
	e.area_id = rec->id;
	area_count++;
	area_materialized = FALSE; // new record has no block/keys yet
};

// Build block + keys for every record that lacks them, from the raw
// file text retained at load. Editor-only, first use: Area_SendList /
// Area_MutationRec call this once the developer gate passes, so map
// load (live server included) skips 7527 block copies and 55.7k lines
// of key parsing. Slicing goes through a forward 8KB chunk window per
// file, never substring(raw, ...) per record: substring scans its
// whole argument in FTE, so per-record slices of trees.ent would
// rescan 456KB 6116 times (the 2026-12-23 load-time bug class). One
// file's records are in span order within area_recs[] - registration
// order, preserved by reload compaction/append and splice span shifts
// - so the window only moves forward. Records registered after a
// materialize (Area_ReloadFile) clear area_materialized in
// AreaEdit_Register and are built by the next call; existing
// block/keys (edited/tombstone records) are never overwritten.
void() Area_Materialize =
{
	float file_id;
	float i;
	if (area_materialized)
		return;
	area_materialized = TRUE;
	for (file_id = 0; file_id < AREA_FILES; file_id++)
	{
		string raw;
		float rawlen;
		string chunk;
		float chunk_start;
		float chunk_end;
		raw = area_files[file_id].raw;
		if (raw == "")
			continue;
		rawlen = strlen(raw);
		chunk = "";
		chunk_start = 0;
		chunk_end = 0;
		for (i = 0; i < area_count; i++)
		{
			area_rec_t *rec;
			rec = &area_recs[i];
			if (rec->file_id != file_id)
				continue;
			if (rec->block == "")
			{
				if (rec->start < chunk_start || rec->end > chunk_end)
				{
					chunk_start = rec->start;
					chunk_end = chunk_start + 8192;
					if (chunk_end < rec->end)
						chunk_end = rec->end;
					if (chunk_end > rawlen)
						chunk_end = rawlen;
					chunk = substring(raw, chunk_start, chunk_end - chunk_start);
				}
				rec->block = substring(chunk, rec->start - chunk_start, rec->end - rec->start);
			}
			if (rec->keys == "")
				rec->keys = Area_NormalizeKeys(rec->block);
		}
	}
};

// A record's normalized keys, parsing them from its block if needed.
// Callers on editor paths materialize first; this keeps any other read
// correct without paying for keys at load.
string(area_rec_t *rec) Area_RecKeys =
{
	if (rec->keys == "" && rec->block != "")
		rec->keys = Area_NormalizeKeys(rec->block);
	return rec->keys;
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

float(area_rec_t *rec) Area_WireRecBytes =
{
	float clen;
	clen = strlen(rec->classname);
	if (clen > AREA_WIRE_CLASS)
		clen = AREA_WIRE_CLASS;
	return AREA_REC_BASE + clen + strlen(Area_WireKeys(Area_RecKeys(rec)));
};

float(string ack, string csv) Area_ListHeaderBytes =
{
	return AREA_LIST_HEADER_BASE + strlen(ack) + 1 + strlen(csv) + 1;
};

float(string ack, string csv, float total) Area_ListChunks =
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
		bytes = Area_ListHeaderBytes((chunks == 0) ? ack : "", csv);
		n = 0;
		while (idx + n < total && n < AREA_CHUNK)
		{
			size = Area_WireRecBytes(&area_recs[idx + n]);
			if (n > 0 && bytes + size > AREA_PACKET_BUDGET)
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

// Arm a paced list transfer. No packet is written here: Editor_ListPump
// (StartFrame, one chunk per client per frame) drains it so a large list
// cannot overflow the client's reliable message buffer or rotate more than
// one extra backbuf entry per frame. A newer request simply replaces the
// pending snapshot; if area_rev changes mid-transfer the pump restarts at
// chunk 0 so the client never mixes two revisions. Gate refusals
// (developer off / not overworld, reachable by any live client) arm an
// EMPTY list: no area data leak, no one-event-to-many-packets
// amplification. See Placed_SendList.
void(entity player, string ack) Area_SendList =
{
	float total;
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
	else
		Area_Materialize(); // first editor use builds block/keys, not map load
	player.area_list_ack = ack;
	player.area_list_csv = csv;
	player.area_list_total = total;
	player.area_list_rev = area_rev;
	player.area_list_chunk = 0;
	player.area_list_idx = 0;
	player.area_list_chunks = Area_ListChunks(ack, csv, total);
	player.area_list_active = TRUE;
};

// Send at most one CSQC_AREA chunk for this player. Returns TRUE if a
// packet was written.
float(entity player) Area_SendChunk =
{
	float c;
	float n;
	float i;
	float idx;
	float total;
	float chunks;
	float bytes;
	float size;
	float flags;
	area_rec_t *rec;
	vector org;
	string ack;
	string csv;
	string keys;

	if (!player.area_list_active)
		return FALSE;

	// Data changed under a paced transfer (mutation / disk reload):
	// restart from chunk 0 against the current revision.
	if (player.area_list_rev != area_rev)
	{
		total = area_count;
		csv = Area_FilesCsv();
		if (cvar("developer") <= 0 || !Area_IsOverworld())
		{
			total = 0;
			csv = "";
		}
		player.area_list_csv = csv;
		player.area_list_total = total;
		player.area_list_rev = area_rev;
		player.area_list_chunk = 0;
		player.area_list_idx = 0;
		player.area_list_chunks = Area_ListChunks(player.area_list_ack, csv, total);
	}

	total = player.area_list_total;
	csv = player.area_list_csv;
	c = player.area_list_chunk;
	idx = player.area_list_idx;
	chunks = player.area_list_chunks;
	if (c >= chunks)
	{
		player.area_list_active = FALSE;
		return FALSE;
	}
	ack = (c == 0) ? player.area_list_ack : "";
	bytes = Area_ListHeaderBytes(ack, csv);
	n = 0;
	while (idx + n < total && n < AREA_CHUNK)
	{
		size = Area_WireRecBytes(&area_recs[idx + n]);
		if (n > 0 && bytes + size > AREA_PACKET_BUDGET)
			break;
		n++;
		bytes += size;
	}
	if (n == 0 && idx < total)
		n = 1; // invariant above should prevent this; guarantee progress

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_AREA);
	WriteString(MSG_MULTICAST, ack);
	WriteString(MSG_MULTICAST, csv);
	WriteFloat(MSG_MULTICAST, player.area_list_rev);
	WriteShort(MSG_MULTICAST, c);
	WriteShort(MSG_MULTICAST, chunks);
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
		keys = Area_WireKeys(Area_RecKeys(rec));
		WriteFloat(MSG_MULTICAST, rec->id);
		WriteByte(MSG_MULTICAST, rec->file_id);
		WriteString(MSG_MULTICAST, substring(rec->classname, 0, AREA_WIRE_CLASS));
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
	c++;
	player.area_list_idx = idx;
	player.area_list_chunk = c;
	if (c >= chunks)
		player.area_list_active = FALSE;
	return TRUE;
};

// Called from StartFrame: drain paced editor list transfers, at most one
// reliable list packet per client per frame (area first, then placed).
void() Editor_ListPump =
{
	entity e;
	float ct;
	for (e = nextent(world); e; e = nextent(e))
	{
		ct = clienttype(e);
		if (ct == CLIENTTYPE_NOTACLIENT)
			break;
		if (ct != CLIENTTYPE_REAL)
		{
			// drop pending transfers for slots that disconnected / are connecting
			e.area_list_active = FALSE;
			e.area_list_ack = "";
			e.area_list_csv = "";
			e.placed_list_active = FALSE;
			e.placed_list_ack = "";
			continue;
		}
		if (Area_SendChunk(e))
			continue;
		Placed_SendChunk(e);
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
	// Same chunked engine-parser scan as LoadEntityFile
	// (sv_areaload.qc): quoted braces / comments cannot truncate a
	// block or invent one, and per-entity string scans stay bounded
	// to the ~8KB chunk instead of the whole file (strlen/substring/
	// parseentitydata scan their entire string argument in FTE).
	{
		float datalen;
		float failed;
		datalen = strlen(data);
		pos = 0;
		failed = FALSE;
		while (pos < datalen && !failed)
		{
			string chunk;
			float chunk_end;
			float chunklen;
			float cpos;
			float nl;
			chunk_end = pos + 8192;
			if (chunk_end < datalen)
			{
				nl = strstrofs(data, "\n}", chunk_end);
				if (nl >= 0)
					chunk_end = nl + 2;
				else
					chunk_end = datalen;
			}
			else
				chunk_end = datalen;
			chunk = substring(data, pos, chunk_end - pos);
			chunklen = chunk_end - pos;
			cpos = 0;
			while (cpos < chunklen)
			{
				e = spawn();
				next = parseentitydata(e, chunk, cpos);
				if (next <= cpos)
				{
					removeinstant(e);
					failed = TRUE;
					break;
				}
				start = strstrofs(chunk, "{", cpos);
				while (start >= 0 && start < next && start > cpos)
				{
					if (chunk[start - 1] == '\n')
						break;
					start = strstrofs(chunk, "{", start + 1);
				}
				if (start < cpos || start >= next)
					start = cpos;
				end = next;
				while (end > start && chunk[end - 1] != '}')
					end--;
				cpos = next;
				if (!e.classname || !isfunction(e.classname))
				{
					removeinstant(e);
					continue;
				}
				AreaEdit_Register(file_id, e, pos + start, pos + end, datalen);
				oself = self;
				self = e;
				callfunction(e.classname);
				self = oself;
			}
			pos = chunk_end;
		}
	}
	area_rev++;
	print(sprintf("Area: %s reloaded from disk (%g records total)\n", area_files[file_id].name, area_count));
};

float(float file_id) Area_DigestOk =
{
	string data;
	if (area_files[file_id].digest == "")
		area_files[file_id].digest = digest_hex("SHA2-256", area_files[file_id].raw);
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
	area_files[file_id].digest = ""; // baseline recomputed lazily in Area_DigestOk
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
	Area_Materialize(); // mutations splice rec->block; build it if the list never did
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
	why = Placed_PairCheck(Area_RecKeys(rec), key, value);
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
	if (Placed_GetKey(Area_RecKeys(rec), "angle") != "")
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
