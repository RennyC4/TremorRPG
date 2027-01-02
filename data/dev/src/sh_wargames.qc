//
// War Games (2026-12-29): the numbers the server (server/sv_wargames.qc) and the client (client/cl_wargames.qc) share.
// Three battlefields, each a terrain map of its own (dev/tools/terrain/wargames.py). A battle runs on its own server node, which closes when it is over.
//

#define WG_DM 0          // Deathmatch, the Ashen Ring: everybody against everybody
#define WG_CTF 1         // Capture the Flag, Bannerfell: Crimson against Azure
#define WG_HOLD 2        // Conquest, Oldoak Vale: Crimson against Azure, five posts to hold (2027-01-02)
#define WG_MODES 3
#define WG_LEVEL 10      // from this level on

var struct
{
	string name;
	string place;
	string map;          // the node's name: always with .hmp, see Stk_NormMap
	float fighters;      // on the field, bots included
	float goal;          // kills / captures that end it
	float seconds;
	float hour;          // time of day there, always the same
	string rules;
	vector middle;       // of the field, on its map
} WG_Table[WG_MODES] =
{
	{"Deathmatch", "The Ashen Ring", "wg_ring.hmp", 8, 15, 480, 17.3, "Everyone for themselves. First to 15 kills.", '-8192 -49152 0'},
	{"Capture the Flag", "Bannerfell", "wg_banners.hmp", 10, 3, 720, 17.3, "Five against five. Bring their flag to yours, three times.", '8192 -49152 0'},
	{"Conquest", "Oldoak Vale", "wg_vale.hmp", 32, 1000, 1200, 17.3, "Sixteen against sixteen. Hold the five posts. First to 1000.", '0 -49152 0'}
};
#define WG_POSTS 5
#define WG_POST_RADIUS 200  // who stands this near to the flag counts
string WG_Post[WG_POSTS] = {"Great Oak", "Hamlet", "Windmill", "Chapel", "Watch Camp"}; // in the order of POSTS, dev/tools/terrain/wargames.py
float(float m) WG_Teams = { return (m == WG_CTF || m == WG_HOLD); };    // Crimson against Azure
float(float m) WG_Least = { return (m == WG_HOLD) ? 6 : 2; };           // players it takes without bots

// This map's battle, -1 = no battlefield
var float wg_mode = -1;
float() WG_Active = { return wg_mode >= 0; };
void() WG_FindMode =
{
	float i;
	string m = world.model;
	wg_mode = -1;
	for (i = 0; i < WG_MODES; i++)
		if (substring(m, -strlen(WG_Table[i].map), strlen(WG_Table[i].map)) == WG_Table[i].map)
			wg_mode = i;
};

#define WG_CRIMSON 1
#define WG_AZURE 2
string(float t) WG_TeamName = { return (t == WG_CRIMSON) ? "Crimson" : "Azure"; };
string(float t) WG_TeamColor = { return (t == WG_CRIMSON) ? "^xF54" : "^x5AF"; };

// Phases
#define WGP_WAIT 0       // the first ones are here, nobody can be hurt yet
#define WGP_FIGHT 1
#define WGP_OVER 2       // the table stands, then everybody goes home

// CSQC_WARGAMES (76): byte what, then
#define CSQC_WARGAMES 76
#define WGM_WINDOW 0     // the window's numbers: see WG_SendWindow
#define WGM_SCORE 1      // the line at the top: see WG_SendScore
#define WGM_BOARD 2      // everybody on the field: byte count, per fighter: byte flags (1 bot, 2 you, 4.. team), short kills, short deaths, byte captures, string name
#define WGM_READY 3      // byte mode + 1 (0 = gone), byte seconds: your battle is ready
#define WGM_KILLED 4     // byte respawn seconds, entity killer (world = a fall / yourself), string killer name: watch them until you are up (cl_wargames.qc WG_KillCam)
#define WGM_POSTS 6      // Conquest: byte count, per post: byte owner (0 nobody) | 4 being fought over, byte 100 + how far it leans (-100 Crimson .. 100 Azure), short x, y, z from the middle
#define WGM_OUT 5        // byte seconds to get back inside the field (0 = back in, or gone): leaving it forfeits the battle (sv_wargames.qc WG_OutsideFrame)

