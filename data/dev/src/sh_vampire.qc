// Blood Fever and the Nightborn (2026-12-28): numbers and small functions shared by server/sv_vampire.qc and client/cl_vampire.qc.
//
// A vampire's bite can leave the Blood Fever. It counts play time through three stages; a Garlic Tonic or a prayer ends it. When it
// has run its course the player falls down at the next nightfall and gets up as one of the Nightborn: strong at night, weak by day,
// always thirsty. A quest (cure_nightborn) brings them back. All numbers are here, dev/tools/balance/vampire.py reads them from this
// file and checks that a whole day of the clock is worth the same to a vampire as to anybody else.
//
// Very little of this is explained to the players on purpose. Don't put numbers into texts.

// .vamp_state (server), first byte of CSQC_VAMPIRE
#define VAMP_MORTAL 0
#define VAMP_FEVER 1             // the clock runs
#define VAMP_RIPE 2              // it has run out: turns at nightfall, or by dying
#define VAMP_NIGHTBORN 3

// what everybody sees: bits next to the afk bit in the look block of a player (ESF_SOCIAL)
#define VL_AFK 1
#define VL_PALE 2                // the last stage of the fever
#define VL_NIGHTBORN 4
#define VL_SMOKE 8               // the sun is burning them right now
#define VL_THIRST 16             // very thirsty: the eyes burn brighter
#define VL_MASK 30               // all but the afk bit

// the owner's packet: byte state, byte stage (1..3) or thirst (0..100, steps of 5), byte VP_* bits, byte VE_* event
#define CSQC_VAMPIRE 70
#define VP_DAY 1                 // under the open sky by day: weak, no wound closes by itself
#define VP_BURN 2                // and the sun reaches them
#define VP_HOLY 4                // holy water on the blade

#define VE_NONE 0
#define VE_DREAM 1               // the turning: nine seconds of darkness with a dream
#define VE_DREAM_AGAIN 2         // the same for somebody who has been there before
#define VE_CURE 3                // the way back
#define VE_BITTEN 4              // the first shiver
#define VE_FED 5                 // drank

// ---- catching it ----
#define VAMP_LEVEL 20            // nobody below this can catch it, by whatever way
#define VAMP_FEVER_TIME 3600     // seconds of play
#define VAMP_STAGE_TIME 1200
#define VAMP_IDLE_TIME 90        // standing untouched this long doesn't count as playing
#define VAMP_CHANCE_BAT 0.003    // per blow that lands
#define VAMP_CHANCE_THRALL 0.005
#define VAMP_CHANCE_KNIGHT 0.008
#define VAMP_CHANCE_BRIDE 0.02
#define VAMP_CHANCE_COUNT 0.035
#define VAMP_CHANCE_PVP 0.10     // per feeding on a player
#define VAMP_IMMUNE_TONIC 1200   // seconds of play
#define VAMP_IMMUNE_SHRINE 900
#define VAMP_IMMUNE_CURE 7200    // after the way back
#define VAMP_IMMUNE_MAX 14400    // no saved value is ever longer

// ---- the kinds of Nightborn among the monsters (.vamp_kind) ----
#define VK_NONE -1               // 0 = not looked up yet
#define VK_BAT 1
#define VK_THRALL 2
#define VK_KNIGHT 3
#define VK_BRIDE 4
#define VK_COUNT 5

// ---- strength of the night: 0..1, see Vamp_Dark and Vamp_Place ----
#define VAMP_MELEE 16            // % melee damage
#define VAMP_LEECH 0.05          // part of a melee blow that comes back as health, from things that bleed
#define VAMP_STAMINA 6           // % stamina regeneration
#define VAMP_SIGHT 0.25          // monsters see them this much later
#define VAMP_MIST 110            // units a second on top of a dodge's 200
#define VAMP_PLACE_IN 0.15       // under ground, in the castle, in the Duskmarch: the night never ends there, so it gives less
#define VAMP_THIRST_FREE 40      // up to here thirst costs nothing
#define VAMP_THIRST_WEAK 0.55    // strength that is left at 100

