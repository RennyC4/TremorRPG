//
// CSQC - Main file
//

//
// Dynamic lights (set_dlight and bonfires), added every frame (2026-12-03 optimization pass)
//
// - The lights are found with findfloat on .is_dlight instead of a classname string search over every entity.
// - tremor_lighting is compared once per frame, not once per light.
// - Lights past DLIGHT_DRAW_DIST are rejected with a squared distance, so no sqrt for them.
// - Shadow LOD: a shadowed light whose lit area is far from the player (its nearest edge more than
//   tremor_dlight_shadowdist units away) is drawn without shadows. Its brightness, colour, radius, style
//   and corona don't change. Shadows are the expensive part of an rtlight (a cube shadowmap re-rendered
//   every frame) and at that distance they're only a few pixels. A small hysteresis band stops it toggling
//   while standing at the threshold. tremor_dlight_shadowdist 0 keeps every shadow, like before.
//
// The engine already culls lights against the view frustum, skips shadowmap faces that are off-screen and
// lowers shadowmap resolution with distance, so none of that is repeated here.
//
// Daylight dimming (2026-12-07): on the overworld the set_dlights (town torches) are dimmed by day and come
// up to full strength at dusk / night, following the same blend weights as the rest of day / night
// (cl_daynight.qc). Only the colour (brightness) is scaled, not the radius, so the lit area stays the same.
// Bonfires aren't dimmed. Dungeons (no day / night) keep full brightness.
// Their red-orange colour (1 0.33 0) at full strength by day tinted shaded spots red, most visibly the floor
// of the town fountain seen through the water.
//   tremor_dlight_day   brightness by full day (default 0 since 2026-12-25, was 0.3; 1 = no dimming)
//   tremor_dlight_dawn  brightness at the dawn peak (default 0.6); dusk and night are always full
//

// Light budget (2026-12-25, Elderfen at 50 fps next to 84 outside it): the engine draws the terrain sections in view
// and every building again for EACH light. Elderfen had 9 at once: 5.2 million triangles on top of the scene's 1.6.
//   - by full day the set_dlights are off (they were at 30%, next to the sun): the bonfire is the only light left
//   - on the overworld only the nearest tremor_dlight_max lights are drawn (default 4, 0 = no limit). A light fades out
//     over DLIGHT_BUDGET_FADE units as it loses its place, so nothing pops. The lamps' light on walls and floors is
//     baked (lightstyles 20 / 21, cl_daynight.qc) and doesn't change
//   - grass and stones get theirs in their own shader (GroundLight_*, cl_customdefs.qc)
// Dungeons are left alone: they're real maps, where each light only draws what it can reach.
//

#define DLIGHT_BUDGET_FADE 250
#define DLIGHT_BUDGET_MAX 16
#define DLIGHT_DRAW_DIST 2000      // lights further than this from the player aren't added at all
#define DLIGHT_SHADOW_HYSTERESIS 64 // shadows go off past shadowdist + this, and come back inside shadowdist

var float autocvar_tremor_dlight_shadowdist = 800; // "var" so it stays a cvar, not a constant. 0 = never drop shadows
var float autocvar_tremor_dlight_max = 4;     // lights drawn at once on the overworld, nearest first. 0 = no limit
var float autocvar_tremor_dlight_day = 0;     // set_dlight brightness by full day on the overworld (1 = no dimming)
var float autocvar_tremor_dlight_dawn = 0.6;  // and at the dawn peak; dusk and night are full brightness

.float is_dlight;        // set on ENT_DLIGHT and ENT_BONFIRE entities, see CSQC_Ent_Update
.float dlight_daydim;    // set on ENT_DLIGHT (set_dlight) only: dimmed by day on the overworld
float dlight_near[DLIGHT_BUDGET_MAX + 1]; // the nearest lights' distances, sorted
.float dlight_shadowlod; // TRUE while this light's shadows are dropped for distance

void() DrawDynamicLights =
{
	float simple_lighting = (autocvar_tremor_lighting == "simple");
	float shadowdist = autocvar_tremor_dlight_shadowdist;

	// daylight dimming for set_dlights (weights from DayNight_Update, which runs later in the frame: one frame
	// behind, which can't be seen). dn_was_hmp is FALSE in dungeons and before the first update.
	float dayscale = 1;
	if (dn_was_hmp)
		dayscale = DN_Mix(bound(0, autocvar_tremor_dlight_dawn, 1), bound(0, autocvar_tremor_dlight_day, 1), 1, 1);

	GroundLight_Begin();

	// the budget: every light nearer than the first one that doesn't fit is drawn, fading out towards that distance
	entity f;
	float budget = 0, cutoff = 0, n = 0, i;
	if (dn_was_hmp)
		budget = bound(0, floor(autocvar_tremor_dlight_max), DLIGHT_BUDGET_MAX);
	if (budget > 0)
	{
		for (f = world; (f = findfloat(f, is_dlight, TRUE));)
		{
			if (f.dlight_daydim)
				if (dayscale <= 0.01)
					continue;
			vector bdelta = f.origin - vPlayerOrigin;
			float bdist = vlen(bdelta);
			if (bdist > DLIGHT_DRAW_DIST)
				continue;
			// insertion into the sorted list of the nearest budget + 1
			if (n > budget)
			{
				if (bdist >= dlight_near[budget])
					continue;
				i = budget;
			}
			else
			{
				i = n;
				n++;
			}
			while (i > 0)
			{
				if (dlight_near[i - 1] <= bdist)
					break;
				dlight_near[i] = dlight_near[i - 1];
				i--;
			}
			dlight_near[i] = bdist;
		}
		if (n > budget)
			cutoff = dlight_near[budget];
	}

	for (f = world; (f = findfloat(f, is_dlight, TRUE));)
	{
		if (f.dlight_daydim)
			if (dayscale <= 0.01)
				continue; // off by day

		vector delta = f.origin - vPlayerOrigin;
		float dist2 = delta * delta;

		if (dist2 > DLIGHT_DRAW_DIST * DLIGHT_DRAW_DIST)
			continue;

		float lev = f.light_lev;
		float dist = sqrt(dist2);

		// fade out over the last NET_FADE_BAND units instead of switching off at 2000
		lev *= bound(0, (DLIGHT_DRAW_DIST - dist) / NET_FADE_BAND, 1);
		if (lev <= 0)
			continue;

		float want_noshadow = 0;

		if (simple_lighting)
		{
			want_noshadow = 1;
			lev /= 1.5;
		}
		else if (f.spawnflags & 1)
		{
			want_noshadow = 1;
			lev /= 1.5;
		}

		// Shadow LOD (see the comment above). Only for lights that would otherwise cast shadows.
		if (!want_noshadow && shadowdist > 0)
		{
			float edge = dist - lev; // distance from the player to the nearest point this light reaches

			if (f.dlight_shadowlod)
			{
				if (edge < shadowdist)
					f.dlight_shadowlod = FALSE;
			}
			else if (edge > shadowdist + DLIGHT_SHADOW_HYSTERESIS)
				f.dlight_shadowlod = TRUE;

			if (f.dlight_shadowlod)
				want_noshadow = 1;
		}
		else
			f.dlight_shadowlod = FALSE;

		if (want_noshadow)
			f.pflags |= PFLAGS_NOSHADOW;
		else
			f.pflags &= ~PFLAGS_NOSHADOW;

		if (f.spawnflags & 2)
			f.pflags |= PFLAGS_CORONA;
		else
			f.pflags &= ~PFLAGS_CORONA;

		if (lev < 5)
		{
			if (dist >= DLIGHT_DRAW_DIST - NET_FADE_BAND)
				continue; // fading out at the edge: just drop it once it's this dim
			lev = 5; // stop dlight culling flicker
		}

		vector dlcol = [f.color_x, f.color_y, f.color_z];
		if (f.dlight_daydim)
			dlcol = dlcol * dayscale;
		if (cutoff > 0)
		{
			if (dist >= cutoff)
				continue; // over the budget
			dlcol = dlcol * bound(0, (cutoff - dist) / DLIGHT_BUDGET_FADE, 1);
		}

		GroundLight_Add(f.origin + f.view_ofs, lev, dlcol, dist); // grass and stones

		dynamiclight_add(f.origin + f.view_ofs, lev, dlcol, f.style, "", f.pflags);
	}
};

void() CSQC_DrawMonsterPlaques;

// ========================
// Entity (Player, monsters, allies, etc) send flags
// ========================

#define ESF_ORIGIN        1       // 0b0000000000000001
#define ESF_ANGLES        2       // 0b0000000000000010
#define ESF_VELOCITY      4       // 0b0000000000000100
#define ESF_FLAGS         8       // 0b0000000000001000
#define ESF_EFFECTS       16      // 0b0000000000010000
#define ESF_MODEL         32      // 0b0000000000100000
#define ESF_NAME          64      // 0b0000000001000000
#define ESF_HEALTH        128     // 0b0000000010000000
#define ESF_LEVEL         256     // 0b0000000100000000
#define ESF_PVP           512     // 0b0000001000000000
#define ESF_EQUIPMENT     1024    // 0b0000010000000000
#define ESF_ANIMATION     2048    // 0b0000100000000000
#define ESF_MISC          4096    // 0b0001000000000000

// Equipment slot bits for the ESF_EQUIPMENT mask (sv_player.qc, 2026-12-08): must match sv_defs.qc
#define EQUIP_SEND_MAINHAND   1
#define EQUIP_SEND_OFFHAND    2
#define EQUIP_SEND_ARMOR      4
#define EQUIP_SEND_HELMET     8
#define EQUIP_SEND_GREAVES    16
#define EQUIP_SEND_CAPE       32
#define EQUIP_SEND_BOOTS      64
#define EQUIP_SEND_SHOULDERS  128
#define EQUIP_SEND_GLOVES     256
#define EQUIP_SEND_ALL        511

void() Hud_UpdateScores;
void(vector virtmin, vector virtsize) Hud_Scoreboard;

