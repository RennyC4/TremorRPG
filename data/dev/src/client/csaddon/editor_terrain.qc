// editor_terrain.qc - CSAddon terrain editor (UI Phase 2, D1/D2 honesty pass)
//
// Left panel: tool groups (Sculpt/Paint/Mesh/Section), value fields,
// radius/quantity/percent sliders, shape toggle, Save/Reload, status +
// brush info. Right panel (paint tools): texture search + grid + preview.
// Both panels are ca_panel-registered, so clicks on them never sculpt.
// Tab hides panels; sculpting still works with panels hidden.
//
// Honesty rules baked in:
// - Tools only work on a heightmap (*.hmp, i.e. world.hmp). On a BSP /
//   dungeon map every edit (incl. Save/Reload) is refused with a warning.
// - mod_terrain_networked: the "teredit" sendevent has NO server handler
//   in this codebase, so networked edits would silently vanish. They are
//   refused instead of faked; dirty is never cleared by a fake save.
//   Only tex-get (read-only, local) and mesh-add (local-only, labelled)
//   still run while networked.
// - Save clears *UNSAVED* only when the engine reports chunks written > 0.
//   Loose maps/world/*.hms shadow world.pk3 until repacked (status says so).
// - Section tools (tex-kill/mesh-kill/reset/reload-section) affect the
//   WHOLE section; radius is ignored by the engine and labelled as such.
//   They need a two-press confirm; autorepeat never confirms.
// - No undo: terrain_edit (#278) exposes no height/hole/texture-mix
//   readback (only TEREDIT_TEX_GET names), so a pre-stroke snapshot is
//   impossible through the engine API. Ctrl+Z explains instead of faking.
// - Flatten to Q never calls the suspected engine debug staircase op
//   staircase op: Alt+LMB eyedrops a height into Quantity,
//   Flatten stamps it with TEREDIT_HEIGHT_SET, then Percent is a
//   HEIGHT_SMOOTH soften pass (Percent 0 = exact plateau).
// - Stamps (Ramp / Road) are two-click A/B: lerped HEIGHT_SET dabs
//   (cap 256) and, for Road, TEX_BLEND (Percent < 100) or TEX_REPLACE
//   (Percent 100) dabs, dirt by default. Road can also flatten along
//   the ramp (toggle) and records grass-clear strokes under the road.
//   Full 4-texture sections are probed per dab, skipped, and counted
//   in the status warning. Esc cancels an armed stamp; the A click
//   alone never dirties.
// - Autosave/backup: dirty terrain idle 120s autosaves (toggle
//   tremor_ca_terrain_autosave, Options). Before TEREDIT_SAVE the loose
//   maps/world/block_*.hms are binary-copied (fread/fwrite - the
//   engine fcopy builtin truncates its source upstream, never use it) to
//   editor_backups/terrain-<ts>/ under the fopen sandbox
//   (repo data/data/editor_backups/...) with a blocks.txt sidecar and
//   a manifest line in the shared editor_backups/index.txt
//   ("<name> 0 <blocks> <sha256 of name:size list>"); manual saves
//   snapshot only if the last snapshot is over 300s old. Terrain
//   manifest rows prune to the newest 10 (files deleted via sidecar).
//   Restore is staged from Options (csaddon.qc), never written over
//   maps/world from QC: the fopen sandbox cannot reach it.
// - Each 1024u section holds only 4 textures (engine limit). Painting a
//   5th is silently refused by the engine, and TEREDIT_TEX_SETMASK makes
//   full sections checkerboard-flicker as a warning. That flicker is OFF
//   by default (tremor_ca_terrain_flicker / F key / footer toggle); instead the
//   bottom status bar names the section's 4 textures when the cursor
//   section is full and the selected texture is not one of them.
// - Displacement layers (HL2-like cliff patches): up to 8 layers per section
//   (the paint slot 0-7 selects the layer). Disp raise/lower sculpts one layer
//   along the hit normal inside Radius; Disp clear removes the selected layer
//   from the whole section (two-press confirm). Layers save as section ver 4.
//   Overhanging geometry that crosses section bounds shows a red reticle +
//   bottom-bar warning: loaded neighbours' overflow still collides even if a
//   neighbouring section has not loaded yet.
// - Dig (cave): carves a voxel cave cavity into the heightmap via
//   TEREDIT_CAVE_DIG. Clicking the surface opens an entrance, clicking
//   inside caves extends tunnels; caves render/collide/point-contents
//   through the section (saved as ver 3 with TSF_HASCAVES). No undo;
//   cave fill is not implemented (use Reload all/section to discard).
// - Grass: tufts come from baked mask/height textures (grass_bake.py),
//   so painting cannot truly go live (no dynamic-texture upload in QC).
//   Instead tex-painting grass/grass2 (add) or anything else (remove)
//   previews instantly via shader stroke circles (tremor_grass_stroke*,
//   last 32 dabs, editor-only, cleared on close), and the explicit
//   Grass + / Grass - tools record override strokes to
//   data/data/grass_strokes.txt (fopen sandbox; copy to
//   data/grass_strokes.txt to commit) which grass_bake.py applies over
//   the terrain-derived mask - grass decoupled from terrain texture,
//   e.g. clear it under a placed building or add a patch on dirt.
//   Workflow: paint -> Save terrain -> python grass_bake.py (in
//   data/dev/tools/grass) -> vid_reload. Save/bottom bar remind while
//   grass is stale; strokes are a permanent override layer, not
//   consumed by the bake (undo = paint opposite, or delete the line
//   and rebake). Bake still excludes water/holes/steep slopes/props.

enum
{
	ter_reload,		//reload the entire thing
	ter_save,			//save the entire heightmap
	ter_sethole,		//punch a hole in the terrain
	ter_fillhole,		//fill holes back in (SETHOLE with negative quantity)
	ter_dig,			//carve a cave cavity into the heightmap (CAVE_DIG) / dig through cave walls/roofs
	ter_height_set,		//set heights to a specific value
	ter_height_smooth,	//smooth the heights slightly (non-destructive)
	ter_height_spread,	//smooth the heights slightly (leaves center as-is)
	ter_height_flatten,	//flatten toward centre height (SUSPECTED debug staircase, see header)
	ter_height_raise,	//raise the terrain in a bell (negative value to lower)
	ter_height_lower,	//lower the terrain in a bell (negative value to raise)
	ter_tex_kill,		//WHOLE SECTION: set section texture (radius ignored)
	ter_tex_get,		//get section texture (local read-only)
	ter_tex_paint,		//paint a specific texture with gracefulish blending.
	ter_tex_paint_single,	//paint a texture with 100% opacity and no attenuation (other than radius)
	ter_mixconcentrate,	//figure out which is the strongest mixed texture and make it stronger
	ter_mixnoise,		//add random noise to the affected samples
	ter_mixblur,		//blur the texture mixture
	ter_water_set,		//set water height (quantity = height)
	ter_mesh_add,		//add a mesh (local-only when networked)
	ter_mesh_kill,		//WHOLE SECTION: remove meshes (radius ignored)
	ter_tint,			//paints new colour modifiers/tints
	ter_grass_add,		//grass override add (preview + recorded stroke, no tex change)
	ter_grass_remove,	//grass override remove (preview + recorded stroke)
	ter_ramp,		//two-click A/B lerped HEIGHT_SET stamp
	ter_road,		//two-click A/B road paint (+ optional flatten)
	ter_reset,			//WHOLE SECTION: destroy the section, resetting it to default.
	ter_reloadsect,		//WHOLE SECTION: reload a section, reverting changes.
	ter_disp_raise,		//sculpt selected displacement layer (paint slot 0-7) along hit normal
	ter_disp_lower,		//sculpt selected displacement layer inward along hit normal
	ter_disp_clear,		//WHOLE SECTION: clear selected displacement layer
	ter_blank,
	ter_radius,
	ter_quant,
	ter_strength,
	ter_mesh,
	ter_tintval,
	ter_tex,
	ter_roundpegsquarehole,
	ter_count
};
static var float eradius = 256;		//negative = square brush (engine convention)
static var float equant = 8;
static var float epercent = 40;
static var float squaretool = 0;
static string tex[8];
static var string tint[8] = {"1 1 1", "1.2 0.9 0.9", "0 1 0"};
static string meshname;
static var float curtool = ter_blank;
static var float lasttool = ter_height_raise;
static int painttex;
static float mautorepeattime;
static float ter_mouse_was_down;
static float ter_stroke_blocked;
static entity tempent;
static var searchhandle texturesearch = (searchhandle)-1;

float autocvar_mod_terrain_networked;
var float autocvar_tremor_ca_terrain_flicker = 0;	//1 = engine checkerboard flicker on full sections (default off)
var float autocvar_tremor_ca_terrain_autosave = 1;	//1 = autosave dirty terrain after 120s idle (Options toggle)
float editor_terrain_dirty;	//unsaved terrain edits; cleared only by a real save/reload
float() editor_terrain_typing =
{
	if (curtool >= ter_radius)
	{
		if (curtool <= ter_tex)
			return TRUE;
	}
	return FALSE;
};

//vidsize: ca_ui.qc, mousedown: csfixups.qc (no duplicate globals)

//--- status line (left panel footer) + console warnings ---
static string ter_status;
static float ter_status_kind;	//0 info, 1 warning, 2 error
static float ter_status_time;
static string ter_last_warn;
static float ter_last_warn_time;

void(string msg, float kind) ter_set_status =
{
	ter_status = msg;
	ter_status_kind = kind;
	ter_status_time = gettime(5);
};
//warning: status + console print, throttled so autorepeat cannot spam
void(string msg) ter_warn =
{
	ter_set_status(msg, 1);
	if (msg != ter_last_warn)
	{
		print(strcat(msg, "\n"));
		ter_last_warn = msg;
		ter_last_warn_time = gettime(5);
	}
	else if (gettime(5) - ter_last_warn_time > 2)
	{
		print(strcat(msg, "\n"));
		ter_last_warn_time = gettime(5);
	}
};

//short display name: strip textures/ prefix, any path, and extension
string(string fname) ter_short_tex =
{
	float slash;
	if (substring(fname, 0, 9) == "textures/")
		fname = substring(fname, 9, -1);
	slash = strstrofs(fname, "/", 0);
	while (slash >= 0)
	{
		fname = substring(fname, slash + 1, -1);
		slash = strstrofs(fname, "/", 0);
	}
	if (substring(fname, -4, 4) == ".png")
		fname = substring(fname, 0, -5);
	else if (substring(fname, -4, 4) == ".tga")
		fname = substring(fname, 0, -5);
	else if (substring(fname, -4, 4) == ".jpg")
		fname = substring(fname, 0, -5);
	return fname;
};

//--- cursor-section texture probe (4-texture limit warning) ---
//Cached by 1024u section, refreshed at most twice a second, so hovering
//costs 4 TEREDIT_TEX_GET reads per section change, not per frame.
static string ter_sect_tex[4];
static var float ter_sect_x = 999999;
static var float ter_sect_y = 999999;
static float ter_sect_time;
static string ter_sect_sel;
static string ter_sect_warn;	//"" = cursor section can accept selected tex
static float ter_sect_full;
//stamp state (Stage 3; logic with the stamp block below)
static vector ter_stamp_a;
static float ter_stamp_armed;	//0, or ter_ramp / ter_road awaiting click B
static float ter_flat_q;	//last eyedropped height (Quantity is the live target)
static float ter_flat_q_set;
static var float ter_road_flatten = 1;	//Road also ramps heights A.z->B.z

//--- value clamps (single source of truth for sliders/typing/keys) ---
#define TER_RADIUS_MIN 16
#define TER_RADIUS_MAX 2048
#define TER_QUANT_MIN -512
#define TER_QUANT_MAX 512
void() ter_clamp_values =
{
	eradius = bound(TER_RADIUS_MIN, fabs(eradius), TER_RADIUS_MAX);
	if (squaretool)
		eradius = -eradius;
	equant = bound(TER_QUANT_MIN, equant, TER_QUANT_MAX);
	epercent = bound(0, epercent, 100);
	painttex = bound(0, painttex, 7);
};

//--- map / network gates ---
//Heightmaps announce themselves with the .hmp suffix ("world.hmp");
//BSP/dungeon maps announce a bare name ("mines"). Anything else: refuse.
float() ter_map_ok =
{
	if (mapname == "")
		return FALSE;
	if (substring(strtolower(mapname), -4, 4) == ".hmp")
		return TRUE;
	return FALSE;
};
float() ter_map_is_world =
{
	string base;
	float slash;
	base = strtolower(mapname);
	slash = strstrofs(base, "/", 0);
	while (slash >= 0)
	{
		base = substring(base, slash + 1, -1);
		slash = strstrofs(base, "/", 0);
	}
	return base == "world.hmp";
};
//TRUE when edits would be sent to a server that has no teredit handler
float() ter_networked_blocked =
{
	if (autocvar_mod_terrain_networked)
	{
		if (!isserver())
			return TRUE;
	}
	return FALSE;
};

//--- tool classification ---
float(float tool) ter_is_entry =
{
	if (tool >= ter_radius)
	{
		if (tool <= ter_tex)
			return TRUE;
	}
	return FALSE;
};
float(float tool) ter_is_section =
{
	if (tool == ter_tex_kill)
		return TRUE;
	if (tool == ter_mesh_kill)
		return TRUE;
	if (tool == ter_reset)
		return TRUE;
	if (tool == ter_reloadsect)
		return TRUE;
	if (tool == ter_disp_clear)
		return TRUE;
	return FALSE;
};
float(float tool) ter_repeatable =
{
	//stroke tools only. Holes/fill/mesh-add/tex-get/section/save/reload
	//never autorepeat (holding LMB must not punch through to far terrain,
	//confirm a destructive op, or spam section kills).
	if (tool == ter_height_smooth)
		return TRUE;
	if (tool == ter_height_spread)
		return TRUE;
	if (tool == ter_height_flatten)
		return TRUE;
	if (tool == ter_water_set)
		return TRUE;
	if (tool == ter_height_set)
		return TRUE;
	if (tool == ter_dig)
		return TRUE;
	if (tool == ter_height_raise)
		return TRUE;
	if (tool == ter_height_lower)
		return TRUE;
	if (tool == ter_tex_paint)
		return TRUE;
	if (tool == ter_tex_paint_single)
		return TRUE;
	if (tool == ter_mixconcentrate)
		return TRUE;
	if (tool == ter_mixnoise)
		return TRUE;
	if (tool == ter_mixblur)
		return TRUE;
	if (tool == ter_tint)
		return TRUE;
	if (tool == ter_grass_add)
		return TRUE;
	if (tool == ter_grass_remove)
		return TRUE;
	if (tool == ter_disp_raise)
		return TRUE;
	if (tool == ter_disp_lower)
		return TRUE;
	return FALSE;
};
float(float tool) ter_is_paint =
{
	if (tool == ter_tex_paint)
		return TRUE;
	if (tool == ter_tex_paint_single)
		return TRUE;
	if (tool == ter_tex_get)
		return TRUE;
	if (tool == ter_tex_kill)
		return TRUE;
	if (tool == ter_mixconcentrate)
		return TRUE;
	if (tool == ter_mixnoise)
		return TRUE;
	if (tool == ter_mixblur)
		return TRUE;
	if (tool == ter_tint)
		return TRUE;
	if (tool == ter_tex)
		return TRUE;
	if (tool == ter_tintval)
		return TRUE;
	if (tool == ter_grass_add)
		return TRUE;
	if (tool == ter_grass_remove)
		return TRUE;
	if (tool == ter_road)
		return TRUE;
	return FALSE;
};
float(float tool) ter_is_stamp =
{
	if (tool == ter_ramp)
		return TRUE;
	if (tool == ter_road)
		return TRUE;
	return FALSE;
};

