// csaddon.qc - CSAddon shell: mode tabs, top/bottom bars, ? help overlay,
// Options panel, input routing and developer/ca_show gating.
// Included LAST of the csaddon files (see cl_progs.src); mode overlays and
// key handlers live in editor_*.qc, widgets in ca_ui.qc (API frozen).
//
// Gating design (one switch, two cvars):
//   editor open  <=>  developer > 0 AND ca_show != 0.
//   developer alone = engine debug view, no HUD, no shell (cl_main.qc).
//   ca_show alone   = nothing (input/view are only routed in developer).
// The *_editor aliases set BOTH; Close / Esc-close clear BOTH so the game
// HUD comes back. Toggling either off runs ca_shell_cleanup() exactly once
// (cursor restored, help/search/drag/mouse state dropped; dirty flags and
// per-mode state are deliberately kept - unsaved work is never silently
// discarded or marked saved).
//
// Input design: editor open = cursor mode. RMB hold = mouse look. Movement
// binds (+forward/+back/+moveleft/+moveright/+moveup/+movedown/+left/
// +right/+lookup/+lookdown), +voip and toggleconsole/screenshot pass
// through to the engine so you can fly around while editing; every other
// key/mouse/wheel event the mode handler does not claim is CONSUMED here,
// so hotbar/attack/jump/menu/chat binds cannot leak into the game. While
// typing in a text/search field even movement/+voip are consumed. Chat
// cannot be OPENED while the editor is open (cl_main.qc gates the chat
// commands + scrollback); a chat box already open keeps working and eats
// keys before they reach here.
//
// Esc hierarchy: close ? help > end search typing > mode cancel (palette /
// ghost placement / selection / brush tool / field edit, per mode) >
// close editor (with an unsaved-work confirm, see ca_request_close).
//
//FIXME: slice tool is a bit shite and has no way to change points 1+2, only the last one can be freely changed.

var float autocvar_ca_show = 0;
var float autocvar_ca_editormode = MODE_LIGHTEDIT;

var vector vidsize = '640 480 0';	//sole definition (ca_ui.qc declares it)
//curmousepos/mousedown/shiftdown/ctrldown/altdown/mousenear/mousefar are
//owned by csfixups.qc - do not redeclare them here.
vector mousediff;
vector originalmousepos;
float releasedmouse;

//--- shell state ---
float ca_shell_active;		//editor was open at the last ca_shell_gate()
float ca_shell_inited;		//ca_shell_init() ran (aliases/commands registered)
float ca_warn_kind;		//0 none, 1 close confirm, 2 switch confirm, 3 info
float ca_warn_until;		//time the bottom-bar warning expires
float ca_close_armed_until;	//second Close/Esc before this really closes
float ca_switch_armed_mode;	//tab mode awaiting a confirming second click
float ca_switch_armed_until;
float ca_opt_noclip;		//shell-tracked (console `noclip` can desync it;
float ca_opt_notarget;		//localplayer.movetype is preferred for noclip)
void() ca_shell_cleanup;	//defined below, used by ca_close_editor_now

//--- dirty state (honest per mode; each editor_*.qc owns its flag) ---
float() ca_any_dirty =
{
	if (editor_ents_dirty)
		return TRUE;
	if (editor_terrain_dirty)
		return TRUE;
	if (editor_lights_dirty)
		return TRUE;
	if (editor_particles_dirty)
		return TRUE;
	if (editor_brushes_dirty)
		return TRUE;
	return FALSE;
};
float(float mode) ca_mode_dirty =
{
	if (mode == MODE_ENTSEDIT)
		return editor_ents_dirty;
	if (mode == MODE_TERRAINEDIT)
		return editor_terrain_dirty;
	if (mode == MODE_LIGHTEDIT)
		return editor_lights_dirty;
	if (mode == MODE_PARTICLEEDIT)
		return editor_particles_dirty;
	if (mode == MODE_BRUSHEDIT)
		return editor_brushes_dirty;
	return FALSE;
};
//"Entities, Brushes" style list, built fresh for display (temp string)
string() ca_dirty_list =
{
	local string s;
	s = "";
	if (editor_ents_dirty)
		s = strcat(s, "Entities ");
	if (editor_terrain_dirty)
		s = strcat(s, "Terrain ");
	if (editor_lights_dirty)
		s = strcat(s, "Lights ");
	if (editor_particles_dirty)
		s = strcat(s, "Particles ");
	if (editor_brushes_dirty)
		s = strcat(s, "Brushes(session-only) ");
	if (s == "")
		s = "nothing ";
	return substring(s, 0, -2);	//drop trailing space
};

void(float kind) ca_warn =
{
	ca_warn_kind = kind;
	ca_warn_until = time + 5;
};

