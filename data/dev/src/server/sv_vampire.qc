// Blood Fever and the Nightborn (2026-12-28), server side. What it is and all the numbers: sh_vampire.qc.
//
// One tick a second per player (Vamp_Frame) runs the clocks: the fever, the thirst, the immunity, the sun. Everything else only reads
// what that tick worked out (.vamp_power, .vamp_weak, .vamp_noregen, .vamp_look), so a fight costs nothing extra.
//
// Hooks: Vamp_Bonus in Jewel_Bonus, Vamp_Scale / Vamp_Hit in DoDamage (sv_combat.qc); Vamp_Frame, .vamp_noregen, Vamp_PushSpeed, Vamp_TryFeed,
// Vamp_Died, Vamp_Respawned, Vamp_Reset, .vamp_look (sv_player.qc); Vamp_Save / Vamp_Load / Vamp_LookSum (sv_saveload.qc); Vamp_UseItem, Vamp_Eat
// (sv_items.qc, sv_inventory.qc); Vamp_HolyMul (sv_magic.qc); Vamp_AuraMul (sv_auras.qc); Vamp_SightMul (sv_enemy_ai.qc); Fire_Mul
// (sv_customdefs.qc); Vamp_NpcText (sv_npc.qc); Vamp_QuestDone / Vamp_QuestAllowed (sv_quest.qc); Vamp_Precache (sv_main.qc).
//
// For other files (story, raid): Is_Vampire, Vampire_Cure, Vampire_Infect, Vamp_Call.

#define VF_DREAM 1               // .vamp_flags: the dream of the turning is still to come (they died into it)
#define VF_RUMOUR 2              // people haven't noticed yet
#define VF_WAIT 4                // the fever ended at night: it takes the next one
#define VF_ALL 7

.float vamp_fever;               // seconds of play it has run
.float vamp_thirst;              // 0..100
.float vamp_immune;              // seconds of play left
.float vamp_flags;               // VF_*
.float vamp_turns;               // how often they have been turned
.float vamp_water;               // holy water on the weapon until this time

.float vamp_next;                // next tick
.float vamp_quiet;               // nothing dramatic before this (just arrived, just woken up)
.float vamp_active;              // last time they moved or looked around
.vector vamp_lastorg;
.vector vamp_lastang;
.float vamp_sign;                // the bite makes itself felt at this time
.string vamp_signtext;
.float vamp_dark;                // how dark it is around them, 0..1
.float vamp_sleep;               // the nine seconds
.float vamp_kneel;
.float vamp_told;                // no line about the sun before this
.float vamp_sent;                // what the client was told last, packed
.float vamp_bitsnow;             // VP_*

.entity vamp_prey;               // feeding on
.float vamp_feedend;
.float vamp_feednext;
.float vamp_fednext;             // a player that was fed on: not again before this

.entity vamp_caller;             // Vamp_Call
.float vamp_callend;

.float vamp_kind;                // monsters: VK_*
.float vamp_bite;                // monsters, optional .ent key: percent per blow, instead of the kind's own chance
.float vamp_blood;               // monsters: VB_* + 1, 0 = not looked up yet
.float vamp_range;               // vamp_shrine, optional .ent key: how close (default 160)

var float PART_VAMPBITE;
var float PART_VAMPSMOKE;
var float PART_VAMPTURN;
var float PART_VAMPCURE;
float vamp_open;                 // this map has a sky
float vamp_opentold;

void() Vamp_Precache = // worldspawn
{
	vamp_opentold = FALSE; // re-derive vamp_open per map (single-process map switch kept the old map's sky)
	PART_VAMPBITE = particleeffectnum("vamp_bite");
	PART_VAMPSMOKE = particleeffectnum("vamp_smoke");
	PART_VAMPTURN = particleeffectnum("vamp_turn");
	PART_VAMPCURE = particleeffectnum("vamp_cure");
	precache_sound("vamp_bite.wav");
	precache_sound("vamp_burn.wav");
};

// ------------------------------------------------------------------------------------------------
// Small questions
// ------------------------------------------------------------------------------------------------
float(entity p) Is_Vampire =
{
	if (p.classname != "player")
		return FALSE;
	return p.vamp_state == VAMP_NIGHTBORN;
};

// Which of the Nightborn a monster is
float(entity e) Vamp_Kind =
{
	string id;
	if (!(e.flags & FL_MONSTER))
		return VK_NONE;
	if (!e.vamp_kind)
	{
		id = strtolower(e.monster_id);
		e.vamp_kind = VK_NONE;
		if (id == "dusk_bat")
			e.vamp_kind = VK_BAT;
		else if (id == "dusk_thrall")
			e.vamp_kind = VK_THRALL;
		else if (id == "dusk_vampire" || id == "dusk_courtier")
			e.vamp_kind = VK_KNIGHT;
		else if (id == "boss_ilona" || id == "boss_mircalla" || id == "boss_verena")
			e.vamp_kind = VK_BRIDE;
		else if (strstrofs(id, "dracula", 0) >= 0)
			e.vamp_kind = VK_COUNT;
	}
	return e.vamp_kind;
};

float(entity e) Vamp_Blood = // VB_*
{
	if (e.classname == "player")
		return (e.vamp_state == VAMP_NIGHTBORN) ? VB_NIGHT : VB_MAN;
	if (!(e.flags & FL_MONSTER))
		return VB_NONE;
	if (!e.vamp_blood)
	{
		if (e.giant)
			e.vamp_blood = 1 + ((e.g_kind == GIANT_SPIRIT) ? VB_NONE : VB_BEAST);
		else
			e.vamp_blood = 1 + Vamp_BloodOf(strtolower(e.model));
	}
	return e.vamp_blood - 1;
};

float(entity p) Vamp_Stage = // of the fever, 1..3
{
	if (p.vamp_state == VAMP_RIPE)
		return 3;
	return bound(1, 1 + floor(p.vamp_fever / VAMP_STAGE_TIME), 3);
};

