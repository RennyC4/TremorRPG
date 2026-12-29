// Count Dracula, the last fight (2026-12-28). Shared by the server (server/sv_dracula.qc) and the client (client/cl_dracula.qc).
//
// Every move ("act") is sent once: which, since when, from where, at what. This file knows the rest: how long it takes, when the blow
// lands and the exact shape on the floor. The server tests that shape, the client draws the same one, so what you see is what hits you.
// Numbers checked by dev/tools/balance/dracula.py, which reads them from here.

// what goes over the network. (Entity ids: keep clear of ENT_* in enums.qc)
#define ENT_DRACULA 40   // the Count and Quazzon
#define ENT_DRACPOOL 41  // a pool of blood

#define DF_INFO 1        // who, the room
#define DF_HEALTH 2
#define DF_MOVE 4        // a straight way: from, to, since when, how fast
#define DF_ACT 8
#define DF_STATE 16      // phase, who has his attention, pillars, braziers ...
#define DF_MARK 32       // who is marked, since when
#define DF_SAY 64        // a line
#define DF_ALL 127

#define DRAC_SEND_DIST 3000

// ---- the room: a level floor of 1500 x 1200 round info_dracula_center, its x along that entity's yaw
#define DRAC_HX 750
#define DRAC_HY 600
#define DRAC_PX 380          // the four pillars
#define DRAC_PY 300
#define DRAC_WALLFIRE 70     // phase 2: the fire along the walls reaches this far
#define DRAC_BRAZIERS 4
#define DRAC_FIRELIGHT 190   // a brazier's light, where terror can't reach you
#define DRAC_HIGH 150        // whoever stays higher than this above the floor is fetched down

// ---- the fight
#define DRAC_LEVEL 100
#define DRAC_PLAYERS_MIN 3
#define DRAC_PLAYERS_MAX 10
#define DRAC_HP_EACH 16500   // health for every player who was in the room when the door fell shut ...
#define DRAC_HP_LESS 1.1     // ... less this many players: a group of three has a shield, a healer and one who hits
#define DRAC_POWER 1000      // strength of a blow of 1.0 against ten
#define DRAC_POWER_FEW 0.78  // ... and this part of it against three
#define DRAC_PHASE2 0.60     // parts of his health
#define DRAC_PHASE3 0.20
#define DRAC_ENRAGE 540      // seconds
#define DRAC_ENRAGE_MUL 2.5
#define DRAC_GRACE 0.25      // hit only if still in it this long after the blow: lag up to 200 ms never costs anybody anything
#define DRAC_WAKE 620        // he starts to talk when somebody is this close
#define DRAC_WIPE_TIME 30    // seconds after the last one fell

// ---- modes
#define DM_GONE 0
#define DM_THRONE 1
#define DM_TALK 2
#define DM_FIGHT 3
#define DM_KNEEL 4
#define DM_DYING 5
#define DM_WIPE 6
// ... and Quazzon's
#define QS_AWAY 0
#define QS_RUN 1     // to where the dome will be
#define QS_PLANT 2   // the hammer is in the floor
#define QS_DOWN 3    // on his knees until somebody helps him up
#define QS_UP 4
#define QS_FIGHT 5
#define QS_WATCH 6   // the last blow belongs to the players
#define QS_AFTER 7   // walks to the window. There the map's own Quazzon takes over (set_npc, models/quazzon_out_m.glb)

// ---- moves
#define DA_NONE 0
#define DA_RISE 2
#define DA_LAUGH 3
#define DA_CLAW 4
#define DA_COMBO 5
#define DA_MISTOUT 6
#define DA_GONE 7
#define DA_MISTIN 8
#define DA_AMBUSH 9
#define DA_HELLFIRE 10
#define DA_BATSTORM 11
#define DA_MARK 12
#define DA_POOLS 13
#define DA_CALL 14
#define DA_BITE 15
#define DA_DRAIN 16
#define DA_SHAKEN 17
#define DA_STUN 18
#define DA_TRANSFORM 19
#define DA_ECLIPSE 20
#define DA_KNEEL 21
#define DA_DEATH 22
// the Beast
#define DA_SWEEP 30
#define DA_SLAM 31
#define DA_STOMP 32
#define DA_BREATH 33
#define DA_LEAP 34
#define DA_GUST 35
#define DA_ASCEND 36
#define DA_SHADOW 37
#define DA_FALL 38
#define DA_HEART 39
#define DA_ROAR 40
#define DA_COLLAPSE 41
// Quazzon
#define QA_ENTER 60
#define QA_TALK 61
#define QA_SMASH 62
#define QA_THROW 63
#define QA_PLANT 64
#define QA_HOLD 65
#define QA_DOWN 66
#define QA_UP 67
#define QA_SALUTE 68
#define QA_QUIET 69

