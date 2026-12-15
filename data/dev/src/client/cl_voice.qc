//
// Proximity voice chat: mic icons, the enable/disable switch and Mic Always On
// (2026-12-15)
//
// The voice itself is FTEQW engine VoIP, set up in data/tremor-player.cfg (exec'd from
// default.cfg): push-to-talk on +voip, voicearea ranges, per-player mutes, codec profiles.
// There is no voice code on the server and none is needed here: the engine already tells
// every client who is transmitting, through the "voipspeaking" player infokey
// (INFOKEY_P_VOIPSPEAKING, cl_defs.qc), read cheaply with getplayerkeyfloat. The local
// player's mic level is "voiploudness" (0..1, local only).
//
// What this file does:
//   - HUD mic icon: dark grey while idle, bright green while the local player is
//     transmitting (Voice_DrawHUDMic).
//   - Speaking table for the name tags: which entity numbers are transmitting right now
//     (Voice_EntSpeaking, drawn beside the name in Draw_NameTag_ChatBubble, cl_hud.qc).
//   - The Voice Chat on/off switch from Menu Settings (tremor_voicechat, default on):
//     off means hear no one, no one hears you, and no mic icons.
//   - The Mic Always On switch from Menu Settings (tremor_mic_alwayson, default off):
//     voice activation instead of push-to-talk. Only has an effect while Voice Chat
//     is on; the checkbox state is remembered while voice is off.
//
// Entity -> playernum mapping: getplayerkeyfloat takes a 0-based playernum, the name tags
// iterate entities. The bridge is the "viewentity" infokey (the entity that player is
// viewing from, normally their own), the same mapping the scoreboard uses to find the
// local player's row (cl_scoreboard.qc). Spectators are skipped: their viewentity is the
// player they are watching, so their icon would land on the wrong name tag. No strings are
// read here, only getplayerkeyfloat, so the per-frame scan does not churn tempstrings.
//
// Turning voice off, and why these levers: cl_voip_play 0 stops received voice being
// played (you hear no one). Sending is blocked with cl_voip_micamp 0 (the tr_micmute
// alias): cl_voip_send cannot block push-to-talk (see below), so micamp is the lever
// that silences the mic itself. micamp is a user preference though (tr_lower /
// tr_normal / tr_boost), so the level is saved in tremor_voicechat_micamp before
// zeroing and restored when voice is turned back on. Server commands (voicearea off,
// muteall) were not used: they need a connection and would stomp the player's chosen
// voice range and per-player mutes.
//
// Mic Always On is cl_voip_send, the engine's send mode: 0 = only send while +voip is
// held (push-to-talk), 1 = voice activation (send when the mic level passes the
// engine threshold), 2 = constantly send. The toggle uses 1, not 2, so silence and
// room noise are never transmitted; the VAD tuning cvars (cl_voip_vad_threshhold,
// cl_voip_vad_delay) are left at engine defaults. The +voip button state is separate
// from the cvar, so push-to-talk keeps working while voice activation is on. While
// Voice Chat is off, cl_voip_send is forced to 0 along with play/micamp, and turning
// voice back on restores 1 if Mic Always On is still checked.
//
// Re-applying the saved state: tremor-player.cfg resets cl_voip_play / cl_voip_micamp /
// cl_voip_send on every launch, so the saved state is pushed back onto the engine
// cvars by Voice_Update (every frame in game: on the first frame after joining, on
// toggle transitions, and as a pin, so changing a cvar in the console or exec'ing a
// cfg cannot quietly diverge from the checkboxes). The settings checkboxes
// (menus/m_menu.qc) apply the same levers immediately on click, so toggling at the
// title screen or in a menu takes effect at once; the two paths are idempotent. While
// voice is on, nothing here touches cl_voip_play / cl_voip_micamp, so console and
// alias preferences rule; cl_voip_send is the Mic Always On checkbox itself, so it is
// pinned to the checkbox state in both directions.
//
// Needs, compiled before it: cl_defs.qc (infokeys, getplayerkeyfloat, player_localnum,
// maxclients), cl_hud.qc (UI(), g_height). Included after cl_hud.qc, before cl_main.qc,
// which calls Voice_Precache / Voice_WorldLoaded / Voice_Update. cl_hud.qc forward
// declares Voice_EntSpeaking for the name tags. cl_player.qc calls Voice_DrawHUDMic.
//

