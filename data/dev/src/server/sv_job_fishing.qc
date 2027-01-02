//
// Fishing
//

.float fishing_node_idle_expire;
.float bobber_in_water;
.float spawn_time;
.float fishing_hint_next; // player: next time the "only junk bites here" note may show

void() fishing_node_respawn;

void(entity e, float duration) Fishing_Lock =
{
	e.fishcast_finished = time + duration;
	e.melee_finished = time + duration;
	e.lockview_finished = time + duration;
};

void(entity e) Fishing_ForceOff =
{
	e.melee_finished = time;
	e.fishing_finished = time;
	e.fishcast_finished = time;
	e.lockview_finished = time;
	e.anistate = ANISTATE_NONE;
	e.fishing_bobber = world; // a bobber still out (e.g. fishing cancelled by taking damage) no longer counts
};

// The player stops fishing: moving, jumping, or attacking while the line is out (Fishing_ReelInput, cl_player.qc)
void() CSEv_FishingReel =
{
	entity b;

	if (self.classname != "player" || !self.loggedin)
		return;
	if (self.fishcast_finished <= time && self.fishing_finished <= time && self.anistate != ANISTATE_FISHCAST && self.anistate != ANISTATE_FISHIDLE)
		return;
	b = self.fishing_bobber;
	Fishing_ForceOff(self);
	self.melee_finished = time + 0.35; // the press that reels in doesn't cast again
	if (b)
		remove(b);
	EventLog(self, "^4Fishing:^7 You reel in your line");
};

//
// Fishing node CSQC
//
float(entity ePVEnt, float flChanged) FishingNode_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_FISHNODE);
	WriteShort(MSG_ENTITY, flChanged);

	if (flChanged & ESF_ORIGIN)
	{
		WriteCoord(MSG_ENTITY, self.origin_x);
		WriteCoord(MSG_ENTITY, self.origin_y);
		WriteCoord(MSG_ENTITY, self.origin_z);
	}

	if (flChanged & ESF_HEALTH)
		WriteByte(MSG_ENTITY, self.health);
	return TRUE;
};

//
// Fishing node out
//
void() fishing_node_remove =
{
	float respawn_time = 90 + random() * 360; // was 120-600: a fished-out spot is back sooner

	// Also used by the idle despawn, which used to leave the node alive (and catchable) until it respawned
	if (self.health > 0)
	{
		self.health = 0;
		self.SendFlags |= ESF_HEALTH; // clients fade the fish out
	}

	self.think = fishing_node_respawn;
	self.nextthink = time + respawn_time;
};

//
// Idle despawn checker
//
void() fishing_node_idle_check =
{
	// (removed: angles_y += random_range(-3, 3). Fishing nodes are CSQC entities that only send origin and
	// health, so the angle change was never seen by anyone)

	if (time >= self.fishing_node_idle_expire)
	{
		self.think = fishing_node_remove;
		self.nextthink = time + 0.1;
		return;
	}

	self.nextthink = time + 5;
};

//
// Respawn fishing node
//
void() fishing_node_respawn =
{
	self.health = self.max_health;
	self.cnt = 0;

	self.fishing_node_idle_expire = time + (180 + random() * 300);

	self.SendFlags |= ESF_HEALTH;
	self.think = fishing_node_idle_check;
	self.nextthink = time + 5;
};

//
// Bobber networking: a CSQC entity (ENT_BOBBER). The client gets position + velocity at the cast and
// simulates the arc itself (cl_misc.qc Bobber_PreDraw, which also draws the fishing line to the rod).
// Sent again only when its path changes (lands, hits water, bounces) instead of every frame.
// Must match the ENT_BOBBER reader in cl_main.qc CSQC_Ent_Update.
//

.vector bobber_sent_vel;
.float bobber_sent_time;

float(entity ePVEnt, float flChanged) Bobber_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_BOBBER);
	WriteEntity(MSG_ENTITY, self.owner); // the line is drawn from this player's rod
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	WriteCoord(MSG_ENTITY, self.velocity_x);
	WriteCoord(MSG_ENTITY, self.velocity_y);
	WriteCoord(MSG_ENTITY, self.velocity_z);
	WriteByte(MSG_ENTITY, self.bobber_in_water);
	return TRUE;
};

// Send the bobber's current position and velocity to clients again
void(entity b) Bobber_Resync =
{
	b.bobber_sent_vel = b.velocity;
	b.bobber_sent_time = time;
	b.SendFlags |= 1;
};

