//
// Monster animation handler
//
// Pose rate tiers (framerate batch C, 2026-12-23): Monster_Animate() still
// runs every frame (clip choice, .frame1time, attack timing, dodge sound all
// stay wall-clock), but the expensive part -- Skeleton_ObjectDraw(), which
// rebuilds the skinned skeleton (skel_build per outgoing blend pose),
// orthonormalizes every bone and re-runs the weapon/shield/armor string
// chains + gettagindex lookups in cl_player.qc -- is capped by distance,
// townfolk-style (TF_Pose, cl_townfolk.qc):
//   combat (aggro ai_mode or a combat anistate) < 1000u: full rate
//   lock-on target: full rate at any distance
//   otherwise < 600u: 60Hz, < 1000u: 30Hz, < 1600u: 15Hz, beyond: 10Hz
//   combat beyond 1000u is bumped one tier (30/15Hz), never the far rate
//   non-combat monsters well behind the camera (> 600u) drop to 10Hz
// Between poses the last skeleton and attachment transforms hold (they lag
// the interpolated body by at most one pose interval, far away); the blend
// fade is advanced manually so clip fades keep their wall-clock length.
// Clip frame indices are cached per modelindex instead of a frameforname
// string lookup per entity per frame. There is no boss flag on the client:
// an aggroed boss is in the combat tier and a locked-on boss is exempt.
//

.float pose_next;   // next Skeleton_ObjectDraw / Anim_Pose time (pose tiers)
.float pose_seeded; // pose phase staggered from entnum on first predraw
.float pose_parked; // monster past the netcull fade edge: final pose done

// Cached clip frame indices for .pc_model (shared with cl_ally.qc; an entity
// is a monster or an ally, never both, so the slots are reused)
.float pc_model;
.float pc_idle;
.float pc_run;
.float pc_walk;
.float pc_stunned;
.float pc_death;
.float pc_dodge;
.float pc_block;
.float pc_punch;
.float pc_slash;
.float pc_stab;
.float pc_smash;
.float pc_archery;
.float pc_casttarget;
.float pc_impact;
.float pc_lunge;

void() PoseCache_Fill =
{
	if (!self.modelindex)
		return;
	if (self.pc_model == self.modelindex)
		return;
	self.pc_model = self.modelindex;
	self.pc_idle = frameforname(self.modelindex, "Idle");
	self.pc_run = frameforname(self.modelindex, "Run");
	self.pc_walk = frameforname(self.modelindex, "Walk");
	self.pc_stunned = frameforname(self.modelindex, "Stunned");
	self.pc_death = frameforname(self.modelindex, "Death");
	self.pc_dodge = frameforname(self.modelindex, "Dodge");
	self.pc_block = frameforname(self.modelindex, "Block");
	self.pc_punch = frameforname(self.modelindex, "Punch");
	self.pc_slash = frameforname(self.modelindex, "Slash");
	self.pc_stab = frameforname(self.modelindex, "Stab");
	self.pc_smash = frameforname(self.modelindex, "Smash");
	self.pc_archery = frameforname(self.modelindex, "Archery");
	self.pc_casttarget = frameforname(self.modelindex, "CastTarget");
	self.pc_impact = frameforname(self.modelindex, "Impact");
	self.pc_lunge = frameforname(self.modelindex, "Lunge");
};

// Anim_SetClip() (cl_anim.qc) with the frameforname lookup already cached
float(float clip) Pose_SetClip =
{
	if (self.frame == clip)
		return FALSE;
	self.frame = clip;
	self.frame1time = 0;
	return TRUE;
};

// Advance the clip cross-fade on a skipped pose frame, so fades keep their
// wall-clock length (same as TF_Pose). Anim_Update() advances it by frametime
// on pose frames, so the two partition the elapsed time with no double count.
void() Pose_AdvanceBlend =
{
	if (self.ablend_count > 0)
	{
		if (self.ablend_fadelen > 0)
		{
			self.ablend_fade += frametime / self.ablend_fadelen;
			if (self.ablend_fade >= 1)
			{
				self.ablend_fade = 1;
				self.ablend_count = 0;
			}
		}
	}
};

