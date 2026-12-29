//
// The Nightborn come to the old world (2026-12-28). Story: Quazzon's first quests in Elderfen, claude/dracula-plan.md.
//
// - Overworld only, at night only. A few thralls and blood bats stand up out of the ground, off the roads, near towns, ruins and old graves.
//   They creep towards whoever is near, hunt until dawn, and burn up in the first light.
// - Nothing to place in an .ent file: the places are the table below (picked by a script: free level ground, 2500 and more from every
//   bonfire, outside the towns and the beginners' first fields, 380 and more off the roads). Never more than NB_MAX alive in the whole world,
//   and only where a player is near.
// - They are ordinary monsters (set_monster) with health, blows, experience and gold from the same formulas as all others
//   (dev/tools/terrain/high_lands.py MON, dev/tools/balance/rewards.py), so the rest of the game needs to know nothing about them.
//   They are made when they rise and removed when they are ash.
// - They fear fire: they never come closer to a bonfire than NB_FIRE, and one that is chasing somebody turns back there.
// - ids: night_bat, night_thrall (below level 20), night_elder (from 20 on), night_nell (one farmer's daughter, for quest night_03_daughter).
//
//   cvar tremor_nightborn   0 = none, 1 = on, 2 = as if it were always night (testing)
//

#define NB_MAX 14           // alive at once, Nell not counted
#define NB_NEAR 2600        // a player this near wakes a place ...
#define NB_CLOSE 520        // ... but nobody closer than this, nobody should see one pop up in their face
#define NB_FAR 5200         // nobody this near for NB_LONELY seconds: gone again
#define NB_LONELY 25
#define NB_AGAIN 110        // seconds before an emptied place stirs again
#define NB_FIRE 2500        // no home closer to a bonfire than this
#define NB_FEAR 1500        // no hunting closer than this
#define NB_CREEP 1.2        // seconds between two looks at where the prey is
#define NB_BURN 0.17        // of its health a second, once the light has it

#define NB_BAT 0
#define NB_THRALL 1
#define NB_NELL 2

// where, lowest level first
//    0  level  5  fields south of the mill
//    1  level  5  west bank
//    2  level  6  west bank
//    3  level  6  north bank, by the caves
//    4  level  8  meadows south-east of Elderfen
//    5  level  8  Heartwood
//    6  level  9  meadows south-east of Elderfen
//    7  level 10  standing stones south of Heartwood
//    8  level 11  Heartwood
//    9  level 12  lake shore
//   10  level 17  Longwater
//   11  level 17  Sunken Reach, the drowned houses
//   12  level 18  Drover road
//   13  level 19  Sunken Reach, the drowned houses
//   14  level 19  Highlands, the ruins
//   15  level 20  Mire, the coast
//   16  level 20  Mire, the coast
//   17  level 20  Highlands, the ring of stones
//   18  level 21  Reach, the falls
//   19  level 21  Reach, the falls
//   20  level 21  Highlands, the old house
//   21  level 22  Mire, the ruins
//   22  level 25  Dunewatch, the obelisk
//   23  level 26  Frosthaven, below the wall
//   24  level 26  Frosthaven, the way up
//   25  level 26  Frosthaven, south trees
//   26  level 26  Dunewatch, east dunes
//   27  level 26  Dunewatch, the obelisk
//   28  level 27  Dunewatch, south
//   29  level 28  Sunscar, the north oasis
//   30  level 45  Greymoor, the barrow
//   31  level 45  Greymoor, the barrow
//   32  level 45  Greymoor, the last stones
//   33  level 45  Greymoor, the last stones
#define NB_SPOTS 34
vector nb_spot[NB_SPOTS] =
{
	'-2040 -7088 406',
	'-6064 -5496 58',
	'-6808 -4112 55',
	'1072 5088 101',
	'2480 -6848 160',
	'8304 -472 225',
	'3072 -5232 326',
	'5584 -6920 306',
	'6960 392 59',
	'3360 9168 108',
	'10992 2928 68',
	'16568 -3952 251',
	'-6528 -10120 146',
	'18144 -3904 72',
	'-17072 13344 532',
	'22616 -10712 74',
	'23688 -12472 52',
	'-23536 13752 84',
	'19704 -136 91',
	'21416 1176 31',
	'-16176 17376 55',
	'20088 -7872 79',
	'-21048 -8672 181',
	'12240 14408 192',
	'18456 14120 187',
	'13696 10384 192',
	'-14552 -9104 154',
	'-20000 -7400 175',
	'-18032 -13848 86',
	'-14120 376 178',
	'-1152 23880 374',
	'816 22880 299',
	'4816 21872 658',
	'2880 22520 450'
};
float nb_spot_level[NB_SPOTS] = {5, 5, 6, 6, 8, 8, 9, 10, 11, 12, 17, 17, 18, 19, 19, 20, 20, 20, 21, 21, 21, 22, 25, 26, 26, 26, 26, 26, 27, 28, 45, 45, 45, 45};
#define NB_NELL_ORG '-1074 -6659 171'

