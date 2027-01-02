//
// Tremor Enums: These are networked entities from SSQC -> CSQC
//

#define ENT_PLAYER 1
#define ENT_MONSTER 2
#define ENT_FOUNTAIN 3
#define ENT_WALLTORCH1 4
#define ENT_WALLTORCH2 5
#define ENT_DLIGHT 6
#define ENT_BONFIRE 7
#define ENT_NPC 8
#define ENT_ALLY 9
#define ENT_FISHNODE 10
#define ENT_ARROW 11 // arrows in flight, simulated client-side (sv_combat.qc / cl_misc.qc)
#define ENT_RESNODE 12 // trees and ore nodes, fall / fade animated client-side (sv_misc.qc / cl_misc.qc)
#define ENT_DECOR 13 // misc_model / barrel / func_illusionary, frames advanced client-side (sv_misc.qc / cl_misc.qc)
#define ENT_BOBBER 14 // fishing bobber, flight simulated client-side, draws the fishing line (sv_job_fishing.qc / cl_misc.qc)
#define ENT_CHEST 15 // treasure chest (set_chest), lid clip animated client-side (sv_misc.qc / cl_misc.qc)
#define ENT_SHARD 17 // potion upgrade, only sent to those who have not taken it (sv_shards.qc / cl_shards.qc)
#define ENT_GIANT 18 // the three giants that roam the world (sh_giants.qc, sv_giants.qc, cl_giants.qc)
#define ENT_GIANTSHOT 19 // what they throw: sent once, start, end and flight time
#define MOVER_SPIN 1
#define MOVER_BOB 2
#define ENT_MOVER 20 // windmill sails and floating crystals (func_rotate, func_bob): sent once, every client turns them itself (sv_funcs.qc, cl_misc.qc)
#define ENT_TELEPORTPAD 16 // point trigger_teleport, ambient pad sparkles client-side (sv_triggers.qc / cl_misc.qc)
#define ENT_DUSK 45 // Castle Dracula: wheels, pendulum, notes, storm ... (sv_castle.qc / cl_castle.qc), sent once. A kind follows:
#define DUSK_GEAR 1
#define DUSK_SWING 2
#define DUSK_LEVER 3
#define DUSK_NOTE 4
#define DUSK_STORM 5
#define DUSK_SOUND 6
#define DUSK_EYES 7
#define DUSK_WATCHER 8
#define CSQC_DUSKNOTE 75 // CGAMEPACKET: byte part, byte parts, string: a piece of a note's text

// ENT_DECOR send flags
#define DECOR_SEND_INIT 1 // origin, yaw, modelindex, and what differs from the usual:
#define DECOR_WIRE_TILT 2   // pitch, roll
#define DECOR_WIRE_SCALE 4
#define DECOR_WIRE_FRAMES 8 // frame, first, last, speed
#define DECOR_WIRE_LOOK 16  // alpha, effects
#define DECOR_WIRE_SOLID 32 // solid, size

// ENT_CHEST send flags and states
#define CHEST_SEND_INIT 1 // origin, yaw, scale, modelindex
#define CHEST_SEND_STATE 2 // state, time since the state started
#define CHEST_CLOSED 0
#define CHEST_OPENING 1
#define CHEST_OPEN 2 // lid open, loot still inside
#define CHEST_CLOSING 3
#define CHEST_OPEN_EMPTY 4 // lid open, looted: empty interior until respawn closes/refills it

// ENT_RESNODE send flags and states
#define RN_SEND_INIT 1 // origin, yaw / roll, scale
#define RN_SEND_STATE 2 // state, modelindex, time since the state started
#define RN_WIRE_ROLL 4  // it leans
#define RN_WIRE_OLD 8   // in this state for more than 25 s: no time
#define RN_HIDDEN 0 // no model (chopped down / mined out, waiting to respawn)
#define RN_STANDING 1
#define RN_FALLING 2 // tree falling over and fading out
#define RN_FADING 3 // ore fading out

//
// Network optimizations (2026-12-03): shared between SSQC and CSQC
//

// Extra entity send flag (monsters): ai_mode, alpha, movetype.
// Kept apart from ESF_MISC so frequent AI state changes don't resend the name string.
#define ESF_STATE 8192

// ENT_ALLY (town guards) send flags, one byte (2026-12-07). Clients only draw guards, so only what drawing
// needs is sent: no name, level, health, velocity, flags, effects or equipment (the client never read them).
// Must match Ally_SendEntity (sv_ally.qc) and the ENT_ALLY reader in cl_main.qc.
#define ALLY_SEND_INIT 1   // modelindex (short), attack_speed (byte, tenths), base: at spawn, or if they ever change
#define ALLY_SEND_XY 2     // origin x, y (shorts from the base, sent with INIT)
#define ALLY_SEND_Z 4      // origin z (short), apart from x / y: flat ground doesn't resend it
#define ALLY_SEND_YAW 8    // yaw (short, hundredths of a degree). Guards never pitch or roll
#define ALLY_SEND_ANIM 16  // anistate (byte), + ALLY_ANIM_WALK while patrolling (Walk clip instead of Run)
#define ALLY_SEND_ALL 31
#define ALLY_WIRE_FAR 32   // only on the wire: x, y, z are absolute (Net_WriteOrgQ), the guard is too far from its base for shorts

// First byte(s) of ESF_ANIMATION, ESF_MISC and ESF_HEALTH (2026-12-29): small values share a byte, timers are only there while they run
#define PA_BLOCK 8       // bits 1-4: attack_type
#define PA_CAST 16       // float follows: cast_finished
#define PM_BONFIRE 4     // bits 1-2: climbing
#define PM_CROUCH 8      // bits 16-32: waterlevel
#define PM_LEVITATE 64   // float follows
#define PM_MELEE 128     // float follows
#define PM2_STEP 16      // bits 1-8: dodgedir. Float follows (own client only)
#define PV_HEALTH 1
#define PV_MAXHEALTH 2
#define PV_MANA 4
#define PV_MAXMANA 8
#define PV_ALL 15

// ENT_MONSTER on the wire (2026-12-27). Monsters are most of what moves, so the bits of a step fit one byte, and the position goes as
// shorts from the monster's base (where it was first sent from), an eighth of a unit each: 8 bytes a step instead of 15.
#define MW_ORG 1       // 3 shorts, 1/8 units from the base
#define MW_YAW 2       // short, hundredths of a degree
#define MW_VEL 4       // 3 signed bytes, 8 units/s each
#define MW_ANIM 8      // anistate, attack_speed (tenths), attack_seq
#define MW_STATE 16    // alpha, ai_mode, movetype
#define MW_HEALTH 32   // health, max_health (shorts)
#define MW_FAR 64      // the position is absolute instead (9 bytes): more than 4095 units from the base
#define MW_MORE 128    // a second byte follows:
#define MW2_BASE 1     // the base (9 bytes): to every new viewer
#define MW2_FLAGS 2
#define MW2_EFFECTS 4
#define MW2_MODEL 8
#define MW2_NAME 16    // displayname, speed, level
#define MW2_HANDS 32   // main_hand, off_hand
#define MW2_ROLL 64
#define ALLY_ANIM_WALK 128

// CGAMEPACKET events, continuing after CSQC_NPCMARKERS (21)
#define CSQC_EVENTLOG 22 // string: one line for the "event" console (replaces stuffcmd "conecho event ...")
#define CSQC_EVENTLOG_ID 23 // byte id + float value: common event lines, formatted client-side (EVLOG_*)
#define CSQC_LOCALSOUND 24 // string: sample to play locally (replaces stuffcmd "play ...")
#define CSQC_QUEST_PROGRESS 25 // string quest id, byte objective, short progress
#define CSQC_QUESTENTRY 26 // one quest of the quest log, after a CSQC_QUESTINFO header: string id, string name, byte objective_count, per objective (string text, short progress, float needed), byte status, float reward_exp, float reward_gold, string reward_item, float reward_item_count, byte repeatable
#define CSQC_SAY_ZONE 27 // retired (2026-12-07): zone chat is a CSQC_CHAT packet now. Not sent any more, don't reuse

// CSQC_EVENTLOG_ID ids
#define EVLOG_HIT 1 // "You hit for ^2<value> ^7damage"
#define EVLOG_TAKEN 2 // "You've taken ^1<value> ^7damage"
#define EVLOG_STAGGERED 3 // "^1You've been staggered!"
#define EVLOG_PARRY 4 // "^2Successful parry!"
#define EVLOG_BACKSTAB 5 // "^1Backstab! +<value> damage !!"
#define EVLOG_ENGAGE 6 // "^1You engage in combat!"

// Quantize an angle to hundredths of a degree in -180..180, fits WriteShort / readshort
float(float a) Net_AngleQ =
{
	a = anglemod(a);
	if (a > 180)
		a -= 360;
	return rint(a * 100);
};

//
// Player movement compaction (2026-12-07). Position and velocity are what player physics changes every tick,
// so they are most of a moving player's update. Only the player's own client (prediction replays its inputs
// from them) and demo recording get them at full precision. Everyone else only draws the player, so they get:
//   origin    1/8 unit fixed point, 3 bytes per axis (+-1048575 units)            9 bytes instead of 12
//   velocity  8 units/s steps in a signed byte per axis (+-1016)                   3 bytes instead of 6
// The writer sets ESF_FULLPREC on full precision updates, so the reader never has to guess the format
// (demos, spectators). 32768 doesn't fit a signed short: the reader adds 65536 back (cl_main.qc).
//
#define ESF_FULLPREC 32768

#ifdef SSQC
void(float v) Net_WriteOrgQ =
{
	v = bound(-8388607, rint(v * 8), 8388607);
	float hi = floor(v / 256);
	WriteShort(MSG_ENTITY, hi);
	WriteByte(MSG_ENTITY, v - hi * 256);
};

// Players seen by others: only the low 16 bits of the eighths. The reader puts them nearest to the position it had for that player, so
// nobody may move 4096 units between two updates: first sight and teleports (ESF_MODEL is set then, Player_SendFlags) go in full.
void(float v) Net_WriteOrgNear =
{
	v = rint(v * 8);
	v = v - floor(v / 65536) * 65536;
	WriteShort(MSG_ENTITY, (v >= 32768) ? v - 65536 : v);
};