string da_clip;   // set by Drac_Act: the clip of the model
float da_len;     // seconds
float da_n;       // blows
float da_t[3];    // when they land
float da_c[3];    // ... which part of the clip that is, 0 .. 1 (CHANGE HERE if a model's clip is built differently)
float da_mul[3];  // ... and how hard, times DRAC_POWER
float da_loop;    // the clip goes round (its own speed) instead of being stretched over the move
float da_live;    // the shape goes with him (his claws); else it stays where it was drawn when the move began
float da_out;     // throws people this fast ...
float da_up;      // ... and up
float da_hard;    // a shield is no use
float da_sev;     // cast bar: 0 none, 1 plain, 2 dangerous, 3 deadly
string da_name;
string da_tip;

void(string clip, float len, float n) Drac_ActSet =
{
	da_clip = clip;
	da_len = len;
	da_n = n;
	da_t[0] = da_t[1] = da_t[2] = 0;
	da_c[0] = da_c[1] = da_c[2] = 0;
	da_mul[0] = da_mul[1] = da_mul[2] = 0;
	da_loop = da_live = da_out = da_up = da_hard = da_sev = 0;
	da_name = "";
	da_tip = "";
};
void(float k, float t, float part, float mul) Drac_ActBlow =
{
	da_t[k] = t;
	da_c[k] = part;
	da_mul[k] = mul;
};
void(float sev, string name, string tip) Drac_ActName =
{
	da_sev = sev;
	da_name = name;
	da_tip = tip;
};

// Hellfire: three fans, one every DRAC_FAN_EVERY seconds
#define DRAC_FAN_FIRST 1.5
#define DRAC_FAN_EVERY 1.4
#define DRAC_FAN_ANGLE 20    // degrees between two balls
#define DRAC_BALL_SPEED 520
#define DRAC_BALL_LANE 46    // half the width of the lane that is drawn, and in which it hits
#define DRAC_BALL_MUL 0.72
#define DRAC_BALL_REACH 1500
// Bat Storm: a ring that bites as long as you are in it
#define DRAC_BATS_FROM 2.2
#define DRAC_BATS_TO 5.0
#define DRAC_BATS_R0 150
#define DRAC_BATS_R1 430
#define DRAC_BATS_MUL 0.30   // every half second
// Mark of Blood
#define DRAC_MARK_TIME 6
#define DRAC_MARK_R 260
#define DRAC_MARK_MUL 0.85
#define DRAC_MARK_SELF 0.22  // the one who carries it
// Blood Pools
#define DRAC_POOL_R0 26
#define DRAC_POOL_R 145
#define DRAC_POOL_GROW 2.6   // seconds until it is full size
#define DRAC_POOL_SAFE 1.7   // harmless until then
#define DRAC_POOL_TIME 25
#define DRAC_POOL_PART 0.05 // of your health, every half second
#define DRAC_POOL_HEAL 0.001 // of his, a second, while he stands in one
#define DRAC_POOLS_MAX 12
// Bite
#define DRAC_BITE_REACH 460
#define DRAC_DRAIN_TIME 4
#define DRAC_DRAIN_PART 0.065 // of the victim's health, every half second
#define DRAC_DRAIN_HEAL 0.003
#define DRAC_DRAIN_FREE 0.0040 // this part of his health in damage and he lets go
// The Court
#define DRAC_SONG_TIME 8
#define DRAC_SONG_HEAL 0.03
// Breath
#define DRAC_BREATH_FROM 2.2
#define DRAC_BREATH_TO 6.4
#define DRAC_BREATH_SWING 200 // degrees
#define DRAC_BREATH_HALF 14
#define DRAC_BREATH_REACH 1000
#define DRAC_BREATH_MUL 0.62
// Stomp: the ring
#define DRAC_WAVE_SPEED 480
#define DRAC_WAVE_MAX 760
#define DRAC_WAVE_MUL 0.62
// Gust
#define DRAC_GUST_OUT 720
#define DRAC_GUST_UP 190
#define DRAC_WALLFIRE_MUL 0.28 // every half second
// Dive
#define DRAC_SHADOW_TIME 3.2
#define DRAC_DIVE_R 210
#define DRAC_DIVE_PILLAR 185 // the middle of the circle this close to the middle of a pillar: he hits it
#define DRAC_HEART_TIME 6
#define DRAC_HEART_MUL 2
#define DRAC_AIR 640         // how high he goes
// Eclipse
#define DRAC_ECLIPSE_FIRST 10
#define DRAC_ECLIPSE_CAST 7
#define DRAC_ECLIPSE_EVERY 45
#define DRAC_PARRY_STUN 3
#define DRAC_QUAZ_ENTER 2.6  // into the first Eclipse: the door flies open