// ------------------------------------------------------------------------------------------------
// What the owner is told: byte state, byte stage or thirst, byte VP_*, byte VE_*
// ------------------------------------------------------------------------------------------------
void(entity p, float ev) Vamp_Send =
{
	float state = p.vamp_state;
	float value = 0;

	if (p.vamp_sign > time) // bitten, but doesn't know it yet
		state = VAMP_MORTAL;
	if (state == VAMP_FEVER || state == VAMP_RIPE)
		value = Vamp_Stage(p);
	else if (state == VAMP_NIGHTBORN)
		value = min(100, 5 * floor(p.vamp_thirst / 5 + 0.5));

	float now = state + value * 8 + p.vamp_bitsnow * 1024;
	if (now == p.vamp_sent && ev == VE_NONE)
		return;
	p.vamp_sent = now;
	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_VAMPIRE);
	WriteByte(MSG_MULTICAST, state);
	WriteByte(MSG_MULTICAST, value);
	WriteByte(MSG_MULTICAST, p.vamp_bitsnow);
	WriteByte(MSG_MULTICAST, ev);
	multicast(p.origin, MULTICAST_ONE_R);
};

// Healthy, nothing pending: new character, logout, before a load
void(entity p) Vamp_Reset =
{
	p.vamp_state = VAMP_MORTAL;
	p.vamp_fever = 0;
	p.vamp_thirst = 0;
	p.vamp_immune = 0;
	p.vamp_flags = 0;
	p.vamp_turns = 0;
	p.vamp_water = 0;
	p.vamp_power = 0;
	p.vamp_weak = 0;
	p.vamp_noregen = FALSE;
	p.vamp_look = 0;
	p.vamp_dark = 0;
	p.vamp_sign = 0;
	p.vamp_signtext = "";
	p.vamp_sleep = 0;
	p.vamp_kneel = 0;
	p.vamp_told = 0;
	p.vamp_prey = world;
	p.vamp_feedend = 0;
	p.vamp_feednext = 0;
	p.vamp_fednext = 0;
	p.vamp_caller = world;
	p.vamp_callend = 0;
	p.vamp_bitsnow = 0;
	p.vamp_sent = -1;
	p.vamp_next = time + 1;
	p.vamp_quiet = time + 3;
	p.vamp_active = time;
};

// ------------------------------------------------------------------------------------------------
// Save file, section [NIGHTBLOOD]: whole numbers. A file without it is a healthy character.
// ------------------------------------------------------------------------------------------------
void(float f, entity p) Vamp_Save =
{
	SaveSection(f, "NIGHTBLOOD");
	SaveFloat(f, "VAMP_STATE", p.vamp_state);
	SaveFloat(f, "VAMP_FEVER", floor(p.vamp_fever));
	SaveFloat(f, "VAMP_THIRST", floor(p.vamp_thirst));
	SaveFloat(f, "VAMP_IMMUNE", floor(p.vamp_immune));
	SaveFloat(f, "VAMP_WATER", max(0, floor(p.vamp_water - time)));
	SaveFloat(f, "VAMP_FLAGS", p.vamp_flags);
	SaveFloat(f, "VAMP_TURNS", p.vamp_turns);
};

// A whole number between lo and hi, whatever stands in the file. Save_Clamp lets "nan" through: every comparison with it is false.
float(string key, float lo, float hi) Vamp_ReadNum =
{
	float v = ReadSaveFloat(key, lo);
	if (!(v >= lo))
		return lo;
	if (!(v <= hi))
		return hi;
	return floor(v);
};

void(entity p) Vamp_Load = // the file is in save_lines
{
	Vamp_Reset(p);
	p.vamp_state = Vamp_ReadNum("VAMP_STATE", VAMP_MORTAL, VAMP_NIGHTBORN);
	p.vamp_fever = Vamp_ReadNum("VAMP_FEVER", 0, VAMP_FEVER_TIME);
	p.vamp_thirst = Vamp_ReadNum("VAMP_THIRST", 0, 100);
	p.vamp_immune = Vamp_ReadNum("VAMP_IMMUNE", 0, VAMP_IMMUNE_MAX);
	p.vamp_water = Vamp_ReadNum("VAMP_WATER", 0, VAMP_WATER_TIME);
	p.vamp_flags = Vamp_ReadNum("VAMP_FLAGS", 0, VF_ALL);
	p.vamp_turns = Vamp_ReadNum("VAMP_TURNS", 0, 99);
	if (p.vamp_water > 0)
		p.vamp_water += time;

	// the parts have to fit together
	if (p.vamp_state == VAMP_FEVER)
		p.vamp_fever = min(p.vamp_fever, VAMP_FEVER_TIME - 1);
	else
		p.vamp_fever = 0;
	if (p.vamp_state == VAMP_NIGHTBORN)
	{
		p.vamp_immune = 0;
		p.vamp_water = 0;
		p.vamp_turns = max(1, p.vamp_turns);
		p.vamp_flags &= VF_DREAM | VF_RUMOUR;
	}
	else
	{
		p.vamp_thirst = 0;
		p.vamp_flags &= (p.vamp_state == VAMP_RIPE) ? VF_WAIT : 0;
	}
	if (p.vamp_state == VAMP_NIGHTBORN)
		p.vamp_look = VL_NIGHTBORN; // the right face from the first moment, the tick does the rest
};

// Added to the eye colour of a character in the select screen's list (the file is in save_lines): shows them as they are
float(float state) Vamp_LookSum =
{
	if (state == VAMP_NIGHTBORN)
		return 128; // see Vamp_EyeFlag (cl_vampire.qc): 64 = pale, 128 = Nightborn, 192 = thirsty
	return 0;
};

void(entity p) Vamp_SaveNow =
{
	save_silent = TRUE;
	CSEv_Player_SaveChar(p, 1); // full save, keeps the saved position like a map transfer save
	save_silent = FALSE;
};

// ------------------------------------------------------------------------------------------------
// Falling ill, getting well
// ------------------------------------------------------------------------------------------------
float(entity p, string sign) Vampire_Infect =
{
	if (p.classname != "player" || !p.loggedin)
		return FALSE;
	if (p.vamp_state != VAMP_MORTAL || p.vamp_immune > 0 || p.vamp_water > time)
		return FALSE;
	if (p.level < VAMP_LEVEL || p.health <= 0 || p.deadflag != DEAD_NO)
		return FALSE;
	p.vamp_state = VAMP_FEVER;
	p.vamp_fever = 0;
	p.vamp_flags = 0;
	p.vamp_sign = time + 4 + random() * 6; // not at once: nobody shall know which blow it was
	p.vamp_signtext = sign;
	return TRUE;
};

// The fever ends. TRUE = there was one
float(entity p) Vamp_EndFever =
{
	if (p.vamp_state != VAMP_FEVER && p.vamp_state != VAMP_RIPE)
		return FALSE;
	p.vamp_state = VAMP_MORTAL;
	p.vamp_fever = 0;
	p.vamp_flags = 0;
	p.vamp_sign = 0;
	p.vamp_power = 0;
	p.vamp_weak = 0;
	p.vamp_look = 0;
	Vamp_Send(p, VE_NONE);
	return TRUE;
};

