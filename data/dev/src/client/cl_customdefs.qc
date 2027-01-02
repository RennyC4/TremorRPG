//Various globals that are used in this FTEQW example are defined here, they are not used by the engine itself

#pragma warning disable Q302
#pragma warning disable F302

vector cursor_pos; /* Current mouse cursor position, updated in csqc_inputevent */
float g_width, g_height; /* Globals for screen width and height */

//Menu stuff
float in_menu; //what menu are we in
float time_in_menu;

// for keybinding
float active_bind_index;
float menu_click_held;

const float MENU_NONE = 0;
const float MENU_MAIN = 1;
const float MENU_JOIN = 2;
const float MENU_SETTINGS = 4;
const float MENU_BUY = 8;
const float MENU_HOST = 16;
const float MENU_PREGAME = 32;
const float MENU_POSTGAME = 64;

float in_input_box;
float input_cursor;

vector campos;
vector camang;

entity localplayer;

vector() readvector =
{
	vector r = '0 0 0';
	r_x = readcoord();
	r_y = readcoord();
	r_z = readcoord();
	return r;
};

// Monster attack clip restarts
.float attack_seq;
.float attack_restart;

// Local attack prediction: a swing only counts once the server has started it
.float attack_confirm_base;  // server melee_finished when the attack was sent
.float attack_confirm_until; // drop the predicted swing if the server hasn't started it by then
.float attack_confirmed;
.float attack_sprint_fast; // latched at swing start: sprint melee clip plays 1.33x

// Other players' attack clips
.float seen_melee_finished; // last melee_finished seen, a change means a new attack
.float attack_cycle;        // length of that attack, the clip is played over it

//
// Distance fade at the network culling edge (2026-12-03)
//
// The server stops sending entities past a distance (tremor_sv_netcull_dist for players / monsters / allies / arrows,
// tremor_sv_netcull_scenery_dist for NPCs, trees, ores, torches, decor ... see Net_InRange in sv_customdefs.qc).
// Both distances arrive as stats. Instead of popping in and out at that edge, entities fade over the last
// NET_FADE_BAND units, so they're already invisible when the server adds or removes them.
//

#define STAT_NETCULL_DIST 109 // must match sv_customdefs.qc
#define STAT_NETCULL_SCENERY 110
#define NET_FADE_BAND 400
#define NET_CLASS_DYNAMIC 0
#define NET_CLASS_SCENERY 1
#define NET_SCENERY_FALLBACK 4000 // only used before the server's stats arrive (tremor_sv_netcull_scenery_dist default)

.float net_fade; // this frame's fade factor, used for attachments (Skeleton_ObjectDraw)

// 1 = fully visible, 0 = at / past the culling edge
float draw_distance_now; // DrawDistance() this frame, 0 = no limit
float(entity e, float netclass) Net_FadeFactor =
{
	if (e == localplayer)
		return 1;

	// Stats: the distance, -1 = that cull is off on the server, 0 = stats haven't arrived yet
	float cull = getstatf(STAT_NETCULL_SCENERY);
	if (!cull)
		cull = NET_SCENERY_FALLBACK;

	if (netclass == NET_CLASS_DYNAMIC)
	{
		float dyn = getstatf(STAT_NETCULL_DIST);
		if (dyn > 0 && (cull < 0 || dyn < cull))
			cull = dyn;
	}

	if (draw_distance_now > 0) // Settings, Draw Distance: fade out before the far clip plane cuts it
		if (cull < 0 || cull > draw_distance_now)
			cull = draw_distance_now;

	if (cull < 0)
		return 1; // not culled by the server, nothing to fade

	float band = min(NET_FADE_BAND, cull * 0.25);
	return bound(0, (cull - vlen(e.origin - vPlayerOrigin)) / band, 1);
};

// An alpha value scaled by a fade factor. alpha 0 means "opaque" to the engine, so it is treated as 1,
// and the result never reaches 0 (which would turn it opaque again).
float(float base, float fade) Net_FadedAlpha =
{
	if (fade >= 1)
		return base;
	if (!base)
		base = 1;
	return max(base * fade, 0.002);
};

// addentity() with the fade applied, without changing the entity's own alpha
void(entity e, float fade) Net_AddEntityFaded =
{
	if (fade <= 0)
		return; // past the edge: don't draw at all

	if (fade >= 1)
	{
		addentity(e);
		return;
	}

	float a = e.alpha;
	e.alpha = Net_FadedAlpha(a, fade);
	addentity(e);
	e.alpha = a;
};

