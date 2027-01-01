//
// Trees and their stats concerning wood working
//

.string tree_id;

#define LUMBER_BASE_VALUE 5
#define LUMBER_LEVEL1_SKILL 15
#define LUMBER_LEVEL1_BONUS 7

void() CSEv_PlayerSellLumber =
{
    if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD || !NPC_PlayerNear(self))
        return;

    // Lumber is bought only by Halvar, the lumber NPC (type 2, data/dev/bsps/mill.map).
    // Any other NPC must not pay out for it, even when standing next to them.
    if (self.npc_last_talk.type != 2 || self.npc_last_talk.netname != "Halvar")
        return;

    float i;
    float lumber_count = 0;
    float haggle_bonus;
    float wood_bonus;
    float soft_bonus;
    float price_per;
    float total_gold;

    // Find lumber stack
    for (i = 0; i < self.inv_count; i++)
    {
        if (self.inventory[i] == "Lumber")
        {
            lumber_count = self.inventory_count[i];
            break;
        }
    }

    if (lumber_count <= 0)
    {
        float has_tier = FALSE;
        float hi;
        for (hi = 0; hi < self.inv_count; hi++)
            if (self.inventory[hi] == "Hardwood" || self.inventory[hi] == "Elderwood" || self.inventory[hi] == "Frostpine")
                has_tier = TRUE;
        if (!has_tier)
        {
            sprint(self, PRINT_HIGH, "You have no Lumber to sell.\n");
            return;
        }
    }

    // Haggle bonus (NEW-1, 2026-12-09): capped at 50% of the base price,
    // matching the shop sell cap (M-3) — without this, Halvar paid up to
    // ~518g per Lumber at max Haggle.
    haggle_bonus = ceil(self.skill_haggle * 0.5);
    if (haggle_bonus > floor(LUMBER_BASE_VALUE * 0.5))
        haggle_bonus = floor(LUMBER_BASE_VALUE * 0.5);

    // --- Harsher woodcutting scaling ---
    wood_bonus = LUMBER_LEVEL1_BONUS * (self.skill_woodcutting / 
                  (self.skill_woodcutting + (LUMBER_LEVEL1_SKILL * 2.5)));

    // Very slow late-game drift
    soft_bonus = sqrt(self.skill_woodcutting) * 0.08;

    // Hard caps to prevent gold inflation
    if (wood_bonus > LUMBER_LEVEL1_BONUS)
        wood_bonus = LUMBER_LEVEL1_BONUS;

    if (soft_bonus > 2.0)
        soft_bonus = 2.0;

    price_per = LUMBER_BASE_VALUE
              + haggle_bonus
              + floor(wood_bonus + soft_bonus);

    total_gold = price_per * lumber_count;

    // Give gold and remove lumber
    self.gold += total_gold;
    RemoveFromInventory(self, "Lumber", lumber_count);
    // Higher wood tiers sell at fixed multiples of the lumber price
    float ti;
    for (ti = 0; ti < self.inv_count; ti++)
    {
        float mult = 0;
        if (self.inventory[ti] == "Hardwood") mult = 3;
        if (self.inventory[ti] == "Elderwood") mult = 8;
        if (self.inventory[ti] == "Frostpine") mult = 20;
        if (mult > 0 && self.inventory_count[ti] > 0)
        {
            float tier_gold = price_per * mult * self.inventory_count[ti];
            total_gold += tier_gold;
            self.gold += tier_gold;
            RemoveFromInventory(self, self.inventory[ti], self.inventory_count[ti]);
            ti = -1; // inventory shifted, rescan
        }
    }

    // Output strings
    string s_count = ftos(lumber_count);
    string s_gold  = ftos(total_gold);
    string s_price = ftos(price_per);

    sprint(self, PRINT_HIGH, "Sold ", s_count, " Lumber for ^3", s_gold, "^7 gold.\n");

    string eventlog_print = strcat("Sold ", s_count, " Lumber ^2+^3", s_gold, "g");
    EventLog(self, eventlog_print);

    Client_PlaySound(self, "menu/menu_buysell.wav");

    SendPlayerInventory(self);
};

void() tree_lumberdrop_think =
{
	self.touch = Item_Touch;
	self.think = sub_remove; //  remove after 30 seconds
	self.nextthink = time + 30;
};

