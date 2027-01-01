//
// Misc stuff, entity effects/drawing and so forth
//

.float cnt;
.float fountain_snd_seq; // tremor_snd_restart_seq last seen (fountain sound)

// check if player is looking at target | direction from viewer → target
float(entity viewer, entity target, float dot_min) is_facing_dot =
{
    vector dir = target.origin - viewer.origin;
    dir_z = 0; // ignore vertical difference
    if (vlen(dir) < 1)
        return TRUE; // standing on top of it
    dir = normalize(dir);

    makevectors([0, viewer.angles_y, 0]); // yaw only

    float dot = dir * v_forward;

    if (dot > dot_min)
        return TRUE;

    return FALSE;
};

float(entity viewer, entity target) is_facing =
{
    return is_facing_dot(viewer, target, 0.925); // strict small cone
};

//
// Water Fountain
//

// Particle detail by distance, as a count multiplier for pointparticles (2026-12-03)
#define FOUNTAIN_LOD_NEAR 800   // full detail up to here
#define FOUNTAIN_LOD_FAR 3000   // FOUNTAIN_LOD_MIN from here on
#define FOUNTAIN_LOD_MIN 0.35
#define FOUNTAIN_BEHIND_DIST 600 // past this, don't spawn while the fountain is well behind the camera

float fountain_fx_classic; // effect numbers, looked up on first use
float fountain_fx_ready;

float(void) Fountain_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge

	if (self.last_update_time < time && fade > 0)
	{
		if (timeofday != TIME_NIGHT)
		{
			vector to = self.origin + '0 0 100' - vPlayerOrigin; // player to the middle of the spray (VF_ORIGIN isn't set yet in every view path)
			float dist = vlen(to);
			float emit_now = TRUE;

			if (dist > FOUNTAIN_BEHIND_DIST)
			{
				makevectors([0, view_angles_y, 0]); // view yaw, like the compass (VF_ANGLES is changed by the tremor_minimap)
				if ((to * v_forward) < dist * -0.2) // more than ~100 degrees off the view direction (horizontally)
					emit_now = FALSE;
			}

			if (emit_now)
			{
				float lod = 1;
				if (dist > FOUNTAIN_LOD_NEAR)
					lod = max(FOUNTAIN_LOD_MIN, 1 - (1 - FOUNTAIN_LOD_MIN) * (dist - FOUNTAIN_LOD_NEAR) / (FOUNTAIN_LOD_FAR - FOUNTAIN_LOD_NEAR));
				lod *= max(fade, 0.2); // thin out while fading at the culling edge

				if (cvar("tremor_fountain_classic")) // A/B against the original effect
				{
					if (!fountain_fx_ready)
					{
						fountain_fx_classic = particleeffectnum("fountain_classic");
						fountain_fx_ready = TRUE;
					}
					pointparticles(fountain_fx_classic, self.origin, '0 0 0', 1);
				}
				else
					pointparticles(PART_FOUNTAIN, self.origin, '0 0 0', lod);
			}

			// snd_restart killed the playing copy; don't wait out the
			// 9.8 s re-issue timer in silence
			if (self.fountain_snd_seq != autocvar_tremor_snd_restart_seq)
			{
				self.fountain_snd_seq = autocvar_tremor_snd_restart_seq;
				if (self.cnt > time)
					self.cnt = time;
			}
			if (self.cnt < time)
			{
				sound(self, CHAN_VOICE, "ambience/fountain.wav", 1, ATTN_IDLE);
				self.cnt = time + 9.8;
			}
		}
		else // shut off at night
		{
			if (self.cnt > time)
			{
				sound(self, CHAN_VOICE, __NULL__, 1, ATTN_IDLE);
				self.cnt = time;
			}
		}
		self.last_update_time = time + 0.1;
	}

    Net_AddEntityFaded(self, fade);
    return PREDRAW_NEXT;
};

//
// Teleport pad ambient effect (ENT_TELEPORTPAD, sv_triggers.qc trigger_teleport)
// Rising sparkles / beam streaks so a pad reads as magical before you step on
// it. Client-side only: the server just networks the pad origin once, the
// departure / arrival burst stays server pointparticles (PART_TELEPORT).
//

#define TELEPORTPAD_BEHIND_DIST 600 // past this, don't spawn while the pad is well behind the camera

float(void) TeleportPad_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge

	if (self.last_update_time < time && fade > 0)
	{
		vector to = self.origin - vPlayerOrigin;
		float dist = vlen(to);
		float emit_now = TRUE;

		if (dist > TELEPORTPAD_BEHIND_DIST)
		{
			makevectors([0, view_angles_y, 0]); // view yaw, like Fountain_PreDraw
			if ((to * v_forward) < dist * -0.2) // more than ~100 degrees off the view direction (horizontally)
				emit_now = FALSE;
		}

		if (emit_now)
			pointparticles(PART_TELEPORT_PAD, self.origin - '0 0 24', '0 0 0', max(fade, 0.2));

		self.last_update_time = time + 0.15;
	}

	return PREDRAW_NEXT; // invisible emitter, nothing to draw
};

//
// Wall Torch 1
//