//
// Skinned body armor
//
// Body armor models are skinned to a copy of the wearer's rig (same bones, same order), so they are
// drawn with the wearer's own skeleton object and bend with the spine, shoulders and hips instead of
// riding the Spine2 bone rigidly. Each body model has its own rig, so the armor must be the one built
// for the wearer's model.
//

string(string itemname) Helmet_ModelPath; // enums.qc

// Tier helmets have a female version shaped round the hair bun (dev/tools/tiers/fit_helmets.py)
string(string itemname, float female) Helmet_GearModel =
{
	string mdl = Helmet_ModelPath(itemname);
	if (female && mdl != "")
	{
		if (itemname != "Bandit Hood")
			return strcat(substring(mdl, 0, -5), "_f.glb");
	}
	return mdl;
};

string(entity e) Whip_Model; // cl_whip.qc
float(entity e, float fresh) Whip_Clip;
void() Whip_Precache;

// Ascendant gear wears recoloured Reaper/Bloodforged models until Claude replaces
// the set (Jeremy, 2027-01-01): model paths stay swappable in the tier functions
// below, the crimson colormod is what tells it apart in the meantime.
vector(string itemname) Gear_Tint =
{
	if (itemname != "")
	{
		if (substring(itemname, 0, 10) == "Ascendant ")
			return '1.35 0.45 0.5';
		if (substring(itemname, 0, 7) == "Harrow ") // recoloured Nightsteel, level 70: rust and barley over black iron
			return '1.3 0.85 0.55';
	}
	return '1 1 1';
};

// Tier swords, daggers, shields, bows: <kind>_<tier>.glb (dev/tools/tiers/make_weapons.py), else the base model
string(string itemname, string kind, string basemodel) Gear_HandModel =
{
	string tier = "";
	if (substring(itemname, 0, 5) == "Iron ")
		tier = "_iron";
	if (substring(itemname, 0, 6) == "Steel ")
		tier = "_steel";
	if (substring(itemname, 0, 8) == "Mithril ")
		tier = "_mithril";
	if (substring(itemname, 0, 9) == "Sunstone ")
		tier = "_sunstone";
	if (substring(itemname, 0, 8) == "Drowned ") // dungeon bosses (dev/tools/tiers/make_dungeon_weapons.py)
		tier = "_drowned";
	if (substring(itemname, 0, 8) == "Sunless ")
		tier = "_sunless";
	if (substring(itemname, 0, 6) == "Titan ") // the Titan's Forge, level 50
		tier = "_titan";
	if (substring(itemname, 0, 7) == "Aether ") // Aetherion, level 60
		tier = "_aether";
	if (substring(itemname, 0, 11) == "Cinderfang ") // the three giants, level 90 (dev/tools/tiers/make_giants.py)
		tier = "_cinderfang";
	if (substring(itemname, 0, 12) == "Hillbreaker ")
		tier = "_hillbreaker";
	if (substring(itemname, 0, 9) == "Starfall ")
		tier = "_starfall";
	if (substring(itemname, 0, 7) == "Harrow ") // level 70, recoloured Nightsteel for now (paths stay swappable)
		tier = "_nightsteel";
	if (substring(itemname, 0, 11) == "Nightsteel ") // the Duskmarch, level 80 and 95, and its single pieces (dev/tools/tiers/make_dusk_gear.py)
		tier = "_nightsteel";
	if (substring(itemname, 0, 12) == "Bloodforged ")
		tier = "_bloodforged";
	if (substring(itemname, 0, 10) == "Ascendant ") // recoloured Bloodforged for now
		tier = "_bloodforged";
	if (itemname == "Emberlash Whip")
		tier = "_emberlash";
	if (itemname == "Bloodline Whip")
		tier = "_bloodline";
	if (itemname == "Gatekeeper Maul")
		tier = "_gatekeeper";
	if (itemname == "Firebeard Maul")
		tier = "_firebeard";
	if (itemname == "Minute Hand")
		tier = "_minutehand";
	if (itemname == "Mircalla Dagger")
		tier = "_mircalla";
	if (itemname == "Stakewall Shield")
		tier = "_stakewall";
	if (tier == "")
		return basemodel;
	return strcat("models/", kind, tier, ".glb");
};

