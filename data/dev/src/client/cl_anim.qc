// -----------------------------------------------------------------------------
// Animation blending: cross-fades between animation clips
// -----------------------------------------------------------------------------
//
// The animation code for each kind of entity (cl_playerani.qc, cl_enemy.qc, cl_ally.qc) picks a clip
// (.frame) and a time into it (.frame1time) every frame. Inside a clip the engine already interpolates
// between keyframes, but switching to another clip used to snap straight to the new pose.
//
// Anim_Pose() runs after that code. It notices when the clip changes (or the same clip restarts, like
// back-to-back attacks), keeps the pose that was just left and fades it out over a short time while
// the new clip fades in. It doesn't change .frame or .frame1time, so anything timed off them (attack
// hits, the arrow in hand, sounds) behaves exactly as before.
//
// Up to ANIM_MAXOUT outgoing poses are kept, so a change in the middle of a fade (an attack straight
// into a dodge, say) carries on smoothly instead of popping. Outgoing poses are frozen at the moment
// they were left.
//
// Skeletal models (players, monsters, allies) blend every pose into their skeleton object. A model
// without bones falls back to the engine's two-frame blend (.frame2 / .lerpfrac).
//
// cl_animblend scales every fade time: 1 = default, 2 = twice as long, 0 = off (old snapping).
//
// Players also get (see the sections further down):
// - Upper / lower body split: attacks, casts, drinking and blocking play on the upper body while the
//   legs keep their own movement clip (cl_animsplit, 0 = off).
// - Spine lean: the spine bends forward when looking down and back when looking up (cl_animlean).

var float autocvar_cl_animblend = 1; // "var" so it stays a cvar, not a constant
var float autocvar_cl_animsplit = 1; // players: actions on the upper body over the legs' movement, 0 = off
var float autocvar_cl_animlean = 0.5; // players: degrees of spine bend per degree of look pitch, 0 = off
var float autocvar_cl_animlean_max = 30; // players: most the spine bends either way, in degrees

#define ANIM_MAXOUT 3

.float ablend_model;   // modelindex this state belongs to, 0 = not set up yet
.float ablend_frame;   // clip shown last frame
.float ablend_time;    // its .frame1time last frame
.float ablend_fade;    // 0..1 progress of the fade into the current clip
.float ablend_fadelen; // length of that fade in seconds
.float ablend_count;   // outgoing poses in use (0..ANIM_MAXOUT)

// Outgoing poses, newest first. Weights are their shares at the start of the current fade and add up to 1;
// on screen each one gets weight * (1 - fade-in of the current clip).
.float ablend_frame0;
.float ablend_time0;
.float ablend_weight0;
.float ablend_frame1;
.float ablend_time1;
.float ablend_weight1;
.float ablend_frame2;
.float ablend_time2;
.float ablend_weight2;

// Set by the animation code when the clip in .frame / .frame1time is playing backwards this frame (BlockWalk
// while walking backwards). Its time then goes down every frame, which must not be taken for a restart.
.float anim_reverse;

// Backwards-or-not with a dead zone, so walking sideways doesn't flip the direction every frame.
// forwarddot: normalized velocity . facing. back: what was picked last frame.
float(float back, float forwarddot) Anim_WalkingBack =
{
	if (forwarddot < -0.2)
		return TRUE;
	if (forwarddot > 0.2)
		return FALSE;
	return back;
};

// Step a looping clip's time by delta (negative = backwards), keeping it from going below 0
float(float mi, float clip, float t, float delta) Anim_StepLoop =
{
	float dur = frameduration(mi, clip);

	t += delta;
	if (t < 0)
	{
		if (dur > 0)
		{
			t = t - floor(t / dur) * dur; // into 0..dur
			if (t >= dur)
				t = 0;
		}
		else
			t = 0;
	}
	return t;
};

// smoothstep, so fades start and end gently
float(float f) Anim_Ease =
{
	if (f <= 0)
		return 0;
	if (f >= 1)
		return 1;
	return f * f * (3 - 2 * f);
};

// How long the fade from oldframe into newframe takes, 0 = snap
float(entity e, float newframe, float oldframe) Anim_FadeLength =
{
	float scale = autocvar_cl_animblend;
	if (scale <= 0)
		return 0;

	string oldname = frametoname(e.modelindex, oldframe);
	string newname = frametoname(e.modelindex, newframe);

	// Coming back from death is a respawn: snap, don't show the body getting up off the floor
	if (oldname == "Death")
		return 0;

	// Attacks: short, so the swing reads instantly
	if (newname == "Punch" || newname == "Slash" || newname == "Stab" || newname == "Smash" ||
		newname == "Archery" || newname == "AirMelee" || newname == "StepCounter" || newname == "Bash" ||
		newname == "FishingCast")
		return 0.08 * scale;

	// Quick reactions
	if (newname == "Dodge" || newname == "StepDodge" || newname == "Parry" || newname == "Impact" ||
		newname == "Jump")
		return 0.1 * scale;

	// Movement, idles, casting, death...
	return 0.2 * scale;
};

// Throw away the blend state, the next Anim_Pose shows the current clip with no fade
void(entity e) Anim_Reset =
{
	e.ablend_frame = e.frame;
	e.ablend_time = e.frame1time;
	e.ablend_fade = 1;
	e.ablend_fadelen = 0;
	e.ablend_count = 0;
};