// Town FPS (2026-12-23): wall torches emitted at full count every 0.1s out to
// the 4000u scenery fade edge, in any direction -- 7 in Elderfen town alone,
// ~250 alive particles each (haze.cfg wtorch1), most of them behind the
// camera or inside a building. Same behind-camera rule as bonfire/fountain
// (no visual change: emission resumes the frame you turn back, particles are
// short-lived), plus a count LOD past 1200u where the flame is a few pixels
// (flagged visual: far torch flames get thinner, tremor_torch_lod 0 = old).
var float autocvar_tremor_torch_lod = 1; // 0 = full-count torch particles at any distance/direction

float(void) Torch_EmitLOD = // count multiplier, 0 = don't emit this tick
{
	vector to = self.origin - vPlayerOrigin;
	float dist = vlen(to);
	if (autocvar_tremor_torch_lod <= 0)
		return 1;
	if (dist > 600)
	{
		makevectors([0, view_angles_y, 0]); // view yaw, like Fountain_PreDraw
		if ((to * v_forward) < dist * -0.2) // well behind the camera
			return 0;
	}
	if (dist > 2400)
		return 0.25;
	if (dist > 1200)
		return 0.5;
	return 1;
};

float(void) WallTorch1_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge

	if (self.last_update_time < time && fade > 0)
	{
		float lod = Torch_EmitLOD();
		if (lod > 0)
		{
			makevectors(self.angles);
			pointparticles(PART_WTORCH1, self.origin + v_forward * 18 + v_up * 22, '0 0 0', lod);
		}
		self.last_update_time = time + 0.1;
	}

    Net_AddEntityFaded(self, fade);
    return PREDRAW_NEXT;
};

//
// Wall Torch 2
//

float(void) WallTorch2_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge

	if (self.last_update_time < time && fade > 0)
	{
		float lod = Torch_EmitLOD();
		if (lod > 0)
		{
			makevectors(self.angles);
			pointparticles(PART_WTORCH1, self.origin + v_forward * 2 + v_up * 38, '0 0 0', lod);
		}
		self.last_update_time = time + 0.1;
	}

    Net_AddEntityFaded(self, fade);
    return PREDRAW_NEXT;
};

//
// Bonfire
//

// Particle detail (2026-12-06), see "Bonfire" in haze.cfg
#define BONFIRE_LOD_FAR 1200     // past this, spawn "cu_flame_far" (same brightness, fewer flame sprites)
#define BONFIRE_BEHIND_DIST 600  // past this, don't spawn while the bonfire is well behind the camera

float bonfire_fx_far; // effect numbers, looked up on first use
float bonfire_fx_classic;
float bonfire_fx_ready;

float(void) Bonfire_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge

    if (self.last_update_time < time && fade > 0)
    {
		vector fx_to = self.origin + '0 0 40' - vPlayerOrigin; // player to the middle of the flames (VF_ORIGIN isn't set yet in every view path)
		float fx_dist = vlen(fx_to);
		float emit_now = TRUE;

		if (fx_dist > BONFIRE_BEHIND_DIST)
		{
			makevectors([0, view_angles_y, 0]); // view yaw, like Fountain_PreDraw
			if ((fx_to * v_forward) < fx_dist * -0.2) // more than ~100 degrees off the view direction (horizontally)
				emit_now = FALSE;
		}

		if (emit_now)
		{
			if (!bonfire_fx_ready)
			{
				bonfire_fx_far = particleeffectnum("cu_flame_far");
				bonfire_fx_classic = particleeffectnum("cu_flame_classic");
				bonfire_fx_ready = TRUE;
			}

			if (cvar("tremor_bonfire_classic")) // A/B against the original effect
				pointparticles(bonfire_fx_classic, self.origin);
			else if (fx_dist > BONFIRE_LOD_FAR)
				pointparticles(bonfire_fx_far, self.origin);
			else
				pointparticles(PART_BONFIRE, self.origin);
		}
        self.last_update_time = time + 0.2;
    }

    self.pflags = PFLAGS_CORONA;
	self.light_lev = 450;
	self.color = [1, .25, 0];
	self.style = 6;
	self.view_ofs = [0, 0, 46];

    // Only for local player, and only while grounded: the server refuses
    // bonfire use mid-air (bonfire_use, sv_npc.qc), so don't prompt for it.
    // Batch C: this used to scan every player entity per bonfire per frame,
    // and with no short-circuit && in QuakeC the visible_ofs() trace and
    // is_facing() ran unconditionally for each of them. Now: the cached
    // localplayer only, nested cheap-to-expensive (distance, grounded,
    // facing, trace last), and only while the bonfire is inside the fade
    // edge at all (the prompt range is 81u, far inside it).
    if (fade > 0)
    {
        if (localplayer)
        {
            if (!wasfreed(localplayer))
            {
                if (vlen(localplayer.origin - self.origin) <= (USEDISTANCE * 1.13))
                {
                    float grounded = ((localplayer.flags & FL_ONGROUND) || localplayer.pm_sliding) && !localplayer.climbing && localplayer.levitate_finished <= time;
                    if (grounded)
                    {
                        if (is_facing(localplayer, self))
                        {
                            if (visible_ofs(localplayer))
                                Draw_BonfireUse = TRUE;
                        }
                    }
                }
            }
        }
    }

    Net_AddEntityFaded(self, fade);
    return PREDRAW_NEXT;
};

//
// Dynamic Light
//

float(void) Dlight_PreDraw =
{
    addentity(self);
    return PREDRAW_NEXT;
};

//
// NPCs
//

.float npc_scan_next; // next nearest-player scan time (staggered, batch C)