// Body armor model for a tier: Padded = <piece>0, the others <piece>_<tier> (dev/tools/tiers/make_tiers.py)
string(string itemname, string piece, string sfx) Gear_TierModel =
{
	string tier = "";
	if (substring(itemname, 0, 5) == "Iron ")
		tier = "_iron";
	if (substring(itemname, 0, 6) == "Steel ")
		tier = "_steel";
	if (substring(itemname, 0, 8) == "Mithril ")
		tier = "_mithril";
	if (substring(itemname, 0, 9) == "Sunstone ")
		tier = "_sunstone";
	if (substring(itemname, 0, 6) == "Titan ") // the Titan's Forge, level 50
		tier = "_titan";
	if (substring(itemname, 0, 7) == "Aether ") // Aetherion, level 60
		tier = "_aether";
	if (substring(itemname, 0, 7) == "Harrow ") // level 70, recoloured Nightsteel for now
		tier = "_nightsteel";
	if (substring(itemname, 0, 11) == "Nightsteel ") // the Duskmarch
		tier = "_nightsteel";
	if (substring(itemname, 0, 12) == "Bloodforged ") // Castle Dracula
		tier = "_bloodforged";
	if (itemname == "Stitched Gloves")
		tier = "_stitched";
	if (substring(itemname, 0, 8) == "Pitborn ") // the Herald's gear, War Games (dev/tools/tiers/make_wargames.py)
		tier = "_pitborn";
	if (substring(itemname, 0, 7) == "Reaper ")
		tier = "_reaper";
	if (substring(itemname, 0, 10) == "Ascendant ") // recoloured Reaper for now
		tier = "_reaper";
	if (tier == "")
		tier = "0";
	return strcat("models/", piece, tier, sfx, ".glb");
};

// The armor model for this armor on this body model, or "" if there's none to draw
string(string armorname, float bodymodel) Armor_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);

	if (armorname == "Padded Armor" || armorname == "Iron Armor" || armorname == "Steel Armor" || armorname == "Mithril Armor" || armorname == "Sunstone Armor" || armorname == "Titan Armor" || armorname == "Aether Armor" || armorname == "Harrow Armor" || armorname == "Nightsteel Armor" || armorname == "Bloodforged Armor" || armorname == "Pitborn Armor" || armorname == "Reaper Armor" || armorname == "Ascendant Armor")
	{
		if (body == "models/player_m.glb")
			return Gear_TierModel(armorname, "armor", "");
		if (body == "models/player_f.glb")
			return Gear_TierModel(armorname, "armor", "_f");
	}
	return ""; // unknown armor or a body without a matching rig
};

// Greaves (2026-12-07): leg armor, skinned to the body rig the same way (Armor_Pose).
// The greaves model for these greaves on this body model, or "" if there's none to draw
string(string greavesname, float bodymodel) Greaves_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);

	if (greavesname == "Padded Greaves" || greavesname == "Iron Greaves" || greavesname == "Steel Greaves" || greavesname == "Mithril Greaves" || greavesname == "Sunstone Greaves" || greavesname == "Titan Greaves" || greavesname == "Aether Greaves" || greavesname == "Harrow Greaves" || greavesname == "Nightsteel Greaves" || greavesname == "Bloodforged Greaves" || greavesname == "Pitborn Greaves" || greavesname == "Reaper Greaves" || greavesname == "Ascendant Greaves")
	{
		if (body == "models/player_m.glb")
			return Gear_TierModel(greavesname, "greaves", "");
		if (body == "models/player_f.glb")
			return Gear_TierModel(greavesname, "greaves", "_f");
	}
	return "";
};

// Boots (2026-12-07): skinned to the body rig the same way as the greaves (Armor_Pose).
// The boots model for these boots on this body model, or "" if there's none to draw
string(string bootsname, float bodymodel) Boots_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);

	if (bootsname == "Padded Boots" || bootsname == "Iron Boots" || bootsname == "Steel Boots" || bootsname == "Mithril Boots" || bootsname == "Sunstone Boots" || bootsname == "Titan Boots" || bootsname == "Aether Boots" || bootsname == "Harrow Boots" || bootsname == "Nightsteel Boots" || bootsname == "Bloodforged Boots" || bootsname == "Pitborn Boots" || bootsname == "Reaper Boots" || bootsname == "Ascendant Boots")
	{
		if (body == "models/player_m.glb")
			return Gear_TierModel(bootsname, "boots", "");
		if (body == "models/player_f.glb")
			return Gear_TierModel(bootsname, "boots", "_f");
	}
	return "";
};

