/*FTE has some special light editing builtins, I don't ever expect them to be standard or anything, but they're handy for this*/
/*Phase 3: ca_ui inspector (sliders/toggles/fields/buttons, registered panel).
Field text edits commit on Enter only; Esc reverts (no live writefield per
keystroke). Sliders/toggles apply live while dragged/clicked. Save goes
through the engine (r_editlights_save -> maps/<map>.rtlights); dirty is
cleared only when the .rtlights mtime is seen to change, never on click.*/

/*you probably want to change this if you're running hexen2*/
var string autocvar_tremor_editor_lightmodel = "progs/s_light.spr";

var float autocvar_r_editlights_import_ambient = 0;
var float autocvar_r_editlights_import_diffuse = 1;
var float autocvar_r_editlights_import_specular = 1;

static float selectedlight;
static float editfield;
static string editvalue;
static float editcursor;
static entity tempent;
static float helphidden;
float editor_lights_dirty;
float() editor_lights_editing = { return editfield != 0; };	//typed chars belong to a field
static var float lights_confirm_cmd = -1;	//armed destructive cmd (4=Wipe,5=Import,6=Reload), -1=none
static float lights_confirm_time;
static string lights_status;
static float lights_status_kind;	//0 info, 1 ok, 2 warn/error
//pending engine save verification (.rtlights mtime watch)
static float lights_save_pending;
static float lights_save_frames;
static string lights_save_mtime;
static string lights_save_file;

static void(string msg, float kind) lights_set_status =
{
	lights_status = msg;
	lights_status_kind = kind;
	print(msg, "\n");
};

//two-press confirm: first press arms, second press of same cmd within 3s executes
static float(float cmd) lights_confirmed =
{
	if (lights_confirm_cmd == cmd)
	{
		if (gettime(5) - lights_confirm_time < 3)
		{
			lights_confirm_cmd = -1;
			return TRUE;
		}
	}
	lights_confirm_cmd = cmd;
	lights_confirm_time = gettime(5);
	return FALSE;
};

static float() lights_count =
{
	local float n;
	n = (float)dynamiclight_get(-1, -1);
	if (n < 0)
		n = 0;
	return floor(n);
};
//selectedlight is always clamped into [0, count-1] (0 when there are none)
static float() lights_clamp_selected =
{
	local float n;
	n = lights_count();
	if (n <= 0)
	{
		selectedlight = 0;
		return 0;
	}
	if (selectedlight < 0)
		selectedlight = 0;
	if (selectedlight > n - 1)
		selectedlight = floor(n - 1);
	selectedlight = floor(selectedlight);
	return n;
};

void() editor_lights_addentities =
{
	float l;
	if (!tempent)
		tempent = spawn();
	lights_clamp_selected();
	l = lights_count();
	precache_model(autocvar_tremor_editor_lightmodel); /*just to silence it*/
	setmodel(tempent, autocvar_tremor_editor_lightmodel);
	while(l > 0)
	{
		l = l-1.0;
		if (l == selectedlight)
		{
			if (gettime(0)*5f & 1)
				continue;
			tempent.effects |= 8192f;
		}
		else
			tempent.effects &~= 8192f;
		if (!(float)dynamiclight_get(l, LFIELD_RADIUS))
			continue;
		setorigin(tempent, dynamiclight_get(l, LFIELD_ORIGIN));
		addentity(tempent);
	}
};