//Close the editor for real: both cvars off, cleanup runs in ca_shell_gate
//on the next frame (and immediately here, so the cursor is back even if
//the view stops being drawn, e.g. disconnect to menu).
void() ca_close_editor_now =
{
	ca_close_armed_until = 0;
	ca_switch_armed_mode = -1;
	localcmd("ca_show 0\ndeveloper 0\n");
	ca_shell_active = FALSE;
	ca_shell_cleanup();
};
//Close with unsaved-work confirm: first request warns (bottom bar, names
//the dirty modes), a second within 5s closes. Dirty flags survive closing,
//so reopening still shows *UNSAVED* - except brushes, which are session
//only and are called out as such.
void() ca_request_close =
{
	if (!ca_any_dirty())
	{
		ca_close_editor_now();
		return;
	}
	if (time < ca_close_armed_until)
	{
		ca_close_editor_now();
		return;
	}
	ca_close_armed_until = time + 5;
	ca_warn(1);
};
//Tab switch with warn: dirty state persists across modes, so switching is
//allowed - except leaving dirty Brushes (session-only, no save op), which
//needs a confirming second click on the same tab.
void(float mode) ca_request_mode =
{
	if (mode == autocvar_ca_editormode)
		return;
	if (autocvar_ca_editormode == MODE_BRUSHEDIT)
	{
		if (editor_brushes_dirty)
		{
			if (ca_switch_armed_mode != mode || time >= ca_switch_armed_until)
			{
				ca_switch_armed_mode = mode;
				ca_switch_armed_until = time + 5;
				ca_warn(2);
				return;
			}
		}
	}
	if (autocvar_ca_editormode == MODE_ENTSEDIT)
		ee_finish_edit();	//commit any buffered inspector edit before leaving
	ca_switch_armed_mode = -1;
	ca_close_armed_until = 0;
	ca_search_focus = -1;
	ca_click_pending = FALSE;	//no stale click into the new mode's panel
	cvar_set("ca_editormode", ftos(mode));
	if (ca_any_dirty())
		ca_warn(3);	//info: unsaved work kept, see * on tabs
};

//Drop every piece of transient shell input state. Called once when the
//editor closes by ANY route (Close, Esc, ca_show 0, developer 0).
void() ca_shell_cleanup =
{
	ca_help_open = FALSE;
	ca_search_focus = -1;
	ca_drag_id = "";
	ca_click_pending = FALSE;
	ca_mouse_held = FALSE;
	ca_wheel = 0;
	ca_input_blocked = FALSE;
	ca_tooltip_text = "";
	mousedown = 0;
	shiftdown = FALSE;
	ctrldown = FALSE;
	altdown = FALSE;
	ca_warn_kind = 0;
	ca_close_armed_until = 0;
	ca_switch_armed_mode = -1;
	if (releasedmouse)
	{
		releasedmouse = FALSE;
		setcursormode(FALSE);	//hand the mouse back to mouselook
	}
};

//ca_editormode is archived, so an old config can hold a renumbered value:
//modes were renumbered when cam/menu went away and old 6 was Entities.
//Anything else invalid (negative, fractional, huge) lands on Options,
//which cannot edit anything by accident.
void() ca_clamp_mode =
{
	local float m;
	m = autocvar_ca_editormode;
	if (m == 6)
	{
		cvar_set("ca_editormode", ftos(MODE_ENTSEDIT));
		return;
	}
	if (m < 0 || m >= MODE_COUNT || m != floor(m))
		cvar_set("ca_editormode", ftos(MODE_OPTIONS));
};

//Per-frame gate, called from CSQC_UpdateView (cl_main.qc) before the
//developer branch and from wrap_renderscene. Detects either cvar going
//off and cleans up exactly once; also keeps the mode clamped.
void() ca_shell_gate =
{
	ca_clamp_mode();
	if (cvar("developer") > 0)
	{
		if (autocvar_ca_show)
		{
			ca_shell_active = TRUE;
			return;
		}
	}
	if (ca_shell_active)
	{
		ca_shell_active = FALSE;
		ca_shell_cleanup();
	}
};
float() ca_editor_open =
{
	if (cvar("developer") <= 0)
		return FALSE;
	return autocvar_ca_show != 0;
};

