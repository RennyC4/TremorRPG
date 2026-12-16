//
// /stuck (2026-12-11): gets a player out of terrain or an object they can't move out of.
//
//   1. Is the player really stuck? Their hull is inside the world, or boxed in so tightly that no step in any
//      of 8 directions is possible (flat, or stepped up like the physics does). If not, they're told so and the
//      command is NOT used up.
//   2. Stuck: look for the nearest free spot (standing room, ground under it, not in water, room to walk away
//      from it) around them, first close by, then wider. Move them there.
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

#define STK_FREE 0 // not stuck
#define STK_SOLID 1 // hull inside the world
#define STK_BOXED 2 // hull free but nowhere to walk

.float stk_loaded; // chr/<name>.stk was read for this login on this node
.float stk_day; // UTC day number of the last use, 0 = never
.float stk_sec; // seconds since midnight UTC of the last use
.string stk_bmap; // mapname of the last bonfire rested at, "" = none
.vector stk_borg; // where the player stood there
.float stk_byaw; // and which way they faced
.string stk_arrive; // map a /stuck transfer is heading to, "" = none
.float stk_xfer_deadline; // server time after which an unfinished transfer request is given up, 0 = none
.float stk_sitting; // was resting at a bonfire last frame (to spot the moment they sit down)

vector stk_dest; // result of Stk_TrySpot / Stk_FindSpot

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
	p.stk_day = 0;
	p.stk_sec = 0;
	p.stk_bmap = "";
	p.stk_borg = '0 0 0';
	p.stk_byaw = 0;
	p.stk_arrive = "";
	p.stk_xfer_deadline = 0;
};

// =========================================================
// SAVE / LOAD (chr/<name>.stk)
// =========================================================

// FALSE if it couldn't be written. The in-memory values stay either way.
float(entity p) Stk_Save =
{
	float f;
	string filename;
	vector o;

	if (p.loginname == "")
		return FALSE;
	if (!CharName_IsSafe(p.loginname))
		return FALSE;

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
	fclose(f);

	// Checksum the temp file and swap it in atomically, keeping the previous copy as .bak (sv_saveload.qc)
	if (!SaveFile_CommitFile(filename))
	{
		print("^1Stuck: can't save ", filename, "\n");
		return FALSE;
	}
	return TRUE;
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
		p.stk_arrive = "";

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
	}

	f = fopen(strcat(filename, ".bak"), FILE_READ);
	if (f >= 0)
	{
		fclose(f);
		if (!Stk_ParseFile(p, strcat(filename, ".bak")))
			print("^1Stuck: ", filename, " and its backup failed their checksums, starting empty\n");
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
	Stk_Save(p);
};

// =========================================================
// STUCK TEST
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

// Is the player stuck? Uses their own hull (crouched under a low roof isn't stuck) and the world only
// (MOVE_NOMONSTERS, like PM_Unstick in sh_physics.qc: monsters, NPCs and other players don't count).
float(entity p) Stk_State =
{
	tracebox(p.origin, p.mins, p.maxs, p.origin, MOVE_NOMONSTERS, p);
	if (trace_startsolid)
		return STK_SOLID;

	if (!Stk_HasRoom(p, p.origin, p.mins, p.maxs, MOVE_NOMONSTERS))
		return STK_BOXED;

	return STK_FREE;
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

// Put the player at dest and clear what would turn the move into fall damage or a leftover push
void(entity p, vector dest) Stk_MoveTo =
{
	setorigin(p, dest);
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

// Just arrived on a map after /stuck sent the player to a bonfire on it (the map transfer put them at the
// map's spawn point): move them to the bonfire. Only honoured shortly after the /stuck, so a request that
// never completed can't hijack a later map change. The pending marker is cleared first, whatever happens.
void(entity p) Stk_Arrive =
{
	string want;

	if (p.stk_arrive == "")
		return;

	want = p.stk_arrive;
	p.stk_arrive = "";
	Stk_Save(p);

	if (Stk_SinceUse(p) > STK_ARRIVE_WINDOW)
		return;
	if (Stk_NormMap(want) != Stk_NormMap(mapname))
		return;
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
	Social_Notify(p, "^2You arrive at the bonfire you last rested at.");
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
		Stk_Arrive(p);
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

	// A map transfer asked for by /stuck that never happened (the player is still here): give the use back
	if (p.stk_xfer_deadline)
	{
		if (time > p.stk_xfer_deadline)
		{
			p.stk_xfer_deadline = 0;
			p.stk_arrive = "";
			p.stk_day = 0;
			p.stk_sec = 0;
			Stk_Save(p);
			Social_Notify(p, "^1The map change didn't happen, so /stuck was not used up. Try again.");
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
	float sstate;
	float found;
	entity spot;
	vector dest;

	if (!Social_CanAct(p))
		return;

	if (!p.stk_loaded)
		Stk_Load(p);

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

	sstate = Stk_State(p);
	if (sstate == STK_FREE)
	{
		Social_Notify(p, "^3You don't seem to be stuck. /stuck was not used up.");
		return;
	}

	// 1. Free them: the nearest good spot, close by first and then wider
	found = Stk_FindSpot(p, p.origin, 128, 64);
	if (!found)
		found = Stk_FindSpot(p, p.origin, 384, 256);
	if (found)
	{
		dest = stk_dest;
		Stk_Stamp(p);
		Stk_MoveTo(p, dest);
		Social_Notify(p, "^2You were moved to a free spot nearby. ^7/stuck can be used again in 30 minutes.");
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