void(float act) Drac_Act =
{
	switch (act)
	{
	case DA_RISE: Drac_ActSet("Rise", 2.6, 0); break;
	case DA_LAUGH: Drac_ActSet("Laugh", 2.4, 0); break;
	case DA_CLAW:
		Drac_ActSet("Claw", 1.25, 1);
		Drac_ActBlow(0, 0.6, 0.42, 0.42);
		da_live = TRUE; da_out = 90; da_up = 60;
		break;
	case DA_COMBO:
		Drac_ActSet("Combo", 3.5, 3);
		Drac_ActBlow(0, 0.8, 0.22, 0.34);
		Drac_ActBlow(1, 1.55, 0.45, 0.34);
		Drac_ActBlow(2, 2.65, 0.76, 0.62);
		da_live = TRUE; da_out = 120; da_up = 70;
		Drac_ActName(1, "Three Cuts", "Shield up. Parry the third, and he reels");
		break;
	case DA_MISTOUT: Drac_ActSet("MistOut", 0.8, 0); break;
	case DA_GONE: Drac_ActSet("MistOut", 1.5, 0); Drac_ActName(1, "Behind You", "Out of the mist"); break;
	case DA_MISTIN: Drac_ActSet("MistIn", 0.6, 0); break;
	case DA_AMBUSH:
		Drac_ActSet("Claw", 1.7, 1);
		Drac_ActBlow(0, 0.95, 0.42, 0.66);
		da_live = TRUE; da_out = 220; da_up = 140;
		Drac_ActName(1, "Behind You", "Step away, or shield up");
		break;
	case DA_HELLFIRE:
		Drac_ActSet("Hellfire", 5.6, 3);
		Drac_ActBlow(0, DRAC_FAN_FIRST, 0.5, 0);
		Drac_ActBlow(1, DRAC_FAN_FIRST + DRAC_FAN_EVERY, 0.5, 0);
		Drac_ActBlow(2, DRAC_FAN_FIRST + DRAC_FAN_EVERY * 2, 0.5, 0);
		Drac_ActName(2, "Hellfire", "Between the lanes, or behind a pillar");
		break;
	case DA_BATSTORM:
		Drac_ActSet("BatStorm", 5.6, 1);
		Drac_ActBlow(0, DRAC_BATS_FROM, 0.35, 0);
		Drac_ActName(2, "Bat Storm", "Close to him, or far away");
		break;
	case DA_MARK:
		Drac_ActSet("Point", 1.8, 1);
		Drac_ActBlow(0, 1.0, 0.45, 0);
		Drac_ActName(2, "Mark of Blood", "The marked: away from the others");
		break;
	case DA_POOLS:
		Drac_ActSet("Point", 1.8, 1);
		Drac_ActBlow(0, 0.9, 0.45, 0);
		Drac_ActName(1, "Blood Pools", "Off the red, and lead him out of it");
		break;
	case DA_CALL:
		Drac_ActSet("Laugh", 2.2, 1);
		Drac_ActBlow(0, 1.1, 0.5, 0);
		Drac_ActName(1, "The Court", "Strike the singer: her song heals him");
		break;
	case DA_BITE:
		Drac_ActSet("Bite", 2.4, 1);
		Drac_ActBlow(0, 1.6, 0.55, 0);
		Drac_ActName(2, "Bite", "Raise your shield");
		break;
	case DA_DRAIN:
		Drac_ActSet("Drain", DRAC_DRAIN_TIME, 0);
		da_loop = TRUE;
		Drac_ActName(2, "He drinks", "Strike him, set them free");
		break;
	case DA_SHAKEN: Drac_ActSet("Impact", 1.6, 0); break;
	case DA_STUN: Drac_ActSet("Stunned", DRAC_PARRY_STUN, 0); da_loop = TRUE; Drac_ActName(1, "He reels", ""); break;
	case DA_TRANSFORM:
		Drac_ActSet("Transform", 4.6, 1);
		Drac_ActBlow(0, 2.8, 0.6, 0.12);
		da_out = 520; da_up = 220; da_hard = TRUE;
		break;
	case DA_ECLIPSE:
		Drac_ActSet("BatStorm", DRAC_ECLIPSE_CAST + 1.4, 1);
		Drac_ActBlow(0, DRAC_ECLIPSE_CAST, 0.6, 0);
		Drac_ActName(3, "TOTAL ECLIPSE", "INTO THE FIRE DOME");
		break;
	case DA_KNEEL: Drac_ActSet("Kneel", 1.6, 0); break;
	case DA_DEATH: Drac_ActSet("Death", 8, 0); break;

	case DA_SWEEP:
		Drac_ActSet("Sweep", 2.1, 1);
		Drac_ActBlow(0, 1.1, 0.45, 0.50);
		da_live = TRUE; da_out = 160; da_up = 90;
		break;
	case DA_SLAM:
		Drac_ActSet("Slam", 3.4, 1);
		Drac_ActBlow(0, 2.4, 0.55, 0.95);
		da_out = 260; da_up = 260;
		Drac_ActName(2, "Slam", "Out of the circle");
		break;
	case DA_STOMP:
		Drac_ActSet("Stomp", 3.4, 1);
		Drac_ActBlow(0, 1.6, 0.5, 0.62);
		da_out = 240; da_up = 240;
		Drac_ActName(2, "Stomp", "Out, then jump over the ring");
		break;
	case DA_BREATH:
		Drac_ActSet("Breath", 7.0, 1);
		Drac_ActBlow(0, DRAC_BREATH_FROM, 0.25, 0);
		Drac_ActName(2, "Breath", "Run with it, get behind him, or behind a pillar");
		break;
	case DA_LEAP: Drac_ActSet("Leap", 1.5, 0); break;
	case DA_GUST:
		Drac_ActSet("WingGust", 3.6, 1);
		Drac_ActBlow(0, 2.6, 0.6, 0);
		Drac_ActName(2, "Wing Gust", "A pillar at your back, or between you and him");
		break;
	case DA_ASCEND: Drac_ActSet("Leap", 1.2, 0); break;
	case DA_SHADOW:
		Drac_ActSet("Hover", DRAC_SHADOW_TIME, 0);
		da_loop = TRUE;
		Drac_ActName(2, "His shadow", "Lead it to a pillar");
		break;
	case DA_FALL:
		Drac_ActSet("Dive", 2.8, 1);
		Drac_ActBlow(0, 1.6, 0.6, 1.08);
		da_out = 300; da_up = 280;
		Drac_ActName(3, "Dive", "AWAY FROM THE CIRCLE");
		break;
	case DA_HEART:
		Drac_ActSet("Stunned", DRAC_HEART_TIME, 0);
		da_loop = TRUE;
		Drac_ActName(1, "His heart lies open", "Double damage");
		break;
	case DA_ROAR:
		Drac_ActSet("Roar", 5.8, 1);
		Drac_ActBlow(0, 4.6, 0.35, 0.62);
		da_hard = TRUE;
		Drac_ActName(3, "Terror", "TO A BURNING BRAZIER");
		break;
	case DA_COLLAPSE: Drac_ActSet("Death", 3.4, 0); break;

	case QA_ENTER: Drac_ActSet("Run", 1, 0); da_loop = TRUE; break;
	case QA_TALK: Drac_ActSet("Talk", 2.6, 0); break;
	case QA_SMASH: Drac_ActSet("Smash", 1.5, 1); Drac_ActBlow(0, 0.6, 0.4, 0); break;
	case QA_THROW: Drac_ActSet("Throw", 1.4, 1); Drac_ActBlow(0, 0.6, 0.45, 0); break;
	case QA_PLANT: Drac_ActSet("Plant", 0.9, 1); Drac_ActBlow(0, 0.6, 0.6, 0); break;
	case QA_HOLD: Drac_ActSet("PlantHold", 1, 0); da_loop = TRUE; break;
	case QA_DOWN: Drac_ActSet("Kneel", 1.2, 0); break;
	case QA_UP: Drac_ActSet("Kneel", 1.0, 0); break; // backwards (cl_dracula.qc)
	case QA_SALUTE: Drac_ActSet("Salute", 3, 0); break;
	case QA_QUIET: Drac_ActSet("Idle", 1, 0); da_loop = TRUE; break;
	default: Drac_ActSet("Idle", 1, 0); da_loop = TRUE; break;
	}
};
#define DRAC_VIAL_FLY 0.7 // seconds from Quazzon's hand to the pool