float nb_spot_next[NB_SPOTS]; // this place sleeps until then
float nb_spot_busy[NB_SPOTS]; // some of its last lot are still up
float nb_spot_off[NB_SPOTS];  // somebody has put a bonfire near it since
float nb_night;
float nb_alive;               // counted every look
float nb_next_nell;
#define NB_FIRES 48
vector nb_fire[NB_FIRES];
float nb_fires;
var float autocvar_tremor_nightborn = 1;

.float nb_kind;        // NB_* + 1, 0 = no nightborn
.float nb_place;
.float nb_creep;
.float nb_lonely;      // since when nobody is near
.float nb_dawn;        // the hour's light reaches this one so much later
.float nb_burning;     // since when
.float nb_puff;
.float nb_tick;

void() Nightborn_BurnThink;

// ---- where they may be
float(vector org) Nightborn_InTown =
{
	string zn;
	if (org_x > -3830 && org_x < -560 && org_y > -3300 && org_y < -920) // Elderfen has a brush zone, no coordinates
		return TRUE;
	zn = CoordZone_At(org);
	if (zn == "Dunewatch" || zn == "Frosthaven" || zn == "Aetherion")
		return TRUE;
	return FALSE;
};

float(vector org, float dist) Nightborn_FireNear =
{
	float i;
	vector d;
	for (i = 0; i < nb_fires; i++)
	{
		d = nb_fire[i] - org;
		d_z = 0;
		if (d * d < dist * dist)
			return TRUE;
	}
	return FALSE;
};

// ---- numbers. health and hit at level 26, scaled as in high_lands.py; experience and gold as in balance/rewards.py (ordinary monster of the world)
float(float lev) Nightborn_GoldAt =
{
	if (lev <= 5) return 6 + (lev - 1) * 1.5;
	if (lev <= 10) return 12 + (lev - 5) * 2.4;
	if (lev <= 15) return 24 + (lev - 10) * 4;
	if (lev <= 20) return 44 + (lev - 15) * 3.6;
	if (lev <= 25) return 62 + (lev - 20) * 6.6;
	if (lev <= 30) return 95 + (lev - 25) * 8;
	if (lev <= 35) return 135 + (lev - 30) * 11;
	if (lev <= 42) return 190 + (lev - 35) * 10;
	return 260 + (lev - 42) * 11.25;
};

