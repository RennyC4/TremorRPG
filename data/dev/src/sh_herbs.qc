// Herbalism (2026-12-29): herbs from the wild, potions from an alchemy table. One table for server and client
// (server/sv_job_herbs.qc, client/cl_herbs.qc). The herbs in the world: area_ents/elderfen/herbs.ent, made by dev/tools/herbs/place.py.
//
// - One herbal potion works at a time, a new one takes the place of the old. After each one HERB_WAIT seconds without another.
// - Three of each kind fit in the bags (HERB_CARRY): potions are limited on purpose.
// - None of them raises damage: that is what food is for. The Runner's Tea doesn't add to food, which restores stamina too.
// - A potion never sells for more than its herbs.
//
// New potion: a line in Herb_Table, its effect in sv_job_herbs.qc, itm/<key>.txt and an icon (dev/tools/herbs/make_herbs.py).

#define HERBS 6
#define HERB_POTIONS 10
#define HERB_CARRY 3
#define HERB_WAIT 45            // seconds between two herbal potions
#define HERB_BREW_TIME 1.5      // seconds between two brews
#define HERB_GAIN 0.4           // skill for a herb picked or a potion brewed (balance: 170 was ~570 actions)
#define HERB_IMMUNE_TIME 30     // Mirewort Cure: no new poison
#define HERB_TABLE_RANGE 140

#define STAT_HERBALISM 145      // the skill
#define STAT_HERBTYPE 146       // the herbal potion at work, HERB_* (0 = none)
#define STAT_HERBTIME 147       // when it ends
#define STAT_HERBWAIT 148       // no other one before then

#define HERB_DRAUGHT 1
#define HERB_RUNNER 2
#define HERB_CURE 3
#define HERB_CLEARMIND 4
#define HERB_STONESKIN 5
#define HERB_GATHERER 6
#define HERB_EMBERWARD 7
#define HERB_SWIFTFOOT 8
#define HERB_RESTORATIVE 9
#define HERB_ELIXIR 10

#define HERB_RUNNER_REGEN 1.5   // stamina comes back this much faster
#define HERB_ARMOR 6            // Stoneskin: percent less damage
#define HERB_FIRE 25            // Emberward: percent less fire damage
#define HERB_SPEED 1.08         // Swiftfoot: only out of combat

typedef struct
{
	string item;
	float skill;     // needed to brew it
	float cap;       // teaches nothing more from here on
	float herb1;
	float count1;
	float herb2;     // 0 = none
	float count2;
	float duration;  // 0 = at once
	string does;
} herb_potion_t;

// Hazel's quest potions (Mirewort Cure, Stoneskin Brew, Gravebloom
// Elixir) brew at the skill their main herb picks at (Herb_Skill), so
// her quests are completable when their gather objective is; the quest
// text states that one number for both halves.
herb_potion_t Herb_Table[HERB_POTIONS + 1] =
{
	{"", 0, 0, 0, 0, 0, 0, 0, ""},
	{"Meadow Draught", 0, 35, 1, 3, 0, 0, 24, "Heals 12% of your health"},
	{"Runner's Tea", 15, 45, 1, 2, 2, 1, 180, "Stamina returns 50% faster"},
	{"Mirewort Cure", 15, 55, 2, 2, 1, 1, 0, "Cures poison and burning"},
	{"Clearmind Tea", 35, 70, 3, 2, 2, 1, 30, "Restores 30% of your mana"},
	{"Stoneskin Brew", 35, 80, 3, 3, 0, 0, 180, "You take 6% less damage"},
	{"Gatherer's Brew", 60, 95, 4, 2, 3, 1, 300, "Mine, chop, fish and pick faster"},
	{"Emberward Potion", 70, 105, 4, 3, 0, 0, 180, "Fire hurts you 25% less"},
	{"Swiftfoot Tonic", 90, 125, 5, 2, 4, 1, 120, "8% faster out of combat"},
	{"Frostleaf Restorative", 100, 135, 5, 3, 0, 0, 30, "Heals 25% of your health"},
	{"Gravebloom Elixir", 120, 170, 6, 3, 5, 1, 30, "25% of your health and mana"}
};

string(float herb) Herb_Name =
{
	switch (herb)
	{
	case 1: return "Meadowbell";
	case 2: return "Mirewort";
	case 3: return "Stonethyme";
	case 4: return "Sunthistle";
	case 5: return "Frostleaf";
	case 6: return "Gravebloom";
	}
	return "";
};

string(float herb) Herb_Where =
{
	switch (herb)
	{
	case 1: return "around Elderfen";
	case 2: return "in the marshes of the east";
	case 3: return "in the Verdant Highlands";
	case 4: return "in the Sunscar Waste";
	case 5: return "in Frostfall";
	}
	return "on the Greymoor and in the Duskmarch";
};

float(float herb) Herb_Skill = // needed to pick it
{
	switch (herb)
	{
	case 2: return 15;
	case 3: return 35;
	case 4: return 60;
	case 5: return 90;
	case 6: return 120;
	}
	return 0;
};

float(float herb) Herb_SkillCap = // picking it teaches nothing more from here on
{
	switch (herb)
	{
	case 1: return 25;
	case 2: return 45;
	case 3: return 70;
	case 4: return 100;
	case 5: return 130;
	}
	return 170;
};

float(string itemname) Herb_PotionId = // 0 = not a herbal potion
{
	float i;
	for (i = 1; i <= HERB_POTIONS; i++)
		if (Herb_Table[i].item == itemname)
			return i;
	return 0;
};

string(float secs) Herb_TimeText =
{
	if (secs > 60)
		return sprintf("%g minutes", secs / 60);
	return sprintf("%g seconds", secs);
};

#ifdef SSQC
// The state of a player (rules: sv_job_herbs.qc). Up here because combat, magic and movement ask for it.
.float skill_herbalism;  // STAT_HERBALISM
.float herb_type;        // the potion at work, one at a time
.float herb_finished;    // when it ends
.float herb_tick;        // healing and mana: the next bit
.float herb_wait;        // no other herbal potion before then
.float herb_brew_finished;
.entity herb_table;      // the alchemy table of the open window

void(string itemname) Herb_Drink;
void() Herb_Think;
float() Herb_TryUse;

float(entity p, float type) Herb_Has =
{
	return (p.herb_type == type && p.herb_finished > time);
};

void(entity p) Herb_Clear = // death, logout, another character
{
	p.herb_type = 0;
	p.herb_finished = 0;
	p.herb_tick = 0;
	p.herb_wait = 0;
	p.herb_brew_finished = 0;
	p.herb_table = world;
};

float(entity p) Herb_ArmorMul = { return Herb_Has(p, HERB_STONESKIN) ? 1 - HERB_ARMOR / 100 : 1; };
float(entity p) Herb_FireMul = { return Herb_Has(p, HERB_EMBERWARD) ? 1 - HERB_FIRE / 100 : 1; };
float(entity p, float faster) Herb_GatherMul = { return Herb_Has(p, HERB_GATHERER) ? faster : 1; };
#endif
