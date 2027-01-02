//
// Mining
//

.float ore_idle_expire;
.float ore_nodrop;
void() ore_remove;

void() mining_ore_think =
{
	self.touch = Item_Touch;
	self.think = sub_remove; //  remove after 30 seconds
	self.nextthink = time + 30;
};

//
// Spawn ore rock pickup
//
void() mining_oredrop =
{
	entity ore = spawn();
	ore.owner = self;
	ore.movetype = MOVETYPE_TOSS;
	ore.solid = SOLID_TRIGGER;
	ore.classname = "item";
	ore.flags = FL_ITEM;
	ore.scale = 0.25;
	ore.angles_y = random() * 360;
	ore.modelflags = MF_ROTATE;
	ore.effects = 0; // no EF_BRIGHTLIGHT/DIMLIGHT glow: stacked drops = stacked dynamic lights
	ore.count = 1;

	if (self.netname)
		ore.netname = self.netname;

	setmodel(ore, self.mdl);
	setsize(ore, '-16 -16 -0', '16 16 16');
	setorigin(ore, self.origin);
	ore.velocity_z = 270;

	vector throwrand = [0, self.angles_y + random()*360, 0];
	makevectors(throwrand);
	vector dir = normalize(v_forward);
	ore.velocity = ore.velocity + dir * random_range(50, 100);

	ore.think = mining_ore_think;
	ore.nextthink = time + 1;
	Net_CullByDistance(ore); // not sent to clients further than tremor_sv_netcull_dist
};

//
// Idle despawn checker
//
void() ore_idle_check =
{
	if (self.alpha < 1 || self.solid == SOLID_NOT)
	{
		self.nextthink = time + 5;
		return;
	}

	if (time >= self.ore_idle_expire)
	{
		self.ore_nodrop = TRUE; // prevent loot
		self.think = ore_remove;
		self.nextthink = time + 0.1;
		return;
	}

	self.nextthink = time + 5;
};

//
// (Re)spawn ore
//
void() ore_respawn =
{
	self.effects = 0;
	self.angles_y = random()*360;

	tracebox(self.origin, self.rn_mins, self.rn_maxs, self.origin, FALSE, self);
	if (trace_fraction < 1 || trace_startsolid || trace_allsolid)
	{
		self.nextthink = time + 10;
		self.think = ore_respawn;
		return;
	}

	self.alpha = 1;
	self.solid = SOLID_SLIDEBOX;
	self.takedamage = DAMAGE_AIM;
	self.health = self.max_health;
	self.cnt = FALSE;
	self.ore_nodrop = FALSE;

	//idle despawn timer (3–8 minutes)
	self.ore_idle_expire = time + (180 + random() * 300);

	setmodel(self, self.mdl);
	setsize(self, self.rn_mins, self.rn_maxs); // the size it spawned with
	self.SendFlags |= RN_SEND_INIT; // new random yaw
	ResNode_SetState(self, RN_STANDING); // clients: show it (sv_misc.qc)

	// Start idle checking loop
	self.think = ore_idle_check;
	self.nextthink = time + 5;
};

//
// Hide a mined-out / despawned ore once the client-side fade has played out
//
void() ore_hide =
{
	float respawn_time = 120 + random() * 480;

	setmodel(self, __NULL__);
	ResNode_SetState(self, RN_HIDDEN);
	self.think = ore_respawn;
	self.nextthink = time + respawn_time;
};