void(entity p) Vampire_CureFever =
{
	if (Vamp_EndFever(p))
		pointparticles(PART_VAMPCURE, p.origin);
	p.vamp_immune = max(p.vamp_immune, VAMP_IMMUNE_SHRINE);
};

// The way back, without saving (the quest turn-in saves by itself)
void(entity p) Vamp_Restore =
{
	float was = p.vamp_state;
	float turns = p.vamp_turns;
	Vamp_Reset(p);
	p.vamp_turns = turns; // the next time is not the first
	p.vamp_immune = VAMP_IMMUNE_CURE;
	if (was != VAMP_NIGHTBORN)
		return;
	pointparticles(PART_VAMPCURE, p.origin);
	Vamp_Send(p, VE_CURE);
	EventLog(p, "^5Something lets go of you. You are cold, and tired, and very, very hungry.");
};

void(entity p) Vampire_Cure =
{
	if (p.classname != "player" || !p.loggedin)
		return;
	Vamp_Restore(p);
	Vamp_SaveNow(p);
};

// ------------------------------------------------------------------------------------------------
// The turning
// ------------------------------------------------------------------------------------------------
void(entity p) Vamp_Become =
{
	p.vamp_state = VAMP_NIGHTBORN;
	p.vamp_fever = 0;
	p.vamp_thirst = VAMP_THIRST_START;
	p.vamp_immune = 0;
	p.vamp_water = 0;
	p.vamp_sign = 0;
	p.vamp_flags = VF_DREAM | VF_RUMOUR;
	p.vamp_turns = min(99, p.vamp_turns + 1);
	p.vamp_look = VL_NIGHTBORN;
};

// Nine seconds of darkness. Nothing can reach them, and they can't do anything either
void(entity p) Vamp_Dream =
{
	p.vamp_flags &= ~VF_DREAM;
	p.vamp_sleep = time + VAMP_TURN_TIME;
	p.menu = MENU_OFF;
	p.sprinting = FALSE;
	entity was = self;
	self = p;
	Player_RemoveCrouch(); // gives the full hull back too
	self = was;
	Monster_ForgetPlayer(p);
	pointparticles(PART_VAMPTURN, p.origin);
	Vamp_Send(p, (p.vamp_turns > 1) ? VE_DREAM_AGAIN : VE_DREAM); // the client has the sound, the darkness and the words
};

// Every frame of the dream
void(entity p) Vamp_Sleep =
{
	p.velocity_x = 0;
	p.velocity_y = 0;
	p.blocking = FALSE;
	p.godmode_finished = max(p.godmode_finished, p.vamp_sleep + 2);
	p.melee_finished = max(p.melee_finished, p.vamp_sleep);
	p.cancast_finished = max(p.cancast_finished, p.vamp_sleep);
	p.spellani_finished = max(p.spellani_finished, p.vamp_sleep);
	p.lockview_finished = max(p.lockview_finished, p.vamp_sleep);
};

// Is this a moment to fall down in? Not in a fight, not in the air, the water or a window
float(entity p) Vamp_Calm =
{
	if (p.vamp_quiet > time || p.vamp_sleep > time || p.vamp_feedend > time)
		return FALSE;
	if (p.incombat || p.music_hunted || p.bonfire || p.menu != MENU_OFF || p.climbing)
		return FALSE;
	if (!(p.flags & FL_ONGROUND) || p.waterlevel > 1 || p.levitate_finished > time)
		return FALSE;
	if (p.dodge_finished > time || p.melee_finished > time || p.spellani_finished > time || p.cast_finished > time)
		return FALSE;
	if (p.potion_use_finished > time || p.stagger_finished > time || p.spar_with != world || Player_IsFishing(p))
		return FALSE;
	return TRUE;
};

// PlayerDeath
void(entity p) Vamp_Died =
{
	p.vamp_prey = world;
	p.vamp_feedend = 0;
	p.vamp_sleep = 0;
	p.vamp_callend = 0;
	p.vamp_kneel = 0;
	if (p.vamp_state == VAMP_RIPE) // no need to wait for the evening. The dream comes when they get up
		Vamp_Become(p);
};

void(entity p) Vamp_Respawned =
{
	p.vamp_quiet = time + 2;
	p.vamp_next = time + 0.5;
	p.vamp_active = time;
};

// The first morning after: friends and guild hear that somebody is missing in the daylight. No more than that
void(entity p) Vamp_Rumour =
{
	entity o;
	string text = sprintf("^8They say %s has not been seen by daylight lately.", p.loginname);

	p.vamp_flags &= ~VF_RUMOUR;
	for (o = world; (o = find(o, classname, "player")); )
	{
		if (!o.loggedin || o == p)
			continue;
		if (o.guildname != "" && p.guildname != "")
			if (Social_SameName(o.guildname, p.guildname))
				continue; // hears it below
		if (Friends_Index(o, p.loginname) >= 0)
			Social_Notify(o, text);
	}
	if (p.guildname != "")
		Guild_Message(p.guildname, text);
};

// ------------------------------------------------------------------------------------------------
// The sun
// ------------------------------------------------------------------------------------------------
float(entity p) Vamp_UnderSky =
{
	vector eye = p.origin + p.view_ofs;
	traceline(eye, eye + '0 0 2500', MOVE_NOMONSTERS, p);
	return trace_fraction >= 1;
};

float(entity p, float hour) Vamp_InSun = // a free line to it
{
	vector dir = Vamp_SunDir(hour);
	if (dir_z < VAMP_SUN_HIGH)
		return FALSE;
	vector eye = p.origin + p.view_ofs;
	traceline(eye, eye + dir * 2500, MOVE_NOMONSTERS, p);
	return trace_fraction >= 1;
};

float(entity p) Vamp_Cover = // what clothes leave of the burning
{
	float m = 1;
	if (p.helmetname != "None" && p.helmetname != "")
		m -= 0.35;
	if (p.capename != "None" && p.capename != "")
		m -= 0.25;
	if (p.helmetname == "Bandit Hood") // made for not being looked at
		m -= 0.15;
	return max(m, 0.4);
};

