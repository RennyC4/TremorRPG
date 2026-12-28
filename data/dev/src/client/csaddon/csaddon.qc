// csaddon.qc - CSAddon shell: mode tabs, top/bottom bars, ? help overlay,
// Options panel, input routing and developer/tremor_ca_show gating.
// Included LAST of the csaddon files (see cl_progs.src); mode overlays and
// key handlers live in editor_*.qc, widgets in ca_ui.qc (API frozen).
//
// Gating design (one switch, two cvars):
//   editor open  <=>  developer > 0 AND tremor_ca_show != 0.
//   developer alone = engine debug view, no HUD, no shell (cl_main.qc).
//   tremor_ca_show alone = nothing, except a fresh tremor_ca_show 0->1 edge
//   turns developer back on once (so `tremor_ca_show 1` / a toggle key works
//   after Close cleared both); setting developer 0 still closes while it stays 1.
// The *_editor aliases set BOTH; Close / Esc-close clear BOTH so the game
// HUD comes back. Toggling either off runs ca_shell_cleanup() exactly once
// (cursor restored, help/search/drag/mouse state dropped; dirty flags and
// per-mode state are deliberately kept - unsaved work is never silently
// discarded or marked saved).
//
// Input design: editor open = cursor mode. RMB hold = mouse look. Movement
// binds (+forward/+back/+moveleft/+moveright/+moveup/+movedown/+left/
// +right/+lookup/+lookdown), +voip, toggleconsole/screenshot and editor
// toggle/close binds (ca_editor_bind) pass through to the engine so you can
// fly around while editing and close with a toggle key; every other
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
// Stage 3: Playtest (top bar / Options, F9 return), terrain autosave
// tick, and the Options Backups list live here; stamps/autosave logic
// is in editor_terrain.qc, the playtest ack arrives via editor_ents.qc.
//
//FIXME: slice tool is a bit shite and has no way to change points 1+2, only the last one can be freely changed.

var float autocvar_tremor_ca_show = 0;
var float autocvar_tremor_ca_editormode = MODE_LIGHTEDIT;

var vector vidsize = '640 480 0';	//sole definition (ca_ui.qc declares it)
//curmousepos/mousedown/shiftdown/ctrldown/altdown/mousenear/mousefar are
//owned by csfixups.qc - do not redeclare them here.
vector mousediff;
vector originalmousepos;
float releasedmouse;

//--- shell state ---
float ca_shell_active;		//editor was open at the last ca_shell_gate()
float ca_shell_inited;		//ca_shell_init() ran (aliases/commands registered)
float ca_show_dev_latched;	//tremor_ca_show already seen on: auto-developer runs once per 0->1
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
	localcmd("tremor_ca_show 0\ndeveloper 0\n");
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
	if (mode == autocvar_tremor_ca_editormode)
		return;
	if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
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
	if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
	{
		ee_finish_edit();	//commit any buffered inspector edit before leaving
		editor_ents_mouse_cancel();	//no box/scatter drag survives the switch
	}
	if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
		editor_terrain_cancel_stamp();	//armed stamp/confirm/flicker do not follow modes
	ca_switch_armed_mode = -1;
	ca_close_armed_until = 0;
	ca_search_focus = -1;
	ca_click_pending = FALSE;	//no stale click into the new mode's panel
	cvar_set("tremor_ca_editormode", ftos(mode));
	if (ca_any_dirty())
		ca_warn(3);	//info: unsaved work kept, see * on tabs
};

//--- playtest (Stage 3): throwaway character at the editor camera ---
//Flow: snapshot mode/camera -> sendevent PlaytestSpawn -> wait for the
//CSQC_PLAYTEST ack (ee_parse_playtest forwards here) -> only then hide
//the editor (tremor_ca_show 0, developer 0). Return (F9 or ca_playtest_return)
//sends PlaytestEnd; its ack restores developer 1, tremor_ca_show 1, the mode
//and the camera. developer goes back to 1 BEFORE PlaytestEnd is sent
//because the server gate refuses PlaytestEnd at developer 0 (listen
//server shares the cvar); tremor_ca_show stays 0 until the ack, so the editor
//never flashes over the playtest body. Caveats: the developer clock
//is pinned at noon, so playtest starts at noon; the throwaway has no
//regen skills invested (base regen only) and is never saved.
float ca_pt_state;	//0 idle, 1 waiting spawn ack, 2 active, 3 waiting end ack
float ca_pt_mode;
vector ca_pt_org;
vector ca_pt_ang;
float ca_pt_deadline;
float ca_pt_dirty_arm;
string ca_pt_status;
float ca_pt_status_until;

