// sv_placed.qc - LOCAL live entity placement for CSAddon (2026-12-17)
//
// World editing is done locally only (Jeremy): the editor palette places real
// server entities on the Elderfen heightmap, persisted to
// data/data/area_ents/elderfen/placed.ent so they survive restarts and can be
// committed with the rest of the world. QC fopen is sandboxed under
// <gamedir>/data/ (QC_FixFileName prefixes "data/"), so writing
// "area_ents/elderfen/placed.ent" lands in repo data/data/area_ents/... and
// reading it finds that shadow first, falling back to the repo seed at
// data/area_ents/elderfen/placed.ent. Commit the data/data/ copy.
//
// Gate: server developer > 0 only. The live server never runs developer, so
// placement is inert there. Client developer state is never trusted. The
// client only sends template id + origin + yaw; templates (classname + full
// key set) live here server-side, never as a client-supplied entity string.
//
// Protocol (client editor_ents.qc):
//   sendevent PlaceEnt    "fvf"  template, origin, yaw
//   sendevent PlaceMove   "fvf"  placed_id, origin, yaw
//   sendevent PlaceDelete "f"    placed_id
//   sendevent PlaceSetKey "fss"  placed_id, key, value (whitelisted keys
//                only, see Placed_KeyCheck; edits rec keys, respawns the
//                entity at full health, saves placed.ent)
//   sendevent PlaceList   ""     request ack + full placed list
//   CSQC_PLACED: string ack, byte chunk_index, byte chunk_count,
//                byte count, then per ent: float id, byte template,
//                coord x/y/z (actual origin), float yaw,
//                string keys (inner .ent key text, for the inspector)
//
// Records keep the full inner key text of their .ent block, so hand-edited
// custom keys in placed.ent survive move/rotate (despawn + respawn from the
// record). origin/angles/angle/placed_id/placed_template lines are managed
// by this file and rewritten on every save.

#define PLACED_FILE "area_ents/elderfen/placed.ent"
#define PLACED_MAX 1000
#define PLACED_CHUNK 16 // keys text rides along per ent now; keep packets small

// Template ids MUST match ee_templates[] in client/csaddon/editor_ents.qc.
// id 9 (set_prop) is deliberately not placeable live: set_prop spawns BSP
// sub-entities with no parent link, so move/delete would orphan children.
// It stays available as a local map-list insert + export in the editor.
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
};

typedef struct
{
	float id;
	float tmpl;
	vector org;		// requested origin (pre-drop), as persisted
	float yaw;
	string keys;	// inner .ent lines (managed lines stripped)
	entity ent;		// live entity, world if despawned
} placed_rec_t;

static placed_rec_t placed_recs[PLACED_MAX];
static float placed_count;
static float placed_next_id; // 0 until Placed_Load, then >= 1
static float placed_rev;
static float placed_loaded;

float() Area_IsOverworld; // sv_areaload.qc
void() ore_idle_check; // sv_job_mining.qc

float(float tmpl) Placed_TemplateOk =
{
	if (tmpl < 0)
		return FALSE;
	if (tmpl >= placed_templates.length)
		return FALSE;
	if (tmpl == 9)
		return FALSE; // set_prop: local insert/export only (see header)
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

// Strip the managed lines (origin/angles/angle/placed_id/placed_template)
// and the braces from a raw .ent block, leaving the inner key text.
string(string block) Placed_StripManaged =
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
		if (line == "{" || line == "}" || line == "")
			continue;
		if (strstrofs(line, "\"origin\"", 0) >= 0)
			continue;
		if (strstrofs(line, "\"angles\"", 0) >= 0)
			continue;
		if (strstrofs(line, "\"angle\"", 0) >= 0)
			continue;
		if (strstrofs(line, "\"placed_id\"", 0) >= 0)
			continue;
		if (strstrofs(line, "\"placed_template\"", 0) >= 0)
			continue;
		// unquoted-key forms used by some hand-written .ent files
		if (substring(line, 0, 7) == "origin ")
			continue;
		if (substring(line, 0, 7) == "angles ")
			continue;
		if (substring(line, 0, 6) == "angle ")
			continue;
		out = strcat(out, line, "\n");
	}
	return out;
};