// ---- the day, under the open sky ----
#define VAMP_DAY_DAMAGE 0.06     // less damage dealt
#define VAMP_DAY_THIRST 1.5      // that much worse at 100 thirst
#define VAMP_SUN_HIGH 0.75       // sine of the sun's height from which it burns (about 9:15 to 15:15)
#define VAMP_BURN 0.003          // part of the full health a second
#define VAMP_BURN_FLOOR 0.3334   // it stops here
#define VAMP_FIRE_MUL 1.3        // fire on them, day and night
#define VAMP_HOLY_MUL 0.6        // Light Heal and Light's Grace on them by day ...
#define VAMP_HOLY_NIGHT 0.95     // ... and in the dark
#define VAMP_AURA_MUL 0.5        // auras cast by others
#define VAMP_COUNT_MUL 1.10      // Dracula's blows on his own
#define VAMP_WATER_MUL 1.10      // a blade wetted with holy water, on Nightborn of all kinds
#define VAMP_WATER_TIME 300

// ---- thirst and feeding ----
#define VAMP_THIRST_TIME 5400    // seconds of play from 0 to 100
#define VAMP_THIRST_START 30     // on the first night
#define VAMP_VIAL 35             // less thirst from a Vial of Blood
#define VAMP_VIAL_HEAL 0.05
#define VAMP_FOOD 2              // from a cooked meal
#define VAMP_FEED_RANGE 90
#define VAMP_FEED_LOW 0.15       // part of its health below which prey can't fend them off
#define VAMP_FEED_TIME 1.2       // seconds
#define VAMP_FEED_WAIT 20
#define VAMP_FEED_WAIT_PVP 120   // the same player can't be fed on sooner
#define VAMP_FEED_HEAL 0.04      // part of the full health ...
#define VAMP_FEED_LEVEL 0.0007   // ... + this per level: the old ones drink deeper
#define VAMP_FEED_IN 0.25        // what is left of that where it is always night
#define VAMP_FEED_THIRST 4

#define VAMP_TURN_TIME 9         // seconds of darkness
#define VAMP_KNEEL_TIME 6        // seconds a prayer takes

// ---- where the Duskmarch begins: the sky goes dark on the way through Borgo Pass ----

#define VAMP_QUEST "cure_nightborn"
#define VAMP_ITEM_TONIC "Garlic Tonic"
#define VAMP_ITEM_WATER "Holy Water"
#define VAMP_ITEM_BLOOD "Vial of Blood"

// 0 = the old world, 1 = the land where it is always night
float(vector org) Vamp_DuskAt =
{
	return Dusk_At(org); // sh_dusk.qc: the same place that goes dark for the eye
};

// How dark it is, 0..1. 'open' = this map has a sky (the overworld)
float(float hour, vector org, float open) Vamp_Dark =
{
	if (!open)
		return 1;
	DN_Weights(hour);
	return max(dn_w_night, Vamp_DuskAt(org));
};

// How much of the night's strength this place gives
float(vector org, float open) Vamp_Place =
{
	if (!open)
		return VAMP_PLACE_IN;
	return 1 - (1 - VAMP_PLACE_IN) * Vamp_DuskAt(org);
};

float(float thirst) Vamp_ThirstPower =
{
	if (thirst <= VAMP_THIRST_FREE)
		return 1;
	return 1 - (1 - VAMP_THIRST_WEAK) * (min(thirst, 100) - VAMP_THIRST_FREE) / (100 - VAMP_THIRST_FREE);
};

float(float thirst) Vamp_ThirstDay =
{
	if (thirst <= VAMP_THIRST_FREE)
		return 1;
	return 1 + (VAMP_DAY_THIRST - 1) * (min(thirst, 100) - VAMP_THIRST_FREE) / (100 - VAMP_THIRST_FREE);
};

// Towards the sun, the same arc cl_sky.qc draws it on: up in the east at 5:45, highest at 12:15, down in the west at 18:45
vector(float hour) Vamp_SunDir =
{
	float a = 180 * (DN_WrapHour(hour) - DN_DAWN_PEAK) / 13 * (3.14159265 / 180);
	return [0, cos(a), sin(a)];
};

// ---- what runs in a creature's veins, by the name of its model (both sides know it) ----
#define VB_NONE 0                // bones, stone, ash, steel, mist
#define VB_BEAST 1               // bleeds, but nobody drinks that
#define VB_MAN 2
#define VB_NIGHT 3               // their own kind: sour