// Spawn lumber bundle scaled by tree level
void() tree_lumberdrop =
{
	entity lumber = spawn();
	lumber.owner = self;
	lumber.movetype = MOVETYPE_TOSS;
	lumber.solid = SOLID_TRIGGER;
	lumber.classname = "item";
	lumber.flags = FL_ITEM;
	if (self.level == 2) lumber.netname = "Hardwood";
	else if (self.level == 3) lumber.netname = "Elderwood";
	else if (self.level >= 4) lumber.netname = "Frostpine";
	else lumber.netname = "Lumber";
	lumber.scale = 0.75;
	lumber.angles_y = random() * 360;
	lumber.modelflags = MF_ROTATE;
	lumber.effects = 0; // no EF_BRIGHTLIGHT/DIMLIGHT glow: stacked drops = stacked dynamic lights

	// Scale drop amount by tree level
	if (self.level == 0) lumber.count = 1;
	else if (self.level == 1) lumber.count = 2;
	else if (self.level == 2) lumber.count = 3;
	else if (self.level == 3) lumber.count = 4;
	else if (self.level == 4) lumber.count = 5;
	else if (self.level >= 5) lumber.count = 6;

	setmodel(lumber, "models/lumberbundle.glb");
	setsize(lumber, '-16 -16 -0', '16 16 16');
	setorigin(lumber, self.origin);
	lumber.velocity_z = 270;

	vector throwrand = [0, self.angles_y + random()*360, 0];
	makevectors(throwrand);
	vector dir = normalize(v_forward);
	lumber.velocity = lumber.velocity + dir * random_range(50, 100);

	lumber.think = tree_lumberdrop_think;
	lumber.nextthink = time + 1;
	Net_CullByDistance(lumber); // not sent to clients further than tremor_sv_netcull_dist
};

void() tree_respawn =
{
	self.effects = 0;

    tracebox(self.origin, self.rn_mins, self.rn_maxs, self.origin, FALSE, self);
    if (trace_fraction < 1 || trace_startsolid || trace_allsolid)
    {
		float respawn_time = 10;  // retry in 10 seconds if blocked
        self.nextthink = time + respawn_time;
        self.think = tree_respawn;
        return;
    }

	self.alpha = 1;
	self.angles_x = 0; // reset angle
    self.solid = SOLID_SLIDEBOX;
    self.takedamage = DAMAGE_AIM;
    self.health = self.max_health;
	self.cnt = FALSE; // allow item spawn again

    setmodel(self, self.mdl);
	setsize(self, self.rn_mins, self.rn_maxs); // the size it spawned with
	self.SendFlags |= RN_SEND_INIT; // refresh origin / yaw / scale client-side, like ore_respawn
	ResNode_SetState(self, RN_STANDING); // clients: show it again (sv_misc.qc)
};

// Hide a felled tree once the client-side fall/fade has played out
void() tree_hide =
{
	setmodel(self, __NULL__); // don't draw tree
	ResNode_SetState(self, RN_HIDDEN);
	self.think = tree_respawn;
	float respawn_time = 120 + random() * 480;  // 120-600 seconds
	self.nextthink = time + respawn_time;
};

// Fade tree out on death. The fall/fade is client-side (RN_FALLING), so the
// server only has to drop the loot, play the sound, send the state, and hide
// the tree when the animation ends. That used to take 18 thinks at 0.1s
// stepping .angles_x / .alpha (neither is sent) before hiding at +1.8s;
// scheduling tree_hide directly at +1.8s lands at exactly the same moment.
void() tree_remove =
{
	if (!self.cnt) // run once
	{
		pointparticles(PART_TREEFALL, self.origin);
		sound(self, CHAN_VOICE, "treefall.wav", 1, ATTN_NORM);

		tree_lumberdrop();
		self.cnt = TRUE;
		ResNode_SetState(self, RN_FALLING); // clients animate the fall and fade themselves (sv_misc.qc)
	}

	self.angles_x = -90; // end state the old stepping reached (server-side only)
	self.alpha = 0.1;
	self.think = tree_hide;
	self.nextthink = time + 1.8;
};

//
// Hatchet durability + break logic
//
void() Hatchet_CheckBreak =
{
    float wear;
    float break_chance;

    wear = 0.2 + trace_ent.level * 0.1;
    wear *= (1.1 - (self.skill_woodcutting * 0.01));
    if (wear < 0.05) wear = 0.05;

    self.hatchet_durability -= wear;

    if (self.hatchet_durability <= 10)
    {
        break_chance = (10 - self.hatchet_durability) * 0.02;

        if (random() < break_chance)
        {
            Client_PlaySound(self, "item/equip.wav"); // play sound
            sprint(self, PRINT_HIGH, "^1Your hatchet broke!\n");

			string eventlog_print = strcat("^1Your hatchet broke!\n");
			EventLog(self, eventlog_print);

			Player_BreakMainhand(); // force: normal unequip is refused mid-attack			
            self.hatchet_durability = 0;
        }
    }
};