// ------------------------------------------------------------------------------------------------
// The ticks
// ------------------------------------------------------------------------------------------------
void(entity p, float playing) Vamp_FeverTick =
{
	float old = Vamp_Stage(p);
	float night;

	if (p.vamp_state == VAMP_FEVER)
	{
		if (!playing)
			return;
		p.vamp_fever += 1;
		if (p.vamp_fever >= VAMP_FEVER_TIME)
		{
			p.vamp_state = VAMP_RIPE;
			p.vamp_fever = 0;
			DN_Weights(DayNight_Hour());
			p.vamp_flags = (dn_w_night > 0.5) ? VF_WAIT : 0;
			EventLog(p, "^8The fever is gone. Everything is very quiet.");
			return;
		}
		if (Vamp_Stage(p) == old)
			return;
		if (old == 1)
			EventLog(p, "^8You are hot and cold at once. The evenings feel good, strangely.");
		else
			EventLog(p, "^8You can hear your own heart. If you hold still, you can hear other people's.");
		return;
	}

	// ripe: the next nightfall on this map's clock
	DN_Weights(DayNight_Hour());
	night = dn_w_night;
	if (p.vamp_flags & VF_WAIT)
	{
		if (night < 0.5)
			p.vamp_flags &= ~VF_WAIT;
		return;
	}
	if (night > 0.02 && night < 0.9 && p.vamp_told < time)
	{
		p.vamp_told = time + 600;
		EventLog(p, "^8The light is going. You should sit down somewhere.");
	}
	if (night < 0.9 || !Vamp_Calm(p))
		return;
	Vamp_Become(p);
	Vamp_SaveNow(p);
	Vamp_Dream(p);
};

void(entity p, float playing) Vamp_NightTick =
{
	float hour = DayNight_Hour();
	float dark = Vamp_Dark(hour, p.origin, vamp_open);
	float burn = 0;
	float day = 0;
	float low;

	if (p.vamp_flags & VF_DREAM)
	{
		if (Vamp_Calm(p)) // died into it
			Vamp_Dream(p);
	}
	else if (p.vamp_flags & VF_RUMOUR)
	{
		DN_Weights(hour);
		if (dn_w_dawn > 0.5 && p.vamp_quiet < time)
			Vamp_Rumour(p);
	}

	if (playing)
	{
		float before = p.vamp_thirst;
		p.vamp_thirst = min(100, p.vamp_thirst + 100 / VAMP_THIRST_TIME);
		if (before < 75 && p.vamp_thirst >= 75)
			EventLog(p, "^1You are thirsty. Water doesn't help.");
		else if (before < 100 && p.vamp_thirst >= 100)
			EventLog(p, "^1There is nothing left in you but the thirst.");
	}

	p.vamp_dark = dark;
	p.vamp_power = dark * Vamp_Place(p.origin, vamp_open) * Vamp_ThirstPower(p.vamp_thirst);

	if (dark < 0.95 && p.vamp_sleep < time && !(p.vamp_flags & VF_DREAM)) // (the first time they open their eyes the sun may find them, not before)
	{
		if (Vamp_UnderSky(p)) // a roof is as good as an evening
		{
			day = 1 - dark;
			if (!p.bonfire && p.waterlevel < 3)
				if (Vamp_InSun(p, hour))
					burn = VAMP_BURN * Vamp_Cover(p) * Vamp_ThirstDay(p.vamp_thirst) * (1 - 0.8 * bound(0, weather_stat, 1)) * day;
		}
	}
	p.vamp_weak = VAMP_DAY_DAMAGE * Vamp_ThirstDay(p.vamp_thirst) * day;
	p.vamp_noregen = (day > 0.5);

	low = p.max_health * VAMP_BURN_FLOOR;
	if (burn > 0.0005 && p.godmode_finished < time) // not a blow: it kills nobody, breaks no spell and starts no fight
	{
		if (p.health > low)
			p.health = max(low, p.health - p.max_health * burn);
		if (p.vamp_told < time) // after a minute without it
		{
			EventLog(p, "^1The sun finds you.");
			sound(p, CHAN_AUTO, "vamp_burn.wav", 0.6, ATTN_NORM); // (the smoke is drawn by the clients, from VL_SMOKE)
		}
		p.vamp_told = time + 60;
	}
	else
		burn = 0;

	p.vamp_bitsnow = 0;
	if (day > 0.5)
		p.vamp_bitsnow |= VP_DAY;
	if (burn > 0)
		p.vamp_bitsnow |= VP_BURN;

	p.vamp_look = VL_NIGHTBORN;
	if (burn > 0)
		p.vamp_look |= VL_SMOKE;
	if (p.vamp_thirst >= 75)
		p.vamp_look |= VL_THIRST;
};

// Kneeling (staying crouched, holding still) at a place somebody believes in. See vamp_shrine
void(entity p) Vamp_KneelTick =
{
	entity s;
	float found = FALSE;
	vector d;

	if (!p.crouch || p.bonfire || vlen(p.velocity) > 20)
	{
		p.vamp_kneel = 0;
		return;
	}
	for (s = world; (s = find(s, classname, "vamp_shrine")); )
	{
		if (s.solid == SOLID_TRIGGER)
		{
			if (p.absmax_x < s.absmin_x || p.absmin_x > s.absmax_x || p.absmax_y < s.absmin_y || p.absmin_y > s.absmax_y || p.absmax_z < s.absmin_z || p.absmin_z > s.absmax_z)
				continue;
			found = TRUE;
			break;
		}
		d = p.origin - s.origin;
		if (fabs(d_z) > 96)
			continue;
		d_z = 0;
		if (vlen(d) > s.vamp_range)
			continue;
		found = TRUE;
		break;
	}
	if (!found)
	{
		p.vamp_kneel = 0;
		return;
	}

	p.vamp_kneel += 1;
	if (p.vamp_state == VAMP_NIGHTBORN)
	{
		if (p.vamp_kneel == 2)
			EventLog(p, "^1This ground doesn't want you.");
		if (p.vamp_kneel >= 2)
		{
			p.health = max(min(p.health, p.max_health * VAMP_BURN_FLOOR), p.health - p.max_health * 0.03);
			pointparticles(PART_VAMPSMOKE, p.origin + '0 0 24');
		}
	}
	if (p.vamp_kneel != VAMP_KNEEL_TIME)
		return;
	Quest_Event(p, "visit", (s.netname != "") ? s.netname : "shrine", 1); // a quest can ask for a prayer: objective type visit, target = the shrine's netname
	if (p.vamp_state == VAMP_FEVER || p.vamp_state == VAMP_RIPE)
	{
		Vampire_CureFever(p);
		EventLog(p, (s.message != "") ? s.message : "^2You ask, and something answers. The fever breaks.");
		sound(p, CHAN_AUTO, "magic/ward.wav", 0.7, ATTN_NORM);
		Save_MarkInventory(p);
	}
	else if (p.vamp_state == VAMP_MORTAL)
	{
		if (p.vamp_immune < VAMP_IMMUNE_SHRINE - 120)
			EventLog(p, "^2For a moment you feel looked after.");
		p.vamp_immune = max(p.vamp_immune, VAMP_IMMUNE_SHRINE);
	}
};

