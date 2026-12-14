//
//	Saveload.qc - New Character Save System
//
//	Format:
//
//	KEY=VALUE
//
//	Example:
//
//	LEVEL=5
//	MAIN_HAND=Short Sword
//
//	Sections:
//
//	[CHARACTER]
//	[STATS]
//	[EQUIPMENT]
//	[SKILLS]
//	[INVENTORY]
//	[SPELLS]
//	[HOTBAR]
//	[SECURITY]
//

float(entity targ, string itemname, float count) AddToInventory;
void(float type) PlayerSpawn;

// Forward declarations for functions defined later in this file (same-file prototypes are
// the codebase's usual pattern, e.g. sv_combat.qc): Hotbar_ReadEntries and
// SaveFile_CommitChr need them before their definitions.
float(string itemname) Save_LoadItemStats; // loaded-item lookup, defined below (E8)
float(string s) Save_IsKnownSpell; // known-spell check, defined below (E8)
float(string filename) SaveFile_CommitFile; // generic checksum+commit, defined below (E4)

// ============================================================
// PASSWORD
// ============================================================

string EncodePassword(string username, string password)
{
	string salt = strcat(username, ":TremorSalt_v1:");
	string hash = digest_hex("SHA2-256", salt, password);

	for (float i = 0; i < 1000; i++)
		hash = digest_hex("SHA2-256", salt, hash);

	return hash;
}

// ============================================================
// LOGIN TOKENS
// ============================================================
// The client stores a random login token instead of the password (lastlogin / sparms files).
// Only a hash of the token is kept in the save, so a leaked save or client file never reveals the password.

float resume_by_token; // TRUE while CSEv_ResumeCharacter_ss checks a login token instead of a password
float resume_is_transfer; // TRUE while CSEv_ResumeCharacter_ss runs for a map transfer, not a login
float resume_ok; // set by CSEv_ResumeCharacter_ss when the character was loaded

// Failed-login throttle is per client slot; reconnect throttling below is server-global.
.float login_attempts;
.float login_last_attempt;
.float login_locked_until;

#define LOGIN_MAX_ATTEMPTS 5
#define LOGIN_LOCKOUT_TIME 60
#define LOGIN_ATTEMPT_WINDOW 300

// Reconnect throttle is keyed by the client's GUID (falling back to character name when
// unavailable), not the client entity, so disconnecting cannot reset it. The fixed table
// avoids file I/O and survives ordinary disconnect/reconnect cycles within this server map.
string login_reconnect_identity[64];
float login_reconnect_attempts[64];
float login_reconnect_last[64];
float login_reconnect_locked_until[64];

#define LOGIN_RECONNECT_WINDOW 60
#define LOGIN_RECONNECT_FREE_ATTEMPTS 3
#define LOGIN_RECONNECT_BASE_COOLDOWN 10
#define LOGIN_RECONNECT_MAX_COOLDOWN 60

// QC has no secure random source, so several random() calls are mixed with time and the client guid
string(entity p) NewLoginToken =
{
	// (QC builtins take at most 8 parameters, so the seed is built in pieces)
	string seed = strcat(sprintf("%f:%f:%f:%f:", random(), random(), random(), random()), sprintf("%f:%f:", time, random()), p.guid, ":", p.loginname);
	return digest_hex("SHA2-256", seed);
};

// Give the client a fresh login token, invalidating the previous one
void(entity p) IssueLoginToken =
{
	string token = NewLoginToken(p);
	p.token_hash = digest_hex("SHA2-256", token);

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_LOGINTOKEN);
	WriteString(MSG_MULTICAST, p.loginname);
	WriteString(MSG_MULTICAST, token);
	multicast(p.origin, MULTICAST_ONE_R);
};

// ============================================================
// LOGIN THROTTLE (audit L27)
// ============================================================
// Each password guess costs 1001x SHA-256 (EncodePassword), so unlimited guessing is a
// CPU-DoS as well as a guessing attack. Count consecutive failures per client, in the
// shape of Social_FloodOk (sv_social.qc: a per-entity timestamp checked against time):
// after LOGIN_MAX_ATTEMPTS the client is refused for LOGIN_LOCKOUT_TIME, before any file
// load or password hash runs. A quiet LOGIN_ATTEMPT_WINDOW resets the counter, so a typo
// now and a typo tomorrow are not two strikes, and a successful login clears it. Normal
// logins — including token logins and map transfers, which succeed first time — never
// notice it. The counter lives on the client entity, so reconnecting resets it: each
// reconnect still only buys LOGIN_MAX_ATTEMPTS guesses, and a reconnect is far slower
// than firing login events.
float(entity p) Login_ThrottleOk =
{
	if (p.login_locked_until > time)
		return FALSE;
	return TRUE;
};

void(entity p) Login_FailedAttempt =
{
	// A long quiet period resets the counter: only failures close together count.
	if (time - p.login_last_attempt > LOGIN_ATTEMPT_WINDOW)
		p.login_attempts = 0;
	p.login_last_attempt = time;
	p.login_attempts++;
	if (p.login_attempts >= LOGIN_MAX_ATTEMPTS)
	{
		p.login_locked_until = time + LOGIN_LOCKOUT_TIME;
		p.login_attempts = 0;
	}
};

void(entity p) Login_ClearAttempts =
{
	p.login_attempts = 0;
	p.login_last_attempt = 0;
	p.login_locked_until = 0;
};

// Rate-limit rapid reconnects before loading saves or sending character initialization data.
// The first three login attempts in a 60-second window are allowed; further attempts receive
// escalating cooldowns (10 seconds, then 20, up to 60). Attempts during a cooldown do not
// extend it. A quiet minute clears the counter. Map-transfer token resumes are exempt at the
// call site, so changing maps does not count as logging out and back in.
float(entity p, string character_name) Login_ReconnectOk =
{
	string identity;
	float i, slot, empty_slot, oldest_slot, oldest_time, cooldown;

	identity = p.guid;
	if (identity == "")
		identity = character_name;

	slot = -1;
	empty_slot = -1;
	oldest_slot = 0;
	oldest_time = 999999999;

	for (i = 0; i < 64; i++)
	{
		if (login_reconnect_identity[i] == identity)
		{
			slot = i;
			break;
		}
		if (login_reconnect_identity[i] == "")
		{
			if (empty_slot < 0)
				empty_slot = i;
		}
		else if (login_reconnect_last[i] < oldest_time)
		{
			oldest_time = login_reconnect_last[i];
			oldest_slot = i;
		}
	}

	if (slot < 0)
	{
		if (empty_slot >= 0)
			slot = empty_slot;
		else
			slot = oldest_slot;
		login_reconnect_identity[slot] = identity;
		login_reconnect_attempts[slot] = 0;
		login_reconnect_last[slot] = 0;
		login_reconnect_locked_until[slot] = 0;
	}

	if (login_reconnect_last[slot] > 0 &&
		time - login_reconnect_last[slot] >= LOGIN_RECONNECT_WINDOW)
	{
		login_reconnect_attempts[slot] = 0;
		login_reconnect_locked_until[slot] = 0;
	}

	if (login_reconnect_locked_until[slot] > time)
		return FALSE;

	login_reconnect_attempts[slot]++;
	login_reconnect_last[slot] = time;

	if (login_reconnect_attempts[slot] > LOGIN_RECONNECT_FREE_ATTEMPTS)
	{
		cooldown = (login_reconnect_attempts[slot] - LOGIN_RECONNECT_FREE_ATTEMPTS) * LOGIN_RECONNECT_BASE_COOLDOWN;
		if (cooldown > LOGIN_RECONNECT_MAX_COOLDOWN)
			cooldown = LOGIN_RECONNECT_MAX_COOLDOWN;
		login_reconnect_locked_until[slot] = time + cooldown;
		return FALSE;
	}

	return TRUE;
};

// ============================================================
// FILE WRITE HELPERS
// ============================================================

// Character names are used to build file paths (chr/<name>.chr), refuse anything that could escape the folder
float(string name) CharName_IsSafe =
{
	if (strstrofs(name, "/", 0) >= 0)
		return FALSE;
	if (strstrofs(name, "\\", 0) >= 0)
		return FALSE;
	if (strstrofs(name, ":", 0) >= 0)
		return FALSE;
	if (strstrofs(name, "\"", 0) >= 0)
		return FALSE;
	if (strstrofs(name, "..", 0) >= 0)
		return FALSE;

	return TRUE;
};

void(float f, string key, string value) SaveString =
{
	fputs(f, strcat(key, "=", value), "\n");
};

void(float f, string key, float value) SaveFloat =
{
	fputs(f, strcat(key, "=", ftos(value)), "\n");
};

void(float f, string section) SaveSection =
{
	fputs(f, strcat("\n[", section, "]"), "\n");
};

// ============================================================
// ATOMIC WRITES (2026-12-08)
// ============================================================
// Save files used to be rewritten in place: fopen(FILE_WRITE) truncates the live file, then ~200
// fputs calls write it back. A crash anywhere in between left a truncated live file, and the loader
// silently filled in defaults (or, worse, treated it as a new character and reset the password).
// Callers now write to a temp file, then SaveFile_AtomicReplace swaps it in: a crash leaves the old
// live file or the .bak, never a half-written live file. The temp name has a random per-run suffix
// so two map nodes never share one. Also used by the guild / guild-bank saves (sv_social.qc,
// sv_guildbank.qc), which are defined later in the build and call these by name.

string savefile_tmp_suffix; // "" until the first save of this run

string(string filename) SaveFile_TempName =
{
	if (savefile_tmp_suffix == "")
		savefile_tmp_suffix = ftos(floor(random() * 100000000));
	return strcat(filename, ".tmp", savefile_tmp_suffix);
};

// Swap a finished temp file in as the live file, keeping the previous good copy as <filename>.bak.
// The live file is moved aside first: frename may refuse to overwrite, and this keeps a backup
// either way. Returns FALSE if the swap failed (the live file is left as it was, or restored).
float(string filename) SaveFile_AtomicReplace =
{
	string tmp = SaveFile_TempName(filename);
	string bak = strcat(filename, ".bak");

	// Only rotate the backup when a live file exists to rotate: if the live file is missing
	// (only a .bak is left, e.g. a crash in this very swap), deleting the .bak first would
	// destroy the only good copy if the tmp rename then fails. With no live file the old
	// .bak is simply left in place; the next save rotates it normally.
	float live = fopen(filename, FILE_READ);
	if (live >= 0)
	{
		fclose(live);
		fremove(bak);
		frename(filename, bak);
	}
	if (frename(tmp, filename) != 0)
	{
		frename(bak, filename); // put the old file back
		return FALSE;
	}
	return TRUE;
};

// ============================================================
// FILE PARSER
// ============================================================

string save_lines[4096];
float save_line_count;

// E4 tripwire (not a full fix): save_lines[] / save_line_count are globals shared by every
// loader, so a nested LoadCharacterFile while a save is being read would silently swap the
// data under the caller. The call sites today are sequential, and the load -> read window
// cannot be guarded from inside this function alone (callers in sv_social.qc /
// sv_guildbank.qc would need bracketing), so this only catches a direct nested call and
// logs it. The real clobber inside this file — SaveFile_CommitChr reloading the temp file
// into save_lines[] — is removed by delegating to SaveFile_CommitFile below.
float savefile_loading;

