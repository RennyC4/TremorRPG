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
// - Flatten (TEREDIT_HEIGHT_FLATTEN) is suspected to be a debug staircase
//   op in the engine: first use per session needs a confirm + warning.
// - Each 1024u section holds only 4 textures (engine limit). Painting a
//   5th is silently refused by the engine, and TEREDIT_TEX_SETMASK makes
//   full sections checkerboard-flicker as a warning. That flicker is OFF
//   by default (ca_terrain_flicker / F key / footer toggle); instead the
//   bottom status bar names the section's 4 textures when the cursor
//   section is full and the selected texture is not one of them.

enum
{
	ter_reload,		//reload the entire thing
	ter_save,			//save the entire heightmap
	ter_sethole,		//punch a hole in the terrain
	ter_fillhole,		//fill holes back in (SETHOLE with negative quantity)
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
	ter_reset,			//WHOLE SECTION: destroy the section, resetting it to default.
	ter_reloadsect,		//WHOLE SECTION: reload a section, reverting changes.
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
var float autocvar_ca_terrain_flicker = 0;	//1 = engine checkerboard flicker on full sections (default off)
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
	if (strstrofs(strtolower(mapname), "world.hmp", 0) >= 0)
		return TRUE;
	return FALSE;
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
	return FALSE;
};

static string toolname[ter_count] =
{
	"reload", "save", "holes", "fill holes", "height set", "height smooth",
	"height spread", "height flatten", "height raise", "height lower",
	"tex kill (section)", "tex get", "tex paint blend", "tex paint single",
	"tex concentrate", "tex noise", "tex blur", "water set", "mesh add",
	"mesh kill (section)", "tex tint", "revert section to default",
	"reload single section", "", "rad", "quant", "str", "mesh", "tint",
	"tex", "shape"
};
static string ter_toollabel[ter_count] =
{
	"Reload all", "Save", "Punch holes", "Fill holes", "Height set",
	"Smooth", "Spread", "Flatten (!)", "Raise", "Lower",
	"Tex kill sect", "Tex get", "Paint blend", "Paint single",
	"Concentrate", "Tex noise", "Tex blur", "Water set", "Mesh add",
	"Mesh kill sect", "Tint", "Reset section", "Reload section", "",
	"Radius", "Quantity", "Percent", "Mesh name", "Tint value",
	"Texture", "Shape"
};
string(float tool) ter_toolhint =
{
	if (tool == ter_sethole)
		return "Punch holes: click punches 128u cells. v1 save snaps holes to 256u - set mod_terrain_savever 2. No autorepeat.";
	if (tool == ter_fillhole)
		return "Fill holes: click over a hole (from above works best). Radius must cover the hole. No autorepeat.";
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
		return "Flatten: SUSPECTED engine debug staircase op - test on scrap terrain first. Percent per tick, no undo.";
	if (tool == ter_tex_paint)
		return "Paint blend: mixes selected texture at Percent per tick. Sections hold 4 textures max; full sections refuse a 5th (status bar names them, F toggles flicker).";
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
	if (tool == ter_mesh_add)
		return "Mesh add: places mesh preview (radius = scale). [ ] { } ( ) rotate. Local-only when networked.";
	if (tool == ter_mesh_kill)
		return "Mesh kill: WHOLE SECTION meshes removed. Radius ignored. Click terrain twice to confirm.";
	if (tool == ter_reset)
		return "Reset section: WHOLE SECTION back to default. Radius ignored. Click terrain twice to confirm.";
	if (tool == ter_reloadsect)
		return "Reload section: WHOLE SECTION reloaded from disk, discarding its edits. Radius ignored. Click twice to confirm.";
	if (tool == ter_reload)
		return "Reload all: discards ALL unsaved terrain changes. Click twice to confirm.";
	if (tool == ter_save)
		return "Save: writes loose .hms chunks shadowing world.pk3 - repack pk3 to ship.";
	if (tool == ter_tex)
		return "Texture picker: click a texture in the right panel to paint with it.";
	return "Select a tool, hold LMB on terrain to sculpt. +/- radius, [ ] quantity, ( ) percent.";
};