//
// Fade ore out on death OR idle despawn. The fade is client-side (RN_FADING),
// so the server only has to drop the ore, play the sound, send the state, and
// hide the node when the animation ends. That used to take 18 thinks at 0.1s
// stepping .alpha (not sent) before hiding at +1.8s; scheduling ore_hide
// directly at +1.8s lands at exactly the same moment.
//
void() ore_remove =
{
	self.solid = SOLID_NOT;
	self.takedamage = DAMAGE_NO;

	if (self.rn_state == RN_STANDING)
		ResNode_SetState(self, RN_FADING); // clients fade it out themselves (sv_misc.qc)

	if (!self.cnt && !self.ore_nodrop)
	{
		sound(self, CHAN_BODY, "orebreak.wav", 1, ATTN_NORM);
		pointparticles(PART_OREDIE, self.origin);
		mining_oredrop();
		self.cnt = TRUE;
	}

	self.alpha = 0.1; // end state the old stepping reached (server-side only)
	self.think = ore_hide;
	self.nextthink = time + 1.8;
};

//
// Pick durability + break logic
//
void() Pick_CheckBreak =
{
	float wear;
	float break_chance;

	wear = 0.2 + trace_ent.level * 0.1;
	wear *= (1.1 - (self.skill_mining * 0.01));
	if (wear < 0.05) wear = 0.05;

	self.pick_durability -= wear;

	if (self.pick_durability <= 10)
	{
		break_chance = (10 - self.pick_durability) * 0.02;

		if (random() < break_chance)
		{
			Client_PlaySound(self, "item/equip.wav");
			sprint(self, PRINT_HIGH, "^1Your mining pick broke!\n");

			string eventlog_print = strcat("^1Your mining pick broke!\n");
			EventLog(self, eventlog_print);

			Player_BreakMainhand(); // force: normal unequip is refused mid-attack			
			self.pick_durability = 0;
		}
	}
};

//
// Mining progression gate (Jeremy 2026-12-23): ore tiers require Mining skill.
// Keyed by classname (the tier the node actually drops), not the raw .level
// key, so an editor-placed node can never drop Mithril at Copper's gate.
// Ladder matches woodcutting tiers; Copper is the starter ore.
//
float(string ore_classname) Mining_RequiredSkill =
{
	if (ore_classname == "iron ore") return 40;
	if (ore_classname == "mithril ore") return 80;
	if (ore_classname == "sunstone ore") return 150;
	if (ore_classname == "titan ore") return 200;
	return 0; // copper ore
};

//
// Pick hitting mining ore
//
void() DoJob_Pick =
{
	if (self.main_hand != "Mining Pick" || self.pick_durability <= 0)
	{
		if (self.main_hand == "Mining Pick")
			Player_BreakMainhand();
		return;
	}
	vector source, end, particle_org;
	float dmg = 1 + floor(self.skill_mining / 20);

	makevectors(self.v_angle);

	source = self.origin + self.view_ofs;
	end = source + v_forward * 64;
	
	traceline(source, end, FALSE, self);

	sound(self, CHAN_WEAPON, "miningpick1.wav", 1, ATTN_NORM);

	if (trace_fraction == 1)
		return;

	particle_org = trace_endpos - v_forward * 16;

	if (trace_ent.classname == "copper ore" || trace_ent.classname == "iron ore" || trace_ent.classname == "mithril ore" || trace_ent.classname == "sunstone ore" || trace_ent.classname == "titan ore")
	{
		float required = Mining_RequiredSkill(trace_ent.classname);
		float skill = self.skill_mining;

		if (skill < required)
		{
			// Gated: no node damage, no XP, no pick wear (all below this return)
			EventLog(self, sprintf("^1%s requires Mining %.0f^7 (you have %.1f)", trace_ent.netname, required, skill));
			return;
		}

		// reset idle despawn timer on hit
		trace_ent.ore_idle_expire = time + (180 + random() * 300);

		pointparticles(PART_OREHIT, particle_org);
		trace_ent.health -= ceil(dmg * Herb_GatherMul(self, 1.5)); // Gatherer's Brew

		// XP gain
		float xp_chance;
		float skill_factor;
		float ore_factor;

		ore_factor = trace_ent.level + 1;
		skill_factor = (self.skill_mining / 20) + 1;

		xp_chance = ore_factor / skill_factor;

		if (xp_chance > 0.35) xp_chance = 0.35;
		if (xp_chance < 0.01) xp_chance = 0.01;

		if (random() < xp_chance)
		{
			self.skill_mining += 0.3; // balance: ~2850 swings to the Titan gate at 0.2 was still the slowest job climb
			string f = sprintf("%.1f", self.skill_mining);
			sprint(self, PRINT_HIGH, "Mining increased to ", f, "\n");
		}

		sound(trace_ent, CHAN_BODY, "hitore.wav", 1, ATTN_NORM);

		if (trace_ent.health <= 0)
		{
			// Not hittable from now on: it stayed solid until ore_remove ran 0.25s later, and every hit in
			// that time (a second player, say) counted the quest kill and the XP again
			trace_ent.solid = SOLID_NOT;
			trace_ent.takedamage = DAMAGE_NO;
			Quest_Event(self, "mine", strtolower(trace_ent.classname), 1);
			trace_ent.think = ore_remove;
			trace_ent.nextthink = time + 0.25;
		}

		Pick_CheckBreak();
	}
};