void(vector v) Net_WriteOrgQ3 =
{
	Net_WriteOrgQ(v_x);
	Net_WriteOrgQ(v_y);
	Net_WriteOrgQ(v_z);
};

// Positions as shorts from a fixed base, for things that stay in one area
.vector net_base; // rounded to what goes over the wire
.float net_based;
void(entity e) Net_SetBase =
{
	e.net_base = [rint(e.origin_x * 8) / 8, rint(e.origin_y * 8) / 8, rint(e.origin_z * 8) / 8];
	e.net_based = TRUE;
};
void(entity e) Net_WriteBased =
{
	WriteShort(MSG_ENTITY, rint((e.origin_x - e.net_base_x) * 8));
	WriteShort(MSG_ENTITY, rint((e.origin_y - e.net_base_y) * 8));
	WriteShort(MSG_ENTITY, rint((e.origin_z - e.net_base_z) * 8));
};
float(entity e) Net_NearBase =
{
	vector d = e.origin - e.net_base;
	if (fabs(d_x) > 4090)
		return FALSE;
	if (fabs(d_y) > 4090)
		return FALSE;
	return fabs(d_z) <= 4090;
};

void(float v) Net_WriteVelQ =
{
	WriteChar(MSG_ENTITY, bound(-127, rint(v / 8), 127));
};
#endif

#ifdef CSQC
float() Net_ReadOrgQ =
{
	float hi = readshort();
	float lo = readbyte();
	return (hi * 256 + lo) / 8;
};

float(float near) Net_ReadOrgNear =
{
	float q = rint(near * 8);
	float d = readshort() - q;
	d = d - floor((d + 32768) / 65536) * 65536;
	return (q + d) / 8;
};

vector() Net_ReadOrgQ3 =
{
	vector v;
	v_x = Net_ReadOrgQ();
	v_y = Net_ReadOrgQ();
	v_z = Net_ReadOrgQ();
	return v;
};
.vector net_base;
vector(entity e) Net_ReadBased =
{
	vector v;
	v_x = readshort();
	v_y = readshort();
	v_z = readshort();
	return e.net_base + v * 0.125;
};

float() Net_ReadVelQ =
{
	return readchar() * 8;
};
#endif

//
// Weather (2026-12-03): shared between SSQC and CSQC
//
// The server decides the weather (sv_weather.qc) and sends the target rain intensity as a global stat:
// 0 = clear, up to 1 = heavy rain. Clients ease towards it and draw / play everything locally (cl_weather.qc).
// 109 / 110 are the netcull distances, 111-113 the player physics stats.
#define STAT_WEATHER 114
// Rain helps fishing: while the target rain intensity above is non-zero, every catch roll gets this
// much more chance to land (sv_job_fishing.qc). The client shows it in the buff column (cl_social.qc).
#define FISHING_RAIN_BONUS 0.25
#define STAT_WIND 133 // target dry-wind strength 0 .. 1 (sv_weather.qc), clients ease towards it (cl_wind.qc).
                      // Independent of the rain: a windy spell can overlap a shower, and the wind strength
                      // adds to the rain and storm wind, so a windy thunderstorm sways the trees and grass most.
#define STAT_RENOWN 134 // Renown count (sv_expsys.qc): how many times the player renown'd, shown on the character screen (cl_hud.qc)
#define STAT_ONFIRE 135 // "On Fire" burn end time (sv_magic.qc): when the Fireball burn ends; the client shows the debuff icon while it is in the future (cl_social.qc). Not a protocol break — an old client ignores the extra stat, a new client on an old server reads 0.
#define STAT_HEALTHPOT 136 // health potion heal-over-time end time (sv_items.qc/sv_player.qc), buff icon (cl_social.qc)
#define STAT_MANAPOT 137 // mana potion restore-over-time end time, buff icon (cl_social.qc)
#define STAT_DEATH_GOLD 138 // gold lost on the current death (sv_player.qc), death screen (cl_hud.qc). Old client ignores it; new client on old server reads 0.
// 139 is STAT_COOKING (server/sv_defs.qc + client/cl_defs.qc; moved off 136, which collided with STAT_HEALTHPOT). Next free stat: 142
#define STAT_SHARDS 142 // potion shards found, one bit per spot (below)
#define STAT_SMITHING 141 // Blacksmithing skill (sh_smithing.qc)
// 145 - 148 are Herbalism (sh_herbs.qc)
#define STAT_POISON 140 // "Poison" end time (Poison_Apply, sv_combat.qc), debuff icon (cl_social.qc)
// Poison: a spider's bite can leave it. Weaker per tick than a burn, but it lasts. A new bite only renews it.
#define POISON_CHANCE 0.2     // per bite that gets through (blocked, parried and dodged bites never poison)
#define POISON_DURATION 10    // seconds
#define POISON_TICK 2         // seconds between ticks
#define ANTIVENOM_TIME 60       // an Anti-Venom cures it and keeps new poison away this long, seconds
#define POISON_LEVEL_MUL 0.25 // damage per tick = spider level x this: 5 at level 17, so 25 in all
#define RENOWN_MIN_LEVEL 100 // minimum level to Renown (sv_expsys.qc, cl_hud.qc)

//
// Hotbar (2026-12-04): shared between SSQC and CSQC (sv_hotbar.qc / cl_hotbar.qc)
//
// 10 quick slots, each bound to an item or a spell. The server owns the bindings (saved with the
// character) and sends the whole bar to its owner with CSQC_HOTBAR when a binding or the count of a
// bound item changes. Keys 1-9 and 0 run "hotbar 1" .. "hotbar 10", F1-F12 "hotbar 11" .. "hotbar 22".
#define CSQC_HOTBAR 29 // (28 is CSQC_LIGHTNING, sh_daynight.qc) per slot: byte type, [string name], [float count for items]
// Potion shards (server/sv_shards.qc): found = the bits of the spots a character has been to
#define SHARDS 10          // spots 0-3 hold a Vessel Shard (carry one more), 4-9 an Essence Shard (stronger)
#define SHARDS_VESSEL 4
#define POTION_CAP 2       // of each potion without any shards
#define POTION_HEALTH 0.25 // part of the maximum one restores ...
#define POTION_HEALTH_STEP 0.03 // ... and more for each Essence Shard
#define POTION_MANA 0.5
#define POTION_MANA_STEP 0.05
float(float i) Shard_Bit = { return rint(pow(2, i)); };
float(float i) Shard_IsVessel = { return i < SHARDS_VESSEL; };
float(float found, float first, float last) Shards_Count =
{
	float n = 0;
	for (float i = first; i <= last; i++)
	{
		if (found & Shard_Bit(i))
			n++;
	}
	return n;
};
float(float found) Potion_Cap = { return POTION_CAP + Shards_Count(found, 0, SHARDS_VESSEL - 1); };
float(float found) Potion_HealthPart = { return POTION_HEALTH + POTION_HEALTH_STEP * Shards_Count(found, SHARDS_VESSEL, SHARDS - 1); };
float(float found) Potion_ManaPart = { return POTION_MANA + POTION_MANA_STEP * Shards_Count(found, SHARDS_VESSEL, SHARDS - 1); };

#define HOTBAR_SLOTS 22 // saved per character as HOTBAR_1 .. HOTBAR_22 (sv_saveload.qc)
#define HOTBAR_ROW1 10 // slots 1-10: the main row, keys 1-9 and 0. 11-22: the row above it, F1-F12
#define HOTBAR_EMPTY 0
#define HOTBAR_ITEM 1 // used / equipped like the inventory "Use" button
#define HOTBAR_SPELL 2 // memorized like the magic screen "Equip" button (name without "Spell - ")
#define HOTBAR_USE_COOLDOWN 1 // seconds before the same equipment slot can be used again: pressing a
                              // weapon / armor slot twice in a row equips then unequips it, and this
                              // keeps a double-tap or key repeat from flickering it on and off
#define WEAPON_SWITCH_COOLDOWN 1 // shared server-side cooldown between main hand / off hand changes
                                 // (sv_items.qc), so fast packets cannot swap weapons faster than this

// Menus a hotbar slot can be used from: none, or the player's own screens (not NPC dialogue / shops / bank / login)
float(float menu) Hotbar_MenuAllows =
{
	return (menu == MENU_OFF || menu == MENU_CHARACTER || menu == MENU_INVENTORY || menu == MENU_MAGIC || menu == MENU_QUESTLOG || menu == MENU_SOCIAL);
};

// "Spell - Thorn" -> "Thorn" (the spell list and spell scrolls use the prefix, spell_equipped doesn't)
string(string s) Hotbar_SpellName =
{
	if (substring(s, 0, 8) == "Spell - ")
		return substring(s, 8, strlen(s) - 8);
	return s;
};

//
// Social (2026-12-04): friends list, player guilds, inspect, emotes. Shared between SSQC and CSQC
// (sv_social.qc / cl_social.qc).
//
// Friends are one-way like WoW (no request to accept) and saved in chr/<name>.fri, one name per line.
// Guilds are kept in one file for the whole server, chr/guilds.gld, shared by every map node of the cluster.
//
#define ESF_SOCIAL 16384 // player entity send flag: guild, spouse, admin flag and helmet visibility

// CGAMEPACKET events (29 is CSQC_HOTBAR)
#define CSQC_SOCIAL_FRIENDS 30 // byte count: clears the friends list, that many CSQC_SOCIAL_FRIEND packets follow
#define CSQC_SOCIAL_FRIEND 31 // string name, byte online, short level, string zone
#define CSQC_SOCIAL_GUILD 32 // string guild ("" = none), string motd, byte your rank, byte roster follows, byte count
#define CSQC_SOCIAL_GMEMBER 33 // string name, byte rank, byte online, short level, string zone
#define CSQC_SOCIAL_PRESENCE 34 // string name, byte online, short level, string zone: updates a friend / guild member
#define CSQC_SOCIAL_INVITE 35 // string guild ("" = none pending), string inviter
#define CSQC_SOCIAL_INSPECT 36 // another player's stats and gear, see Social_SendInspect (sv_social.qc)
#define CSQC_SOCIAL_MARRIAGE 42 // string spouse ("" = unmarried): your own marriage state
#define CSQC_SOCIAL_PROPOSE 43 // string proposer ("" = none pending): a marriage proposal is waiting
#define CSQC_SOCIAL_DIVORCE 44 // string requester ("" = none pending): a divorce request is waiting
#define CSQC_SOCIAL_SPAR_CHALLENGE 45 // string challenger ("" = none pending): a spar challenge is waiting
#define CSQC_SOCIAL_SPAR 46 // string opponent ("" = no spar), float start time: your spar state