// Follow the entity's clip (.frame / .frame1time): notice clip changes and restarts, and advance the
// fade. No skeleton work, Anim_Build() does that.
void(entity e) Anim_Update =
{
	float len, keep, total;

	// First time, or the model changed: frame numbers belong to the model, start over
	if (e.ablend_model != e.modelindex)
	{
		e.ablend_model = e.modelindex;
		Anim_Reset(e);
		return;
	}

	// A new clip, or the same clip jumped back (restarted). Small backwards steps happen when a clip
	// holds its last frame with a varying frametime; treating those as restarts would blend between two
	// near-identical poses, so they're harmless either way.
	// A clip playing backwards (.anim_reverse) only counts as restarted when its clip changes.
	if (e.frame != e.ablend_frame || (e.frame1time < e.ablend_time - 0.1 && !e.anim_reverse))
	{
		len = Anim_FadeLength(e, e.frame, e.ablend_frame);

		if (len <= 0)
			Anim_Reset(e);
		else
		{
			// Freeze what's on screen: the pose being left keeps the share the current clip had, the older
			// outgoing poses keep theirs. Their weights then add up to 1 again.
			keep = 1 - Anim_Ease(e.ablend_fade);
			if (e.ablend_count < 1)
				keep = 0;

			// shift the list down, the oldest falls off the end when it's full
			e.ablend_frame2 = e.ablend_frame1;
			e.ablend_time2 = e.ablend_time1;
			e.ablend_weight2 = e.ablend_weight1 * keep;
			e.ablend_frame1 = e.ablend_frame0;
			e.ablend_time1 = e.ablend_time0;
			e.ablend_weight1 = e.ablend_weight0 * keep;
			e.ablend_frame0 = e.ablend_frame;
			e.ablend_time0 = e.ablend_time;
			e.ablend_weight0 = 1 - keep;

			e.ablend_count = e.ablend_count + 1;
			if (e.ablend_count > ANIM_MAXOUT)
				e.ablend_count = ANIM_MAXOUT;

			// If the oldest pose fell off, share its weight out so the total is 1 (only a tiny pop, it's the most faded)
			total = e.ablend_weight0;
			if (e.ablend_count >= 2)
				total += e.ablend_weight1;
			if (e.ablend_count >= 3)
				total += e.ablend_weight2;

			if (total > 0)
			{
				e.ablend_weight0 /= total;
				e.ablend_weight1 /= total;
				e.ablend_weight2 /= total;
				e.ablend_fade = 0;
				e.ablend_fadelen = len;
			}
			else
				Anim_Reset(e);
		}
	}

	// Advance the fade
	if (e.ablend_count > 0)
	{
		e.ablend_fade += frametime / e.ablend_fadelen; // fadelen is always > 0 while poses are kept
		if (e.ablend_fade >= 1)
		{
			e.ablend_fade = 1;
			e.ablend_count = 0;
		}
	}

	e.ablend_frame = e.frame;
	e.ablend_time = e.frame1time;
};

// Total on-screen weight of the outgoing poses
float(entity e) Anim_OutWeight =
{
	if (e.ablend_count > 0)
		return 1 - Anim_Ease(e.ablend_fade);
	return 0;
};

// Blend e's pose (its current clip plus the outgoing ones) into bones firstbone..lastbone of a skeleton
// object (0, 0 = all bones). The bones already there keep `retain` of their weight and e's pose is added
// with `scale`: (0, 1) replaces them, (1 - w, w) mixes w of e's pose in.
void(entity e, float skel, float firstbone, float lastbone, float retain, float scale) Anim_Build =
{
	float outw = Anim_OutWeight(e);
	float curframe = e.frame;
	float curtime = e.frame1time;

	// The current clip goes in the main slot only, the outgoing poses are added below
	e.frame2 = e.frame;
	e.frame2time = e.frame1time;
	e.lerpfrac = 0;

	skel_build(skel, e, e.modelindex, retain, firstbone, lastbone, scale * (1 - outw));

	if (outw <= 0)
		return;

	e.frame = e.ablend_frame0;
	e.frame1time = e.ablend_time0;
	skel_build(skel, e, e.modelindex, 1, firstbone, lastbone, scale * outw * e.ablend_weight0);

	if (e.ablend_count >= 2)
	{
		e.frame = e.ablend_frame1;
		e.frame1time = e.ablend_time1;
		skel_build(skel, e, e.modelindex, 1, firstbone, lastbone, scale * outw * e.ablend_weight1);
	}

	if (e.ablend_count >= 3)
	{
		e.frame = e.ablend_frame2;
		e.frame1time = e.ablend_time2;
		skel_build(skel, e, e.modelindex, 1, firstbone, lastbone, scale * outw * e.ablend_weight2);
	}

	e.frame = curframe;
	e.frame1time = curtime;
};

