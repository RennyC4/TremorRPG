//
// Music Handler
//

#define MUSIC_CHANNEL_A 10
#define MUSIC_CHANNEL_B 11

#define MUSIC_NONE       0
#define MUSIC_ELDERFEN   1
#define MUSIC_EXPLORE    2
#define MUSIC_COMBAT     3
#define MUSIC_DUNGEON    4
#define MUSIC_DUNEWATCH  5 // per-town pools (2027-01-01): distinct ids so a town->town warp switches theme;
#define MUSIC_FROSTHAVEN 6 // one shared town id meant STAT_MUSIC never changed and the old track kept playing
#define MUSIC_AETHERION  7
#define MUSIC_WATCH      8
#define MUSIC_CANDLE     9 // The Last Candle

//
// Music state
//
// Two channels cross-fade. Each one keeps its own track and its own fade level (0..1, times musicvolume),
// and every frame each level moves towards its target: 1 for the channel that should be heard, 0 for the
// other. Switching back and forth quickly (zone triggers) therefore just reverses the fades from wherever
// they are. The old version restarted / cancelled a single fade instead, and when you went back to the
// track that was fading out it cancelled the fade and left that track stuck at the partly faded volume.
//

#define MUSIC_FADE_TIME 2 // seconds for a full fade in or out

float cl_music_ready;     // state set up
float cl_music_slot;      // 0 = MUSIC_CHANNEL_A, 1 = MUSIC_CHANNEL_B: the channel that should be heard
float cl_music_wanted;    // FALSE after Music_Stop: everything fades out
float cl_last_music_mode; // STAT_MUSIC last seen
float cl_mus_snd_seq;     // tremor_snd_restart_seq last seen

// Menu -> CSQC signal: snd_restart (audio device Refresh / speaker change)
// kills every sound channel, music included, but the state above still says
// the track is playing and Player_Music early-outs while STAT_MUSIC is
// unchanged, so music stayed silent until a zone change. The menu bumps
// this cvar after each snd_restart; Music_SndRestartCheck spots the change
// and restarts the channels where they were.
var float autocvar_tremor_snd_restart_seq = 0;

// per channel (index = slot)
string cl_mus_track[2];   // "" = nothing playing on it
float cl_mus_level[2];    // fade level 0..1
float cl_mus_sent[2];     // last volume given to soundupdate, -1 = none
float cl_mus_start[2];    // when the track was started
float cl_mus_length[2];   // its length (0 = not known yet)
float cl_mus_pool[2];     // MUSIC_* it was picked from
float cl_mus_index[2];    // its index in that pool

// Track that was playing when combat music started, so it can carry on from the same spot when combat ends.
// Only used if combat ends back in the same pool (e.g. not if you walked into another zone while fighting).
string cl_mus_resume_track; // "" = nothing to resume
float cl_mus_resume_pool;
float cl_mus_resume_index;
float cl_mus_resume_pos;    // seconds into the track

//
// Music pools
//

#define ELDERFEN_TRACK_COUNT 2
string elderfen_tracks[2] =
{
	"music/town/1.ogg",
	"music/town/2.ogg"
};

#define EXPLORATION_TRACK_COUNT 5
string exploration_tracks[5] =
{
	"music/overworld/1.ogg",
	"music/overworld/2.ogg",
	"music/overworld/3.ogg",
	"music/overworld/4.ogg",
	"music/overworld/5.ogg"
};

#define COMBAT_TRACK_COUNT 4
string combat_tracks[4] =
{
	"music/combat/1.ogg",
	"music/combat/2.ogg",
	"music/combat/3.ogg",
	"music/combat/4.ogg"
};

#define DUNGEON_TRACK_COUNT 2
string dungeon_tracks[2] =
{
	"music/dungeon/1.ogg",
	"music/dungeon/2.ogg"
};

float(float music) Dusk_Music; // cl_dusk.qc
string(float pool, float index) Dusk_MusicTrack;