static string toolname[ter_count] =
{
	"reload", "save", "holes", "fill holes", "dig", "height set", "height smooth",
	"height spread", "flatten to Q", "height raise", "height lower",
	"tex kill (section)", "tex get", "tex paint blend", "tex paint single",
	"tex concentrate", "tex noise", "tex blur", "water set", "mesh add",
	"mesh kill (section)", "tex tint", "grass add", "grass remove",
	"ramp", "road",
	"revert section to default",
	"reload single section",
	"disp raise", "disp lower", "disp clear (section)", "",
	"rad", "quant", "str", "mesh", "tint", "tex", "shape"
};
static string ter_toollabel[ter_count] =
{
	"Reload all", "Save", "Punch holes", "Fill holes", "Dig", "Height set",
	"Smooth", "Spread", "Flatten to Q", "Raise", "Lower",
	"Tex kill sect", "Tex get", "Paint blend", "Paint single",
	"Concentrate", "Tex noise", "Tex blur", "Water set", "Mesh add",
	"Mesh kill sect", "Tint", "Grass +", "Grass -", "Ramp A-B", "Road A-B",
	"Reset section",
	"Reload section", "Disp raise", "Disp lower", "Disp clear sect", "",
	"Radius", "Quantity", "Percent", "Mesh name", "Tint value",
	"Texture", "Shape"
};
string(float tool) ter_toolhint =
{
	if (tool == ter_sethole)
		return "Punch holes: click punches 128u cells. v1 save snaps holes to 256u - set mod_terrain_savever 2. No autorepeat.";
	if (tool == ter_fillhole)
		return "Fill holes: click over a hole (from above works best). Radius must cover the hole. No autorepeat.";
	if (tool == ter_dig)
		return "Dig cave: click/hold terrain, cave wall or cave roof to carve a spherical cavity (Radius = cavity size) into the heightmap. First click near the surface opens an entrance; keep digging inside to tunnel. Caves save with section ver 3.";
	if (tool == ter_height_raise)
		return "Raise: bell by Quantity units per stroke tick. Hold LMB to stroke.";
	if (tool == ter_height_lower)
		return "Lower: bell by Quantity units per stroke tick. Hold LMB to stroke.";
	if (tool == ter_height_set)
		return "Height set: sets heights toward Quantity (absolute height).";
	if (tool == ter_water_set)
		return "Water set: sets water height to Quantity inside radius.";
	if (tool == ter_height_smooth)
		return "Smooth: blends heights by Percent per tick.";
	if (tool == ter_height_spread)
		return "Spread: smooths around the centre by Percent per tick (centre kept).";
	if (tool == ter_height_flatten)
		return "Flatten to Q: Alt+LMB eyedrops a height into Quantity, then hold LMB to stamp it (HEIGHT_SET). Percent = smooth soften pass after each dab (0 = exact plateau, 20-40 blends edges).";
	if (tool == ter_ramp)
		return "Ramp: click A, click B - heights lerp A.z to B.z in HEIGHT_SET dabs (cap 256, spacing from Radius). Esc cancels. Line preview shows the run.";
	if (tool == ter_road)
		return "Road: click A, click B - paints selected texture (dirt by default) along the line: Percent < 100 blends, 100 replaces. Road-flatten toggle also ramps heights A.z to B.z. Grass under the road is preview-cleared and recorded. Full sections are skipped and counted. Esc cancels.";
	if (tool == ter_tex_paint)
		return "Paint blend: mixes selected texture at Percent per tick. Grass previews live (grass/grass2 adds, other textures remove). Sections hold 4 textures max; full sections refuse a 5th (status bar names them, F toggles flicker).";
	if (tool == ter_tex_paint_single)
		return "Paint single: replaces texture at 100% inside radius (Percent ignored). Sections hold 4 textures max; a 5th is refused.";
	if (tool == ter_tex_get)
		return "Tex get: reads the 4 section textures at the click (local, read-only).";
	if (tool == ter_tex_kill)
		return "Tex kill: REMOVES the selected texture from the whole section, freeing its slot (its weight moves to the first remaining texture). Radius ignored. Select one of the section's 4 textures (tex get lists them), click terrain twice to confirm.";
	if (tool == ter_mixconcentrate)
		return "Concentrate: strengthens strongest mix. Amount = Quantity raw engine units (not Percent).";
	if (tool == ter_mixnoise)
		return "Tex noise: randomises mix. Amount = Quantity raw engine units (not Percent).";
	if (tool == ter_mixblur)
		return "Tex blur: blurs mix. Amount = Quantity raw engine units (not Percent).";
	if (tool == ter_tint)
		return "Tint: paints tint colour at Percent per tick. Edit tint value in Paint group.";
	if (tool == ter_grass_add)
		return "Grass +: adds grass here WITHOUT changing terrain texture (Percent = density, 100 = full; select grass2 texture for dry grass). Previews live, stroke recorded to data/data/grass_strokes.txt for grass_bake.py. Bake excludes water/holes/steep/props.";
	if (tool == ter_grass_remove)
		return "Grass -: removes grass here WITHOUT changing terrain texture (Percent = strength). Previews live, stroke recorded to data/data/grass_strokes.txt for grass_bake.py.";
	if (tool == ter_mesh_add)
		return "Mesh add: places mesh preview (radius = scale). [ ] { } ( ) rotate. Local-only when networked.";
	if (tool == ter_mesh_kill)
		return "Mesh kill: WHOLE SECTION meshes removed. Radius ignored. Click terrain twice to confirm.";
	if (tool == ter_reset)
		return "Reset section: WHOLE SECTION back to default. Radius ignored. Click terrain twice to confirm.";
	if (tool == ter_reloadsect)
		return "Reload section: WHOLE SECTION reloaded from disk, discarding its edits. Radius ignored. Click twice to confirm.";
	if (tool == ter_disp_raise)
		return "Disp raise: sculpts displacement layer selected by the paint slot (0-7) outward along the hit normal, Quantity = strength per tick, Radius = falloff. Layers are HL2-style cliff/surface patches saved as section ver 4. Overflow beyond section bounds shows a warning; physics follows loaded neighbour overflow.";
	if (tool == ter_disp_lower)
		return "Disp lower: sculpts the selected displacement layer (paint slot 0-7) inward along the hit normal. Quantity = strength per tick. Overhanging geometry crossing section bounds warns and stays collidable from loaded sections.";
	if (tool == ter_disp_clear)
		return "Disp clear: WHOLE SECTION selected displacement layer (paint slot 0-7) removed. Radius ignored. Click terrain twice to confirm.";
	if (tool == ter_reload)
		return "Reload all: discards ALL unsaved terrain changes. Click twice to confirm.";
	if (tool == ter_save)
		return "Save: writes loose .hms chunks shadowing world.pk3 - repack pk3 to ship. Then run grass_bake.py + vid_reload if grass is stale.";
	if (tool == ter_tex)
		return "Texture picker: click a texture in the right panel to paint with it.";
	return "Select a tool, hold LMB on terrain to sculpt. +/- radius, [ ] quantity, ( ) percent.";
};

//--- two-press confirm for destructive ops ---
//Autorepeat (repeated) never counts as the second press, so holding the
//mouse down cannot confirm by accident.
static var float terrain_confirm_tool = -1;
static float terrain_confirm_time;
static float terrain_confirm_sx;	//section the first press armed on
static float terrain_confirm_sy;
static string terrain_confirm_tex;	//tex-kill: texture the first press armed on
static float(float tool, float repeated, vector pos) terrain_confirmed =
{
	if (repeated)
		return FALSE;
	if (terrain_confirm_tool == tool)
	{
		if (gettime(5) - terrain_confirm_time < 3)
		{
			//second press must land on the SAME section (and, for
			//tex-kill, the same texture) the first press armed on -
			//otherwise it re-arms there instead of destroying it.
			//Reload-all has no section and is exempt.
			if (tool == ter_reload)
			{
				terrain_confirm_tool = -1;
				return TRUE;
			}
			if (floor(pos_x / 1024) == terrain_confirm_sx)
			{
				if (floor(pos_y / 1024) == terrain_confirm_sy)
				{
					if (tool != ter_tex_kill || tex[painttex] == terrain_confirm_tex)
					{
						terrain_confirm_tool = -1;
						return TRUE;
					}
				}
			}
			ter_warn("Confirm moved: that is a different section/texture than the first click - click THERE again within 3s to confirm.");
		}
	}
	terrain_confirm_tool = tool;
	terrain_confirm_time = gettime(5);
	terrain_confirm_sx = floor(pos_x / 1024);
	terrain_confirm_sy = floor(pos_y / 1024);
	terrain_confirm_tex = tex[painttex];
	if (tool == ter_reload)
		ter_warn("Confirm: click Reload again within 3s - discards ALL unsaved terrain changes!");
	else if (tool == ter_reset)
		ter_warn("Confirm: click terrain again within 3s - WHOLE SECTION reverts to default!");
	else if (tool == ter_reloadsect)
		ter_warn("Confirm: click terrain again within 3s - WHOLE SECTION reloads from disk, discarding its edits!");
	else if (tool == ter_tex_kill)
		ter_warn(sprintf("Confirm: click terrain again within 3s - '%s' REMOVED from whole section, slot freed, its weight moves to first remaining texture (radius ignored)!", tex[painttex]));
	else if (tool == ter_mesh_kill)
		ter_warn("Confirm: click terrain again within 3s - WHOLE SECTION meshes removed (radius ignored)!");
	else
		ter_warn("Destructive terrain op armed: click again within 3s to confirm.");
	return FALSE;
};

#define terrain_edit terrain_editfoo
__variant(float action, ...) terrain_edit = #278;

//--- mouse trace (single path for edit + reticle) ---
//Ray is always o + normalize(t-o)*8192. Returns TRUE only on a real hit:
//sky clicks (trace_fraction >= 1) and starts inside solid (<= 0) are no-ops,
//so section tools can never clamp a sky click onto an edge section.
static vector ter_hitpos;
static vector ter_hitnormal;
static float ter_hitfrac;
float() ter_trace =
{
	vector t;
	vector o;
	t = mousefar;
	o = mousenear;
	if (vlen(t - o) < 1)
		return FALSE;
	t = o + normalize(t - o) * 8192;
	traceline(o, t, TRUE, world);
	self = world;
	ter_hitpos = trace_endpos;
	ter_hitnormal = trace_plane_normal;
	ter_hitfrac = trace_fraction;
	if (trace_fraction >= 1)
		return FALSE;
	if (trace_fraction <= 0)
		return FALSE;
	return TRUE;
};

//Query the 4 texture names of the section under pos (throttled/cached)
//and rebuild the full-section warning for the selected paint texture.
void(vector pos, float force) ter_section_probe =
{
	float sx;
	float sy;
	float i;
	float found;
	float queried;
	sx = floor(pos_x / 1024);
	sy = floor(pos_y / 1024);
	queried = FALSE;
	if (force)
		queried = TRUE;
	else if (sx != ter_sect_x)
		queried = TRUE;
	else if (sy != ter_sect_y)
		queried = TRUE;
	else if (gettime(5) - ter_sect_time > 0.5)
		queried = TRUE;
	if (queried)
	{
		ter_sect_x = sx;
		ter_sect_y = sy;
		ter_sect_time = gettime(5);
		for (i = 0; i < 4; i += 1)
			ter_sect_tex[i] = strzone((string)terrain_edit(TEREDIT_TEX_GET, pos, 0, i));
	}
	else if (ter_sect_sel == tex[painttex])
		return;	//cached names + same selection: warning already current
	ter_sect_sel = tex[painttex];
	ter_sect_full = FALSE;
	ter_sect_warn = "";
	if (tex[painttex] == "")
		return;
	found = FALSE;
	for (i = 0; i < 4; i += 1)
	{
		if (ter_sect_tex[i] == "")
			return;	//free slot: paint will claim it
		if (strtolower(ter_sect_tex[i]) == strtolower(tex[painttex]))
			found = TRUE;
	}
	if (found)
		return;
	ter_sect_full = TRUE;
	ter_sect_warn = sprintf("Section full (4/4): %s / %s / %s / %s - tex-kill one to paint '%s' (F: flicker %s)",
		ter_short_tex(ter_sect_tex[0]), ter_short_tex(ter_sect_tex[1]),
		ter_short_tex(ter_sect_tex[2]), ter_short_tex(ter_sect_tex[3]),
		ter_short_tex(tex[painttex]),
		autocvar_tremor_ca_terrain_flicker ? "on" : "off");
};
string(float mask) ter_disp_dirs =
{
	string d;
	d = "";
	if (floor(mask / 1) - floor(mask / 2) * 2 >= 1)
		d = strcat(d, "-X ");
	if (floor(mask / 2) - floor(mask / 4) * 2 >= 1)
		d = strcat(d, "+X ");
	if (floor(mask / 4) - floor(mask / 8) * 2 >= 1)
		d = strcat(d, "-Y ");
	if (floor(mask / 8) - floor(mask / 16) * 2 >= 1)
		d = strcat(d, "+Y ");
	return d;
};
//--- displacement overflow / neighbour-encroachment indicator (throttled) ---
static string ter_disp_warn;
static float ter_disp_encroach;
static var float ter_disp_sx = 999999;
static var float ter_disp_sy = 999999;
static float ter_disp_time;
void(vector pos, float force) ter_disp_probe =
{
	float sx;
	float sy;
	float queried;
	float info;
	float overflow;
	float encroach;
	sx = floor(pos_x / 1024);
	sy = floor(pos_y / 1024);
	queried = FALSE;
	if (force)
		queried = TRUE;
	else if (sx != ter_disp_sx)
		queried = TRUE;
	else if (sy != ter_disp_sy)
		queried = TRUE;
	else if (gettime(5) - ter_disp_time > 0.5)
		queried = TRUE;
	if (!queried)
		return;
	ter_disp_sx = sx;
	ter_disp_sy = sy;
	ter_disp_time = gettime(5);
	info = (float)terrain_edit(TEREDIT_DISP_INFO, pos, 0, 0);
	overflow = floor(info / 256) - floor(info / 4096) * 16;
	encroach = floor(info / 4096);
	ter_disp_encroach = encroach;
	ter_disp_warn = "";
	if (overflow != 0)
		ter_disp_warn = sprintf("Displacement crosses section bounds (%s): keep neighbours loaded; loaded overflow still collides.", ter_disp_dirs(overflow));
	if (encroach != 0)
	{
		if (ter_disp_warn != "")
			ter_disp_warn = strcat(ter_disp_warn, " ");
		ter_disp_warn = strcat(ter_disp_warn, sprintf("Neighbour displacement enters here from (%s): collision is enforced even before this section loads.", ter_disp_dirs(encroach)));
	}
};
//bottom status bar (shell): full-section warning beats grass reminder
string() ter_grass_reminder;
string() ter_bottom_status =
{
	if (ter_stamp_armed)
		return sprintf("%s A set at %g %g h=%g - click B to apply, Esc cancels",
			ter_stamp_armed == ter_road ? "Road" : "Ramp",
			ter_stamp_a_x, ter_stamp_a_y, ter_stamp_a_z);
	if (ter_disp_warn != "")
		return ter_disp_warn;
	if (curtool == ter_tex_paint)
	{
		if (ter_sect_warn != "")
			return ter_sect_warn;
	}
	if (curtool == ter_tex_paint_single)
	{
		if (ter_sect_warn != "")
			return ter_sect_warn;
	}
	if (curtool == ter_tex)
	{
		if (ter_sect_warn != "")
			return ter_sect_warn;
	}
	return ter_grass_reminder();
};
float() ter_bottom_status_kind =
{
	return 2;	//warning colour in the shell bottom bar
};
void() ter_toggle_flicker =
{
	if (autocvar_tremor_ca_terrain_flicker)
	{
		cvar_set("tremor_ca_terrain_flicker", "0");
		terrain_edit(TEREDIT_TEX_SETMASK, 0);
		ter_set_status("Full-section flicker OFF: status bar warns instead (F toggles).", 0);
	}
	else
	{
		cvar_set("tremor_ca_terrain_flicker", "1");
		ter_set_status("Full-section flicker ON: sections that cannot accept the selected texture checkerboard (F toggles).", 1);
	}
	ter_sect_sel = "";	//rebuild warning text with the new flicker state
};