void(entity e, float hp, float hit, float purse) Nightborn_Numbers =
{
	float r, eff, xp, gp, lev = e.level;
	r = lev / 26;
	e.max_health = rint(hp * pow(r, 1.3));
	hit = hit * pow(r, 1.15);
	e.attack_power_min = rint(hit * 0.85);
	e.attack_power_max = rint(hit * 1.15);
	eff = pow(e.max_health / (11 * lev), 0.8) * pow(hit / e.attack_speed / (1.9 * lev), 0.3);
	xp = 115 * (2 * lev - 1) / min(3 + 1.4 * lev, 14 + 0.5 * (lev - 8)) * eff / 0.86;
	e.exp = rint(xp);
	e.exp_min = rint(xp * 0.72);
	gp = Nightborn_GoldAt(lev) * pow(eff, 0.7) * purse / 0.8;
	e.gold = max(2, rint(gp));
	e.gold_min = max(1, rint(gp * 0.6));
};

// ---- dying: the ordinary death with its chest, then ash
void() Nightborn_Ash =
{
	pointparticles(particleeffectnum("night_ash"), self.origin + '0 0 10');
	sound(self, CHAN_AUTO, "magic/fireball_explode.wav", 0.25, ATTN_IDLE);
	self.think = sub_remove;
	self.nextthink = time + 0.05;
};

void() Nightborn_Death = // th_die
{
	monster_death();
	self.think = Nightborn_Ash; // instead of getting up again
	self.nextthink = time + (self.nb_burning ? 2.2 : 14);
	if (self.nb_kind == NB_NELL + 1)
		nb_next_nell = time + 45; // somebody else may be looking for her
	else
		nb_spot_next[self.nb_place] = max(nb_spot_next[self.nb_place], time + NB_AGAIN);
};

// ---- rising
float(vector org, float kind, float lev, float place) Nightborn_Rise = // FALSE: something stands there
{
	entity e, oself = self;

	tracebox(org + '0 0 40', '-16 -16 0', '16 16 56', org - '0 0 200', MOVE_NORMAL, world);
	if (trace_startsolid || trace_fraction >= 1)
		return FALSE;
	org = trace_endpos;
	if (pointcontents(org + '0 0 12') == CONTENT_WATER)
		return FALSE;

	e = spawn();
	self = e;
	e.nb_kind = kind + 1;
	e.nb_place = place;
	e.level = max(1, lev);
	setorigin(e, org + '0 0 2');
	e.angles = [0, random() * 360, 0];
	e.gender = (random() < 0.5) ? "Male" : "Female";
	e.turn_speed = 30;
	e.canbackstab = 1;
	e.sight_range = 620;
	e.ai_move_dist = 420;
	e.ai_leash_dist = 1000;
	e.respawn_finished = 3600; // never used: Nightborn_Death
	e.nb_dawn = random() * 0.4;
	if (kind == NB_BAT)
	{
		e.displayname = "Blood Bat";
		e.monster_id = "night_bat";
		e.model = "models/bat_dusk.glb";
		e.loottable = "night_bat";
		e.noise = "monsters/duskbat_sight1.wav";
		e.noise1 = "monsters/duskbat_attack1.wav";
		e.noise2 = "monsters/duskbat_pain1.wav";
		e.noise3 = "monsters/duskbat_death1.wav";
		e.attack_type = 0;
		e.attack_speed = 1.1;
		e.attack_length = 60;
		e.speed = 29;
		e.dodge_chance = 0.2;
		e.dodge_style = 1;
		e.fire_vuln = 1.5;
		Nightborn_Numbers(e, 190, 60, 0.5);
	}
	else
	{
		e.displayname = (lev < 20) ? "Thrall" : "Elder Thrall";
		e.monster_id = (lev < 20) ? "night_thrall" : "night_elder";
		e.model = (e.gender == "Male") ? "models/vamp_thrall_m.glb" : "models/vamp_thrall_f.glb";
		e.loottable = e.monster_id;
		e.noise = "monsters/thrall_sight1.wav";
		e.noise1 = "monsters/thrall_attack1.wav";
		e.noise2 = "monsters/thrall_pain1.wav";
		e.noise3 = "monsters/thrall_death1.wav";
		e.attack_type = 0;
		e.attack_speed = 1.5;
		e.attack_length = 62;
		e.speed = (lev < 20) ? 23 : 26;
		e.dodge_chance = (lev < 20) ? 0 : 0.12;
		e.fire_vuln = 2;
		Nightborn_Numbers(e, 285, 84, 1);
		if (kind == NB_NELL)
		{
			e.displayname = "Nell Barley";
			e.monster_id = e.loottable = "night_nell";
			e.gender = "Female";
			e.model = "models/vamp_thrall_f.glb";
			e.speed = 20;
			e.sight_range = 420;
			Nightborn_Numbers(e, 700, 78, 1);
		}
	}
#ifdef VK_BAT // the Blood Fever (sv_vampire.qc): they bite like their cousins in the Duskmarch
	e.vamp_kind = (kind == NB_BAT) ? VK_BAT : VK_THRALL;
#endif
	set_monster();
	e.th_die = Nightborn_Death;
	e.alpha = 1;
	e.nb_creep = time + 2 + random();
	e.ai_spot_finished = time + 1.5; // gets up first, then looks round
	pointparticles(particleeffectnum("night_rise"), e.origin + '0 0 4');
	sound(e, CHAN_VOICE, e.noise, 0.6, ATTN_IDLE);
	self = oself;
	return TRUE;
};

