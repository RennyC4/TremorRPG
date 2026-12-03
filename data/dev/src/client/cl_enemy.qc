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

	if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
		rate /= 2; // fix minimap on animation speed

	if (self.frame1time >= duration - 0.1)
		self.frame1time = duration - 0.1; // hold final frame
	else
		self.frame1time += frametime * rate;
};

void() Monster_Animate =
{
	float speed = 1; // default base speed
	float duration = frameduration(self.modelindex, self.frame);

	if (self.anistate == ANISTATE_DEATH)
	{
		if (self.frame != (self.frame = frameforname(self.modelindex, "Death")))
			self.frame1time = 0; // reset timestamp
		self.frame = frameforname(self.modelindex, "Death");

		if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
			speed /= 2; // fix minimap on animation speed

		if (self.frame1time >= duration - 0.1)
			self.frame1time = self.frame1time; // hold
		else
			self.frame1time += frametime * speed;
		return;
	}

	// adjust speed by attack stat
	if (self.attack_speed)
	{
		if (self.anistate == ANISTATE_PUNCH) // punch speed (attack_type isn't networked for monsters/allies)
			speed /= self.attack_speed * 0.5;
		else
			speed /= self.attack_speed * 0.75;
	}

	speed *= frametime;

	if (self.anistate == ANISTATE_DODGE)
	{
		if (self.frame != (self.frame = frameforname(self.modelindex, "Dodge")))
		{
			self.frame1time = 0; // reset timestamp
			sound(self, CHAN_AUTO, "jump.wav", 1, ATTN_NORM);
		}
		self.frame = frameforname(self.modelindex, "Dodge");

		if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
			speed /= 2; // fix minimap on animation speed

		if (self.frame1time >= duration - 0.1)
			self.frame1time = self.frame1time; // hold
		else
			self.frame1time += (speed * 2);
		return;
	}
	
	if (self.anistate == ANISTATE_BLOCK)
	{
		if (self.frame != (self.frame = frameforname(self.modelindex, "Block")))
			self.frame1time = 0; // reset timestamp
		self.frame = frameforname(self.modelindex, "Block");

		if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
			speed /= 2; // fix minimap on animation speed

		if (self.frame1time >= duration - 0.1)
			self.frame1time = self.frame1time; // hold
		else
			self.frame1time += (speed * 1.5);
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

	speed = 1; // reset speed after attacking animations

	if (self.anistate == ANISTATE_STUNNED)
		self.frame = frameforname(self.modelindex, "Stunned");
	
	if (self.anistate == ANISTATE_IMPACT)
	{
		if (self.frame != frameforname(self.modelindex, "Impact"))
		{
			self.frame1time = 0;
			self.frame = frameforname(self.modelindex, "Impact");
		}
		speed *= frametime;

		if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
			speed /= 2; // fix minimap on animation speed

        if (self.frame1time >= duration - 0.1) // Switch frame at the end
            self.frame1time = duration - 0.1;

		self.frame1time += speed;
		self.frame2time = self.frame1time;
		return;
	}

	if (autocvar_minimap == "full" && substring(world.model, -3, 3) == "hmp")
		speed /= 2; // fix minimap on animation speed

	if (self.anistate == ANISTATE_NONE)
		self.frame = frameforname(self.modelindex, "Idle");
	if (self.anistate == ANISTATE_RUN)
		self.frame = frameforname(self.modelindex, "Run");

	speed = (speed * frametime);

	self.frame1time += speed;
	self.frame2time += speed;
	//print (ftos(frameduration(self.modelindex,self.frame)), "\n");
};

float(void) Monster_PreDraw =
{
//	self.angles_x = 0; // don't show pitch, however server side is fine

	// interpolate stuff first to get proper angles/origin
	entity_interpolate(self);
	// animate and set objects after to get correct bone origins/angles
	Monster_Animate();
	Skeleton_ObjectDraw();

	addentity(self);
	
	return PREDRAW_NEXT;
};