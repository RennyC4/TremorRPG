// ============================
// Lock On
// ============================
const float LOCK_ON_FOV  = 0.86;
const float LOCK_ON_DIST = 2000;

float lock_on_active;
entity lock_on_target;
entity lockon_focus; // smoothed tracking entity
float lockon_smoothness = 11; // higher = faster snapping
vector lockon_angles; // view convention (+x=DOWN pitch, like view_angles): sent with attack/cast events and PitchUpdate, and drawn via VF_ANGLES. Set ONLY via LockOn_ViewPitch/Yaw below, never vectoangles (see there).
const float LOCK_ON_NEXT = 450;  // the target died: straight on to the next one that is this close
const float LOCK_ON_BLIND = 2.5; // seconds behind a wall until the lock lets go
float lockon_entnum; // the target's number on the server: the entity can be freed and be somebody else a moment later
float lockon_seen;   // when it was last in sight
float lockon_look;   // next look
.float lockon_turn;  // cycling: the round this one had its turn in
float lockon_round;
string spar_opponent; // set by the social spar-state packet; used to authorize spar lock-on

float(entity targ) Monster_Visible;

// Players can target each other with PvP enabled, or when the local server has
// confirmed an accepted spar with that exact opponent (including the countdown).
float(entity viewer, entity target) LockOn_PlayerAllowed =
{
	if (!viewer || !target)
		return FALSE;
	if (viewer.wg_team && viewer.wg_team == target.wg_team) // War Games: not your own side
		return FALSE;
	if (viewer.pvp == 1 && target.pvp == 1)
		return TRUE;
	if (spar_opponent != "" && strtolower(spar_opponent) == strtolower(target.netname))
		return TRUE;
	return FALSE;
};

// Utility
float(vector a, vector b) vdot = { return a_x * b_x + a_y * b_y + a_z * b_z; };

float LerpYaw(float current, float target, float smoothness, float dt)
{
    float delta = target - current;

    // normalize delta to -180..180
    while (delta > 180)  delta -= 360;
    while (delta < -180) delta += 360;

    // The farther behind, the faster it turns (2026-12-28): it used to trail a target running round you by 30 degrees and more, and the
    // swings went where the target had been
    smoothness += fabs(delta) * 0.6;
    float alpha = smoothness * dt / (1 + smoothness * dt);

    return current + delta * alpha;
}


// View-convention pitch/yaw from a direction, computed directly.
// Do NOT use vectoangles here: PF_vectoangles scales pitch by the
// r_meshpitch cvar (engine mathlib VectorAngles meshpitch), which is
// 1 in data/default.cfg (pitch already +x=DOWN, view convention) but
// -1 in legacy Quake configs (pitch +x=UP, entity convention). The
// 2026-12-23 fix negated vectoangles pitch assuming the legacy sign
// and inverted the camera/melee/fireball pitch for Jeremy (r_meshpitch
// 1). atan2 is immune to that cvar: target below -> pitch positive
// (look down), target above -> pitch negative (look up), matching
// VF_ANGLES, view_angles/v_angle and makevectors (forward_z=-sin(pitch)).
float(vector dir) LockOn_ViewPitch =
{
	return -atan2(dir_z, sqrt(dir_x * dir_x + dir_y * dir_y)) * (180 / M_PI);
};
float(vector dir) LockOn_ViewYaw =
{
	return atan2(dir_y, dir_x) * (180 / M_PI);
};

// Short-entity lock-on exception (2026-12-15, Jeremy): normal-height
// entities (players/bandits, 56-unit hull) use the original lock-on
// behaviour untouched. Only entities shorter than that -- goblins --
// aim at 55% of model height from eye height, because origin-to-origin
// pitch sent swings over their heads. Height by model name (32 units
// per metre, measured .glb bounds); unknown models are normal height.
// Add future short monsters here.
float(entity e) LockOn_ShortHeight =
{
	string mdl = modelnameforindex(e.modelindex);
	if (strstrofs(mdl, "goblin_chief", 0) >= 0)
		return 48; // 1.485m, under the 56 normal height
	if (strstrofs(mdl, "goblin", 0) >= 0)
		return 35; // 1.10m
	return 0; // normal height: original behaviour
};

float(entity e) LockOn_IsShort =
{
	float h = LockOn_ShortHeight(e);
	return h > 0 && h < 56;
};

