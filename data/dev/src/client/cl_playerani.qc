// -----------------
// Player animations
// -----------------

.float ani_death;
// .attack_triggered (one attack event per animation) is declared in cl_defs.qc: the
// counter prediction in cl_player.qc, compiled before this file, also writes it
.float air_walk_timer; // counts down after leaving the ground
.float ground_grace_timer;
.float blockwalk_back; // last frame's backwards-or-not for BlockWalk (Anim_WalkingBack keeps a dead zone)

//
// Special animations sent from SSQC
//

// Transient clips (dodge / step dodge / step counter) are the ones the server bumps anim_seq
// for. anistate is a current-value delta over unreliable 20Hz updates, so a clip can be
// superseded before it is ever seen (dodge, then IMPACT / BLOCK / PARRY / cast / drink / sit
// / slash in the next delivered update), or two bumps can coalesce into one update (step
// dodge into its counter 0.5s later, repeated steps). Neither may silently eat the clip:
// Anim_CaptureTriggers queues every unseen trigger, and the queue late-plays in order once
// anistate is back at NONE (Player_Animate). Death and bonfire sitting consume the queue.

float(float a) Anim_IsTransient =
{
	return (a == ANISTATE_DODGE || a == ANISTATE_STEPDODGE || a == ANISTATE_STEPCOUNTER);
};

// Queue a transient clip behind any already waiting (three slots; past that the oldest drops)
void(float trig) Anim_QueueTrigger =
{
	if (!Anim_IsTransient(trig))
		return;
	if (!self.pending_anim1)
		self.pending_anim1 = trig;
	else if (!self.pending_anim2)
		self.pending_anim2 = trig;
	else if (!self.pending_anim3)
		self.pending_anim3 = trig;
	else
	{
		self.pending_anim1 = self.pending_anim2;
		self.pending_anim2 = self.pending_anim3;
		self.pending_anim3 = trig;
	}
};

// Queue a transient clip ahead of any already waiting (a late play interrupted by a live
// state or a local prediction resumes before clips queued after it started)
void(float trig) Anim_QueueTriggerFront =
{
	if (!Anim_IsTransient(trig))
		return;
	self.pending_anim3 = self.pending_anim2;
	self.pending_anim2 = self.pending_anim1;
	self.pending_anim1 = trig;
};

void() Anim_ClearTriggers =
{
	self.pending_anim1 = 0;
	self.pending_anim2 = 0;
	self.pending_anim3 = 0;
	self.anim_restart_pending = FALSE;
	self.late_anim_until = 0;
	self.late_anim_state = 0;
	Player_ClearPrediction();
};

// Is server sequence a newer bump than prediction-start sequence b? The server wraps
// 255 -> 1, so the modulus is 255. Treat a half-range difference as "older" (out of order).
float(float a, float b) Anim_SeqAfter =
{
	float d;
	if (!b)
		return TRUE;
	d = a - b;
	if (d < 0)
		d += 255;
	return (d > 0 && d < 128);
};

// Queue a captured trigger unless it is the local player's own predicted clip: that one
// already played on the press, so late-playing its lost echo would show it twice. The echo
// is tied to the server sequence: the first matching trigger after the prediction started
// resolves the prediction, and a later same-type trigger is a real new clip. If a live
// state covered the predicted clip before it finished, the confirmed trigger is queued so
// the clip is not dropped.
void(float trig, float seq) Anim_QueueCaptured =
{
	if (!Anim_IsTransient(trig))
		return;

	if (self.entnum == player_localentnum && self.pred_anim_state &&
		trig == self.pred_anim_state && !self.pred_anim_resolved &&
		Anim_SeqAfter(seq, self.pred_anim_seq) && time <= self.pred_anim_echo_until)
	{
		self.pred_anim_resolved = TRUE;

		// The live branch below handles a live clip of this type itself (continue/restart)
		if (self.anistate == trig)
			return;

		// Still within the predicted clip: keep it; the NONE block resumes it after any
		// live state, so queueing here would show it twice.
		if (time <= self.pred_anim_until)
			return;

		// The predicted clip's time is up. If a live state cut it short and the server
		// confirmed it, play the confirmed clip now; otherwise its echo is redundant.
		if (self.pred_anim_cut)
			Anim_QueueTrigger(trig);

		Player_ClearPrediction();
		return;
	}

	Anim_QueueTrigger(trig);
};

// How many anim_seq bumps arrived since the last one this client accounted for.
// The server wraps 255 -> 1, so the modulus is 255, not 256.
float() Anim_SeqJump =
{
	float jump = self.anim_seq - self.seen_anim_seq;
	if (jump < 0)
		jump += 255;
	if (!self.seen_anim_seq)
		jump = 1; // no baseline yet (flIsNew normally syncs it): trust only the latest clip
	return jump;
};

// Account for a new anim_seq: queue every trigger clip that is not about to play live.
// A single bump whose clip is the live anistate is left for its branch to consume (that
// consumption is what restarts a repeated clip). A jump of 2+ also queues anim_trigger_prev;
// when the latest clip is live its branch still has to restart it, so anim_restart_pending
// carries that after seen_anim_seq advances here. A jump past 2 queues prev + current only.
void() Anim_CaptureTriggers =
{
	if (self.anim_seq == self.seen_anim_seq)
		return;

	if (self.health <= 0 || self.bonfire)
	{
		// Death / bonfire consume: never late-play a dodge from before either
		self.seen_anim_seq = self.anim_seq;
		Anim_ClearTriggers();
		return;
	}

	float jump = Anim_SeqJump();
	float prev_seq = self.anim_seq - 1;
	if (prev_seq < 1)
		prev_seq = 255; // server wraps 255 -> 1

	if (jump >= 2)
		Anim_QueueCaptured(self.anim_trigger_prev, prev_seq);

	if (self.anistate == self.anim_trigger && Anim_IsTransient(self.anistate))
	{
		// Is this live trigger the echo of the local prediction, or a distinct clip of
		// the same type (e.g. a second dodge after the first echo was lost)? Only the
		// first matching sequence after the press may continue the prediction; anything
		// else must restart it live.
		if (self.pred_anim_state == self.anistate)
		{
			if (!self.pred_anim_resolved && Anim_SeqAfter(self.anim_seq, self.pred_anim_seq) &&
				time <= self.pred_anim_echo_until)
			{
				self.pred_anim_resolved = TRUE;
				self.pred_anim_live = TRUE;
			}
			else
			{
				Player_ClearPrediction();
			}
		}

		if (jump >= 2)
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = TRUE;
		}
		// jump == 1: the live branch below consumes the sequence as it (re)starts the clip
	}
	else
	{
		Anim_QueueCaptured(self.anim_trigger, self.anim_seq);
		self.seen_anim_seq = self.anim_seq;
	}
};

// A live state (or a local prediction) interrupting a late play: put the late clip back at
// the front of the queue instead of dropping it, unless the interrupting clip is the same
// one playing live, which covers it.
void(float interrupting) Anim_InterruptLate =
{
	if (self.late_anim_until > time && self.late_anim_state != interrupting)
		Anim_QueueTriggerFront(self.late_anim_state);
	self.late_anim_until = 0;
	self.late_anim_state = 0;
};