// Load file into memory
float(string filename) LoadCharacterFile =
{
	float f;
	string line;

	if (savefile_loading)
	{
		print("LoadCharacterFile called while a save is already being read, refusing\n");
		return FALSE;
	}
	savefile_loading = TRUE;

	save_line_count = 0;

	f = fopen(filename, FILE_READ);

	if (f < 0)
	{
		savefile_loading = FALSE;
		return FALSE;
	}

	while ((line = fgets(f)))
	{
		// E5: do not truncate silently. A normal .chr is ~200 lines; anything past the
		// 4096-line cap is unchecked by the checksum and would be dropped by section
		// rewrites, so refuse the file instead of loading a truncated one. Returning
		// FALSE engages the existing .bak fallback (login) or skips the save and keeps
		// the pending flag (SaveInventory / SaveHotbar).
		if (save_line_count >= 4096)
		{
			print(strcat("Character save ", filename, " has more than 4096 lines, refusing to load a truncated file\n"));
			fclose(f);
			save_line_count = 0;
			savefile_loading = FALSE;
			return FALSE;
		}
		save_lines[save_line_count] = line;
		save_line_count++;
	}

	fclose(f);
	savefile_loading = FALSE;
	return TRUE;
};

// ============================================================
// VALUE LOOKUP
// ============================================================

string(string key) ReadSaveString =
{
	float i;
	string prefix;

	prefix = strcat(key, "=");

	for (i = 0; i < save_line_count; i++)
	{
		if (substring(save_lines[i], 0, strlen(prefix)) == prefix)
			return substring(save_lines[i], strlen(prefix), 999);
	}

	return "";
};

float(string key, float default_value) ReadSaveFloat =
{
	string value;

	value = ReadSaveString(key);

	if (value == "")
		return default_value;

	return stof(value);
};

// ============================================================
// SECTION FINDING
// ============================================================

float(string section) FindSection =
{
	float i;
	string name;

	name = strcat("[", section, "]");

	for (i = 0; i < save_line_count; i++)
	{
		if (save_lines[i] == name)
			return i;
	}

	return -1;
};

// ============================================================
// CHECKSUM / INTEGRITY (2026-12-08)
// ============================================================
// These live here, after the parser above, because they read the parser's globals (save_lines[],
// save_line_count): QuakeC needs those defined before use, and they were unknown when these
// functions sat in the write-helpers section above.

// Digest of the loaded save (save_lines[]), skipping CHECKSUM= lines so a fresh checksum can be
// computed over content that already carries a stale one.
string() SaveFile_ChecksumDigest =
{
	string data = "";
	float i;

	for (i = 0; i < save_line_count; i++)
	{
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		data = strcat(data, save_lines[i], "\n");
	}
	return digest_hex("SHA2-256", data);
};

// TRUE if the loaded save (save_lines[]) is intact: no CHECKSUM line means a legacy save written
// before checksums existed, which is accepted on its contents (SaveFile_IsComplete still applies).
float() SaveFile_VerifyChecksum =
{
	string want = "";
	float i;

	for (i = 0; i < save_line_count; i++)
	{
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			want = substring(save_lines[i], 9, 999);
	}
	if (want == "")
		return TRUE;
	return (want == SaveFile_ChecksumDigest());
};

// After a .chr temp file is written and closed: append its checksum, then swap it in atomically.
// E4: this used to reload the temp file into save_lines[] here (LoadCharacterFile), clobbering
// whatever a caller had loaded — e.g. a spouse .chr being read while a save committed. It now
// delegates to SaveFile_CommitFile, which digests the temp file directly: same checksum and
// atomic swap, parser globals untouched. (It also checksums the whole temp file instead of
// only its first 4096 lines.) Callers must not need save_lines[] afterwards.
float(string filename) SaveFile_CommitChr =
{
	return SaveFile_CommitFile(filename);
};

// ============================================================
// GENERIC FILE CHECKSUM (2026-12-08)
// ============================================================
// The same protection for files whose loaders use their own fgets loops (chr/guilds.gld,
// chr/gbank_*.gbk, chr/<name>.qst, chr/<name>.fri): the .chr helpers above read the parser
// globals save_lines[] / save_line_count, which these files must not clobber (see E4), so
// these two read the file directly instead. Same rules as SaveFile_VerifyChecksum /
// SaveFile_CommitChr: lines are digested each followed by "\n", CHECKSUM= lines are skipped,
// and a file with no CHECKSUM line is a legacy file accepted on its contents. A truncated
// file fails here because its digest no longer matches: none of these formats has a natural
// terminator line, so the checksum IS the completeness check.

// TRUE if the file is intact: no CHECKSUM line means legacy, a present one must match the
// digest of the rest of the file. FALSE if the file cannot be opened or the checksum mismatches.
float(string filename) SaveFile_VerifyFileChecksum =
{
	float f;
	string line;
	string data = "";
	string want = "";

	f = fopen(filename, FILE_READ);
	if (f < 0)
		return FALSE;

	while ((line = fgets(f)))
	{
		if (substring(line, 0, 9) == "CHECKSUM=")
		{
			want = substring(line, 9, 999);
			continue;
		}
		data = strcat(data, line, "\n");
	}
	fclose(f);

	if (want == "")
		return TRUE;
	return (want == digest_hex("SHA2-256", data));
};

// After a temp file is written and closed: append its checksum, then swap it in atomically.
// The caller has already written the new content to SaveFile_TempName(filename).
float(string filename) SaveFile_CommitFile =
{
	string tmp = SaveFile_TempName(filename);
	string data = "";
	string line;
	float f;

	f = fopen(tmp, FILE_READ);
	if (f < 0)
		return FALSE;
	while ((line = fgets(f)))
	{
		if (substring(line, 0, 9) == "CHECKSUM=")
			continue;
		data = strcat(data, line, "\n");
	}
	fclose(f);

	f = fopen(tmp, FILE_APPEND);
	if (f < 0)
		return FALSE;
	fputs(f, strcat("CHECKSUM=", digest_hex("SHA2-256", data)), "\n");
	fclose(f);

	return SaveFile_AtomicReplace(filename);
};

// A save file is only usable if it has its sections and its login name. A truncated file fails
// here instead of silently loading as a half-empty character (and, worse, letting the password
// branch treat it as a new character and reset the password).
float(string login_name) SaveFile_IsComplete =
{
	if (FindSection("CHARACTER") < 0)
		return FALSE;
	if (FindSection("STATS") < 0)
		return FALSE;
	if (FindSection("SECURITY") < 0)
		return FALSE;
	if (ReadSaveString("LOGINNAME") == "")
		return FALSE;
	if (strtolower(ReadSaveString("LOGINNAME")) != strtolower(login_name))
		return FALSE;
	return TRUE;
};

// ============================================================
// HOTBAR (2026-12-04, sv_hotbar.qc)
// ============================================================
// One line per slot: HOTBAR_1=I:Health Potion (item), HOTBAR_2=S:Thorn (spell), HOTBAR_3= (empty).
// Older saves have no [HOTBAR] section: every slot loads empty.

void(float f, entity targ) Hotbar_WriteEntries =
{
	float i;
	string value;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		value = "";
		if (targ.hotbar_type[i] == HOTBAR_ITEM)
			value = strcat("I:", targ.hotbar_name[i]);
		else if (targ.hotbar_type[i] == HOTBAR_SPELL)
			value = strcat("S:", targ.hotbar_name[i]);

		SaveString(f, strcat("HOTBAR_", ftos(i + 1)), value);
	}
};

// Read the slots from the loaded save (LoadCharacterFile)
void(entity targ) Hotbar_ReadEntries =
{
	float i;
	string value;
	string name;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		targ.hotbar_type[i] = HOTBAR_EMPTY;
		targ.hotbar_name[i] = "";

		value = ReadSaveString(strcat("HOTBAR_", ftos(i + 1)));
		name = strtrim(substring(value, 2, 999));

		if (name == "")
			continue;

		if (substring(value, 0, 2) == "I:")
		{
			// E8: drop a hotbar item whose item file no longer exists (deleted/renamed
			// item), instead of keeping a dangling slot across logins. Same check as the
			// inventory loader, and the same cache-safe direct file read (never
			// ItemCache_Index with an untrusted name). "Debug ..." items used to be
			// exempt; the cheat no longer adds them (2026-12-08), so they are
			// dropped here like any other item with no file.
			if (!Save_LoadItemStats(name))
				continue;
			targ.hotbar_type[i] = HOTBAR_ITEM;
		}
		else if (substring(value, 0, 2) == "S:")
		{
			// E8: drop a hotbar spell that doesn't exist. The hotbar stores the bare
			// name ("Thorn"); the known-spell check wants the "Spell - " prefix.
			if (!Save_IsKnownSpell(strcat("Spell - ", name)))
				continue;
			targ.hotbar_type[i] = HOTBAR_SPELL;
		}
		else
			continue;

		targ.hotbar_name[i] = name;
	}

	targ.hotbar_dirty = TRUE; // send the loaded bar to CSQC
	targ.hotbar_save_pending = FALSE;
};

// ============================================================
// PLAY TIME (/played, 2026-12-08)
// ============================================================
// The server is authoritative: the client never computes or stores play time.
// playtime_total holds all stored seconds. playtime_session_total accumulates the
// current login across saves/map transfers; playtime_session_start is the current
// server-time segment (0 = not counting). No periodic
// save and no periodic network update: the only traffic is the existing Chat
// event up and the existing private-notify packet down, both on demand.
//
// Fold the running session into the stored total and restart the session
// clock at now, so a save never double-counts and the session keeps accumulating
// from the save point. Called at the top of every full save (CSEv_Player_SaveChar
// below), which covers logout, map transfer, respawn, creation, marriage and
// login-token saves. Entity fields only — the type-1 save reads the old position
// from the live file through the parser globals, never from entity fields.
void(entity targ) Played_Fold =
{
	float elapsed;

	if (targ.playtime_session_start <= 0)
		return;
	elapsed = time - targ.playtime_session_start;
	if (elapsed < 0)
		elapsed = 0;
	targ.playtime_total = targ.playtime_total + elapsed;
	targ.playtime_session_total = targ.playtime_session_total + elapsed;
	targ.playtime_session_start = time;
};

// Human-readable duration, never raw seconds: "2 days, 3 hours, 14 minutes",
// "1 hour", "3 minutes", "less than a minute" under 60 seconds. Days only when
// >= 1 day; zero-valued parts are skipped.
string(float secs) Played_FormatDuration =
{
	float d;
	float h;
	float m;
	string out;

	if (secs < 60)
		return "less than a minute";

	d = floor(secs / 86400);
	secs = secs - d * 86400;
	h = floor(secs / 3600);
	secs = secs - h * 3600;
	m = floor(secs / 60);

	out = "";
	if (d > 0)
	{
		out = strcat(out, ftos(d), " day");
		if (d != 1)
			out = strcat(out, "s");
	}
	if (h > 0)
	{
		if (out != "")
			out = strcat(out, ", ");
		out = strcat(out, ftos(h), " hour");
		if (h != 1)
			out = strcat(out, "s");
	}
	if (m > 0)
	{
		if (out != "")
			out = strcat(out, ", ");
		out = strcat(out, ftos(m), " minute");
		if (m != 1)
			out = strcat(out, "s");
	}
	return out;
};

// Answer /played privately: total (stored + running session) and this session.
void(entity p) Played_Report =
{
	float total;
	float session;
	float elapsed;

	elapsed = 0;
	if (p.playtime_session_start > 0)
	{
		elapsed = time - p.playtime_session_start;
		if (elapsed < 0)
			elapsed = 0;
	}
	session = p.playtime_session_total + elapsed;
	if (session < 0)
		session = 0;
	total = p.playtime_total + elapsed;

	Social_Notify(p, strcat("^3Total time played: ^7", Played_FormatDuration(total)));
	Social_Notify(p, strcat("^3This session: ^7", Played_FormatDuration(session)));
};