void() CSQC_Precache =
{
	precache_model("models/lantern.glb");
	Mount_Precache(); // horses (cl_mount.qc)
	Rest_Init(); // the rim of fire at a bonfire (cl_rest.qc)
	precache_model("models/treasure_chest_empty.glb"); // looted chest variant, swapped in CSQC_Ent_Update
	precache_model("models/sword0.glb");
	precache_model("models/sword_iron.glb");
	precache_model("models/sword_steel.glb");
	precache_model("models/sword_mithril.glb");
	precache_model("models/sword_sunstone.glb");
	precache_model("models/sword_drowned.glb");
	precache_model("models/sword_sunless.glb");
	precache_model("models/sword_titan.glb");
	precache_model("models/sword_aether.glb");
	precache_model("models/dagger_iron.glb");
	precache_model("models/dagger_steel.glb");
	precache_model("models/dagger_mithril.glb");
	precache_model("models/dagger_sunstone.glb");
	precache_model("models/dagger_drowned.glb");
	precache_model("models/dagger_sunless.glb");
	precache_model("models/dagger_titan.glb");
	precache_model("models/dagger_aether.glb");
	precache_model("models/shield_iron.glb");
	precache_model("models/shield_steel.glb");
	precache_model("models/shield_mithril.glb");
	precache_model("models/shield_sunstone.glb");
	precache_model("models/shield_drowned.glb");
	precache_model("models/shield_sunless.glb");
	precache_model("models/shield_titan.glb");
	precache_model("models/shield_aether.glb");
	precache_model("models/bow_mithril.glb");
	precache_model("models/bow_sunstone.glb");
	precache_model("models/bow_titan.glb");
	precache_model("models/bow_aether.glb");
	precache_model("models/sword1.glb");
	precache_model("models/dagger0.glb");
	Whip_Precache();
	// the Duskmarch (dev/tools/tiers/make_dusk_gear.py)
	precache_model("models/sword_nightsteel.glb");
	precache_model("models/sword_bloodforged.glb");
	precache_model("models/dagger_nightsteel.glb");
	precache_model("models/dagger_bloodforged.glb");
	precache_model("models/shield_nightsteel.glb");
	precache_model("models/shield_bloodforged.glb");
	precache_model("models/bow_nightsteel.glb");
	precache_model("models/bow_bloodforged.glb");
	precache_model("models/maul_nightsteel.glb");
	precache_model("models/maul_bloodforged.glb");
	precache_model("models/sword_minutehand.glb");
	precache_model("models/dagger_mircalla.glb");
	precache_model("models/shield_stakewall.glb");
	precache_model("models/maul_gatekeeper.glb");
	precache_model("models/maul_firebeard.glb");
	precache_model("models/cape_huntsman.glb");
	precache_model("models/cape_count.glb");
	precache_model("models/helmet_ilona.glb");
	precache_model("models/helmet_ilona_f.glb");
	precache_model("models/gloves_stitched.glb");
	precache_model("models/gloves_stitched_f.glb");
	precache_model("models/armor_nightsteel.glb");
	precache_model("models/armor_nightsteel_f.glb");
	precache_model("models/armor_bloodforged.glb");
	precache_model("models/armor_bloodforged_f.glb");
	precache_model("models/greaves_nightsteel.glb");
	precache_model("models/greaves_nightsteel_f.glb");
	precache_model("models/greaves_bloodforged.glb");
	precache_model("models/greaves_bloodforged_f.glb");
	precache_model("models/boots_nightsteel.glb");
	precache_model("models/boots_nightsteel_f.glb");
	precache_model("models/boots_bloodforged.glb");
	precache_model("models/boots_bloodforged_f.glb");
	precache_model("models/shoulders_nightsteel.glb");
	precache_model("models/shoulders_nightsteel_f.glb");
	precache_model("models/shoulders_bloodforged.glb");
	precache_model("models/shoulders_bloodforged_f.glb");
	precache_model("models/gloves_nightsteel.glb");
	precache_model("models/gloves_nightsteel_f.glb");
	precache_model("models/gloves_bloodforged.glb");
	precache_model("models/gloves_bloodforged_f.glb");
	precache_model("models/helmet_nightsteel.glb");
	precache_model("models/helmet_nightsteel_f.glb");
	precache_model("models/helmet_bloodforged.glb");
	precache_model("models/helmet_bloodforged_f.glb");
	// the Herald's gear, War Games (dev/tools/tiers/make_wargames.py)
	precache_model("models/armor_pitborn.glb");
	precache_model("models/armor_pitborn_f.glb");
	precache_model("models/greaves_pitborn.glb");
	precache_model("models/greaves_pitborn_f.glb");
	precache_model("models/boots_pitborn.glb");
	precache_model("models/boots_pitborn_f.glb");
	precache_model("models/shoulders_pitborn.glb");
	precache_model("models/shoulders_pitborn_f.glb");
	precache_model("models/gloves_pitborn.glb");
	precache_model("models/gloves_pitborn_f.glb");
	precache_model("models/helmet_pitborn.glb");
	precache_model("models/helmet_pitborn_f.glb");
	precache_model("models/armor_reaper.glb");
	precache_model("models/armor_reaper_f.glb");
	precache_model("models/greaves_reaper.glb");
	precache_model("models/greaves_reaper_f.glb");
	precache_model("models/boots_reaper.glb");
	precache_model("models/boots_reaper_f.glb");
	precache_model("models/shoulders_reaper.glb");
	precache_model("models/shoulders_reaper_f.glb");
	precache_model("models/gloves_reaper.glb");
	precache_model("models/gloves_reaper_f.glb");
	precache_model("models/helmet_reaper.glb");
	precache_model("models/helmet_reaper_f.glb");
	precache_model("models/maul0.glb");
	precache_model("models/maul_iron.glb");
	precache_model("models/maul_steel.glb");
	precache_model("models/maul_mithril.glb");
	precache_model("models/maul_sunstone.glb");
	precache_model("models/maul_drowned.glb");
	precache_model("models/maul_sunless.glb");
	precache_model("models/maul_titan.glb");
	precache_model("models/armor_iron.glb");
	precache_model("models/armor_iron_f.glb");
	precache_model("models/armor_steel.glb");
	precache_model("models/armor_steel_f.glb");
	precache_model("models/armor_mithril.glb");
	precache_model("models/armor_mithril_f.glb");
	precache_model("models/armor_sunstone.glb");
	precache_model("models/armor_titan.glb");
	precache_model("models/armor_aether.glb");
	precache_model("models/armor_sunstone_f.glb");
	precache_model("models/armor_titan_f.glb");
	precache_model("models/armor_aether_f.glb");
	precache_model("models/greaves_iron.glb");
	precache_model("models/greaves_iron_f.glb");
	precache_model("models/greaves_steel.glb");
	precache_model("models/greaves_steel_f.glb");
	precache_model("models/greaves_mithril.glb");
	precache_model("models/greaves_mithril_f.glb");
	precache_model("models/greaves_sunstone.glb");
	precache_model("models/greaves_titan.glb");
	precache_model("models/greaves_aether.glb");
	precache_model("models/greaves_sunstone_f.glb");
	precache_model("models/greaves_titan_f.glb");
	precache_model("models/greaves_aether_f.glb");
	precache_model("models/boots_iron.glb");
	precache_model("models/boots_iron_f.glb");
	precache_model("models/boots_steel.glb");
	precache_model("models/boots_steel_f.glb");
	precache_model("models/boots_mithril.glb");
	precache_model("models/boots_mithril_f.glb");
	precache_model("models/boots_sunstone.glb");
	precache_model("models/boots_titan.glb");
	precache_model("models/boots_aether.glb");
	precache_model("models/boots_sunstone_f.glb");
	precache_model("models/boots_titan_f.glb");
	precache_model("models/boots_aether_f.glb");
	precache_model("models/shoulders_iron.glb");
	precache_model("models/shoulders_iron_f.glb");
	precache_model("models/shoulders_steel.glb");
	precache_model("models/shoulders_steel_f.glb");
	precache_model("models/shoulders_mithril.glb");
	precache_model("models/shoulders_mithril_f.glb");
	precache_model("models/shoulders_sunstone.glb");
	precache_model("models/shoulders_titan.glb");
	precache_model("models/shoulders_aether.glb");
	precache_model("models/shoulders_sunstone_f.glb");
	precache_model("models/shoulders_titan_f.glb");
	precache_model("models/shoulders_aether_f.glb");
	precache_model("models/gloves_iron.glb");
	precache_model("models/gloves_iron_f.glb");
	precache_model("models/gloves_steel.glb");
	precache_model("models/gloves_steel_f.glb");
	precache_model("models/gloves_mithril.glb");
	precache_model("models/gloves_mithril_f.glb");
	precache_model("models/gloves_sunstone.glb");
	precache_model("models/gloves_titan.glb");
	precache_model("models/gloves_aether.glb");
	precache_model("models/gloves_sunstone_f.glb");
	precache_model("models/gloves_titan_f.glb");
	precache_model("models/gloves_aether_f.glb");
	precache_model("models/shield0.glb");
	precache_model("models/shield1.glb");
	precache_model("models/club0.glb");
	precache_model("models/quiver.glb");
	precache_model("models/bow0.glb");
	precache_model("models/armor0.glb");
	precache_model("models/armor0_f.glb"); // female rig's armor (Armor_SkinnedModel)
	precache_model("models/greaves0.glb"); // Padded Greaves, male rig (Greaves_SkinnedModel)
	precache_model("models/greaves0_f.glb"); // and female rig
	precache_model("models/boots0.glb"); // Padded Boots, male rig (Boots_SkinnedModel)
	precache_model("models/boots0_f.glb"); // and female rig
	precache_model("models/shoulders0.glb"); // Padded Shoulders, male rig (Shoulders_SkinnedModel)
	precache_model("models/shoulders0_f.glb"); // and female rig
	precache_model("models/gloves0.glb"); // Padded Gloves, male rig (Gloves_SkinnedModel)
	precache_model("models/gloves0_f.glb"); // and female rig
	precache_model("models/eyelids1_m.glb"); // blink, half closed, male rig (Eyelids_Model)
	precache_model("models/eyelids2_m.glb"); // blink, closed, male rig
	precache_model("models/eyelids1_f.glb"); // and the female rig's
	precache_model("models/eyelids2_f.glb");
	Hair_Precache(); // hair styles (cl_customdefs.qc)
	precache_model("models/arrow2.glb");
	precache_model("models/arrow.glb"); // arrows in flight are CSQC entities now (ENT_ARROW)
	precache_model("models/fishingbobber.glb"); // so is the fishing bobber (ENT_BOBBER)
	precache_model("models/bonfire.glb");
	Shards_Precache(); // cl_shards.qc
	Giants_Precache(); // cl_giants.qc

	precache_model("models/hatchet0.glb");
	precache_model("models/pick0.glb");
	precache_model("models/fishrod.glb");
	precache_model("models/walltorch1.glb");
	precache_model("models/walltorch2.glb");
	precache_model("models/cape0.glb"); // Tattered Cape (cl_cloth.qc)
	precache_model("models/cape_wool.glb");
	precache_model("models/cape_wolfpelt.glb");
	precache_model("models/cape_spidersilk.glb");
	precache_model("models/cape_drowned.glb");
	precache_model("models/cape_knight.glb");
	precache_model("models/cape_frostweave.glb");
	precache_model("models/cape_gravelord.glb");
	precache_model("models/cape_sunfire.glb");
	precache_model("models/cape_raven.glb");
	precache_model("models/cape_titan.glb");
	precache_model("models/cape_cinderwing.glb");
	precache_model("models/sword_cinderfang.glb");
	precache_model("models/maul_hillbreaker.glb");
	precache_model("models/bow_starfall.glb");

	precache_sound ("ambience/fountain.wav");
	precache_sound("bonfire1.wav");
	precache_sound("lowhealth.wav");
	precache_sound("lowmana.wav");
	precache_sound("jump.wav");

	// Load-time (2026-12-23): precache only queues async loader work (FIFO,
	// 4 workers), so order is priority. The two biggest conditional models
	// and the two big conditional loops go last, behind everything the
	// login screen and a fresh character need first: fishschool (10.9MB,
	// only at fishing spots), helmet0 (13.4MB, only a worn Bandit Hood),
	// bonfire2 (10.6MB, only near a bonfire), inwater (2.2MB, underwater).
	precache_model("models/fishschool.glb");
	precache_model("models/helmet0.glb"); // Bandit Hood: cloth bones for its mantle and point (cl_cloth.qc)
	precache_model("models/helmet_padded.glb"); // tier helmets (2026-12-24)
	precache_model("models/helmet_iron.glb");
	precache_model("models/helmet_steel.glb");
	precache_model("models/helmet_mithril.glb");
	precache_model("models/helmet_sunstone.glb");
	precache_model("models/helmet_titan.glb");
	precache_model("models/helmet_aether.glb");
	precache_model("models/helmet_padded_f.glb");
	precache_model("models/helmet_iron_f.glb");
	precache_model("models/helmet_steel_f.glb");
	precache_model("models/helmet_mithril_f.glb");
	precache_model("models/helmet_sunstone_f.glb");
	precache_model("models/helmet_titan_f.glb");
	precache_model("models/helmet_aether_f.glb");
	precache_sound("bonfire2.wav");
	precache_sound("inwater.wav"); // underwater loop (cl_player.qc)
};

void() CSQC_Ent_Remove =
{
	if (self == localplayer)
		localplayer = world;

	// clean up CSQC ents
	if (self.skeletonindex)
		skel_delete(self.skeletonindex);
	if (self.lantern_vfx)
		remove(self.lantern_vfx);
	if (self.weapon_vfx)
		remove(self.weapon_vfx);
	if (self.offhand_vfx)
		remove(self.offhand_vfx);
	if (self.arrow_vfx)
		remove(self.arrow_vfx);
	if (self.armor_vfx)
		remove(self.armor_vfx);
	if (self.helmet_vfx)
	{
		Cloth_Release(self.helmet_vfx); // its own skeleton object and cloth pool slot
		remove(self.helmet_vfx);
	}
	if (self.cape_vfx)
	{
		Cloth_Release(self.cape_vfx);
		remove(self.cape_vfx);
	}
	if (self.greaves_vfx)
	{
		self.greaves_vfx.skeletonindex = 0; // the wearer's skeleton (deleted above), not the greaves'
		remove(self.greaves_vfx);
	}
	if (self.boots_vfx)
	{
		self.boots_vfx.skeletonindex = 0; // the wearer's skeleton, not the boots'
		remove(self.boots_vfx);
	}
	if (self.shoulders_vfx)
	{
		self.shoulders_vfx.skeletonindex = 0; // the wearer's skeleton, not the shoulders'
		remove(self.shoulders_vfx);
	}
	if (self.gloves_vfx)
	{
		self.gloves_vfx.skeletonindex = 0; // the wearer's skeleton, not the gloves'
		remove(self.gloves_vfx);
	}
	if (self.horse_vfx)
		remove(self.horse_vfx);
	if (self.eyelid_vfx)
	{
		self.eyelid_vfx.skeletonindex = 0; // the wearer's skeleton, not the eyelids'
		remove(self.eyelid_vfx);
	}
	if (self.hair_vfx)
	{
		self.hair_vfx.skeletonindex = 0; // the wearer's skeleton, not the hair's
		remove(self.hair_vfx);
	}
	if (self.face_vfx)
	{
		self.face_vfx.skeletonindex = 0;
		remove(self.face_vfx);
	}
	if (self.upper_ent) // players' upper body animation state (cl_anim.qc)
		remove(self.upper_ent);
	if (self.upper_skel) // and its skeleton object
		skel_delete(self.upper_skel);
	//
	remove(self);
};

float(string key, string val) find_player_id =
{
	for (int currentindex = 0; currentindex < maxclients; currentindex++)
	{
		if (getplayerkeyvalue(currentindex, key) == val)
			return currentindex;
	}
	return -1;
};

// Saved binds from older versions that need moving. (F1-F12: Hotbar_MigrateBinds, cl_hotbar.qc)
void() DefaultBinds_Migrate =
{
	// The first controller layout had sneak on L3 (left stick click). Configs saved with it kept that over the new default,
	// so those players had no sprint. Once only: whoever binds sneak there again afterwards keeps it
	if (!cvar("tremor_pad_l3_set"))
	{
		if (getkeybind(K_GP_LTHUMB) == "toggle_crouch")
			localcmd("bindlevel gp_lthumb 30 \"+sprint\"\n");
		localcmd("seta tremor_pad_l3_set 1\n");
		cvar_set("tremor_pad_l3_set", "1");
	}

	// Block moved from B to LB (2026-12-27), so the left hand blocks and the right hand attacks. Saved binds win over the
	// new defaults, so move them once - only for players who still have all three where they used to be
	if (!cvar("tremor_pad_block_set"))
	{
		if (getkeybind(K_GP_B) == "+button4")
		{
			if (getkeybind(K_GP_LSHOULDER) == "target")
			{
				if (getkeybind(K_GP_RSHOULDER) == "targetcycle")
					localcmd("bindlevel gp_lshoulder 30 \"+button4\"; bindlevel gp_rshoulder 30 \"target\"; bindlevel gp_b 30 \"targetcycle\"\n");
			}
		}
		localcmd("seta tremor_pad_block_set 1\n");
		cvar_set("tremor_pad_block_set", "1");
	}
};

// Initialization
noref void(float apiver, string enginename, float enginever) CSQC_Init =
{
    // Controller support is a headline feature: in_xinput defaults ON
    // (Jeremy 2026-12-23). default.cfg sets it too, but an archived
    // in_xinput 0 in a player's config.cfg can win depending on exec
    // order/local edits, so set it here at startup as well. Players
    // can still turn it off in the console for the session.
    cvar_set("in_xinput", "1");
    ca_shell_init(); // CSAddon editor: csfixups pointers, *_editor aliases, brush commands (csaddon.qc)
    DefaultBinds_Migrate();

    ZoneName_alpha = spawn();

    // Default fonts
    drawfont1 = loadfont("", "fonts/trpg", "12", -1, 0, 0);
    drawfont = drawfont1;
    drawfont2 = loadfont("", "cour", "12", -1, 0, 0);
};