//--- grass preview strokes + recorded overrides (see header) ---
#define TER_GRASS_MAX 32
static float ter_grass_x[TER_GRASS_MAX];
static float ter_grass_y[TER_GRASS_MAX];
static float ter_grass_r[TER_GRASS_MAX];	//signed: negative = grass2 share
static float ter_grass_w[TER_GRASS_MAX];	//signed strength: + add, - remove
static float ter_grass_count;
static float ter_grass_loaded;		//stroke file read into preview this session
static float ter_grass_stale;		//terrain changed in a way the grass bake must redo
static float ter_grass_bake_pending;	//override strokes recorded this session
static float ter_grass_session;		//strokes recorded since last save
static float ter_grass_unrecorded;	//a stroke failed to append (dirty must stay)
static float ter_edits_unsaved;		//non-grass terrain edits unsaved (grass-only save must not clear these)
static vector ter_grass_last;		//last recorded dab centre (coalescing)
static float ter_grass_last_w;
static float ter_grass_last_r;

void() ter_grass_sync =
{
	float i;
	for (i = 0; i < TER_GRASS_MAX; i += 1)
		cvar_set(sprintf("tremor_grass_stroke%g", i),
			sprintf("%g %g %g %g", ter_grass_x[i], ter_grass_y[i],
				ter_grass_r[i], ter_grass_w[i]));
	cvar_set("tremor_grass_preview", ftos(ter_grass_count));
};
//editor closed: preview must never leak into normal play. Recorded
//strokes reload from file next time terrain mode strokes.
void() ter_grass_preview_clear =
{
	ter_grass_count = 0;
	ter_grass_loaded = FALSE;
	cvar_set("tremor_grass_preview", "0");
};
//push one preview circle, chronological, oldest dropped past 32.
//Coalesced by caller spacing so a long stroke stays represented.
void(vector pos, float radius, float strength, optional float nosync) ter_grass_preview_push =
{
	float i;
	if (ter_grass_count >= TER_GRASS_MAX)
	{
		for (i = 1; i < TER_GRASS_MAX; i += 1)
		{
			ter_grass_x[i - 1] = ter_grass_x[i];
			ter_grass_y[i - 1] = ter_grass_y[i];
			ter_grass_r[i - 1] = ter_grass_r[i];
			ter_grass_w[i - 1] = ter_grass_w[i];
		}
		ter_grass_count = TER_GRASS_MAX - 1;
	}
	ter_grass_x[ter_grass_count] = pos_x;
	ter_grass_y[ter_grass_count] = pos_y;
	ter_grass_r[ter_grass_count] = radius;
	ter_grass_w[ter_grass_count] = strength;
	ter_grass_count += 1;
	if (!nosync)
		ter_grass_sync();
};
//TRUE when this dab is far enough from the last recorded one (or the
//brush changed) to be worth a new circle / file line.
float(vector pos, float radius, float strength) ter_grass_dab_worth =
{
	float dx;
	float dy;
	if (ter_grass_last_w == 0)
		return TRUE;
	if ((strength > 0) != (ter_grass_last_w > 0))
		return TRUE;
	if (fabs(radius) != fabs(ter_grass_last_r))
		return TRUE;
	dx = pos_x - ter_grass_last_x;
	dy = pos_y - ter_grass_last_y;
	if (dx * dx + dy * dy >= (fabs(radius) * 0.35) * (fabs(radius) * 0.35))
		return TRUE;
	return FALSE;
};
//parse one stroke file stream into the preview (last 32 win).
//Format: add|remove x y radius strength share   (# = comment)
float(filestream fh) ter_grass_parse =
{
	string line;
	float n;
	float guard;
	float rad;
	float str;
	n = 0;
	guard = 0;
	for (;;)
	{
		line = fgets(fh);
		if (!line)
			break;
		guard += 1;
		if (guard > 100000)
			break;
		if (tokenize(line) < 6)
			continue;
		rad = fabs(stof(argv(3)));
		str = fabs(stof(argv(4)));
		//same validity the bake enforces: a hand-edited 0/negative/
		//huge radius or strength must not preview as a giant circle
		if (rad < 1 || rad > 2048 || str <= 0)
			continue;
		str = bound(0, str, 1);
		//nosync: one cvar sync after the whole file, not 33 per line
		if (argv(0) == "add")
		{
			ter_grass_preview_push([stof(argv(1)), stof(argv(2)), 0],
				stof(argv(5)) > 0.5 ? -rad : rad, str, TRUE);
			n += 1;
		}
		else if (argv(0) == "remove")
		{
			ter_grass_preview_push([stof(argv(1)), stof(argv(2)), 0],
				rad, -str, TRUE);
			n += 1;
		}
	}
	ter_grass_sync();
	return n;
};
//load recorded strokes once per editor session so earlier overrides
//preview too. Shadow (data/data/, where the editor writes) wins over
//the committed data/grass_strokes.txt - same rule as grass_bake.py.
void() ter_grass_load =
{
	filestream fh;
	searchhandle h;
	float n;
	if (ter_grass_loaded)
		return;
	ter_grass_loaded = TRUE;
	fh = fopen("grass_strokes.txt", FILE_READ);
	if (fh >= 0)
	{
		n = ter_grass_parse(fh);
		fclose(fh);
		if (n > 0)
			print(sprintf("Grass: %g override stroke(s) loaded from data/data/grass_strokes.txt (previewing last %g).\n", n, ter_grass_count));
		return;
	}
	h = search_begin("grass_strokes.txt", 0, TRUE);
	if (h >= 0)
	{
		if (search_getsize(h) > 0)
		{
			fh = search_fopen(h, 0);
			if (fh >= 0)
			{
				n = ter_grass_parse(fh);
				fclose(fh);
				if (n > 0)
					print(sprintf("Grass: %g override stroke(s) loaded from data/grass_strokes.txt (previewing last %g).\n", n, ter_grass_count));
			}
		}
		search_end(h);
	}
};
//record one explicit Grass +/- dab: preview + append to the stroke
//file (fopen sandbox: data/data/grass_strokes.txt). Header written
//when the file is new. Returns FALSE if the file could not be opened
//(preview still shows; status says so - never silently unrecorded).
float(vector pos, float radius, float strength, float share) ter_grass_record =
{
	filestream fh;
	float isnew;
	ter_grass_load();
	if (!ter_grass_dab_worth(pos, radius, strength))
		return TRUE;	//coalesced into the previous dab
	//open first: on failure nothing previews and the coalescing
	//anchor does not move, so the next dab retries instead of the
	//stroke silently vanishing into a preview-only circle
	fh = fopen("grass_strokes.txt", FILE_READ);
	isnew = (fh < 0);
	if (fh >= 0)
		fclose(fh);
	fh = fopen("grass_strokes.txt", FILE_APPEND);
	if (fh < 0)
	{
		ter_grass_unrecorded = TRUE;
		ter_warn("Grass stroke NOT recorded (and not previewed): cannot open data/data/grass_strokes.txt for append. *UNSAVED* kept.");
		return FALSE;
	}
	ter_grass_last = pos;
	ter_grass_last_w = strength;
	ter_grass_last_r = radius;
	ter_grass_preview_push(pos, share > 0.5 ? -fabs(radius) : fabs(radius), strength);
	if (isnew)
	{
		fputs(fh, "# Tremor grass override strokes v1 - written by CSAddon Grass + / Grass -\n");
		fputs(fh, "# add|remove x y radius strength share(0=grass,1=grass2)\n");
		fputs(fh, "# Applied by data/dev/tools/grass/grass_bake.py over the terrain mask.\n");
		fputs(fh, "# Permanent layer, not consumed: undo = opposite stroke, or delete line + rebake.\n");
	}
	fputs(fh, sprintf("%s %g %g %g %g %g\n", strength > 0 ? "add" : "remove",
		pos_x, pos_y, fabs(radius), fabs(strength), share));
	fclose(fh);
	ter_grass_unrecorded = FALSE;
	ter_grass_bake_pending = TRUE;
	ter_grass_session += 1;
	return TRUE;
};
//tex-paint preview only: the terrain texture itself is the persistence
//(bake derives grass from it), so nothing is recorded - recording it
//would resurrect grass after a later repaint. grass/grass2 adds,
//any other texture removes.
void(string texname, float strength) ter_grass_tex_preview =
{
	string name;
	float share;
	ter_grass_load();
	name = strtolower(ter_short_tex(texname));
	share = 0;
	if (name == "grass2")
		share = 1;
	if (name == "grass")
	{
		if (ter_grass_dab_worth(ter_hitpos, fabs(eradius), strength))
		{
			ter_grass_last = ter_hitpos;
			ter_grass_last_w = strength;
			ter_grass_last_r = fabs(eradius);
			ter_grass_preview_push(ter_hitpos, fabs(eradius), strength);
		}
	}
	else if (name == "grass2")
	{
		if (ter_grass_dab_worth(ter_hitpos, fabs(eradius), strength))
		{
			ter_grass_last = ter_hitpos;
			ter_grass_last_w = strength;
			ter_grass_last_r = fabs(eradius);
			ter_grass_preview_push(ter_hitpos, -fabs(eradius), strength);
		}
	}
	else
	{
		if (ter_grass_dab_worth(ter_hitpos, fabs(eradius), -strength))
		{
			ter_grass_last = ter_hitpos;
			ter_grass_last_w = -strength;
			ter_grass_last_r = fabs(eradius);
			ter_grass_preview_push(ter_hitpos, fabs(eradius), -strength);
		}
	}
	ter_grass_stale = TRUE;
};
string() ter_grass_reminder =
{
	if (ter_grass_stale)
		return "Grass stale: Save terrain, run grass_bake.py (data/dev/tools/grass), then vid_reload.";
	if (ter_grass_bake_pending)
		return "Grass strokes recorded (data/data/grass_strokes.txt): run grass_bake.py, then vid_reload.";
	return "";
};

//--- stamps: eyedropper Q, Ramp, Road (Stage 3) ---
static float ter_stamp_full_count;	//distinct full sections skipped by last stamp
void() ter_entry_commit;	//defined with the entry fields below

void() ter_stamp_cancel =
{
	if (ter_stamp_armed)
		ter_set_status("Stamp cancelled (Esc): nothing applied.", 0);
	ter_stamp_armed = 0;
};
//shell cleanup hook: an armed stamp must not survive closing the
//editor or switching mode; neither may a pending section confirm or
//the full-section flicker mask (it would checkerboard normal play)
void() editor_terrain_cancel_stamp =
{
	ter_stamp_armed = 0;
	terrain_confirm_tool = -1;
	terrain_edit(TEREDIT_TEX_SETMASK, 0);
};

//Alt+LMB: pick the height under the cursor into Quantity and select
//Flatten to Q. Same gates as an edit (hmp / networked / underside),
//even though picking is read-only, so Q never arms a refused flatten.
void() ter_eyedropper =
{
	if (ter_is_entry(curtool))
		ter_entry_commit();
	if (!ter_map_ok())
	{
		ter_warn(sprintf("Eyedropper refused: '%s' is not a heightmap (.hmp).", mapname));
		return;
	}
	if (ter_networked_blocked())
	{
		ter_warn("Eyedropper refused: networked terrain edits are refused (no server teredit handler), so Flatten to Q would not apply.");
		return;
	}
	if (!ter_trace())
	{
		ter_warn("Eyedropper: no terrain under cursor (sky click), Q unchanged.");
		return;
	}
	if (ter_hitnormal_z < 0)
	{
		ter_warn("Eyedropper: hit an underside/roof (normal faces down), Q unchanged.");
		return;
	}
	ter_stamp_armed = 0;
	ter_flat_q = ter_hitpos_z;
	ter_flat_q_set = TRUE;
	equant = ter_flat_q;
	ter_clamp_values();
	lasttool = curtool;
	curtool = ter_height_flatten;
	terrain_confirm_tool = -1;
	ter_set_status(sprintf("Q = %g (eyedropped). Hold LMB to flatten to Q; Percent %g soften (0 = exact).", ter_flat_q, epercent), 0);
};

//Is pos's 1024u section full (4 textures) without holding texname?
//Cached per section+texture so a stamp crossing one section probes once.
static var float ter_full_sx = 999999;
static var float ter_full_sy = 999999;
static string ter_full_tex;
static float ter_full_result;
float(vector pos, string texname) ter_section_full_for =
{
	float sx;
	float sy;
	float i;
	string name;
	sx = floor(pos_x / 1024);
	sy = floor(pos_y / 1024);
	if (sx == ter_full_sx)
	{
		if (sy == ter_full_sy)
		{
			if (ter_full_tex == texname)
				return ter_full_result;
		}
	}
	ter_full_sx = sx;
	ter_full_sy = sy;
	ter_full_tex = texname;
	ter_full_result = TRUE;
	for (i = 0; i < 4; i += 1)
	{
		name = (string)terrain_edit(TEREDIT_TEX_GET, pos, 0, i);
		if (name == "")
			ter_full_result = FALSE;	//free slot: paint claims it
		else if (strtolower(name) == strtolower(texname))
			ter_full_result = FALSE;	//already held: paint strengthens it
	}
	return ter_full_result;
};

//Apply an armed stamp A->b. Returns dabs actually applied (0 = refuse,
//caller leaves dirty untouched). Ramp: lerped HEIGHT_SET. Road: paint
//dabs (blend/replace), optional flatten ramp first, grass clear
//preview+record under non-grass road tex (add under grass road tex).
float(vector b) ter_stamp_apply =
{
	vector a;
	vector pos;
	float dist;
	float steps;
	float i;
	float t;
	float applied;
	float skipped;
	string roadtex;
	float full_sx[64];
	float full_sy[64];
	float nfull;
	float sx;
	float sy;
	float seen;
	float j;
	a = ter_stamp_a;
	dist = sqrt((b_x - a_x) * (b_x - a_x) + (b_y - a_y) * (b_y - a_y));
	steps = ceil(dist / max(16, fabs(eradius) * 0.5));
	if (steps < 1)
		steps = 1;
	if (steps > 255)
		steps = 255;	//cap: 256 dabs incl. both ends; spacing widens on long stamps
	roadtex = tex[painttex];
	if (roadtex == "")
		roadtex = "dirt";
	applied = 0;
	skipped = 0;
	nfull = 0;
	ter_full_sx = 999999;	//force fresh probes for this stamp
	for (i = 0; i <= steps; i += 1)
	{
		t = i / steps;
		pos_x = a_x + (b_x - a_x) * t;
		pos_y = a_y + (b_y - a_y) * t;
		pos_z = a_z + (b_z - a_z) * t;
		if (curtool == ter_ramp)
		{
			terrain_edit(TEREDIT_HEIGHT_SET, pos, eradius, pos_z);
			applied += 1;
		}
		else	//road
		{
			if (ter_road_flatten)
			{
				terrain_edit(TEREDIT_HEIGHT_SET, pos, eradius, pos_z);
				applied += 1;
			}
			if (ter_section_full_for(pos, roadtex))
			{
				skipped += 1;
				sx = floor(pos_x / 1024);
				sy = floor(pos_y / 1024);
				seen = FALSE;
				for (j = 0; j < nfull; j += 1)
				{
					if (full_sx[j] == sx)
					{
						if (full_sy[j] == sy)
							seen = TRUE;
					}
				}
				if (!seen)
				{
					if (nfull < 64)
					{
						full_sx[nfull] = sx;
						full_sy[nfull] = sy;
						nfull += 1;
					}
				}
			}
			else
			{
				if (epercent >= 100)
					terrain_edit(TEREDIT_TEX_REPLACE, pos, eradius, roadtex);
				else
					terrain_edit(TEREDIT_TEX_BLEND, pos, eradius,
						max(epercent, 1) / 100.0, roadtex);
				applied += 1;
				ter_sect_time = 0;	//paint may have claimed a slot
			}
			//grass override under the road wherever the road actually
			//landed: painted dabs, plus flattened dabs whose paint was
			//skipped (full section) - the strip is road-shaped either
			//way. A skipped dab with flatten off gets no stroke.
			if (ter_road_flatten || !ter_section_full_for(pos, roadtex))
			{
				ter_grass_load();
				if (strtolower(ter_short_tex(roadtex)) == "grass")
					ter_grass_record(pos, fabs(eradius),
						bound(0.05, epercent / 100.0, 1), 0);
				else if (strtolower(ter_short_tex(roadtex)) == "grass2")
					ter_grass_record(pos, fabs(eradius),
						bound(0.05, epercent / 100.0, 1), 1);
				else
					ter_grass_record(pos, fabs(eradius),
						-bound(0.05, epercent / 100.0, 1), 0);
			}
		}
	}
	ter_stamp_full_count = nfull;
	if (curtool == ter_ramp)
		ter_set_status(sprintf("Ramp applied: %g dabs, height %g -> %g over %gu. *UNSAVED* until Save.", applied, a_z, b_z, dist), 0);
	else if (nfull > 0)
		ter_warn(sprintf("Road applied (%s, %g dabs) but %g section(s) full (4/4) skipped %g dab(s): tex-kill a slot there and re-run the road.", roadtex, applied, nfull, skipped));
	else
		ter_set_status(sprintf("Road applied: %s, %g dabs over %gu%s. Grass %s recorded. *UNSAVED* until Save.",
			roadtex, applied, dist, ter_road_flatten ? ", flattened along ramp" : "",
			(strtolower(ter_short_tex(roadtex)) == "grass" ||
			 strtolower(ter_short_tex(roadtex)) == "grass2") ? "add" : "clear"), 0);
	return applied;
};


