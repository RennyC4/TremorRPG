//
// Ally animation handler
//
// Pose rate tiers + cached clip indices: see cl_enemy.qc (Pose_Due,
// PoseCache_Fill). Ally_Animate() runs every frame so clip time stays
// wall-clock; Anim_Pose() (the skel_build work) is capped by distance,
// with combat clips bumped a tier and full rate under 1000u in combat.
//

.float ally_walk; // patrolling: Walk clip instead of Run, sent with the animation byte (ALLY_ANIM_WALK, cl_main.qc)

// Combat clip playing: bumped a pose tier (full rate up close)
float() Ally_CombatPose =
{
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
	if (self.anistate == ANISTATE_BLOCK)
		return TRUE;
	if (self.anistate == ANISTATE_IMPACT)
		return TRUE;
	return FALSE;
};

// Play an attack clip over exactly one server attack cycle (attack_speed).
// Keep the final frame visible until the server changes the animation state.
void(float clip) Ally_PlayAttack =
{
	if (self.frame != clip)
	{
		self.frame = clip;
		self.frame1time = 0;
	}

	float duration = frameduration(self.modelindex, self.frame);
	float rate = 1;

	if (self.attack_speed > 0)
		rate = duration / self.attack_speed;

	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1;
	else
		self.frame1time += frametime * rate;
};

// Picks the clip (.frame) and advances .frame1time. Blending between clips is done afterwards by Anim_Pose().
void() Ally_Animate =
{
	float speed = 1; // default base speed

	PoseCache_Fill();

	if (self.anistate == ANISTATE_DEATH)
	{
		Pose_SetClip(self.pc_death);
		Anim_PlayOnce(1);
		return;
	}

	// adjust speed by attack stat (block uses it too)
	if (self.attack_speed)
	{
		if (self.anistate == ANISTATE_PUNCH) // punch speed (attack_type isn't networked for monsters/allies)
			speed /= self.attack_speed * 0.5;
		else
			speed /= self.attack_speed * 0.75;
	}

	if (self.anistate == ANISTATE_BLOCK)
	{
		Pose_SetClip(self.pc_block);
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_PUNCH)
	{
		Ally_PlayAttack(self.pc_punch);
		return;
	}

	if (self.anistate == ANISTATE_SLASH)
	{
		Ally_PlayAttack(self.pc_slash);
		return;
	}

	if (self.anistate == ANISTATE_STAB)
	{
		Ally_PlayAttack(self.pc_stab);
		return;
	}

	if (self.anistate == ANISTATE_SMASH)
	{
		Ally_PlayAttack(self.pc_smash);
		return;
	}

	if (self.anistate == ANISTATE_ARCHERY)
	{
		Ally_PlayAttack(self.pc_archery);
		return;
	}

	if (self.anistate == ANISTATE_IMPACT)
	{
		Pose_SetClip(self.pc_impact);
		Anim_PlayOnce(1);
		return;
	}

	// Looping clips: these keep running time, as before
	if (self.anistate == ANISTATE_STUNNED)
		self.frame = self.pc_stunned;
	else if (self.anistate == ANISTATE_NONE)
		self.frame = self.pc_idle;
	else if (self.anistate == ANISTATE_RUN)
	{
		// Patrolling: Walk clip (models without one run)
		if (self.ally_walk)
		{
			if (self.pc_walk >= 0)
				self.frame = self.pc_walk;
			else
				self.frame = self.pc_run;
		}
		else
			self.frame = self.pc_run;
	}

	self.frame1time += frametime;
};

float(void) Ally_PreDraw =
{
	// interpolate stuff first to get proper angles/origin
	entity_interpolate(self);

	float fade = Net_FadeFactor(self, NET_CLASS_DYNAMIC); // fade near the network culling edge
	if (fade <= 0)
		return PREDRAW_NEXT; // past the edge: body isn't drawn, no animate/pose work (no attachments to park, unlike monsters)

	// animate every frame (clip time is wall-clock), blend the pose at the
	// tier rate (this also gives allies a skeleton object)
	Ally_Animate();
	if (Pose_Due(vlen(self.origin - vPlayerOrigin), Ally_CombatPose()))
		Anim_Pose(self);

	// Allies have swords + shields already on their model (TODO: Remove them?)
	//Skeleton_ObjectDraw();

	Net_AddEntityFaded(self, fade);

	return PREDRAW_NEXT;
};
