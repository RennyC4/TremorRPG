//
// Monster animation handler
//

// Play an attack clip over exactly one attack cycle (attack_speed). The server fires the hit at
// Attack_HitFraction() of that cycle, which is the same point of the clip the player's own attacks use.
void(string clipname) Monster_PlayAttack =
{
	float clip = frameforname(self.modelindex, clipname);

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

	if (self.anistate == ANISTATE_DEATH)
	{
		Anim_SetClip("Death");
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
		if (Anim_SetClip("Dodge"))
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
		Anim_SetClip("Block");
		Anim_PlayOnce(speed * 1.5);
		return;
	}

	if (self.anistate == ANISTATE_PUNCH)
	{
		Monster_PlayAttack("Punch");
		return;
	}

	if (self.anistate == ANISTATE_SLASH)
	{
		Monster_PlayAttack("Slash");
		return;
	}

	if (self.anistate == ANISTATE_STAB)
	{
		Monster_PlayAttack("Stab");
		return;
	}

	if (self.anistate == ANISTATE_SMASH)
	{
		Monster_PlayAttack("Smash");
		return;
	}

	if (self.anistate == ANISTATE_ARCHERY)
	{
		Monster_PlayAttack("Archery");
		return;
	}

	if (self.anistate == ANISTATE_CASTTARGET)
	{
		// Monster spellcast telegraph (Goblin Chief Thorn). Models with a real
		// CastTarget clip use it; the goblin has none transplanted, so it raises
		// the club with the Smash clip stretched over the attack cycle instead.
		if (frameforname(self.modelindex, "CastTarget") >= 0)
			Monster_PlayAttack("CastTarget");
		else
			Monster_PlayAttack("Smash");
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
		self.frame = frameforname(self.modelindex, "Run");

	self.frame1time += frametime;
};

float(void) Monster_PreDraw =
{
//	self.angles_x = 0; // don't show pitch, however server side is fine

	// interpolate stuff first to get proper angles/origin
	entity_interpolate(self);
	self.net_fade = Net_FadeFactor(self, NET_CLASS_DYNAMIC); // fade near the network culling edge
	// animate and set objects after to get correct bone origins/angles (Skeleton_ObjectDraw blends the pose)
	Monster_Animate();
	Skeleton_ObjectDraw();

	Net_AddEntityFaded(self, self.net_fade);

	return PREDRAW_NEXT;
};