// The part of the clip, 0 .. 1, that belongs to t seconds into the move Drac_Act was asked for: straight between the blows
float(float act, float t) Drac_ClipPart =
{
	float k, t0 = 0, c0 = 0;

	if (act == DA_HELLFIRE) // one throw after the other
	{
		k = bound(0, floor((t - 0.4) / DRAC_FAN_EVERY), 2);
		t0 = DRAC_FAN_FIRST + DRAC_FAN_EVERY * k; // this fan leaves his hands
		if (t < t0)
			return bound(0, 1 - (t0 - t) / 1.0, 1) * da_c[0];
		return bound(0, da_c[0] + (t - t0) / 0.5 * (1 - da_c[0]), 1);
	}
	if (act == QA_UP)
		return bound(0, 1 - t / da_len, 1);
	for (k = 0; k < da_n; k++)
	{
		if (t < da_t[k])
			return c0 + (da_c[k] - c0) * bound(0, (t - t0) / max(0.01, da_t[k] - t0), 1);
		t0 = da_t[k];
		c0 = da_c[k];
	}
	return c0 + (1 - c0) * bound(0, (t - t0) / max(0.01, da_len - t0), 1);
};

// ---- the room
vector dr_org;            // middle of the floor
float dr_yaw;
vector dr_ax, dr_ay;      // its directions
float dr_pillar;          // half a pillar, measured by the server
float dr_ownfires;        // the map has its own braziers there
vector dr_brazier[DRAC_BRAZIERS];

