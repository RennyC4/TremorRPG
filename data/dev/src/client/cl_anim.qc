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
// tremor_animblend scales every fade time: 1 = default, 2 = twice as long, 0 = off (old snapping).
//
// Players also get (see the sections further down):
// - Upper / lower body split: attacks, casts, drinking and blocking play on the upper body while the
//   legs keep their own movement clip (tremor_animsplit, 0 = off).
// - Spine lean: the spine bends forward when looking down and back when looking up (tremor_animlean).
// - Turning in place: standing still, the legs stay planted while the upper body turns with the aim,
//   and shuffle around to catch up when the twist gets too big, Halo style (tremor_animturn).
// - Foot IK: on slopes and uneven ground each foot reaches its own ground and the hips go down to let
//   the lower one reach (tremor_footik).

var float autocvar_tremor_animblend = 1; // "var" so it stays a cvar, not a constant
var float autocvar_tremor_animsplit = 1; // players: actions on the upper body over the legs' movement, 0 = off
var float autocvar_tremor_animlean = 0.5; // players: degrees of spine bend per degree of look pitch, 0 = off
var float autocvar_tremor_animlean_max = 30; // players: most the spine bends either way, in degrees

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

// TRUE when n is a moving locomotion clip (legs in a stride, not an idle): Run, Backpedal, the
// strafes, CrouchWalk, BlockWalk
float(string n) Anim_IsMovingClip =
{
	if (n == "Run" || n == "Backpedal" || n == "StrafeLeft" || n == "StrafeRight" ||
		n == "CrouchWalk" || n == "BlockWalk" || n == "BlockWalkLeft" || n == "BlockWalkRight" || n == "SprintHop")
		return TRUE;
	return FALSE;
};

// How long the fade from oldframe into newframe takes, 0 = snap
float(entity e, float newframe, float oldframe) Anim_FadeLength =
{
	float scale = autocvar_tremor_animblend;
	if (scale <= 0)
		return 0;

	string oldname = frametoname(e.modelindex, oldframe);
	string newname = frametoname(e.modelindex, newframe);

	// Coming back from death is a respawn: snap, don't show the body getting up off the floor
	if (oldname == "Death")
		return 0;

	// Sudden direction changes snap instead of fading: Run, Backpedal and the strafes hold the
	// legs in opposite positions (one clip's left foot forward is the other's left foot back), so
	// fading between two of them averages the legs together under the body and the player visibly
	// squashes horizontally for the whole fade. A snap reads as a sharp plant-and-reverse, which
	// is what a sudden reversal looks like anyway. Transitions involving an idle keep their fade:
	// legs go from together to a stride (or back), which never collapses.
	if (oldname != newname && Anim_IsMovingClip(oldname) && Anim_IsMovingClip(newname))
		return 0;

	// Down by the fire and up again: takes its time. Walking off cuts it short
	if (newname == "Sit")
		return 0.75 * scale;
	if (oldname == "Sit")
		return (Anim_IsMovingClip(newname) ? 0.3 : 0.6) * scale;

	// Attacks: short, so the swing reads instantly
	if (newname == "Punch" || newname == "Slash" || newname == "Stab" || newname == "Smash" || newname == "Whip" || newname == "WhipSide" ||
		newname == "Archery" || newname == "AirMelee" || newname == "StepCounter" || newname == "Bash" ||
		newname == "FishingCast")
		return 0.08 * scale;

	// Quick reactions
	if (newname == "Dodge" || newname == "StepDodge" || newname == "Parry" || newname == "Impact" ||
		newname == "Jump" || newname == "ClimbUp")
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

// skel_build blends bone matrices element-wise (no slerp), so a fade between poses
// whose bones differ by theta shrinks each bone's axes to cos(theta/2) at mid-fade,
// compounding down the hierarchy: the model visibly squashes, worst on quick turns
// (large theta per blend, also within a clip between 30fps keys). Joint scales are
// unit in all our models EXCEPT the root Armature node (0.0054 male / 0.01 female,
// the cm->m conversion), whose axes must keep their length or the model blows up
// ~100-185x. So: orthonormalize directions, restore unit length only for bones
// whose axes are near unit (the shrink case); far-from-unit axes keep their
// original lengths (intentional scale, e.g. the root). Positions are untouched.
// Call after building a skeleton, before anything reads bone positions.
void(entity e) Anim_Orthonormalize =
{
	float s = e.skeletonindex;
	float b, n, rsgn, lf, lr, lu;
	vector org, f, r, u;

	if (!s)
		return;
	n = skel_get_numbones(s);
	for (b = 1; b <= n; b++)
	{
		if (!skel_get_boneparent(s, b))
			continue; // root Armature: carries the rig's scale, never touch it
		org = skel_get_bonerel(s, b); // v_forward / v_right / v_up = bone axes rel. parent
		f = v_forward;
		r = v_right;
		u = v_up;
		lf = vlen(f);
		lr = vlen(r);
		lu = vlen(u);
		if (lf < 0.0001 || lu < 0.0001)
			continue; // degenerate: leave as-is
		f = normalize(f);
		u = u - f * dotproduct(f, u);
		if (vlen(u) < 0.0001)
			continue;
		u = normalize(u);
		// "right" is -Y (Quake convention): keep whichever handedness this bone had
		rsgn = -1;
		if (dotproduct(r, crossproduct(u, f)) > 0)
			rsgn = 1;
		r = crossproduct(u, f) * rsgn;
		// Near-unit axes: matrix-lerp shrink, restore unit length. Far from unit:
		// intentional scale (root Armature), keep the original lengths.
		if (lf < 0.25 || lf > 4)
			f = f * lf;
		if (lr < 0.25 || lr > 4)
			r = r * lr;
		if (lu < 0.25 || lu > 4)
			u = u * lu;
		skel_set_bone(s, b, org, f, r, u);
	}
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
		n == "StrafeRight" || n == "Backpedal" || n == "CrouchWalk" || n == "BlockWalk" || n == "BlockWalkLeft" || n == "BlockWalkRight" ||
		n == "SprintHop" || substring(n, 0, 5) == "Relax")
		c = ACLS_LOCO;
	else if (n == "Punch" || n == "Slash" || n == "Stab" || n == "Smash" || n == "Whip" || n == "WhipSide" || n == "Archery" ||
		n == "Casting" || n == "CastArea" || n == "CastTarget" || n == "CastSelf" || n == "Drink" ||
		n == "Block")
		c = ACLS_UPPER;

	e.acls_model = e.modelindex;
	e.acls_frame = e.frame;
	e.acls_val = c;
	return c;
};

// RelaxLook, RelaxStretch ... : a little scene of its own (Idle_Pick, cl_playerani.qc)
float(entity e) Anim_IsFidget =
{
	string n = frametoname(e.modelindex, e.frame);
	return (substring(n, 0, 5) == "Relax" && n != "Relax");
};

