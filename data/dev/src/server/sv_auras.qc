// Neutral Magic spells: party auras and Aegis of Dawn (2026-12-27). What they do: sh_auras.qc.
//
// Hooks: Aura_Bonus in Jewel_Bonus and Aegis_Absorb / Aegis_Hurt in DoDamage (sv_combat.qc), Aura_Frame in PlayerPostThink_Game
// (sv_player.qc), Aura_Clear on death and logout, Aura_Save / Aura_Load (sv_saveload.qc).

.float aura_end[AURAS + 1];     // when each aura runs out, 0 = none
.string aura_by[AURAS + 1];     // who cast it (one aura per caster)
.float aura_count;              // running ones, so Jewel_Bonus is free without any
.float aura_dirty;              // the client's list is out of date
.float aura_next;               // next look at the timers
.float aura_glow;               // next shimmer
.float aura_turn;               // which one shimmers next

.float aegis_end;
.float aegis_amount;            // what one ward takes, fixed when the spell is cast
.string aegis_by;
.float aegis_next;              // no new ward before this
.float ward_left;               // damage the ward can still take
.float ward_end;

var float PART_AURA[AURAS + 1];
var float PART_AEGIS;
var float PART_WARD;

void() Aura_Precache = // worldspawn
{
	PART_AURA[AURA_MIGHT] = particleeffectnum("aura_might");
	PART_AURA[AURA_WISDOM] = particleeffectnum("aura_wisdom");
	PART_AURA[AURA_LIFE] = particleeffectnum("aura_life");
	PART_AURA[AURA_STONE] = particleeffectnum("aura_stone");
	PART_AURA[AURA_KINGS] = particleeffectnum("aura_kings");
	PART_AEGIS = particleeffectnum("aegis_cast");
	PART_WARD = particleeffectnum("aegis_ward");
	precache_sound("magic/aura.wav");
	precache_sound("magic/aegis.wav");
	precache_sound("magic/ward.wav");
};

float(entity p, float effect) Aura_Bonus =
{
	float i;
	float total = 0;
	if (!p.aura_count)
		return 0;
	for (i = 1; i <= AURAS; i++)
	{
		if (p.aura_end[i] > time)
			total += Aura_Effect(i, effect) * Vamp_AuraMul(p, p.aura_by[i]); // other people's blessings sit badly on the Nightborn (sv_vampire.qc)
	}
	return total;
};

void(entity p) Aura_Recount =
{
	float i;
	p.aura_count = 0;
	for (i = 1; i <= AURAS; i++)
	{
		if (p.aura_end[i] > time)
			p.aura_count++;
		else
			p.aura_end[i] = 0;
	}
	p.aura_dirty = TRUE;
};

void(entity p) Aura_Clear = // death, character reset
{
	float i;
	for (i = 1; i <= AURAS; i++)
	{
		p.aura_end[i] = 0;
		p.aura_by[i] = "";
	}
	p.aura_count = 0;
	p.aegis_end = 0;
	p.aegis_next = 0;
	p.aegis_amount = 0;
	p.aegis_by = "";
	p.ward_left = 0;
	p.ward_end = 0;
	p.aura_dirty = TRUE;
};

// byte aura count, then per aura: byte aura, float seconds left; float Aegis seconds left
void(entity p) Aura_Send =
{
	float i;
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_AURAS);
	WriteByte(MSG_MULTICAST, p.aura_count);
	for (i = 1; i <= AURAS; i++)
	{
		if (p.aura_end[i] <= 0)
			continue;
		WriteByte(MSG_MULTICAST, i);
		WriteFloat(MSG_MULTICAST, max(0, p.aura_end[i] - time));
	}
	WriteFloat(MSG_MULTICAST, max(0, p.aegis_end - time));
	multicast(p.origin, MULTICAST_ONE_R);
	p.aura_dirty = FALSE;
};

void(entity p, float aura, float duration) Aura_Give =
{
	float i;
	for (i = 1; i <= AURAS; i++) // this caster's last one makes room
	{
		if (i == aura || p.aura_by[i] != self.netname)
			continue;
		p.aura_end[i] = 0;
		p.aura_by[i] = "";
	}
	// somebody else's longer one of the same kind is kept
	if (p.aura_end[aura] < time + duration)
	{
		p.aura_end[aura] = time + duration;
		p.aura_by[aura] = self.netname;
	}
	Aura_Recount(p);
	p.aura_glow = time + 1.5;
	pointparticles(PART_AURA[aura], p.origin);
	pointparticles(PART_AURA[aura], p.origin);
	if (p != self)
		EventLog(p, sprintf("^6%s:^7 blessed by %s", Aura_Name(aura), self.netname));
};