// Start late-playing a queued trigger clip. A late play corresponds to a clip the server
// actually triggered (the update was lost or superseded), so the local player's late step
// counter still sends its hit at 40% (Anim_PlayLate); the server keeps a short grace token
// from the counter start so that event is accepted even after its anistate returned to
// NONE. Watchers never send a hit. Callers must not arm this while anim_attacking (queue
// instead, Player_Animate).
void(float trig) Anim_StartLate =
{
	float duration;

	if (trig == ANISTATE_DODGE)
	{
		self.frame = frameforname(self.modelindex, "Dodge");
		self.anim_state = ANIM_DODGE;
		duration = frameduration(self.modelindex, self.frame);
		self.late_anim_until = time + max(duration / 1.5, 0.4);
		if (self.entnum == player_localentnum)
			Jump_Sound();
	}
	else if (trig == ANISTATE_STEPDODGE)
	{
		self.frame = frameforname(self.modelindex, "StepDodge");
		self.anim_state = ANIM_STEPDODGE;
		duration = frameduration(self.modelindex, self.frame);
		self.late_anim_until = time + max(duration / 1.5, 0.4);
	}
	else // ANISTATE_STEPCOUNTER
	{
		self.frame = frameforname(self.modelindex, "StepCounter");
		self.anim_state = ANIM_STEPCOUNTER;
		if (self.entnum == player_localentnum)
			self.attack_triggered = FALSE; // this late clip owns the counter hit
		else
			self.attack_triggered = TRUE; // watchers never send a hit event
		duration = frameduration(self.modelindex, self.frame);
		self.late_anim_until = time + max(duration, 0.4);
	}

	self.late_anim_state = trig;
	self.frame1time = 0;
	self.anim_attacking = FALSE;
};

// Re-assert the late clip's frame (a predicted swing or another branch may have overwritten
// .frame while the late play was paused) and advance it. Returns TRUE while it holds.
float() Anim_PlayLate =
{
	float duration, speed;

	if (self.late_anim_state == ANISTATE_DODGE)
	{
		self.frame = frameforname(self.modelindex, "Dodge");
		self.anim_state = ANIM_DODGE;
		speed = 1.5;
	}
	else if (self.late_anim_state == ANISTATE_STEPDODGE)
	{
		self.frame = frameforname(self.modelindex, "StepDodge");
		self.anim_state = ANIM_STEPDODGE;
		speed = 1.5;
	}
	else if (self.late_anim_state == ANISTATE_STEPCOUNTER)
	{
		self.frame = frameforname(self.modelindex, "StepCounter");
		self.anim_state = ANIM_STEPCOUNTER;
		speed = 1;
	}
	else
		return FALSE;

	duration = frameduration(self.modelindex, self.frame);
	// A late-played step counter plays the same clip the live branch does, so it sends
	// the same single hit at 40%: the animation can never show without its game logic.
	if (self.late_anim_state == ANISTATE_STEPCOUNTER && self.entnum == player_localentnum &&
		!self.attack_triggered && self.frame1time >= duration * 0.4)
		Player_StepCounterHit();
	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1;
	else
		self.frame1time += speed * frametime;
	return TRUE;
};

// Advance a locally predicted dodge / step dodge / step counter clip (started in
// cl_player.qc on the press, before the server echo). Re-asserts the frame like
// Anim_PlayLate. The predicted counter sends no hit event: attack_triggered stays set
// until the server echo confirms the counter (Player_Animate step counter branch).
float() Anim_PlayPredicted =
{
	float duration, speed;

	if (self.pred_anim_state == ANISTATE_DODGE)
	{
		self.frame = frameforname(self.modelindex, "Dodge");
		self.anim_state = ANIM_DODGE;
		speed = 1.5;
	}
	else if (self.pred_anim_state == ANISTATE_STEPDODGE)
	{
		self.frame = frameforname(self.modelindex, "StepDodge");
		self.anim_state = ANIM_STEPDODGE;
		speed = 1.5;
	}
	else if (self.pred_anim_state == ANISTATE_STEPCOUNTER)
	{
		self.frame = frameforname(self.modelindex, "StepCounter");
		self.anim_state = ANIM_STEPCOUNTER;
		speed = 1;
	}
	else
		return FALSE;

	duration = frameduration(self.modelindex, self.frame);
	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1;
	else
		self.frame1time += speed * frametime;
	return TRUE;
};

void(float newframe, float animstate, float animenum) SetOtherPlayerAnim =
{
	float restart = Anim_IsTransient(animstate) &&
		(self.anim_seq != self.seen_anim_seq || self.anim_restart_pending);

	if (self.frame != newframe || restart)
	{
		self.frame1time = 0;
		self.frame = newframe;
		self.anim_state = animenum;
	}

	if (restart)
	{
		self.seen_anim_seq = self.anim_seq;
		self.anim_restart_pending = FALSE;
	}

	self.anistate = animstate;
};

// ClimbUp is made for an edge LEDGE_TALLEST above the feet (dev/tools/anim/make_clips.py). A lower one: start further in,
// so the hands are on the edge all the same. The body rises at PM_MANTLE_UP
#define LEDGE_TALLEST 58
float() Player_MantleStart =
{
	makevectors([0, self.angles_y, 0]);
	vector p = self.origin + v_forward * 28;
	traceline(p + [0, 0, 66], p, MOVE_NOMONSTERS, self);
	if (trace_startsolid || trace_fraction == 1)
		return 0;
	return bound(0, (LEDGE_TALLEST - (trace_endpos_z - self.origin_z)) / PM_MANTLE_UP, 0.35);
};

// Standing about (2026-12-29, clips from dev/tools/anim/make_moves.py): the fighting stance while there is anything to fight, after that the body
// relaxes, and every now and then it looks round, stretches, checks its weapon or shifts its weight. Everybody's own machine picks for everybody
.float fight_until; // cl_anim.qc
.float idle_next;   // when the next little scene starts
.float idle_scene;  // its frame while it plays
float(entity e) Idle_Pick =
{
	float f, easy = frameforname(e.modelindex, "Relax");
	string n = "";

	if (e.entnum == player_localentnum)
	{
		if (getstatf(STAT_INCOMBAT) || lock_on_active)
			e.fight_until = time + 4;
	}
	if (easy < 0 || time < e.fight_until || e.main_hand == "Fishing Rod")
	{
		e.idle_scene = 0;
		e.idle_next = time + 5 + random() * 6;
		return frameforname(e.modelindex, "Idle");
	}
	if (e.anim_state != ANIM_IDLE)
	{	// just came to a stop
		e.idle_scene = 0;
		e.idle_next = time + 5 + random() * 7;
		return easy;
	}
	if (e.idle_scene)
	{
		if (e.frame == e.idle_scene && e.frame1time < frameduration(e.modelindex, e.frame) - 0.08)
			return e.idle_scene;
		e.idle_scene = 0;
		e.idle_next = time + 6 + random() * 10;
		return easy;
	}
	if (time < e.idle_next)
		return easy;
	f = random();
	if (f < 0.34)
		n = "RelaxLook";
	else if (f < 0.56)
		n = "RelaxShift";
	else if (f < 0.78)
		n = "RelaxStretch";
	else
		n = "RelaxWeapon";
	if (Is_Maul(e.main_hand) || strstrofs(e.main_hand, "Bow", 0) >= 0)
		n = "RelaxLook"; // both hands are busy
	else if (e.off_hand != "Empty" && e.off_hand != "" && n != "RelaxWeapon")
		n = "RelaxLook"; // so is the arm with the shield
	else if (e.main_hand == "Unarmed" && n == "RelaxWeapon")
		n = "RelaxShift";
	e.idle_scene = frameforname(e.modelindex, n);
	if (e.idle_scene < 0)
		e.idle_scene = 0;
	return e.idle_scene ? e.idle_scene : easy;
};

