//
// /stuck (2026-12-11): gets a player out of terrain or an object they can't move out of.
//
//   1. No "are you really stuck?" test (removed 2026-12-22): it kept refusing players who could slide
//      up/down a slope or shuffle inside a wedge (e.g. between the vista arch and the terrain) but
//      couldn't actually get out. The 30 minute cooldown + combat lock are the anti-abuse gate.
//   2. Look for the nearest flat, safe spot (standing room, ground under it, not in water, room to walk
//      away from it), searching outward and sampling the ground surface in each column so a spot up or
//      down a slope is found, not just spots level with the player. Move them there.
//   3. Nothing found: send them to the last bonfire they rested at (any map). If they never rested at one, to
//      this map's spawn point, where a respawn would put them.
//
// Not allowed while dead, in combat, resting at a bonfire or sparring. Usable once every STK_COOLDOWN seconds.
// The cooldown is real time (UTC wall clock, same as the spouse teleport and quest cooldowns): it survives
// logging out, server restarts and map changes, and is written to disk before the player is moved.
//
// SAVED in chr/<name>.stk (key=value lines + CHECKSUM, written atomically like the friends list):
//   DAY / SEC          UTC day number and second of day of the last use
//   BONFIRE_MAP        mapname of the last bonfire rested at ("" = none yet), BONFIRE_X/Y/Z/YAW where they stood
//   FIRES / TP_DAY / TP_SEC   bonfires rested at (bits) and last use of the Transport spell (sv_transport.qc), ARRIVE_FIRE its target
//   ARRIVE             map a /stuck transfer is heading to ("" = none), see Stk_Arrive
// A separate file keeps this out of the .chr format (sv_saveload.qc) and its section rewrites.
//
// HOOKS (all in sv_chat.qc, because it is the file that already runs per player and per chat line):
//   CSEv_Chat_fs  "/stuck"      -> Stuck_Command   (the client sends it as a plain say line, like /played)
//   Chat_Think    every frame   -> Stuck_Think     (loads the file once per login, records bonfires, finishes transfers)
//   Chat_PlayerLeft             -> Stuck_PlayerLeft
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call with
// side effects, or an index that's only valid when the left side is true, on the right of them.
//

#define STK_COOLDOWN 1800 // seconds between uses (30 minutes)
#define STK_PROBE 24 // how far a "can I walk away" probe goes, units
#define STK_MOVE_FRAC 0.5 // a probe that gets at least this far counts as room to move
#define STK_MINS '-16 -16 0' // standing hull: every destination must fit it
#define STK_MAXS '16 16 56'
#define STK_DROP 64 // a spot needs ground within this far below it (no floating, no chasm edges)
#define STK_RING 16 // search ring spacing, units
#define STK_DZ 32 // search height step, units
#define STK_DIRS 16 // directions per search ring
#define STK_ARRIVE_WINDOW 180 // a map transfer arrival is only honoured this many seconds after the /stuck
#define STK_XFER_WAIT 20 // still on this node this long after asking for a map transfer = it didn't happen

#define STK_FLAT_NZ 0.6 // ground normal z a rescue spot wants (properly flat, not a slide slope)
#define STK_OK_NZ 0.45 // fallback rescue spot normal z, still well above the slide range
#define STK_RESCUE_R 1152 // how far out the flat-spot search goes, units
#define STK_RESCUE_STEP 48 // rescue search ring spacing, units
#define STK_RESCUE_MINR 64 // a rescue spot must be at least this far from where they are (not the same wedge)
#define STK_RESCUE_UP 640 // a rescue spot may be at most this far above the player (no arch/city-top hops)
#define STK_RESCUE_DOWN 768 // ... or this far below

.float stk_loaded; // chr/<name>.stk was read for this login on this node
.float stk_load_failed; // a .stk copy existed but neither verified: Stk_Save refuses (cook pass B, quest pattern)
.float stk_day; // UTC day number of the last use, 0 = never
.float stk_sec; // seconds since midnight UTC of the last use
.string stk_bmap; // mapname of the last bonfire rested at, "" = none
.vector stk_borg; // where the player stood there
.float stk_byaw; // and which way they faced
.string stk_arrive; // map a /stuck (or death-respawn) transfer is heading to, "" = none
.float stk_arrive_respawn; // stk_arrive is a death respawn, not /stuck: no cooldown, no arrive-window expiry
.float stk_arrive_day; // UTC day stk_arrive was set (window check for /stuck arrivals)
.float stk_arrive_sec; // seconds since midnight UTC stk_arrive was set
.float stk_xfer_deadline; // server time after which an unfinished transfer request is given up, 0 = none
.float stk_arrive_fire; // that transfer is the Transport spell: bonfire to arrive at (index into Fire_Table) + 1, 0 = not
.float tpt_day; // UTC day and second of the last Transport, day 0 = never
.float tpt_sec;
float(entity p, float slot) Transport_Place;
void(entity p) Transport_Think;
.float stk_sitting; // was resting at a bonfire last frame (to spot the moment they sit down)

// stk_dest (result of Stk_TrySpot / Stk_FindSpot) is defined in sv_customdefs.qc:
// the spouse teleport in sv_social.qc, which compiles before this file, reuses the search.

