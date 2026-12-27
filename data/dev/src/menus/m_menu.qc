// =====================
// DEEP BLUE UI THEME
// =====================

vector MENU_BG            = '0.04 0.10 0.14'; // deep ocean navy
vector MENU_BG_DARK       = '0.01 0.04 0.08'; // near-black abyss blue

vector MENU_BORDER        = '0.12 0.35 0.60'; // subdued royal blue edge
vector MENU_BUTTON        = '0.06 0.14 0.20'; // dark steel-blue panels
vector MENU_BUTTON_BORDER = '0.18 0.50 0.85'; // controlled glow blue

vector MENU_TEXT_1        = '0.85 0.90 0.98'; // soft cool white-blue
vector MENU_TEXT_2        = '0.55 0.65 0.78'; // muted secondary blue-gray

vector MENU_HIGHLIGHT     = '0.20 0.55 0.90'; // focused deep azure glow
vector MENU_DARKEN        = '0.02 0.06 0.10'; // overlay shadow tint

// =====================
vector MENU_TEXT_SMALL    = '8 8 0';
vector MENU_TEXT_MEDIUM   = '16 16 0';
vector MENU_TEXT_LARGE    = '24 24 0';

vector MENU_TEXT_SHADOW    = '0 0 0';

void() input_tester =
{
	float char = 0;
	float scan = 0;
	string printme = "";
	while (sui_get_input(char, scan))
	{
		printme = strcat(printme, chr2str(char));
	}
	if (printme != "")
		printf("INPUT: %s\n", printme); 
};

void(string id, vector pos, vector size, float maxlen, __inout string text, __inout float cursor) text_input_control =
{
	vector textsize = [size_y - 4, size_y - 4];
	sui_push_frame(pos, size);
	vector basecolor = sui_is_hovered(id) ? MENU_BG_DARK + MENU_HIGHLIGHT * 0.08 : MENU_BG_DARK; 
	sui_fill([0, 0], size, basecolor, 0.6, 0);
	
	sui_text_input(id, [0, 0], size, text, cursor);
	
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);
	float focused = sui_is_last_clicked(id);
	// Under focus
	focused ? sui_border_box([0, 0], size, 1, MENU_BORDER, 0.6, 0) : 0;	
	
	sui_push_frame([2, 0], [size_x - 4, size_y - 4]);
	
	float cursorx;
	if (stringwidth(text, 1, textsize) > size_x - 4)
	{
		sui_clip_to_frame();
		cursorx = 0;
		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_CENTER]);
		sui_text([0, 0], textsize, text, MENU_TEXT_1, 1, 0);
	}
	else
	{
		cursorx = stringwidth(substring(text, 0, cursor), 1, textsize);
		sui_text([0, 0], textsize, text, MENU_TEXT_1, 1, 0);
	}
	if (focused) 
	{
		sui_fill([cursorx, 0], [2, textsize_y], MENU_TEXT_1, fabs(sin(time * 4)), 0);
	}
	sui_reset_clip();
	sui_pop_frame();
	sui_pop_frame();
};

float splash_time;
float(string id, vector pos, vector size, string text) my_button =
{
	if (splash_time - 1 > time) // disallow button presses until splash screen is over
		return FALSE;

	sui_push_frame(pos, size);
	vector basecolor = sui_is_hovered(id) ? MENU_BUTTON + MENU_HIGHLIGHT * 0.25 : MENU_BUTTON; 
	basecolor = sui_is_held(id) ? MENU_BUTTON - MENU_DARKEN * 0.1 : basecolor;
	sui_fill([0, 0], size, basecolor, 0.6, 0);
	sui_border_box([0, 0], size, 1, MENU_BUTTON_BORDER, 0.4, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_SMALL, text, MENU_TEXT_1, 1, 0);	
	sui_action_element([0, 0], size, id, sui_noop);
	sui_pop_frame();

	float result = sui_is_clicked(id);

	if (result)
		localsound("menu/btn_generic.wav");

	return sui_is_clicked(id);
};

void(string id, vector pos, vector size, vector minmaxsteps, __inout float value) my_slider =
{
	sui_push_frame(pos, size);
	
	value = sui_slidercontrol(id, [0, 0], size, minmaxsteps, value, sui_slider_noop);
	float minval = minmaxsteps[0];
	float maxval = minmaxsteps[1];
	float sliderx = 0;
	if (maxval > minval)
		sliderx = bound(0, (value - minval) / (maxval - minval), 1) * size_x;	// from the slider's minimum, not from 0
	sui_fill([0, size_y * 0.25], [size_x, size_y * 0.5], MENU_BG_DARK, 1.0, 0);
	
	float is_active = sui_is_held(id) || (sui_is_hovered(id) && !sui_click_held());
	vector slider_ctrl_color = is_active ? MENU_BUTTON + MENU_HIGHLIGHT * 0.2 : MENU_BUTTON;
	sui_fill([sliderx - 2, 0], [4, size_y], slider_ctrl_color, 1.0, 0);
	
	sui_pop_frame();
};

void(vector pos, vector size, vector minmaxsteps, string cvar_s, string name, string format) cvar_slider =
{
	float current = cvar(cvar_s);
	float old = current;
	sui_push_frame(pos, [size_x, size_y * 0.5 - 4]);
	sui_text([0, 0], MENU_TEXT_SMALL, name, MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	sui_text([0, 0], MENU_TEXT_SMALL, sprintf(format, current), MENU_TEXT_1, 1, 0);
	sui_pop_frame();
	my_slider(strcat(cvar_s, "sldr"), [pos_x, pos_y + size_y * 0.5], [size_x, size_y * 0.5], minmaxsteps, current);
	if (current != old) cvar_set(cvar_s, ftos(current));
};

// cvar_slider + seta on change, so the value survives a crash / window-X
// (plain cvar_set only persists via the Quit cfg_save). Same pattern as
// settings_grassdistance / settings_framerate below.
void(vector pos, vector size, vector minmaxsteps, string cvar_s, string name, string format) settings_slider_seta =
{
	float old = cvar(cvar_s);
	cvar_slider(pos, size, minmaxsteps, cvar_s, name, format);
	float now = cvar(cvar_s);
	if (now != old)
		localcmd(sprintf("seta %s %.3f\n", cvar_s, now));
};

struct name_command {
	string name;
	string command;
};

name_command bindlist[] = 
{
	{ "Cursor Toggle", "toggle_cursor" },
	{ "Forward", "+forward" },
	{ "Back", "+back" },
	{ "Left", "+moveleft" },
	{ "Right", "+moveright" },
	{ "Levitate Up", "+moveup" },
	{ "Levitate Down", "+movedown" },
	{ "Attack", "t_attack" },
	{ "Sprint", "+sprint" },
	{ "Jump / Dodge", "+t_jump" },
	{ "Cast Magic", "cast" },
	{ "Quick Menu: Skills", "show_character" },
	{ "Quick Menu: Inventory", "show_inventory" },
	{ "Quick Menu: Magic", "show_magic" },
	{ "Quick Menu: Quest Log", "show_questlog" },
	{ "Quick Menu: Social", "show_social" },
	{ "Sneak", "toggle_crouch" },
	{ "Use", "+button3" },
	{ "Block", "+button4" },
	{ "Camera Toggle", "toggle_camera" },
	{ "Target", "target" },
	{ "Cycle Target", "targetcycle" },
	{ "Player List", "+showscores" },
	{ "Open Chat", "chat_open" },
	{ "Open Chat Command (/)", "chat_slash" },
	{ "Reply to Whisper", "chat_reply" },
	{ "Voice Chat", "+voip" },
	{ "Hotbar Slot 1", "hotbar 1" },
	{ "Hotbar Slot 2", "hotbar 2" },
	{ "Hotbar Slot 3", "hotbar 3" },
	{ "Hotbar Slot 4", "hotbar 4" },
	{ "Hotbar Slot 5", "hotbar 5" },
	{ "Hotbar Slot 6", "hotbar 6" },
	{ "Hotbar Slot 7", "hotbar 7" },
	{ "Hotbar Slot 8", "hotbar 8" },
	{ "Hotbar Slot 9", "hotbar 9" },
	{ "Hotbar Slot 10", "hotbar 10" },
};

void(string id, vector pos, vector size, string name, string command) bind_button =
{
	sui_push_frame(pos, size);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);
	string key = sui_binder(id, [0, 0], size, name, command);
	if (sui_is_hovered(id)) sui_fill([0, 0], size, MENU_HIGHLIGHT, 0.1, 0);
	sui_text([6, 0], MENU_TEXT_SMALL, name, MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_CENTER]);
	sui_text([-6, 0], MENU_TEXT_SMALL, key, MENU_TEXT_1, 1, 0);

	sui_pop_frame();
};

void(string id, vector pos, vector size, __inout vector scrollofs) bind_list =
{
	sui_fill(pos, size, MENU_BG_DARK, 0.75, 0);
	sui_list_view_begin(strcat(id, "scrl"), pos, size, [size_x - 6, 24], bindlist.length, scrollofs, [0, 6]);
	vector listitem_pos = '0 0 0';
	for (float index = sui_list_item(listitem_pos); index > -1; index = sui_list_item(listitem_pos))
	{
		sui_push_frame(listitem_pos, [size_x - 6, 24]);
		bind_button(strcat(id, ftos(index)), [0, 0], [size_x - 6, 24], bindlist[index].name, bindlist[index].command);
		sui_pop_frame();
	}
	sui_list_view_end();	
};

string autocvar_gl_texturemode;
void() settings_texturefilter =
{
	if (autocvar_gl_texturemode == "nll")
		localcmd ("seta gl_texturemode lll\n");
	else
		localcmd ("seta gl_texturemode nll\n");
};

string autocvar_tremor_lighting;
void() settings_lighting =
{
	if (autocvar_tremor_lighting == "simple")
		localcmd ("seta tremor_lighting full\n");
	else
		localcmd ("seta tremor_lighting simple\n");
};

// Water Detail: tremor_water_detail 0 Low / 1 Medium (shore foam) / 2 High (wakes, refraction)
// (default High, data/default.cfg and glsl/tremor_water.glsl).
// default.cfg's seta sets the default at startup, before the water shader script's condition parses.
// The engine creates a missing autocvar from this default when menu.dat loads, so it must stay the same
// as default.cfg and the shader's (!!cvardf tremor_water_detail=2): a plain "string autocvar_..."
// would create it empty, and the shader would then be built with an empty value.
// Set with seta, so it's saved with the config. Changing it rebuilds the shaders (the screen may hitch once).
var float autocvar_tremor_water_detail = 2;
float() settings_waterdetail_level =
{
	float d = autocvar_tremor_water_detail;
	if (d <= 0)
		return 0;
	if (d >= 2)
		return 2;
	return 1;
};

void() settings_waterdetail =
{
	float d = settings_waterdetail_level();
	if (d == 0)
		localcmd ("seta tremor_water_detail 1\n");
	else if (d == 1)
		localcmd ("seta tremor_water_detail 2\n");
	else
		localcmd ("seta tremor_water_detail 0\n");
};

// Grass Distance: tremor_grass_distance (client/cl_grass.qc, glsl/tremor_grass.glsl), how far grass is drawn.
// 256 .. 4096 in steps of 256; the default 4096 is the maximum grass draw distance. Above 1280 a second, thinner grass
// model is drawn out to the chosen distance, which costs more GPU time the further it goes.
// The default here must match Grass_Init's, so the cvar is right even before a game has been started.
// Saved with seta (cl_grass.qc creates it without the archive flag), only when the value changes.
var float autocvar_tremor_grass_distance = 3072;
void(vector pos, vector size) settings_grassdistance =
{
	float old = autocvar_tremor_grass_distance;
	cvar_slider(pos, size, [256, 4096, 15], "tremor_grass_distance", "Grass Distance", "%.0f");
	float now = cvar("tremor_grass_distance");
	if (now != old)
		localcmd(sprintf("seta tremor_grass_distance %.0f\n", now));
};