//
// Helpers
//

float(float slot) Music_Channel =
{
	return slot ? MUSIC_CHANNEL_B : MUSIC_CHANNEL_A;
};

//
// Pick next track
//

float(float count, float current) Music_NextTrack =
{
	float next;

	if (count <= 1)
		return current;

	do
	{
		next = min(count - 1, floor(random() * count)); // random() can return exactly 1, which indexed past the end
	}
	while (next == current);

	return next;
};

// Track 'index' of a pool, "" for an unknown pool
string(float pool, float index) Music_PoolTrack =
{
	// Every town its own pool (tools/audio/town_music.py for Dunewatch/
	// Frosthaven/Aetherion; The Watch and The Last Candle reuse the
	// Duskmarch pieces). The pool id itself names the town, so warping
	// town->town changes STAT_MUSIC and Player_Music cross-fades at once.
	if (pool == MUSIC_ELDERFEN)
		return elderfen_tracks[index];
	if (pool == MUSIC_DUNEWATCH)
		return "music/town/dunewatch.ogg";
	if (pool == MUSIC_FROSTHAVEN)
		return "music/town/frosthaven.ogg";
	if (pool == MUSIC_AETHERION)
		return "music/town/aetherion.ogg";
	if (pool == MUSIC_WATCH)
		return "music/dusk/2.ogg";
	if (pool == MUSIC_CANDLE)
		return "music/harrow/1.ogg";
	if (pool == MUSIC_EXPLORE)
		return exploration_tracks[index];
	if (pool == MUSIC_COMBAT)
		return combat_tracks[index];
	if (pool == MUSIC_DUNGEON)
		return dungeon_tracks[index];
	if (pool > 30 && pool < 36) // the Duskmarch and the castle (Dusk_Music, cl_dusk.qc)
		return Dusk_MusicTrack(pool, index);
	if (pool > 20 && pool < 24) // MUSIC_DRACULA + 1 .. 3 (cl_dracula.qc)
		return sprintf("music/dracula/%g.ogg", pool - 20);
	return "";
};

float(float pool) Music_PoolCount =
{
	if (pool == MUSIC_ELDERFEN)
		return ELDERFEN_TRACK_COUNT;
	if (pool >= MUSIC_DUNEWATCH && pool <= MUSIC_CANDLE)
		return 1;
	if (pool == MUSIC_EXPLORE)
		return EXPLORATION_TRACK_COUNT;
	if (pool == MUSIC_COMBAT)
		return COMBAT_TRACK_COUNT;
	if (pool == MUSIC_DUNGEON)
		return DUNGEON_TRACK_COUNT;
	if (pool > 30 && pool < 36)
		return (pool == 34) ? 2 : 1;
	if (pool > 20 && pool < 24)
		return 1;
	return 0;
};

//
// Stop music: fade everything out (channels are stopped once they're silent, in Music_FadeUpdate)
//

void() Music_Stop =
{
	cl_music_wanted = FALSE;
};

// Logout to character select: fade in-game music out and forget the mode, so
// re-entering the world re-selects (and restarts) the right pool even if
// STAT_MUSIC is unchanged. Music_FadeUpdate must keep running on the
// login/select screens or the channels freeze at full volume (the bug).
void() Music_LogoutStop =
{
	Music_Stop();
	cl_last_music_mode = -1;
	cl_mus_resume_track = "";
};

//
// Volume
//

