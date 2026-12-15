//
// Proximity voice chat: mic icons + the enable/disable switch (2026-12-15)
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
// alias): cl_voip_send is already 0 in tremor-player.cfg while +voip still transmits, so
// it only governs voice-activation sending and cannot block push-to-talk. micamp is a
// user preference though (tr_lower / tr_normal / tr_boost), so the level is saved in
// tremor_voicechat_micamp before zeroing and restored when voice is turned back on.
// Server commands (voicearea off, muteall) were not used: they need a connection and
// would stomp the player's chosen voice range and per-player mutes.
//
// Re-applying the off state: tremor-player.cfg resets cl_voip_play / cl_voip_micamp to 1
// on every launch, so the saved off state is pushed back onto the engine cvars by
// Voice_Update (every frame in game: on the first frame after joining, on toggle
// transitions, and as a pin while off, so changing micamp in the console or exec'ing a
// cfg cannot quietly re-enable voice). The settings checkbox (menus/m_menu.qc) applies
// the same levers immediately on click, so toggling at the title screen or in a menu
// takes effect at once; the two paths are idempotent. While voice is on, nothing here
// touches cl_voip_play / cl_voip_micamp, so console and alias preferences rule.
//
// Needs, compiled before it: cl_defs.qc (infokeys, getplayerkeyfloat, player_localnum,
// maxclients), cl_hud.qc (UI(), g_height). Included after cl_hud.qc, before cl_main.qc,
// which calls Voice_Precache / Voice_WorldLoaded / Voice_Update. cl_hud.qc forward
// declares Voice_EntSpeaking for the name tags. cl_player.qc calls Voice_DrawHUDMic.
//

var float autocvar_tremor_voicechat = 1;       // Menu Settings "Voice Chat" checkbox; 0 = voice entirely off
var float autocvar_tremor_voicechat_micamp = 1; // mic level to restore when voice is turned back on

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
// remembered level with the zero it just set).
void() Voice_ApplyOff =
{
	float micamp = cvar("cl_voip_micamp");
	if (micamp > 0)
		localcmd(sprintf("seta tremor_voicechat_micamp %.3f\n", micamp));
	localcmd("cl_voip_play 0\n");
	localcmd("cl_voip_micamp 0\n");
};

// Push the on state back: hear everyone again, mic level back where the player left it.
void() Voice_ApplyOn =
{
	float micamp = autocvar_tremor_voicechat_micamp;
	if (micamp <= 0)
		micamp = 1;
	localcmd("cl_voip_play 1\n");
	localcmd(sprintf("cl_voip_micamp %.3f\n", micamp));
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