noref void() CSQC_WorldLoaded =
{
	ee_world_loaded(); // CSAddon ents: drop live placed/area state from the old world (editor_ents.qc)
	registercommand("toggle_cursor", "Turns mouse cursor on or off\n");
	registercommand("+showscores", "Show scoreboard");
	registercommand("show_character", "Displays character information screen\n");
	registercommand("show_inventory", "Displays inventory information screen\n");
	registercommand("show_magic", "Displays magic information screen\n");
	registercommand("show_questlog", "Displays quest log information screen\n");
	registercommand("show_map", "Opens the world map\n");
	registercommand("show_social", "Displays the social screen: friends, guild, emotes\n");
	registercommand("toggle_crouch", "Crouching & sneaking\n");
	registercommand("toggle_camera", "3rd person camera toggle\n");
	registercommand("+use", "Use what is in front of player\n");
	registercommand("tremor_physinfo", "Shows the player physics settings received from the server\n");
	registercommand("hotbar", "Uses hotbar slot 1-22 (keys 1-9 and 0, F1-F12)\n");
	registercommand("chat_open", "Opens the chat input box (Enter)\n");
	registercommand("chat_slash", "Opens the chat input box with a / typed (for chat commands)\n");
	registercommand("chat_reply", "Opens the chat input box to whisper the last player who whispered you\n");
	registercommand("tp", "Cheat teleport: tp x y z (server must have sv_cheats 1)\n");
	registercommand("teleport", "Cheat teleport: teleport x y z (server must have sv_cheats 1)\n");
	Hotbar_MigrateBinds(); // keys 1-0 and F1-F12 to the hotbar, old quick potion keys unbound (cl_hotbar.qc)
	Social_MigrateBinds(); // O opens the Social screen if nothing else uses it (cl_social.qc)
	WorldMap_MigrateBinds(); // N opens the world map if nothing else uses it (cl_worldmap.qc)
	Chat_MigrateBinds(); // say / say_team prompt keys unbound, Enter and / open the chat (cl_chat.qc)

	DefaultBinds_Migrate();

	// Load-time (2026-12-23): precaches queue FIFO on the loader workers,
	// so queue what the first screen needs first. Login (frame + both body
	// models for character select) used to sit behind ~109MB of gear GLBs.
	Login_Precache(); // login screen ambience textures (cl_login.qc)
	Voice_Precache(); // mic icon (cl_voice.qc)
	CSQC_Precache();
	Pad_Precache(); // controller button pictures (sui_pad.qc)
	Icons_Precache(); // inventory / magic / hotbar icon pictures (cl_icons.qc)
	Voice_WorldLoaded(); // re-apply the Voice Chat on/off switch on join (cl_voice.qc)
	last_input_time = time + 15; // reset idle cam on map change
	
	//
	// Setup Particles
	//
	PART_LEVELUP = particleeffectnum("levelup");
	PART_TELEPORT = particleeffectnum("tremor_teleport");
	PART_TELEPORT_PAD = particleeffectnum("tremor_teleport_pad");
	PART_FOUNTAIN = particleeffectnum("fountain");
	PART_BONFIRE = particleeffectnum("cu_flame");
	PART_WTORCH1 = particleeffectnum("wtorch1");
	PART_WTORCH2 = particleeffectnum("wtorch2");
	PART_HEALTHPOTION = particleeffectnum("healthpotion");
	PART_MANAPOTION = particleeffectnum("manapotion");
	PART_BLOCK = particleeffectnum("block");
	PART_PARRY = particleeffectnum("parry");
	PART_MAGIC_CASTING = particleeffectnum("magiccast");
	PART_MAGIC_CASTING_ORB = particleeffectnum("magiccast_orb");
	PART_TREEHIT = particleeffectnum("treehit");
	PART_TREEFALL = particleeffectnum("treefall");
	PART_WIZARD_F = particleeffectnum("wizard_f");
	PART_MELEE_HITWALL = particleeffectnum("melee_wallhit");
	PART_ARROW = particleeffectnum("arrow"); // haze.cfg r_part arrow trail
	PART_ARROW_HITWALL = particleeffectnum("arrow_wallhit");
	PART_LANTERN = particleeffectnum("lantern"); // declared in cl_player.qc

	Weather_Init(); // rain effects, sound and cell cache (cl_weather.qc)
	Water_Init(); // water shader lighting cvars (cl_water.qc)
	Wind_Init(); // tree leaf wind cvar (cl_wind.qc)
	Grass_Init(); // grass on the grass-painted terrain (cl_grass.qc)
	Rocks_Init(); // stones and gravel on sandy / barren terrain (cl_rocks.qc)
	Dusk_Init(); // the Duskmarch: night, mist, sounds (cl_dusk.qc)
	Storm_Init(); // thunderstorm level, lightning bolts and thunder (cl_storm.qc)
	DayNight_Init(); // smooth day / night from the server's clock (cl_daynight.qc)
	WG_FindMode(); // a battlefield of the War Games? (sh_wargames.qc)
	registercvar("tremor_field", "0");
	if (cvar("tremor_field") != WG_Active()) // its own ground pictures (scripts/tremor_terrain.shader); loads the shaders again
		cvar_set("tremor_field", WG_Active() ? "1" : "0");
	wgs_time = wg_ready_mode = 0;
	Vamp_Init(); // Blood Fever, Nightborn (cl_vampire.qc)
	SkyOrb_Init(); // sun and moon in the sky, following the clock (cl_sky.qc)
	Birds_Init(); // birds in the overworld sky, client only (cl_birds.qc)
	Townfolk_Reset(); // drop stale local town folk/ravens/dogs (cl_townfolk.qc)
};

// timeofday_received, DayNight_ApplyLight and CSQC_DayNight_Update are in cl_daynight.qc

void(string rendererdescription) CSQC_RendererRestarted =
{
	// Render targets and their shaders are purged by a renderer / video mode
	// restart: forget the minimap cache so its texture is rendered and the
	// minimap_rt shader is recreated instead of drawing a dead texture.
	minimap_shader_ready = FALSE;
	minimap_rendered_time = 0;
	minimap_rendered_origin = '0 0 0';
	minimap_prerendered = FALSE;
	localcmd("exec haze.cfg\n");
};

// Run local player prediction for this frame. Must happen BEFORE the camera reads vPlayerOrigin,
// otherwise the camera trails the player model by one frame and judders whenever the framerate varies.
void() LocalPlayer_Predict =
{
	NS_Frame(); // the time the others are shown at (cl_netsmooth.qc)
	if (!localplayer || wasfreed(localplayer) || localplayer.entnum != player_localentnum)
	{
		localplayer = world;
		return;
	}

	entity oself = self;
	self = localplayer;
	entity_predict(self, predict_callback);
	self = oself;
};

// Step smoothing: when the player steps up/down a ledge (stairs, rocks) the predicted origin jumps by up
// to tremor_stepheight in one frame. Instead of the camera popping, it lags behind and eases into place.
// Only the camera is smoothed; the model still steps, so feet stay on the stairs.
const float STEP_SMOOTH_HALFLIFE = 0.045;	// seconds for the remaining step offset to halve
const float STEP_SMOOTH_MIN = 1.5;			// height changes smaller than this aren't treated as steps
float view_step_z;							// current camera offset (negative = camera still below after stepping up)
vector step_prev_org;
float step_prev_onground;
float step_have_prev;

void() LocalPlayer_StepSmooth =
{
	view_step_z = view_step_z * pow(0.5, frametime / STEP_SMOOTH_HALFLIFE);
	if (fabs(view_step_z) < 0.01)
		view_step_z = 0;

	if (!localplayer)
	{
		step_have_prev = FALSE;
		view_step_z = 0;
		return;
	}

	vector org = localplayer.origin;
	float onground = (localplayer.flags & FL_ONGROUND) && pm_enabled;

	if (step_have_prev && onground && step_prev_onground)
	{
		vector d = org - step_prev_org;
		if (vlen([d_x, d_y, 0]) < 64) // not a teleport
		{
			// Height change explained by walking along the ground slope (terrain) isn't a step
			float expected = 0;
			if (pm_groundnormal_z > 0.1)
				expected = -(pm_groundnormal_x * d_x + pm_groundnormal_y * d_y) / pm_groundnormal_z;

			float stepz = d_z - expected;
			if (fabs(stepz) > STEP_SMOOTH_MIN)
				view_step_z -= stepz;
		}
	}

	// Cap the lag so running up long staircases can't leave the camera far behind
	float maxlag = max(pm_stepheight, 8) * 1.5;
	view_step_z = bound(-maxlag, view_step_z, maxlag);

	step_prev_org = org;
	step_prev_onground = onground;
	step_have_prev = TRUE;
};

// Crouch smoothing: the server snaps view_ofs between 48 (standing) and 24 (crouching), and
// STAT_VIEWHEIGHT carries that to the client, so the camera used to jump 24 units in one frame
// when crouching or standing up, in first and third person alike. Ease the camera height toward
// the target instead — same exponential easing as the step smoothing, so it settles in ~0.3 s.
// Only the camera is smoothed; the player model and hitbox still change instantly.
const float VIEWHEIGHT_SMOOTH_HALFLIFE = 0.06; // seconds for the remaining height gap to halve
float view_height_smooth; // current smoothed eye height
float view_height_have;   // FALSE until the first frame with a local player (snap to the target then)

void() LocalPlayer_ViewHeightSmooth =
{
	if (!localplayer)
	{
		view_height_have = FALSE;
		return;
	}

	float target = getstatf(STAT_VIEWHEIGHT);
	if (target)
		target += Mount_ViewLift(); // in the saddle (cl_mount.qc)
	if (!view_height_have)
	{
		if (target == 0) // stats not in yet: don't snap to the ground, wait for the real height
			return;
		view_height_smooth = target;
		view_height_have = TRUE;
		return;
	}

	float k = pow(0.5, frametime / VIEWHEIGHT_SMOOTH_HALFLIFE);
	view_height_smooth = target + (view_height_smooth - target) * k;
	if (fabs(view_height_smooth - target) < 0.01)
		view_height_smooth = target;
};

// CALLED EVERY CLIENT RENDER FRAME
void(float width, float height, float menushown) CSQC_UpdateView =
{
	Gamepad_Frame(getstatf(STAT_HEALTH), getstatf(STAT_BONFIRE), getstatf(STAT_MENU), !menushown); // cl_gamepad.qc. (The engine passes "no menu shown")

	LocalPlayer_Predict();
	LocalPlayer_StepSmooth();
	LocalPlayer_ViewHeightSmooth();

	ca_shell_gate(); // CSAddon: clamp tremor_ca_editormode, clean up if developer/tremor_ca_show went off (csaddon.qc)
	if (ca_editor_open())
		ee_live_pump(); // CSAddon ents queues pump in any editor mode, not just Entities (editor_ents.qc)
	ca_playtest_tick(); // CSAddon playtest ack timeouts: must run with the editor hidden too (csaddon.qc)

	//================
	// DEVELOPER MODE: used for terrain editing
	//================
	if (Dev_Mode())
	{
		clearscene();
		hover_player = world; // no hover highlight in developer mode (cl_social.qc)

		setproperty(VF_DRAWENGINESBAR, 0);
		setproperty(VF_DRAWCROSSHAIR, 1);

		// Essential init the normal path does below must not be skipped
		// just because developer was on from login: screen size, the
		// frame counter + haze.cfg exec, and voice on/off enforcement.
		// HUD/weather/water/day-night stay skipped on purpose (stable
		// editing light, no HUD under the editor shell).
		g_width = width;
		g_height = height;
		framecount = framecount + 1;
		if (framecount == 10)
			localcmd("exec haze.cfg\n");
		Voice_Update(); // voice chat on/off enforcement (cl_voice.qc)

		// Render the world. Grass too: the CSAddon terrain editor's
		// live grass-brush preview is shader strokes on this field,
		// and Grass_Draw is otherwise only called on the play path.
		addentities(MASK_VIEWMODEL | MASK_ENGINE);
		Grass_Draw(getproperty(VF_ORIGIN));
		wrap_renderscene();

		return; // skip normal SUI / HUD rendering
	}
	//
	//
	//

	vector virtsize = [width, height];

	g_width = width;
	g_height = height;
	framecount = framecount + 1;

	float pause = serverkeyfloat(SERVERKEY_PAUSESTATE);
	float health = getstatf(STAT_HEALTH);
	float atbonfire = getstatf(STAT_BONFIRE);

	CameraOrbit_Update(health, atbonfire, getstatf(STAT_MENU)); // hold-to-orbit camera key (cl_camera.qc)

	// The tremor_minimap texture, BEFORE the main view: whichever renderscene comes last sets the underwater tint,
	// and the tremor_minimap's camera is up in the air (cl_hud.qc, Minimap_PreRender).
	float minimap_listener = Minimap_PreRender();

	clearscene(); // clear and update our global screen resolution vars
	DrawAuto_Frame(); // Draw Distance on Auto (cl_customdefs.qc)
	draw_distance_now = DrawDistance();
	if (draw_distance_now > 0)
		setproperty(VF_MAXDIST, draw_distance_now); // Settings, Draw Distance (cl_customdefs.qc)
	
	DrawDynamicLights();
	Lantern_SelectLights(); // which lanterns give light this frame, drawn from the player predraw (cl_player.qc)

	setproperty(VF_DRAWENGINESBAR, 0); // disable quake status bar

	if (!player_idle && health > 0 && !lock_on_active && !atbonfire && !camorbit_active && !camorbit_yaw && !camorbit_pitch)
		setproperty(VF_DRAWCROSSHAIR, 1);
	else
		setproperty(VF_DRAWCROSSHAIR, 0);

	setproperty(VF_ORIGIN, vPlayerOrigin + [0, 0, view_height_smooth + view_step_z]);
	view_angles = Mount_Steer(view_angles); // left and right turn the horse (cl_mount.qc)
	setproperty(VF_ANGLES, view_angles);

	addentities(MASK_VIEWMODEL | MASK_ENGINE);

	CSQC_LockOn_Update();
	if (health > 0)
	{
		if ((player_idle || atbonfire) && !lock_on_active)
			Camera_IdleOrbit();
		else if (camera_mode || camorbit_active) // orbiting also pulls the camera out from first person
		{
			if (thirdcam_dist < 100) // zoom out smoothly
				thirdcam_dist += (200 * frametime);
			else if (thirdcam_dist != 100)
				thirdcam_dist = 100;

			// smooth z
			if (thirdcam_distz < 20)
				thirdcam_distz += (50 * frametime);
			else if (thirdcam_distz != 20)
				thirdcam_distz = 20;

			Camera_Third();
		}
		if (!camera_mode && !camorbit_active)
		{
			if (thirdcam_dist > 45 || thirdcam_distz > 0) // smooth zoom in when camera is off
			{
				thirdcam_dist -= (200 * frametime);

				if (thirdcam_distz > 0)
					thirdcam_distz -= (75 * frametime);
				else if (thirdcam_distz != 0)
					thirdcam_distz = 0;

				Camera_Third();
			}
			else
			{
				if (thirdcam_dist != 24) // inital cam distance
					thirdcam_dist = 24;
				if (thirdcam_distz != 0) // inital cam z origin
					thirdcam_distz = 0;

				// back in first person: no orbit offset left over
				camorbit_yaw = 0;
				camorbit_pitch = 0;
			}
		}
	}
	else if (!WG_KillCam()) // killed in the War Games: watch your killer until you respawn (cl_wargames.qc)
		if (!Dracula_WatchCam()) // the dead of the last fight look on (cl_dracula.qc)
			Camera_DeathCam();

	Rest_Camera(); // glides to the bonfire camera and back (cl_rest.qc)

	FishingLines_Draw(); // rod tip to bobber, needs the final camera position (cl_misc.qc)
	WG_DrawRings(); // the posts of Conquest (cl_wargames.qc)
	FishRipples_Draw(); // fishing node surface rings, the night cue (cl_misc.qc)
	Storm_Update(); // storm level, lightning flashes and thunder (cl_storm.qc)
	Dusk_Update(); // the Duskmarch: how dark it is here (cl_dusk.qc)
	DayNight_Update(); // time of day: light, fog, sky, entity light, from the server clock (cl_daynight.qc)
	SkyOrb_Update(); // sun and moon: positions from the hour, quads in the sky, needs the final camera (cl_sky.qc)
	Storm_DrawBolts(); // lightning bolts, needs the final camera position (cl_storm.qc)
	Weather_Update(); // rain around the camera, also needs the final camera position (cl_weather.qc)
	Water_Update(); // water shader lighting from time of day + rain (cl_water.qc)
	Wind_Update(); // tree leaf wind from the rain: stronger in showers, blowing with the rain (cl_wind.qc)
	Water_DrawPlane(getproperty(VF_ORIGIN), TRUE); // the terrain water plane (cl_water.qc)
	GroundLight_End(); // lamp light for the grass and stones, after every light was added (cl_customdefs.qc)
	Grass_Draw(getproperty(VF_ORIGIN)); // grass tufts around the camera (cl_grass.qc)
	Rocks_Draw(getproperty(VF_ORIGIN)); // stones and gravel around the camera (cl_rocks.qc)
	Dusk_Draw(getproperty(VF_ORIGIN)); // ground mist of the Duskmarch (cl_dusk.qc)
	Dusk_Sounds();
	Birds_Draw(getproperty(VF_ORIGIN)); // birds flying over the overworld, client only (cl_birds.qc)
	Smoke_Update(getproperty(VF_ORIGIN)); // chimney smoke in the towns (cl_smoke.qc)
	Townfolk_Update(); // ambient CSQC-local townspeople near Elderfen town (cl_townfolk.qc)
	TF_Pigeons(); TF_React(); TF_Dogs(); TF_AnimalSounds(); // town life extras (cl_townfolk.qc)
	Stable_Draw(); // the horses at the stable (cl_mount.qc)
	Trail_Draw(); // weapon swing trails, needs the final camera position (cl_trail.qc)
	Whip_Draw(); // (cl_whip.qc)
	Flag_Draw(getproperty(VF_ORIGIN)); // the cloth flags on the summits (cl_flags.qc)
	Maul_Update(); // (cl_maul.qc)
	Giant_RingsDraw(); // (cl_giants.qc)
	Dracula_World(); // the throne room (cl_dracula.qc)
	renderscene(); // does what you think it does
	if (minimap_listener)
		Minimap_RestoreListener(); // the tremor_minimap rendered first this frame and took the sound listener (cl_hud.qc)
	SkyOrb_DrawRays(width, height); // the sun's god rays over the finished 3D view, before any HUD (cl_sky.qc)
	Underwater_Draw(width, height); // MGS2-style underwater screen effect (cl_water.qc)
	Vamp_DrawSight(width, height); // night sight, fever, daylight on the Nightborn (cl_vampire.qc)
	Social_HoverUpdate(getstatf(STAT_MENU)); // player under the mouse cursor, lit up next frame (cl_social.qc)
	Voice_Update(); // voice chat on/off enforcement + who is transmitting (cl_voice.qc), before the HUD draws

	CSQC_DrawMonsterPlaques();
	Giant_Bar(); // (cl_giants.qc)
	Dracula_Hud(); // (cl_dracula.qc)
	CSQC_DrawNPCMarkers(); // "!" / "?" over quest NPCs
	Townfolk_Emotes(); // rare ambient town folk lines (cl_townfolk.qc)
	TF_PetEmotes(); // "<3" over a petted cat/dog (cl_townfolk.qc)

	// Insert your own sui code here, make sure to uncomment sui_input_event as well
	sui_begin(g_width, g_height);
	if (showscores && !WG_Active())
	{
		Hud_Scoreboard([0, 0, 0], virtsize);
	}
	Player_Screen(); // HUD, day/night rendering, etc
	if (getstatf(STAT_LOGGEDIN))
		WG_Hud(); // War Games: ready box, score, table (cl_wargames.qc)

	sui_menu_nav();
	sui_end();

	//
	//
	if (framecount == 10)
		localcmd("exec haze.cfg\n");
	if (pause > 0)
		pauseframe += 1;
	else
		pauseframe = 0;
};

