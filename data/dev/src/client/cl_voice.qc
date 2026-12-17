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
//   - HUD mic icon above Skills: dark grey idle, yellow mic open but quiet
//     (PTT held / Mic Always On), green actually talking (Voice_DrawHUDMic).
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
// Applying the checkbox state, and why it goes through an alias: cl_voip_send /
// cl_voip_play / cl_voip_micamp are CVAR_NOTFROMSERVER in the engine. CSQC localcmd
// runs at the insecure level, so setting them from here is refused with "Server
// tried setting cl_voip_send cvar" -- and the old every-frame pin turned that
// refusal into console spam while never applying anything (menu localcmd direct
// sets are no more reliable). Instead tremor-player.cfg (trusted, exec'd from
// default.cfg) defines tr_voip_apply, an alias raised with aliaslevel to run at
// the local user's level, which sets the three cvars from the checkbox cvars
// themselves. The alias also owns the ducking pair: cl_voip_ducking /
// cl_voip_capturingvol stay 0.5 in push-to-talk (game audio halves while you
// capture or someone talks), but Mic Always On raises both to 1 -- voice
// activation captures continuously, so capturingvol would otherwise keep the
// game volume lowered the whole time the mode is selected. This file and the
// menu only invoke that alias: on toggle, on the first frame after joining
// (tremor-player.cfg resets send/play/micamp on launch),
// and once per divergence episode if a console tweak or cfg exec moves a cvar away
// from the checkbox state. Never per frame: if the alias is missing (old cfg), one
// unknown-command line per episode is the worst case, not spam. While voice is on,
// cl_voip_micamp is not pinned, so tr_lower / tr_boost preferences rule; invoking
// the alias for a send-mode divergence does restore the remembered mic level as a
// side effect, the checkbox state being the source of truth.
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
#define VOICE_MIC_OPEN_COLOUR '1 0.85 0.2'  // mic open but quiet yellow (PTT held / Mic Always On)
#define VOICE_MIC_IDLE_COLOUR '0.4 0.4 0.4' // dark grey while not transmitting
#define VOICE_TALK_LOUDNESS 0.03             // voiploudness above this = actually talking (green)
float voice_ptt_held; // +voip key held (cl_main.qc input events feed Voice_PTTKey)
#define VOICE_MAX_SPEAKING 32          // speaking entities tracked at once (plenty for proximity chat)

// Entity numbers currently transmitting, rebuilt by Voice_Update each frame.
float voice_speaking_ents[VOICE_MAX_SPEAKING];
float voice_speaking_count;

// Last checkbox state the apply alias was invoked for, so Voice_Update only acts on
// changes. voice_applied_set is FALSE until the first update after a world load,
// which is what re-applies a saved off / Mic Always On state when joining.
// voice_divergence_attempted guards the divergence re-apply to once per episode:
// it clears when the engine cvars match the checkboxes again.
float voice_applied;
float voice_mic_applied;
float voice_applied_set;
float voice_divergence_attempted;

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
	voice_ptt_held = FALSE;
	voice_speaking_count = 0;
};

// Invoke the trusted apply alias (tremor-player.cfg). Before turning voice off,
// remember the mic level (only when it is actually up, so re-applying cannot
// overwrite it with the zero the alias is about to set); before turning it on,
// make sure the remembered level the alias restores is usable.
void() Voice_RequestApply =
{
	if (!Voice_Enabled())
	{
		float micamp = cvar("cl_voip_micamp");
		if (micamp > 0)
			localcmd(sprintf("seta tremor_voicechat_micamp %.3f\n", micamp));
	}
	else if (autocvar_tremor_voicechat_micamp <= 0)
		localcmd("seta tremor_voicechat_micamp 1\n");
	localcmd("tr_voip_apply\n");
	voice_divergence_attempted = TRUE;
};