// Shoulders (2026-12-07): shoulder pads, skinned to the body rig the same way (Armor_Pose).
// The shoulders model for these shoulders on this body model, or "" if there's none to draw
string(string shouldersname, float bodymodel) Shoulders_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);

	if (shouldersname == "Padded Shoulders" || shouldersname == "Iron Shoulders" || shouldersname == "Steel Shoulders" || shouldersname == "Mithril Shoulders" || shouldersname == "Sunstone Shoulders" || shouldersname == "Titan Shoulders" || shouldersname == "Aether Shoulders" || shouldersname == "Harrow Shoulders" || shouldersname == "Nightsteel Shoulders" || shouldersname == "Bloodforged Shoulders" || shouldersname == "Pitborn Shoulders" || shouldersname == "Reaper Shoulders" || shouldersname == "Ascendant Shoulders")
	{
		if (body == "models/player_m.glb")
			return Gear_TierModel(shouldersname, "shoulders", "");
		if (body == "models/player_f.glb")
			return Gear_TierModel(shouldersname, "shoulders", "_f");
	}
	return "";
};

// Gloves (2026-12-07): hands and forearms, skinned to the body rig the same way (Armor_Pose).
// The gloves model for these gloves on this body model, or "" if there's none to draw
string(string glovesname, float bodymodel) Gloves_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);

	if (glovesname == "Padded Gloves" || glovesname == "Iron Gloves" || glovesname == "Steel Gloves" || glovesname == "Mithril Gloves" || glovesname == "Sunstone Gloves" || glovesname == "Titan Gloves" || glovesname == "Aether Gloves" || glovesname == "Harrow Gloves" || glovesname == "Nightsteel Gloves" || glovesname == "Bloodforged Gloves" || glovesname == "Pitborn Gloves" || glovesname == "Reaper Gloves" || glovesname == "Stitched Gloves" || glovesname == "Ascendant Gloves")
	{
		if (body == "models/player_m.glb")
			return Gear_TierModel(glovesname, "gloves", "");
		if (body == "models/player_f.glb")
			return Gear_TierModel(glovesname, "gloves", "_f");
	}
	return "";
};

// Capes (2026-12-07): one cloth model fits both body rigs (cl_cloth.qc maps it onto the wearer).
// The model for this cape, or "" if there's none to draw
string(string capename) Cape_Model =
{
	if (capename == "Tattered Cape")
		return "models/cape0.glb";
	// dev/tools/cloth/make_capes.py: same cloth bones as cape0
	if (capename == "Wool Cape")
		return "models/cape_wool.glb";
	if (capename == "Wolf Pelt Cape")
		return "models/cape_wolfpelt.glb";
	if (capename == "Spidersilk Cape")
		return "models/cape_spidersilk.glb";
	if (capename == "Drowned Cape")
		return "models/cape_drowned.glb";
	if (capename == "Knight Cape")
		return "models/cape_knight.glb";
	if (capename == "Frostweave Cape")
		return "models/cape_frostweave.glb";
	if (capename == "Gravelord Cape")
		return "models/cape_gravelord.glb";
	if (capename == "Sunfire Cape")
		return "models/cape_sunfire.glb";
	if (capename == "Raven Cape")
		return "models/cape_raven.glb";
	if (capename == "Titanforged Cape")
		return "models/cape_titan.glb";
	if (capename == "Huntsman Cape")
		return "models/cape_huntsman.glb";
	if (capename == "Cape of the Count")
		return "models/cape_count.glb";
	if (capename == "Cinderwing Cape")
		return "models/cape_cinderwing.glb";
	if (capename == "Ascendant Cape") // recoloured Count cape for now
		return "models/cape_count.glb";
	return "";
};

// Pose an armor entity with its wearer's skeleton. FALSE if it can't be drawn this frame.
// The skeleton object belongs to the wearer: never skel_delete it through the armor entity.
float(entity armor, entity wearer, string mdl, string itemname) Armor_Pose =
{
	if (mdl == "" || !wearer.skeletonindex)
		return FALSE;

	if (armor.model != mdl)
		setmodel(armor, mdl);
	armor.colormod = Gear_Tint(itemname);
	armor.skeletonindex = wearer.skeletonindex;
	armor.origin = wearer.origin;
	armor.angles = wearer.angles;
	armor.scale = wearer.scale;
	return TRUE;
};

