//
//	Main.qc - mostly functions that will be called from the engine and are expected to exist
//

float multilogin;
float exp_multiplier;
float gold_multiplier;

#pragma target fte // TremorRPG FTE only
#pragma warning disable F302 // disable potentially uninitialised variable
#pragma warning disable Q201 // disable suggest parenthesis for assignment used as truth value

void() main = {};
void() SpectatorConnect = {sprint(self, PRINT_HIGH, "Spectator mode is not supported\n");dropclient(self);}; // Tremor: No spectators allowed
void() info_null ={};

void() spawn_daynight;
void() spawn_cleanup;
void() Quest_LoadAll;
void() Weather_Init; // sv_weather.qc
void() Editor_ListPump; // sv_areaedit.qc: paced CSQC_AREA / CSQC_PLACED list sender

// developer > 0 implies sv_cheats 1 (local editing only; the live server
// never runs developer). Engine sv_cheats is CVAR_MAPLATCH (sv_ccmds.c):
// QC cvar_set only latches it, the effective value (and sv_allow_cheats /
// *cheats serverinfo) applies at the start of the NEXT map, so one map
// restart is required the first time. After that it stays 1 for the life
// of the process. Deliberately never unset when developer goes back to 0
// (playtest toggling would latch cheats off under the editor); it is the
// operator's own process. Checked in worldspawn and per frame so turning
// developer on mid-map (editor alias on a listen server) also latches it.
float cheats_latched_by_developer;
float developer_told; // what serverinfo tremor_dev says
void() Developer_ForceCheats =
{
	if (developer_cached <= 0)
		return;
	if (cvar("sv_cheats") > 0)
		return;
	if (cheats_latched_by_developer)
		return;
	cheats_latched_by_developer = 1;
	cvar_set("sv_cheats", "1");
	print("developer > 0: sv_cheats 1 latched - restart the map once for cheats to take effect\n");
};

//called for each frame that QC runs
void() StartFrame =
{
	developer_cached = cvar("developer"); // once per frame, not once per player per think (sv_player.qc)
	if ((developer_cached > 0) != developer_told)
	{
		developer_told = developer_cached > 0;
		forceinfokey(world, "tremor_dev", developer_told ? "1" : ""); // clients: the editor view may open (Dev_Mode, cl_customdefs.qc)
	}
	Developer_ForceCheats();
	PM_UpdateVars(); // player physics settings (sh_physics.qc)
	Net_UpdateCullVars(); // entity network culling distances (sv_customdefs.qc)
	Creature_UpdateVars(); // leash floor, undead by day (sv_customdefs.qc)
	WG_Frame(); // War Games (sv_wargames.qc)
	SpinDown_Frame(); // slow the tick rate while nobody is connected (sv_spindown.qc)
	Editor_ListPump(); // at most one reliable editor-list chunk per client per frame
};

