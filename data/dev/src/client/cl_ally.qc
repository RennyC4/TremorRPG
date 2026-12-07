//
// Ally animation handler
//

.float ally_walk; // patrolling: Walk clip instead of Run, sent with the animation byte (ALLY_ANIM_WALK, cl_main.qc)

// Picks the clip (.frame) and advances .frame1time. Blending between clips is done afterwards by Anim_Pose().
void() Ally_Animate =
{
	float speed = 1; // default base speed

	if (self.anistate == ANISTATE_DEATH)
	{
		Anim_SetClip("Death");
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
		Anim_SetClip("Block");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_PUNCH)
	{
		Anim_SetClip("Punch");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_SLASH)
	{
		Anim_SetClip("Slash");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_STAB)
	{
		Anim_SetClip("Stab");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_SMASH)
	{
		Anim_SetClip("Smash");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_ARCHERY)
	{
		Anim_SetClip("Archery");
		Anim_PlayOnce(speed);
		return;
	}

	if (self.anistate == ANISTATE_IMPACT)
	{
		Anim_SetClip("Impact");
		Anim_PlayOnce(1);
		return;
	}

	// Looping clips: these keep running time, as before
	if (self.anistate == ANISTATE_STUNNED)
		self.frame = frameforname(self.modelindex, "Stunned");
	else if (self.anistate == ANISTATE_NONE)
		self.frame = frameforname(self.modelindex, "Idle");
	else if (self.anistate == ANISTATE_RUN)
	{
		// Patrolling: Walk clip (models without one run)
		float walkclip = -1;
		if (self.ally_walk)
			walkclip = frameforname(self.modelindex, "Walk");

		if (walkclip >= 0)
			self.frame = walkclip;
		else
			self.frame = frameforname(self.modelindex, "Run");
	}

	self.frame1time += frametime;
};

float(void) Ally_PreDraw =
{
	// interpolate stuff first to get proper angles/origin
	entity_interpolate(self);

	// animate, then blend the pose (this also gives allies a skeleton object)
	Ally_Animate();
	Anim_Pose(self);

	// Allies have swords + shields already on their model (TODO: Remove them?)
	//Skeleton_ObjectDraw();

	Net_AddEntityFaded(self, Net_FadeFactor(self, NET_CLASS_DYNAMIC)); // fade near the network culling edge

	return PREDRAW_NEXT;
};
