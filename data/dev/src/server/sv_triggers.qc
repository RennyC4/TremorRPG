//
// trigger_zone - used for when the player enters different zones (dungeons, towns, etc)
//

#define ZONE_NOMONSTERS 1 // trigger_zone spawnflag: monsters that touch it give up and run back to their spawn

.entity zone_ent; // the zone that counted last
.float coordzone_next;   // throttle: next coordinate-zone check
.string coordzone_name;  // coord zone we last put this player in ("" = none)
.string coordzone_pending; // candidate zone awaiting a 2nd consecutive check
.float coordzone_pending_n; // consecutive checks the candidate has persisted
void() trigger_zone_touch =
{
	// =========================================================
	// MONSTER BEHAVIOR
	// =========================================================
	// Monsters may walk into towns now, the town guards deal with them (sv_ally_ai.qc).
	// Spawnflag 1 (ZONE_NOMONSTERS) still keeps them out of a zone, the old way.
	if (other.flags & FL_MONSTER)
	{
		if ((self.spawnflags & ZONE_NOMONSTERS) && other.ai_mode != AI_RUNBACK && other.ai_mode != AI_RETURN)
		{
			other.enemy = world;
			// Dungeon node: never run back, walk home damaged instead.
			// Prop .bsps on Elderfen don't count - there world.model is
			// the .hmp heightmap, so bandits still run back.
			if (Monster_InDungeon())
				other.ai_mode = AI_RETURN;
			else
			{
				other.ai_mode = AI_RUNBACK;
				other.takedamage = DAMAGE_NO;
				other.alpha = 0.25;
				other.effects |= EF_ADDITIVE;
			}
			other.stagger_finished = 0; // stagger must not freeze the trip home
			other.blocking = FALSE;
			other.anistate = ANISTATE_RUN;

			// clear movement states
			other.avoid_dir = 0;
			other.avoid_time = 0;
			other.velocity = '0 0 0';
		}

		return; // don't process player logic
	}

	// =========================================================
	// PLAYER VALIDATION
	// =========================================================
	if (other.classname != "player")
		return;
	if (!other.loggedin)
		return;
	if (other.playtest)
	{
		// the throwaway editor character never transfers: the destination
		// node has no playtest state for it and its save is refused, so
		// it would arrive as a broken login (sv_playtest.qc)
		return; // silent: this touch fires every frame inside a zone
	}

	// =========================================================
	// MAP TYPE CHECK
	// =========================================================
	string mdl = world.model;
	float len = strlen(mdl);
	float is_hmp = (len >= 3 && substring(mdl, len - 3, 3) == "hmp");

	// A room inside a bigger zone (the Throne Room in Castle Dracula): the smaller one counts, or the two take turns every frame
	if (other.zone_ent != self)
	{
		if (other.zone_ent && other.origin == bound(other.zone_ent.absmin_x, other.origin_x, other.zone_ent.absmax_x) * '1 0 0' + bound(other.zone_ent.absmin_y, other.origin_y, other.zone_ent.absmax_y) * '0 1 0' + bound(other.zone_ent.absmin_z, other.origin_z, other.zone_ent.absmax_z) * '0 0 1')
			if (other.zone_ent.size_x * other.zone_ent.size_y < self.size_x * self.size_y) // still inside that one
				return;
		other.zone_ent = self;
	}

	// A brush zone claiming the player ends coord-zone ownership of
	// them: without this, CoordZone_Check's delayed exit (2 polls of
	// hysteresis) could still hand back "Wilderness" + explore music
	// after the brush had already settled them (the Transport-to-
	// Elderfen music dip), and a stale coordzone_name would also
	// swallow the name claim when walking back into that region.
	if (other.coordzone_name != "" && other.coordzone_name != self.zonename)
	{
		other.coordzone_name = "";
		other.coordzone_pending = "";
		other.coordzone_pending_n = 0;
	}

	// =========================================================
	// STATE SNAPSHOT
	// =========================================================
	float old_pvp = other.pvp;

	float pvp_changed = (old_pvp != self.pvp);

	// =========================================================
	// APPLY PVP STATE
	// =========================================================
	if (pvp_changed)
	{
		if (!self.pvp) // entering safe zone
		{
			other.pvp = 0;
			other.pvp_autoflagged = FALSE;
			if (!other.music_hunted) // monster still hunting: don't flip incombat off/on vs its refresh
			{
				other.incombat = FALSE;
				other.incombat_finished = time;
			}
			other.pvpenable_count = 0;
			other.pvpenable_finished = time;
		}
		else if (other.pvp != 1) // entering a PvP-capable zone: apply the zone default (2, disabled).
			// Never downgrade an already-flagged player (manual or auto) back to 2:
			// a zone touch re-fires while inside the zone, and it used to reset an
			// auto-flagged player to pvp 2, leaving them stuck - the toggle refuses
			// auto-flagged players and the auto-flag can't re-fire once flagged.
			other.pvp = self.pvp;
	}

	// =========================================================
	// ZONE NAME DISPLAY
	// =========================================================
	if (other.zonename != self.zonename)
	{
		other.zonename = self.zonename;

		if (other.zonename_finished < time)
			other.zonename_finished = time + 3;

		Quest_Event(other, "visit", self.zonename, 1); // quest event tracker
		if (self.message != "")
			sprint(other, PRINT_HIGH, "^3", self.message, "\n"); // dungeons: levels, how many players
	}

	//
	// MUSIC HANDLER
	//

	// Dungeon music is locked on dungeon maps only
	if (!is_hmp && other.music == MUSIC_DUNGEON)
		return;

	// In combat: keep the combat music and only remember this zone's music for when combat ends
	// (PlayerPostThink switches back to old_music). This used to overwrite .music anyway, and since this
	// touch runs every frame while inside the zone and PlayerPostThink switched back to combat music,
	// STAT_MUSIC flipped between the zone and combat music frame after frame.
	if (other.music == MUSIC_COMBAT)
	{
		other.old_music = self.music;
		return;
	}

	if (other.music != self.music)
		other.music = self.music;
};