// Do the engine cvars disagree with the checkboxes? While voice is on the send
// mode and the ducking pair are checked (mic level is the player's own
// preference); while off, play, micamp and send must all be zero. The pair is
// checked because anything that resets it alone (a cfg exec, an archived-value
// reload) would otherwise leave Mic Always On capturing continuously at
// capturingvol 0.5, game and music volume lowered, with the send mode still
// matching so nothing ever re-applied the alias.
float() Voice_Diverged =
{
	float ducking;

	if (Voice_Enabled())
	{
		if (cvar("cl_voip_send") != Voice_DesiredSend())
			return TRUE;
		ducking = (autocvar_tremor_mic_alwayson != 0) ? 1 : 0.5;
		if (cvar("cl_voip_ducking") != ducking)
			return TRUE;
		if (cvar("cl_voip_capturingvol") != ducking)
			return TRUE;
		return FALSE;
	}
	if (cvar("cl_voip_play") != 0)
		return TRUE;
	if (cvar("cl_voip_micamp") != 0)
		return TRUE;
	if (cvar("cl_voip_send") != 0)
		return TRUE;
	return FALSE;
};

// Once per frame in game (CSQC_UpdateView, before the HUD draws): keep the engine
// cvars matching the checkboxes by invoking the apply alias on changes only, and
// rebuild the speaking table for the name tags. No per-frame localcmd: the old pin
// spammed "Server tried setting cl_voip_send cvar" because CSQC cannot set those
// cvars at all (see the header).
void() Voice_Update =
{
	float enabled = Voice_Enabled();
	float mic_alwayson = (autocvar_tremor_mic_alwayson != 0);

	if (!voice_applied_set)
	{
		// First frame after joining: tremor-player.cfg reset send/play/micamp on
		// launch, so a saved off or Mic Always On state shows up as divergence.
		voice_applied = enabled;
		voice_mic_applied = mic_alwayson;
		voice_applied_set = TRUE;
		voice_divergence_attempted = FALSE;
		if (Voice_Diverged())
			Voice_RequestApply();
	}
	else if (enabled != voice_applied || mic_alwayson != voice_mic_applied)
	{
		voice_applied = enabled;
		voice_mic_applied = mic_alwayson;
		Voice_RequestApply();
	}
	else if (Voice_Diverged())
	{
		// A console tweak or cfg exec moved a cvar away from the checkboxes.
		// Re-apply once per episode; if the alias works the divergence clears
		// next frame and the guard resets below.
		if (!voice_divergence_attempted)
			Voice_RequestApply();
	}
	else
		voice_divergence_attempted = FALSE;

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

// +voip key state from CSQC_InputEvent (cl_main.qc): the engine sends voice while
// held, but voipspeaking alone can't tell "held and quiet" from idle before the
// first packet, so track the key for the yellow mic-open state.
void(float down) Voice_PTTKey =
{
	voice_ptt_held = down;
};

// HUD mic icon: above the Skills icon (bottom-left row starts UI(8), icons UI(32)
// bottom-aligned at g_height-UI(145), so their top is g_height-UI(177); mic
// UI(28) centred over Skills with its bottom UI(4) above that top).
// States (Jeremy, 2026-12-17): dark grey idle, yellow mic open but quiet
// (push-to-talk held, or Mic Always On armed), green actually talking
// (transmitting with loudness), alpha following loudness.
void() Voice_DrawHUDMic =
{
	if (!Voice_Enabled())
		return;

	vector pos = [UI(10), g_height - UI(209)];
	vector size = [UI(28), UI(28)];
	vector colour = VOICE_MIC_IDLE_COLOUR;
	float alpha = 0.6;
	float loudness = bound(0, getplayerkeyfloat(player_localnum, INFOKEY_P_VOIPLOUDNESS), 1);
	float transmitting = (getplayerkeyfloat(player_localnum, INFOKEY_P_VOIPSPEAKING) != 0);

	if (transmitting && loudness > VOICE_TALK_LOUDNESS)
	{
		colour = VOICE_MIC_COLOUR;
		alpha = 0.75 + 0.25 * loudness;
	}
	else if (voice_ptt_held || transmitting || autocvar_tremor_mic_alwayson != 0)
	{
		colour = VOICE_MIC_OPEN_COLOUR;
		alpha = 0.9;
	}

	drawpic(pos + [UI(1), UI(1)], VOICE_MIC_PIC, size, '0 0 0', alpha * 0.6, 0); // shadow
	drawpic(pos, VOICE_MIC_PIC, size, colour, alpha, 0);
};