// =========================================================
// HELPERS
// =========================================================

// A cluster node name ("mines", "world.hmp", ...): letters, digits, _, - and . only.
// Anything else (a damaged or edited file) is refused, it would end up in clustertransfer.
float(string m) Stk_MapOk =
{
	float i;
	float n;
	string c;

	n = strlen(m);
	if (n < 1)
		return FALSE;
	if (n > 32)
		return FALSE;

	m = strtolower(m);
	for (i = 0; i < n; i++)
	{
		c = substring(m, i, 1);
		if (strstrofs("abcdefghijklmnopqrstuvwxyz0123456789_.-", c, 0) < 0)
			return FALSE;
	}
	return TRUE;
};

// Cluster node names are the loaded map's svs.name and the engine matches
// them with an exact strcmp, forking a new node on any mismatch. A .bsp map
// announces its bare name ("mines"), the heightmap announces its filename
// ("world.hmp") -- the leaf's ccmd_serveraddress overwrites the node name
// with svs.name after load. So normalize to the NODE name before storing,
// comparing or transferring: lowercase, strip a trailing .bsp, keep .hmp,
// and map a bare "world" (old .stk saves) to "world.hmp". Asking the
// cluster for ":world" forks a duplicate overworld node (node 3 bug).
string(string m) Stk_NormMap =
{
	float n;

	m = strtolower(m);
	n = strlen(m);
	if (n > 4)
	{
		if (substring(m, n - 4, 4) == ".bsp")
			m = substring(m, 0, n - 4);
	}
	if (m == "world")
		m = "world.hmp";
	return m;
};

// Seconds until /stuck can be used again, 0 = ready now. Same elapsed math and clock-jump guard as
// Marriage_TeleportCooldownLeft (sv_social.qc): a clock that moved backwards doesn't lock it.
float(entity p) Stk_CooldownLeft =
{
	float elapsed;

	if (!p.stk_day)
		return 0; // never used
	Quest_UpdateNow();
	elapsed = (quest_now_day - p.stk_day) * 86400 + (quest_now_sec - p.stk_sec);
	if (elapsed < 0)
		return 0;
	if (elapsed >= STK_COOLDOWN)
		return 0;
	return STK_COOLDOWN - elapsed;
};

// Seconds since the last use, a big number when never used
float(entity p) Stk_SinceUse =
{
	if (!p.stk_day)
		return 999999999;
	Quest_UpdateNow();
	return (quest_now_day - p.stk_day) * 86400 + (quest_now_sec - p.stk_sec);
};

void(entity p) Stk_ClearFields =
{
	p.stk_load_failed = FALSE; // Stk_Load re-decides this from the files on disk
	p.stk_day = 0;
	p.stk_sec = 0;
	p.stk_bmap = "";
	p.stk_borg = '0 0 0';
	p.stk_byaw = 0;
	p.stk_arrive = "";
	p.stk_arrive_respawn = FALSE;
	p.stk_arrive_day = 0;
	p.stk_arrive_sec = 0;
	p.stk_xfer_deadline = 0;
	p.stk_arrive_fire = 0;
	p.tpt_day = 0;
	p.tpt_sec = 0;
	p.wg_go = p.wg_gobots = p.wg_nobots = p.wg_wins = p.wg_games = p.wg_yaw = p.wg_side = 0;
	p.wg_ban_day = p.wg_ban_sec = 0;
	p.wg_org = '0 0 0';
};

// =========================================================
// SAVE / LOAD (chr/<name>.stk)
// =========================================================

// FALSE if it couldn't be written. The in-memory values stay either way.
void(entity p) WorldMap_Load; // sv_worldmap.qc
void(entity p) WorldMap_Think;