//--- Options panel (Phase 3: ca_ui toggles + reference) ---
float() ca_opt_noclip_state =
{
	if (localplayer)
		return localplayer.movetype == MOVETYPE_NOCLIP;
	return ca_opt_noclip;
};
float(float key, float unic, vector mouse) editor_options_key =
{
	//mouse clicks land on the ca_toggle/ca_button rows in the overlay
	//(registry swallows them before dispatch); nothing keyboard-driven
	//here - Esc/Tab/? are shell keys, handled in wrap_InputEvent
	return FALSE;
};
void(vector mouse) editor_options_overlay =
{
	local float y, w, rowh;
	w = 360 * ca_scale_f;
	rowh = ca_btn_h() + 6 * ca_scale_f;
	y = ca_top_h() + 8 * ca_scale_f;
	//title + 3 toggles + bindings + close + dirty block + key reference
	ca_panel([8 * ca_scale_f, y, 0],
		[w, ca_row_h() + 5 * rowh + 7 * ca_row_h() + 20 * ca_scale_f, 0],
		"Options");
	y += ca_row_h() + 8 * ca_scale_f;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, ca_btn_h(), 0],
		"Noclip (fly through world)", ca_opt_noclip_state()))
	{
		ca_opt_noclip = !ca_opt_noclip_state();
		localcmd("noclip\n");
	}
	y += rowh;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, ca_btn_h(), 0],
		"Notarget (monsters ignore you)", ca_opt_notarget))
	{
		ca_opt_notarget = !ca_opt_notarget;
		localcmd("notarget\n");
	}
	y += rowh;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, ca_btn_h(), 0],
		"Fullbright (r_fullbright)", cvar("r_fullbright") != 0))
		localcmd("toggle r_fullbright\n");
	y += rowh;
	if (ca_button([16 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, ca_btn_h(), 0],
		"Brush Editor Bindings (console)", FALSE, FALSE))
		localcmd("brushedit_binds\n");
	y += rowh;
	if (ca_button([16 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, ca_btn_h(), 0],
		ca_any_dirty() ? "Close Editor (unsaved work!)" : "Close Editor",
		FALSE, ca_any_dirty()))
		ca_request_close();
	y += rowh + 4 * ca_scale_f;
	//honest dirty summary: what is unsaved, and what closing would lose
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		ca_clip(strcat("Unsaved: ", ca_dirty_list()), w - 24 * ca_scale_f),
		ca_any_dirty() ? CA_WARN : CA_TEXT_2);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Brush edits are session-only (no save yet).", CA_TEXT_2);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Other modes keep unsaved work when closed.", CA_TEXT_2);
	y += ca_row_h() + 4 * ca_scale_f;
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Keys: Tab panels - ? shortcuts - Esc back/close", CA_TEXT_1);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"RMB hold mouse-look - WASD move - wheel scroll list", CA_TEXT_1);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Reopen: entities_editor / terrain_editor /", CA_TEXT_2);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"rtlight_editor / r_part_editor / brushes_editor", CA_TEXT_2);
};

//--- UI Phase 1 shell (ca_ui.qc widgets) ------------------------------------
//Top bar: mode tabs + map name + *UNSAVED* + [?]. Bottom bar: status/hint.
//Tab toggles panels, ? toggles the shortcut overlay. Other modes keep their
//legacy overlays inside the shell (offset below the top bar, navy backdrop).

//TRUE while typed characters belong to a text field, so ? / Tab are text
//and movement/+voip binds must not leak (wrap_InputEvent, cl_main chat gate)
float() ca_typing_context =
{
	if (ca_search_focus >= 0)
		return TRUE;
	if (autocvar_ca_editormode == MODE_ENTSEDIT)
		return ee_is_editing();
	if (autocvar_ca_editormode == MODE_LIGHTEDIT)
		return editor_lights_editing();
	if (autocvar_ca_editormode == MODE_TERRAINEDIT)
		return editor_terrain_typing();
	if (autocvar_ca_editormode == MODE_PARTICLEEDIT)
		return editor_particles_editing();
	return FALSE;
};

string() ca_mode_hint =
{
	if (ca_help_open)
		return "Shortcuts: Esc, ? or click outside to close";
	if (!ca_panels_visible)
		return "Panels hidden (Tab shows them) - ? shortcuts";
	if (autocvar_ca_editormode == MODE_ENTSEDIT)
		return ee_bottom_hint();
	if (autocvar_ca_editormode == MODE_TERRAINEDIT)
		return "Terrain: click a tool, hold LMB to sculpt, +/- radius, [ ] quantity, ( ) percent";
	if (autocvar_ca_editormode == MODE_LIGHTEDIT)
		return "Lights: click a field to edit, click world to select, i insert, m move, +/- cycle";
	if (autocvar_ca_editormode == MODE_PARTICLEEDIT)
		return "Particles: click an effect, edit its text, middle-mouse previews at cursor";
	if (autocvar_ca_editormode == MODE_BRUSHEDIT)
		return "Brushes: SESSION-ONLY prototype (no map save) - toolbar tools, Export .map snapshot, brushedit_binds lists keys";
	return "Options: click a toggle - Tab panels - ? shortcuts - Esc closes";
};