#define NUMLFIELDS 15
#define NUMCMDS 7
static var string fldname[NUMLFIELDS+1+NUMCMDS] = {	"bad",
	"Light #",
	"Origin",
	"Colour RGB",
	"Radius",
	"Flags",
	"Style",
	"Angles",
	"FOV",
	"Cubemap",
	"Corona",
	"Corona scale",
	"Ambient",
	"Diffuse",
	"Specular",
	"Rotation",

	"Save .rtlights",
	"realtime world",
	"realtime dlight",
	"Toggle Help",
	"Wipe All",
	"Import",
	"Reload"
};
static string(int fld, float foredit) readfield =
{
	local float fl;
	local string ret;
	switch(fld)
	{
	case 1:
		if (foredit)
			return ftos(selectedlight);
		return strcat(ftos(selectedlight), " / ", ftos(lights_count()));
	case 2:
		return sprintf("%v", (vector)dynamiclight_get(selectedlight, LFIELD_ORIGIN));
	case 3:
		return sprintf("%v", (vector)dynamiclight_get(selectedlight, LFIELD_COLOUR));
	case 4:
		return ftos(dynamiclight_get(selectedlight, LFIELD_RADIUS));
	case 5:
		fl = (float)dynamiclight_get(selectedlight, LFIELD_FLAGS);
		ret = "";
		if (fl & LFLAG_NORMALMODE) ret = strcat(ret, "d");
		if (fl & LFLAG_REALTIMEMODE) ret = strcat(ret, "w");
		if (fl & LFLAG_LIGHTMAP) ret = strcat(ret, "l");
		if (fl & LFLAG_FLASHBLEND) ret = strcat(ret, "f");
		if (fl & LFLAG_NOSHADOWS) ret = strcat(ret, "c");
		if (fl & LFLAG_SHADOWMAP) ret = strcat(ret, "s");
		if (fl & LFLAG_CREPUSCULAR) ret = strcat(ret, "r");
		if (fl & LFLAG_ORTHOSUN) ret = strcat(ret, "o");
		return ret;
	case 6:
		return ftos(dynamiclight_get(selectedlight, LFIELD_STYLE));
	case 7:
		return sprintf("%v", (vector)dynamiclight_get(selectedlight, LFIELD_ANGLES));
	case 8:
		return ftos(dynamiclight_get(selectedlight, LFIELD_FOV));
	case 9:
		return (string)dynamiclight_get(selectedlight, LFIELD_CUBEMAPNAME);
	case 10:
		return ftos(dynamiclight_get(selectedlight, LFIELD_CORONA));
	case 11:
		return ftos(dynamiclight_get(selectedlight, LFIELD_CORONASCALE));
	case 12:
		return ftos(dynamiclight_get(selectedlight, LFIELD_AMBIENTSCALE));
	case 13:
		return ftos(dynamiclight_get(selectedlight, LFIELD_DIFFUSESCALE));
	case 14:
		return ftos(dynamiclight_get(selectedlight, LFIELD_SPECULARSCALE));
	case 15:
		return sprintf("%v", (vector)dynamiclight_get(selectedlight, LFIELD_ROTATION));
	default:
		return "";
	}
};

static void(float fld, string newval) writefield =
{
	local float fl;
	local float n;
	if (fld == 1)
	{
		selectedlight = floor(stof(newval));
		lights_clamp_selected();
		return;
	}
	n = lights_clamp_selected();
	if (n <= 0)
		return;
	editor_lights_dirty = TRUE;
	switch(fld)
	{
	case 2:
		dynamiclight_set(selectedlight, LFIELD_ORIGIN, stov(newval));
		return;
	case 3:
		dynamiclight_set(selectedlight, LFIELD_COLOUR, stov(newval));
		return;
	case 4:
		dynamiclight_set(selectedlight, LFIELD_RADIUS, bound(0, stof(newval), 8192));
		return;
	case 5:
		fl = 0;
		if (strstrofs(newval, "d")>=0) fl |= LFLAG_NORMALMODE;
		if (strstrofs(newval, "w")>=0) fl |= LFLAG_REALTIMEMODE;
		if (strstrofs(newval, "l")>=0) fl |= LFLAG_LIGHTMAP;
		if (strstrofs(newval, "f")>=0) fl |= LFLAG_FLASHBLEND;
		if (strstrofs(newval, "c")>=0) fl |= LFLAG_NOSHADOWS;
		if (strstrofs(newval, "s")>=0) fl |= LFLAG_SHADOWMAP;
		if (strstrofs(newval, "r")>=0) fl |= LFLAG_CREPUSCULAR;
		if (strstrofs(newval, "o")>=0) fl |= LFLAG_ORTHOSUN;
		dynamiclight_set(selectedlight, LFIELD_FLAGS, (float)fl);
		return;
	case 6:
		dynamiclight_set(selectedlight, LFIELD_STYLE, bound(0, floor(stof(newval)), 63));
		return;
	case 7:
		dynamiclight_set(selectedlight, LFIELD_ANGLES, stov(newval));
		return;
	case 8:
		dynamiclight_set(selectedlight, LFIELD_FOV, bound(0, stof(newval), 360));
		return;
	case 9:
		dynamiclight_set(selectedlight, LFIELD_CUBEMAPNAME, newval);
		return;
	case 10:
		dynamiclight_set(selectedlight, LFIELD_CORONA, stof(newval));
		return;
	case 11:
		dynamiclight_set(selectedlight, LFIELD_CORONASCALE, stof(newval));
		return;
	case 12:
		dynamiclight_set(selectedlight, LFIELD_AMBIENTSCALE, stof(newval));
		return;
	case 13:
		dynamiclight_set(selectedlight, LFIELD_DIFFUSESCALE, stof(newval));
		return;
	case 14:
		dynamiclight_set(selectedlight, LFIELD_SPECULARSCALE, stof(newval));
		return;
	case 15:
		dynamiclight_set(selectedlight, LFIELD_ROTATION, stov(newval));
		return;
	default:
		return;
	}
};