// ============================================================
// SAVE CHARACTER
// ============================================================
void(entity targ, float type) CSEv_Player_SaveChar =
{
	if (!targ.loggedin)
		return;

	// /played: fold the running session into the stored total first, so every
	// full save persists a current total and the session restarts from here.
	Played_Fold(targ);
	string filename;
	float f;
	float i;
	float have_old_origin; // E9: TRUE once a position was read from the live file
	entity spawn_spot; // E9: default spawn point used when the live file has no position

	string old_origin_x;
	string old_origin_y;
	string old_origin_z;

	string old_angle_x;
	string old_angle_y;
	string old_angle_z;

	filename = strcat("chr/", targ.loginname, ".chr");

	// ========================================================
	// Preserve old position when type == 1
	// ========================================================

	if (type)
	{
		if (LoadCharacterFile(filename))
		{
			old_origin_x = ReadSaveString("ORIGIN_X");
			old_origin_y = ReadSaveString("ORIGIN_Y");
			old_origin_z = ReadSaveString("ORIGIN_Z");

			old_angle_x = ReadSaveString("ANGLE_X");
			old_angle_y = ReadSaveString("ANGLE_Y");
			old_angle_z = ReadSaveString("ANGLE_Z");

			if (old_origin_x != "" && old_origin_y != "" && old_origin_z != "")
				have_old_origin = TRUE;
		}

		if (have_old_origin)
		{
			// The live file had a position: fill any missing angle from the current
			// one, as before (same map, still valid).
			if (old_angle_x == "")
				old_angle_x = ftos(targ.angles_x);

			if (old_angle_y == "")
				old_angle_y = ftos(targ.angles_y);

			if (old_angle_z == "")
				old_angle_z = ftos(targ.angles_z);
		}
		else
		{
			// E9: the live file is unreadable or has no position. Do NOT substitute the
			// current (old-map) position: on a map transfer those coordinates belong to
			// the old map and can be out of bounds in the new one, and a failed transfer
			// followed by a fresh login would spawn the player there. Fall back to this
			// map's default spawn point instead — the one get_spawn_point() would pick
			// for this spawnloc, else the first info_player_start — always a valid
			// location. If the map has no spawn point at all the keys stay empty, so the
			// login path uses its (0,0,0) default rather than stale coordinates.
			spawn_spot = world;
			for (spawn_spot = world; (spawn_spot = find(spawn_spot, classname, "info_player_start")); )
			{
				if (spawn_spot.spawnloc == targ.spawnloc)
					break;
			}
			if (!spawn_spot)
				spawn_spot = find(world, classname, "info_player_start");

			if (spawn_spot)
			{
				old_origin_x = ftos(spawn_spot.origin_x);
				old_origin_y = ftos(spawn_spot.origin_y);
				old_origin_z = ftos(spawn_spot.origin_z);

				old_angle_x = ftos(spawn_spot.angles_x);
				old_angle_y = ftos(spawn_spot.angles_y);
				old_angle_z = ftos(spawn_spot.angles_z);
			}
			else
			{
				old_origin_x = "";
				old_origin_y = "";
				old_origin_z = "";
				old_angle_x = "";
				old_angle_y = "";
				old_angle_z = "";
			}
		}
	}

	// Write to a temp file; SaveFile_CommitChr swaps it in atomically (see the helpers above)
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return;

	// ========================================================
	// CHARACTER
	// ========================================================

	SaveSection(f, "CHARACTER");

	SaveString(f, "GUID", targ.guid);
	SaveString(f, "LOGINNAME", targ.loginname);
	SaveString(f, "GENDER", targ.gender);
	SaveString(f, "SPOUSE", targ.spouse);
	SaveFloat(f, "LASTLOGIN_DAYS", targ.lastlogin_days);
	SaveFloat(f, "PLAYTIME", targ.playtime_total); // /played: total seconds played (folded above)
	SaveFloat(f, "PLAYTIME_SESSION", targ.playtime_session_total); // current login, preserved across map transfers
	SaveFloat(f, "MARRY_DAY", targ.marry_day); // marriage tab: day number this character married, 0 = never recorded
	SaveFloat(f, "MARRY_TP_DAY", targ.marry_tp_day); // marriage tab: UTC day of the last teleport to the spouse, 0 = never
	SaveFloat(f, "MARRY_TP_SEC", targ.marry_tp_sec); // marriage tab: seconds since midnight UTC of the last teleport to the spouse

	SaveFloat(f, "MUSIC", targ.music);
	SaveString(f, "ZONE", targ.zonename);

	// Lantern / camera / spawn location (E7): these used to travel by map-transfer parms
	// only, so a plain logout lost them. Saved here so a login restores them; the parms
	// still carry the same values and overwrite these on a transfer resume.
	SaveFloat(f, "LANTERN", targ.lantern);
	SaveFloat(f, "CAMERA", targ.camera_toggle);
	SaveFloat(f, "SPAWNLOC", targ.spawnloc);

	// ========================================================
	// POSITION
	// ========================================================

	if (!type)
	{
		SaveFloat(f, "ORIGIN_X", targ.origin_x);
		SaveFloat(f, "ORIGIN_Y", targ.origin_y);
		SaveFloat(f, "ORIGIN_Z", targ.origin_z);

		SaveFloat(f, "ANGLE_X", targ.angles_x);
		SaveFloat(f, "ANGLE_Y", targ.angles_y);
		SaveFloat(f, "ANGLE_Z", targ.angles_z);
	}
	else
	{
		SaveString(f, "ORIGIN_X", old_origin_x);
		SaveString(f, "ORIGIN_Y", old_origin_y);
		SaveString(f, "ORIGIN_Z", old_origin_z);

		SaveString(f, "ANGLE_X", old_angle_x);
		SaveString(f, "ANGLE_Y", old_angle_y);
		SaveString(f, "ANGLE_Z", old_angle_z);
	}

	// ========================================================
	// STATS
	// ========================================================

	SaveSection(f, "STATS");

	SaveFloat(f, "HEALTH", targ.health);
	SaveFloat(f, "MAX_HEALTH", targ.max_health);

	SaveFloat(f, "MANA", targ.mana);
	SaveFloat(f, "MAX_MANA", targ.max_mana);

	SaveFloat(f, "LEVEL", targ.level);
	SaveFloat(f, "SKILLPOINTS", targ.skillpoints);
	SaveFloat(f, "RENOWN", targ.renown);

	SaveFloat(f, "EXP", targ.exp);
	SaveFloat(f, "EXP_NEXT", targ.exp_next);
	SaveFloat(f, "EXP_OLDNEXT", targ.exp_oldnext);

	SaveFloat(f, "GOLD", targ.gold);
	SaveFloat(f, "BANK_GOLD", targ.gold_bank);


	SaveFloat(f, "ATTACK_POWER_MIN", targ.attack_power_min);
	SaveFloat(f, "ATTACK_POWER_MAX", targ.attack_power_max);
	SaveFloat(f, "ATTACK_SPEED", targ.attack_speed);
	SaveFloat(f, "ATTACK_TYPE", targ.attack_type);
	SaveFloat(f, "ATTACK_STAMINA", targ.attack_stamina);
	SaveFloat(f, "ATTACK_LENGTH", targ.attack_length);

	SaveFloat(f, "BLOCK_VALUE", targ.blockvalue);


	SaveFloat(f, "PVP", targ.pvp);
	SaveFloat(f, "PVP_ENABLE_COUNT", targ.pvpenable_count);
	SaveFloat(f, "PVP_AUTOFLAGGED", targ.pvp_autoflagged);


	SaveString(f, "SPELL_EQUIPPED", targ.spell_equipped);

	SaveFloat(f, "SPELL_POWER_MIN", targ.spell_power_min);
	SaveFloat(f, "SPELL_POWER_MAX", targ.spell_power_max);

	SaveFloat(f, "PROJECTILE_POWER_MIN", targ.projectile_power_min);
	SaveFloat(f, "PROJECTILE_POWER_MAX", targ.projectile_power_max);

	// ========================================================
	// EQUIPMENT
	// ========================================================

	SaveSection(f, "EQUIPMENT");

	SaveString(f, "MAIN_HAND", targ.main_hand);
	SaveString(f, "OFF_HAND", targ.off_hand);

	SaveString(f, "ARMOR", targ.armorname);
	SaveFloat(f, "ARMOR_VALUE", targ.armorvalue);

	SaveString(f, "HELMET", targ.helmetname);
	SaveFloat(f, "HELMET_VALUE", targ.helmetvalue);
	SaveFloat(f, "HELMET_VISIBLE", targ.helmet_visible);

	SaveString(f, "GREAVES", targ.greavesname);
	SaveFloat(f, "GREAVES_VALUE", targ.greavesvalue);

	SaveString(f, "CAPE", targ.capename);
	SaveFloat(f, "CAPE_VALUE", targ.capevalue);

	SaveString(f, "BOOTS", targ.bootsname);
	SaveFloat(f, "BOOTS_VALUE", targ.bootsvalue);

	SaveString(f, "SHOULDERS", targ.shouldersname);
	SaveFloat(f, "SHOULDERS_VALUE", targ.shouldersvalue);

	SaveString(f, "GLOVES", targ.glovesname);
	SaveFloat(f, "GLOVES_VALUE", targ.glovesvalue);

	// Rings and necklace (2026-12-08)
	SaveString(f, "RING1", targ.ring1name);
	SaveFloat(f, "RING1_VALUE", targ.ring1value);

	SaveString(f, "RING2", targ.ring2name);
	SaveFloat(f, "RING2_VALUE", targ.ring2value);

	SaveString(f, "NECKLACE", targ.necklacename);
	SaveFloat(f, "NECKLACE_VALUE", targ.necklacevalue);

	// ========================================================
	// TOOLS
	// ========================================================

	SaveSection(f, "TOOLS");

	SaveFloat(f, "HATCHET_DURABILITY", targ.hatchet_durability);
	SaveFloat(f, "PICK_DURABILITY", targ.pick_durability);

	// ========================================================
	// SKILLS
	// ========================================================

	SaveSection(f, "SKILLS");

	SaveFloat(f, "UNARMED", targ.skill_unarmed);
	SaveFloat(f, "SLASH", targ.skill_slash);
	SaveFloat(f, "PIERCE", targ.skill_pierce);
	SaveFloat(f, "BASH", targ.skill_bash);

	SaveFloat(f, "STEALTH", targ.skill_stealth);
	SaveFloat(f, "BACKSTAB", targ.skill_backstab);

	SaveFloat(f, "OFFENSIVE_MAGIC", targ.skill_offensivemagic);
	SaveFloat(f, "DEFENSIVE_MAGIC", targ.skill_defensivemagic);
	SaveFloat(f, "NEUTRAL_MAGIC", targ.skill_neutralmagic);

	SaveFloat(f, "ENDURANCE", targ.skill_endurance);
	SaveFloat(f, "SPELL_RESIST", targ.skill_spellresist);

	SaveFloat(f, "ARCHERY", targ.skill_archery);

	SaveFloat(f, "HEALTH_REGEN", targ.skill_healthregen);
	SaveFloat(f, "MANA_REGEN", targ.skill_manaregen);

	SaveFloat(f, "HAGGLE", targ.skill_haggle);

	SaveFloat(f, "CLIMB", targ.skill_climb);
	SaveFloat(f, "SWIM", targ.skill_swim);
	SaveFloat(f, "ACROBATIC", targ.skill_acrobatic);

	SaveFloat(f, "MINING", targ.skill_mining);
	SaveFloat(f, "FISHING", targ.skill_fishing);
	SaveFloat(f, "WOODCUTTING", targ.skill_woodcutting);
	SaveFloat(f, "COOKING", targ.skill_cooking);

	// ========================================================
	// BUFFS
	// ========================================================

	// The food buff stores its remaining seconds, not the absolute end time: server time
	// starts over on the next map (or login), so an absolute timestamp would be wrong.
	float food_remaining = 0;
	if (targ.food_buff_paused > 0)
		food_remaining = targ.food_buff_paused; // died: the timer is paused until respawn
	else if (targ.food_buff_finished > time)
		food_remaining = targ.food_buff_finished - time;

	SaveSection(f, "FOOD");
	SaveFloat(f, "FOODTYPE", food_remaining > 0 ? targ.food_buff_type : 0);
	SaveFloat(f, "FOODREMAIN", food_remaining);

	// ========================================================
	// INVENTORY
	// ========================================================

	SaveSection(f, "INVENTORY");

	for (i = 0; i < targ.inv_count; i++)
	{
		if (targ.inventory[i] != "")
		{
			fputs(f,strcat(targ.inventory[i], "=", ftos(targ.inventory_count[i])), "\n");
		}
	}

	// ========================================================
	// SPELLS
	// ========================================================
	SaveSection(f, "SPELLS");

	for (i = 0; i < targ.spell_count; i++)
	{
		if (targ.spell[i] != "")
			fputs(f, targ.spell[i], "\n");
	}

	// ========================================================
	// HOTBAR (after SPELLS: the inventory loader reads up to [SPELLS], the spell loader up to the next section)
	// ========================================================
	SaveSection(f, "HOTBAR");
	Hotbar_WriteEntries(f, targ);

	// ========================================================
	// SECURITY
	// ========================================================

	SaveSection(f, "SECURITY");

	if (targ.password_hash != "" && targ.password_hash != __NULL__)
		SaveString(f, "PASSWORD", targ.password_hash);

	if (targ.token_hash != "" && targ.token_hash != __NULL__)
		SaveString(f, "TOKEN", targ.token_hash);

	fclose(f);

	// Checksum the temp file and swap it in atomically. On failure the live file is untouched:
	// don't report a save, and don't clear the pending flags below.
	if (!SaveFile_CommitChr(filename))
	{
		sprint(targ, PRINT_HIGH, "^1Failed to save character\n");
		return;
	}

	if (!save_silent)
		sprint(targ, PRINT_HIGH, strcat(targ.loginname, " character saved\n"));
	targ.inv_save_pending = FALSE; // the inventory was just written
	targ.hotbar_save_pending = FALSE; // and the hotbar
	Quest_SavePlayer(targ); // clears quest_save_pending

	if (!targ.inv_save_pending && !targ.quest_save_pending)
		targ.save_pending_time = 0;
};