var float autocvar_tremor_voicechat = 1;       // Menu Settings "Voice Chat" checkbox; 0 = voice entirely off
var float autocvar_tremor_voicechat_micamp = 1; // mic level to restore when voice is turned back on
var float autocvar_tremor_mic_alwayson = 0;    // Menu Settings "Mic Always On" checkbox; 1 = voice activation

#define VOICE_MIC_PIC "progs/mic.png"
#define VOICE_MIC_COLOUR '0.55 1 0.55'      // talking green; the glyph is white, tinted by drawpic
#define VOICE_MIC_IDLE_COLOUR '0.4 0.4 0.4' // dark grey while not transmitting
#define VOICE_MAX_SPEAKING 32          // speaking entities tracked at once (plenty for proximity chat)

// Entity numbers currently transmitting, rebuilt by Voice_Update each frame.
float voice_speaking_ents[VOICE_MAX_SPEAKING];
float voice_speaking_count;

// Last on/off state pushed onto the engine cvars, so Voice_Update only acts on changes
// (plus the pin while off). voice_applied_set is FALSE until the first update after a
// world load, which is what re-applies a saved off state when joining.
float voice_applied;
float voice_applied_set;

float() Voice_Enabled =
{
	return autocvar_tremor_voicechat != 0;
};

// The cl_voip_send mode the checkboxes ask for: 1 (voice activation) only while Voice
// Chat and Mic Always On are both on, 0 (push-to-talk only) otherwise.
float() Voice_DesiredSend =
{
	if (autocvar_tremor_voicechat != 0)
	{
		if (autocvar_tremor_mic_alwayson != 0)
			return 1;
	}
	return 0;
};

// Load the mic picture now (CSQC_WorldLoaded), so it doesn't pop in on first use.
void() Voice_Precache =
{
	precache_pic(VOICE_MIC_PIC);
};

// New world: forget what was applied, so the next Voice_Update re-applies the saved
// state (joining with voice off must silence the cfg's cl_voip_play 1 / micamp 1).
void() Voice_WorldLoaded =
{
	voice_applied_set = FALSE;
	voice_speaking_count = 0;
};

// Push the off state onto the engine: hear no one, send nothing. The mic level is
// remembered first (only when it is actually up, so re-applying cannot overwrite the
// remembered level with the zero it just set). cl_voip_send goes to 0 too, so voice
// activation cannot transmit while voice is off.
void() Voice_ApplyOff =
{
	float micamp = cvar("cl_voip_micamp");
	if (micamp > 0)
		localcmd(sprintf("seta tremor_voicechat_micamp %.3f\n", micamp));
	localcmd("cl_voip_play 0\n");
	localcmd("cl_voip_micamp 0\n");
	localcmd("cl_voip_send 0\n");
};

// Push the on state back: hear everyone again, mic level back where the player left
// it, and the send mode back to whatever Mic Always On asks for.
void() Voice_ApplyOn =
{
	float micamp = autocvar_tremor_voicechat_micamp;
	if (micamp <= 0)
		micamp = 1;
	localcmd("cl_voip_play 1\n");
	localcmd(sprintf("cl_voip_micamp %.3f\n", micamp));
	localcmd(sprintf("cl_voip_send %.0f\n", Voice_DesiredSend()));
};