//--- two-press confirm for destructive ops ---
//Autorepeat (repeated) never counts as the second press, so holding the
//mouse down cannot confirm by accident.
static var float terrain_confirm_tool = -1;
static float terrain_confirm_time;
static float ter_flatten_warned;	//flatten confirm is once per session
static float(float tool, float repeated) terrain_confirmed =
{
	if (repeated)
		return FALSE;
	if (terrain_confirm_tool == tool)
	{
		if (gettime(5) - terrain_confirm_time < 3)
		{
			terrain_confirm_tool = -1;
			return TRUE;
		}
	}
	terrain_confirm_tool = tool;
	terrain_confirm_time = gettime(5);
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
	else if (tool == ter_height_flatten)
		ter_warn("Flatten is a suspected engine debug staircase op. Click again within 3s to use it anyway (no undo).");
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
		autocvar_ca_terrain_flicker ? "on" : "off");
};
//bottom status bar (shell): full-section warning beats the mode hint
string() ter_bottom_status =
{
	if (curtool == ter_tex_paint)
		return ter_sect_warn;
	if (curtool == ter_tex_paint_single)
		return ter_sect_warn;
	if (curtool == ter_tex)
		return ter_sect_warn;
	return "";
};
float() ter_bottom_status_kind =
{
	return 2;	//warning colour in the shell bottom bar
};
void() ter_toggle_flicker =
{
	if (autocvar_ca_terrain_flicker)
	{
		cvar_set("ca_terrain_flicker", "0");
		terrain_edit(TEREDIT_TEX_SETMASK, 0);
		ter_set_status("Full-section flicker OFF: status bar warns instead (F toggles).", 0);
	}
	else
	{
		cvar_set("ca_terrain_flicker", "1");
		ter_set_status("Full-section flicker ON: sections that cannot accept the selected texture checkerboard (F toggles).", 1);
	}
	ter_sect_sel = "";	//rebuild warning text with the new flicker state
};