// Draw Distance: tremor_draw_distance (client/cl_main.qc), how far terrain and buildings are drawn, 4096 .. 16384 in
// steps of 1024. The fog hides almost everything past ~6000, so what changes is the far mountains' silhouettes.
// 16384 is _drawdist in maps/world.hmp, more can't be drawn. Applies at once, saved with seta.
// The default must match cl_main.qc and default.cfg.
var float autocvar_tremor_draw_distance = 10240;
var float autocvar_tremor_draw_auto = 0;
void(vector pos, vector size) settings_drawdistance =
{
	// Auto box in the label row: the distance follows the Framerate slider below (cl_customdefs.qc, DrawAuto_Frame)
	float is_auto = (autocvar_tremor_draw_auto > 0);
	float box_x = pos_x + size_x * 0.5 - 8;
	float hovered = sui_is_hovered("draw_auto");
	sui_fill([box_x, pos_y - 1], [8, 8], is_auto ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER, is_auto ? 1 : 0.35, 0);
	sui_border_box([box_x, pos_y - 1], [8, 8], 1, hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
	sui_text([box_x + 11, pos_y], MENU_TEXT_SMALL, "Auto", '1 1 1', 1, 0);
	sui_action_element([box_x, pos_y - 2], [40, 11], "draw_auto", sui_noop);
	if (sui_is_clicked("draw_auto"))
		localcmd(sprintf("seta tremor_draw_auto %g\n", is_auto ? 0 : 1));

	if (is_auto)
	{
		float now_dist = cvar("tremor_draw_auto_now");
		sui_text(pos, MENU_TEXT_SMALL, "Draw Distance", MENU_TEXT_1, 1, 0);
		sui_push_frame(pos, [size_x, size_y * 0.5 - 4]);
		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
		sui_text([0, 0], MENU_TEXT_SMALL, now_dist > 0 ? sprintf("%.0f", now_dist) : "-", MENU_TEXT_1, 1, 0);
		sui_pop_frame();
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_text([pos_x, pos_y + size_y * 0.5], MENU_TEXT_SMALL, sprintf("Holds %.0f fps (Framerate, below)", cvar("cl_maxfps")), MENU_TEXT_2, 0.9, 0);
		return;
	}

	float old = autocvar_tremor_draw_distance;
	cvar_slider(pos, size, [4096, 16384, 12], "tremor_draw_distance", "Draw Distance", "%.0f");
	float now = cvar("tremor_draw_distance");
	if (now != old)
		localcmd(sprintf("seta tremor_draw_distance %.0f\n", now));
};

// Render Scale: r_renderscale (engine cvar), 0.25 .. 1 in steps of 0.05: the 3D view is drawn at this share of the
// window's resolution and stretched, the HUD stays sharp. Not above 1: that breaks the god rays and other screen
// effects (default.cfg). Saved with seta.
void(vector pos, vector size) settings_renderscale =
{
	float old = cvar("r_renderscale");
	cvar_slider(pos, size, [0.25, 1, 15], "r_renderscale", "Render Scale", "%.2f");
	float now = cvar("r_renderscale");
	if (now != old)
		localcmd(sprintf("seta r_renderscale %.2f\n", now));
};

// Framerate: cl_maxfps (the engine's client frame rate cap), 30 .. 165 in steps of 1.
// The slider's step count is the number of intervals, so [30, 165, 135] = 1 fps per notch.
// cl_maxfps is an engine cvar that always exists, so it is read with cvar() and no autocvar default is declared
// (a menu-created default could only get in the way of the engine's own value).
// Saved with seta, only when the value changes. Note: the slider clamps to 30..165, so a cl_maxfps outside that
// range (0 = unlimited, or above 165) is pulled into range when the mouse is over the slider.
void(vector pos, vector size) settings_framerate =
{
	float old = cvar("cl_maxfps");
	cvar_slider(pos, size, [30, 165, 135], "cl_maxfps", "Framerate", "%.0f");
	float now = cvar("cl_maxfps");
	if (now != old)
		localcmd(sprintf("seta cl_maxfps %.0f\n", now));
};

var float autocvar_tremor_damagenumbers = 1;
void() settings_damagenumbers =
{
	if (autocvar_tremor_damagenumbers > 0)
		localcmd ("seta tremor_damagenumbers 0\n");
	else
		localcmd ("seta tremor_damagenumbers 1\n");
};

string autocvar_tremor_minimap;
void() settings_minimap =
{
	if (autocvar_tremor_minimap == "off" || autocvar_tremor_minimap == "")
		localcmd ("seta tremor_minimap on\n");
	else if (autocvar_tremor_minimap == "on")
		localcmd ("seta tremor_minimap full\n");
	else
		localcmd ("seta tremor_minimap off\n");
};

// Voice Chat: tremor_voicechat 1 on (default) / 0 entirely off (hear no one, no one
// hears you, no mic icons). The checkbox is in settings_menu; the in-game half is
// cl_voice.qc, which reads the same cvars. Turning off silences both directions:
// cl_voip_play 0 (received voice not played) and cl_voip_micamp 0 (nothing sent;
// cl_voip_send cannot block push-to-talk, so micamp is the lever that silences the
// mic itself). The mic level is remembered in tremor_voicechat_micamp first and
// restored on re-enable, so tr_lower / tr_boost preferences survive the toggle.
// Mic Always On: tremor_mic_alwayson 1 = voice activation (cl_voip_send 1, engine
// sends when the mic level passes its threshold; push-to-talk still works too),
// 0 = push-to-talk only (cl_voip_send 0, the default). Only takes effect while Voice
// Chat is on; while voice is off cl_voip_send is forced 0 and the checkbox state is
// remembered for when voice comes back. Saved with seta, so the choices persist.
//
// The cl_voip_* cvars are CVAR_NOTFROMSERVER: gamecode localcmd setting them is
// refused ("Server tried setting cl_voip_send cvar"), which is why Mic Always On
// spammed the console and never worked. The toggles therefore only flip the saved
// checkbox cvars and invoke tr_voip_apply, the trusted alias from
// tremor-player.cfg (aliaslevel-raised to run at the local user's level), which
// sets cl_voip_play / cl_voip_micamp / cl_voip_send from the checkbox state,
// plus the ducking pair: cl_voip_ducking / cl_voip_capturingvol 0.5 in
// push-to-talk, both 1 in Mic Always On (continuous capture would otherwise
// keep game volume lowered the whole time that mode is selected).
// cl_voice.qc invokes the same alias on join and on divergence, because
// tremor-player.cfg resets those cvars on every launch. The defaults here must
// match cl_voice.qc's, so the cvars are right before a game has been started.
var float autocvar_tremor_voicechat = 1;
var float autocvar_tremor_voicechat_micamp = 1;
var float autocvar_tremor_mic_alwayson = 0;
float voice_toggle_finished; // click cooldown, like the Show Helmet checkbox (cl_hud.qc)
float mic_toggle_finished;   // same, for the Mic Always On checkbox

void() settings_voicechat =
{
	float micamp;
	if (autocvar_tremor_voicechat != 0)
	{
		micamp = cvar("cl_voip_micamp");
		if (micamp > 0)
			localcmd(sprintf("seta tremor_voicechat_micamp %.3f\n", micamp));
		localcmd("seta tremor_voicechat 0\n");
	}
	else
	{
		if (autocvar_tremor_voicechat_micamp <= 0)
			localcmd("seta tremor_voicechat_micamp 1\n");
		localcmd("seta tremor_voicechat 1\n");
	}
	localcmd("tr_voip_apply\n");
	localsound("menu/menu_next.wav");
};

// Mic Always On toggle: flip the saved choice and apply it at once through the
// trusted alias. While Voice Chat is off the alias keeps the send mode at 0
// (fully silent); the choice takes effect when voice is turned back on.
void() settings_micalwayson =
{
	if (autocvar_tremor_mic_alwayson != 0)
		localcmd("seta tremor_mic_alwayson 0\n");
	else
		localcmd("seta tremor_mic_alwayson 1\n");
	localcmd("tr_voip_apply\n");
	localsound("menu/menu_next.wav");
};

// Audio device selection (Speakers / Microphone dropdowns in settings_menu).
// FTEQW enumerates devices for gamecode: _s_device_opts (output) and
// _cl_voip_capturedevice_opts (capture) hold "value" "description" pairs
// (engine/client/snd_dma.c S_EnumerateDevices, run at sound init and on
// snd_restart, which is what the Refresh button issues after plugging in a
// headset). The choices live in the engine's own archived cvars, s_device
// (alias snd_device, defaulted to dsound in default.cfg under lockdefaults,
// so a saved choice wins) and cl_voip_capturedevice; neither is
// CVAR_NOTFROMSERVER, so the menu can seta them directly, unlike cl_voip_*.
// Applying speakers needs snd_restart (output devices are only opened in
// S_Startup). Applying a microphone needs the capture context torn down: the
// engine only reads cl_voip_capturedevice when capture (re)initialises, so
// tr_micdevice_apply (tremor-player.cfg) drops cl_voip_play for two frames
// and re-applies the Voice Chat checkboxes, which forces that re-init with
// the new device on the next transmission. No client restart either way.
#define AUDIO_MAX_DEVICES 64
string audio_spk_values[AUDIO_MAX_DEVICES];
string audio_spk_descs[AUDIO_MAX_DEVICES];
string audio_mic_values[AUDIO_MAX_DEVICES];
string audio_mic_descs[AUDIO_MAX_DEVICES];
float audio_spk_count;
float audio_mic_count;
string audio_spk_opts; // last parsed _s_device_opts, reparse only on change
string audio_mic_opts;
float audio_open; // 0 = no dropdown open, 1 = speakers, 2 = microphone
float audio_click_finished;
vector audio_spk_scroll;
vector audio_mic_scroll;

void(float which) audio_parse =
{
	string opts;
	float tokens;
	float count;
	float i;
	if (which == 1)
	{
		opts = cvar_string("_s_device_opts");
		if (opts == audio_spk_opts)
			return;
		audio_spk_opts = opts;
	}
	else
	{
		opts = cvar_string("_cl_voip_capturedevice_opts");
		if (opts == audio_mic_opts)
			return;
		audio_mic_opts = opts;
	}
	tokens = tokenize_console(opts);
	count = floor(tokens / 2);
	if (count > AUDIO_MAX_DEVICES)
		count = AUDIO_MAX_DEVICES;
	for (i = 0; i < count; i++)
	{
		if (which == 1)
		{
			audio_spk_values[i] = argv(i * 2);
			audio_spk_descs[i] = argv(i * 2 + 1);
		}
		else
		{
			audio_mic_values[i] = argv(i * 2);
			audio_mic_descs[i] = argv(i * 2 + 1);
		}
	}
	if (which == 1)
		audio_spk_count = count;
	else
		audio_mic_count = count;
};

string(float which, float index) audio_value =
{
	if (which == 1)
		return audio_spk_values[index];
	return audio_mic_values[index];
};

string(float which, float index) audio_desc =
{
	if (which == 1)
		return audio_spk_descs[index];
	return audio_mic_descs[index];
};

float(float which) audio_count =
{
	if (which == 1)
		return audio_spk_count;
	return audio_mic_count;
};

// Description for the current cvar value. default.cfg's bare "dsound" has no
// exact enumerated entry (that is "dsound:" / "dsound:<device>"), so fall
// back to the driver-default entry, then to the raw value.
string(float which) audio_current_desc =
{
	string current;
	float count;
	float i;
	if (which == 1)
		current = cvar_string("s_device");
	else
		current = cvar_string("cl_voip_capturedevice");
	count = audio_count(which);
	for (i = 0; i < count; i++)
		if (audio_value(which, i) == current)
			return audio_desc(which, i);
	for (i = 0; i < count; i++)
		if (audio_value(which, i) == strcat(current, ":"))
			return audio_desc(which, i);
	if (current != "")
		return current;
	return "Default";
};

string(string text, float maxwidth) audio_truncate =
{
	while (stringwidth(text, 1, MENU_TEXT_SMALL) > maxwidth)
	{
		if (strlen(text) <= 4)
			break;
		text = strcat(substring(text, 0, strlen(text) - 4), "...");
	}
	return text;
};

// snd_restart kills every sound channel, music included, and nothing
// restarts it: zone music stayed silent until a zone change flipped
// STAT_MUSIC. Bump tremor_snd_restart_seq after the restart so CSQC
// (Music_SndRestartCheck in cl_music.qc) restarts its music channels
// where they were; on the title screen (not connected) the music is the
// engine track from m_init, so re-issue that here. Login / character
// select is connected, so CSQC re-issues the login track instead.
void() audio_snd_restart =
{
	localcmd("snd_restart\n");
	localcmd(sprintf("tremor_snd_restart_seq %g\n",
		cvar("tremor_snd_restart_seq") + 1));
	if (serverkey("constate") != "active")
		localcmd("music sound/music/title.ogg\n");
};

void(float which, string value, string desc) audio_apply =
{
	string quoted;
	if (value == "")
		quoted = "\"\"";
	else
		quoted = argescape(value);
	if (which == 1)
	{
		localcmd(sprintf("seta s_device %s\n", quoted));
		audio_snd_restart();
		print(sprintf("^3Speakers: %s\n", desc));
	}
	else
	{
		localcmd(sprintf("seta cl_voip_capturedevice %s\ntr_micdevice_apply\n", quoted));
		print(sprintf("^3Microphone: %s\n", desc));
	}
	audio_open = 0;
	audio_click_finished = time + 0.3;
};

// One labelled dropdown row; the list opens upward over the settings panel
// (the rows sit at the bottom) and is drawn after the other controls, so
// its action elements are topmost.
void(float which, vector pos, float width, string label) audio_dropdown =
{
	string id;
	string current;
	vector fieldpos;
	float fieldwidth;
	float count;
	float rows;
	float listheight;
	vector listpos;
	float index;
	vector itempos = '0 0 0';

	audio_parse(which);
	id = (which == 1) ? "audio_spk" : "audio_mic";
	current = audio_current_desc(which);
	// Label above the field (not beside it) so Speakers and Microphone can
	// sit side by side in half-width columns; see settings_menu layout note.
	fieldpos = [pos_x, pos_y + 14];
	fieldwidth = width;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([pos_x, pos_y], MENU_TEXT_SMALL, label, MENU_TEXT_1, 1, 0);
	sui_fill(fieldpos, [fieldwidth, 20], MENU_BUTTON, 0.6, 0);
	sui_border_box(fieldpos, [fieldwidth, 20], 1,
		sui_is_hovered(id) ? '0.45 0.85 1.00' : MENU_BUTTON_BORDER, 0.6, 0);
	sui_text([fieldpos_x + 6, fieldpos_y + 6], MENU_TEXT_SMALL,
		audio_truncate(current, fieldwidth - 24), MENU_TEXT_1, 1, 0);
	sui_text([fieldpos_x + fieldwidth - 14, fieldpos_y + 6], MENU_TEXT_SMALL,
		(audio_open == which) ? "^" : "v", MENU_TEXT_2, 1, 0);
	sui_action_element(fieldpos, [fieldwidth, 20], id, sui_noop);
	if (sui_is_clicked(id))
		if (audio_click_finished <= time)
		{
			audio_click_finished = time + 0.3;
			audio_open = (audio_open == which) ? 0 : which;
			localsound("menu/menu_next.wav");
		}

	if (audio_open != which)
		return;
	count = audio_count(which);
	rows = count;
	if (rows > 8)
		rows = 8;
	if (rows < 1)
		rows = 1;
	listheight = rows * 16 + 4;
	listpos = [fieldpos_x, pos_y - listheight - 2];
	sui_fill(listpos, [fieldwidth, listheight], MENU_BG_DARK, 0.97, 0);
	sui_border_box(listpos, [fieldwidth, listheight], 1, MENU_BUTTON_BORDER, 0.8, 0);
	if (count == 0)
	{
		sui_text([listpos_x + 6, listpos_y + 6], MENU_TEXT_SMALL,
			"No devices reported - try Refresh", MENU_TEXT_2, 1, 0);
		return;
	}
	if (which == 1)
		sui_list_view_begin("audio_spk_list", [listpos_x + 2, listpos_y + 2],
			[fieldwidth - 4, listheight - 4], [fieldwidth - 10, 16],
			count, audio_spk_scroll, [0, 6]);
	else
		sui_list_view_begin("audio_mic_list", [listpos_x + 2, listpos_y + 2],
			[fieldwidth - 4, listheight - 4], [fieldwidth - 10, 16],
			count, audio_mic_scroll, [0, 6]);
	for (index = sui_list_item(itempos); index > -1; index = sui_list_item(itempos))
	{
		string itemid = sprintf("%s_%g", id, index);
		string desc = audio_desc(which, index);
		sui_push_frame(itempos, [fieldwidth - 10, 16]);
		if (sui_is_hovered(itemid))
			sui_fill([0, 0], [fieldwidth - 10, 16], MENU_HIGHLIGHT, 0.25, 0);
		if (desc == current)
			sui_text([2, 4], MENU_TEXT_SMALL, "*", '1.00 0.78 0.18', 1, 0);
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_text([12, 4], MENU_TEXT_SMALL,
			audio_truncate(desc, fieldwidth - 28), MENU_TEXT_1, 1, 0);
		sui_action_element([0, 0], [fieldwidth - 10, 16], itemid, sui_noop);
		sui_pop_frame();
		if (sui_is_clicked(itemid))
			if (audio_click_finished <= time)
				audio_apply(which, audio_value(which, index), desc);
	}
	sui_list_view_end();
};

float current_menu;
const float MENU_MAIN = 1;
const float MENU_SETTINGS = 2;
const float MENU_HELP = 3;
const float MENU_CREDITS = 4;
const float MENU_MULTIPLAYER = 5;
const float MENU_CONTROLLER = 6; // Settings > Controller

// Auto-reconnect after a server restart / dropped connection. FTEQW has a
// reconnect command (reuses the last server address, gateway included) and
// retries the connect packet every 5s once issued, but no cl_autoreconnect
// cvar and nothing issues reconnect by itself: the client just lands on the
// menu. Menu QC runs every frame connected or not, so it watches constate:
// active -> disconnected on a remote server schedules a reconnect with
// backoff, a Cancel overlay, and a one-shot Use Last Login on arrival
// (cl_login.qc). Auto-reconnect is ONLY for the server going down, never
// when the player wants to disconnect. Intentional paths set
// tremor_no_autoreconnect first via cvar_set (login/charselect/create
// Disconnect buttons in cl_login.qc, Quit, Single Player, Cancel overlay;
// admin kick/ban stuffcmd in sv_admin.qc, also covered by the terminal
// reason check). Console "disconnect" cannot set the flag, so it is caught
// by the empty _cl_disconnectreason gate in AutoReconnect_Update: a local
// disconnect leaves the reason empty, a server shutdown/timeout fills it
// ("server shutdown" from SV_Quit_f). Logout-to-select never disconnects.
// Cluster transfers pass through "connecting", never "disconnected".
var float autocvar_tremor_autoreconnect = 1;
var float autocvar_tremor_no_autoreconnect = 0; // one-shot suppress, set by intentional disconnects
var float autocvar_tremor_autoreconnect_login = 0; // one-shot Use Last Login after reconnect
float ar_state; // 0 idle, 1 waiting to retry, 2 reconnect issued
float ar_was_active;
float ar_attempt;
float ar_next_time;
float ar_deadline; // state 2 give-up time: engine retries "connecting" forever otherwise
string ar_server;
float ar_toggle_finished;

float() AutoReconnect_TerminalReason =
{
	string reason = strtolower(cvar_string("_cl_disconnectreason"));
	if (strstrofs(reason, "kick", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "ban", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "full", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "password", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "protocol", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "version", 0) >= 0)
		return TRUE;
	if (strstrofs(reason, "reject", 0) >= 0)
		return TRUE;
	return FALSE;
};

// Clear every timer with the state: a stale ar_next_time/ar_deadline left
// behind by a cancel, give-up, manual connect or successful reconnect must
// never be read by a later session (it displayed as a negative countdown).
void() AutoReconnect_Reset =
{
	ar_state = 0;
	ar_attempt = 0;
	ar_next_time = 0;
	ar_deadline = 0;
};

void() AutoReconnect_Cancel =
{
	AutoReconnect_Reset();
	cvar_set("tremor_no_autoreconnect", "1");
	cvar_set("tremor_autoreconnect_login", "0");
	localcmd("disconnect\n");
	localsound("menu/menu_next.wav");
};

void() AutoReconnect_Schedule =
{
	float delay;
	ar_attempt = ar_attempt + 1;
	if (ar_attempt > 8)
	{
		AutoReconnect_Reset();
		cvar_set("tremor_autoreconnect_login", "0");
		print("^1Auto-reconnect: giving up after 8 attempts.\n");
		return;
	}
	delay = 3;
	if (ar_attempt == 2)
		delay = 5;
	if (ar_attempt == 3)
		delay = 10;
	if (ar_attempt == 4)
		delay = 20;
	if (ar_attempt >= 5)
		delay = 30;
	ar_state = 1;
	ar_deadline = 0;
	ar_next_time = time + delay;
	current_menu = MENU_MAIN;
	m_toggle(1); // make sure the Cancel overlay is reachable
	print(sprintf("^3Connection lost. Reconnecting to %s in %g seconds (attempt %g)...\n", ar_server, delay, ar_attempt));
};

void() AutoReconnect_Update =
{
	string constate = serverkey("constate");
	string servername = serverkey("servername");

	if (constate == "active")
	{
		if (servername != "")
			if (servername != "internalserver")
				if (!isserver())
				{
					ar_was_active = TRUE;
					ar_server = strcat(servername, "");
				}
		AutoReconnect_Reset();
		if (autocvar_tremor_no_autoreconnect != 0)
			cvar_set("tremor_no_autoreconnect", "0"); // stale one-shot: we're connected again
		return;
	}

	if (constate == "connecting")
	{
		// A connect attempt is already in progress while we were still
		// counting down (engine/manual reconnect beat our timer): the
		// countdown is over. Promote to state 2 instead of returning
		// early every frame, which left ar_next_time in the past and
		// the overlay counting into negative seconds forever.
		if (ar_state == 1)
		{
			ar_state = 2;
			ar_next_time = 0;
			ar_deadline = time + 60;
			cvar_set("tremor_autoreconnect_login", "1");
		}
		// Our issued reconnect: the engine retries the connect packet
		// forever while the server is down, so cap it at 60s, then stop
		// and clear the one-shot flags so they can't fire on a later,
		// unrelated session. Initial connects / cluster transfers have
		// ar_state 0 and are untouched.
		if (ar_state == 2)
		if (time >= ar_deadline)
		{
			AutoReconnect_Reset();
			cvar_set("tremor_autoreconnect_login", "0");
			cvar_set("tremor_no_autoreconnect", "1");
			localcmd("disconnect\n");
			print("^1Auto-reconnect: server still unreachable after 60 seconds, giving up.\n");
		}
		return;
	}

	// disconnected
	if (ar_state == 1)
	{
		if (time >= ar_next_time)
		{
			ar_state = 2;
			ar_next_time = 0;
			ar_deadline = time + 60;
			cvar_set("tremor_autoreconnect_login", "1");
			localcmd("reconnect\n");
			m_toggle(0);
		}
		return;
	}
	if (ar_state == 2)
	{
		// The issued reconnect aborted (server rejected / bad address).
		// A server that is simply still down never lands here: the engine
		// keeps retrying the connect packet while "connecting".
		ar_state = 0;
		ar_next_time = 0;
		ar_deadline = 0;
		if (AutoReconnect_TerminalReason())
		{
			ar_attempt = 0;
			return;
		}
		if (autocvar_tremor_autoreconnect == 0)
		{
			ar_attempt = 0;
			return;
		}
		AutoReconnect_Schedule();
		return;
	}

	if (!ar_was_active)
		return;
	ar_was_active = FALSE;
	if (autocvar_tremor_no_autoreconnect != 0)
	{
		cvar_set("tremor_no_autoreconnect", "0");
		return;
	}
	if (autocvar_tremor_autoreconnect == 0)
		return;
	if (AutoReconnect_TerminalReason())
		return;
	if (cvar_string("_cl_disconnectreason") == "")
		return; // local/intentional disconnect (incl. console "disconnect")
	ar_attempt = 0;
	AutoReconnect_Schedule();
};

void(vector screensize) AutoReconnect_Draw =
{
	string msg;
	float remaining;
	if (ar_state == 0)
		return;
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame([0, 60], [300, 74]);
	sui_fill([0, 0], [300, 74], MENU_BG, 0.92, 0);
	sui_border_box([0, 0], [300, 74], 2, MENU_BORDER, 0.9, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	if (ar_state == 1)
	{
		// Never display a negative countdown, whatever state/time
		// combination got us here: overdue means "now" (0), and the
		// next AutoReconnect_Update fires or promotes the attempt.
		remaining = ar_next_time - time;
		if (remaining < 0)
			remaining = 0;
		msg = sprintf("Connection lost. Reconnecting in %g...", ceil(remaining));
	}
	else
		msg = "Reconnecting...";
	sui_text([0, 8], MENU_TEXT_SMALL, msg, MENU_TEXT_1, 1, 0);
	sui_text([0, 22], MENU_TEXT_SMALL, ar_server, MENU_TEXT_2, 1, 0);
	if (my_button("ar_cancel", [0, 42], [110, 20], "Cancel"))
		AutoReconnect_Cancel();
	sui_pop_frame();
};

void() settings_autoreconnect =
{
	if (autocvar_tremor_autoreconnect != 0)
		localcmd("seta tremor_autoreconnect 0\n");
	else
		localcmd("seta tremor_autoreconnect 1\n");
	localsound("menu/menu_next.wav");
};

vector binds_scroll;
float(string id, vector pos, float width, string label, float on) settings_checkbox; // below, with the controller page
void() settings_menu =
{
	vector realsize = getproperty(VF_SCREENVSIZE);
	
	// Draw background
	vector bg_size = [realsize_x, realsize_y];
	sui_pic([0,0], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	vector pos = [0, 0];
	vector size = [360, 352];	// must fit the 360-tall virtual screen (720p/1440p at vid_conautoscale): a taller panel centres and clips its bottom rows off-screen, which hid Audio Devices

	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, 4], MENU_TEXT_MEDIUM, "Settings", MENU_TEXT_1, 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	float xpos = 8;
	float ypos = 24;
	float width = size_x * 0.5 - 8 * 2;

	// side by side, to leave a row for Render Scale
	settings_slider_seta([xpos, ypos], [width / 2 - 5, 28], [0, 1], "volume", "Volume", "%.2f");
	settings_slider_seta([xpos + width / 2 + 5, ypos], [width / 2 - 5, 28], [0, 1], "musicvolume", "Music", "%.2f");
	ypos += 27;

	sui_text([xpos, ypos], MENU_TEXT_SMALL, "Video", MENU_TEXT_1, 1, 0);
	ypos += 14;
	// side by side, to leave a row for Draw Distance
	my_button("fs_btn", [xpos, ypos], [width / 2 - 1, 18], "Fullscreen") ? localcmd("vid_fullscreen 2; vid_restart\n") : 0;
	my_button("wn_btn", [xpos + width / 2 + 1, ypos], [width / 2 - 1, 18], "Windowed") ? localcmd("vid_fullscreen 0; vid_width 1024; vid_height 768; vid_restart\n") : 0;
	ypos += 19;
	my_button("tf_btn", [xpos, ypos], [width / 2, 18], "Texture Filtering") ? settings_texturefilter() : 0;

	if (autocvar_gl_texturemode == "nll")
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Off", MENU_TEXT_1, 1, 0);
	else
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "On", MENU_TEXT_1, 1, 0);

	ypos += 19;
	my_button("mm_btn", [xpos, ypos], [width / 2, 18], "Mini-Map") ? settings_minimap() : 0;

	if (autocvar_tremor_minimap == "off" || autocvar_tremor_minimap == "")
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Off", MENU_TEXT_1, 1, 0);
	else if (autocvar_tremor_minimap == "on")
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Lite", MENU_TEXT_1, 1, 0);
	if (autocvar_tremor_minimap == "full")
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Full", MENU_TEXT_1, 1, 0);

	ypos += 19;
	my_button("tl_btn", [xpos, ypos], [width / 2, 18], "Lighting") ? settings_lighting() : 0;
	if (autocvar_tremor_lighting == "simple" || autocvar_tremor_lighting == "")
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Simple", MENU_TEXT_1, 1, 0);
	else
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Full", MENU_TEXT_1, 1, 0);

	ypos += 19;
	my_button("wd_btn", [xpos, ypos], [width / 2, 18], "Water Detail") ? settings_waterdetail() : 0;
	float water_detail = settings_waterdetail_level();
	if (water_detail == 0)
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Low", MENU_TEXT_1, 1, 0);
	else if (water_detail == 1)
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Medium", MENU_TEXT_1, 1, 0);
	else
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "High", MENU_TEXT_1, 1, 0);

	ypos += 19;
	my_button("dn_btn", [xpos, ypos], [width / 2, 18], "Damage Numbers") ? settings_damagenumbers() : 0;
	if (autocvar_tremor_damagenumbers > 0)
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "On", MENU_TEXT_1, 1, 0);
	else
		sui_text([xpos+85, ypos+6], MENU_TEXT_SMALL, "Off", MENU_TEXT_1, 1, 0);

	ypos += 19;
	settings_grassdistance([xpos, ypos], [width, 28]);

	ypos += 25;
	settings_drawdistance([xpos, ypos], [width, 28]);

	ypos += 25;
	settings_renderscale([xpos, ypos], [width, 28]);

	ypos += 25;
	settings_framerate([xpos, ypos], [width, 28]);

	ypos = 24;
	xpos = 8 + width + 8 + 8;

	sui_text([xpos, ypos], MENU_TEXT_SMALL, "Controls", MENU_TEXT_1, 1, 0);
	ypos += 14;
	bind_list("bindlist", [xpos, ypos], [width, 96], binds_scroll);
	ypos += 96 + 6;

	settings_slider_seta([xpos, ypos], [width, 28], [0.1, 20], "sensitivity", "Sensitivity", "%.2f");
	ypos += 32;

	// Everything about the controller has its own page (controller_menu below)
	if (my_button("stg_pad", [xpos, ypos], [width, 14], "Controller ..."))
		current_menu = MENU_CONTROLLER;
	ypos += 16;

	// Voice Chat on/off checkbox, modelled on the Show Helmet checkbox (cl_hud.qc):
	// gold box when on, blue-grey when off. See settings_voicechat above.
	sui_text([xpos, ypos], MENU_TEXT_SMALL, "Voice", MENU_TEXT_1, 1, 0);
	ypos += 16;
	{
		float voice_on = (autocvar_tremor_voicechat != 0);
		float voice_hovered = sui_is_hovered("voice_chat");
		vector voice_box_color = voice_on ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER;
		sui_fill([xpos, ypos + 2], [9, 9], voice_box_color, voice_on ? 1 : 0.9, 0);
		sui_border_box([xpos, ypos + 2], [9, 9], 1, voice_hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
		sui_text([xpos + 13, ypos + 3], MENU_TEXT_SMALL, "Voice Chat", '1 1 1', 1, 0);
		sui_action_element([xpos, ypos], [width, 13], "voice_chat", sui_noop);
		if (sui_is_clicked("voice_chat") && voice_toggle_finished <= time)
		{
			voice_toggle_finished = time + 1;
			settings_voicechat();
		}
		ypos += 16;
	}
	// Mic Always On checkbox, same look: voice activation instead of push-to-talk.
	// See settings_micalwayson above.
	{
		float mic_on = (autocvar_tremor_mic_alwayson != 0);
		float mic_hovered = sui_is_hovered("mic_always_on");
		vector mic_box_color = mic_on ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER;
		sui_fill([xpos, ypos + 2], [9, 9], mic_box_color, mic_on ? 1 : 0.9, 0);
		sui_border_box([xpos, ypos + 2], [9, 9], 1, mic_hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
		sui_text([xpos + 13, ypos + 3], MENU_TEXT_SMALL, "Mic Always On", '1 1 1', 1, 0);
		sui_action_element([xpos, ypos], [width, 13], "mic_always_on", sui_noop);
		if (sui_is_clicked("mic_always_on") && mic_toggle_finished <= time)
		{
			mic_toggle_finished = time + 1;
			settings_micalwayson();
		}
		ypos += 16;
	}
	// Auto-Reconnect checkbox: reconnect after a server restart / dropped
	// connection (AutoReconnect_Update above). Default on.
	sui_text([xpos, ypos], MENU_TEXT_SMALL, "Connection", MENU_TEXT_1, 1, 0);
	// Auto-Login: skip character select, in with the character played last (cl_login.qc)
	if (settings_checkbox("auto_login", [xpos + width - 82, ypos - 3], 82, "Auto-Login", cvar("tremor_autologin")))
		localcmd(sprintf("seta tremor_autologin %g\n", cvar("tremor_autologin") ? 0 : 1));
	ypos += 16;
	{
		float ar_on = (autocvar_tremor_autoreconnect != 0);
		float ar_hovered = sui_is_hovered("auto_reconnect");
		vector ar_box_color = ar_on ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER;
		sui_fill([xpos, ypos + 2], [9, 9], ar_box_color, ar_on ? 1 : 0.9, 0);
		sui_border_box([xpos, ypos + 2], [9, 9], 1, ar_hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
		sui_text([xpos + 13, ypos + 3], MENU_TEXT_SMALL, "Auto-Reconnect", '1 1 1', 1, 0);
		sui_action_element([xpos, ypos], [width, 13], "auto_reconnect", sui_noop);
		if (sui_is_clicked("auto_reconnect") && ar_toggle_finished <= time)
		{
			ar_toggle_finished = time + 1;
			settings_autoreconnect();
		}
		ypos += 16;
	}

	// Audio Devices: Speakers / Microphone dropdowns side by side under both
	// columns (audio_dropdown above), inside the 352-tall panel so they are
	// on-screen at every virtual resolution. Refresh re-enumerates via
	// snd_restart for headsets plugged in after launch; it briefly restarts audio.
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_text([8, 278], MENU_TEXT_SMALL, "Audio Devices", MENU_TEXT_1, 1, 0);
	if (my_button("audio_refresh", [268, 274], [84, 18], "Refresh"))
	{
		audio_open = 0;
		audio_snd_restart();
	}
	audio_dropdown(1, [8, 294], 168, "Speakers");
	audio_dropdown(2, [184, 294], 168, "Microphone");
	// Bottom row, below the dropdown fields (which end at y328): Back at
	// [8,332,40x18] and the note at x56 share the row with an 8px gap, and
	// both end inside the 352-tall panel (Back y350, note text y344). Back
	// must not be bottom-anchored with a negative offset here: [8,-8] with
	// SUI_ALIGN_END put it at y324, overlapping the Speakers field.
	sui_text([56, 336], MENU_TEXT_SMALL,
		"Changes apply immediately. Refresh after plugging in a headset.",
		MENU_TEXT_2, 0.9, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	if (my_button("stg_back", [8, 332], [40, 18], "Back"))
	{
		audio_open = 0;
		current_menu = MENU_MAIN;
	}

	sui_set_default_kb_focus("volume");

	if (sui_listen_back())
	{
		audio_open = 0;
		current_menu = MENU_MAIN;
	}

	sui_pop_frame();
};

// =========================================================
// CONTROLLER (Settings > Controller). The settings are the tremor_pad_* cvars, declared in sui_pad.qc.
// =========================================================

float pad_test_rumble; // the rumble slider's sample runs until then, 0 = off

void() Pad_TestRumbleStop =
{
	if (!pad_test_rumble)
		return;
	pad_test_rumble = 0;
	cvar_set("xinput_leftvibrator", "0");
	cvar_set("xinput_rightvibrator", "0");
};

// Checkbox with a label, same look as the ones on the Settings page. TRUE = clicked
float(string id, vector pos, float width, string label, float on) settings_checkbox =
{
	float hovered = sui_is_hovered(id);

	sui_fill([pos_x, pos_y + 2], [9, 9], on ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER, on ? 1 : 0.35, 0);
	sui_border_box([pos_x, pos_y + 2], [9, 9], 1, hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
	sui_text([pos_x + 13, pos_y + 3], MENU_TEXT_SMALL, label, '1 1 1', 1, 0);
	sui_action_element(pos, [width, 13], id, sui_noop);
	if (!sui_is_clicked(id))
		return FALSE;
	localsound("menu/menu_next.wav");
	return TRUE;
};

void(string cvarname, float on) settings_setflag =
{
	cvar_set(cvarname, on ? "1" : "0"); // at once, for this frame's checkbox
	localcmd(sprintf("seta %s %g\n", cvarname, on ? 1 : 0)); // and saved
};

// One stick as the game sees it: outer ring, dead zone, dot
void(vector pos, float size, float which, float dz, string label) controller_sticktest =
{
	float x = pad_axis[which * 3];
	float y = pad_axis[which * 3 + 1];
	float m = vlen([x, y, 0]);
	float d = 10;

	if (m > 1)
	{
		x = x / m;
		y = y / m;
	}
	sui_pic(pos, [size, size], "textures/pad/ring.png", '1 1 1', 1, 0);
	sui_pic(pos + [size, size] * (0.5 - dz * 0.5), [size, size] * dz, "textures/pad/ring.png", '1 0.6 0.5', 0.8, 0);
	sui_pic(pos + [size * 0.5 + x * (size * 0.5 - d * 0.5) - d * 0.5, size * 0.5 + y * (size * 0.5 - d * 0.5) - d * 0.5], [d, d],
		"textures/pad/dot.png", (m > dz) ? '1 1 1' : '0.6 0.6 0.6', 1, 0);
	sui_text([pos_x + size * 0.5 - stringwidth(label, TRUE, MENU_TEXT_SMALL) * 0.5, pos_y + size + 2], MENU_TEXT_SMALL, label, MENU_TEXT_2, 1, 0);
};

void(vector pos, float key, string text) controller_row =
{
	sui_pic(pos, [12, 12], Pad_IconName(key), '1 1 1', 1, 0);
	sui_text(pos + [15, 2], MENU_TEXT_SMALL, text, MENU_TEXT_1, 1, 0);
};

void() controller_menu =
{
	vector realsize = getproperty(VF_SCREENVSIZE);
	vector size = [360, 330];
	float x = 10;
	float y = 26;
	float width = 158;
	float old;

	sui_pic([0,0], [realsize_x, realsize_y], "textures/background.jpg", '0.5 0.5 0.5', 1, 0);
	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, 4], MENU_TEXT_MEDIUM, "Controller", MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	settings_slider_seta([x, y], [width, 28], [0.2, 2.5, 46], "tremor_pad_look", "Look Speed", "%.2f");
	y += 27;
	settings_slider_seta([x, y], [width, 28], [0.2, 2.5, 46], "tremor_pad_looky", "Up / Down Speed", "%.2f");
	y += 27;
	settings_slider_seta([x, y], [width, 28], [1, 3, 20], "tremor_pad_curve", "Fine Aim", "%.1f");
	y += 27;
	settings_slider_seta([x, y], [width, 28], [0, 1, 20], "tremor_pad_boost", "Turn Boost", "%.2f");
	y += 27;
	settings_slider_seta([x, y], [width, 28], [0.05, 0.5, 45], "tremor_pad_lookdz", "Look Dead Zone", "%.2f");
	y += 27;
	settings_slider_seta([x, y], [width, 28], [0.05, 0.5, 45], "tremor_pad_movedz", "Move Dead Zone", "%.2f");
	y += 27;
	old = cvar("tremor_pad_rumble");
	settings_slider_seta([x, y], [width, 28], [0, 1, 20], "tremor_pad_rumble", "Rumble", "%.2f");
	if (cvar("tremor_pad_rumble") != old && pad_active)
	{
		pad_test_rumble = time + 0.25;
		cvar_set("xinput_leftvibrator", ftos(cvar("tremor_pad_rumble") * 0.6));
		cvar_set("xinput_rightvibrator", ftos(cvar("tremor_pad_rumble") * 0.6));
	}
	y += 31;

	if (settings_checkbox("pad_inverty", [x, y], width, "Invert Up / Down", autocvar_tremor_pad_inverty != 0))
		settings_setflag("tremor_pad_inverty", !autocvar_tremor_pad_inverty);
	y += 15;
	if (settings_checkbox("pad_analog", [x, y], width, "Light Tilt Walks", autocvar_tremor_pad_analog != 0))
		settings_setflag("tremor_pad_analog", !autocvar_tremor_pad_analog);
	y += 15;
	if (settings_checkbox("pad_sprint", [x, y], width, "Click to Sprint (no hold)", autocvar_tremor_pad_sprint != 0))
		settings_setflag("tremor_pad_sprint", !autocvar_tremor_pad_sprint);
	y += 15;
	if (settings_checkbox("pad_icons", [x, y], width, "Show Button Pictures", autocvar_tremor_pad_icons != 0))
		settings_setflag("tremor_pad_icons", !autocvar_tremor_pad_icons);

	// Right side: live sticks, then what does what
	x = 186;
	controller_sticktest([x + 12, 28], 56, 0, bound(0.05, cvar("tremor_pad_movedz"), 0.8), "Move");
	controller_sticktest([x + 96, 28], 56, 1, bound(0.05, cvar("tremor_pad_lookdz"), 0.8), "Look");
	if (!pad_seen)
		sui_text([x, 98], MENU_TEXT_SMALL, "Press any controller button to begin", '1 0.8 0.35', 0.7 + 0.3 * sin(time * 4), 0);
	else
		sui_text([x, 98], MENU_TEXT_SMALL, "Controller ready", '0.5 0.95 0.5', 1, 0);

	y = 112;
	controller_row([x, y], K_GP_A, "Jump / Dodge");		controller_row([x + 88, y], K_GP_RTRIGGER, "Attack");
	y += 14;
	controller_row([x, y], K_GP_B, "Block");			controller_row([x + 88, y], K_GP_LSHOULDER, "Lock on");
	y += 14;
	controller_row([x, y], K_GP_X, "Use / Talk");		controller_row([x + 88, y], K_GP_RSHOULDER, "Next Target");
	y += 14;
	controller_row([x, y], K_GP_Y, "Cast Magic");		controller_row([x + 88, y], K_GP_LTHUMB, "Sprint");
	y += 14;
	controller_row([x, y], K_GP_DPAD_UP, "Hotbar 1-4");	controller_row([x + 88, y], K_GP_RTHUMB, "Camera");
	y += 14;
	controller_row([x, y], K_GP_MENU, "Menu");			controller_row([x + 88, y], K_GP_VIEW, "Cursor");
	y += 18;
	sui_text([x, y], MENU_TEXT_SMALL, "Locked on: flick the right stick", MENU_TEXT_2, 1, 0);
	y += 10;
	sui_text([x, y], MENU_TEXT_SMALL, "to change target", MENU_TEXT_2, 1, 0);
	y += 15;
	sui_pic([x, y - 3], [13, 13], Pad_IconName(K_GP_LTRIGGER), '1 1 1', 1, 0);
	sui_text([x + 16, y], MENU_TEXT_SMALL, "Hold, then:", '1 0.8 0.35', 1, 0);
	y += 14;
	controller_row([x, y], K_GP_A, "Inventory");		controller_row([x + 88, y], K_GP_LTHUMB, "Sneak");
	y += 14;
	controller_row([x, y], K_GP_B, "Character");		controller_row([x + 88, y], K_GP_MENU, "Social");
	y += 14;
	controller_row([x, y], K_GP_X, "Magic");			controller_row([x + 88, y], K_GP_VIEW, "Chat");
	y += 14;
	controller_row([x, y], K_GP_Y, "Quest Log");		controller_row([x + 88, y], K_GP_DPAD_UP, "Hotbar 5-8");
	y += 14;
	sui_pic([x + 73, y], [12, 12], Pad_IconName(K_GP_LSHOULDER), '1 1 1', 1, 0);
	controller_row([x + 88, y], K_GP_RSHOULDER, "Hotbar 9-10");

	if (my_button("pad_back", [10, 306], [50, 18], "Back"))
		current_menu = MENU_SETTINGS;
	if (my_button("pad_defaults", [68, 306], [100, 18], "Reset to Defaults"))
	{
		string defs = "tremor_pad_look 1 tremor_pad_looky 1 tremor_pad_curve 1.5 tremor_pad_boost 0.4 tremor_pad_lookdz 0.2 tremor_pad_movedz 0.2 tremor_pad_rumble 0.8 tremor_pad_inverty 0 tremor_pad_analog 1 tremor_pad_sprint 1 tremor_pad_icons 1";
		float n = tokenize(defs);
		for (float i = 0; i < n; i += 2)
		{
			cvar_set(argv(i), argv(i + 1));
			localcmd(sprintf("seta %s %s\n", argv(i), argv(i + 1)));
		}
	}

	sui_set_default_kb_focus("tremor_pad_looksldr");
	if (sui_listen_back())
		current_menu = MENU_SETTINGS;
	sui_pop_frame();
};

void() help_menu =
{
	vector pos = [0, 0];
	vector size = [360, 280];
	vector realsize = getproperty(VF_SCREENVSIZE);
	
	// Draw background
	vector bg_size = [realsize_x, realsize_y];
	sui_pic([0,0], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, 4], MENU_TEXT_MEDIUM, "Help", MENU_TEXT_1, 1, 0);

	float xpos = 0;
	float ypos = 32;
	sui_text([xpos, ypos], MENU_TEXT_SMALL, "Bunch of Help and About", MENU_TEXT_1, 1, 0);

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
	my_button("hlp_back", [-8, -8], [80, 20], "Back") ? current_menu = MENU_MAIN : 0;

	if (sui_listen_back())
		current_menu = MENU_MAIN;

	sui_pop_frame();	
};

void() credits_menu =
{
    vector pos = [0, 0];
    vector size = [360, 280];
    vector realsize = getproperty(VF_SCREENVSIZE);

    // Draw background
    vector bg_size = [realsize_x, realsize_y];
    sui_pic([0,0], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

    sui_push_frame(pos, size);

    sui_fill([0, 0], size, MENU_BG, 0.75, 0);
    sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

    sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
    sui_text([0, 4], MENU_TEXT_MEDIUM, "Credits", [1,1,1], 1, 0);

    float xpos = 6;
    float ypos = 32;
    float lineHeight = 8;

    sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
    string lines[] = {
        "^1haze^7 - Particles, textures, general help, server hosting",
        "^1spoike^7 - FTEQW help, programming help",
        "^1shpuld^7 - SUI base",
        "^1Ilya.Anchouz.Danilov^7 - Female player model",
        "^1MMC Works^7 - Low poly trees, flowers and grass pack",
        "^1WisCorp^7 - Play testing & bug reports",
        "^1terra_32^7 - Play testing & suggestions",
		"^1Titanas YT^7 - School of fish"
    };

	//int numLines = lineHeight;
	for (int i = 0; i < lines.length; i++) // number of credit lines
		sui_text([xpos, ypos + lineHeight*i], MENU_TEXT_SMALL, lines[i], [1,1,1], 1, 0);

    sui_set_align([SUI_ALIGN_END, SUI_ALIGN_END]);
    my_button("hlp_back", [-8, -8], [80, 20], "Back") ? current_menu = MENU_MAIN : 0;

    if (sui_listen_back())
        current_menu = MENU_MAIN;

    sui_pop_frame();    
};

string server_ip;
float connect_text;
void() connect_mainserver =
{
	string line;

	float v = fopen("server.txt", FILE_READ);
	if (v >= 0) // file exists
	{
		if ((line = fgets(v)))
			server_ip = line;
		fclose(v);
		if (server_ip == "")
		{
			print ("^1Empty File:^7 data/server.txt\n");
			return;
		}
		AutoReconnect_Reset();
		cvar_set("tremor_no_autoreconnect", "0");
		cvar_set("tremor_autoreconnect_login", "0");
		localcmd(sprintf("connect %s\n", server_ip));
		connect_text = TRUE; // flash connect message on screen
		m_toggle(0); // close menu
		return;
	}
	else
		print ("^2Missing File:^7 data/server.txt\n");
};

// =====================
// MULTIPLAYER PANEL (2026-12-10)
// Multiplayer on the main menu opens this panel: connect to the main server
// (address from data/server.txt, see connect_mainserver), or type a custom
// server address + port. "Save Server" remembers the custom server in the
// cvars tremor_srv_host / tremor_srv_port / tremor_srv_save (seta = kept in
// the user's config) and fills the boxes in next time. With the toggle off,
// connecting forgets any previously saved server.
// The address is checked against a whitelist (letters, digits . - _), the port
// must be 1-65535, so nothing typed here can break out of the connect command.
// =====================
#define SRV_DEFAULT_PORT_STR "27500"
#define SRV_HOST_CHARS "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"
const float SRV_MAX_HOST = 64;
const float SRV_MAX_PORT = 5;

string autocvar_tremor_srv_host;
string autocvar_tremor_srv_port;
var float autocvar_tremor_srv_save = 0;

string srv_host;
string srv_port;
float srv_cur_host;
float srv_cur_port;
float srv_save;
string srv_error;

// Returns "" when host/port are usable, otherwise a short message for the player.
string(string host, string port) Srv_Validate =
{
	float i;
	float n;
	float p;
	string c;

	if (host == "")
		return "Enter a server address.";

	n = strlen(host);
	if (n > SRV_MAX_HOST)
		return "Address is too long.";
	for (i = 0; i < n; i++)
	{
		c = substring(host, i, 1);
		if (strstrofs(SRV_HOST_CHARS, c) < 0)
			return "Address: use letters, numbers . - _ only.";
	}

	if (port != "")
	{
		n = strlen(port);
		if (n > SRV_MAX_PORT)
			return "Port must be 1-65535.";
		for (i = 0; i < n; i++)
		{
			c = substring(port, i, 1);
			if (strstrofs("0123456789", c) < 0)
				return "Port must be a number (1-65535).";
		}
		p = stof(port);
		if (p < 1)
			return "Port must be 1-65535.";
		if (p > 65535)
			return "Port must be 1-65535.";
	}
	return "";
};

// Opens the panel, filling the boxes from the saved server if there is one.
void() multiplayer_open =
{
	srv_error = "";
	srv_cur_host = 0;
	srv_cur_port = 0;
	srv_save = FALSE;
	srv_host = "";
	srv_port = "";
	if (autocvar_tremor_srv_save >= 1)
	{
		srv_save = TRUE;
		srv_host = strcat(autocvar_tremor_srv_host, "");
		srv_port = strcat(autocvar_tremor_srv_port, "");
	}
	if (srv_port == "")
		srv_port = SRV_DEFAULT_PORT_STR;
	current_menu = MENU_MULTIPLAYER;
};

void() connect_customserver =
{
	string host = strtrim(srv_host);
	string port = strtrim(srv_port);
	string err = Srv_Validate(host, port);
	if (err != "")
	{
		srv_error = err;
		return;
	}

	// Normalised port (drops leading zeros); empty = engine default port
	string portclean = "";
	string addr = host;
	if (port != "")
	{
		portclean = ftos(stof(port));
		addr = strcat(host, ":", portclean);
	}

	if (srv_save)
	{
		localcmd(sprintf("seta tremor_srv_host \"%s\"\n", host));
		localcmd(sprintf("seta tremor_srv_port \"%s\"\n", portclean));
		localcmd("seta tremor_srv_save 1\n");
	}
	else
	{
		// toggle off: don't keep this server (or an older saved one)
		localcmd("seta tremor_srv_host \"\"\n");
		localcmd("seta tremor_srv_port \"\"\n");
		localcmd("seta tremor_srv_save 0\n");
	}

	srv_error = "";
	AutoReconnect_Reset();
	cvar_set("tremor_no_autoreconnect", "0");
	cvar_set("tremor_autoreconnect_login", "0");
	localcmd(sprintf("connect %s\n", addr));
	connect_text = TRUE; // flash connect message on screen
	m_toggle(0); // close menu
};

void() multiplayer_menu =
{
	vector realsize = getproperty(VF_SCREENVSIZE);

	// Draw background
	vector bg_size = [realsize_x, realsize_y];
	sui_pic([0,0], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	vector pos = [0, 0];
	vector size = [360, 270];

	// Is a text box being typed in? Decided before the boxes are drawn, because
	// Esc inside a box defocuses it (that Esc must not also leave the panel).
	float typing = sui_is_last_clicked("srv_ip");
	if (sui_is_last_clicked("srv_port"))
		typing = TRUE;
	if (typing)
	{
		// arrow keys / WASD belong to the text box, not to menu navigation
		sui_hijack_kb_nav(KB_DIR_UP);
		sui_hijack_kb_nav(KB_DIR_DOWN);
		sui_hijack_kb_nav(KB_DIR_LEFT);
		sui_hijack_kb_nav(KB_DIR_RIGHT);
	}

	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, 4], MENU_TEXT_MEDIUM, "Multiplayer", MENU_TEXT_1, 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	float xpos = 8;
	float fullw = size_x - 16;

	// Main server
	sui_text([xpos, 32], MENU_TEXT_SMALL, "Official Server", MENU_TEXT_1, 1, 0);
	if (my_button("mp_main", [xpos, 46], [fullw, 24], "Connect to Main Server"))
		connect_mainserver();

	sui_fill([xpos, 80], [fullw, 1], MENU_BORDER, 0.6, 0);

	// Custom server
	sui_text([xpos, 90], MENU_TEXT_SMALL, "Custom Server", MENU_TEXT_1, 1, 0);
	sui_text([xpos, 108], MENU_TEXT_SMALL, "IP / Address", MENU_TEXT_2, 1, 0);
	sui_text([244, 108], MENU_TEXT_SMALL, "Port", MENU_TEXT_2, 1, 0);

	text_input_control("srv_ip", [xpos, 120], [228, 20], SRV_MAX_HOST, srv_host, srv_cur_host);
	sui_cap_input_length(SRV_MAX_HOST, srv_host, srv_cur_host);
	sui_border_box([xpos, 120], [228, 20], 1, MENU_BORDER, 0.3, 0);

	text_input_control("srv_port", [244, 120], [108, 20], SRV_MAX_PORT, srv_port, srv_cur_port);
	sui_cap_input_length(SRV_MAX_PORT, srv_port, srv_cur_port);
	sui_border_box([244, 120], [108, 20], 1, MENU_BORDER, 0.3, 0);

	// Save toggle
	if (my_button("srv_save", [xpos, 150], [110, 20], "Save Server"))
		srv_save = !srv_save;
	if (srv_save)
		sui_text([xpos + 118, 156], MENU_TEXT_SMALL, "On", '0.55 0.95 0.6', 1, 0);
	else
		sui_text([xpos + 118, 156], MENU_TEXT_SMALL, "Off", MENU_TEXT_2, 1, 0);
	sui_text([xpos, 174], MENU_TEXT_SMALL, "On: remembered and filled in next time.", MENU_TEXT_2, 0.8, 0);

	if (my_button("srv_connect", [xpos, 190], [fullw, 24], "Connect"))
		connect_customserver();

	if (srv_error != "")
		sui_text([xpos, 222], MENU_TEXT_SMALL, srv_error, '1 0.45 0.45', 1, 0);

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	if (my_button("mp_back", [8, -8], [40, 20], "Back"))
		current_menu = MENU_MAIN;

	// Enter with the keyboard cursor: connects to the custom server while typing
	if (typing)
		sui_set_default_kb_focus("srv_connect");
	else
		sui_set_default_kb_focus("mp_main");

	// Always listen for Esc (so it never closes the whole menu), but only
	// go back when no text box was being typed in.
	float back_pressed = sui_listen_back();
	if (back_pressed)
		if (!typing)
			current_menu = MENU_MAIN;

	sui_pop_frame();
};

void() singleplayer_button =
{
	connect_text = FALSE;
	m_toggle(0); // close menu
	cvar_set("tremor_no_autoreconnect", "1");
	// mapcluster arg must be the node name after load ("world.hmp", see sv_triggers.qc):
	// the login redirect looks up ":" + this string with an exact strcmp.
	localcmd("ssv * quit;mapcluster world.hmp\n");
};

// Title screen fire embers (2026-12-08): glowing embers that rise and swirl
// over the background image, behind the logo and buttons. Each ember drifts
// upward and wanders side to side on two sines at different rates, so the
// motion reads as a slow swirl rather than a straight rise, it flickers as
// it goes, and it spins at its own speed and direction. When an ember leaves
// the top it respawns at the bottom with a fresh random position, speed,
// size, warmth and spin. Drawn with two dedicated sprites made for this
// (textures/ember_glow.png, soft round glow, and textures/ember_streak.png,
// an elongated comet streak whose long axis makes the spin visible), tinted
// orange-yellow per ember and rotated with drawrotpic around the ember's
// centre. The sprites are RGBA with transparent corners and have unique
// names on purpose: the earlier glow.png shared its basename with an opaque
// glow.tga (black background, no alpha) in the same folder, and the engine
// could resolve the name to the opaque file, which drew as a black box.
// Menu progs only (menu.dat); no server/client change. Flooded 2026-12-08:
// 500 embers (was 48, then 150) so the title screen is thick with embers.
#define TITLE_EMBERS 500

float ember_have;
float ember_last_time;
float ember_x[TITLE_EMBERS];
float ember_y[TITLE_EMBERS];
float ember_speed[TITLE_EMBERS];  // rise speed, px/sec
float ember_size[TITLE_EMBERS];   // px
float ember_phase[TITLE_EMBERS];  // swirl/flicker phase
float ember_heat[TITLE_EMBERS];   // 0 = deep red, 1 = bright yellow-white
float ember_alpha[TITLE_EMBERS];  // base alpha
float ember_tex[TITLE_EMBERS];    // 0 = soft glow, 1 = comet streak
float ember_swayamp[TITLE_EMBERS];  // sideways sway amplitude, px
float ember_swayfreq[TITLE_EMBERS]; // sideways sway frequency
float ember_twink[TITLE_EMBERS];  // 1 = twinkles in and out, 0 = gentle flicker
float ember_spin[TITLE_EMBERS];   // spin speed, degrees/sec (sign = direction)
float ember_angle[TITLE_EMBERS];  // current rotation, degrees

// Give ember i fresh random motion/appearance. anywhere = TRUE spreads it
// over the whole screen (first fill); FALSE puts it just below the bottom
// edge (respawn after leaving the top).
void(float i, vector screensize, float anywhere) TitleEmber_Randomize =
{
	ember_x[i] = random() * screensize_x;
	if (anywhere)
		ember_y[i] = random() * screensize_y;
	else
		ember_y[i] = screensize_y + 12;
	ember_speed[i] = 6 + random() * 24;
	// Size biased small (random squared): many tiny sparks, a few big ones.
	ember_size[i] = 2 + random() * random() * 12;
	ember_phase[i] = random() * 6.283;
	ember_heat[i] = random();
	ember_alpha[i] = 0.35 + random() * 0.5;
	ember_tex[i] = (random() < 0.5) ? 0 : 1;
	ember_swayamp[i] = 8 + random() * 32;
	ember_swayfreq[i] = 0.3 + random() * 0.6;
	ember_twink[i] = (random() < 0.35) ? 1 : 0;
	// Spin: random speed (20-150 degrees/sec) and random direction.
	if (random() < 0.5)
		ember_spin[i] = 20 + random() * 130;
	else
		ember_spin[i] = -(20 + random() * 130);
	ember_angle[i] = random() * 360;
};

void(vector screensize, vector shake_ofs) TitleEmbers_Draw =
{
	float i;
	float dt;
	float sway;
	float ex;
	float a;
	float half;
	vector col;
	vector centre;
	string pic;

	if (!ember_have)
	{
		for (i = 0; i < TITLE_EMBERS; i++)
			TitleEmber_Randomize(i, screensize, TRUE);
		ember_last_time = time;
		ember_have = TRUE;
	}

	// Frame time from the menu clock (frametime is not used by the menu
	// progs); clamped so a first frame or a long pause cannot teleport embers.
	dt = time - ember_last_time;
	ember_last_time = time;
	if (dt < 0)
		dt = 0;
	if (dt > 0.1)
		dt = 0.1;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	for (i = 0; i < TITLE_EMBERS; i++)
	{
		// Rise, and respawn at the bottom when off the top.
		ember_y[i] = ember_y[i] - ember_speed[i] * dt;
		if (ember_y[i] < -12)
			TitleEmber_Randomize(i, screensize, FALSE);

		// If the window got narrower since this ember spawned, pull it back on screen.
		if (ember_x[i] > screensize_x)
			ember_x[i] = random() * screensize_x;

		// Spin at this ember's own speed and direction.
		ember_angle[i] = ember_angle[i] + ember_spin[i] * dt;
		if (ember_angle[i] >= 360)
			ember_angle[i] = ember_angle[i] - 360;
		if (ember_angle[i] < 0)
			ember_angle[i] = ember_angle[i] + 360;

		// Swirl: two sines at this ember's own rate and amplitude, so the
		// sideways drift wanders instead of ticking back and forth.
		sway = sin(time * ember_swayfreq[i] + ember_phase[i]) * ember_swayamp[i]
			+ sin(time * ember_swayfreq[i] * 0.37 + ember_phase[i] * 1.7) * ember_swayamp[i] * 0.6;
		ex = ember_x[i] + sway;

		// Twinklers fade in and out over a couple of seconds; the rest just
		// flicker gently, so embers glow and dim like real embers.
		if (ember_twink[i])
			a = ember_alpha[i] * (0.5 + 0.5 * sin(time * 1.4 + ember_phase[i] * 2.3));
		else
			a = ember_alpha[i] * (0.65 + 0.35 * sin(time * 2.1 + ember_phase[i] * 2.3));
		// Heat colour: deep red through orange to bright yellow-white.
		col = [1, 0.12 + 0.8 * ember_heat[i], 0.02 + 0.3 * ember_heat[i]];

		// Two sprite shapes for variety; the streak's long axis makes the
		// spin visible, the round glow just tumbles in place. drawrotpic
		// draws the pic rotated by ember_angle around its own centre.
		// drawrotpic mins/maxs are relative to the pivot (m_defs.qc:
		// "use mins+maxs of half the size with mins negated"), NOT
		// absolute screen coords; passing centre+-half draws at double
		// position (the bug that put the logo burst flash in the
		// bottom-right corner). The sprites are RGBA with
		// transparent corners and unique names, so no black box.
		if (ember_tex[i] < 0.5)
			pic = "textures/ember_glow.png";
		else
			pic = "textures/ember_streak.png";
		half = ember_size[i] * 0.5;
		// shake_ofs is the logo-intro screen shake offset ([0,0] at rest),
		// applied to the draw position only, never to the ember's own motion.
		centre = [ex + shake_ofs_x, ember_y[i] + shake_ofs_y];
		drawrotpic(centre, [-half, -half, 0], [half, half, 0], pic, col, a, ember_angle[i]);
	}
};

// Title logo intro (2026-12-15): SNES Mode 7 style fly-in. The logo lies
// back like a ground plane (tilted heavily around its horizontal axis, top
// edge far away), rotating around the vertical axis like a turntable while
// flying toward the screen and tilting up to face the viewer, then slams
// flat into place just as the splash fade clears, shakes the whole title
// screen, plays a smash sound and bursts into fire particles, then settles
// into the usual pulsing logo.
// Everything is keyed to splash_time (set by m_init in m_main.qc): the
// flight runs for LOGO_INTRO_FLIGHT seconds ending exactly at splash_time,
// the impact shake and scale overshoot run for LOGO_INTRO_SHAKE seconds
// after it. Before the flight the logo is not drawn at all (the splash
// covers the screen anyway); after the shake the resting draw below is the
// original code with shake offset [0,0] and overshoot 0, so there is no
// pop. Returning from Settings/Help/Credits never replays it (splash_time
// is in the past); it replays when m_init reruns the splash. Menu progs
// only (menu.dat).
#define LOGO_INTRO_FLIGHT 0.8       // seconds of flight before impact
#define LOGO_INTRO_TILT 75          // start tilt back, degrees (0 = facing viewer)
#define LOGO_INTRO_YAW 720          // total turntable yaw over the flight, degrees (sign flips direction)
#define LOGO_INTRO_START_SCALE 0.18 // logo size at flight start, fraction of resting size
#define LOGO_INTRO_STRIPS 96        // horizontal strips the flying logo is projected in
#define LOGO_INTRO_FOCAL 1.3        // perspective focal length, multiple of screen height
#define LOGO_INTRO_SHAKE 0.4        // seconds of screen shake after impact
#define LOGO_INTRO_SHAKE_AMP 12     // shake amplitude at impact, px (decays to 0)
#define LOGO_INTRO_OVERSHOOT 0.03   // impact scale overshoot, fraction (decays to 0)
#define LOGO_INTRO_BURST_COUNT 300  // fire burst particles spawned at impact
#define LOGO_INTRO_BURST_LIFE 1.5   // longest burst particle lifetime, seconds
#define LOGO_INTRO_BURST_SPEED 1.0  // burst speed multiplier
#define LOGO_INTRO_BURST_SIZE 1.0   // burst particle size multiplier
#define LOGO_INTRO_BURST_FLASH 0.28 // white-hot core flash duration, seconds

float logo_smash_played_for; // splash_time value the smash sound already played for
vector logo_shake_ofs;       // this frame's shake offset, [0,0] when not shaking
float logo_shake_env;        // shake envelope: 1 at impact, decaying to 0

// Fire burst at impact (2026-12-15): one-shot particle explosion when the
// logo smacks the screen, spawned by the same guard that plays the smash
// sound, so it fires exactly once at impact and never late. Particle state
// is an analytic function of age (time - burst_birth) rather than
// dt-integrated: displacement is the closed-form integral of a velocity
// easing linearly to rest, plus constant vertical acceleration, so a frame
// hitch or a trip into Settings mid-burst cannot teleport or freeze the
// particles and the burst dies on schedule whatever menu is showing. Two
// classes: fast streak sparks that arc and rain down under gravity, and
// larger soft-glow fireballs that billow upward on buoyant rise, over a
// brief white-hot core flash at birth. Colour cools white-yellow ->
// orange -> deep red over life (the ember heat model), alpha and size
// shrink away. Drawn last in main_menu, over the logo and buttons: it is
// exploding off the screen surface, it is gone in about a second and a
// half, and clicks are unaffected. Reuses the ember sprites; no new assets.
float burst_active;
float burst_birth;   // time the burst spawned (the impact frame)
vector burst_centre; // logo centre at spawn, raw screen coords
float burst_screen_h; // screen height at spawn, for core flash sizing
float burst_ox[LOGO_INTRO_BURST_COUNT];    // spawn offset from centre, px
float burst_oy[LOGO_INTRO_BURST_COUNT];
float burst_vx[LOGO_INTRO_BURST_COUNT];    // initial velocity, px/sec
float burst_vy[LOGO_INTRO_BURST_COUNT];
float burst_life[LOGO_INTRO_BURST_COUNT];  // seconds
float burst_size[LOGO_INTRO_BURST_COUNT];  // px at birth
float burst_tex[LOGO_INTRO_BURST_COUNT];   // 0 = soft glow, 1 = comet streak
float burst_alpha[LOGO_INTRO_BURST_COUNT]; // peak alpha
float burst_accel[LOGO_INTRO_BURST_COUNT]; // vertical accel px/sec^2 (negative = buoyant rise)
float burst_spin[LOGO_INTRO_BURST_COUNT];  // spin speed, degrees/sec
float burst_angle[LOGO_INTRO_BURST_COUNT]; // rotation at birth, degrees
float burst_phase[LOGO_INTRO_BURST_COUNT]; // flicker phase

void(vector centre, vector realsize) LogoBurst_Spawn =
{
	float i;
	float k;
	float ox;
	float oy;
	float speed;
	vector dir;

	burst_active = TRUE;
	burst_birth = time;
	burst_centre = centre;
	k = realsize_y / 1080; // speeds/sizes below are tuned at 1080p
	burst_screen_h = realsize_y;

	for (i = 0; i < LOGO_INTRO_BURST_COUNT; i++)
	{
		// Spawn across the logo face, denser at the centre (triangular
		// distribution), so the whole logo smacking erupts rather than
		// a single point.
		ox = (random() + random() - 1) * 0.38 * realsize_x;
		oy = (random() + random() - 1) * 0.24 * realsize_y;
		burst_ox[i] = ox;
		burst_oy[i] = oy;
		// Burst outward from the centre, with jitter.
		dir = [ox, oy, 0];
		if (vlen(dir) < 1)
			dir = [random() * 2 - 1, random() * 2 - 1, 0];
		dir = normalize(dir);
		dir = dir + [(random() - 0.5) * 0.9, (random() - 0.5) * 0.9, 0];
		dir = normalize(dir);
		if (random() < 0.55)
		{
			// Spark: small, fast streak, arcs down under gravity.
			burst_tex[i] = 1;
			speed = (600 + random() * 1000) * k * LOGO_INTRO_BURST_SPEED;
			burst_size[i] = (4 + random() * 8) * k * LOGO_INTRO_BURST_SIZE;
			burst_life[i] = LOGO_INTRO_BURST_LIFE * (0.35 + 0.5 * random());
			burst_alpha[i] = 0.9;
			burst_accel[i] = (220 + random() * 340) * k;
			if (random() < 0.5)
				burst_spin[i] = 240 + random() * 480;
			else
				burst_spin[i] = -(240 + random() * 480);
		}
		else
		{
			// Fireball: large soft glow, slower, buoyant rise.
			burst_tex[i] = 0;
			speed = (120 + random() * 440) * k * LOGO_INTRO_BURST_SPEED;
			burst_size[i] = (36 + random() * 74) * k * LOGO_INTRO_BURST_SIZE;
			burst_life[i] = LOGO_INTRO_BURST_LIFE * (0.55 + 0.45 * random());
			burst_alpha[i] = 0.34;
			burst_accel[i] = -(140 + random() * 240) * k;
			if (random() < 0.5)
				burst_spin[i] = 30 + random() * 90;
			else
				burst_spin[i] = -(30 + random() * 90);
		}
		burst_vx[i] = dir_x * speed;
		burst_vy[i] = dir_y * speed - speed * 0.12; // slight upward bias
		burst_angle[i] = random() * 360;
		burst_phase[i] = random() * 6.283;
	}
};

void() LogoBurst_Draw =
{
	float i;
	float age;
	float t;
	float frac;
	float stop;
	float tt;
	float disp;
	float heat;
	float a;
	float half;
	float flash_env;
	vector col;
	vector centre;
	string pic;

	if (!burst_active)
		return;
	age = time - burst_birth;
	if (age < 0)
		return;
	if (age > LOGO_INTRO_BURST_LIFE)
	{
		burst_active = FALSE;
		return;
	}

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	// White-hot core flash: three layered glows at the logo centre,
	// decaying quadratically over LOGO_INTRO_BURST_FLASH seconds, under
	// the particles. Sizes are fractions of screen height.
	if (age < LOGO_INTRO_BURST_FLASH)
	{
		flash_env = 1 - age / LOGO_INTRO_BURST_FLASH;
		flash_env = flash_env * flash_env;
		centre = burst_centre + logo_shake_ofs;
		half = 0.575 * burst_screen_h;
		drawrotpic(centre, [-half, -half, 0], [half, half, 0], "textures/ember_glow.png", [1, 0.75, 0.4], 0.55 * flash_env, 0);
		half = 0.375 * burst_screen_h;
		drawrotpic(centre, [-half, -half, 0], [half, half, 0], "textures/ember_glow.png", [1, 0.9, 0.65], 0.75 * flash_env, 0);
		half = 0.21 * burst_screen_h;
		drawrotpic(centre, [-half, -half, 0], [half, half, 0], "textures/ember_glow.png", [1, 0.98, 0.92], 0.95 * flash_env, 0);
	}

	for (i = 0; i < LOGO_INTRO_BURST_COUNT; i++)
	{
		t = age;
		if (t < burst_life[i])
		{
			frac = t / burst_life[i];
			// Drag: velocity eases linearly to rest at stop = 85% of
			// life; disp is the closed-form displacement integral,
			// clamped once stopped so particles never drift backwards.
			stop = burst_life[i] * 0.85;
			tt = bound(0, t, stop);
			disp = tt - tt * tt / (2 * stop);
			centre = [burst_centre_x + burst_ox[i] + burst_vx[i] * disp + logo_shake_ofs_x,
				burst_centre_y + burst_oy[i] + burst_vy[i] * disp + 0.5 * burst_accel[i] * t * t + logo_shake_ofs_y, 0];
			// Cool white-yellow -> orange -> deep red; stays hot
			// early, cools fast at the end.
			heat = 1 - frac * frac;
			col = [1, 0.12 + 0.8 * heat, 0.02 + 0.3 * heat];
			a = burst_alpha[i] * (1 - frac) * (0.88 + 0.12 * sin(time * 23 + burst_phase[i] * 7));
			if (burst_tex[i] < 0.5)
				pic = "textures/ember_glow.png";
			else
				pic = "textures/ember_streak.png";
			half = burst_size[i] * (1 - 0.55 * frac) * 0.5;
			drawrotpic(centre, [-half, -half, 0], [half, half, 0], pic, col, a, burst_angle[i] + burst_spin[i] * t);
		}
	}
};

// Called at the top of main_menu every frame: works out the shake offset for
// this frame and fires the smash sound and fire burst once, on the first
// main-menu frame of the shake. If the player is in Settings for the whole
// shake both are skipped rather than firing late on return.
void() LogoIntro_Update =
{
	float intro_t = time - splash_time;
	float env;
	vector realsize;
	vector frame_pos;
	vector frame_size;
	float pulse;

	logo_shake_ofs = [0, 0, 0];
	logo_shake_env = 0;

	if (intro_t >= 0)
	{
		if (intro_t < LOGO_INTRO_SHAKE)
		{
			env = 1 - intro_t / LOGO_INTRO_SHAKE;
			logo_shake_env = env * env;
			logo_shake_ofs = [(random() * 2 - 1), (random() * 2 - 1), 0] * (LOGO_INTRO_SHAKE_AMP * logo_shake_env);
			if (logo_smash_played_for != splash_time)
			{
				logo_smash_played_for = splash_time;
				localsound("menu/logo_smash.wav");
				// Fire burst from the logo centre (the same centre
				// the flight lands on: frame centre x, logo centre y).
				realsize = getproperty(VF_SCREENVSIZE);
				pulse = 1 - 0.05 * sin(time * 0.2);
				frame_pos = sui_current_frame_pos();
				frame_size = sui_current_frame_size();
				LogoBurst_Spawn([frame_pos_x + frame_size_x * 0.5, frame_pos_y + realsize_y * pulse * 0.5, 0], realsize);
			}
		}
	}
};

// Draws the logo texture as a flat plane in perspective, Mode 7 style:
// tilted back around its horizontal axis (top edge far away) and yawed
// around the vertical axis like a turntable, rendered as horizontal strips
// via drawsubpic in raw screen coordinates (the same space sui_pic draws
// in). Tilt is applied first, then yaw around the screen-vertical axis, so
// each strip stays horizontal: its screen y comes from projecting the
// strip's top/bottom edges at the plane centre, its width from the
// yaw-foreshortened plane width at the strip's depth, and its centre x is
// sheared by the strip's depth under yaw (the turntable skew). The exact
// trapezoid skew within a strip is approximated away; at tilt 0 / yaw 0
// the strips tile exactly onto the resting rect. Strip heights overlap by
// 1px to hide filtering seams.
void(vector centre, float plane_w, float plane_h, float tilt_deg, float yaw_deg, float focal, vector colour) Logo_DrawPlane =
{
	float tilt = tilt_deg * (M_PI / 180);
	float yaw = yaw_deg * (M_PI / 180);
	float ct = cos(tilt);
	float st = sin(tilt);
	float cy = cos(yaw);
	float sy = sin(yaw);
	float acy = fabs(cy);
	float strip_h = plane_h / LOGO_INTRO_STRIPS;
	float dv = 1 / LOGO_INTRO_STRIPS;
	float i;
	float y_top;
	float y_bot;
	float y_mid;
	float k_top;
	float k_bot;
	float k_mid;
	float scr_top;
	float scr_bot;
	float scr_cx;
	float scr_w;

	for (i = 0; i < LOGO_INTRO_STRIPS; i++)
	{
		y_top = -plane_h * 0.5 + i * strip_h;
		y_bot = y_top + strip_h;
		y_mid = y_top + strip_h * 0.5;
		// Perspective factor at the strip edges/centre (plane x = 0):
		// depth z = -y*sin(tilt)*cos(yaw), so the top edge is far away
		// when tilted back and the bottom edge is nearest the viewer.
		k_top = focal / (focal - y_top * st * cy);
		k_bot = focal / (focal - y_bot * st * cy);
		k_mid = focal / (focal - y_mid * st * cy);
		scr_top = centre_y + y_top * ct * k_top;
		scr_bot = centre_y + y_bot * ct * k_bot;
		scr_cx = centre_x - y_mid * st * sy * k_mid;
		scr_w = plane_w * acy * k_mid;
		if (scr_w > 0.01)
			drawsubpic([scr_cx - scr_w * 0.5, scr_top], [scr_w, scr_bot - scr_top + 1], "textures/logo.png", [0, i * dv, 0], [1, dv, 0], colour, 1, 0);
	}
};

// Draws the title logo in all its states: hidden behind the splash, the
// Mode 7 flight (strip projection, ending exactly on the resting rect),
// impact shake, and the resting pulse. The red shadow copy follows the
// same transform throughout.
void(vector realsize) Logo_Draw =
{
	float intro_t = time - splash_time;
	float scale = 1 - 0.05 * sin(time * 0.2);
	float s = sin(time * 0.375);
	vector colour = [3 * pow(s, 4), 0, 0]; // red tinge on text
	vector logo_size = [realsize_x, realsize_y] * scale;
	vector draw_size;
	vector logo_pos;
	float u;
	float inv;
	float tilt;
	float yaw;
	float focal;
	vector frame_pos;
	vector frame_size;
	vector centre;
	vector shadow_size;
	vector shadow_centre;

	if (intro_t < -LOGO_INTRO_FLIGHT)
		return; // still behind the splash, not flying yet

	if (intro_t < 0)
	{
		// Flight: Mode 7 plane. Yaw eases out (fast in the background,
		// decelerating to lock at exactly 0); scale eases in
		// (accelerating approach, hard stop at impact); tilt stays
		// laid back through most of the flight and flattens in the
		// final stretch, so it tilts up to face the viewer as it
		// arrives. At u = 1 tilt and yaw are 0 and the size is exactly
		// the pulse size, so the strips land on the resting rect.
		u = 1 + intro_t / LOGO_INTRO_FLIGHT; // 0 at flight start, 1 at impact
		inv = 1 - u;
		frame_pos = sui_current_frame_pos();
		frame_size = sui_current_frame_size();
		centre = [frame_pos_x + frame_size_x * 0.5, frame_pos_y + logo_size_y * 0.5, 0];
		draw_size = logo_size * (LOGO_INTRO_START_SCALE + (1 - LOGO_INTRO_START_SCALE) * u * u);
		tilt = LOGO_INTRO_TILT * (1 - u * u);
		yaw = LOGO_INTRO_YAW * inv * inv * inv;
		focal = LOGO_INTRO_FOCAL * realsize_y;
		shadow_size = draw_size + [5, 5, 0];
		shadow_centre = centre + [0, 2.5, 0]; // resting shadow sits 2.5px lower (same top, 5px taller)
		Logo_DrawPlane(shadow_centre, shadow_size_x, shadow_size_y, tilt, yaw, focal, colour);
		Logo_DrawPlane(centre, draw_size_x, draw_size_y, tilt, yaw, focal, '1 1 1');
		return;
	}

	// Impact shake and resting pulse: the original sui_pic draw, with the
	// shake offset in the position and the overshoot in the size. Both decay
	// to exactly the resting values ([0,0] and logo_size) as the shake ends.
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	logo_pos = [logo_shake_ofs_x, logo_shake_ofs_y, 0];
	draw_size = logo_size * (1 + LOGO_INTRO_OVERSHOOT * logo_shake_env);
	sui_pic(logo_pos, draw_size + [5, 5, 5], "textures/logo.png", colour, 1, 0); // logo shadow effect
	sui_pic(logo_pos, draw_size, "textures/logo.png", '1 1 1', 1, 0);
};

void() main_menu =
{
	vector realsize = getproperty(VF_SCREENVSIZE);

	// Logo intro: shake offset for this frame (and the smash sound at impact)
	LogoIntro_Update();

	// Draw background. While shaking it is drawn oversized by the shake
	// margin so the shake never reveals the screen edges; the margin is 0
	// at rest, so the resting draw is unchanged.
	float bg_margin = LOGO_INTRO_SHAKE_AMP * logo_shake_env;
	vector bg_size = [realsize_x + bg_margin * 2, realsize_y + bg_margin * 2];
	sui_pic([logo_shake_ofs_x, logo_shake_ofs_y], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	// Fire embers swirling over the background, behind the logo and buttons (2026-12-08)
	TitleEmbers_Draw(realsize, logo_shake_ofs);

	// Draw version #
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	sui_text([logo_shake_ofs_x, -10 + logo_shake_ofs_y], MENU_TEXT_SMALL, "TRPG Version Beta - Public\n", MENU_TEXT_1, 1, 0);
	sui_text([logo_shake_ofs_x, logo_shake_ofs_y], MENU_TEXT_SMALL, "^5SUI^7 powered by ^5shpuld\n", MENU_TEXT_1, 1, 0);

	// Draw logo (Mode 7 intro, impact shake, then the resting pulse)
	Logo_Draw(realsize);

	//
	// Handling the actual menu
	//

	// Button panel. The frame carries the shake offset, so the buttons'
	// hit rects move with their visuals (sui_action_element stores the
	// transformed rect). Offset is [0,0] at rest.
	// In a game it sits lower, to leave room for Resume Game above it.
	float ingame_status = clientstate();
	float panel_y = (ingame_status == 2) ? -58 : -75;
	vector pos = [25 + logo_shake_ofs_x, panel_y + logo_shake_ofs_y];
	vector size = [120, 180];
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.3, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.2, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);

	my_button("mm_start", [0, 8], [size_x - 16, 20], "Single Player") ? singleplayer_button() : 0;
	my_button("mm_connect", [0, 8 +24], [size_x - 16, 20], "Multiplayer") ? multiplayer_open() : 0; // opens the Multiplayer panel
	my_button("mm_settings", [0, 8 + 48], [size_x - 16, 20], "Settings") ? current_menu = MENU_SETTINGS : 0;
	my_button("mm_help", [0, 8 + 72], [size_x - 16, 20], "Help") ? current_menu = MENU_HELP : 0;
	my_button("mm_credits", [0, 8 + 96], [size_x - 16, 20], "Credits") ? current_menu = MENU_CREDITS : 0;
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_END]);
	if (my_button("mm_quit", [0, -8], [size_x - 16, 20], "Quit"))
	{
		cvar_set("tremor_no_autoreconnect", "1");
		localcmd("cfg_save;disconnect;quit\n");
	}

	sui_pop_frame();	

	//
	// Resume game button
	//
	if (ingame_status == 2)
	{
		pos = [25 + logo_shake_ofs_x, panel_y - 110 + logo_shake_ofs_y];
		size = [120, 20];

		sui_push_frame(pos, size);
		sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);

		my_button("mm_resume", [0, 8], [size_x - 16, 20], "Resume Game") ? m_toggle(0) : 0;

		sui_pop_frame();
	}
	
	if (serverkey("constate") == "active")
		connect_text = FALSE;

	// in a game: not on Single Player, which would start over
	sui_set_default_kb_focus((ingame_status == 2) ? "mm_resume" : "mm_start");

	// Impact fire burst, over everything (no-op once it has died).
	LogoBurst_Draw();
};

void m_drawloading (vector screensize, float opaque)
{
	vector realsize = getproperty(VF_SCREENVSIZE);
	string loading_msg = "Loading ...";
    vector bar_size = [realsize_x * 0.6, 24];
    vector bar_pos  = [(realsize_x - bar_size_x) * 0.5, realsize_y * 0.5];
	vector pct_size = [0, 0];
	
	// Draw background
	vector bg_size = [realsize_x, realsize_y];
	sui_pic([0,0], bg_size, "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_LARGE, loading_msg, MENU_TEXT_1, 1, 0);
};

void() m_close;
void(vector size) root_menu =
{
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_fill([0, 0], size, '0 0 0', 0.5, 0);
	switch (current_menu)
	{
		case MENU_MAIN: main_menu(); break;
		case MENU_SETTINGS: settings_menu(); break;
		case MENU_CONTROLLER: controller_menu(); break;
		case MENU_HELP: help_menu(); break;
		case MENU_CREDITS: credits_menu(); break;
		case MENU_MULTIPLAYER: multiplayer_menu(); break;
		default: break;
	}
};