//tab display order (spec): Entities/Terrain/Lights/Particles/Brushes/Options
static int ca_tab_modes[] = {
	MODE_ENTSEDIT, MODE_TERRAINEDIT, MODE_LIGHTEDIT,
	MODE_PARTICLEEDIT, MODE_BRUSHEDIT, MODE_OPTIONS
};
static string ca_tab_labels[] = {
	"Entities", "Terrain", "Lights", "Particles", "Brushes", "Options"
};

void() ca_draw_topbar =
{
	local float i, x, tw, th;
	local string label;
	th = ca_top_h();
	//overlay widgets were input-blocked if this frame's click is on a bar
	//(wrap_renderscene); the bars' own widgets may consume it now
	ca_input_blocked = FALSE;
	drawfill([0, 0, 0], [vidsize_x, th, 0], CA_BG, 0.95, 0);
	drawfill([0, th - 1, 0], [vidsize_x, 1, 0], CA_GOLD, 0.55, 0);
	ca_register([0, 0, 0], [vidsize_x, th, 0]);
	x = 6 * ca_scale_f;
	for (i = 0; i < ca_tab_modes.length; i++)
	{
		label = ca_tab_labels[i];
		if (ca_mode_dirty(ca_tab_modes[i]))
			label = strcat(label, " *");	//per-mode unsaved marker
		tw = stringwidth(label, FALSE, ca_font()) + 28 * ca_scale_f;
		if (ca_tab([x, 2 * ca_scale_f, 0], [tw, th - 4 * ca_scale_f, 0],
			label, autocvar_ca_editormode == ca_tab_modes[i]))
			ca_request_mode(ca_tab_modes[i]);
		x += tw + 4 * ca_scale_f;
	}
	//map name + dirty, right of the tabs; [?] pinned far right
	if (ca_any_dirty())
	{
		ca_text([x + 10 * ca_scale_f, 0, 0], th, "*UNSAVED*", CA_WARN);
		x += stringwidth("*UNSAVED*", FALSE, ca_font()) + 22 * ca_scale_f;
	}
	ca_text([x + 10 * ca_scale_f, 0, 0], th,
		ca_clip(mapname, vidsize_x - x - 70 * ca_scale_f), CA_TEXT_2);
	if (ca_button([vidsize_x - 44 * ca_scale_f, 2 * ca_scale_f, 0],
		[38 * ca_scale_f, th - 4 * ca_scale_f, 0], "?", ca_help_open, FALSE))
		ca_help_open = !ca_help_open;
	if (ca_hovered([vidsize_x - 44 * ca_scale_f, 2 * ca_scale_f, 0],
		[38 * ca_scale_f, th - 4 * ca_scale_f, 0]))
		ca_tooltip("Keyboard shortcuts (?)");
	//empty tab-bar click: consumed here, never a mode switch, never a
	//stale click for next frame's overlay widgets
	if (ca_click_pending)
	{
		if (ca_click_pos_y < th)
			ca_click_pending = FALSE;
	}
};

void() ca_draw_bottombar =
{
	local float bh, y, kind;
	local string status;
	bh = ca_bottom_h();
	y = vidsize_y - bh;
	drawfill([0, y, 0], [vidsize_x, bh, 0], CA_BG, 0.95, 0);
	drawfill([0, y, 0], [vidsize_x, 1, 0], CA_BORDER, 0.9, 0);
	ca_register([0, y, 0], [vidsize_x, bh, 0]);
	//unsaved-work warnings beat the mode hint while they are live
	if (ca_warn_kind && time < ca_warn_until)
	{
		if (ca_warn_kind == 1)
			status = strcat("Unsaved: ", ca_dirty_list(),
				" - Close/Esc again to close anyway");
		else if (ca_warn_kind == 2)
			status = "Brushes unsaved (session-only, no save yet) - click the tab again to switch";
		else
			status = strcat("Unsaved: ", ca_dirty_list(), " (kept - * on tab)");
		ca_text([10 * ca_scale_f, y, 0], bh,
			ca_clip(status, vidsize_x - 260 * ca_scale_f),
			(ca_warn_kind == 3) ? CA_WARN : CA_DANGER);
	}
	else
	{
		ca_warn_kind = 0;
		status = "";
		kind = 0;
		if (autocvar_ca_editormode == MODE_ENTSEDIT)
		{
			status = ee_bottom_status();
			kind = ee_bottom_status_kind();
		}
		else if (autocvar_ca_editormode == MODE_TERRAINEDIT)
		{
			status = ter_bottom_status();
			kind = ter_bottom_status_kind();
		}
		if (status != "")
			ca_text([10 * ca_scale_f, y, 0], bh,
				ca_clip(status, vidsize_x - 260 * ca_scale_f),
				(kind == 2) ? CA_DANGER : CA_OK);
		else
			ca_text([10 * ca_scale_f, y, 0], bh,
				ca_clip(ca_mode_hint(), vidsize_x - 260 * ca_scale_f), CA_TEXT_1);
	}
	ca_text_r([vidsize_x - 250 * ca_scale_f, y, 0],
		[240 * ca_scale_f, bh, 0], "Tab panels   ? shortcuts   RMB look", CA_TEXT_2);
	if (ca_click_pending)
	{
		if (ca_click_pos_y >= y)
			ca_click_pending = FALSE;
	}
};