float() Music_Volume =
{
	float volume;
	float ducking;

	volume = cvar("musicvolume");

	if (volume < 0)
		volume = 0;

	if (volume > 1)
		volume = 1;

	// Mic Always On captures continuously, and the engine scales every
	// non-voice channel (these music channels included: volscale is
	// volume * voicevolumemod in SND_Spatialize, voicevolumemod capped at
	// cl_voip_capturingvol while capturing) by the ducking pair.
	// tr_voip_apply raises the pair to 1 in that mode, so normally there is
	// nothing to compensate; dividing by the actual capturingvol here means
	// the music is not lowered even while the pair is still at the
	// push-to-talk 0.5 (stale alias, cfg exec, reset cvars), and it is a
	// no-op once the pair reaches 1. Push-to-talk is not compensated:
	// ducking there is brief and wanted. The factor is clamped so a manual
	// capturingvol tweak cannot blow the music up (the pair only ever
	// takes 0.5 or 1 from the alias).
	if (autocvar_tremor_voicechat != 0 && autocvar_tremor_mic_alwayson != 0)
	{
		ducking = bound(0.5, cvar("cl_voip_capturingvol"), 1);
		volume = volume / ducking;
	}

	return volume;
};

//
// Start a track (cross-fades from whatever is playing)
// offset: seconds into the track to start from (0 = from the beginning). Only used when the track is
// actually (re)started; if it's already playing or still fading out it just carries on where it is.
//

void(string track, float pool, float index, float offset) Music_PlayAt =
{
	float other = 1 - cl_music_slot;
	float slot;

	cl_music_wanted = TRUE;

	// Already the one being faded in / playing: nothing to do, but
	// adopt the new pool/index. Several pools share one track file
	// (MUSIC_WATCH and the Duskmarch cliff pool are both
	// music/dusk/2.ogg; MUSIC_CANDLE and the harrow pool are both
	// music/harrow/1.ogg), and leaving cl_mus_pool on the old alias
	// made Music_Update advance the old pool at track end and made
	// the combat-resume pool check miss, restarting the same file
	// from the top after a fight (2027-01-01 alias fix).
	if (cl_mus_track[cl_music_slot] == track)
	{
		cl_mus_pool[cl_music_slot] = pool;
		cl_mus_index[cl_music_slot] = index;
		return;
	}

	// Still fading out on the other channel: fade it back in from where it is, no restart
	if (cl_mus_track[other] == track)
	{
		cl_music_slot = other;
		cl_mus_pool[other] = pool;
		cl_mus_index[other] = index;
		return;
	}

	// New track: use the quieter channel. The louder one carries on fading out.
	if (cl_mus_level[cl_music_slot] <= cl_mus_level[other])
		slot = cl_music_slot;
	else
		slot = other;

	if (offset < 0)
		offset = 0;

	// starts silent, Music_FadeUpdate raises it. The last argument (timeofs) starts the sample 'offset' seconds in.
	sound(self, Music_Channel(slot), track, 0, 0, 100, 0, offset);

	cl_mus_track[slot] = track;
	cl_mus_level[slot] = 0;
	cl_mus_sent[slot] = 0;
	cl_mus_start[slot] = time - offset; // so time - start is the position in the track, also when resumed
	cl_mus_length[slot] = soundlength(track); // 0 if not known yet, Music_Update asks again
	cl_mus_pool[slot] = pool;
	cl_mus_index[slot] = index;

	cl_music_slot = slot;
};

void(string track, float pool, float index) Music_Play =
{
	Music_PlayAt(track, pool, index, 0);
};

//
// snd_restart recovery (see tremor_snd_restart_seq above): restart each
// channel's track at the position it had reached, at its current fade
// level, so a cross-fade in progress carries on as if nothing happened.
// On the login / character-select screens the music is the engine track
// the server started, so re-issue that instead. Called every frame from
// Player_Screen, dead or alive, or the death screen would stay silent.
//

