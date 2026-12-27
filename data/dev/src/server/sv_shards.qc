//
// Potion shards (2026-12-27): found by exploring the overworld, each one once per character
//
// - Vessel Shard: carry one more health potion and one more mana potion (2 at the start, 6 with all four)
// - Essence Shard: both potions restore more (Potion_HealthPart / Potion_ManaPart, enums.qc)
// - .ent entity: classname "potion_shard", shard "0".."9" (which spot, SHARDS in enums.qc says what kind), origin.
//   It drops to the ground below its origin. Walk into it to take it.
// - A character's finds are one bit per spot in .potion_shards (save key POTION_SHARDS, STAT_SHARDS). Whoever has taken a
//   spot's shard isn't sent the entity any more; for everyone else it is still there. Renown keeps them.
//

.float shard; // potion_shard: the spot, 0 .. SHARDS - 1

float(entity viewer, float flags) Shard_SendEntity =
{
	if (viewer.classname == "player") // a demo recording sees them all
	{
		if (!viewer.loggedin || (viewer.potion_shards & Shard_Bit(self.shard)))
			return FALSE;
	}
	if (!Net_InRangeScenery(viewer))
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_SHARD);
	WriteByte(MSG_ENTITY, self.shard);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	return TRUE;
};

void() Shard_Touch =
{
	if (other.classname != "player" || !other.loggedin || other.health <= 0 || other.deadflag != DEAD_NO)
		return;
	if (other.playtest || (other.potion_shards & Shard_Bit(self.shard)))
		return;

	other.potion_shards |= Shard_Bit(self.shard);
	self.SendFlags |= 1; // gone for this player (Shard_SendEntity), a resend for the others

	sound(other, CHAN_AUTO, "levelup.wav", 0.8, ATTN_NORM);
	if (Shard_IsVessel(self.shard))
	{
		centerprint(other, sprintf("Vessel Shard\nYou can now carry %g of each potion.\n", Potion_Cap(other.potion_shards)));
		EventLog(other, sprintf("^3Vessel Shard found:^7 %g health and %g mana potions fit in your bags\n", Potion_Cap(other.potion_shards), Potion_Cap(other.potion_shards)));
	}
	else
	{
		centerprint(other, sprintf("Essence Shard\nHealth Potions now restore %g%%, Mana Potions %g%%.\n", Potion_HealthPart(other.potion_shards) * 100, Potion_ManaPart(other.potion_shards) * 100));
		EventLog(other, sprintf("^3Essence Shard found:^7 health potions %g%%, mana potions %g%%\n", Potion_HealthPart(other.potion_shards) * 100, Potion_ManaPart(other.potion_shards) * 100));
	}

	entity me = self;
	self = other;
	CSEv_Player_SaveChar(self, 0); // straight away: it can't be found again
	self = me;
};

void() potion_shard =
{
	if (self.shard < 0 || self.shard >= SHARDS || self.shard != floor(self.shard))
	{
		dprint(sprintf("^1potion_shard: no such shard %g\n", self.shard));
		remove(self);
		return;
	}
	setsize(self, [-20, -20, 0], [20, 20, 56]);
	self.solid = SOLID_TRIGGER;
	self.movetype = MOVETYPE_NONE;
	droptofloor();
	setorigin(self, self.origin);
	self.touch = Shard_Touch;
	self.SendEntity = Shard_SendEntity;
	self.SendFlags = 1;
	self.modelindex = 1; // something to send: the client picks the model (cl_shards.qc)
	self.pvsflags = PVSF_IGNOREPVS;
};