void(string msg) ca_pt_say =
{
	ca_pt_status = msg;
	ca_pt_status_until = time + 8;
	print(strcat(msg, "\n"));
};
void() ca_playtest_start =
{
	if (ca_pt_state == 1 || ca_pt_state == 3)
	{
		ca_pt_say("Playtest: waiting for the server ack - try again in a moment.");
		return;
	}
	if (ca_pt_state == 2)
	{
		ca_pt_say("Playtest already active: F9 or ca_playtest_return returns to the editor.");
		return;
	}
	if (ca_any_dirty())
	{
		if (time >= ca_pt_dirty_arm)
		{
			ca_pt_dirty_arm = time + 5;
			ca_pt_say(sprintf("Unsaved: %s - Playtest again within 5s to playtest anyway (work is kept, not saved). Clock starts at noon, throwaway has no regen skills.", ca_dirty_list()));
			return;
		}
	}
	ca_pt_dirty_arm = 0;
	ca_pt_mode = autocvar_tremor_ca_editormode;
	ca_pt_org = getproperty(VF_ORIGIN);
	ca_pt_ang = getproperty(VF_ANGLES);
	ca_pt_state = 1;
	ca_pt_deadline = time + 5;
	sendevent("PlaytestSpawn", "vf", ca_pt_org, ca_pt_ang_y);
	ca_pt_say(sprintf("Playtest: spawning throwaway at camera %g %g (server traces to ground; fly within 512u of it). Noon start, no regen skills, never saved.", ca_pt_org_x, ca_pt_org_y));
};
void() ca_playtest_return_cmd =
{
	if (ca_pt_state == 0)
	{
		print("ca_playtest_return: not in playtest (Playtest button in the editor top bar / Options starts one).\n");
		return;
	}
	if (ca_pt_state == 1 || ca_pt_state == 3)
	{
		print("ca_playtest_return: waiting for the server ack.\n");
		return;
	}
	ca_pt_state = 3;
	ca_pt_deadline = time + 5;
	localcmd("developer 1\n");	//server gate: PlaytestEnd refused at developer 0
	sendevent("PlaytestEnd", "");
	print("Playtest: ending, returning to the editor...\n");
};
//CSQC_PLAYTEST ack, forwarded by ee_parse_playtest (editor_ents.qc)
void(float state, string msg, vector org, float yaw) ca_playtest_ack =
{
	if (state)
	{
		//state 0 here = the spawn ack arrived after the 5s timeout
		//reset us: the server body IS playtesting, so adopt it rather
		//than leaving the editor open over a live throwaway character
		if (ca_pt_state == 1 || ca_pt_state == 0)
		{
			ca_pt_state = 2;
			localcmd("tremor_ca_show 0\ndeveloper 0\n");
			ca_shell_active = FALSE;
			ca_shell_cleanup();
			cprint("Playtest: throwaway character (never saved)\nF9 or ca_playtest_return = back to editor\nClock starts at noon, no regen skills");
			print("Playtest active. Return: F9 or ca_playtest_return in console. Caveats: clock starts at noon (developer pin), throwaway has no regen skills invested.\n");
		}
		else
			print(strcat("Playtest ack (spawned): ", msg, "\n"));
		return;
	}
	//state 0: refused spawn, or ended / refused end
	if (ca_pt_state == 1)
	{
		ca_pt_state = 0;
		ca_pt_say(strcat("Playtest refused: ", msg, " (editor unchanged)"));
		return;
	}
	if (ca_pt_state == 3 || ca_pt_state == 2)
	{
		//ended (or server says not in playtest: body already restored)
		ca_pt_state = 0;
		localcmd(sprintf("developer 1\ntremor_ca_show 1\ntremor_ca_editormode %g\n", ca_pt_mode));
		setviewprop(VF_ORIGIN, ca_pt_org);
		setviewprop(VF_ANGLES, ca_pt_ang);
		sendevent("EditorTeleport", "vv", ca_pt_org, ca_pt_ang);
		ca_pt_say(strcat(msg, " - editor restored (mode/camera as before playtest)."));
		return;
	}
	if (msg != "")
		print(strcat("Playtest: ", msg, "\n"));
};
void() ca_playtest_tick =
{
	if (ca_pt_state == 1)
	{
		if (time > ca_pt_deadline)
		{
			ca_pt_state = 0;
			ca_pt_say("Playtest: no server ack in 5s (server developer must be > 0, overworld only). Editor unchanged.");
		}
	}
	else if (ca_pt_state == 3)
	{
		if (time > ca_pt_deadline)
		{
			ca_pt_state = 2;
			localcmd("developer 0\n");
			cprint("Playtest end not acked - still playtesting\nF9 or ca_playtest_return to retry");
			print("Playtest: end ack timed out, still in playtest. Retry with F9 / ca_playtest_return.\n");
		}
	}
};
string() ca_playtest_label =
{
	if (ca_pt_state == 1)
		return "Playtest...";
	if (ca_pt_state == 2)
		return "Playtest (F9 back)";
	if (ca_pt_state == 3)
		return "Ending...";
	return "Playtest";
};
#define CA_PLAYTEST_TIP "Spawn a throwaway character at the camera (never saved) and hide the editor. F9 / ca_playtest_return comes back. Caveats: clock starts at noon (developer pin), no regen skills invested, overworld + local server only, camera must be within 512u of ground."

