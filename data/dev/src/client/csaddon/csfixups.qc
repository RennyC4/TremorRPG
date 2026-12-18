// csfixups.qc - CSAddon compatibility layer (included FIRST of the csaddon
// files, before ca_ui.qc / editor_*.qc / csaddon.qc; see cl_progs.src).
//
// History: this was a separate addon progs (addprogs "csaddon.dat") wrapping
// the parent CSQC progs. It is now merged into csprogs.dat, so the pointers
// below simply alias this progs' own globals and csaddon.qc #undefs every
// macro here at its end, so files included after the editor (cl_sui.qc
// onward) see the real self / trace_* globals (strzone stays macro'd, see csaddon.qc tail).
//
// Macro scope: strzone/strunzone/self/trace_*/isnull/notnull are defined
// ONLY for the csaddon files (csfixups..csaddon in cl_progs.src order).
// Do not rely on them outside that range, and do not add new ones here
// without a matching #undef in csaddon.qc.
//
// strzone hazard: inside the editor strzone(x) is strcat(x), i.e. a temp
// string. FTE temp strings persist (FTE_QC_PERSISTENTTEMPSTRINGS, see
// cl_defs.qc strzone note), so storing one in a global does not dangle the
// way it would on a stock engine, but it is still not a zoned copy: never
// strunzone() it expecting a free, and prefer building display strings
// fresh each frame (the shell does) over caching strcat results in globals.

//addons cannot use certain optimisations - the engine MUST be able to find+fix their string+function indexes.
//Kept even though merged: editor code still looks functions/strings up by
//name (externvalue in csaddon.qc init, sendevent names, brush command
//tables). It disables some optimisations for everything included after
//this file, which is a real perf cost for the whole client; removing it
//needs an in-game A/B (editor + HUD + chat) before it can be called safe.
#pragma optimise addon	//disables any optimisations that would break addons.

//with addons, the engine only tracks one set of globals for most things.
//thus we use pointers in the addon to refer to that set of globals.
//this avoids having to make things shared, and having to pay for every transition.
//Merged progs: point straight at our own globals (set in csfixups() below,
//called from ca_shell_init() in csaddon.qc via CSQC_Init). The macros are
//defined AFTER csfixups() so its body sees the real globals, not itself.

float(optional float timetype) gettime = #519; // rennyc: I'm not sure this is even really used any longer

vector *ptr_trace_endpos;
entity *ptr_trace_ent;
vector *ptr_trace_plane_normal;
entity *ptr_self;

void() csfixups =
{
	ptr_trace_endpos		= &trace_endpos;
	ptr_trace_plane_normal	= &trace_plane_normal;
	ptr_trace_ent			= &trace_ent;
	ptr_self				= &self;
};

//--- editor-only macro aliases (undef'd at the end of csaddon.qc) ---
#define strzone strcat
#define strunzone(x)
#define trace_endpos (*ptr_trace_endpos)
#define trace_plane_normal (*ptr_trace_plane_normal)
#define trace_ent (*ptr_trace_ent)
#define self 		(*ptr_self)
#define isnull(v) (!(int)(v))
#define notnull(v) ((int)(v))

//--- shell globals owned here (single definitions; csaddon.qc and
//editor_terrain.qc must NOT redeclare these - duplicate tentative
//definitions merged silently and hid which file owned the state) ---
vector mousenear;
vector mousefar;
float mousedown;	//0 none, 1 LMB, 2 RMB look, 3 MMB (particles preview)
float shiftdown;
float ctrldown;
float altdown;
vector curmousepos;



enum
{
	MODE_OPTIONS,

	MODE_LIGHTEDIT,
	MODE_TERRAINEDIT,
	MODE_BRUSHEDIT,
	MODE_PARTICLEEDIT,
	MODE_ENTSEDIT,

	MODE_COUNT
};

var string editornames[MODE_COUNT] = {"OPTIONS","LIGHTS", "TERRAIN", "BRUSHES", "PARTICLES", "ENTITIES"};

var float(float vismode) ca_checksave;