//
// misc_ore_copper
//
float misc_ore_precache_gen; // precache_gen (sv_main.qc) this class last precached in

void() misc_ore_copper =
{
	float respawn_time = 1 + random()*300;

	if (precache_gen == 0 || misc_ore_precache_gen != precache_gen)
	{
		misc_ore_precache_gen = precache_gen;
		precache_model("models/ore_copper.glb");
		precache_model("models/ore_iron.glb");
		precache_model("models/ore_mithril.glb");
		precache_model("models/ore_sunstone.glb");
		precache_model("models/ore_titan.glb");
		precache_sound("hitore.wav");
		precache_sound("orebreak.wav");
	}

	self.worldlight = TRUE;
	// Tier by entity level key: 0 copper, 2 iron, 3 mithril, 4 sunstone, 5 titan
	if (self.level == 2) { self.classname = "iron ore"; self.netname = "Iron Ore"; }
	else if (self.level == 3) { self.classname = "mithril ore"; self.netname = "Mithril Ore"; }
	else if (self.level >= 5) { self.classname = "titan ore"; self.netname = "Titan Ore"; }
	else if (self.level >= 4) { self.classname = "sunstone ore"; self.netname = "Sunstone Ore"; }
	else { self.classname = "copper ore"; self.netname = "Copper Ore"; }
	self.solid = SOLID_NOT;
	self.takedamage = DAMAGE_NO;
	self.health = 0;
	self.max_health = 6 + floor(random() * 4);
	self.alpha = 0;
	self.deadflag = DEAD_DEAD;
	self.angles_y = random()*360;
	// one model per tier (2026-12-26); the pickup reuses it at a quarter of the size (mining_oredrop)
	if (self.classname == "iron ore") self.mdl = "models/ore_iron.glb";
	else if (self.classname == "mithril ore") self.mdl = "models/ore_mithril.glb";
	else if (self.classname == "sunstone ore") self.mdl = "models/ore_sunstone.glb";
	else if (self.classname == "titan ore") self.mdl = "models/ore_titan.glb";
	else self.mdl = "models/ore_copper.glb";
	self.max_health = self.max_health + self.level * 4; // higher tiers take more hits

	setsize(self, [-16, -16, 0], [16, 16, 48]);

	// Terrain seat, as misc_tree (sv_job_wood.qc): skipping the box-drop
	// would sink ore by the slope across its box, median 5u. The pre-drop
	// setorigin only re-linked the edict, so it now runs only on drop failure.
	self.origin_z += 64;
	if (!droptofloor())
		setorigin(self, self.origin);
	ResNode_Root(8, 24);

	self.think = ore_respawn;
	self.nextthink = time + respawn_time;

	ResNode_Init(self, RN_HIDDEN); // networked as a CSQC entity, shown by ore_respawn (sv_misc.qc)
};