// Call every frame after the entity's animation code has set .frame / .frame1time, before anything
// reads bone positions (gettaginfo). Creates the skeleton object when needed.
void(entity e) Anim_Pose =
{
	float outw, best;

	if (!e.modelindex)
		return;

	// First time, or the model changed: bones belong to the model, make a new skeleton object
	// (Anim_Update starts the blend state over too)
	if (e.ablend_model != e.modelindex)
	{
		if (e.skeletonindex)
			skel_delete(e.skeletonindex);
		e.skeletonindex = skel_create(e.modelindex); // 0 if the model has no bones
	}

	Anim_Update(e);

	if (e.skeletonindex)
	{
		Anim_Build(e, e.skeletonindex, 0, 0, 0, 1);
		return;
	}

	// No bones: the engine only blends two frames, so give the heaviest outgoing pose all the outgoing weight
	e.frame2 = e.frame;
	e.frame2time = e.frame1time;
	e.lerpfrac = 0;

	outw = Anim_OutWeight(e);
	if (outw <= 0)
		return;

	e.frame2 = e.ablend_frame0;
	e.frame2time = e.ablend_time0;
	best = e.ablend_weight0;

	if (e.ablend_count >= 2 && e.ablend_weight1 > best)
	{
		e.frame2 = e.ablend_frame1;
		e.frame2time = e.ablend_time1;
		best = e.ablend_weight1;
	}

	if (e.ablend_count >= 3 && e.ablend_weight2 > best)
	{
		e.frame2 = e.ablend_frame2;
		e.frame2time = e.ablend_time2;
	}

	e.lerpfrac = outw;
};

// -----------------------------------------------------------------------------
// Helpers for the per-entity animation code (monsters, allies)
// -----------------------------------------------------------------------------

// Switch to a clip, starting it from the beginning if it wasn't already playing. TRUE if it switched.
float(string clipname) Anim_SetClip =
{
	float clip = frameforname(self.modelindex, clipname);

	if (self.frame == clip)
		return FALSE;

	self.frame = clip;
	self.frame1time = 0;
	return TRUE;
};

// Play a clip once at the given rate and hold its last frame
void(float rate) Anim_PlayOnce =
{
	float duration = frameduration(self.modelindex, self.frame);

	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1; // hold final frame
	else
		self.frame1time += frametime * rate;
};

// -----------------------------------------------------------------------------
// Players: upper / lower body split
// -----------------------------------------------------------------------------
//
// Player_Animate / OtherPlayer_Anistate still pick ONE clip (.frame / .frame1time) exactly as before, so
// hit timing, sendevents and the arrow in hand don't change. Anim_PosePlayer() then decides how to show it:
//
// - The legs follow their own movement clip (Idle / Run / Strafe... picked from velocity by
//   Anim_LegsUpdate, with the same rules as Player_Animate) on their own clock (.leg_time), so the
//   stride carries on through actions.
// - When the clip is an upper-body action (attacks, casts, drinking, block) and the player is moving on
//   the ground, the whole skeleton is built from the legs' clip and the action is then built over the
//   upper body only: mixamorig:Spine and every bone below it (arms, neck, head). Hips and legs stay
//   with the movement clip.
// - Standing still, the action plays on the whole body as it always did.
//
// The upper body keeps its own blend state on a helper entity (.upper_ent, never drawn), so switching
// between actions cross-fades there too. Its weight (.upper_w) fades in and out with the same fade
// lengths as clip changes.
//
// Bones are found by name and parent at runtime, so the order of the bones in the model file doesn't
// matter. A model without mixamorig:Spine (or with the upper body scattered in more than 4 blocks of
// bone numbers) plays every clip on the whole body.

#define ACLS_LOCO 1  // a movement / idle clip: the legs pick these themselves
#define ACLS_UPPER 2 // an action that can play on the upper body over a movement clip

.float acls_model; // cache for Anim_ClipClass: model, clip and its class
.float acls_frame;
.float acls_val;

.float leg_frame;  // the legs' movement clip
.float leg_time;   // and its time (keeps running through actions)
.float leg_moving; // TRUE when leg_frame is a moving clip (not one of the idles)
.float leg_reverse; // TRUE when leg_frame plays backwards (BlockWalk while walking backwards)

.entity upper_ent; // holds the upper body's clip and blend state (removed in CSQC_Ent_Remove)
.float upper_w;    // 0..1 fade of the upper body action over the whole-body pose (eased when used)

.float upper_model; // modelindex the blocks below were found for
.float upper_runs;  // blocks of consecutive bone numbers that make up the upper body (0..4, 0 = no split)
.float upper_first0;
.float upper_last0;
.float upper_first1;
.float upper_last1;
.float upper_first2;
.float upper_last2;
.float upper_first3;
.float upper_last3;
.float upper_spine; // mixamorig:Spine, where the upper body starts
.float upper_hips;  // its parent (mixamorig:Hips), 0 = no twist correction
.float upper_chest; // mixamorig:Spine2 (or Spine): where the upper body's facing is measured
.float upper_skel;      // second skeleton object for the action's full pose (Anim_UpperTwist), deleted in CSQC_Ent_Remove
.float upper_skelmodel; // modelindex it was made for

