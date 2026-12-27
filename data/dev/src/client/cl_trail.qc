//
// Weapon trails: a translucent additive ribbon that follows the weapon's arc while attacking,
// Soul Calibur style, fading out behind the swing. Client only: nothing networked, no server
// change, every client draws the trails it can see.
//
// How it works: Trail_Draw() runs once per frame from CSQC_UpdateView, after addentities has
// posed the skeletons and attachments and before renderscene (the same slot FishingLines_Draw
// uses). Each swinging player / monster / ally records the world-space base (guard) and tip of
// its weapon into a small ring buffer; the ribbon is the quad strip between consecutive
// samples, drawn with R_BeginPolygon and the tremor_trail shader (scripts/tremor_trail.shader:
// additive, vertex coloured, depth tested so walls hide it, no depth write). The colour is
// premultiplied by the fade, like the god rays: brightest at the tip and at the newest sample,
// fading to nothing at the guard and at the oldest sample. Sampling stops the moment the swing
// ends and the samples age out over TRAIL_LIFE seconds, so the trail dissolves instead of
// snapping off. A sample is only recorded once the tip has actually moved, so holding the end
// pose of a swing can't paint a glowing blob, and a tip jump bigger than TRAIL_MAX_STEP
// (teleport, respawn, interpolation snap) breaks the ribbon instead of streaking across the map.
//
// Who trails: .anistate SLASH / STAB / SMASH / AIRMELEE / STEPCOUNTER, which the server networks
// for remote players, monsters and allies alike, plus the local player's predicted swing
// (.anim_attacking with a melee .attack_type), which starts before the server's anistate
// arrives. Archery (bow), punch (unarmed), shield bash, casting and fishing never trail: the
// bow and shield are off-hand, and the main hand isn't swinging in any of them.
//
// Weapon base/tip points are measured from the .glb vertices in metres, Quake axes, the same
// way FISHROD_TIP_METRES was measured for the fishing line, and transformed like FishingRod_Tip
// (cl_misc.qc). If a weapon model changes, re-measure its row in Trail_WeaponPoints.
//
// Console: tremor_trails 1 = trails (default), 0 = none
//
// Needs, compiled before it: cl_defs.qc (fields, ANISTATE_*), cl_player.qc (.weapon_vfx posing,
// .anim_attacking). Included just before cl_main.qc, which calls Trail_Draw.
//

var float autocvar_tremor_trails = 1;

#define TRAIL_SHADER "tremor_trail"  // scripts/tremor_trail.shader
#define TRAIL_MAX 24                 // trails at once; past this the stalest trail is stolen
#define TRAIL_SAMPLES 32             // samples kept per trail (ring buffer, one per frame)
#define TRAIL_LIFE 0.2               // seconds a sample lives: the fade-out time behind the swing
#define TRAIL_COLOUR '0.45 0.75 1'   // pale cyan; premultiplied by the fade, additive
#define TRAIL_ALPHA 0.55             // peak brightness at the tip, newest sample
#define TRAIL_BASE_ALPHA 0.25        // brightness at the guard, as a fraction of the tip's
#define TRAIL_MIN_STEP 1.5           // tip must move this far (units) to record a sample
#define TRAIL_MAX_STEP 64            // tip jump bigger than this breaks the ribbon (teleport/snap)
#define TRAIL_MAX_DIST 2500          // no trails sampled further than this from the camera
#define TRAIL_FIRSTPERSON 1          // 1 = local player's trail also in first person (the weapon itself is drawn there)

// One slot per trailing entity. Samples are world-space, so a trail keeps fading where it was
// even if its owner stops swinging, dies or leaves; the slot is then reused.
entity trail_owner[TRAIL_MAX];       // entity the trail belongs to, world = free slot
float trail_head[TRAIL_MAX];         // ring buffer write index (next sample goes here)
float trail_count[TRAIL_MAX];        // samples currently stored
float trail_seen[TRAIL_MAX];         // cltime the owner was last seen swinging (slot stealing)
float trail_vis[TRAIL_MAX];          // owner's visibility when last sampled (stealth/network fade)
vector trail_base[TRAIL_MAX * TRAIL_SAMPLES];
vector trail_tip[TRAIL_MAX * TRAIL_SAMPLES];
float trail_time[TRAIL_MAX * TRAIL_SAMPLES]; // cltime each sample was recorded