// =========================================================
// COORDINATE ZONES (2026-12-22): big overworld regions defined by
// XY rectangles in code, no giant trigger brush needed. XY only,
// so Levitate/flying over the region still counts as being in it.
// Brush trigger_zones (towns, dungeons) still work as before and
// overwrite .zonename on touch; coord zones only claim players
// inside their rectangle and hand back "Wilderness" on exit.
// Add a region: one more if in CoordZone_At + its pvp/music below.
// (The coordzone_* fields are declared at the top of this file:
// trigger_zone_touch clears them when a brush zone claims a player.)
// =========================================================

// The Duskmarch (2026-12-28, sh_dusk.qc, dev/tools/terrain/dusk.py). The names are what the quests of "The Long Night" ask for.
string(vector org) CoordZone_Dusk =
{
	vector d;

	if (org_x < 31000 && (org_y < 4300 || org_y > 12600)) // the old coast north and south of the pass
		return "";
	d = org - DUSK_CASTLE;
	d_z = 0;
	if (vlen(d) < 6300)
		return (org_z > 3500) ? "The Broken Gate" : "The Winding Cliff";
	if (org_x < 30400)
	{
		d = org - '27200 7900 0';
		d_z = 0;
		return (vlen(d) < 480) ? "The Watch" : "Borgo Pass";
	}
	d = org - '42500 5500 0';
	d_z = 0;
	if (vlen(d) < 460)
		return "The Last Candle";
	d = org - '35500 11400 0';
	d_z = 0;
	if (vlen(d) < 900)
		return "Widow's Rest";
	d = org - '40000 20000 0';
	d_z = 0;
	if (vlen(d) < 4700)
		return "The Field of Stakes";
	if (org_x < 41000 && org_y < 14000)
		return "The Weeping Wood";
	if (org_x < 47200 && org_y < 11500)
		return "Harrow";
	if (org_x < 53500 && org_y < 9500)
		return "The Red Mere";
	return "The Duskmarch";
};