// The sprint attack is a short leap (SprintHop, 2026-12-29): the legs jump off, the swing stays the
// upper body's. The server gives such a swing a little jump of its own (sv_player.qc, 0.4 seconds), so they are in the air for most of it
.float fight_until;
.float hop_t;     // seconds into it, < 0 = none
.float hop_frame; // the swing seen last frame, to notice a new one
.float hop_last;
.float hop_ground; // last time on the ground
float(entity e, float velspeed, float forwarddot) Anim_SprintHop =
{
	float clip, fresh = FALSE, swing = (e.anim_state == ANIM_SLASH || e.anim_state == ANIM_STAB || e.anim_state == ANIM_PUNCH || e.anim_state == ANIM_SMASH);

	if (swing)
	{
		if (e.frame != e.hop_frame || e.frame1time < e.hop_last - 0.05)
			fresh = TRUE;
		e.hop_frame = e.frame;
		e.hop_last = e.frame1time;
	}
	else
		e.hop_frame = -1;
	if (e.flags & FL_ONGROUND)
		e.hop_ground = time;
	clip = frameforname(e.modelindex, "SprintHop");
	if (clip < 0)
		return FALSE;
	if (fresh && velspeed > 225 && forwarddot > 0.6 && e.frame1time < 0.3 && e.hop_ground > time - 0.2)
		e.hop_t = 0.001;
	if (!e.hop_t)
		return FALSE;
	e.hop_t += frametime;
	if (e.hop_t >= frameduration(e.modelindex, clip) || !swing || (!(e.flags & FL_ONGROUND) && e.hop_t > 0.5)) // (still falling: off a ledge)
	{
		e.hop_t = 0;
		return FALSE;
	}
	e.leg_frame = clip;
	e.leg_time = e.hop_t;
	e.leg_moving = TRUE;
	e.leg_reverse = FALSE;
	return TRUE;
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

	// Sprint stride: legs run on their own clock (.leg_time), so the rate
	// must scale here - walk 200 = 1x, sprint 300 = 1.87x.
	if (velspeed > 205)
		rate *= 1 + (velspeed - 200) / 100 * 1.02;

	makevectors(e.angles);
	if (Anim_SprintHop(e, vlen(vel), (velspeed > 5) ? dotproduct(normalize(vel), v_forward) : 0))
		return;

	if (velspeed < 5 && !e.crouch && !e.blocking && substring(frametoname(mi, e.frame), 0, 5) == "Relax")
	{	// standing easy: the whole body plays the one clip, on its own clock
		e.leg_frame = e.frame;
		e.leg_time = e.frame1time;
		e.leg_moving = FALSE;
		e.leg_reverse = FALSE;
		return;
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
		else if (e.blocking && e.off_hand != "Empty" && fabs(rightdot) > 0.71)
		{	// sideways behind the shield: that foot leads, the other closes up (2026-12-29)
			clip = frameforname(mi, (rightdot > 0) ? "BlockWalkRight" : "BlockWalkLeft");
			moving = TRUE;
			rate *= bound(0.5, velspeed / 115, 1.5);
		}
		else if (e.blocking && e.off_hand != "Empty")
		{
			clip = frameforname(mi, "BlockWalk");
			moving = TRUE;
			rate *= bound(0.5, velspeed / 120, 1.4); // made for 120 units a second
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
//   tremor_animtwist_max, then closing in on tremor_animtwist_max. Not for Archery.
//
// The hips' position (the lunge forward) stays with the legs. w (the upper body weight) scales the turn.
// The action's full pose is built into a second skeleton object (.upper_skel) to read its hips and chest.

var float autocvar_tremor_animtwist_max = 65; // most the upper body turns away from the legs, degrees; 0 = no turn at all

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
	float maxturn = autocvar_tremor_animtwist_max;
	float us, mode, t, t0, t1, t2, dur, g, cyaw, syaw, y, ay, knee, room, d, c, sn, len, ang;
	string n;
	vector a0, a1, a2, b0, b1, b2, x0, x1, x2, r0, r1, r2, n0, n1, k, kl, sorg, sf, sr, su;

	if (!s || !hips || !spine || !chest || w <= 0 || maxturn <= 0)
		return;

	// 0 = aim (keep the stance), 1 = strike (stance out at start and end), 2 = held (stance out)
	n = frametoname(ue.modelindex, ue.frame);
	if (n == "Archery")
		mode = 0;
	else if (n == "Punch" || n == "Slash" || n == "Stab" || n == "Smash" || n == "Whip" || n == "WhipSide")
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

// ----------------------------------------------------------------------------
// Swimming (2026-12-26): real clips, "Swim" (breaststroke) and "SwimIdle" (treading water), made by
// dev/tools/anim/make_clips.py. They replace a pose that was bent together from Idle in code.
//   tremor_swim 1 = on (default), 0 = off (walks and runs in the water)
// ----------------------------------------------------------------------------
var float autocvar_tremor_swim = 1;

.float swim_on;       // swimming this frame
.float swim_moving;   // stroke (1) or treading water (0)
.float swim_frame;    // the clip and its time
.float swim_time;
.vector swim_lastorg;
.float swim_speed;    // smoothed speed, flat and up / down
.float swim_vz;
.float swim_tilt;     // degrees, + = head down
.float swim_model;    // modelindex swim_hips was found for
.float swim_hips;

// Swimming? Picks the clip and advances it. acting = an attack, spell or drink is playing: tread water under it.
float(entity e, float acting) Anim_SwimUpdate =
{
	vector d = e.origin - e.swim_lastorg;
	e.swim_lastorg = e.origin;

	if (autocvar_tremor_swim <= 0 || e.waterlevel < 2 || e.health <= 0 || e.climbing)
	{
		e.swim_on = FALSE;
		return FALSE;
	}

	float idle = frameforname(e.modelindex, "SwimIdle");
	float stroke = frameforname(e.modelindex, "Swim");
	if (idle < 0 || stroke < 0)
	{
		e.swim_on = FALSE;
		return FALSE; // an older player model
	}

	// From the way it moved, so it's the same for every player
	float flat = 0, vz = 0;
	makevectors([0, e.angles_y, 0]);
	vector dir = [d_x, d_y, 0];
	if (frametime > 0)
	{
		flat = min(vlen(dir) / frametime, 400);
		vz = bound(-400, d_z / frametime, 400);
	}
	if (!e.swim_on)
	{
		e.swim_on = TRUE;
		e.swim_speed = flat;
		e.swim_vz = vz;
		e.swim_moving = FALSE;
		e.swim_frame = idle;
		e.swim_time = 0;
	}
	float k = bound(0, frametime * 6, 1);
	e.swim_speed += (flat - e.swim_speed) * k;
	e.swim_vz += (vz - e.swim_vz) * k;

	// Stroke when it goes somewhere, forward or steeply up / down. Backwards, sideways and drifting: tread water
	float ahead = normalize(dir) * v_forward;
	float go = e.swim_moving;
	if (e.swim_speed > 40)
		go = (ahead > 0.4);
	else if (e.swim_speed < 24)
		go = (fabs(e.swim_vz) > 90);
	if (acting)
		go = FALSE;

	if (go != e.swim_moving || (e.swim_frame != idle && e.swim_frame != stroke))
	{
		e.swim_moving = go;
		e.swim_frame = go ? stroke : idle;
		e.swim_time = 0;
	}

	float all = sqrt(e.swim_speed * e.swim_speed + e.swim_vz * e.swim_vz);
	if (go)
		e.swim_time += frametime * bound(0.75, 0.55 + all / 260, 1.6);
	else
		e.swim_time += frametime * bound(0.9, 0.8 + all / 200, 1.6);
	return TRUE;
};

// Players: Anim_Pose with the legs and the upper body playing separate clips when that makes sense.
// .frame / .frame1time are left as the animation code set them.
void(entity e) Anim_PosePlayer =
{
	float realframe, realtime, realreverse, legclock, cls, onground, split, mainframe, maintime, wasclean, hold, len, swimming;
	entity ue;

	// First frame of a model (no skeleton object yet), a model without bones, or the split switched off:
	// the whole body plays the clip
	if (!e.modelindex || e.ablend_model != e.modelindex || !e.skeletonindex || autocvar_tremor_animsplit <= 0)
	{
		realframe = e.frame;
		realtime = e.frame1time;
		if (e.ablend_model == e.modelindex && Anim_SwimUpdate(e, FALSE))
		{
			e.frame = e.swim_frame;
			e.frame1time = e.swim_time;
		}
		Anim_Pose(e);
		e.frame = realframe;
		e.frame1time = realtime;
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
	if ((cls & ACLS_UPPER) || (e.anistate && !Is_Emote(e.anistate) && e.anistate != ANISTATE_SIT) || e.blocking)
		e.fight_until = time + 7; // no standing easy yet (Idle_Pick)
	Anim_LegsUpdate(e);
	onground = (e.flags & FL_ONGROUND) ? TRUE : FALSE;
	swimming = Anim_SwimUpdate(e, cls & ACLS_UPPER);

	split = FALSE;
	if (e.upper_runs > 0 && (cls & ACLS_UPPER) && ((e.leg_moving && (onground || e.hop_t)) || swimming))
		split = TRUE;

	// The clip for the whole skeleton. Movement clips always run on the legs' clock so the stride carries on
	// through actions; on the ground the legs pick the movement clip too, which also hides the one frame of
	// Idle Player_Animate shows when an attack ends while moving.
	legclock = FALSE;
	if (swimming) // the whole body swims, an action only takes the upper body
	{
		mainframe = e.swim_frame;
		maintime = e.swim_time;
	}
	else if (split)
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
// tremor_animlean: degrees of bend per degree of pitch (0 = off, negative = the other way round)
// tremor_animlean_max: most the spine bends either way, in degrees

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

	target = bound(-autocvar_tremor_animlean_max, target * autocvar_tremor_animlean, autocvar_tremor_animlean_max);

	// Follow it smoothly (also hides the network's 2 degree steps)
	e.lean_pitch += (target - e.lean_pitch) * min(1, frametime * 12);

	// Only over movement clips and upper body actions
	if (autocvar_tremor_animblend <= 0)
		rate = 1;
	else
		rate = frametime / (0.2 * autocvar_tremor_animblend);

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

// -----------------------------------------------------------------------------
// Players: turning in place (Halo style leg shuffle)
// -----------------------------------------------------------------------------
//
// The model always faces the aim (.angles_y). Standing still, the legs now keep facing where they were
// (.legturn_yaw, world yaw) while the upper body turns with the aim: the Hips bone is turned back by the
// difference and Spine / Spine1 / Spine2 turn forward again by the same amount, so the chest, arms, head
// and everything held face the aim exactly as before. Only the hips and legs are left behind.
//
// When the twist goes past tremor_animturn_angle the feet shuffle around: the legs turn to face the aim
// again (faster the bigger the twist) while the feet take turns lifting off the ground, leading with the
// foot on the side of the turn. The player models have no turn clips, so the steps are made here: the
// foot in the air is lifted straight up with a two bone IK (knee bends, thigh aims, foot stays flat).
// Standing twisted for tremor_animturn_settle seconds also straightens the legs out with a step.
//
// Moving, in the air, and during whole-body clips (dodges, jumps, climbing, sitting, death...) the legs
// catch up with the aim within a few hundredths of a second and the steps fade out.
//
// Runs after Anim_PosePlayer (so it works on top of the upper body split and its twist) and before
// Skeleton_Animate (dodge) and Anim_Lean (spine bend), which both still work as before on top of it.
//
// tremor_animturn: 1 = on, 0 = off (the legs always face the aim, as before)
// tremor_animturn_angle: degrees the upper body turns away from the legs before the feet shuffle
// tremor_animturn_max: most the upper body ever turns away from the legs (turning faster drags them along)
// tremor_animturn_speed: degrees per second the legs turn while shuffling, plus 3x the twist left
// tremor_animturn_lift: how high the feet lift while shuffling, as a fraction of the leg's length (0 = no steps)
// tremor_animturn_steptime: seconds per step
// tremor_animturn_settle: seconds standing still before a leftover twist straightens out (0 = never)

var float autocvar_tremor_animturn = 1;
var float autocvar_tremor_animturn_angle = 45;
var float autocvar_tremor_animturn_max = 90;
var float autocvar_tremor_animturn_speed = 180;
var float autocvar_tremor_animturn_lift = 0.12;
var float autocvar_tremor_animturn_steptime = 0.2;
var float autocvar_tremor_animturn_settle = 2;

.float legturn_model;   // modelindex the bones below were found for
.float legturn_hips;    // mixamorig:Hips
.float legturn_spine0;  // mixamorig:Spine
.float legturn_spine1;  // mixamorig:Spine1
.float legturn_spine2;  // mixamorig:Spine2
.float legturn_uplegl;  // mixamorig:LeftUpLeg / LeftLeg / LeftFoot
.float legturn_legl;
.float legturn_footl;
.float legturn_uplegr;  // mixamorig:RightUpLeg / RightLeg / RightFoot
.float legturn_legr;
.float legturn_footr;
.float legturn_yaw;     // world yaw the legs face
.float legturn_lastyaw; // .angles_y last frame
.float legturn_still;   // seconds the aim hasn't turned
.float legturn_shuffle; // TRUE while the legs are turning to catch up
.float legturn_step;    // foot in the air: 0 = none, 1 = left, 2 = right
.float legturn_phase;   // 0..1 through that step
.float legturn_liftw;   // 0..1, fades the steps out when the legs aren't standing

// An angle into -180..180
float(float a) Anim_Wrap180 =
{
	return a - 360 * floor((a + 180) / 360);
};

// Turn a bone on its own joint by deg degrees around k, a direction in model space (right-hand rule:
// k = '0 0 1' and a positive angle turns it to the left, seen from above). Like Anim_BendBone, with any axis.
void(float s, float bone, vector k, float deg) Anim_TurnBone =
{
	float parent, sgn, c, sn, rad;
	vector pf, pr, pu, kl, org, f, r, u;

	if (!bone || deg == 0)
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

		kl_x = dotproduct(pf, k);
		kl_y = sgn * dotproduct(pr, k);
		kl_z = dotproduct(pu, k);
		kl = normalize(kl);
	}
	else
		kl = normalize(k); // relative to the model itself

	org = skel_get_bonerel(s, bone); // position and orientation relative to the parent
	f = v_forward;
	r = v_right;
	u = v_up;

	rad = deg * (M_PI / 180);
	c = cos(rad);
	sn = sin(rad);

	// Rotating the orientation only (not the position) turns the bone on its own joint
	f = Anim_Rotate(f, kl, c, sn);
	r = Anim_Rotate(r, kl, c, sn);
	u = Anim_Rotate(u, kl, c, sn);
	skel_set_bone(s, bone, org, f, r, u);
};

// Give a bone this model space orientation (unit X / Y / Z axes), keeping its position and its scale
void(float s, float bone, vector x, vector y, vector z) Anim_SetBoneAbsAxes =
{
	float parent, sf, sr, su, rsgn;
	vector px, py, pz, org, f, r, u, nf, ny, nu;

	parent = skel_get_boneparent(s, bone);
	if (parent)
	{
		Anim_BoneAbsAxes(s, parent);
		px = anim_ax0;
		py = anim_ax1;
		pz = anim_ax2;
	}
	else
	{
		px = '1 0 0';
		py = '0 1 0';
		pz = '0 0 1';
	}

	org = skel_get_bonerel(s, bone);
	f = v_forward;
	r = v_right;
	u = v_up;
	sf = vlen(f);
	sr = vlen(r);
	su = vlen(u);

	// skel_get_bonerel / skel_set_bone give "right" as -Y (Quake convention): see which way round this one is
	rsgn = -1;
	if (dotproduct(r, crossproduct(u, f)) > 0)
		rsgn = 1;

	// The wanted axes in the parent's axes
	nf_x = dotproduct(px, x);
	nf_y = dotproduct(py, x);
	nf_z = dotproduct(pz, x);
	ny_x = dotproduct(px, y);
	ny_y = dotproduct(py, y);
	ny_z = dotproduct(pz, y);
	nu_x = dotproduct(px, z);
	nu_y = dotproduct(py, z);
	nu_z = dotproduct(pz, z);

	skel_set_bone(s, bone, org, nf * sf, ny * (sr * rsgn), nu * su);
};

// Two bone IK: put the ankle (foot bone) on tgt, a model space point. The knee bends in the plane it
// already bends in, the thigh aims the ankle at the target, and the foot keeps the orientation it had.
// A target out of reach gets as close as the leg allows. fwd is the way the legs face (model space,
// flat), only used when the leg is perfectly straight, to bend the knee forward.
void(float s, float upleg, float leg, float foot, vector fwd, vector tgt) Anim_LegIK =
{
	float a, b, cmin, cmax, c1, bend0, bend1, ang;
	vector hip, knee, ank, u, v, n, x, y, fx, fy, fz;

	if (!upleg || !leg || !foot)
		return;

	hip = skel_get_boneabs(s, upleg);
	knee = skel_get_boneabs(s, leg);
	ank = skel_get_boneabs(s, foot);
	Anim_BoneAbsAxes(s, foot); // the foot's orientation now, put back at the end
	fx = anim_ax0;
	fy = anim_ax1;
	fz = anim_ax2;

	u = knee - hip; // thigh
	v = ank - knee; // shin
	a = vlen(u);
	b = vlen(v);
	if (a <= 0 || b <= 0)
		return;

	// The knee bend (angle between thigh and shin, 0 = straight) that puts the ankle as far from the hip as the target
	cmin = fabs(a - b) + 0.01 * (a + b);
	cmax = 0.999 * (a + b);
	c1 = bound(cmin, vlen(tgt - hip), cmax);
	bend0 = acos(bound(-1, dotproduct(u, v) / (a * b), 1));
	bend1 = M_PI - acos(bound(-1, (a * a + b * b - c1 * c1) / (2 * a * b), 1));

	// Bend around the knee's hinge: turning the shin around thigh x shin by a positive angle bends it more.
	// A straight leg has no hinge yet: bend it so the knee goes forward.
	n = crossproduct(u, v);
	if (vlen(n) < 0.02 * a * b)
		n = crossproduct(fwd, v);
	if (vlen(n) <= 0)
		return;
	Anim_TurnBone(s, leg, normalize(n), (bend1 - bend0) * (180 / M_PI));

	// Aim the thigh so the ankle lands on the target
	x = skel_get_boneabs(s, foot) - hip;
	y = tgt - hip;
	n = crossproduct(x, y);
	if (vlen(n) > 0.0001 * vlen(x) * vlen(y))
	{
		ang = acos(bound(-1, dotproduct(x, y) / (vlen(x) * vlen(y)), 1));
		Anim_TurnBone(s, upleg, normalize(n), ang * (180 / M_PI));
	}

	// The foot keeps its orientation
	Anim_SetBoneAbsAxes(s, foot, fx, fy, fz);
};

// Lift a foot straight up by frac of the leg's length (Anim_LegIK): the knee bends just enough, the
// thigh aims the ankle at the spot above it, and the foot stays flat. fwd: see Anim_LegIK.
void(float s, float upleg, float leg, float foot, vector fwd, float frac) Anim_LiftLeg =
{
	vector hip, knee, ank;

	if (!upleg || !leg || !foot || frac <= 0)
		return;

	hip = skel_get_boneabs(s, upleg);
	knee = skel_get_boneabs(s, leg);
	ank = skel_get_boneabs(s, foot);
	Anim_LegIK(s, upleg, leg, foot, fwd, ank + '0 0 1' * (frac * (vlen(knee - hip) + vlen(ank - knee))));
};

// Call after Anim_PosePlayer, before Skeleton_Animate and Anim_Lean
void(entity e) Anim_TurnInPlace =
{
	float s = e.skeletonindex;
	float yaw, d, standing, velspeed, rate, step, steptime, lift, maxturn, rad;
	vector fwd;

	if (!s || !e.modelindex)
		return;

	yaw = e.angles_y;

	// First time, or the model changed: find the bones, legs facing the aim
	if (e.legturn_model != e.modelindex)
	{
		e.legturn_model = e.modelindex;
		e.legturn_hips = skel_find_bone(s, "mixamorig:Hips");
		e.legturn_spine0 = skel_find_bone(s, "mixamorig:Spine");
		e.legturn_spine1 = skel_find_bone(s, "mixamorig:Spine1");
		e.legturn_spine2 = skel_find_bone(s, "mixamorig:Spine2");
		e.legturn_uplegl = skel_find_bone(s, "mixamorig:LeftUpLeg");
		e.legturn_legl = skel_find_bone(s, "mixamorig:LeftLeg");
		e.legturn_footl = skel_find_bone(s, "mixamorig:LeftFoot");
		e.legturn_uplegr = skel_find_bone(s, "mixamorig:RightUpLeg");
		e.legturn_legr = skel_find_bone(s, "mixamorig:RightLeg");
		e.legturn_footr = skel_find_bone(s, "mixamorig:RightFoot");
		e.legturn_yaw = yaw;
		e.legturn_lastyaw = yaw;
		e.legturn_still = 0;
		e.legturn_shuffle = FALSE;
		e.legturn_step = 0;
		e.legturn_phase = 0;
		e.legturn_liftw = 0;
	}

	// Switched off, or not a Mixamo rig: the legs face the aim, as before
	if (autocvar_tremor_animturn <= 0 || !e.legturn_hips || !e.legturn_spine0)
	{
		e.legturn_yaw = yaw;
		e.legturn_lastyaw = yaw;
		e.legturn_still = 0;
		e.legturn_shuffle = FALSE;
		e.legturn_step = 0;
		e.legturn_phase = 0;
		e.legturn_liftw = 0;
		return;
	}

	// How long the aim has stayed put
	if (fabs(Anim_Wrap180(yaw - e.legturn_lastyaw)) > 0.01)
		e.legturn_still = 0;
	else
		e.legturn_still += frametime;
	e.legturn_lastyaw = yaw;

	// Standing on the ground over an idle or an upper body action (same "still" rule as the legs' clips)
	velspeed = vlen(e.velocity);
	if (e.levitate_finished > time)
		velspeed *= 0.75;

	standing = FALSE;
	if (velspeed < 5 && (e.flags & FL_ONGROUND) && (Anim_ClipClass(e) & (ACLS_LOCO | ACLS_UPPER)))
		standing = TRUE;

	// How far the aim is turned away from the legs (+ = to the left)
	d = Anim_Wrap180(yaw - e.legturn_yaw);

	if (standing)
	{
		// Twisted too far, or twisted and standing still a while: shuffle round
		if (!e.legturn_shuffle)
		{
			if (fabs(d) > autocvar_tremor_animturn_angle)
				e.legturn_shuffle = TRUE;
			else if (autocvar_tremor_animturn_settle > 0 && e.legturn_still > autocvar_tremor_animturn_settle && fabs(d) > 10)
				e.legturn_shuffle = TRUE;
		}

		rate = 0;
		if (e.legturn_shuffle)
			rate = max(0, autocvar_tremor_animturn_speed) + 3 * fabs(d);
	}
	else
	{
		// Moving, in the air or a whole-body clip: catch up right away
		e.legturn_shuffle = FALSE;
		rate = 720 + 10 * fabs(d);
	}

	// Turn the legs toward the aim
	step = rate * frametime;
	if (fabs(d) <= step)
	{
		d = 0;
		e.legturn_shuffle = FALSE;
	}
	else if (d > 0)
		d -= step;
	else
		d += step;

	// Never twist further than the most: turning faster than the legs drags them along
	maxturn = autocvar_tremor_animturn_max;
	if (maxturn > 0)
		d = bound(-maxturn, d, maxturn);

	e.legturn_yaw = Anim_Wrap180(yaw - d);

	// Steps: start one when the shuffle starts, leading with the foot on the side the legs turn to
	if (e.legturn_shuffle && !e.legturn_step)
	{
		if (d > 0)
			e.legturn_step = 1; // turning left: left foot first
		else
			e.legturn_step = 2;
		e.legturn_phase = 0;
	}

	// Steps fade in standing, and out quickly otherwise
	if (standing)
		e.legturn_liftw = min(1, e.legturn_liftw + frametime / 0.1);
	else
		e.legturn_liftw = max(0, e.legturn_liftw - frametime / 0.1);

	if (e.legturn_step)
	{
		steptime = max(0.05, autocvar_tremor_animturn_steptime);
		e.legturn_phase += frametime / steptime;
		if (e.legturn_phase >= 1)
		{
			if (e.legturn_shuffle && standing)
			{
				// still turning: the other foot
				if (e.legturn_step == 1)
					e.legturn_step = 2;
				else
					e.legturn_step = 1;
				e.legturn_phase -= 1;
				if (e.legturn_phase >= 1)
					e.legturn_phase = 0;
			}
			else
			{
				// done turning: this foot was the last one, it's down now
				e.legturn_step = 0;
				e.legturn_phase = 0;
			}
		}
	}

	if (e.legturn_liftw <= 0)
	{
		e.legturn_step = 0;
		e.legturn_phase = 0;
	}

	// Hips (and the legs with them) turned back to face where the legs face
	if (d != 0)
		Anim_TurnBone(s, e.legturn_hips, '0 0 1', -d);

	// The foot in the air
	if (e.legturn_step && autocvar_tremor_animturn_lift > 0)
	{
		lift = autocvar_tremor_animturn_lift * sin(M_PI * e.legturn_phase) * Anim_Ease(e.legturn_liftw);

		// The legs' facing in model space (the model faces +X)
		rad = -d * (M_PI / 180);
		fwd_x = cos(rad);
		fwd_y = sin(rad);
		fwd_z = 0;

		if (e.legturn_step == 1)
			Anim_LiftLeg(s, e.legturn_uplegl, e.legturn_legl, e.legturn_footl, fwd, lift);
		else
			Anim_LiftLeg(s, e.legturn_uplegr, e.legturn_legr, e.legturn_footr, fwd, lift);
	}

	// The upper body turned forward again by the same amount, spread over the spine so it doesn't kink.
	// Each turn is around the model's up axis on top of its parent's, so they add up to exactly d and
	// the chest ends up where it was.
	if (d != 0)
	{
		if (e.legturn_spine1 && e.legturn_spine2)
		{
			Anim_TurnBone(s, e.legturn_spine0, '0 0 1', d * 0.4);
			Anim_TurnBone(s, e.legturn_spine1, '0 0 1', d * 0.3);
			Anim_TurnBone(s, e.legturn_spine2, '0 0 1', d * 0.3);
		}
		else
			Anim_TurnBone(s, e.legturn_spine0, '0 0 1', d);
	}
};

// -----------------------------------------------------------------------------
// Players: foot IK (feet on slopes and uneven ground)
// -----------------------------------------------------------------------------
//
// The clips are made for flat ground: both feet at the height of the entity's origin. On a slope the
// player's box rests on its uphill edge, so the downhill foot used to float in the air (and the uphill
// one could sink in). Now, standing or moving on the ground:
//
// - Under each ankle a line is traced down to find the real ground there.
// - The hips go down by as much as the lower foot needs (tremor_footik_maxdrop at most), so that leg can
//   reach its ground.
// - Each leg is bent with a two bone IK (Anim_LegIK) so its ankle sits as high above its own ground as
//   the clip has it above flat ground. Steps in the run keep their lift, just over the real ground.
//   Ground further down than the leg can reach: the leg reaches as far as it can.
// - A foot with no ground under it in range (over a ledge, in a wall) carries on the other foot's
//   ground: on a steep slope it keeps following the slope, at a ledge it stays level with the ledge.
// - Feet on the ground turn to lie along the slope (up to tremor_footik_tilt degrees). Feet up in a step
//   don't, so the run looks the same.
//
// Fades in over 0.15 s on the ground over movement clips and upper body actions, and out in the air
// and during whole-body clips (dodge, jump, climb, sit, death...). The hips' drop is smoothed so bumps
// under a foot don't jerk the whole body.
//
// Runs last on the skeleton, after Anim_TurnInPlace (a shuffling foot steps over the real ground),
// Skeleton_Animate and Anim_Lean. Attachments (weapons, armor, lantern) are placed after it.
//
// tremor_footik: 1 = on, 0 = off (feet as the clip has them, as before)
// tremor_footik_maxdrop: most the hips go down, as a fraction of the leg's length
// tremor_footik_maxup: most a foot goes up above the origin, as a fraction of the leg's length
// tremor_footik_tilt: most a foot turns to lie along the ground, degrees (0 = feet stay level)
// tremor_footik_dist: other players further than this get no foot IK (0 = no limit)

var float autocvar_tremor_footik = 1;
var float autocvar_tremor_footik_maxdrop = 0.5;
var float autocvar_tremor_footik_maxup = 0.3;
var float autocvar_tremor_footik_tilt = 35;
var float autocvar_tremor_footik_dist = 1500;
var float autocvar_tremor_footik_hz = 30; // FPS round 2: ground-trace rate (0 = every frame, old behaviour)

.float footik_model;  // modelindex the bones below were found for
.float footik_hips;   // mixamorig:Hips
.float footik_uplegl; // mixamorig:LeftUpLeg / LeftLeg / LeftFoot / LeftToeBase
.float footik_legl;
.float footik_footl;
.float footik_toel;
.float footik_uplegr; // mixamorig:RightUpLeg / RightLeg / RightFoot / RightToeBase
.float footik_legr;
.float footik_footr;
.float footik_toer;
.float footik_tagupl; // tag numbers (gettaginfo) of LeftUpLeg, LeftFoot and RightFoot
.float footik_tagl;
.float footik_tagr;
.float footik_w;      // 0..1, fades the IK in and out
.float footik_pelvis; // how far the hips are down, world units (<= 0), smoothed
// FPS round 2: held ground sample (tremor_footik_hz). The two ground tracelines re-run at
// that rate instead of every frame; between samples each foot's ground height is read off
// the sampled ground PLANE at the ankle's current XY, so walking up/down a slope stays
// exact and only terrain curvature inside one interval (~10 units of travel) is missed.
.float footik_next;   // time of the next ground sample (0 = sample now)
.float footik_gl;     // sampled ground found, left / right
.float footik_gr;
.vector footik_pl;    // ankle world XY the left sample was taken at (z unused)
.vector footik_pr;
.float footik_gzl;    // sampled ground height, absolute world z, left / right
.float footik_gzr;
.vector footik_nl;    // sampled ground normal, left / right
.vector footik_nr;
.vector footik_org;   // entity origin at the sample (teleport / big-move re-sample)

float anim_ik_ground;   // Anim_FootGround result: the ground's height above e.origin_z, world units
vector anim_ik_normal;  // and its normal (world)

// The height (above e.origin_z) at world point q of the ground plane through world point p, height g,
// normal n (n_z at least 0.3, see Anim_FootGround)
float(vector p, float g, vector n, vector q) Anim_PlaneHeight =
{
	return g - (n_x * (q_x - p_x) + n_y * (q_y - p_y)) / n_z;
};

// Move a bone (and everything below it) by d, a model space offset, without turning it
void(float s, float bone, vector d) Anim_MoveBone =
{
	float parent, l;
	vector org, f, r, u, px, py, pz, dl;

	if (!bone)
		return;

	org = skel_get_bonerel(s, bone); // position and orientation relative to the parent
	f = v_forward;
	r = v_right;
	u = v_up;

	dl = d;
	parent = skel_get_boneparent(s, bone);
	if (parent)
	{
		// The parent's axes in model space, with its scale (the Armature bone scales the whole rig)
		skel_get_boneabs(s, parent);
		px = v_forward;
		py = v_right;
		pz = v_up;

		// v_right is the parent's -Y axis (Quake convention); work out the sign instead of assuming it
		if (dotproduct(py, crossproduct(pz, px)) < 0)
			py = py * -1;

		// d in the parent's axes (they're at right angles to each other)
		dl = '0 0 0';
		l = dotproduct(px, px);
		if (l > 0)
			dl_x = dotproduct(px, d) / l;
		l = dotproduct(py, py);
		if (l > 0)
			dl_y = dotproduct(py, d) / l;
		l = dotproduct(pz, pz);
		if (l > 0)
			dl_z = dotproduct(pz, d) / l;
	}

	skel_set_bone(s, bone, org + dl, f, r, u);
};

// The ground under a world point p, looking from up units above e's origin to down units below it.
// TRUE and anim_ik_ground / anim_ik_normal set if there's ground to stand on in that range.
float(entity e, vector p, float up, float down) Anim_FootGround =
{
	vector a, b;

	a = p;
	a_z = e.origin_z + up;
	b = p;
	b_z = e.origin_z - down;

	traceline(a, b, MOVE_NORMAL, e);
	if (trace_startsolid || trace_allsolid || trace_fraction >= 1)
		return FALSE; // inside something (a wall at the foot), or nothing in range (a ledge)
	if (trace_plane_normal_z < 0.3)
		return FALSE; // a wall, not ground

	anim_ik_ground = trace_endpos_z - e.origin_z;
	anim_ik_normal = trace_plane_normal;
	return TRUE;
};

// One leg: reach the ankle to its ground (anklem = where the clip has it, before the hips moved;
// delta = its ground's height above the origin, model units) and lay the foot along the ground
// (n = its normal in model space, tilt = how far to turn it, degrees, already limited)
void(float s, float upleg, float leg, float foot, float toe, vector anklem, float delta, vector n, float tilt) Anim_FootPlace =
{
	vector fwd, k, x, y, z;
	float c, sn;

	if (!upleg || !leg || !foot)
		return;

	// The way the foot points (flat), for a perfectly straight leg's knee
	fwd = '1 0 0';
	if (toe)
	{
		fwd = skel_get_boneabs(s, toe) - anklem;
		fwd_z = 0;
		if (vlen(fwd) > 0)
			fwd = normalize(fwd);
		else
			fwd = '1 0 0';
	}

	Anim_LegIK(s, upleg, leg, foot, fwd, anklem + '0 0 1' * delta);

	// Lay the foot along the ground: turn it around up x n, which takes up onto n
	if (tilt <= 0)
		return;
	k = crossproduct('0 0 1', n);
	if (vlen(k) < 0.001)
		return; // flat
	k = normalize(k);

	Anim_BoneAbsAxes(s, foot);
	c = cos(tilt * (M_PI / 180));
	sn = sin(tilt * (M_PI / 180));
	x = Anim_Rotate(anim_ax0, k, c, sn);
	y = Anim_Rotate(anim_ax1, k, c, sn);
	z = Anim_Rotate(anim_ax2, k, c, sn);
	Anim_SetBoneAbsAxes(s, foot, x, y, z);
};

// How far a foot turns to lie along ground with normal n (model space): its slope, limited, times w
float(vector n, float w) Anim_FootTilt =
{
	float t;

	if (autocvar_tremor_footik_tilt <= 0 || w <= 0)
		return 0;
	n = normalize(n);
	t = acos(bound(-1, n_z, 1)) * (180 / M_PI);
	return min(t, autocvar_tremor_footik_tilt) * w;
};

// How much a foot counts as on the ground (0..1) from its ankle's height above the model's ground (z = 0):
// 1 up to 0.12 of the leg's length (standing, the clips have it at about 0.1), 0 from 0.27 up (in a step)
float(float anklez, float legm) Anim_FootPlanted =
{
	return bound(0, 1 - (anklez / legm - 0.12) / 0.15, 1);
};

// Call last on a player's skeleton: after Anim_PosePlayer, Anim_TurnInPlace, Skeleton_Animate and
// Anim_Lean, before the attachments are placed
void(entity e) Anim_FootIK =
{
	float s = e.skeletonindex;
	float want, ww, k, dm, legm, legw, up, down, reach, fl, fr, dl, dr, pelvis, tl, tr, pl, pr, h0, yaw, c, sn;
	vector hipm, kneem, anklm, ankrm, hipw, anklw, ankrw, nl, nr, nml, nmr;

	if (!s || !e.modelindex)
		return;

	// First time, or the model changed: find the bones
	if (e.footik_model != e.modelindex)
	{
		e.footik_model = e.modelindex;
		e.footik_hips = skel_find_bone(s, "mixamorig:Hips");
		e.footik_uplegl = skel_find_bone(s, "mixamorig:LeftUpLeg");
		e.footik_legl = skel_find_bone(s, "mixamorig:LeftLeg");
		e.footik_footl = skel_find_bone(s, "mixamorig:LeftFoot");
		e.footik_toel = skel_find_bone(s, "mixamorig:LeftToeBase");
		e.footik_uplegr = skel_find_bone(s, "mixamorig:RightUpLeg");
		e.footik_legr = skel_find_bone(s, "mixamorig:RightLeg");
		e.footik_footr = skel_find_bone(s, "mixamorig:RightFoot");
		e.footik_toer = skel_find_bone(s, "mixamorig:RightToeBase");
		e.footik_tagupl = gettagindex(e, "mixamorig:LeftUpLeg");
		e.footik_tagl = gettagindex(e, "mixamorig:LeftFoot");
		e.footik_tagr = gettagindex(e, "mixamorig:RightFoot");
		e.footik_w = 0;
		e.footik_pelvis = 0;
		e.footik_next = time + (e.entnum % 10) * 0.003; // stagger first samples across frames
		e.footik_gl = FALSE;
		e.footik_gr = FALSE;
	}

	if (!e.footik_hips || !e.footik_uplegl || !e.footik_legl || !e.footik_footl ||
		!e.footik_uplegr || !e.footik_legr || !e.footik_footr ||
		!e.footik_tagupl || !e.footik_tagl || !e.footik_tagr)
		return; // not a Mixamo rig

	// On the ground over a movement clip or an upper body action, near enough to see
	want = FALSE;
	if (autocvar_tremor_footik > 0 && (e.flags & FL_ONGROUND) && (Anim_ClipClass(e) & (ACLS_LOCO | ACLS_UPPER)))
		want = TRUE;
	if (want && e.entnum != player_localentnum)
	{
		if (e.net_fade <= 0)
			want = FALSE; // not drawn
		else if (autocvar_tremor_footik_dist > 0 && vlen(e.origin - vPlayerOrigin) > autocvar_tremor_footik_dist)
			want = FALSE;
	}

	if (want)
		e.footik_w = min(1, e.footik_w + frametime / 0.15);
	else
		e.footik_w = max(0, e.footik_w - frametime / 0.15);

	if (e.footik_w <= 0)
	{
		e.footik_pelvis = 0;
		e.footik_next = 0; // re-entry samples the ground at once, never a stale plane
		return;
	}
	ww = Anim_Ease(e.footik_w);

	// The legs as the clip (and the shuffle) has them, model space
	hipm = skel_get_boneabs(s, e.footik_uplegl);
	kneem = skel_get_boneabs(s, e.footik_legl);
	anklm = skel_get_boneabs(s, e.footik_footl);
	ankrm = skel_get_boneabs(s, e.footik_footr);
	legm = vlen(kneem - hipm) + vlen(anklm - kneem);
	dm = vlen(anklm - hipm);
	if (legm <= 0 || dm <= 0.05 * legm)
		return;

	// The same in the world, and world units per model unit
	hipw = gettaginfo(e, e.footik_tagupl);
	anklw = gettaginfo(e, e.footik_tagl);
	ankrw = gettaginfo(e, e.footik_tagr);
	k = vlen(anklw - hipw) / dm;
	if (k <= 0)
		return;
	legw = legm * k;

	up = max(0, autocvar_tremor_footik_maxup) * legw;
	down = max(0, autocvar_tremor_footik_maxdrop) * legw;
	reach = down + 0.5 * legw; // the hips' drop and then some: the leg straightens toward ground lower than that

	// The ground under each ankle, relative to the origin (where the clips have the ground).
	// FPS round 2: sampled at tremor_footik_hz (default 30/s; 0 = every frame as before),
	// held as a ground plane between samples (see the footik_* fields). A big move since
	// the sample (teleport, knockback, falling) re-samples at once whatever the rate.
	float sample_now = TRUE;
	if (autocvar_tremor_footik_hz > 0 && e.footik_next > 0 && time < e.footik_next)
	{
		vector moved = e.origin - e.footik_org;
		if (fabs(moved_z) <= 64 && moved_x * moved_x + moved_y * moved_y <= 48 * 48)
			sample_now = FALSE;
	}
	if (sample_now)
	{
		if (autocvar_tremor_footik_hz > 0)
			e.footik_next = time + 1 / autocvar_tremor_footik_hz;
		e.footik_org = e.origin;
		e.footik_pl = anklw;
		e.footik_pr = ankrw;
		e.footik_gl = Anim_FootGround(e, anklw, up, reach);
		if (e.footik_gl)
		{
			e.footik_gzl = e.origin_z + anim_ik_ground;
			e.footik_nl = anim_ik_normal;
		}
		e.footik_gr = Anim_FootGround(e, ankrw, up, reach);
		if (e.footik_gr)
		{
			e.footik_gzr = e.origin_z + anim_ik_ground;
			e.footik_nr = anim_ik_normal;
		}
	}
	dl = 0;
	nl = '0 0 1';
	fl = e.footik_gl;
	if (fl)
	{
		nl = e.footik_nl; // nl_z >= 0.3, Anim_FootGround rejects steeper
		dl = e.footik_gzl - (nl_x * (anklw_x - e.footik_pl_x) + nl_y * (anklw_y - e.footik_pl_y)) / nl_z - e.origin_z;
	}
	dr = 0;
	nr = '0 0 1';
	fr = e.footik_gr;
	if (fr)
	{
		nr = e.footik_nr;
		dr = e.footik_gzr - (nr_x * (ankrw_x - e.footik_pr_x) + nr_y * (ankrw_y - e.footik_pr_y)) / nr_z - e.origin_z;
	}

	// A foot with nothing in range (over a ledge, or in a wall) carries on the other foot's ground plane.
	// Neither found anything: both stay as the clip has them.
	if (fl && !fr)
	{
		dr = bound(-reach, Anim_PlaneHeight(anklw, dl, nl, ankrw), up);
		nr = nl;
	}
	else if (fr && !fl)
	{
		dl = bound(-reach, Anim_PlaneHeight(ankrw, dr, nr, anklw), up);
		nl = nr;
	}

	// Normals into model space: the model is drawn turned by its yaw only (Player_PreDraw clears the pitch)
	yaw = e.angles_y * (M_PI / 180);
	c = cos(yaw);
	sn = sin(yaw);
	nml = [nl_x * c + nl_y * sn, nl_y * c - nl_x * sn, nl_z];
	nmr = [nr_x * c + nr_y * sn, nr_y * c - nr_x * sn, nr_z];

	// Feet on the ground lie along it; feet up in a step stay as the clip has them
	pl = Anim_FootPlanted(anklm_z, legm);
	pr = Anim_FootPlanted(ankrm_z, legm);
	tl = Anim_FootTilt(nml, pl * ww);
	tr = Anim_FootTilt(nmr, pr * ww);

	// A foot turned along a slope needs its ankle a little higher for its sole to sit on the ground
	// (ankle h above the sole: h / cos(tilt) straight above the ground). h: about 0.11 of the leg's length.
	h0 = 0.11 * legw;
	dl += h0 * (1 / cos(tl * (M_PI / 180)) - 1);
	dr += h0 * (1 / cos(tr * (M_PI / 180)) - 1);

	dl = min(dl, up);
	dr = min(dr, up);

	// The hips go down as far as the lower foot needs (never up), smoothed
	pelvis = bound(-down, min(0, min(dl, dr)), 0);
	e.footik_pelvis += (pelvis - e.footik_pelvis) * min(1, frametime * 10);

	Anim_MoveBone(s, e.footik_hips, '0 0 1' * (e.footik_pelvis * ww / k));

	// Each ankle as far above its own ground as the clip has it above flat ground
	Anim_FootPlace(s, e.footik_uplegl, e.footik_legl, e.footik_footl, e.footik_toel, anklm, dl * ww / k, nml, tl);
	Anim_FootPlace(s, e.footik_uplegr, e.footik_legr, e.footik_footr, e.footik_toer, ankrm, dr * ww / k, nmr, tr);
};

// -----------------------------------------------------------------------------
// Players: both hands on a two-handed weapon (mauls, 2026-12-27)
// -----------------------------------------------------------------------------
//
// The clips are made for one hand. So:
// - Standing, walking and jumping, both arms hold the maul in front of the chest: head by the right shoulder, the left hand at the end of the
//   haft. Blocking, the haft is held up across the body.
// - In a blow the right arm follows the clip. The left hand stays on the haft while the arm gets there without going through the chest, else
//   it lets go and takes hold again after.
// The arms are bent with Anim_LegIK (works for arms too). Call after the pose is built and before attachments are placed.

#define TWOHAND_GRIP -6.6      // the left hand on the haft, from the right one (+ = towards the head)
#define TWOHAND_PALM_Y 4.0     // middle of the closed hand from the wrist, along the fingers ...
#define TWOHAND_PALM_Z 0.87    // ... and out of the palm. Every weapon's grip runs through this point (dev/tools/tiers/make_weapons.py)
#define TWOHAND_CLEAR 5        // the arm passes at least this far in front of the middle of the chest
.float twohand_model;
.float twohand_larm;
.float twohand_lfore;
.float twohand_lhand;
.float twohand_rarm;
.float twohand_rfore;
.float twohand_rhand;
.float twohand_chest;
.float twohand_time;
.float twohand_carry;          // 0 .. 1, right arm: the clip's .. held in front
.float twohand_hold;           // 0 .. 1, left hand on the haft
.float twohand_block;          // 0 .. 1, haft across the body

// One hand closed round a haft: grip a point on it, x the hand's forward axis (towards the thumb for a right hand, away from it for a left
// one), pole the way the elbow points, w 0 .. 1 how much of it
void(float s, float arm, float fore, float hand, vector grip, vector x, vector pole, float w) TwoHands_Place =
{
	float i, ang;
	vector x0, y0, y, z, wrist, a, d, u, p;

	Anim_BoneAbsAxes(s, hand); // as the clip has it
	x0 = anim_ax0;
	y0 = anim_ax1;
	wrist = skel_get_boneabs(s, hand);
	if (w < 1)
	{
		x = x0 + (x - x0) * w;
		if (vlen(x) < 0.1)
			return;
		x = normalize(x);
	}

	for (i = 0; i < 2; i++) // the second time from where the elbow ended up
	{
		y = grip - skel_get_boneabs(s, fore); // the fingers in line with the forearm
		y = normalize(y - x * dotproduct(x, y));
		if (w < 1)
			y = y0 + (y - y0) * w;
		y -= x * dotproduct(x, y);
		if (vlen(y) < 0.1)
			return;
		y = normalize(y);
		z = crossproduct(x, y);
		Anim_SetBoneAbsAxes(s, hand, x, y, z);
		p = grip - y * TWOHAND_PALM_Y - z * TWOHAND_PALM_Z;
		Anim_LegIK(s, arm, fore, hand, '0 0 -1', wrist + (p - wrist) * w);

		// Swing the elbow round the line from the shoulder to the wrist, to where an elbow goes
		a = skel_get_boneabs(s, arm);
		d = normalize(skel_get_boneabs(s, hand) - a);
		u = skel_get_boneabs(s, fore) - a;
		u -= d * dotproduct(d, u);
		p = pole - d * dotproduct(d, pole);
		if (vlen(u) > 0.2 && vlen(p) > 0.1)
		{
			ang = atan2(dotproduct(crossproduct(u, p), d), dotproduct(u, p));
			Anim_TurnBone(s, arm, d, ang * (180 / M_PI) * w);
			Anim_SetBoneAbsAxes(s, hand, x, y, z);
		}
	}
};

float(entity e, float s) TwoHands_Bones =
{
	if (e.twohand_model != e.modelindex)
	{
		e.twohand_model = e.modelindex;
		e.twohand_larm = skel_find_bone(s, "mixamorig:LeftArm");
		e.twohand_lfore = skel_find_bone(s, "mixamorig:LeftForeArm");
		e.twohand_lhand = skel_find_bone(s, "mixamorig:LeftHand");
		e.twohand_rarm = skel_find_bone(s, "mixamorig:RightArm");
		e.twohand_rfore = skel_find_bone(s, "mixamorig:RightForeArm");
		e.twohand_rhand = skel_find_bone(s, "mixamorig:RightHand");
		e.twohand_chest = skel_find_bone(s, "mixamorig:Spine2");
	}
	return e.twohand_larm && e.twohand_lfore && e.twohand_lhand && e.twohand_rarm && e.twohand_rfore && e.twohand_rhand && e.twohand_chest;
};

// The right arm: carry and block 0 .. 1
void(entity e, float s, float carry, float block) TwoHands_Right =
{
	vector org, f, l, u, axis, grip;

	org = skel_get_boneabs(s, e.twohand_chest);
	Anim_BoneAbsAxes(s, e.twohand_chest); // a spine bone's own axes: left, up, forward
	f = anim_ax2;
	l = anim_ax0;
	u = anim_ax1;
	axis = f * (0.25 - 0.10 * block) - l * (0.55 + 0.35 * block) + u * (0.80 - 0.42 * block);
	grip = org + f * (9.5 + 2.5 * block) - l * (3 + 3 * block) - u * (3 - 5 * block);
	TwoHands_Place(s, e.twohand_rarm, e.twohand_rfore, e.twohand_rhand, grip, normalize(axis), l * -1 - u - f * 0.4, carry);
};

// The left one, after the right. Returns FALSE where it can't get to the haft (nothing is done then if hold is 0)
float twohand_ok;
void(entity e, float s, float hold) TwoHands_Left =
{
	vector org, f, l, u, axis, grip, shoulder, elbow, d;
	float reach, side, ahead, out;

	Anim_BoneAbsAxes(s, e.twohand_rhand);
	axis = anim_ax0;
	grip = anim_ax1 * TWOHAND_PALM_Y + anim_ax2 * TWOHAND_PALM_Z + axis * TWOHAND_GRIP;
	grip += skel_get_boneabs(s, e.twohand_rhand);

	org = skel_get_boneabs(s, e.twohand_chest);
	Anim_BoneAbsAxes(s, e.twohand_chest); // a spine bone's own axes: left, up, forward
	f = anim_ax2;
	l = anim_ax0;
	u = anim_ax1;
	shoulder = skel_get_boneabs(s, e.twohand_larm);
	elbow = skel_get_boneabs(s, e.twohand_lfore);
	reach = vlen(elbow - shoulder) + vlen(skel_get_boneabs(s, e.twohand_lhand) - elbow) + TWOHAND_PALM_Y;

	d = grip - org;
	ahead = dotproduct(d, f);
	side = dotproduct(d, l);
	out = dotproduct(shoulder - org, l);
	if (side < 0) // on the other side: how far in front the arm is where it crosses the middle
		ahead = ahead * out / (out - side);
	twohand_ok = (vlen(grip - shoulder) < reach * 0.98 && ahead > TWOHAND_CLEAR);
	if (hold > 0)
		TwoHands_Place(s, e.twohand_larm, e.twohand_lfore, e.twohand_lhand, grip, axis * -1, l - u - f * 0.4, hold);
};

// 0 .. 1 towards want at its own pace, dt seconds
float(float now, float want, float dt) TwoHands_Fade =
{
	if (dt > 0.5)
		return want; // just came into sight
	if (now < want)
		return min(want, now + dt * 7);
	return max(want, now - dt * 7);
};

void(entity e) Anim_TwoHands =
{
	float s = e.skeletonindex;
	float cls, dt, free;
	string n;

	if (!s || !Is_Maul(e.main_hand) || e.bonfire || e.climbing || e.anistate == ANISTATE_DEATH || e.health <= 0)
	{
		e.twohand_carry = 0;
		e.twohand_hold = 0;
		return;
	}
	if (!TwoHands_Bones(e, s))
		return;

	cls = Anim_ClipClass(e);
	n = frametoname(e.modelindex, e.frame);
	free = FALSE; // TRUE: the arms have nothing else to do
	if (cls & ACLS_LOCO)
		free = TRUE;
	if (n == "Jump" || n == "Block")
		free = TRUE;
	dt = cltime - e.twohand_time;
	e.twohand_time = cltime;
	e.twohand_carry = TwoHands_Fade(e.twohand_carry, free, dt);
	e.twohand_block = TwoHands_Fade(e.twohand_block, substring(n, 0, 5) == "Block", dt);

	if (e.twohand_carry > 0)
		TwoHands_Right(e, s, e.twohand_carry * e.twohand_carry * (3 - 2 * e.twohand_carry), e.twohand_block);
	TwoHands_Left(e, s, e.twohand_hold * e.twohand_hold * (3 - 2 * e.twohand_hold));
	// next frame's: on the haft while it can be reached, in a clip that leaves the left arm to us
	if (!free && n != "Smash" && n != "Slash")
		twohand_ok = FALSE;
	e.twohand_hold = TwoHands_Fade(e.twohand_hold, twohand_ok, dt);
};

// The paper doll and the character screens: standing still, both hands on it
void(entity e) Anim_TwoHandsDoll =
{
	if (!e.skeletonindex || !TwoHands_Bones(e, e.skeletonindex))
		return;
	TwoHands_Right(e, e.skeletonindex, 1, 0);
	TwoHands_Left(e, e.skeletonindex, 1);
};

// -----------------------------------------------------------------------------
// Players: head tracking
// -----------------------------------------------------------------------------
//
// A player's head and neck turn toward the nearest visible nearby target in
// front of the body: another player, a monster (enemy), an NPC or an ally.
// Client side only: the target search and the bone turn happen after the rest
// of the pose (Anim_Lean, Anim_FootIK) is built, before attachments are placed,
// so hats, helmets, hoods and eyes all follow the turned head.
//
// The turn is split between mixamorig:Neck and mixamorig:Head, clamped to
// tremor_headtrack_yaw degrees either side and tremor_headtrack_pitch degrees up or
// down, and smoothed so changing targets or losing sight eases the head back.
//
// The limit that keeps it natural is the neck's own: head against CHEST, never more than tremor_headtrack_neck degrees.
// Until 2026-12-27 only the angle added to the clip was limited. Most stances already turn the chest 35 to 60 degrees away
// from the head (sword and shield side on), so 75 more made 110 to 150: the head sat nearly backwards. A clip that turns the
// head further by itself is left alone, tracking just never adds to it.
// Bent far over or rolling (swimming, crouch walk, dodge) there is no sensible "left and right", so tracking fades out.
//
// tremor_headtrack: 1 = on, 0 = off
// tremor_headtrack_dist: targets further than this are ignored (0 = no limit)
// tremor_headtrack_yaw: how far to the side of the body a target may be, degrees
// tremor_headtrack_neck: most the head turns either way from the chest, degrees
// tremor_headtrack_pitch: most the head looks up or down, degrees
// tremor_headtrack_speed: how quickly the head follows a target (per second)

var float autocvar_tremor_headtrack = 1;
var float autocvar_tremor_headtrack_dist = 400;
var float autocvar_tremor_headtrack_yaw = 75;
var float autocvar_tremor_headtrack_neck = 55;
var float autocvar_tremor_headtrack_pitch = 24;
var float autocvar_tremor_headtrack_speed = 10;

#define HEADTRACK_GIVEUP 45     // a target this much further round than the neck goes is not looked at (fades over that range)
#define HEADTRACK_LEVEL_MIN 0.3 // head and chest direction, length of the level part: no tracking below this (72 degrees up or down) ...
#define HEADTRACK_LEVEL_MAX 0.6 // ... all of it from here (53 degrees)

.float headtrack_model; // modelindex the bones/tag below were found for
.float headtrack_neck;  // mixamorig:Neck
.float headtrack_head;  // mixamorig:Head
.float headtrack_chest; // mixamorig:Spine2
.float headtrack_tag;   // tag number (gettaginfo) of mixamorig:Head
.float headtrack_yaw;   // current yaw offset, degrees (+ = left)
.float headtrack_pitch; // current pitch offset, degrees (+ = up)
.float headtrack_w;     // how much of it counts, 0 .. 1
.entity headtrack_seen; // who, and until when they are interesting
.float headtrack_bored;
.float headtrack_nextscan; // next candidate re-scan (staggered, ~0.15s)
.entity headtrack_target;  // cached target between scans

// Head tracking candidate search state (only used during one Anim_HeadTrack call)
entity ht_self;
entity ht_best;
vector ht_headw;
float ht_cos;
float ht_sin;
float ht_maxdist;
float ht_maxyaw;
float ht_bestdist;

float(entity t) HeadTrack_TargetOK =
{
	if (!t)
		return FALSE;
	if (t == ht_self)
		return FALSE;

	if (t.classname == "npc")
		return TRUE;

	if (t.classname == "ally")
	{
		if (t.anistate == ANISTATE_DEATH)
			return FALSE;
		return TRUE;
	}

	if (t.classname == "player" || t.classname == "monster")
	{
		if (t.health <= 0)
			return FALSE;
		if (t.anistate == ANISTATE_DEATH)
			return FALSE;
		return TRUE;
	}

	return FALSE;
};

// The eyes of t. .view_ofs isn't sent: it was 0 for players and monsters, and everybody looked at everybody's feet (2026-12-29)
vector(entity t) HeadTrack_Eye =
{
	float h = t.view_ofs_z;
	if (h < 10)
		h = max(t.maxs_z, 24) * 0.88;
	if (t.crouch)
		h *= 0.6;
	return t.origin + [0, 0, h + Rider_Lift(t)];
};

void(entity t) HeadTrack_Consider =
{
	vector eye, d;
	float dist, yaw;

	if (!HeadTrack_TargetOK(t))
		return;

	eye = HeadTrack_Eye(t);
	d = eye - ht_headw;
	// Distance cull (default 400) before any traceline: cheap axis
	// reject first, then exact range, only then LOS below.
	if (ht_maxdist > 0)
	{
		if (fabs(d_x) > ht_maxdist || fabs(d_y) > ht_maxdist || fabs(d_z) > ht_maxdist)
			return;
	}
	dist = vlen(d);
	if (ht_maxdist > 0)
	{
		if (dist > ht_maxdist)
			return;
	}
	if (t == ht_self.headtrack_target)
		dist = dist * 0.6; // the one it looks at already keeps it: two at the same distance made the head flick to and fro
	if (dist <= 10 || dist >= ht_bestdist)
		return;

	// How far to the side of the body the target is (+ = left), in the model's own axes
	yaw = atan2(d_y * ht_cos - d_x * ht_sin, d_x * ht_cos + d_y * ht_sin) * (180 / M_PI);
	if (fabs(yaw) > ht_maxyaw)
		return;

	// Line of sight: MOVE_NOMONSTERS hits BSP only, so a shop counter or window
	// frame in front of a shopkeeper (Keldran etc.) used to reject them outright.
	// A blocker right in front of the target is the counter they stand behind,
	// not a wall between us: only reject when the hit is well short of them.
	traceline(ht_headw, eye, TRUE, ht_self);
	if (trace_fraction < 1)
	{
		if (vlen(eye - trace_endpos) > 72)
			return;
	}

	ht_best = t;
	ht_bestdist = dist;
};

// Call last on a player's skeleton, after Anim_FootIK and before attachments are placed.
void(entity e) Anim_HeadTrack =
{
	float s = e.skeletonindex;
	float rad, c, sn, baseyaw, basepitch, tyaw, tpitch, dyaw, dpitch, maxyaw, maxpitch, rate, yaw, pitch;
	float maxneck, chestyaw, baserel, trel, level, want;
	vector f, f1, d, dm, pyaxis;

	if (!s || !e.modelindex)
		return;

	if (e.health <= 0 || e.anistate == ANISTATE_DEATH)
	{
		e.headtrack_yaw = 0;
		e.headtrack_pitch = 0;
		e.headtrack_target = world;
		return;
	}

	if (e.headtrack_model != e.modelindex)
	{
		e.headtrack_model = e.modelindex;
		e.headtrack_neck = skel_find_bone(s, "mixamorig:Neck");
		e.headtrack_head = skel_find_bone(s, "mixamorig:Head");
		e.headtrack_chest = skel_find_bone(s, "mixamorig:Spine2");
		e.headtrack_tag = gettagindex(e, "mixamorig:Head");
		e.headtrack_yaw = 0;
		e.headtrack_pitch = 0;
		e.headtrack_target = world;
		e.headtrack_nextscan = time + (e.entnum % 10) * 0.015; // stagger first scans too
	}

	if (!e.headtrack_head || !e.headtrack_neck || !e.headtrack_chest || !e.headtrack_tag)
		return; // not a Mixamo rig

	if (autocvar_tremor_headtrack <= 0)
	{
		e.headtrack_yaw = 0;
		e.headtrack_pitch = 0;
		return;
	}

	maxyaw = autocvar_tremor_headtrack_yaw;
	maxpitch = autocvar_tremor_headtrack_pitch;
	if (maxyaw <= 0 || maxpitch <= 0)
	{
		e.headtrack_yaw = 0;
		e.headtrack_pitch = 0;
		return;
	}

	// The animated head's forward direction (local +Z of the Mixamo head bone is the face)
	skel_get_boneabs(s, e.headtrack_head);
	f = v_up;
	if (vlen(f) <= 0.0001)
		return;
	f = normalize(f);

	baseyaw = atan2(f_y, f_x) * (180 / M_PI);
	basepitch = atan2(f_z, sqrt(f_x * f_x + f_y * f_y)) * (180 / M_PI);
	level = sqrt(f_x * f_x + f_y * f_y);

	// Where the chest points (its bone has the same axes), and how far the clip itself turns the head from it
	skel_get_boneabs(s, e.headtrack_chest);
	if (vlen(v_up) <= 0.0001)
		return;
	d = normalize(v_up);
	chestyaw = atan2(d_y, d_x) * (180 / M_PI);
	baserel = Anim_Wrap180(baseyaw - chestyaw);
	level = min(level, sqrt(d_x * d_x + d_y * d_y));
	level = bound(0, (level - HEADTRACK_LEVEL_MIN) / (HEADTRACK_LEVEL_MAX - HEADTRACK_LEVEL_MIN), 1);
	maxneck = max(autocvar_tremor_headtrack_neck, 0);

	// Find the nearest visible target in front of the body. The full
	// candidate scan (find loops + a traceline per in-cone candidate)
	// only re-runs every ~0.15s per player, staggered by entnum so a
	// crowd doesn't all scan on the same frame; between scans the
	// cached target is re-aimed at cheaply below and dropped if it
	// dies / leaves range. Head smoothing hides the scan rate.
	ht_self = e;
	ht_headw = gettaginfo(e, e.headtrack_tag);
	ht_cos = cos(e.angles_y * (M_PI / 180));
	ht_sin = sin(e.angles_y * (M_PI / 180));
	ht_maxdist = autocvar_tremor_headtrack_dist;
	ht_maxyaw = maxyaw + 15; // a little over the head's limit, then clamped below
	ht_best = world;
	ht_bestdist = 999999;

	if (time >= e.headtrack_nextscan)
	{
		e.headtrack_nextscan = time + 0.15 + (e.entnum % 10) * 0.007;
		for (entity b = world; (b = find(b, classname, "player"));)
			HeadTrack_Consider(b);
		for (entity b = world; (b = find(b, classname, "monster"));)
			HeadTrack_Consider(b);
		for (entity b = world; (b = find(b, classname, "npc"));)
			HeadTrack_Consider(b);
		for (entity b = world; (b = find(b, classname, "ally"));)
			HeadTrack_Consider(b);
		e.headtrack_target = ht_best;
	}
	else if (e.headtrack_target && !wasfreed(e.headtrack_target))
	{
		// Cached target: keep it only while still a valid, in-range
		// target in front of the body (no traceline until next scan).
		if (HeadTrack_TargetOK(e.headtrack_target))
		{
			vector cd = HeadTrack_Eye(e.headtrack_target) - ht_headw;
			float cdist = vlen(cd);
			float cyaw = atan2(cd_y * ht_cos - cd_x * ht_sin, cd_x * ht_cos + cd_y * ht_sin) * (180 / M_PI);
			if (cdist > 16 && fabs(cyaw) <= ht_maxyaw)
			{
				if (ht_maxdist <= 0 || cdist <= ht_maxdist)
					ht_best = e.headtrack_target;
			}
		}
		if (!ht_best)
			e.headtrack_target = world;
	}

	// Your own locked target is what you look at. Friends and shopkeepers get a look of a few seconds, then the eyes wander off for a while
	if (e.entnum == player_localentnum && lock_on_active && lock_on_target)
		ht_best = lock_on_target;
	if (ht_best != e.headtrack_seen)
	{
		e.headtrack_seen = ht_best;
		e.headtrack_bored = time + 4 + random() * 4;
	}
	if (ht_best && ht_best.classname != "monster" && ht_best != lock_on_target)
	{
		if (time > e.headtrack_bored + 6)
			e.headtrack_bored = time + 3 + random() * 4;
		if (time > e.headtrack_bored)
			ht_best = world;
	}

	// 2026-12-29: the wanted direction and how much of it counts are eased separately. It used to ease the turn that was added to the clip: the
	// clip's own head movement came through late, and the head wobbled and swam after every step and swing
	want = 0;
	if (ht_best)
	{
		d = HeadTrack_Eye(ht_best) - ht_headw;
		dm_x = d_x * ht_cos + d_y * ht_sin;
		dm_y = d_y * ht_cos - d_x * ht_sin;
		dm_z = d_z;
		tyaw = bound(-maxyaw, atan2(dm_y, dm_x) * (180 / M_PI), maxyaw);
		tpitch = bound(-maxpitch, atan2(dm_z, sqrt(dm_x * dm_x + dm_y * dm_y)) * (180 / M_PI), maxpitch);
		trel = Anim_Wrap180(tyaw - chestyaw);
		want = bound(0, 1 - (fabs(trel) - maxneck) / HEADTRACK_GIVEUP, 1) * bound(0, (vlen(d) - 20) / 30, 1); // nose to nose: straight ahead
		if (e.headtrack_w < 0.02)
		{	// starting: from where the head is, not from the last target's side
			e.headtrack_yaw = tyaw;
			e.headtrack_pitch = tpitch;
		}
		else
		{	// a new target is found with a turn of the head, not a flick
			rate = bound(0, frametime * autocvar_tremor_headtrack_speed * 0.6, 1);
			e.headtrack_yaw += bound(-220 * frametime, (tyaw - e.headtrack_yaw) * rate, 220 * frametime);
			e.headtrack_pitch += bound(-140 * frametime, (tpitch - e.headtrack_pitch) * rate, 140 * frametime);
		}
	}
	if (Is_Emote(e.anistate))
		want = 0; // the clip has its own idea of where to look
	else if (Anim_IsFidget(e))
		want = 0;
	else if (Anim_ClipClass(e) & ACLS_UPPER)
		want *= 0.6; // mid swing

	e.headtrack_w += bound(-2.5 * frametime, want - e.headtrack_w, 2.5 * frametime);
	if (e.headtrack_w < 0.005)
	{
		e.headtrack_w = max(0, e.headtrack_w);
		return;
	}
	level *= Anim_Ease(e.headtrack_w);

	// Seen from the chest, no further round than the neck goes; not wrapped: the head always takes the way past the front of the chest
	yaw = (bound(-maxneck, Anim_Wrap180(e.headtrack_yaw - chestyaw), maxneck) - baserel) * level;
	pitch = (e.headtrack_pitch - basepitch) * level;
	rad = yaw * (M_PI / 180);
	c = cos(rad);
	sn = sin(rad);
	f1 = Anim_Rotate(f, '0 0 1', c, sn);

	pyaxis = crossproduct('0 0 1', f1);
	if (vlen(pyaxis) > 0.0001)
		pyaxis = normalize(pyaxis);
	else
		pyaxis = '0 1 0';

	Anim_TurnBone(s, e.headtrack_neck, '0 0 1', yaw * 0.4);
	Anim_TurnBone(s, e.headtrack_head, '0 0 1', yaw * 0.6);
	Anim_TurnBone(s, e.headtrack_neck, pyaxis, -pitch * 0.4);
	Anim_TurnBone(s, e.headtrack_head, pyaxis, -pitch * 0.6);
};

// ----------------------------------------------------------------------------
// Swimming, second half: point the body along the way it swims (up, down). The clips are picked in Anim_SwimUpdate.
// ----------------------------------------------------------------------------
void(entity e) Anim_SwimTilt =
{
	if (!e.skeletonindex || !e.modelindex)
		return;

	float want = 0;
	if (e.swim_on && e.swim_moving)
		want = bound(-55, -e.swim_vz / max(e.swim_speed, 40) * 45, 55); // + = head down
	e.swim_tilt += (want - e.swim_tilt) * bound(0, frametime * 4, 1);
	if (!e.swim_on)
		if (fabs(e.swim_tilt) < 1)
			e.swim_tilt = 0;
	if (!e.swim_tilt)
		return;

	if (e.swim_model != e.modelindex)
	{
		e.swim_model = e.modelindex;
		e.swim_hips = skel_find_bone(e.skeletonindex, "mixamorig:Hips");
	}
	Anim_TurnBone(e.skeletonindex, e.swim_hips, '0 1 0', e.swim_tilt);
};