float(string strCommand) CSQC_ConsoleCommand =
{
	float cmd_argc = tokenize(strCommand);

	// Chat keys: Enter, "/" (cl_chat.qc). Before the developer check, so chat works in developer mode too -
	// but not while the CSAddon editor is open, where Enter/"/" belong to editor text fields (csaddon.qc)
	if (ca_editor_open())
	{
		if (argv(0) == "chat_open" || argv(0) == "chat_slash" || argv(0) == "chat_reply")
			return TRUE; // consumed: close the editor to chat
	}
	else if (ChatInput_Command(argv(0)))
		return TRUE;

	// Player physics settings as received from the server (sh_physics.qc)
	if (argv(0) == "tremor_physinfo")
	{
		if (getstatf(STAT_PM_ENABLED))
			print("Tremor physics: ^2ON^7\n");
		else
			print("Tremor physics: ^1OFF^7 (engine physics)\n");
		print(sprintf("  maxslope %g, stepheight %g\n", getstatf(STAT_PM_MAXSLOPE), getstatf(STAT_PM_STEPHEIGHT)));
		print(sprintf("  gravity %g, friction %g, accelerate %g, stopspeed %g\n", getstatf(STAT_PM_GRAVITY), getstatf(STAT_PM_FRICTION), getstatf(STAT_PM_ACCELERATE), getstatf(STAT_PM_STOPSPEED)));
		print(sprintf("  slidemin %g, slidespeed %g, slidecontrol %g\n", getstatf(STAT_PM_SLIDEMIN), getstatf(STAT_PM_SLIDESPEED), getstatf(STAT_PM_SLIDECONTROL)));
		print(sprintf("  current maxspeed %g\n", getstatf(STAT_PM_MAXSPEED)));
		if (localplayer)
			print(sprintf("  you: onground %g, sliding %g\n", (localplayer.flags & FL_ONGROUND) ? 1 : 0, localplayer.pm_sliding));
		return TRUE;
	}

	// CSAddon playtest commands (csaddon.qc): must work with the editor
	// hidden mid-playtest (developer 0), so before the developer check
	if (argv(0) == "ca_playtest_return")
	{
		ca_playtest_return_cmd();
		return TRUE;
	}
	if (argv(0) == "ca_playtest")
	{
		if (ca_editor_open())
			ca_playtest_start();
		else
			print("ca_playtest: open the editor first (entities_editor / terrain_editor / options_editor).\n");
		return TRUE;
	}

	// Brush editor commands (brushedit_*, editor_brushes.qc): consume the command
	// only when the editor actually handles it (it returns FALSE for anything else),
	// so hotbar/jump/dodge/etc. still run while developer mode is on
	if (Dev_Mode())
	{
		if (editor_brushes_command())
			return TRUE;
	}

	// Cheat teleport (server gates on sv_cheats 1, sv_player.qc
	// CSEv_CheatTeleport_v). tp x y z, or tp x y to keep current height.
	if (argv(0) == "tp" || argv(0) == "teleport")
	{
		// Accept "tp -6080 -500 1586" and "tp -6080, -500, 1586":
		// tokenize splits on commas too, so collect numeric tokens
		// and skip bare "," separators.
		float tp_n = 0;
		vector tp_dest = '0 0 0';
		float tp_i;
		for (tp_i = 1; tp_i < cmd_argc; tp_i++)
		{
			string tp_tok = argv(tp_i);
			if (tp_tok == "," || tp_tok == "")
				continue;
			if (tp_n == 0)
				tp_dest_x = stof(tp_tok);
			else if (tp_n == 1)
				tp_dest_y = stof(tp_tok);
			else if (tp_n == 2)
				tp_dest_z = stof(tp_tok);
			tp_n++;
		}
		if (tp_n == 3)
			sendevent("CheatTeleport", "v", tp_dest);
		else if (tp_n == 2 && localplayer)
		{
			tp_dest_z = localplayer.origin_z;
			sendevent("CheatTeleport", "v", tp_dest);
		}
		else
			print("Usage: tp x y z   e.g. tp -6080 -500 1586   (server must have sv_cheats 1)\n");
		return TRUE;
	}

	// Hotbar slot keys 1-9 and 0 (cl_hotbar.qc)
	if (argv(0) == "hotbar")
	{
		Hotbar_Command(argv(1));
		return TRUE;
	}

	float player_menu = getstatf(STAT_MENU);
	float atbonfire = getstatf(STAT_BONFIRE);

	if (!player_menu && !atbonfire && !cursor_mode)
	{
		// Tremor Jump / Dodge / Climb
		if (argv(0) == "+t_jump")
			User_DoJump = TRUE;
		if (argv(0) == "-t_jump")
			User_DoJump = FALSE;

		 // Tremor Attack
		if (argv(0) == "t_attack")
			User_DoAttack = TRUE;
	}

	if (argv(0) == "+sprint")
		sendevent("Sprint", "f", 1);
	if (argv(0) == "-sprint")
		sendevent("Sprint", "f", 0);
	if (argv(0) == "toggle_crouch")
		sendevent("PlayerCrouch", "");
	if (argv(0) == "target")
		LockOn_Toggle = TRUE;
	if (argv(0) == "targetcycle")
		LockOn_CycleToggle = TRUE;
	if (argv(0) == "cast")
	{
		if (lock_on_active)
			sendevent("DoAttack_Magic", "v", lockon_angles);
		else
			sendevent("DoAttack_Magic", "v", [0,0,0]); // send nothing when lock-on is off
	}
	if (argv(0) == "show_character")
	{
		sendevent("PlayerShowStats", "");
	}
	if (argv(0) == "show_inventory")
	{
		sendevent("PlayerShowInventory", "");
	}
	if (argv(0) == "show_magic")
	{
		sendevent("PlayerShowMagic", "");
	}
	if (argv(0) == "show_questlog")
	{
		sendevent("PlayerShowQuestLog", "");
	}
	if (argv(0) == "show_map")
		sendevent("PlayerShowWorldMap", "");
	if (argv(0) == "show_social")
	{
		sendevent("PlayerShowSocial", "");
	}
	if (argv(0) == "toggle_camera") // the camera key itself is handled in CSQC_InputEvent (tap = toggle, hold = orbit)
		Camera_RestoreThird(); // command = server restoring saved third person; key tap toggles (cl_camera.qc)
	if (argv(0) == "+showscores")
		showscores = TRUE;
	else if (argv(0) == "-showscores")
		showscores = FALSE;
	if (argv(0) == "toggle_cursor")
	{
		if (!player_menu)
		{
			if (!cursor_mode)
				cursor_mode = TRUE;
			else
				cursor_mode = FALSE;
		}
	}
	return FALSE;
};