// Giants (cl_giants.qc): what is in front of you, not the soles of their feet: the higher the farther away they are
vector(entity e) LockOn_GiantPoint =
{
	return e.origin + [0, 0, bound(44, vlen(e.origin - vPlayerOrigin) * 0.36, e.view_ofs_z)];
};

// Focus point: short entities aim mid-body; normal entities keep the
// original origin + view_ofs exactly.
vector(entity e) LockOn_FocusPoint =
{
	if (e.giant)
		return LockOn_GiantPoint(e);
	if (LockOn_IsShort(e))
		return e.origin + [0, 0, LockOn_ShortHeight(e) * 0.55];
	return e.origin + e.view_ofs;
};

// Aim origin: eye height for short entities, original vPlayerOrigin
// for normal entities.
vector(entity e) LockOn_AimOrigin =
{
	if (LockOn_IsShort(e) || e.giant)
	{
		float vh = getstatf(STAT_VIEWHEIGHT);
		if (vh < 8 || vh > 64)
			vh = 48;
		return vPlayerOrigin + [0, 0, vh];
	}
	return vPlayerOrigin;
};

// Pitch target: mid-body for short entities, original target origin
// (feet) for normal entities.
vector(entity e) LockOn_PitchPoint =
{
	if (e.giant)
		return LockOn_GiantPoint(e);
	if (LockOn_IsShort(e))
		return e.origin + [0, 0, LockOn_ShortHeight(e) * 0.55];
	return e.origin;
};

// =======================================
// LOCKON FOCUS FOLLOW ENTITY
// =======================================
void() CSQC_LockOn_Focus_Update =
{
	if (!lock_on_active || !lock_on_target || wasfreed(lock_on_target) || lock_on_target.health <= 0)
		return;

	if (!lockon_focus)
		lockon_focus = spawn();

	vector desired_pos = LockOn_FocusPoint(lock_on_target);
	vector current_pos = lockon_focus.origin;

	// smooth positional lerp for focus
	float dt = frametime;
	float focus_speed = 24; // adjust for snappiness
	vector new_pos = current_pos + (desired_pos - current_pos) * min(1, focus_speed * dt);

	lockon_focus.origin = new_pos;
};

entity(entity not_this, float reach, float fresh) LockOn_Pick;
void(entity e) LockOn_Set =
{
	lock_on_target = e;
	lockon_entnum = e.entnum;
	lockon_seen = time;
	e.lockon_turn = lockon_round;
};