// ============================================================
// LOADED-STAT VALIDATION (2026-12-08)
// ============================================================
// Loaded stats used to pass through almost unchecked: a tampered or damaged save could give
// level -5, negative gold, exp_next 0 (a live grenade for the level-up loop), or attack_speed -3.
// Clamp every loaded value to a sane range. Runs once after loading, and again after map-transfer
// parms are applied (sv_player.qc), so no path can leave the player in a state the loader itself
// would have rejected.
// Upper bounds added 2026-12-08 (audit L6): the checksum is plain unkeyed SHA-256, so a tampered
// save can carry a valid checksum — the values themselves have to be bounded. Caps are derived
// from the codebase (see the SAVE_MAX_* defines) and deliberately generous; equipment values are
// checked against the equipped item's real file values instead of a flat cap.

float(float v, float lo, float hi) Save_Clamp =
{
	if (v < lo)
		return lo;
	if (v > hi)
		return hi;
	return v;
};

// Upper bounds for loaded saves (2026-12-08, audit L6). Every cap is derived from the
// codebase and deliberately generous: no legitimate player may ever hit one. The one hard
// assumption is SAVE_MAX_LEVEL — no level cap exists in code, so 100 is chosen: reaching
// it needs ~38M total XP (115 x sum of L^2, L=1..99) in a game with one zone, 7 quests
// and one monster type, far beyond reachable play.
// NOTE on keying: the checksum is plain digest_hex("SHA2-256", data) with no secret, and
// no hardcoded secret could fix that — this code is open source and the server binary is
// distributed, so any key in the repo is public. Real tamper-proofing would need a secret
// kept off the repo / outside the distributed build; until then, these bounds are the
// defense: a recomputed checksum still can't grant more than a legitimate endgame player.
#define SAVE_MAX_LEVEL 100 // no cap in code; exp_next(100) = 1,150,000, total XP to 100 = 1,150,000
#define SAVE_MAX_RENOWN 100 // each Renown needs a full level-100 grind (~1.15M XP); 100 is far beyond legitimate play
#define SAVE_MAX_SKILLPOINTS 1525 // 25 starting (sv_player.qc) + 15 per level-up (sv_expsys.qc) x 100 levels
#define SAVE_MAX_GOLD 10000000 // no player-gold cap in code; same as GBANK_GOLD_MAX (enums.qc), orders above legit earnings (quest rewards <= 250g)
#define SAVE_MAX_EXP 50000000 // total XP to level 100 is 1,150,000; 50M leaves headroom
#define SAVE_MAX_EXP_NEXT 1150000 // ceil(100 x 100^2 x 1.15), the level-100 threshold (sv_expsys.qc)
#define SAVE_MAX_HEALTH 1300 // 100 base + 12 per level-up (sv_expsys.qc) x 100 levels (1288 at level 100)
#define SAVE_MAX_MANA 525 // 25 base (sv_player.qc) + 5 per level-up (sv_expsys.qc) x 100 levels (520 at level 100)
#define SAVE_MAX_POWER 100 // defense-in-depth backstop: highest real weapon power is 7, highest spell power 22 (Fireball); Light Heal heals from max HP (15-20% + DefMag bonus, up to ~278 at level 100), not from power
#define SAVE_MAX_JOB_SKILL 1000 // mining/fishing/woodcutting grow +0.1 per action with no cap in code; 1000 = 10,000 actions
#define SAVE_MAX_PLAYTIME 315360000 // 10 years in seconds: no legitimate player reaches it; a tampered PLAYTIME above this is clamped, never trusted

// ============================================================
// LOADED-ITEM LOOKUP (2026-12-08, audit L6)
// ============================================================
// Equipment validation needs an item file's real values, but this file is compiled before
// sv_itemcache.qc, so the itemcache_* arrays are not visible here — and ItemCache_Index
// would poison the shared 64-slot cache with every bogus name (audit L10): it stores the
// key before fopen and keeps the slot on a miss. These helpers read itm/<name>.txt
// directly, the same way the cache does, so neither the equipment check nor the inventory
// loader below ever touches the cache with an untrusted name. The file key is the
// lowercased name with spaces removed, keys are lowercased, and the defaults match the
// cache (speed 1, required level 1, everything else 0 / ""). Called for the 12 equipped
// slots and for each inventory line, once per login (and once per map transfer, when
// Save_ValidatePlayer runs again).

// Last item file read by Save_LoadItemStats (below); "" / 0 when the file has no such key.
string save_item_name;
float save_item_attack_type;
float save_item_attack_min;
float save_item_attack_max;
float save_item_attack_speed;
float save_item_attack_stamina;
float save_item_attack_length;
float save_item_armor;
float save_item_block;
float save_item_proj_min;
float save_item_proj_max;
float save_item_required_level;

// TRUE when itm/<itemname>.txt exists, with its stats in the save_item_* globals above.
float(string itemname) Save_LoadItemStats =
{
	string key = string_tolower(string_remove_spaces(itemname));
	float f;
	string line;
	float p;
	string k;
	string v;

	// Item names never contain path characters; refuse anything that could escape itm/.
	if (strstrofs(key, "/", 0) >= 0)
		return FALSE;
	if (strstrofs(key, "\\", 0) >= 0)
		return FALSE;
	if (strstrofs(key, "..", 0) >= 0)
		return FALSE;

	f = fopen(strcat("itm/", key, ".txt"), FILE_READ);
	if (f < 0)
		return FALSE;

	save_item_name = "";
	save_item_attack_type = 0;
	save_item_attack_min = 0;
	save_item_attack_max = 0;
	save_item_attack_speed = 1;
	save_item_attack_stamina = 0;
	save_item_attack_length = 0;
	save_item_armor = 0;
	save_item_block = 0;
	save_item_proj_min = 0;
	save_item_proj_max = 0;
	save_item_required_level = 1;

	while ((line = fgets(f)))
	{
		p = strstrofs(line, "=", 0);
		if (p < 0)
			continue;
		k = strtolower(substring(line, 0, p));
		v = substring(line, p + 1, 999);
		if (k == "name")
			save_item_name = v;
		else if (k == "attack_type")
			save_item_attack_type = stof(v);
		else if (k == "attack_power_min")
			save_item_attack_min = stof(v);
		else if (k == "attack_power_max")
			save_item_attack_max = stof(v);
		else if (k == "attack_speed")
			save_item_attack_speed = stof(v);
		else if (k == "attack_stamina")
			save_item_attack_stamina = stof(v);
		else if (k == "attack_length")
			save_item_attack_length = stof(v);
		else if (k == "armor")
			save_item_armor = stof(v);
		else if (k == "block")
			save_item_block = stof(v);
		else if (k == "projectile_power_min")
			save_item_proj_min = stof(v);
		else if (k == "projectile_power_max")
			save_item_proj_max = stof(v);
		else if (k == "required_level")
			save_item_required_level = stof(v);
	}

	fclose(f);
	return TRUE;
};

// Highest value a point-bought skill can legitimately hold: CSEv_User_AddSkillPoint_f
// (sv_expsys.qc) only raises a skill while it is below level*10+10+50*renown, and
// below the per-skill hard cap where one exists. hardcap 0 = no hard cap.
float(float hardcap) Save_SkillCap =
{
	float cap = (self.level * 10) + 10 + 50 * self.renown;
	if (hardcap > 0)
	{
		if (hardcap < cap)
			cap = hardcap;
	}
	// Renown headroom: the bonus (+0.1 per Renown per point, sv_expsys.qc) can push a
	// skill a little past the cap — a point spent just below it lands at up to cap +
	// 1 + 0.1*renown. Leave that room, or a legitimate skill would be trimmed on
	// every load. The headroom is ~1-2 points against caps in the hundreds, so the
	// anti-tamper bound is barely weakened.
	return cap + 1 + 0.1 * self.renown;
};

// TRUE when the loaded spell list contains the spell (stored with the "Spell - " prefix).
float(string spellname) Save_HasLearnedSpell =
{
	float i;
	for (i = 0; i < self.spell_count; i++)
	{
		if (self.spell[i] == spellname)
			return TRUE;
	}
	return FALSE;
};

// Slot being validated by Save_ValidateArmorSlot (below): QuakeC has no pass-by-reference,
// so the name/value travel in these globals.
string save_slot_name;
float save_slot_value;

// Validate one armor/jewelry slot against the item it names. The name must be a real item
// that belongs in this slot (Item_EquipSlot, enums.qc) or the slot's empty placeholder;
// the value must be the item's real armor=, never more. Anything else is treated as empty:
// unknown names, items in the wrong slot, and items the character is too low a level for
// (level never drops, so a legitimately equipped item always meets its required_level).
// A lower-than-real value is left alone: it only hurts the wearer.
void(float want_slot, string empty_name) Save_ValidateArmorSlot =
{
	if (save_slot_name == "" || save_slot_name == empty_name)
	{
		save_slot_name = empty_name;
		save_slot_value = 0;
		return;
	}
	if (Item_EquipSlot(save_slot_name) != want_slot)
	{
		save_slot_name = empty_name;
		save_slot_value = 0;
		return;
	}
	if (!Save_LoadItemStats(save_slot_name))
	{
		save_slot_name = empty_name;
		save_slot_value = 0;
		return;
	}
	if (self.level < save_item_required_level)
	{
		save_slot_name = empty_name;
		save_slot_value = 0;
		return;
	}
	if (save_slot_value > save_item_armor)
		save_slot_value = save_item_armor;
	if (save_slot_value < 0)
		save_slot_value = 0;
	if (save_item_name != "")
		save_slot_name = save_item_name;
};