#define SOCIAL_MAX_FRIENDS 50
#define GUILD_MAX_MEMBERS 100
#define GUILD_NAME_MIN 3
#define GUILD_NAME_MAX 24
#define GUILD_MOTD_MAX 100
#define GUILD_INVITE_TIME 60 // seconds a guild invitation stays open

#define MARRIAGE_PROPOSE_TIME 60 // seconds a marriage proposal stays open
#define MARRIAGE_DIVORCE_TIME 60 // seconds a divorce request stays open
#define MARRIAGE_BONUS_DIST 2000 // units: the spouse bonuses only apply this close to your spouse

// Sparring (2026-12-09): WoW-style duels. See sv_social.qc / cl_social.qc.
#define SPAR_CHALLENGE_TIME 60 // seconds a spar challenge stays open
#define SPAR_COUNTDOWN 5 // seconds between accepting a challenge and the match starting
#define SPAR_MAX_DIST 2000 // units: a spar ends in a draw if the two players drift further apart than this
#define SPAR_TIME_LIMIT 300 // seconds: a spar that runs this long from its start ends in a draw
#define MARRIAGE_DIVORCE_DAYS 7 // days since a spouse last logged in before you may divorce them alone
#define MARRIAGE_BAND "Wedding Band" // both partners must carry one to marry; sold by Keldran for 2500 gold, never consumed (sv_social.qc). A married player can't drop, sell, or deposit it — but taking it off the ring slot is allowed, since unequipping leaves it in the inventory.

#define GUILD_RANK_MEMBER 0
#define GUILD_RANK_OFFICER 1 // can invite, kick members and set the message of the day
#define GUILD_RANK_LEADER 2 // everything, one per guild

string(float r) Guild_RankName =
{
	if (r == GUILD_RANK_LEADER)
		return "Guild Master";
	if (r == GUILD_RANK_OFFICER)
		return "Officer";
	return "Member";
};

// "" when the name can be used for a guild, otherwise why not.
// Letters, digits, spaces and apostrophes; no space at either end and no double spaces.
string(string gname) Guild_NameError =
{
	float len = strlen(gname);
	float i;
	float c;
	float prev_space = FALSE;

	if (len < GUILD_NAME_MIN || len > GUILD_NAME_MAX)
		return sprintf("Guild names must be %g to %g characters long.", GUILD_NAME_MIN, GUILD_NAME_MAX);

	for (i = 0; i < len; i++)
	{
		c = str2chr(gname, i);

		if (c == 32) // space
		{
			if (i == 0 || i == len - 1 || prev_space)
				return "Guild names can't start or end with a space, or have two spaces in a row.";
			prev_space = TRUE;
			continue;
		}
		prev_space = FALSE;

		if (c >= 97 && c <= 122) // a-z
			continue;
		if (c >= 65 && c <= 90) // A-Z
			continue;
		if (c >= 48 && c <= 57) // 0-9
			continue;
		if (c == 39) // apostrophe
			continue;

		return "Guild names can only use letters, numbers, spaces and apostrophes.";
	}
	return "";
};

// Message of the day: one line, no line breaks, at most GUILD_MOTD_MAX characters
string(string mtext) Guild_CleanMotd =
{
	mtext = strreplace("\n", " ", mtext);
	mtext = strreplace("\r", " ", mtext);
	mtext = strtrim(mtext);
	if (strlen(mtext) > GUILD_MOTD_MAX)
		mtext = substring(mtext, 0, GUILD_MOTD_MAX);
	return mtext;
};

// Text emotes from the Social screen. The id is what's sent, so emote animations can be hooked to it later.
#define EMOTE_COUNT 13

string(float id) Emote_Name =
{
	switch (id)
	{
		case 0: return "Wave";
		case 1: return "Bow";
		case 2: return "Cheer";
		case 3: return "Dance";
		case 4: return "Laugh";
		case 5: return "Salute";
		case 6: return "Clap";
		case 7: return "Cry";
		case 8: return "Point";
		case 9: return "Shrug";
		case 10: return "Thank";
		case 11: return "Flex";
		case 12: return "Sit"; // ANISTATE_SIT, as at a bonfire (Sit_Think, sv_items.qc)
	}
	return "";
};

// The clips (2026-12-29, dev/tools/anim/make_emotes.py): .anistate = ANISTATE_EMOTE + id on the server and on every client. How long each one
// takes; 0 = goes on until you move
#define ANISTATE_EMOTE 40
float(float state) Is_Emote =
{
	return (state >= ANISTATE_EMOTE && state < ANISTATE_EMOTE + 12);
};
string(float id) Emote_Name;
float(float id) Emote_Time =
{
	switch (id)
	{
		case 0: return 2.6;
		case 1: return 2.9;
		case 2: return 2.7;
		case 3: return 0; // dance
		case 4: return 3.1;
		case 5: return 2.4;
		case 6: return 3;
		case 7: return 4;
		case 8: return 2.4;
		case 9: return 2.3;
		case 10: return 2.8;
		case 11: return 3.6;
	}
	return 2;
};

string(float id, string who) Emote_Text =
{
	switch (id)
	{
		case 0: return strcat(who, " waves.");
		case 1: return strcat(who, " bows gracefully.");
		case 2: return strcat(who, " cheers!");
		case 3: return strcat(who, " bursts into dance.");
		case 4: return strcat(who, " laughs.");
		case 5: return strcat(who, " salutes.");
		case 6: return strcat(who, " claps excitedly.");
		case 7: return strcat(who, " cries.");
		case 8: return strcat(who, " points ahead.");
		case 9: return strcat(who, " shrugs.");
		case 10: return strcat(who, " thanks everyone around.");
		case 11: return strcat(who, " flexes.");
		case 12: return strcat(who, " sits down.");
	}
	return "";
};

//
// Guild Bank (2026-12-06): shared between SSQC and CSQC (sv_guildbank.qc / cl_guildbank.qc)
//
// WoW style: a guild's shared vault of items and gold, opened at any banker NPC ("Guild Bank" button).
// Tabs of GBANK_SLOTS slots (the first is free, the Guild Master buys more with guild gold), a per tab
// minimum rank to withdraw, daily gold / withdrawal limits per rank, and a log of the latest transactions.
// Every member can deposit. One file per guild: chr/gbank_<guild>.gbk (see sv_guildbank.qc).
//
#define CSQC_GBANK_INFO 37 // header: guild, gold, tabs, your rank, what you may still take today, tab names / ranks, limits
#define CSQC_GBANK_TAB 38 // byte tab, byte n, n x (byte slot, string item, float count): the contents of one tab
#define CSQC_GBANK_LOG 39 // byte total, byte index, string line (total 0 = empty log). CSQC_CHAT (40) is below

#define GBANK_TABS 8 // 4 until 2026-12-27. GBANK_ALL_SLOTS (sv_guildbank.qc) goes with it, and it must stay below GBANK_VIEW_LOG
#define GBANK_SLOTS 30 // per tab, one item type per slot (stacks have no limit, like the inventory)
#define GBANK_LOG_MAX 30
#define GBANK_TABNAME_MAX 16
#define GBANK_GOLD_MAX 10000000
#define GBANK_UNLIMITED -1 // daily limit value: no limit

#define GBANK_VIEW_LOG 10 // views besides the tabs (0 .. GBANK_TABS-1)
#define GBANK_VIEW_SETTINGS 11

#define GBANK_LIMIT_GOLD 0
#define GBANK_LIMIT_ITEMS 1

// Gold from the guild bank that unlocks tab t (tab 0 is free). Every tab costs more than the one before.
float(float t) GBank_TabCost =
{
	if (t == 1)
		return 250;
	if (t == 2)
		return 1000;
	if (t == 3)
		return 2500;
	if (t == 4)
		return 5000;
	if (t == 5)
		return 10000;
	if (t == 6)
		return 20000;
	if (t == 7)
		return 40000;
	return 0;
};

// The values the Guild Master can pick from for the daily limits, as steps (last one = no limit)
#define GBANK_STEPS 9
float(float kind, float step) GBank_StepValue =
{
	if (step >= GBANK_STEPS - 1)
		return GBANK_UNLIMITED;
	if (kind == GBANK_LIMIT_GOLD)
	{
		switch (step)
		{
			case 0: return 0;
			case 1: return 10;
			case 2: return 50;
			case 3: return 100;
			case 4: return 250;
			case 5: return 500;
			case 6: return 1000;
			case 7: return 5000;
		}
		return 0;
	}
	switch (step)
	{
		case 0: return 0;
		case 1: return 1;
		case 2: return 2;
		case 3: return 3;
		case 4: return 5;
		case 5: return 10;
		case 6: return 25;
		case 7: return 50;
	}
	return 0;
};

// Step of a limit value (the nearest step at or below it)
float(float kind, float value) GBank_StepOf =
{
	float s;

	if (value < 0)
		return GBANK_STEPS - 1;
	for (s = GBANK_STEPS - 2; s > 0; s--)
	{
		if (GBank_StepValue(kind, s) <= value)
			return s;
	}
	return 0;
};

string(float value) GBank_LimitText =
{
	if (value < 0)
		return "Unlimited";
	return ftos(value);
};

// Tab names: one line, no ":" (the file and cluster events use it as a separator), at most GBANK_TABNAME_MAX
string(string tname) GBank_CleanTabName =
{
	tname = strreplace("\n", " ", tname);
	tname = strreplace("\r", " ", tname);
	tname = strreplace(":", " ", tname);
	tname = strtrim(tname);
	if (strlen(tname) > GBANK_TABNAME_MAX)
		tname = substring(tname, 0, GBANK_TABNAME_MAX);
	return tname;
};