float(float evtype, float scanx, float chary, float devid) CSQC_InputEvent =
{
	// Which device is in use, and the stick values (sui_pad.qc). Everything else reads the sticks from there:
	// the engine's stick-as-key events are swallowed (up and down are swapped in its Windows code)
	float pad_used = Pad_Track(evtype, scanx, chary, devid);
	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP)
	{
		if (Pad_IsThumbDir(scanx))
			return TRUE;
	}
	// A nudged mouse doesn't move the controller's selection
	if (evtype == IE_MOUSEABS && pad_active && pad_ui)
		return TRUE;
	// The axes arrive every frame, also with the sticks at rest: not a sign of life for the idle camera
	float input_active = (evtype != IE_JOYAXIS || pad_used);

	// Shared on-screen keyboard (sui_keyboard.qc): modal controller text entry, plus the
	// releases of keys it consumed, before chat / SUI / gameplay input.
	if (evtype == IE_KEYDOWN || evtype == IE_KEYUP || evtype == IE_FOCUS)
	{
		if (SuiKeyboard_InputEvent(evtype, scanx, chary, devid))
		{
			last_input_time = time;
			player_idle = FALSE;
			return TRUE;
		}
	}

	// Chat scrollback (cl_chat.qc): the wheel over the chat box, or anywhere while typing.
	// Not while the CSAddon editor is open: the wheel belongs to editor lists there.
	if (!ca_editor_open())
	{
		if (WorldMap_ScrollInput(evtype, scanx)) // cl_worldmap.qc
		{
			last_input_time = time;
			player_idle = FALSE;
			return TRUE;
		}
		if (Chat_ScrollInput(evtype, scanx))
		{
			last_input_time = time;
			player_idle = FALSE;
			return TRUE;
		}
		if (QuestTracker_ScrollInput(evtype, scanx)) // cl_hud_quest.qc
		{
			last_input_time = time;
			player_idle = FALSE;
			return TRUE;
		}
	}

	// Typing in the chat input box (cl_chat.qc): keys type instead of running their binds.
	// Before the developer check, so the box can be closed in developer mode too.
	if (ChatInput_InputEvent(evtype, scanx, chary))
	{
		last_input_time = time;
		player_idle = FALSE;
		return TRUE;
	}

	// A note is open (cl_castle.qc): use / escape put it back, the wheel scrolls
	if (Note_InputEvent(evtype, scanx))
	{
		last_input_time = time;
		player_idle = FALSE;
		return TRUE;
	}

	// CSAddon playtest return: playtest runs at developer 0, so F9
	// must be caught before the developer gate (wrap_InputEvent is
	// only reached in developer mode, where F9 also works)
	if (ca_pt_state == 2)
	{
		if (evtype == IE_KEYDOWN && scanx == K_F9)
		{
			ca_playtest_return_cmd();
			return TRUE;
		}
	}

	if (Dev_Mode()) // Terrain editor
	{
		if (input_active)
		{
			last_input_time = time;
			player_idle = FALSE;
		}
		// +voip mic-open state (cl_voice.qc) still tracks in the editor,
		// unless the key is being typed into an editor text field
		if (evtype == IE_KEYDOWN || evtype == IE_KEYUP)
		{
			if (getkeybind(scanx) == "+voip")
			{
				if (!ca_typing_context())
					Voice_PTTKey(evtype == IE_KEYDOWN);
			}
		}
		return wrap_InputEvent(evtype, scanx, chary, devid);
	}

	if (input_active)
	{
		last_input_time = time;
		player_idle = FALSE;
	}

	float player_menu = getstatf(STAT_MENU);
	float player_lockview = getstatf(STAT_LOCKVIEW);
	float health = getstatf(STAT_HEALTH);
	float atbonfire = getstatf(STAT_BONFIRE);

	// A menu screen or the cursor is up: controller keys navigate it (cl_gamepad.qc)
	float ui_active = FALSE;
	if (player_menu > 1 || cursor_mode)
		ui_active = TRUE;

	// Enter in a Social screen text field submits it, before the UI would take it as a click (cl_social.qc)
	if (Social_EnterKey(evtype, scanx))
		return TRUE;
	if (GBank_EnterKey(evtype, scanx)) // same for the guild bank's tab name field (cl_guildbank.qc)
		return TRUE;
	// Enter on the account / character select screens (cl_login.qc): login, enter world, create
	if (Login_EnterKey(evtype, scanx))
		return TRUE;

	// Send input to UI if a menu is active, or cursor mode is toggled on
	// (the login/select screens send input to the UI themselves further down, don't send it twice)
	if ((player_menu > 1 || cursor_mode) && player_menu != MENU_LOGIN && player_menu != MENU_CHARSELECT)
		sui_input_event(evtype, scanx, chary, devid);

	// Normal gameplay input handling (never on the account / character select screens)
	if (player_menu != MENU_LOGIN && player_menu != MENU_CHARSELECT)
	{
		// Controller sticks (cl_gamepad.qc). TRUE zeroes the axis for the engine
		if (evtype == IE_JOYAXIS)
			return Gamepad_Axis(scanx, player_lockview);
		if (evtype == IE_FOCUS)
			Gamepad_Reset(); // a trigger release can be lost with the window focus

		switch (evtype)
		{
			case IE_KEYDOWN:
			{
				string bind = getkeybind(scanx);

				// Controller (cl_gamepad.qc): the LT layer, then B acts as Escape while a menu / the cursor is up
				if (Gamepad_KeyDown(scanx, ui_active, player_menu, health))
					return TRUE;
				if (ui_active)
				{
					if (scanx == K_GP_B)
						bind = "togglemenu";
				}

				// Social (cl_social.qc): typing in a Social screen field, the right-click player menu in
				// cursor mode, Escape closing the player menu / inspect window
				if (Social_KeyDown(player_menu, scanx, bind))
					return TRUE;

				// Typing in a guild bank / personal bank text field (cl_guildbank.qc)
				if (GBank_KeyDown(player_menu, scanx))
					return TRUE;

				// Camera key: tap toggles first / third person on release, hold + mouse orbits (cl_camera.qc).
				// Swallowed here so the toggle_camera bind doesn't also fire on the press.
				if (bind == "toggle_camera")
				{
					if (!player_menu && !atbonfire && !cursor_mode && health > 0)
					{
						if (CameraOrbit_KeyDown(scanx))
							return TRUE;
					}
				}

				// Hotbar on the inventory / magic screens: right-click clears the slot under the
				// cursor or cancels binding, Escape cancels binding before it closes the screen (cl_hotbar.qc).
				// Nested ifs on purpose: && doesn't short-circuit here (fteqcc.ini "flag lo false"), so
				// "a && f()" would call f() on every key press.
				if (scanx == K_MOUSE2)
				{
					if (Hotbar_RightClick(player_menu))
						return TRUE;
				}
				if (bind == "togglemenu")
				{
					if (Hotbar_CancelPick())
						return TRUE;
				}

				// Escape closes existing menus
				if (bind == "togglemenu" && player_menu > 0)
				{
					sendevent("ShutDownMenus", "");
					return TRUE;
				}

				if (bind == "+jump") // block jump
					return TRUE;
				if (bind == "+attack") // block attack
					return TRUE;

				if (atbonfire || player_menu > 0) // Disable movement keys at bonfire/menu stuff
				{
					if (bind == "+forward" || bind == "+back" || bind == "+moveleft" || bind == "+moveright")
						return TRUE; // block movement
				}

				// Pet the town cat/dog (cl_townfolk.qc): use key in
				// plain gameplay only. TF_PetUseKey itself refuses
				// when an NPC/bonfire/chest/door use is in range, so
				// real interactions keep priority; consuming the
				// press stops the server's "nothing there" reply.
				// GP_X is bound +button3 in tremor-gamepad.cfg.
				if (bind == "+button3" || bind == "+use")
				{
					if (!player_menu && !atbonfire && !cursor_mode && health > 0)
					{
						if (TF_PetUseKey())
							return TRUE;
					}
				}

				if (bind == "+voip")
					Voice_PTTKey(TRUE); // mic-open yellow state (cl_voice.qc)
				if (bind == "+moveleft")
					button_left = TRUE;
				if (bind == "+moveright")
					button_right = TRUE;
				if (bind == "+forward")
					button_up = TRUE;
				if (bind == "+back")
					button_down = TRUE;

				if (bind == "+button4")
				{
					if (cursor_mode)
					{
						button4 = FALSE;
						return TRUE; // right-click belongs to the cursor UI, never block
					}
					button4 = TRUE;
				}

				// Controller keys don't reach the world binds while a menu / the cursor is up (cl_gamepad.qc)
				if (Gamepad_UIKey(scanx, ui_active, player_menu))
					return TRUE;

				return FALSE;
			}
			case IE_KEYUP:
			{
				if (Gamepad_KeyUp(scanx)) // controller key release: pairs with whatever its press did (cl_gamepad.qc)
					return TRUE;

				if (CameraOrbit_KeyUp(scanx)) // camera key released (cl_camera.qc)
					return TRUE;

				bind = getkeybind(scanx);

				if (bind == "+voip")
					Voice_PTTKey(FALSE);
				if (bind == "+moveleft")
					button_left = FALSE;
				if (bind == "+moveright")
					button_right = FALSE;
				if (bind == "+forward")
					button_up = FALSE;
				if (bind == "+back")
					button_down = FALSE;

				if (bind == "+button4")
					button4 = FALSE;

				return FALSE;
			}
			case IE_MOUSEDELTA:
			{
				// Camera key held: the mouse orbits the camera instead of turning the player (cl_camera.qc)
				if (CameraOrbit_MouseDelta(scanx, chary))
					return TRUE;

				// Disable mouse look under conditions
				if (player_lockview > time || health <= 0 || lock_on_active || atbonfire)
					return TRUE;
				else
					return FALSE;
			}
			case IE_MOUSEABS: // Mouse Absolute (UI cursor)
			{
				cursor_pos_x = scanx;
				cursor_pos_y = chary;
				return FALSE;
			}
		}
		return FALSE;
	}
	else
	{
		sui_input_event(evtype, scanx, chary, devid); // Menu input only (login or special screens)
		return TRUE;
	}

	return FALSE;
};

// Store one raw chat message; the chat box wraps it to its own width when it draws
void(string msg) CSQC_AddChatMessage =
{
    float i;

    if (chat_msgs[MAX_CHAT_MSGS - 1] != "")
        strunzone(chat_msgs[MAX_CHAT_MSGS - 1]);

    // shift everything down
    for (i = MAX_CHAT_MSGS - 1; i > 0; i--)
    {
        chat_msgs[i] = chat_msgs[i - 1];
        chat_msg_times[i] = chat_msg_times[i - 1];
    }

    chat_msgs[0] = strzone(msg);
    chat_msg_times[0] = time;
    chat_wrap_dirty = TRUE;
    chat_wrap_newmsg = TRUE; // anchor a scrolled-up view in Chat_Rewrap (cl_hud.qc)
};

string(string s) StripColors =
{
    string out = "";
    float i = 0;
    float len = strlen(s);

    while (i < len)
    {
        if (substring(s, i, 1) == "^")
        {
            i += 2; // skip ^ and next char
            continue;
        }

        out = strcat(out, substring(s, i, 1));
        i++;
    }

    return out;
};

// Add a chat line (may hold several lines separated by \n).
// Wrapping to the box width happens in Draw_ChatLog (Chat_Rewrap, cl_hud.qc), by measured pixel width.
void(string msg) CSQC_WrapAndAddChat =
{
    float nl;

    // drop trailing newlines (server prints often end with one)
    while (strlen(msg) > 0 && substring(msg, strlen(msg) - 1, 1) == "\n")
        msg = substring(msg, 0, strlen(msg) - 1);

    nl = strstrofs(msg, "\n", 0);
    while (nl >= 0)
    {
        CSQC_AddChatMessage(substring(msg, 0, nl));
        msg = substring(msg, nl + 1, -1);
        nl = strstrofs(msg, "\n", 0);
    }

    if (msg != "")
        CSQC_AddChatMessage(msg);
};

void(entity speaker, string msg) FloatingText_Add =
{
    if (!speaker)
        return;

    speaker.floattext_msg = msg;
    speaker.floattext_time = time + 6;
};