// What kind of clip e.frame is (ACLS_ flags), cached until the clip or model changes
float(entity e) Anim_ClipClass =
{
	string n;
	float c = 0;

	if (e.acls_model == e.modelindex && e.acls_frame == e.frame)
		return e.acls_val;

	n = frametoname(e.modelindex, e.frame);

	if (n == "Idle" || n == "CrouchIdle" || n == "BlockIdle" || n == "Run" || n == "StrafeLeft" ||
		n == "StrafeRight" || n == "Backpedal" || n == "CrouchWalk" || n == "BlockWalk")
		c = ACLS_LOCO;
	else if (n == "Punch" || n == "Slash" || n == "Stab" || n == "Smash" || n == "Archery" ||
		n == "Casting" || n == "CastArea" || n == "CastTarget" || n == "CastSelf" || n == "Drink" ||
		n == "Block")
		c = ACLS_UPPER;

	e.acls_model = e.modelindex;
	e.acls_frame = e.frame;
	e.acls_val = c;
	return c;
};

// Pick the legs' movement clip and advance its clock. Same rules as the Idle / Run / Strafe part of
// Player_Animate (cl_playerani.qc): keep the two in step if that part changes.
void(entity e) Anim_LegsUpdate =
{
	float mi = e.modelindex;
	float clip = e.leg_frame;
	float moving = e.leg_moving;
	float reverse = e.leg_reverse; // kept when the clip is kept (moving straight up or down)
	float rate = 1;
	vector vel = e.velocity;
	float velspeed = vlen(vel);
	float forwarddot, rightdot;

	if (e.levitate_finished > time)
	{
		rate = 0.5;
		velspeed *= 0.75;
	}

	if (velspeed < 5)
	{
		moving = FALSE;
		if (e.crouch)
			clip = frameforname(mi, "CrouchIdle");
		else if (e.blocking && e.off_hand != "Empty")
			clip = frameforname(mi, "BlockIdle");
		else
			clip = frameforname(mi, "Idle");
	}
	else
	{
		makevectors(e.angles);
		forwarddot = dotproduct(normalize(vel), v_forward);
		rightdot = dotproduct(normalize(vel), v_right);

		if (e.crouch)
		{
			clip = frameforname(mi, "CrouchWalk");
			moving = TRUE;
		}
		else if (e.blocking && e.off_hand != "Empty")
		{
			clip = frameforname(mi, "BlockWalk");
			moving = TRUE;
			// walking backwards with the shield up: play the walk in reverse
			reverse = Anim_WalkingBack(e.leg_reverse, forwarddot);
		}
		else if (rightdot > 0.5)
		{
			clip = frameforname(mi, "StrafeRight");
			moving = TRUE;
		}
		else if (rightdot < -0.5)
		{
			clip = frameforname(mi, "StrafeLeft");
			moving = TRUE;
		}
		else if (forwarddot > 0)
		{
			clip = frameforname(mi, "Run");
			moving = TRUE;
		}
		else if (forwarddot < 0)
		{
			clip = frameforname(mi, "Backpedal");
			moving = TRUE;
		}
		// else: straight up or down, keep the clip it had (as Player_Animate does)
	}

	// A model missing that clip: stand
	if (clip < 0)
	{
		clip = frameforname(mi, "Idle");
		moving = FALSE;
	}

	// Only BlockWalk plays backwards (a model without it fell back to Idle above)
	if (!moving || clip != frameforname(mi, "BlockWalk"))
		reverse = FALSE;

	e.leg_frame = clip;
	e.leg_moving = moving;
	e.leg_reverse = reverse;
	if (reverse)
		e.leg_time = Anim_StepLoop(mi, clip, e.leg_time, -frametime * rate);
	else
		e.leg_time += frametime * rate;
};

// Add a block of upper body bones, FALSE when there's no room left
float(entity e, float first, float last) Anim_AddUpperRun =
{
	if (e.upper_runs == 0)
	{
		e.upper_first0 = first;
		e.upper_last0 = last;
	}
	else if (e.upper_runs == 1)
	{
		e.upper_first1 = first;
		e.upper_last1 = last;
	}
	else if (e.upper_runs == 2)
	{
		e.upper_first2 = first;
		e.upper_last2 = last;
	}
	else if (e.upper_runs == 3)
	{
		e.upper_first3 = first;
		e.upper_last3 = last;
	}
	else
		return FALSE;

	e.upper_runs = e.upper_runs + 1;
	return TRUE;
};

// Find the upper body (mixamorig:Spine and all bones below it) in e's skeleton object, as blocks of
// consecutive bone numbers for skel_build
void(entity e) Anim_FindUpperBody =
{
	float s = e.skeletonindex;
	float spine, n, b, p, depth, first, inrun, ok;

	e.upper_model = e.modelindex;
	e.upper_runs = 0;
	e.upper_spine = 0;
	e.upper_hips = 0;
	e.upper_chest = 0;

	if (!s)
		return;

	spine = skel_find_bone(s, "mixamorig:Spine");
	if (!spine)
		return; // not a Mixamo rig: no split

	e.upper_spine = spine;
	e.upper_hips = skel_get_boneparent(s, spine);
	e.upper_chest = skel_find_bone(s, "mixamorig:Spine2");
	if (!e.upper_chest)
		e.upper_chest = spine;

	n = skel_get_numbones(s);
	inrun = FALSE;
	first = 0;
	ok = TRUE;

	for (b = 1; b <= n; b++)
	{
		// walk up the parents: is Spine one of them (or the bone itself)?
		p = b;
		depth = 0;
		while (p > 0 && p != spine && depth < 256)
		{
			p = skel_get_boneparent(s, p);
			depth++;
		}

		if (p == spine)
		{
			if (!inrun)
			{
				inrun = TRUE;
				first = b;
			}
		}
		else if (inrun)
		{
			inrun = FALSE;
			if (!Anim_AddUpperRun(e, first, b - 1))
				ok = FALSE;
		}
	}

	if (inrun)
	{
		if (!Anim_AddUpperRun(e, first, n))
			ok = FALSE;
	}

	if (!ok)
	{
		dprint(sprintf("Anim_FindUpperBody: upper body bones of %s are too scattered, no upper/lower split\n",
			modelnameforindex(e.modelindex)));
		e.upper_runs = 0;
	}
};