float(entity p) Stk_Save =
{
	float f;
	string filename;
	vector o;

	if (p.loginname == "")
		return FALSE;
	if (!CharName_IsSafe(p.loginname))
		return FALSE;
	// A load that failed verification on every copy on disk must not be
	// followed by a save (cook pass B, mirroring Quest_SavePlayer): the
	// in-memory state started empty, and writing it would overwrite the
	// corrupt-but-recoverable bonfire/Transport/War Games record for good.
	// The session keeps working in memory; only persistence is refused.
	if (p.stk_load_failed)
	{
		print("^1Stuck: not saving chr/", p.loginname, ".stk, the file failed verification\n");
		return FALSE;
	}

	filename = strcat("chr/", p.loginname, ".stk");

	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
	{
		print("^1Stuck: can't write ", filename, "\n");
		return FALSE;
	}

	o = p.stk_borg;
	fputs(f, "DAY=", ftos(p.stk_day), "\n");
	fputs(f, "SEC=", ftos(p.stk_sec), "\n");
	fputs(f, "BONFIRE_MAP=", p.stk_bmap, "\n");
	fputs(f, "BONFIRE_X=", ftos(o_x), "\n");
	fputs(f, "BONFIRE_Y=", ftos(o_y), "\n");
	fputs(f, "BONFIRE_Z=", ftos(o_z), "\n");
	fputs(f, "BONFIRE_YAW=", ftos(p.stk_byaw), "\n");
	fputs(f, "ARRIVE=", p.stk_arrive, "\n");
	fputs(f, "ARRIVE_RESPAWN=", ftos(p.stk_arrive_respawn), "\n");
	fputs(f, "ARRIVE_DAY=", ftos(p.stk_arrive_day), "\n");
	fputs(f, "ARRIVE_SEC=", ftos(p.stk_arrive_sec), "\n");
	fputs(f, "ARRIVE_FIRE=", ftos(p.stk_arrive_fire), "\n");
	fputs(f, "TP_DAY=", ftos(p.tpt_day), "\n");
	fputs(f, "TP_SEC=", ftos(p.tpt_sec), "\n");
	o = p.wg_org; // War Games (sv_wargames.qc)
	fputs(f, "WG_GO=", ftos(p.wg_go), "\n");
	fputs(f, "WG_GOBOTS=", ftos(p.wg_gobots), "\n");
	fputs(f, "WG_NOBOTS=", ftos(p.wg_nobots), "\n");
	fputs(f, "WG_SIDE=", ftos(p.wg_side), "\n");
	fputs(f, "WG_WINS=", ftos(p.wg_wins), "\n");
	fputs(f, "WG_GAMES=", ftos(p.wg_games), "\n");
	fputs(f, "WG_BAN_DAY=", ftos(p.wg_ban_day), "\n");
	fputs(f, "WG_BAN_SEC=", ftos(p.wg_ban_sec), "\n");
	fputs(f, "WG_X=", ftos(o_x), "\n");
	fputs(f, "WG_Y=", ftos(o_y), "\n");
	fputs(f, "WG_Z=", ftos(o_z), "\n");
	fputs(f, "WG_YAW=", ftos(p.wg_yaw), "\n");
	fclose(f);

	// Checksum the temp file and swap it in atomically, keeping the previous copy as .bak (sv_saveload.qc)
	if (!SaveFile_CommitFile(filename))
	{
		print("^1Stuck: can't save ", filename, "\n");
		return FALSE;
	}
	return TRUE;
};

// A whole number 0 .. most, 0 for anything else
float(string value, float most) Stk_Whole =
{
	float v = stof(value);
	if (v > 0)
	{
		if (v <= most)
			return floor(v);
	}
	return 0;
};

// Read one copy of the file into the player's fields. FALSE if it's missing or fails its checksum
// (checked first, so a damaged file changes nothing). Values are bounded: a hand edited file can't
// give a negative cooldown or a bonfire outside the map.
float(entity p, string filename) Stk_ParseFile =
{
	float f;
	string line;
	string key;
	string value;
	float sep;
	vector o;

	if (!SaveFile_VerifyFileChecksum(filename))
		return FALSE;

	f = fopen(filename, FILE_READ);
	if (f < 0)
		return FALSE;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;

		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);

		if (key == "DAY")
			p.stk_day = stof(value);
		else if (key == "SEC")
			p.stk_sec = stof(value);
		else if (key == "BONFIRE_MAP")
			p.stk_bmap = value;
		else if (key == "BONFIRE_X")
		{
			o = p.stk_borg;
			o_x = stof(value);
			p.stk_borg = o;
		}
		else if (key == "BONFIRE_Y")
		{
			o = p.stk_borg;
			o_y = stof(value);
			p.stk_borg = o;
		}
		else if (key == "BONFIRE_Z")
		{
			o = p.stk_borg;
			o_z = stof(value);
			p.stk_borg = o;
		}
		else if (key == "BONFIRE_YAW")
			p.stk_byaw = stof(value);
		else if (key == "ARRIVE")
			p.stk_arrive = value;
		else if (key == "ARRIVE_RESPAWN")
			p.stk_arrive_respawn = stof(value);
		else if (key == "ARRIVE_DAY")
			p.stk_arrive_day = stof(value);
		else if (key == "ARRIVE_SEC")
			p.stk_arrive_sec = stof(value);
		else if (key == "ARRIVE_FIRE")
			p.stk_arrive_fire = Stk_Whole(value, TRANSPORT_FIRES);
		else if (key == "TP_DAY")
			p.tpt_day = Stk_Whole(value, 9999999);
		else if (key == "TP_SEC")
			p.tpt_sec = Stk_Whole(value, 86399);
		else if (key == "WG_GO")
			p.wg_go = (stof(value) < 0) ? -1 : Stk_Whole(value, WG_MODES);
		else if (key == "WG_GOBOTS")
			p.wg_gobots = Stk_Whole(value, 1);
		else if (key == "WG_NOBOTS")
			p.wg_nobots = Stk_Whole(value, 1);
		else if (key == "WG_SIDE")
			p.wg_side = Stk_Whole(value, 2);
		else if (key == "WG_WINS")
			p.wg_wins = Stk_Whole(value, 99999);
		else if (key == "WG_GAMES")
			p.wg_games = Stk_Whole(value, 99999);
		else if (key == "WG_BAN_DAY")
			p.wg_ban_day = Stk_Whole(value, 999999);
		else if (key == "WG_BAN_SEC")
			p.wg_ban_sec = Stk_Whole(value, 90000);
		else if (key == "WG_X")
			p.wg_org = [bound(-65536, stof(value), 65536), p.wg_org_y, p.wg_org_z];
		else if (key == "WG_Y")
			p.wg_org = [p.wg_org_x, bound(-65536, stof(value), 65536), p.wg_org_z];
		else if (key == "WG_Z")
			p.wg_org = [p.wg_org_x, p.wg_org_y, bound(-65536, stof(value), 65536)];
		else if (key == "WG_YAW")
			p.wg_yaw = stof(value);
	}
	fclose(f);

	// Bounds
	if (p.stk_day < 0)
		p.stk_day = 0;
	if (p.stk_sec < 0)
		p.stk_sec = 0;
	if (p.stk_sec > 86399)
		p.stk_sec = 86399;

	if (!Stk_MapOk(p.stk_bmap))
	{
		p.stk_bmap = "";
		p.stk_borg = '0 0 0';
		p.stk_byaw = 0;
	}
	else
	{
		o = p.stk_borg;
		o_x = bound(-65536, o_x, 65536);
		o_y = bound(-65536, o_y, 65536);
		o_z = bound(-65536, o_z, 65536);
		p.stk_borg = o;
	}
	if (!Stk_MapOk(p.stk_arrive))
	{
		p.stk_arrive = "";
		p.stk_arrive_respawn = FALSE;
	}
	if (p.stk_arrive_day < 0)
		p.stk_arrive_day = 0;
	if (p.stk_arrive_sec < 0)
		p.stk_arrive_sec = 0;
	if (p.stk_arrive_sec > 86399)
		p.stk_arrive_sec = 86399;

	return TRUE;
};