void(string name, string token) User_ReceiveLoginToken;
void(float buff_type, float duration) Social_FoodBuffUpdate;
void() CSQC_Parse_Event =
{
	int i;
	float event = readbyte();
	if (event == CSQC_DUSKNOTE)
		Note_Parse(); // cl_castle.qc
	if (event == CSQC_FOODBUFF)
	{
		// read into locals: the order function arguments are evaluated in isn't guaranteed
		float food_type_in = readbyte();
		float food_secs_in = readfloat();
		Social_FoodBuffUpdate(food_type_in, food_secs_in);
	}

	if (event == CSQC_AURAS)
		Auras_Read();
	if (event == CSQC_WARGAMES)
		WG_Read(); // cl_wargames.qc
	if (event == CSQC_WORLDMAP)
		WM_Read(); // cl_worldmap.qc
	if (event == CSQC_TRANSPORT)
		Transport_Read(); // cl_transport.qc
	if (event == CSQC_VAMPIRE)
		Vamp_Read(); // Blood Fever, Nightborn (cl_vampire.qc)

	// inventory update: full list (mode 0) or only the changed slots (mode 1, sv_inventory.qc).
	// The delta arrives on the reliable channel, in order, so the local list stays in sync.
	if (event == CSQC_INVENTORY)
	{
        float inv_mode = readbyte();
        if (inv_mode == 0)
        {
            inv_count = readbyte();
            for (i = 0; i < inv_count; i++)
            {
                // Read every entry even when there is no room, so nothing is
                // left unread in the message; only store the first
                // MAX_INVENTORY, a count past the array would write out of bounds.
                string inv_name = readstring();
                float inv_amount = readfloat();
                if (i < MAX_INVENTORY)
                {
                    inventory[i] = inv_name;
                    inventory_count[i] = inv_amount;
                }
            }
            if (inv_count > MAX_INVENTORY)
                inv_count = MAX_INVENTORY;
        }
        else
        {
            inv_count = readbyte();
            float nchanged = readbyte();
            for (i = 0; i < nchanged; i++)
            {
                float idx = readbyte();
                // Read the entry even when the index is out of range, so the
                // stream stays in sync; only store in-range slots.
                string inv_name = readstring();
                float inv_amount = readfloat();
                if (idx < MAX_INVENTORY)
                {
                    inventory[idx] = inv_name;
                    inventory_count[idx] = inv_amount;
                }
            }
            if (inv_count > MAX_INVENTORY)
                inv_count = MAX_INVENTORY;
        }
	}
	//
	// NPC interaction update
	//

	// "!" / "?" quest markers over NPCs, replaces the whole list
	if (event == CSQC_NPCMARKERS)
	{
		float marker_count = readbyte();
		npc_marker_count = 0;
		for (i = 0; i < marker_count; i++)
		{
			float marker_ent = readentitynum();
			float marker_type = readbyte();
			if (npc_marker_count < NPC_MAX_MARKERS)
			{
				npc_marker_ent[npc_marker_count] = marker_ent;
				npc_marker_type[npc_marker_count] = marker_type;
				npc_marker_count++;
			}
		}
	}

	// NPC dialogue text, in chunks so long dialogue can't overflow a message
	if (event == CSQC_NPCDIALOGUE)
	{
		float npc_part = readbyte();
		string npc_chunk = readstring();
		if (!npc_part)
			npc_dialogue = npc_chunk;
		else
			npc_dialogue = strcat(npc_dialogue, npc_chunk);
	}

	if (event == CSQC_NPCINFO)
	{
		float b;

		npc_name = readstring(); // dialogue text arrives separately in CSQC_NPCDIALOGUE

		//
		// Available quests
		//

		npc_available_count = readbyte();

		if (npc_available_count > 32)
			npc_available_count = 32;

		for (b = 0; b < npc_available_count; b++)
		{
			npc_available_id[b] = readstring();
			npc_available_name[b] = readstring();
			npc_available_repeatable[b] = readbyte();
		}

		//
		// Clear unused slots
		//

		for (; b < 32; b++)
		{
			npc_available_id[b] = "";
			npc_available_name[b] = "";
			npc_available_repeatable[b] = FALSE;
		}

		//
		// Turn-in quests
		//

		npc_turnin_count = readbyte();
		if (npc_turnin_count > 32)
			npc_turnin_count = 32;

		for (b = 0; b < npc_turnin_count; b++)
		{
			npc_turnin_id[b] = readstring();
			npc_turnin_name[b] = readstring();
			npc_turnin_repeatable[b] = readbyte();
		}

		//
		// Clear unused slots
		//

		for (; b < 32; b++)
		{
			npc_turnin_id[b] = "";
			npc_turnin_name[b] = "";
			npc_turnin_repeatable[b] = FALSE;
		}

		//
		// Repeatable quests on cooldown (greyed out, with a timer)
		//

		npc_cooldown_count = readbyte();
		if (npc_cooldown_count > 32)
			npc_cooldown_count = 32;

		for (b = 0; b < npc_cooldown_count; b++)
		{
			npc_cooldown_id[b] = readstring();
			npc_cooldown_name[b] = readstring();
			npc_cooldown_end[b] = cltime + readfloat();
		}

		for (; b < 32; b++)
		{
			npc_cooldown_id[b] = "";
			npc_cooldown_name[b] = "";
			npc_cooldown_end[b] = 0;
		}
	}
	// inventory update from an NPC
	if (event == CSQC_INVENTORY_NPC)
	{
        float npc_first = readbyte(); // a long stock comes in several packets
        npc_inv_count = npc_first + readbyte();
        for (i = npc_first; i < npc_inv_count; i++)
        {
            // Read every entry even when there is no room, so nothing is left
            // unread in the message; only store the first MAX_VENDOR_STOCK.
            string npc_inv_name = readstring();
            float npc_inv_price = readfloat();
            if (i < MAX_VENDOR_STOCK)
            {
                npc_inventory[i] = npc_inv_name;
                npc_inventory_gold[i] = npc_inv_price;
            }
        }
        if (npc_inv_count > MAX_VENDOR_STOCK)
            npc_inv_count = MAX_VENDOR_STOCK;
	}
	// time of day for day / night effects
	if (event == CSQC_TIMEOFDAY)
	{
		timeofday = readbyte();
		timeofday_received = TRUE;
		CSQC_DayNight_Update();
	}

	// motd
	if (event == CSQC_MOTD)
		motd = readstring();

	if (event == CSQC_DAMAGENUM)
	{
		vector dorg;
		dorg_x = readcoord(); dorg_y = readcoord(); dorg_z = readcoord();
		float damt = readshort();
		float dkind = readbyte();
		DamageNum_Add(dorg, damt, dkind);
	}

	// hotbar slots (cl_hotbar.qc)
	if (event == CSQC_HOTBAR)
		Hotbar_Parse();

	// friends, guild, invitations, inspect (cl_social.qc)
	if (event >= CSQC_SOCIAL_FRIENDS)
	{
		if (event <= CSQC_SOCIAL_INSPECT)
			Social_Parse(event);
	}

	// marriage and sparring (cl_social.qc). Separate range: the marriage ids (42-44) and spar
	// ids (45-46) sit above CSQC_SOCIAL_INSPECT (36), so the block above never routes them,
	// and an unrouted event leaves its payload in the stream and desyncs the client
	// (crash on login, 2026-12-08).
	if (event >= CSQC_SOCIAL_MARRIAGE)
	{
		if (event <= CSQC_SOCIAL_SPAR)
			Social_Parse(event);
	}

	// party frames + invitation (cl_social.qc)
	if (event >= CSQC_PARTY)
	{
		if (event <= CSQC_PARTY_INVITE)
			Social_Parse(event);
	}

	// guild bank (cl_guildbank.qc)
	if (event >= CSQC_GBANK_INFO)
	{
		if (event <= CSQC_GBANK_LOG)
			GBank_Parse(event);
	}

	// magic update
	if (event == CSQC_MAGIC)
	{
        spell_count = readbyte();
        for (i = 0; i < spell_count; i++)
        {
            // Read every entry even when there is no room, so nothing is left
            // unread in the message; only store the first MAX_SPELLS.
            string spell_name = readstring();
            if (i < MAX_SPELLS)
                spell[i] = spell_name;
        }
        if (spell_count > MAX_SPELLS)
            spell_count = MAX_SPELLS;
	}
	// last login update, for map transfers
	if (event == CSQC_LASTLOGIN)
		User_ResumeCharacter_MapTransfer();
	if (event == CSQC_LOGINTOKEN)
	{
		string token_name = readstring();
		string token = readstring();
		User_ReceiveLoginToken(token_name, token);
	}
	// character select (cl_login.qc): list header, one entry per character,
	// auth result for the panel status line. Routed explicitly like the
	// social ranges above: an unrouted event desyncs the client.
	if (event == CSQC_CHARLIST)
		Login_ParseCharList();
	if (event == CSQC_CHARENTRY)
		Login_ParseCharEntry();
	if (event == CSQC_AUTHRESULT)
		Login_ParseAuthResult();
	// price of a change at the barber (cl_appearance.qc)
	if (event == CSQC_BARBER_INFO)
	{
		barber_price = readfloat();
		barber_price_seen = TRUE;
		// sent once per window open: start the picker from the current look (deterministic,
		// unlike a time-gap check, which breaks when map time resets on transfer)
		if (localplayer)
		{
			appearance_skin = localplayer.skintone;
			appearance_hair = localplayer.haircolor;
			appearance_eyes = localplayer.eyecolor;
			appearance_style = localplayer.hairstyle;
		}
		barber_seen = time;
	}
	// CSAddon live placement ack + list (editor_ents.qc / sv_placed.qc)
	if (event == CSQC_PLACED)
		ee_parse_placed();
	// CSAddon existing area entities ack + list (editor_ents.qc / sv_areaedit.qc)
	if (event == CSQC_AREA)
		ee_parse_area();
	// CSAddon playtest state (editor_ents.qc stub / sv_playtest.qc; shell owns UI)
	if (event == CSQC_PLAYTEST)
		ee_parse_playtest();
	if (event == CSQC_WRITESPARM)
	{
		sParms_Write();
		Chat_TransferSave(); // the chat box survives the map change (cl_chat.qc)
	}
	if (event == CSQC_READSPARM)
		sParms_Read();
	if (event == CSQC_WIPESPARM)
		sParms_Wipe();
	if (event == CSQC_SAY)
	{
		string msg = readstring();
		CSQC_WrapAndAddChat(msg); // add to chat box
	}
	// Player chat: say, yell, emote, guild, officer, whispers, zone (cl_chat.qc). Replaces CSQC_SAY_NEARBY /
	// CSQC_SAY_ZONE, which the server no longer sends. CSQC_SAY above is still used for system lines.
	if (event == CSQC_CHAT)
		Chat_Receive();
	// buy / sell prices for the shop screen (cl_npc.qc)
	if (event == CSQC_SHOP_PRICES)
		Shop_ParsePrices();
	// Quest log header: clears the log. The quests follow one per CSQC_QUESTENTRY packet
	// (reliable, in order), so the log can't outgrow the size of a single message.
	if (event == CSQC_QUESTINFO)
	{
		float h;
		float p;

		quest_expected = readbyte();

		if (quest_expected > MAX_QUESTS)
			quest_expected = MAX_QUESTS;

		quest_count = 0;
		quest_description_requested = ""; // descriptions cleared below, allow re-request

		//
		// Clear old quests
		//

		for (h = 0; h < MAX_QUESTS; h++)
		{
			quest_log[h].id = "";
			quest_log[h].name = "";
			quest_log[h].description = ""; // stale desc from previous slot occupant; re-requested on view

			quest_log[h].objective_count = 0;

			for (p = 0; p < MAX_QUEST_OBJECTIVES; p++)
			{
				quest_log[h].objective_text[p] = "";
				quest_log[h].objective_progress[p] = 0;
				quest_log[h].objective_needed[p] = 0;
			}

			quest_log[h].status = QUEST_LOCKED;

			quest_log[h].reward_exp = 0;
			quest_log[h].reward_gold = 0;

			quest_log[h].reward_item = "";
			quest_log[h].reward_item_count = 0;
			quest_log[h].repeatable = FALSE;
		}
	}

	// One quest of the log (after a CSQC_QUESTINFO header)
	if (event == CSQC_QUESTENTRY)
	{
		float qobj_count;

		// Read everything even if there's no room, so nothing is left unread in the message
		string qe_id = readstring();
		string qe_name = readstring();
		//quest_log[qe_slot].description = readstring(); // crashes, needs it's own packet

		qobj_count = readbyte();

		float qe_slot = quest_count;
		float qe_keep = (qe_slot < quest_expected && qe_slot < MAX_QUESTS);
		float qe_o;

		if (qe_keep)
		{
			quest_log[qe_slot].id = qe_id;
			quest_log[qe_slot].name = qe_name;
			quest_log[qe_slot].objective_count = min(qobj_count, MAX_QUEST_OBJECTIVES);
		}

		//
		// Objectives
		//

		for (qe_o = 0; qe_o < qobj_count; qe_o++)
		{
			string qe_text = readstring();
			float qe_progress = readshort();
			float qe_needed = readfloat();

			if (qe_keep && qe_o < MAX_QUEST_OBJECTIVES)
			{
				quest_log[qe_slot].objective_text[qe_o] = qe_text;
				quest_log[qe_slot].objective_progress[qe_o] = qe_progress;
				quest_log[qe_slot].objective_needed[qe_o] = qe_needed;
			}
		}

		//
		// Status and rewards
		//

		float qe_status = readbyte();
		float qe_exp = readfloat();
		float qe_gold = readfloat();
		string qe_item = readstring();
		float qe_item_count = readfloat();
		float qe_repeatable = readbyte();

		if (qe_keep)
		{
			quest_log[qe_slot].status = qe_status;
			quest_log[qe_slot].reward_exp = qe_exp;
			quest_log[qe_slot].reward_gold = qe_gold;
			quest_log[qe_slot].reward_item = qe_item;
			quest_log[qe_slot].reward_item_count = qe_item_count;
			quest_log[qe_slot].repeatable = qe_repeatable;
			quest_count = qe_slot + 1;
		}
	}

	// Objective progress changed (sent instead of the whole log, see Quest_SendProgress)
	if (event == CSQC_QUEST_PROGRESS)
	{
		string qp_id = readstring();
		float qp_objective = readbyte();
		float qp_progress = readshort();
		float qp_i;

		for (qp_i = 0; qp_i < quest_count; qp_i++)
		{
			if (quest_log[qp_i].id == qp_id)
			{
				if (qp_objective < quest_log[qp_i].objective_count)
					quest_log[qp_i].objective_progress[qp_objective] = qp_progress;
				break;
			}
		}
	}

	// One line for the "event" console (was stuffcmd "conecho event ...")
	if (event == CSQC_EVENTLOG)
	{
		string ev_text = readstring();

		// conecho always ended the line itself, and the old command text ended at the first newline
		while (substring(ev_text, -1, 1) == "\n")
			ev_text = substring(ev_text, 0, strlen(ev_text) - 1);

		con_printf("event", "%s\n", ev_text);
	}

	// Common event lines, sent as an id + number (EVLOG_* in enums.qc), same text as before
	if (event == CSQC_EVENTLOG_ID)
	{
		float ev_id = readbyte();
		float ev_value = readfloat();

		// The server sends the shown damage already (DoDamage): at least 1
		// for any hit that got through. The max() here is belt-and-braces so
		// a fractional value from an older server can never print "0 damage"
		// for a hit that visibly took HP off the truncating HUD.
		if (ev_id == EVLOG_HIT)
			con_printf("event", "%s\n", strcat("You hit for ^2", ftos(max(1, floor(ev_value))), " ^7damage"));
		else if (ev_id == EVLOG_TAKEN)
			con_printf("event", "%s\n", strcat("You've taken ^1", ftos(max(1, floor(ev_value))), " ^7damage"));
		else if (ev_id == EVLOG_STAGGERED)
			con_printf("event", "%s\n", "^1You've been staggered!");
		else if (ev_id == EVLOG_PARRY)
			con_printf("event", "%s\n", "^2Successful parry!");
		else if (ev_id == EVLOG_BACKSTAB)
			con_printf("event", "%s\n", sprintf("^1Backstab! +%g damage !!", ev_value));
		else if (ev_id == EVLOG_ENGAGE)
			con_printf("event", "%s\n", "^1You engage in combat!");
		Gamepad_RumbleEvent(ev_id, ev_value); // cl_gamepad.qc
	}

	// Sound for this player only (was stuffcmd "play ...")
	if (event == CSQC_LOCALSOUND)
		localsound(readstring());

	// Lightning strike, purely for show (cl_storm.qc)
	if (event == CSQC_LIGHTNING)
		Storm_ParseStrike();

	if (event == CSQC_QUEST_NOTIFY)
	{
		// A new notification replaces any older quest notification.
		quest_complete_time = 0;
		quest_complete_name = "";

		quest_notify_image = "progs/q_acpt.png"; // no longer sent by the server
		quest_notify_name = readstring();

		quest_notify_time = time + 6;
	}
	if (event == CSQC_QUEST_COMPLETE)
	{
		// Keep accepted and completed notifications mutually exclusive.
		quest_notify_time = 0;
		quest_notify_name = "";
		quest_notify_image = "";

		quest_complete_name = readstring();

		quest_complete_time = time + 6;
		quest_complete_alpha = 1;
		localsound("q_cmplt.wav");
	}
	if (event == CSQC_QUEST_PREVIEW)
	{
		quest_preview_id = readstring();
		quest_preview_name = readstring();
		quest_preview_description = readstring();
		quest_preview_objective = readstring();

		quest_preview_level = readfloat();

		quest_preview_reward_exp = readfloat();
		quest_preview_reward_gold = readfloat();

		quest_preview_reward_item = readstring();
		quest_preview_reward_item_count = readfloat();
		// The preview packet already carries the full description (Quest_SendPreview, sv_quest.qc),
		// so no separate QuestDescription request is needed here.
	}
	if (event == CSQC_QUEST_OBJECTIVE_COMPLETE)
	{
		localsound("objcomplete.wav");
		quest_objective_notify_text = readstring();
		quest_objective_notify_time = time + 3;
	}
	if (event == CSQC_QUESTDETAILS)
	{
		float x;
		string id;
		string desc;

		id = readstring();
		desc = readstring();

		// Quest Log
		for (x = 0; x < quest_count; x++)
		{
			if (quest_log[x].id == id)
			{
				quest_log[x].description = desc;
				break;
			}
		}

		// NPC Preview
		if (quest_preview_id == id)
			quest_preview_description = desc;
	}
};