static void(float fld) lights_begin_edit =
{
	if (fld < 1)
		return;
	if (fld > NUMLFIELDS)
		return;
	lights_clamp_selected();
	editfield = fld;
	editvalue = readfield((int)fld, 1);
	editcursor = strlen(editvalue);
};
static void() lights_commit_edit =
{
	local float fld;
	if (!editfield)
		return;
	fld = editfield;
	editfield = 0;
	writefield(fld, editvalue);
	lights_set_status(strcat("Light ", fldname[(int)fld], " = ", readfield((int)fld, 0)), 1);
};
static void() lights_cancel_edit =
{
	if (!editfield)
		return;
	editfield = 0;	//nothing was written while typing, so this is a clean revert
	lights_set_status("Edit cancelled (no change)", 0);
};

//--- .rtlights destination: engine r_editlights_save writes maps/<map>.rtlights
//under the gamedir (data/maps/<map>.rtlights in the repo). QC cannot write it
//directly; verify by watching the file mtime via search after issuing save.
static string() lights_rtlights_path =
{
	local string base;
	local float i, slash;
	base = mapname;
	slash = -1;
	for (i = 0; i < strlen(base); i++)
	{
		if (base[i] == '/')
			slash = i;
	}
	if (slash >= 0)
		base = substring(base, slash + 1, -1);
	i = strstrofs(base, ".");
	if (i > 0)
		base = substring(base, 0, i);
	if (base == "")
		base = "map";
	return strcat("maps/", base, ".rtlights");
};
static string(string path) lights_file_mtime =
{
	local searchhandle h;
	local string mt;
	mt = "";
	h = search_begin(path, 0, TRUE);
	if (h >= 0)
	{
		if (search_getsize(h) > 0)
			mt = search_getfilemtime(h, 0);
		search_end(h);
	}
	return mt;
};
static void() lights_save =
{
	lights_commit_edit();
	lights_save_file = lights_rtlights_path();
	lights_save_mtime = lights_file_mtime(lights_save_file);
	lights_save_pending = TRUE;
	lights_save_frames = 0;
	lights_confirm_cmd = -1;
	localcmd("r_editlights_save\n");
	lights_set_status(strcat("Save sent to engine: data/", lights_save_file, " (verifying...)"), 0);
};
static void() lights_save_poll =
{
	local string mt;
	if (!lights_save_pending)
		return;
	lights_save_frames += 1;
	if (lights_save_frames < 10)
		return;
	if (lights_save_frames % 15)
		return;
	mt = lights_file_mtime(lights_save_file);
	if (mt != "")
	{
		if (mt != lights_save_mtime)
		{
			lights_save_pending = FALSE;
			editor_lights_dirty = FALSE;
			lights_set_status(strcat("Saved data/", lights_save_file), 1);
			return;
		}
	}
	if (lights_save_frames > 240)
	{
		lights_save_pending = FALSE;
		lights_set_status(strcat("Save NOT verified: data/", lights_save_file, " unchanged - check console, still UNSAVED"), 2);
	}
};