// Set once per Trail_Draw, used by Trail_WeaponPoints
float trail_units;                   // metres to world units (mod_gltf_scale, 30 by default)
float trail_mp, trail_mr;            // r_meshpitch / r_meshroll, like FishingRod_Tip
vector trail_pt_base, trail_pt_tip;  // weapon base/tip in world space (Trail_WeaponPoints out)

// Is this entity mid weapon swing? (see the header for who counts and who doesn't)
float(entity e) Trail_Swinging =
{
	float a = e.anistate;

	if (a == ANISTATE_SLASH || a == ANISTATE_STAB || a == ANISTATE_SMASH ||
		a == ANISTATE_AIRMELEE || a == ANISTATE_STEPCOUNTER)
		return TRUE;

	// The local player's swing is predicted, so it starts before the server's anistate arrives.
	// .attack_type: 0 unarmed/fishing, 1 slash, 2 stab, 3 smash, 4 archery.
	if (e.entnum == player_localentnum)
		if (e.anim_attacking)
			if (e.attack_type >= 1 && e.attack_type <= 3)
				return TRUE;

	// A predicted or late-played step counter swings the weapon with anistate still NONE
	if (e.pred_anim_state == ANISTATE_STEPCOUNTER && e.pred_anim_until > time)
		return TRUE;
	if (e.late_anim_state == ANISTATE_STEPCOUNTER && e.late_anim_until > time)
		return TRUE;

	return FALSE;
};

// World-space base (guard) and tip of e's weapon into trail_pt_base / trail_pt_tip.
// FALSE when there is no weapon to trail (unarmed, fishing rod, quiver, attachment not posed yet).
float(entity e) Trail_WeaponPoints =
{
	entity w;
	string name;
	vector base_m, tip_m, ang;
	float units;

	name = e.main_hand;
	if (name == "" || name == "Unarmed" || name == "Fishing Rod")
		return FALSE;
	if (Is_Whip(name))
		return FALSE; // its lash is drawn itself (cl_whip.qc)
	if (strstrofs(string_tolower(name), "arrow", 0) != -1)
		return FALSE; // quiver on the back, the bow is in the off hand

	w = e.weapon_vfx;
	if (!w || wasfreed(w) || !w.modelindex)
		return FALSE;

	// Base and tip in model space, metres, Quake axes (x forward along the blade, y left, z up),
	// measured from the .glb vertices. The grip is at the origin and the blade centreline sits
	// at y ~0.13, z ~0.03 on all of these models. The hatchet's tip is the outer corner of its
	// head; the pick's is the centre of its head.
	if (name == "Broken Sword")
		base_m = '0.18 0.135 0.032', tip_m = '0.657 0.135 0.032';
	else if (name == "Short Sword")
		base_m = '0.18 0.134 0.032', tip_m = '0.713 0.134 0.032';
	else if (name == "Rusty Dagger")
		base_m = '0.07 0.134 0.027', tip_m = '0.383 0.134 0.027';
	else if (name == "Wood Club")
		base_m = '0.25 0.138 0.030', tip_m = '0.794 0.138 0.030';
	else if (name == "Hatchet")
		base_m = '0.38 0.14 0.032', tip_m = '0.598 0.32 0.032';
	else if (name == "Mining Pick")
		base_m = '0.25 0.114 0.026', tip_m = '0.45 0.114 0.026';
	else if (Is_Maul(name))
		base_m = '0.40 0.138 0.030', tip_m = '0.72 0.138 0.030';
	else // a weapon added later, not measured yet: a generic sword length until it gets a row
		base_m = '0.18 0.134 0.032', tip_m = '0.68 0.134 0.032';

	// Same transform the renderer (and FishingRod_Tip) uses for these attachments
	units = trail_units * (w.scale ? w.scale : 1);
	ang = w.angles;
	ang_x = ang_x * trail_mp;
	ang_z = ang_z * trail_mr;
	makevectors(ang);

	trail_pt_base = w.origin + v_forward * (base_m_x * units)
		- v_right * (base_m_y * units) + v_up * (base_m_z * units);
	trail_pt_tip = w.origin + v_forward * (tip_m_x * units)
		- v_right * (tip_m_y * units) + v_up * (tip_m_z * units);
	return TRUE;
};