void(entity p) Dusk_GateTick;

string(vector org) CoordZone_At =
{
	if (org_x > 24000)
	{
		string dusk = CoordZone_Dusk(org);
		if (dusk != "")
			return dusk;
	}
	// Aetherion: floating city test island centred (0,-1024), plaza
	// z~2616. The z check is essential: its XY footprint overlaps
	// the town pond / Elderfen below, which must not trigger it.
	if (org_z > 2000 && org_x >= -1800 && org_x < 1900 && org_y >= -2700 && org_y < 450)
		return "Aetherion";
	// Elderfen Lake: the big lake NORTH of Elderfen, across the
	// bridge (bridge1 at -1125,3535). Water spans x -8064..3328,
	// y 8000..14592 (terrain h<4). The pond south-east of town
	// (x 128..2688, y -2176..1408) is NOT the lake - no zone there.
	// Three rectangles hug the lake shape (main basin, north-east
	// bay, south-west inlet arm) padding ~384u onto the shores so
	// standing at the water's edge / fishing counts, without
	// claiming the hills south of the lake or the bandit camp
	// at (-6500,14600) north-west of it.
	if (org_x >= -8064 && org_x < 3400 && org_y >= 9200 && org_y < 13700)
		return "Elderfen Lake";
	if (org_x >= -4200 && org_x < 3400 && org_y >= 13700 && org_y < 14976)
		return "Elderfen Lake";
	// north-west notch of the west arm (bandit camp at y 14600 stays out)
	if (org_x >= -8064 && org_x < -4200 && org_y >= 13700 && org_y < 14400)
		return "Elderfen Lake";
	if (org_x >= -8064 && org_x < -4352 && org_y >= 7616 && org_y < 9600)
		return "Elderfen Lake";
	// Towns (safe named places, checked before wilderness regions):
	// Dunewatch desert outpost (-17664,-10240), Frosthaven village
	// (15104,14080). Rects cover plaza + walls (~1250 radius).
	if (org_x >= -18914 && org_x < -16414 && org_y >= -11490 && org_y < -8990)
		return "Dunewatch";
	if (org_x >= 13854 && org_x < 16354 && org_y >= 12830 && org_y < 15330)
		return "Frosthaven";
	// The Sunscar Waste: the western desert (west coast + southwest).
	// North-west stays Verdant Highlands, so the top edge stops at y 6000.
	if (org_x >= -30720 && org_x < -7000 && org_y >= -26624 && org_y < 6000)
		return "The Sunscar Waste";
	// Named wilderness regions of the 2026-12-25 world overhaul. Same rules as "Wilderness" (pvp 2, explore
	// music); they only give the place a name. Keep the list in sv_saveload.qc in step.
	if (org_x >= 9500 && org_y >= 10300)
		return "Frostfall";
	if (org_x < -11500 && org_y >= 7600)
		return "Verdant Highlands";
	// Levels 41 - 49 and 50 - 58 (2026-12-27, dev/tools/terrain/high_lands.py)
	if (org_x >= -4700 && org_x < 7600 && org_y >= 18800 && org_y < 28400)
		return "The Greymoor";
	if (org_x >= 5600 && org_x < 9900 && org_y >= -20200 && org_y < -15000)
		return "Cinder Reach";
	if (org_x >= 3700 && org_x < 13600 && org_y >= -26000 && org_y < -20200)
		return "Cinder Reach";
	if (org_x >= -2300 && org_x < 5600 && org_y >= -20200 && org_y < -13700)
		return "Stillmere";
	if (org_x >= 7000 && org_x < 17200 && org_y >= -26000 && org_y < -10000)
		return "Titan Spine";
	if (org_x >= 17200 && org_y >= -20000 && org_y < -7400)
		return "Mire Coast";
	if (org_x >= 14500 && org_y >= -6200 && org_y < 4600)
		return "Sunken Reach";
	return "";
};

