//
// Tremor Enums: These are networked entities from SSQC -> CSQC
//

#define ENT_PLAYER 1
#define ENT_MONSTER 2
#define ENT_FOUNTAIN 3
#define ENT_WALLTORCH1 4
#define ENT_WALLTORCH2 5
#define ENT_DLIGHT 6
#define ENT_BONFIRE 7
#define ENT_NPC 8
#define ENT_ALLY 9
#define ENT_FISHNODE 10
#define ENT_ARROW 11 // arrows in flight, simulated client-side (sv_combat.qc / cl_misc.qc)
#define ENT_RESNODE 12 // trees and ore nodes, fall / fade animated client-side (sv_misc.qc / cl_misc.qc)
#define ENT_DECOR 13 // misc_model / barrel / func_illusionary, frames advanced client-side (sv_misc.qc / cl_misc.qc)
#define ENT_BOBBER 14 // fishing bobber, flight simulated client-side, draws the fishing line (sv_job_fishing.qc / cl_misc.qc)

// ENT_RESNODE send flags and states
#define RN_SEND_INIT 1 // origin, yaw / roll, scale
#define RN_SEND_STATE 2 // state, modelindex, time since the state started
#define RN_HIDDEN 0 // no model (chopped down / mined out, waiting to respawn)
#define RN_STANDING 1
#define RN_FALLING 2 // tree falling over and fading out
#define RN_FADING 3 // ore fading out

//
// Network optimizations (2026-12-03): shared between SSQC and CSQC
//

// Extra entity send flag (monsters / allies): ai_mode, alpha, movetype.
// Kept apart from ESF_MISC so frequent AI state changes don't resend the name string.
#define ESF_STATE 8192

// CGAMEPACKET events, continuing after CSQC_NPCMARKERS (21)
#define CSQC_EVENTLOG 22 // string: one line for the "event" console (replaces stuffcmd "conecho event ...")
#define CSQC_EVENTLOG_ID 23 // byte id + float value: common event lines, formatted client-side (EVLOG_*)
#define CSQC_LOCALSOUND 24 // string: sample to play locally (replaces stuffcmd "play ...")
#define CSQC_QUEST_PROGRESS 25 // string quest id, byte objective, short progress
#define CSQC_QUESTENTRY 26 // one quest of the quest log, after a CSQC_QUESTINFO header
#define CSQC_SAY_ZONE 27 // byte self/other, string name, string text: zone chat, formatted client-side

// CSQC_EVENTLOG_ID ids
#define EVLOG_HIT 1 // "You hit for ^2<value> ^7damage"
#define EVLOG_TAKEN 2 // "You've taken ^1<value> ^7damage"
#define EVLOG_STAGGERED 3 // "^1You've been staggered!"
#define EVLOG_PARRY 4 // "^2Successful parry!"
#define EVLOG_BACKSTAB 5 // "^1Backstab! +<value> damage !!"
#define EVLOG_ENGAGE 6 // "^1You engage in combat!"

// Quantize an angle to hundredths of a degree in -180..180, fits WriteShort / readshort
float(float a) Net_AngleQ =
{
	a = anglemod(a);
	if (a > 180)
		a -= 360;
	return rint(a * 100);
};

//
// Weather (2026-12-03): shared between SSQC and CSQC
//
// The server decides the weather (sv_weather.qc) and sends the target rain intensity as a global stat:
// 0 = clear, up to 1 = heavy rain. Clients ease towards it and draw / play everything locally (cl_weather.qc).
// 109 / 110 are the netcull distances, 111-113 the player physics stats.
#define STAT_WEATHER 114

//
// Hotbar (2026-12-04): shared between SSQC and CSQC (sv_hotbar.qc / cl_hotbar.qc)
//
// 10 quick slots, each bound to an item or a spell. The server owns the bindings (saved with the
// character) and sends the whole bar to its owner with CSQC_HOTBAR when a binding or the count of a
// bound item changes. Keys 1-9 and 0 run "hotbar 1" .. "hotbar 10".
#define CSQC_HOTBAR 29 // (28 is CSQC_LIGHTNING, sh_daynight.qc) per slot: byte type, [string name], [float count for items]
#define HOTBAR_SLOTS 10
#define HOTBAR_EMPTY 0
#define HOTBAR_ITEM 1 // used / equipped like the inventory "Use" button
#define HOTBAR_SPELL 2 // memorized like the magic screen "Equip" button (name without "Spell - ")

// Menus a hotbar slot can be used from: none, or the player's own screens (not NPC dialogue / shops / bank / login)
float(float menu) Hotbar_MenuAllows =
{
	return (menu == MENU_OFF || menu == MENU_CHARACTER || menu == MENU_INVENTORY || menu == MENU_MAGIC || menu == MENU_QUESTLOG);
};

// "Spell - Thorn" -> "Thorn" (the spell list and spell scrolls use the prefix, spell_equipped doesn't)
string(string s) Hotbar_SpellName =
{
	if (substring(s, 0, 8) == "Spell - ")
		return substring(s, 8, strlen(s) - 8);
	return s;
};