void(entity p) Vamp_EndFeed;

// Every frame of a living player in the world
void(entity p) Vamp_Frame =
{
	float playing;

	if (p.vamp_sleep > time)
		Vamp_Sleep(p);
	if (p.vamp_feedend && p.vamp_feedend <= time)
		Vamp_EndFeed(p);
	if (p.vamp_callend > time)
	{
		if (!p.vamp_caller || p.vamp_caller.health <= 0 || p.vamp_state != VAMP_NIGHTBORN || p.dodge_finished > time)
			p.vamp_callend = 0; // a dodge breaks it
		else if (p.flags & FL_ONGROUND)
		{
			vector d = p.vamp_caller.origin - p.origin;
			d_z = 0;
			if (vlen(d) > 90)
			{
				d = normalize(d) * 120;
				p.velocity_x = d_x;
				p.velocity_y = d_y;
			}
		}
	}
	if (p.vamp_next > time)
		return;
	p.vamp_next = time + 1;

	if (!vamp_opentold)
	{
		vamp_opentold = TRUE;
		vamp_open = Area_IsOverworld();
	}

	// only time that is played counts: not away, not standing in a corner
	if (vlen(p.origin - p.vamp_lastorg) > 8 || p.v_angle != p.vamp_lastang)
	{
		p.vamp_lastorg = p.origin;
		p.vamp_lastang = p.v_angle;
		p.vamp_active = time;
	}
	playing = (!p.afk && time - p.vamp_active < VAMP_IDLE_TIME);

	p.vamp_bitsnow = 0;
	if (p.vamp_state == VAMP_NIGHTBORN)
		Vamp_NightTick(p, playing);
	else
	{
		p.vamp_noregen = FALSE;
		p.vamp_power = 0;
		p.vamp_weak = 0;
		p.vamp_look = 0;
		if (p.vamp_immune > 0 && playing)
			p.vamp_immune = max(0, p.vamp_immune - 1);
		if (p.vamp_state != VAMP_MORTAL)
		{
			if (p.vamp_sign && p.vamp_sign <= time) // now they feel it
			{
				p.vamp_sign = 0;
				EventLog(p, (p.vamp_signtext != "") ? p.vamp_signtext : "^8Something itches. It is only a scratch.");
				Vamp_Send(p, VE_BITTEN);
			}
			p.vamp_dark = Vamp_Dark(DayNight_Hour(), p.origin, vamp_open);
			if (Vamp_Stage(p) == 3)
			{
				p.vamp_look = VL_PALE;
				if (vamp_open)
					p.vamp_weak = VAMP_DAY_DAMAGE * 0.4 * (1 - p.vamp_dark);
			}
			Vamp_FeverTick(p, playing);
		}
		if (p.vamp_water > time)
			p.vamp_bitsnow |= VP_HOLY;
		else if (p.vamp_water)
		{
			p.vamp_water = 0;
			EventLog(p, "^8The water on your blade has dried.");
		}
	}
	Vamp_KneelTick(p);
	if (p.vamp_state == VAMP_NIGHTBORN)
		p.vamp_bitsnow &= VP_DAY | VP_BURN; // turned in this very tick
	Vamp_Send(p, VE_NONE);
};

// ------------------------------------------------------------------------------------------------
// In a fight
// ------------------------------------------------------------------------------------------------

// Added to rings and auras (Jewel_Bonus): JEWEL_* effects in percent
float(entity p, float effect) Vamp_Bonus =
{
	float s;

	if (!p.vamp_state || p.vamp_sign > time)
		return 0;
	if (p.vamp_state == VAMP_NIGHTBORN)
	{
		if (effect == JEWEL_MELEE)
			return VAMP_MELEE * p.vamp_power;
		if (effect == JEWEL_STAMINA)
			return VAMP_STAMINA * p.vamp_power;
		return 0;
	}
	s = Vamp_Stage(p);
	if (effect == JEWEL_STAMINA)
		return 3 * s;
	if (effect == JEWEL_MELEE)
		return ((s == 3) ? 5 : (s == 2) ? 3 : 0) * p.vamp_dark;
	if (effect == JEWEL_HEALTH)
		return (s == 3) ? -25 : (s == 2) ? -10 : 0;
	return 0;
};

// The blow itself, before armour spells and wards
float(entity targ, entity attacker, float damage) Vamp_Scale =
{
	float mul = 1;

	if (attacker.classname == "player")
	{
		mul -= attacker.vamp_weak;
		if (attacker.vamp_water > time)
		{
			if (Vamp_Kind(targ) > 0 || Is_Vampire(targ))
				mul *= VAMP_WATER_MUL;
		}
	}
	if (Is_Vampire(targ))
	{
		if (Vamp_Kind(attacker) == VK_COUNT)
			mul *= VAMP_COUNT_MUL;
	}
	if (mul == 1)
		return damage;
	damage *= mul;
	mul = floor(damage); // up or down at random, so that small changes still average out
	if (random() < damage - mul)
		mul += 1;
	return max(1, mul);
};

float(entity a) Vamp_BiteChance =
{
	if (a.vamp_bite > 0)
		return min(a.vamp_bite, 100) / 100;
	switch (Vamp_Kind(a))
	{
	case VK_BAT: return VAMP_CHANCE_BAT;
	case VK_THRALL: return VAMP_CHANCE_THRALL;
	case VK_KNIGHT: return VAMP_CHANCE_KNIGHT;
	case VK_BRIDE: return VAMP_CHANCE_BRIDE;
	case VK_COUNT: return VAMP_CHANCE_COUNT;
	}
	return 0;
};