// The town a player is standing in, "" = none (2027-01-01, horses
// auto-dismount in towns, sv_mount.qc). One list, next to CoordZone_At,
// so it cannot drift from the zone definitions above: the coord-zone
// towns and safe settlements (Harrow's houses sit inside The Last
// Candle; the wider Harrow region is wilderness), Aetherion the floating
// city, and Elderfen, whose town ring is a brush trigger_zone. The brush
// test uses the zone's bounds, not .zonename, which goes stale after
// walking out of a brush zone. Elderfen Lake is not a town.
//
// The Elderfen test scans every trigger_zone instead of trusting
// p.zone_ent: zone_ent is a single slot and the smaller brush wins it
// (trigger_zone_touch), so a nested brush inside Elderfen (an inn or
// smithy interior zone) replaced the town ring there and Town_Name
// returned "" indoors - no auto-dismount, mounting allowed inside.
// Scanning the bounds cannot be cleared by a nested brush, and it
// touches nothing else: safe/music still come from whichever brush
// last claimed the player. Only a handful of trigger_zones exist on
// the overworld, and callers are mount use / a 0.2s mounted poll /
// the 0.5s coord-zone poll, so the scan is cheap.
// Widow's Rest is deliberately NOT in this list (call made
// 2027-01-01, Jeremy delegated it): it is a monster graveyard POI
// (35500,11400 r900; statue/graves/mausoleum, a Wailing Wraith and
// ~15 Grave Ghouls in dusk.ent, quest wood_widows "Clear the
// rest"), with no NPC, vendor, bonfire or Transport fire. Town
// rules would clear incombat/PvP in the middle of that fight and
// auto-dismount riders among the ghouls. It stays wilderness
// (pvp 2, mounting allowed as an escape) on Duskmarch land music
// via MUSIC_EXPLORE -> Dusk_Music. Revisit only if it ever gains
// residents/services.
string(entity p) Town_Name =
{
	string zn;
	entity zn_ent;

	if (!Map_IsWorld())
		return "";
	zn = CoordZone_At(p.origin);
	if (zn == "Dunewatch" || zn == "Frosthaven" || zn == "Aetherion" || zn == "The Watch" || zn == "The Last Candle")
		return zn;
	for (zn_ent = world; (zn_ent = find(zn_ent, classname, "trigger_zone")); )
	{
		if (zn_ent.zonename != "Elderfen")
			continue;
		if (p.origin_x >= zn_ent.absmin_x && p.origin_x <= zn_ent.absmax_x)
		{
			if (p.origin_y >= zn_ent.absmin_y && p.origin_y <= zn_ent.absmax_y)
			{
				if (p.origin_z >= zn_ent.absmin_z && p.origin_z <= zn_ent.absmax_z)
					return "Elderfen";
			}
		}
	}
	return "";
};

// Coord zones that are safe (pvp 0): one list, for CoordZone_Check and
// for Transport_Place (sv_transport.qc), which must land a traveller
// inside the same safe zone the fire stands in.
float(string zn) Zone_IsSafeCoord =
{
	return (zn == "Dunewatch" || zn == "Frosthaven" || zn == "Aetherion" || zn == "Elderfen Lake" || zn == "The Watch" || zn == "The Last Candle");
};