// Send SSQC values to CSQC. STAT_GUID / STAT_LEVITATE are no longer registered: no client code read
// them (levitate_finished rides the player entity's ESF_MISC instead). The defines stay so the ids aren't reused.
void() SSQC_SendValuesToCSQC =
{
	clientstat(STAT_LOGGEDIN, EV_FLOAT, loggedin);
	// STAT_PLAYER_X/Y/Z are no longer sent: they changed every frame while moving.
	// The client draws its coordinates from the predicted origin instead (cl_compass.qc).
	clientstat(STAT_MENU, EV_FLOAT, menu);
	clientstat(STAT_ZONENAME, EV_STRING, zonename);
	clientstat(STAT_ZONENAME_TIME, EV_FLOAT, zonename_finished);
	clientstat(STAT_PVP, EV_FLOAT, pvp);
	clientstat(STAT_HEALTH, EV_FLOAT, health_stat);
	clientstat(STAT_MAXHEALTH, EV_FLOAT, max_health);
	clientstat(STAT_MANA, EV_FLOAT, mana_stat);
	clientstat(STAT_MAXMANA, EV_FLOAT, max_mana);
	clientstat(STAT_STAMINA, EV_FLOAT, stamina_stat); // rint mirror (sv_defs.qc), refreshed in PlayerPostThink
	clientstat(STAT_MAINHAND, EV_STRING, main_hand);
	clientstat(STAT_OFFHAND, EV_STRING, off_hand);
	clientstat(STAT_LEVEL, EV_FLOAT, level);
	clientstat(STAT_EXP, EV_FLOAT, exp);
	clientstat(STAT_EXPNEEDED, EV_FLOAT, exp_next);
	clientstat(STAT_EXPOLDNEEDED, EV_FLOAT, exp_oldnext);
	clientstat(STAT_GOLD, EV_FLOAT, gold);
	clientstat(STAT_GENDER, EV_STRING, gender);
	clientstat(STAT_SKILLPOINTS, EV_FLOAT, skillpoints);
	clientstat(STAT_RENOWN, EV_FLOAT, renown); // Renown count (sv_expsys.qc), shown on the character screen
	clientstat(STAT_ATTACKMIN, EV_FLOAT, attack_power_min);
	clientstat(STAT_ATTACKMAX, EV_FLOAT, attack_power_max);
	clientstat(STAT_ATTACKSPEED, EV_FLOAT, attack_speed);
	clientstat(STAT_ATTACKTYPE, EV_FLOAT, attack_type);
	clientstat(STAT_ARMORNAME, EV_STRING, armorname);
	clientstat(STAT_ARMORVALUE, EV_FLOAT, armorvalue);
	clientstat(STAT_INCOMBAT, EV_FLOAT, incombat);
	clientstat(STAT_BLOCKVALUE, EV_FLOAT, blockvalue);
	clientstat(STAT_SKILL_UNARMED, EV_FLOAT, skill_unarmed);
	clientstat(STAT_SKILL_SLASH, EV_FLOAT, skill_slash);
	clientstat(STAT_SKILL_PIERCE, EV_FLOAT, skill_pierce);
	clientstat(STAT_SKILL_BASH, EV_FLOAT, skill_bash);
	clientstat(STAT_SKILL_STEALTH, EV_FLOAT, skill_stealth);
	clientstat(STAT_SKILL_OFFENSIVEMAGIC, EV_FLOAT, skill_offensivemagic);
	clientstat(STAT_SKILL_DEFENSIVEMAGIC, EV_FLOAT, skill_defensivemagic);
	clientstat(STAT_SKILL_NEUTRALMAGIC, EV_FLOAT, skill_neutralmagic);
	clientstat(STAT_SKILL_ENDURANCE, EV_FLOAT, skill_endurance);
	clientstat(STAT_SKILL_SPELLRESIST, EV_FLOAT, skill_spellresist);
	clientstat(STAT_SKILL_BACKSTAB, EV_FLOAT, skill_backstab);
	clientstat(STAT_SKILL_ARCHERY, EV_FLOAT, skill_archery);
	clientstat(STAT_SKILL_HEALTHREGEN, EV_FLOAT, skill_healthregen);
	clientstat(STAT_SKILL_MANAREGEN, EV_FLOAT, skill_manaregen);
	clientstat(STAT_SKILL_HAGGLE, EV_FLOAT, skill_haggle);
	clientstat(STAT_SKILL_CLIMB, EV_FLOAT, skill_climb);
	clientstat(STAT_SKILL_SWIM, EV_FLOAT, skill_swim);
	clientstat(STAT_SKILL_ACROBATIC, EV_FLOAT, skill_acrobatic);
	clientstat(STAT_REAPERMARK, EV_FLOAT, reaper_marks);
	clientstat(STAT_LOCKVIEW, EV_FLOAT, lockview_finished);
	clientstat(STAT_SPELLEQUIPPED, EV_STRING, spell_equipped);
	clientstat(STAT_VENDOR, EV_FLOAT, npc_vendor);
	clientstat(STAT_SPELLMIN, EV_FLOAT, spell_power_min);
	clientstat(STAT_SPELLMAX, EV_FLOAT, spell_power_max);
	clientstat(STAT_BONFIRE, EV_FLOAT, bonfire);
	clientstat(STAT_CASTING, EV_FLOAT, cast_finished);
	clientstat(STAT_ATTACKSTAM, EV_FLOAT, attack_stamina);
	clientstat(STAT_PROJ_MIN, EV_FLOAT, projectile_power_min);
	clientstat(STAT_PROJ_MAX, EV_FLOAT, projectile_power_max);
	clientstat(STAT_GOLD_BANK, EV_FLOAT, gold_bank);
	clientstat(STAT_POISON, EV_FLOAT, poison_finished); // spider poison end time (sv_combat.qc), debuff icon (cl_social.qc)
	clientstat(STAT_ONFIRE, EV_FLOAT, onfire_finished); // "On Fire" burn end time (sv_magic.qc), debuff icon (cl_social.qc)
	clientstat(STAT_HEALTHPOT, EV_FLOAT, healthpot_buff_finished); // health potion HoT end, buff icon (cl_social.qc)
	clientstat(STAT_MANAPOT, EV_FLOAT, manapot_buff_finished); // mana potion HoT end, buff icon (cl_social.qc)
	clientstat(STAT_DEATH_GOLD, EV_FLOAT, death_gold_lost); // gold lost on death, death screen (cl_hud.qc)

	clientstat(STAT_HELMETNAME, EV_STRING, helmetname);
	clientstat(STAT_HELMETVALUE, EV_FLOAT, helmetvalue);
	clientstat(STAT_GREAVESNAME, EV_STRING, greavesname);
	clientstat(STAT_GREAVESVALUE, EV_FLOAT, greavesvalue);
	clientstat(STAT_CAPENAME, EV_STRING, capename);
	clientstat(STAT_CAPEVALUE, EV_FLOAT, capevalue);
	clientstat(STAT_BOOTSNAME, EV_STRING, bootsname);
	clientstat(STAT_BOOTSVALUE, EV_FLOAT, bootsvalue);
	clientstat(STAT_SHOULDERSNAME, EV_STRING, shouldersname);
	clientstat(STAT_SHOULDERSVALUE, EV_FLOAT, shouldersvalue);
	clientstat(STAT_GLOVESNAME, EV_STRING, glovesname);
	clientstat(STAT_GLOVESVALUE, EV_FLOAT, glovesvalue);
	clientstat(STAT_RING1NAME, EV_STRING, ring1name); // rings and necklace (2026-12-08)
	clientstat(STAT_RING1VALUE, EV_FLOAT, ring1value);
	clientstat(STAT_RING2NAME, EV_STRING, ring2name);
	clientstat(STAT_RING2VALUE, EV_FLOAT, ring2value);
	clientstat(STAT_NECKLACENAME, EV_STRING, necklacename);
	clientstat(STAT_NECKLACEVALUE, EV_FLOAT, necklacevalue);

	clientstat(STAT_MUSIC, EV_FLOAT, music);

	// Job Skills
	clientstat(STAT_MINING, EV_FLOAT, skill_mining);
	clientstat(STAT_FISHING, EV_FLOAT, skill_fishing);
	clientstat(STAT_WOODCUTTING, EV_FLOAT, skill_woodcutting);
	clientstat(STAT_COOKING, EV_FLOAT, skill_cooking);
	clientstat(STAT_SHARDS, EV_FLOAT, potion_shards);
	clientstat(STAT_SMITHING, EV_FLOAT, skill_smithing);
	clientstat(STAT_HERBALISM, EV_FLOAT, skill_herbalism);
	clientstat(STAT_HERBTYPE, EV_FLOAT, herb_type);
	clientstat(STAT_HERBTIME, EV_FLOAT, herb_finished);
	clientstat(STAT_HERBWAIT, EV_FLOAT, herb_wait);
	clientstat(STAT_BERSERKTIER, EV_FLOAT, berserk_tier);
	clientstat(STAT_BERSERKTIME, EV_FLOAT, berserk_finished);
	clientstat(STAT_PM_MAXSPEED, EV_FLOAT, maxspeed); // player physics prediction
};