// TRUE when a pose is due this frame at the tier for dist/combat (see header)
float(float dist, float combat) Pose_Due =
{
	float interval;

	// First pose, or the model changed: the skeleton object belongs to the
	// old model, pose now instead of drawing the new model on stale bones
	if (self.ablend_model != self.modelindex)
	{
		self.pose_next = time;
		return TRUE;
	}

	// The player's current target always poses at full rate
	if (lock_on_active)
	{
		if (lock_on_target == self)
		{
			self.pose_next = time;
			return TRUE;
		}
	}

	if (combat)
	{
		// Fighting near the player: full rate, exactly as before. Further
		// out, one tier above the idle rate at the same distance.
		if (dist < 1000)
			interval = 0;
		else if (dist < 1600)
			interval = 1.0 / 30;
		else
			interval = 1.0 / 15;
	}
	else if (dist < 600)
		interval = 1.0 / 60;
	else if (dist < 1000)
		interval = 1.0 / 30;
	else if (dist < 1600)
		interval = 1.0 / 15;
	else
		interval = 1.0 / 10;

	// Well behind the camera and not fighting: nobody can see the pose rate.
	// Bounded by the 10Hz interval, so turning round shows at most a 100ms
	// stale pose. (view_angles yaw like Fountain_PreDraw: VF_ANGLES is not
	// set yet in every predraw path.)
	if (!combat)
	{
		if (dist > 600)
		{
			vector to = self.origin - vPlayerOrigin;
			to_z = 0;
			float hd = vlen(to);
			if (hd > 600)
			{
				makevectors([0, view_angles_y, 0]);
				if ((to * v_forward) < hd * -0.2)
				{
					if (interval < 1.0 / 10)
						interval = 1.0 / 10;
				}
			}
		}
	}

	if (interval <= 0)
	{
		self.pose_next = time;
		return TRUE;
	}

	if (!self.pose_seeded)
	{
		// Pose immediately (no bind-pose flash on spawn), then stagger the
		// phase by entnum so a crowd doesn't rebuild every skeleton on the
		// same frame every interval
		float h = self.entnum * 0.61803;
		h = h - floor(h);
		self.pose_seeded = TRUE;
		self.pose_next = time + interval * (0.5 + h);
		return TRUE;
	}

	if (time < self.pose_next)
	{
		Pose_AdvanceBlend();
		return FALSE;
	}

	self.pose_next = time + interval;
	return TRUE;
};

// Aggroed, or playing a combat clip: bumped a tier (full rate up close)
float() Monster_CombatPose =
{
	if (self.ai_mode == AI_CHASE)
		return TRUE;
	if (self.ai_mode == AI_ATTACK)
		return TRUE;
	if (self.ai_mode == AI_DODGE)
		return TRUE;
	if (self.anistate == ANISTATE_PUNCH)
		return TRUE;
	if (self.anistate == ANISTATE_SLASH)
		return TRUE;
	if (self.anistate == ANISTATE_STAB)
		return TRUE;
	if (self.anistate == ANISTATE_SMASH)
		return TRUE;
	if (self.anistate == ANISTATE_ARCHERY)
		return TRUE;
	if (self.anistate == ANISTATE_CASTTARGET)
		return TRUE;
	if (self.anistate == ANISTATE_BLOCK)
		return TRUE;
	if (self.anistate == ANISTATE_DODGE)
		return TRUE;
	if (self.anistate == ANISTATE_IMPACT)
		return TRUE;
	if (self.anistate == ANISTATE_LUNGE)
		return TRUE;
	return FALSE;
};

// Play an attack clip over exactly one attack cycle (attack_speed). The server fires the hit at
// Attack_HitFraction() of that cycle, which is the same point of the clip the player's own attacks use.
void(float clip) Monster_PlayAttack =
{
	if (self.frame != clip || self.attack_restart)
	{
		self.frame = clip;
		self.frame1time = 0;
		self.attack_restart = FALSE;
	}

	float duration = frameduration(self.modelindex, self.frame);
	float rate = 1;

	if (self.attack_speed > 0)
		rate = duration / self.attack_speed;

	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1; // hold final frame
	else
		self.frame1time += frametime * rate;
};