// targ has just lost 'damage' health to attacker
void(entity targ, entity attacker, float damage) Vamp_Hit =
{
	float b, gain;

	if (damage < 1)
		return;
	if (attacker.vamp_swing != time) // steel and teeth only
	{
		if (Vamp_Kind(attacker) < VK_BRIDE) // the brides and the Count have blows of their own (sv_dracula.qc): close by counts
			return;
		if (vlen(targ.origin - attacker.origin) > 140)
			return;
	}

	if (attacker.classname == "player")
	{
		// the blood of a blow at night
		if (attacker.vamp_state != VAMP_NIGHTBORN || attacker.vamp_power <= 0 || attacker.health <= 0 || attacker.health >= attacker.max_health)
			return;
		b = Vamp_Blood(targ);
		if (b == VB_NONE)
			return;
		gain = (damage + min(0, targ.health)) * VAMP_LEECH * attacker.vamp_power; // not from the part that hit a dead body
		if (b == VB_NIGHT)
			gain *= 0.5;
		if (gain > 0)
			attacker.health = min(attacker.max_health, attacker.health + gain);
		return;
	}

	if (targ.classname != "player" || !(attacker.flags & FL_MONSTER))
		return;
	if (targ.health <= 0 || targ.vamp_state != VAMP_MORTAL || targ.vamp_immune > 0 || targ.level < VAMP_LEVEL)
		return;
	if (Vamp_Kind(attacker) <= 0 && attacker.vamp_bite <= 0)
		return;
	if (targ.blocking)
		if (check_block(attacker, targ))
			return;
	if (random() < Vamp_BiteChance(attacker))
		Vampire_Infect(targ, "");
};

float(entity p) Vamp_HolyMul =
{
	if (!Is_Vampire(p))
		return 1;
	return VAMP_HOLY_MUL + (VAMP_HOLY_NIGHT - VAMP_HOLY_MUL) * p.vamp_dark;
};

float(entity p, string caster) Vamp_AuraMul = // their own spells know them
{
	if (p.vamp_state != VAMP_NIGHTBORN || caster == p.netname)
		return 1;
	return VAMP_AURA_MUL;
};

float(entity p) Vamp_SightMul =
{
	if (p.vamp_state != VAMP_NIGHTBORN)
		return 1;
	return 1 - VAMP_SIGHT * p.vamp_power;
};

float(entity p) Vamp_PushSpeed = // of a blow's step or a dodge
{
	if (p.dodgedir == 8)
		return 150; // step dodge
	if (p.vamp_state == VAMP_NIGHTBORN && p.dodgedir && p.dodge_finished > time)
		return 200 + VAMP_MIST * p.vamp_power;
	return 200;
};

// ------------------------------------------------------------------------------------------------
// Feeding: "use" on somebody who can't fend them off
// ------------------------------------------------------------------------------------------------
float(entity e) Vamp_IsBoss =
{
	if (!(e.flags & FL_MONSTER))
		return FALSE;
	return strstrofs(strtolower(e.monster_id), "boss", 0) >= 0 || Vamp_Kind(e) >= VK_BRIDE;
};

float(entity p, entity e) Vamp_CanFeedOn =
{
	float b;

	if (e == p || e.health <= 0 || e.deadflag != DEAD_NO || e.giant)
		return FALSE;
	if (e.classname == "player")
	{
		// only between two who are really fighting each other: not in a spar, not in a safe place, not in a party
		if (!e.loggedin || p.pvp != 1 || e.pvp != 1 || e.bonfire || e.vamp_fednext > time || e.godmode_finished > time)
			return FALSE;
		if (p.spar_with == e || Party_SameParty(p, e))
			return FALSE;
	}
	else
	{
		if (!(e.flags & FL_MONSTER) || (e.flags & FL_ALLY))
			return FALSE;
		if (e.ai_mode == AI_RUNBACK)
			return FALSE;
	}
	b = Vamp_Blood(e);
	if (b != VB_MAN && b != VB_NIGHT)
		return FALSE;
	if (e.stagger_finished < time)
	{
		if (e.health > e.max_health * VAMP_FEED_LOW || Vamp_IsBoss(e)) // a boss has to be off its feet
			return FALSE;
	}
	return TRUE;
};

float() Vamp_TryFeed =
{
	entity e;
	entity best = world;
	float dist;
	float bestdist = VAMP_FEED_RANGE;
	vector d;

	if (self.vamp_state != VAMP_NIGHTBORN || self.vamp_feedend > time)
		return FALSE;
	if (self.dodge_finished > time || self.spellani_finished > time || self.cast_finished > time || self.stagger_finished > time || self.potion_use_finished > time)
		return FALSE;
	if (self.climbing || self.waterlevel > 1 || Player_IsFishing(self))
		return FALSE;

	for (e = findradius(self.origin, VAMP_FEED_RANGE + 40); e; e = e.chain)
	{
		if (!Vamp_CanFeedOn(self, e))
			continue;
		d = e.origin - self.origin;
		if (fabs(d_z) > 48)
			continue;
		d_z = 0;
		dist = vlen(d);
		if (dist > bestdist)
			continue;
		makevectors([0, self.angles_y, 0]);
		if (normalize(d) * v_forward < 0.35)
			continue;
		traceline(self.origin + '0 0 40', e.origin + '0 0 40', MOVE_NOMONSTERS, self);
		if (trace_fraction < 1)
			continue;
		best = e;
		bestdist = dist;
	}
	if (!best)
		return FALSE;

	if (self.vamp_feednext > time)
	{
		EventLog(self, "^8You can't drink again so soon.");
		return TRUE;
	}

	self.vamp_prey = best;
	self.vamp_feedend = time + VAMP_FEED_TIME;
	self.melee_finished = max(self.melee_finished, self.vamp_feedend);
	self.spellani_finished = max(self.spellani_finished, self.vamp_feedend);
	self.cancast_finished = max(self.cancast_finished, self.vamp_feedend);
	self.lockview_finished = max(self.lockview_finished, self.vamp_feedend);
	self.blocking = FALSE;
	Player_RemoveCrouch();
	self.anistate = ANISTATE_CASTTARGET; // both hands reach out
	Anim_BumpTrigger(ANISTATE_CASTTARGET);

	// held: long enough to drink, no longer
	if (best.classname != "player" && !Vamp_IsBoss(best)) // (vampires taking turns would never let a boss up)
		best.stagger_finished = max(best.stagger_finished, self.vamp_feedend + 0.1);
	sound(self, CHAN_AUTO, "vamp_bite.wav", 1, ATTN_NORM);
	pointparticles(PART_VAMPBITE, best.origin + '0 0 46');
	return TRUE;
};