void() CoordZone_Check =
{
	if (time < self.coordzone_next)
		return;
	self.coordzone_next = time + 0.5;
	if (!self.loggedin || self.playtest)
		return;
	string mdl = world.model;
	float len = strlen(mdl);
	if (!Map_IsWorld())
		return; // overworld only; dungeon brush zones own their maps
	string zn = CoordZone_At(self.origin);
	Dusk_GateTick(self); // the Thorn Gate (sv_dusk.qc)

	// Per-zone rules, mirroring brush trigger_zones: towns,
	// Aetherion and Elderfen Lake are SAFE (pvp 0) and clear
	// flag/incombat exactly like the Elderfen town brush (Jeremy
	// 2026-12-23: lake is safe; the overlook south of it is NOT
	// part of the lake zone); the Sunscar is wilderness (pvp 2).
	// Every town its own music pool, the lake keeps explore
	// music. Applied every check so
	// state can never strand; a flagged player (pvp 1) is never
	// downgraded by a wilderness zone.
	float zn_safe = Zone_IsSafeCoord(zn);
	float zn_music = MUSIC_EXPLORE;
	if (zn == "Dunewatch")
		zn_music = MUSIC_DUNEWATCH;
	else if (zn == "Frosthaven")
		zn_music = MUSIC_FROSTHAVEN;
	else if (zn == "Aetherion")
		zn_music = MUSIC_AETHERION;
	else if (zn == "The Watch")
		zn_music = MUSIC_WATCH;
	else if (zn == "The Last Candle")
		zn_music = MUSIC_CANDLE;
	if (zn != "")
	{
		if (zn_safe)
		{
			if (self.pvp || self.pvp_autoflagged || self.incombat)
			{
				self.pvp = 0;
				self.pvp_autoflagged = FALSE;
				if (!self.music_hunted)
				{
					self.incombat = FALSE;
					self.incombat_finished = time;
				}
				self.pvpenable_count = 0;
				self.pvpenable_finished = time;
			}
		}
		else if (self.pvp != 1)
			self.pvp = 2;
		if (self.music == MUSIC_COMBAT)
			self.old_music = zn_music;
		else if (self.music != zn_music)
			self.music = zn_music;
	}

	// Arrived in Elderfen (brush town, so zn == "") while a coord zone
	// still owned us - a Transport/warp from a coord town, or walking
	// in from a named region: settle straight into the town pool.
	// The hysteresis exit below used to fire first (or after the
	// brush touch) and dip STAT_MUSIC town -> explore -> town, an
	// audible cross-fade to wilderness music on every arrival.
	// Mirrors the Elderfen brush touch (safe clear, name + quest
	// visit, music 1 / old_music in combat); whichever of brush and
	// this poll runs first, the other then finds everything settled.
	// (nested ifs: && does not short-circuit, and Town_Name scans)
	float elderfen_settle = FALSE;
	if (zn == "")
		if (self.coordzone_name != "")
			if (Town_Name(self) == "Elderfen")
				elderfen_settle = TRUE;
	if (elderfen_settle)
	{
		self.coordzone_name = "";
		self.coordzone_pending = "";
		self.coordzone_pending_n = 0;
		if (self.pvp || self.pvp_autoflagged || self.incombat)
		{
			self.pvp = 0;
			self.pvp_autoflagged = FALSE;
			if (!self.music_hunted)
			{
				self.incombat = FALSE;
				self.incombat_finished = time;
			}
			self.pvpenable_count = 0;
			self.pvpenable_finished = time;
		}
		if (self.zonename != "Elderfen")
		{
			self.zonename = "Elderfen";
			if (self.zonename_finished < time)
				self.zonename_finished = time + 3;
			Quest_Event(self, "visit", "Elderfen", 1);
		}
		if (self.music == MUSIC_COMBAT)
			self.old_music = MUSIC_ELDERFEN;
		else if (self.music != MUSIC_ELDERFEN)
			self.music = MUSIC_ELDERFEN;
		return;
	}

	// Name claim with hysteresis: the candidate zone must persist
	// for 2 consecutive checks (1s) before it splashes / fires the
	// quest visit, so oscillating on a border cannot spam either.
	if (zn == self.coordzone_name)
	{
		self.coordzone_pending = "";
		self.coordzone_pending_n = 0;
		return;
	}
	if (zn == self.coordzone_pending)
		self.coordzone_pending_n = self.coordzone_pending_n + 1;
	else
	{
		self.coordzone_pending = zn;
		self.coordzone_pending_n = 1;
	}
	if (self.coordzone_pending_n < 2)
		return;
	self.coordzone_pending = "";
	self.coordzone_pending_n = 0;

	if (zn != "")
	{
		if (self.zonename != zn)
		{
			self.zonename = zn;
			if (self.zonename_finished < time)
				self.zonename_finished = time + 3;
			Quest_Event(self, "visit", zn, 1);
		}
	}
	else if (self.coordzone_name != "" && self.zonename == self.coordzone_name)
	{
		// Left the region and no brush zone has claimed us since:
		// hand back the wilderness default (name + pvp 2), not
		// "Elderfen" - Frosthaven/Sunscar/lake exits are nowhere
		// near Elderfen town. A brush zone (town ring, Elderfen)
		// overwrites both on touch if we actually arrive there.
		self.zonename = "Wilderness";
		if (self.zonename_finished < time)
			self.zonename_finished = time + 3;
		Quest_Event(self, "visit", "Wilderness", 1);
		if (self.pvp != 1)
			self.pvp = 2;
		if (self.music == MUSIC_COMBAT)
			self.old_music = MUSIC_EXPLORE;
		else if (self.music != MUSIC_EXPLORE)
			self.music = MUSIC_EXPLORE;
	}
	self.coordzone_name = zn;
};

