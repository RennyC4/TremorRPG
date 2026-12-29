//shared definitions

#pragma warning disable Q302
#pragma warning disable F302

// The open world, not just any terrain: the battlefields of the War Games are .hmp maps too (2026-12-29)
float() Map_IsWorld = { return (substring(world.model, -9, 9) == "world.hmp"); };

#define PASSWORD_MIN 6 // a new password (Change Password on the character screen)
#define PASSWORD_MAX 31
#define CHARNAME_MAX 12 // max characters in a character name (shared by client text field and server check)
#define USEDISTANCE 72 // Use button distance, used for flavour text and actual distance to trigger NPC
#define CHEST_USE_RANGE 110 // treasure chests only: origin-to-origin F range (prompt + server fallback, 2026-12-17). The generic 72u eye trace sails over the 32u-tall chest at level aim, so chests get a wider, pitch-free check; NPCs/bonfires unchanged.
#define CHEST_USE_DOT 0.5 // chest facing cone, horizontal dot (~60 degrees either side of centre)
#define printf(x, ...) print(sprintf(x, __VA_ARGS__))

void(float speed) TurnToTarget =
{
	vector dir, target_angles;
	float turn_speed, diff;

	if (self.enemy || self.goalentity)
	{
		dir = [0, 0, 0];
		if (self.enemy)
			dir = normalize(self.enemy.origin - self.origin);
		else if (self.goalentity)
			dir = normalize(self.goalentity.origin - self.origin);
		target_angles = vectoangles(dir);
	}
	else
		target_angles = self.idealangles;

    diff = anglemod(target_angles_y - self.angles_y);

    if (diff > 180)		diff -= 360;
    if (diff < -180)	diff += 360;

    turn_speed = speed;

    if (diff > turn_speed)
        self.angles_y = anglemod(self.angles_y + turn_speed);
    else if (diff < -turn_speed)
        self.angles_y = anglemod(self.angles_y - turn_speed);
    else
        self.angles_y = anglemod(self.angles_y + diff); // snap final tiny difference
};

// this visible function returns TRUE even if sight line crossed contents (above and below water), takes view_ofs into account
float (entity targ) visible_ofs =
{
 	traceline (self.origin + self.view_ofs, targ.origin + targ.view_ofs, TRUE, self); // "true", see through other monsters

	if (trace_fraction == 1)
 		return TRUE;
	else
	 	return FALSE;
};

// Returns the shortest signed difference from start to end: result range: -180 to +180
float(float start, float end) angle_diff =
{
    float D;

    D = anglemod(end) - anglemod(start);

    if (D >  180) D -= 360;
    if (D < -180) D += 360;

    return D;
};

void(entity targ) movetofloor =
{
	vector start = targ.origin;
	vector end = start - '0 0 10000';

	traceline(start, end, TRUE, self);

	if (trace_fraction < 1)
		setorigin(targ, trace_endpos);
};

// Removes spaces from a string
string(string s) string_remove_spaces =
{
    string result;
    float i, len;
    len = strlen(s);

    result = "";

    for (i = 0; i < len; i = i + 1)
    {
        string c = substring(s, i, 1);
        if (c != " ") result = strcat(result, c);
    }
    return result;
};

// Converts all A-Z letters in a string to lowercase
string(string s) string_tolower =
{
    string result;
    float i, c, len;

    result = "";
    len = strlen(s);

    for (i = 0; i < len; i = i + 1)
    {
        c = str2chr(s, i); // get character code
        if (c >= 'A' && c <= 'Z')
            c = c + 32; // convert to lowercase
        result = strcat(result, chr2str(c)); // append converted char
    }

    return result;
};

// strip decimal points
string(float f) FloatToIntString =
{
	string s = ftos(f);
	float i = strstrofs(s, ".", 0); // decimal point
	if (i >= 0)
		return substring(s, 0, i); // cut decimals
	return s;
};

float() crandom =
{
    return (random() * 2) - 1;
};

// Strip all non-numeric characters (integer only)
string(string s) String_StripNonNumeric =
{
	string out = "";
	float len = strlen(s);
	float i;
	float ch;

	for (i = 0; i < len; i++)
	{
		ch = str2chr(s, i); // Get ASCII code at this index

		// Keep digits 0–9 (ASCII 48–57)
		if (ch >= 48 && ch <= 57)
			out = strcat(out, substring(s, i, 1));
	}

	return out;
};

