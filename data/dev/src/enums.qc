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