// Once per login on this node: the live file, else its backup, else nothing (never used / no bonfire yet)
void(entity p) Stk_Load =
{
	string filename;
	float f;

	p.stk_loaded = TRUE;
	Stk_ClearFields(p);

	if (p.loginname == "")
		return;
	if (!CharName_IsSafe(p.loginname))
		return;

	filename = strcat("chr/", p.loginname, ".stk");

	f = fopen(filename, FILE_READ);
	if (f >= 0)
	{
		fclose(f);
		if (Stk_ParseFile(p, filename))
			return;
		print("^3Stuck: ", filename, " failed its checksum, trying the backup\n");
		p.stk_load_failed = TRUE; // unless the backup verifies below
	}

	f = fopen(strcat(filename, ".bak"), FILE_READ);
	if (f >= 0)
	{
		fclose(f);
		if (Stk_ParseFile(p, strcat(filename, ".bak")))
		{
			p.stk_load_failed = FALSE; // the backup carried it
			return;
		}
		print("^1Stuck: ", filename, " and its backup failed their checksums, starting empty (saves refused, file kept)\n");
		p.stk_load_failed = TRUE;
	}
};

// Spend the use: stamp the UTC time and write it to disk straight away (before the player is moved), so a
// crash or a quick relog can't refund it. A failed write is logged by Stk_Save; the player still gets
// helped (stranding someone stuck over a disk error would be worse) and the stamp holds for this session.
void(entity p) Stk_Stamp =
{
	Quest_UpdateNow();
	p.stk_day = quest_now_day;
	p.stk_sec = quest_now_sec;
	if (p.stk_arrive != "")
	{
		p.stk_arrive_day = quest_now_day;
		p.stk_arrive_sec = quest_now_sec;
	}
	Stk_Save(p);
};

// =========================================================
// ROOM TO WALK AWAY
// =========================================================

// Could a player with this hull, standing at org, walk away? Probes 8 directions STK_PROBE units: straight,
// and stepped up by the physics' step height (the two tries PM_StepSlideMove makes). Any probe that gets at
// least STK_MOVE_FRAC of the way means yes. mtype is the trace type: MOVE_NOMONSTERS = the world only,
// MOVE_NORMAL = everything solid. org itself must not be inside anything.
float(entity p, vector org, vector hmin, vector hmax, float mtype) Stk_HasRoom =
{
	float i;
	float ang;
	float step;
	float canraise;
	vector dir;
	vector raised;

	step = pm_stepheight;
	if (step <= 0)
		step = 18;

	canraise = FALSE;
	raised = org;
	tracebox(org, hmin, hmax, org + [0, 0, step], mtype, p);
	if (!trace_startsolid)
	{
		raised = trace_endpos;
		if (raised_z > org_z + 1)
			canraise = TRUE;
	}

	for (i = 0; i < 8; i++)
	{
		ang = i * 45 * 0.0174533; // 45 degree steps, in radians
		dir = [cos(ang), sin(ang), 0] * STK_PROBE;

		tracebox(org, hmin, hmax, org + dir, mtype, p);
		if (!trace_startsolid)
		{
			if (trace_fraction >= STK_MOVE_FRAC)
				return TRUE;
		}

		if (canraise)
		{
			tracebox(raised, hmin, hmax, raised + dir, mtype, p);
			if (!trace_startsolid)
			{
				if (trace_fraction >= STK_MOVE_FRAC)
					return TRUE;
			}
		}
	}
	return FALSE;
};

// =========================================================
// FINDING A FREE SPOT
// =========================================================