float(void) NPC_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge
	if (fade <= 0)
		return PREDRAW_NEXT; // past the edge: not drawn, no scans/traces/particles (frame1time resumes on return)

	// Face the nearest visible player within range (checking every player in
	// turn made the last one win). Batch C: the scan used to run per NPC per
	// frame, and `dist <= nearest_dist && visible_ofs(b)` traced for every
	// player regardless of distance (no short-circuit && in QuakeC). Now the
	// scan is staggered per NPC (~5-10Hz, goalentity cached between scans,
	// TurnToTarget still smooths the turn every frame) and the trace is
	// nested inside the distance check.
	float npc_dist = vlen(self.origin - vPlayerOrigin);
	// Town FPS: the face-player scan only ever matches within 125u and the
	// turn is invisible past ~1600u, but both ran out to the 4000u fade edge
	// for every NPC. 250u scan gate leaves room for a sprinting player to
	// enter the 125u ring between scans (0.1-0.18s stagger).
	if (npc_dist < 250 && time >= self.npc_scan_next)
	{
		self.npc_scan_next = time + 0.1 + (self.entnum % 5) * 0.02;
		entity nearest = world;
		float nearest_dist = 125;
		for (entity b = world; (b = find(b, classname, "player"));)
		{
			float dist = vlen(b.origin - self.origin);
			if (dist <= nearest_dist)
			{
				if (visible_ofs(b))
				{
					nearest = b;
					nearest_dist = dist;
				}
			}
		}
		self.goalentity = nearest;
	}
	if (self.goalentity)
	{
		if (wasfreed(self.goalentity))
			self.goalentity = world;
	}
	if (npc_dist < 1600)
	{
		if (self.goalentity)
			TurnToTarget(0.75);
		else
			TurnToTarget(0.35);
	}

	// "Press F" prompt, local player only: cached localplayer instead of a
	// full player scan per NPC per frame, nested distance -> facing -> trace
	if (localplayer)
	{
		if (!wasfreed(localplayer))
		{
			if (vlen(localplayer.origin - self.origin) <= (USEDISTANCE * 1.13))
			{
				if (is_facing(localplayer, self))
				{
					if (visible_ofs(localplayer))
						Draw_NPCUse = TRUE;
				}
			}
		}
	}

	// Wizard particles (behind-camera / far skip like the torches: the
	// effect carries its own light, so emitting unseen still costs)
	if (self.part_vfx == 1 && npc_dist < 2000)
	{
		if (self.last_update_time < time)
		{
			float emit_now = TRUE;
			if (npc_dist > 600)
			{
				vector to = self.origin - vPlayerOrigin;
				makevectors([0, view_angles_y, 0]);
				if ((to * v_forward) < npc_dist * -0.2)
					emit_now = FALSE;
			}
			if (emit_now)
				pointparticles(PART_WIZARD_F, self.origin);
			self.last_update_time = time + 0.1;
		}
	}

	// animate
	self.frame1time += frametime;

	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};

//
// Fishing Node
//

.vector base_origin;
.float swim_phase;
.float swim_speed;
.float swim_radius;
float(void) FishNode_PreDraw =
{
    vector org;
    float t;

	if (!self.swim_speed)
	{
		self.swim_phase  = random() * 6.28318; // 0 → 2π
		self.swim_speed  = 0.6 + random() * 0.8; // slight variation
		self.swim_radius = 24 + random() * 16; // vary circle size
	}

	// silver backs: they stay visible at night (2026-12-28; 150 -> 190
	// 2027-01-01, Jeremy still could not see them - the school swims 20u
	// under the surface, so FishRipples_Draw below is the real night cue)
	self.drawflags |= 7;
	self.abslight = max(dn_abslight, 190);

	float radius = self.swim_radius;
	
    // ----------
    // Fade logic
    // ----------
    float fading = (self.alpha != self.target_alpha);

    if (fading)
    {
        float step = frametime * self.fade_speed;

        if (self.alpha < self.target_alpha)
        {
            self.alpha += step;
            if (self.alpha >= self.target_alpha)
                self.alpha = self.target_alpha;
        }
        else
        {
            self.alpha -= step;
            if (self.alpha <= self.target_alpha)
                self.alpha = self.target_alpha;
        }
		self.effects |= EF_ADDITIVE; // Only additive while fading
    }
    else
		self.effects &= ~EF_ADDITIVE; // Always clear when not fading

    // Fully faded out - remove model
    if (self.alpha <= 0.01 && self.target_alpha == 0)
    {
        setmodel(self, __NULL__);
    }

    // -------------------------
    // Movement / animation
    // -------------------------
    if (!self.base_origin)
        self.base_origin = self.origin;

    t = time * self.swim_speed + self.swim_phase;

    org = self.base_origin;

    org_x += cos(t) * radius;
    org_y += sin(t) * radius;
    org_z += sin(t * 2) * 2;

    self.scale = 1 + sin(t * 1.7) * 0.05; // water wobble
    self.angles_z = sin(t) * 10;          // banking

    setorigin(self, org);

    // Face movement direction
    self.angles_y = t * (180 / M_PI) + 90;

    Net_AddEntityFaded(self, Net_FadeFactor(self, NET_CLASS_SCENERY)); // fade near the network culling edge
    return PREDRAW_NEXT;
};

//
// Bonfire ambient loop: ambientsound() is permanent, so only start it once per bonfire position.
// The bonfire entity can be sent again (packet loss, or coming back into tremor_sv_netcull_dist range)
// and each time used to add another copy of the loop.
//