//
// Hair (2026-12-27)
//
// The bodies are bald. The hair is a model skinned to the same rig (dev/tools/hair), drawn with the wearer's skeleton like
// the armor and coloured by the same .glowmod. The files have no animations of their own.
//
.entity hair_vfx;
string(float i, float female, string helmet) Appearance_HairModel; // enums.qc

// "" = no hair to draw. helmet: the one that is shown on this character, "" if none is
string(float bodymodel, float style, string helmet) Hair_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);
	if (helmet == "Lexxi Crown") // an open crown: the hair stays
		helmet = "";

	if (body == "models/player_m.glb")
		return Appearance_HairModel(style, FALSE, helmet);
	if (body == "models/player_f.glb")
		return Appearance_HairModel(style, TRUE, helmet);
	return ""; // monsters, NPCs: theirs is part of the model
};

// Beards and make-up (2027-01-02): a model over the face, drawn like the hair. style: .hairstyle, the face is in it (enums.qc)
.entity face_vfx;
string(float i, float female, string helmet) Appearance_FaceModel; // enums.qc
string(float bodymodel, float style, string helmet) Face_SkinnedModel =
{
	string body = modelnameforindex(bodymodel);
	if (helmet == "Lexxi Crown")
		helmet = "";

	if (body == "models/player_m.glb")
		return Appearance_FaceModel(style, FALSE, helmet);
	if (body == "models/player_f.glb")
		return Appearance_FaceModel(style, TRUE, helmet);
	return "";
};

//
// Blinking (2026-12-08)
//
// The player models' eyes are painted on the texture: there are no eyelid bones or shape keys. A blink
// draws an eyelid patch over each eye for a moment, half closed then closed then half closed again.
// The patches (models/eyelids1_*.glb half closed, eyelids2_*.glb closed) are skinned to a copy of the
// body rig like the armor, so they are drawn with the wearer's own skeleton (Armor_Pose) and follow the
// head in every clip. They sit 1.2 mm off the face and are only drawn during the blink.
//
// tremor_blink: 1 = on, 0 = off. tremor_blink_dist: other players further than this don't blink (0 = no limit).
var float autocvar_tremor_blink = 1;
var float autocvar_tremor_blink_dist = 1500;

.entity eyelid_vfx; // the eyelid patch, drawn only during a blink
.float blink_next;  // time the next blink starts
.float blink_start; // time the current blink started, 0 = none

const float BLINK_CLOSING = 0.04; // seconds half closed on the way down
const float BLINK_CLOSED = 0.06;  // seconds closed
const float BLINK_OPENING = 0.07; // seconds half closed on the way up

// The eyelid model for this body model and blink stage (1 = half closed, 2 = closed), "" if it has none
string(float bodymodel, float stage) Eyelids_Model =
{
	string body = modelnameforindex(bodymodel);

	if (body == "models/player_m.glb")
	{
		if (stage >= 2)
			return "models/eyelids2_m.glb";
		return "models/eyelids1_m.glb";
	}
	if (body == "models/player_f.glb")
	{
		if (stage >= 2)
			return "models/eyelids2_f.glb";
		return "models/eyelids1_f.glb";
	}
	return ""; // other models: no eyelids
};

// This character's blink stage now: 0 = eyes open, 1 = half closed, 2 = closed.
// A blink every 2 to 6.5 seconds at random, now and then a double blink.
float(entity e) Blink_Stage =
{
	float t;
	float blen = BLINK_CLOSING + BLINK_CLOSED + BLINK_OPENING;

	if (autocvar_tremor_blink <= 0)
		return 0;

	// First time, or the clock went back (new map): the first blink comes a little later, at random
	if (!e.blink_next || e.blink_next > time + 10 || e.blink_start > time)
	{
		e.blink_start = 0;
		e.blink_next = time + 0.5 + random() * 4;
	}

	if (time >= e.blink_next)
	{
		e.blink_start = e.blink_next;
		if (random() < 0.15)
			e.blink_next = e.blink_start + 0.3 + random() * 0.15; // double blink
		else
			e.blink_next = e.blink_start + 2 + random() * 4.5;

		// Not looked at for a while (or a long frame): don't play a blink that is already over
		if (time - e.blink_start >= blen)
		{
			e.blink_start = 0;
			if (e.blink_next <= time)
				e.blink_next = time + 0.5 + random() * 4;
		}
	}

	if (!e.blink_start)
		return 0;
	t = time - e.blink_start;
	if (t < 0)
		return 0;
	if (t < BLINK_CLOSING)
		return 1;
	if (t < BLINK_CLOSING + BLINK_CLOSED)
		return 2;
	if (t < blen)
		return 1;
	return 0;
};