void(entity p) Vamp_EndFeed =
{
	entity e = p.vamp_prey;
	float q, sour, gap, stale;

	p.vamp_feedend = 0;
	p.vamp_prey = world;
	if (!e || p.vamp_state != VAMP_NIGHTBORN || p.health <= 0 || p.stagger_finished > time) // knocked away from it
		return;
	if (e.health <= 0 || e.deadflag != DEAD_NO || vlen(e.origin - p.origin) > VAMP_FEED_RANGE * 1.6)
	{
		EventLog(p, "^8Too late.");
		return;
	}
	if (e.classname == "player")
		if (e.pvp != 1 || p.pvp != 1)
			return;

	gap = p.level - e.level;
	q = 1;
	if (gap > 10)
		q = max(0.25, 1 - (gap - 10) * 0.04); // thin
	sour = (Vamp_Blood(e) == VB_NIGHT);
	if (sour)
		q *= 0.5;
	// less where the night never ends, like everything else (Vamp_Place)
	stale = VAMP_FEED_IN + (1 - VAMP_FEED_IN) * (Vamp_Place(p.origin, vamp_open) - VAMP_PLACE_IN) / (1 - VAMP_PLACE_IN);

	p.vamp_feednext = time + VAMP_FEED_WAIT;
	p.health = min(p.max_health, p.health + p.max_health * (VAMP_FEED_HEAL + VAMP_FEED_LEVEL * p.level) * q * stale);
	p.vamp_thirst = max(0, p.vamp_thirst - VAMP_FEED_THIRST * q);
	Vamp_Send(p, VE_FED);
	pointparticles(PART_VAMPBITE, e.origin + '0 0 46');
	if (sour)
		EventLog(p, "^8Cold and old. It hardly helps.");

	if (e.classname == "player")
	{
		e.vamp_fednext = time + VAMP_FEED_WAIT_PVP;
		if (p.level >= VAMP_LEVEL && gap <= 30 && random() < VAMP_CHANCE_PVP)
			Vampire_Infect(e, "");
	}
	DoDamage(e, p, max(1, ceil(p.level * 0.9)), FALSE); // last: it may kill
};

// ------------------------------------------------------------------------------------------------
// He calls his own (for the Count's fight). They walk to him until they dodge, or until it ends
// ------------------------------------------------------------------------------------------------
void(entity p, entity caller, float secs) Vamp_Call =
{
	if (!Is_Vampire(p) || p.health <= 0 || p.vamp_sleep > time)
		return;
	p.vamp_caller = caller;
	p.vamp_callend = time + bound(0.5, secs, 4);
	EventLog(p, "^1He calls you by your name, and your feet listen.");
};

// ------------------------------------------------------------------------------------------------
// Bottles. self uses one (Player_UseItem has checked that they may)
// ------------------------------------------------------------------------------------------------
#define VAMP_USE_TONIC 12
#define VAMP_USE_WATER 13
#define VAMP_USE_BLOOD 14

void(float loss) Vamp_Sting = // never kills
{
	self.health = max(min(self.health, 1), self.health - self.max_health * loss);
	pointparticles(PART_VAMPSMOKE, self.origin + '0 0 44');
	sound(self, CHAN_AUTO, "vamp_burn.wav", 0.8, ATTN_NORM);
};

void(float which) Vamp_UseItem =
{
	string itemname = (which == VAMP_USE_TONIC) ? VAMP_ITEM_TONIC : (which == VAMP_USE_WATER) ? VAMP_ITEM_WATER : VAMP_ITEM_BLOOD;

	if (!HasItem(self, itemname))
		return;

	if (which == VAMP_USE_TONIC)
	{
		if (self.vamp_state == VAMP_NIGHTBORN)
		{
			Vamp_Sting(0.10);
			EventLog(self, "^1It burns all the way down, and stays there.");
		}
		else
		{
			if (Vamp_EndFever(self))
			{
				pointparticles(PART_VAMPCURE, self.origin);
				EventLog(self, "^2It tastes like a burning barn. The fever breaks.");
			}
			else
				EventLog(self, "^2It tastes like a burning barn. People will keep their distance for a while.");
			self.vamp_immune = max(self.vamp_immune, VAMP_IMMUNE_TONIC);
		}
		Client_PlaySound(self, "drink.wav");
	}
	else if (which == VAMP_USE_WATER)
	{
		if (self.vamp_state == VAMP_NIGHTBORN)
		{
			Vamp_Sting(0.15);
			EventLog(self, "^1The bottle slips. Your fingers are smoking.");
		}
		else
		{
			self.vamp_water = time + VAMP_WATER_TIME;
			EventLog(self, "^5You wet your weapon with it. It hums, very quietly.");
			sound(self, CHAN_AUTO, "magic/ward.wav", 0.6, ATTN_NORM);
		}
	}
	else
	{
		if (self.level < VAMP_LEVEL && self.vamp_state != VAMP_NIGHTBORN)
		{
			EventLog(self, "^8You hold it up to your mouth, and put it away again.");
			return; // still have it
		}
		if (self.vamp_state == VAMP_NIGHTBORN)
		{
			self.vamp_thirst = max(0, self.vamp_thirst - VAMP_VIAL);
			self.health = min(self.max_health, self.health + self.max_health * VAMP_VIAL_HEAL);
			EventLog(self, "^1Better.");
			Vamp_Send(self, VE_FED);
		}
		else if (self.vamp_state != VAMP_MORTAL)
		{
			self.vamp_fever = min(VAMP_FEVER_TIME - 1, self.vamp_fever + VAMP_STAGE_TIME / 2);
			EventLog(self, "^8It stops the shaking. That should worry you.");
		}
		else if (!Vampire_Infect(self, "^8You are still tasting it."))
			EventLog(self, "^8It won't stay down.");
		Client_PlaySound(self, "drink.wav");
	}
	RemoveFromInventory(self, itemname, 1);
	Save_MarkInventory(self);
};

void(entity p, float amount) Vamp_Eat = // food for people
{
	if (p.vamp_state == VAMP_NIGHTBORN)
		p.vamp_thirst = max(0, p.vamp_thirst - amount);
};