//insert a light at the cursor trace; dupes the selected light when it is a
//real (radius > 0) editor light, otherwise creates a fresh default light.
//Search is bounded: never loop forever looking for a free slot.
static void(vector o, vector t) lights_insert =
{
	local float oldl, slot, dupe;
	lights_commit_edit();
	oldl = selectedlight;
	dupe = FALSE;
	if (lights_count() > 0)
	{
		if ((float)dynamiclight_get(oldl, LFIELD_RADIUS) > 0)
			dupe = TRUE;
	}
	slot = -1;
	for (selectedlight = 32; selectedlight < 4096; selectedlight += 1)
	{
		if (!(float)dynamiclight_get(selectedlight, LFIELD_RADIUS))
		{
			slot = selectedlight;
			break;
		}
	}
	if (slot < 0)
	{
		selectedlight = oldl;
		lights_clamp_selected();
		lights_set_status("Insert failed: no free light slot below 4096", 2);
		return;
	}
	if (dupe)
	{
		dynamiclight_set(slot, LFIELD_RADIUS,		dynamiclight_get(oldl, LFIELD_RADIUS));
		dynamiclight_set(slot, LFIELD_COLOUR,		dynamiclight_get(oldl, LFIELD_COLOUR));
		dynamiclight_set(slot, LFIELD_FOV,		dynamiclight_get(oldl, LFIELD_FOV));
		dynamiclight_set(slot, LFIELD_STYLE,		dynamiclight_get(oldl, LFIELD_STYLE));
		dynamiclight_set(slot, LFIELD_ANGLES,		dynamiclight_get(oldl, LFIELD_ANGLES));
		dynamiclight_set(slot, LFIELD_FLAGS,		dynamiclight_get(oldl, LFIELD_FLAGS));
		dynamiclight_set(slot, LFIELD_AMBIENTSCALE,	dynamiclight_get(oldl, LFIELD_AMBIENTSCALE));
		dynamiclight_set(slot, LFIELD_DIFFUSESCALE,	dynamiclight_get(oldl, LFIELD_DIFFUSESCALE));
		dynamiclight_set(slot, LFIELD_SPECULARSCALE,	dynamiclight_get(oldl, LFIELD_SPECULARSCALE));
		dynamiclight_set(slot, LFIELD_CUBEMAPNAME,	dynamiclight_get(oldl, LFIELD_CUBEMAPNAME));
		dynamiclight_set(slot, LFIELD_CORONA,		dynamiclight_get(oldl, LFIELD_CORONA));
		dynamiclight_set(slot, LFIELD_CORONASCALE,	dynamiclight_get(oldl, LFIELD_CORONASCALE));
		dynamiclight_set(slot, LFIELD_ROTATION,	dynamiclight_get(oldl, LFIELD_ROTATION));
	}
	else
	{
		dynamiclight_set(slot, LFIELD_RADIUS, 300);
		dynamiclight_set(slot, LFIELD_COLOUR, '1 1 1');
		dynamiclight_set(slot, LFIELD_FOV, 0);
		dynamiclight_set(slot, LFIELD_STYLE, 0);
		dynamiclight_set(slot, LFIELD_ANGLES, '0 0 0');
		dynamiclight_set(slot, LFIELD_FLAGS, LFLAG_REALTIMEMODE);
		dynamiclight_set(slot, LFIELD_AMBIENTSCALE, autocvar_r_editlights_import_ambient);
		dynamiclight_set(slot, LFIELD_DIFFUSESCALE, autocvar_r_editlights_import_diffuse);
		dynamiclight_set(slot, LFIELD_SPECULARSCALE, autocvar_r_editlights_import_specular);
		dynamiclight_set(slot, LFIELD_CUBEMAPNAME,	"");
		dynamiclight_set(slot, LFIELD_CORONA,		0);
		dynamiclight_set(slot, LFIELD_CORONASCALE,	1);
		dynamiclight_set(slot, LFIELD_ROTATION,	'0 0 0');
	}
	traceline(o, t, TRUE, world);
	dynamiclight_set(slot, LFIELD_ORIGIN, trace_endpos + trace_plane_normal*4f);
	selectedlight = slot;
	editor_lights_dirty = TRUE;
	lights_set_status(sprintf("Inserted light %g%s at cursor", slot, dupe ? " (dupe of selected)" : ""), 1);
};

static void(float cmd) lights_command =
{
	//cmd index matches fldname[NUMLFIELDS+1+cmd]
	if (cmd == 0)
	{
		lights_save();
		return;
	}
	if (cmd == 1)
	{
		localcmd("toggle r_shadow_realtime_world\n");
		return;
	}
	if (cmd == 2)
	{
		localcmd("toggle r_shadow_realtime_dlight\n");
		return;
	}
	if (cmd == 3)
	{
		helphidden = !helphidden;
		return;
	}
	if (cmd == 4)	//Wipe All: destructive, two-press confirm (Batch A)
	{
		if (lights_confirmed(4))
		{
			lights_cancel_edit();
			localcmd("r_editlights_reload none\n");
			editor_lights_dirty = TRUE;	//wipe not persisted until Save
			selectedlight = 0;
			lights_set_status("Wiped all lights (Save .rtlights to persist)", 2);
		}
		else
			lights_set_status("Wipe All armed: click again within 3s to confirm.", 2);
		return;
	}
	if (cmd == 5)	//Import: discards unsaved edits, two-press confirm
	{
		if (lights_confirmed(5))
		{
			lights_cancel_edit();
			localcmd("r_editlights_reload bsp\n");
			editor_lights_dirty = FALSE;
			selectedlight = 0;
			lights_set_status("Imported BSP lights (unsaved edits discarded)", 0);
		}
		else
			lights_set_status("Import armed: click again within 3s to confirm (discards unsaved).", 2);
		return;
	}
	if (cmd == 6)	//Reload: discards unsaved edits, two-press confirm
	{
		if (lights_confirmed(6))
		{
			lights_cancel_edit();
			localcmd("r_editlights_reload\n");
			editor_lights_dirty = FALSE;
			lights_clamp_selected();
			lights_set_status("Reloaded .rtlights (unsaved edits discarded)", 0);
		}
		else
			lights_set_status("Reload armed: click again within 3s to confirm (discards unsaved).", 2);
		return;
	}
};