void(vector org, float yaw) Drac_Room =
{
	dr_org = org;
	dr_yaw = yaw;
	yaw = yaw * (M_PI / 180);
	dr_ax = [cos(yaw), sin(yaw), 0];
	dr_ay = [0 - sin(yaw), cos(yaw), 0];
};
vector(float x, float y) Drac_World = { return dr_org + dr_ax * x + dr_ay * y; };
vector(vector p) Drac_Local =
{
	vector d = p - dr_org;
	return [d * dr_ax, d * dr_ay, d_z];
};
vector(float k) Drac_PillarPos =
{
	if (k == 0) return Drac_World(DRAC_PX, DRAC_PY);
	if (k == 1) return Drac_World(0 - DRAC_PX, DRAC_PY);
	if (k == 2) return Drac_World(0 - DRAC_PX, 0 - DRAC_PY);
	return Drac_World(DRAC_PX, 0 - DRAC_PY);
};
// They go out in this order, so the last two are across the room from each other
void() Drac_DefaultBraziers =
{
	dr_brazier[0] = Drac_World(200, 460);
	dr_brazier[1] = Drac_World(-200, -460);
	dr_brazier[2] = Drac_World(200, -460);
	dr_brazier[3] = Drac_World(-200, 460);
};
float(float k) Drac_Bit = { return (k == 0) ? 1 : (k == 1) ? 2 : (k == 2) ? 4 : 8; };