//--- binary file copy (NEVER fcopy: upstream FTE fcopy truncates its
//SOURCE file - a backup snapshot would destroy the live blocks it was
//meant to protect, and staging would destroy the backup) ---
//Copy an open read stream to dst (fopen sandbox write path), chunked,
//and verify the destination size matches the source size exactly.
//Does not close src. On any failure the partial dst is removed.
float(filestream src, string dst) ter_copy_stream =
{
	filestream out;
	__variant *buf;
	int total;
	int done;
	int chunk;
	int got;
	total = fsize(src);
	if (total < 0)
		return FALSE;
	out = fopen(dst, FILE_WRITE);
	if (out < 0)
		return FALSE;
	buf = memalloc(65536);
	if (!buf)
	{
		fclose(out);
		fremove(dst);
		return FALSE;
	}
	done = 0;
	while (done < total)
	{
		chunk = total - done;
		if (chunk > 65536)
			chunk = 65536;
		got = fread(src, buf, chunk);
		if (got != chunk)
			break;
		if (fwrite(out, buf, chunk) != chunk)
			break;
		done += chunk;
	}
	memfree(buf);
	fclose(out);
	if (done != total)
	{
		fremove(dst);
		return FALSE;
	}
	out = fopen(dst, FILE_READ);
	if (out < 0)
		return FALSE;
	got = fsize(out);
	fclose(out);
	if (got != total)
	{
		fremove(dst);
		return FALSE;
	}
	return TRUE;
};
//Copy a sandbox-readable file (data/data/... area) to dst. For files
//outside the sandbox (maps/world/*.hms) open via search_fopen and use
//ter_copy_stream - plain fopen READ cannot reach them.
float(string src, string dst) ter_copy_file =
{
	filestream fh;
	float ok;
	fh = fopen(src, FILE_READ);
	if (fh < 0)
		return FALSE;
	ok = ter_copy_stream(fh, dst);
	fclose(fh);
	return ok;
};
//A backup block name is exactly a basename block_*.hms - anything with
//a path separator or .. in a sidecar/manifest is refused, so a stray
//or hand-edited list can never fremove/copy outside the backup dir.
float(string base) ter_block_name_ok =
{
	if (substring(strtolower(base), 0, 6) != "block_")
		return FALSE;
	if (substring(strtolower(base), -4, 4) != ".hms")
		return FALSE;
	if (strstrofs(base, "/", 0) >= 0)
		return FALSE;
	if (strstrofs(base, "\\", 0) >= 0)
		return FALSE;
	if (strstrofs(base, "..", 0) >= 0)
		return FALSE;
	return TRUE;
};

//--- terrain backup snapshot + autosave (Stage 3) ---
static float ter_last_snapshot;	//gettime(5) of last snapshot, 0 = none
static float ter_last_edit;	//gettime(5) of last dirtying edit
static float ter_autosave_next;	//earliest next autosave attempt
static float ter_snapshot_seq;

//Copy the on-disk maps/world/block_*.hms into
//editor_backups/terrain-<ts>/ (fopen sandbox: repo
//data/data/editor_backups/...) + blocks.txt sidecar + manifest line,
//pruning terrain rows to the newest 10. Returns blocks copied,
//0 = no blocks found, -1 = copy/manifest failure. Best-effort:
//callers still save, but say so in the status.
float() ter_snapshot_blocks =
{
	searchhandle h;
	filestream fh;
	float i;
	float n;
	float count;
	float failed;
	string fname;
	string base;
	string name;
	string list;
	string digest_src;
	string manifest;
	string line;
	string out;
	float pos;
	float nl;
	float terrain_lines;
	float skip;
	float seen_terrain;
	float slash;
	name = strcat("terrain-", strftime(TRUE, "%Y%m%d-%H%M%S"));
	//same-second snapshots (and a restarted session reusing -1) must
	//never merge into an existing backup dir
	while (fexists(strcat("editor_backups/", name, "/blocks.txt")))
	{
		ter_snapshot_seq += 1;
		name = strcat("terrain-", strftime(TRUE, "%Y%m%d-%H%M%S"),
			sprintf("-%g", ter_snapshot_seq));
	}
	h = search_begin("maps/world/block_*.hms", 0, TRUE);
	if (h < 0)
		return 0;
	n = search_getsize(h);
	count = 0;
	failed = 0;
	list = "";
	digest_src = "";
	for (i = 0; i < n; i += 1)
	{
		fname = search_getfilename(h, i);
		if (fname == "")
			continue;
		base = fname;
		slash = strstrofs(base, "/", 0);
		while (slash >= 0)
		{
			base = substring(base, slash + 1, -1);
			slash = strstrofs(base, "/", 0);
		}
		if (!ter_block_name_ok(base))
			continue;
		if (strstrofs(strcat("\n", list), strcat("\n", base, "\n"), 0) >= 0)
		{
			failed += 1;	//duplicate basename: second copy would overwrite the first
			continue;
		}
		fh = search_fopen(h, i);
		if (fh < 0)
		{
			failed += 1;
			continue;
		}
		digest_src = strcat(digest_src, sprintf("%s:%i;", base, fsize(fh)));
		if (!ter_copy_stream(fh, strcat("editor_backups/", name, "/", base)))
		{
			fclose(fh);
			failed += 1;
			continue;
		}
		fclose(fh);
		list = strcat(list, base, "\n");
		count += 1;
	}
	search_end(h);
	if (count == 0)
		return failed ? -1 : 0;
	fh = fopen(strcat("editor_backups/", name, "/blocks.txt"), FILE_WRITE);
	if (fh < 0)
		return -1;
	fputs(fh, list);
	fclose(fh);
	//manifest: keep every placed row, newest 9 old terrain rows + this
	manifest = "";
	fh = fopen("editor_backups/index.txt", FILE_READ);
	if (fh >= 0)
	{
		for (;;)
		{
			line = fgets(fh);
			if (!line)
				break;
			manifest = strcat(manifest, line, "\n");
		}
		fclose(fh);
	}
	terrain_lines = 0;
	pos = 0;
	while (pos < strlen(manifest))
	{
		nl = strstrofs(manifest, "\n", pos);
		if (nl < 0)
			break;
		line = substring(manifest, pos, nl - pos);
		pos = nl + 1;
		if (substring(line, 0, 8) == "terrain-")
			terrain_lines += 1;
	}
	skip = terrain_lines + 1 - 10;
	if (skip < 0)
		skip = 0;
	out = "";
	seen_terrain = 0;
	pos = 0;
	while (pos < strlen(manifest))
	{
		nl = strstrofs(manifest, "\n", pos);
		if (nl < 0)
		{
			line = substring(manifest, pos, -1);
			pos = strlen(manifest);
		}
		else
		{
			line = substring(manifest, pos, nl - pos);
			pos = nl + 1;
		}
		if (line == "")
			continue;
		if (substring(line, 0, 8) == "terrain-")
		{
			seen_terrain += 1;
			if (seen_terrain <= skip)
			{
				//pruned: delete its blocks via the sidecar list
				string oldname;
				string bline;
				filestream bf;
				float sp;
				sp = strstrofs(line, " ", 0);
				oldname = (sp > 0) ? substring(line, 0, sp) : line;
				bf = fopen(strcat("editor_backups/", oldname, "/blocks.txt"), FILE_READ);
				if (bf >= 0)
				{
					for (;;)
					{
						bline = fgets(bf);
						if (!bline)
							break;
						if (ter_block_name_ok(bline))
							fremove(strcat("editor_backups/", oldname, "/", bline));
					}
					fclose(bf);
				}
				fremove(strcat("editor_backups/", oldname, "/blocks.txt"));
				continue;
			}
		}
		out = strcat(out, line, "\n");
	}
	out = strcat(out, sprintf("%s 0 %g %s\n", name, count,
		digest_hex("SHA2-256", digest_src)));
	fh = fopen("editor_backups/index.txt.tmp", FILE_WRITE);
	if (fh < 0)
		return -1;
	fputs(fh, out);
	fclose(fh);
	if (frename("editor_backups/index.txt.tmp", "editor_backups/index.txt") != 0)
	{
		fh = fopen("editor_backups/index.txt", FILE_WRITE);
		if (fh < 0)
			return -1;
		fputs(fh, out);
		fclose(fh);
		fremove("editor_backups/index.txt.tmp");
	}
	if (!failed)
		ter_last_snapshot = gettime(5);
	print(sprintf("Terrain backup %s: %g block(s)%s -> data/data/editor_backups/%s/\n",
		name, count, failed ? sprintf(" (%g FAILED)", failed) : "", name));
	if (failed)
		return -1;
	return count;
};

//Save path shared by the Save button and autosave. Snapshot first:
//always for autosave, manual only when the last snapshot is >300s old
//(or none this session). Dirty clears only on chunks > 0 (or a
//grass-only session, whose strokes are already in their file).
void(float autosave) ter_save_now =
{
	float chunks;
	float snap;
	string snapnote;
	if (!ter_map_ok())
	{
		ter_warn(sprintf("Save refused: '%s' is not a heightmap (.hmp). Terrain tools only work on world.hmp.", mapname));
		return;
	}
	if (ter_networked_blocked())
	{
		ter_warn("Save refused: mod_terrain_networked has no server teredit handler - nothing would be saved. *UNSAVED* kept.");
		return;
	}
	snapnote = "";
	snap = -2;	//not attempted
	if (autosave)
		snap = ter_snapshot_blocks();
	else if (ter_last_snapshot == 0)
		snap = ter_snapshot_blocks();
	else if (gettime(5) - ter_last_snapshot > 300)
		snap = ter_snapshot_blocks();
	if (snap > 0)
		ter_last_snapshot = gettime(5);	//failed/empty snapshot must not suppress the next one
	if (snap == -1)
		snapnote = " BACKUP SNAPSHOT FAILED (see console).";
	else if (snap == 0)
		snapnote = " No loose block_*.hms found to snapshot (terrain still only in world.pk3).";
	else if (snap > 0)
		snapnote = sprintf(" Backup snapshot: %g block(s) in editor_backups/.", snap);
	if (cvar("mod_terrain_savever") != 2)
		print("Warning: saving terrain as v1; holes will snap/grow to 256u cells. Set mod_terrain_savever 2 before saving to preserve hole shape.\n");
	chunks = (float)terrain_edit(TEREDIT_SAVE);
	if (chunks > 0)
	{
		ter_edits_unsaved = FALSE;
		ter_grass_session = 0;
		editor_terrain_dirty = ter_grass_unrecorded;	//unrecorded stroke keeps *UNSAVED*
		ter_last_edit = 0;
		if (ter_grass_stale)
		{
			ter_set_status(sprintf("%s %g chunks (loose .hms shadow world.pk3).%s GRASS STALE: run grass_bake.py in data/dev/tools/grass, then vid_reload.",
				autosave ? "Autosaved" : "Saved", chunks, snapnote), 1);
			print(sprintf("Saved %g terrain chunks. Grass stale: run data/dev/tools/grass/grass_bake.py, then vid_reload.\n", chunks));
		}
		else if (ter_grass_bake_pending)
		{
			ter_set_status(sprintf("%s %g chunks.%s Grass strokes in data/data/grass_strokes.txt: run grass_bake.py, then vid_reload.",
				autosave ? "Autosaved" : "Saved", chunks, snapnote), 1);
			print("Grass strokes recorded to data/data/grass_strokes.txt - copy to data/grass_strokes.txt to commit, run grass_bake.py, vid_reload.\n");
		}
		else
		{
			ter_set_status(sprintf("%s %g chunks as loose .hms - they shadow world.pk3.%s Repack the pk3 to ship; delete loose .hms to revert.",
				autosave ? "Autosaved" : "Saved", chunks, snapnote), snap == -1 ? 1 : 0);
			print(sprintf("Saved %g terrain chunks (loose .hms shadowing world.pk3 - repack to ship).\n", chunks));
		}
	}
	else if (ter_grass_session > 0 && !ter_edits_unsaved && !ter_grass_unrecorded)
	{
		//grass-only session: strokes are already in their file, so a
		//0-chunk terrain save is a real save. With terrain edits also
		//unsaved, 0 chunks means the save FAILED - dirty must stay.
		editor_terrain_dirty = FALSE;
		ter_grass_session = 0;
		ter_last_edit = 0;
		ter_set_status(strcat("Grass strokes saved to data/data/grass_strokes.txt (no terrain chunks).", snapnote, " Run grass_bake.py, then vid_reload."), 1);
		print("Grass strokes in data/data/grass_strokes.txt - copy to data/grass_strokes.txt to commit, run data/dev/tools/grass/grass_bake.py, vid_reload.\n");
	}
	else
		ter_warn(strcat("Save wrote 0 chunks: nothing saved (no changes, or write failed). *UNSAVED* kept.", snapnote));
};

//Reload-all without the confirm (callers confirm). Exported for the
//Options Backups Reload button; returns TRUE only on a real reload.
float() ter_reload_now =
{
	float result;
	if (!ter_map_ok())
	{
		ter_warn(sprintf("Reload refused: '%s' is not a heightmap (.hmp). Terrain tools only work on world.hmp.", mapname));
		return FALSE;
	}
	if (ter_networked_blocked())
	{
		ter_warn("Reload refused: mod_terrain_networked has no server teredit handler - reload would not happen. *UNSAVED* kept.");
		return FALSE;
	}
	result = (float)terrain_edit(TEREDIT_RELOAD);
	if (result)
	{
		editor_terrain_dirty = FALSE;
		ter_edits_unsaved = FALSE;
		ter_grass_session = 0;
		ter_last_edit = 0;
		ter_stamp_armed = 0;
		ter_set_status("Terrain reloaded from disk; unsaved changes discarded.", 0);
		return TRUE;
	}
	ter_warn("Reload failed: engine reported no reload. Changes may still be live; *UNSAVED* kept.");
	return FALSE;
};

//Called every frame by the shell while the editor is open (any mode):
//dirty + 120s since the last edit + toggle on = autosave. Attempts
//are throttled to one per 120s so a 0-chunk save cannot spin.
void() ter_autosave_tick =
{
	if (!autocvar_tremor_ca_terrain_autosave)
		return;
	if (!editor_terrain_dirty)
		return;
	if (ter_last_edit == 0)
	{
		ter_last_edit = gettime(5);
		return;
	}
	if (gettime(5) - ter_last_edit < 120)
		return;
	if (gettime(5) < ter_autosave_next)
		return;
	ter_autosave_next = gettime(5) + 120;
	if (!ter_map_ok())
		return;	//status already explains; retry after next throttle
	if (ter_networked_blocked())
		return;
	ter_save_now(TRUE);
};