#define MAX_BONFIRE_AMBIENT 64
vector bonfire_ambient_org[MAX_BONFIRE_AMBIENT];
float bonfire_ambient_count;
float bonfire_ambient_snd_seq; // tremor_snd_restart_seq last seen

void(vector org) Bonfire_AmbientSound =
{
	float i;

	// snd_restart (audio device Refresh / speaker change) kills the static
	// channels these loops live on, same as it killed the music channels
	// (Music_SndRestartCheck, cl_music.qc). Forget every registered
	// position so each bonfire starts its loop again the next time it is
	// seen; without this the dedupe below kept them silent for good.
	if (autocvar_tremor_snd_restart_seq != bonfire_ambient_snd_seq)
	{
		bonfire_ambient_snd_seq = autocvar_tremor_snd_restart_seq;
		bonfire_ambient_count = 0;
	}

	for (i = 0; i < bonfire_ambient_count; i++)
	{
		if (bonfire_ambient_org[i] == org)
			return;
	}

	if (bonfire_ambient_count >= MAX_BONFIRE_AMBIENT)
		return;

	bonfire_ambient_org[bonfire_ambient_count] = org;
	bonfire_ambient_count++;
	ambientsound(org, "bonfire2.wav", 0.5, ATTN_STATIC);
};

//
// Arrows (ENT_ARROW): the server sends the position and velocity when the arrow is fired, and again
// if it bounces or stops (sv_combat.qc Arrow_SendEntity). The flight arc is simulated here.
//

.vector arrow_org0;
.vector arrow_vel0;
.float arrow_time0;
.vector arrow_prev; // last frame origin, for the haze trail

float(void) Arrow_PreDraw =
{
	if (self.arrow_vel0 != '0 0 0')
	{
		float dt = time - self.arrow_time0;
		float grav = getstatf(STAT_PM_GRAVITY); // the server's sv_gravity

		if (dt < 0)
			dt = 0;
		if (dt > 10) // a real flight lands long before this, don't let one that fell off the map fly off forever
			dt = 10;

		vector vel = self.arrow_vel0;
		vel_z = vel_z - grav * dt;

		self.origin = self.arrow_org0 + self.arrow_vel0 * dt;
		self.origin_z = self.origin_z - 0.5 * grav * dt * dt;
		self.angles = vectoangles(vel);
	}
	else
		self.origin = self.arrow_org0; // stuck / stopped: angles as sent by the server

	// Trail: r_trail in haze.cfg only fires for engine-networked entities, and arrows are
	// CSQC-simulated here, so emit the same "arrow" effect along this frame's segment.
	if (self.arrow_vel0 != '0 0 0' && self.arrow_prev != '0 0 0')
	{
		float seg = vlen(self.origin - self.arrow_prev);
		if (seg > 0.5 && seg < 200) // cap: a resync/teleport shouldn't streak
			trailparticles(PART_ARROW, self, self.arrow_prev, self.origin);
	}
	self.arrow_prev = self.origin;

	setorigin(self, self.origin);
	Net_AddEntityFaded(self, Net_FadeFactor(self, NET_CLASS_DYNAMIC)); // fade near the network culling edge
	return PREDRAW_NEXT;
};

//
// Trees and ore nodes (ENT_RESNODE, sv_misc.qc ResNode_SendEntity). The server only sends state changes,
// the fall / fade-out is animated here. Same curves as the server's old 10Hz steps:
// tree: pitch -5 per 0.1s down to -90, alpha -0.05 per 0.1s down to 0.1; ore: just the alpha.
//

.float rn_state;
.float rn_time0;
.float rn_use; // 1 .. HERBS a herb, more = an alchemy table (sh_herbs.qc)

float(void) ResNode_PreDraw =
{
	if (!self.modelindex || self.rn_state == RN_HIDDEN)
		return PREDRAW_NEXT;
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY);
	if (fade <= 0)
		return PREDRAW_NEXT; // past cull edge: skip anim/fade work

	float e = time - self.rn_time0;
	if (e < 0)
		e = 0;

	self.angles_x = 0;
	self.alpha = 1;

	if (self.rn_state == RN_FALLING)
	{
		self.angles_x = -min(90, 5 + 50 * e);
		self.alpha = max(0.1, 0.95 - 0.5 * e);
	}
	else if (self.rn_state == RN_FADING)
		self.alpha = max(0.1, 0.95 - 0.5 * e);

	// Herbs and alchemy tables: the use prompt, the server's own rule (Herb_TryUse, sv_job_herbs.qc)
	if (self.rn_use && self.rn_state == RN_STANDING)
	{
		vector herb_dir = self.origin - vPlayerOrigin;
		if (vlen(herb_dir) <= USEDISTANCE * 1.13)
		{
			float herb_near = vlen([herb_dir_x, herb_dir_y, 0]);
			makevectors([0, view_angles_y, 0]);
			if (herb_near < 24 || (herb_dir_x * v_forward_x + herb_dir_y * v_forward_y) > herb_near * CHEST_USE_DOT)
			{
				Draw_HerbUse = (self.rn_use > HERBS) ? 2 : 1;
				Draw_HerbKind = self.rn_use;
			}
		}
	}

	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};

//
// Animated misc_model (ENT_DECOR, sv_misc.qc Decor_SendEntity). Steps through first_frame..last_frame,
// one frame every |speed| seconds (backwards if speed is negative), like the server's old think did.
//

