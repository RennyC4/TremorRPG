//
// The Thorn Gate (2026-12-28): the way into the Duskmarch opens for each player on their own, with the story "The Long Night".
//
// All of it lies in the prop bsps/thorn_gate.bsp (dev/tools/maps/dusk_props.py):
//   func_dusk_seal    one of the three glowing seals. "hide": a condition (sv_npc.qc, Story_Condition); a player who fulfils it doesn't see it any more
//   func_dusk_thorns  the briar across the arch, solid. Gone, to see and to walk through, for whoever fulfils "hide"
// Nothing is stored: the player's quests say what is open. Who isn't let through collides with dimension 4 (Dusk_GateTick, twice a second while somebody is
// near); to the client the thorns simply aren't sent once they are open, so its prediction agrees with the server.
//

#define DUSK_DIM_THORNS 4
#define DUSK_GATE_QUEST "night_10_gate!"

//
// misc_deadtree: a dead tree of the Weeping Wood. Not one of the forester's trees (nothing to chop, nothing to think about): scenery that is sent once, like
// misc_model, but one can't walk through its trunk. "rad" = half the trunk's width.
//
.float rad;
void() misc_deadtree =
{
	PrecacheModelOnce(self.model);
	setmodel(self, self.model);
	if (self.scale <= 0)
		self.scale = 1;
	setsize(self, [-self.rad, -self.rad, 0], [self.rad, self.rad, 200]);
	self.solid = SOLID_SLIDEBOX;
	self.movetype = MOVETYPE_NONE;
	self.worldlight = TRUE;
	Decor_Init();
};

.string dusk_hide_for;
.float dusk_told;

float() Dusk_GateCustomize =
{
	entity p = other;
	vector o;

	if (p.classname != "player" || !p.loggedin)
		return TRUE;
	o = (self.absmin + self.absmax) * 0.5;
	if (fabs(p.origin_x - o_x) > 7000 || fabs(p.origin_y - o_y) > 7000)
		return FALSE;
	return !Story_Condition(p, self.dusk_hide_for);
};

#pragma warning disable F326 // customizeentityforclient: exactly what this is for, four entities in the whole world
void() func_dusk_seal =
{
	self.dusk_hide_for = self.hide;
	setmodel(self, self.model);
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.customizeentityforclient = Dusk_GateCustomize;
};

void() dusk_thorns_touch =
{
	float n;

	if (other.classname != "player" || !other.loggedin)
		return;
	if (other.dusk_told > time)
		return;
	other.dusk_told = time + 6;
	n = 3 - (Story_Condition(other, "night_05_drowned!") > 0) - (Story_Condition(other, "night_07_sun!") > 0) - (Story_Condition(other, "night_09_forge!") > 0);
	if (n > 0)
		sprint(other, PRINT_HIGH, "The thorns draw tighter. ", (n == 1) ? "One seal still holds them shut.\n" : ((n == 2) ? "Two seals still hold them shut.\n" : "Three seals hold them shut.\n"));
	else
		sprint(other, PRINT_HIGH, "The seals are gone, but the thorns wait for something. Somebody in Elderfen may know the word.\n");
};

void() func_dusk_thorns =
{
	self.dusk_hide_for = self.hide;
	setmodel(self, self.model);
	self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_PUSH;
	self.dimension_solid = DUSK_DIM_THORNS;
	self.touch = dusk_thorns_touch;
	self.customizeentityforclient = Dusk_GateCustomize;
};

#pragma warning enable F326

// From Player_CoordZone's half second tick
void(entity p) Dusk_GateTick =
{
	if (p.origin_x < 27000 || p.origin_x > 33500)
		return;
	if (Story_Condition(p, DUSK_GATE_QUEST))
		p.dimension_hit = p.dimension_hit - (p.dimension_hit & DUSK_DIM_THORNS);
	else
		p.dimension_hit = p.dimension_hit | DUSK_DIM_THORNS;
};