// "EmoteWave" ... of the state in .anistate
float(entity e) Emote_Clip =
{
	float f = frameforname(e.modelindex, strcat("Emote", Emote_Name(e.anistate - ANISTATE_EMOTE)));
	return (f < 0) ? frameforname(e.modelindex, "Idle") : f;
};

void() OtherPlayer_Anistate =
{
	float speed = 1;
	float mantle = FALSE;
	float f;

	self.anim_reverse = FALSE; // only BlockWalk plays backwards (Player_Animate)

	// A transient trigger (dodge / step counter) superseded by this live state, or coalesced
	// with the next bump into one update, is queued here and late-played once anistate is
	// back at NONE (Player_Animate), instead of being consumed and never seen. A late play
	// this state interrupts goes back to the front of the queue the same way.
	Anim_CaptureTriggers();
	Anim_InterruptLate(self.anistate);
	if (!Anim_IsTransient(self.anistate))
		self.anim_restart_pending = FALSE;

	// -------------------
	// Animation selection
	// -------------------

	if (self.anistate == ANISTATE_SLASH)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Slash"), ANISTATE_SLASH, ANIM_SLASH);

	else if (self.anistate == ANISTATE_STAB)
		SetOtherPlayerAnim(Is_Whip(self.main_hand) ? Whip_Clip(self, FALSE) : frameforname(self.modelindex, "Stab"), ANISTATE_STAB, ANIM_SLASH);

	else if (self.anistate == ANISTATE_PUNCH)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Punch"), ANISTATE_PUNCH, ANIM_PUNCH);

	else if (self.anistate == ANISTATE_SMASH)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Smash"), ANISTATE_SMASH, ANIM_SMASH);

	else if (self.anistate == ANISTATE_ARCHERY)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Archery"), ANISTATE_ARCHERY, ANIM_ARCHERY);

	else if (self.anistate == ANISTATE_SIT)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Sit"), ANISTATE_SIT, ANIM_SIT);

	else if (Is_Emote(self.anistate))
		SetOtherPlayerAnim(Emote_Clip(self), self.anistate, ANIM_EMOTE);

	else if (self.anistate == ANISTATE_CASTING)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Casting"), ANISTATE_CASTING, ANIM_CASTING);

	else if (self.anistate == ANISTATE_CASTAOE)
		SetOtherPlayerAnim(frameforname(self.modelindex, "CastArea"), ANISTATE_CASTAOE, ANIM_CASTAOE);

	else if (self.anistate == ANISTATE_CASTTARGET)
		SetOtherPlayerAnim(frameforname(self.modelindex, "CastTarget"), ANISTATE_CASTTARGET, ANIM_CASTTARGET);

	else if (self.anistate == ANISTATE_CASTSELF)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "CastSelf"), ANISTATE_CASTSELF, ANIM_CASTSELF);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_STUNNED)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Stunned"), ANISTATE_STUNNED, ANIM_STUNNED);

	else if (self.anistate == ANISTATE_IMPACT)
		SetOtherPlayerAnim(frameforname(self.modelindex, "Impact"), ANISTATE_IMPACT, ANIM_IMPACT);

	else if (self.anistate == ANISTATE_DRINK)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "Drink"), ANISTATE_DRINK, ANIM_DRINK);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_AIRMELEE)
		SetOtherPlayerAnim(frameforname(self.modelindex, "AirMelee"), ANISTATE_AIRMELEE, ANIM_AIRMELEE);

	else if (self.anistate == ANISTATE_DODGE)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "Dodge"), ANISTATE_DODGE, ANIM_DODGE);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_STEPDODGE)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "StepDodge"), ANISTATE_STEPDODGE, ANIM_STEPDODGE);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_STEPCOUNTER)
		SetOtherPlayerAnim(frameforname(self.modelindex, "StepCounter"), ANISTATE_STEPCOUNTER, ANIM_STEPCOUNTER);

	else if (self.anistate == ANISTATE_BASH)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "Bash"), ANISTATE_BASH, ANIM_BASH);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_PARRY)
	{
		// One burst per parry: this branch runs every frame for the whole parry state
		// (~0.75s), so spawning unconditionally emitted a full effect each frame.
		float parryframe = frameforname(self.modelindex, "Parry");
		if (self.frame != parryframe)
		{
			makevectors(self.angles);
			pointparticles(PART_PARRY,
				self.origin + v_forward * 32 + v_up * self.view_ofs_z);
		}
		SetOtherPlayerAnim(parryframe, ANISTATE_PARRY, ANIM_PARRY);
		speed = 1.25;
	}

	else if (self.anistate == ANISTATE_BLOCK)
		// Was missing here: watchers kept whatever clip was already playing (and
		// wrapped it) for the 0.5s block window, while the blocker and monsters
		// (cl_enemy.qc) showed the Block pose. Speed 1 matches the local path.
		SetOtherPlayerAnim(frameforname(self.modelindex, "Block"), ANISTATE_BLOCK, ANIM_BLOCK);

	else if (self.anistate == ANISTATE_JUMP && self.climbing == CLIMB_MANTLE)
	{
		if (self.frame != frameforname(self.modelindex, "ClimbUp"))
			mantle = TRUE;
		SetOtherPlayerAnim(frameforname(self.modelindex, "ClimbUp"), ANISTATE_JUMP, ANIM_CLIMBUP);
		if (mantle)
			self.frame1time = Player_MantleStart();
	}

	else if (self.anistate == ANISTATE_JUMP && self.climbing)
	{
		// Jumped into the wall, then climbed: anistate can still read JUMP here (older
		// server, or the climbing flag arriving ahead of the anistate clear), and this
		// path has no other climb branch, so watchers saw Jump replay up the wall.
		// The climber's own client plays Climb from .climbing alone; match it. Loop
		// rate from climb velocity (50 + skill * 0.35 server-side, local clip rate
		// 1 + skill * 0.005, so ~0.016 per unit of upward speed).
		SetOtherPlayerAnim(frameforname(self.modelindex, "Climb"), ANISTATE_JUMP, ANIM_CLIMB);
		speed = bound(0.75, self.velocity_z * 0.016, 2.5);
	}

	else if (self.anistate == ANISTATE_JUMP)
	{
		SetOtherPlayerAnim(frameforname(self.modelindex, "Jump"), ANISTATE_JUMP, ANIM_JUMP);
		speed = 1.5;
	}

	else if (self.anistate == ANISTATE_FISHCAST)
		SetOtherPlayerAnim(frameforname(self.modelindex, "FishingCast"), ANISTATE_FISHCAST, ANIM_FISHCAST);

	else if (self.anistate == ANISTATE_FISHIDLE)
		SetOtherPlayerAnim(frameforname(self.modelindex, "FishingIdle"), ANISTATE_FISHIDLE, ANIM_FISHIDLE);

	// Attack clips: restart on every new attack (back-to-back swings keep the same frame, so they
	// wouldn't restart otherwise) and play them over the attack's cooldown from the server
	if (self.anistate == ANISTATE_PUNCH || self.anistate == ANISTATE_SLASH || self.anistate == ANISTATE_STAB ||
		self.anistate == ANISTATE_SMASH || self.anistate == ANISTATE_ARCHERY)
	{
		if (self.melee_finished != self.seen_melee_finished)
		{
			self.seen_melee_finished = self.melee_finished;
			self.frame1time = 0;
			self.attack_cycle = self.melee_finished - time;
		}

		if (self.attack_cycle > 0.05)
			speed = frameduration(self.modelindex, self.frame) / self.attack_cycle;
	}

	// ------------
	// Frame timing
	// ------------

	speed *= frametime;

	// One-shot clips hold their final frame like the local path (Player_Animate)
	// does, instead of letting frame1time run past the clip and the skeleton wrap
	// it into a replay while the server clear is still in flight. Jump on a long
	// fall was the reported case; Dodge (0.755s of clip vs 0.85s state), Drink
	// (2.98s vs 3s) and CastSelf (1.6s vs 2s) outlast their clips the same way.
	// Loop clips keep wrapping: Sit, Casting while charging, FishingIdle, and
	// Climb under a stale JUMP.
	if (self.anistate == ANISTATE_SIT || self.anistate == ANISTATE_CASTING || self.anistate == ANISTATE_EMOTE + 3 ||
		self.anistate == ANISTATE_FISHIDLE || (self.anistate == ANISTATE_JUMP && self.climbing == CLIMB_WALL))
		self.frame1time += speed;
	else
	{
		f = frameduration(self.modelindex, self.frame);
		if (self.frame1time >= f - 0.1)
			self.frame1time = f - 0.1;
		else
			self.frame1time += speed;
	}
};