static string ca_help_left[] = {
	"ENTITIES",
	"P  palette (1-9/0 pick, Esc shut)",
	"LMB select / place ghost",
	"Shift+click stamp copies",
	", / .  rotate yaw -15/+15",
	"Arrows nudge XY, PgUp/Dn Z",
	"M move to mouse, I clone",
	"G snap, Shift+G grid size",
	"Backspace x2 delete",
	"Ctrl+Z / Ctrl+Y undo/redo",
	"X export, Shift+X selected",
	"Esc cancel ghost / deselect",
	"Inspector: click field to edit",
	"Advanced: click label to rename",
	"Placed props save to placed.ent",
	"",
	"SHELL",
	"Tab  show/hide panels",
	"?    this overlay",
	"Esc  back, then close editor",
	"RMB hold: mouse look",
	"WASD move, wheel: hovered list",
	"Chat/hotbar binds are muted here",
};
static string ca_help_right[] = {
	"TERRAIN",
	"Click tool, hold LMB sculpt",
	"+/- radius, [ ] quantity",
	"( ) percent, 1-8 paint tex",
	"Holes punch, 'fill holes' closes",
	"F flicker full sections (off)",
	"Full section: tex-kill frees slot",
	"Enter applies value tools",
	"",
	"LIGHTS",
	"Click field to edit, Enter ok",
	"+/- cycle, i insert, m move",
	"@ radius to cursor, # no-shadow",
	"{ } radius -/+15, Del radius 0",
	"[ ] plane, p point light",
	"",
	"PARTICLES",
	"Click effect, edit its text",
	"Middle-mouse preview at cursor",
	"Hover set name (top) to type it",
	"Edits save with the effect set",
	"",
	"BRUSHES (session-only!)",
	"brushedit_binds lists bindings",
	"Tools: move/clone/draw/rotate,",
	"pushface/scrolltex/vertex/slice",
	"Esc cancels tool/selection",
	"No save yet: closing loses them",
};

void() ca_draw_help =
{
	local vector pos, size;
	local float i, rowh, colw;
	size = [760 * ca_scale_f, 560 * ca_scale_f, 0];
	if (size_x > vidsize_x - 40 * ca_scale_f)
		size_x = vidsize_x - 40 * ca_scale_f;
	if (size_y > vidsize_y - ca_top_h() - ca_bottom_h() - 30 * ca_scale_f)
		size_y = vidsize_y - ca_top_h() - ca_bottom_h() - 30 * ca_scale_f;
	pos = [(vidsize_x - size_x) * 0.5,
		ca_top_h() + (vidsize_y - ca_top_h() - ca_bottom_h() - size_y) * 0.5, 0];
	//modal: the whole screen is panel, clicks never reach the world.
	//Widgets drawn under the overlay were input-blocked this frame;
	//the overlay's own widgets (Close) may consume clicks.
	ca_input_blocked = FALSE;
	ca_register([0, 0, 0], vidsize);
	drawfill([0, 0, 0], vidsize, CA_BG_DARK, 0.55, 0);
	ca_panel(pos, size, "CSAddon shortcuts");
	ca_ornate_frame(pos, size);
	rowh = ca_row_h();
	colw = (size_x - 48 * ca_scale_f) * 0.5;
	for (i = 0; i < ca_help_left.length; i++)
	{
		ca_text([pos_x + 24 * ca_scale_f, pos_y + rowh + 10 * ca_scale_f + i * rowh, 0],
			rowh, ca_help_left[i],
			(ca_help_left[i] == "ENTITIES" || ca_help_left[i] == "SHELL") ? CA_GOLD : CA_TEXT_1);
	}
	for (i = 0; i < ca_help_right.length; i++)
	{
		ca_text([pos_x + 24 * ca_scale_f + colw,
			pos_y + rowh + 10 * ca_scale_f + i * rowh, 0], rowh, ca_help_right[i],
			(ca_help_right[i] == "TERRAIN" || ca_help_right[i] == "LIGHTS" ||
			ca_help_right[i] == "PARTICLES" ||
			substring(ca_help_right[i], 0, 7) == "BRUSHES") ? CA_GOLD : CA_TEXT_1);
	}
	if (ca_button([pos_x + size_x - 110 * ca_scale_f,
		pos_y + size_y - ca_btn_h() - 12 * ca_scale_f, 0],
		[92 * ca_scale_f, ca_btn_h(), 0], "Close", FALSE, FALSE))
		ca_help_open = FALSE;
	//click outside the panel closes (click was recorded before this draw)
	if (ca_click_pending)
	{
		if (!ca_in_rect(pos, size, ca_click_pos))
		{
			ca_help_open = FALSE;
			ca_click_pending = FALSE;
		}
	}
};