// Clients assume a plain gravity arc from the last send. Resend if it stopped or bounced off something.
void(entity b) Bobber_CheckResync =
{
	if (b.bobber_in_water)
		return; // sent once when it settled, it doesn't move after that

	if (b.velocity == '0 0 0')
	{
		if (b.bobber_sent_vel != '0 0 0')
			Bobber_Resync(b);
		return;
	}

	vector expect = b.bobber_sent_vel - [0, 0, cvar("sv_gravity") * (time - b.bobber_sent_time)];
	if (vlen(b.velocity - expect) > 50)
		Bobber_Resync(b);
};

// Runs every 0.1s during the first second of the cast (before DoJob_Fishing_Bobber takes over,
// which keeps its original 1 second start): only keeps clients in sync, no gameplay
void() DoJob_Fishing_Bobber; // below

void() DoJob_Fishing_BobberWatch =
{
	Bobber_CheckResync(self);

	if (time >= self.spawn_time + 1)
	{
		self.think = DoJob_Fishing_Bobber;
		DoJob_Fishing_Bobber(); // sets its own nextthink (or removes the bobber)
		return;
	}
	self.nextthink = time + 0.1;
};

//
// Fishing result logic
//
// The cast is over for the owner: fishing was cancelled (hit while fishing), they died, or they
// disconnected while the line was out (the client slot may already belong to someone else)
float() Fishing_OwnerGone =
{
	return (self.owner.fishing_bobber != self || self.owner.classname != "player" || !self.owner.loggedin || self.owner.health <= 0);
};

//
// Fishing progression (Jeremy 2026-12-23): node tiers require Fishing skill, same
// ladder as mining/woodcutting tiers 1-3. Below it a spot can still be fished
// (Jeremy 2026-12-26: it used to reject you) and trains Fishing like any other,
// but its fish never bites: only junk comes up, from the plain tier 0 list, not
// the better finds of deep water. Nodes placed 2026-12-23: Trout in
// Elderfen Lake/river, Pike on the Mire coast, Bass in the Sunken Reach.
//
float(float tier) Fishing_RequiredSkill =
{
	if (tier == 1) return 15;
	if (tier == 2) return 40;
	if (tier >= 3) return 80;
	return 0; // Small Fish: starter
};

string(float tier) Fishing_TierName =
{
	if (tier == 1) return "River Trout";
	if (tier == 2) return "Mire Pike";
	if (tier >= 3) return "Sunken Bass";
	return "Small Fish";
};

// Junk on a failed catch roll (Jeremy 2026-12-23): deeper tiers dredge up
// better junk. Weights are percentages of the junk roll.
string(float tier) Fishing_Junk =
{
	float r = random() * 100;
	if (tier >= 3 && r < 4) return "Sunken Coin Pouch";
	if (tier >= 2 && r < 8) return "Tarnished Locket";
	if (tier >= 1 && r < 14) return "Soggy Ledger";
	if (r < 24) return "Rusty Hook";
	if (r < 40) return "Driftwood";
	if (r < 58) return "Seaweed";
	if (r < 74) return "Tin Can";
	if (r < 88) return "Broken Bottle";
	return "Old Boot";
};

