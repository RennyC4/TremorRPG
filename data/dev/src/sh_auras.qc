// Neutral Magic (2026-12-27): auras and Aegis of Dawn. Numbers and names shared by server (sv_auras.qc) and client (cl_auras.qc).
//
// Auras are long blessings for you and your party, like a paladin's: AURA_TIME seconds plus AURA_TIME_SKILL per Neutral Magic point.
// They plug into the jewelry effects (Jewel_Bonus, sv_combat.qc): whatever a ring can do, an aura can do, for the whole party.
// One aura per caster: a second one from the same caster replaces the first. Auras from different casters add up, but two of the
// same kind don't.
//
// New aura: a number here, its lines in Aura_Name / Aura_Effect, AURAS + 1, its scroll in data/itm + a vendor, an icon
// (dev/tools/icons/make_trades.py), a particle effect aura_<name> in haze.cfg.

#define AURA_MIGHT 1
#define AURA_WISDOM 2
#define AURA_LIFE 3
#define AURA_STONE 4
#define AURA_KINGS 5
#define AURAS 5

#define AURA_TIME 300        // seconds (5 minutes)
#define AURA_TIME_SKILL 3    // more seconds per point of Neutral Magic
#define AURA_TIME_MAX 1800   // no saved aura is ever longer than this
#define AURA_MANA 40
#define AURA_CAST_TIME 2
#define AURA_RANGE 1000      // party members this close get it too

// Aegis of Dawn: whoever carries it gets a ward each time they are hurt, at most one every AEGIS_WARD_TIME seconds
#define AEGIS_NAME "Aegis of Dawn"
#define AEGIS_MANA 35
#define AEGIS_TIME 30        // seconds
#define AEGIS_TIME_SKILL 0.3
#define AEGIS_WARD_TIME 6    // a ward lasts this long, and the next can't form sooner
#define AEGIS_ABSORB 10      // damage one ward soaks up ...
#define AEGIS_ABSORB_SKILL 0.3   // ... + this per point of the caster's Neutral Magic
#define AEGIS_ABSORB_HP 0.05 // ... + this part of the wearer's maximum health
#define AEGIS_RANGE 500

string(float aura) Aura_Name =
{
	switch (aura)
	{
	case AURA_MIGHT: return "Aura of Might";
	case AURA_WISDOM: return "Aura of Wisdom";
	case AURA_LIFE: return "Aura of Life";
	case AURA_STONE: return "Aura of Stone";
	case AURA_KINGS: return "Aura of Kings";
	}
	return "";
};

float(string sname) Aura_Find = // 0 = not an aura
{
	float i;
	for (i = 1; i <= AURAS; i++)
	{
		if (Aura_Name(i) == sname)
			return i;
	}
	return 0;
};

float(float aura, float effect) Aura_Effect = // JEWEL_* numbers, see Jewel_EffectName
{
	switch (aura)
	{
	case AURA_MIGHT:
		if (effect == JEWEL_MELEE) return 10;
		if (effect == JEWEL_RANGED) return 10;
		break;
	case AURA_WISDOM:
		if (effect == JEWEL_SPELL) return 10;
		if (effect == JEWEL_MANA) return 40;
		break;
	case AURA_LIFE:
		if (effect == JEWEL_HEALTH) return 60;
		if (effect == JEWEL_STAMINA) return 20;
		break;
	case AURA_STONE:
		if (effect == JEWEL_DEFENSE) return 10;
		if (effect == JEWEL_RESIST) return 30;
		break;
	case AURA_KINGS: // a little of everything
		if (effect == JEWEL_MELEE) return 6;
		if (effect == JEWEL_RANGED) return 6;
		if (effect == JEWEL_SPELL) return 6;
		if (effect == JEWEL_DEFENSE) return 6;
		if (effect == JEWEL_HEALTH) return 20;
		if (effect == JEWEL_MANA) return 20;
		if (effect == JEWEL_STAMINA) return 10;
		break;
	}
	return 0;
};