//--- apply current tool ---
//Every refusal path returns before dirty is touched: invalid tool, wrong
//map, networked, sky click, underside hit, missing tex/mesh/tint, and an
//unconfirmed destructive op all leave *UNSAVED* exactly as it was.
void(vector m, float repeated) editor_do =
{
	float result;
	float nodirty;	//op reported no change / local-only: do not invent *UNSAVED*
	float gotany;
	float ki;
	float kpresent;
	ter_clamp_values();
	if (curtool < 0)
		return;
	if (curtool >= ter_count)
		return;
	if (curtool == ter_blank)
		return;
	if (ter_is_entry(curtool))
		return;
	if (curtool == ter_roundpegsquarehole)
		return;

	//--- file ops (no trace needed) ---
	if (curtool == ter_save)
	{
		if (repeated)
			return;
		ter_save_now(FALSE);
		return;
	}
	if (curtool == ter_reload)
	{
		if (repeated)
			return;
		if (!ter_map_ok())
		{
			ter_warn(sprintf("Reload refused: '%s' is not a heightmap (.hmp). Terrain tools only work on world.hmp.", mapname));
			return;
		}
		if (ter_networked_blocked())
		{
			ter_warn("Reload refused: mod_terrain_networked has no server teredit handler - reload would not happen. *UNSAVED* kept.");
			return;
		}
		if (!terrain_confirmed(ter_reload, repeated, '0 0 0'))
			return;
		ter_reload_now();
		return;
	}

	//--- spatial tools ---
	if (!ter_map_ok())
	{
		if (!repeated)
			ter_warn(sprintf("Terrain tools disabled: '%s' is not a heightmap (.hmp). Open world.hmp to sculpt.", mapname));
		return;
	}
	if (ter_networked_blocked())
	{
		//tex-get is a local read and mesh-add only touches the local
		//terrain; everything else would vanish into the missing handler.
		if (curtool != ter_tex_get)
		{
			if (curtool != ter_mesh_add)
			{
				if (!repeated)
					ter_warn("Networked terrain editing is not implemented (no server teredit handler): edit refused, nothing changed.");
				return;
			}
		}
	}
	if (repeated)
	{
		if (!ter_repeatable(curtool))
			return;
	}
	if (!ter_trace())
	{
		if (!repeated)
		{
			if (ter_hitfrac >= 1)
				ter_warn("No terrain under cursor (sky click): nothing edited.");
			else
				ter_warn("Cursor ray starts inside solid: nothing edited.");
		}
		return;
	}
	//Underside/roof guard: a hit whose normal faces down is a cave roof or
	//overhang underside; its XY is not the terrain surface the user sees,
	//so editing there would silently change terrain above. Dig is exempt
	//(digging cave roofs is intended); tex-get is a local read.
	if (ter_hitnormal_z < 0)
	{
		if (curtool != ter_tex_get)
		{
			if (curtool != ter_dig)
			{
				if (!repeated)
					ter_warn("Hit an underside/roof (normal faces down): edit refused so terrain above is not changed blind (Dig is allowed on cave roofs).");
				return;
			}
		}
	}
	//validate payload before confirm/dirty
	if (curtool == ter_tex_paint)
	{
		if (tex[painttex] == "")
		{
			ter_warn(sprintf("No texture in slot %i: pick one in the Texture picker first. Nothing painted.", painttex));
			return;
		}
	}
	if (curtool == ter_tex_paint_single)
	{
		if (tex[painttex] == "")
		{
			ter_warn(sprintf("No texture in slot %i: pick one in the Texture picker first. Nothing painted.", painttex));
			return;
		}
	}
	if (curtool == ter_tex_kill)
	{
		if (tex[painttex] == "")
		{
			ter_warn(sprintf("No texture in slot %i: pick one in the Texture picker first. Section untouched.", painttex));
			return;
		}
	}
	if (curtool == ter_tint)
	{
		if (tint[painttex] == "")
		{
			ter_warn(sprintf("Tint slot %i is empty (only slots 0-2 have tints): set a tint value first. Nothing painted.", painttex));
			return;
		}
	}
	if (curtool == ter_mesh_add)
	{
		if (meshname == "")
		{
			ter_warn("No mesh name set: type one in the Mesh group first. Nothing added.");
			return;
		}
		if (whichpack(meshname) == "")
		{
			ter_warn(sprintf("Mesh '%s' not found: fix the Mesh name first. Nothing added.", meshname));
			return;
		}
		if (!tempent)
		{
			ter_warn("No mesh preview yet: hover the terrain with Mesh add selected, then click.");
			return;
		}
	}
	//4-texture limit: painting a 5th texture into a full section is a
	//silent engine no-op - refuse here instead, with the reason, and
	//leave *UNSAVED* untouched. Tex kill of a texture the section does
	//not hold is likewise a silent no-op: name what it does hold.
	if (curtool == ter_tex_paint)
	{
		ter_section_probe(ter_hitpos, TRUE);
		if (ter_sect_full)
		{
			if (!repeated)
				ter_warn(ter_sect_warn);
			return;
		}
	}
	if (curtool == ter_tex_paint_single)
	{
		ter_section_probe(ter_hitpos, TRUE);
		if (ter_sect_full)
		{
			if (!repeated)
				ter_warn(ter_sect_warn);
			return;
		}
	}
	if (curtool == ter_tex_kill)
	{
		ter_section_probe(ter_hitpos, TRUE);
		kpresent = FALSE;
		for (ki = 0; ki < 4; ki += 1)
		{
			if (strtolower(ter_sect_tex[ki]) == strtolower(tex[painttex]))
				kpresent = TRUE;
		}
		if (!kpresent)
		{
			ter_warn(sprintf("Tex kill: '%s' is not in this section (holds: %s / %s / %s / %s). Select one of those to remove it and free its slot.",
				ter_short_tex(tex[painttex]),
				ter_short_tex(ter_sect_tex[0]), ter_short_tex(ter_sect_tex[1]),
				ter_short_tex(ter_sect_tex[2]), ter_short_tex(ter_sect_tex[3])));
			terrain_confirm_tool = -1;
			return;
		}
	}
	//destructive / whole-section ops need the two-press confirm
	if (ter_is_section(curtool))
	{
		if (!terrain_confirmed(curtool, repeated, ter_hitpos))
			return;
	}
	else if (!repeated)
		terrain_confirm_tool = -1;

	switch (curtool)
	{
	case ter_sethole:	//quantity sign is the engine's punch/fill switch: >0 punches, <=0 fills.
		//Force the sign per tool so a leftover negative quantity (e.g. from
		//height lower) cannot silently turn "holes" into fill or vice versa.
		//No autorepeat: holding the mouse traces through the hole onto far
		//terrain and keeps punching new holes there.
		terrain_edit(TEREDIT_SETHOLE, ter_hitpos, eradius, 1);
		break;
	case ter_fillhole:	//close holes back up; aim from above so the trace xy is the hole centre
		terrain_edit(TEREDIT_SETHOLE, ter_hitpos, eradius, -1);
		break;
	case ter_dig:
		//Dig offset inward along the hit normal so the first click on the
		//surface opens an entrance; later clicks on cave walls/roofs push
		//the cavity into solid rock and can tunnel/expand.
		{
			vector digpos;
			float crater_r;
			crater_r = fabs(eradius);
			digpos = ter_hitpos - ter_hitnormal * (crater_r * 0.5);
			result = (float)terrain_edit(TEREDIT_CAVE_DIG, digpos, crater_r);
			if (result <= 0)
			{
				nodirty = TRUE;
				ter_warn("Dig cave: no terrain cells carved (aim at terrain or cave rock, radius too small?).");
				break;
			}
			if (!repeated)
				ter_set_status(sprintf("Cave carved (radius %g). Hold LMB inside to tunnel; save writes section ver 3.", crater_r), 0);
		}
		break;
	case ter_disp_raise:
	case ter_disp_lower:
		{
			vector pushv;
			float signq;
			signq = (curtool == ter_disp_raise) ? equant : 0 - equant;
			pushv = ter_hitnormal * signq;
			result = (float)terrain_edit(TEREDIT_DISP_SCULPT, ter_hitpos, eradius, 0, pushv, painttex);
			if (result <= 0)
			{
				nodirty = TRUE;
				if (!repeated)
					ter_warn("Displacement sculpt: no layer vertices moved (radius too small or offset limit reached?).");
				break;
			}
			ter_disp_probe(ter_hitpos, TRUE);
			if (!repeated)
			{
				if (ter_disp_warn != "")
					ter_set_status(sprintf("Displacement layer %i sculpted. %s", painttex, ter_disp_warn), 1);
				else
					ter_set_status(sprintf("Displacement layer %i sculpted (slot = layer, r=%g, q=%g). Save writes section ver 4.", painttex, fabs(eradius), equant), 0);
			}
		}
		break;
	case ter_disp_clear:
		result = (float)terrain_edit(TEREDIT_DISP_CLEAR, ter_hitpos, 0, painttex);
		ter_disp_probe(ter_hitpos, TRUE);
		if (result)
			ter_set_status(sprintf("Displacement layer %i cleared from whole section.", painttex), 0);
		else
		{
			nodirty = TRUE;
			ter_warn(sprintf("Disp clear: layer %i is already empty on this section (nothing changed).", painttex));
		}
		break;
	case ter_height_smooth:
		terrain_edit(TEREDIT_HEIGHT_SMOOTH, ter_hitpos, eradius, epercent / 100.0);
		break;
	case ter_height_spread:
		terrain_edit(TEREDIT_HEIGHT_SPREAD, ter_hitpos, eradius, epercent / 100.0);
		break;
	case ter_height_flatten:
		//Flatten to Q: HEIGHT_SET to Quantity (Alt+LMB eyedrops Q into
		//it), then Percent as a smooth soften pass. The suspected
		//debug staircase op is never called. Percent 0 = exact.
		terrain_edit(TEREDIT_HEIGHT_SET, ter_hitpos, eradius, equant);
		if (epercent > 0)
			terrain_edit(TEREDIT_HEIGHT_SMOOTH, ter_hitpos, eradius, epercent / 100.0);
		if (!repeated)
			ter_set_status(sprintf("Flatten to Q=%g, Percent %g soften (0 = exact plateau). Alt+LMB picks a new Q.", equant, epercent), 0);
		break;
	case ter_water_set:
		terrain_edit(TEREDIT_WATER_SET, ter_hitpos, eradius, equant);
		break;
	case ter_height_set:
		terrain_edit(TEREDIT_HEIGHT_SET, ter_hitpos, eradius, equant);
		break;
	case ter_height_raise:
		terrain_edit(TEREDIT_HEIGHT_RAISE, ter_hitpos, eradius, equant);
		break;
	case ter_height_lower:
		terrain_edit(TEREDIT_HEIGHT_LOWER, ter_hitpos, eradius, equant);
		break;
	case ter_tex_get:
		tex[0] = strzone(terrain_edit(TEREDIT_TEX_GET, ter_hitpos, 0, 0));
		tex[1] = strzone(terrain_edit(TEREDIT_TEX_GET, ter_hitpos, 0, 1));
		tex[2] = strzone(terrain_edit(TEREDIT_TEX_GET, ter_hitpos, 0, 2));
		tex[3] = strzone(terrain_edit(TEREDIT_TEX_GET, ter_hitpos, 0, 3));
		gotany = FALSE;
		if (tex[0] != "")
			gotany = TRUE;
		if (tex[1] != "")
			gotany = TRUE;
		if (tex[2] != "")
			gotany = TRUE;
		if (tex[3] != "")
			gotany = TRUE;
		if (!gotany)
			ter_warn("Tex get: section reports no textures (empty section?). Slots 0-3 cleared.");
		else
			ter_set_status(sprintf("Tex get (local): 0:%s 1:%s 2:%s 3:%s", tex[0], tex[1], tex[2], tex[3]), 0);
		print(sprintf("Section textures: 0:%s 1:%s 2:%s 3:%s\n", tex[0], tex[1], tex[2], tex[3]));
		return;	//read-only: never dirty
	case ter_tex_paint:
		terrain_edit(TEREDIT_TEX_BLEND, ter_hitpos, eradius, epercent / 100.0, tex[painttex]);
		ter_sect_time = 0;	//paint may have claimed a free slot
		ter_grass_tex_preview(tex[painttex], epercent / 100.0);
		break;
	case ter_tex_paint_single:
		terrain_edit(TEREDIT_TEX_REPLACE, ter_hitpos, eradius, tex[painttex]);
		ter_sect_time = 0;
		ter_grass_tex_preview(tex[painttex], 1);
		break;
	case ter_grass_add:
		//no terrain_edit: texture untouched, override stroke only.
		//Share: grass2 selected = dry grass, anything else = grass.
		ter_grass_record(ter_hitpos, fabs(eradius), bound(0.05, epercent / 100.0, 1),
			strtolower(ter_short_tex(tex[painttex])) == "grass2" ? 1 : 0);
		break;
	case ter_grass_remove:
		ter_grass_record(ter_hitpos, fabs(eradius), -bound(0.05, epercent / 100.0, 1), 0);
		break;
	case ter_ramp:
	case ter_road:
		//two-click stamp: A click arms only (no dirty), B applies.
		//Gates above (hmp/networked/underside/sky) cover both clicks.
		if (repeated)
			return;
		if (ter_stamp_armed != curtool)
		{
			ter_stamp_a = ter_hitpos;
			ter_stamp_armed = curtool;
			ter_set_status(sprintf("%s A set at %g %g h=%g - click B to apply, Esc cancels. Radius %g%s.",
				curtool == ter_road ? "Road" : "Ramp",
				ter_hitpos_x, ter_hitpos_y, ter_hitpos_z, fabs(eradius),
				curtool == ter_road ?
					sprintf(", tex '%s', %s, flatten %s",
						tex[painttex] == "" ? "dirt" : tex[painttex],
						epercent >= 100 ? "replace" : sprintf("blend %g%%", epercent),
						ter_road_flatten ? "on" : "off") : ""), 0);
			return;	//arming is not an edit
		}
		ter_stamp_armed = 0;
		if (ter_stamp_apply(ter_hitpos) <= 0)
			return;	//nothing applied: dirty untouched
		break;
	case ter_tex_kill:
		terrain_edit(TEREDIT_TEX_KILL, ter_hitpos, eradius, equant, tex[painttex]);
		ter_set_status(sprintf("Tex kill: '%s' removed from whole section, slot freed (its weight moved to first remaining texture). Paint a new texture to claim the slot.", tex[painttex]), 0);
		ter_sect_time = 0;	//force probe refresh: section contents changed
		break;
	case ter_reset:
		result = (float)terrain_edit(TEREDIT_RESET_SECT, ter_hitpos, eradius);
		if (result)
			ter_set_status("Section reset to default (whole section, radius ignored).", 0);
		else
		{
			nodirty = TRUE;
			ter_warn("Reset section: engine reported 0 - verify in game whether the section actually reset.");
		}
		break;
	case ter_reloadsect:
		result = (float)terrain_edit(TEREDIT_RELOAD_SECT, ter_hitpos, eradius);
		if (result)
			ter_set_status("Section reloaded from disk (whole section). Other sections may still be unsaved.", 0);
		else
		{
			nodirty = TRUE;	//keeps an existing *UNSAVED*, never invents one
			ter_warn("Reload section: engine reported no reload (no-op? no saved data for section?). Edits may remain; *UNSAVED* kept.");
		}
		break;
	case ter_mixconcentrate:
		terrain_edit(TEREDIT_TEX_UNIFY, ter_hitpos, eradius, equant);
		break;
	case ter_mixnoise:
		terrain_edit(TEREDIT_TEX_NOISE, ter_hitpos, eradius, equant);
		break;
	case ter_mixblur:
		terrain_edit(TEREDIT_TEX_BLUR, ter_hitpos, eradius, equant);
		break;
	case ter_tint:
		terrain_edit(TEREDIT_TINT, ter_hitpos, eradius, epercent / 100.0, stov(tint[painttex]), 1);
		break;
	case ter_mesh_add:
		terrain_edit(TEREDIT_MESH_ADD, tempent);
		if (ter_networked_blocked())
		{
			nodirty = TRUE;	//cannot save while networked: dirty would be a trap
			ter_set_status("Mesh added LOCALLY only (networked: not replicated, cannot save).", 1);
		}
		else
			ter_set_status(sprintf("Mesh '%s' added. Save to keep it.", meshname), 0);
		break;
	case ter_mesh_kill:
		terrain_edit(TEREDIT_MESH_KILL, ter_hitpos, eradius);
		ter_set_status("Mesh kill: whole-section meshes removed (radius was ignored).", 0);
		break;
	default:
		return;	//invalid tool: no dirty
	}
	if (nodirty)
		return;
	if (curtool != ter_grass_add)
	{
		if (curtool != ter_grass_remove)
		{
			ter_grass_stale = TRUE;	//bake derives grass from terrain
			ter_edits_unsaved = TRUE;
		}
	}
	editor_terrain_dirty = TRUE;
	ter_last_edit = gettime(5);	//autosave idle clock
};