void() Fishing_Bobber_SearchNode =
{
	float found = FALSE;

	if (Fishing_OwnerGone())
	{
		sub_remove();
		return;
	}

	entity targ = findradius(self.origin, 160); // horizontal check below: node origin is below the surface, bobber floats on it
	while (targ)
	{
		vector node_xy = targ.origin - self.origin;
		node_xy_z = 0;
		if (targ.classname == "fishing_node" && targ.health > 0 && vlen(node_xy) < 110)
		{
			found = TRUE;

			float gate_required = Fishing_RequiredSkill(targ.level);
			float junk_only = (self.owner.skill_fishing < gate_required); // before this cast's skill gain
			if (junk_only)
			{
				if (time >= self.owner.fishing_hint_next) // say why now and then, not on every cast
				{
					self.owner.fishing_hint_next = time + 60;
					EventLog(self.owner, sprintf("^1Only junk bites here:^7 %s needs Fishing %.0f (you have %.1f)", Fishing_TierName(targ.level), gate_required, self.owner.skill_fishing));
				}
			}

			// Reset idle timer
			targ.fishing_node_idle_expire = time + (180 + random() * 300);

			// -----------------------
			// XP Gain (like mining)
			// -----------------------
			float xp_chance;
			float skill_factor;
			float node_factor;

			node_factor = targ.level + 1;
			skill_factor = (self.owner.skill_fishing / 20) + 1;

			xp_chance = node_factor / skill_factor;

			// Fishing-only pace (2027-01-01, Jeremy: hard to level): the formula is
			// mining's, but a cast cycle is ~5s against a 1.5s pick swing, so the
			// same numbers levelled fishing ~4x slower. Cap 0.35 -> 0.6 and
			// +0.1 -> +0.2 a gain: the Sunken Bass gate (80) in ~670 casts
			// (~55 min of casting), not ~890.
			if (xp_chance > 0.6) xp_chance = 0.6;
			if (xp_chance < 0.01) xp_chance = 0.01;

			if (random() < xp_chance)
			{
				self.owner.skill_fishing += 0.2;

				string f = sprintf("%.1f", self.owner.skill_fishing);
				sprint(self.owner, PRINT_HIGH, "Fishing increased to ", f, "\n");
			}

			// -----------------------
			// Loot roll (skill vs node difficulty)
			// -----------------------
			float skill = self.owner.skill_fishing;

			// Difficulty curve: at the gate skill the catch chance is the base 25%
			// (was 15%: 85% junk at the gate felt broken, 2027-01-01), rising as
			// skill outgrows the tier (was 25*level^2, which clamped Pike/Bass to 2% at their gates)
			float required = Fishing_RequiredSkill(targ.level);
			float diff = skill - required;

			// Base chance
			float success_chance = 0.25;

			// Scale based on how over/under leveled you are
			if (diff < 0)
				success_chance += diff * 0.005; // harsher penalty
			else
				success_chance += diff * 0.004; // softer bonus: outgrowing a tier pays off twice as fast

			// Rain makes fish bite more often (FISHING_RAIN_BONUS more catches, shown in the buff column)
			if (weather_stat > 0)
				success_chance = success_chance * (1 + FISHING_RAIN_BONUS);

			success_chance = success_chance * (1 + Jewel_Bonus(self.owner, JEWEL_FISHING) / 100);
			success_chance = success_chance * Herb_GatherMul(self.owner, 1.2); // Gatherer's Brew

			// Clamp
			if (success_chance < 0.02) success_chance = 0.02;
			if (success_chance > 0.9) success_chance = 0.9;

			string item_name;

			// mostly fish, seldomly epic rare valuable for selling
			if (junk_only)
				item_name = Fishing_Junk(0);
			else if (random() < success_chance)
			{
				if (targ.level == 1) item_name = "River Trout";
				else if (targ.level == 2) item_name = "Mire Pike";
				else if (targ.level >= 3) item_name = "Sunken Bass";
				else item_name = "Small Fish";

				Quest_Event(self.owner, "fish", strtolower(item_name), 1); // quest tracking
			}
			else // junk list, all these items are garbage
			{
				item_name = Fishing_Junk(targ.level);
			}

			string eventlog_print;
			if (AddToInventory(self.owner, item_name, 1))
			{
				eventlog_print = strcat("^4Fishing:^2 You caught ", item_name, "!");
				Save_MarkInventory(self.owner); // saved like other pickups (it wasn't saved at all before)
			}
			else // AddToInventory already printed "Inventory full!"
				eventlog_print = strcat("^4Fishing:^1 No room for the ", item_name, "!");
			EventLog(self.owner, eventlog_print);

			sound(self, CHAN_VOICE, "fishsplash.wav", 1, ATTN_NORM);

			// -----------------------
			// Consume node
			// -----------------------
			targ.health -= 1;

			if (targ.health <= 0)
			{
				targ.SendFlags |= ESF_HEALTH;
				targ.think = fishing_node_remove;
				targ.nextthink = time + 0.1;
			}
			break;
		}
		targ = targ.chain;
	}

	if (!found)
	{
		eventlog_print = (strcat("^4Fishing:^1 Miss!"));
		EventLog(self.owner, eventlog_print);
	}

	Fishing_ForceOff(self.owner);
	sub_remove();
};