//
// These 'animations' are done through rotations of the skeleton itself
//

.float hips_yaw; // dodge rotation currently applied, turns toward the target instead of snapping

// Runs after Anim_Pose() has built the skeleton for this frame
void() Skeleton_Animate =
{
	if (!self.skeletonindex)
		return;

    float yaw = 0;

    if (self.dodgedir > 0) // dodge rotation
    {
        if (self.dodgedir == 1) yaw = -90;   // left
        else if (self.dodgedir == 2) yaw = 90;   // right
        else if (self.dodgedir == 3) yaw = -180; // back
        else if (self.dodgedir == 4) yaw = -135; // back-left
        else if (self.dodgedir == 5) yaw = -45;  // front-left
        else if (self.dodgedir == 6) yaw = 135;  // back-right
        else if (self.dodgedir == 7) yaw = 45;   // front-right
    }

	// Turn at up to 180 degrees per 0.1s (scaled like the clip fades), in step with the dodge clip fading in/out
	if (autocvar_tremor_animblend <= 0)
		self.hips_yaw = yaw;
	else
	{
		float diff = yaw - self.hips_yaw;
		while (diff > 180)
			diff -= 360;
		while (diff < -180)
			diff += 360;

		float step = frametime * 1800 / autocvar_tremor_animblend;
		if (fabs(diff) <= step)
			self.hips_yaw = yaw;
		else if (diff > 0)
			self.hips_yaw += step;
		else
			self.hips_yaw -= step;

		if (self.hips_yaw > 180)
			self.hips_yaw -= 360;
		else if (self.hips_yaw < -180)
			self.hips_yaw += 360;
	}

	if (self.hips_yaw == 0)
		return; // no rotation

	float hips = skel_find_bone(self.skeletonindex, "mixamorig:Hips");
	if (!hips)
		return; // a model without this rig

	makevectors([0, self.hips_yaw, 0]);
	skel_premul_bone(self.skeletonindex, hips, '0 0 0', v_forward, v_right, v_up);
};

//
// Local animations with some shared
//