//--- numeric / text entry (ter_radius..ter_tex) ---
//Clicking a field starts entry with the current value shown, but the
//first typed character REPLACES it (no append-to-existing surprise).
//Values preview live (clamped); Enter commits, Escape restores the
//snapshot taken on entry. Clicking another tool commits first.
static string ter_editbuf;
static string ter_editorig;
static float ter_edit_fresh;
static float ter_snap_radius;
static float ter_snap_quant;
static float ter_snap_percent;
static float ter_snap_square;
static float ter_snap_painttex;	//slot the entry began on (tex/tint entries)

void() ter_entry_commit;
void() ter_entry_cancel;
string(float tool) ter_entry_value =
{
	if (tool == ter_radius)
		return itos((int)fabs(eradius));
	if (tool == ter_quant)
		return itos((int)equant);
	if (tool == ter_strength)
		return itos((int)epercent);
	if (tool == ter_mesh)
		return meshname;
	if (tool == ter_tintval)
		return tint[painttex];
	if (tool == ter_tex)
		return tex[painttex];
	return "";
};
void(float tool) ter_entry_begin =
{
	ca_search_focus = -1;
	if (ter_is_entry(curtool))
	{
		if (curtool != tool)
			ter_entry_commit();
	}
	if (!ter_is_entry(curtool))
		lasttool = curtool;
	curtool = tool;
	ter_editbuf = ter_entry_value(tool);
	ter_editorig = ter_editbuf;
	ter_edit_fresh = TRUE;
	ter_snap_radius = eradius;
	ter_snap_quant = equant;
	ter_snap_percent = epercent;
	ter_snap_square = squaretool;
	ter_snap_painttex = painttex;
	if (tool == ter_radius)
		ter_set_status(sprintf("Radius: type to replace (clamped %g-%g), Enter ok, Esc cancel.", TER_RADIUS_MIN, TER_RADIUS_MAX), 0);
	else if (tool == ter_quant)
		ter_set_status(sprintf("Quantity: type to replace (clamped %g..%g), Enter ok, Esc cancel.", TER_QUANT_MIN, TER_QUANT_MAX), 0);
	else if (tool == ter_strength)
		ter_set_status("Percent: type to replace (clamped 0-100), Enter ok, Esc cancel.", 0);
	else
		ter_set_status("Type to replace, Enter ok, Esc cancel.", 0);
};
//live-apply the buffer (clamped). Empty / lone "-" previews nothing.
void() ter_entry_apply =
{
	if (ter_editbuf == "")
		return;
	if (ter_editbuf == "-")
		return;
	if (ter_editbuf == ".")
		return;
	if (curtool == ter_radius)
	{
		eradius = fabs(stof(ter_editbuf));
		if (squaretool)
			eradius = -eradius;
	}
	else if (curtool == ter_quant)
		equant = stof(ter_editbuf);
	else if (curtool == ter_strength)
		epercent = stof(ter_editbuf);
	else if (curtool == ter_mesh)
		meshname = strzone(ter_editbuf);
	else if (curtool == ter_tex)
		tex[ter_snap_painttex] = strzone(ter_editbuf);
	else if (curtool == ter_tintval)
		tint[ter_snap_painttex] = strzone(ter_editbuf);
	ter_clamp_values();
};
void() ter_entry_commit =
{
	if (!ter_is_entry(curtool))
		return;
	if (ter_editbuf == "")
	{
		//empty commit = cancel, never zero a value by accident
		ter_entry_cancel();
		return;
	}
	ter_entry_apply();
	ter_clamp_values();
	ter_set_status(sprintf("Set %s = %s (clamped).", toolname[curtool], ter_entry_value(curtool)), 0);
	curtool = lasttool;
	ter_edit_fresh = FALSE;
};
void() ter_entry_cancel =
{
	if (!ter_is_entry(curtool))
		return;
	eradius = ter_snap_radius;
	equant = ter_snap_quant;
	epercent = ter_snap_percent;
	squaretool = ter_snap_square;
	if (curtool == ter_mesh)
		meshname = strzone(ter_editorig);
	if (curtool == ter_tex)
		tex[ter_snap_painttex] = strzone(ter_editorig);
	if (curtool == ter_tintval)
		tint[ter_snap_painttex] = strzone(ter_editorig);
	ter_clamp_values();
	ter_set_status(sprintf("Edit cancelled: %s restored to %s.", toolname[curtool], ter_editorig), 0);
	curtool = lasttool;
	ter_edit_fresh = FALSE;
};

//select a tool from panel/keyboard. Entry tools start typing; Save/Reload
//run immediately (Reload still needs its confirm second click).
void(float tool) ter_select =
{
	float prev;
	ca_search_focus = -1;
	if (tool < 0)
		return;
	if (tool >= ter_count)
		return;
	if (tool == ter_blank)
		return;
	if (tool == ter_roundpegsquarehole)
	{
		squaretool = !squaretool;
		ter_clamp_values();
		ter_set_status(sprintf("Brush shape: %s.", squaretool ? "square" : "round"), 0);
		return;
	}
	if (ter_is_entry(tool))
	{
		ter_entry_begin(tool);
		return;
	}
	if (ter_is_entry(curtool))
		ter_entry_commit();
	if (tool == ter_save)
	{
		prev = curtool;
		curtool = ter_save;
		editor_do('0 0 0', FALSE);
		curtool = prev;
		return;
	}
	if (tool == ter_reload)
	{
		prev = curtool;
		curtool = ter_reload;
		editor_do('0 0 0', FALSE);
		curtool = prev;
		return;
	}
	if (curtool != tool)
	{
		terrain_confirm_tool = -1;
		if (ter_stamp_armed)
		{
			if (ter_stamp_armed != tool)
				ter_stamp_cancel();
		}
	}
	if (tool == ter_road)
	{
		if (tex[painttex] == "")
			tex[painttex] = strzone("dirt");	//road default texture
	}
	lasttool = curtool;
	curtool = tool;
	if (!ter_map_ok())
		ter_warn(sprintf("'%s' is not a heightmap (.hmp): terrain tools disabled here.", mapname));
	else if (ter_networked_blocked())
	{
		if (tool == ter_tex_get)
			ter_set_status("Tex get is local read-only: works while networked.", 0);
		else if (tool == ter_mesh_add)
			ter_warn("Mesh add while networked is LOCAL ONLY (not replicated, cannot save).");
		else
			ter_warn("Networked: no server teredit handler, edits will be refused. Use a local/listen server to sculpt.");
	}
	else
		ter_set_status(ter_toolhint(tool), 0);
};

//--- keyboard / mouse dispatch from shell ---
float(float keyc, float unic, vector m) editor_terrain_key =
{
	if (ter_is_entry(curtool))
	{
		if (keyc == K_ESCAPE)
		{
			ter_entry_cancel();
			return TRUE;
		}
		if (keyc == K_ENTER)
		{
			ter_entry_commit();
			return TRUE;
		}
		if (keyc == 512)
		{
			//world click while typing: commit, consume the click so it
			//cannot also sculpt (panel clicks never reach here)
			ter_entry_commit();
			return TRUE;
		}
		if (keyc == K_BACKSPACE)
		{
			if (ter_edit_fresh)
				ter_editbuf = "";
			else if (strlen(ter_editbuf) > 0)
				ter_editbuf = substring(ter_editbuf, 0, strlen(ter_editbuf) - 1);
			ter_edit_fresh = FALSE;
			ter_entry_apply();
			return TRUE;
		}
		if (keyc == K_DEL)
		{
			ter_editbuf = "";
			ter_edit_fresh = FALSE;
			return TRUE;
		}
		if (unic >= 32)
		{
			if (ter_edit_fresh)
				ter_editbuf = chr2str(unic);
			else
				ter_editbuf = strcat(ter_editbuf, chr2str(unic));
			ter_edit_fresh = FALSE;
			ter_entry_apply();
			return TRUE;
		}
		return TRUE;	//typing context swallows other keys
	}

	if (ctrldown)
	{
		if (unic == 'z')
		{
			ter_warn("No terrain undo: engine terrain_edit has no height/hole readback API to snapshot a stroke. Section tools confirm instead; Reload section reverts from disk.");
			return TRUE;
		}
		if (unic == 'Z')
		{
			ter_warn("No terrain undo: engine terrain_edit has no height/hole readback API to snapshot a stroke. Section tools confirm instead; Reload section reverts from disk.");
			return TRUE;
		}
		if (unic == 26)
		{
			ter_warn("No terrain undo: engine terrain_edit has no height/hole readback API to snapshot a stroke. Section tools confirm instead; Reload section reverts from disk.");
			return TRUE;
		}
	}
	if (keyc == K_ESCAPE)
	{
		if (ter_stamp_armed)
		{
			ter_stamp_cancel();
			return TRUE;
		}
		if (terrain_confirm_tool >= 0)
		{
			terrain_confirm_tool = -1;
			ter_set_status("Confirm cancelled.", 0);
			return TRUE;
		}
		return FALSE;
	}
	if (keyc == K_ENTER)
	{
		editor_do(m, FALSE);
		return TRUE;
	}
	if (keyc == 512)
	{
		//LMB in the world: shell sets mousedown and the overlay strokes.
		//Panel clicks are swallowed by ca_over_panel before dispatch.
		return FALSE;
	}
	if (unic == 'f')
	{
		ter_toggle_flicker();
		return TRUE;
	}
	if (unic == 'F')
	{
		ter_toggle_flicker();
		return TRUE;
	}
	if (unic == '+')
	{
		eradius = fabs(eradius) + 16;
		if (squaretool)
			eradius = -eradius;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == '=')
	{
		eradius = fabs(eradius) + 16;
		if (squaretool)
			eradius = -eradius;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == '-')
	{
		eradius = fabs(eradius) - 16;
		if (squaretool)
			eradius = -eradius;
		ter_clamp_values();
		return TRUE;
	}
	if (curtool == ter_mesh_add)
	{
		if (tempent)
		{
			if (unic == '[')
			{
				tempent.angles_y -= 12.5;
				return TRUE;
			}
			if (unic == ']')
			{
				tempent.angles_y += 12.5;
				return TRUE;
			}
			if (unic == '{')
			{
				tempent.angles_x -= 12.5;
				return TRUE;
			}
			if (unic == '}')
			{
				tempent.angles_x += 12.5;
				return TRUE;
			}
			if (unic == '(')
			{
				tempent.angles_z -= 12.5;
				return TRUE;
			}
			if (unic == ')')
			{
				tempent.angles_z += 12.5;
				return TRUE;
			}
			if (unic == '@')
			{
				tempent.angles_x = gettime(5) * 360 * 360;
				tempent.angles_y = gettime(5) * 360;
				tempent.angles_z = gettime(5) * 360 * 360 * 360;
				return TRUE;
			}
			if (keyc == K_BACKSPACE)
			{
				tempent.angles_x = 0;
				tempent.angles_y = 0;
				tempent.angles_z = 0;
				return TRUE;
			}
		}
	}
	if (unic == '(')
	{
		epercent -= 10;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == ')')
	{
		epercent += 10;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == '[')
	{
		equant -= 1;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == ']')
	{
		equant += 1;
		ter_clamp_values();
		return TRUE;
	}
	if (unic == '{')
	{
		painttex = (painttex + 7) & 7;
		return TRUE;
	}
	if (unic == '}')
	{
		painttex = (painttex + 1) & 7;
		return TRUE;
	}
	if (unic >= '1')
	{
		if (unic <= '8')
		{
			painttex = unic - '1';
			return TRUE;
		}
	}
	return FALSE;
};

//--- reticle / mesh preview (3D pass) ---
void(vector centre, float r, vector col) ter_reticle_round =
{
	float a;
	vector tx;
	vector p;
	R_BeginPolygon("terrainedit");
	tx = '0.5 0.5 0';
	R_PolygonVertex(centre + '0 0 5', tx, col, 1);
	for (a = 0; a <= 3.14159 * 2; a += 3.14159 * 2 / 16)
	{
		tx_x = sin(a);
		tx_y = cos(a);
		p_x = centre_x + tx_x * r;
		p_y = centre_y + tx_y * r;
		p_z = centre_z + 5;
		tx = (tx * 0.5) + '0.5 0.5 0';
		R_PolygonVertex(p, tx, col, 1);
	}
	R_EndPolygon();
};
void(vector centre, float r, vector col) ter_reticle_square =
{
	float w;
	float i;
	vector a;
	vector b;
	vector tx;
	w = bound(2, r * 0.04, 16);
	//four edge quads: a square outline matching the square brush footprint
	for (i = 0; i < 4; i += 1)
	{
		if (i == 0)
		{
			a = centre + [-r, -r, 5];
			b = centre + [r, -r + w, 5];
		}
		else if (i == 1)
		{
			a = centre + [-r, r - w, 5];
			b = centre + [r, r, 5];
		}
		else if (i == 2)
		{
			a = centre + [-r, -r, 5];
			b = centre + [-r + w, r, 5];
		}
		else
		{
			a = centre + [r - w, -r, 5];
			b = centre + [r, r, 5];
		}
		R_BeginPolygon("terrainedit");
		tx = '0 0 0';
		R_PolygonVertex(a, tx, col, 1);
		tx = '1 0 0';
		R_PolygonVertex([b_x, a_y, a_z], tx, col, 1);
		tx = '1 1 0';
		R_PolygonVertex(b, tx, col, 1);
		tx = '0 1 0';
		R_PolygonVertex([a_x, b_y, b_z], tx, col, 1);
		R_EndPolygon();
	}
};