.float decor_first;
.float decor_last;
.float decor_frame0;
.float decor_speed;
.float decor_time0;
.float decor_small; // cached: model is small indoor furniture (see below), -1 = unchecked
.float decor_fx; // cached r_effect particle number (below), 0 = none. Can be negative: that is how the engine numbers effects the server didn't precache
.float decor_fx_checked; // TRUE once the model was looked at
.float decor_fx_interval; // seconds between emissions for decor_fx
.float decor_fx_time; // next emission time

// Town FPS (2026-12-23): Elderfen's 67 misc_model/barrel decor are ~567k
// tris submitted per frame (chair/table/candle/barrel are ~10k tris each),
// and every caster is re-rendered into the sun shadowmap. Small indoor
// furniture shadows are invisible in practice (indoors, or a few pixels
// outdoors), so those models get EF_NOSHADOW; barrels/benches/signs and
// anything unlisted keep casting. Flagged visual default; kill switch
// tremor_decor_noshadow 0 restores every shadow live.
var float autocvar_tremor_decor_noshadow = 1;

float(void) Decor_IsSmall =
{
	if (self.decor_small)
		return self.decor_small > 0;
	string m = modelnameforindex(self.modelindex);
	self.decor_small = -1;
	if (m == "models/chair1.glb" || m == "models/table1.glb" || m == "models/candle.glb" ||
	    m == "models/candelabra.glb" || m == "models/bed.glb" || m == "models/chainceil.glb" ||
	    m == "models/lanternceil.glb")
		self.decor_small = 1;
	return self.decor_small > 0;
};

// Hanging lantern / candle flames (2026-12-24): these used to come from
// haze.cfg r_effect model associations ("laternceil" [sic], candle,
// candelabra), which the engine only emits for statics and
// engine-networked entities -- NOT for CSQC addentity decor. The ENT_DECOR
// conversion (2026-12-23) therefore silently killed every hanging lantern
// flame (and candle/candelabra effects) while the models kept
// drawing. Emit the same effects here instead. The engine's r_effect rate
// is count * frametime per frame, so emitting every interval seconds with
// count multiplier = interval reproduces the original density; the small
// effects use a longer interval so each emission spawns at least one
// particle (pointparticles has no fractional remainder state). Same
// behind-camera / distance LOD as wall torches (Torch_EmitLOD, kill switch
// tremor_torch_lod 0). The lantern light itself is separate set_dlight map
// entities and was never affected. With tremor_sv_decor_csqc 0 the old
// engine path emits r_effect again and this code never runs (no double).
void(void) Decor_EmitFx =
{
	if (!self.decor_fx_checked)
	{
		string m = modelnameforindex(self.modelindex);
		self.decor_fx_checked = TRUE;
		self.decor_fx = 0;
		self.decor_fx_interval = 0.5;
		if (m == "models/lanternceil.glb")
		{
			self.decor_fx = particleeffectnum("laternceil"); // haze.cfg spelling
			self.decor_fx_interval = 0.1;
		}
		else if (m == "models/candle.glb")
			self.decor_fx = particleeffectnum("candle");
		else if (m == "models/candelabra.glb")
			self.decor_fx = particleeffectnum("candelabra");
		// barrels intentionally get no particles (Jeremy, 2026-12-24)
		self.decor_fx_time = time + random() * self.decor_fx_interval; // stagger, no synced bursts
	}
	if (!self.decor_fx) // not "<= 0": all three of these have negative numbers, so none of them ever showed
		return;
	if (time < self.decor_fx_time)
		return;
	self.decor_fx_time = time + self.decor_fx_interval;
	float lod = Torch_EmitLOD();
	if (lod > 0)
		pointparticles(self.decor_fx, self.origin, '0 0 0', self.decor_fx_interval * lod);
};

// ENT_MOVER: see sv_funcs.qc
.float mover_kind;
.vector mover_base, mover_dir, mover_ang;
.float mover_period, mover_shape, mover_phase, mover_t0;

void() Mover_Place =
{
	float t = time - self.mover_t0, s;
	if (self.mover_kind == MOVER_SPIN)
	{
		self.angles_x = anglemod(self.mover_ang_x + self.mover_dir_x * t);
		self.angles_y = anglemod(self.mover_ang_y + self.mover_dir_y * t);
		self.angles_z = anglemod(self.mover_ang_z + self.mover_dir_z * t);
		return;
	}
	s = sin((self.mover_phase + t / self.mover_period) * 6.2831853);
	if (self.mover_shape != 1) // func_bob_shape_sin
		s = (s >= 0) ? pow(s, self.mover_shape) : -pow(-s, self.mover_shape);
	setorigin(self, self.mover_base + self.mover_dir * s);
};

float(void) Mover_PreDraw =
{
	Mover_Place();
	return PREDRAW_AUTOADD;
};