// ------------------------------------------------------------------------------------------------
// People notice
// ------------------------------------------------------------------------------------------------
string(string who) Vamp_NpcNight =
{
	switch (who)
	{
	case "Keldran": return "You look like you slept in a cellar, friend. Did you sleep in a cellar? Never mind. Gold is gold. On the counter, please. Not in my hand.";
	case "Sarzac": return "Ah. Ahh. How interesting. May I see your gums? No? Another time, then. Do not drip on the scrolls.";
	case "Brigid": return "Shut the door behind you. No, stay where I can see you. You're cold as the pass, and you aren't even shivering.";
	case "Yasmin": return "The sun out there kills the unprepared. In your case I think it would make a special effort. Buy a hood.";
	case "Celeste": return "My dear, everybody's breath shows, up here. Yours does not. I shall say nothing. I would be obliged if you dined elsewhere.";
	case "Zahra": return "Shade, water, food. For you: shade. I do not think I have the rest.";
	case "Odo": return "There's garlic in everything today. No reason. Thought I'd mention it. Garlic.";
	case "Bram": return "The dogs went quiet when you came in. I haven't got dogs. Somebody else's dogs.";
	case "Aurelio": return "It is quiet enough up here to hear a heart. I hear one. There are two of us.";
	case "Barber":
	case "Toliver": return "Sit down, sit ... ah. The mirror is being difficult today. It does that. We shall manage without it.";
	}
	return "";
};

string(string who) Vamp_NpcPale =
{
	switch (who)
	{
	case "Brigid": return "You're white as the pass. Fever? There's one going round that isn't a cold. Garlic Tonic. Drink it here, where I can see you do it.";
	case "Yasmin": return "Sweating, in the shade? That is no sunstroke. I sell a tonic. It stinks. You want it.";
	case "Keldran": return "You don't look well. If you die in the shop I'll have to move the armour.";
	case "Odo": return "Sit down before you fall down. When did you last eat? It's not hunger? Then don't breathe on the pot.";
	}
	return "";
};

// What an NPC says to this player: a line about their face in front of what they always say
string(entity npc, entity p, string text) Vamp_NpcText =
{
	string line = "";
	float slot;

	if (p.vamp_state == VAMP_NIGHTBORN)
	{
		line = Vamp_NpcNight(npc.netname);
		if (line == "")
		{
			slot = (floor(p.lastplayed_sec / 60) + strlen(npc.netname)) % 5; // now and then, and the same line for a while
			if (slot == 1)
				line = "(A step back. Then a smile, a little late.)";
			else if (slot == 3)
				line = "You're up late. Or early. Which is it, with you?";
		}
	}
	else if (p.vamp_look & VL_PALE)
		line = Vamp_NpcPale(npc.netname);
	if (line == "")
		return text;
	return strcat(line, "\n\n", text);
};

// ------------------------------------------------------------------------------------------------
// Quests
// ------------------------------------------------------------------------------------------------

// A quest was turned in. TRUE = something about the player changed and has to be saved
float(entity p, string quest_id) Vamp_QuestDone =
{
	if (quest_id != VAMP_QUEST)
		return FALSE;
	Vamp_Restore(p);
	return TRUE;
};

// "vampire=" in a quest file: 1 only the Nightborn, 2 only people, 3 only while the fever runs
float(entity p, float need) Vamp_QuestAllowed =
{
	if (need == 1)
		return p.vamp_state == VAMP_NIGHTBORN;
	if (need == 2)
		return p.vamp_state != VAMP_NIGHTBORN;
	if (need == 3)
		return (p.vamp_state == VAMP_FEVER || p.vamp_state == VAMP_RIPE);
	return TRUE;
};

// ------------------------------------------------------------------------------------------------
// vamp_shrine: a place to pray at (church, wayside cross, chapel). Kneeling there for a few seconds ends the fever.
//   point: "origin", optional "vamp_range" (default 160); or a brush with a model: its box.
//   optional "netname" (target for a quest objective of type visit), "message" (the line when the fever breaks)
// ------------------------------------------------------------------------------------------------
void() vamp_shrine =
{
	if (self.model != "")
	{
		setmodel(self, self.model);
		self.solid = SOLID_TRIGGER;
		self.modelindex = 0;
		self.model = "";
	}
	else
	{
		self.solid = SOLID_NOT;
		if (self.vamp_range <= 0)
			self.vamp_range = 160;
	}
	self.movetype = MOVETYPE_NONE;
	setorigin(self, self.origin);
};

// ------------------------------------------------------------------------------------------------
// /vamp ...: for testing. Only with sv_cheats or for admins (the hook in CSEv_Chat_fs checks)
// ------------------------------------------------------------------------------------------------
float(entity p, string text) Vamp_Command =
{
	string arg;
	float n;

	if (strtolower(substring(text, 0, 5)) != "/vamp")
		return FALSE;
	arg = strtolower(substring(text, 6, 40));
	n = 0;
	if (strstrofs(arg, " ", 0) > 0)
	{
		n = stof(substring(arg, strstrofs(arg, " ", 0) + 1, 20));
		if (!(n >= 0 && n <= 100000))
			n = 0;
		arg = substring(arg, 0, strstrofs(arg, " ", 0));
	}

	if (arg == "infect")
	{
		p.vamp_immune = 0;
		n = p.level;
		p.level = max(p.level, VAMP_LEVEL);
		Vampire_Infect(p, "");
		p.level = n;
		p.vamp_sign = time + 2;
	}
	else if (arg == "fever" && (p.vamp_state == VAMP_FEVER || p.vamp_state == VAMP_RIPE)) // minutes
	{
		p.vamp_state = VAMP_FEVER;
		p.vamp_fever = bound(0, n * 60, VAMP_FEVER_TIME - 2);
	}
	else if (arg == "turn")
	{
		Vamp_Become(p);
		Vamp_Dream(p);
	}
	else if (arg == "thirst" && p.vamp_state == VAMP_NIGHTBORN)
		p.vamp_thirst = bound(0, n, 100);
	else if (arg == "cure")
		Vampire_Cure(p);
	else if (arg == "call" && p.vamp_state == VAMP_NIGHTBORN)
	{
		Vamp_Call(p, find(world, classname, "npc"), 3); // any will do: this only shows the walking
	}
	else if (arg == "mortal")
	{
		Vamp_Reset(p);
		p.vamp_next = 0;
	}
	Social_Notify(p, sprintf("^8vamp: state %g, fever %g s, thirst %g, immune %g s", p.vamp_state, p.vamp_fever, floor(p.vamp_thirst), p.vamp_immune));
	Social_Notify(p, sprintf("^8dark %g, power %g, weak %g, bits %g, turns %g, flags %g", p.vamp_dark, p.vamp_power, p.vamp_weak, p.vamp_bitsnow, p.vamp_turns, p.vamp_flags));
	return TRUE;
};