// Precache dedupe (load-time batch 2): the engine precache list resets on
// every map load, but QC globals persist across maps in the same progs, so
// worldspawn bumps precache_gen once per map and spawn functions precache
// only the first time they run in that generation. Before this, every one
// of the 6116 trees / 468 monsters / 441 set_props re-precached the same
// handful of models and sounds (~27.8k precache calls per Elderfen load).
// Fixed-name classes (misc_tree, misc_ore_copper, ...) keep a per-class
// generation flag next to their spawn function; variable-name spawns
// (set_prop, misc_model, set_chest, set_monster) go through the name
// caches below. precache_gen == 0 means worldspawn has not run yet, so
// nothing may be skipped then. Mid-map spawns (editor reload, CSAddon
// placed ents) keep the current generation, which is correct: the
// precache list they were already added to is still the live one.
float precache_gen;

#define PRECACHE_ONCE_MAX 256 // Elderfen alone reaches ~123 distinct models (86 are town1/mill inline *N models)
string precache_once_models[PRECACHE_ONCE_MAX];
float precache_once_model_gens[PRECACHE_ONCE_MAX];
float precache_once_model_count;
string precache_once_sounds[PRECACHE_ONCE_MAX];
float precache_once_sound_gens[PRECACHE_ONCE_MAX];
float precache_once_sound_count;

void(string name) PrecacheModelOnce =
{
	float i;

	if (!name || precache_gen == 0)
	{
		precache_model(name); // preserve the old call exactly, never cache it
		return;
	}
	for (i = 0; i < precache_once_model_count; i++)
	{
		if (precache_once_models[i] == name)
		{
			if (precache_once_model_gens[i] == precache_gen)
				return; // already precached on this map
			precache_once_model_gens[i] = precache_gen;
			precache_model(name);
			return;
		}
	}
	if (precache_once_model_count < PRECACHE_ONCE_MAX)
	{
		precache_once_models[precache_once_model_count] = name;
		precache_once_model_gens[precache_once_model_count] = precache_gen;
		precache_once_model_count++;
	}
	// Cache full: precache uncached, exactly as before this dedupe.
	precache_model(name);
};

void(string name) PrecacheSoundOnce =
{
	float i;

	if (!name || precache_gen == 0)
	{
		precache_sound(name);
		return;
	}
	for (i = 0; i < precache_once_sound_count; i++)
	{
		if (precache_once_sounds[i] == name)
		{
			if (precache_once_sound_gens[i] == precache_gen)
				return;
			precache_once_sound_gens[i] = precache_gen;
			precache_sound(name);
			return;
		}
	}
	if (precache_once_sound_count < PRECACHE_ONCE_MAX)
	{
		precache_once_sounds[precache_once_sound_count] = name;
		precache_once_sound_gens[precache_once_sound_count] = precache_gen;
		precache_once_sound_count++;
	}
	precache_sound(name);
};