// margin: this far inside the walls. Also used to keep places inside the room
float(vector p, float margin) Drac_Inside =
{
	vector l = Drac_Local(p);
	if (fabs(l_x) > DRAC_HX - margin)
		return FALSE;
	if (fabs(l_y) > DRAC_HY - margin)
		return FALSE;
	return (l_z > -90 && l_z < 760);
};
vector(vector p, float margin) Drac_Clamp =
{
	vector l = Drac_Local(p);
	return Drac_World(bound(margin - DRAC_HX, l_x, DRAC_HX - margin), bound(margin - DRAC_HY, l_y, DRAC_HY - margin));
};

float(vector v) Drac_Flat = { v_z = 0; return vlen(v); }; // length on the floor
float(vector v) Drac_YawOf = { return anglemod(atan2(v_y, v_x) * (180 / M_PI)); };
vector(float yaw) Drac_Dir =
{
	yaw = yaw * (M_PI / 180);
	return [cos(yaw), sin(yaw), 0];
};

// ---- where somebody is on the way that was sent (DF_MOVE)
.vector d_from, d_to;
.float d_mv_t0, d_speed;
.float d_arc;       // a leap: this high in the middle
.float d_face;      // looks this way
vector(entity e, float t) Drac_MovePos =
{
	vector d = e.d_to - e.d_from;
	float len = vlen(d), u;
	if (len < 0.5 || e.d_speed <= 0)
		return e.d_to;
	u = bound(0, (t - e.d_mv_t0) * e.d_speed / len, 1);
	d = e.d_from + d * u;
	if (e.d_arc)
		d_z += e.d_arc * 4 * u * (1 - u);
	return d;
};

// ---- the running move
.float d_who;       // 0 the Count, 1 Quazzon
.float d_mode;      // DM_*
.float d_form;      // 0 the Count, 1 the Beast
.float d_phase;     // 1 .. 3
.float d_act;
.float d_act_t0;
.float d_act_yaw;   // where he looked when it began
.vector d_act_org;  // where he stood
.vector d_aim;
.float d_act_n;     // which way the breath turns, how big the dome is
.float d_act_hit;   // the first Eclipse takes longer: when its blow lands, 0 = as in Drac_Act
.float d_pillars;   // bits: these are cracked
.float d_fires;     // bits: these braziers burn

#define DS_NONE 0
#define DS_CIRCLE 1
#define DS_CONE 2
#define DS_RING 3
#define DS_LIGHTS 4 // everywhere but in the light of a brazier
#define DS_DOME 5   // everywhere but in the dome
float ds_kind;
vector ds_org;
float ds_yaw, ds_half; // cone
float ds_r0, ds_r1;

// The shape of the running move of e on the floor
void(entity e) Drac_Shape =
{
	ds_kind = DS_NONE;
	ds_org = e.d_act_org;
	ds_yaw = e.d_act_yaw;
	ds_half = 180;
	ds_r0 = ds_r1 = 0;
	switch (e.d_act)
	{
	case DA_CLAW: ds_kind = DS_CONE; ds_half = 60; ds_r1 = 140; break;
	case DA_AMBUSH: ds_kind = DS_CONE; ds_half = 65; ds_r1 = 155; break;
	case DA_COMBO: ds_kind = DS_CONE; ds_half = 55; ds_r1 = 155; break;
	case DA_SWEEP: ds_kind = DS_CONE; ds_half = 78; ds_r1 = 300; break;
	case DA_SLAM: ds_kind = DS_CIRCLE; ds_org = e.d_act_org + Drac_Dir(e.d_act_yaw) * 130; ds_r1 = 240; break;
	case DA_STOMP: ds_kind = DS_CIRCLE; ds_r1 = 175; break;
	case DA_TRANSFORM: ds_kind = DS_CIRCLE; ds_r1 = 420; break;
	case DA_FALL: ds_kind = DS_CIRCLE; ds_org = e.d_aim; ds_r1 = DRAC_DIVE_R; break;
	case DA_BATSTORM: ds_kind = DS_RING; ds_r0 = DRAC_BATS_R0; ds_r1 = DRAC_BATS_R1; break;
	case DA_ROAR: ds_kind = DS_LIGHTS; ds_r1 = DRAC_FIRELIGHT; break;
	case DA_ECLIPSE: ds_kind = DS_DOME; ds_org = e.d_aim; ds_r1 = e.d_act_n; break;
	}
	ds_org_z = dr_org_z;
};
float(vector p, float fires) Drac_InFirelight =
{
	float k;
	for (k = 0; k < DRAC_BRAZIERS; k++)
	{
		if (!(fires & Drac_Bit(k)))
			continue;
		if (Drac_Flat(p - dr_brazier[k]) <= DRAC_FIRELIGHT)
			return TRUE;
	}
	return FALSE;
};
// Do these feet stand where it hits? (fires: which braziers burn). Call Drac_Shape first
float(vector p, float fires) Drac_InShape =
{
	vector d = p - ds_org;
	float dist;
	if (ds_kind == DS_NONE)
		return FALSE;
	if (ds_kind == DS_LIGHTS)
		return !Drac_InFirelight(p, fires);
	d_z = 0;
	dist = vlen(d);
	if (ds_kind == DS_DOME)
		return (dist > ds_r1);
	if (dist > ds_r1 || dist < ds_r0)
		return FALSE;
	if (ds_kind == DS_CONE && dist > 40)
		return (fabs(angle_diff(ds_yaw, Drac_YawOf(d))) <= ds_half);
	return TRUE;
};