//one labelled click-to-edit field row; returns next y
static float(vector pos, float w, float fld) lights_field_row =
{
	local float rowh, labelw;
	local string val;
	rowh = ca_row_h();
	labelw = 92 * ca_scale_f;
	ca_text(pos, rowh, fldname[(int)fld], CA_TEXT_2);
	if (editfield == fld)
		val = editvalue;
	else
		val = readfield((int)fld, 0);
	if (ca_field(pos + [labelw, 1, 0], [w - labelw, rowh - 2, 0], val,
		editfield == fld, editcursor, "click to edit"))
	{
		if (editfield == fld)
			lights_commit_edit();
		else
		{
			lights_commit_edit();
			lights_begin_edit(fld);
		}
	}
	if (ca_hovered(pos, [w, rowh, 0]))
		ca_tooltip("Click to edit - Enter commits, Esc reverts");
	return pos_y + rowh;
};

//slider that only writes while it is the dragged widget (so an out-of-range
//stored value is never clamped just by drawing the panel)
static float(vector pos, float w, string id, string label, float cur,
	float vmin, float vmax, float decimals, float lfield) lights_slider_row =
{
	local float v;
	v = cur;
	ca_slider(id, pos, [w, ca_row_h(), 0], label, v, vmin, vmax, decimals);
	if (ca_drag_id == id)
	{
		if (v != cur)
		{
			dynamiclight_set(selectedlight, lfield, v);
			editor_lights_dirty = TRUE;
		}
	}
	return pos_y + ca_row_h();
};

static float(vector pos, float w, string label, float flag) lights_flag_toggle =
{
	local float fl, on;
	fl = (float)dynamiclight_get(selectedlight, LFIELD_FLAGS);
	on = (fl & flag) ? TRUE : FALSE;
	if (ca_toggle(pos, [w, ca_row_h(), 0], label, on))
	{
		if (on)
			fl &~= flag;
		else
			fl |= flag;
		dynamiclight_set(selectedlight, LFIELD_FLAGS, (float)fl);
		editor_lights_dirty = TRUE;
	}
	return pos_y + ca_row_h();
};