void() Aura_Precache; // sv_auras.qc
void() worldspawn =
{
	developer_cached = cvar("developer"); // before the first StartFrame / player think
	Developer_ForceCheats(); // latch sv_cheats 1 for next map (see above)
	//
	// Setup Default Lightstyles
	//
	lightstyle(0, "m");
	lightstyle(1, "mmnmmommommnonmmonqnmmo");
	lightstyle(2, "abcdefghijklmnopqrstuvwxyzyxwvutsrqponmlkjihgfedcba");
	lightstyle(3, "mmmmmaaaaammmmmaaaaaabcdefgabcdefg");
	lightstyle(4, "mamamamamama");
	lightstyle(5,"jklmnopqrstuvwxyzyxwvutsrqponmlkj");
	lightstyle(6, "nmonqnmomnmomomno");
	lightstyle(7, "mmmaaaabcdefgmmmmaaaammmaamm");
	lightstyle(8, "mmmaaammmaaammmabcdefaaaammmmabcdefmmmaaaa");
	lightstyle(9, "aaaaaaaazzzzzzzz");
	lightstyle(10, "mmamammmmammamamaaamammma");
	lightstyle(11, "abcdefghijklmnopqrrqponmlkjihgfedcba");
	lightstyle(63, "a");
	//

	//
	// Setup Particles
	//
	PART_LEVELUP = particleeffectnum("levelup");
	PART_TELEPORT = particleeffectnum("tremor_teleport");
	PART_TELEPORT_PAD = particleeffectnum("tremor_teleport_pad");
	PART_FOUNTAIN = particleeffectnum("fountain");
	PART_BONFIRE = particleeffectnum("bonfire");
	PART_WTORCH1 = particleeffectnum("wtorch1");
	PART_WTORCH2 = particleeffectnum("wtorch2");
	PART_HEALTHPOTION = particleeffectnum("healthpotion");
	PART_MANAPOTION = particleeffectnum("manapotion");
	PART_BLOCK = particleeffectnum("block");
	PART_PARRY = particleeffectnum("parry");
	PART_MAGIC_CASTING = particleeffectnum("magiccast");
	PART_MAGIC_CASTING_ORB = particleeffectnum("magiccast_orb");
	PART_MELEE_HITWALL = particleeffectnum("melee_wallhit");
	PART_ARROW_HITWALL = particleeffectnum("arrow_wallhit");

	//
	PART_POISON = particleeffectnum("poisontick");
	PART_TREEHIT = particleeffectnum("treehit");
	PART_TREEFALL = particleeffectnum("treefall");
	//
	PART_OREHIT = particleeffectnum("orehit");
	PART_OREDIE = particleeffectnum("oredie");

	// Magic Spells - Particles
	PART_MAGIC_THORN1 = particleeffectnum("thornhit");
	PART_MAGIC_THORN2 = particleeffectnum("thornwall");
	PART_MAGIC_LIGHTHEAL = particleeffectnum("lightheal");
	PART_MAGIC_LEVITATE = particleeffectnum("levitate");
	PART_TRANSPORT_CAST = particleeffectnum("transport_cast");
	PART_FIREBALL = particleeffectnum("fireball");
	PART_FIREBALL_EXPLODE = particleeffectnum("fireball_explode");
	WG_Init(); // War Games (sv_wargames.qc)
	Aura_Precache(); // party auras, Aegis of Dawn (sv_auras.qc)
	Vamp_Precache(); // Blood Fever, the Nightborn (sv_vampire.qc)
	precache_sound("smithing.wav");
	//

	precache_gen++; // new map, new engine precache list: spawn-function dedupe flags reset (see above)

	precache_model("models/player_m.glb");
	precache_model("models/player_f.glb");
	precache_model("models/chest.glb");
	precache_model("models/arrow.glb");
	precache_model("models/fishingbobber.glb");
	precache_model("progs/targetdot.spr");

	// CSAddon live placement palette (sv_placed.qc): precache everything a
	// placed entity can spawn with, so a live spawn mid-map never has to
	// precache anything new.
	precache_model("models/merchant_m.glb");
	precache_model("models/banker_m.glb");
	precache_model("models/lumberjack_m.glb");
	precache_model("models/barber_m.glb");
	precache_model("models/smith_m.glb");
	precache_model("models/chef_m.glb");
	precache_model("models/bandit_m.glb");
	precache_model("models/bandit_leader_m.glb");
	precache_model("models/raider_m.glb");
	precache_model("models/marauder_m.glb");
	precache_model("models/goblin_highland_m.glb");
	precache_model("models/goblin_frost_m.glb");
	precache_model("models/goblin_mire_m.glb");
	precache_model("models/goblin_king_m.glb");
	precache_model("models/warden_m.glb");
	precache_model("models/wolf_highland.glb");
	precache_model("models/spider_reach.glb");
	precache_model("models/zombie_drowned_m.glb");
	precache_model("models/skeleton_captain_m.glb");
	precache_model("models/goblin_m.glb");
	precache_model("models/zombie_m.glb");
	precache_model("models/skeleton_m.glb");
	precache_model("models/wolf.glb");
	precache_model("models/spider.glb");
	precache_model("models/guard.glb");
	precache_model("models/treasure_chest.glb");
	precache_model("models/treasure_chest_empty.glb"); // looted/open-empty variant (cl_main.qc)
	precache_model("models/bonfire.glb");
	precache_model("models/tree.glb");
	precache_model("models/tree_hardwood.glb"); // misc_tree level 2
	precache_model("models/tree_elderwood.glb"); // level 3
	precache_model("models/tree_frost.glb"); // Frostpine (misc_tree level 4+)
	precache_model("models/tree2.glb");
	precache_model("models/lumberbundle.glb");
	precache_model("models/ore_copper.glb");
	precache_model("models/ore_iron.glb");
	precache_model("models/ore_mithril.glb");
	precache_model("models/ore_sunstone.glb");
	precache_model("models/ore_titan.glb");
	precache_model("models/fishschool.glb");
	precache_model("models/barrel.glb");
	precache_model("models/candle.glb");
	precache_model("models/walltorch1.glb");
	precache_model("models/walltorch2.glb");
	precache_model("models/goblin_chief_m.glb");
	precache_model("models/wizard_f.glb");
	precache_model("models/chair1.glb");
	precache_model("models/table1.glb");
	precache_model("models/bed.glb");
	precache_model("models/stonebench.glb");
	precache_model("models/sign.glb");
	precache_model("models/candelabra.glb");
	precache_model("models/lanternceil.glb");
	precache_model("models/chainceil.glb");
	// Monster voices: every set Monster_Voice can pick (sv_enemy_ai.qc),
	// precached here so no client misses a file mid-fight (F210).
	precache_sound("monsters/attack1.wav");
	precache_sound("monsters/bandit_leader_attack2.wav");
	precache_sound("monsters/bandit_leader_death2.wav");
	precache_sound("monsters/frost_goblin_attack2.wav");
	precache_sound("monsters/frost_goblin_death2.wav");
	precache_sound("monsters/mire_goblin_attack2.wav");
	precache_sound("monsters/mire_goblin_death2.wav");
	precache_sound("monsters/highland_goblin_attack2.wav");
	precache_sound("monsters/highland_goblin_death2.wav");
	precache_sound("monsters/marauder_attack2.wav");
	precache_sound("monsters/marauder_death2.wav");
	precache_sound("monsters/raider_attack2.wav");
	precache_sound("monsters/raider_death2.wav");
	precache_sound("monsters/warden_attack2.wav");
	precache_sound("monsters/warden_death2.wav");
	precache_sound("monsters/zombie_attack2.wav");
	precache_sound("monsters/zombie_death2.wav");
	precache_sound("monsters/drowned_zombie_attack2.wav");
	precache_sound("monsters/drowned_zombie_death2.wav");
	precache_sound("monsters/skeleton_attack2.wav");
	precache_sound("monsters/skeleton_death2.wav");
	precache_sound("monsters/skeleton_captain_attack2.wav");
	precache_sound("monsters/skeleton_captain_death2.wav");
	precache_sound("monsters/wolf_attack2.wav");
	precache_sound("monsters/wolf_death2.wav");
	precache_sound("horse/neigh0.wav"); // sv_mount.qc
	precache_sound("horse/neigh1.wav");
	precache_sound("horse/land0.wav"); // sv_player.qc mounted landing
	precache_sound("horse/land1.wav");
	precache_sound("monsters/highland_wolf_attack2.wav");
	precache_sound("monsters/highland_wolf_death2.wav");
	precache_sound("monsters/spider_attack2.wav");
	precache_sound("monsters/spider_death2.wav");
	precache_sound("monsters/reach_spider_attack2.wav");
	precache_sound("monsters/reach_spider_death2.wav");
	precache_sound("monsters/goblin_chief_attack2.wav");
	precache_sound("monsters/goblin_chief_death2.wav");
	precache_sound("monsters/idle1.wav");
	precache_sound("monsters/idle2.wav");
	precache_sound("monsters/goblin_idle1.wav");
	precache_sound("monsters/goblin_idle2.wav");
	precache_sound("monsters/bandit_leader_idle1.wav");
	precache_sound("monsters/bandit_leader_idle2.wav");
	precache_sound("monsters/frost_goblin_idle1.wav");
	precache_sound("monsters/frost_goblin_idle2.wav");
	precache_sound("monsters/mire_goblin_idle1.wav");
	precache_sound("monsters/mire_goblin_idle2.wav");
	precache_sound("monsters/highland_goblin_idle1.wav");
	precache_sound("monsters/highland_goblin_idle2.wav");
	precache_sound("monsters/marauder_idle1.wav");
	precache_sound("monsters/marauder_idle2.wav");
	precache_sound("monsters/raider_idle1.wav");
	precache_sound("monsters/raider_idle2.wav");
	precache_sound("monsters/warden_idle1.wav");
	precache_sound("monsters/warden_idle2.wav");
	precache_sound("monsters/zombie_idle1.wav");
	precache_sound("monsters/zombie_idle2.wav");
	precache_sound("monsters/drowned_zombie_idle1.wav");
	precache_sound("monsters/drowned_zombie_idle2.wav");
	precache_sound("monsters/skeleton_idle1.wav");
	precache_sound("monsters/skeleton_idle2.wav");
	precache_sound("monsters/skeleton_captain_idle1.wav");
	precache_sound("monsters/skeleton_captain_idle2.wav");
	precache_sound("monsters/wolf_idle1.wav");
	precache_sound("monsters/wolf_idle2.wav");
	precache_sound("monsters/highland_wolf_idle1.wav");
	precache_sound("monsters/highland_wolf_idle2.wav");
	precache_sound("monsters/spider_idle1.wav");
	precache_sound("monsters/spider_idle2.wav");
	precache_sound("monsters/reach_spider_idle1.wav");
	precache_sound("monsters/reach_spider_idle2.wav");
	precache_sound("monsters/goblin_chief_idle1.wav");
	precache_sound("monsters/goblin_chief_idle2.wav");
	precache_sound("monsters/goblin_chief_sight2.wav");
	precache_sound("monsters/goblin_chief_pain2.wav");
	precache_sound("monsters/attack2.wav");
	precache_sound("monsters/bandit_leader_attack1.wav");
	precache_sound("monsters/bandit_leader_death1.wav");
	precache_sound("monsters/bandit_leader_pain1.wav");
	precache_sound("monsters/bandit_leader_pain2.wav");
	precache_sound("monsters/bandit_leader_sight1.wav");
	precache_sound("monsters/bandit_leader_sight2.wav");
	precache_sound("monsters/death1.wav");
	precache_sound("monsters/death2.wav");
	precache_sound("monsters/drowned_zombie_attack1.wav");
	precache_sound("monsters/drowned_zombie_death1.wav");
	precache_sound("monsters/drowned_zombie_pain1.wav");
	precache_sound("monsters/drowned_zombie_pain2.wav");
	precache_sound("monsters/drowned_zombie_sight1.wav");
	precache_sound("monsters/drowned_zombie_sight2.wav");
	precache_sound("monsters/frost_goblin_attack1.wav");
	precache_sound("monsters/frost_goblin_death1.wav");
	precache_sound("monsters/frost_goblin_pain1.wav");
	precache_sound("monsters/frost_goblin_pain2.wav");
	precache_sound("monsters/frost_goblin_sight1.wav");
	precache_sound("monsters/frost_goblin_sight2.wav");
	precache_sound("monsters/goblin_attack1.wav");
	precache_sound("monsters/goblin_attack2.wav");
	precache_sound("monsters/goblin_chief_attack1.wav");
	precache_sound("monsters/goblin_chief_death1.wav");
	precache_sound("monsters/goblin_chief_pain1.wav");
	precache_sound("monsters/goblin_chief_sight1.wav");
	precache_sound("monsters/goblin_death1.wav");
	precache_sound("monsters/goblin_death2.wav");
	precache_sound("monsters/goblin_pain1.wav");
	precache_sound("monsters/goblin_pain2.wav");
	precache_sound("monsters/goblin_sight1.wav");
	precache_sound("monsters/goblin_sight2.wav");
	precache_sound("monsters/highland_goblin_attack1.wav");
	precache_sound("monsters/highland_goblin_death1.wav");
	precache_sound("monsters/highland_goblin_pain1.wav");
	precache_sound("monsters/highland_goblin_pain2.wav");
	precache_sound("monsters/highland_goblin_sight1.wav");
	precache_sound("monsters/highland_goblin_sight2.wav");
	precache_sound("monsters/highland_wolf_attack1.wav");
	precache_sound("monsters/highland_wolf_death1.wav");
	precache_sound("monsters/highland_wolf_pain1.wav");
	precache_sound("monsters/highland_wolf_pain2.wav");
	precache_sound("monsters/highland_wolf_sight1.wav");
	precache_sound("monsters/highland_wolf_sight2.wav");
	precache_sound("monsters/marauder_attack1.wav");
	precache_sound("monsters/marauder_death1.wav");
	precache_sound("monsters/marauder_pain1.wav");
	precache_sound("monsters/marauder_pain2.wav");
	precache_sound("monsters/marauder_sight1.wav");
	precache_sound("monsters/marauder_sight2.wav");
	precache_sound("monsters/mire_goblin_attack1.wav");
	precache_sound("monsters/mire_goblin_death1.wav");
	precache_sound("monsters/mire_goblin_pain1.wav");
	precache_sound("monsters/mire_goblin_pain2.wav");
	precache_sound("monsters/mire_goblin_sight1.wav");
	precache_sound("monsters/mire_goblin_sight2.wav");
	precache_sound("monsters/pain1.wav");
	precache_sound("monsters/pain2.wav");
	precache_sound("monsters/raider_attack1.wav");
	precache_sound("monsters/raider_death1.wav");
	precache_sound("monsters/raider_pain1.wav");
	precache_sound("monsters/raider_pain2.wav");
	precache_sound("monsters/raider_sight1.wav");
	precache_sound("monsters/raider_sight2.wav");
	precache_sound("monsters/reach_spider_attack1.wav");
	precache_sound("monsters/reach_spider_death1.wav");
	precache_sound("monsters/reach_spider_pain1.wav");
	precache_sound("monsters/reach_spider_pain2.wav");
	precache_sound("monsters/reach_spider_sight1.wav");
	precache_sound("monsters/reach_spider_sight2.wav");
	precache_sound("monsters/sight1.wav");
	precache_sound("monsters/sight2.wav");
	precache_sound("monsters/skeleton_attack1.wav");
	precache_sound("monsters/skeleton_captain_attack1.wav");
	precache_sound("monsters/skeleton_captain_death1.wav");
	precache_sound("monsters/skeleton_captain_pain1.wav");
	precache_sound("monsters/skeleton_captain_pain2.wav");
	precache_sound("monsters/skeleton_captain_sight1.wav");
	precache_sound("monsters/skeleton_captain_sight2.wav");
	precache_sound("monsters/skeleton_death1.wav");
	precache_sound("monsters/skeleton_pain1.wav");
	precache_sound("monsters/skeleton_pain2.wav");
	precache_sound("monsters/skeleton_sight1.wav");
	precache_sound("monsters/skeleton_sight2.wav");
	precache_sound("monsters/spider_attack1.wav");
	precache_sound("monsters/spider_death1.wav");
	precache_sound("monsters/spider_pain1.wav");
	precache_sound("monsters/spider_pain2.wav");
	precache_sound("monsters/spider_sight1.wav");
	precache_sound("monsters/spider_sight2.wav");
	precache_sound("monsters/warden_attack1.wav");
	precache_sound("monsters/warden_death1.wav");
	precache_sound("monsters/warden_pain1.wav");
	precache_sound("monsters/warden_pain2.wav");
	precache_sound("monsters/warden_sight1.wav");
	precache_sound("monsters/warden_sight2.wav");
	precache_sound("monsters/wolf_attack1.wav");
	precache_sound("monsters/wolf_death1.wav");
	precache_sound("monsters/wolf_pain1.wav");
	precache_sound("monsters/wolf_pain2.wav");
	precache_sound("monsters/wolf_sight1.wav");
	precache_sound("monsters/wolf_sight2.wav");
	precache_sound("monsters/zombie_attack1.wav");
	precache_sound("monsters/zombie_death1.wav");
	precache_sound("monsters/zombie_pain1.wav");
	precache_sound("monsters/zombie_pain2.wav");
	precache_sound("monsters/zombie_sight1.wav");
	precache_sound("monsters/zombie_sight2.wav");
	precache_sound("guard/sight1.wav");
	precache_sound("guard/sight2.wav");
	precache_sound("guard/sight3.wav");
	precache_sound("guard/attack1.wav");
	precache_sound("guard/attack2.wav");
	precache_sound("guard/attack3.wav");
	precache_sound("guard/pain1.wav");
	precache_sound("guard/pain2.wav");
	precache_sound("guard/pain3.wav");
	precache_sound("guard/death1.wav");
	precache_sound("guard/death2.wav");
	precache_sound("guard/death3.wav");
	precache_sound("guard/idle1.wav");
	precache_sound("guard/idle2.wav");
	precache_sound("guard/idle3.wav");
	precache_sound("hittree.wav");
	precache_sound("treefall.wav");
	precache_sound("hitore.wav");
	precache_sound("orebreak.wav");

	precache_sound ("bonfire1.wav");
	precache_sound ("levelup.wav");
	precache_sound ("hatchet1.wav");
	precache_sound ("miningpick1.wav");
	precache_sound ("arrow1.wav");
	precache_sound ("arrow2.wav");
	precache_sound ("sword1.wav");
	precache_sound ("punch1.wav");
	precache_sound ("dagger1.wav");
	precache_sound ("whip1.wav");
	precache_sound ("whip2.wav");
	precache_sound ("whip3.wav");
	precache_sound ("whiphit1.wav");
	precache_sound ("whiphit2.wav");
	precache_sound ("whiphit3.wav");
	precache_sound ("whiphitc1.wav");
	precache_sound ("whiphitc2.wav");
	precache_sound ("whiphitc3.wav");
	precache_sound ("whiphiti1.wav");
	precache_sound ("whiphiti2.wav");
	precache_sound ("whiphitf1.wav");
	precache_sound ("whiphitf2.wav");
	precache_sound ("maul1.wav");
	precache_sound ("maul2.wav");
	precache_sound ("whipc1.wav");
	precache_sound ("whipc2.wav");
	precache_sound ("whipc3.wav");
	precache_sound ("whipi1.wav");
	precache_sound ("whipi2.wav");
	precache_sound ("whipf1.wav");
	precache_sound ("whipf2.wav");
	precache_sound ("club1.wav");
	precache_sound ("punchhit.wav");
	precache_sound ("punchhit2.wav");
	precache_sound ("swordhit.wav");
	precache_sound ("swordhit2.wav");
	precache_sound ("daggerhit.wav");
	precache_sound ("daggerhit2.wav");
	precache_sound ("clubhit.wav");
	precache_sound ("clubhit2.wav");
	precache_sound ("backstab.wav");
	precache_sound ("shield1.wav");
	precache_sound ("shield2.wav");
	precache_sound ("shield3.wav");
	precache_sound ("parry.wav");
	precache_sound ("hitw_tink.wav");
	precache_sound ("hitw_bash.wav");
	precache_sound ("land1.wav");
	precache_sound ("land2.wav");
	precache_sound ("jump.wav");
	precache_sound ("lantern.wav");
	precache_sound ("move_step0.wav");
	precache_sound ("move_step1.wav");
	precache_sound ("move_wade0.wav");
	precache_sound ("move_wade1.wav");
	precache_sound ("learnspell.wav");
	precache_sound ("fishcast.wav");
	precache_sound ("fishbobber.wav");
	precache_sound ("fishsplash.wav");

	precache_sound ("item/drop.wav");
	precache_sound ("item/get.wav");
	precache_sound ("item/chest_open.wav");
	precache_sound ("item/chest_coins.wav");
	precache_sound ("eat.wav");
	precache_sound ("cooking.wav");

	precache_sound ("magic/thorn_hit.wav");
	precache_sound ("magic/thorn_misc.wav");
	precache_sound ("magic/thorn_cast.wav");
	precache_sound ("magic/lightheal.wav");
	precache_sound ("magic/levitate.wav");
	precache_sound ("magic/levitateend.wav");
	precache_sound ("magic/casting.wav");
	precache_sound ("magic/fireball_cast.wav");
	precache_sound ("magic/fireball_explode.wav");

	SSQC_SendValuesToCSQC();

	spawn_daynight(); // day/night entity
	spawn_cleanup(); // 24 hour restart entity cleanup
	Quest_LoadAll();

	// additional cvar setup
	registercvar("tremor_sv_multilogin", "0");
	registercvar("tremor_sv_guidlock", "1"); // characters can only be resumed from the computer (guid) that last saved them
	// Cvar_EnsureDefault, not registercvar(name, value): FTE ignores the value unless there's a third argument, so
	// these were empty (= 0, no limit) from 2026-12-03 to 2026-12-25 and nothing was ever culled: every monster and tree
	// within the terrain's 16384 units was sent to every client and drawn.
	Cvar_EnsureDefault("tremor_sv_netcull_dist", "2500"); // don't network entities further than this from a player, 0 = off (keep >= 2000, the client lock-on range)
	Cvar_EnsureDefault("tremor_sv_netcull_scenery_dist", "6000"); // where the day fog hides 97%; same for static scenery (NPCs, trees, torches ...), keep below world.hmp's _culldistance (the terrain's own cull), 0 = off
	Cvar_EnsureDefault("tremor_sv_sendonce_scenery", "1"); // static CSQC scenery (trees/ore, torches, fountains) sent once per PVS entry, client fades at the scenery edge; 0 = old per-snapshot distance gate (sv_customdefs.qc)
	Cvar_EnsureDefault("tremor_sv_decor_csqc", "1"); // misc_model/misc_barrel as send-once CSQC decor (ENT_DECOR) instead of engine-networked customizeentityforclient per snapshot; 0 = old path, needs map restart to take effect (sv_misc.qc)
	Net_UpdateCullVars();
	globalstat(STAT_NETCULL_DIST, EV_FLOAT, "net_cull_stat"); // clients fade entities out before these edges
	globalstat(STAT_NETCULL_SCENERY, EV_FLOAT, "net_scenery_stat");

	Weather_Init(); // random rain on the overworld, see sv_weather.qc
	Cvar_EnsureDefault("tremor_sv_leash_min", "2000"); // a monster in a fight never gives up closer to home than this (sv_enemy_ai.qc)
	Cvar_EnsureDefault("tremor_sv_undead_dayspeed", "0.75"); // undead by day (sv_customdefs.qc)
	Cvar_EnsureDefault("tremor_sv_undead_dayfire", "3");
	SpinDown_Init(); // spin down while nobody is connected, see sv_spindown.qc
	if (Map_IsWorld())
	{
		Giants_Precache();
		Giants_Spawn(); // the three giants that roam the world, see sv_giants.qc
		Nightborn_Spawn(); // thralls and blood bats at night, see sv_nightborn.qc
	}

	// Tremor player physics, see sh_physics.qc
	registercvar("tremor_physics", "1"); // 0 = engine physics
	registercvar("tremor_maxslope", "0.35"); // steepest walkable ground, normal z (0.7 = Quake ~45 deg, 0.35 = ~69 deg)
	registercvar("tremor_stepheight", "18"); // tallest ledge you can step onto
	registercvar("tremor_slidemin", "0.1"); // steepest ground you slide down instead of falling (normal z, 0.1 = ~84 deg)
	registercvar("tremor_slidespeed", "400"); // top sliding speed
	registercvar("tremor_slidecontrol", "120"); // sideways steering speed while sliding

	// Always force the physics defaults on map load (overrides config values).
	// Console changes last until the next map load.
	cvar_set("tremor_physics", "1");
	cvar_set("tremor_maxslope", "0.35");
	cvar_set("tremor_stepheight", "18");
	cvar_set("tremor_slidemin", "0.1");
	cvar_set("tremor_slidespeed", "400");
	cvar_set("tremor_slidecontrol", "120");

	PM_UpdateVars();
	PM_RegisterStats();
	// Cvar_EnsureDefault: with registercvar these were empty, so the events were never on (see the netcull cvars above)
	Cvar_EnsureDefault("tremor_sv_holidays", "1"); // holiday EXP/gold events, default ON
	Cvar_EnsureDefault("tremor_sv_holiday_bonus", "0.5"); // +50% during holidays
	registercvar("tremor_sv_expdmultiplier", "0");
	registercvar("tremor_sv_goldmultiplier", "0");

	multilogin = cvar("tremor_sv_multilogin");
	exp_multiplier = cvar("tremor_sv_expdmultiplier");
	gold_multiplier = cvar("tremor_sv_goldmultiplier");

	// Setup MOTD
    float f;
    string line, temp;

    f = fopen("motd.txt", FILE_READ);
    if (f > 0)
    {
        motd = ""; // clear previous MOTD, if any
        while ((line = fgets(f)))
            motd = strcat(motd, line, "\n");
        fclose(f);
    }
    else
	{
        motd = "";
		print ("Optional: motd not set\n");
	}
	
	LoadArea_ForMap(); // elderfen spawns, or mines goblin spawns on the mines map (sv_areaload.qc)

};