//
// Draw distance (2026-12-25): the far clip plane of the main view on the overworld, Settings menu, Draw Distance.
// The engine also skips the terrain sections past it. The default must match m_menu.qc and default.cfg.
//

var float autocvar_tremor_draw_distance = 10240;

// Auto (2026-12-26): the draw distance follows the frame rate instead of the slider. The target is the Framerate slider
// (cl_maxfps). Too slow: pulled in quickly. On target: let out again bit by bit, and not past the point where it was too
// slow the last time until a while later, so it doesn't swing back and forth. When the draw distance is down
// to about half, the grass is drawn less far as well (that saves the most on the graphics card).
//   tremor_draw_auto      1 = on (Settings, the Auto box next to Draw Distance), 0 = the slider (default)
//   tremor_draw_auto_now  the distance in use, for the Settings page. Not a setting
#define DRAWAUTO_MIN 4096
#define DRAWAUTO_MAX 16384
#define DRAWAUTO_GRASS_MIN 0.35   // least share of the chosen grass distance
#define DRAWAUTO_STEP 0.5         // seconds between decisions
var float autocvar_tremor_draw_auto = 0;

float draw_auto_dist;     // where it is heading
float draw_auto_cur;      // in use, eases to draw_auto_dist so nothing pops
var float draw_auto_grass = 1;
float draw_auto_ceiling;  // too slow at this distance the last time ...
float draw_auto_ceiling_until; // ... don't try it again before this
float draw_auto_frames, draw_auto_since, draw_auto_good;
float draw_auto_shown, draw_auto_grass_set;
float draw_auto_reach;       // best this machine does with the shortest view, when that is under the target (vsync on
float draw_auto_reach_until; // a slower monitor, or a slow processor): aim for this instead, until then
float draw_auto_atmin;

// Once per rendered frame on the overworld (CSQC_UpdateView)
void() DrawAuto_Frame =
{
	if (!draw_auto_grass_set)
	{
		draw_auto_grass_set = 1;
		registercvar("tremor_grass_autoscale", "1");
		registercvar("tremor_draw_auto_now", "0");
	}
	if (autocvar_tremor_draw_auto <= 0 || substring(world.model, -3, 3) != "hmp")
	{
		if (draw_auto_cur)
		{
			draw_auto_cur = 0;
			draw_auto_grass = 1;
			cvar_set("tremor_grass_autoscale", "1");
		}
		draw_auto_frames = 0;
		draw_auto_since = cltime;
		return;
	}
	if (!draw_auto_cur) // just switched on: start from the slider
	{
		draw_auto_cur = draw_auto_dist = bound(DRAWAUTO_MIN, autocvar_tremor_draw_distance, DRAWAUTO_MAX);
		draw_auto_ceiling_until = 0;
		draw_auto_good = 0;
		draw_auto_frames = 0;
		draw_auto_since = cltime + 1;
	}

	draw_auto_frames += 1;
	float span = cltime - draw_auto_since;
	if (span < 0)
		draw_auto_frames = 0;
	if (span >= DRAWAUTO_STEP)
	{
		float fps = draw_auto_frames / span;
		draw_auto_frames = 0;
		draw_auto_since = cltime;

		float want = cvar("cl_maxfps");
		if (want < 20)
			want = 60; // no limit set
		want = min(want, 240);
		if (cltime < draw_auto_reach_until)
			want = min(want, draw_auto_reach);

		if (span > 2)
			draw_auto_good = 0; // loading, or the window was out of focus: that says nothing about the view
		else if (fps < want * 0.93)
		{
			draw_auto_good = 0;
			if (draw_auto_dist > DRAWAUTO_MIN)
			{
				draw_auto_ceiling = draw_auto_dist;
				draw_auto_ceiling_until = cltime + 25;
				draw_auto_dist = max(DRAWAUTO_MIN, draw_auto_dist * bound(0.7, fps / want + 0.03, 0.93));
				draw_auto_atmin = 0;
			}
			else
			{
				// as short as it goes and still too slow: a shorter view isn't what's needed. Settle for this frame rate
				draw_auto_atmin += 1;
				if (draw_auto_atmin >= 6)
				{
					draw_auto_atmin = 0;
					draw_auto_reach = fps;
					draw_auto_reach_until = cltime + 90;
					draw_auto_ceiling_until = 0;
				}
			}
		}
		else if (fps >= want * 0.95)
		{
			draw_auto_good += 1;
			if (draw_auto_good >= 4) // 2 seconds on target
			{
				float up = min(DRAWAUTO_MAX, draw_auto_dist + 384);
				if (cltime < draw_auto_ceiling_until)
					up = min(up, max(draw_auto_dist, draw_auto_ceiling * 0.92));
				draw_auto_dist = up;
				draw_auto_good = 2;
			}
		}
	}

	draw_auto_cur = draw_auto_cur + (draw_auto_dist - draw_auto_cur) * bound(0, frametime * 2.5, 1);

	// grass: full from the middle of the range up
	float g = bound(DRAWAUTO_GRASS_MIN, DRAWAUTO_GRASS_MIN + (1 - DRAWAUTO_GRASS_MIN) * (draw_auto_cur - DRAWAUTO_MIN) / 5120, 1);
	if (fabs(g - draw_auto_grass) > 0.01 || (g == 1 && draw_auto_grass != 1))
	{
		draw_auto_grass = g;
		cvar_set("tremor_grass_autoscale", ftos(g));
	}
	float shown = rint(draw_auto_cur / 128) * 128;
	if (shown != draw_auto_shown)
	{
		draw_auto_shown = shown;
		cvar_set("tremor_draw_auto_now", ftos(shown));
	}
};