// Rotate v by an angle (as its cos and sin) around the unit axis k
vector(vector v, vector k, float c, float sn) Anim_Rotate =
{
	return v * c + crossproduct(k, v) * sn + k * (dotproduct(k, v) * (1 - c));
};

// The second column of a bone's rotation (its +Y axis) from what skel_get_bonerel / skel_get_boneabs give:
// v_right is that axis negated (Quake convention). Worked out from the other two instead of assumed.
vector(vector f, vector r, vector u) Anim_AxisY =
{
	r = normalize(r);
	if (dotproduct(r, crossproduct(normalize(u), normalize(f))) < 0)
		r = r * -1;
	return r;
};

// The attack clips turn the body mostly with the Hips bone (a swing or a punch twists the hips 80 to 100
// degrees: wind-up one way, strike the other), the spine bones only a few degrees. Over the legs' clip the
// hips come from the run, so the upper body alone would swing with the arms only, chest facing forward.
// So the upper body is turned (on the Spine joint) by C = Haction * Hlegs^-1, the turn from the legs' hips
// to the action's hips, which points it the way it points in the action: the punch lands straight ahead,
// the club swing looks right. Its turn around the up axis is then adjusted, measured against the legs'
// chest (which faces where the player runs):
//
// - The combat stance comes out. Slash, Punch, the casts and Block start in a stance turned 50-75 degrees
//   sideways, which looks silly over running legs. Strikes (Punch, Slash, Stab, Smash): the clip's start
//   turn is taken out at its start and end, fading to nothing mid-clip where the strike is
//   (1 - sin(pi * progress)), so the strike keeps its aim. Held actions (casts, Drink, Block): taken out
//   all the time. Archery keeps its stance, the bow aims with it.
// - Very deep turns are eased off (the stab and punch wind-ups reach 90 degrees): unchanged up to 3/4 of
//   cl_animtwist_max, then closing in on cl_animtwist_max. Not for Archery.
//
// The hips' position (the lunge forward) stays with the legs. w (the upper body weight) scales the turn.
// The action's full pose is built into a second skeleton object (.upper_skel) to read its hips and chest.

var float autocvar_cl_animtwist_max = 65; // most the upper body turns away from the legs, degrees; 0 = no turn at all

vector anim_ax0, anim_ax1, anim_ax2; // Anim_BoneAbsAxes result
vector anim_lc0, anim_lc1, anim_lc2; // the legs' chest, set by Anim_PosePlayer before the upper body is built

// A bone's model-space orientation as its X / Y / Z axes (unit length)
void(float s, float bone) Anim_BoneAbsAxes =
{
	skel_get_boneabs(s, bone);
	anim_ax0 = normalize(v_forward);
	anim_ax1 = Anim_AxisY(v_forward, v_right, v_up);
	anim_ax2 = normalize(v_up);
};

// How much a rotation (given as its 3 rows) turns around the model's up axis (Z), degrees -180..180:
// the twist part of a swing / twist split, 2 * atan(qz / qw)
float(vector r0, vector r1, vector r2) Anim_TwistZ =
{
	float den = 1 + r0_x + r1_y + r2_z; // 4 * qw^2
	if (den < 0.0001)
		den = 0.0001; // half a turn: the sign doesn't matter
	return 2 * atan((r1_x - r0_y) / den) * (180 / M_PI);
};

// The turn around the up axis from orientation Y to orientation X (both as their axes): twist of X * Y^T
float(vector x0, vector x1, vector x2, vector y0, vector y1, vector y2) Anim_TwistBetween =
{
	vector r0 = x0_x * y0 + x1_x * y1 + x2_x * y2;
	vector r1 = x0_y * y0 + x1_y * y1 + x2_y * y2;
	vector r2 = x0_z * y0 + x1_z * y1 + x2_z * y2;
	return Anim_TwistZ(r0, r1, r2);
};