static string ter_mesh_previewed;
void(float r) ter_mesh_preview =
{
	if (!tempent)
		tempent = spawn();
	//only on change, and only for a model that exists: precaching a
	//half-typed path every frame spams/errors (same rule as ents)
	if (meshname != ter_mesh_previewed)
	{
		ter_mesh_previewed = meshname;
		if (meshname != "")
		{
			if (whichpack(meshname) != "")
			{
				precache_model(meshname);
				setmodel(tempent, meshname);
			}
		}
	}
	setorigin(tempent, ter_hitpos);
	tempent.scale = bound(0.0625, r / 256, 8);
	addentity(tempent);
};
void(vector mousepos) editor_terrain_addentities =
{
	float r;
	vector col;
	//Engine texmask = checkerboard flicker on sections too full to
	//accept the selected texture. OFF by default (tremor_ca_terrain_flicker,
	//F key): the bottom status bar warning replaces it. Explicitly
	//clear the mask when off so toggling off stops it immediately.
	if (autocvar_tremor_ca_terrain_flicker)
	{
		if (curtool == ter_tex_paint)
			terrain_edit(TEREDIT_TEX_SETMASK, tex[painttex]);
		else if (curtool == ter_tex_paint_single)
			terrain_edit(TEREDIT_TEX_SETMASK, tex[painttex]);
		else if (curtool == ter_tex)
			terrain_edit(TEREDIT_TEX_SETMASK, tex[painttex]);
		else
			terrain_edit(TEREDIT_TEX_SETMASK, 0);
	}
	else
		terrain_edit(TEREDIT_TEX_SETMASK, 0);
	if (!ter_map_ok())
		return;
	if (ca_over_panel(mousepos))
		return;
	if (curtool < 0)
		return;
	if (curtool >= ter_count)
		return;
	if (curtool == ter_blank)
		return;
	if (curtool == ter_save)
		return;
	if (curtool == ter_reload)
		return;
	if (ter_is_entry(curtool))
	{
		if (curtool != ter_mesh)
			return;
	}
	if (!ter_trace())
	{
		ter_sect_warn = "";
		ter_disp_warn = "";
		ter_disp_encroach = 0;
		return;	//sky: no reticle, no preview, no edit
	}
	ter_clamp_values();
	ter_disp_probe(ter_hitpos, FALSE);
	//cursor-section full warning for paint tools (cached/throttled)
	if (curtool == ter_tex_paint)
		ter_section_probe(ter_hitpos, FALSE);
	else if (curtool == ter_tex_paint_single)
		ter_section_probe(ter_hitpos, FALSE);
	else if (curtool == ter_tex)
		ter_section_probe(ter_hitpos, FALSE);
	else
		ter_sect_warn = "";
	r = fabs(eradius);
	if (curtool == ter_mesh_add)
		ter_mesh_preview(r);
	else if (curtool == ter_mesh)
		ter_mesh_preview(r);
	if (curtool == ter_mesh_add)
		return;
	if (curtool == ter_mesh)
		return;
	shaderforname("terrainedit",
	"{"
		"{\n"
			"map terrainedit\n"
			"blendfunc add\n"
			"rgbgen vertex\n"
			"alphagen vertex\n"
		"}\n"
	"}");
	if (ter_stamp_armed)
	{
		//line preview A -> cursor: markers every ~128u (cap 32),
		//heights lerped, plus a bigger marker on A itself
		float seg;
		float si;
		vector sp;
		seg = ceil(sqrt((ter_hitpos_x - ter_stamp_a_x) * (ter_hitpos_x - ter_stamp_a_x) +
			(ter_hitpos_y - ter_stamp_a_y) * (ter_hitpos_y - ter_stamp_a_y)) / 128);
		if (seg < 1)
			seg = 1;
		if (seg > 32)
			seg = 32;
		for (si = 0; si <= seg; si += 1)
		{
			sp_x = ter_stamp_a_x + (ter_hitpos_x - ter_stamp_a_x) * si / seg;
			sp_y = ter_stamp_a_y + (ter_hitpos_y - ter_stamp_a_y) * si / seg;
			sp_z = ter_stamp_a_z + (ter_hitpos_z - ter_stamp_a_z) * si / seg;
			ter_reticle_round(sp, max(24, fabs(eradius) * 0.5), '0.25 0.18 0.02');
		}
		ter_reticle_square(ter_stamp_a, max(32, fabs(eradius)), '0.3 0.22 0.02');
	}
	if (curtool == ter_height_flatten)
	{
		if (ter_flat_q_set)
			ter_reticle_square([ter_hitpos_x, ter_hitpos_y, equant],
				fabs(eradius), '0.02 0.2 0.25');	//Q plane at cursor XY
	}
	col_x = (sin(gettime(5)) + 1.5) * 0.1;
	col_y = 0.08;
	col_z = 0.02;
	if (ter_disp_warn != "")
	{
		if (ter_disp_encroach != 0)
		{
			col_x = 0.45;
			col_y = 0.03;
			col_z = 0.02;
		}
		else
		{
			col_x = 0.42;
			col_y = 0.26;
			col_z = 0.02;
		}
	}
	if (ter_is_section(curtool))
	{
		//section tools ignore radius: show a pick cross, not a brush circle
		ter_reticle_square(ter_hitpos, 32, '0.25 0.02 0.02');
		ter_reticle_round(ter_hitpos, 16, '0.25 0.02 0.02');
	}
	else if (squaretool)
		ter_reticle_square(ter_hitpos, r, col);
	else
		ter_reticle_round(ter_hitpos, r, col);
	if (ter_disp_warn != "")
	{
		ter_reticle_round(ter_hitpos, max(48, r + 24),
			ter_disp_encroach != 0 ? '0.45 0.03 0.02' : '0.42 0.26 0.02');
	}
};

//--- Phase 2 panels (ca_ui widgets; ca_panel registers rects so panel
//clicks can never sculpt) ---
static float ter_left_scroll;
static float ter_tex_scroll;
static float ter_radius_ui;
#define TER_TEX_SEARCH_SLOT 4	//ents 0/1, particles 2/3

static float ter_sculpt_tools[] =
{
	ter_height_raise, ter_height_lower, ter_height_set, ter_height_smooth,
	ter_height_spread, ter_height_flatten, ter_water_set, ter_sethole,
	ter_fillhole, ter_dig
};
static float ter_paint_tools[] =
{
	ter_tex_paint, ter_tex_paint_single, ter_grass_add, ter_grass_remove,
	ter_tex_get, ter_tex_kill,
	ter_mixconcentrate, ter_mixnoise, ter_mixblur, ter_tint
};
static float ter_mesh_tools[] = { ter_mesh_add, ter_mesh_kill };
static float ter_section_tools[] = { ter_reloadsect, ter_reset };
static float ter_stamp_tools[] = { ter_ramp, ter_road };
static float ter_disp_tools[] = { ter_disp_raise, ter_disp_lower, ter_disp_clear };

//scroll-viewport click guard: a partially scrolled-off widget must not
//consume a click that landed on the pinned footer (or outside the list).
float(vector vpos, vector vsize) ter_click_suppress =
{
	if (!ca_click_pending)
		return FALSE;
	if (ca_in_rect(vpos, vsize, ca_click_pos))
		return FALSE;
	ca_click_pending = FALSE;
	return TRUE;
};
float(vector pos, vector size, string label, float active, float destructive,
	vector vpos, vector vsize) ter_scroll_button =
{
	float suppressed;
	float clicked;
	if (pos_y + size_y < vpos_y)
		return FALSE;
	if (pos_y > vpos_y + vsize_y)
		return FALSE;
	suppressed = ter_click_suppress(vpos, vsize);
	clicked = ca_button(pos, size, label, active, destructive);
	if (suppressed)
		ca_click_pending = TRUE;
	return clicked;
};
float(vector pos, vector size, float tool, vector vpos, vector vsize) ter_tool_button =
{
	float destructive;
	destructive = FALSE;
	if (ter_is_section(tool))
		destructive = TRUE;
	if (ca_hovered(pos, size))
	{
		if (ca_in_rect(vpos, vsize, curmousepos))
			ca_tooltip(ter_toolhint(tool));
	}
	if (ter_scroll_button(pos, size, ter_toollabel[tool], curtool == tool,
		destructive, vpos, vsize))
	{
		ter_select(tool);
		return TRUE;
	}
	return FALSE;
};
//label + click-to-type field row inside the scroll region
void(vector pos, float w, float tool, string label, vector vpos, vector vsize) ter_entry_field =
{
	float s;
	float suppressed;
	float clicked;
	string shown;
	s = ca_scale_f;
	ca_text(pos, ca_btn_h(), label, CA_TEXT_2);
	if (curtool == tool)
		shown = ter_editbuf;
	else
		shown = ter_entry_value(tool);
	suppressed = ter_click_suppress(vpos, vsize);
	clicked = ca_field([pos_x + 72 * s, pos_y, 0],
		[w - 72 * s - 12 * s, ca_btn_h(), 0], shown, curtool == tool,
		strlen(ter_editbuf), "(click, type, Enter)");
	if (suppressed)
		ca_click_pending = TRUE;
	if (clicked)
	{
		if (curtool != tool)
			ter_entry_begin(tool);
	}
};
void(vector pos, float w, string label) ter_group_header =
{
	ca_text(pos, ca_row_h(), label, CA_GOLD);
	drawfill([pos_x, pos_y + ca_row_h() - 2 * ca_scale_f, 0],
		[w - 12 * ca_scale_f, 1, 0], CA_BORDER, 0.7, 0);
};
//tool groups by id (QuakeC has no array parameters here)
float(float group) ter_group_count =
{
	if (group == 0)
		return ter_sculpt_tools.length;
	if (group == 1)
		return ter_paint_tools.length;
	if (group == 2)
		return ter_mesh_tools.length;
	if (group == 4)
		return ter_stamp_tools.length;
	if (group == 5)
		return ter_disp_tools.length;
	return ter_section_tools.length;
};
float(float group, float i) ter_group_tool =
{
	if (group == 0)
		return ter_sculpt_tools[i];
	if (group == 1)
		return ter_paint_tools[i];
	if (group == 2)
		return ter_mesh_tools[i];
	if (group == 4)
		return ter_stamp_tools[i];
	if (group == 5)
		return ter_disp_tools[i];
	return ter_section_tools[i];
};
//two-column tool grid; returns height consumed
float(vector pos, float w, float group, vector vpos, vector vsize) ter_tool_grid =
{
	float s;
	float gap;
	float bw;
	float i;
	float col;
	float y;
	s = ca_scale_f;
	gap = 6 * s;
	bw = (w - 12 * s - gap) * 0.5;
	y = pos_y;
	col = 0;
	for (i = 0; i < ter_group_count(group); i += 1)
	{
		ter_tool_button([pos_x + col * (bw + gap), y, 0],
			[bw, ca_btn_h(), 0], ter_group_tool(group, i), vpos, vsize);
		col += 1;
		if (col >= 2)
		{
			col = 0;
			y += ca_btn_h() + gap;
		}
	}
	if (col != 0)
		y += ca_btn_h() + gap;
	return y - pos_y;
};
float() ter_left_content_h =
{
	float s;
	float gap;
	float bh;
	float rh;
	float h;
	s = ca_scale_f;
	gap = 6 * s;
	bh = ca_btn_h();
	rh = ca_row_h();
	h = 0;
	h += rh + 3 * (bh + gap);			//Values: header + 3 fields
	h += rh + 5 * (bh + gap);			//Sculpt: header + 10 tools
	h += rh + 5 * (bh + gap);			//Paint: header + 10 tools
	h += bh + gap;					//paint slot row
	h += bh + gap;					//tex field
	h += bh + gap;					//tint field
	h += bh + gap;					//texture picker button
	h += rh + (bh + gap) + (bh + gap) + rh;	//Stamps: header + tools + toggle + Q line
	h += rh + 2 * (bh + gap);		//Displacement: header + 3 tools (2 rows)
	h += rh + (bh + gap) + (bh + gap);		//Mesh: header + tools + field
	h += rh + (bh + gap) + 2 * rh;			//Section: header + tools + notes
	h += 8 * s;
	return h;
};

void(vector mousepos) ter_draw_left =
{
	float s;
	float gap;
	float w;
	float h;
	float x;
	float y;
	float innerx;
	float innerw;
	float cy;
	float footer_h;
	float footer_y;
	float fy;
	float yy;
	float i;
	float bw;
	vector spos;
	vector ssize;
	string banner;
	vector bannercol;
	s = ca_scale_f;
	gap = 6 * s;
	w = 264 * s;
	x = 8 * s;
	y = ca_top_h() + 8 * s;
	h = vidsize_y - ca_top_h() - ca_bottom_h() - 16 * s;
	if (h < 260 * s)
		h = 260 * s;
	ca_panel([x, y, 0], [w, h, 0], "Terrain");
	innerx = x + 8 * s;
	innerw = w - 16 * s;
	cy = y + ca_row_h() + 6 * s;
	banner = "";
	bannercol = CA_WARN;
	if (!ter_map_ok())
	{
		banner = sprintf("DISABLED: '%s' is not a heightmap (.hmp)", mapname);
		bannercol = CA_DANGER;
	}
	else if (ter_networked_blocked())
	{
		banner = "NETWORKED: no server teredit handler - edits refused";
		bannercol = CA_DANGER;
	}
	else if (!ter_map_is_world())
		banner = sprintf("Heightmap '%s': edits apply to THIS map, not world.hmp", mapname);
	if (banner != "")
	{
		drawfill([innerx, cy, 0], [innerw, ca_row_h(), 0], CA_BG_DARK, 0.9, 0);
		ca_border([innerx, cy, 0], [innerw, ca_row_h(), 0], bannercol, 0.9);
		ca_text([innerx + 6 * s, cy, 0], ca_row_h(),
			ca_clip(banner, innerw - 12 * s), bannercol);
		if (ca_hovered([innerx, cy, 0], [innerw, ca_row_h(), 0]))
			ca_tooltip(banner);
		cy += ca_row_h() + 6 * s;
	}
	footer_h = 3 * (24 * s) + 24 * s + ca_btn_h() + 2 * ca_row_h() + 6 * gap + 8 * s;
	footer_y = y + h - footer_h;
	spos = [x + 4 * s, cy, 0];
	ssize = [w - 8 * s, footer_y - cy - 4 * s, 0];
	if (ssize_y < 40 * s)
		ssize_y = 40 * s;
	ca_list_begin("terleft", spos, ssize, ter_left_content_h(), ter_left_scroll);
	yy = spos_y - ter_left_scroll;
	ter_group_header([innerx, yy, 0], innerw, "Values (click field, type replaces)");
	yy += ca_row_h();
	ter_entry_field([innerx, yy, 0], innerw, ter_radius, "Radius", spos, ssize);
	yy += ca_btn_h() + gap;
	ter_entry_field([innerx, yy, 0], innerw, ter_quant, "Quantity", spos, ssize);
	yy += ca_btn_h() + gap;
	ter_entry_field([innerx, yy, 0], innerw, ter_strength, "Percent", spos, ssize);
	yy += ca_btn_h() + gap;
	ter_group_header([innerx, yy, 0], innerw, "Sculpt");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 0, spos, ssize);
	ter_group_header([innerx, yy, 0], innerw, "Paint");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 1, spos, ssize);
	//paint texture slot picker 0-7
	bw = (innerw - 12 * s - 7 * 4 * s) / 8;
	for (i = 0; i < 8; i += 1)
	{
		if (ter_scroll_button([innerx + i * (bw + 4 * s), yy, 0],
			[bw, ca_btn_h(), 0], sprintf("%i", (int)i), painttex == i,
			FALSE, spos, ssize))
		{
			if (ter_is_entry(curtool))
				ter_entry_commit();	//entry belongs to the old slot
			painttex = i;
			ter_set_status(sprintf("Paint slot %i: tex '%s', tint '%s'.", (int)i, tex[painttex], tint[painttex]), 0);
		}
	}
	yy += ca_btn_h() + gap;
	ter_entry_field([innerx, yy, 0], innerw, ter_tex, "Texture", spos, ssize);
	yy += ca_btn_h() + gap;
	ter_entry_field([innerx, yy, 0], innerw, ter_tintval, "Tint", spos, ssize);
	yy += ca_btn_h() + gap;
	if (ter_scroll_button([innerx, yy, 0], [innerw - 12 * s, ca_btn_h(), 0],
		"Texture picker (right panel)", curtool == ter_tex, FALSE, spos, ssize))
		ter_select(ter_tex);
	yy += ca_btn_h() + gap;
	ter_group_header([innerx, yy, 0], innerw, "Stamps (two-click, Esc cancels)");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 4, spos, ssize);
	if (ter_scroll_button([innerx, yy, 0], [innerw - 12 * s, ca_btn_h(), 0],
		ter_road_flatten ? "Road flattens: ON" : "Road flattens: OFF",
		ter_road_flatten, FALSE, spos, ssize))
	{
		ter_road_flatten = !ter_road_flatten;
		ter_set_status(sprintf("Road flattens %s: %s", ter_road_flatten ? "ON" : "OFF",
			ter_road_flatten ? "road also ramps heights A.z to B.z before painting." :
			"road paints only, heights untouched."), 0);
	}
	if (ca_hovered([innerx, yy, 0], [innerw - 12 * s, ca_btn_h(), 0]))
	{
		if (ca_in_rect(spos, ssize, curmousepos))
			ca_tooltip("Road flattens: also ramp heights A.z to B.z (HEIGHT_SET) before painting the road texture.");
	}
	yy += ca_btn_h() + gap;
	ca_text([innerx, yy, 0], ca_row_h(), ca_clip(
		ter_flat_q_set ?
			(equant == ter_flat_q ?
				sprintf("Q = %g (Alt+LMB picks, Flatten to Q stamps it)", ter_flat_q) :
				sprintf("Q picked %g, Quantity %g (flatten uses Quantity)", ter_flat_q, equant)) :
			"Alt+LMB eyedrops height Q for Flatten to Q", innerw - 12 * s), CA_TEXT_2);
	yy += ca_row_h();
	ter_group_header([innerx, yy, 0], innerw, "Displacement (layer = paint slot 0-7)");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 5, spos, ssize);
	ter_group_header([innerx, yy, 0], innerw, "Mesh");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 2, spos, ssize);
	ter_entry_field([innerx, yy, 0], innerw, ter_mesh, "Mesh", spos, ssize);
	yy += ca_btn_h() + gap;
	ter_group_header([innerx, yy, 0], innerw, "Section (whole section, radius ignored)");
	yy += ca_row_h();
	yy += ter_tool_grid([innerx, yy, 0], innerw, 3, spos, ssize);
	ca_text([innerx, yy, 0], ca_row_h(),
		ca_clip("Section tools confirm on 2nd terrain click.", innerw - 12 * s), CA_TEXT_2);
	yy += ca_row_h();
	ca_text([innerx, yy, 0], ca_row_h(),
		ca_clip("No undo: no height readback API (Ctrl+Z explains).", innerw - 12 * s), CA_TEXT_2);
	yy += ca_row_h();
	ca_list_end(spos, ssize, ter_left_content_h(), ter_left_scroll);

	//--- pinned footer: sliders, shape, save/reload, status, brush ---
	fy = footer_y + 4 * s;
	drawfill([x + 1, footer_y, 0], [w - 2, 1, 0], CA_BORDER, 0.8, 0);
	ter_radius_ui = fabs(eradius);
	ca_slider("terradius", [innerx, fy, 0], [innerw, 24 * s, 0], "Radius",
		ter_radius_ui, TER_RADIUS_MIN, TER_RADIUS_MAX, 0);
	eradius = ter_radius_ui;
	if (squaretool)
		eradius = -eradius;
	fy += 24 * s;
	ca_slider("terquant", [innerx, fy, 0], [innerw, 24 * s, 0], "Quantity",
		equant, TER_QUANT_MIN, TER_QUANT_MAX, 0);
	fy += 24 * s;
	ca_slider("terpercent", [innerx, fy, 0], [innerw, 24 * s, 0], "Percent",
		epercent, 0, 100, 0);
	fy += 24 * s;
	ter_clamp_values();
	bw = (innerw - gap) * 0.5;
	if (ca_toggle([innerx, fy, 0], [bw, 24 * s, 0], "Square", squaretool))
		ter_select(ter_roundpegsquarehole);
	if (ca_hovered([innerx, fy, 0], [bw, 24 * s, 0]))
		ca_tooltip("Square brush footprint instead of round.");
	if (ca_toggle([innerx + bw + gap, fy, 0], [bw, 24 * s, 0], "Flicker full",
		autocvar_tremor_ca_terrain_flicker))
		ter_toggle_flicker();
	if (ca_hovered([innerx + bw + gap, fy, 0], [bw, 24 * s, 0]))
		ca_tooltip("Checkerboard-flicker sections too full (4 textures) to accept the selected paint texture. Off: status bar warns instead. F toggles; tremor_ca_terrain_flicker persists.");
	fy += 24 * s + gap;
	bw = (innerw - gap) * 0.5;
	if (ca_button([innerx, fy, 0], [bw, ca_btn_h(), 0], "Save terrain", FALSE, FALSE))
		ter_select(ter_save);
	if (ca_hovered([innerx, fy, 0], [bw, ca_btn_h(), 0]))
		ca_tooltip(ter_toolhint(ter_save));
	if (ca_button([innerx + bw + gap, fy, 0], [bw, ca_btn_h(), 0],
		(terrain_confirm_tool == ter_reload) ? "Confirm reload?" : "Reload all",
		FALSE, TRUE))
		ter_select(ter_reload);
	if (ca_hovered([innerx + bw + gap, fy, 0], [bw, ca_btn_h(), 0]))
		ca_tooltip(ter_toolhint(ter_reload));
	fy += ca_btn_h() + gap;
	//status: recent message, else current tool hint
	if (ter_status != "")
	{
		if (gettime(5) - ter_status_time < 8)
		{
			if (ter_status_kind == 2)
				ca_text([innerx, fy, 0], ca_row_h(), ca_clip(ter_status, innerw), CA_DANGER);
			else if (ter_status_kind == 1)
				ca_text([innerx, fy, 0], ca_row_h(), ca_clip(ter_status, innerw), CA_WARN);
			else
				ca_text([innerx, fy, 0], ca_row_h(), ca_clip(ter_status, innerw), CA_OK);
			if (ca_hovered([innerx, fy, 0], [innerw, ca_row_h(), 0]))
				ca_tooltip(ter_status);
		}
		else
			ca_text([innerx, fy, 0], ca_row_h(),
				ca_clip(ter_toolhint(curtool), innerw), CA_TEXT_2);
	}
	else
		ca_text([innerx, fy, 0], ca_row_h(),
			ca_clip(ter_toolhint(curtool), innerw), CA_TEXT_2);
	fy += ca_row_h();
	ca_text([innerx, fy, 0], ca_row_h(), ca_clip(strcat(
		sprintf("%s  r=%g %s  q=%g  %g%%",
			toolname[curtool], fabs(eradius),
			squaretool ? "square" : "round", equant, epercent),
		sprintf("  tex%i:%s%s", painttex, tex[painttex],
			editor_terrain_dirty ? "  *UNSAVED*" : "")), innerw),
		editor_terrain_dirty ? CA_WARN : CA_TEXT_1);
};