//
// Day / night (2026-12-04): one continuous game clock, see sh_daynight.qc
//
// The clock is sent as three global stats (where it was at a server time, and how fast it runs). They only
// change when the clock is set or its speed changes; every client works out the exact hour itself each frame
// and eases the lighting / fog / sky from it (cl_daynight.qc). The old CSQC_TIMEOFDAY byte is still sent when
// the dominant state (dawn / day / dusk / night) changes, for the server-lit entities and older code.
//
// The time carries on over map changes and restarts: it's saved in the cvar tremor_sv_daynight_clock.
//
// Server cvars:
//   sv_daynight_length    real seconds per game day (default 1200 = 20 min, 1 game hour = 50 s). Min 60.
//   tremor_sv_daynight_settime   set it to an hour (0 .. 24, e.g. 18.5 = 6:30 PM) to jump the clock there. It resets
//                         itself to -1 once done.
//   tremor_sv_daynight_clock     the current hour, saved every few seconds (read at map start)
//   developer > 0         clock stopped at noon (as before, day / night stays out of the way while editing)
//

entity daynight;
float daynight_base;        // STAT_DAYCLOCK_BASE, read by name by globalstat
float daynight_t0;          // STAT_DAYCLOCK_T0
float daynight_rate;        // STAT_DAYCLOCK_RATE
float daynight_next_save;