// Where in an attack animation the hit lands, as a fraction of the clip.
// Shared by the server (monster attack timing) and the client (when your attack is sent,
// how monster attack clips are played) so animation and damage line up.
// Whips (2026-12-27): piercing weapons with a long reach. "<tier> Whip", or any item name with "Whip" in it
#define WHIP_REACH 130 // attack_length in data/itm/*whip.txt; the lash is drawn this long (cl_whip.qc)
#define WHIP_TIP_FROM 0.7  // from this part of the reach on ...
#define WHIP_TIP_BONUS 1.25 // ... a hit does this much more (Whip_TipDamage, sv_combat.qc)
float(string itemname) Is_Whip =
{
	return (strstrofs(itemname, "Whip", 0) >= 0);
};

// Mauls (2026-12-27): two-handed bashing weapons. Slow, and every swing hits the ground: everything in front within MAUL_RADIUS of the
// impact is hurt, less towards the edge. No shield or bow with them. "<tier> Maul" (or any item name with "Maul" in it)
#define MAUL_AHEAD 42   // the impact, units in front of the wielder
#define MAUL_RADIUS 72 // 92 until 2026-12-28: it hit people the hammer came nowhere near
// A slam breaks a raised shield (Maul_BreakGuard, sv_combat.qc): the block stops only half and the target is stunned. A parry still beats it.
// The stun is shorter on players than one swing (1.9 s), so it never makes the next slam a sure hit
#define MAUL_STUN 2.5
#define MAUL_STUN_PLAYER 1.5
#define MAUL_STUN_STAMINA 30 // what a player loses with it, as from a shield bash
float(string itemname) Is_Maul =
{
	return (strstrofs(itemname, "Maul", 0) >= 0);
};

float(float atype) Attack_HitFraction =
{
	if (atype == 0)
		return 0.5;  // punch
	if (atype == 1)
		return 0.25; // slash
	if (atype == 2)
		return 0.05; // stab
	if (atype == 4)
		return 0.5;  // bow
	return 0.4;      // smash / bash
};

// The same for a given weapon: a whip needs to roll out before it bites
float(string itemname, float atype) Weapon_HitFraction =
{
	if (atype == 2)
	{
		if (Is_Whip(itemname))
			return 0.28;
	}
	return Attack_HitFraction(atype);
};

// ---- What a new character starts with: picked on the creation screen (cl_login.qc), handed out by Starter_Equip (sv_saveload.qc)
#define STARTKITS 6
#define STARTKIT_PACK 100 // the choice travels in the hair style's number, + this * kit: sendevent takes no more arguments
string(float kit) StartKit_Main =
{
	if (kit == 1)
		return "Rusty Dagger";
	if (kit == 2)
		return "Frayed Whip";
	if (kit == 3)
		return "Wood Club";
	if (kit == 4)
		return "Cracked Maul";
	if (kit == 5)
		return "Scrap Arrow";
	return "Broken Sword";
};

string(float kit) StartKit_Off =
{
	if (kit == 4)
		return "Empty"; // takes both hands
	if (kit == 5)
		return "Short Bow";
	return "Broken Buckler";
};

string(float kit) StartKit_Label =
{
	if (kit == 1)
		return "Dagger";
	if (kit == 2)
		return "Whip";
	if (kit == 3)
		return "Club";
	if (kit == 4)
		return "Maul";
	if (kit == 5)
		return "Bow";
	return "Sword";
};

// one line under the choice: the skill it trains, and what comes with it
string(float kit) StartKit_Info =
{
	if (kit == 1)
		return "Pierce skill. Quick, and close. With a shield.";
	if (kit == 2)
		return "Pierce skill. Keeps them at a distance. With a shield.";
	if (kit == 3)
		return "Bash skill. Slow and heavy. With a shield.";
	if (kit == 4)
		return "Bash skill. Takes both hands. Very slow, very heavy.";
	if (kit == 5)
		return "Archery skill. 100 arrows, and a dagger for up close.";
	return "Slash skill. Good at everything. With a shield.";
};