// 0 = no limit (dungeons)
float() DrawDistance =
{
	if (substring(world.model, -3, 3) != "hmp")
		return 0;
	if (draw_auto_cur)
		return bound(DRAWAUTO_MIN, draw_auto_cur, DRAWAUTO_MAX);
	if (autocvar_tremor_draw_distance <= 0)
		return 0;
	return bound(4096, autocvar_tremor_draw_distance, 16384);
};

//
// Lamp light on the grass and the ground stones (2026-12-25)
//
// The engine draws everything a dynamic light might touch once more for that light, and it can only test whole
// models: the grass and stone fields are one big model each around the camera, so every torch in Elderfen drew
// all of both again. They're "nodlight" now (scripts/tremor_grass.shader, tremor_rocks.shader) and their shaders
// add up to GROUND_LIGHTS lights themselves, from the cvars tremor_glight0..5 (position),
// tremor_glightc0..5 (colour) and tremor_glightr0..1 (three radii each; the engine can't pass 4-value cvars).
// Each frame: GroundLight_Begin, then GroundLight_Add for every light worth showing (nearest win if there are
// more), then GroundLight_End before the fields are drawn. A cvar is only written when its light changed.
//

#define GROUND_LIGHTS 6
vector glight_org[GROUND_LIGHTS];
vector glight_col[GROUND_LIGHTS];
float glight_rad[GROUND_LIGHTS];
float glight_dist[GROUND_LIGHTS];
float glight_count;
vector glight_sent_org[GROUND_LIGHTS];
vector glight_sent_col[GROUND_LIGHTS];
float glight_sent_rad[GROUND_LIGHTS]; // 0 = the slot is off

void() GroundLight_Init =
{
	float i;
	for (i = 0; i < GROUND_LIGHTS; i++)
	{
		registercvar(sprintf("tremor_glight%g", i), "0 0 0", 0);
		registercvar(sprintf("tremor_glightc%g", i), "0 0 0", 0);
		cvar_set(sprintf("tremor_glight%g", i), "0 0 0");
		cvar_set(sprintf("tremor_glightc%g", i), "0 0 0");
		glight_sent_rad[i] = 0;
	}
	registercvar("tremor_glightr0", "0 0 0", 0);
	registercvar("tremor_glightr1", "0 0 0", 0);
	cvar_set("tremor_glightr0", "0 0 0");
	cvar_set("tremor_glightr1", "0 0 0");
	glight_count = 0;
};

void() GroundLight_Begin =
{
	glight_count = 0;
};