float() DayNight_Hour =
{
	return DN_WrapHour(daynight_base + (time - daynight_t0) * daynight_rate);
};

// Restart the stats from this hour, now. Keeps (time - t0) small, so float precision never matters.
void(float hour) DayNight_SetClock =
{
	daynight_base = DN_WrapHour(hour);
	daynight_t0 = time;
};

float() DayNight_Rate =
{
	float len = cvar("sv_daynight_length");
	if (len < 60)
		len = 60;
	return 24 / len;
};

void(float newtimeofday) DayNight_ChangeState =
{
	timeofday = newtimeofday;

	// Entities the engine networks itself (barrels, static misc_models) can only be lit from here.
	// CSQC entities are lit client-side, smoothly (cl_daynight.qc).
	if (substring(world.model, -3, 3) == "hmp")
	{
		for (entity c = world;(c = findfloat(c, worldlight, TRUE));)
		{
			c.drawflags |= 7;
			if (timeofday == TIME_DAY)
				c.abslight = -200;
			else if (timeofday == TIME_NIGHT)
				c.abslight = 225;
			else if (timeofday == TIME_DAWN)
				c.abslight = 1;
			else // dusk
				c.abslight = 190;
		}
	}

	// one reliable broadcast
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_TIMEOFDAY);
	WriteByte(MSG_MULTICAST, timeofday);
	multicast('0 0 0', MULTICAST_ALL_R);
};