float(float fan) Drac_FanBalls = { return (fan == 1) ? 6 : 7; }; // the gaps of the second fan are where the first had its balls
float(float yaw, float fan, float ball) Drac_FanYaw = { return anglemod(yaw + (ball - (Drac_FanBalls(fan) - 1) * 0.5) * DRAC_FAN_ANGLE); };
float(entity e, float t) Drac_BreathYaw = // the middle of the fire, t seconds into the move
{
	float u = bound(0, (t - DRAC_BREATH_FROM) / (DRAC_BREATH_TO - DRAC_BREATH_FROM), 1) - 0.5;
	return anglemod(e.d_act_yaw + (e.d_act_n ? u : 0 - u) * DRAC_BREATH_SWING);
};
float(float n) Drac_DomeR =
{
	if (n <= 0) return 220;
	if (n == 1) return 190;
	if (n == 2) return 165;
	if (n == 3) return 145;
	if (n == 4) return 130;
	return 120;
};
float(float age) Drac_PoolR = // full grown after DRAC_POOL_GROW, dries up in the last second and a half
{
	return (DRAC_POOL_R0 + (DRAC_POOL_R - DRAC_POOL_R0) * bound(0, age / DRAC_POOL_GROW, 1)) * bound(0, (DRAC_POOL_TIME - age) / 1.5, 1);
};
float(float n) Drac_Marks = { return (n >= 8) ? 3 : (n >= 5) ? 2 : 1; }; // players in the fight -> marks

// ---- the bodies: a line up the middle with a thickness, for blows, arrows and spells
float(float form) Drac_Thick = { return form ? 66 : 15; };
float(float form) Drac_Tall = { return form ? 185 : 68; };
vector(vector org, float form, vector p) Drac_Nearest =
{
	float r = Drac_Thick(form);
	vector q = org, d;
	q_z = bound(org_z + min(r, 30), p_z, org_z + Drac_Tall(form) - r * 0.5);
	d = p - q;
	if (vlen(d) <= r)
		return p;
	return q + normalize(d) * r;
};

// ---- what they say. The Count: polite, dry, never loud
#define DL_LATE 1
#define DL_PLACES 2
#define DL_STAND 3
#define DL_AGAIN 4     // .. 7
#define DL_BLINK 8
#define DL_FIRE 9
#define DL_MARK 10     // .. 12
#define DL_POOLS 13
#define DL_COURT 14
#define DL_BITE 15
#define DL_BATS 16
#define DL_SONG 17
#define DL_PARRY 18
#define DL_BEAST 19
#define DL_DAUGHTER 20
#define DL_ECLIPSE 21  // .. 23
#define DL_ENRAGE 24
#define DL_STAY 25     // .. 28
#define DL_WIPE 29     // .. 31
#define DL_KNEEL 32
#define DL_KNEEL2 33
#define DL_DAWN 34
#define DL_DOWN 35
#define DL_HIGH 36
#define QL_DOOR 40
#define QL_ASK 41
#define QL_DOME 42     // .. 44
#define QL_DOWN 45
#define QL_DOWN2 46
#define QL_UP 47       // .. 49
#define QL_VIAL 50     // .. 51
#define QL_YOURS 52
#define QL_YOURS2 53
#define QL_HUH 54
#define QL_OUT 55
#define QL_GO 56