// ---- the first light
void(entity e) Nightborn_Kindle =
{
	entity oself = self;
	e.nb_burning = time;
	self = e;
	Monster_CancelCast(0);
	Monster_CancelLunge(0);
	Monster_Voice(e, 2);
	self = oself;
	e.enemy = e.oldenemy = e.goalentity = world;
	e.blocking = FALSE;
	e.ai_dodge = FALSE;
	e.stagger_finished = 0;
	e.melee_finished = 0;
	e.godmode_finished = 0;
	e.ai_attacktriggered = TRUE;
	e.takedamage = DAMAGE_AIM;
	e.alpha = 1;
	e.effects &= ~EF_ADDITIVE;
	e.movetype = MOVETYPE_STEP;
	e.onfire_finished = 0; // its own fire from here on
	e.nb_puff = 0;
	e.nb_creep = 0;
	e.nb_tick = time + 0.5;
	e.ai_mode = AI_IDLE;
	sound(e, CHAN_AUTO, "magic/fireball_cast.wav", 0.7, ATTN_NORM);
	e.think = Nightborn_BurnThink;
	e.nextthink = time + 0.1;
};

void() Nightborn_BurnThink = // runs from the sun, which rises in the east, and does not get far
{
	if (self.health <= 0 || self.deadflag != DEAD_NO)
		return;
	self.nextthink = time + 0.1;
	if (self.nb_puff < time)
	{
		self.nb_puff = time + 0.3;
		pointparticles(particleeffectnum("night_burn"), self.origin + '0 0 30');
	}
	if (self.nb_creep < time)
	{
		self.nb_creep = time + 0.5 + random() * 0.4;
		self.angles_y = 180 + crandom() * 60;
	}
	if (time - self.nb_burning > 0.6)
	{
		self.ai_mode = AI_CHASE;
		self.anistate = ANISTATE_RUN;
		monster_ai_move();
	}
	if (self.nb_tick <= time)
	{
		self.nb_tick = time + 0.5;
		DoDamage(self, world, max(1, ceil(self.max_health * ((time - self.nb_burning > 9) ? 1 : NB_BURN * 0.5))), TRUE);
		if (self.health <= 0) // DoDeath has the think slot now
			return;
	}
	Monster_SendFlags(FALSE);
	NPC_CommitState(self);
};