void() CSQC_LockOn_Update =
{
    // Called from CSQC_UpdateView where self isn't the local player
    entity me = findfloat(world, entnum, player_localentnum);
    float player_health = getstatf(STAT_HEALTH);
    float atbonfire = getstatf(STAT_BONFIRE);

    // --- Update smooth follow position ---
    CSQC_LockOn_Focus_Update();

    if (lock_on_active && lock_on_target && !wasfreed(lock_on_target) && lock_on_target.health > 0)
    {
        // --- EARLY AUTO-UNLOCK (PVP checks before any rotation) ---
        if (
            ((me.flags & FL_CLIENT) && (lock_on_target.flags & FL_CLIENT) && !LockOn_PlayerAllowed(me, lock_on_target)) // neither PvP nor the accepted spar partner
        )
        {
            sendevent("PitchUpdate", "v", lockon_angles);
            lock_on_target = world;
            lock_on_active = FALSE;

            if (lockon_focus)
            {
                remove(lockon_focus);
                lockon_focus = world;
            }
            return; // stop immediately so it doesn’t continue rotating
        }

        // --- Normal lock-on aim update ---
        if (lockon_focus) // use smoothed focus entity, not target directly
            vector dir = normalize(lockon_focus.origin - LockOn_AimOrigin(lock_on_target));
        else
            dir = normalize(LockOn_PitchPoint(lock_on_target) - LockOn_AimOrigin(lock_on_target));

        vector dir2 = normalize(LockOn_PitchPoint(lock_on_target) - LockOn_AimOrigin(lock_on_target));

        // only yaw is smoothed
        lockon_angles_y = LerpYaw(lockon_angles_y, LockOn_ViewYaw(dir), lockon_smoothness, frametime);

        // keep pitch instantaneous, view convention via LockOn_ViewPitch
        // (NOT vectoangles, whose pitch sign depends on r_meshpitch).
        lockon_angles_x = LockOn_ViewPitch(dir2);
        lockon_angles_z = 0;

        vector new_angles = [lockon_angles_x, lockon_angles_y, 0];

        setproperty(VF_ANGLES, new_angles);
        setproperty(VF_CL_VIEWANGLES_Y, lockon_angles_y);
    }

	if (lock_on_active && lock_on_target)
	{
		if (!wasfreed(lock_on_target) && lock_on_target.entnum == lockon_entnum && lock_on_target.health > 0)
		{
			if (time > lockon_look || lockon_look > time + 1)
			{
				lockon_look = time + 0.2;
				if (lock_on_target.giant || Monster_Visible(lock_on_target))
					lockon_seen = time;
				else if (time - lockon_seen > LOCK_ON_BLIND)
					lock_on_target = world; // let go below
			}
		}
		else if (player_health > 0 && !atbonfire)
		{	// dead (or gone): the next one that is close, if there is one
			entity oself = self, next;
			self = me;
			next = LockOn_Pick(lock_on_target, LOCK_ON_NEXT, FALSE);
			self = oself;
			lock_on_target = world;
			if (next)
				LockOn_Set(next);
		}
	}

    // --- Auto unlock (redundant safety) ---
    if (lock_on_active && (
        !lock_on_target ||
        wasfreed(lock_on_target) || // removed, e.g. it went out of the server's tremor_sv_netcull_dist
        player_health <= 0 ||
        atbonfire ||
        lock_on_target.health <= 0 ||
        ((me.flags & FL_CLIENT) && (lock_on_target.flags & FL_CLIENT) && !LockOn_PlayerAllowed(me, lock_on_target)) ||
        vlen(lock_on_target.origin - vPlayerOrigin) > LOCK_ON_DIST ||
        lock_on_target.ai_mode == AI_RUNBACK))
    {
        sendevent("PitchUpdate", "v", lockon_angles);
        lock_on_target = world;
        lock_on_active = FALSE;

        if (lockon_focus)
        {
            remove(lockon_focus);
            lockon_focus = world;
        }
    }
};

// The one the player means: near the middle of the view counts more than near the player. Turned by the view's yaw only, so looking down at
// something small doesn't lose it, and whatever stands right next to you counts even when it is off to the side.
// not_this: the one we have already (cycling), or world
float(entity e) LockOn_Score =
{
	vector dir = e.origin - vPlayerOrigin;
	vector view = getproperty(VF_ANGLES);
	float dist = vlen(dir), off;

	if (dist > LOCK_ON_DIST)
		return -1;
	off = LockOn_ViewYaw(dir) - view_y;
	while (off > 180)
		off -= 360;
	while (off < -180)
		off += 360;
	off = fabs(off);
	if (off > ((dist < 220) ? 110 : lock_on_active ? 80 : 42)) // while locked on (cycling, the next one after a kill): also those at the side
		return -1;
	if (!Monster_Visible(e))
		return -1;
	return (dist + 60) * (1 + off / 14);
};
// reach: how far; fresh: only those that had no turn in this round of cycling yet
entity(entity not_this, float reach, float fresh) LockOn_Pick =
{
	entity e, best = world;
	float s, best_s = 999999, pass;

	for (pass = 0; pass < 2; pass++)
	{
		for (e = world; (e = find(e, classname, pass ? "player" : "monster")); )
		{
			if (e.health <= 0 || e == not_this || e == self)
				continue;
			if (pass)
			{
				if (!LockOn_PlayerAllowed(self, e))
					continue;
			}
			else if (e.ai_mode == AI_RUNBACK)
				continue;
			if (fresh && e.lockon_turn == lockon_round)
				continue;
			if (vlen(e.origin - vPlayerOrigin) > reach)
				continue;
			s = LockOn_Score(e);
			if (s < 0 || s >= best_s)
				continue;
			best_s = s;
			best = e;
		}
	}
	return best;
};