// Is this a good place to put a player? Standing room, ground under it that can be walked on (the world or a
// map brush, not a monster or a tree), not in water or lava, and room to walk away from it. Rests the player
// on the ground: the result goes in stk_dest.
float(entity p, vector cand) Stk_TrySpot =
{
	vector dest;

	tracebox(cand, STK_MINS, STK_MAXS, cand, MOVE_NORMAL, p);
	if (trace_startsolid)
		return FALSE;

	tracebox(cand, STK_MINS, STK_MAXS, cand - [0, 0, STK_DROP], MOVE_NORMAL, p);
	if (trace_startsolid)
		return FALSE;
	if (trace_fraction >= 1)
		return FALSE; // nothing to stand on
	if (trace_plane_normal_z < pm_maxslope)
		return FALSE; // too steep to stand on
	if (trace_ent != world)
	{
		if (trace_ent.solid != SOLID_BSP)
			return FALSE; // standing on a monster, a tree, another player ...
	}

	dest = trace_endpos;
	if (pointcontents(dest + '0 0 24') <= CONTENT_WATER)
		return FALSE;
	if (pointcontents(dest + '0 0 48') <= CONTENT_WATER)
		return FALSE;

	if (!Stk_HasRoom(p, dest, STK_MINS, STK_MAXS, MOVE_NORMAL))
		return FALSE; // another pit

	stk_dest = dest;
	return TRUE;
};

// The nearest good spot around centre: rings of STK_DIRS directions every STK_RING units out to maxr, and at
// every ring heights 0, STK_DZ ... up to maxdz above centre (each spot then drops to the ground). Nearest ring first.
float(entity p, vector centre, float maxr, float maxdz) Stk_FindSpot =
{
	float r;
	float dz;
	float i;
	float ndirs;
	float ang;
	vector cand;
	vector dir;

	for (r = 0; r <= maxr; r += STK_RING)
	{
		ndirs = STK_DIRS;
		if (r == 0)
			ndirs = 1;

		for (dz = 0; dz <= maxdz; dz += STK_DZ)
		{
			for (i = 0; i < ndirs; i++)
			{
				ang = i * (360 / STK_DIRS) * 0.0174533;
				dir = [cos(ang), sin(ang), 0];
				cand = centre + dir * r;
				cand_z = centre_z + dz;
				if (Stk_TrySpot(p, cand))
					return TRUE;
			}
		}
	}
	return FALSE;
};

// Sample the ground in the column at (x, y) and judge it as a rescue spot. The column is probed in
// height windows above the player (low window first, so the ground beside an arch leg wins over the
// arch top in the same column; a window that starts inside solid is skipped for the next one up).
// Returns the ground normal z when the spot is usable (standing room, world/BSP ground, dry, room to
// walk away, within STK_RESCUE_UP/DOWN of the player), 0 when it isn't. Result spot goes in stk_dest.
float(entity p, float x, float y) Stk_TryColumn =
{
	float w;
	float top;
	vector from;
	vector dest;
	float nz;

	for (w = 0; w < 3; w++)
	{
		if (w == 0)
			top = p.origin_z + 192;
		else if (w == 1)
			top = p.origin_z + 512;
		else
			top = p.origin_z + STK_RESCUE_UP + 64;

		from = [x, y, top];
		tracebox(from, STK_MINS, STK_MAXS, [x, y, p.origin_z - STK_RESCUE_DOWN], MOVE_NORMAL, p);
		if (trace_startsolid)
			continue; // this window starts inside the hill/arch: try higher
		if (trace_fraction >= 1)
			return 0; // no ground in reach below: a drop, not a rescue
		if (trace_ent != world)
		{
			if (trace_ent.solid != SOLID_BSP)
				return 0; // a monster, a tree, another player ...
		}

		dest = trace_endpos;
		nz = trace_plane_normal_z;
		if (dest_z > p.origin_z + STK_RESCUE_UP)
			return 0;
		if (nz < STK_OK_NZ)
			return 0; // a slide slope is what they're escaping, not a destination
		if (pointcontents(dest + '0 0 24') <= CONTENT_WATER)
			return 0;
		if (pointcontents(dest + '0 0 48') <= CONTENT_WATER)
			return 0;

		tracebox(dest + '0 0 1', STK_MINS, STK_MAXS, dest + '0 0 1', MOVE_NORMAL, p);
		if (trace_startsolid)
			return 0;
		if (!Stk_HasRoom(p, dest, STK_MINS, STK_MAXS, MOVE_NORMAL))
			return 0; // another pit

		stk_dest = dest;
		return nz;
	}
	return 0;
};

// The rescue search: rings outward from the player, nearest ring with a properly flat spot
// (normal z >= STK_FLAT_NZ) wins. If no ring out to STK_RESCUE_R has one, the nearest merely-okay
// spot (STK_OK_NZ) seen on the way is used instead. One pass, so a wedged player pays one search.
float(entity p) Stk_FindRescue =
{
	float r;
	float i;
	float ang;
	float nz;
	vector cand;
	vector fallback;
	float have_fallback;

	have_fallback = FALSE;
	fallback = '0 0 0';

	for (r = STK_RESCUE_MINR; r <= STK_RESCUE_R; r += STK_RESCUE_STEP)
	{
		for (i = 0; i < STK_DIRS; i++)
		{
			ang = i * (360 / STK_DIRS) * 0.0174533;
			cand = p.origin + [cos(ang), sin(ang), 0] * r;
			nz = Stk_TryColumn(p, cand_x, cand_y);
			if (nz >= STK_FLAT_NZ)
				return TRUE; // stk_dest already holds it
			if (nz > 0)
			{
				if (!have_fallback)
				{
					have_fallback = TRUE;
					fallback = stk_dest;
				}
			}
		}
	}

	if (have_fallback)
	{
		stk_dest = fallback;
		return TRUE;
	}
	return FALSE;
};