void(vector m) editor_lights_overlay =
{
	local float s, rowh, btnh, x, y, w, h, n, bw, gap;
	local vector pos, size, col, t, o;
	local string confirm_label;
	local float v;
	s = ca_scale_f;
	rowh = ca_row_h();
	btnh = ca_btn_h();
	lights_save_poll();
	n = lights_clamp_selected();
	x = 8 * s;
	y = ca_top_h() + 8 * s;
	w = 348 * s;
	h = vidsize_y - ca_top_h() - ca_bottom_h() - 16 * s;
	pos = [x, y, 0];
	size = [w, h, 0];
	ca_panel(pos, size, "Lights");
	y += rowh + 6 * s;
	x += 8 * s;
	w -= 16 * s;

	//header: selection + destination honesty
	if (n > 0)
		ca_text([x, y, 0], rowh, sprintf("Light %g of %g%s", selectedlight, n,
			editor_lights_dirty ? "  *UNSAVED*" : ""), CA_GOLD);
	else
		ca_text([x, y, 0], rowh, "No lights - Insert creates one", CA_WARN);
	y += rowh;
	ca_text([x, y, 0], rowh, ca_clip(strcat("Save writes data/", lights_rtlights_path(), " (engine)"), w), CA_TEXT_2);
	y += rowh + 2 * s;

	if (lights_confirm_cmd >= 0)
	{
		if (gettime(5) - lights_confirm_time < 3)
		{
			confirm_label = fldname[NUMLFIELDS+1+(int)lights_confirm_cmd];
			ca_text([x, y, 0], rowh, strcat("Click ", confirm_label, " again within 3s to confirm!"), CA_DANGER);
			y += rowh;
		}
		else
			lights_confirm_cmd = -1;
	}

	if (n > 0)
	{
		//colour swatch + RGB sliders
		col = (vector)dynamiclight_get(selectedlight, LFIELD_COLOUR);
		drawfill([x, y + 2 * s, 0], [44 * s, rowh - 4 * s, 0],
			[bound(0, col_x, 1), bound(0, col_y, 1), bound(0, col_z, 1)], 1, 0);
		ca_border([x, y + 2 * s, 0], [44 * s, rowh - 4 * s, 0], CA_BORDER, 0.9);
		ca_text([x + 52 * s, y, 0], rowh, sprintf("Colour %v", col), CA_TEXT_1);
		y += rowh;
		{
				v = col_x;
			ca_slider("lt_r", [x, y, 0], [w, rowh, 0], "Red", v, 0, 2, 2);
			if (ca_drag_id == "lt_r")
			{
				if (v != col_x)
				{
					col_x = v;
					dynamiclight_set(selectedlight, LFIELD_COLOUR, col);
					editor_lights_dirty = TRUE;
				}
			}
			y += rowh;
			v = col_y;
			ca_slider("lt_g", [x, y, 0], [w, rowh, 0], "Green", v, 0, 2, 2);
			if (ca_drag_id == "lt_g")
			{
				if (v != col_y)
				{
					col_y = v;
					dynamiclight_set(selectedlight, LFIELD_COLOUR, col);
					editor_lights_dirty = TRUE;
				}
			}
			y += rowh;
			v = col_z;
			ca_slider("lt_b", [x, y, 0], [w, rowh, 0], "Blue", v, 0, 2, 2);
			if (ca_drag_id == "lt_b")
			{
				if (v != col_z)
				{
					col_z = v;
					dynamiclight_set(selectedlight, LFIELD_COLOUR, col);
					editor_lights_dirty = TRUE;
				}
			}
			y += rowh;
		}
		y = lights_slider_row([x, y, 0], w, "lt_rad", "Radius",
			(float)dynamiclight_get(selectedlight, LFIELD_RADIUS), 0, 2000, 0, LFIELD_RADIUS);
		y = lights_slider_row([x, y, 0], w, "lt_fov", "FOV",
			(float)dynamiclight_get(selectedlight, LFIELD_FOV), 0, 180, 0, LFIELD_FOV);
		y = lights_slider_row([x, y, 0], w, "lt_amb", "Ambient",
			(float)dynamiclight_get(selectedlight, LFIELD_AMBIENTSCALE), 0, 2, 2, LFIELD_AMBIENTSCALE);
		y = lights_slider_row([x, y, 0], w, "lt_dif", "Diffuse",
			(float)dynamiclight_get(selectedlight, LFIELD_DIFFUSESCALE), 0, 2, 2, LFIELD_DIFFUSESCALE);
		y = lights_slider_row([x, y, 0], w, "lt_spc", "Specular",
			(float)dynamiclight_get(selectedlight, LFIELD_SPECULARSCALE), 0, 2, 2, LFIELD_SPECULARSCALE);
		y = lights_slider_row([x, y, 0], w, "lt_cor", "Corona",
			(float)dynamiclight_get(selectedlight, LFIELD_CORONA), 0, 2, 2, LFIELD_CORONA);
		y = lights_slider_row([x, y, 0], w, "lt_csc", "Corona sc",
			(float)dynamiclight_get(selectedlight, LFIELD_CORONASCALE), 0, 4, 2, LFIELD_CORONASCALE);
		y = lights_slider_row([x, y, 0], w, "lt_sty", "Style",
			(float)dynamiclight_get(selectedlight, LFIELD_STYLE), 0, 63, 0, LFIELD_STYLE);

		//shadow / mode toggles (two columns so the panel fits 720p)
		lights_flag_toggle([x, y, 0], w * 0.5, "Shadowmap (s)", LFLAG_SHADOWMAP);
		y = lights_flag_toggle([x + w * 0.5, y, 0], w * 0.5, "No shadow (c)", LFLAG_NOSHADOWS);
		lights_flag_toggle([x, y, 0], w * 0.5, "Realtime (w)", LFLAG_REALTIMEMODE);
		y = lights_flag_toggle([x + w * 0.5, y, 0], w * 0.5, "Dynamic (d)", LFLAG_NORMALMODE);
		if (ca_toggle([x, y, 0], [w * 0.5, rowh, 0], "RT world",
			cvar("r_shadow_realtime_world") ? TRUE : FALSE))
			lights_command(1);
		if (ca_toggle([x + w * 0.5, y, 0], [w * 0.5, rowh, 0], "RT dlight",
			cvar("r_shadow_realtime_dlight") ? TRUE : FALSE))
			lights_command(2);
		y += rowh + 2 * s;

		//text fields (Enter commits, Esc reverts)
		y = lights_field_row([x, y, 0], w, 1);
		y = lights_field_row([x, y, 0], w, 2);
		y = lights_field_row([x, y, 0], w, 3);
		y = lights_field_row([x, y, 0], w, 5);
		y = lights_field_row([x, y, 0], w, 7);
		y = lights_field_row([x, y, 0], w, 9);
		y = lights_field_row([x, y, 0], w, 15);
	}

	//command buttons pinned above the status line
	gap = 6 * s;
	bw = (w - gap * 2) / 3;
	y = pos_y + size_y - btnh * 2 - rowh * 2 - 18 * s;
	{
		if (ca_button([x, y, 0], [bw, btnh, 0], "Insert (i)", FALSE, FALSE))
		{
			o = unproject(vidsize * 0.5);
			t = unproject((vidsize * 0.5) + '0 0 8192');
			lights_insert(o, t);
		}
		if (ca_hovered([x, y, 0], [bw, btnh, 0]))
			ca_tooltip("Insert/dupe light at screen centre (i = at cursor)");
		if (ca_button([x + bw + gap, y, 0], [bw, btnh, 0],
			lights_confirm_cmd == 4 ? "Wipe?" : "Wipe All", FALSE, TRUE))
			lights_command(4);
		if (ca_button([x + (bw + gap) * 2, y, 0], [bw, btnh, 0], "Save", editor_lights_dirty, FALSE))
			lights_command(0);
		if (ca_hovered([x + (bw + gap) * 2, y, 0], [bw, btnh, 0]))
			ca_tooltip(strcat("Engine writes data/", lights_rtlights_path()));
		y += btnh + gap;
		if (ca_button([x, y, 0], [bw, btnh, 0],
			lights_confirm_cmd == 5 ? "Import?" : "Import", FALSE, FALSE))
			lights_command(5);
		if (ca_button([x + bw + gap, y, 0], [bw, btnh, 0],
			lights_confirm_cmd == 6 ? "Reload?" : "Reload", FALSE, FALSE))
			lights_command(6);
		if (ca_button([x + (bw + gap) * 2, y, 0], [bw, btnh, 0], "Help", !helphidden, FALSE))
			lights_command(3);
		y += btnh + 4 * s;
	}
	if (lights_status != "")
	{
		col = CA_TEXT_1;
		if (lights_status_kind == 1)
			col = CA_OK;
		if (lights_status_kind == 2)
			col = CA_DANGER;
		ca_text([x, y, 0], rowh, ca_clip(lights_status, w), col);
		y += rowh;
	}
	if (!helphidden)
	{
		ca_text([x, y, 0], rowh, "+/- cycle  click world select  m move  p point", CA_TEXT_2);
		y += rowh;
		ca_text([x, y, 0], rowh, "@ radius  # shadow  [ ] plane  { } radius  Del off", CA_TEXT_2);
	}
};