// Picks the clip (.frame) and advances .frame1time. Blending between clips is done afterwards by Anim_Pose().
void() Monster_Animate =
{
	float speed = 1; // default base speed

	PoseCache_Fill();

	if (self.anistate == ANISTATE_DEATH)
	{
		Pose_SetClip(self.pc_death);
		Anim_PlayOnce(1);
		return;
	}

	// adjust speed by attack stat (block uses it too; dodge plays over its own
	// 0.8s duration instead, see ANISTATE_DODGE below)
	if (self.attack_speed)
	{
		if (self.anistate == ANISTATE_PUNCH) // punch speed (attack_type isn't networked for monsters/allies)
			speed /= self.attack_speed * 0.5;
		else
			speed /= self.attack_speed * 0.75;
	}

	if (self.anistate == ANISTATE_DODGE)
	{
		if (Pose_SetClip(self.pc_dodge))
			sound(self, CHAN_AUTO, "jump.wav", 1, ATTN_NORM);
		// Play the Dodge clip over exactly the server dodge duration (0.8s).
		// It used to scale with attack_speed (speed * 2), so fast weapons finished
		// the 1.667s clip early - a dagger bandit (attack_speed 0.8) was done in
		// ~0.5s and stood frozen in the final pose while still sliding for the
		// remaining ~0.3s of the dodge. The clip's own length sets the rate now.
		Anim_PlayOnce(frameduration(self.modelindex, self.frame) / 0.8);
		return;
	}

	if (self.anistate == ANISTATE_BLOCK)
	{
		Pose_SetClip(self.pc_block);
		Anim_PlayOnce(speed * 1.5);
		return;
	}

	if (self.anistate == ANISTATE_PUNCH)
	{
		Monster_PlayAttack(self.pc_punch);
		return;
	}

	if (self.anistate == ANISTATE_SLASH)
	{
		Monster_PlayAttack(self.pc_slash);
		return;
	}

	if (self.anistate == ANISTATE_STAB)
	{
		if (!Is_Whip(self.main_hand))
			Monster_PlayAttack(self.pc_stab);
		else
			Monster_PlayAttack(Whip_Clip(self, self.attack_restart)); // cl_whip.qc
		return;
	}

	if (self.anistate == ANISTATE_SMASH)
	{
		Monster_PlayAttack(self.pc_smash);
		return;
	}

	if (self.anistate == ANISTATE_ARCHERY)
	{
		Monster_PlayAttack(self.pc_archery);
		return;
	}

	if (self.anistate == ANISTATE_CASTTARGET)
	{
		// Monster spellcast telegraph (Goblin Chief Thorn). Models with a real
		// CastTarget clip use it; the goblin has none transplanted, so it raises
		// the club with the Smash clip stretched over the attack cycle instead.
		if (self.pc_casttarget >= 0)
			Monster_PlayAttack(self.pc_casttarget);
		else
			Monster_PlayAttack(self.pc_smash);
		return;
	}

	if (self.anistate == ANISTATE_IMPACT)
	{
		Pose_SetClip(self.pc_impact);
		Anim_PlayOnce(1);
		return;
	}

	if (self.anistate == ANISTATE_LUNGE)
	{
		// Beast leap (sv_enemy_ai.qc): telegraph+leap+bite+recovery is
		// ~1.5s server-side, so play the whole Lunge clip over 1.5s.
		// Models without a Lunge clip fall back to their bite (Punch).
		float lunge_clip = self.pc_lunge;
		if (lunge_clip < 0)
			lunge_clip = self.pc_punch;
		if (self.frame != lunge_clip || self.attack_restart)
		{
			self.frame = lunge_clip;
			self.frame1time = 0;
			self.attack_restart = FALSE;
		}
		Anim_PlayOnce(frameduration(self.modelindex, self.frame) / 1.5);
		return;
	}

	// Looping clips: these keep running time, as before
	if (self.anistate == ANISTATE_STUNNED)
		self.frame = self.pc_stunned;
	else if (self.anistate == ANISTATE_NONE)
		self.frame = self.pc_idle;
	else if (self.anistate == ANISTATE_RUN)
		self.frame = self.pc_run;

	self.frame1time += frametime;
};

float(void) Monster_PreDraw =
{
//	self.angles_x = 0; // don't show pitch, however server side is fine

	// interpolate stuff first to get proper angles/origin
	entity_interpolate(self);
	self.net_fade = Net_FadeFactor(self, NET_CLASS_DYNAMIC); // fade near the network culling edge

	if (self.net_fade <= 0)
	{
		// Past the culling edge the body isn't drawn. One final
		// Skeleton_ObjectDraw parks the attachments: it is what scales
		// their alpha by net_fade, so skipping it outright would leave a
		// floating weapon/shield at the last visible alpha. After that,
		// no animate/pose work at all until the monster is back in range
		// (frame1time resumes where it froze, at the barely-visible edge).
		if (!self.pose_parked)
		{
			self.pose_parked = TRUE;
			Monster_Animate();
			Skeleton_ObjectDraw();
		}
		return PREDRAW_NEXT;
	}
	self.pose_parked = FALSE;

	// animate every frame (clip time is wall-clock), pose at the tier rate;
	// Skeleton_ObjectDraw blends the pose and places the attachments
	Monster_Animate();
	if (Pose_Due(vlen(self.origin - vPlayerOrigin), Monster_CombatPose()))
		Skeleton_ObjectDraw();

	Vamp_SightPre(); // what has a pulse, in the eyes of the Nightborn (cl_vampire.qc)
	Net_AddEntityFaded(self, self.net_fade);
	Vamp_SightPost();

	return PREDRAW_NEXT;
};