// Put the player at dest and clear what would turn the move into fall damage or a leftover push
void(entity p, vector dest) Stk_MoveTo =
{
	setorigin(p, dest);
	Bonfire_StandUp(p);
	p.velocity = '0 0 0';
	p.fall_maxspeed = 0;
	p.inair_count = 0;
	p.pm_landed = FALSE;
	p.pm_landspeed = 0;
};

// =========================================================
// BONFIRES
// =========================================================

// The player just sat down at a bonfire: remember where (and on which map). It's where they were standing,
// so it's a spot they could stand on.
void(entity p) Stk_RecordBonfire =
{
	vector d;

	// Called directly from bonfire_use (sv_npc.qc) the moment they sit, as
	// well as from Stuck_Think: load first so the save below can't wipe a
	// stored /stuck cooldown or pending arrival with zeroed fields.
	if (!p.stk_loaded)
		Stk_Load(p);
	p.stk_sitting = TRUE;

	string here = Stk_NormMap(mapname);
	if (!Stk_MapOk(here))
		return;

	if (p.stk_bmap == here)
	{
		d = p.stk_borg - p.origin;
		if (d * d < 1)
			return; // already recorded
	}

	p.stk_bmap = here;
	p.stk_borg = p.origin;
	p.stk_byaw = p.angles_y;
	Stk_Save(p);
};

// A Transport that was paid for (mana + cooldown, sv_transport.qc
// Transport_Finish) but never placed the player: give both back and say
// so, instead of the old silent loss. The marker is already cleared by
// the caller, so this can only run once per cast.
void(entity p, string why) Transport_Refund =
{
	p.tpt_day = 0;
	p.tpt_sec = 0;
	p.mana = min(p.max_mana, p.mana + TRANSPORT_MANA);
	Stk_Save(p);
	EventLog(p, strcat("^1", why, " Your mana is back and Transport is ready again.\n"));
};

// Just arrived on a map after /stuck sent the player to a bonfire on it (the map transfer put them at the
// map's spawn point): move them to the bonfire. Only honoured shortly after the /stuck, so a request that
// never completed can't hijack a later map change. The pending marker is cleared first, whatever happens.
void(entity p) Stk_Arrive =
{
	string want;
	float was_respawn;
	float elapsed;
	float fire;

	if (p.stk_arrive == "")
		return;

	want = p.stk_arrive;
	was_respawn = p.stk_arrive_respawn;
	fire = p.stk_arrive_fire;
	p.stk_arrive_fire = 0;
	elapsed = 0;
	if (p.stk_arrive_day)
	{
		Quest_UpdateNow();
		elapsed = (quest_now_day - p.stk_arrive_day) * 86400 + (quest_now_sec - p.stk_arrive_sec);
	}
	else
		elapsed = Stk_SinceUse(p);
	p.stk_arrive = "";
	p.stk_arrive_respawn = FALSE;
	p.stk_arrive_day = 0;
	p.stk_arrive_sec = 0;
	Stk_Save(p);

	// A death respawn has no expiry: if the transfer (or a disconnect
	// mid-transfer) delayed arrival past the /stuck window, they still
	// wake at their bonfire. /stuck arrivals keep the window so a stale
	// request can't hijack a later voluntary map change.
	if (!was_respawn)
	{
		if (elapsed > STK_ARRIVE_WINDOW)
		{
			if (fire) // paid for, arrived too late to honour: refund, never silent
				Transport_Refund(p, "The way to that bonfire faded before you arrived.");
			return;
		}
	}
	if (Stk_NormMap(want) != Stk_NormMap(mapname))
	{
		if (fire)
			Transport_Refund(p, "The way to that bonfire did not open.");
		return;
	}
	if (fire) // the Transport spell
	{
		if (p.health <= 0 || p.deadflag != DEAD_NO)
		{
			Transport_Refund(p, "You arrived in no state to step out by that fire.");
			return;
		}
		if (!Transport_Place(p, fire - 1))
			Transport_Refund(p, "There is no room at that bonfire right now, you stay where you arrived.");
		return;
	}
	if (Stk_NormMap(p.stk_bmap) != Stk_NormMap(mapname))
		return;

	if (!Stk_FindSpot(p, p.stk_borg, 64, 32))
	{
		if (!Stk_FindSpot(p, p.stk_borg, 256, 128))
		{
			Social_Notify(p, "^1Your bonfire is blocked right now, you stay where you arrived.");
			return;
		}
	}

	Stk_MoveTo(p, stk_dest);
	p.angles = [0, p.stk_byaw, 0];
	p.fixangle = TRUE;
	if (was_respawn)
		Social_Notify(p, "^2You wake at the bonfire you last rested at.");
	else
		Social_Notify(p, "^2You arrive at the bonfire you last rested at.");
};