//--- Options Backups list (Stage 3): shared editor_backups/index.txt ---
//Rows are "<name> <rev> <count> <sha256>" (placed-* from sv_placed.qc,
//terrain-* from editor_terrain.qc snapshot). Placed Restore sends
//PlaceRestore; terrain Stage copies blocks to restore_pending/ for a
//manual copy over maps/world (QC sandbox cannot write there).
#define CA_BK_MAX 40
string ca_bk_name[CA_BK_MAX];
float ca_bk_rev[CA_BK_MAX];
float ca_bk_count[CA_BK_MAX];
string ca_bk_sha[CA_BK_MAX];
float ca_bk_n;
float ca_bk_loaded;
float ca_bk_scroll;
string ca_bk_arm_name;
float ca_bk_arm_until;
string ca_bk_staged;
float ca_bk_reload_arm;

void() ca_backups_load =
{
	local filestream fh;
	local string line;
	local float total;
	local float skip;
	local float seen;
	ca_bk_n = 0;
	ca_bk_loaded = TRUE;
	//two passes: the manifest is append-ordered, so keep the NEWEST
	//CA_BK_MAX rows (keeping the first 40 hid every recent backup
	//once placed rows accumulated past the cap)
	total = 0;
	fh = fopen("editor_backups/index.txt", FILE_READ);
	if (fh < 0)
		return;
	for (;;)
	{
		line = fgets(fh);
		if (!line)
			break;
		if (tokenize(line) >= 4)
			total += 1;
	}
	fclose(fh);
	skip = total - CA_BK_MAX;
	if (skip < 0)
		skip = 0;
	seen = 0;
	fh = fopen("editor_backups/index.txt", FILE_READ);
	if (fh < 0)
		return;
	for (;;)
	{
		line = fgets(fh);
		if (!line)
			break;
		if (tokenize(line) < 4)
			continue;
		seen += 1;
		if (seen <= skip)
			continue;
		if (ca_bk_n >= CA_BK_MAX)
			continue;
		ca_bk_name[ca_bk_n] = strzone(argv(0));
		ca_bk_rev[ca_bk_n] = stof(argv(1));
		ca_bk_count[ca_bk_n] = stof(argv(2));
		ca_bk_sha[ca_bk_n] = strzone(argv(3));
		ca_bk_n += 1;
	}
	fclose(fh);
};
//stage a terrain backup into editor_backups/restore_pending/
void(string name) ca_backups_stage =
{
	local filestream fh;
	local string line;
	local string list;
	local float copied;
	local float failed;
	copied = 0;
	failed = 0;
	//verify the source FIRST: a failed stage must not destroy a
	//previous good staging. Read its block list up front.
	if (strstrofs(name, "/", 0) >= 0 || strstrofs(name, "..", 0) >= 0)
	{
		ca_pt_say(sprintf("Stage failed: bad backup name %s.", name));
		return;
	}
	list = "";
	fh = fopen(strcat("editor_backups/", name, "/blocks.txt"), FILE_READ);
	if (fh < 0)
	{
		ca_pt_say(sprintf("Stage failed: no blocks.txt in backup %s (cannot list its blocks). Previous staging kept.", name));
		return;
	}
	for (;;)
	{
		line = fgets(fh);
		if (!line)
			break;
		if (line == "")
			continue;
		if (!ter_block_name_ok(line))
		{
			failed += 1;
			continue;
		}
		list = strcat(list, line, "\n");
	}
	fclose(fh);
	if (list == "")
	{
		ca_pt_say(sprintf("Stage failed: backup %s lists no valid blocks. Previous staging kept.", name));
		return;
	}
	//clear any previous staging so restore_pending holds exactly this set
	fh = fopen("editor_backups/restore_pending/blocks.txt", FILE_READ);
	if (fh >= 0)
	{
		for (;;)
		{
			line = fgets(fh);
			if (!line)
				break;
			if (ter_block_name_ok(line))
				fremove(strcat("editor_backups/restore_pending/", line));
		}
		fclose(fh);
		fremove("editor_backups/restore_pending/blocks.txt");
	}
	ca_bk_staged = "";
	//copy each block with the verified fread/fwrite copy (never
	//fcopy: it truncates the source backup). Walk the list string.
	{
		local float pos;
		local float nl;
		pos = 0;
		while (pos < strlen(list))
		{
			nl = strstrofs(list, "\n", pos);
			if (nl < 0)
				break;
			line = substring(list, pos, nl - pos);
			pos = nl + 1;
			if (ter_copy_file(strcat("editor_backups/", name, "/", line),
				strcat("editor_backups/restore_pending/", line)))
				copied += 1;
			else
				failed += 1;
		}
	}
	if (failed || copied == 0)
	{
		//incomplete staging is NOT a restore set: no blocks.txt, no
		//"staged" claim - copying this over maps/world and deleting
		//the rest would lose terrain
		fremove("editor_backups/restore_pending/blocks.txt");
		ca_pt_say(sprintf("Stage INCOMPLETE: %g copied, %g FAILED from %s. Do NOT apply restore_pending - it is not a complete set.", copied, failed, name));
		print(sprintf("Terrain restore staging incomplete: %s (%g copied, %g failed). restore_pending has no blocks.txt and must not be applied.\n", name, copied, failed));
		return;
	}
	if (!ter_copy_file(strcat("editor_backups/", name, "/blocks.txt"),
		"editor_backups/restore_pending/blocks.txt"))
	{
		ca_pt_say(sprintf("Stage failed: blocks copied but blocks.txt could not be staged from %s. Do NOT apply restore_pending.", name));
		return;
	}
	ca_bk_staged = name;
	print(sprintf("Terrain restore staged: %s (%g block(s)) -> data/data/editor_backups/restore_pending/\n", name, copied));
	print("To apply: 1) Save or discard current terrain edits. 2) Copy restore_pending/block_*.hms over data/maps/world/ (replace same-named loose blocks; delete loose block_*.hms in maps/world that are NOT in restore_pending). 3) Back in the editor press Reload terrain below (or restart the map). QC cannot write maps/world directly (fopen sandbox), so step 2 is manual.\n");
	ca_pt_say(sprintf("Staged %s (%g blocks) to editor_backups/restore_pending/ - copy block_*.hms over data/maps/world/, delete loose blocks not in restore_pending, then Reload terrain. Full steps in console.", name, copied));
};
void(string name) ca_backups_action =
{
	local float terrain;
	terrain = substring(name, 0, 8) == "terrain-";
	//two-press confirm, naming dirty work that a restore would strand
	if (ca_bk_arm_name != name || time >= ca_bk_arm_until)
	{
		ca_bk_arm_name = name;
		ca_bk_arm_until = time + 5;
		if (terrain)
		{
			if (editor_terrain_dirty)
				ca_pt_say(sprintf("Terrain *UNSAVED*: press Stage again within 5s to stage %s anyway (staging does not touch live terrain; applying it will replace saved blocks).", name));
			else
				ca_pt_say(sprintf("Press Stage again within 5s to stage %s into restore_pending/.", name));
		}
		else
		{
			if (editor_ents_dirty)
				ca_pt_say(sprintf("Entities *UNSAVED*: press Restore again within 5s - %s replaces the live placed set (server snapshots current first).", name));
			else
				ca_pt_say(sprintf("Press Restore again within 5s: %s replaces the live placed set (server snapshots current first).", name));
		}
		return;
	}
	ca_bk_arm_name = "";
	if (terrain)
		ca_backups_stage(name);
	else
	{
		sendevent("PlaceRestore", "s", name);
		ca_pt_say(sprintf("Restore sent: %s (server snapshots current placed set first; Refresh list to see it).", name));
	}
};