float(string mdl, string part) Vamp_ModelIs =
{
	return strstrofs(mdl, part, 0) >= 0;
};

float(string mdl) Vamp_BloodOf =
{
	if (Vamp_ModelIs(mdl, "vamp_") || Vamp_ModelIs(mdl, "bat_dusk") || Vamp_ModelIs(mdl, "bride_") || Vamp_ModelIs(mdl, "dracula"))
		return VB_NIGHT;
	if (Vamp_ModelIs(mdl, "player_") || Vamp_ModelIs(mdl, "bandit") || Vamp_ModelIs(mdl, "goblin") || Vamp_ModelIs(mdl, "marauder"))
		return VB_MAN; // trolls are goblins grown old
	if (Vamp_ModelIs(mdl, "reaver") || Vamp_ModelIs(mdl, "emberhand") || Vamp_ModelIs(mdl, "witch_") || Vamp_ModelIs(mdl, "unfinished"))
		return VB_MAN; // several men, in the last case
	if (Vamp_ModelIs(mdl, "wolf") || Vamp_ModelIs(mdl, "spider") || Vamp_ModelIs(mdl, "giant_ogre") || Vamp_ModelIs(mdl, "giant_dragon"))
		return VB_BEAST;
	return VB_NONE;
};

#ifdef SSQC
.float vamp_state;               // VAMP_*
.float vamp_power;               // the night's strength in them right now, 0..1
.float vamp_weak;                // the day's weakness: part of the damage they lose
.float vamp_noregen;             // no wound closes by itself (Nightborn in daylight)
.float vamp_swing;               // time of the last melee blow: DoDamage can't tell a sword from a spell
.float vamp_look;                // VL_* for everybody
.float last_vamp_look;
.float quest_vampire;            // quests: "vampire=" in the file, see Vamp_QuestAllowed

// server/sv_vampire.qc, called from files that come before it
float(entity p) Is_Vampire;                                  // one of the Nightborn (also for the story: quests, dialogues)
void(entity p) Vampire_Cure;                                 // the way back: quest reward, admin
float(entity p, string sign) Vampire_Infect;                 // gives the fever, if it can take hold. sign: the first line, "" = the usual one
void(entity p) Vampire_CureFever;                            // tonic, prayer
void() Vamp_Precache;
void(entity p) Vamp_Reset;
void(float f, entity p) Vamp_Save;
void(entity p) Vamp_Load;
void(entity p) Vamp_Frame;
void(entity p) Vamp_Died;
void(entity p) Vamp_Respawned;
float(entity p, float effect) Vamp_Bonus;
float(entity targ, entity attacker, float damage) Vamp_Scale;
void(entity targ, entity attacker, float damage) Vamp_Hit;
float(entity p) Vamp_HolyMul;
float(entity p, string caster) Vamp_AuraMul;
float(entity p) Vamp_SightMul;
float(entity p) Vamp_PushSpeed;
float() Vamp_TryFeed;                                        // self pressed "use"
void(float which) Vamp_UseItem;                              // self drinks
void(entity p, float amount) Vamp_Eat;
string(entity npc, entity p, string text) Vamp_NpcText;
float(entity p, string quest_id) Vamp_QuestDone;
float(entity p, float need) Vamp_QuestAllowed;
float(float state) Vamp_LookSum;
float(entity p, string text) Vamp_Command;
#endif

#ifdef CSQC
// client/cl_vampire.qc, called from files that come before it
.float vamp_look;                                            // VL_* of a player, read with the look block (cl_main.qc)
void() Vamp_Init;
void() Vamp_Read;
void(float width, float height) Vamp_DrawSight;              // under the HUD
void() Vamp_DrawOver;                                        // over everything
float(entity e) Vamp_EyeFlag;
void() Vamp_PlayerDraw;                                      // self = a player about to be drawn
void() Vamp_SightPre;                                        // self = somebody else about to be drawn
void() Vamp_SightPost;
float() Vamp_Buffs;                                          // rows the buff column needs
float(vector pos, vector size, float gap) Vamp_BuffsDraw;
#endif