string(float i) Drac_Line =
{
	switch (i)
	{
	case DL_LATE: return "You are late. I expected the smith.";
	case DL_PLACES: return "Forty places are laid downstairs, and you walked straight past them.";
	case DL_STAND: return "As you wish. I shall stand.";
	case 4: return "You again. The room is still warm.";
	case 5: return "I have had the floor done since.";
	case 6: return "How many of you are there left?";
	case 7: return "Do come in. You know where everything is.";
	case DL_BLINK: return "Do turn round.";
	case DL_FIRE: return "You look cold. Allow me.";
	case 10: return "That one. The others may step back.";
	case 11: return "I have made my choice. Pray do not crowd it.";
	case 12: return "Hold still. It is only your own blood.";
	case DL_POOLS: return "Mind the floor.";
	case DL_COURT: return "My household. They have not eaten.";
	case DL_BITE: return "Closer, please.";
	case DL_BATS: return "They are only curious.";
	case DL_SONG: return "She was just coming to the good part.";
	case DL_PARRY: return "Well. Somebody taught you that.";
	case DL_BEAST: return "Enough manners.";
	case DL_DAUGHTER: return "He had the stake in his hand that night. I asked after his daughter.";
	case 21: return "Midnight, I think.";
	case 22: return "And once more, without the light.";
	case 23: return "I never tire of this part.";
	case DL_ENRAGE: return "Four minutes to sunrise. It is always four minutes to sunrise.";
	case 25: return "Stay. There is always a room.";
	case 26: return "I shall have your things sent up.";
	case 27: return "Another one for the east wing.";
	case 28: return "Somebody will show you where you sleep.";
	case 29: return "And it is quiet again.";
	case 30: return "Leave the door. The next ones will want it open.";
	case 31: return "Such a pity. We were nearly acquainted.";
	case DL_KNEEL: return "So. The smith, and his friends.";
	case DL_KNEEL2: return "Go on, then. One does not keep the morning waiting.";
	case DL_DAWN: return "Ah. So that is what it looks like.";
	case DL_DOWN: return "Do stay down. It suits you.";
	case DL_HIGH: return "Not on the furniture.";
	case QL_DOOR: return "I built that door. I know where it breaks!";
	case QL_ASK: return "Ask me again.";
	case 42: return "Behind the hammer! All of you!";
	case 43: return "Here! To me! Closer than that!";
	case 44: return "Squeeze in! It burns, it doesn't bite!";
	case QL_DOWN: return "My knee! Somebody give me a hand up!";
	case QL_DOWN2: return "Any time! The floor's cold!";
	case 47: return "Good hands, those. Where was I.";
	case 48: return "Much obliged. Stand back.";
	case 49: return "Still got it. Most of it.";
	case 50: return "Salt and silver! Costs a fortune!";
	case 51: return "That was my good bottle!";
	case QL_YOURS: return "Four hundred years I wanted that blow.";
	case QL_YOURS2: return "Take it. You bled for it.";
	case QL_HUH: return "Huh.";
	case QL_OUT: return "It's gone out. ... Good.";
	case QL_GO: return "I want to see it come up.";
	}
	return "";
};
float(float i) Drac_LineTime = { return 1.7 + strlen(Drac_Line(i)) * 0.052; }; // seconds it stays

#ifdef SSQC
// for the rest of the combat code (sv_giants.qc hands these on for .dracula)
.float dracula;
vector(entity g, vector p) Dracula_Near;
float(entity g) Dracula_Soft;
void(entity g, entity by, float dmg) Dracula_Struck;
void(entity g) Dracula_Rewards;
entity(vector a, vector b, float pad) Dracula_Trace;
void() Dracula_Reset;
void() Dracula_Leaves; // self: about to be saved and gone (sv_player.qc)
#endif