// Reset the main hand to the unarmed state (CSEv_User_UnequipMainhand_, sv_items.qc).
void() Save_UnequipMainHand =
{
	float unarmed_speed;

	self.main_hand = "Unarmed";
	self.attack_power_min = 1;
	self.attack_power_max = 1;
	self.attack_stamina = 5;
	self.attack_type = 0;
	self.attack_length = 32;
	// Unarmed speed scales with skill: 3 - skill*0.0145, floor 0.1 (sv_items.qc,
	// sv_combat.qc). The skill at unequip time is unknowable now, so only forbid being
	// faster than the CURRENT skill allows: a stored speed below the formula is reset up
	// to it, a slower (stale) one is left alone.
	unarmed_speed = 3 - (self.skill_unarmed * 0.0145);
	if (unarmed_speed < 0.1)
		unarmed_speed = 0.1;
	if (self.attack_speed < unarmed_speed)
		self.attack_speed = unarmed_speed;
	if (self.attack_speed > 3)
		self.attack_speed = 3;
};

// Reset the off hand to the empty state (CSEv_User_UnequipOffhand_, sv_items.qc).
void() Save_UnequipOffHand =
{
	self.off_hand = "Empty";
	self.blockvalue = 0;
	self.projectile_power_min = 0;
	self.projectile_power_max = 0;
};

// The main hand drives every combat stat (sv_items.qc Player_EquipItem): power, speed,
// stamina, type and length all come straight from the equipped weapon's file, so a
// tampered save can only be brought back in line by comparing against that file.
// Power and length are capped DOWN to the item's values, never raised: a fresh
// character's Broken Sword legitimately stores attack_length 64 (sv_player.qc) while the
// file says 75, and that stays as-is. Speed and stamina are the exception: they are a
// cooldown and a cost, so a LOWER value is the exploit — those are forced UP to the
// item's value. Type is forced to the item's exactly.
void() Save_ValidateMainHand =
{
	if (self.main_hand == "" || self.main_hand == "Unarmed")
	{
		Save_UnequipMainHand();
		return;
	}
	if (Item_EquipSlot(self.main_hand) != EQUIP_MAINHAND)
	{
		Save_UnequipMainHand();
		return;
	}
	if (!Save_LoadItemStats(self.main_hand))
	{
		Save_UnequipMainHand();
		return;
	}
	if (self.level < save_item_required_level)
	{
		Save_UnequipMainHand();
		return;
	}
	if (self.attack_power_min > save_item_attack_min)
		self.attack_power_min = save_item_attack_min;
	if (self.attack_power_max > save_item_attack_max)
		self.attack_power_max = save_item_attack_max;
	if (self.attack_power_min > self.attack_power_max)
		self.attack_power_min = self.attack_power_max;
	// Bows/arrows (type 4) always attack at speed 2 (sv_items.qc); anything else uses
	// the file's speed.
	if (save_item_attack_type == 4)
		self.attack_speed = 2;
	else if (self.attack_speed < save_item_attack_speed)
		self.attack_speed = save_item_attack_speed;
	if (self.attack_stamina < save_item_attack_stamina)
		self.attack_stamina = save_item_attack_stamina;
	if (self.attack_type != save_item_attack_type)
		self.attack_type = save_item_attack_type;
	if (self.attack_length > save_item_attack_length)
		self.attack_length = save_item_attack_length;
	if (save_item_name != "")
		self.main_hand = save_item_name;
};

// The off hand drives block and bow power (sv_items.qc Player_EquipItem): blockvalue and
// projectile power come straight from the equipped shield/bow's file. Higher is the
// exploit direction for both, so they are capped DOWN to the item's values, never raised.
void() Save_ValidateOffHand =
{
	if (self.off_hand == "" || self.off_hand == "Empty")
	{
		Save_UnequipOffHand();
		return;
	}
	if (Item_EquipSlot(self.off_hand) != EQUIP_OFFHAND)
	{
		Save_UnequipOffHand();
		return;
	}
	if (!Save_LoadItemStats(self.off_hand))
	{
		Save_UnequipOffHand();
		return;
	}
	if (self.level < save_item_required_level)
	{
		Save_UnequipOffHand();
		return;
	}
	if (self.blockvalue > save_item_block)
		self.blockvalue = save_item_block;
	if (self.projectile_power_min > save_item_proj_min)
		self.projectile_power_min = save_item_proj_min;
	if (self.projectile_power_max > save_item_proj_max)
		self.projectile_power_max = save_item_proj_max;
	if (self.projectile_power_min > self.projectile_power_max)
		self.projectile_power_min = self.projectile_power_max;
	if (save_item_name != "")
		self.off_hand = save_item_name;
};

// The memorized spell must be one of the 4 known spells (or "None") and the character
// must have learned it; its power is fixed per spell (sv_magic.qc CSEv_EquipSpell_s).
// The "Spell - " prefix is tolerated: the equip handler stores the bare name.
void() Save_ValidateSpellEquipped =
{
	string eq = self.spell_equipped;
	if (substring(eq, 0, 8) == "Spell - ")
		eq = substring(eq, 8, 999);

	if (eq == "Thorn")
	{
		if (!Save_HasLearnedSpell("Spell - Thorn"))
			eq = "None";
	}
	else if (eq == "Light Heal")
	{
		if (!Save_HasLearnedSpell("Spell - Light Heal"))
			eq = "None";
	}
	else if (eq == "Levitate")
	{
		if (!Save_HasLearnedSpell("Spell - Levitate"))
			eq = "None";
	}
	else if (eq == "Fireball")
	{
		if (!Save_HasLearnedSpell("Spell - Fireball"))
			eq = "None";
	}
	else
		eq = "None";

	self.spell_equipped = eq;

	if (eq == "Thorn")
	{
		self.spell_power_min = 5;
		self.spell_power_max = 10;
	}
	else if (eq == "Light Heal")
	{
		// Light Heal heals from max HP, not from power (see sv_magic.qc): 0/0, not the stale 25-50.
		self.spell_power_min = 0;
		self.spell_power_max = 0;
	}
	else if (eq == "Fireball")
	{
		self.spell_power_min = 11;
		self.spell_power_max = 22;
	}
	else
	{
		self.spell_power_min = 0;
		self.spell_power_max = 0;
	}
};