//Drop every piece of transient shell input state. Called once when the
//editor closes by ANY route (Close, Esc, tremor_ca_show 0, developer 0).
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
	editor_ents_mouse_cancel();
	ca_warn_kind = 0;
	ter_grass_preview_clear();	//grass preview never leaks into play
	editor_terrain_cancel_stamp();	//armed stamp never survives closing
	ca_close_armed_until = 0;
	ca_switch_armed_mode = -1;
	ca_bk_arm_name = "";
	ca_bk_reload_arm = 0;
	if (releasedmouse)
	{
		releasedmouse = FALSE;
		setcursormode(FALSE);	//hand the mouse back to mouselook
	}
};

//tremor_ca_editormode is archived, so an old config can hold a renumbered value:
//modes were renumbered when cam/menu went away and old 6 was Entities.
//Anything else invalid (negative, fractional, huge) lands on Options,
//which cannot edit anything by accident.
void() ca_clamp_mode =
{
	local float m;
	m = autocvar_tremor_ca_editormode;
	if (m == 6)
	{
		cvar_set("tremor_ca_editormode", ftos(MODE_ENTSEDIT));
		return;
	}
	if (m < 0 || m >= MODE_COUNT || m != floor(m))
		cvar_set("tremor_ca_editormode", ftos(MODE_OPTIONS));
};