// Death respawn at the last bonfire rested at (Jeremy 2026-12-24: a friend
// always woke at the Elderfen Mines entrance -- PlayerSpawn(3) only ever
// used get_spawn_point(), i.e. the info_player_start for the spawnloc the
// last changelevel trigger set, and never consulted the bonfire record
// /stuck already persisted). Resting sets the record (Stk_RecordBonfire,
// called from bonfire_use and Stuck_Think) in chr/<name>.stk, so it
// survives logout, restart and map changes.
// Returns: 0 = no bonfire recorded, or its spot is blocked (caller uses
// the map spawn point); 1 = placed at the bonfire on this map (clear-spot
// search, never inside the fire/props/other players); 2 = bonfire is on
// another map: with allow_transfer a cluster transfer is started and
// Stk_Arrive finishes the move there, without it (combat-log death on
// disconnect) only the persisted arrival marker is set, so the next login
// on that map wakes at the bonfire.
float(entity p, float allow_transfer) Stk_RespawnAtBonfire =
{
	if (!p.stk_loaded)
		Stk_Load(p);
	if (p.stk_bmap == "")
		return 0;

	if (Stk_NormMap(p.stk_bmap) == Stk_NormMap(mapname))
	{
		if (!Stk_FindSpot(p, p.stk_borg, 64, 32))
		{
			if (!Stk_FindSpot(p, p.stk_borg, 256, 128))
				return 0; // blocked: map spawn beats spawning inside geometry
		}
		Stk_MoveTo(p, stk_dest);
		p.angles = [0, p.stk_byaw, 0];
		p.fixangle = TRUE;
		return 1;
	}

	p.stk_arrive = Stk_NormMap(p.stk_bmap);
	p.stk_arrive_respawn = TRUE;
	p.stk_arrive_fire = 0;
	Quest_UpdateNow();
	p.stk_arrive_day = quest_now_day;
	p.stk_arrive_sec = quest_now_sec;
	if (allow_transfer)
		p.stk_xfer_deadline = time + STK_XFER_WAIT;
	Stk_Save(p); // marker must reach disk before the transfer / disconnect
	if (allow_transfer)
	{
		Social_Notify(p, "^2You wake at the bonfire you last rested at ...");
		clustertransfer(p, strcat(":", Stk_NormMap(p.stk_bmap)));
	}
	return 2;
};

// =========================================================
// HOOKS (sv_chat.qc)
// =========================================================

// Every frame for logged in players (Chat_Think)
void(entity p) Stuck_Think =
{
	if (p.loginname == "")
		return;

	// First frame of this login on this node: read the file. A player arriving by /stuck's map transfer is moved now.
	if (!p.stk_loaded)
	{
		Stk_Load(p);
		WorldMap_Load(p); // sv_worldmap.qc
		if (WG_Active())
			WG_Arrive(p); // sv_wargames.qc
		else if (p.wg_go < 0)
			WG_ArriveHome(p);
		else
		{
			if (p.wg_go) // set out for a battle and never got there
			{
				p.wg_go = 0;
				Stk_Save(p);
			}
			Stk_Arrive(p);
		}
	}

	// Sat down at a bonfire this frame?
	if (p.bonfire)
	{
		if (!p.stk_sitting)
		{
			p.stk_sitting = TRUE;
			Stk_RecordBonfire(p);
		}
	}
	else
		p.stk_sitting = FALSE;
	Transport_Think(p);
	WorldMap_Think(p);

	// A map transfer that never happened (the player is still here):
	// /stuck gets its use back; a death respawn falls back to this map's
	// spawn point instead of stranding the revived player at their corpse.
	if (p.stk_xfer_deadline)
	{
		if (time > p.stk_xfer_deadline)
		{
			entity spot;
			p.stk_xfer_deadline = 0;
			if (p.wg_go)
				WG_TransferFailed(p);
			else if (p.stk_arrive_respawn)
			{
				p.stk_arrive = "";
				p.stk_arrive_respawn = FALSE;
				p.stk_arrive_day = 0;
				p.stk_arrive_sec = 0;
				Stk_Save(p);
				spot = world;
				for (spot = world; (spot = find(spot, classname, "info_player_start")); )
				{
					if (spot.spawnloc == p.spawnloc)
						break;
				}
				if (!spot)
					spot = find(world, classname, "info_player_start");
				if (spot)
				{
					Stk_MoveTo(p, spot.origin + '0 0 1');
					p.angles = spot.angles;
					p.fixangle = TRUE;
					CSEv_Player_SaveChar(p, 0);
				}
				Social_Notify(p, "^1The map change to your bonfire didn't happen, so you wake at the spawn point.");
			}
			else if (p.stk_arrive_fire)
			{
				p.stk_arrive = "";
				p.stk_arrive_fire = 0;
				p.stk_arrive_day = 0;
				p.stk_arrive_sec = 0;
				p.tpt_day = 0;
				p.tpt_sec = 0;
				p.mana = min(p.max_mana, p.mana + TRANSPORT_MANA);
				Stk_Save(p);
				EventLog(p, "^1The way did not open. Your mana is back, try again.\n");
			}
			else
			{
				p.stk_arrive = "";
				p.stk_arrive_day = 0;
				p.stk_arrive_sec = 0;
				p.stk_day = 0;
				p.stk_sec = 0;
				Stk_Save(p);
				Social_Notify(p, "^1The map change didn't happen, so /stuck was not used up. Try again.");
			}
		}
	}
};