static void(vector fwd, vector vorg) selectbestlight =
{
	float l, b, d, bd;
	vector ldir;
	lights_clamp_selected();
	b = selectedlight;
	l = lights_count();
	bd = 0;
	while(l > 0)
	{
		l -= 1;
		if (!(float)dynamiclight_get(l, LFIELD_RADIUS))
			continue;
		ldir = (vector)dynamiclight_get(l, LFIELD_ORIGIN);
		ldir = normalize(ldir - vorg);
		d = fwd*ldir;
		if (d > bd)
		{
			bd = d;
			b = l;
		}
	}
	selectedlight = b;
	lights_clamp_selected();
};

float(float keyc, float unic, vector m) editor_lights_key =
{
	vector t, o, ang;
	float fl, n;
	t = unproject(m + '0 0 8192');
	o = unproject(m);
	n = lights_clamp_selected();

	//world click selects (panel clicks are swallowed by the shell registry
	//and consumed by ca_ui widgets in the overlay, never reaching here)
	if (keyc == K_MOUSE1)
	{
		lights_commit_edit();
		selectbestlight(t - o, o);
		return TRUE;
	}
	if (keyc == K_MOUSE3)
		return TRUE;	//consume: never leak to a game bind

	//--- field editing: Enter commits, Esc reverts, arrows/Home/End move
	//the cursor, K_BACKSPACE=127 / K_DEL=148 edit; nothing else appends ---
	if (editfield)
	{
		if (editcursor > strlen(editvalue))
			editcursor = strlen(editvalue);
		if (editcursor < 0)
			editcursor = 0;
		if (keyc == K_ENTER || keyc == K_KP_ENTER)
			lights_commit_edit();
		else if (keyc == K_ESCAPE)
			lights_cancel_edit();
		else if (keyc == K_BACKSPACE)
		{
			if (editcursor > 0)
			{
				editvalue = strcat(substring(editvalue, 0, editcursor - 1),
					substring(editvalue, editcursor, -1));
				editcursor -= 1;
			}
		}
		else if (keyc == K_DEL)
		{
			if (editcursor < strlen(editvalue))
				editvalue = strcat(substring(editvalue, 0, editcursor),
					substring(editvalue, editcursor + 1, -1));
		}
		else if (keyc == K_LEFTARROW)
		{
			if (editcursor > 0)
				editcursor -= 1;
		}
		else if (keyc == K_RIGHTARROW)
		{
			if (editcursor < strlen(editvalue))
				editcursor += 1;
		}
		else if (keyc == K_HOME)
			editcursor = 0;
		else if (keyc == K_END)
			editcursor = strlen(editvalue);
		else if (unic >= 32)
		{
			if (unic < 127)
			{
				editvalue = strcat(substring(editvalue, 0, editcursor),
					chr2str(unic), substring(editvalue, editcursor, -1));
				editcursor += 1;
			}
		}
		//any other key (arrows handled above, F-keys, mouse) is consumed
		//without appending junk characters
		return TRUE;
	}

	if (keyc == K_ESCAPE)
	{
		if (lights_confirm_cmd >= 0)
		{
			lights_confirm_cmd = -1;
			lights_set_status("Confirm cancelled", 0);
			return TRUE;
		}
		return FALSE;	//shell closes the editor
	}
	if (unic >= '1' && unic <= '9')
	{
		lights_begin_edit(unic - '0');
		return TRUE;
	}
	if (unic == '=' || unic == '+')
	{
		selectedlight += 1;
		lights_clamp_selected();
		return TRUE;
	}
	if (unic == '-')
	{
		selectedlight -= 1;
		lights_clamp_selected();
		return TRUE;
	}
	if (unic == 'n' || unic == 'N')
	{
		localcmd("noclip\n");
		return TRUE;
	}
	if (unic == 'i' || unic == 'I')
	{
		lights_insert(o, t);
		return TRUE;
	}
	if (n <= 0)
		return FALSE;
	if (unic == 'm' || unic == 'M')
	{
		traceline(o, t, TRUE, world);
		dynamiclight_set(selectedlight, LFIELD_ORIGIN, trace_endpos + trace_plane_normal*4);
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == 'p' || unic == 'P')
	{
		traceline(o, t, TRUE, world);
		ang = vectoangles((trace_endpos + trace_plane_normal*4f) - (vector)dynamiclight_get(selectedlight, LFIELD_ORIGIN));
		ang_x *= -1f;
		dynamiclight_set(selectedlight, LFIELD_ANGLES, ang);
		/*if we're pointing the light at something, it should probably have a fov*/
		if (!(float)dynamiclight_get(selectedlight, LFIELD_FOV))
			dynamiclight_set(selectedlight, LFIELD_FOV, 90f);
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == '[')
	{
		traceline(o, t, TRUE, world);
		dynamiclight_set(selectedlight, LFIELD_ORIGIN, (vector)dynamiclight_get(selectedlight, LFIELD_ORIGIN) - trace_plane_normal);
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == ']')
	{
		traceline(o, t, TRUE, world);
		dynamiclight_set(selectedlight, LFIELD_ORIGIN, (vector)dynamiclight_get(selectedlight, LFIELD_ORIGIN) + trace_plane_normal);
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == '\'' || unic == '@')
	{
		traceline(o, t, TRUE, world);
		dynamiclight_set(selectedlight, LFIELD_RADIUS,
			bound(0, 1.5*vlen(trace_endpos - (vector)dynamiclight_get(selectedlight, LFIELD_ORIGIN)), 8192));
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == '#')
	{
		fl = (float)dynamiclight_get(selectedlight, LFIELD_FLAGS);
		if (fl & LFLAG_NOSHADOWS)
			fl &~= LFLAG_NOSHADOWS;
		else
			fl |= LFLAG_NOSHADOWS;
		dynamiclight_set(selectedlight, LFIELD_FLAGS, (float)fl);
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == '{')
	{
		dynamiclight_set(selectedlight, LFIELD_RADIUS,
			bound(0, (float)dynamiclight_get(selectedlight, LFIELD_RADIUS) - 15, 8192));
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (unic == '}')
	{
		dynamiclight_set(selectedlight, LFIELD_RADIUS,
			bound(0, (float)dynamiclight_get(selectedlight, LFIELD_RADIUS) + 15, 8192));
		editor_lights_dirty = TRUE;
		return TRUE;
	}
	if (keyc == K_DEL)
	{
		//Delete (148) turns the light off; Backspace (127) no longer does
		dynamiclight_set(selectedlight, LFIELD_RADIUS, 0);
		editor_lights_dirty = TRUE;
		lights_set_status(sprintf("Light %g radius set to 0 (Del)", selectedlight), 0);
		return TRUE;
	}
	return FALSE;
};