void() Music_SndRestartCheck =
{
	float i, pos, v;
	float menu;

	if (autocvar_tremor_snd_restart_seq == cl_mus_snd_seq)
		return;
	cl_mus_snd_seq = autocvar_tremor_snd_restart_seq;

	menu = getstatf(STAT_MENU);
	if (menu == MENU_LOGIN || menu == MENU_CHARSELECT)
	{
		localcmd("music sound/music/login.ogg\n");
		return;
	}

	for (i = 0; i < 2; i++)
	{
		if (cl_mus_track[i] == "")
			continue;
		pos = time - cl_mus_start[i];
		if (pos < 0)
			pos = 0;
		if (cl_mus_length[i] > 0 && pos >= cl_mus_length[i])
			pos = cl_mus_length[i] - 0.25; // Music_Update picks the next track right after
		v = cl_mus_level[i] * Music_Volume();
		sound(self, Music_Channel(i), cl_mus_track[i], v, 0, 100, 0, pos);
		cl_mus_sent[i] = v;
	}
};

//
// Music selection
//

void() Player_Music =
{
	float music;
	float track;
	float i;
	float slot;
	float length;
	string resume_track;
	float resume_pool, resume_index, resume_pos;

	resume_track = "";
	resume_pool = MUSIC_NONE;
	resume_index = 0;
	resume_pos = 0;

	if (!cl_music_ready)
	{
		cl_music_ready = TRUE;
		cl_music_slot = 0;
		cl_last_music_mode = -1;
		for (i = 0; i < 2; i++)
		{
			cl_mus_track[i] = "";
			cl_mus_level[i] = 0;
			cl_mus_sent[i] = -1;
		}
		cl_mus_resume_track = "";
	}

	music = getstatf(STAT_MUSIC);
	music = Dusk_Music(music); // the Duskmarch has its own instead of the usual ones (cl_dusk.qc)
	i = Dracula_Music(); // the last fight has its own (cl_dracula.qc)
	if (i)
		music = (i < 0) ? MUSIC_NONE : i;

	if (music == cl_last_music_mode)
		return;

	cl_last_music_mode = music;

	if (music == MUSIC_COMBAT)
	{
		// Entering combat: remember the track being heard and where it is, to resume it afterwards.
		// (Not when going from one combat pool track to another, and not if nothing is playing.)
		slot = cl_music_slot;
		if (cl_music_wanted && cl_mus_track[slot] != "" && cl_mus_pool[slot] != MUSIC_COMBAT)
		{
			cl_mus_resume_track = cl_mus_track[slot];
			cl_mus_resume_pool = cl_mus_pool[slot];
			cl_mus_resume_index = cl_mus_index[slot];
			cl_mus_resume_pos = time - cl_mus_start[slot];
		}
	}
	else
	{
		// Any other music: take the saved track (if any) and forget it, so it's only ever used once,
		// right after the combat it was saved for.
		resume_track = cl_mus_resume_track;
		resume_pool = cl_mus_resume_pool;
		resume_index = cl_mus_resume_index;
		resume_pos = cl_mus_resume_pos;
		cl_mus_resume_track = "";
	}

	if (music == MUSIC_NONE || !Music_PoolCount(music))
	{
		Music_Stop();
		return;
	}

	// Back to a pool that is still playing (switching zones back and forth): keep that track
	if (cl_mus_track[cl_music_slot] != "" && cl_mus_pool[cl_music_slot] == music)
	{
		Music_Play(cl_mus_track[cl_music_slot], music, cl_mus_index[cl_music_slot]);
		return;
	}
	if (cl_mus_track[1 - cl_music_slot] != "" && cl_mus_pool[1 - cl_music_slot] == music)
	{
		Music_Play(cl_mus_track[1 - cl_music_slot], music, cl_mus_index[1 - cl_music_slot]);
		return;
	}

	// Same track file under a different pool alias (Watch/cliff,
	// Candle/harrow, Elderfen-in-Duskmarch/harrow): keep it playing
	// where it is instead of picking a random index and restarting
	// or cross-fading to itself. Music_Play adopts the new pool.
	for (i = 0; i < Music_PoolCount(music); i++)
	{
		if (Music_PoolTrack(music, i) == cl_mus_track[cl_music_slot] && cl_mus_track[cl_music_slot] != "")
		{
			Music_Play(cl_mus_track[cl_music_slot], music, i);
			return;
		}
		if (Music_PoolTrack(music, i) == cl_mus_track[1 - cl_music_slot] && cl_mus_track[1 - cl_music_slot] != "")
		{
			Music_Play(cl_mus_track[1 - cl_music_slot], music, i);
			return;
		}
	}

	// Leaving combat back into the pool that was playing before it
	// (or an alias pool sharing its track file): resume that track
	// where it was. The alias arm matters when the fight started in
	// one alias and ended in the other (cliff -> The Watch,
	// harrow -> The Last Candle): resume_pool alone would miss and
	// the same file would restart from the top.
	float resume_alias = FALSE;
	if (resume_track != "" && resume_pool != music)
	{
		for (i = 0; i < Music_PoolCount(music); i++)
		{
			if (Music_PoolTrack(music, i) == resume_track)
			{
				resume_alias = TRUE;
				resume_index = i;
			}
		}
	}
	if (resume_track != "" && (resume_pool == music || resume_alias))
	{
		length = soundlength(resume_track);
		if (length > 0 && resume_pos >= length - MUSIC_FADE_TIME)
		{
			// it was about to end anyway: go on to the next track of the pool instead
			track = Music_NextTrack(Music_PoolCount(music), resume_index);
			if (Music_PoolTrack(music, track) == resume_track)
				resume_pos = 0; // one-track pool: start it again from the top
			else
			{
				Music_Play(Music_PoolTrack(music, track), music, track);
				return;
			}
		}
		Music_PlayAt(resume_track, music, resume_index, resume_pos);
		return;
	}

	track = min(Music_PoolCount(music) - 1, floor(random() * Music_PoolCount(music)));
	Music_Play(Music_PoolTrack(music, track), music, track);
};