void() Save_ValidatePlayer =
{
	if (self.max_health <= 0)
		self.max_health = 100;
	if (self.max_health > SAVE_MAX_HEALTH)
		self.max_health = SAVE_MAX_HEALTH;
	self.health = Save_Clamp(self.health, 1, self.max_health);

	if (self.max_mana <= 0)
		self.max_mana = 50;
	if (self.max_mana > SAVE_MAX_MANA)
		self.max_mana = SAVE_MAX_MANA;
	self.mana = Save_Clamp(self.mana, 0, self.max_mana);

	if (self.level < 1)
		self.level = 1;
	if (self.level > SAVE_MAX_LEVEL)
		self.level = SAVE_MAX_LEVEL;
	if (self.skillpoints < 0)
		self.skillpoints = 0;
	if (self.skillpoints > SAVE_MAX_SKILLPOINTS)
		self.skillpoints = SAVE_MAX_SKILLPOINTS;
	if (self.renown < 0)
		self.renown = 0;
	if (self.renown > SAVE_MAX_RENOWN)
		self.renown = SAVE_MAX_RENOWN;
	if (self.exp < 0)
		self.exp = 0;
	if (self.exp > SAVE_MAX_EXP)
		self.exp = SAVE_MAX_EXP;
	if (self.exp_next <= 0)
		self.exp_next = ceil(100 * (self.level * self.level * 1.15));
	if (self.exp_next > SAVE_MAX_EXP_NEXT)
		self.exp_next = SAVE_MAX_EXP_NEXT;
	if (self.exp_oldnext < 0)
		self.exp_oldnext = 0;
	if (self.exp_oldnext > SAVE_MAX_EXP_NEXT)
		self.exp_oldnext = SAVE_MAX_EXP_NEXT;
	if (self.gold < 0)
		self.gold = 0;
	if (self.gold > SAVE_MAX_GOLD)
		self.gold = SAVE_MAX_GOLD;
	if (self.gold_bank < 0)
		self.gold_bank = 0;
	if (self.gold_bank > SAVE_MAX_GOLD)
		self.gold_bank = SAVE_MAX_GOLD;

	// /played: a tampered PLAYTIME must not break the login or the report
	if (self.playtime_total < 0)
		self.playtime_total = 0;
	if (self.playtime_total > SAVE_MAX_PLAYTIME)
		self.playtime_total = SAVE_MAX_PLAYTIME;
	if (self.playtime_session_total < 0)
		self.playtime_session_total = 0;
	if (self.playtime_session_total > SAVE_MAX_PLAYTIME)
		self.playtime_session_total = SAVE_MAX_PLAYTIME;

	// Marriage tab: a tampered MARRY_DAY / teleport stamp must not break the login or the report
	if (self.marry_day < 0)
		self.marry_day = 0;
	if (self.marry_day > Marriage_TodayDays())
		self.marry_day = Marriage_TodayDays();
	if (self.marry_tp_day < 0)
		self.marry_tp_day = 0;
	if (self.marry_tp_sec < 0)
		self.marry_tp_sec = 0;
	if (self.marry_tp_sec > 86399)
		self.marry_tp_sec = 86399;

	if (self.attack_power_min < 0)
		self.attack_power_min = 0;
	if (self.attack_power_max < 0)
		self.attack_power_max = 0;
	if (self.attack_power_min > self.attack_power_max)
		self.attack_power_min = self.attack_power_max;
	if (self.attack_speed <= 0)
		self.attack_speed = 1;
	self.attack_type = Save_Clamp(self.attack_type, 0, 4);
	if (self.attack_stamina < 0)
		self.attack_stamina = 0;
	if (self.attack_length < 0)
		self.attack_length = 0;
	if (self.blockvalue < 0)
		self.blockvalue = 0;

	// PvP uses 0 = unavailable, 1 = enabled, 2 = disabled. Preserve all three states;
	// clamping to 1 silently converted saved PvP-off characters into PvP-on at login.
	self.pvp = Save_Clamp(self.pvp, 0, 2);
	if (self.pvpenable_count < 0)
		self.pvpenable_count = 0;
	self.pvp_autoflagged = Save_Clamp(self.pvp_autoflagged, 0, 1);

	if (self.spell_power_min < 0)
		self.spell_power_min = 0;
	if (self.spell_power_max < 0)
		self.spell_power_max = 0;
	if (self.projectile_power_min < 0)
		self.projectile_power_min = 0;
	if (self.projectile_power_max < 0)
		self.projectile_power_max = 0;

	if (self.armorvalue < 0)
		self.armorvalue = 0;
	if (self.helmetvalue < 0)
		self.helmetvalue = 0;
	if (self.greavesvalue < 0)
		self.greavesvalue = 0;
	if (self.capevalue < 0)
		self.capevalue = 0;
	if (self.bootsvalue < 0)
		self.bootsvalue = 0;
	if (self.shouldersvalue < 0)
		self.shouldersvalue = 0;
	if (self.glovesvalue < 0)
		self.glovesvalue = 0;
	if (self.ring1value < 0)
		self.ring1value = 0;
	if (self.ring2value < 0)
		self.ring2value = 0;
	if (self.necklacevalue < 0)
		self.necklacevalue = 0;

	self.hatchet_durability = Save_Clamp(self.hatchet_durability, 0, 100);
	self.pick_durability = Save_Clamp(self.pick_durability, 0, 100);

	// Point-bought skills: capped at the level-based cap (and the per-skill hard cap where
	// one exists) from CSEv_User_AddSkillPoint_f (sv_expsys.qc). Job skills grow +0.1 per
	// action with no cap in code, so they get a generous flat cap instead.
	self.skill_unarmed = Save_Clamp(self.skill_unarmed, 0, Save_SkillCap(0));
	self.skill_slash = Save_Clamp(self.skill_slash, 0, Save_SkillCap(0));
	self.skill_pierce = Save_Clamp(self.skill_pierce, 0, Save_SkillCap(0));
	self.skill_bash = Save_Clamp(self.skill_bash, 0, Save_SkillCap(0));
	self.skill_stealth = Save_Clamp(self.skill_stealth, 0, Save_SkillCap(225));
	self.skill_backstab = Save_Clamp(self.skill_backstab, 0, Save_SkillCap(0));
	self.skill_offensivemagic = Save_Clamp(self.skill_offensivemagic, 0, Save_SkillCap(0));
	self.skill_defensivemagic = Save_Clamp(self.skill_defensivemagic, 0, Save_SkillCap(0));
	self.skill_neutralmagic = Save_Clamp(self.skill_neutralmagic, 0, Save_SkillCap(0));
	self.skill_endurance = Save_Clamp(self.skill_endurance, 0, Save_SkillCap(400));
	self.skill_spellresist = Save_Clamp(self.skill_spellresist, 0, Save_SkillCap(0));
	self.skill_archery = Save_Clamp(self.skill_archery, 0, Save_SkillCap(0));
	self.skill_healthregen = Save_Clamp(self.skill_healthregen, 0, Save_SkillCap(240));
	self.skill_manaregen = Save_Clamp(self.skill_manaregen, 0, Save_SkillCap(240));
	self.skill_haggle = Save_Clamp(self.skill_haggle, 0, Save_SkillCap(0));
	self.skill_climb = Save_Clamp(self.skill_climb, 0, Save_SkillCap(300));
	self.skill_swim = Save_Clamp(self.skill_swim, 0, Save_SkillCap(300));
	self.skill_acrobatic = Save_Clamp(self.skill_acrobatic, 0, Save_SkillCap(300));
	self.skill_mining = Save_Clamp(self.skill_mining, 0, SAVE_MAX_JOB_SKILL);
	self.skill_fishing = Save_Clamp(self.skill_fishing, 0, SAVE_MAX_JOB_SKILL);
	self.skill_woodcutting = Save_Clamp(self.skill_woodcutting, 0, SAVE_MAX_JOB_SKILL);
	self.skill_cooking = Save_Clamp(self.skill_cooking, 0, SAVE_MAX_JOB_SKILL);

	// Equipment: every combat/armor value must come from the equipped item's file
	// (sv_items.qc Player_EquipItem). Unknown or wrong-slot items are unequipped.
	Save_ValidateMainHand();
	Save_ValidateOffHand();

	save_slot_name = self.armorname;
	save_slot_value = self.armorvalue;
	Save_ValidateArmorSlot(EQUIP_ARMOR, "Plain Clothes");
	self.armorname = save_slot_name;
	self.armorvalue = save_slot_value;

	save_slot_name = self.helmetname;
	save_slot_value = self.helmetvalue;
	Save_ValidateArmorSlot(EQUIP_HELMET, "None");
	self.helmetname = save_slot_name;
	self.helmetvalue = save_slot_value;

	save_slot_name = self.greavesname;
	save_slot_value = self.greavesvalue;
	Save_ValidateArmorSlot(EQUIP_GREAVES, "None");
	self.greavesname = save_slot_name;
	self.greavesvalue = save_slot_value;

	save_slot_name = self.capename;
	save_slot_value = self.capevalue;
	Save_ValidateArmorSlot(EQUIP_CAPE, "None");
	self.capename = save_slot_name;
	self.capevalue = save_slot_value;

	save_slot_name = self.bootsname;
	save_slot_value = self.bootsvalue;
	Save_ValidateArmorSlot(EQUIP_BOOTS, "None");
	self.bootsname = save_slot_name;
	self.bootsvalue = save_slot_value;

	save_slot_name = self.shouldersname;
	save_slot_value = self.shouldersvalue;
	Save_ValidateArmorSlot(EQUIP_SHOULDERS, "None");
	self.shouldersname = save_slot_name;
	self.shouldersvalue = save_slot_value;

	save_slot_name = self.glovesname;
	save_slot_value = self.glovesvalue;
	Save_ValidateArmorSlot(EQUIP_GLOVES, "None");
	self.glovesname = save_slot_name;
	self.glovesvalue = save_slot_value;

	save_slot_name = self.ring1name;
	save_slot_value = self.ring1value;
	Save_ValidateArmorSlot(EQUIP_RING1, "None");
	self.ring1name = save_slot_name;
	self.ring1value = save_slot_value;

	// Rings list as EQUIP_RING1 but may legitimately sit in either ring slot (enums.qc).
	save_slot_name = self.ring2name;
	save_slot_value = self.ring2value;
	Save_ValidateArmorSlot(EQUIP_RING1, "None");
	self.ring2name = save_slot_name;
	self.ring2value = save_slot_value;

	save_slot_name = self.necklacename;
	save_slot_value = self.necklacevalue;
	Save_ValidateArmorSlot(EQUIP_NECKLACE, "None");
	self.necklacename = save_slot_name;
	self.necklacevalue = save_slot_value;

	// Memorized spell: must be known, and its power is fixed per spell.
	Save_ValidateSpellEquipped();

	// Defense-in-depth backstops for the combat stats. The cross-checks above are the
	// real caps — the highest real values are weapon power 7, spell power 50, projectile
	// power 3, attack length 95, attack stamina 40, block 6 — but a value above these can
	// only come from a tampered save, never from legitimate play today.
	if (self.attack_power_min > SAVE_MAX_POWER)
		self.attack_power_min = SAVE_MAX_POWER;
	if (self.attack_power_max > SAVE_MAX_POWER)
		self.attack_power_max = SAVE_MAX_POWER;
	if (self.attack_power_min > self.attack_power_max)
		self.attack_power_min = self.attack_power_max;
	if (self.spell_power_min > SAVE_MAX_POWER)
		self.spell_power_min = SAVE_MAX_POWER;
	if (self.spell_power_max > SAVE_MAX_POWER)
		self.spell_power_max = SAVE_MAX_POWER;
	if (self.projectile_power_min > SAVE_MAX_POWER)
		self.projectile_power_min = SAVE_MAX_POWER;
	if (self.projectile_power_max > SAVE_MAX_POWER)
		self.projectile_power_max = SAVE_MAX_POWER;
	if (self.projectile_power_min > self.projectile_power_max)
		self.projectile_power_min = self.projectile_power_max;
	if (self.attack_length > 200)
		self.attack_length = 200;
	if (self.attack_stamina > 100)
		self.attack_stamina = 100;
	if (self.attack_speed < 0.1)
		self.attack_speed = 0.1;
	if (self.blockvalue > 100)
		self.blockvalue = 100;
};

// Spells a character can legitimately have learned (stored with the "Spell - " prefix, see LearnSpell)
float(string s) Save_IsKnownSpell =
{
	if (s == "Spell - Thorn")
		return TRUE;
	if (s == "Spell - Light Heal")
		return TRUE;
	if (s == "Spell - Levitate")
		return TRUE;
	if (s == "Spell - Fireball")
		return TRUE;
	return FALSE;
};

// ============================================================
// LOAD CHARACTER
// ============================================================