void() trigger_zone =
{
	self.modelindex = 0;
	self.solid = SOLID_TRIGGER;
	self.touch = trigger_zone_touch;

	setmodel (self, self.model);
	self.movetype = MOVETYPE_NONE;
	self.model = "";
};

//
// changelevel- move players between maps
//

void() trigger_changelevel_touch =
{
	if (other.classname != "player")
		return;
	if (!other.loggedin)
		return;

	other.spawnloc = self.spawnloc;
	// Cluster node names are the loaded map's svs.name, and the engine
	// matches them with an exact strcmp, forking a NEW node on any
	// mismatch. A .bsp map announces its bare name ("mines"), but the
	// heightmap announces its filename ("world.hmp"): the leaf sends
	// svs.name in ccmd_serveraddress and the master overwrites the node
	// name with it, whatever mapcluster/transfer string started the node.
	// So the overworld destination is ":world.hmp", NOT ":world" --
	// asking for ":world" found nothing and forked a duplicate overworld
	// node on every return trip (the node 3 bug, 2026-12-16). Normalize:
	// lowercase, strip a trailing .bsp, keep .hmp, and map a bare "world"
	// (mines.map) to "world.hmp" so map entities can use either form.
	string dest = strtolower(self.map);
	float dlen = strlen(dest);
	if (dlen > 4)
	{
		if (substring(dest, dlen - 4, 4) == ".bsp")
			dest = substring(dest, 0, dlen - 4);
	}
	if (dest == "world")
		dest = "world.hmp";
	string newmap = strcat(":", dest);
	clustertransfer(other, newmap);
};

void() trigger_changelevel =
{
	//return; // Remove when map cluster on Linux is fixed

	self.modelindex = 0;
	self.solid = SOLID_TRIGGER;
	self.touch = trigger_changelevel_touch;

	setmodel (self, self.model);
	self.movetype = MOVETYPE_NONE;
	self.model = "";
};

//
// Teleporters - standard Quake info_teleport_destination / trigger_teleport
//
// trigger_teleport targets the info_teleport_destination whose targetname
// matches its target. The destination's origin and angles are copied to the
// touching entity. Spawnflags match vanilla Quake:
//   1 = PLAYER_ONLY (ignore monsters / other entities)
//   2 = SILENT      (no departure / arrival sound)
// Re-teleport suppression and the +back / waterjump block use teleport_time,
// as in standard Quake. The effect is a custom network particle burst and
// pointsound (haze.cfg r_part tremor_teleport); TE_TELEPORT is not used.
//