string(placed_rec_t *rec) Placed_BlockText =
{
	string s;
	s = "{\n";
	s = strcat(s, rec->keys);
	s = strcat(s, sprintf("\"origin\" \"%v\"\n", rec->org));
	s = strcat(s, sprintf("\"angles\" \"0 %g 0\"\n", rec->yaw));
	s = strcat(s, sprintf("\"angle\" \"%g\"\n", rec->yaw));
	s = strcat(s, sprintf("\"placed_id\" \"%g\"\n", rec->id));
	s = strcat(s, sprintf("\"placed_template\" \"%g\"\n", rec->tmpl));
	s = strcat(s, "}\n");
	return s;
};

float() Placed_Save =
{
	string body;
	string header;
	float i;
	float f;
	body = "";
	for (i = 0; i < placed_count; i++)
		body = strcat(body, Placed_BlockText(&placed_recs[i]));
	placed_rev++;
	header = "// Tremor placed entities v1 - written by CSAddon live placement (sv_placed.qc).\n";
	header = strcat(header, "// Local world editing only: place/move/delete in the editor, then commit this file.\n");
	header = strcat(header, "// origin/angles/angle/placed_id/placed_template are managed; other keys may be hand-edited.\n");
	header = strcat(header, sprintf("// REV=%g NEXT_ID=%g COUNT=%g\n", placed_rev, placed_next_id, placed_count));
	header = strcat(header, strcat("// CHECKSUM=", digest_hex("SHA2-256", body), "\n"));
	f = fopen(SaveFile_TempName(PLACED_FILE), FILE_WRITE);
	if (f < 0)
	{
		print(strcat("Placed: cannot open temp file for ", PLACED_FILE, " (data/data/area_ents/elderfen/placed.ent)\n"));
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
	e.angles = [0, rec->yaw, 0];
	e.placed_id = rec->id;
	e.placed_template = rec->tmpl;
	oself = self;
	self = e;
	callfunction(e.classname);
	self = oself;
	// spawnfuncs that randomize yaw / start hidden: placed means as-placed
	if (rec->tmpl == 12)
	{
		// copper ore spawns hidden on a respawn timer; force visible now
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
		e.angles_y = rec->yaw;
		e.SendFlags |= RN_SEND_INIT;
		ResNode_SetState(e, RN_STANDING);
		e.think = ore_idle_check;
		e.nextthink = time + 5;
	}
	if (rec->tmpl == 13)
		e.angles_y = rec->yaw; // fishing node randomizes yaw
	rec->ent = e;
	return e;
};

void(placed_rec_t *rec) Placed_DespawnRec =
{
	entity e;
	entity child;
	entity next;
	e = rec->ent;
	rec->ent = world;
	if (!e)
		return;
	if (e == world)
		return;
	// clear dangling references other entities hold to this one
	child = find(world, classname, "player");
	while (child)
	{
		next = find(child, classname, "player");
		if (child.npc_last_talk == e)
			child.npc_last_talk = world;
		if (child.enemy == e)
			child.enemy = world;
		child = next;
	}
	child = find(world, classname, "monster");
	while (child)
	{
		next = find(child, classname, "monster");
		if (child.enemy == e)
			child.enemy = world;
		child = next;
	}
	// chest loot children are owned by the chest
	child = find(world, classname, "chestloot");
	while (child)
	{
		next = find(child, classname, "chestloot");
		if (child.owner == e)
			remove(child);
		child = next;
	}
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

// Load placed.ent after the repo Elderfen ents (overworld only, caller gates).
void() Placed_Load =
{
	string data;
	string block;
	string want_sum;
	float pos;
	float start;
	float end;
	float i;
	entity probe;
	if (placed_loaded)
		return;
	placed_loaded = TRUE;
	if (placed_next_id < 1)
		placed_next_id = 1;
	data = ReadFileToString(PLACED_FILE);
	if (data == "")
	{
		print("Placed: no placed.ent yet (data/data/area_ents/elderfen/placed.ent), starting empty\n");
		return;
	}
	// header: NEXT_ID / CHECKSUM are advisory (hand edits are expected locally)
	i = strstrofs(data, "NEXT_ID=", 0);
	if (i >= 0)
		placed_next_id = stof(substring(data, i + 8, 16));
	i = strstrofs(data, "REV=", 0);
	if (i >= 0)
		placed_rev = stof(substring(data, i + 4, 16));
	pos = 0;
	while (pos < strlen(data))
	{
		start = strstrofs(data, "{", pos);
		if (start < 0)
			break;
		end = strstrofs(data, "}", start);
		if (end < 0)
			break;
		block = substring(data, start, end - start + 1);
		pos = end + 1;
		if (placed_count >= PLACED_MAX)
		{
			print("Placed: placed.ent exceeds PLACED_MAX, extra entities ignored\n");
			break;
		}
		probe = spawn();
		if (parseentitydata(probe, block, 0) <= 0)
		{
			removeinstant(probe);
			continue;
		}
		if (!Placed_ClassOk(probe.classname))
		{
			print(strcat("Placed: skipping non-placeable classname ", probe.classname, " in placed.ent\n"));
			removeinstant(probe);
			continue;
		}
		if (probe.placed_id <= 0)
			probe.placed_id = placed_next_id;
		if (Placed_Find(probe.placed_id))
		{
			print(sprintf("Placed: duplicate placed_id %g in placed.ent, skipping\n", probe.placed_id));
			removeinstant(probe);
			continue;
		}
		placed_recs[placed_count].id = probe.placed_id;
		placed_recs[placed_count].tmpl = probe.placed_template;
		if (!Placed_TemplateOk(placed_recs[placed_count].tmpl))
		{
			// hand-edited/missing placed_template: infer from classname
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
		placed_recs[placed_count].yaw = probe.angles_y;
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
	print(sprintf("Placed: %g entities loaded from data/data/area_ents/elderfen/placed.ent\n", placed_count));
};

void(entity player, string ack) Placed_SendList =
{
	float chunks;
	float c;
	float i;
	float n;
	placed_rec_t *rec;
	vector org;
	if (!Net_IsClient(player))
		return;
	chunks = ceil(placed_count / PLACED_CHUNK);
	if (chunks < 1)
		chunks = 1;
	for (c = 0; c < chunks; c++)
	{
		msg_entity = player;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_PLACED);
		WriteString(MSG_MULTICAST, (c == 0) ? ack : "");
		WriteByte(MSG_MULTICAST, c);
		WriteByte(MSG_MULTICAST, chunks);
		n = placed_count - c * PLACED_CHUNK;
		if (n > PLACED_CHUNK)
			n = PLACED_CHUNK;
		WriteByte(MSG_MULTICAST, n);
		for (i = 0; i < n; i++)
		{
			rec = &placed_recs[c * PLACED_CHUNK + i];
			org = rec->org;
			if (rec->ent)
			{
				if (rec->ent != world)
					org = rec->ent.origin;
			}
			WriteFloat(MSG_MULTICAST, rec->id);
			WriteByte(MSG_MULTICAST, rec->tmpl);
			WriteCoord(MSG_MULTICAST, org_x);
			WriteCoord(MSG_MULTICAST, org_y);
			WriteCoord(MSG_MULTICAST, org_z);
			WriteFloat(MSG_MULTICAST, rec->yaw);
			WriteString(MSG_MULTICAST, rec->keys);
		}
		multicast('0 0 0', MULTICAST_ONE_R);
	}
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
	if (player.place_next > time)
		return FALSE;
	player.place_next = time + 0.15;
	return TRUE;
};

float(vector org) Placed_OrgOk =
{
	if (org_x != org_x || org_y != org_y || org_z != org_z)
		return FALSE; // NaN
	if (fabs(org_x) > 30000 || fabs(org_y) > 30000 || fabs(org_z) > 10000)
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

void(float tmpl, vector org, float yaw) CSEv_PlaceEnt_fvf =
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
	if (!Placed_OrgOk(org))
	{
		Placed_SendList(self, "Placed: origin out of bounds");
		return;
	}
	// no distance-from-body check: editor camera flies independently of the
	// unspawned developer body; Placed_OrgOk bounds + developer gate apply
	if (placed_count >= PLACED_MAX)
	{
		Placed_SendList(self, "Placed: placed.ent is full (1000)");
		return;
	}
	rec = &placed_recs[placed_count];
	rec->id = placed_next_id;
	placed_next_id++;
	rec->tmpl = tmpl;
	rec->org = org;
	rec->yaw = Placed_NormYaw(yaw);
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
		Placed_SendList(self, sprintf("Placed %s #%g but SAVE FAILED - check data/data/area_ents/elderfen/placed.ent is writable", placed_templates[tmpl].label, rec->id));
		return;
	}
	print(sprintf("Placed: %s #%g at %v yaw %g\n", placed_templates[tmpl].label, rec->id, org, rec->yaw));
	Placed_SendList(self, strcat(sprintf("Placed %s #%g", placed_templates[tmpl].label, rec->id), Placed_NpcWarning(tmpl)));
};

void(float id, vector org, float yaw) CSEv_PlaceMove_fvf =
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
	if (!Placed_OrgOk(org))
	{
		Placed_SendList(self, "Placed: origin out of bounds");
		return;
	}
	// no distance-from-body check: editor camera flies independently of the
	// unspawned developer body; Placed_OrgOk bounds + developer gate apply
	rec->org = org;
	rec->yaw = Placed_NormYaw(yaw);
	Placed_DespawnRec(rec);
	Placed_SpawnRec(rec);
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
	if (strlen(value) > 96)
		return "Placed: value too long";
	if (strstrofs(value, "\"", 0) >= 0 || strstrofs(value, "\\", 0) >= 0 || strstrofs(value, "\n", 0) >= 0)
		return "Placed: quote/backslash/newline cannot round-trip in entity data";
	// string keys
	if (key == "displayname" || key == "netname" || key == "monster_id" ||
		key == "loottable" || key == "main_hand" || key == "off_hand" ||
		key == "gender" || key == "model" || key == "spell_name" || key == "color")
	{
		if (value == "")
			return strcat("Placed: ", key, " cannot be empty");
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
	else if (key == "canbackstab") { lo = 0; hi = 1; }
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
	if (v != v || v < lo || v > hi)
		return sprintf("Placed: %s must be %g-%g", key, lo, hi);
	return "";
};

// current value of key in a rec's key text, "" if absent
string(string keys, string key) Placed_GetKey =
{
	string prefix;
	string line;
	float pos;
	float nl;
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

// key text with key set to value (line replaced in place, or appended)
string(string keys, string key, string value) Placed_SetKeyText =
{
	string prefix;
	string newline;
	string out;
	string line;
	float pos;
	float nl;
	float done;
	prefix = strcat("\"", key, "\" \"");
	newline = strcat("\"", key, "\" \"", value, "\"\n");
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
		if (!done && substring(line, 0, strlen(prefix)) == prefix)
		{
			out = strcat(out, newline);
			done = TRUE;
			continue;
		}
		out = strcat(out, line, "\n");
	}
	if (!done)
		out = strcat(out, newline);
	return out;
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
	// keep min/max pairs sane against the record's other half
	if (key == "attack_power_min" || key == "gold_min" || key == "exp_min")
	{
		string maxkey;
		maxkey = "attack_power_max";
		if (key == "gold_min")
			maxkey = "gold";
		if (key == "exp_min")
			maxkey = "exp";
		if (Placed_GetKey(rec->keys, maxkey) != "")
		{
			if (stof(value) > stof(Placed_GetKey(rec->keys, maxkey)))
			{
				Placed_SendList(self, sprintf("Placed: %s cannot exceed %s (%s)", key, maxkey, Placed_GetKey(rec->keys, maxkey)));
				return;
			}
		}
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
	Placed_SendList(self, sprintf("Placed: %g live entities (data/data/area_ents/elderfen/placed.ent)", placed_count));
};