static void() perf_renderscene =
{
	renderscene();
};

/*the renderscene builtin in the parent progs is redirected to here*/
void() wrap_renderscene =
{
	ca_shell_gate();	//clamp mode, clean up if either cvar went off

	if (ca_checksave)
	{
		if (ca_checksave(autocvar_ca_show?autocvar_ca_editormode:0))
		{
			ca_checksave = __NULL__;
			localcmd("changelevel . .\n");
		}
	}

	vidsize = getproperty(VF_SCREENVSIZE);

	/*inactive? then show nothing (developer view, no HUD - cl_main.qc)*/
	if (!autocvar_ca_show)
	{
		mousefar = unproject((vidsize*0.5) + '0 0 8192');
		mousenear = unproject(vidsize*0.5);

		renderscene();

		if (releasedmouse)
		{	//remove the cursor if we activated it
			releasedmouse = FALSE;
			setcursormode(FALSE);
		}
		mousedown = 0;
		return;
	}

	if (mousedown == 2)
	{	//RMB re-enables mlook
		if (releasedmouse)
		{
			releasedmouse = FALSE;
			setcursormode(FALSE);
		}
	}
	else
	{
		if (FALSE == getcursormode(FALSE))
		{	//only release it again if it should be released.
			setcursormode(TRUE);
			releasedmouse = TRUE;
		}
	}

	/*hide hud and crosshair*/
	setproperty(VF_DRAWENGINESBAR, 0);
	setproperty(VF_DRAWCROSSHAIR, 0);

	vector mn = (vector)getproperty(VF_MIN);
	vector sz = (vector)getproperty(VF_SIZE);
	if (curmousepos_x >= mn_x && curmousepos_x <= mn_x+sz_x && curmousepos_y >= mn_y && curmousepos_y <= mn_y+sz_y)
	{
		mousefar = unproject(curmousepos + '0 0 8192');
		mousenear = unproject(curmousepos);
	}

	if (autocvar_ca_editormode == MODE_LIGHTEDIT)
		editor_lights_addentities();
	else if (autocvar_ca_editormode == MODE_ENTSEDIT)
		editor_ents_addentities();
	else if (autocvar_ca_editormode == MODE_TERRAINEDIT)
		editor_terrain_addentities(curmousepos);
	else if (autocvar_ca_editormode == MODE_BRUSHEDIT)
		editor_brushes_addentities(curmousepos);

	perf_renderscene();

	ca_ui_begin();
	//a click on the shell bars must not be eaten by an overlay widget
	//drawn underneath them (empty tab-bar click, Options Close, ...);
	//ca_draw_topbar unblocks for the bars' own widgets
	if (ca_click_pending)
	{
		if (ca_click_pos_y < ca_top_h())
			ca_input_blocked = TRUE;
		if (ca_click_pos_y >= vidsize_y - ca_bottom_h())
			ca_input_blocked = TRUE;
	}
	if (ca_panels_visible)
	{
		if (autocvar_ca_editormode == MODE_OPTIONS)
			editor_options_overlay(curmousepos);
		else if (autocvar_ca_editormode == MODE_LIGHTEDIT)
			editor_lights_overlay(curmousepos);
		else if (autocvar_ca_editormode == MODE_PARTICLEEDIT)
			editor_particles_overlay(curmousepos);
		else if (autocvar_ca_editormode == MODE_TERRAINEDIT)
			editor_terrain_overlay(curmousepos);
		else if (autocvar_ca_editormode == MODE_ENTSEDIT)
			editor_ents_overlay(curmousepos);
		else if (autocvar_ca_editormode == MODE_BRUSHEDIT)
			editor_brushes_overlay(curmousepos);
	}
	else if (autocvar_ca_editormode == MODE_ENTSEDIT)
		editor_ents_overlay(curmousepos);	//ghost banner only, panels hidden
	else if (autocvar_ca_editormode == MODE_TERRAINEDIT)
		editor_terrain_overlay(curmousepos);	//sculpting continues, list hidden
	else if (autocvar_ca_editormode == MODE_BRUSHEDIT)
		editor_brushes_overlay(curmousepos);	//vertex hover state lives in overlay
	ca_draw_topbar();
	ca_draw_bottombar();
	if (ca_help_open)
		ca_draw_help();
	ca_ui_end();

	drawcharacter(curmousepos - '4 4', '+', '8 8', '1 1 1', 1);
};