//
// Chat (2026-12-07): WoW style chat, shared between SSQC and CSQC (sv_chat.qc / cl_chat.qc).
//
// Enter opens the chat input box at the bottom of the chat box, "/" opens it with a "/" typed. Lines go to the
// last used channel (Say, Guild, Officer, Zone, or a whisper target); /s /y /g /o /1 /w /r /e switch.
// The engine's say / say_team (messagemode, messagemode2) are retired: the server ignores them.
//
#define CSQC_CHAT 40 // byte type, string name, string text, [entity speaker for say / yell]
#define CSQC_FOODBUFF 47 // byte food type, float duration in seconds

//
// Character select (2026-12-15): account login -> character list -> enter world.
// Shared between SSQC and CSQC; payloads must match sv_saveload.qc / cl_login.qc exactly.
//
#define CSQC_CHARLIST 48 // byte count, byte max_chars, byte selected_slot (0-based, 255 = none); entries follow
#define CSQC_CHARENTRY 49 // byte slot, string name, short level, byte gender (0 = Male, 1 = Female), byte renown, string zone, float lastplayed_elapsed_sec (-1 = unknown), byte helmet_visible, 9 gear strings (main, off, armor, helmet, greaves, cape, boots, shoulders, gloves), byte skintone, byte haircolor, byte eyecolor (palette indexes, see Appearance_* below), byte hairstyle (HAIRSTYLE_* + FACE_PACK * face)
#define CSQC_AUTHRESULT 50 // byte code (0 = info, 1 = error, 2 = password changed), string message
#define CSQC_PARTY 51 // byte count, string leader; per member: string name, byte leader, byte same_map, byte in_range, short level, float hp, float maxhp, float mana, float maxmana, string zone, float map_x, float map_y (overworld position, same map only; 0,0 = other map / unknown) (count 0 = no party)
#define CSQC_PARTY_INVITE 52 // string inviter ("" = none pending): a party invitation is waiting
#define CSQC_BARBER_INFO 53 // float price in gold of changing skin / hair colour at the barber (sv_appearance.qc)
#define CSQC_PLACED 54 // string ack, short chunk, short chunks, byte count; per ent float id, byte template, coord org x/y/z, float yaw, float pitch, float roll, string keys (sv_placed.qc)
#define CSQC_AREA 55 // string ack, string files_csv, float rev, short chunk, short chunks, byte count; per ent float area_id, byte file_id, string classname, coord org x/y/z, float pitch, float yaw, float roll, byte flags (1=readonly,2=deleted), string keys (sv_areaedit.qc)
#define CSQC_PLAYTEST 56 // byte state (1=spawned, 0=ended/refused), string message, coord org x/y/z, float yaw (sv_playtest.qc). see CSQC_AURAS for the next one
#define CSQC_AURAS 58 // byte count, per aura: byte aura, float seconds left; then float Aegis of Dawn seconds left (sv_auras.qc). 57 is CSQC_DAMAGENUM (sv_defs.qc, cl_defs.qc). More: 66 (transport), 70, 75, 76 (War Games). Next free CGAMEPACKET id: 77

// Party (2026-12-15): WoW-style groups. See sv_social.qc / cl_social.qc.
#define PARTY_MAX 5 // members, leader included (Jeremy)
#define PARTY_INVITE_TIME 60 // seconds a party invitation stays open
#define PARTY_SHARE_DIST 2000 // units: XP/gold split + quest credit range (marriage bonus precedent)
#define PARTY_BONUS_PER_MEMBER 0.05 // +5% XP/gold per extra party member in range...
#define PARTY_BONUS_MAX 0.20 // ...capped at +20% (full party of 5)

//
// Cooking and food buffs (sv_job_cooking.qc, sv_items.qc, cl_cooking.qc, cl_social.qc)
// One table for server and client: recipe id == food type. Add a recipe here (and its item,
// recipe card and icon files), then a branch in CSEv_UseItem_s (sv_inventory.qc).
//
#define FOOD_NONE 0
#define FOOD_GRILLED_FISH 1
#define FOOD_FISH_STEW 2
#define FOOD_GRILLED_TROUT 3
#define FOOD_PIKE_STEW 4
#define FOOD_BASS_FEAST 5
#define FOOD_SKYHALL 6 // Aetherion (2026-12-27)
#define COOKING_RECIPES 6
#define COOKING_INGREDIENT "Small Fish"
#define COOKING_SKILL_GAIN 0.4 // per ingredient fish in the dish, until the recipe's skill cap (balance: top-end pace; a 3-bass banquet teaches 3x a grilled fish)
#define COOKING_COOLDOWN 1 // seconds between two successful cooks

#define FOOD_DURATION 300 // base seconds a food buff lasts; top dishes last longer (Food_Duration)

//
// Berserk (2027-01-01): alcohol (Rosie's bar, sv_items.qc Drink_Have). One table for server and
// client, like food above: tier 1..4 = Ale / Honey Mead / Elder Wine / Dragon Spirit.
// Hit harder (melee and ranged, not spells) and mend faster, at the cost of mana regeneration.
// Stacks with food and herbal potions; a stronger drink replaces a weaker Berserk, the same
// drink refreshes it, a weaker drink leaves a stronger Berserk running (stamina/drunk still apply).
// Magnitudes sit under the top food buff (+18%) on purpose: a cheap vendor drink is a sidegrade
// with a real mana cost, not a mandatory raid consumable on top of a feast.
//
#define BERSERK_TIERS 4
#define STAT_BERSERKTIER 149 // the Berserk at work, tier 1..4 (0 = none); 145-148 are herbalism (sh_herbs.qc)
#define STAT_BERSERKTIME 150 // when it ends (server time, like STAT_HERBTIME)

float(string itemname) Berserk_TierOf =
{
	if (itemname == "Ale") return 1;
	if (itemname == "Honey Mead") return 2;
	if (itemname == "Elder Wine") return 3;
	if (itemname == "Dragon Spirit") return 4;
	return 0;
};

string(float tier) Berserk_Name = // the drink that gave it
{
	if (tier == 1) return "Ale";
	if (tier == 2) return "Honey Mead";
	if (tier == 3) return "Elder Wine";
	if (tier == 4) return "Dragon Spirit";
	return "";
};

float(float tier) Berserk_DamagePct = // percent melee and ranged damage
{
	if (tier == 1) return 4;
	if (tier == 2) return 6;
	if (tier == 3) return 9;
	if (tier == 4) return 13;
	return 0;
};

float(float tier) Berserk_ManaRegenPct = // percent mana regeneration lost
{
	if (tier == 1) return 10;
	if (tier == 2) return 15;
	if (tier == 3) return 20;
	if (tier == 4) return 30;
	return 0;
};

float(float tier) Berserk_HealthRegenPct = // percent health regeneration gained
{
	if (tier == 1) return 15;
	if (tier == 2) return 20;
	if (tier == 3) return 25;
	if (tier == 4) return 35;
	return 0;
};

float(float tier) Berserk_Duration = // seconds
{
	if (tier == 1) return 180;
	if (tier == 2) return 210;
	if (tier == 3) return 240;
	if (tier == 4) return 300;
	return 0;
};

string(float tier) Berserk_IconKey = // gfx/icons/spell_<key>.png (dev/tools/icons/make_icons.py)
{
	if (tier == 1) return "berserk1";
	if (tier == 2) return "berserk2";
	if (tier == 3) return "berserk3";
	if (tier == 4) return "berserk4";
	return "berserk1";
};

float(float ftype) Food_Bonus = // percent melee and ranged damage
{
	if (ftype == FOOD_GRILLED_FISH)
		return 2.5;
	if (ftype == FOOD_FISH_STEW)
		return 5;
	if (ftype == FOOD_GRILLED_TROUT)
		return 7.5;
	if (ftype == FOOD_PIKE_STEW)
		return 10;
	if (ftype == FOOD_BASS_FEAST)
		return 15;
	if (ftype == FOOD_SKYHALL)
		return 18;
	return 0;
};

float(float ftype) Food_Duration = // seconds the buff lasts; top dishes last longer (Skyhall was 3 bass for 5 min)
{
	if (ftype == FOOD_GRILLED_TROUT)
		return 360;
	if (ftype == FOOD_PIKE_STEW)
		return 420;
	if (ftype == FOOD_BASS_FEAST)
		return 480;
	if (ftype == FOOD_SKYHALL)
		return 600;
	return FOOD_DURATION;
};

string(float ftype) Food_Name = // inventory item name of the cooked food
{
	if (ftype == FOOD_GRILLED_FISH)
		return "Grilled Fish";
	if (ftype == FOOD_FISH_STEW)
		return "Fish Stew";
	if (ftype == FOOD_GRILLED_TROUT)
		return "Grilled Trout";
	if (ftype == FOOD_PIKE_STEW)
		return "Mire Pike Stew";
	if (ftype == FOOD_BASS_FEAST)
		return "Sunken Bass Feast";
	if (ftype == FOOD_SKYHALL)
		return "Skyhall Banquet";
	return "";
};

string(float ftype) Food_IconKey = // gfx/icons/item_<key>.png
{
	if (ftype == FOOD_GRILLED_FISH)
		return "grilledfish";
	if (ftype == FOOD_FISH_STEW)
		return "fishstew";
	if (ftype == FOOD_GRILLED_TROUT)
		return "grilledtrout";
	if (ftype == FOOD_PIKE_STEW)
		return "pikestew";
	if (ftype == FOOD_BASS_FEAST)
		return "bassfeast";
	if (ftype == FOOD_SKYHALL)
		return "skyhallbanquet";
	return "";
};

string(float recipe) Cooking_CardName = // recipe card item that has to be carried
{
	if (recipe == FOOD_GRILLED_FISH)
		return "Recipe - Grilled Fish";
	if (recipe == FOOD_FISH_STEW)
		return "Recipe - Fish Stew";
	if (recipe == FOOD_GRILLED_TROUT)
		return "Recipe - Grilled Trout";
	if (recipe == FOOD_PIKE_STEW)
		return "Recipe - Mire Pike Stew";
	if (recipe == FOOD_BASS_FEAST)
		return "Recipe - Sunken Bass Feast";
	if (recipe == FOOD_SKYHALL)
		return "Recipe - Skyhall Banquet";
	return "";
};