//--- apply current tool ---
//Every refusal path returns before dirty is touched: invalid tool, wrong
//map, networked, sky click, underside hit, missing tex/mesh/tint, and an
//unconfirmed destructive op all leave *UNSAVED* exactly as it was.
void(vector m, float repeated) editor_do =
{
	float chunks;
	float result;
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
		//v1 section format stores holes at 4x4 per section, so saving snaps
		//the in-memory 8x8 hole mask out to 256u cells: holes visibly grow.
		//mod_terrain_savever 2 stores the full 8x8 mask and preserves them.
		if (cvar("mod_terrain_savever") != 2)
			print("Warning: saving terrain as v1; holes will snap/grow to 256u cells. Set mod_terrain_savever 2 before saving to preserve hole shape.\n");
		chunks = (float)terrain_edit(TEREDIT_SAVE);
		if (chunks > 0)
		{
			editor_terrain_dirty = FALSE;
			ter_set_status(sprintf("Saved %g chunks as loose .hms - they shadow world.pk3. Repack the pk3 to ship; delete loose .hms to revert.", chunks), 0);
			print(sprintf("Saved %g terrain chunks (loose .hms shadowing world.pk3 - repack to ship).\n", chunks));
		}
		else
		{
			ter_warn("Save wrote 0 chunks: nothing saved (no changes, or write failed). *UNSAVED* kept.");
		}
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
		if (!terrain_confirmed(ter_reload, repeated))
			return;
		result = (float)terrain_edit(TEREDIT_RELOAD);
		if (result)
		{
			editor_terrain_dirty = FALSE;
			ter_set_status("Terrain reloaded from disk; unsaved changes discarded.", 0);
		}
		else
			ter_warn("Reload failed: engine reported no reload. Changes may still be live; *UNSAVED* kept.");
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
	//so editing there would silently change terrain above. Tex-get is a
	//read, so it is allowed anywhere.
	if (ter_hitnormal_z < 0)
	{
		if (curtool != ter_tex_get)
		{
			if (!repeated)
				ter_warn("Hit an underside/roof (normal faces down): edit refused so terrain above is not changed blind.");
			return;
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
		if (!terrain_confirmed(curtool, repeated))
			return;
	}
	else if (curtool == ter_height_flatten)
	{
		if (!ter_flatten_warned)
		{
			if (!terrain_confirmed(curtool, repeated))
				return;
			ter_flatten_warned = TRUE;
		}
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
	case ter_height_smooth:
		terrain_edit(TEREDIT_HEIGHT_SMOOTH, ter_hitpos, eradius, epercent / 100.0);
		break;
	case ter_height_spread:
		terrain_edit(TEREDIT_HEIGHT_SPREAD, ter_hitpos, eradius, epercent / 100.0);
		break;
	case ter_height_flatten:
		terrain_edit(TEREDIT_HEIGHT_FLATTEN, ter_hitpos, eradius, epercent / 100.0);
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
		break;
	case ter_tex_paint_single:
		terrain_edit(TEREDIT_TEX_REPLACE, ter_hitpos, eradius, tex[painttex]);
		ter_sect_time = 0;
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
			ter_warn("Reset section: engine reported 0 - verify in game whether the section actually reset.");
		break;
	case ter_reloadsect:
		result = (float)terrain_edit(TEREDIT_RELOAD_SECT, ter_hitpos, eradius);
		if (result)
			ter_set_status("Section reloaded from disk (whole section). Other sections may still be unsaved.", 0);
		else
			ter_warn("Reload section: engine reported no reload (no-op? no saved data for section?). Edits may remain; *UNSAVED* kept.");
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
			ter_set_status("Mesh added LOCALLY only (networked: not replicated, cannot save).", 1);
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
	editor_terrain_dirty = TRUE;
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
		tex[painttex] = strzone(ter_editbuf);
	else if (curtool == ter_tintval)
		tint[painttex] = strzone(ter_editbuf);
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
		tex[painttex] = strzone(ter_editorig);
	if (curtool == ter_tintval)
		tint[painttex] = strzone(ter_editorig);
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
		terrain_confirm_tool = -1;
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

void(float r) ter_mesh_preview =
{
	if (!tempent)
		tempent = spawn();
	if (meshname != "")
	{
		precache_model(meshname); /*just to silence it*/
		setmodel(tempent, meshname);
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
	//accept the selected texture. OFF by default (ca_terrain_flicker,
	//F key): the bottom status bar warning replaces it. Explicitly
	//clear the mask when off so toggling off stops it immediately.
	if (autocvar_ca_terrain_flicker)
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
		return;	//sky: no reticle, no preview, no edit
	}
	ter_clamp_values();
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
	col_x = (sin(gettime(5)) + 1.5) * 0.1;
	col_y = 0.08;
	col_z = 0.02;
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
	ter_fillhole
};
static float ter_paint_tools[] =
{
	ter_tex_paint, ter_tex_paint_single, ter_tex_get, ter_tex_kill,
	ter_mixconcentrate, ter_mixnoise, ter_mixblur, ter_tint
};
static float ter_mesh_tools[] = { ter_mesh_add, ter_mesh_kill };
static float ter_section_tools[] = { ter_reloadsect, ter_reset };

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
	h += rh + 5 * (bh + gap);			//Sculpt: header + 9 tools
	h += rh + 4 * (bh + gap);			//Paint: header + 8 tools
	h += bh + gap;					//paint slot row
	h += bh + gap;					//tex field
	h += bh + gap;					//tint field
	h += bh + gap;					//texture picker button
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
		autocvar_ca_terrain_flicker))
		ter_toggle_flicker();
	if (ca_hovered([innerx + bw + gap, fy, 0], [bw, 24 * s, 0]))
		ca_tooltip("Checkerboard-flicker sections too full (4 textures) to accept the selected paint texture. Off: status bar warns instead. F toggles; ca_terrain_flicker persists.");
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
			tex[painttex] = strzone(name);
			ter_set_status(sprintf("Texture slot %i = '%s'.", painttex, name), 0);
			if (curtool == ter_tex)
				ter_select(ter_tex_paint);
			else if (ter_is_entry(curtool))
				ter_entry_commit();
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