//Per-frame gate, called from CSQC_UpdateView (cl_main.qc) before the
//developer branch and from wrap_renderscene. Detects either cvar going
//off and cleans up exactly once; also keeps the mode clamped.
void() ca_shell_gate =
{
	ca_clamp_mode();
	if (autocvar_tremor_ca_show && !Dev_Server())
	{
		print("The editor only works in a game you host yourself: this server would refuse every change.\n");
		cvar_set("tremor_ca_show", "0");
		if (cvar("developer") > 0)
			cvar_set("developer", "0"); // the editor aliases set both
		ca_show_dev_latched = FALSE;
	}
	else if (autocvar_tremor_ca_show)
	{
		//A fresh tremor_ca_show on-edge is enough to reopen the editor:
		//Close/Esc clear both cvars, and a key can be bound to just
		//`toggle tremor_ca_show`. Only force developer once per on-edge, so
		//setting developer 0 still closes the editor while show stays on.
		if (!ca_show_dev_latched)
		{
			ca_show_dev_latched = TRUE;
			if (cvar("developer") <= 0)
				cvar_set("developer", "1");
		}
		if (Dev_Mode())
		{
			ca_shell_active = TRUE;
			return;
		}
	}
	else
		ca_show_dev_latched = FALSE;
	if (ca_shell_active)
	{
		ca_shell_active = FALSE;
		ca_shell_cleanup();
	}
};
float() ca_editor_open =
{
	if (!Dev_Mode())
		return FALSE;
	return autocvar_tremor_ca_show != 0;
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
	local float y, w, rowh, h, list_h, i, idx, yy;
	local vector spos, ssize;
	local string label;
	if (!ca_bk_loaded)
		ca_backups_load();
	w = 520 * ca_scale_f;
	if (w > vidsize_x - 16 * ca_scale_f)
		w = vidsize_x - 16 * ca_scale_f;
	rowh = ca_btn_h() + 6 * ca_scale_f;
	y = ca_top_h() + 8 * ca_scale_f;
	h = vidsize_y - ca_top_h() - ca_bottom_h() - 16 * ca_scale_f;
	ca_panel([8 * ca_scale_f, y, 0], [w, h, 0], "Options");
	y += ca_row_h() + 8 * ca_scale_f;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0],
		"Noclip (fly through world)", ca_opt_noclip_state()))
	{
		ca_opt_noclip = !ca_opt_noclip_state();
		localcmd("noclip\n");
	}
	y += rowh;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0],
		"Notarget (monsters ignore you)", ca_opt_notarget))
	{
		ca_opt_notarget = !ca_opt_notarget;
		localcmd("notarget\n");
	}
	y += rowh;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0],
		"Fullbright (r_fullbright)", cvar("r_fullbright") != 0))
		localcmd("toggle r_fullbright\n");
	y += rowh;
	if (ca_toggle([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0],
		"Terrain autosave (dirty + 120s idle, snapshot first)",
		autocvar_tremor_ca_terrain_autosave))
	{
		cvar_set("tremor_ca_terrain_autosave", autocvar_tremor_ca_terrain_autosave ? "0" : "1");
		ca_pt_say(sprintf("Terrain autosave %s (tremor_ca_terrain_autosave). Autosave snapshots loose blocks to editor_backups/ before saving.", autocvar_tremor_ca_terrain_autosave ? "OFF" : "ON"));
	}
	if (ca_hovered([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0]))
		ca_tooltip("Autosave dirty terrain after 120s without an edit: snapshots maps/world/block_*.hms to editor_backups/terrain-<ts>/ first, then saves. Manual Save snapshots if the last snapshot is over 300s old. tremor_ca_terrain_autosave persists.");
	y += rowh;
	if (ca_button([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0],
		ca_any_dirty() ? "Playtest at camera (unsaved work!)" : "Playtest at camera",
		ca_pt_state != 0, ca_any_dirty()))
		ca_playtest_start();
	if (ca_hovered([16 * ca_scale_f, y, 0], [w - 32 * ca_scale_f, ca_btn_h(), 0]))
		ca_tooltip(CA_PLAYTEST_TIP);
	y += rowh;
	if (ca_button([16 * ca_scale_f, y, 0], [(w - 38 * ca_scale_f) * 0.5, ca_btn_h(), 0],
		"Brush Editor Bindings (console)", FALSE, FALSE))
		localcmd("brushedit_binds\n");
	if (ca_button([16 * ca_scale_f + (w - 32 * ca_scale_f) * 0.5 + 6 * ca_scale_f, y, 0],
		[(w - 38 * ca_scale_f) * 0.5, ca_btn_h(), 0],
		ca_any_dirty() ? "Close Editor (unsaved!)" : "Close Editor",
		FALSE, ca_any_dirty()))
		ca_request_close();
	y += rowh + 4 * ca_scale_f;
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		ca_clip(strcat("Unsaved: ", ca_dirty_list(),
			"  (brushes session-only; other modes keep work when closed)"),
			w - 32 * ca_scale_f),
		ca_any_dirty() ? CA_WARN : CA_TEXT_2);
	y += ca_row_h();
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Keys: Tab panels - ? shortcuts - Esc back/close - F9 playtest return", CA_TEXT_1);
	y += ca_row_h() + 6 * ca_scale_f;
	//--- Backups: manifest rows, newest first ---
	ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
		"Backups (editor_backups/index.txt)", CA_GOLD);
	if (ca_button([w - 8 * ca_scale_f - 92 * ca_scale_f, y, 0],
		[92 * ca_scale_f, ca_btn_h(), 0], "Refresh list", FALSE, FALSE))
	{
		ca_backups_load();
		ca_bk_scroll = 0;
		ca_pt_say(sprintf("Backups list refreshed: %g row(s).", ca_bk_n));
	}
	y += ca_row_h() + 2 * ca_scale_f;
	list_h = (ca_top_h() + 8 * ca_scale_f + h) - y - 3 * ca_row_h() - rowh - 14 * ca_scale_f;
	if (list_h < 3 * rowh)
		list_h = 3 * rowh;
	spos = [12 * ca_scale_f, y, 0];
	ssize = [w - 24 * ca_scale_f, list_h, 0];
	if (ca_bk_n == 0)
		ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
			"No backups yet: placed saves and terrain saves snapshot here.", CA_TEXT_2);
	ca_list_begin("cabackups", spos, ssize, ca_bk_n * rowh, ca_bk_scroll);
	yy = spos_y - ca_bk_scroll;
	for (i = 0; i < ca_bk_n; i++)
	{
		idx = ca_bk_n - 1 - i;	//newest first
		if (yy + ca_btn_h() >= spos_y && yy <= spos_y + ssize_y)
		{
			label = sprintf("%s  r%g  n%g  %s", ca_bk_name[idx],
				ca_bk_rev[idx], ca_bk_count[idx],
				substring(ca_bk_sha[idx], 0, 8));
			ca_text([16 * ca_scale_f, yy, 0], ca_btn_h(),
				ca_clip(label, w - 150 * ca_scale_f), CA_TEXT_1);
			if (ca_hovered([16 * ca_scale_f, yy, 0], [w - 150 * ca_scale_f, ca_btn_h(), 0]))
			{
				if (ca_in_rect(spos, ssize, curmousepos))
					ca_tooltip(sprintf("%s rev %g count %g sha256 %s", ca_bk_name[idx],
						ca_bk_rev[idx], ca_bk_count[idx], ca_bk_sha[idx]));
			}
			local float suppressed;
			suppressed = FALSE;
			if (ca_click_pending)
			{
				if (!ca_in_rect(spos, ssize, ca_click_pos))
				{
					ca_click_pending = FALSE;
					suppressed = TRUE;
				}
			}
			if (ca_button([w - 8 * ca_scale_f - 118 * ca_scale_f, yy, 0],
				[118 * ca_scale_f, ca_btn_h(), 0],
				(ca_bk_arm_name == ca_bk_name[idx] && time < ca_bk_arm_until) ?
					"Confirm?" :
					(substring(ca_bk_name[idx], 0, 8) == "terrain-" ?
						"Stage restore" : "Restore"),
				ca_bk_arm_name == ca_bk_name[idx],
				substring(ca_bk_name[idx], 0, 8) == "terrain-" ?
					editor_terrain_dirty : editor_ents_dirty))
				ca_backups_action(ca_bk_name[idx]);
			if (suppressed)
				ca_click_pending = TRUE;
		}
		yy += rowh;
	}
	ca_list_end(spos, ssize, ca_bk_n * rowh, ca_bk_scroll);
	y += list_h + 6 * ca_scale_f;
	if (ca_bk_staged != "")
		ca_text([16 * ca_scale_f, y, 0], ca_row_h(), ca_clip(sprintf(
			"Staged %s: copy restore_pending/block_*.hms over data/maps/world/, delete loose blocks not in restore_pending, then Reload.",
			ca_bk_staged), w - 32 * ca_scale_f), CA_WARN);
	else
		ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
			"Terrain restore stages to restore_pending/ (manual copy, see console).", CA_TEXT_2);
	y += ca_row_h();
	if (editor_terrain_dirty)
		ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
			"Terrain *UNSAVED*: Reload discards it - Save first if you want it.", CA_WARN);
	else
		ca_text([16 * ca_scale_f, y, 0], ca_row_h(),
			"Reload terrain re-reads loose blocks from disk.", CA_TEXT_2);
	y += ca_row_h();
	if (ca_button([16 * ca_scale_f, y, 0], [220 * ca_scale_f, ca_btn_h(), 0],
		ca_bk_reload_arm > time ? "Confirm reload terrain?" : "Reload terrain",
		FALSE, editor_terrain_dirty))
	{
		if (editor_terrain_dirty && ca_bk_reload_arm <= time)
		{
			ca_bk_reload_arm = time + 5;
			ca_pt_say("Terrain *UNSAVED*: press Reload terrain again within 5s to discard it and reload from disk.");
		}
		else
		{
			ca_bk_reload_arm = 0;
			if (ter_reload_now())
				ca_pt_say("Terrain reloaded from disk (staged restore applies only after the manual copy over maps/world).");
		}
	}
	if (ca_hovered([16 * ca_scale_f, y, 0], [220 * ca_scale_f, ca_btn_h(), 0]))
		ca_tooltip("TEREDIT_RELOAD: discard unsaved terrain, re-read loose block_*.hms. After staging a restore, copy restore_pending over data/maps/world first, then Reload.");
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
	if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
		return ee_is_editing();
	if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
		return editor_lights_editing();
	if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
		return editor_terrain_typing();
	if (autocvar_tremor_ca_editormode == MODE_PARTICLEEDIT)
		return editor_particles_editing();
	return FALSE;
};