void(float isnew) Mover_Read =
{
	float mdl;
	self.classname = "mover";
	self.movetype = MOVETYPE_NONE;
	self.predraw = Mover_PreDraw;
	self.drawmask = MASK_ENGINE;
	self.mover_kind = readbyte();
	mdl = readshort();
	self.solid = readbyte();
	self.mover_base_x = readcoord();
	self.mover_base_y = readcoord();
	self.mover_base_z = readcoord();
	self.mover_ang_x = readshort() / 100;
	self.mover_ang_y = readshort() / 100;
	self.mover_ang_z = readshort() / 100;
	self.mover_dir_x = readfloat();
	self.mover_dir_y = readfloat();
	self.mover_dir_z = readfloat();
	self.mover_t0 = readfloat();
	self.mover_period = 1;
	if (self.mover_kind == MOVER_BOB)
	{
		self.mover_period = readfloat();
		self.mover_phase = readfloat();
		self.mover_shape = readfloat();
	}
	setmodel(self, modelnameforindex(mdl));
	self.angles = self.mover_ang;
	setorigin(self, self.mover_base);
	Mover_Place();
};

float(void) Decor_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY);
	if (fade <= 0)
		return PREDRAW_NEXT; // past cull edge: skip anim/fade work
	Decor_EmitFx(); // lantern/candle flames (r_effect does not fire for CSQC decor)
	if (Decor_IsSmall())
	{
		if (autocvar_tremor_decor_noshadow > 0)
			self.effects |= EF_NOSHADOW;
		else
			self.effects &= ~EF_NOSHADOW;
	}
	float spd = fabs(self.decor_speed);
	float range = self.decor_last - self.decor_first + 1;
	float e = time - self.decor_time0;
	float steps, dir, idx, prev, blend;

	if (spd <= 0 || range <= 1) // static decor: last_frame 0, keep frame0
	{
		// Not animated: fixed frame. frame1time keeps running so a framegroup model still plays its
		// own animation, like it did as an engine-networked entity.
		self.frame = self.decor_frame0;
		self.frame1time = max(e, 0);
		self.lerpfrac = 0;
		Net_AddEntityFaded(self, fade);
		return PREDRAW_NEXT;
	}

	if (e < 0)
		e = 0;

	dir = (self.decor_speed < 0) ? -1 : 1;
	steps = floor(e / spd);

	// wrap into first..last (a real modulo, so it also works going backwards)
	idx = (self.decor_frame0 - self.decor_first) + dir * steps;
	idx = idx - range * floor(idx / range);
	self.frame = self.decor_first + idx;
	self.frame1time = e - steps * spd; // time into this frame (framegroup models animate within it)

	// blend in from the previous frame like the engine did for networked frame changes
	self.lerpfrac = 0;
	if (steps > 0)
	{
		prev = idx - dir;
		prev = prev - range * floor(prev / range);
		blend = min(spd, 0.1);
		self.frame2 = self.decor_first + prev;
		self.frame2time = self.frame1time + spd;
		self.lerpfrac = 1 - min(1, self.frame1time / blend);
	}

	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};

//
// Fishing bobber (ENT_BOBBER, sv_job_fishing.qc Bobber_SendEntity) and the fishing line.
// The server sends position + velocity at the cast and again when the path changes (stops, lands in water,
// bounces), the arc is simulated here like arrows. The line is drawn from the owner's rod tip to the bobber
// in FishingLines_Draw, called from CSQC_UpdateView once the camera is in place.
//

.float bobber_owner; // owner's entity number
.float bobber_water; // floating in water (slack line)
.vector bobber_org0;
.vector bobber_vel0;
.float bobber_time0;
.float bobber_fade; // this frame's distance fade, for the line

float(void) Bobber_PreDraw =
{
	if (self.bobber_vel0 != '0 0 0')
	{
		float dt = time - self.bobber_time0;
		float grav = getstatf(STAT_PM_GRAVITY); // the server's sv_gravity

		if (dt < 0)
			dt = 0;
		if (dt > 10) // the server gives up on a cast after 10 seconds
			dt = 10;

		self.origin = self.bobber_org0 + self.bobber_vel0 * dt;
		self.origin_z = self.origin_z - 0.5 * grav * dt * dt;
	}
	else
		self.origin = self.bobber_org0;

	self.angles_y = anglemod(time * 100); // the server's MF_ROTATE spin (100 degrees a second)
	setorigin(self, self.origin);

	// readable at night (2027-01-01): EF_FULLBRIGHT alone is not world-lit
	self.drawflags |= 7;
	self.abslight = max(dn_abslight, 180);

	self.bobber_fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge
	Net_AddEntityFaded(self, self.bobber_fade);
	return PREDRAW_NEXT;
};

// Where the fishing line leaves the rod: the tip of models/fishrod.glb, transformed like the renderer does.
// The tip was measured from the model's vertices: the far end of the rod, in gltf metres after its node
// transform, converted to Quake axes (x = gltf z, y = gltf x, z = gltf y) the way FTE loads gltf.
// If the rod model changes, re-measure this (or add a "tip" node and use gettagindex).
// (The earlier version used the corners of the model's bounding box, which for these models isn't the rod's shape.)
#define FISHROD_TIP_METRES '0.96137 0.17856 0.0311'

vector(entity owner) FishingRod_Tip =
{
	entity rod = owner.weapon_vfx;

	if (!rod || wasfreed(rod) || !rod.modelindex)
		return owner.origin + '0 0 56';

	// same unit scale FTE loads gltf with (mod_gltf_scale, 30 units per metre by default)
	float units = cvar("mod_gltf_scale");
	if (units <= 0)
		units = 30;
	vector tip = FISHROD_TIP_METRES * units * (rod.scale ? rod.scale : 1);

	// the renderer scales pitch / roll of skeletal (gltf) models by r_meshpitch / r_meshroll
	vector ang = rod.angles;
	float mp = cvar("r_meshpitch");
	float mr = cvar("r_meshroll");
	ang_x = ang_x * (mp ? mp : 1);
	ang_z = ang_z * (mr ? mr : 1);
	makevectors(ang);

	// model space (x forward, y left, z up) to world space
	return rod.origin + v_forward * tip_x - v_right * tip_y + v_up * tip_z;
};

