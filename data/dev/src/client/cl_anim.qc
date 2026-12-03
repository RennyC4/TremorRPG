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

var float autocvar_cl_animblend = 1; // "var" so it stays a cvar, not a constant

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

// Call every frame after the entity's animation code has set .frame / .frame1time, before anything
// reads bone positions (gettaginfo). Creates the skeleton object when needed.
void(entity e) Anim_Pose =
{
	float len, keep, total, outw, curframe, curtime;

	if (!e.modelindex)
		return;

	// First time, or the model changed: frame numbers and bones belong to the model, start over
	if (e.ablend_model != e.modelindex)
	{
		if (e.skeletonindex)
			skel_delete(e.skeletonindex);
		e.skeletonindex = skel_create(e.modelindex); // 0 if the model has no bones
		e.ablend_model = e.modelindex;
		Anim_Reset(e);
	}
	// A new clip, or the same clip jumped back (restarted). Small backwards steps happen when a clip
	// holds its last frame with a varying frametime; treating those as restarts would blend between two
	// near-identical poses, so they're harmless either way.
	else if (e.frame != e.ablend_frame || e.frame1time < e.ablend_time - 0.1)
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

	// Total on-screen weight of the outgoing poses
	outw = 0;
	if (e.ablend_count > 0)
		outw = 1 - Anim_Ease(e.ablend_fade);

	// The current clip goes in the main slot only, the blending below does the rest
	e.frame2 = e.frame;
	e.frame2time = e.frame1time;
	e.lerpfrac = 0;

	if (e.skeletonindex)
	{
		if (outw <= 0)
		{
			skel_build(e.skeletonindex, e, e.modelindex, 0, 0, 0, 1);
			return;
		}

		// current clip first (this replaces the skeleton), then add each outgoing pose by its weight
		skel_build(e.skeletonindex, e, e.modelindex, 0, 0, 0, 1 - outw);

		curframe = e.frame;
		curtime = e.frame1time;

		e.frame = e.ablend_frame0;
		e.frame1time = e.ablend_time0;
		skel_build(e.skeletonindex, e, e.modelindex, 1, 0, 0, e.ablend_weight0 * outw);

		if (e.ablend_count >= 2)
		{
			e.frame = e.ablend_frame1;
			e.frame1time = e.ablend_time1;
			skel_build(e.skeletonindex, e, e.modelindex, 1, 0, 0, e.ablend_weight1 * outw);
		}

		if (e.ablend_count >= 3)
		{
			e.frame = e.ablend_frame2;
			e.frame1time = e.ablend_time2;
			skel_build(e.skeletonindex, e, e.modelindex, 1, 0, 0, e.ablend_weight2 * outw);
		}

		e.frame = curframe;
		e.frame1time = curtime;
	}
	else if (outw > 0)
	{
		// No bones: the engine only blends two frames, so give the heaviest outgoing pose all the outgoing weight
		e.frame2 = e.ablend_frame0;
		e.frame2time = e.ablend_time0;
		float best = e.ablend_weight0;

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
	}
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