// ============================
// LOCK-ON TOGGLE
// ============================
void() CSQC_LockOn_Toggle =
{
	if (lock_on_active)
	{
		lock_on_active = FALSE;
		lock_on_target = world;
		if (lockon_focus) { remove(lockon_focus); lockon_focus = world; }
		sendevent("PitchUpdate", "v", lockon_angles);
		return;
	}

	entity best = LockOn_Pick(world, LOCK_ON_DIST, FALSE);

	if (best)
	{
		lockon_round++;
		LockOn_Set(best);
		lock_on_active = TRUE;

		// spawn focus entity
		if (!lockon_focus)
			lockon_focus = spawn();
		lockon_focus.origin = LockOn_FocusPoint(lock_on_target);

		// set initial direction: yaw from the focus point, but pitch from
		// the pitch point (same as CSQC_LockOn_Update), in +x=DOWN view
		// convention. This used to take the whole vectoangles of
		// focus-minus-feet, so PitchUpdate below fixangled the view pitch
		// up by atan(view_ofs/dist) toward the target's eye height;
		// anything firing from v_angle while locked (Fireball, which
		// launches 3s after the cast event) inherited that upward tilt.
		vector dir = normalize(lockon_focus.origin - LockOn_AimOrigin(lock_on_target));
		vector dir2 = normalize(LockOn_PitchPoint(lock_on_target) - LockOn_AimOrigin(lock_on_target));
		lockon_angles = [LockOn_ViewPitch(dir2), LockOn_ViewYaw(dir), 0];

		sendevent("PitchUpdate", "v", lockon_angles);
	}
	else
	{
		lock_on_target = world;
		lock_on_active = FALSE;
	}
};

// ============================
// LOCK-ON CYCLE
// ============================
void() CSQC_LockOn_Cycle =
{
	if (!lock_on_active)
		return;

	// everybody gets a turn before the first one comes round again (it used to go back and forth between the nearest two)
	entity best = LockOn_Pick(lock_on_target, LOCK_ON_DIST, TRUE);
	if (!best)
	{
		lockon_round++;
		best = LockOn_Pick(lock_on_target, LOCK_ON_DIST, FALSE);
	}

	if (best)
	{
		LockOn_Set(best);
		if (lockon_focus)
			lockon_focus.origin = LockOn_FocusPoint(lock_on_target);
		// Pitch for the NEW target before PitchUpdate fixangles it in
		// (it used to send the old target's pitch). Yaw stays the smoothed
		// lockon_angles_y; CSQC_LockOn_Update lerps it to the new target.
		vector dir2 = normalize(LockOn_PitchPoint(lock_on_target) - LockOn_AimOrigin(lock_on_target));
		lockon_angles_x = LockOn_ViewPitch(dir2); // +x=DOWN view convention, see CSQC_LockOn_Update
	}
	sendevent("PitchUpdate", "v", lockon_angles);
};

// ============================
// LOCK-ON FLICK (controller: right stick left / right)
// ============================
// The next target to that side of the current one, as seen from the player.
void(float side) CSQC_LockOn_Flick =
{
	if (!lock_on_active || !lock_on_target)
		return;

	entity best = world;
	float best_yaw = 80; // degrees to the side at most
	float cur_yaw = LockOn_ViewYaw(lock_on_target.origin - self.origin);
	float pass;
	entity e;

	for (pass = 0; pass < 2; pass++)
	{
		for (e = world; (e = find(e, classname, pass ? "player" : "monster")); )
		{
			if (e.health <= 0 || e == lock_on_target || e == self)
				continue;
			if (pass)
			{
				if (!LockOn_PlayerAllowed(self, e))
					continue;
			}
			else if (e.ai_mode == AI_RUNBACK)
				continue;

			vector dir = e.origin - self.origin;
			if (vlen(dir) > LOCK_ON_DIST)
				continue;
			float yaw = cur_yaw - LockOn_ViewYaw(dir); // + = to the right
			while (yaw > 180)
				yaw -= 360;
			while (yaw < -180)
				yaw += 360;
			yaw = yaw * side;
			if (yaw < 0.5 || yaw >= best_yaw)
				continue;
			if (!Monster_Visible(e))
				continue;
			best_yaw = yaw;
			best = e;
		}
	}
	if (!best)
		return;

	LockOn_Set(best);
	if (lockon_focus)
		lockon_focus.origin = LockOn_FocusPoint(lock_on_target);
	// same as CSQC_LockOn_Cycle: the new target's pitch at once, the yaw eases over
	lockon_angles_x = LockOn_ViewPitch(normalize(LockOn_PitchPoint(lock_on_target) - LockOn_AimOrigin(lock_on_target)));
	sendevent("PitchUpdate", "v", lockon_angles);
};