//Binds allowed through to the engine while the editor is open (see header):
//movement so you can fly the camera, +voip, console, screenshot. Everything
//else unclaimed is consumed - no hotbar/attack/jump/menu/chat leaks.
float(float key) ca_pass_bind =
{
	local string bind;
	bind = getkeybind(key);
	if (bind == "+forward" || bind == "+back")
		return TRUE;
	if (bind == "+moveleft" || bind == "+moveright")
		return TRUE;
	if (bind == "+moveup" || bind == "+movedown")
		return TRUE;
	if (bind == "+left" || bind == "+right")
		return TRUE;
	if (bind == "+lookup" || bind == "+lookdown")
		return TRUE;
	if (bind == "+voip" || bind == "toggleconsole" || bind == "screenshot")
		return TRUE;
	return FALSE;
};

var float(float,float,float,float) orig_input_event = __NULL__;
float (float event, float parama, float paramb, float devid) wrap_InputEvent =
{
	if (event == IE_KEYDOWN || event == IE_KEYUP)
	{
		if (parama == K_RSHIFT || parama == K_LSHIFT)
			shiftdown = (event == IE_KEYDOWN);
		if (parama == K_RCTRL || parama == K_LCTRL)
			ctrldown = (event == IE_KEYDOWN);
		if (parama == K_RALT || parama == K_LALT)
			altdown = (event == IE_KEYDOWN);
	}
	if (autocvar_ca_show)
	{
		if (event == IE_KEYDOWN)
		{
			//--- shell keys first (unless typing into a text field) ---
			if (paramb == '?')
			{
				if (!ca_typing_context())
				{
					ca_help_open = !ca_help_open;
					ca_click_pending = FALSE;
					return TRUE;
				}
			}
			if (ca_help_open)
			{
				if (parama == K_ESCAPE)
				{
					ca_help_open = FALSE;
					return TRUE;
				}
				if (parama == K_MOUSE1)
				{
					ca_ui_mouse_down(curmousepos);
					return TRUE;	//modal: widget/close logic in overlay
				}
				if (parama == K_MOUSE2)
				{
					mousedown = 2;
					return TRUE;
				}
				return TRUE;	//modal: swallow everything else (incl. MMB/wheel/WASD)
			}
			if (parama == K_TAB)
			{
				if (ca_search_focus >= 0)
				{
					ca_search_focus = -1;
					return TRUE;
				}
				if (!ca_typing_context())
				{
					ca_panels_visible = !ca_panels_visible;
					return TRUE;
				}
				//typing: fall through to the mode handler
			}
			//search typing beats mode hotkeys (Esc/Enter end the search)
			if (ca_search_focus >= 0)
			{
				if (parama != K_MOUSE1)
				{
					if (parama != K_MOUSE2)
					{
						if (ca_ui_key(parama, paramb))
							return TRUE;
					}
				}
			}
			if (parama == K_MOUSE1)
			{
				ca_ui_mouse_down(curmousepos);
				//panel clicks never fall through to the world: widgets
				//consume the recorded click on the next drawn frame
				if (ca_over_panel(curmousepos))
					return TRUE;
				//world click: no widget may eat it next frame (this is
				//what let a click above the Options menu hit Close)
				ca_click_pending = FALSE;
				if (ca_search_focus >= 0)
					ca_search_focus = -1;
				if (!ca_panels_visible)
				{
					//legacy panel UIs are hidden: their click regions
					//must not act invisibly (terrain sculpt still works
					//via mousedown in its overlay)
					if (autocvar_ca_editormode == MODE_OPTIONS)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_ca_editormode == MODE_LIGHTEDIT)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_ca_editormode == MODE_TERRAINEDIT)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_ca_editormode == MODE_PARTICLEEDIT)
					{
						mousedown = 1;
						return TRUE;
					}
				}
			}
			if (parama == K_MWHEELUP || parama == K_MWHEELDOWN)
			{
				if (ca_over_panel(curmousepos))
				{
					ca_ui_wheel((parama == K_MWHEELUP) ? -1 : 1);
					return TRUE;
				}
				//world wheel: mode handler may claim it below, else the
				//shell consumes it (no weapon/hotbar switch leak)
			}
			if (autocvar_ca_editormode == MODE_OPTIONS)
			{
				if (editor_options_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_ca_editormode == MODE_LIGHTEDIT)
			{
				if (editor_lights_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_ca_editormode == MODE_PARTICLEEDIT)
			{
				if (editor_particles_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_ca_editormode == MODE_TERRAINEDIT)
			{
				if (editor_terrain_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_ca_editormode == MODE_BRUSHEDIT)
			{
				if (editor_brushes_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_ca_editormode == MODE_ENTSEDIT)
			{
				if (editor_ents_key(parama, paramb, curmousepos))
					return TRUE;
			}
			//--- unclaimed by the mode: shell decides ---
			if (parama == K_MOUSE1)
			{
				mousedown = 1;
				return TRUE;
			}
			if (parama == K_MOUSE2)
			{
				mousedown = 2;
				return TRUE;
			}
			if (parama >= K_MOUSE3)
			{
				if (parama <= K_MOUSE10)
					return TRUE;	//MMB etc: particles claims its own above
			}
			if (parama == K_MWHEELUP || parama == K_MWHEELDOWN)
				return TRUE;
			if (parama == K_ESCAPE)
			{
				//help/search/mode-cancel already had their chance above;
				//a mode still typing (lights field, particle set name)
				//keeps Esc as its cancel layer instead of closing
				if (!ca_typing_context())
					ca_request_close();
				return TRUE;
			}
			if (!ca_typing_context())
			{
				if (ca_pass_bind(parama))
					return FALSE;	//movement/+voip/console: engine bind runs
			}
			return TRUE;	//consume: game binds stay muted in the editor
		}
		else if (event == IE_KEYUP)
		{
			if (parama == K_MOUSE1)
				ca_ui_mouse_up();
			if (mousedown > 0)
			{
				if (parama == K_MOUSE1 - 1 + mousedown)
					mousedown = FALSE;
			}
			//releases of pass-through binds must reach the engine or
			//movement/+voip sticks on; everything else stays consumed
			if (ca_pass_bind(parama))
				return FALSE;
			return TRUE;
		}
		else if (event == IE_MOUSEDELTA)
		{
			if (mousedown == 2)
				return FALSE;	//RMB held: engine mouse-look
			originalmousepos = curmousepos;
			curmousepos_x += parama;
			curmousepos_y += paramb;
			mousediff = curmousepos - originalmousepos;
			if (curmousepos_x < 0)
				curmousepos_x = 0;
			if (curmousepos_y < 0)
				curmousepos_y = 0;
			if (curmousepos_x > vidsize_x)
				curmousepos_x = vidsize_x;
			if (curmousepos_y > vidsize_y)
				curmousepos_y = vidsize_y;
			return TRUE;
		}
		else if (event == IE_MOUSEABS)
		{
			curmousepos_x = parama;
			curmousepos_y = paramb;
			if (mousedown == 2)
				return FALSE;
			return TRUE;
		}
	}

	if (orig_input_event)
		return orig_input_event(event, parama, paramb, devid);
	return FALSE;
};

void(float mask) wrap_addentities =
{
	mask = mask | MASK_ENGINE | MASK_VIEWMODEL;
	addentities(mask);
};

//One-time shell setup. Merged progs: CSQC_Init (cl_main.qc) calls this -
//the old addon init() below is never called by the engine any more, which
//is why the *_editor aliases and brush commands silently did not exist.
//Aliases set developer AND ca_show (both are required, see header).
void() ca_shell_init =
{
	if (ca_shell_inited)
		return;
	ca_shell_inited = TRUE;
	csfixups();
	ca_clamp_mode();
	localcmd(sprintf("alias rtlight_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_LIGHTEDIT));
	localcmd(sprintf("alias terrain_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_TERRAINEDIT));
	localcmd(sprintf("alias r_part_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_PARTICLEEDIT));
	localcmd(sprintf("alias entities_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_ENTSEDIT));
	localcmd(sprintf("alias brushes_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_BRUSHEDIT));
	localcmd(sprintf("alias options_editor \"developer 1; ca_show 1; ca_editormode %g\"\n", MODE_OPTIONS));
	localcmd("alias ca_close \"ca_show 0; developer 0\"\n");

	//brush editor needs some commands for easier binds.
	editor_brushes_registercommands();
};

void(float prevprogs) init =
{
	if (prevprogs >= 0)
	{
		/*its easy to wrap a builtin*/
		externset(0, wrap_renderscene, "renderscene");
		externset(0, wrap_addentities, "addentities");

		/*wrap the parent's input event function*/
		orig_input_event = (float(float, float, float, float))externvalue(0, "CSQC_InputEvent");
		externset(0, wrap_InputEvent, "CSQC_InputEvent");
	}
	ca_shell_init();
};

//End of the editor: drop the csfixups.qc macro aliases so every file
//included after this one (cl_sui.qc onward) uses the real self/trace_*
//globals, not the editor shims. strzone/strunzone deliberately stay
//macro'd (strcat/no-op): the whole client was built and tested with
//persistent temp strings, and switching later files to the deprecated
//real builtin changes string lifetime semantics client-wide for no gain.
#undef trace_endpos
#undef trace_plane_normal
#undef trace_ent
#undef self
#undef isnull
#undef notnull
