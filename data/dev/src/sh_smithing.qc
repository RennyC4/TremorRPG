// Blacksmithing (2026-12-27): one table for server and client (server/sv_job_smithing.qc, client/cl_smithing.qc).
//
// Every recipe is ore + wood -> one piece of gear. No recipe cards: the smith knows them all, your skill decides what you can make.
// The materials are always worth at least what the finished item sells for, so smithing can't print gold. What it saves is the shop
// price (about three times the item's worth). dev/tools/smithing/recipes.py checks that and prints the table.
//
// New recipe: a line in Smith_Table (the item needs its itm/<key>.txt and icon as usual), then recipes.py --check.

#define SMITH_TIERS 6
#define SMITH_RECIPES 63
#define SMITH_COOLDOWN 1.5        // seconds between two pieces
// Smithing gain per ore is tier-scaled (Smith_GainPerOre below): higher tiers teach faster

typedef struct
{
	string item;
	float tier;
	float ore;
	float wood;
	float made;      // how many come out
} smith_recipe_t;

smith_recipe_t Smith_Table[SMITH_RECIPES] =
{
	{"Hatchet", 1, 1, 2, 1},
	{"Mining Pick", 1, 1, 2, 1},
	{"Scrap Arrow", 1, 1, 8, 20},
	{"Short Sword", 1, 2, 2, 1},
	{"Flimsy Buckler", 1, 1, 14, 1},
	{"Short Bow", 1, 1, 18, 1},
	{"Oak Maul", 1, 2, 21, 1},
	{"Copper Ring", 1, 5, 1, 1},
	{"Iron Dagger", 2, 6, 2, 1},
	{"Iron Whip", 2, 7, 2, 1},
	{"Iron Sword", 2, 5, 2, 1},
	{"Iron Maul", 2, 7, 5, 1},
	{"Iron Shield", 2, 4, 4, 1},
	{"Long Bow", 2, 3, 8, 1},
	{"Iron Gloves", 2, 4, 1, 1},
	{"Iron Boots", 2, 8, 2, 1},
	{"Iron Greaves", 2, 12, 2, 1},
	{"Iron Shoulders", 2, 12, 2, 1},
	{"Iron Helmet", 2, 12, 2, 1},
	{"Iron Armor", 2, 16, 3, 1},
	{"Steel Dagger", 3, 9, 4, 1},
	{"Steel Whip", 3, 10, 4, 1},
	{"Steel Sword", 3, 8, 4, 1},
	{"Steel Maul", 3, 12, 7, 1},
	{"Steel Shield", 3, 7, 6, 1},
	{"Steel Gloves", 3, 6, 2, 1},
	{"Steel Boots", 3, 12, 4, 1},
	{"Steel Greaves", 3, 18, 5, 1},
	{"Steel Shoulders", 3, 18, 5, 1},
	{"Steel Helmet", 3, 18, 5, 1},
	{"Steel Armor", 3, 25, 6, 1},
	{"Mithril Dagger", 4, 10, 4, 1},
	{"Mithril Whip", 4, 11, 4, 1},
	{"Mithril Sword", 4, 8, 4, 1},
	{"Mithril Maul", 4, 13, 7, 1},
	{"Mithril Shield", 4, 8, 5, 1},
	{"Mithril Bow", 4, 3, 9, 1},
	{"Mithril Gloves", 4, 7, 2, 1},
	{"Mithril Boots", 4, 13, 4, 1},
	{"Mithril Greaves", 4, 20, 5, 1},
	{"Mithril Shoulders", 4, 20, 5, 1},
	{"Mithril Helmet", 4, 20, 5, 1},
	{"Mithril Armor", 4, 26, 8, 1},
	{"Sunstone Dagger", 5, 12, 4, 1},
	{"Sunstone Whip", 5, 13, 4, 1},
	{"Sunstone Sword", 5, 9, 4, 1},
	{"Sunstone Maul", 5, 15, 7, 1},
	{"Sunstone Shield", 5, 9, 5, 1},
	{"Sunstone Bow", 5, 4, 9, 1},
	{"Sunstone Gloves", 5, 8, 2, 1},
	{"Sunstone Boots", 5, 15, 4, 1},
	{"Sunstone Greaves", 5, 23, 5, 1},
	{"Sunstone Shoulders", 5, 23, 5, 1},
	{"Sunstone Helmet", 5, 23, 5, 1},
	{"Sunstone Armor", 5, 29, 8, 1},
	{"Titan Shield", 6, 10, 5, 1}, // sword, dagger, maul and whip come from the Titan's Forge itself
	{"Titan Bow", 6, 5, 9, 1},
	{"Titan Gloves", 6, 7, 2, 1},
	{"Titan Boots", 6, 13, 4, 1},
	{"Titan Greaves", 6, 20, 5, 1},
	{"Titan Shoulders", 6, 20, 5, 1},
	{"Titan Helmet", 6, 20, 5, 1},
	{"Titan Armor", 6, 27, 8, 1}
};

string(float tier) Smith_TierName =
{
	switch (tier)
	{
	case 1: return "Copper";
	case 2: return "Iron";
	case 3: return "Steel";
	case 4: return "Mithril";
	case 5: return "Sunstone";
	}
	return "Titan";
};

string(float tier) Smith_OreName = // steel is iron, just a lot more of it
{
	switch (tier)
	{
	case 1: return "Copper Ore";
	case 2:
	case 3: return "Iron Ore";
	case 4: return "Mithril Ore";
	case 5: return "Sunstone Ore";
	}
	return "Titan Ore";
};

string(float tier) Smith_WoodName =
{
	switch (tier)
	{
	case 1: return "Lumber";
	case 2:
	case 3: return "Hardwood";
	case 4: return "Elderwood";
	}
	return "Frostpine";
};

float(float tier) Smith_SkillRequired =
{
	switch (tier)
	{
	case 1: return 0;
	case 2: return 20;
	case 3: return 40;
	case 4: return 65;
	case 5: return 110;
	}
	return 160;
};

float(float tier) Smith_SkillCap = // this tier teaches nothing more from here on
{
	switch (tier)
	{
	case 1: return 30;
	case 2: return 55;
	case 3: return 80;
	case 4: return 130;
	case 5: return 200;
	}
	return 260;
};

float(float tier) Smith_GainPerOre = // higher tiers teach faster per ore (balance: 2600 -> ~1325 -> ~885 ore; every ore is a whole node, respawn and all)
{
	switch (tier)
	{
	case 1:
	case 2: return 0.15;
	case 3: return 0.225;
	case 4: return 0.3;
	case 5: return 0.375;
	}
	return 0.45; // Titan
};