// ---- one look at one of them, from the manager
void(entity e) Nightborn_Look =
{
	entity p, prey = world;
	float d, near = NB_FAR, best = NB_NEAR;
	vector v, home;

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.health <= 0)
			continue;
		d = vlen(p.origin - e.origin);
		if (d < near)
			near = d;
		if (d >= best || p.bonfire || (p.flags & FL_NOTARGET))
			continue;
		if (p.level - e.level >= 20) // they leave those alone (monster_ai_update_state)
			continue;
		best = d;
		prey = p;
	}
	if (near >= NB_FAR && !e.enemy)
	{
		if (!e.nb_lonely)
			e.nb_lonely = time;
		else if (time - e.nb_lonely > NB_LONELY)
		{
			remove(e);
			return;
		}
	}
	else
		e.nb_lonely = 0;

	if (e.enemy)
	{
		if (e.ai_mode != AI_RUNBACK)
			if (Nightborn_FireNear(e.origin, NB_FEAR))
				Monster_DropTarget(e);
		return;
	}
	if (!prey || e.nb_creep > time || e.stagger_finished > time)
		return;
	if (e.ai_mode != AI_IDLE && e.ai_mode != AI_PATROL)
		return;
	if (e.nb_kind == NB_NELL + 1)
		return; // she looks for her shoes, not for you
	// creep: walk its patrol step towards the prey, and take the home along
	v = prey.origin - e.origin;
	v_z = 0;
	home = e.origin + normalize(v) * 160;
	if (Nightborn_FireNear(home, NB_FIRE) || Nightborn_InTown(home))
		return;
	e.nb_creep = time + NB_CREEP;
	if ((e.flags & FL_ONGROUND) && !Nightborn_FireNear(e.origin, NB_FIRE)) // it may have strayed over the line
		e.saveorigin = e.origin + '0 0 16';
	e.angles_y = e.idealangles_y = vectoyaw(v);
	e.ai_standstill = 0;
	e.ai_patrolidle = time + NB_CREEP + 0.6;
};

// ---- the manager
float(vector org, float lev) Nightborn_Wanted = // somebody the right way off, and nobody too close
{
	entity p;
	float d, yes = FALSE;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.health <= 0 || p.playtest)
			continue;
		d = vlen(p.origin - org);
		if (d < NB_CLOSE)
			return FALSE;
		if (d < NB_NEAR && p.level >= lev - 5)
			yes = TRUE;
	}
	return yes;
};

void(float s) Nightborn_Stir =
{
	float i, n, bats, a, lev = nb_spot_level[s];
	vector v;

	n = (lev >= 7 && random() < 0.6) ? 2 : 1;
	bats = (random() < 0.3) ? 0 : (random() < 0.5) ? 2 : 1;
	if (lev < 7)
		bats = max(1, bats);
	n = n + bats;
	a = random() * 360;
	for (i = 0; i < n && nb_alive < NB_MAX; i++)
	{
		makevectors([0, a + i * 360 / n, 0]);
		v = nb_spot[s] + v_forward * (n > 1 ? 105 : 0);
		if (Nightborn_Rise(v, (i < bats) ? NB_BAT : NB_THRALL, lev + (i ? rint(crandom()) : 0), s))
			nb_alive++;
	}
	nb_spot_next[s] = time + 10; // nothing stood up (somebody camps there): not again at once
};