void(string LOGIN_NAME, string LOGIN_PASSWORD) CSEv_ResumeCharacter_ss =
{
	resume_ok = FALSE;

	if (cvar("developer") > 0)
		return;

	// Already in the world, don't load another character over the live one
	if (self.classname == "player")
		return;

	if (!CharName_IsSafe(LOGIN_NAME))
	{
		sprint(self, PRINT_HIGH, "Character doesn't exist\n");
		return;
	}

	// Failed-password throttle runs before file access or password hashing.
	if (!Login_ThrottleOk(self))
	{
		sprint(self, PRINT_HIGH, "^1Too many failed login attempts, please wait a minute and try again\n");
		return;
	}

	// Reconnect throttle also runs before file access, hashing, and all character packets.
	// Internal map-transfer resumes are not logouts and must never consume reconnect allowance.
	if (!resume_is_transfer && !Login_ReconnectOk(self, LOGIN_NAME))
	{
		sprint(self, PRINT_HIGH, "^1You are reconnecting too quickly. Please wait before logging in again.\n");
		return;
	}

	// Banned (sv_admin.qc, banned.txt): refuse before the character file is even read.
	// This covers password login and token login, which both come through here.
	if (Admin_IsBanned(LOGIN_NAME))
	{
		sprint(self, PRINT_HIGH, "^1You are banned from this server\n");
		return;
	}

	float i;
	float restored_from_backup = FALSE; // TRUE once the .bak has been loaded instead of the live file

	string filename;
	string file_password;
	string encoded_password;

	filename = strcat("chr/", LOGIN_NAME, ".chr");

	// ========================================================
	// LOAD FILE
	// ========================================================

	// The live file can be missing even though the character exists: the atomic save
	// moves it aside first (SaveFile_AtomicReplace), so a crash in the rename window —
	// or an external delete — leaves only the .bak. Try the backup before giving up.
	// The completeness / checksum checks below then run on the loaded backup lines,
	// exactly as they do for a damaged live file.
	if (!LoadCharacterFile(filename))
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
		{
			sprint(self, PRINT_HIGH, "Character doesn't exist\n");
			return;
		}
		restored_from_backup = TRUE;
		print("Character save was missing, restored from backup\n");
	}

	// A truncated or tampered save must never load as a half-empty character. Try the backup
	// (the previous good copy, kept by the atomic save); refuse the login if that fails too.
	// This runs before the password check below, so a truncated file can never fall into the
	// "new character" branch and let anyone set a new password for the character.
	if (!SaveFile_IsComplete(LOGIN_NAME))
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
		{
			sprint(self, PRINT_HIGH, "^1Character save is corrupted, please contact an admin\n");
			return;
		}
		if (!SaveFile_IsComplete(LOGIN_NAME))
		{
			sprint(self, PRINT_HIGH, "^1Character save is corrupted, please contact an admin\n");
			return;
		}
		restored_from_backup = TRUE;
		print("Character save was damaged, restored from backup\n");
	}
	if (!SaveFile_VerifyChecksum())
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
		{
			sprint(self, PRINT_HIGH, "^1Character save is corrupted, please contact an admin\n");
			return;
		}
		if (!SaveFile_VerifyChecksum())
		{
			sprint(self, PRINT_HIGH, "^1Character save is corrupted, please contact an admin\n");
			return;
		}
		restored_from_backup = TRUE;
		print("Character save was damaged, restored from backup\n");
	}

	// Put a restored backup back as the live file now, while its contents are validated
	// and in memory: the end-of-login save below rewrites the live file anyway, but a
	// login that then fails (wrong password, GUID lock) or a save that fails must never
	// leave the character with no live file at all. When the live file exists but is
	// corrupt the rename is refused (frename won't overwrite) and the login save below
	// repairs it instead.
	if (restored_from_backup)
	{
		if (frename(strcat(filename, ".bak"), filename) != 0)
		{
			// E6: the live file exists but is corrupt, so the rename was refused (frename
			// won't overwrite). Remove the corrupt live file and retry: the backup in
			// memory is already verified complete and checksum-valid, so this repairs the
			// live file now instead of leaving it corrupt when the login below fails at
			// the password or GUID-lock check (previously only a successful login's save
			// repaired it). If the retry also fails the character still loads from the
			// in-memory backup, and the end-of-login save rewrites the live file.
			fremove(filename);
			if (frename(strcat(filename, ".bak"), filename) != 0)
				print("Character save was restored from backup, but the live file could not be rewritten yet\n");
		}
	}

	// ========================================================
	// GUID CHECK
	// ========================================================

	string file_guid;
	file_guid = ReadSaveString("GUID");

	self.guid = infokey(self, INFOKEY_P_GUID);

	if (cvar("sv_multilogin") == 0)
	{
		entity targ;

		for (targ = world; (targ = find(targ, classname, "player")); )
		{
			if (targ != self && targ.guid == self.guid)
			{
				sprint(self, PRINT_HIGH, "You cannot run multiple instances of Tremor RPG on the same server\n");
				dropclient(self);
				return;
			}
		}
	}

	// ========================================================
	// PASSWORD
	// ========================================================

	file_password = ReadSaveString("PASSWORD");
	string file_token = ReadSaveString("TOKEN");

	if (resume_by_token)
	{
		// "Use Last Login" and map transfers send the saved login token, not the password
		if (file_password == "" || file_token == "" || LOGIN_PASSWORD == "" ||
			digest_hex("SHA2-256", LOGIN_PASSWORD) != file_token)
		{
			sprint(self, PRINT_HIGH, "^1Saved login is no longer valid, please enter your password\n");
			Login_FailedAttempt(self);
			return;
		}
	}
	else if (file_password != "")
	{
		encoded_password = EncodePassword(LOGIN_NAME, LOGIN_PASSWORD);

		if (encoded_password != file_password)
		{
			sprint(self, PRINT_HIGH, "^1Incorrect password\n");
			Login_FailedAttempt(self);
			return;
		}
	}
	else
	{
		if (LOGIN_PASSWORD == "")
		{
			sprint(self, PRINT_HIGH, "^1Password required\n");
			return;
		}
		file_password = EncodePassword(LOGIN_NAME, LOGIN_PASSWORD);
	}

	// The password (or token) was right: a typo streak ends here.
	Login_ClearAttempts(self);

	// ========================================================
	// GUID LOCK
	// ========================================================
	// Characters are bound to the computer that last saved them.
	// To move a character, wipe the GUID line in its save, or set sv_guidlock 0.

	if (cvar("sv_guidlock") && file_guid != "" && file_guid != self.guid)
	{
		sprint(self, PRINT_HIGH, "^1This character is locked to another computer\n");
		return;
	}

	self.password_hash = file_password;
	self.token_hash = file_token;

	// ========================================================
	// CHARACTER
	// ========================================================

	self.netname = self.loginname = ReadSaveString("LOGINNAME");
	self.gender = ReadSaveString("GENDER");
	self.spouse = ReadSaveString("SPOUSE"); // "" on old saves: unmarried
	self.lastlogin_days = ReadSaveFloat("LASTLOGIN_DAYS", 0); // 0 on old saves: never recorded
	self.playtime_total = ReadSaveFloat("PLAYTIME", 0); // /played: 0 on old saves: no time recorded yet
	self.playtime_session_total = ReadSaveFloat("PLAYTIME_SESSION", 0); // 0 on older saves; current login survives map transfers
	self.marry_day = ReadSaveFloat("MARRY_DAY", 0); // 0 on old saves: never recorded (Marriage_DaysMarried falls back to the tracking start)
	self.marry_tp_day = ReadSaveFloat("MARRY_TP_DAY", 0); // 0 on old saves: never teleported
	self.marry_tp_sec = ReadSaveFloat("MARRY_TP_SEC", 0);
	self.music = ReadSaveFloat("MUSIC",0);
	self.zonename = ReadSaveString("ZONE");
	self.lantern = ReadSaveFloat("LANTERN", 0); // 0 on old saves: lantern off
	self.camera_toggle = ReadSaveFloat("CAMERA", 0); // 0 on old saves: first person
	self.spawnloc = ReadSaveFloat("SPAWNLOC", 0); // 0 on old saves: default spawn point

	if (!self.loggedin)
	{
		self.origin_x =
			ReadSaveFloat("ORIGIN_X",0);

		self.origin_y =
			ReadSaveFloat("ORIGIN_Y",0);

		self.origin_z =
			ReadSaveFloat("ORIGIN_Z",0);


		self.angles_x =
			ReadSaveFloat("ANGLE_X",0);

		self.angles_y =
			ReadSaveFloat("ANGLE_Y",0);

		self.angles_z =
			ReadSaveFloat("ANGLE_Z",0);
	}

	// ========================================================
	// STATS
	// ========================================================

	self.health =
		ReadSaveFloat("HEALTH",100);

	if (self.health < 1)
		self.health = 1;

	self.max_health =
		ReadSaveFloat("MAX_HEALTH",100);

	self.mana =
		ReadSaveFloat("MANA",50);

	self.max_mana =
		ReadSaveFloat("MAX_MANA",50);

	self.level =
		ReadSaveFloat("LEVEL",1);

	self.skillpoints =
		ReadSaveFloat("SKILLPOINTS",0);

	self.renown =
		ReadSaveFloat("RENOWN",0);

	self.exp =
		ReadSaveFloat("EXP",0);

	self.exp_next =
		ReadSaveFloat("EXP_NEXT",100);

	self.exp_oldnext =
		ReadSaveFloat("EXP_OLDNEXT", self.exp_next);

	self.gold =
		ReadSaveFloat("GOLD",0);

	self.gold_bank =
		ReadSaveFloat("BANK_GOLD",0);

	// Combat
	self.attack_power_min =
		ReadSaveFloat("ATTACK_POWER_MIN",1);

	self.attack_power_max =
		ReadSaveFloat("ATTACK_POWER_MAX",1);

	self.attack_speed =
		ReadSaveFloat("ATTACK_SPEED",1);

	self.attack_type =
		ReadSaveFloat("ATTACK_TYPE",0);

	self.attack_stamina =
		ReadSaveFloat("ATTACK_STAMINA",0);

	self.attack_length =
		ReadSaveFloat("ATTACK_LENGTH",1);

	self.blockvalue =
		ReadSaveFloat("BLOCK_VALUE",0);

	// PVP
	self.pvp =
		ReadSaveFloat("PVP",0);

	self.pvpenable_count =
		ReadSaveFloat("PVP_ENABLE_COUNT",0);

	self.pvp_autoflagged =
		ReadSaveFloat("PVP_AUTOFLAGGED",0);

	// Magic
	self.spell_equipped =
		ReadSaveString("SPELL_EQUIPPED");

	self.spell_power_min =
		ReadSaveFloat("SPELL_POWER_MIN",0);

	self.spell_power_max =
		ReadSaveFloat("SPELL_POWER_MAX",0);


	self.projectile_power_min =
		ReadSaveFloat("PROJECTILE_POWER_MIN",0);

	self.projectile_power_max =
		ReadSaveFloat("PROJECTILE_POWER_MAX",0);

	// ========================================================
	// EQUIPMENT
	// ========================================================

	self.main_hand =
		ReadSaveString("MAIN_HAND");

	self.off_hand =
		ReadSaveString("OFF_HAND");

	self.armorname =
		ReadSaveString("ARMOR");

	self.armorvalue =
		ReadSaveFloat("ARMOR_VALUE",0);

	self.helmetname =
		ReadSaveString("HELMET");

	self.helmetvalue =
		ReadSaveFloat("HELMET_VALUE",0);

	// Older characters have no preference saved yet; keep helmets visible by default.
	self.helmet_visible = ReadSaveFloat("HELMET_VISIBLE", 1);

	// Greaves (2026-12-07): characters saved before the slot existed have no GREAVES line
	self.greavesname =
		ReadSaveString("GREAVES");
	if (self.greavesname == "")
		self.greavesname = "None";

	self.greavesvalue =
		ReadSaveFloat("GREAVES_VALUE",0);

	// Cape (2026-12-07): older saves have no CAPE line
	self.capename =
		ReadSaveString("CAPE");
	if (self.capename == "")
		self.capename = "None";

	self.capevalue =
		ReadSaveFloat("CAPE_VALUE",0);

	// Boots (2026-12-07): older saves have no BOOTS line
	self.bootsname =
		ReadSaveString("BOOTS");
	if (self.bootsname == "")
		self.bootsname = "None";

	self.bootsvalue =
		ReadSaveFloat("BOOTS_VALUE",0);

	// Shoulders (2026-12-07): older saves have no SHOULDERS line
	self.shouldersname =
		ReadSaveString("SHOULDERS");
	if (self.shouldersname == "")
		self.shouldersname = "None";

	self.shouldersvalue =
		ReadSaveFloat("SHOULDERS_VALUE",0);

	// Gloves (2026-12-07): older saves have no GLOVES line
	self.glovesname =
		ReadSaveString("GLOVES");
	if (self.glovesname == "")
		self.glovesname = "None";

	self.glovesvalue =
		ReadSaveFloat("GLOVES_VALUE",0);

	// Rings and necklace (2026-12-08): older saves have no RING1 / RING2 / NECKLACE lines
	self.ring1name =
		ReadSaveString("RING1");
	if (self.ring1name == "")
		self.ring1name = "None";

	self.ring1value =
		ReadSaveFloat("RING1_VALUE",0);

	self.ring2name =
		ReadSaveString("RING2");
	if (self.ring2name == "")
		self.ring2name = "None";

	self.ring2value =
		ReadSaveFloat("RING2_VALUE",0);

	self.necklacename =
		ReadSaveString("NECKLACE");
	if (self.necklacename == "")
		self.necklacename = "None";

	self.necklacevalue =
		ReadSaveFloat("NECKLACE_VALUE",0);

	// Tools
	self.hatchet_durability =
		ReadSaveFloat("HATCHET_DURABILITY",100);

	self.pick_durability =
		ReadSaveFloat("PICK_DURABILITY",100);

	// ========================================================
	// SKILLS
	// ========================================================

	self.skill_unarmed =
		ReadSaveFloat("UNARMED",0);

	self.skill_slash =
		ReadSaveFloat("SLASH",0);

	self.skill_pierce =
		ReadSaveFloat("PIERCE",0);

	self.skill_bash =
		ReadSaveFloat("BASH",0);

	self.skill_stealth =
		ReadSaveFloat("STEALTH",0);

	self.skill_backstab =
		ReadSaveFloat("BACKSTAB",0);

	self.skill_offensivemagic =
		ReadSaveFloat("OFFENSIVE_MAGIC",0);

	self.skill_defensivemagic =
		ReadSaveFloat("DEFENSIVE_MAGIC",0);

	self.skill_neutralmagic =
		ReadSaveFloat("NEUTRAL_MAGIC",0);

	self.skill_endurance =
		ReadSaveFloat("ENDURANCE",0);

	self.skill_spellresist =
		ReadSaveFloat("SPELL_RESIST",0);

	self.skill_archery =
		ReadSaveFloat("ARCHERY",0);

	self.skill_healthregen =
		ReadSaveFloat("HEALTH_REGEN",0);

	self.skill_manaregen =
		ReadSaveFloat("MANA_REGEN",0);

	self.skill_haggle =
		ReadSaveFloat("HAGGLE",0);

	self.skill_climb =
		ReadSaveFloat("CLIMB",0);

	self.skill_swim =
		ReadSaveFloat("SWIM",0);

	self.skill_acrobatic =
		ReadSaveFloat("ACROBATIC",0);

	self.skill_mining =
		ReadSaveFloat("MINING",0);

	self.skill_fishing =
		ReadSaveFloat("FISHING",0);

	self.skill_woodcutting =
		ReadSaveFloat("WOODCUTTING",0);

	self.skill_cooking =
		ReadSaveFloat("COOKING",0);

	// ========================================================
	// BUFFS
	// ========================================================

	// The food buff is saved as remaining seconds (see the save block): map transfers and
	// logins resume it instead of dropping it.
	self.food_buff_type = 0;
	self.food_damage_bonus = 0;
	self.food_buff_finished = 0;
	self.food_buff_paused = 0;
	self.food_buff_client_synced = FALSE;

	float food_saved_type = ReadSaveFloat("FOODTYPE", 0);
	float food_saved_remaining = Save_Clamp(ReadSaveFloat("FOODREMAIN", 0), 0, FOOD_DURATION);
	if (food_saved_type > 0 && Food_Bonus(food_saved_type) > 0 && food_saved_remaining > 0)
	{
		self.food_buff_type = food_saved_type;
		self.food_damage_bonus = Food_Bonus(food_saved_type);
		self.food_buff_finished = time + food_saved_remaining;
	}

	// ========================================================
	// INVENTORY
	// ========================================================

	self.inv_count = 0;
	for (i = 0; i < MAX_INVENTORY; i++)
	{
		self.inventory[i] = "";
		self.inventory_count[i] = 0;
	}
	self.inv_dirty = TRUE; // resend to CSQC with the loaded inventory

	float start;
	string item;
	float qty;

	start = FindSection("INVENTORY");

	if (start >= 0)
	{
		for (i = start + 1; i < save_line_count; i++)
		{
			if (save_lines[i] == "[SPELLS]")
				break;

			if (save_lines[i] == "")
				continue;

			float split;

			split = strstrofs(save_lines[i], "=", 0);

			if (split < 0)
				continue;

			item = substring(save_lines[i], 0, split);

			qty = stof(substring(save_lines[i], split + 1, 999));

			// A tampered save must not create negative stacks or items that don't exist.
			// "Debug ..." items used to be exempt (the sv_cheats inventory test handed
			// them out with no item file); the cheat no longer adds them (2026-12-08),
			// so they are dropped here like any other item with no file.
			if (qty <= 0)
				continue;
			// Save_LoadItemStats reads itm/<name>.txt directly instead of
			// ItemCache_Index: a bogus name must not occupy one of the shared
			// cache's 64 slots (audit L10). Same file/key rules as the cache.
			if (!Save_LoadItemStats(item))
				continue;

			AddToInventory(self, item, qty);
		}
	}

	// ========================================================
	// SPELLS
	// ========================================================

	self.spell_count = 0;
	self.spells_dirty = TRUE; // resend to CSQC with the loaded spells
	start = FindSection("SPELLS");

	if (start >= 0)
	{
		for (i = start + 1; i < save_line_count; i++)
		{
			if (save_lines[i] == "")
				continue;

			if (save_lines[i][0] == '[')
				break;

			if (self.spell_count >= MAX_SPELLS) // was >, which allowed one write past the end of the array
				break;

			// A tampered save must not teach spells that don't exist
			if (!Save_IsKnownSpell(save_lines[i]))
				continue;

			self.spell[self.spell_count] =
				save_lines[i];

			self.spell_count++;
		}
	}

	// ========================================================
	// HOTBAR
	// ========================================================

	Hotbar_ReadEntries(self);

	// ========================================================
	// FINALIZE
	// ========================================================

	setorigin(self,self.origin);
	self.fixangle = TRUE;
	self.displayname = self.loginname;
	self.stamina = 100;

	// Clamp everything the save gave us before the player spawns with it
	Save_ValidatePlayer();

	PlayerSpawn(1);

	// E7: apply the restored lantern / camera state on a plain login, like the transfer
	// path does (PutClientInServer stuffcmds toggle_camera for parm26; the transfer resume
	// sets EF_BRIGHTLIGHT for parm25). Skipped on a transfer: PutClientInServer already
	// sent toggle_camera for parm26 before the resume, and sending it again here would
	// toggle the camera straight back to first person.
	if (!resume_is_transfer)
	{
		if (self.lantern)
			self.effects |= EF_BRIGHTLIGHT;
		if (self.camera_toggle)
			stuffcmd(self, "toggle_camera\n");
	}

	sprint(self, PRINT_HIGH, strcat(self.loginname, " character resumed\n"));
	Quest_LoadPlayer(self);
	Quest_SendLog(self);

	// Marriage (2026-12-08): remember today's login, so a spouse can divorce unilaterally after
	// MARRIAGE_DIVORCE_DAYS away. Password logins save right below (token); token logins save here.
	float today = Marriage_TodayDays();
	if (self.lastlogin_days != today)
	{
		self.lastlogin_days = today;
		if (resume_by_token)
			CSEv_Player_SaveChar(self, 1);
	}
	// A backup-restored character must be written back to the live file even when the login
	// above didn't save (token login, same day): otherwise a live file the rename above
	// couldn't repair stays missing/corrupt and every login needs the fallback. Password
	// logins save below regardless.
	else if (resume_by_token && restored_from_backup)
		CSEv_Player_SaveChar(self, 1);

	// A password login gets a new login token, which also invalidates any old one
	if (!resume_by_token)
	{
		IssueLoginToken(self);
		CSEv_Player_SaveChar(self, 1); // store the new token hash right away (and the login day)
	}

	// Friends list and guild; friends / guild members are told "has come online" on a login (sv_social.qc)
	Social_PlayerLoaded(self, !resume_is_transfer);

	resume_ok = TRUE;
};