string() ca_mode_hint =
{
	if (ca_help_open)
		return "Shortcuts: Esc, ? or click outside to close";
	if (!ca_panels_visible)
		return "Panels hidden (Tab shows them) - ? shortcuts";
	if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
		return ee_bottom_hint();
	if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
		return "Terrain: hold LMB sculpt, Alt+LMB pick Q, Ramp/Road two-click (Esc cancels), +/- radius, [ ] quantity, ( ) percent";
	if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
		return "Lights: click a field to edit, click world to select, i insert, m move, +/- cycle";
	if (autocvar_tremor_ca_editormode == MODE_PARTICLEEDIT)
		return "Particles: click an effect, edit its text, middle-mouse previews at cursor";
	if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
		return "Brushes: SESSION-ONLY prototype (no map save) - toolbar tools, Export .map snapshot, brushedit_binds lists keys";
	return "Options: Playtest, terrain autosave, Backups restore/stage - Tab panels - ? shortcuts";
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
			label, autocvar_tremor_ca_editormode == ca_tab_modes[i]))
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
		ca_clip(mapname, vidsize_x - x - 210 * ca_scale_f), CA_TEXT_2);
	if (ca_button([vidsize_x - 188 * ca_scale_f, 2 * ca_scale_f, 0],
		[138 * ca_scale_f, th - 4 * ca_scale_f, 0], ca_playtest_label(),
		ca_pt_state != 0, ca_any_dirty()))
		ca_playtest_start();
	if (ca_hovered([vidsize_x - 188 * ca_scale_f, 2 * ca_scale_f, 0],
		[138 * ca_scale_f, th - 4 * ca_scale_f, 0]))
		ca_tooltip(CA_PLAYTEST_TIP);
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
	else if (ca_pt_status != "" && time < ca_pt_status_until)
	{
		ca_text([10 * ca_scale_f, y, 0], bh,
			ca_clip(ca_pt_status, vidsize_x - 260 * ca_scale_f), CA_WARN);
	}
	else
	{
		ca_warn_kind = 0;
		status = "";
		kind = 0;
		if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
		{
			status = ee_bottom_status();
			kind = ee_bottom_status_kind();
		}
		else if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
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
	"P palette (1-9/0 pick, Esc shut)",
	"LMB select, drag = box select",
	"Shift+click add, Ctrl+click toggle",
	"Ctrl+A select all placed/area/map",
	"Shift+click stamp ghost/prefab copies",
	", / . rotate, Arrows nudge XY",
	"PgUp/Dn Z, M move, I clone to mouse",
	"Ctrl+D duplicate, B scatter brush",
	"N snap sel, Shift+N snap group",
	"G grid snap, Shift+G grid size",
	"J cycle places, Shift+J bookmark",
	"Backspace x2 delete; deleted area: x1 undelete",
	"Ctrl+Z undo group (U), Ctrl+Y redo map only",
	"X export all, Shift+X selected map ents",
	"Esc cancel ghost/box, disarm, deselect",
	"Tabs: Palette/Ents/Prefabs/Places",
	"Area ents edit shadow .ent files",
	"set_prop area rows are read-only",
	"SHELL",
	"Playtest btn: throwaway at camera",
	"F9 / ca_playtest_return: back",
	"Tab panels, ? overlay, Esc back/close",
	"RMB hold mouse look, WASD move",
	"Wheel: hovered list; binds muted here",
};
static string ca_help_right[] = {
	"TERRAIN",
	"Click tool, hold LMB sculpt",
	"+/- radius, [ ] quantity, ( ) percent",
	"1-8 paint tex, Enter applies values",
	"Holes punch, 'fill holes' closes",
	"F flicker full sections (off)",
	"Full section: tex-kill frees slot",
	"Grass +/-: override, no tex change",
	"Paint grass previews live",
	"Alt+LMB pick Q, Flatten to Q",
	"Ramp/Road: click A, click B, Esc",
	"Road: dirt default, % blend/replace",
	"Autosave 120s idle (Options toggle)",
	"Backups in Options: restore/stage",
	"Save, grass_bake.py, vid_reload",
	"LIGHTS",
	"Click field to edit, Enter ok",
	"+/- cycle, i insert, m move",
	"@ radius to cursor, # no-shadow",
	"{ } radius -/+15, Del radius 0",
	"[ ] plane, p point light",
	"PARTICLES",
	"Click effect, edit its text",
	"Middle-mouse preview at cursor",
	"BRUSHES (session-only, no save!)",
	"brushedit_binds lists bindings",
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
	ca_playtest_tick();	//ack timeouts, also while editor hidden
	if (ca_editor_open())
		ter_autosave_tick();	//dirty terrain idle 120s -> snapshot+save

	if (ca_checksave)
	{
		if (ca_checksave(autocvar_tremor_ca_show?autocvar_tremor_ca_editormode:0))
		{
			ca_checksave = __NULL__;
			localcmd("changelevel . .\n");
		}
	}

	vidsize = getproperty(VF_SCREENVSIZE);

	/*inactive? then show nothing (developer view, no HUD - cl_main.qc)*/
	if (!autocvar_tremor_ca_show)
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

	if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
		editor_lights_addentities();
	else if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
		editor_ents_addentities();
	else if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
		editor_terrain_addentities(curmousepos);
	else if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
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
		if (autocvar_tremor_ca_editormode == MODE_OPTIONS)
			editor_options_overlay(curmousepos);
		else if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
			editor_lights_overlay(curmousepos);
		else if (autocvar_tremor_ca_editormode == MODE_PARTICLEEDIT)
			editor_particles_overlay(curmousepos);
		else if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
			editor_terrain_overlay(curmousepos);
		else if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
			editor_ents_overlay(curmousepos);
		else if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
			editor_brushes_overlay(curmousepos);
	}
	else if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
		editor_ents_overlay(curmousepos);	//ghost banner only, panels hidden
	else if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
		editor_terrain_overlay(curmousepos);	//sculpting continues, list hidden
	else if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
		editor_brushes_overlay(curmousepos);	//vertex hover state lives in overlay
	ca_draw_topbar();
	ca_draw_bottombar();
	if (ca_help_open)
		ca_draw_help();
	ca_ui_end();

	drawcharacter(curmousepos - '4 4', '+', '8 8', '1 1 1', 1);
};