void() Nightborn_Think =
{
	entity e, p;
	float h, i, s;

	self.nextthink = time + 1;
	h = DayNight_Hour();
	nb_night = (autocvar_tremor_nightborn >= 1 && (h >= DN_NIGHT_START || h < DN_NIGHT_END));
	if (autocvar_tremor_nightborn >= 2)
		nb_night = TRUE;

	nb_alive = 0;
	for (i = 0; i < NB_SPOTS; i++)
		nb_spot_busy[i] = FALSE;
	for (e = world; (e = find(e, classname, "monster")); )
	{
		if (!e.nb_kind)
			continue;
		if (e.health <= 0 || e.deadflag != DEAD_NO)
			continue;
		if (e.nb_kind != NB_NELL + 1)
		{
			nb_alive++;
			nb_spot_busy[e.nb_place] = TRUE;
		}
		if (e.nb_burning)
			continue;
		if (!nb_night)
		{
			if (h >= DN_NIGHT_END + e.nb_dawn || autocvar_tremor_nightborn < 1)
				Nightborn_Kindle(e);
			continue;
		}
		Nightborn_Look(e);
	}
	if (!nb_night)
	{
		if (!nb_alive)
			self.nextthink = time + 4;
		return;
	}
	if (h < DN_NIGHT_END && h > DN_NIGHT_END - 0.35 && autocvar_tremor_nightborn < 2)
		return; // too late to get up

	// Nell: for those who have been sent to her
	if (nb_next_nell < time)
	{
		nb_next_nell = time + 3;
		for (e = world; (e = find(e, monster_id, "night_nell")); )
		{
			if (e.classname == "monster" && e.deadflag == DEAD_NO)
				break;
		}
		if (!e)
		{
			for (p = world; (p = find(p, classname, "player")); )
			{
				if (!p.loggedin || p.health <= 0)
					continue;
				if (vlen(p.origin - NB_NELL_ORG) > NB_NEAR || vlen(p.origin - NB_NELL_ORG) < NB_CLOSE)
					continue;
				if (!Quest_IsActive(p, "night_03_daughter"))
					continue;
				Nightborn_Rise(NB_NELL_ORG, NB_NELL, 6, 0);
				break;
			}
		}
	}

	// one place a second at most, from a random one on, so that no corner of the world always comes first
	if (nb_alive >= NB_MAX - 1)
		return;
	s = floor(random() * NB_SPOTS);
	for (i = 0; i < NB_SPOTS; i++)
	{
		s = (s + 1) % NB_SPOTS;
		if (nb_spot_next[s] > time || nb_spot_busy[s] || nb_spot_off[s])
			continue;
		if (!Nightborn_Wanted(nb_spot[s], nb_spot_level[s]))
			continue;
		Nightborn_Stir(s);
		return;
	}
};

void() Nightborn_Start = // the map's entities are there by now
{
	entity f;
	float i;
	nb_fires = 0;
	for (f = world; (f = find(f, classname, "set_bonfire")) && nb_fires < NB_FIRES; )
	{
		nb_fire[nb_fires] = f.origin;
		nb_fires++;
	}
	for (i = 0; i < NB_SPOTS; i++)
		nb_spot_off[i] = Nightborn_FireNear(nb_spot[i], NB_FIRE);
	self.think = Nightborn_Think;
	self.nextthink = time + 1;
};

// worldspawn, overworld only, next to Giants_Spawn
void() Nightborn_Spawn =
{
	entity e;
	float i;
	PrecacheModelOnce("models/bat_dusk.glb");
	PrecacheModelOnce("models/vamp_thrall_m.glb");
	PrecacheModelOnce("models/vamp_thrall_f.glb");
	for (i = 0; i < 2; i++)
	{
		string v = i ? "monsters/thrall_" : "monsters/duskbat_";
		PrecacheSoundOnce(strcat(v, "sight1.wav"));
		PrecacheSoundOnce(strcat(v, "attack1.wav"));
		PrecacheSoundOnce(strcat(v, "pain1.wav"));
		PrecacheSoundOnce(strcat(v, "death1.wav"));
	}
	particleeffectnum("night_rise");
	particleeffectnum("night_burn");
	particleeffectnum("night_ash");
	e = spawn();
	e.classname = "nightborn";
	e.think = Nightborn_Start;
	e.nextthink = time + 5;
};

// one of them, for quests with the target "nightborn" (Quest_Event, sv_quest.qc)
float(string id) Nightborn_Kin =
{
	if (substring(id, 0, 6) == "night_")
		return TRUE;
	return (id == "dusk_bat" || id == "dusk_thrall" || id == "dusk_vampire" || id == "dusk_courtier" || id == "boss_ilona" || id == "boss_mircalla" || id == "boss_verena");
};