// "Use Last Login": same as a normal login, but checks the saved login token instead of a password
void(string LOGIN_NAME, string LOGIN_TOKEN) CSEv_ResumeCharacterToken_ss =
{
	resume_by_token = TRUE;
	CSEv_ResumeCharacter_ss(LOGIN_NAME, LOGIN_TOKEN);
	resume_by_token = FALSE;
};

// ============================================================
// SAVE INVENTORY ONLY
// ============================================================

void(entity targ) SaveInventory =
{
	string filename;
	float f;
	float i;
	float inventory_section;
	float next_section;

	// The pending flag is cleared only after the write succeeds (see the commit below):
	// clearing it here would lose the change forever if any step below fails, with no
	// retry (audit L23). While it stays set, Player_FlushPendingSaves retries the save.

	filename = strcat("chr/", targ.loginname, ".chr");

	if (!LoadCharacterFile(filename))
		return;

	inventory_section = FindSection("INVENTORY");

	if (inventory_section < 0)
		return;

	// Find next section after inventory
	next_section = save_line_count;

	for (i = inventory_section + 1; i < save_line_count; i++)
	{
		if (substring(save_lines[i],0,1) == "[")
		{
			next_section = i;
			break;
		}
	}

	// Write to a temp file; SaveFile_CommitChr swaps it in atomically (see the helpers above)
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return;

	// ========================================================
	// Write everything before inventory
	// ========================================================

	for (i = 0; i < inventory_section; i++)
	{
		// The checksum is recomputed on commit: don't copy the stale one
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		fputs(f, save_lines[i], "\n");
	}

	// ========================================================
	// Write inventory
	// ========================================================

	fputs(f, "[INVENTORY]\n");

	for (i = 0; i < targ.inv_count; i++)
	{
		if (targ.inventory[i] != "")
		{
			fputs(f, strcat(targ.inventory[i], "=", ftos(targ.inventory_count[i])), "\n");
		}
	}

	// ========================================================
	// Restore everything after inventory
	// ========================================================

	for (i = next_section; i < save_line_count; i++)
	{
		// The checksum is recomputed on commit: don't copy the stale one
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		fputs(f, save_lines[i], "\n");
	}

	fclose(f);

	// Checksum the temp file and swap it in atomically. On failure the live file is untouched:
	// keep the pending flag set so Player_FlushPendingSaves retries the save, like
	// CSEv_Player_SaveChar returns before clearing flags when the commit fails.
	if (!SaveFile_CommitChr(filename))
	{
		sprint(targ, PRINT_HIGH, "^1Failed to save inventory\n");
		return;
	}
	targ.inv_save_pending = FALSE; // the inventory was just written
};

// ============================================================
// SAVE HOTBAR ONLY
// ============================================================
// Rewrites just the [HOTBAR] section, like SaveInventory. A save without one (made before the hotbar
// existed) gets it added in front of [SECURITY].

void(entity targ) SaveHotbar =
{
	string filename;
	float f;
	float i;
	float hotbar_section;
	float next_section;

	// The pending flag is cleared only after the write succeeds (see the commit below):
	// clearing it here would lose the change forever if any step below fails, with no
	// retry (audit L23). While it stays set, Player_FlushPendingSaves retries the save.

	filename = strcat("chr/", targ.loginname, ".chr");

	if (!LoadCharacterFile(filename))
		return;

	hotbar_section = FindSection("HOTBAR");

	if (hotbar_section >= 0)
	{
		// Find next section after the hotbar
		next_section = save_line_count;

		for (i = hotbar_section + 1; i < save_line_count; i++)
		{
			if (substring(save_lines[i],0,1) == "[")
			{
				next_section = i;
				break;
			}
		}
	}
	else
	{
		hotbar_section = FindSection("SECURITY");
		if (hotbar_section < 0)
			hotbar_section = save_line_count;
		next_section = hotbar_section; // insert, nothing to replace
	}

	// Write to a temp file; SaveFile_CommitChr swaps it in atomically (see the helpers above)
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return;

	// Everything before the hotbar
	for (i = 0; i < hotbar_section; i++)
	{
		// The checksum is recomputed on commit: don't copy the stale one
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		fputs(f, save_lines[i], "\n");
	}

	// The hotbar
	fputs(f, "[HOTBAR]\n");
	Hotbar_WriteEntries(f, targ);
	if (next_section < save_line_count)
		fputs(f, "\n"); // blank line before the next section, like SaveSection writes

	// Everything after the hotbar
	for (i = next_section; i < save_line_count; i++)
	{
		// The checksum is recomputed on commit: don't copy the stale one
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		fputs(f, save_lines[i], "\n");
	}

	fclose(f);

	// Checksum the temp file and swap it in atomically. On failure the live file is untouched:
	// keep the pending flag set so Player_FlushPendingSaves retries the save, like
	// CSEv_Player_SaveChar returns before clearing flags when the commit fails.
	if (!SaveFile_CommitChr(filename))
	{
		sprint(targ, PRINT_HIGH, "^1Failed to save hotbar\n");
		return;
	}
	targ.hotbar_save_pending = FALSE; // the hotbar was just written
};

// Write the saves that were deferred by Save_MarkInventory / Save_MarkQuests / Save_MarkHotbar (sv_customdefs.qc).
// Called from PlayerPostThink once save_pending_time has passed.
void(entity p) Player_FlushPendingSaves =
{
	if (p.inv_save_pending)
		SaveInventory(p);
	if (p.hotbar_save_pending)
		SaveHotbar(p);
	if (p.quest_save_pending)
		Quest_SavePlayer(p);
	// A save that failed keeps its pending flag set: retry it instead of dropping the
	// change (audit L23). Only clear the timer when nothing is left, like
	// CSEv_Player_SaveChar does.
	if (p.inv_save_pending || p.hotbar_save_pending || p.quest_save_pending)
		p.save_pending_time = time + SAVE_DEFER_TIME;
	else
		p.save_pending_time = 0;
};