string(float recipe) Cooking_CardIconKey =
{
	if (recipe == FOOD_GRILLED_FISH)
		return "recipe-grilledfish";
	if (recipe == FOOD_FISH_STEW)
		return "recipe-fishstew";
	if (recipe == FOOD_GRILLED_TROUT)
		return "recipe-grilledtrout";
	if (recipe == FOOD_PIKE_STEW)
		return "recipe-pikestew";
	if (recipe == FOOD_BASS_FEAST)
		return "recipe-bassfeast";
	if (recipe == FOOD_SKYHALL)
		return "recipe-skyhallbanquet";
	return "";
};

string(float recipe) Cooking_Ingredient =
{
	if (recipe == FOOD_GRILLED_TROUT)
		return "River Trout";
	if (recipe == FOOD_PIKE_STEW)
		return "Mire Pike";
	if (recipe == FOOD_BASS_FEAST || recipe == FOOD_SKYHALL)
		return "Sunken Bass";
	return COOKING_INGREDIENT; // Small Fish
};

float(float recipe) Cooking_FishNeeded =
{
	if (recipe == FOOD_GRILLED_FISH)
		return 1;
	if (recipe == FOOD_FISH_STEW)
		return 2;
	if (recipe == FOOD_SKYHALL)
		return 3;
	if (recipe >= FOOD_GRILLED_TROUT)
		return 1;
	return 0;
};

float(float recipe) Cooking_SkillCap = // the recipe stops raising Cooking at this value
{
	if (recipe == FOOD_GRILLED_FISH)
		return 10;
	if (recipe == FOOD_FISH_STEW)
		return 25;
	if (recipe == FOOD_GRILLED_TROUT)
		return 40;
	if (recipe == FOOD_PIKE_STEW)
		return 85; // overlaps the Bass Feast gate at 80: at 70 Cooking was a dead end (no recipe taught past it, Bass needs 80)
	if (recipe == FOOD_BASS_FEAST)
		return 110;
	if (recipe == FOOD_SKYHALL)
		return 160;
	return 0;
};

float(float recipe) Cooking_SkillRequired = // progression gate (Jeremy 2026-12-23): minimum Cooking to attempt
{
	if (recipe == FOOD_FISH_STEW)
		return 10; // exactly where Grilled Fish stops teaching: grill to 10, then stew
	if (recipe == FOOD_GRILLED_TROUT)
		return 15;
	if (recipe == FOOD_PIKE_STEW)
		return 40;
	if (recipe == FOOD_BASS_FEAST)
		return 80;
	if (recipe == FOOD_SKYHALL)
		return 110;
	return 0; // Grilled Fish: starter recipe
};

// Renamed items (2026-12-15): old save/bank names resolve to the current name on load,
// so existing inventories keep the item instead of dropping it as unknown.
string(string itemname) Item_RenamedName =
{
	if (itemname == "Hearty Stew")
		return "Fish Stew";
	if (itemname == "Recipe - Hearty Stew")
		return "Recipe - Fish Stew";
	return itemname;
};

#define CHATTYPE_SAY 1 // players within CHAT_SAY_DIST
#define CHATTYPE_YELL 2 // players within CHAT_YELL_DIST
#define CHATTYPE_EMOTE 3 // /e text: "Name text", players within CHAT_SAY_DIST
#define CHATTYPE_GUILD 4 // every online member, all map nodes
#define CHATTYPE_OFFICER 5 // online officers and the Guild Master, all map nodes
#define CHATTYPE_WHISPER 6 // to one player, any map node. Received: name = who whispered you
#define CHATTYPE_WHISPER_TO 7 // only received: your own whisper went through, name = who it went to
#define CHATTYPE_ZONE 8 // everyone on this map node (the old zone chat)
#define CHATTYPE_PARTY 9 // /p: your party, all map nodes
#define CHATTYPE_AFK 10 // only received: you whispered someone who is AFK. name = who, text = their /afk message
#define CHATTYPE_FROM_AFK 128 // added to a received type: the speaker is AFK, the line starts with <AFK> (sv_chat.qc)

#define CHAT_MAX_CHARS 255 // one chat message
#define CHAT_SAY_DIST 1250 // the old nearby chat range, chat bubbles are drawn this far too
#define CHAT_YELL_DIST 5000
#define CHAT_WHISPER_WAIT 3 // seconds to wait for another map node to answer a whisper

//
// Equipment slots (2026-12-07): shared between SSQC and CSQC
//
// Which slot an item goes in when it's used / dropped on the paper doll. The server equips with
// Player_EquipItem(item, slot) (sv_items.qc); the inventory screen uses it to light up the slot an
// item can be dragged to (cl_hud.qc). Items not listed here aren't equippable.
//
#define EQUIP_NONE -1
#define EQUIP_MAINHAND 0 // weapons, tools, arrows
#define EQUIP_ARMOR 1
#define EQUIP_OFFHAND 2 // shields, bows
#define EQUIP_HELMET 3
#define EQUIP_GREAVES 4
#define EQUIP_CAPE 5 // back (2026-12-07)
#define EQUIP_BOOTS 6 // feet (2026-12-07)
#define EQUIP_SHOULDERS 7 // shoulder pads (2026-12-07)
#define EQUIP_GLOVES 8 // hands (2026-12-07)
// Jewelry (2026-12-08). Rings are listed in Item_EquipSlot as EQUIP_RING1 only: using a ring puts it in the
// first empty ring slot (Ring 1, then Ring 2; both full = replaces Ring 1, see CSEv_UseItem_s), dragging it onto
// a ring slot puts it in that one (CSEv_User_EquipRing_sf, sv_inventory.qc).
#define EQUIP_RING1 9
#define EQUIP_RING2 10
#define EQUIP_NECKLACE 11
#define EQUIP_SLOTS 12

#define STAT_GREAVESNAME 115 // "None" when empty
// 90: a free slot among the working float clientstats (89 / 91). At 116 the value always arrived
// as 0 on the client (2026-12-07): no float clientstat above 101 has worked in this game so far.
#define STAT_GREAVESVALUE 90
// Cape (2026-12-07). Why 116 failed for greaves: float stat 116 is STAT_DAYCLOCK_T0, a globalstat
// (sh_daynight.qc; 115-118 are taken by the day clock and the storm), which overwrote it. String and
// float stats are separate tables, so STAT_GREAVESNAME at 115 was fine. 119 and 120 are used by nothing.
#define STAT_CAPEVALUE 119
#define STAT_CAPENAME 120 // "None" when empty
// Boots (2026-12-07): next free numbers after the cape, used by nothing else (115-118 are the day clock and storm globalstats)
#define STAT_BOOTSVALUE 121
#define STAT_BOOTSNAME 122 // "None" when empty
// Shoulders (2026-12-07): the next free numbers after the boots, used by nothing else
#define STAT_SHOULDERSVALUE 123
#define STAT_SHOULDERSNAME 124 // "None" when empty
// Gloves (2026-12-07): the next free numbers after the shoulders, used by nothing else
#define STAT_GLOVESVALUE 125
#define STAT_GLOVESNAME 126 // "None" when empty
// Rings and necklace (2026-12-08): the next free numbers after the gloves, used by nothing else
#define STAT_RING1VALUE 127
#define STAT_RING1NAME 128 // "None" when empty
#define STAT_RING2VALUE 129
#define STAT_RING2NAME 130 // "None" when empty
#define STAT_NECKLACEVALUE 131
#define STAT_NECKLACENAME 132 // "None" when empty