void(entity e, float w) Anim_UpperTwist =
{
	entity ue = e.upper_ent;
	float s = e.skeletonindex;
	float hips = e.upper_hips;
	float spine = e.upper_spine;
	float chest = e.upper_chest;
	float maxturn = autocvar_cl_animtwist_max;
	float us, mode, t, t0, t1, t2, dur, g, cyaw, syaw, y, ay, knee, room, d, c, sn, len, ang;
	string n;
	vector a0, a1, a2, b0, b1, b2, x0, x1, x2, r0, r1, r2, n0, n1, k, kl, sorg, sf, sr, su;

	if (!s || !hips || !spine || !chest || w <= 0 || maxturn <= 0)
		return;

	// 0 = aim (keep the stance), 1 = strike (stance out at start and end), 2 = held (stance out)
	n = frametoname(ue.modelindex, ue.frame);
	if (n == "Archery")
		mode = 0;
	else if (n == "Punch" || n == "Slash" || n == "Stab" || n == "Smash")
		mode = 1;
	else
		mode = 2;

	// The second skeleton object, for the action's full pose
	if (e.upper_skel && e.upper_skelmodel != e.modelindex)
	{
		skel_delete(e.upper_skel);
		e.upper_skel = 0;
	}
	if (!e.upper_skel)
	{
		e.upper_skel = skel_create(e.modelindex);
		e.upper_skelmodel = e.modelindex;
	}
	us = e.upper_skel;
	if (!us)
		return;

	// The legs' hips
	Anim_BoneAbsAxes(s, hips);
	a0 = anim_ax0;
	a1 = anim_ax1;
	a2 = anim_ax2;

	// The action now: its hips and its chest
	Anim_Build(ue, us, 0, 0, 0, 1);
	Anim_BoneAbsAxes(us, hips);
	b0 = anim_ax0;
	b1 = anim_ax1;
	b2 = anim_ax2;
	Anim_BoneAbsAxes(us, chest);
	cyaw = Anim_TwistBetween(anim_ax0, anim_ax1, anim_ax2, anim_lc0, anim_lc1, anim_lc2);

	// How much of the stance to take out
	g = 0;
	if (mode == 2)
		g = 1;
	else if (mode == 1)
	{
		dur = frameduration(ue.modelindex, ue.frame);
		g = 1;
		if (dur > 0)
			g = 1 - sin(M_PI * bound(0, ue.frame1time / dur, 1));
	}

	// The stance: the action's chest at the start of its clip(s) (same blend, every time at 0)
	syaw = 0;
	if (g > 0)
	{
		t = ue.frame1time;
		t0 = ue.ablend_time0;
		t1 = ue.ablend_time1;
		t2 = ue.ablend_time2;
		ue.frame1time = 0;
		ue.ablend_time0 = 0;
		ue.ablend_time1 = 0;
		ue.ablend_time2 = 0;
		Anim_Build(ue, us, 0, 0, 0, 1);
		ue.frame1time = t;
		ue.ablend_time0 = t0;
		ue.ablend_time1 = t1;
		ue.ablend_time2 = t2;
		Anim_BoneAbsAxes(us, chest);
		syaw = Anim_TwistBetween(anim_ax0, anim_ax1, anim_ax2, anim_lc0, anim_lc1, anim_lc2);
	}

	// The turn the chest should end up with, from the legs' chest
	y = cyaw - g * syaw;
	if (y > 180)
		y -= 360;
	else if (y < -180)
		y += 360;

	// Ease off very deep turns: unchanged up to 3/4 of the most, then closing in on the most
	if (mode != 0)
	{
		knee = maxturn * 0.75;
		room = maxturn - knee;
		ay = fabs(y);
		if (ay > knee)
		{
			d = ay - knee;
			ay = knee + room * d / (d + room);
			if (y < 0)
				y = -ay;
			else
				y = ay;
		}
	}

	// C = Haction * Hlegs^T, as rows (row i = sum over j of b_j[i] * a_j)
	r0 = b0_x * a0 + b1_x * a1 + b2_x * a2;
	r1 = b0_y * a0 + b1_y * a1 + b2_y * a2;
	r2 = b0_z * a0 + b1_z * a1 + b2_z * a2;

	// C' = Rz(y - cyaw) * C: the same turn with its part around the up axis changed to y
	ang = (y - cyaw) * (M_PI / 180);
	c = cos(ang);
	sn = sin(ang);
	n0 = c * r0 - sn * r1;
	n1 = sn * r0 + c * r1;

	// C' as an axis and angle (model space), the angle scaled by the upper body weight
	k_x = r2_y - n1_z;
	k_y = n0_z - r2_x;
	k_z = n1_x - n0_y;
	len = vlen(k); // 2 * sin(angle)
	if (len < 0.001)
		return; // no turn (or exactly half a turn, which never happens here)

	ang = acos(bound(-1, (n0_x + n1_y + r2_z - 1) / 2, 1)) * w;
	k = k * (1 / len);

	// Spine's orientation is relative to the legs' hips: the axis in their axes
	kl_x = dotproduct(a0, k);
	kl_y = dotproduct(a1, k);
	kl_z = dotproduct(a2, k);
	c = cos(ang);
	sn = sin(ang);

	// Turn Spine (and everything below it) on its own joint
	sorg = skel_get_bonerel(s, spine);
	sf = Anim_Rotate(v_forward, kl, c, sn);
	sr = Anim_Rotate(v_right, kl, c, sn);
	su = Anim_Rotate(v_up, kl, c, sn);
	skel_set_bone(s, spine, sorg, sf, sr, su);
};