// The trail slot for e, claiming a free (or the stalest) slot when e has none yet
float(entity e) Trail_SlotFor =
{
	float i, best;
	float bestseen;

	for (i = 0; i < TRAIL_MAX; i++)
		if (trail_owner[i] == e)
			if (!wasfreed(trail_owner[i]))
				return i;

	// A free slot: never used, owner freed, or fully faded out
	for (i = 0; i < TRAIL_MAX; i++)
	{
		if (!trail_owner[i] || wasfreed(trail_owner[i]))
			break;
		if (!trail_count[i] && cltime - trail_seen[i] > TRAIL_LIFE)
			break;
	}
	if (i >= TRAIL_MAX)
	{
		// Every slot is live (a very big brawl): steal the one whose owner swung longest ago.
		// Its ribbon vanishes; with TRAIL_MAX slots this should not happen in practice.
		best = 0;
		bestseen = trail_seen[0];
		for (i = 1; i < TRAIL_MAX; i++)
			if (trail_seen[i] < bestseen)
			{
				best = i;
				bestseen = trail_seen[i];
			}
		i = best;
	}

	trail_owner[i] = e;
	trail_head[i] = 0;
	trail_count[i] = 0;
	trail_seen[i] = cltime;
	trail_vis[i] = 1;
	return i;
};

// Record one sample for e if it is swinging a weapon within range of the camera
void(entity e, vector cam) Trail_Sample =
{
	float slot, newest, step, vis;

	if (!Trail_Swinging(e))
		return;
	if (vlen(e.origin - cam) > TRAIL_MAX_DIST)
		return;

	// First person: the local player's weapon is drawn there (unlike the body and armor, it has
	// no RF_EXTERNALMODEL hiding in Skeleton_ObjectDraw), so its trail is too, unless turned off
	if (!TRAIL_FIRSTPERSON)
		if (e.entnum == player_localentnum)
			if (!camera_mode && thirdcam_dist < 30)
				return;

	if (!Trail_WeaponPoints(e))
		return;

	// Match the weapon's own transparency: stealth / runback alpha and the network culling
	// fade are already combined into weapon_vfx.alpha (0 = opaque, see Skeleton_ObjectDraw)
	vis = e.weapon_vfx.alpha;
	if (!vis)
		vis = 1;
	if (vis < 0.02)
		return; // faded out at the network edge: the weapon isn't drawn either

	slot = Trail_SlotFor(e);
	trail_seen[slot] = cltime;
	trail_vis[slot] = vis;

	if (trail_count[slot] > 0)
	{
		newest = trail_head[slot] - 1;
		if (newest < 0)
			newest += TRAIL_SAMPLES;
		step = vlen(trail_pt_tip - trail_tip[slot * TRAIL_SAMPLES + newest]);
		if (step < TRAIL_MIN_STEP)
			return; // weapon held still (end pose, wind-up): don't paint a blob
		if (step > TRAIL_MAX_STEP)
			trail_count[slot] = 0; // teleport / snap: break the ribbon, start fresh here
	}

	trail_base[slot * TRAIL_SAMPLES + trail_head[slot]] = trail_pt_base;
	trail_tip[slot * TRAIL_SAMPLES + trail_head[slot]] = trail_pt_tip;
	trail_time[slot * TRAIL_SAMPLES + trail_head[slot]] = cltime;
	trail_head[slot] += 1;
	if (trail_head[slot] >= TRAIL_SAMPLES)
		trail_head[slot] = 0;
	if (trail_count[slot] < TRAIL_SAMPLES)
		trail_count[slot] += 1;
};