// The player is leaving this node (logout or map change): nothing may carry over to the next client in the slot.
// Never saves here: a map transfer has already written the file, and the new node reads it.
void(entity p) Stuck_PlayerLeft =
{
	p.stk_loaded = FALSE;
	p.stk_sitting = FALSE;
	Stk_ClearFields(p);
};

// "/stuck"
void(entity p) Stuck_Command =
{
	float left;
	float found;
	entity spot;
	vector dest;

	if (!Social_CanAct(p))
		return;

	if (!p.stk_loaded)
		Stk_Load(p);

	if (WG_Active())
	{
		WG_Stuck(p); // sv_wargames.qc: in a running battle, once a minute and no godmode
		return;
	}
	if (p.health <= 0 || p.deadflag != DEAD_NO)
	{
		Social_Notify(p, "^1You can't use /stuck while dead.");
		return;
	}
	if (p.incombat || p.incombat_finished > time)
	{
		Social_Notify(p, "^1You can't use /stuck while in combat.");
		return;
	}
	if (p.bonfire)
	{
		Social_Notify(p, "^1You can't use /stuck while resting at a bonfire. Stand up first.");
		return;
	}
	if (p.spar_with != world)
	{
		Social_Notify(p, "^1You can't use /stuck during a spar.");
		return;
	}
	if (p.stk_xfer_deadline)
	{
		Social_Notify(p, "^3You are already being moved, please wait.");
		return;
	}

	left = Stk_CooldownLeft(p);
	if (left > 0)
	{
		Social_Notify(p, sprintf("^1You can use /stuck again in %s.", Played_FormatDuration(left)));
		return;
	}

	// No stuck test: if they typed it, free them (cooldown + combat lock above are the gate).
	// 1. The nearest flat, safe spot, searching outward over the actual ground surface; then the
	//    older level-with-the-player search as a backstop (tight BSP spots the column probe rejects).
	found = Stk_FindRescue(p);
	if (!found)
		found = Stk_FindSpot(p, p.origin, 128, 64);
	if (!found)
		found = Stk_FindSpot(p, p.origin, 384, 256);
	if (found)
	{
		dest = stk_dest;
		Stk_Stamp(p);
		Stk_MoveTo(p, dest);
		Social_Notify(p, "^2You were moved to a flat spot nearby. ^7/stuck can be used again in 30 minutes.");
		Client_PlaySound(p, "menu/btn_login.wav");
		return;
	}

	// 2. Nothing free nearby: the last bonfire. On another map that's a map transfer (Stk_Arrive finishes it there).
	if (p.stk_bmap != "")
	{
		if (Stk_NormMap(p.stk_bmap) != Stk_NormMap(mapname))
		{
			p.stk_arrive = Stk_NormMap(p.stk_bmap);
			p.stk_xfer_deadline = time + STK_XFER_WAIT;
			Stk_Stamp(p); // also writes ARRIVE: the new node reads it
			Social_Notify(p, "^2Couldn't free you here. Sending you to the bonfire you last rested at ... ^7/stuck can be used again in 30 minutes.");
			clustertransfer(p, strcat(":", Stk_NormMap(p.stk_bmap)));
			return;
		}

		found = Stk_FindSpot(p, p.stk_borg, 64, 32);
		if (!found)
			found = Stk_FindSpot(p, p.stk_borg, 256, 128);
		if (found)
			dest = stk_dest;
		else
			dest = p.stk_borg + '0 0 1'; // where they stood when they sat down

		Stk_Stamp(p);
		Stk_MoveTo(p, dest);
		p.angles = [0, p.stk_byaw, 0];
		p.fixangle = TRUE;
		Social_Notify(p, "^2Couldn't free you here. You were sent to the bonfire you last rested at. ^7/stuck can be used again in 30 minutes.");
		Client_PlaySound(p, "menu/btn_login.wav");
		return;
	}

	// 3. Never rested at a bonfire: this map's spawn point, the one a respawn uses
	spot = world;
	for (spot = world; (spot = find(spot, classname, "info_player_start")); )
	{
		if (spot.spawnloc == p.spawnloc)
			break;
	}
	if (!spot)
		spot = find(world, classname, "info_player_start");
	if (!spot)
	{
		Social_Notify(p, "^1Couldn't free you, and there is nowhere to send you on this map. /stuck was not used up. Please ask an admin.");
		return;
	}

	Stk_Stamp(p);
	Stk_MoveTo(p, spot.origin + '0 0 1');
	p.angles = spot.angles;
	p.fixangle = TRUE;
	Social_Notify(p, "^2Couldn't free you here, and you haven't rested at a bonfire yet. You were sent to the spawn point. ^7/stuck can be used again in 30 minutes.");
	Client_PlaySound(p, "menu/btn_login.wav");
};