// Mix the upper body helper's pose into e's upper body bones with weight w
void(entity e, float w) Anim_BuildUpper =
{
	entity ue = e.upper_ent;
	float s = e.skeletonindex;

	if (e.upper_runs >= 1)
		Anim_Build(ue, s, e.upper_first0, e.upper_last0, 1 - w, w);
	if (e.upper_runs >= 2)
		Anim_Build(ue, s, e.upper_first1, e.upper_last1, 1 - w, w);
	if (e.upper_runs >= 3)
		Anim_Build(ue, s, e.upper_first2, e.upper_last2, 1 - w, w);
	if (e.upper_runs >= 4)
		Anim_Build(ue, s, e.upper_first3, e.upper_last3, 1 - w, w);
};

// Players: Anim_Pose with the legs and the upper body playing separate clips when that makes sense.
// .frame / .frame1time are left as the animation code set them.
void(entity e) Anim_PosePlayer =
{
	float realframe, realtime, realreverse, legclock, cls, onground, split, mainframe, maintime, wasclean, hold, len;
	entity ue;

	// First frame of a model (no skeleton object yet), a model without bones, or the split switched off:
	// the whole body plays the clip
	if (!e.modelindex || e.ablend_model != e.modelindex || !e.skeletonindex || autocvar_cl_animsplit <= 0)
	{
		Anim_Pose(e);
		e.upper_w = 0;
		e.leg_frame = e.frame;
		e.leg_time = e.frame1time;
		e.leg_moving = FALSE;
		e.leg_reverse = e.anim_reverse;
		return;
	}

	if (e.upper_model != e.modelindex)
	{
		Anim_FindUpperBody(e);
		e.upper_w = 0;
	}

	realframe = e.frame;
	realtime = e.frame1time;
	cls = Anim_ClipClass(e);
	Anim_LegsUpdate(e);
	onground = (e.flags & FL_ONGROUND) ? TRUE : FALSE;

	split = FALSE;
	if (e.upper_runs > 0 && (cls & ACLS_UPPER) && e.leg_moving && onground)
		split = TRUE;

	// The clip for the whole skeleton. Movement clips always run on the legs' clock so the stride carries on
	// through actions; on the ground the legs pick the movement clip too, which also hides the one frame of
	// Idle Player_Animate shows when an attack ends while moving.
	legclock = FALSE;
	if (split)
	{
		mainframe = e.leg_frame;
		maintime = e.leg_time;
		legclock = TRUE;
	}
	else if (cls & ACLS_LOCO)
	{
		mainframe = e.frame;
		if (onground)
			mainframe = e.leg_frame;
		maintime = e.leg_time;
		legclock = TRUE;
	}
	else
	{
		mainframe = realframe;
		maintime = realtime;
	}

	// Was the whole body showing this action, unblended, last frame? (read before Anim_Pose moves on)
	wasclean = FALSE;
	if (e.ablend_frame == realframe && e.ablend_count == 0 && realtime >= e.ablend_time - 0.1)
		wasclean = TRUE;

	// The legs' clock runs backwards when their clip does (BlockWalk walking backwards)
	realreverse = e.anim_reverse;
	if (legclock)
		e.anim_reverse = e.leg_reverse;
	else
		e.anim_reverse = FALSE;

	e.frame = mainframe;
	e.frame1time = maintime;
	Anim_Pose(e);
	e.frame = realframe;
	e.frame1time = realtime;
	e.anim_reverse = realreverse;

	// The upper body
	ue = e.upper_ent;
	hold = FALSE;

	if (split)
	{
		if (!ue)
		{
			ue = spawn();
			ue.classname = "anim_upper";
			e.upper_ent = ue;
		}

		if (e.upper_w <= 0)
		{
			// Starting from nothing: begin cleanly on the action, no blend from an old one
			ue.modelindex = e.modelindex;
			ue.frame = realframe;
			ue.frame1time = realtime;
			ue.ablend_model = e.modelindex;
			Anim_Reset(ue);

			// The whole body was already showing this action (started moving during it): the upper body
			// just keeps it while the legs blend into the movement clip
			if (wasclean)
				e.upper_w = 1;
		}

		ue.modelindex = e.modelindex;
		ue.frame = realframe;
		ue.frame1time = realtime;

		len = Anim_FadeLength(e, realframe, mainframe);
		if (len <= 0)
			e.upper_w = 1;
		else
			e.upper_w = min(1, e.upper_w + frametime / len);
	}
	else if (e.upper_w > 0)
	{
		if (realframe == ue.frame && mainframe == realframe)
		{
			// Stopped moving (or left the ground) during the action: the whole body is fading back into it.
			// The upper body stays on it until both poses are the same again (below), then hands over.
			ue.frame1time = realtime;
			hold = TRUE;
		}
		else
		{
			// The action is over (or a whole-body clip took over): fade the upper body out, frozen where it was
			len = Anim_FadeLength(e, mainframe, ue.frame);
			if (len <= 0)
				e.upper_w = 0;
			else
				e.upper_w = max(0, e.upper_w - frametime / len);
		}
	}

	if (e.upper_w <= 0)
	{
		e.upper_w = 0;
		return;
	}

	Anim_Update(ue);

	if (hold && e.ablend_count == 0 && ue.ablend_count == 0)
	{
		e.upper_w = 0; // both show the action now, nothing left to blend
		return;
	}

	// The legs' chest, before the upper body goes over it: "forward" for Anim_UpperTwist
	if (e.upper_chest)
	{
		Anim_BoneAbsAxes(e.skeletonindex, e.upper_chest);
		anim_lc0 = anim_ax0;
		anim_lc1 = anim_ax1;
		anim_lc2 = anim_ax2;
	}

	Anim_BuildUpper(e, Anim_Ease(e.upper_w));
	Anim_UpperTwist(e, Anim_Ease(e.upper_w)); // and face the way the action faces
};