void() daynight_think =
{
	float h, rate, settime;

	self.nextthink = time + 1;

	// speed changed: carry on from the current hour at the new speed (no jump)
	rate = DayNight_Rate();
	if (rate != daynight_rate)
	{
		DayNight_SetClock(DayNight_Hour());
		daynight_rate = rate;
	}

	// admin: jump to an hour
	settime = cvar("tremor_sv_daynight_settime");
	if (settime >= 0)
	{
		DayNight_SetClock(settime);
		cvar_set("tremor_sv_daynight_settime", "-1");
		print(strcat("Day/night: clock set to ", DN_ClockString(daynight_base), "\n"));
	}

	// rebase now and then, so the numbers stay small after days of uptime
	if (time - daynight_t0 > 600)
		DayNight_SetClock(DayNight_Hour());

	h = DayNight_Hour();

	if (time >= daynight_next_save)
	{
		cvar_set("tremor_sv_daynight_clock", ftos(h));
		daynight_next_save = time + 5;
	}

	float newtimeofday = DN_Phase(h);
	if (newtimeofday != timeofday || self.cnt)
	{
		self.cnt = FALSE;
		DayNight_ChangeState(newtimeofday);
	}
};

// restarts .hmp every 24 hours
void() cleanup_think = {localcmd("restart\n");};
void() spawn_cleanup =
{
	if (substring(world.model, -3, 3) != "hmp")
		return;

	entity cleanup = spawn();
	cleanup.think = cleanup_think;
	cleanup.nextthink = time + 86400; // 24 hour auto-restart
};