float fishline_shader_ready;
#define FISHLINE_SEGMENTS 12
#define FISHLINE_HALFWIDTH 0.25

void(vector a, vector b, vector cam, float alpha) FishingLine_Segment =
{
	vector dir = b - a;
	vector tocam = cam - a;

	// side vector = crossproduct(dir, tocam), so the strip always faces the camera
	vector side;
	side_x = dir_y * tocam_z - dir_z * tocam_y;
	side_y = dir_z * tocam_x - dir_x * tocam_z;
	side_z = dir_x * tocam_y - dir_y * tocam_x;
	if (vlen(side) < 0.001)
		return;
	side = normalize(side) * FISHLINE_HALFWIDTH;

	// Brownish, to match the rod model: models/fishrod.glb is textured almost entirely in warm
	// browns (its base colour texture averages 0.61 0.35 0.13 over its brown pixels). The line
	// used to be near-white (0.85 0.85 0.8), which clashed with the brown rod.
	R_PolygonVertex(a + side, '0 0 0', '0.61 0.35 0.13', alpha);
	R_PolygonVertex(b + side, '1 0 0', '0.61 0.35 0.13', alpha);
	R_PolygonVertex(b - side, '1 1 0', '0.61 0.35 0.13', alpha);
	R_PolygonVertex(a - side, '0 1 0', '0.61 0.35 0.13', alpha);
	R_EndPolygon();
};

void() FishingLines_Draw =
{
	entity b, owner;
	vector tip, p0, p1, cam;
	float dist, sag, i, t;

	b = find(world, classname, "bobber");
	if (!b)
		return;

	if (!fishline_shader_ready)
	{
		// a plain untextured strip, coloured / faded by vertex colour
		shaderforname("tremor_fishline", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}");
		fishline_shader_ready = TRUE;
	}

	cam = getproperty(VF_ORIGIN);

	for (; b; b = find(b, classname, "bobber"))
	{
		if (b.bobber_fade <= 0 || !b.bobber_owner)
			continue;

		owner = findfloat(world, entnum, b.bobber_owner);
		if (!owner || wasfreed(owner))
			continue; // owner not known here (out of range), no line

		// The server cancels fishing by clearing the owner's animation state. The bobber entity can
		// take another server think to disappear, so don't keep drawing its line after the cast ends.
		if (owner.anistate != ANISTATE_FISHCAST && owner.anistate != ANISTATE_FISHIDLE)
			continue;

		tip = FishingRod_Tip(owner);
		dist = vlen(b.origin - tip);

		// slack line once it's floating, nearly straight while flying
		if (b.bobber_water)
			sag = min(dist * 0.12, 48);
		else
			sag = dist * 0.02;

		R_BeginPolygon("tremor_fishline", 0, FALSE);
		p0 = tip;
		for (i = 1; i <= FISHLINE_SEGMENTS; i++)
		{
			t = i / FISHLINE_SEGMENTS;
			p1 = tip + (b.origin - tip) * t;
			p1_z = p1_z - sag * 4 * t * (1 - t);
			FishingLine_Segment(p0, p1, cam, 0.7 * b.bobber_fade);
			p0 = p1;
		}
	}
};

//
// Fishing node surface ripples (2027-01-01, Jeremy: fish difficult to see at
// night). The school model swims 20u under the water plane (nodes sit at
// z-16, water at z4) and is viewed from shore at a grazing angle, so no
// amount of abslight on the model reads at night. Instead each live node
// draws two slow expanding rings ON the surface, pale silver-blue, faint by
// day and clear at night - where the fish are, and roughly the 110u cast
// target. Same polygon slot and shader as the fishing line above; called
// from CSQC_UpdateView right after FishingLines_Draw. Cost: at most the
// nodes in netcull range, 2 rings x 24 quads, inside 1600u only.
//
#define FISH_RIPPLE_SEGMENTS 24
#define FISH_RIPPLE_PERIOD 2.4 // seconds for one ring to expand and fade