// -----------------------------------------------------------------------------
// Players: spine lean with the look pitch
// -----------------------------------------------------------------------------
//
// Spine, Spine1 and Spine2 bend forward when looking down and back when looking up (40/30/30% of the
// bend each), around the body's left / right line. The local player uses the view pitch; other
// players use the pitch the server sends with their yaw (.look_pitch, sv_player.qc Player_PitchQ).
// The lean fades out during whole-body clips (dodges, jumps, death, sitting, climbing...).
//
// cl_animlean: degrees of bend per degree of pitch (0 = off, negative = the other way round)
// cl_animlean_max: most the spine bends either way, in degrees

.float look_pitch; // other players' view pitch from the server, degrees, + = looking down
.float lean_pitch; // the bend in degrees, smoothed
.float lean_w;     // 0..1, fades the lean out during whole-body clips
.float lean_model; // modelindex the bones below were found for
.float lean_bone0; // mixamorig:Spine
.float lean_bone1; // mixamorig:Spine1
.float lean_bone2; // mixamorig:Spine2

// Bend one bone forward by deg degrees (negative = back), turning it on its own joint around the model's
// left / right axis. The models face +X in model space (that's the way they're drawn facing their yaw),
// so that axis is +Y; turning around +Y by a positive angle tips the bone's top forward.
void(float s, float bone, float deg) Anim_BendBone =
{
	float parent, sgn, c, sn, rad;
	vector pf, pr, pu, k, org, f, r, u;

	if (!bone)
		return;

	// The axis in the parent bone's own axes, which is what the bone's orientation is relative to
	parent = skel_get_boneparent(s, bone);
	if (parent)
	{
		skel_get_boneabs(s, parent); // parent's orientation in model space -> v_forward / v_right / v_up
		pf = normalize(v_forward);
		pr = normalize(v_right);
		pu = normalize(v_up);

		// v_right is the parent's -Y axis (Quake convention); work out the sign instead of assuming it
		sgn = 1;
		if (dotproduct(pr, crossproduct(pu, pf)) < 0)
			sgn = -1;

		// model-space +Y in the parent's X / Y / Z
		k_x = pf_y;
		k_y = sgn * pr_y;
		k_z = pu_y;
		k = normalize(k);
	}
	else
		k = '0 1 0'; // relative to the model itself

	org = skel_get_bonerel(s, bone); // position and orientation relative to the parent
	f = v_forward;
	r = v_right;
	u = v_up;

	rad = deg * (M_PI / 180);
	c = cos(rad);
	sn = sin(rad);

	// Rotating the orientation only (not the position) turns the bone on its own joint
	f = Anim_Rotate(f, k, c, sn);
	r = Anim_Rotate(r, k, c, sn);
	u = Anim_Rotate(u, k, c, sn);
	skel_set_bone(s, bone, org, f, r, u);
};

// Call after the skeleton is built (and after Skeleton_Animate), before anything reads bone positions
void(entity e) Anim_Lean =
{
	float s = e.skeletonindex;
	float target, rate, bend;

	if (!s)
		return;

	if (e.lean_model != e.modelindex)
	{
		e.lean_model = e.modelindex;
		e.lean_bone0 = skel_find_bone(s, "mixamorig:Spine");
		e.lean_bone1 = skel_find_bone(s, "mixamorig:Spine1");
		e.lean_bone2 = skel_find_bone(s, "mixamorig:Spine2");
		e.lean_pitch = 0;
		e.lean_w = 0;
	}

	if (!e.lean_bone0 && !e.lean_bone1 && !e.lean_bone2)
		return; // not a Mixamo rig

	// Look pitch, + = looking down
	if (e.entnum == player_localentnum)
		target = view_angles_x;
	else
		target = e.look_pitch;
	target = anglemod(target);
	if (target > 180)
		target -= 360;

	target = bound(-autocvar_cl_animlean_max, target * autocvar_cl_animlean, autocvar_cl_animlean_max);

	// Follow it smoothly (also hides the network's 2 degree steps)
	e.lean_pitch += (target - e.lean_pitch) * min(1, frametime * 12);

	// Only over movement clips and upper body actions
	if (autocvar_cl_animblend <= 0)
		rate = 1;
	else
		rate = frametime / (0.2 * autocvar_cl_animblend);

	if (Anim_ClipClass(e) & (ACLS_LOCO | ACLS_UPPER))
		e.lean_w = min(1, e.lean_w + rate);
	else
		e.lean_w = max(0, e.lean_w - rate);

	bend = e.lean_pitch * Anim_Ease(e.lean_w);
	if (fabs(bend) < 0.01)
		return;

	// Parents first: each one turns the bones below it with it
	Anim_BendBone(s, e.lean_bone0, bend * 0.4);
	Anim_BendBone(s, e.lean_bone1, bend * 0.3);
	Anim_BendBone(s, e.lean_bone2, bend * 0.3);
};