.vector prediction_error;
.float prediction_error_time;
void(float flIsNew) CSQC_Ent_Update =
{
    float flEntType = readbyte();

    if (flEntType == ENT_PLAYER)
    {
		float deltaFlags = readshort();
		if (deltaFlags < 0)
			deltaFlags += 65536; // ESF_FULLPREC (32768) arrives as the sign bit
		float fullprec = (deltaFlags & ESF_FULLPREC); // own player / demo: full precision origin + velocity (enums.qc)

        if (flIsNew)
        {
            self.classname = "player";
            self.solid = SOLID_TRIGGER;
            self.predraw = Player_PreDraw;
            self.drawmask = MASK_ENGINE;
            self.view_ofs = '0 0 48';
            self.worldlight = TRUE;
            if (timeofday_received) // day / night lighting now, not only at the next time-of-day change (also after coming back into range)
                DayNight_ApplyLight(self);
            setsize(self, [-16, -16, 0], [16, 16, 56]);

            self.prediction_error = '0 0 0';
            self.prediction_error_time = 0;
        }
        if (self.entnum == player_localentnum)
            localplayer = self;
        // The entity's origin/velocity hold PREDICTED (local player) or INTERPOLATED
        // (other players) values here, not the last server state. Fields the server
        // didn't resend are unchanged server-side, so restore the last server snapshot
        // before applying the deltas; otherwise entity_state_update() below stores the
        // predicted values as if they were authoritative and the error never corrects.
        if (!flIsNew)
        {
            self.origin = self.last_origin;
            self.angles = self.last_angles;
            self.velocity = self.last_velocity;
        }

        vector oldOrigin = self.origin;

        // --- Update origin if flagged ---
        if (deltaFlags & ESF_ORIGIN)
        {
			if (fullprec)
			{
				self.origin_x = readcoord();
				self.origin_y = readcoord();
				self.origin_z = readcoord();
			}
			else
			{
				if (deltaFlags & ESF_MODEL) // in full
				{
					self.net_org_x = Net_ReadOrgQ();
					self.net_org_y = Net_ReadOrgQ();
					self.net_org_z = Net_ReadOrgQ();
				}
				else
				{
					self.net_org_x = Net_ReadOrgNear(self.net_org_x);
					self.net_org_y = Net_ReadOrgNear(self.net_org_y);
					self.net_org_z = Net_ReadOrgNear(self.net_org_z);
				}
				self.origin = self.net_org;
			}

            // --- Local player auto-resync ---
            if (self.entnum == player_localentnum)
            {
				/*
                vPlayerOrigin = self.origin;
                vPlayerOriginOld = self.origin;
                vPlayerOriginOld_z = self.origin_z;
                vPlayerVelocity = self.velocity;
                */
                self.prediction_error_time = time;
            }
        }

        // --- Update other fields as usual ---
        // Must match Player_SendEntity (sv_player.qc)
        if (deltaFlags & ESF_ANGLES) // yaw in hundredths of a degree, then the view pitch in 2 degree steps (only bends the spine, see Anim_Lean)
        {
            self.angles_x = 0;
            self.angles_y = readshort() / 100;
            self.angles_z = 0;
            self.look_pitch = readchar() * 2;
        }
        if (deltaFlags & ESF_VELOCITY)
        {
			if (fullprec) // whole units
			{
				self.velocity_x = readshort();
				self.velocity_y = readshort();
				self.velocity_z = readshort();
			}
			else // 8 unit steps
			{
				self.velocity_x = Net_ReadVelQ();
				self.velocity_y = Net_ReadVelQ();
				self.velocity_z = Net_ReadVelQ();
			}
        }
        if (deltaFlags & ESF_FLAGS)
        {
            // only the bits the client uses: 1 = FL_ONGROUND, 2 = FL_CLIENT, 4 = sliding (sh_physics.qc PMNET_*)
            float netflags = readbyte();
            self.last_netflags = netflags; // prediction starts from this ground state (entity_predict)
            if (netflags & PMNET_ONGROUND) self.flags |= FL_ONGROUND; else self.flags &= ~FL_ONGROUND;
            if (netflags & PMNET_CLIENT) self.flags |= FL_CLIENT; else self.flags &= ~FL_CLIENT;
            self.pm_sliding = (netflags & PMNET_SLIDING) ? TRUE : FALSE;
            self.mount = floor(netflags / PMNET_MOUNT) & 7; // cl_mount.qc
        }
        if (deltaFlags & ESF_EFFECTS)
        {
            self.effects = readfloat();
            self.alpha = readbyte() / 255; // stealth transparency (0 = opaque)
        }
        if (deltaFlags & ESF_MODEL) self.modelindex = readshort();
        if (deltaFlags & ESF_NAME) self.netname = readstring();
        // ESF_HEALTH carries mana too (target frame, cl_social.qc): no send-flag bit was free
        if (deltaFlags & ESF_HEALTH)
        {
            float vital = readbyte(); // PV_*
            if (vital & PV_HEALTH) self.health = readshort();
            if (vital & PV_MAXHEALTH) self.max_health = readshort();
            if (vital & PV_MANA) self.mana = readshort();
            if (vital & PV_MAXMANA) self.max_mana = readshort();
        }
        if (deltaFlags & ESF_LEVEL) self.level = readbyte();
        if (deltaFlags & ESF_PVP)
        {
            float pvpbyte = readbyte(); // Player_PvpByte (sv_player.qc)
            self.pvp = pvpbyte & 3;
            self.wg_team = floor(pvpbyte / 4) & 3;
            self.wg_carry = floor(pvpbyte / 16) & 3;
        }
        // EQUIPMENT: a mask first, then only the changed slots (sv_player.qc, 2026-12-08).
        // Slots not in the mask keep the value from the last update.
        if (deltaFlags & ESF_EQUIPMENT)
        {
            float eqmask = readshort();
            if (eqmask & EQUIP_SEND_MAINHAND) self.main_hand = readstring();
            if (eqmask & EQUIP_SEND_OFFHAND) self.off_hand = readstring();
            if (eqmask & EQUIP_SEND_ARMOR) self.armorname = readstring();
            if (eqmask & EQUIP_SEND_HELMET) self.helmetname = readstring();
            if (eqmask & EQUIP_SEND_GREAVES) self.greavesname = readstring();
            if (eqmask & EQUIP_SEND_CAPE) self.capename = readstring();
            if (eqmask & EQUIP_SEND_BOOTS) self.bootsname = readstring();
            if (eqmask & EQUIP_SEND_SHOULDERS) self.shouldersname = readstring();
            if (eqmask & EQUIP_SEND_GLOVES) self.glovesname = readstring();
        }
        if (deltaFlags & ESF_ANIMATION)
        {
            self.anistate = readbyte();
            self.anim_seq = readbyte();
            self.anim_trigger = readbyte(); // last transient clip, for late play after packet loss
            self.anim_trigger_prev = readbyte(); // clip before it, for coalesced double bumps
            float pa = readbyte(); // PA_*
            self.attack_type = pa & 7;
            self.blocking = self.net_blocking = (pa & PA_BLOCK) ? TRUE : FALSE;
            if (pa & PA_CAST)
                self.cast_finished = readfloat();
            else if (self.cast_finished > time) // a timer that isn't there has run out or was called off
                self.cast_finished = 0;
            // First sight (spawn / back in range): the trigger already happened, don't late-play it,
            // and drop any queue / prediction left over from before it left range
            if (flIsNew)
            {
                self.seen_anim_seq = self.anim_seq;
                self.pending_anim1 = 0;
                self.pending_anim2 = 0;
                self.pending_anim3 = 0;
                self.anim_restart_pending = FALSE;
                self.late_anim_until = 0;
                self.late_anim_state = 0;
                Player_ClearPrediction();
                self.attack_buffer_until = 0;
                self.attack_buffer_counter = FALSE;
            }
        }
        if (deltaFlags & ESF_MISC)
        {
            float pm = readbyte(); // PM_*
            float pm2 = readbyte(); // PM2_*
            self.climbing = self.last_climbing = pm & 3;
            self.bonfire = (pm & PM_BONFIRE) ? TRUE : FALSE;
            self.crouch = (pm & PM_CROUCH) ? TRUE : FALSE;
            self.waterlevel = floor(pm / 16) & 3;
            self.dodgedir = pm2 & 15;
            if (pm & PM_LEVITATE)
                self.levitate_finished = readfloat();
            else if (self.levitate_finished > time)
                self.levitate_finished = 0;
            if (pm & PM_MELEE)
                self.melee_finished = readfloat();
            else if (self.melee_finished > time)
                self.melee_finished = 0;
            if (pm2 & PM2_STEP)
                self.stepdodge_counter = readfloat();
            else if (self.stepdodge_counter > time)
                self.stepdodge_counter = 0;
        }
        if (deltaFlags & ESF_SOCIAL) // guild + spouse names + admin flag, drawn under the name tag (cl_social.qc)
        {
            self.guildname = readstring();
            self.spouse = readstring();
            self.is_admin = (readstring() == "1");
            self.helmet_visible = readbyte();
            self.skintone = readbyte();
            self.haircolor = readbyte();
            self.eyecolor = readbyte();
            self.hairstyle = readbyte();
            self.vamp_look = readbyte(); // bit 0 afk, the others VL_* (sh_vampire.qc)
            self.afk = self.vamp_look & VL_AFK;
        }

        // Keep the prediction bounding box in sync with the server's crouch state,
        // otherwise client and server collide differently in tight spaces
        if (deltaFlags & ESF_MISC)
        {
            if (self.crouch)
                setsize(self, [-16, -16, 0], [16, 16, 28]);
            else
                setsize(self, [-16, -16, 0], [16, 16, 56]);
        }

        if (flIsNew)
            setorigin(self, self.origin);

		// Only movement updates go into the interpolation history (health / animation-only updates
		// used to reset it and made moving players hitch)
		if (flIsNew || (deltaFlags & (ESF_ORIGIN | ESF_ANGLES | ESF_VELOCITY)))
		{
			entity_state_update(self, self.origin, self.angles, self.velocity, time);
			if (self.entnum != player_localentnum)
				NS_Update(self, flIsNew, TRUE, 0.05); // smooth on a bad line (cl_netsmooth.qc)
		}
    }

	//
	// Monsters
	//
	if (flEntType == ENT_MONSTER)
	{
		// MW_* in enums.qc. Must match Monster_SendEntity (sv_enemy.qc)
		float mw = readbyte();
		float mw2 = 0;
		if (mw & MW_MORE)
			mw2 = readbyte();

		if (flIsNew)
		{
			self.classname = "monster";
			self.solid = SOLID_SLIDEBOX;
			self.predraw = Monster_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.view_ofs = '0 0 48';
			self.worldlight = TRUE;
			if (timeofday_received) // day / night lighting now, not only at the next time-of-day change (also after coming back into range)
				DayNight_ApplyLight(self);
			self.movetype = MOVETYPE_STEP;
		}

		// origin / angles / velocity hold INTERPOLATED values between updates (entity_interpolate).
		// Start from the last server snapshot, otherwise an update that only changes some of them stores the
		// half-interpolated rest as the new snapshot and the entity lags or stops short of where it really is.
		if (!flIsNew)
		{
			self.origin = self.last_origin;
			self.angles = self.last_angles;
			self.velocity = self.last_velocity;
		}

		if (mw2 & MW2_BASE)
			self.net_base = Net_ReadOrgQ3();
		if (mw & MW_ORG)
			self.origin = (mw & MW_FAR) ? Net_ReadOrgQ3() : Net_ReadBased(self);
		if (mw & MW_YAW)
			self.angles_y = readshort() / 100; // pitch isn't sent; yaw and roll in hundredths of a degree
		if (mw2 & MW2_ROLL)
			self.angles_z = readshort() / 100;
		if (mw & MW_VEL)
		{
			self.velocity_x = Net_ReadVelQ();
			self.velocity_y = Net_ReadVelQ();
			self.velocity_z = Net_ReadVelQ();
		}
		if (mw2 & MW2_FLAGS)
			self.flags = readfloat();
		if (mw2 & MW2_EFFECTS)
			self.effects = readfloat();
		if (mw2 & MW2_MODEL)
			self.modelindex = readshort();
		if (mw & MW_HEALTH)
		{
			self.health = readshort();
			self.max_health = readshort();
		}
		if (mw2 & MW2_NAME)
		{
			self.displayname = readstring();
			self.speed = readbyte();
			self.level = readbyte();
		}
		if (mw & MW_STATE)
		{
			self.alpha = readbyte() / 255; // 0 = opaque
			self.ai_mode = readbyte();
			self.movetype = readbyte();
		}
		if (mw2 & MW2_HANDS)
		{
			self.main_hand = readstring();
			self.off_hand = readstring();
		}
		if (mw & MW_ANIM)
		{
			self.anistate = readbyte();
			self.attack_speed = readbyte() / 10; // sent in tenths
			float seq = readbyte();
			if (seq != self.attack_seq) // a new attack started, restart its clip
			{
				self.attack_seq = seq;
				self.attack_restart = TRUE;
			}
		}

		if (flIsNew || (mw & (MW_ORG | MW_YAW | MW_VEL)))
		{
			entity_state_update(self, self.origin, self.angles, self.velocity, time);
			NS_Update(self, flIsNew, FALSE, 0.1);
		}
	}

	//
	// Water fountain
	//
	if (flEntType == ENT_FOUNTAIN)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "fountain";
			self.solid = SOLID_NOT;
			self.predraw = Fountain_PreDraw;
			self.drawmask = MASK_ENGINE;
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
	}
	
	//
	// Teleport pad (point trigger_teleport: ambient sparkles only, no model)
	//
	if (flEntType == ENT_TELEPORTPAD)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "teleportpad";
			self.solid = SOLID_NOT;
			self.predraw = TeleportPad_PreDraw;
			self.drawmask = MASK_ENGINE;
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
		setorigin(self, self.origin);
	}

	//
	// Wall Torch 1
	//
	if (flEntType == ENT_WALLTORCH1)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "walltorch1";
			self.solid = SOLID_NOT;
			self.predraw = WallTorch1_PreDraw;
			self.drawmask = MASK_ENGINE;
			setmodel(self, "models/walltorch1.glb");
			self.worldlight = TRUE; // day / night lighting: they were black on the overworld
			if (timeofday_received)
				DayNight_ApplyLight(self);
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
		self.angles_x = readcoord();
		self.angles_y = readcoord();
		self.angles_z = readcoord();
	}

	//
	// Wall Torch 2
	//
	if (flEntType == ENT_WALLTORCH2)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "walltorch2";
			self.solid = SOLID_NOT;
			self.predraw = WallTorch2_PreDraw;
			self.drawmask = MASK_ENGINE;
			setmodel(self, "models/walltorch2.glb");
			self.worldlight = TRUE; // day / night lighting: they were black on the overworld
			if (timeofday_received)
				DayNight_ApplyLight(self);
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
		self.angles_x = readcoord();
		self.angles_y = readcoord();
		self.angles_z = readcoord();
	}

	//
	// Dynamic Light
	//
	if (flEntType == ENT_DLIGHT)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "dlight";
			self.is_dlight = TRUE; // DrawDynamicLights
			self.dlight_daydim = TRUE; // dimmed by day (DrawDynamicLights)
			self.solid = SOLID_NOT;
			self.predraw = Dlight_PreDraw;
			self.drawmask = MASK_ENGINE;
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();

		self.color_x = readcoord();
		self.color_y = readcoord();
		self.color_z = readcoord();

		self.pflags = readshort();
		self.light_lev = readshort();
		self.spawnflags = readshort();
		self.style = readbyte();
	}
	
	//
	// Bonfire
	//
	if (flEntType == ENT_BONFIRE)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "dlight";
			self.is_dlight = TRUE; // DrawDynamicLights
			self.solid = SOLID_NOT; // walkable flames (server: SOLID_TRIGGER + bonfire_touch), prediction must not collide with it
			self.predraw = Bonfire_PreDraw;
			self.drawmask = MASK_ENGINE;
			setmodel(self, "models/bonfire.glb");
			setsize(self, [-16, -16, 0], [16, 16, 80]);
		}
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
		setorigin(self, self.origin);
		Bonfire_AmbientSound(self.origin); // once per bonfire: resends / re-entering range used to stack another loop each time
	}
	
	//
	// NPCS
	//
	if (flEntType == ENT_NPC)
	{
		if (flIsNew == TRUE)
		{
			self.classname = "npc";
			self.solid = SOLID_SLIDEBOX;
			setsize(self, [-16, -16, 0], [16, 16, 56]); // as set_npc: had no size, so prediction walked through them
			self.predraw = NPC_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.view_ofs = '0 0 48';
			self.worldlight = TRUE;
			if (timeofday_received) // day / night lighting now, not only at the next time-of-day change (also after coming back into range)
				DayNight_ApplyLight(self);
		}
		self.modelindex = readshort();
		self.origin_x = readcoord();
		self.origin_y = readcoord();
		self.origin_z = readcoord();
		self.idealangles_x = readcoord();
		self.idealangles_y = readcoord();
		self.idealangles_z = readcoord();
		self.part_vfx = readbyte();
		if (self.part_vfx >= 128) // some players don't see this one ("show" / "hide", sv_npc.qc): nobody bumps into him
		{
			self.part_vfx -= 128;
			self.solid = SOLID_NOT;
		}

		setorigin(self, self.origin);
	}
	
	//
	// Allies (Guards, special NPCs)
	//
	if (flEntType == ENT_ALLY)
	{
		// One byte of ALLY_SEND_* flags (enums.qc). Must match Ally_SendEntity (sv_ally.qc)
		deltaFlags = readbyte();

		if (flIsNew)
		{
			self.classname = "ally";
			self.solid = SOLID_SLIDEBOX;
			self.predraw = Ally_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.view_ofs = '0 0 48';
			self.worldlight = TRUE;
			if (timeofday_received) // day / night lighting now, not only at the next time-of-day change (also after coming back into range)
				DayNight_ApplyLight(self);
		}

		// origin / angles hold INTERPOLATED values between updates (entity_interpolate).
		// Start from the last server snapshot, otherwise an update that only changes some of them stores the
		// half-interpolated rest as the new snapshot and the entity lags or stops short of where it really is.
		if (!flIsNew)
		{
			self.origin = self.last_origin;
			self.angles = self.last_angles;
		}
		self.velocity = '0 0 0'; // not sent: guards move by setorigin, their velocity is always 0

		if (deltaFlags & ALLY_SEND_INIT)
		{
			self.modelindex = readshort();
			self.attack_speed = readbyte() / 10; // sent in tenths
			self.net_base = Net_ReadOrgQ3();
		}

		if (deltaFlags & ALLY_SEND_XY)
		{
			if (deltaFlags & ALLY_WIRE_FAR)
			{
				self.origin_x = Net_ReadOrgQ();
				self.origin_y = Net_ReadOrgQ();
			}
			else
			{
				self.origin_x = self.net_base_x + readshort() / 8;
				self.origin_y = self.net_base_y + readshort() / 8;
			}
		}

		if (deltaFlags & ALLY_SEND_Z)
			self.origin_z = (deltaFlags & ALLY_WIRE_FAR) ? Net_ReadOrgQ() : self.net_base_z + readshort() / 8;

		if (deltaFlags & ALLY_SEND_YAW)
		{
			// hundredths of a degree, guards never pitch or roll
			self.angles_x = 0;
			self.angles_y = readshort() / 100;
			self.angles_z = 0;
		}

		if (deltaFlags & ALLY_SEND_ANIM)
		{
			float ally_anim = readbyte();
			self.ally_walk = FALSE;
			if (ally_anim >= ALLY_ANIM_WALK)
			{
				ally_anim -= ALLY_ANIM_WALK;
				self.ally_walk = TRUE; // patrolling: Walk clip instead of Run (cl_ally.qc)
			}
			self.anistate = ally_anim;
		}

		if (flIsNew || (deltaFlags & (ALLY_SEND_XY | ALLY_SEND_Z | ALLY_SEND_YAW)))
		{
			entity_state_update(self, self.origin, self.angles, self.velocity, time);
			NS_Update(self, flIsNew, FALSE, 0.1);
		}
	}
	//
	// Fishing Node
	//
	if (flEntType == ENT_FISHNODE)
	{
		deltaFlags = readshort();

		if (flIsNew)
		{
			self.classname = "fishing_node";
			self.solid = SOLID_NOT;
			self.predraw = FishNode_PreDraw;
			self.drawmask = MASK_ENGINE;
		}

		if (deltaFlags & ESF_ORIGIN)
		{
			self.origin_x = readcoord();
			self.origin_y = readcoord();
			self.origin_z = readcoord();
		}

		if (deltaFlags & ESF_HEALTH)
			self.health = readbyte();

		float is_alive = (self.health > 0);

		// Detect state change
		if (is_alive != self.was_alive)
		{
			if (is_alive)
			{
				// Fade IN
				setmodel(self, "models/fishschool.glb");
				self.alpha = 0;
				self.target_alpha = 1;
				self.fade_speed = 0.5;
			}
			else
			{
				// Fade OUT
				self.target_alpha = 0;
				self.fade_speed = 0.5;
			}

			self.was_alive = is_alive;
		}
	}

	//
	// Arrow: must match Arrow_SendEntity (sv_combat.qc)
	//
	if (flEntType == ENT_ARROW)
	{
		if (flIsNew)
		{
			self.classname = "arrow";
			self.solid = SOLID_NOT;
			self.movetype = MOVETYPE_NONE; // Arrow_PreDraw moves it, not CSQC physics
			self.predraw = Arrow_PreDraw;
			self.drawmask = MASK_ENGINE;
			setmodel(self, "models/arrow.glb");
		}

		self.arrow_org0_x = readcoord();
		self.arrow_org0_y = readcoord();
		self.arrow_org0_z = readcoord();
		self.arrow_vel0_x = readcoord();
		self.arrow_vel0_y = readcoord();
		self.arrow_vel0_z = readcoord();
		self.angles_x = readshort() / 100;
		self.angles_y = readshort() / 100;
		self.angles_z = 0;
		self.arrow_time0 = time;

		self.origin = self.arrow_org0;
		self.arrow_prev = self.origin; // resync: no trail streak across the jump
		setorigin(self, self.origin);
	}

	//
	// Tree / ore node: must match ResNode_SendEntity (sv_misc.qc)
	//
	if (flEntType == ENT_RESNODE)
	{
		float rn_flags = readbyte();

		if (flIsNew)
		{
			self.classname = "resnode";
			self.solid = SOLID_NOT;
			self.movetype = MOVETYPE_NONE;
			self.predraw = ResNode_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.worldlight = TRUE; // day / night lighting, like the server applied before
		}

		if (rn_flags & RN_SEND_INIT)
		{
			self.origin = Net_ReadOrgQ3();
			self.angles_y = readshort() / 100;
			self.angles_z = (rn_flags & RN_WIRE_ROLL) ? readshort() / 100 : 0;
			self.scale = readshort() / 1000;
			setorigin(self, self.origin);
		}

		if (rn_flags & RN_SEND_STATE)
		{
			float rn_model;
			self.rn_state = readbyte();
			rn_model = readshort();
			if (rn_model != self.modelindex)
			{
				// Go through setmodel, not a bare modelindex assignment: hiding a felled
				// tree (modelindex 0) and restoring it on respawn left the entity's model
				// state stale, and respawned trees stopped swaying in the wind (the foliage
				// shader is keyed by model path, scripts/tremor_foliage.shader). setmodel
				// reinitialises model / bounds / skeleton like a fresh spawn.
				if (rn_model)
					setmodel(self, modelnameforindex(rn_model));
				else
					setmodel(self, __NULL__);
				self.frame = 0;
				self.frame1time = 0;
				self.frame2 = 0;
				self.frame2time = 0;
				self.lerpfrac = 0;
				self.angles_x = 0; // a respawned tree stands upright, not at the fall pitch
				self.alpha = 1;
			}
			self.rn_time0 = time - ((rn_flags & RN_WIRE_OLD) ? 25.5 : readbyte() / 10); // how far into this state the server already was

			// Solid for the movement prediction, same boxes as the server (sv_job_wood.qc, sv_job_mining.qc). They were
			// SOLID_NOT here: you predicted straight through a trunk, the server stopped you, and you got pulled back.
			if (self.rn_state == RN_STANDING && rn_model)
			{
				string rn_name = modelnameforindex(rn_model);
				self.solid = SOLID_SLIDEBOX;
				self.rn_use = 0;
				if (substring(rn_name, 0, 12) == "models/herb_")
				{
					self.solid = SOLID_NOT; // walk through it
					for (self.rn_use = 1; self.rn_use < HERBS; self.rn_use++)
						if (rn_name == strcat("models/herb_", strtolower(Herb_Name(self.rn_use)), ".glb"))
							break;
				}
				else if (rn_name == "models/alchemy_table.glb")
				{
					self.rn_use = HERBS + 1;
					setsize(self, [-20, -20, 0], [20, 20, 40]);
				}
				else if (rn_name == "models/tree2.glb")
					setsize(self, [-12, -12, 0], [12, 12, 100]);
				else if (substring(rn_name, 0, 10) == "models/ore")
					setsize(self, [-16, -16, 0], [16, 16, 48]);
				else
					setsize(self, [-16, -16, 0], [16, 16, 100]);
			}
			else
				self.solid = SOLID_NOT;
		}

		if (flIsNew && timeofday_received)
			DayNight_ApplyLight(self);
	}

	//
	// Treasure chest: must match Chest_SendEntity (sv_misc.qc)
	//
	if (flEntType == ENT_SHARD)
		Shard_Parse(flIsNew);
	if (flEntType == ENT_GIANT)
		Giant_Parse(flIsNew); // cl_giants.qc
	if (flEntType == ENT_GIANTSHOT)
		GiantShot_Parse(flIsNew);
	if (flEntType == ENT_DRACULA)
		Dracula_Parse(flIsNew); // cl_dracula.qc
	if (flEntType == ENT_DRACPOOL)
		DracPool_Parse(flIsNew);

	if (flEntType == ENT_CHEST)
	{
		float chest_flags = readbyte();

		if (flIsNew)
		{
			self.classname = "treasure_chest";
			self.solid = SOLID_SLIDEBOX;
			self.movetype = MOVETYPE_NONE;
			self.predraw = Chest_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.worldlight = TRUE;
			self.chest_state = CHEST_CLOSED;
			self.chest_time0 = time;
			self.chest_model = "";
			self.chest_empty_model = FALSE;
			self.chest_fr_model = 0;
			if (timeofday_received)
				DayNight_ApplyLight(self);
		}

		if (chest_flags & CHEST_SEND_INIT)
		{
			float chest_mdl;
			self.origin_x = readcoord();
			self.origin_y = readcoord();
			self.origin_z = readcoord();
			self.angles_y = readshort() / 100;
			self.scale = readfloat();
			chest_mdl = readshort();
			// setmodel, not a bare modelindex assignment: the bare form
			// left the skeleton uninitialised and the chest rendered in
			// its bind pose (lid open, treasure showing) whatever state
			// the server sent. Same lesson as ENT_RESNODE/ENT_DECOR.
			if (chest_mdl != self.modelindex || self.chest_model == "")
			{
				self.chest_model = modelnameforindex(chest_mdl);
				self.chest_empty_model = FALSE;
				if (chest_mdl)
					setmodel(self, self.chest_model);
				else
					setmodel(self, __NULL__);
				self.frame = 0;
				self.frame1time = 0;
				self.frame2 = 0;
				self.frame2time = 0;
				self.lerpfrac = 0;
				self.chest_fr_model = 0; // re-lookup clips for the new model
			}
			setorigin(self, self.origin);
		}

		if (chest_flags & CHEST_SEND_STATE)
		{
			self.chest_state = readbyte();
			self.chest_time0 = time - readbyte() / 10;
			// Empty interior once looted (default model only; a custom
			// chest model has no empty variant and keeps its own look)
			if (self.chest_model == "models/treasure_chest.glb")
			{
				if (self.chest_state == CHEST_OPEN_EMPTY && !self.chest_empty_model)
				{
					setmodel(self, "models/treasure_chest_empty.glb");
					self.chest_empty_model = TRUE;
					self.chest_fr_model = 0;
				}
				else if (self.chest_state != CHEST_OPEN_EMPTY && self.chest_empty_model)
				{
					setmodel(self, self.chest_model);
					self.chest_empty_model = FALSE;
					self.chest_fr_model = 0;
				}
			}
		}
	}


	//
	// Decor (misc_model / misc_barrel): must match Decor_SendEntity (sv_misc.qc).
	// Send-once static scenery; Decor_PreDraw fades at the scenery edge
	// and advances frames client-side.
	//
	if (flEntType == ENT_DECOR)
	{
		float decor_flags = readbyte();

		if (flIsNew)
		{
			self.classname = "decor";
			self.movetype = MOVETYPE_NONE;
			self.predraw = Decor_PreDraw;
			self.drawmask = MASK_ENGINE;
			self.worldlight = TRUE; // day / night lighting, like the server applied before
			if (timeofday_received)
				DayNight_ApplyLight(self);
		}

		if (decor_flags & DECOR_SEND_INIT)
		{
			float decor_model;
			self.origin = Net_ReadOrgQ3();
			self.angles = '0 0 0';
			self.angles_y = readshort() / 100;
			if (decor_flags & DECOR_WIRE_TILT)
			{
				self.angles_x = readshort() / 100;
				self.angles_z = readshort() / 100;
			}
			self.scale = (decor_flags & DECOR_WIRE_SCALE) ? readfloat() : 1;
			decor_model = readshort();
			self.decor_frame0 = self.decor_first = self.decor_last = self.decor_speed = 0;
			if (decor_flags & DECOR_WIRE_FRAMES)
			{
				self.decor_frame0 = readshort();
				self.decor_first = readshort();
				self.decor_last = readshort();
				self.decor_speed = readfloat();
			}
			self.alpha = self.effects = 0;
			if (decor_flags & DECOR_WIRE_LOOK)
			{
				self.alpha = readbyte() / 255;
				self.effects = readshort(); // EF_FULLBRIGHT is 512, does not fit a byte
			}
			vector decor_mins = '0 0 0', decor_maxs = '0 0 0';
			self.solid = SOLID_NOT;
			if (decor_flags & DECOR_WIRE_SOLID)
			{
				self.solid = readbyte();
				decor_mins_x = readshort() / 8;
				decor_mins_y = readshort() / 8;
				decor_mins_z = readshort() / 8;
				decor_maxs_x = readshort() / 8;
				decor_maxs_y = readshort() / 8;
				decor_maxs_z = readshort() / 8;
			}
			self.decor_time0 = time;
			self.frame = self.decor_frame0;
			// setmodel (not bare modelindex) so model state/bounds/
			// skeleton initialise like a fresh spawn (see ENT_RESNODE).
			if (decor_model)
				setmodel(self, modelnameforindex(decor_model));
			else
				setmodel(self, __NULL__);
			if (self.solid)
				setsize(self, decor_mins, decor_maxs); // the server's box, for the movement prediction: setmodel put the model's own there
			setorigin(self, self.origin);
		}
	}

	// Windmill sails, floating crystals
	if (flEntType == ENT_MOVER)
		Mover_Read(flIsNew);

	// Castle Dracula: wheels, notes, storm (cl_castle.qc)
	if (flEntType == ENT_DUSK)
		Dusk_Read(flIsNew);

	//
	// Fishing bobber: must match Bobber_SendEntity (sv_job_fishing.qc)
	//
	if (flEntType == ENT_BOBBER)
	{
		if (flIsNew)
		{
			self.classname = "bobber"; // FishingLines_Draw looks for these
			self.solid = SOLID_NOT;
			self.movetype = MOVETYPE_NONE; // Bobber_PreDraw moves it, not CSQC physics
			self.predraw = Bobber_PreDraw;
			self.drawmask = MASK_ENGINE;
			setmodel(self, "models/fishingbobber.glb");
			self.scale = 0.5; // as the server spawns it
			self.effects = EF_FULLBRIGHT;
		}

		self.bobber_owner = readentitynum();
		self.bobber_org0_x = readcoord();
		self.bobber_org0_y = readcoord();
		self.bobber_org0_z = readcoord();
		self.bobber_vel0_x = readcoord();
		self.bobber_vel0_y = readcoord();
		self.bobber_vel0_z = readcoord();
		self.bobber_water = readbyte();
		self.bobber_time0 = time;

		self.origin = self.bobber_org0;
		setorigin(self, self.origin);
	}
};

noref void CSQC_Shutdown() =
{
	ee_world_loaded(); // CSAddon ents: no queued live ops survive shutdown (editor_ents.qc)
	Gamepad_Shutdown(); // rumble off (cl_gamepad.qc)
	Dracula_Shutdown(); // the light of the rooms back to normal (cl_dracula.qc)
	Chat_TransferSave(); // cl_chat.qc
};