//
// Bobber logic
//
void() DoJob_Fishing_Bobber =
{
	self.modelflags = MF_ROTATE;

	if (Fishing_OwnerGone())
	{
		sub_remove();
		return;
	}

	// failsafe
	if (time > self.spawn_time + 10)
	{
		Fishing_ForceOff(self.owner);
		sub_remove();
		return;
	}

	float water_here = pointcontents(self.origin);
	float water_above = pointcontents(self.origin + '0 0 8');

	if (water_here == CONTENT_WATER || water_above == CONTENT_WATER
	 || water_here == CONTENT_SLIME || water_above == CONTENT_SLIME
	 || water_here == CONTENT_LAVA  || water_above == CONTENT_LAVA)
	{
		if (!self.bobber_in_water)
		{
			sound(self, CHAN_BODY, "fishbobber.wav", 1, ATTN_NORM);

			self.bobber_in_water = TRUE;

			self.movetype = MOVETYPE_FLY;
			self.velocity = '0 0 0';

			self.origin_z += 16;
			setorigin(self, self.origin);
			Bobber_Resync(self); // clients: it's floating here now

			float delay = 2.2 + random() * random() * 3; // bite wait, mean 4.3s -> 3.2s

			self.owner.anistate = ANISTATE_FISHIDLE;
			self.owner.fishing_finished = time + delay;
			Fishing_Lock(self.owner, delay + 1);
			self.owner.lockview_finished = time; // free to look around while waiting

			self.think = Fishing_Bobber_SearchNode;
			self.nextthink = time + delay;

			return;
		}
	}
	else
	{
		Bobber_CheckResync(self);

		if (self.flags & FL_ONGROUND)
		{
			string eventlog_print = (strcat("^4Fishing: ^1Failed!"));
			EventLog(self.owner, eventlog_print);

			Fishing_ForceOff(self.owner);
			sub_remove();
			return;
		}
		else
		{
			self.cnt += 1;
			if (self.cnt > 49)
			{
				Fishing_ForceOff(self.owner);
				self.cnt = 0;
				sub_remove();
				return;
			}
		}
	}

	self.nextthink = time + 0.1;
};

//
// Fishing rod action
//
void() DoJob_Fishing =
{
	Player_RemoveCrouch(); // remove crouch
	self.velocity_x = self.velocity_y = 0; // stop movement

	sound(self, CHAN_WEAPON, "fishcast.wav", 1, ATTN_NORM);

	Fishing_Lock(self, FISH_FLIGHT_MAX);
	string eventlog_print = (strcat("^4Fishing:^2 Line cast ..."));
	EventLog(self, eventlog_print);

	makevectors(self.angles);

	entity bobber = spawn();
	bobber.owner = self;
	bobber.movetype = MOVETYPE_TOSS;
	bobber.solid = SOLID_SLIDEBOX;
	bobber.classname = "bobber";
	bobber.scale = 0.5;
	bobber.cnt = 0;
	bobber.hitcontentsmaski = CONTENTBIT_WATER | CONTENTBIT_SLIME | CONTENTBIT_LAVA | CONTENTBIT_SOLID;
	bobber.effects = EF_FULLBRIGHT;

	setmodel(bobber, "models/fishingbobber.glb");
	setsize(bobber, '-16 -16 -0', '16 16 16');
	setorigin(bobber, self.origin + v_forward * 24 + v_up * 48);

	bobber.velocity_z = 400 + random_range(-50, 50);
	bobber.spawn_time = time;
	bobber.bobber_in_water = FALSE;

	vector dir = v_forward + v_right * random_range(-0.15, 0.15) + v_up * random_range(0, 0.2);
	dir = normalize(dir);
	bobber.velocity = bobber.velocity + dir * random_range(300, 600);

	self.fishing_bobber = bobber;
	bobber.think = DoJob_Fishing_BobberWatch; // hands over to DoJob_Fishing_Bobber after 1 second, as before
	bobber.nextthink = time + 0.1;
	bobber.SendEntity = Bobber_SendEntity; // simulated client-side, see Bobber_SendEntity
	Bobber_Resync(bobber);
};

//
// Fishing node spawn
//
void() misc_fishing_node =
{

	precache_model("models/fishschool.glb");

	self.classname = "fishing_node";
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.takedamage = DAMAGE_NO;
	self.health = 0;
	self.max_health = 10 + floor(random() * 4); // was 6-9 casts a spot before it emptied
	self.flags |= FL_FINDABLE_NONSOLID;

	if (!self.level)
		self.level = 0;

	self.angles_y = random()*360;
	self.mdl = "models/fishschool.glb";

	setsize(self, [-64, -64, -64], [64, 64, 64]);
	setorigin(self, self.origin);

	self.think = fishing_node_respawn;
	//self.nextthink = time + 1; // debug
	self.nextthink = time + (120 + random() * 480);

	self.SendEntity = FishingNode_SendEntity;
	self.SendFlags = ESF_ORIGIN | ESF_HEALTH;
};