float(string itemname) Item_EquipSlot =
{
	// IMPORTANT: capital letters count
	if (itemname == "Hatchet" || itemname == "Mining Pick" || itemname == "Fishing Rod")
		return EQUIP_MAINHAND;
	if (itemname == "Broken Sword" || itemname == "Cinderfang Sword" || itemname == "Short Sword" || itemname == "Rusty Dagger" || itemname == "Wood Club" || itemname == "Iron Sword" || itemname == "Steel Sword" || itemname == "Mithril Sword" || itemname == "Sunstone Sword" || itemname == "Drowned Sword" || itemname == "Sunless Sword" || itemname == "Titan Sword" || itemname == "Aether Sword" || itemname == "Harrow Sword" || itemname == "Nightsteel Sword" || itemname == "Bloodforged Sword" || itemname == "Minute Hand" || itemname == "Iron Dagger" || itemname == "Steel Dagger" || itemname == "Mithril Dagger" || itemname == "Sunstone Dagger" || itemname == "Drowned Dagger" || itemname == "Sunless Dagger" || itemname == "Titan Dagger" || itemname == "Aether Dagger" || itemname == "Harrow Dagger" || itemname == "Nightsteel Dagger" || itemname == "Bloodforged Dagger" || itemname == "Mircalla Dagger" || itemname == "Ascendant Sword" || itemname == "Ascendant Dagger")
		return EQUIP_MAINHAND;
	if (itemname == "Harrow Maul" || itemname == "Nightsteel Maul" || itemname == "Bloodforged Maul" || itemname == "Gatekeeper Maul" || itemname == "Firebeard Maul" || itemname == "Oak Maul" || itemname == "Cracked Maul" || itemname == "Hillbreaker Maul" || itemname == "Iron Maul" || itemname == "Steel Maul" || itemname == "Mithril Maul" || itemname == "Sunstone Maul" || itemname == "Drowned Maul" || itemname == "Sunless Maul" || itemname == "Titan Maul" || itemname == "Ascendant Maul")
		return EQUIP_MAINHAND; // two-handed: Player_EquipItem empties the off hand (sv_items.qc)
	if (itemname == "Harrow Whip" || itemname == "Nightsteel Whip" || itemname == "Bloodforged Whip" || itemname == "Emberlash Whip" || itemname == "Bloodline Whip" || itemname == "Leather Whip" || itemname == "Frayed Whip" || itemname == "Iron Whip" || itemname == "Steel Whip" || itemname == "Mithril Whip" || itemname == "Sunstone Whip" || itemname == "Drowned Whip" || itemname == "Sunless Whip" || itemname == "Titan Whip" || itemname == "Ascendant Whip")
		return EQUIP_MAINHAND;
	if (itemname == "Scrap Arrow")
		return EQUIP_MAINHAND;

	if (itemname == "Plain Clothes" || itemname == "Padded Armor" || itemname == "Iron Armor" || itemname == "Steel Armor" || itemname == "Mithril Armor" || itemname == "Sunstone Armor" || itemname == "Titan Armor" || itemname == "Aether Armor" || itemname == "Harrow Armor" || itemname == "Nightsteel Armor" || itemname == "Bloodforged Armor" || itemname == "Pitborn Armor" || itemname == "Reaper Armor" || itemname == "Ascendant Armor")
		return EQUIP_ARMOR;

	if (itemname == "Broken Buckler" || itemname == "Starfall Bow" || itemname == "Flimsy Buckler" || itemname == "Short Bow" || itemname == "Iron Shield" || itemname == "Steel Shield" || itemname == "Mithril Shield" || itemname == "Sunstone Shield" || itemname == "Drowned Shield" || itemname == "Sunless Shield" || itemname == "Titan Shield" || itemname == "Aether Shield" || itemname == "Harrow Shield" || itemname == "Nightsteel Shield" || itemname == "Bloodforged Shield" || itemname == "Stakewall Shield" || itemname == "Long Bow" || itemname == "Mithril Bow" || itemname == "Sunstone Bow" || itemname == "Titan Bow" || itemname == "Aether Bow" || itemname == "Harrow Bow" || itemname == "Nightsteel Bow" || itemname == "Bloodforged Bow" || itemname == "Ascendant Shield" || itemname == "Ascendant Bow")
		return EQUIP_OFFHAND;

	if (itemname == "Bandit Hood" || itemname == "Padded Helmet" || itemname == "Iron Helmet" || itemname == "Steel Helmet" || itemname == "Mithril Helmet" || itemname == "Sunstone Helmet" || itemname == "Titan Helmet" || itemname == "Aether Helmet" || itemname == "Harrow Helmet" || itemname == "Nightsteel Helmet" || itemname == "Bloodforged Helmet" || itemname == "Pitborn Helmet" || itemname == "Reaper Helmet" || itemname == "Lexxi Crown" || itemname == "Ascendant Helmet")
		return EQUIP_HELMET;

	if (itemname == "Padded Greaves" || itemname == "Iron Greaves" || itemname == "Steel Greaves" || itemname == "Mithril Greaves" || itemname == "Sunstone Greaves" || itemname == "Titan Greaves" || itemname == "Aether Greaves" || itemname == "Harrow Greaves" || itemname == "Nightsteel Greaves" || itemname == "Bloodforged Greaves" || itemname == "Pitborn Greaves" || itemname == "Reaper Greaves" || itemname == "Ascendant Greaves")
		return EQUIP_GREAVES;

	if (itemname == "Huntsman Cape" || itemname == "Cape of the Count" || itemname == "Tattered Cape" || itemname == "Wool Cape" || itemname == "Wolf Pelt Cape" || itemname == "Spidersilk Cape" || itemname == "Drowned Cape" || itemname == "Raven Cape" || itemname == "Titanforged Cape" || itemname == "Cinderwing Cape" || itemname == "Knight Cape" || itemname == "Frostweave Cape" || itemname == "Gravelord Cape" || itemname == "Sunfire Cape" || itemname == "Ascendant Cape")
		return EQUIP_CAPE;

	if (itemname == "Padded Boots" || itemname == "Iron Boots" || itemname == "Steel Boots" || itemname == "Mithril Boots" || itemname == "Sunstone Boots" || itemname == "Titan Boots" || itemname == "Aether Boots" || itemname == "Harrow Boots" || itemname == "Nightsteel Boots" || itemname == "Bloodforged Boots" || itemname == "Pitborn Boots" || itemname == "Reaper Boots" || itemname == "Ascendant Boots")
		return EQUIP_BOOTS;

	if (itemname == "Padded Shoulders" || itemname == "Iron Shoulders" || itemname == "Steel Shoulders" || itemname == "Mithril Shoulders" || itemname == "Sunstone Shoulders" || itemname == "Titan Shoulders" || itemname == "Aether Shoulders" || itemname == "Harrow Shoulders" || itemname == "Nightsteel Shoulders" || itemname == "Bloodforged Shoulders" || itemname == "Pitborn Shoulders" || itemname == "Reaper Shoulders" || itemname == "Ascendant Shoulders")
		return EQUIP_SHOULDERS;

	if (itemname == "Padded Gloves" || itemname == "Iron Gloves" || itemname == "Steel Gloves" || itemname == "Mithril Gloves" || itemname == "Sunstone Gloves" || itemname == "Titan Gloves" || itemname == "Aether Gloves" || itemname == "Harrow Gloves" || itemname == "Nightsteel Gloves" || itemname == "Bloodforged Gloves" || itemname == "Pitborn Gloves" || itemname == "Reaper Gloves" || itemname == "Stitched Gloves" || itemname == "Ascendant Gloves")
		return EQUIP_GLOVES;

	// Rings: list them here with EQUIP_RING1 (never EQUIP_RING2).
	if (itemname == "Kindred Ring" || itemname == "Oathkeeper Ring" || itemname == "Porter Ring" || itemname == "Signet of the Count" || itemname == "Wedding Band" || itemname == "Knuckle of Grumhold" || itemname == "Copper Ring" || itemname == "Mender Ring" || itemname == "Scholar Ring" || itemname == "Fortune Ring" || itemname == "Duelist Ring" || itemname == "Marksman Ring" || itemname == "Ward Ring" || itemname == "Windrunner Ring" || itemname == "Ember Ring" || itemname == "Captain Signet" || itemname == "Tidebell Ring" || itemname == "Sunless Signet" || itemname == "Barrow Seal" || itemname == "Embergrip Ring")
		return EQUIP_RING1;

	if (itemname == "Red Thread" || itemname == "Huntsman Tally" || itemname == "Mere Glass" || itemname == "Ninth Chapter" || itemname == "Heart of the Night" || itemname == "Angler Charm" || itemname == "Star of Ysmere" || itemname == "Bone Necklace" || itemname == "Wolf Fang Necklace" || itemname == "Clarity Amulet" || itemname == "Warding Amulet" || itemname == "Warden Pendant" || itemname == "Frostheart Amulet" || itemname == "Sunfire Amulet" || itemname == "Abbot Rosary" || itemname == "Eye of Azhar" || itemname == "Krag Tooth" || itemname == "Heart of the Forge")
		return EQUIP_NECKLACE;

	return EQUIP_NONE;
};

// Jewelry effects (2026-12-26). Shared, so the server's numbers and the client's tooltips can never disagree.
// New piece: add a line to Jewel_Effect, its name to Item_EquipSlot, an itm/<key>.txt and an icon.
// Percent effects are whole percents. Spell resistance counts as that many points of the Spell Resist skill.
#define JEWEL_RESIST 1
#define JEWEL_STAMINA 2
#define JEWEL_HEALTH 3
#define JEWEL_MANA 4
#define JEWEL_MELEE 5
#define JEWEL_RANGED 6
#define JEWEL_SPELL 7
#define JEWEL_DEFENSE 8
#define JEWEL_GOLD 9
#define JEWEL_EXP 10
#define JEWEL_FISHING 11
#define JEWEL_EFFECTS 11

float(string itemname, float effect) Jewel_Effect =
{
	if (itemname == "Copper Ring")
	{
		if (effect == JEWEL_STAMINA) return 5;
		return 0;
	}
	if (itemname == "Angler Charm")
	{
		if (effect == JEWEL_FISHING) return 10;
		return 0;
	}
	if (itemname == "Bone Necklace")
	{
		if (effect == JEWEL_HEALTH) return 10;
		return 0;
	}
	if (itemname == "Mender Ring")
	{
		if (effect == JEWEL_HEALTH) return 15;
		return 0;
	}
	if (itemname == "Wolf Fang Necklace")
	{
		if (effect == JEWEL_STAMINA) return 10;
		return 0;
	}
	if (itemname == "Scholar Ring")
	{
		if (effect == JEWEL_EXP) return 5;
		return 0;
	}
	if (itemname == "Clarity Amulet")
	{
		if (effect == JEWEL_MANA) return 15;
		return 0;
	}
	if (itemname == "Fortune Ring")
	{
		if (effect == JEWEL_GOLD) return 8;
		return 0;
	}
	if (itemname == "Duelist Ring")
	{
		if (effect == JEWEL_MELEE) return 4;
		return 0;
	}
	if (itemname == "Marksman Ring")
	{
		if (effect == JEWEL_RANGED) return 5;
		return 0;
	}
	if (itemname == "Ward Ring")
	{
		if (effect == JEWEL_RESIST) return 25;
		return 0;
	}
	if (itemname == "Warding Amulet")
	{
		if (effect == JEWEL_RESIST) return 50;
		return 0;
	}
	if (itemname == "Windrunner Ring")
	{
		if (effect == JEWEL_STAMINA) return 10;
		return 0;
	}
	if (itemname == "Ember Ring")
	{
		if (effect == JEWEL_SPELL) return 6;
		return 0;
	}
	if (itemname == "Warden Pendant")
	{
		if (effect == JEWEL_DEFENSE) return 4;
		if (effect == JEWEL_HEALTH) return 20;
		return 0;
	}
	if (itemname == "Frostheart Amulet")
	{
		if (effect == JEWEL_RESIST) return 35;
		if (effect == JEWEL_MANA) return 15;
		return 0;
	}
	if (itemname == "Sunfire Amulet")
	{
		if (effect == JEWEL_SPELL) return 10;
		return 0;
	}
	if (itemname == "Tidebell Ring")
	{
		if (effect == JEWEL_MELEE) return 5;
		if (effect == JEWEL_HEALTH) return 15;
		return 0;
	}
	if (itemname == "Abbot Rosary")
	{
		if (effect == JEWEL_SPELL) return 7;
		if (effect == JEWEL_MANA) return 20;
		return 0;
	}
	if (itemname == "Sunless Signet")
	{
		if (effect == JEWEL_MELEE) return 8;
		if (effect == JEWEL_STAMINA) return 10;
		return 0;
	}
	if (itemname == "Eye of Azhar")
	{
		if (effect == JEWEL_SPELL) return 9;
		if (effect == JEWEL_DEFENSE) return 4;
		return 0;
	}
	if (itemname == "Barrow Seal")
	{
		if (effect == JEWEL_RANGED) return 9;
		if (effect == JEWEL_HEALTH) return 20;
		return 0;
	}
	if (itemname == "Embergrip Ring")
	{
		if (effect == JEWEL_MELEE) return 9;
		if (effect == JEWEL_HEALTH) return 20;
		return 0;
	}
	if (itemname == "Knuckle of Grumhold") // the three giants (sv_giants.qc)
	{
		if (effect == JEWEL_DEFENSE) return 8;
		if (effect == JEWEL_STAMINA) return 30;
		return 0;
	}
	if (itemname == "Red Thread") // the Duskmarch and Castle Dracula
	{
		if (effect == JEWEL_HEALTH) return 12;
		return 0;
	}
	if (itemname == "Kindred Ring")
	{
		if (effect == JEWEL_MELEE) return 7;
		if (effect == JEWEL_HEALTH) return 15;
		return 0;
	}
	if (itemname == "Huntsman Tally")
	{
		if (effect == JEWEL_RANGED) return 10;
		if (effect == JEWEL_STAMINA) return 15;
		return 0;
	}
	if (itemname == "Mere Glass")
	{
		if (effect == JEWEL_SPELL) return 12;
		if (effect == JEWEL_MANA) return 25;
		return 0;
	}
	if (itemname == "Oathkeeper Ring")
	{
		if (effect == JEWEL_DEFENSE) return 7;
		if (effect == JEWEL_HEALTH) return 25;
		return 0;
	}
	if (itemname == "Porter Ring")
	{
		if (effect == JEWEL_GOLD) return 12;
		if (effect == JEWEL_MELEE) return 8;
		return 0;
	}
	if (itemname == "Ninth Chapter")
	{
		if (effect == JEWEL_SPELL) return 13;
		if (effect == JEWEL_EXP) return 5;
		return 0;
	}
	if (itemname == "Signet of the Count")
	{
		if (effect == JEWEL_MELEE) return 12;
		if (effect == JEWEL_HEALTH) return 30;
		return 0;
	}
	if (itemname == "Heart of the Night")
	{
		if (effect == JEWEL_DEFENSE) return 9;
		if (effect == JEWEL_STAMINA) return 25;
		return 0;
	}
	if (itemname == "Star of Ysmere")
	{
		if (effect == JEWEL_SPELL) return 14;
		if (effect == JEWEL_MANA) return 40;
		return 0;
	}
	if (itemname == "Krag Tooth")
	{
		if (effect == JEWEL_RANGED) return 9;
		if (effect == JEWEL_DEFENSE) return 4;
		return 0;
	}
	if (itemname == "Heart of the Forge")
	{
		if (effect == JEWEL_MELEE) return 9;
		if (effect == JEWEL_DEFENSE) return 5;
		return 0;
	}
	if (itemname == "Captain Signet")
	{
		if (effect == JEWEL_MELEE) return 6;
		if (effect == JEWEL_STAMINA) return 5;
		return 0;
	}
	return 0;
};