void() Player_Animate =
{
	float blockwalk_reverse = FALSE; // BlockWalk walking backwards: play it in reverse (set below)

	self.anim_reverse = FALSE;

	float player_loggedin = getstatf(STAT_LOGGEDIN);
	if (!player_loggedin)
		return;

	// Login / character-select entity (modelindex 0, parked at the spawn spot,
	// MOVETYPE_NONE): never animate it. It is never FL_ONGROUND, so the air-walk
	// grace below expired into the Jump clip + jump.wav on bystanders' clients
	// ~1s after every connect / logout-to-select.
	if (!self.modelindex)
		return;

    float speed = 1;
    float duration = frameduration(self.modelindex, self.frame);

    // -----------------------------
    // Death Animation - This always comes first
    // -----------------------------
    if (self.health <= 0)
    {
        // No late-playing a dodge / step counter from before the death on respawn
        self.seen_anim_seq = self.anim_seq;
        Anim_ClearTriggers();
        self.attack_buffer_until = 0;
        self.attack_buffer_counter = FALSE;

        if (self.anim_state != ANIM_DEATH)
        {
            self.frame = frameforname(self.modelindex, "Death");
            self.frame1time = 0;
            self.anim_state = ANIM_DEATH;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }

        // Hold final frame at end
        if (self.frame1time >= duration - 0.1)
            self.frame1time = duration - 0.1;
        else
            self.frame1time += frametime;

        return; // skip rest when dead
    }
	else if (self.anim_state == ANIM_DEATH)
	{
		self.anim_state = ANIM_IDLE;
		self.frame1time = 0;
		self.anim_attacking = FALSE; // turn off attack animation flag
		self.frame = frameforname(self.modelindex, "Idle");
	}

	// Queue every transient trigger that is not about to play live (superseded by another
	// state, coalesced with the next bump, or arrived at NONE after its window was lost);
	// the queue late-plays below once anistate is NONE. The dodge / step dodge / step
	// counter branches consume their own live sequence.
	Anim_CaptureTriggers();

	// Capture set pred_anim_live if this frame's live trigger is the predicted clip's echo.
	float pred_live = self.pred_anim_live;
	self.pred_anim_live = FALSE;

	if (self.anistate)
	{
		// A live state interrupting a late play re-queues it instead of dropping it
		Anim_InterruptLate(self.anistate);
		if (!Anim_IsTransient(self.anistate))
			self.anim_restart_pending = FALSE;

		// A different server-confirmed transient supersedes the prediction (a step dodge
		// into its counter, or a dodge into a step dodge). A non-transient live state
		// (stale cast / block / parry / impact in the first update after the press) only
		// pauses it: cutting the prediction there lost the clip when its echo arrived in
		// the same update.
		if (self.pred_anim_state && self.pred_anim_state != self.anistate)
		{
			if (Anim_IsTransient(self.anistate))
			{
				if (self.pred_anim_resolved)
				{
					if (self.pred_anim_cut || time <= self.pred_anim_until)
						Anim_QueueTriggerFront(self.pred_anim_state);
				}
				Player_ClearPrediction();
			}
			else if (time <= self.pred_anim_until)
				self.pred_anim_cut = TRUE;
		}
	}

	// Retire a prediction whose own time is up. If the server confirmed it and a live
	// state cut it short, queue the confirmed clip so it still plays; an unconfirmed one
	// waits out its short echo window so a late echo is still recognised, then is dropped.
	if (!pred_live && self.pred_anim_state && time > self.pred_anim_until)
	{
		if (self.pred_anim_resolved)
		{
			if (self.pred_anim_cut)
				Anim_QueueTrigger(self.pred_anim_state);
			Player_ClearPrediction();
		}
		else if (time > self.pred_anim_echo_until)
			Player_ClearPrediction();
	}

	// -----------------------------
	// Air Melee Animation
	// -----------------------------
	if (self.anistate == ANISTATE_AIRMELEE)
	{
		self.anim_attacking = FALSE; // prevent extra on-ground swing animation

		if (self.frame != frameforname(self.modelindex, "AirMelee"))
		{
			self.attack_triggered = FALSE;
			self.next_attack_time = 0.05; // first sweep soon after the echo: airtime is only ~0.7-1.0s
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "AirMelee");
			self.anim_state = ANIM_AIRMELEE;
		}

		speed = 1;
		speed *= frametime;


		float frame_interval = 0.10; // sweep every 100ms while airborne; server dedupes to one hit per swing

		if (self.frame1time >= self.next_attack_time)
		{
			if (!(self.flags & FL_ONGROUND))
			{
				if (lock_on_active)
					sendevent("DoAttack_Melee", "v", lockon_angles);
				else
					sendevent("DoAttack_Melee", "v", [0,0,0]);

				self.attack_triggered = FALSE; // a landing sweep is still owed
				self.next_attack_time += frame_interval; // schedule next attack
			}
			else if (!self.attack_triggered)
			{
				// One final sweep on landing: a late press (or a slow echo) used to
				// lose every tick to touchdown, so the swing visually connected
				// and never tested. Server dedupe keeps it to one hit per swing.
				if (lock_on_active)
					sendevent("DoAttack_Melee", "v", lockon_angles);
				else
					sendevent("DoAttack_Melee", "v", [0,0,0]);
				self.attack_triggered = TRUE;
			}
		}

		// Hold final frame at end
		if (self.frame1time >= duration - 0.1)
			self.frame1time = duration - 0.1;
		else
			self.frame1time += speed;

		return;
	}

	// -----------------------------
	// Step Counter Attack Animation
	// -----------------------------
	if (self.anistate == ANISTATE_STEPCOUNTER)
	{
		self.anim_attacking = FALSE; // turn off attack animation flag
		// Restart on a new anim_seq too: online, the NONE gap between two step counters can
		// coalesce into one update, leaving frame already StepCounter holding its final pose
		// (and attack_triggered still set, so the hit event would never be sent). The remote
		// path got this restart in the 2026-12-10 anim_seq fix; the local path never did.
		// A locally predicted counter is the exception: the server echo of the same counter
		// must not restart the clip, and the prediction owns the hit timing already
		// (Player_StepCounterThink), so the echo does not re-arm attack_triggered.
		if (pred_live && self.pred_anim_state == ANISTATE_STEPCOUNTER && self.frame == frameforname(self.modelindex, "StepCounter"))
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			Player_ClearPrediction();
		}
		else if (self.frame != frameforname(self.modelindex, "StepCounter") || self.anim_seq != self.seen_anim_seq || self.anim_restart_pending)
		{
			float pred_counter_fired = FALSE;
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			// A predicted counter that already sent its hit keeps attack_triggered set:
			// restarting the confirmed clip (after a stale live state changed the frame)
			// must not fire the same counter's hit a second time.
			if (self.pred_anim_state == ANISTATE_STEPCOUNTER)
			{
				if (self.attack_triggered)
					pred_counter_fired = TRUE;
				Player_ClearPrediction();
			}
			if (!pred_counter_fired)
				self.attack_triggered = FALSE;
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "StepCounter");
			self.anim_state = ANIM_STEPCOUNTER;
			duration = frameduration(self.modelindex, self.frame);
		}

		speed = 1;
		speed *= frametime;
		
		if (!self.attack_triggered)
		{
			if (self.frame1time >= duration * 0.4)
				Player_StepCounterHit();
		}


		// Hold final frame at end
		if (self.frame1time >= duration - 0.1)
			self.frame1time = duration - 0.1;
		else
			self.frame1time += speed;

		return;
	}

	// -----------------------------
    // Archery Animation
    // -----------------------------
	if (self.anistate == ANISTATE_ARCHERY)
	{
		if (self.flags & FL_ONGROUND)
		{
			// Archery is server-driven (no local prediction, cl_player.qc): the
			// predicted-swing flag must not survive into it. It used to: after the
			// server cleared anistate to NONE, the generic attack section below
			// saw anim_attacking with attack_type 4 (no frame branch) and reset
			// frame1time to 0 every frame, freezing the archery pose forever.
			self.anim_attacking = FALSE;
			// Restart on a new shot too: back-to-back shots can arrive with no
			// rendered NONE gap (lost/coalesced update), and frame alone would
			// leave the clip holding its final pose with attack_triggered set,
			// so the next arrow would never be sent. A changed melee_finished
			// is a new shot (same signal OtherPlayer_Anistate uses).
			if (self.frame != frameforname(self.modelindex, "Archery") ||
				self.melee_finished != self.seen_melee_finished)
			{
				self.seen_melee_finished = self.melee_finished;
				self.attack_triggered = FALSE;
				self.frame1time = 0;
				self.frame = frameforname(self.modelindex, "Archery");
				self.anim_state = ANIM_ARCHERY;
				duration = frameduration(self.modelindex, self.frame);
			}
			speed = 1;

			// Trigger actual attack once per animation
			if (!self.attack_triggered)
			{
				if (self.frame1time >= duration * 0.5)
				{
					if (lock_on_active)
						sendevent("DoAttack_Arrow", "v", lockon_angles);
					else
						sendevent("DoAttack_Arrow", "v", [0,0,0]); // send nothing when lock-on is off
					self.attack_triggered = TRUE;
				}
			}			
				
			speed *= frametime;
			if (self.frame1time >= duration - 0.1) // Hold final frame at end
				self.frame1time = duration - 0.1;
			else
				self.frame1time += speed;
			return;
		}
		else
			self.anistate = ANISTATE_NONE;
	}

	// Archery watchdog: the pose may never outlive the server state (shot
	// finished, airborne cancel above, weapon swap, lost NONE update). Drop
	// to Idle so locomotion/attack sections below own the frame again.
	if (self.anim_state == ANIM_ARCHERY && self.anistate != ANISTATE_ARCHERY)
	{
		self.anim_attacking = FALSE;
		self.attack_triggered = FALSE;
		self.frame = frameforname(self.modelindex, "Idle");
		self.frame1time = 0;
		self.anim_state = ANIM_IDLE;
		duration = frameduration(self.modelindex, self.frame);
	}

	// -----------------------------
    // Dodge Animation
    // -----------------------------
	if (self.anistate == ANISTATE_DODGE)
	{
		// anim_seq restart as in the step counter branch above: repeated dodges online can
		// arrive with no rendered NONE gap between them, and frame alone wouldn't restart.
		// A locally predicted dodge is the exception: its server echo continues the clip
		// (and does not replay the sound the prediction already played).
		if (pred_live && self.pred_anim_state == ANISTATE_DODGE && self.frame == frameforname(self.modelindex, "Dodge"))
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			Player_ClearPrediction();
			self.anim_attacking = FALSE;
		}
		else if (self.frame != frameforname(self.modelindex, "Dodge") || self.anim_seq != self.seen_anim_seq || self.anim_restart_pending)
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			if (self.pred_anim_state == ANISTATE_DODGE)
				Player_ClearPrediction();
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Dodge");
			self.anim_state = ANIM_DODGE;
			self.anim_attacking = FALSE; // turn off attack animation flag
			duration = frameduration(self.modelindex, self.frame);
			Jump_Sound();
		}

		speed = 1.5;
		speed *= frametime;


		if (self.frame1time >= duration - 0.1)
			self.frame1time = duration - 0.1;
		else
			self.frame1time += speed;
		return;
	}
	
	// -----------------------------
    // Step Dodge Animation
    // -----------------------------
	if (self.anistate == ANISTATE_STEPDODGE)
	{
		// Predicted step dodge: server echo continues the clip, as in the dodge branch above
		if (pred_live && self.pred_anim_state == ANISTATE_STEPDODGE && self.frame == frameforname(self.modelindex, "StepDodge"))
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			Player_ClearPrediction();
			self.anim_attacking = FALSE;
		}
		else if (self.frame != frameforname(self.modelindex, "StepDodge") || self.anim_seq != self.seen_anim_seq || self.anim_restart_pending)
		{
			self.seen_anim_seq = self.anim_seq;
			self.anim_restart_pending = FALSE;
			if (self.pred_anim_state == ANISTATE_STEPDODGE)
				Player_ClearPrediction();
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "StepDodge");
			self.anim_state = ANIM_STEPDODGE;
			self.anim_attacking = FALSE; // turn off attack animation flag
			duration = frameduration(self.modelindex, self.frame);
		}
		speed = 1.5;
		speed *= frametime;


		if (self.frame1time >= duration - 0.1)
			self.frame1time = duration - 0.1;
		else
			self.frame1time += speed;
		return;
	}

	// -----------------------------
	// Predicted / late-played dodge & step counter at NONE
	// -----------------------------
	// Runs for the local player and for remote players whose anistate is NONE (they take
	// this path from Player_PreDraw). In priority order: a locally predicted clip (the
	// press already happened, its echo may still be in flight or may never come if the
	// server rejected it, in which case the clip simply finishes visually), then a late
	// play already running, then the next queued trigger (Anim_CaptureTriggers). Nothing
	// here arms or consumes a queued clip while a predicted swing is playing: the queue
	// waits, and a late play paused by a swing extends its hold and re-asserts its frame
	// when it resumes, instead of holding whatever frame the swing left behind.
	if (!self.anistate && !self.bonfire)
	{
		if (self.pred_anim_state && self.pred_anim_until > time)
		{
			// The prediction interrupts a late play: re-queue that clip behind it
			Anim_InterruptLate(self.pred_anim_state);
			if (!self.anim_attacking && Anim_PlayPredicted())
			{
				self.pred_anim_cut = FALSE; // it is playing again, not waiting to be resumed
				return;
			}
		}

		if (self.late_anim_until > time)
		{
			if (self.anim_attacking)
				self.late_anim_until += frametime; // paused under the swing, resume after it
			else if (Anim_PlayLate())
				return;
		}
		else if (self.late_anim_state)
			self.late_anim_state = 0;

		if (self.pending_anim1 && !self.anim_attacking &&
			!(self.pred_anim_state && self.pred_anim_until > time))
		{
			float trig = self.pending_anim1;
			self.pending_anim1 = self.pending_anim2;
			self.pending_anim2 = self.pending_anim3;
			self.pending_anim3 = 0;
			Anim_StartLate(trig);
			if (Anim_PlayLate())
				return;
		}
	}

	// -----------------------------
	// Emotes and /sit: your own body does what the others see (2026-12-29)
	// -----------------------------
	if ((Is_Emote(self.anistate) || self.anistate == ANISTATE_SIT) && !self.bonfire && !self.attack_triggered && !self.anim_attacking && !self.blocking && vlen(self.velocity) < 30)
	{
		float eclip = (self.anistate == ANISTATE_SIT) ? frameforname(self.modelindex, "Sit") : Emote_Clip(self);
		if (self.frame != eclip || self.anim_state != ANIM_EMOTE)
		{
			self.frame = eclip;
			self.frame1time = 0;
			self.anim_state = ANIM_EMOTE;
		}
		self.frame1time += frametime;
		if (self.anistate != ANISTATE_SIT && self.anistate != ANISTATE_EMOTE + 3)
			self.frame1time = min(self.frame1time, frameduration(self.modelindex, self.frame) - 0.05);
		return;
	}

	// -----------------------------
    // Fishing Idle Animation
    // -----------------------------
	if (self.anistate == ANISTATE_FISHIDLE)
	{
		if (self.frame != frameforname(self.modelindex, "FishingIdle"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "FishingIdle");
			self.anim_state = ANIM_FISHIDLE;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed = 1;
		speed *= frametime;


		if (self.frame1time >= duration - 0.1)
			self.frame1time = 0; // loop
		else
			self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Drink Animation
    // -----------------------------
	if (self.anistate == ANISTATE_DRINK)
	{
		if (self.frame != frameforname(self.modelindex, "Drink"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Drink");
			self.anim_state = ANIM_DRINK;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed = 1.5;
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Parry Animation
    // -----------------------------
	if (self.anistate == ANISTATE_PARRY)
	{
		if (self.frame != frameforname(self.modelindex, "Parry"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Parry");
			self.anim_state = ANIM_PARRY;
			self.anim_attacking = FALSE; // turn off attack animation flag

			makevectors(self.angles);
			pointparticles(PART_PARRY, self.origin + v_forward * 32 + v_up * self.view_ofs_z);
		}
		speed = 1.25;
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}
	
	// -----------------------------
    // Block Animation
    // -----------------------------
	if (self.anistate == ANISTATE_BLOCK)
	{
		if (self.frame != frameforname(self.modelindex, "Block"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Block");
			self.anim_state = ANIM_BLOCK;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed = 1;
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

	// -----------------------------
    // (Shield) Bash Animation
    // -----------------------------
	if (self.anistate == ANISTATE_BASH)
	{
		if (self.frame != frameforname(self.modelindex, "Bash"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Bash");
			self.anim_state = ANIM_BASH;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed = 1.5;
		speed *= frametime;
		

        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Stunned / Dizzy Animation
    // -----------------------------
	if (self.anistate == ANISTATE_STUNNED)
	{
		if (self.frame != frameforname(self.modelindex, "Stunned"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Stunned");
			self.anim_state = ANIM_STUNNED;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed *= frametime;


		self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Impact
    // -----------------------------
	if (self.anistate == ANISTATE_IMPACT)
	{
		if (self.frame != frameforname(self.modelindex, "Impact"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Impact");
			self.anim_state = ANIM_IMPACT;
			self.anim_attacking = FALSE; // turn off attack animation flag
		}
		speed *= frametime;

        if (self.frame1time >= duration - 0.1) // Hold final frame at end (used to add frametime after clamping, which jittered)
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Bonfire Sit Animation
    // -----------------------------
	if (self.bonfire)
	{
        if (self.anim_state != ANIM_SIT)
        {
            self.frame = frameforname(self.modelindex, "Sit");
            self.frame1time = 0;
            self.anim_state = ANIM_SIT;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }
		speed *= frametime;


		self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Spell Charging Animation
    // -----------------------------
	if (self.anistate == ANISTATE_CASTING)
	{
        if (self.anim_state != ANIM_CASTING)
        {
            self.frame = frameforname(self.modelindex, "Casting");
            self.frame1time = 0;
            self.anim_state = ANIM_CASTING;
			self.anim_attacking = FALSE; // turn off attack animation flag 
        }
		speed *= frametime;


		self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Spell Cast - Area of Effect
    // -----------------------------
	if (self.anistate == ANISTATE_CASTAOE)
	{
        if (self.anim_state != ANIM_CASTAOE)
        {
            self.frame = frameforname(self.modelindex, "CastArea");
            self.frame1time = 0;
            self.anim_state = ANIM_CASTAOE;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

	// -----------------------------
    // Spell Cast - Target
    // -----------------------------
	if (self.anistate == ANISTATE_CASTTARGET)
	{
        if (self.anim_state != ANIM_CASTTARGET)
        {
            self.frame = frameforname(self.modelindex, "CastTarget");
            self.frame1time = 0;
            self.anim_state = ANIM_CASTTARGET;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}
	
	// -----------------------------
    // Spell Cast - Self
    // -----------------------------
	if (self.anistate == ANISTATE_CASTSELF)
	{
        if (self.anim_state != ANIM_CASTSELF)
        {
            self.frame = frameforname(self.modelindex, "CastSelf");
            self.frame1time = 0;
            self.anim_state = ANIM_CASTSELF;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }
		speed = 1.5;
		speed *= frametime;


        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
        else
            self.frame1time += speed;
		return;
	}

    // -----------------------------
    // Jump / Air-Walk Grace Animation
    // -----------------------------

	float levitating = (self.levitate_finished > time);

	if (self.flags & FL_ONGROUND)
		self.ground_grace_timer = 0.1; // 100ms forgiveness
	else
		self.ground_grace_timer -= frametime;

	int inAir = (self.ground_grace_timer <= 0) && !self.climbing && !levitating;
    if (inAir)
    {
        // Start or continue air-walk grace period
        if (self.air_walk_timer <= 0)
            self.air_walk_timer = 1; // 1 second grace

        self.air_walk_timer -= frametime;

        // Trigger jump animation
        if (self.velocity_z >= 200 || self.air_walk_timer <= 0 || self.anistate == ANISTATE_JUMP)
        {
            if (self.anim_state != ANIM_JUMP)
            {
                self.frame = frameforname(self.modelindex, "Jump");
                self.frame1time = 0;
                self.anim_state = ANIM_JUMP;
                self.anim_attacking = FALSE;
				// Sound only for an actual upward jump, not air-walk grace expiry
				// (falls / airborne spawn drops play the clip silently).
				if (self.velocity_z >= 200 || self.anistate == ANISTATE_JUMP)
					Jump_Sound();
            }
        }

        if (self.frame1time >= duration - 0.1) // Hold final frame at end
            self.frame1time = duration - 0.1;
		else
			speed = 1.5; // jump animation speed is faster
    }
    else
        self.air_walk_timer = 0; // reset when grounded

    // -----------------------------
    // Reset death flag when alive again
    // -----------------------------
    if (self.anim_state == ANIM_DEATH)
        self.anim_state = ANIM_IDLE;

    // -----------------------------
    // Attack Animation
    // -----------------------------
    // A predicted swing the server never started (cooldown, stagger, etc): drop it instead of playing an attack that can't hit
    if (self.anim_attacking && !Attack_Confirmed() && time > self.attack_confirm_until)
    {
    	self.anim_attacking = FALSE;
    	self.attack_triggered = FALSE;
    	self.attack_finished = time; // allow an immediate retry
    	if (self.anim_state == ANIM_SLASH || self.anim_state == ANIM_STAB || self.anim_state == ANIM_PUNCH || self.anim_state == ANIM_SMASH || self.anim_state == ANIM_FISHCAST || self.anim_state == ANIM_ARCHERY)
    	{
    		self.frame = frameforname(self.modelindex, "Idle");
    		self.frame1time = 0;
    		self.anim_state = ANIM_IDLE;
    	}
    }

    if (self.anim_attacking || self.anistate == ANISTATE_PUNCH || self.anistate == ANISTATE_SLASH || self.anistate == ANISTATE_STAB || self.anistate == ANISTATE_SMASH)
    {
		if (self.anim_state != ANIM_SLASH && self.anim_state != ANIM_STAB && self.anim_state != ANIM_PUNCH && self.anim_state != ANIM_SMASH && self.anim_state != ANIM_FISHCAST && self.anim_state != ANIM_ARCHERY)
		{
			if (!self.attack_type)
			{
				if (self.main_hand == "Fishing Rod")
				{
					self.frame = frameforname(self.modelindex, "FishingCast");
					self.anim_state = ANIM_FISHCAST;
				}
				else
				{
					self.frame = frameforname(self.modelindex, "Punch");
					self.anim_state = ANIM_PUNCH;
				}
			}
			else if (self.attack_type == 1)
			{
				self.frame = frameforname(self.modelindex, "Slash");
				self.anim_state = ANIM_SLASH;
			}
			else if (self.attack_type == 2)
			{
				self.frame = Is_Whip(self.main_hand) ? Whip_Clip(self, TRUE) : frameforname(self.modelindex, "Stab"); // whips swing
				self.anim_state = ANIM_STAB;
			}
			else if (self.attack_type == 3)
			{
				self.frame = frameforname(self.modelindex, "Smash");
				self.anim_state = ANIM_SMASH;
			}
			self.frame1time = 0;
			self.attack_triggered = FALSE;
		}

		// Adjust speed by attack stat
		float attackspeed = getstatf(STAT_ATTACKSPEED);
		if (attackspeed != 0 && self.anim_state != ANIM_ARCHERY)
		{
			if (!self.attack_type) // punch speed
				speed /= attackspeed * 0.5;
			else
				speed /= attackspeed * 0.75;
			if (self.attack_sprint_fast) // sprint swing: clip 1.33x, hit fraction lands 25% sooner
				speed /= 0.75;
		}

        // Trigger actual attack once per animation
		// Only send the hit once the server has started this attack, it would be rejected otherwise
		if (!self.attack_triggered && Attack_Confirmed())
		{
			if (self.frame1time >= duration * Weapon_HitFraction(self.main_hand, self.attack_type)) // same table the server uses for monsters
			{
				if (lock_on_active)
					sendevent("DoAttack_Melee", "v", lockon_angles);
				else
					sendevent("DoAttack_Melee", "v", [0,0,0]); // send nothing when lock-on is off
				self.attack_triggered = TRUE;
			}
		}

        // End attack
        if (self.frame1time >= duration - 0.1)
        {
			if (self.anim_state != ANIM_FISHCAST) // not fishing, normal behavior
			{
				self.frame1time = 0;
				self.frame = frameforname(self.modelindex, "Idle");
				self.anim_attacking = FALSE;
				self.attack_triggered = FALSE;
				self.anim_state = ANIM_IDLE;
			}
			else
			{
				if (self.anistate == ANISTATE_FISHCAST)
					self.frame1time = duration - 0.1; // hold final frame
				else
				{
					self.frame1time = 0;
					self.frame = frameforname(self.modelindex, "Idle");
					self.anim_attacking = FALSE;
					self.attack_triggered = FALSE;
					self.anim_state = ANIM_IDLE;
				}
			}
        }
    }

    // -----------------------------
    // Climb Animation
    // -----------------------------
    else if (self.climbing == CLIMB_MANTLE && frameforname(self.modelindex, "ClimbUp") >= 0)
    {
        if (self.anim_state != ANIM_CLIMBUP)
        {
            self.frame = frameforname(self.modelindex, "ClimbUp");
            self.frame1time = Player_MantleStart();
            self.anim_state = ANIM_CLIMBUP;
            self.anim_attacking = FALSE;
        }
        else if (self.frame1time >= duration - 0.1) // once, then hold the end
        {
            self.frame1time = duration - 0.1;
            speed = 0;
        }
    }
    else if (self.climbing)
    {
        if (self.anim_state != ANIM_CLIMB)
        {
            self.frame1time = 0;
            self.frame = frameforname(self.modelindex, "Climb");
            self.anim_state = ANIM_CLIMB;
			self.anim_attacking = FALSE; // turn off attack animation flag
        }

        float skill_climb = getstatf(STAT_SKILL_CLIMB);
        speed += (skill_climb * 0.005);
    }

	// -----------------------------
	// Idle / Run / Strafe Animations
	// -----------------------------
    else if (!(inAir || self.anim_attacking))
    {
		float move_speed_scale = 1;
        vector vel = self.velocity;
        float velspeed = vlen(vel);

		if (levitating)
			move_speed_scale = 0.5;
		else if (velspeed > 205)
			move_speed_scale = 1 + (velspeed - 200) / 100 * 1.02; // sprint: upper body matches legs (1.87x at 300)

		if (levitating)
			velspeed *= 0.75;

        // Idle / Crouch / Block Idle
        if (velspeed < 5)
        {
            if (self.crouch)
            {
                if (self.anim_state != ANIM_CROUCHIDLE)
                    self.frame = frameforname(self.modelindex, "CrouchIdle"), self.anim_state = ANIM_CROUCHIDLE;
            }
            else if (self.blocking && self.off_hand != "Empty")
            {
                if (self.anim_state != ANIM_BLOCKIDLE)
                    self.frame = frameforname(self.modelindex, "BlockIdle"), self.anim_state = ANIM_BLOCKIDLE;
            }
            else
            {
                float idle_clip = Idle_Pick(self);
                if (self.anim_state != ANIM_IDLE || self.frame != idle_clip)
                {
                    self.frame1time = 0;
                    self.frame = idle_clip;
                    self.anim_state = ANIM_IDLE;
                }
            }
        }
        else
        {
            // Moving → Run / Strafe / Backpedal
            vector fwd, right, up;
            makevectors(self.angles);
            fwd = v_forward;
            right = v_right;

            float forwarddot = dotproduct(normalize(vel), fwd);
            float rightdot   = dotproduct(normalize(vel), right);

            if (self.crouch)
            {
                if (self.anim_state != ANIM_CROUCHWALK)
                    self.frame = frameforname(self.modelindex, "CrouchWalk"), self.anim_state = ANIM_CROUCHWALK;
            }
            else if (self.blocking && self.off_hand != "Empty")
            {
                self.frame = frameforname(self.modelindex, (rightdot > 0.71) ? "BlockWalkRight" : (rightdot < -0.71) ? "BlockWalkLeft" : "BlockWalk"); // the legs' clock counts
                self.anim_state = ANIM_BLOCKWALK;

                // Walking backwards with the shield up: play the walk in reverse (same rule as Anim_LegsUpdate)
                self.blockwalk_back = Anim_WalkingBack(self.blockwalk_back, forwarddot);
                blockwalk_reverse = self.blockwalk_back;
            }
            else
            {
                if (rightdot > 0.5)
                {
                    if (self.anim_state != ANIM_STRAFERIGHT)
                        self.frame = frameforname(self.modelindex, "StrafeRight"), self.anim_state = ANIM_STRAFERIGHT;
                }
                else if (rightdot < -0.5)
                {
                    if (self.anim_state != ANIM_STRAFELEFT)
                        self.frame = frameforname(self.modelindex, "StrafeLeft"), self.anim_state = ANIM_STRAFELEFT;
                }
                else if (forwarddot > 0)
                {
                    if (self.anim_state != ANIM_RUN)
                        self.frame = frameforname(self.modelindex, "Run"), self.anim_state = ANIM_RUN;
                }
                else if (forwarddot < 0)
                {
                    if (self.anim_state != ANIM_BACKPEDAL)
                        self.frame = frameforname(self.modelindex, "Backpedal"), self.anim_state = ANIM_BACKPEDAL;
                }
            }
        }
		speed *= move_speed_scale;
    }

    // -----------------------------
    // Speed modifiers
    // -----------------------------
    speed *= frametime;


    // -----------------------------
    // Advance animation time
    // -----------------------------
    if (blockwalk_reverse && self.frame == frameforname(self.modelindex, "BlockWalk"))
    {
        self.frame1time = Anim_StepLoop(self.modelindex, self.frame, self.frame1time, -speed);
        self.anim_reverse = TRUE;
    }
    else
    {
        self.blockwalk_back = blockwalk_reverse; // not walking with the shield up: start fresh next time
        self.frame1time += speed;
    }
};