//
// Woodcutting progression gate (Jeremy 2026-12-23): tree tiers require
// Woodcutting skill, same ladder as mining. Tier is the entity .level key
// (misc_tree spawn raises 0 to 1; dead trees misc_tree2 stay 0 = starter).
//
float(float tier) Wood_RequiredSkill =
{
    if (tier == 1) return 15;
    if (tier == 2) return 40;
    if (tier == 3) return 80;
    if (tier >= 4) return 150;
    return 0; // dead trees: starter Lumber
};

string(float tier) Wood_TierName =
{
    if (tier == 2) return "Hardwood";
    if (tier == 3) return "Elderwood";
    if (tier >= 4) return "Frostpine";
    return "Lumber";
};

//
// Hatchet hitting tree code
//

void() DoJob_Hatchet =
{
    if (self.main_hand != "Hatchet" || self.hatchet_durability <= 0)
    {
        if (self.main_hand == "Hatchet")
            Player_BreakMainhand(); // already-broken tool from before the fix: no skill/resource
        return;
    }
    vector source, end;
    float dmg = 1 + floor(self.skill_woodcutting / 20); // scaling

    makevectors(self.v_angle);

    source = self.origin + self.view_ofs;
    end = source + v_forward * 64;  // hatchet reach

    traceline(source, end, FALSE, self);

    // Swing sound
	sound(self, CHAN_WEAPON, "hatchet1.wav", 1, ATTN_NORM);

    if (trace_fraction == 1)
        return; // nothing hit

    if (trace_ent.classname == "tree")
    {
        float required = Wood_RequiredSkill(trace_ent.level);
        float skill = self.skill_woodcutting;

        if (skill < required)
        {
            // Gated: no tree damage, no XP, no hatchet wear (all below this return)
            EventLog(self, sprintf("^1%s requires Woodcutting %.0f^7 (you have %.1f)", Wood_TierName(trace_ent.level), required, skill));
            return;
        }

        // Do particle effect
		pointparticles(PART_TREEHIT, trace_endpos);
        trace_ent.health -= ceil(dmg * Herb_GatherMul(self, 1.5)); // Gatherer's Brew
        
        // --- XP gain ---
        float xp_chance;
        float skill_factor;
        float tree_factor;

        tree_factor = trace_ent.level + 1;    // level 0 gives some xp, but low
        skill_factor = (self.skill_woodcutting / 20) + 1;

        xp_chance = tree_factor / skill_factor;

        if (xp_chance > 0.35) xp_chance = 0.35;  // max 35%
        if (xp_chance < 0.01) xp_chance = 0.01;  // min 1%

		if (random() < xp_chance)
		{
			self.skill_woodcutting += 0.2; // balance: top-end grind halved, like fishing
			string f = sprintf("%.1f", self.skill_woodcutting); // use self.
			sprint(self, PRINT_HIGH, "Woodcutting increased to ", f, "\n");
		}

		sound(trace_ent, CHAN_BODY, "hittree.wav", 1, ATTN_NORM);

        // Tree destroyed
        if (trace_ent.health <= 0)
        {
            trace_ent.solid = SOLID_NOT;
            trace_ent.takedamage = DAMAGE_NO;

			Quest_Event(self, "wood", strtolower(trace_ent.tree_id), 1);

            trace_ent.think = tree_remove;
            trace_ent.nextthink = time + 0.25;
        }
		Hatchet_CheckBreak();
    }
};

//
// Trees, dead trees and ore are dropped as a 32x32 box, which stops on the highest ground under it. On a steep
// slope that left the foot of the model in the air (Jeremy's world sweep 2026-12-27: 77 trees, up to 36u). So:
// never higher over the ground at the centre than what the model has below its origin, less what the slope falls
// away until the edge of the trunk. foot = depth of the model below its origin, trunk = radius down there.
//
void(float foot, float trunk) ResNode_Root =
{
	traceline(self.origin + '0 0 16', self.origin - '0 0 160', TRUE, self);
	if (trace_startsolid || trace_fraction == 1)
		return;

	float nz = trace_plane_normal_z;
	if (nz < 0.35) nz = 0.35;
	float top = trace_endpos_z + foot - 1 - trunk * sqrt(1 - nz * nz) / nz;
	if (self.origin_z <= top)
		return;

	self.origin_z = top;
	setorigin(self, self.origin);
};

//
// misc_tree1 - regular tree
//