//Editor toggle/close binds must reach the engine even while the editor
//has captured input, and from normal gameplay (including F1-F12, which are
//otherwise swallowed in cl_main.qc). Match tremor_ca_show (also the old
//ca_show spelling) and the ca_close alias.
float(string bind) ca_editor_bind_cmd =
{
	if (bind == "")
		return FALSE;
	bind = strtolower(bind);
	if (strstrofs(bind, "ca_show", 0) >= 0)
		return TRUE;
	if (strstrofs(bind, "ca_close", 0) >= 0)
		return TRUE;
	return FALSE;
};
float(float key) ca_editor_bind =
{
	return ca_editor_bind_cmd(getkeybind(key));
};

//Binds allowed through to the engine while the editor is open (see header):
//movement so you can fly the camera, +voip, console, screenshot, editor toggle.
//Everything else unclaimed is consumed - no hotbar/attack/jump/menu/chat leaks.
float(float key) ca_pass_bind =
{
	local string bind;
	bind = getkeybind(key);
	if (ca_editor_bind_cmd(bind))
		return TRUE;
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
	if (ca_pt_state == 2)
	{
		if (event == IE_KEYDOWN && parama == K_F9)
		{
			ca_playtest_return_cmd();
			return TRUE;
		}
	}
	if (autocvar_tremor_ca_show)
	{
		if (event == IE_KEYDOWN)
		{
			//editor toggle/close bind: let the engine run it (before help/mode
			//handlers and mouse-button swallowing), unless typing text
			if (!ca_typing_context())
			{
				if (ca_editor_bind(parama))
					return FALSE;
			}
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
					if (autocvar_tremor_ca_editormode == MODE_OPTIONS)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
					{
						mousedown = 1;
						return TRUE;
					}
					if (autocvar_tremor_ca_editormode == MODE_PARTICLEEDIT)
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
			if (autocvar_tremor_ca_editormode == MODE_OPTIONS)
			{
				if (editor_options_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_tremor_ca_editormode == MODE_LIGHTEDIT)
			{
				if (editor_lights_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_tremor_ca_editormode == MODE_PARTICLEEDIT)
			{
				if (editor_particles_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_tremor_ca_editormode == MODE_TERRAINEDIT)
			{
				if (editor_terrain_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_tremor_ca_editormode == MODE_BRUSHEDIT)
			{
				if (editor_brushes_key(parama, paramb, curmousepos))
					return TRUE;
			}
			else if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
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
			{
				ca_ui_mouse_up();
				//entity editor: box select / click pick / scatter commit.
				//Help is modal: a release under it cancels, never selects.
				if (autocvar_tremor_ca_editormode == MODE_ENTSEDIT)
				{
					if (ca_help_open)
						editor_ents_mouse_cancel();
					else
						editor_ents_mouse_up(curmousepos);
				}
			}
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
//Aliases set developer AND tremor_ca_show (both are required, see header).
void() ca_shell_init =
{
	if (ca_shell_inited)
		return;
	ca_shell_inited = TRUE;
	csfixups();
	ca_clamp_mode();
	localcmd(sprintf("alias rtlight_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_LIGHTEDIT));
	localcmd(sprintf("alias terrain_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_TERRAINEDIT));
	localcmd(sprintf("alias r_part_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_PARTICLEEDIT));
	localcmd(sprintf("alias entities_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_ENTSEDIT));
	localcmd(sprintf("alias brushes_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_BRUSHEDIT));
	localcmd(sprintf("alias options_editor \"developer 1; tremor_ca_show 1; tremor_ca_editormode %g\"\n", MODE_OPTIONS));
	localcmd("alias ca_close \"tremor_ca_show 0; developer 0\"\n");
	registercommand("ca_playtest", "Playtest: throwaway character at the editor camera (F9 returns)\n");
	registercommand("ca_playtest_return", "End playtest and return to the CSAddon editor\n");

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