#define TELEPORT_PLAYER_ONLY 1
#define TELEPORT_SILENT 2
#define TELEPORT_COOLDOWN 0.7

void() info_teleport_destination =
{
	// Keep origin, angles and targetname for trigger_teleport to find.
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.modelindex = 0;
};

.float minlevel;        // trigger_teleport: lowest player level it takes, 0 = anyone
.float teleport_denied; // next time the "not yet" line may show

void() trigger_teleport_touch =
{
	entity dest;
	vector srcorg;
	vector destorg;
	float silent;

	if (!other || other == world)
		return;
	// A teleporter must never bounce a freshly arrived entity straight back.
	if (other.teleport_time > time)
		return;

	if (other.classname == "player")
	{
		if (!other.loggedin)
			return;
		if (other.health <= 0 || other.deadflag != DEAD_NO)
			return;
	}
	else
	{
		if (self.spawnflags & TELEPORT_PLAYER_ONLY)
			return;
		if (other.health <= 0)
			return;
	}

	if (!self.target)
		return;

	// "minlevel" on the trigger: the pad under the world tree needs 60 (structs.ent). Admins always get through.
	if (self.minlevel > 0 && other.classname == "player" && other.level < self.minlevel && !other.is_admin)
	{
		if (other.teleport_denied < time)
		{
			other.teleport_denied = time + 4;
			sprint(other, PRINT_HIGH, "^3The way to the floating city opens at level ", ftos(self.minlevel), "^3. You are level ", ftos(other.level), "^3.\n");
			sound(other, CHAN_AUTO, "magic/levitateend.wav", 0.5, ATTN_NORM);
		}
		return;
	}

	// Target must resolve to an info_teleport_destination (ignore other
	// entities that happen to share the targetname).
	dest = world;
	dest = find(world, targetname, self.target);
	while (dest)
	{
		if (dest.classname == "info_teleport_destination")
			break;
		dest = find(dest, targetname, self.target);
	}
	if (!dest)
		return;

	srcorg = other.origin;
	destorg = dest.origin;
	silent = (self.spawnflags & TELEPORT_SILENT);

	// Departure effect/sound at the touching entity's position (a brush
	// trigger's own origin is not necessarily where the player touched).
	pointparticles(PART_TELEPORT, srcorg);
	if (!silent)
		pointsound(srcorg, "magic/levitate.wav", 1, ATTN_NORM);

	setorigin(other, destorg);
	if (other.classname == "player")
		Bonfire_StandUp(other);
	other.velocity = '0 0 0';
	other.angles = dest.angles;
	other.fixangle = TRUE;
	other.teleport_time = time + TELEPORT_COOLDOWN;

	if (other.classname == "player")
	{
		// Do not turn the teleport drop into fall damage or a leftover push.
		other.fall_maxspeed = 0;
		other.inair_count = 0;
		other.pm_landed = FALSE;
		other.pm_landspeed = 0;
		other.pm_sliding = FALSE;
	}

	pointparticles(PART_TELEPORT, destorg);
	if (!silent)
		pointsound(destorg, "magic/levitateend.wav", 1, ATTN_NORM);
};

// Ambient pad sparkles are client-side (cl_misc.qc TeleportPad_PreDraw): the
// server only networks the pad origin, scenery-culled like a fountain.
float(entity ePVEnt, float flChanged) TeleportPad_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_TELEPORTPAD);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	return TRUE;
};