float misc_tree_precache_gen; // precache_gen (sv_main.qc) this class last precached in

void() misc_tree =
{
	// First tree of the map precaches, the other ~4250 skip (sv_main.qc).
	if (precache_gen == 0 || misc_tree_precache_gen != precache_gen)
	{
		misc_tree_precache_gen = precache_gen;
		precache_model("models/tree.glb");
		precache_model("models/tree_hardwood.glb");
		precache_model("models/tree_elderwood.glb");
		precache_model("models/tree_frost.glb"); // Frostpine
		precache_model("models/lumberbundle.glb");
		precache_sound("hittree.wav");
		precache_sound("treefall.wav");
	}

	self.solid = SOLID_SLIDEBOX;
	self.worldlight = TRUE;
	self.classname = "tree";
	self.takedamage = DAMAGE_AIM;
	self.max_health = 6 + floor(random() * 4); // 6 - 9 health, and more by tier below
	self.alpha = 1;
	self.mdl = "models/tree.glb";
	if (!self.level) self.level = 1; // entity level key = tier (2 Hardwood, 3 Elderwood, 4 Frostpine)
	if (self.level == 2) self.mdl = "models/tree_hardwood.glb"; // every tier has its own look since 2026-12-26 (dev/tools/terrain/trees.py)
	if (self.level == 3) self.mdl = "models/tree_elderwood.glb";
	if (self.level >= 4) self.mdl = "models/tree_frost.glb"; // Frostpines grow in the snow and look like it (2026-12-25)
	// A chop takes 1 + skill / 20 (DoJob_Hatchet). So a tree falls in 6 or 7 chops for somebody who can just cut its tier (Wood_RequiredSkill)
	// and in fewer later on. .health was set before this was added: until its first regrowth no tree had the health of its tier (2026-12-27)
	if (self.level >= 4) self.max_health += 42;
	else if (self.level == 3) self.max_health += 24;
	else if (self.level == 2) self.max_health += 12;
	else self.max_health += 3;
	self.health = self.max_health;
	self.deadflag = DEAD_DEAD; // Prevent thorn and other spells from hitting me
	self.tree_id = "tree1";

	setmodel(self, self.mdl);
	setsize(self, [-16, -16, 0], [16, 16, 100]);

	// Terrain seat: lift clear of the slope, then box-drop onto the highest
	// ground under the trunk. Kept on purpose (load-time batch 2): the .ent
	// z is the terrain height at the centre, so skipping the drop would sink
	// every tree by the slope across its 32x32 box - median 6u, 282 trees
	// more than 16u (measured against the current heightmap). The setorigin
	// that used to sit between the lift and the drop only re-linked the
	// edict; droptofloor traces from .origin and re-links on success, so it
	// is now only needed when the drop fails and the tree stays at +64.
	self.origin_z += 64;
	if (!droptofloor())
		setorigin(self, self.origin);
	if (self.level == 2) ResNode_Root(29, 30);
	else if (self.level == 3) ResNode_Root(31, 40);
	else if (self.level >= 4) ResNode_Root(20, 17);
	else ResNode_Root(100, 24);

	ResNode_Init(self, RN_STANDING); // networked as a CSQC entity (sv_misc.qc)
};

//
// misc_tree2 - dead tree
//

float misc_tree2_precache_gen;

void() misc_tree2 =
{
	if (precache_gen == 0 || misc_tree2_precache_gen != precache_gen)
	{
		misc_tree2_precache_gen = precache_gen;
		precache_model("models/tree2.glb");
		precache_model("models/lumberbundle.glb");
		precache_sound("hittree.wav");
		precache_sound("treefall.wav");
	}

	self.solid = SOLID_SLIDEBOX;
	self.worldlight = TRUE;
	self.classname = "tree";
	self.takedamage = DAMAGE_AIM;
	self.max_health = 3 + floor(random() * 3); // 3 - 5 health
	self.health = self.max_health;
	self.alpha = 1;
	self.mdl = "models/tree2.glb";
	self.level = 0;
	self.deadflag = DEAD_DEAD; // Prevent thorn and other spells from hitting me
	self.tree_id = "tree2";
	
	setmodel(self, "models/tree2.glb");
	setsize(self, [-12, -12, 0], [12, 12, 100]);

	// Terrain seat, as misc_tree above (median sink if skipped: 5u, 41 over 16u).
	self.origin_z += 64;
	if (!droptofloor())
		setorigin(self, self.origin);
	ResNode_Root(13, 16);

	ResNode_Init(self, RN_STANDING); // networked as a CSQC entity (sv_misc.qc)
};