// self casts
void(float aura) Cast_Aura =
{
	entity pl;
	float others = 0;
	float duration = min(AURA_TIME_MAX, AURA_TIME + self.skill_neutralmagic * AURA_TIME_SKILL);

	for (pl = world; (pl = find(pl, classname, "player")); )
	{
		if (!pl.loggedin || pl.health <= 0 || pl.deadflag != DEAD_NO)
			continue;
		if (pl != self)
		{
			if (!Party_SameParty(self, pl))
				continue;
			if (vlen(pl.origin - self.origin) > AURA_RANGE)
				continue;
			others++;
		}
		Aura_Give(pl, aura, duration);
	}
	sound(self, CHAN_AUTO, "magic/aura.wav", 1, ATTN_NORM);
	EventLog(self, sprintf("^6%s: ^2%g min %g sec%s", Aura_Name(aura), floor(duration / 60), duration % 60,
		others ? sprintf("^7, %g in your party", others) : ""));
};

// self casts it on the friendly player they are looking at, else on themselves
void(vector ang) Cast_Aegis =
{
	entity targ = self;
	entity pl;

	makevectors(ang ? ang : self.v_angle);
	vector eye = self.origin + '0 0 32';
	traceline(eye, eye + v_forward * AEGIS_RANGE, MOVE_NORMAL, self);
	if (trace_ent.classname == "player")
	{
		if (trace_ent.loggedin && trace_ent.health > 0 && trace_ent.deadflag == DEAD_NO)
		{
			// not on somebody you could be fighting
			if (Party_SameParty(self, trace_ent) || !self.pvp || !trace_ent.pvp)
			{
				if (!Spar_CanFight(self, trace_ent))
					targ = trace_ent;
			}
		}
	}

	for (pl = world; (pl = find(pl, classname, "player")); ) // one at a time per caster
	{
		if (pl.aegis_end > time && pl.aegis_by == self.netname && pl != targ)
		{
			pl.aegis_end = 0;
			pl.aura_dirty = TRUE;
		}
	}

	float duration = AEGIS_TIME + self.skill_neutralmagic * AEGIS_TIME_SKILL;
	targ.aegis_end = time + duration;
	targ.aegis_by = self.netname;
	targ.aegis_amount = ceil(AEGIS_ABSORB + self.skill_neutralmagic * AEGIS_ABSORB_SKILL + targ.max_health * AEGIS_ABSORB_HP);
	targ.aura_dirty = TRUE;

	pointparticles(PART_AEGIS, targ.origin);
	sound(targ, CHAN_AUTO, "magic/aegis.wav", 1, ATTN_NORM);
	EventLog(self, sprintf("^6%s%s: ^2%g sec^7, wards of %g", AEGIS_NAME, (targ != self) ? strcat(" on ", targ.netname) : "", floor(duration), targ.aegis_amount));
	if (targ != self)
		EventLog(targ, sprintf("^6%s:^7 cast on you by %s", AEGIS_NAME, self.netname));
};

// What is left of 'damage' after p's ward (DoDamage)
float(entity p, float damage) Aegis_Absorb =
{
	float took;
	if (p.ward_left <= 0 || p.ward_end <= time)
		return damage;
	took = min(p.ward_left, damage);
	p.ward_left -= took;
	pointparticles(PART_WARD, p.origin);
	EventLog(p, sprintf("^3Your ward takes %g damage", ceil(took)));
	return damage - took;
};

// p was just hurt: the Aegis answers with a ward against the next blows
void(entity p) Aegis_Hurt =
{
	if (p.aegis_end <= time || p.aegis_next > time || p.health <= 0)
		return;
	p.ward_left = p.aegis_amount;
	p.ward_end = p.aegis_next = time + AEGIS_WARD_TIME;
	pointparticles(PART_WARD, p.origin);
	sound(p, CHAN_AUTO, "magic/ward.wav", 0.8, ATTN_NORM);
};

// Every frame of a player in the world: timers, the client's list, the shimmer at their feet
void(entity p) Aura_Frame =
{
	float i, k;

	if (p.aura_next <= time)
	{
		p.aura_next = time + 0.5;
		for (i = 1; i <= AURAS; i++)
		{
			if (p.aura_end[i] > 0 && p.aura_end[i] <= time)
			{
				EventLog(p, sprintf("^8%s fades", Aura_Name(i)));
				p.aura_by[i] = "";
				Aura_Recount(p);
			}
		}
		if (p.aegis_end > 0 && p.aegis_end <= time)
		{
			p.aegis_end = 0;
			p.aura_dirty = TRUE;
			EventLog(p, sprintf("^8%s fades", AEGIS_NAME));
		}
	}
	if (p.aura_dirty)
		Aura_Send(p);

	// One small burst every 3 seconds for everyone who can see them, whatever number of auras. None while sneaking.
	if (p.aura_count > 0 && p.aura_glow <= time && !p.crouch)
	{
		p.aura_glow = time + 3;
		for (k = 0; k < AURAS; k++)
		{
			p.aura_turn = p.aura_turn % AURAS + 1;
			if (p.aura_end[p.aura_turn] > time)
			{
				pointparticles(PART_AURA[p.aura_turn], p.origin);
				break;
			}
		}
	}
};