//--- right texture panel: search + grid + selected preview ---
#define TER_TEX_MAX 768
static float ter_tex_idx[TER_TEX_MAX];
static float ter_tex_count;	//stored (<= TER_TEX_MAX)
static float ter_tex_total;	//all matches
static string ter_tex_search_seen;
static float ter_tex_built;

string(string fname) ter_tex_strip =
{
	string ext;
	if (substring(fname, 0, 9) == "textures/")
		fname = substring(fname, 9, -1);
	ext = substring(fname, -4, 4);
	if (ext == ".png")
		fname = substring(fname, 0, -5);
	else if (ext == ".tga")
		fname = substring(fname, 0, -5);
	else if (ext == ".jpg")
		fname = substring(fname, 0, -5);
	return fname;
};
void() ter_tex_rebuild =
{
	float i;
	float n;
	string fname;
	string name;
	string filter;
	if (texturesearch < 0)
		texturesearch = search_begin("textures/*", FALSE, TRUE);
	filter = strtolower(ca_search_text[TER_TEX_SEARCH_SLOT]);
	ter_tex_count = 0;
	ter_tex_total = 0;
	n = search_getsize(texturesearch);
	for (i = 0; i < n; i += 1)
	{
		fname = search_getfilename(texturesearch, i);
		if (fname == "")
			continue;
		if (substring(fname, -1, 1) == "/")
			continue;
		name = ter_tex_strip(fname);
		if (filter != "")
		{
			if (strstrofs(strtolower(name), filter, 0) < 0)
				continue;
		}
		ter_tex_total += 1;
		if (ter_tex_count < TER_TEX_MAX)
		{
			ter_tex_idx[ter_tex_count] = i;
			ter_tex_count += 1;
		}
	}
	ter_tex_search_seen = ca_search_text[TER_TEX_SEARCH_SLOT];
	ter_tex_built = TRUE;
	ter_tex_scroll = 0;
};

void(vector mousepos) ter_draw_right =
{
	float s;
	float gap;
	float w;
	float h;
	float x;
	float y;
	float innerx;
	float innerw;
	float cy;
	float cellw;
	float cellh;
	float cols;
	float rows;
	float content_h;
	float i;
	float col;
	float row;
	vector spos;
	vector ssize;
	vector cellpos;
	string fname;
	string name;
	float suppressed;
	s = ca_scale_f;
	gap = 6 * s;
	w = 272 * s;
	x = vidsize_x - w - 8 * s;
	y = ca_top_h() + 8 * s;
	h = vidsize_y - ca_top_h() - ca_bottom_h() - 16 * s;
	if (h < 260 * s)
		h = 260 * s;
	ca_panel([x, y, 0], [w, h, 0], "Textures");
	innerx = x + 8 * s;
	innerw = w - 16 * s;
	cy = y + ca_row_h() + 6 * s;
	ca_search_field(TER_TEX_SEARCH_SLOT, [innerx, cy, 0],
		[innerw, ca_btn_h(), 0], "Search textures...");
	cy += ca_btn_h() + gap;
	//selected preview
	drawfill([innerx, cy, 0], [96 * s, 96 * s, 0], CA_BG_DARK, 0.95, 0);
	ca_border([innerx, cy, 0], [96 * s, 96 * s, 0], CA_GOLD, 0.9);
	if (tex[painttex] != "")
	{
		if (whichpack(strcat("textures/", tex[painttex], ".tga")) != "")
			drawpic([innerx, cy, 0], tex[painttex], [96 * s, 96 * s, 0], '1 1 1', 1);
		else if (whichpack(strcat("textures/", tex[painttex], ".png")) != "")
			drawpic([innerx, cy, 0], tex[painttex], [96 * s, 96 * s, 0], '1 1 1', 1);
		else if (whichpack(strcat("textures/", tex[painttex], ".jpg")) != "")
			drawpic([innerx, cy, 0], tex[painttex], [96 * s, 96 * s, 0], '1 1 1', 1);
		else
			ca_text([innerx + 6 * s, cy + 40 * s, 0], ca_row_h(), "(no image)", CA_TEXT_2);
	}
	else
		ca_text([innerx + 6 * s, cy + 40 * s, 0], ca_row_h(), "(none)", CA_TEXT_2);
	ca_text([innerx + 104 * s, cy, 0], ca_row_h(),
		sprintf("Selected slot %i", painttex), CA_GOLD);
	ca_text([innerx + 104 * s, cy + ca_row_h(), 0], ca_row_h(),
		ca_clip(tex[painttex] == "" ? "(empty)" : tex[painttex], innerw - 104 * s), CA_TEXT_1);
	if (curtool == ter_tex_get)
	{
		ca_text([innerx + 104 * s, cy + 2 * ca_row_h(), 0], ca_row_h(),
			ca_clip(sprintf("0:%s", tex[0]), innerw - 104 * s), CA_TEXT_2);
		ca_text([innerx + 104 * s, cy + 3 * ca_row_h(), 0], ca_row_h(),
			ca_clip(sprintf("1:%s", tex[1]), innerw - 104 * s), CA_TEXT_2);
		ca_text([innerx + 104 * s, cy + 4 * ca_row_h(), 0], ca_row_h(),
			ca_clip(sprintf("2:%s", tex[2]), innerw - 104 * s), CA_TEXT_2);
	}
	else
	{
		ca_text([innerx + 104 * s, cy + 2 * ca_row_h(), 0], ca_row_h(),
			ca_clip(sprintf("tint: %s", tint[painttex]), innerw - 104 * s), CA_TEXT_2);
		ca_text([innerx + 104 * s, cy + 3 * ca_row_h(), 0], ca_row_h(),
			"Click grid to select", CA_TEXT_2);
	}
	cy += 96 * s + gap;
	if (!ter_tex_built)
		ter_tex_rebuild();
	else if (ca_search_text[TER_TEX_SEARCH_SLOT] != ter_tex_search_seen)
		ter_tex_rebuild();
	cols = 3;
	cellw = (innerw - 12 * s - (cols - 1) * gap) / cols;
	cellh = cellw + 18 * s;
	rows = ceil(ter_tex_count / cols);
	content_h = rows * (cellh + gap);
	spos = [x + 4 * s, cy, 0];
	ssize = [w - 8 * s, y + h - cy - ca_row_h() - 10 * s, 0];
	if (ssize_y < 40 * s)
		ssize_y = 40 * s;
	ca_list_begin("tertex", spos, ssize, content_h, ter_tex_scroll);
	for (i = 0; i < ter_tex_count; i += 1)
	{
		col = i - floor(i / cols) * cols;
		row = floor(i / cols);
		cellpos = [innerx + col * (cellw + gap),
			spos_y - ter_tex_scroll + row * (cellh + gap), 0];
		if (cellpos_y + cellh < spos_y)
			continue;
		if (cellpos_y > spos_y + ssize_y)
			continue;
		fname = search_getfilename(texturesearch, ter_tex_idx[i]);
		name = ter_tex_strip(fname);
		drawpic(cellpos, fname, [cellw, cellw, 0], '1 1 1', 1, 0);
		ca_text([cellpos_x, cellpos_y + cellw, 0], 18 * s,
			ca_clip(name, cellw), (name == tex[painttex]) ? CA_GOLD : CA_TEXT_1);
		if (name == tex[painttex])
			ca_border(cellpos, [cellw, cellw, 0], CA_GOLD, 1);
		else if (ca_hovered(cellpos, [cellw, cellh, 0]))
		{
			if (ca_in_rect(spos, ssize, curmousepos))
			{
				ca_border(cellpos, [cellw, cellw, 0], CA_HIGHLIGHT, 1);
				ca_tooltip(name);
			}
		}
		//exact cell rect hit-test (the old picker highlighted the NEXT
		//cell: it incremented x before testing the mouse)
		suppressed = ter_click_suppress(spos, ssize);
		if (ca_consume_click(cellpos, [cellw, cellh, 0]))
		{
			//commit FIRST: entry-apply would otherwise overwrite the
			//clicked texture with the stale typed buffer
			if (ter_is_entry(curtool))
				ter_entry_commit();
			tex[painttex] = strzone(name);
			ter_set_status(sprintf("Texture slot %i = '%s'.", painttex, name), 0);
			if (curtool == ter_tex)
				ter_select(ter_tex_paint);
		}
		if (suppressed)
			ca_click_pending = TRUE;
	}
	ca_list_end(spos, ssize, content_h, ter_tex_scroll);
	if (ter_tex_total > ter_tex_count)
		ca_text([innerx, y + h - ca_row_h() - 4 * s, 0], ca_row_h(),
			sprintf("Showing %i of %i - refine search", (int)ter_tex_count, (int)ter_tex_total), CA_WARN);
	else
		ca_text([innerx, y + h - ca_row_h() - 4 * s, 0], ca_row_h(),
			sprintf("%i textures", (int)ter_tex_total), CA_TEXT_2);
};

//--- overlay: stroke dispatch + panels ---
//Autorepeat is time-based (20 ticks/sec, catch-up capped) so stroke
//strength does not depend on frame rate. A stroke that starts on a panel
//stays blocked until LMB is released, even if dragged off the panel.
void(vector mousepos) editor_terrain_overlay =
{
	float ctime;
	float ticks;
	terrain_edit(TEREDIT_TEX_SETMASK, 0);
	ctime = gettime(5);
	if (terrain_confirm_tool >= 0)
	{
		if (ctime - terrain_confirm_time >= 3)
			terrain_confirm_tool = -1;
	}
	if (mousedown != 1)
	{
		mautorepeattime = 0;
		ter_mouse_was_down = FALSE;
		ter_stroke_blocked = FALSE;
	}
	else if (!ter_mouse_was_down)
	{
		ter_mouse_was_down = TRUE;
		if (ca_over_panel(mousepos))
			ter_stroke_blocked = TRUE;
		else if (altdown)
		{
			//Alt+LMB eyedropper: pick Q, never sculpt on this press
			ter_eyedropper();
			ter_stroke_blocked = TRUE;
		}
		else
		{
			editor_do(mousepos, FALSE);
			mautorepeattime = ctime + 0.35;
		}
	}
	else if (!ter_stroke_blocked)
	{
		if (ca_over_panel(mousepos))
		{
			//dragged onto a panel mid-stroke: pause, do not sculpt under it
			mautorepeattime = ctime + 0.05;
		}
		else if (ter_repeatable(curtool))
		{
			ticks = 0;
			while (mautorepeattime <= ctime)
			{
				if (ticks >= 4)
				{
					mautorepeattime = ctime + 0.05;
					break;
				}
				editor_do(mousepos, TRUE);
				mautorepeattime += 0.05;
				ticks += 1;
			}
		}
	}
	if (!ca_panels_visible)
		return;	//Tab: sculpting above still runs, panels hidden
	ter_draw_left(mousepos);
	if (ter_is_paint(curtool))
		ter_draw_right(mousepos);
};