// Once per frame in game (CSQC_UpdateView, before the HUD draws): keep the engine cvars
// matching the Voice Chat switch, and rebuild the speaking table for the name tags.
void() Voice_Update =
{
	float enabled = Voice_Enabled();

	if (!voice_applied_set)
	{
		// First frame after joining: only the off state needs pushing (the cfg already
		// set play/micamp for the on state, and user preferences must not be stomped).
		// The send-mode pin below covers joining with Mic Always On checked.
		if (!enabled)
			Voice_ApplyOff();
		voice_applied = enabled;
		voice_applied_set = TRUE;
	}
	else if (enabled && !voice_applied)
	{
		Voice_ApplyOn();
		voice_applied = TRUE;
	}
	else if (!enabled && voice_applied)
	{
		Voice_ApplyOff();
		voice_applied = FALSE;
	}
	else if (!enabled)
	{
		// Pin the off state: a console tweak or cfg exec must not quietly re-enable
		// voice. A mic level raised while off becomes the level restored later.
		if (cvar("cl_voip_play") != 0)
			localcmd("cl_voip_play 0\n");
		float micamp = cvar("cl_voip_micamp");
		if (micamp != 0)
		{
			if (micamp > 0)
				localcmd(sprintf("seta tremor_voicechat_micamp %.3f\n", micamp));
			localcmd("cl_voip_micamp 0\n");
		}
	}

	// Pin the send mode to the checkboxes every frame: tremor-player.cfg resets
	// cl_voip_send 0 on launch (joining with Mic Always On must restore voice
	// activation), and a console tweak or cfg exec must not silently diverge from
	// the checkbox state in either direction.
	float send_mode = Voice_DesiredSend();
	if (cvar("cl_voip_send") != send_mode)
		localcmd(sprintf("cl_voip_send %.0f\n", send_mode));

	// Who is transmitting, as entity numbers for the name tags. Float infokey reads
	// only; spectators skipped (their viewentity is whoever they are watching).
	voice_speaking_count = 0;
	if (enabled)
	{
		float slots = min(maxclients, 256);
		float p;
		for (p = 0; p < slots; p++)
		{
			if (voice_speaking_count >= VOICE_MAX_SPEAKING)
				break;
			if (getplayerkeyfloat(p, INFOKEY_P_VOIPSPEAKING) == 0)
				continue;
			if (getplayerkeyfloat(p, INFOKEY_P_SPECTATOR) != 0)
				continue;
			float ent = getplayerkeyfloat(p, "viewentity");
			if (ent <= 0)
				continue;
			voice_speaking_ents[voice_speaking_count] = ent;
			voice_speaking_count = voice_speaking_count + 1;
		}
	}
};

// Is this entity transmitting right now? (name tags, cl_hud.qc)
float(float entnum) Voice_EntSpeaking =
{
	if (!Voice_Enabled())
		return FALSE;
	float i;
	for (i = 0; i < voice_speaking_count; i++)
	{
		if (voice_speaking_ents[i] == entnum)
			return TRUE;
	}
	return FALSE;
};

// HUD mic icon while the local player is transmitting: end of the bottom-left HUD icon
// row (after the combat/PvP icon at UI(195), clear of the event log below it and the
// centred hotbar), brightening a little with mic loudness.
void() Voice_DrawHUDMic =
{
	if (!Voice_Enabled())
		return;

	vector pos = [UI(236), g_height - UI(175)];
	vector size = [UI(28), UI(28)];
	vector colour = VOICE_MIC_IDLE_COLOUR;
	float alpha = 0.6;
	float loudness;

	if (getplayerkeyfloat(player_localnum, INFOKEY_P_VOIPSPEAKING) != 0)
	{
		loudness = bound(0, getplayerkeyfloat(player_localnum, INFOKEY_P_VOIPLOUDNESS), 1);
		colour = VOICE_MIC_COLOUR;
		alpha = 0.75 + 0.25 * loudness;
	}

	drawpic(pos + [UI(1), UI(1)], VOICE_MIC_PIC, size, '0 0 0', alpha * 0.6, 0); // shadow
	drawpic(pos, VOICE_MIC_PIC, size, colour, alpha, 0);
};