// All three slots together. The same ring in both slots only counts once.
float(string ring1, string ring2, string necklace, float effect) Jewel_Total =
{
	float total = Jewel_Effect(necklace, effect) + Jewel_Effect(ring1, effect);
	if (ring2 != ring1)
		total += Jewel_Effect(ring2, effect);
	return total;
};

// Gear score (cl_hud.qc GearScore_Calc) of a ring's or necklace's effects, for its armor see the caller. One point is worth about
// one armor or one damage a second, like the rest of the score. Fighting effects count most, conveniences least.
float(float effect) Jewel_ScoreWeight =
{
	if (effect == JEWEL_DEFENSE) return 1.5;
	if (effect == JEWEL_MELEE || effect == JEWEL_RANGED || effect == JEWEL_SPELL) return 1;
	if (effect == JEWEL_STAMINA || effect == JEWEL_HEALTH || effect == JEWEL_MANA) return 0.2;
	if (effect == JEWEL_GOLD || effect == JEWEL_EXP) return 0.25;
	return 0.1; // spell resistance (in skill points), catch chance
};

float(string itemname) Jewel_Score =
{
	float score = 0;
	float i;

	for (i = 1; i <= JEWEL_EFFECTS; i++)
		score += Jewel_Effect(itemname, i) * Jewel_ScoreWeight(i);
	return score;
};

// All three slots, same rule as Jewel_Total: the same ring twice counts once
float(string ring1, string ring2, string necklace) Jewel_TotalScore =
{
	float score = Jewel_Score(necklace) + Jewel_Score(ring1);
	if (ring2 != ring1)
		score += Jewel_Score(ring2);
	return score;
};

string(float effect) Jewel_EffectName =
{
	if (effect == JEWEL_RESIST) return " Spell Resistance";
	if (effect == JEWEL_STAMINA) return "% Stamina Regeneration";
	if (effect == JEWEL_HEALTH) return "% Health Regeneration";
	if (effect == JEWEL_MANA) return "% Mana Regeneration";
	if (effect == JEWEL_MELEE) return "% Melee Damage";
	if (effect == JEWEL_RANGED) return "% Bow Damage";
	if (effect == JEWEL_SPELL) return "% Spell Damage";
	if (effect == JEWEL_DEFENSE) return "% Less Damage Taken";
	if (effect == JEWEL_GOLD) return "% Gold from Monsters";
	if (effect == JEWEL_EXP) return "% Experience from Monsters";
	if (effect == JEWEL_FISHING) return "% Catch Chance";
	return "";
};

// Helmet model per item name (2026-12-24 helmets for every armor tier): "" = no model.
// Shared so cl_player and the paper doll can never disagree. Bandit Hood is the cloth one.
string(string itemname) Helmet_ModelPath =
{
	if (itemname == "Bandit Hood") return "models/helmet0.glb";
	if (itemname == "Padded Helmet") return "models/helmet_padded.glb";
	if (itemname == "Iron Helmet") return "models/helmet_iron.glb";
	if (itemname == "Steel Helmet") return "models/helmet_steel.glb";
	if (itemname == "Mithril Helmet") return "models/helmet_mithril.glb";
	if (itemname == "Sunstone Helmet") return "models/helmet_sunstone.glb";
	if (itemname == "Titan Helmet") return "models/helmet_titan.glb";
	if (itemname == "Aether Helmet") return "models/helmet_aether.glb";
	if (itemname == "Harrow Helmet") return "models/helmet_nightsteel.glb"; // recoloured Nightsteel (Gear_Tint), level 70
	if (itemname == "Nightsteel Helmet") return "models/helmet_nightsteel.glb"; // the Duskmarch (dev/tools/tiers/make_dusk_gear.py)
	if (itemname == "Bloodforged Helmet") return "models/helmet_bloodforged.glb";
	if (itemname == "Pitborn Helmet") return "models/helmet_pitborn.glb"; // War Games
	if (itemname == "Reaper Helmet") return "models/helmet_reaper.glb";
	if (itemname == "Ascendant Helmet") return "models/helmet_reaper.glb"; // recoloured Reaper until Claude replaces the set
	if (itemname == "Lexxi Crown") return "models/helmet_ilona.glb";
	return "";
};

//
// Shop screen prices (2026-12-07): sent with the inventory while MENU_BUYSELL is open, see Shop_SendPrices (sv_inventory.qc).
// byte n, n x (string item, float price to buy one), byte n, n x (string item, float sell price each, -1 = unknown)
//
#define CSQC_SHOP_PRICES 41
#define NET_MESSAGE_MAX 1000 // most bytes to put in one reliable message (the engine drops the client at about 1200). Longer lists go in several

// ---- APPEARANCE PALETTE BEGIN (generated by dev/tools/appearance/make_palette_qc.py, do not edit by hand) ----
#define APPEARANCE_SKINS 12	// index 0 = natural (the painted texture), then the colours below
#define APPEARANCE_HAIRS 16
#define APPEARANCE_EYES 12

string(float i) Appearance_SkinName =
{
	if (i < 0.5)
		return "Natural";
	if (i < 1.5)
		return "Porcelain";
	if (i < 2.5)
		return "Fair";
	if (i < 3.5)
		return "Light";
	if (i < 4.5)
		return "Golden";
	if (i < 5.5)
		return "Tan";
	if (i < 6.5)
		return "Olive";
	if (i < 7.5)
		return "Bronze";
	if (i < 8.5)
		return "Copper";
	if (i < 9.5)
		return "Brown";
	if (i < 10.5)
		return "Dark";
	if (i < 11.5)
		return "Ebony";
	return "Ebony";
};

vector(float i, float female) Appearance_SkinRGB =
{
	if (i < 0.5)
	{
		if (female)
			return '0.640 0.490 0.400';
		return '0.771 0.537 0.443';
	}
	if (i < 1.5)
		return '0.930 0.800 0.720';	// Porcelain
	if (i < 2.5)
		return '0.880 0.700 0.600';	// Fair
	if (i < 3.5)
		return '0.820 0.630 0.510';	// Light
	if (i < 4.5)
		return '0.790 0.580 0.400';	// Golden
	if (i < 5.5)
		return '0.700 0.490 0.350';	// Tan
	if (i < 6.5)
		return '0.620 0.470 0.310';	// Olive
	if (i < 7.5)
		return '0.570 0.380 0.260';	// Bronze
	if (i < 8.5)
		return '0.500 0.320 0.220';	// Copper
	if (i < 9.5)
		return '0.400 0.260 0.180';	// Brown
	if (i < 10.5)
		return '0.300 0.190 0.140';	// Dark
	if (i < 11.5)
		return '0.220 0.140 0.110';	// Ebony
	return '0.220 0.140 0.110';
};

string(float i) Appearance_HairName =
{
	if (i < 0.5)
		return "Natural";
	if (i < 1.5)
		return "Black";
	if (i < 2.5)
		return "Dark Brown";
	if (i < 3.5)
		return "Brown";
	if (i < 4.5)
		return "Chestnut";
	if (i < 5.5)
		return "Auburn";
	if (i < 6.5)
		return "Ginger";
	if (i < 7.5)
		return "Strawberry";
	if (i < 8.5)
		return "Golden Brown";
	if (i < 9.5)
		return "Dark Blond";
	if (i < 10.5)
		return "Blond";
	if (i < 11.5)
		return "Platinum";
	if (i < 12.5)
		return "Grey";
	if (i < 13.5)
		return "White";
	if (i < 14.5)
		return "Midnight Blue";
	if (i < 15.5)
		return "Crimson";
	return "Crimson";
};