// Leaving the field (2027-01-01): a few seconds to get back in (a knockback over the rim), then the boot: forfeit, no Reaper Marks.
#define WG_OUT_GRACE 5   // seconds outside before the forfeit; dipping back in does not refill it at once (WG_OUT_REFILL)
#define WG_OUT_REFILL 20 // seconds back inside before the grace is whole again
#define WG_OUT_FAR 700   // units past the bounds (absolute, any direction) with no grace: that is no knockback
#define WG_OUT_CEIL 1400 // origin height that counts as outside however central: levitating up out of the fight

// CSEv_WG_ff(what, number)
#define WGO_OPEN 0
#define WGO_QUEUE 1      // mode
#define WGO_LEAVE 2      // the queue
#define WGO_BOTS 3       // 1 = fight against bots too
#define WGO_ENTER 4
#define WGO_DECLINE 5
#define WGO_QUIT 6       // out of a running battle
#define WGO_BUY 7        // index into WG_Shop

#define MENU_WARGAMES 24
#define WG_NPC 5         // set_npc "type" of the Herald

// What a battle pays, in Reaper Marks. Only for those who did something; joining late pays by the time spent there.
#define WG_PAY_FIGHT 40 // balance 2027-01-01: Ascendant all-in 7430 marks; at 25/60 ~16h even winning half your human matches
#define WG_PAY_WIN_HUMAN 90 // real-players-only battle (!wg_bots)
#define WG_PAY_WIN 50    // Deathmatch: the first place, half of it for second and third
#define WG_PAY_KILL 4
#define WG_PAY_BOTKILL 1
#define WG_PAY_CAPTURE 12
#define WG_PAY_RETURN 3
#define WG_PAY_POST 3        // a post taken in Conquest, up to WG_PAY_POSTS of them
#define WG_PAY_POSTS 10
#define WG_PAY_HUMAN_MIN 3   // real fighters on the field for the human win rate: a two-account win-trade pays the bot rate
#define WG_KILLPAY_EACH 6    // paid human kills one victim can give out in a battle (alt kill-trading past this pays nothing)

// The Herald's gear. Good armor for its level, and every piece softens blows from other players
#define WG_RESOLVE 2     // percent less damage from players, a Pitborn/Reaper piece
#define WG_RESOLVE_ASCENDANT 3 // an Ascendant piece (2027-01-01: PvP gear must win PvP)
#define WG_PLAYER_DAMAGE 10    // percent more damage against players, an Ascendant weapon
var struct
{
	string item;
	float marks;
	string trade; // item handed in with the marks ("" = none): Ascendant armor upgrades the Reaper piece
} WG_Shop[] =
{
	{"Pitborn Helmet", 180, ""}, {"Pitborn Shoulders", 180, ""}, {"Pitborn Armor", 260, ""}, {"Pitborn Gloves", 90, ""}, {"Pitborn Greaves", 180, ""}, {"Pitborn Boots", 120, ""},
	{"Reaper Helmet", 540, ""}, {"Reaper Shoulders", 540, ""}, {"Reaper Armor", 780, ""}, {"Reaper Gloves", 270, ""}, {"Reaper Greaves", 540, ""}, {"Reaper Boots", 360, ""},
	// Ascendant (level 85): armor 2600 + cape 700 + weapon 700 + shield 400 = 4500 marks all in
	{"Ascendant Helmet", 450, "Reaper Helmet"}, {"Ascendant Shoulders", 450, "Reaper Shoulders"}, {"Ascendant Armor", 650, "Reaper Armor"}, {"Ascendant Gloves", 200, "Reaper Gloves"}, {"Ascendant Greaves", 450, "Reaper Greaves"}, {"Ascendant Boots", 400, "Reaper Boots"},
	{"Ascendant Cape", 700, ""},
	{"Ascendant Dagger", 700, ""}, {"Ascendant Sword", 700, ""}, {"Ascendant Bow", 700, ""}, {"Ascendant Whip", 700, ""}, {"Ascendant Maul", 700, ""}, {"Ascendant Shield", 400, ""}
};
#define WG_SHOPS 25

float(string item) WG_IsGear =
{
	return (substring(item, 0, 8) == "Pitborn " || substring(item, 0, 7) == "Reaper " || substring(item, 0, 10) == "Ascendant ");
};

float(string item) WG_IsAscendant =
{
	return (substring(item, 0, 10) == "Ascendant ");
};

// Resolve percent one equipped piece gives against players (0 for ordinary gear)
float(string item) WG_ResolveOf =
{
	if (WG_IsAscendant(item))
		return WG_RESOLVE_ASCENDANT;
	if (WG_IsGear(item))
		return WG_RESOLVE;
	return 0;
};