//
// Music thinker: next track when the current one ends
//

void() Music_Update =
{
	float slot = cl_music_slot;
	float next;

	if (!cl_music_wanted || cl_mus_track[slot] == "")
		return;

	if (cl_mus_length[slot] <= 0)
	{
		cl_mus_length[slot] = soundlength(cl_mus_track[slot]);
		if (cl_mus_length[slot] <= 0)
			return; // length unknown (still loading?): don't treat it as finished
	}

	if (time - cl_mus_start[slot] < cl_mus_length[slot])
		return;

	next = Music_NextTrack(Music_PoolCount(cl_mus_pool[slot]), cl_mus_index[slot]);
	if (next == cl_mus_index[slot]) // a pool with one track: play it again
	{
		cl_mus_track[slot] = ""; // so Music_Play starts it fresh
		cl_mus_level[slot] = 0;
	}
	Music_Play(Music_PoolTrack(cl_mus_pool[slot], next), cl_mus_pool[slot], next);
};

//
// Fade update: move each channel's level towards its target, apply musicvolume, stop silent channels
//

void() Music_FadeUpdate =
{
	float i, target, v;
	float step = frametime / MUSIC_FADE_TIME;
	float volume = Music_Volume();

	for (i = 0; i < 2; i++)
	{
		if (cl_mus_track[i] == "")
			continue;

		target = (cl_music_wanted && i == cl_music_slot) ? 1 : 0;

		if (cl_mus_level[i] < target)
			cl_mus_level[i] = min(target, cl_mus_level[i] + step);
		else if (cl_mus_level[i] > target)
			cl_mus_level[i] = max(target, cl_mus_level[i] - step);

		if (cl_mus_level[i] <= 0 && target <= 0)
		{
			// faded out: stop it
			soundupdate(self, Music_Channel(i), "", -1, 0, 100, 0, 0);
			cl_mus_track[i] = "";
			cl_mus_sent[i] = -1;
			continue;
		}

		v = cl_mus_level[i] * volume; // musicvolume changes apply straight away
		if (v != cl_mus_sent[i])
		{
			soundupdate(self, Music_Channel(i), "", v, 0, 100, 0, 0);
			cl_mus_sent[i] = v;
		}
	}
};