// dist: distance from the player, 0 for a light that must never lose its place
void(vector org, float rad, vector col, float dist) GroundLight_Add =
{
	float i, slot;
	slot = glight_count;
	if (slot >= GROUND_LIGHTS)
	{
		slot = 0; // full: take the furthest one's place, if this one is nearer
		for (i = 1; i < GROUND_LIGHTS; i++)
			if (glight_dist[i] > glight_dist[slot])
				slot = i;
		if (glight_dist[slot] <= dist)
			return;
	}
	else
		glight_count++;
	glight_org[slot] = org;
	glight_col[slot] = col;
	glight_rad[slot] = rad;
	glight_dist[slot] = dist;
};

void() GroundLight_End =
{
	float i, r, changed = FALSE;
	vector v;
	for (i = 0; i < GROUND_LIGHTS; i++)
	{
		r = (i < glight_count) ? glight_rad[i] : 0; // radius 0 = the slot is off
		if (r != glight_sent_rad[i])
		{
			glight_sent_rad[i] = r;
			changed = TRUE;
		}
		if (!r)
			continue;
		v = glight_org[i];
		if (vlen(glight_sent_org[i] - v) > 0.5)
		{
			glight_sent_org[i] = v;
			cvar_set(sprintf("tremor_glight%g", i), sprintf("%.1f %.1f %.1f", v_x, v_y, v_z));
		}
		v = glight_col[i];
		if (vlen(glight_sent_col[i] - v) > 0.004)
		{
			glight_sent_col[i] = v;
			cvar_set(sprintf("tremor_glightc%g", i), sprintf("%.3f %.3f %.3f", v_x, v_y, v_z));
		}
	}
	if (changed)
	{
		cvar_set("tremor_glightr0", sprintf("%.0f %.0f %.0f", glight_sent_rad[0], glight_sent_rad[1], glight_sent_rad[2]));
		cvar_set("tremor_glightr1", sprintf("%.0f %.0f %.0f", glight_sent_rad[3], glight_sent_rad[4], glight_sent_rad[5]));
	}
};

// Guild name of a player entity (ESF_SOCIAL), drawn under the name tag as <Guild Name>, "" = none (cl_social.qc)
.string guildname;
// Spouse name of a player entity (ESF_SOCIAL), drawn under the name tag as "Married to <name>", "" = unmarried (cl_social.qc)
.string spouse;
// Admin / GM of a player entity (ESF_SOCIAL, "1" = admin): name tag is drawn in gold (cl_hud.qc)
.float is_admin;
// Whether this player wants their equipped helmet rendered (ESF_SOCIAL).
.float helmet_visible;
.float skintone; // appearance palette indexes (enums.qc), from ESF_SOCIAL; Skeleton_ObjectDraw puts them in .glowmod for the shader
.float haircolor;
.float eyecolor;
.float hairstyle; // HAIRSTYLE_* (enums.qc)
.float afk; // away from keyboard (ESF_SOCIAL): <AFK> on the name tag (cl_hud.qc)

// The three giants that roam the world (cl_giants.qc): "monster" entities with .giant set
// (Count Dracula too: cl_dracula.qc)
float() Dracula_Music;    // MUSIC_DRACULA + 1 .. 3 in his room, -1 silence, 0 nothing to say (cl_music.qc)
float() Dracula_Watching; // 0 .. 1: dead, and looking on (cl_hud.qc)
float() WG_KillCamWatching; // 0 .. 1: dead in the War Games, watching your killer (cl_wargames.qc)
float() WG_InBattle; // in a War Games battle now (cl_wargames.qc)
.float giant;
.float g_kind; // GIANT_* (sh_giants.qc)

// The map editor's view (developer 1: no HUD, free camera). "developer" is a cvar of its own on each side, so this wants it on both: a game
// this program hosts itself (one cvar for both), or a server that says so (serverinfo tremor_dev, StartFrame in sv_main.qc). Anywhere else it
// only turns on the engine's debug messages, and the game goes on as normal.
float() Dev_Server =
{
	return isserver() != 0 || serverkeyfloat("tremor_dev") > 0;
};
float() Dev_Mode =
{
	if (cvar("developer") <= 0)
		return FALSE;
	return Dev_Server();
};

.vector net_org; // another player's last position off the wire (Net_ReadOrgNear)

// Horses (cl_mount.qc)
.float mount; // horse under the player, 0 = on foot
.entity horse_vfx;
float(entity e) Rider_Lift;
float() Mount_ViewLift;
void() Mount_Precache;
void() Mount_Rider;
void() Mount_Draw;
void() Stable_Draw;