void() trigger_teleport =
{
	self.modelindex = 0;
	self.solid = SOLID_TRIGGER;
	self.touch = trigger_teleport_touch;

	if (self.model)
	{
		setmodel(self, self.model);
		self.model = "";
	}
	else
	{
		// Point / live-placed trigger: use explicit mins/maxs if given,
		// otherwise a standard player-covering trigger box.
		if (self.mins == '0 0 0' && self.maxs == '0 0 0')
			setsize(self, '-32 -32 -32', '32 32 32');
		else
			setsize(self, self.mins, self.maxs);

		// Point pads get the ambient sparkle emitter. Brush triggers don't:
		// their origin isn't necessarily the pad centre.
		self.SendEntity = TeleportPad_SendEntity;
		self.SendFlags = 1;
	}
	self.movetype = MOVETYPE_NONE;
};

/*
===============
SUB_UseTargets
===============
- Fires all entities with matching targetname
- Supports killtarget
- Supports delay (spawns a helper thinker)
*/

void(entity ent, entity activator) SUB_FireTargets;

void() SUB_DelayThink =
{
	SUB_FireTargets(self.owner, self.enemy);
	remove(self);
};

void(entity ent, entity act) SUB_UseTargets =
{
	entity t;

	activator = act; // set the global explicitly

	if (ent.killtarget) // killtarget first
	{
		t = find(world, targetname, ent.killtarget);
		while (t)
		{
			remove(t);
			t = find(t, targetname, ent.killtarget);
		}
	}

	if (ent.delay > 0) // delay handling
	{
		t = spawn();
		t.owner = ent;
		t.enemy = act;
		t.think = SUB_DelayThink;
		t.nextthink = time + ent.delay;
		return;
	}

	// fire immediately
	SUB_FireTargets(ent, act);
};

void(entity ent, entity act) SUB_FireTargets =
{
	entity t;
	entity oldself = self;
	entity oldactivator = activator;

	if (!ent.target)
		return;

	activator = act;
	t = find(world, targetname, ent.target);
	while (t)
	{
		if (t.use)
		{
			self = t;
			t.use();
		}
		t = find(t, targetname, ent.target);
	}

	self = oldself;
	activator = oldactivator;
};

/*
================
trigger_multiple
================
- Fires target(s) when touched
- Can be set to repeat with wait/delay
- Use spawnflag 1 ("notouch") for only use-activated
*/
void() trigger_multi_use;
void() trigger_multi_reset;

void() trigger_multi_touch =
{
    if (other.classname != "player")
        return;
	if (!other.loggedin)
		return;

    SUB_UseTargets(self, other);

	// prevent spam
	self.touch = info_null;
	self.nextthink = time + self.wait;
	self.think = trigger_multi_reset;
};

void() trigger_multi_reset =
{
	self.touch = trigger_multi_touch;
};

void() trigger_multi_use_reset =
{
	self.use = trigger_multi_use;
};

void() trigger_multi_use =
{
	SUB_UseTargets(self, activator);

	self.use = info_null;
	self.nextthink = time + self.wait;
	self.think = trigger_multi_use_reset;
};

void() trigger_multiple =
{
	self.modelindex = 0;
	self.solid = SOLID_TRIGGER;
	
	if (self.spawnflags & 1) // "notouch" mode
		self.use = trigger_multi_use;
	else
		self.touch = trigger_multi_touch;

	setmodel (self, self.model);
	self.movetype = MOVETYPE_NONE;
	self.model = "";
};

/*
===============
trigger_once
===============
- Fires targets once on touch or use
- Supports wait/delay via SUB_UseTargets
- Spawnflag 1 = use only (not touch)
*/

void() trigger_once_touch =
{
    if (other.classname != "player")
        return;
	if (!other.loggedin)
		return;

    SUB_UseTargets(self, other);
    remove(self);
};

void() trigger_once_use =
{
    SUB_UseTargets(self, activator);
    remove(self);
};

void() trigger_once =
{
	self.solid = SOLID_TRIGGER;
    if (self.spawnflags & 1) // "notouch" mode
        self.use = trigger_once_use;
    else
    {
        setsize(self, self.mins, self.maxs);
        self.touch = trigger_once_touch;
    }
};