void() FishRipples_Draw =
{
	entity n;
	float night, dist, fade, ring, phase, radius, width, ralpha, i, a0, a1;
	vector c, p0, p1, q0, q1;

	// 0 by day (dn_abslight 254), 1 at full night (30)
	night = bound(0, (170 - dn_abslight) / 140, 1);

	if (!fishline_shader_ready)
	{
		shaderforname("tremor_fishline", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}");
		fishline_shader_ready = TRUE;
	}

	R_BeginPolygon("tremor_fishline", 0, FALSE);
	for (n = find(world, classname, "fishing_node"); n; n = find(n, classname, "fishing_node"))
	{
		if (n.health <= 0 || n.alpha <= 0.01)
			continue;
		dist = vlen(n.origin - vPlayerOrigin);
		if (dist > 1600)
			continue;
		fade = bound(0, 1 - (dist - 900) / 700, 1) * n.alpha;

		c = n.origin;
		if (n.base_origin)
			c = n.base_origin;
		c_z = c_z + 21; // node z-16, water surface z4, ring 1u above it

		for (ring = 0; ring < 2; ring++)
		{
			phase = (time / FISH_RIPPLE_PERIOD + n.swim_phase + ring * 0.5);
			phase = phase - floor(phase);
			radius = 26 + phase * 84; // out to the 110u cast target
			width = 2.5 + phase * 3;
			ralpha = (0.05 + night * 0.33) * (1 - phase) * fade;
			if (ralpha <= 0.004)
				continue;
			for (i = 0; i < FISH_RIPPLE_SEGMENTS; i++)
			{
				a0 = i * 6.28318 / FISH_RIPPLE_SEGMENTS;
				a1 = (i + 1) * 6.28318 / FISH_RIPPLE_SEGMENTS;
				p0 = c + [cos(a0) * radius, sin(a0) * radius, 0];
				p1 = c + [cos(a1) * radius, sin(a1) * radius, 0];
				q0 = c + [cos(a0) * (radius + width), sin(a0) * (radius + width), 0];
				q1 = c + [cos(a1) * (radius + width), sin(a1) * (radius + width), 0];
				R_PolygonVertex(p0, '0 0 0', '0.75 0.85 0.95', ralpha);
				R_PolygonVertex(p1, '1 0 0', '0.75 0.85 0.95', ralpha);
				R_PolygonVertex(q1, '1 1 0', '0.75 0.85 0.95', ralpha);
				R_PolygonVertex(q0, '0 1 0', '0.75 0.85 0.95', ralpha);
				R_EndPolygon();
			}
		}
	}
};

//
// Treasure chest (ENT_CHEST, sv_misc.qc Chest_SendEntity). The lid is a
// skeletal clip in the model (Closed / Open / Close); the server sends the
// state and how long ago it started, the clip plays here. The model's bind
// pose is OPEN with the coin pile showing, so the Closed clip must be
// applied every frame while closed (and the model set via setmodel in
// cl_main.qc, or the skeleton never initialises and it stays in bind pose).
// CHEST_OPEN_EMPTY swaps to treasure_chest_empty.glb (same model minus the
// coin/gem pile) so a looted chest actually looks empty.
//

.float chest_state; // CHEST_* (enums.qc)
.float chest_time0;
.float chest_fr_model; // cached clip indices for this modelindex (batch C)
.float chest_fr_open;
.float chest_fr_close;
.float chest_fr_closed;
.string chest_model; // base model path from the server (empty variant derived from it)
.float chest_empty_model; // currently showing the empty-interior variant

float(void) Chest_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY); // fade near the network culling edge
	if (fade <= 0)
		return PREDRAW_NEXT; // past the edge: not drawn; frame is derived from chest_time0 on return

	float elapsed = time - self.chest_time0;
	if (elapsed < 0)
		elapsed = 0;

	if (self.modelindex)
	{
		if (self.chest_fr_model != self.modelindex)
		{
			self.chest_fr_model = self.modelindex;
			self.chest_fr_open = frameforname(self.modelindex, "Open");
			self.chest_fr_close = frameforname(self.modelindex, "Close");
			self.chest_fr_closed = frameforname(self.modelindex, "Closed");
			if (self.chest_fr_open < 0)
				self.chest_fr_open = 0;
			if (self.chest_fr_close < 0)
				self.chest_fr_close = 0;
			if (self.chest_fr_closed < 0)
				self.chest_fr_closed = 0;
		}
	}

	if (self.chest_state == CHEST_OPENING)
	{
		self.frame = self.chest_fr_open;
		// Open clip is 1.4s; the server grants loot at 0.9s, so play it
		// faster and reach the full open pose as the loot lands
		self.frame1time = min(elapsed * (1.4 / 0.9), 1.4);
	}
	else if (self.chest_state == CHEST_OPEN || self.chest_state == CHEST_OPEN_EMPTY)
	{
		self.frame = self.chest_fr_open;
		self.frame1time = 1.4; // hold the fully open pose
	}
	else if (self.chest_state == CHEST_CLOSING)
	{
		self.frame = self.chest_fr_close;
		self.frame1time = min(elapsed, 0.7);
	}
	else
	{
		self.frame = self.chest_fr_closed;
		self.frame1time = 0;
	}
	self.lerpfrac = 0;

	// "Press F" prompt for the local player. Range/cone match the server's
	// chest fallback (Player_FindChestUse, sv_player.qc): CHEST_USE_RANGE
	// origin-to-origin and the wide CHEST_USE_DOT horizontal cone, pitch
	// free, so the prompt never promises an F press the server will refuse
	// (the old 81u/22-degree prompt vs 72u eye-ray collect did exactly that).
	// Batch C: cached localplayer instead of scanning every player per chest
	// per frame; distance -> facing -> trace, nested (no short-circuit &&)
	if (self.chest_state == CHEST_CLOSED || self.chest_state == CHEST_OPEN)
	{
		if (localplayer)
		{
			if (!wasfreed(localplayer))
			{
				if (vlen(localplayer.origin - self.origin) <= CHEST_USE_RANGE)
				{
					if (is_facing_dot(localplayer, self, CHEST_USE_DOT))
					{
						// same world-only LOS as the server: eye to chest middle
						traceline(localplayer.origin + localplayer.view_ofs, self.origin + [0, 0, 16], TRUE, localplayer);
						if (trace_fraction >= 1)
						{
							Draw_ChestUse = TRUE;
							Draw_ChestOpen = (self.chest_state == CHEST_OPEN);
						}
					}
				}
			}
		}
	}

	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};