// Once per frame from CSQC_UpdateView, after addentities, before renderscene
void() Trail_Draw =
{
	entity e;
	vector cam;
	float i, k, slot, count, i0, i1, age0, age1, fade0, fade1, began;
	vector col;

	if (autocvar_tremor_trails <= 0)
	{
		for (i = 0; i < TRAIL_MAX; i++)
		{
			trail_owner[i] = world;
			trail_count[i] = 0;
		}
		return;
	}

	cam = getproperty(VF_ORIGIN);

	// Attachment transform constants, read once (FishingRod_Tip reads them per call)
	trail_units = cvar("mod_gltf_scale");
	if (trail_units <= 0)
		trail_units = 30;
	trail_mp = cvar("r_meshpitch");
	if (!trail_mp)
		trail_mp = 1;
	trail_mr = cvar("r_meshroll");
	if (!trail_mr)
		trail_mr = 1;

	// Sample every swinging weapon. Predraws have already posed this frame's skeletons and
	// attachments (addentities ran before this), so weapon_vfx holds this frame's transform.
	for (e = world; (e = find(e, classname, "player")); )
		Trail_Sample(e, cam);
	for (e = world; (e = find(e, classname, "monster")); )
		Trail_Sample(e, cam);
	for (e = world; (e = find(e, classname, "ally")); )
		Trail_Sample(e, cam);

	// Draw every live ribbon as one batch: R_BeginPolygon once, a quad per sample pair
	began = FALSE;
	for (slot = 0; slot < TRAIL_MAX; slot++)
	{
		count = trail_count[slot];
		if (count < 2)
			continue;

		for (k = 0; k + 1 < count; k++)
		{
			// k-th and (k+1)-th oldest samples in the ring
			i0 = trail_head[slot] - count + k;
			if (i0 < 0)
				i0 += TRAIL_SAMPLES;
			i1 = i0 + 1;
			if (i1 >= TRAIL_SAMPLES)
				i1 = 0;
			i0 += slot * TRAIL_SAMPLES;
			i1 += slot * TRAIL_SAMPLES;

			age1 = cltime - trail_time[i1];
			if (age1 >= TRAIL_LIFE)
				continue; // this pair and everything older has faded out
			age0 = cltime - trail_time[i0];
			fade1 = bound(0, 1 - age1 / TRAIL_LIFE, 1) * TRAIL_ALPHA * trail_vis[slot];
			fade0 = bound(0, 1 - age0 / TRAIL_LIFE, 1) * TRAIL_ALPHA * trail_vis[slot];

			if (!began)
			{
				R_BeginPolygon(TRAIL_SHADER, 0, FALSE);
				began = TRUE;
			}
			col = TRAIL_COLOUR * (fade0 * TRAIL_BASE_ALPHA);
			R_PolygonVertex(trail_base[i0], '0 0 0', col, 1);
			col = TRAIL_COLOUR * fade0;
			R_PolygonVertex(trail_tip[i0], '0 1 0', col, 1);
			col = TRAIL_COLOUR * fade1;
			R_PolygonVertex(trail_tip[i1], '1 1 0', col, 1);
			col = TRAIL_COLOUR * (fade1 * TRAIL_BASE_ALPHA);
			R_PolygonVertex(trail_base[i1], '1 0 0', col, 1);
			R_EndPolygon();
		}

		// Fully faded: free the samples (the owner keeps the slot until someone needs it)
		i1 = trail_head[slot] - 1;
		if (i1 < 0)
			i1 += TRAIL_SAMPLES;
		if (cltime - trail_time[slot * TRAIL_SAMPLES + i1] >= TRAIL_LIFE)
			trail_count[slot] = 0;
	}
};