vector(float i, float female) Appearance_HairRGB =
{
	if (i < 0.5)
	{
		if (female)
			return '0.614 0.508 0.386';
		return '0.059 0.045 0.039';
	}
	if (i < 1.5)
		return '0.050 0.045 0.045';	// Black
	if (i < 2.5)
		return '0.160 0.100 0.070';	// Dark Brown
	if (i < 3.5)
		return '0.280 0.170 0.100';	// Brown
	if (i < 4.5)
		return '0.380 0.210 0.110';	// Chestnut
	if (i < 5.5)
		return '0.450 0.180 0.100';	// Auburn
	if (i < 6.5)
		return '0.620 0.270 0.100';	// Ginger
	if (i < 7.5)
		return '0.720 0.400 0.240';	// Strawberry
	if (i < 8.5)
		return '0.500 0.360 0.180';	// Golden Brown
	if (i < 9.5)
		return '0.600 0.460 0.240';	// Dark Blond
	if (i < 10.5)
		return '0.800 0.670 0.380';	// Blond
	if (i < 11.5)
		return '0.920 0.870 0.740';	// Platinum
	if (i < 12.5)
		return '0.550 0.550 0.560';	// Grey
	if (i < 13.5)
		return '0.900 0.900 0.920';	// White
	if (i < 14.5)
		return '0.120 0.170 0.380';	// Midnight Blue
	if (i < 15.5)
		return '0.550 0.080 0.100';	// Crimson
	return '0.550 0.080 0.100';
};

string(float i) Appearance_EyeName =
{
	if (i < 0.5)
		return "Natural";
	if (i < 1.5)
		return "Dark Brown";
	if (i < 2.5)
		return "Brown";
	if (i < 3.5)
		return "Amber";
	if (i < 4.5)
		return "Hazel";
	if (i < 5.5)
		return "Green";
	if (i < 6.5)
		return "Emerald";
	if (i < 7.5)
		return "Teal";
	if (i < 8.5)
		return "Blue";
	if (i < 9.5)
		return "Ice Blue";
	if (i < 10.5)
		return "Grey";
	if (i < 11.5)
		return "Violet";
	return "Violet";
};

vector(float i, float female) Appearance_EyeRGB =
{
	if (i < 0.5)
	{
		if (female)
			return '0.365 0.385 0.335';
		return '0.420 0.470 0.485';
	}
	if (i < 1.5)
		return '0.160 0.100 0.070';	// Dark Brown
	if (i < 2.5)
		return '0.320 0.200 0.120';	// Brown
	if (i < 3.5)
		return '0.560 0.370 0.160';	// Amber
	if (i < 4.5)
		return '0.420 0.360 0.200';	// Hazel
	if (i < 5.5)
		return '0.300 0.430 0.260';	// Green
	if (i < 6.5)
		return '0.170 0.480 0.330';	// Emerald
	if (i < 7.5)
		return '0.200 0.460 0.480';	// Teal
	if (i < 8.5)
		return '0.220 0.360 0.580';	// Blue
	if (i < 9.5)
		return '0.500 0.660 0.760';	// Ice Blue
	if (i < 10.5)
		return '0.470 0.500 0.530';	// Grey
	if (i < 11.5)
		return '0.430 0.310 0.570';	// Violet
	return '0.430 0.310 0.570';
};

// What the shader reads from .glowmod (glsl/tremor_body.glsl): x = skin index + 1, y = hair index + 1, z = eye index + 1. A glowmod of 1 1 1 is the natural look.
vector(float skin, float hair, float eyes) Appearance_Glowmod =
{
	return [skin + 1, hair + 1, eyes + 1];
};

// Whole numbers inside the palette only (the server checks every value a client sends)
float(float skin, float hair, float eyes) Appearance_Valid =
{
	if (skin != floor(skin) || hair != floor(hair) || eyes != floor(eyes))
		return FALSE;
	if (skin < 0 || skin >= APPEARANCE_SKINS)
		return FALSE;
	if (hair < 0 || hair >= APPEARANCE_HAIRS)
		return FALSE;
	if (eyes < 0 || eyes >= APPEARANCE_EYES)
		return FALSE;
	return TRUE;
};
// ---- APPEARANCE PALETTE END ----

// Regeneration while in combat, as a part of the normal speed (sv_player.qc). Mana ran at full speed until 2026-12-27.
#define REGEN_PART 0.01 // health and mana regeneration: this part of the maximum per tick, at least 1
#define COMBAT_HEALTH_REGEN 0.5
#define COMBAT_MANA_REGEN 0.5

// ---- Hair styles (2026-12-27): the player bodies are bald, the hair is a model of its own (dev/tools/hair) ----
// Saved as HAIR_STYLE. Only add at the end, or saved characters get another style. New style: its name and file here, the
// model from dev/tools/hair/hair.py, a block in scripts/tremor_hair.shader (written by that tool too).
#define HAIRSTYLE_BALD 0
#define HAIRSTYLE_CLASSIC 1	// the hair the bodies had before: short crop (male), pinned up (female)
#define HAIRSTYLE_BUZZ 2
#define HAIRSTYLE_MOHAWK 10
#define APPEARANCE_STYLES 12

string(float i, float female) Appearance_StyleName =
{
	if (i == HAIRSTYLE_BALD) return "Bald";
	if (i == HAIRSTYLE_CLASSIC) return female ? "Pinned Up" : "Short Crop";
	if (i == HAIRSTYLE_BUZZ) return "Buzz Cut";
	if (i == 3) return "Slicked Back";
	if (i == 4) return "Tousled";
	if (i == 5) return "Bob";
	if (i == 6) return "Long";
	if (i == 7) return "Ponytail";
	if (i == 8) return "Top Knot";
	if (i == 9) return "Braid";
	if (i == HAIRSTYLE_MOHAWK) return "Mohawk";
	return "Pigtails";
};

// models/hair_<this>_<m|f>.glb
string(float i) Appearance_StyleFile =
{
	if (i == HAIRSTYLE_CLASSIC) return "classic";
	if (i == HAIRSTYLE_BUZZ) return "buzz";
	if (i == 3) return "slick";
	if (i == 4) return "tousled";
	if (i == 5) return "bob";
	if (i == 6) return "long";
	if (i == 7) return "ponytail";
	if (i == 8) return "topknot";
	if (i == 9) return "braid";
	if (i == HAIRSTYLE_MOHAWK) return "mohawk";
	return "pigtails";
};

// styles with a second model for under a helmet: only what hangs out below the rim (models/hair_<style>_<m|f>_h.glb)
float(float i) Appearance_StyleHangs =
{
	return (i == 5 || i == 6 || i == 7 || i == 9 || i == 11);
};

// What a new character starts with: men bald, women with the hair their model always had
float(float female) Appearance_DefaultStyle =
{
	return female ? HAIRSTYLE_CLASSIC : HAIRSTYLE_BALD;
};

// ---- Beards and make-up (2027-01-02): a beard for him, make-up for her, a model over the face (dev/tools/hair/face.py) ----
// Rides along in the hair style's number everywhere (.hairstyle, HAIR_STYLE in the .chr, the packets): style + FACE_PACK * face. So there can be
// no more than FACE_PACK hair styles, and 11 faces besides the bare one (a byte). Only add at the end. On the create screen it rides in the eye
// colour instead (+ FACE_CREATE * face), there is no room beside the starting weapon.
#define FACE_PACK 20
#define FACE_CREATE 100
#define APPEARANCE_FACES 8

float(float i) Appearance_Face = { return floor(i / FACE_PACK); };
float(float i) Appearance_Hair = { return i - floor(i / FACE_PACK) * FACE_PACK; };

string(float f, float female) Appearance_FaceName =
{
	if (f == 1) return female ? "Rose" : "Stubble";
	if (f == 2) return female ? "Crimson Lips" : "Moustache";
	if (f == 3) return female ? "Kohl" : "Goatee";
	if (f == 4) return female ? "Smoke" : "Mutton Chops";
	if (f == 5) return female ? "Gilded" : "Full Beard";
	if (f == 6) return female ? "Woad" : "Long Beard";
	if (f == 7) return female ? "War Paint" : "Braided Beard";
	return female ? "No Make-up" : "Clean-shaven";
};

// models/face_<this>_<m|f>.glb
string(float f, float female) Appearance_FaceFile =
{
	if (f == 1) return female ? "rose" : "stubble";
	if (f == 2) return female ? "crimson" : "moustache";
	if (f == 3) return female ? "kohl" : "goatee";
	if (f == 4) return female ? "smoke" : "chops";
	if (f == 5) return female ? "gilded" : "full";
	if (f == 6) return female ? "woad" : "long";
	return female ? "warpaint" : "braided";
};

// i: hair style with the face in it
float(float i) Appearance_StyleValid =
{
	if (i != floor(i) || i < 0)
		return FALSE;
	return (Appearance_Hair(i) < APPEARANCE_STYLES && Appearance_Face(i) < APPEARANCE_FACES);
};

// The model over the face, "" = none. Under a helmet a beard is short: nothing comes through the metal
string(float i, float female, string helmet) Appearance_FaceModel =
{
	float f = Appearance_Face(i);

	if (f <= 0 || f >= APPEARANCE_FACES)
		return "";
	if (!female && f > 2)
		if (Helmet_ModelPath(helmet) != "")
			f = 1;
	return strcat("models/face_", Appearance_FaceFile(f, female), female ? "_f.glb" : "_m.glb");
};

// The hair model for a body, "" = none. helmet = the helmet that is drawn on it, "" or "None" if none is.
string(float i, float female, string helmet) Appearance_HairModel =
{
	string sfx = female ? "_f" : "_m";

	i = Appearance_Hair(i); // without the beard or make-up
	if (i <= HAIRSTYLE_BALD || i >= APPEARANCE_STYLES)
		return "";
	if (i != HAIRSTYLE_CLASSIC) // the helmets were made round the classic hair: it stays on under them
	{
		if (Helmet_ModelPath(helmet) != "")
		{
			if (i == HAIRSTYLE_MOHAWK)
				return "";
			if (Appearance_StyleHangs(i) && helmet != "Bandit Hood")
				return strcat("models/hair_", Appearance_StyleFile(i), sfx, "_h.glb");
			i = HAIRSTYLE_BUZZ; // close to the head, so nothing comes through the helmet
		}
	}
	return strcat("models/hair_", Appearance_StyleFile(i), sfx, ".glb");
};