// registercvar leaves a cvar alone if it already exists, even when it's empty (made by typing its name in the
// console, a cfg, another process ...). An empty cvar reads as 0, which here would mean a 60 s day / the clock
// jumping to midnight. So: register it, and give it the default if it has no value.
void(string name, string def) Cvar_EnsureDefault =
{
	registercvar(name, def);
	if (cvar_string(name) == "")
		cvar_set(name, def);
};

void() spawn_daynight =
{
	Cvar_EnsureDefault("sv_daynight_length", ftos(DN_DEFAULT_LENGTH));
	Cvar_EnsureDefault("tremor_sv_daynight_settime", "-1");
	Cvar_EnsureDefault("tremor_sv_daynight_clock", ftos(DN_DEFAULT_START));

	if (daynight) // only spawn once
		return;

	globalstat(STAT_DAYCLOCK_BASE, EV_FLOAT, "daynight_base");
	globalstat(STAT_DAYCLOCK_T0, EV_FLOAT, "daynight_t0");
	globalstat(STAT_DAYCLOCK_RATE, EV_FLOAT, "daynight_rate");

	if (WG_Active())
	{	// a battlefield has one hour of its own
		daynight_base = WG_Table[wg_mode].hour;
		daynight_t0 = time;
		daynight_rate = 0;
		timeofday = DN_Phase(daynight_base);
		return;
	}
	if (cvar("developer") > 0)
	{	// editing: clock stopped at noon
		daynight_base = 12;
		daynight_t0 = time;
		daynight_rate = 0;
		timeofday = TIME_DAY;
		return;
	}

	// The clock runs on every map, so the time is right when you come back out of a dungeon.
	// Only the overworld (.hmp) shows it in its lighting.
	DayNight_SetClock(cvar("tremor_sv_daynight_clock"));
	daynight_rate = DayNight_Rate();
	timeofday = DN_Phase(daynight_base); // what joining players are told ...
	daynight_next_save = time + 5;
	// says which speed is in use: an sv_daynight_length set earlier (console, a cfg, a server process left
	// running) stays in force, because registercvar never overwrites an existing value
	print(strcat("Day/night: ", ftos(rint(24 / daynight_rate)), " s per game day (sv_daynight_length), time ", DN_ClockString(daynight_base), "\n"));

	daynight = spawn();
	daynight.classname = "daynight";
	daynight.think = daynight_think;
	daynight.nextthink = time + 0.1; // ... and the map's entities exist by then: light them in the first think
	daynight.cnt = TRUE;
};

// Player chat (2026-12-07) is in sv_chat.qc: the chat input box sends it with sendevent (CSEv_Chat_fs,
// CSEv_ChatWhisper_ss), not with the engine's say / say_team.
void(string str) SV_ParseClientCommand =
{
    float numargs = tokenize_console(str);
    if (numargs < 1)
        return;

	// say / say_team are retired: the engine would broadcast them to everyone unfiltered, so they're
	// swallowed here. A logged in player who still sends one (console, an old messagemode bind) is told how
	// to chat now.
	if (argv(0) == "say" || argv(0) == "say_team")
	{
		if (self.loggedin)
		{
			if (Net_IsClient(self))
			{
				msg_entity = self;
				WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
				WriteByte(MSG_MULTICAST, CSQC_SAY);
				WriteString(MSG_MULTICAST, "^xFF0Press Enter to chat. Type /help for the chat commands.");
				multicast('0 0 0', MULTICAST_ONE_R);
			}
		}
		return;
	}

	// handle the rest
	clientcommand(self, str);
};
