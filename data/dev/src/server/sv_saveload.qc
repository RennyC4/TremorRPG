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
float() Account_Save; // account file write, defined in the account section below
void(entity p, float selected_slot) Account_SendCharList; // character list packet, defined below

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
// Only a hash of the token is kept server-side, so a leaked save or client file never reveals
// the password. Since the 2026-12-15 character select update the token belongs to the ACCOUNT
// (chr/<account>.acc TOKEN=), not the character: "Use Last Login" authenticates the account
// and lands on the character select screen, and map-transfer sparms carry account + character
// + token. The acc_* globals are defined in the account section below; the token issuer here
// assumes the account is already loaded into them.

float resume_is_transfer; // TRUE while Character_LoadAndSpawn runs for a map transfer, not a login
float resume_ok; // set by Character_LoadAndSpawn when the character was loaded
float resume_restored; // TRUE when Character_LoadFileVerified had to fall back to the .bak

// Account record globals (2026-12-15 character select): one account is loaded at a time into
// these, copied out of the shared save parser before anything else loads a file. The account
// file chr/<account>.acc is the only account -> characters mapping; character .chr files are
// unchanged apart from an ACCOUNT= stamp in [SECURITY]. See the account section below.
#define ACCOUNT_MAX_CHARS 3 // characters per account (Jeremy: maybe 6 later; the file format already holds 6)
#define ACCOUNT_SLOTS 6 // CHAR1..CHAR6 slots read/written, so raising the limit later needs no format change
#define ACCOUNT_IDLE_TIMEOUT 600 // seconds idle on the character select screen before the client is dropped

string acc_name;
string acc_password_hash;
string acc_token_hash;
string acc_char[ACCOUNT_SLOTS];
string acc_lastchar;
float acc_created_day;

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
	string seed = strcat(sprintf("%f:%f:%f:%f:", random(), random(), random(), random()), sprintf("%f:%f:", time, random()), p.guid, ":", p.account_name);
	return digest_hex("SHA2-256", seed);
};

// Give the client a fresh account login token, invalidating the previous one. The account must
// already be loaded in the acc_* globals; the new token hash is saved back to the .acc here.
// The client stores account name + token (lastlogin file) instead of the password.
void(entity p) IssueAccountToken =
{
	string token = NewLoginToken(p);
	acc_token_hash = digest_hex("SHA2-256", token);
	if (!Account_Save())
		print(strcat("^1Account: couldn't save the login token for ", acc_name, "\n"));

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_LOGINTOKEN);
	WriteString(MSG_MULTICAST, acc_name);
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

// A successful login clears the reconnect throttle for this player. Without this, the
// auto-reconnect retry loop (3s/5s/10s/20s/30s) could burn the 3 free attempts on
// transient failures, and then every later retry re-locked the entry before it could
// ever get through -- even after the stale session had timed out and login was possible.
void(entity p, string account) Login_ReconnectClear =
{
	string identity;
	float i;

	identity = p.guid;
	if (identity == "")
		identity = account;

	for (i = 0; i < 64; i++)
	{
		if (login_reconnect_identity[i] == "")
			continue;
		if (login_reconnect_identity[i] == identity ||
			(p.guid != "" && login_reconnect_identity[i] == p.guid) ||
			(account != "" && Social_SameName(login_reconnect_identity[i], account)))
		{
			login_reconnect_attempts[i] = 0;
			login_reconnect_last[i] = 0;
			login_reconnect_locked_until[i] = 0;
		}
	}
};

// ============================================================
// FILE WRITE HELPERS
// ============================================================

// Character names are used to build file paths (chr/<name>.chr), refuse anything that could escape the folder
float(string name) CharName_IsSafe =
{
	// Audit fix: names are file paths AND save-file values (key=value lines),
	// and admin/social lookups trim + case-fold. A leading/trailing space,
	// tab, newline, "=" or any control char lets " Alice" impersonate Alice
	// or truncates in the .acc (CHAR1=Victim\nA reads back as Victim).
	float len = strlen(name);
	float i;
	if (len < 1)
		return FALSE;
	if (substring(name, 0, 1) == " " || substring(name, len - 1, 1) == " ")
		return FALSE;
	for (i = 0; i < len; i++)
	{
		string ch = substring(name, i, 1);
		if (ch == "/" || ch == "\\" || ch == ":" || ch == "\"" || ch == "=")
			return FALSE;
		// control chars (tab, newline, CR, etc.) and DEL: str2chr gives the byte
		if (str2chr(name, i) < 32 || str2chr(name, i) == 127)
			return FALSE;
	}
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
// ACCOUNTS + CHARACTER SELECT (2026-12-15)
// ============================================================
// WoW-style multi-character login. Before this there was no account at all: the character
// name was the login, chr/<name>.chr held the password/token hashes, and auth + load +
// spawn were one fused handler. Now:
//
//   account login (password or token) -> character list -> EnterWorld(slot) -> spawn
//   CreateCharacter(name, gender) inside the authed session, back to the list
//   DeleteCharacter(slot, typed name), LogoutToSelect from in-world (sv_player.qc)
//
// The account record is chr/<account>.acc, same KEY=VALUE + CHECKSUM + atomic-write
// machinery as a .chr:
//   [ACCOUNT] ACCOUNTNAME, PASSWORD (EncodePassword hash, salted with the account name),
//   TOKEN (hash), CHAR1..CHAR6 (character names, "" = free slot), LASTCHAR, CREATED_DAY.
// Character files are untouched apart from ACCOUNT= in [SECURITY] and the LASTPLAYED_*
// stamp; every name-keyed system (guild, friends, marriage, admins, whispers) keeps keying
// on the globally unique character name, so characters stay independent silos.
//
// Migration is lazy and lossless: logging in with an existing character name + password
// when no .acc exists creates the account (named after the character, character = slot 1,
// password/token hashes copied — the salt is username-based, so the copied hash verifies
// unchanged). No file is renamed. One namespace: a name may not be both an account and
// another account's character, enforced by file-existence checks at account/character
// creation (including .bak files, so a recoverable save can never be clobbered).
//
// Ownership is enforced server-side at every step from the .acc record re-read fresh:
// the client only ever sends a slot index, never a character it claims to own.

float(string charname) Character_LoadAndSpawn; // shared load+spawn core, defined below

// Login/select feedback the client can actually show on the panel (CSQC_AUTHRESULT).
// Login errors used to be sprint-only, which is invisible on the login screen.
void(entity p, float code, string msg) Account_AuthResult =
{
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_AUTHRESULT);
	WriteByte(MSG_MULTICAST, code);
	WriteString(MSG_MULTICAST, msg);
	multicast(p.origin, MULTICAST_ONE_R);

	if (code == 1)
		sprint(p, PRINT_HIGH, strcat("^1", msg, "\n"));
	else
		sprint(p, PRINT_HIGH, strcat(msg, "\n"));
};

// TRUE when chr/<name><ext> exists (namespace checks; ext includes the dot)
float(string name, string ext) Account_FileExists =
{
	float f = fopen(strcat("chr/", name, ext), FILE_READ);
	if (f < 0)
		return FALSE;
	fclose(f);
	return TRUE;
};

// Load chr/<name>.acc into the acc_* globals. Returns 1 = loaded, 0 = no such account,
// -1 = file exists but is damaged (neither live nor .bak verifies). Values are copied out
// of the shared parser globals before returning, so callers may load character files next.
float(string name) Account_Load =
{
	float i;
	string filename = strcat("chr/", name, ".acc");
	float loaded = FALSE;

	if (LoadCharacterFile(filename))
	{
		if (FindSection("ACCOUNT") >= 0)
		{
			if (Social_SameName(ReadSaveString("ACCOUNTNAME"), name))
			{
				if (SaveFile_VerifyChecksum())
					loaded = TRUE;
			}
		}
	}
	if (!loaded)
	{
		// Live file missing or damaged: the atomic save keeps the previous good copy as
		// .bak, exactly like a character save. A crash in the rename window leaves only it.
		if (LoadCharacterFile(strcat(filename, ".bak")))
		{
			if (FindSection("ACCOUNT") >= 0)
			{
				if (Social_SameName(ReadSaveString("ACCOUNTNAME"), name))
				{
					if (SaveFile_VerifyChecksum())
						loaded = TRUE;
				}
			}
		}
	}
	if (!loaded)
	{
		if (Account_FileExists(name, ".acc"))
			return -1;
		if (Account_FileExists(name, ".acc.bak"))
			return -1;
		return 0;
	}

	acc_name = ReadSaveString("ACCOUNTNAME");
	acc_password_hash = ReadSaveString("PASSWORD");
	acc_token_hash = ReadSaveString("TOKEN");
	for (i = 0; i < ACCOUNT_SLOTS; i++)
	{
		acc_char[i] = ReadSaveString(strcat("CHAR", ftos(i + 1)));
		// A tampered .acc must not smuggle a path into the file operations that trust
		// slot names (summary load, EnterWorld, delete): unsafe names read as empty.
		if (acc_char[i] != "")
		{
			if (strlen(acc_char[i]) > CHARNAME_MAX || !CharName_IsSafe(acc_char[i]))
				acc_char[i] = "";
		}
	}
	acc_lastchar = ReadSaveString("LASTCHAR");
	acc_created_day = ReadSaveFloat("CREATED_DAY", 0);
	return 1;
};

// Write the acc_* globals back to chr/<acc_name>.acc (temp file + checksum + atomic swap,
// keeping the previous copy as .bak, like every other save here).
float() Account_Save =
{
	string filename = strcat("chr/", acc_name, ".acc");
	float f;
	float i;

	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return FALSE;

	SaveSection(f, "ACCOUNT");
	SaveString(f, "ACCOUNTNAME", acc_name);
	if (acc_password_hash != "")
		SaveString(f, "PASSWORD", acc_password_hash);
	if (acc_token_hash != "")
		SaveString(f, "TOKEN", acc_token_hash);
	for (i = 0; i < ACCOUNT_SLOTS; i++)
	{
		// CHAR1..CHAR3 always (the documented format); CHAR4..CHAR6 only once used, so
		// raising ACCOUNT_MAX_CHARS later needs no format change.
		if (i < ACCOUNT_MAX_CHARS || acc_char[i] != "")
			SaveString(f, strcat("CHAR", ftos(i + 1)), acc_char[i]);
	}
	SaveString(f, "LASTCHAR", acc_lastchar);
	SaveFloat(f, "CREATED_DAY", acc_created_day);

	fclose(f);
	return SaveFile_CommitFile(filename);
};

// Characters on the loaded account
float() Account_CountChars =
{
	float i;
	float n = 0;
	for (i = 0; i < ACCOUNT_SLOTS; i++)
	{
		if (acc_char[i] != "")
			n++;
	}
	return n;
};

// First free slot within the character limit, -1 when the account is full
float() Account_FirstFreeSlot =
{
	float i;
	for (i = 0; i < ACCOUNT_MAX_CHARS; i++)
	{
		if (acc_char[i] == "")
			return i;
	}
	return -1;
};

// Slot of a character on the loaded account (any case), -1 if it isn't on this account
float(string pname) Account_SlotOf =
{
	float i;
	if (pname == "")
		return -1;
	for (i = 0; i < ACCOUNT_SLOTS; i++)
	{
		if (acc_char[i] != "")
		{
			if (Social_SameName(acc_char[i], pname))
				return i;
		}
	}
	return -1;
};

// One login per account (Jeremy, 2026-12-15): TRUE when another client on this node is
// already authenticated as this account, at select or in world. Cross-node duplicates
// share chr/ files but not memory, so this check is per-node; the tr_login cluster
// event below (cook pass B, 2027-01-01) closes the cross-node hole after the fact:
// a fresh authentication broadcasts the account, and any node still holding an older
// session for it drops that session (newest login wins, so a legit reconnect after a
// crash is never locked out by its own lingering ghost). What remains: the new login
// can enter the world in the moments before the old session's drop-save lands, so a
// synchronous cross-node lock (engine/cluster or a shared-file heartbeat) is still the
// only airtight fix; this shrinks the dupe window from "until one of them logs out"
// to that drop latency. The GUID multi-instance check below covers the same-computer
// case cluster-wide in practice.
float(entity p, string account) Account_AlreadyOnline =
{
	entity e;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e != p)
		{
			if (e.loggedin)
			{
				if (Social_SameName(e.account_name, account))
					return TRUE;
			}
		}
	}
	for (e = world; (e = find(e, classname, "notloggedin")); )
	{
		if (e != p)
		{
			if (e.account_authed)
			{
				if (Social_SameName(e.account_name, account))
					return TRUE;
			}
		}
	}
	return FALSE;
};

// A fresh authentication on another node (Account_AuthSuccess sends tr_login,
// info = account name). If this node still holds a session for that account it is
// the older duplicate: drop it loudly. Map transfers never send tr_login (the
// resume path authenticates directly), so a transferring player is never dropped
// by their own move. TRUE = it was a tr_login event.
float(string from, string cmd, string info) Account_ClusterEvent =
{
	entity e;
	entity dup = world;

	if (cmd != "tr_login")
		return FALSE;
	if (from == Social_NodeToken())
		return TRUE; // our own broadcast coming back: the new session is here

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.loggedin)
		{
			if (Social_SameName(e.account_name, info))
				dup = e;
		}
	}
	if (!dup)
	{
		for (e = world; (e = find(e, classname, "notloggedin")); )
		{
			if (e.account_authed)
			{
				if (Social_SameName(e.account_name, info))
					dup = e;
			}
		}
	}
	if (!dup)
		return TRUE;

	print(strcat("^1Account: duplicate login for ", info, " on another node, dropping the older session (", dup.loginname, ") here\n"));
	Social_Notify(dup, "^1This account just logged in somewhere else. This session is closed.");
	dup.combatlog_exempt = TRUE; // dropped for a duplicate login, not combat-logging
	stuffcmd(dup, "set tremor_no_autoreconnect 1\n"); // or the ghost would fight the new session
	dropclient(dup);
	return TRUE;
};

// The GUID multi-instance check from the old fused login handler, unchanged: with
// tremor_sv_multilogin 0 a second instance from the same computer is dropped. TRUE = dropped.
float(entity p) Account_GuidMultiInstance =
{
	entity targ;

	p.guid = infokey(p, INFOKEY_P_GUID);
	if (cvar("tremor_sv_multilogin") != 0)
		return FALSE;
	if (p.guid == "")
		return FALSE; // never treat two clients with a missing GUID as the same computer

	for (targ = world; (targ = find(targ, classname, "player")); )
	{
		if (targ != p)
		{
			if (targ.loggedin)
			{
				if (targ.guid == p.guid)
				{
					sprint(p, PRINT_HIGH, "You cannot run multiple instances of Tremor RPG on the same server\n");
					dropclient(p);
					return TRUE;
				}
			}
		}
	}
	return FALSE;
};

// Load a character file the way login does: live file when complete + checksum-valid,
// else the .bak (promoted back to live when possible). Leaves the trusted copy in the
// parser globals for the caller's ReadSave* calls and sets resume_restored. Returns
// 1 = loaded, 0 = no such character, -1 = damaged beyond the backup. Shared by the
// lazy-claim path and the load+spawn core so both verify identically.
float(string charname) Character_LoadFileVerified =
{
	string filename = strcat("chr/", charname, ".chr");

	resume_restored = FALSE;

	// The live file can be missing even though the character exists: the atomic save
	// moves it aside first (SaveFile_AtomicReplace), so a crash in the rename window —
	// or an external delete — leaves only the .bak. Try the backup before giving up.
	if (!LoadCharacterFile(filename))
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
			return 0;
		resume_restored = TRUE;
		print("Character save was missing, restored from backup\n");
	}

	// A truncated or tampered save must never load as a half-empty character. Try the
	// backup (the previous good copy, kept by the atomic save); refuse if that fails
	// too. This runs before any password check, so a truncated file can never fall into
	// the legacy claim branch and let anyone set a new password for the character.
	if (!SaveFile_IsComplete(charname))
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
			return -1;
		if (!SaveFile_IsComplete(charname))
			return -1;
		resume_restored = TRUE;
		print("Character save was damaged, restored from backup\n");
	}
	if (!SaveFile_VerifyChecksum())
	{
		if (!LoadCharacterFile(strcat(filename, ".bak")))
			return -1;
		if (!SaveFile_VerifyChecksum())
			return -1;
		resume_restored = TRUE;
		print("Character save was damaged, restored from backup\n");
	}

	// Put a restored backup back as the live file now, while its contents are validated
	// and in memory: a login that then fails (wrong password, GUID lock) or a save that
	// fails must never leave the character with no live file at all.
	if (resume_restored)
	{
		if (frename(strcat(filename, ".bak"), filename) != 0)
		{
			// The live file exists but is corrupt, so the rename was refused (frename
			// won't overwrite). Remove the corrupt live file and retry: the backup in
			// memory is already verified complete and checksum-valid.
			fremove(filename);
			if (frename(strcat(filename, ".bak"), filename) != 0)
				print("Character save was restored from backup, but the live file could not be rewritten yet\n");
		}
	}
	return 1;
};

// Stamp ACCOUNT=<account> into a character file that isn't loaded into an entity (the
// lazy-claim path). Rewrites the live file through the parser globals + atomic commit,
// like SaveInventory rewrites a section. Best-effort: the first EnterWorld save stamps
// it again from the entity, and the .acc existing already blocks any re-claim.
void(string charname, string account) Account_StampChr =
{
	string filename = strcat("chr/", charname, ".chr");
	float f;
	float i;
	float stamped = FALSE;

	if (!LoadCharacterFile(filename))
		return;
	if (!SaveFile_IsComplete(charname))
		return;
	if (!SaveFile_VerifyChecksum())
		return;
	if (ReadSaveString("ACCOUNT") == account)
		return;

	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return;

	for (i = 0; i < save_line_count; i++)
	{
		// The checksum is recomputed on commit; any old ACCOUNT= is replaced below
		if (substring(save_lines[i], 0, 9) == "CHECKSUM=")
			continue;
		if (substring(save_lines[i], 0, 8) == "ACCOUNT=")
			continue;
		fputs(f, save_lines[i], "\n");
		if (save_lines[i] == "[SECURITY]")
		{
			SaveString(f, "ACCOUNT", account);
			stamped = TRUE;
		}
	}
	if (!stamped)
	{
		SaveSection(f, "SECURITY");
		SaveString(f, "ACCOUNT", account);
	}
	fclose(f);

	if (!SaveFile_CommitChr(filename))
		print(strcat("^1Account: couldn't stamp ACCOUNT= into ", filename, "\n"));
};

// Character summary for one select-screen row, copied out of the parser globals.
float sum_level;
float sum_gender; // 0 = Male, 1 = Female
float sum_renown;
string sum_zone;
float sum_lastplayed; // elapsed seconds, -1 = unknown
float sum_helmet_visible;
float sum_skin; // appearance palette indexes of the character, for the select-screen preview
float sum_hair;
float sum_eyes;
float sum_style;
string sum_gear[9]; // main, off, armor, helmet, greaves, cape, boots, shoulders, gloves

// Read one character's select-screen summary from its .chr (live, else .bak, verified
// like Marriage_LoadSpouseFile). A damaged character still gets a row (name from the
// account record, level 0) instead of failing the whole login.
void(string charname) Account_LoadCharSummary =
{
	float i;
	float day;
	float sec;
	float days;

	sum_level = 0;
	sum_gender = 0;
	sum_renown = 0;
	sum_zone = "";
	sum_lastplayed = -1;
	sum_helmet_visible = 1;
	sum_skin = 0;
	sum_hair = 0;
	sum_eyes = 0;
	for (i = 0; i < 9; i++)
		sum_gear[i] = "";

	if (Character_LoadFileVerified(charname) != 1)
		return;

	sum_level = ReadSaveFloat("LEVEL", 0);
	if (sum_level < 0)
		sum_level = 0;
	if (sum_level > 100)
		sum_level = 100; // SAVE_MAX_LEVEL (defined below); display clamp only
	if (ReadSaveString("GENDER") == "Female")
		sum_gender = 1;
	sum_renown = ReadSaveFloat("RENOWN", 0);
	if (sum_renown < 0)
		sum_renown = 0;
	if (sum_renown > 255)
		sum_renown = 255; // sent as a byte
	sum_zone = ReadSaveString("ZONE");
	sum_helmet_visible = ReadSaveFloat("HELMET_VISIBLE", 1);
	sum_skin = ReadSaveFloat("SKIN_TONE", 0);
	sum_hair = ReadSaveFloat("HAIR_COLOR", 0);
	sum_eyes = ReadSaveFloat("EYE_COLOR", 0);
	sum_style = ReadSaveFloat("HAIR_STYLE", HAIRSTYLE_CLASSIC); // characters from before the styles keep their hair
	if (!Appearance_StyleValid(sum_style))
		sum_style = HAIRSTYLE_CLASSIC;
	if (!Appearance_Valid(sum_skin, 0, 0))
		sum_skin = 0;
	if (!Appearance_Valid(0, sum_hair, 0))
		sum_hair = 0;
	if (!Appearance_Valid(0, 0, sum_eyes))
		sum_eyes = 0;
	sum_eyes += Vamp_LookSum(ReadSaveFloat("VAMP_STATE", 0)); // the select screen shows the Nightborn as they are (sv_vampire.qc)
	if (sum_helmet_visible != 0)
		sum_helmet_visible = 1;
	sum_gear[0] = ReadSaveString("MAIN_HAND");
	sum_gear[1] = ReadSaveString("OFF_HAND");
	sum_gear[2] = ReadSaveString("ARMOR");
	sum_gear[3] = ReadSaveString("HELMET");
	sum_gear[4] = ReadSaveString("GREAVES");
	sum_gear[5] = ReadSaveString("CAPE");
	sum_gear[6] = ReadSaveString("BOOTS");
	sum_gear[7] = ReadSaveString("SHOULDERS");
	sum_gear[8] = ReadSaveString("GLOVES");

	// Last played: the LASTPLAYED_* wall-clock stamp when present, else the older
	// LASTLOGIN_DAYS at day precision, else unknown.
	day = ReadSaveFloat("LASTPLAYED_DAY", 0);
	sec = ReadSaveFloat("LASTPLAYED_SEC", 0);
	if (day > 0)
	{
		Quest_UpdateNow();
		sum_lastplayed = (quest_now_day - day) * 86400 + (quest_now_sec - sec);
		if (sum_lastplayed < 0)
			sum_lastplayed = 0; // server clock moved backwards
	}
	else
	{
		days = ReadSaveFloat("LASTLOGIN_DAYS", 0);
		if (days > 0)
		{
			sum_lastplayed = (Marriage_TodayDays() - days) * 86400;
			if (sum_lastplayed < 0)
				sum_lastplayed = 0;
		}
	}
};

// Send the character list to an authenticated client: CSQC_CHARLIST header, then one
// CSQC_CHARENTRY per character. Re-reads the .acc fresh so the list always matches the
// server record. selected_slot -1 = default (LASTCHAR, else first character, else 255).
void(entity p, float selected_slot) Account_SendCharList =
{
	float i;
	float count;

	if (Account_Load(p.account_name) != 1)
	{
		// Account record vanished or broke under an authed session: back to the login
		// panel rather than a select screen with nothing behind it.
		p.account_authed = FALSE;
		p.account_name = "";
		p.menu = MENU_LOGIN;
		Account_AuthResult(p, 1, "Account save is corrupted, please contact an admin");
		return;
	}

	if (selected_slot < 0)
	{
		selected_slot = Account_SlotOf(acc_lastchar);
		if (selected_slot < 0)
		{
			for (i = 0; i < ACCOUNT_SLOTS; i++)
			{
				if (acc_char[i] != "")
				{
					selected_slot = i;
					break;
				}
			}
		}
		if (selected_slot < 0)
			selected_slot = 255;
	}

	count = Account_CountChars();

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_CHARLIST);
	WriteByte(MSG_MULTICAST, count);
	WriteByte(MSG_MULTICAST, ACCOUNT_MAX_CHARS);
	WriteByte(MSG_MULTICAST, selected_slot);
	multicast(p.origin, MULTICAST_ONE_R);

	for (i = 0; i < ACCOUNT_SLOTS; i++)
	{
		if (acc_char[i] == "")
			continue;

		// Summary load clobbers the parser globals, never the acc_* strings.
		Account_LoadCharSummary(acc_char[i]);

		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_CHARENTRY);
		WriteByte(MSG_MULTICAST, i);
		WriteString(MSG_MULTICAST, acc_char[i]);
		WriteShort(MSG_MULTICAST, sum_level);
		WriteByte(MSG_MULTICAST, sum_gender);
		WriteByte(MSG_MULTICAST, sum_renown);
		WriteString(MSG_MULTICAST, sum_zone);
		WriteFloat(MSG_MULTICAST, sum_lastplayed);
		WriteByte(MSG_MULTICAST, sum_helmet_visible);
		WriteString(MSG_MULTICAST, sum_gear[0]);
		WriteString(MSG_MULTICAST, sum_gear[1]);
		WriteString(MSG_MULTICAST, sum_gear[2]);
		WriteString(MSG_MULTICAST, sum_gear[3]);
		WriteString(MSG_MULTICAST, sum_gear[4]);
		WriteString(MSG_MULTICAST, sum_gear[5]);
		WriteString(MSG_MULTICAST, sum_gear[6]);
		WriteString(MSG_MULTICAST, sum_gear[7]);
		WriteString(MSG_MULTICAST, sum_gear[8]);
		WriteByte(MSG_MULTICAST, sum_skin);
		WriteByte(MSG_MULTICAST, sum_hair);
		WriteByte(MSG_MULTICAST, sum_eyes);
		WriteByte(MSG_MULTICAST, sum_style);
		multicast(p.origin, MULTICAST_ONE_R);
	}
};

// Shared front-door checks for AccountLogin / AccountLoginToken / CreateAccount, in the
// same order the fused login handler used: name safety, failed-login throttle, reconnect
// throttle, ban — all before any file access or password hashing. TRUE = may proceed.
// The ban check is by account name now (bans are account-wide); a legacy banned.txt entry
// naming a character still blocks that character at EnterWorld.
float(entity p, string account, float token_login) Account_FrontDoorOk =
{
	if (cvar("developer") > 0)
	{
		Account_AuthResult(p, 1, "The server is in map editor mode (developer 1), nobody can log in");
		return FALSE;
	}
	if (p.classname == "player" || p.loggedin)
		return FALSE;
	if (strlen(account) < 1 || strlen(account) > CHARNAME_MAX || !CharName_IsSafe(account))
	{
		Account_AuthResult(p, 1, "Invalid account name");
		return FALSE;
	}
	if (!Login_ThrottleOk(p))
	{
		Account_AuthResult(p, 1, "Too many failed login attempts, please wait a minute and try again");
		return FALSE;
	}
	// Saved-login token resumes are how auto-reconnect gets back in after a dropped
	// connection or server restart. Do not let the reconnect throttle lock them out
	// while the server is still timing out the old session; the token still has to
	// verify, and bad tokens still count against the failed-login throttle below.
	if (!token_login)
	{
		if (!Login_ReconnectOk(p, account))
		{
			Account_AuthResult(p, 1, "You are reconnecting too quickly. Please wait before logging in again.");
			return FALSE;
		}
	}
	if (Admin_IsBanned(account))
	{
		Account_AuthResult(p, 1, "You are banned from this server");
		return FALSE;
	}
	return TRUE;
};

// Credentials verified: enter the authenticated select-screen state. The account must be
// loaded in the acc_* globals. issue_token rotates the account token (password logins and
// account creation, like the old password login did) and sends it to the client.
void(entity p, float issue_token) Account_AuthSuccess =
{
	p.account_name = acc_name;
	p.account_authed = TRUE;
	p.auth_time = time;
	// Cross-node duplicate guard: any older session for this account on another
	// node drops itself (Account_ClusterEvent). Sent on fresh authentication
	// only, never on a map transfer.
	clusterevent("", Social_NodeToken(), "tr_login", acc_name);
	p.menu = MENU_CHARSELECT;
	Login_ClearAttempts(p);
	Login_ReconnectClear(p, acc_name);
	if (issue_token)
		IssueAccountToken(p);
	Account_SendCharList(p, -1);
};

// Post-password checks shared by every front-door path, run only after the credential
// verified so neither is an account-existence oracle. TRUE = may authenticate.
float(entity p, string account) Account_PostAuthOk =
{
	if (Account_AlreadyOnline(p, account))
	{
		Account_AuthResult(p, 1, "Account already logged in");
		return FALSE;
	}
	if (Account_GuidMultiInstance(p))
		return FALSE;
	return TRUE;
};

// Account login with password. No .acc but an unclaimed character of the same name whose
// password verifies = lazy migration: the account is created around the character.
void(string account, string password) CSEv_AccountLogin_ss =
{
	float loaded;
	float chr_loaded;
	string charname;
	string file_password;
	string file_token;
	float i;

	if (!Account_FrontDoorOk(self, account, FALSE))
		return;
	if (password == "")
	{
		Account_AuthResult(self, 1, "Password required");
		return;
	}

	loaded = Account_Load(account);
	if (loaded == 1)
	{
		if (EncodePassword(account, password) != acc_password_hash)
		{
			Account_AuthResult(self, 1, "Incorrect password");
			Login_FailedAttempt(self);
			return;
		}
		Login_ClearAttempts(self);
		if (!Account_PostAuthOk(self, acc_name))
			return;
		Account_AuthSuccess(self, TRUE);
		return;
	}
	if (loaded < 0)
	{
		Account_AuthResult(self, 1, "Account save is corrupted, please contact an admin");
		return;
	}

	// No account file: lazy claim of a pre-account character with this name, if any.
	chr_loaded = Character_LoadFileVerified(account);
	if (chr_loaded == 0)
	{
		Account_AuthResult(self, 1, "Account doesn't exist - use Create Account");
		return;
	}
	if (chr_loaded < 0)
	{
		Account_AuthResult(self, 1, "Character save is corrupted, please contact an admin");
		return;
	}
	if (ReadSaveString("ACCOUNT") != "")
	{
		// Already belongs to an account (under a different account name): the character
		// has no password of its own any more, so there is nothing to claim here.
		Account_AuthResult(self, 1, "That character belongs to an account - log in with your account name");
		return;
	}

	charname = ReadSaveString("LOGINNAME");
	file_password = ReadSaveString("PASSWORD");
	file_token = ReadSaveString("TOKEN");

	if (file_password != "")
	{
		if (EncodePassword(account, password) != file_password)
		{
			Account_AuthResult(self, 1, "Incorrect password");
			Login_FailedAttempt(self);
			return;
		}
	}
	else
	{
		// Legacy character with no password line: whoever logs in first sets it, the
		// same claim rule the fused handler had (completeness/checksum already verified
		// above, so a truncated file can never reach this branch).
		file_password = EncodePassword(account, password);
	}
	Login_ClearAttempts(self);
	if (!Account_PostAuthOk(self, account))
		return;

	// Create the account around the character: same name, character in slot 1, hashes
	// copied (the password salt is the username, so the copied hash verifies unchanged).
	acc_name = account;
	acc_password_hash = file_password;
	acc_token_hash = file_token;
	for (i = 0; i < ACCOUNT_SLOTS; i++)
		acc_char[i] = "";
	acc_char[0] = charname;
	acc_lastchar = charname;
	acc_created_day = Marriage_TodayDays();

	if (!Account_Save())
	{
		Account_AuthResult(self, 1, "Couldn't create your account, please contact an admin");
		return;
	}
	print(strcat("Account: migrated character ", charname, " into account ", account, "\n"));
	Account_StampChr(charname, account);
	Account_AuthSuccess(self, TRUE);
};

// "Use Last Login": account token instead of password, lands on the select screen with
// the last character preselected. No token rotation, like the old token login. A
// pre-update lastlogin token names a character, not an account, and simply fails here.
void(string account, string token) CSEv_AccountLoginToken_ss =
{
	float loaded;

	if (!Account_FrontDoorOk(self, account, TRUE))
		return;
	if (token == "")
	{
		Account_AuthResult(self, 1, "Saved login is no longer valid, please log in with your password");
		Login_FailedAttempt(self);
		return;
	}

	loaded = Account_Load(account);
	if (loaded < 0)
	{
		Account_AuthResult(self, 1, "Account save is corrupted, please contact an admin");
		return;
	}
	if (loaded == 0 || acc_password_hash == "" || acc_token_hash == "" ||
		digest_hex("SHA2-256", token) != acc_token_hash)
	{
		Account_AuthResult(self, 1, "Saved login is no longer valid, please log in with your password");
		Login_FailedAttempt(self);
		return;
	}
	Login_ClearAttempts(self);
	if (!Account_PostAuthOk(self, acc_name))
		return;
	Account_AuthSuccess(self, FALSE);
};

// New account with no characters yet; creation of the first character happens on the
// select screen. One namespace: the name may not collide with an account or a character.
void(string account, string password) CSEv_CreateAccount_ss =
{
	float i;

	if (!Account_FrontDoorOk(self, account, FALSE))
		return;
	if (password == "")
	{
		Account_AuthResult(self, 1, "Please set a password");
		return;
	}
	if (Account_FileExists(account, ".acc") || Account_FileExists(account, ".acc.bak") ||
		Account_FileExists(account, ".chr") || Account_FileExists(account, ".chr.bak"))
	{
		Account_AuthResult(self, 1, "That name is already taken");
		Login_FailedAttempt(self); // a wasted creation attempt counts against the throttle
		return;
	}
	if (!Account_PostAuthOk(self, account))
		return;

	acc_name = account;
	acc_password_hash = EncodePassword(account, password);
	acc_token_hash = "";
	for (i = 0; i < ACCOUNT_SLOTS; i++)
		acc_char[i] = "";
	acc_lastchar = "";
	acc_created_day = Marriage_TodayDays();

	if (!Account_Save())
	{
		Account_AuthResult(self, 1, "Couldn't create your account, please contact an admin");
		return;
	}
	Account_AuthSuccess(self, TRUE);
};

// Rate limit + idle-timeout refresh for select-screen actions (enter / create / delete).
float(entity p) Account_ActionOk =
{
	if (time < p.account_action_next)
		return FALSE;
	p.account_action_next = time + 0.5;
	p.auth_time = time;
	return TRUE;
};

// Change Password on the select screen (2026-12-29, Login_PasswordOverlay in cl_login.qc). The old password is asked for even though the
// session is logged in: a saved login on a shared PC must not be enough to take the account. Wrong ones count like failed logins. Every
// saved login made with the old password ends, this client gets a new one. AUTHRESULT code 2 = done, the window closes.
void(string oldpw, string newpw) CSEv_ChangePassword_ss =
{
	if (cvar("developer") > 0)
		return;
	if (!self.account_authed || self.loggedin || self.classname == "player")
		return;
	if (!Account_ActionOk(self))
		return;
	if (!Login_ThrottleOk(self))
	{
		Account_AuthResult(self, 1, "Too many wrong passwords, please wait a minute and try again");
		return;
	}
	if (strlen(newpw) < PASSWORD_MIN || strlen(newpw) > PASSWORD_MAX)
	{
		Account_AuthResult(self, 1, sprintf("The new password needs %g to %g characters", PASSWORD_MIN, PASSWORD_MAX));
		return;
	}
	if (oldpw == newpw)
	{
		Account_AuthResult(self, 1, "That is already your password");
		return;
	}
	if (Account_Load(self.account_name) != 1)
	{
		Account_AuthResult(self, 1, "Your account can't be read right now, nothing was changed");
		return;
	}
	if (strlen(oldpw) > PASSWORD_MAX || EncodePassword(acc_name, oldpw) != acc_password_hash)
	{
		Account_AuthResult(self, 1, "Your current password is wrong");
		Login_FailedAttempt(self);
		return;
	}
	acc_password_hash = EncodePassword(acc_name, newpw);
	acc_token_hash = "";
	if (!Account_Save())
	{
		Account_AuthResult(self, 1, "Your account can't be saved right now, nothing was changed");
		return;
	}
	Login_ClearAttempts(self);
	IssueAccountToken(self);
	Account_AuthResult(self, 2, "Your password has been changed");
	print(strcat("Account: ", acc_name, " changed their password\n"));
};

// Enter the world as the character in this slot. Ownership, ban and already-online are
// re-checked here from the freshly re-read account record; the load itself is the shared
// core the old fused login handler used, minus the credential check (already done).
void(float slot) CSEv_EnterWorld_f =
{
	string charname;

	if (cvar("developer") > 0)
		return;
	if (!self.account_authed || self.loggedin || self.classname == "player")
		return;
	if (!Account_ActionOk(self))
		return;

	slot = floor(slot);
	if (Account_Load(self.account_name) != 1)
	{
		self.account_authed = FALSE;
		self.account_name = "";
		self.menu = MENU_LOGIN;
		Account_AuthResult(self, 1, "Account save is corrupted, please contact an admin");
		return;
	}
	if (slot < 0 || slot >= ACCOUNT_SLOTS || acc_char[slot] == "")
	{
		Account_AuthResult(self, 1, "No character in that slot");
		Account_SendCharList(self, -1);
		return;
	}
	charname = acc_char[slot];

	if (Admin_IsBanned(self.account_name) || Admin_IsBanned(charname))
	{
		Account_AuthResult(self, 1, "You are banned from this server");
		return;
	}
	if (Social_FindPlayer(charname))
	{
		Account_AuthResult(self, 1, "That character is already online");
		Account_SendCharList(self, slot);
		return;
	}

	resume_is_transfer = FALSE;
	if (!Character_LoadAndSpawn(charname))
	{
		// The core already sent the reason; stay on the select screen with a fresh list.
		self.menu = MENU_CHARSELECT;
		Account_SendCharList(self, slot);
		return;
	}

	// Remember for preselection next login. acc_* still holds this account (the load
	// core only clobbers the parser globals).
	acc_lastchar = charname;
	if (!Account_Save())
		print(strcat("^1Account: couldn't save LASTCHAR for ", acc_name, "\n"));
	self.auth_time = time;
};

// Create a character on the authenticated account and return to the select screen with
// it selected (WoW style; entering the world is a separate EnterWorld). The character
// is initialised on this entity and written through the normal save path, then the
// entity is put back into select-screen state — it never spawns.
void(float kit) Starter_Equip; // sv_itemcache.qc

void(string charname, string gender_in, float skin_in, float hair_in, float eyes_in, float style_in) CSEv_CreateCharacter_ssffff =
{
	float slot;
	float i;
	float kit = floor(style_in / STARTKIT_PACK); // the starting weapon rides along (older clients: 0, the sword)

	if (kit >= 0 && kit < STARTKITS)
		style_in = style_in - kit * STARTKIT_PACK;
	else
		kit = 0; // then the style isn't valid either, and is refused below
	float face = floor(eyes_in / FACE_CREATE); // the beard or make-up rides in the eye colour (older clients: none)
	eyes_in = eyes_in - face * FACE_CREATE;
	if (style_in >= FACE_PACK) // only that way
		style_in = -1;
	else
		style_in = style_in + face * FACE_PACK;

	if (cvar("developer") > 0)
		return;
	if (!self.account_authed || self.loggedin || self.classname == "player")
		return;
	if (!Account_ActionOk(self))
		return;
	if (!Appearance_Valid(skin_in, hair_in, eyes_in) || !Appearance_StyleValid(style_in)) // a client can send anything: only palette entries (enums.qc)
	{
		Account_AuthResult(self, 1, "Invalid appearance");
		return;
	}

	if (gender_in != "Male" && gender_in != "Female")
	{
		Account_AuthResult(self, 1, "Please choose Male or Female");
		return;
	}
	if (strlen(charname) < 1)
	{
		Account_AuthResult(self, 1, "Please enter a character name");
		return;
	}
	if (strlen(charname) > CHARNAME_MAX)
	{
		Account_AuthResult(self, 1, strcat("Character name cannot be longer than ", ftos(CHARNAME_MAX), " characters"));
		return;
	}
	if (!CharName_IsSafe(charname))
	{
		Account_AuthResult(self, 1, "Character name contains invalid characters");
		return;
	}
	if (Admin_IsBanned(charname))
	{
		Account_AuthResult(self, 1, "That character name is banned");
		return;
	}
	// Case-insensitive uniqueness vs online players (admin/social lookups
	// case-fold, so "alice" must not be creatable while Alice is in game).
	// Offline case variants cannot be enumerated: QC has no directory
	// listing, so the file probe below is exact-case only.
	{
		entity op;
		for (op = world; (op = find(op, classname, "player")); )
		{
			if (op.loginname != "" && strtolower(op.loginname) == strtolower(charname))
			{
				Account_AuthResult(self, 1, "That character name is already taken");
				Login_FailedAttempt(self);
				return;
			}
		}
	}
	// One namespace, and a name with any recoverable save left is still taken.
	if (Account_FileExists(charname, ".chr") || Account_FileExists(charname, ".chr.bak") ||
		Account_FileExists(charname, ".acc") || Account_FileExists(charname, ".acc.bak"))
	{
		Account_AuthResult(self, 1, "That character name is already taken");
		Login_FailedAttempt(self);
		return;
	}

	if (Account_Load(self.account_name) != 1)
	{
		self.account_authed = FALSE;
		self.account_name = "";
		self.menu = MENU_LOGIN;
		Account_AuthResult(self, 1, "Account save is corrupted, please contact an admin");
		return;
	}
	slot = Account_FirstFreeSlot();
	if (slot < 0)
	{
		Account_AuthResult(self, 1, "Character limit reached");
		Login_FailedAttempt(self);
		return;
	}

	// Initialise a fresh character on this entity, exactly the starting state the old
	// creation handler used, plus clearing everything a previous character on this
	// client slot (logout-to-select) or a deleted same-name character could leave in
	// the fields the save writes. classname/loggedin are set only so the save paths
	// (CSEv_Player_SaveChar, Quest_SavePlayer) accept the entity; nothing thinks or
	// spawns during this synchronous handler.
	self.loginname = charname;
	self.gender = gender_in;
	self.password_hash = "";
	self.token_hash = "";
	self.spouse = "";
	self.marry_day = 0;
	self.marry_tp_day = 0;
	self.marry_tp_sec = 0;
	self.lastlogin_days = 0;
	self.playtime_total = 0;
	self.playtime_session_total = 0;
	self.playtime_session_start = 0;
	self.music = 0;
	self.zonename = "";
	self.lantern = 0;
	self.camera_toggle = 0;
	self.spawnloc = 0;
	self.guildname = "";
	self.is_admin = 0;

	self.health = self.max_health = 100;
	self.mana = self.max_mana = 25;
	self.level = 1;
	self.exp = 0;
	self.exp_next = 100;
	self.exp_oldnext = 0;
	self.stamina = 100;
	self.skillpoints = 25;
	self.renown = 0;
	self.gold = 0;
	self.reaper_marks = 0;
	self.gold_bank = 0;

	Starter_Equip(kit);
	self.spell_equipped = "None";
	self.spell_power_min = 0;
	self.spell_power_max = 0;

	self.armorname = "Plain Clothes";
	self.armorvalue = 0;
	self.helmetname = "None";
	self.helmetvalue = 0;
	self.helmet_visible = 1;
	self.greavesname = "None";
	self.greavesvalue = 0;
	self.capename = "None";
	self.capevalue = 0;
	self.bootsname = "None";
	self.bootsvalue = 0;
	self.shouldersname = "None";
	self.shouldersvalue = 0;
	self.glovesname = "None";
	self.glovesvalue = 0;
	self.ring1name = "None";
	self.ring1value = 0;
	self.ring2name = "None";
	self.ring2value = 0;
	self.necklacename = "None";
	self.necklacevalue = 0;
	self.hatchet_durability = 100;
	self.pick_durability = 100;

	self.pvp = 0;
	self.pvpenable_count = 0;
	self.pvp_autoflagged = 0;
	self.poison_finished = 0;
	self.poison_immune = 0;

	self.skill_unarmed = 0;
	self.skill_slash = 0;
	self.skill_pierce = 0;
	self.skill_bash = 0;
	self.skill_stealth = 0;
	self.skill_backstab = 0;
	self.skill_offensivemagic = 0;
	self.skill_defensivemagic = 0;
	self.skill_neutralmagic = 0;
	self.skill_endurance = 0;
	self.skill_spellresist = 0;
	self.skill_archery = 0;
	self.skill_healthregen = 0;
	self.skill_manaregen = 0;
	self.skill_haggle = 0;
	self.skill_climb = 0;
	self.skill_swim = 0;
	self.skill_acrobatic = 0;
	self.skill_mining = 0;
	self.skill_fishing = 0;
	self.skill_woodcutting = 0;
	self.skill_cooking = 0;
	self.skill_smithing = 0;
	self.skill_herbalism = 0;
	self.riding = 0;
	self.mount = 0;
	Herb_Clear(self);
	self.potion_shards = 0;
	Aura_Clear(self);
	Vamp_Reset(self);

	self.food_buff_type = 0;
	self.food_damage_bonus = 0;
	self.food_buff_finished = 0;
	self.food_buff_paused = 0;
	self.food_buff_client_synced = FALSE;
	self.berserk_tier = 0;
	self.berserk_finished = 0;

	self.inv_count = 0;
	for (i = 0; i < MAX_INVENTORY; i++)
	{
		self.inventory[i] = "";
		self.inventory_count[i] = 0;
	}
	if (kit == 5) // the bow eats arrows, so it doesn't come alone
	{
		self.inventory[0] = "Scrap Arrow";
		self.inventory_count[0] = 100;
		self.inventory[1] = "Rusty Dagger";
		self.inventory_count[1] = 1;
		self.inv_count = 2;
	}
	self.spell_count = 0;
	for (i = 0; i < MAX_SPELLS; i++)
		self.spell[i] = "";
	self.player_quest_count = 0;
	Hotbar_Clear(self);

	// A deleted character of this name leaves nothing behind: friends/guild purged,
	// stale stuck state removed, corrupt-file save blocks cleared for the fresh files.
	Quest_ClearLoadFailed(charname);
	fremove(strcat("chr/", charname, ".stk"));
	fremove(strcat("chr/", charname, ".stk.bak"));
	fremove(strcat("chr/", charname, ".map"));
	fremove(strcat("chr/", charname, ".map.bak"));
	Social_PurgeNewCharacter(self);

	self.skintone = skin_in; // chosen on the create screen (cl_appearance.qc); validated at the top of this event
	self.haircolor = hair_in;
	self.eyecolor = eyes_in;
	self.hairstyle = style_in;

	self.classname = "player";
	self.loggedin = TRUE;
	save_silent = TRUE;
	CSEv_Player_SaveChar(self, 1); // type 1: no old file, so the default spawn point is saved
	save_silent = FALSE;
	self.classname = "notloggedin";
	self.loggedin = FALSE;

	// Back to select-screen state, whatever the save did.
	self.loginname = "";
	self.gender = "";
	self.skintone = 0;
	self.haircolor = 0;
	self.eyecolor = 0;
	self.hairstyle = 0;
	self.spouse = "";
	self.guildname = "";
	self.inv_count = 0;
	self.spell_count = 0;
	self.player_quest_count = 0;
	Hotbar_Clear(self);
	self.health = self.max_health = 100;
	self.menu = MENU_CHARSELECT;

	if (!Account_FileExists(charname, ".chr"))
	{
		Account_AuthResult(self, 1, "Couldn't create the character, please contact an admin");
		Account_SendCharList(self, -1);
		return;
	}

	// Character file first, then the account slot: a crash between them leaves an
	// orphan .chr (name burned, invisible) rather than a slot pointing at nothing.
	acc_char[slot] = charname;
	if (!Account_Save())
	{
		print(strcat("^1Account: created ", charname, " but couldn't add it to account ", acc_name, "\n"));
		Account_AuthResult(self, 1, "Character created but couldn't be added to your account, please contact an admin");
		Account_SendCharList(self, -1);
		return;
	}

	Login_ClearAttempts(self);
	Account_SendCharList(self, slot);
};

// Delete the character in this slot. The client already made the player type the name;
// the server verifies it against the account record before touching anything.
void(float slot, string typed_name) CSEv_DeleteCharacter_fs =
{
	string charname;

	if (cvar("developer") > 0)
		return;
	if (!self.account_authed || self.loggedin || self.classname == "player")
		return;
	if (!Account_ActionOk(self))
		return;

	slot = floor(slot);
	if (Account_Load(self.account_name) != 1)
	{
		self.account_authed = FALSE;
		self.account_name = "";
		self.menu = MENU_LOGIN;
		Account_AuthResult(self, 1, "Account save is corrupted, please contact an admin");
		return;
	}
	if (slot < 0 || slot >= ACCOUNT_SLOTS || acc_char[slot] == "")
	{
		Account_AuthResult(self, 1, "No character in that slot");
		Account_SendCharList(self, -1);
		return;
	}
	charname = acc_char[slot];
	if (!Social_SameName(charname, typed_name))
	{
		Account_AuthResult(self, 1, "Name does not match");
		return;
	}
	if (Social_FindPlayer(charname))
	{
		Account_AuthResult(self, 1, "That character is already online");
		return;
	}

	// Account record first: once the slot is gone the character is unreachable even if
	// a file delete below fails, and the name-reuse purge covers any leftovers.
	acc_char[slot] = "";
	if (Social_SameName(acc_lastchar, charname))
		acc_lastchar = "";
	if (!Account_Save())
	{
		Account_AuthResult(self, 1, "Couldn't delete the character, please contact an admin");
		Account_SendCharList(self, -1);
		return;
	}

	// Real deletion (fremove): every per-character file and its backup, so nothing can
	// resurrect the character on a later login or claim.
	fremove(strcat("chr/", charname, ".chr"));
	fremove(strcat("chr/", charname, ".chr.bak"));
	fremove(strcat("chr/", charname, ".qst"));
	fremove(strcat("chr/", charname, ".qst.bak"));
	fremove(strcat("chr/", charname, ".fri"));
	fremove(strcat("chr/", charname, ".fri.bak"));
	fremove(strcat("chr/", charname, ".stk"));
	fremove(strcat("chr/", charname, ".stk.bak"));
	fremove(strcat("chr/", charname, ".map"));
	fremove(strcat("chr/", charname, ".map.bak"));
	Quest_ClearLoadFailed(charname);
	Social_PurgeDeletedCharacter(charname); // guild roster/bank; a spouse self-repairs on login
	print(strcat("Account: deleted character ", charname, " from account ", acc_name, "\n"));

	Account_SendCharList(self, -1);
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
		name = Item_RenamedName(strtrim(substring(value, 2, 999)));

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

	targ.hotbar_sent = FALSE;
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
void(entity p) WorldMap_Save;
void(entity targ, float type) CSEv_Player_SaveChar =
{
	if (targ.playtest)
		return; // editor playtest character is throwaway, never saved (sv_playtest.qc)
	if (!targ.loggedin)
		return;

	WorldMap_Save(targ); // the land they have seen (sv_worldmap.qc)

	// /played: fold the running session into the stored total first, so every
	// full save persists a current total and the session restarts from here.
	Played_Fold(targ);

	// Character select "last played" (2026-12-15): every full save stamps the wall clock
	// (UTC day + seconds, the quest/marriage-teleport pattern), which covers EnterWorld,
	// logout, disconnect and map transfer without a separate stamp at each call site.
	Quest_UpdateNow();
	targ.lastplayed_day = quest_now_day;
	targ.lastplayed_sec = quest_now_sec;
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
	string old_zone;
	// Spawn bug (2026-12-15, Jeremy): the save stores ORIGIN but no MAP, so a
	// type-0 save in a dungeon (death respawn, combat-log death, level-up,
	// quest turn-in) wrote dungeon coordinates that the next Elderfen login
	// applied blindly, spawning the player over water. Simpler route Jeremy
	// chose: on a non-overworld map (world.model is not the .hmp terrain)
	// EVERY save preserves the last overworld position, exactly like a
	// type-1 save. ZONE is preserved with it, so the saved position and zone
	// stay a matching overworld anchor (the login guard below uses a foreign
	// ZONE to heal saves poisoned before this fix). In-session dungeon death
	// respawn is unchanged; only what the save remembers changes.
	float preserve_origin = type;
	if (!Map_IsWorld())
		preserve_origin = TRUE;

	filename = strcat("chr/", targ.loginname, ".chr");

	// ========================================================
	// Preserve old position when type == 1, or on a dungeon map
	// ========================================================

	if (preserve_origin)
	{
		if (LoadCharacterFile(filename))
		{
			old_origin_x = ReadSaveString("ORIGIN_X");
			old_origin_y = ReadSaveString("ORIGIN_Y");
			old_origin_z = ReadSaveString("ORIGIN_Z");

			old_angle_x = ReadSaveString("ANGLE_X");
			old_angle_y = ReadSaveString("ANGLE_Y");
			old_angle_z = ReadSaveString("ANGLE_Z");
			old_zone = ReadSaveString("ZONE");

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
			if (!Map_IsWorld())
			{
				// Dungeon save with no preserved overworld position: leave the
				// keys empty (login uses its default) rather than writing this
				// dungeon's spawn point as if it were an overworld position.
				old_origin_x = "";
				old_origin_y = "";
				old_origin_z = "";
				old_angle_x = "";
				old_angle_y = "";
				old_angle_z = "";
				old_zone = "";
			}
			for (spawn_spot = world; (spawn_spot = find(spawn_spot, classname, "info_player_start")); )
			{
				if (spawn_spot.spawnloc == targ.spawnloc)
					break;
			}
			if (!spawn_spot)
				spawn_spot = find(world, classname, "info_player_start");

			if (spawn_spot && Map_IsWorld())
			{
				old_origin_x = ftos(spawn_spot.origin_x);
				old_origin_y = ftos(spawn_spot.origin_y);
				old_origin_z = ftos(spawn_spot.origin_z);

				old_angle_x = ftos(spawn_spot.angles_x);
				old_angle_y = ftos(spawn_spot.angles_y);
				old_angle_z = ftos(spawn_spot.angles_z);
			}
			else if (Map_IsWorld())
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
	SaveFloat(f, "LASTPLAYED_DAY", targ.lastplayed_day); // character select: UTC day last played, 0 = never recorded
	SaveFloat(f, "LASTPLAYED_SEC", targ.lastplayed_sec); // character select: seconds since midnight UTC last played
	SaveFloat(f, "PLAYTIME", targ.playtime_total); // /played: total seconds played (folded above)
	SaveFloat(f, "PLAYTIME_SESSION", targ.playtime_session_total); // current login, preserved across map transfers
	SaveFloat(f, "MARRY_DAY", targ.marry_day); // marriage tab: day number this character married, 0 = never recorded
	SaveFloat(f, "MARRY_TP_DAY", targ.marry_tp_day); // marriage tab: UTC day of the last teleport to the spouse, 0 = never
	SaveFloat(f, "MARRY_TP_SEC", targ.marry_tp_sec); // marriage tab: seconds since midnight UTC of the last teleport to the spouse

	SaveFloat(f, "MUSIC", targ.music);
	if (preserve_origin && old_zone != "")
		SaveString(f, "ZONE", old_zone); // dungeon save: keep the overworld anchor zone
	else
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

	if (!preserve_origin)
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
	SaveFloat(f, "REAPER_MARKS", targ.reaper_marks); // never saved before 2026-12-29: gone with every logout and map change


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
	SaveFloat(f, "SKIN_TONE", targ.skintone); // appearance palette indexes (enums.qc); old saves have neither line = natural
	SaveFloat(f, "HAIR_COLOR", targ.haircolor);
	SaveFloat(f, "EYE_COLOR", targ.eyecolor);
	SaveFloat(f, "HAIR_STYLE", targ.hairstyle);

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
	SaveFloat(f, "BLACKSMITHING", targ.skill_smithing);
	SaveFloat(f, "HERBALISM", targ.skill_herbalism);
	SaveFloat(f, "RIDING", targ.riding);
	SaveFloat(f, "POTION_SHARDS", targ.potion_shards);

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
	// The herbal potion and the wait before the next one (sv_job_herbs.qc), as seconds too
	SaveFloat(f, "HERBTYPE", targ.herb_finished > time ? targ.herb_type : 0);
	SaveFloat(f, "HERBREMAIN", max(0, targ.herb_finished - time));
	SaveFloat(f, "HERBWAIT", max(0, targ.herb_wait - time));
	// Berserk (alcohol): remaining seconds like food/herbs; death already cleared it.
	SaveFloat(f, "BERSERKTIER", targ.berserk_finished > time ? targ.berserk_tier : 0);
	SaveFloat(f, "BERSERKREMAIN", max(0, targ.berserk_finished - time));

	// Auras (sv_auras.qc): remaining seconds as well, and who cast them
	float aura_i;
	for (aura_i = 1; aura_i <= AURAS; aura_i++)
	{
		if (targ.aura_end[aura_i] <= time)
			continue;
		SaveFloat(f, sprintf("AURA%g", aura_i), targ.aura_end[aura_i] - time);
		SaveString(f, sprintf("AURABY%g", aura_i), targ.aura_by[aura_i]);
	}

	Vamp_Save(f, targ); // [NIGHTBLOOD] (sv_vampire.qc), before the inventory: that is read up to [SPELLS]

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

	// Character select (2026-12-15): credentials live in the account file now. A character
	// saved while logged in via an account stamps ACCOUNT= (which also blocks the lazy-claim
	// path from ever claiming it into another account) and writes no PASSWORD/TOKEN lines,
	// so a migrated character's old per-character hashes disappear on its first save.
	if (targ.account_name != "")
		SaveString(f, "ACCOUNT", targ.account_name);
	else
	{
		if (targ.password_hash != "" && targ.password_hash != __NULL__)
			SaveString(f, "PASSWORD", targ.password_hash);

		if (targ.token_hash != "" && targ.token_hash != __NULL__)
			SaveString(f, "TOKEN", targ.token_hash);
	}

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
#define SAVE_MAX_POWER 200 // defense-in-depth backstop: highest real weapon power is Firebeard Maul 188, highest spell power 22 (Fireball); Light Heal heals from max HP, not from power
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
// (sv_expsys.qc) only raises a skill while it is below level*10+10+100*renown, and
// below the per-skill hard cap where one exists. hardcap 0 = no hard cap.
float(float hardcap) Save_SkillCap =
{
	float cap = (self.level * 10) + 10 + 100 * self.renown;
	if (hardcap > 0)
	{
		if (hardcap < cap)
			cap = hardcap;
	}
	// Renown headroom: the bonus (+0.2 per Renown per point, sv_expsys.qc) can push a
	// skill a little past the cap — a point spent just below it lands at up to cap +
	// 1 + 0.2*renown. Leave that room, or a legitimate skill would be trimmed on
	// every load. The headroom is ~1-2 points against caps in the hundreds, so the
	// anti-tamper bound is barely weakened.
	return cap + 1 + 0.2 * self.renown;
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
// Return an item to self's inventory (stack or free slot). FALSE if full.
// Local copy: sv_inventory.qc is later in the build order.
float(string itemname) Save_ReturnToInventory =
{
	float i;
	if (itemname == "" || itemname == "None" || itemname == "Empty" || itemname == "Unarmed" || itemname == "Plain Clothes")
		return TRUE; // placeholders: nothing to return
	for (i = 0; i < self.inv_count; i++)
	{
		if (self.inventory[i] == itemname)
		{
			self.inventory_count[i] += 1;
			self.inv_dirty = TRUE;
			return TRUE;
		}
	}
	if (self.inv_count >= MAX_INVENTORY)
		return FALSE;
	self.inventory[self.inv_count] = itemname;
	self.inventory_count[self.inv_count] = 1;
	self.inv_count += 1;
	self.inv_dirty = TRUE;
	return TRUE;
};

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
		// Renown resets level to 1 but keeps gear: return it to inventory
		// instead of deleting. Inventory full: keep it equipped (stats
		// still capped below) rather than destroy the item.
		if (!Save_ReturnToInventory(save_slot_name))
		{
			if (save_slot_value > save_item_armor)
				save_slot_value = save_item_armor;
			if (save_slot_value < 0)
				save_slot_value = 0;
			if (save_item_name != "")
				save_slot_name = save_item_name;
			return;
		}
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
		if (Save_ReturnToInventory(self.main_hand))
		{
			Save_UnequipMainHand();
			return;
		}
		// inventory full: keep equipped, fall through to stat caps
	}
	if (self.attack_power_min > save_item_attack_min)
		self.attack_power_min = save_item_attack_min;
	if (self.attack_power_max > save_item_attack_max)
		self.attack_power_max = save_item_attack_max;
	if (self.attack_power_min > self.attack_power_max)
		self.attack_power_min = self.attack_power_max;
	// Bows/arrows (type 4) always attack at speed 1.6 (sv_items.qc); anything else uses
	// the file's speed.
	if (save_item_attack_type == 4)
		self.attack_speed = 1.6;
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
		if (Save_ReturnToInventory(self.off_hand))
		{
			Save_UnequipOffHand();
			return;
		}
		// inventory full: keep equipped, fall through to stat caps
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
	else if (eq == "Light's Grace")
	{
		if (!Save_HasLearnedSpell("Spell - Light's Grace"))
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
	else if (Aura_Find(eq) || eq == AEGIS_NAME || eq == TRANSPORT_NAME)
	{
		if (!Save_HasLearnedSpell(strcat("Spell - ", eq)))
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
	self.reaper_marks = floor(self.reaper_marks);
	if (!(self.reaper_marks >= 0)) // (NaN too)
		self.reaper_marks = 0;
	if (self.reaper_marks > SAVE_MAX_GOLD)
		self.reaper_marks = SAVE_MAX_GOLD;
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
	self.skill_smithing = Save_Clamp(self.skill_smithing, 0, SAVE_MAX_JOB_SKILL);
	self.skill_herbalism = Save_Clamp(self.skill_herbalism, 0, SAVE_MAX_JOB_SKILL);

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
	if (s == "Spell - Light's Grace")
		return TRUE;
	if (s == "Spell - Aegis of Dawn")
		return TRUE;
	if (s == "Spell - Transport")
		return TRUE;
	if (Aura_Find(Hotbar_SpellName(s)))
		return TRUE;
	return FALSE;
};

// ============================================================
// LOAD CHARACTER (shared core)
// ============================================================

// Load + spawn a character whose ownership the caller has already verified (EnterWorld
// from the select screen, or a map transfer with the account token). This is the old
// fused CSEv_ResumeCharacter_ss minus credential checks and throttles, which now live in
// the account handlers above; ban, GUID multi-instance, GUID lock, file verification,
// population, validation and social load are unchanged. Failures report through
// CSQC_AUTHRESULT so the select screen can show them. Returns TRUE when in world.
float(string LOGIN_NAME) Character_LoadAndSpawn =
{
	float i;
	float loaded;
	string file_guid;

	resume_ok = FALSE;

	if (cvar("developer") > 0)
		return FALSE;

	// Already in the world, don't load another character over the live one.
	// A map transfer is exempt from the loggedin half: PutClientInServer sets
	// loggedin from parm1 to mark the transfer before any character is loaded,
	// so without the exemption every transfer was refused here and landed on
	// character select instead of spawning.
	if (self.classname == "player")
		return FALSE;
	if (self.loggedin && !resume_is_transfer)
		return FALSE;

	if (!CharName_IsSafe(LOGIN_NAME))
	{
		Account_AuthResult(self, 1, "Character doesn't exist");
		return FALSE;
	}

	// Banned (sv_admin.qc, banned.txt): account-wide, plus legacy character-name entries.
	// Refuse before the character file is even read, as the old login handler did.
	if (Admin_IsBanned(LOGIN_NAME))
	{
		Account_AuthResult(self, 1, "You are banned from this server");
		return FALSE;
	}
	if (self.account_name != "")
	{
		if (Admin_IsBanned(self.account_name))
		{
			Account_AuthResult(self, 1, "You are banned from this server");
			return FALSE;
		}
	}

	loaded = Character_LoadFileVerified(LOGIN_NAME);
	if (loaded == 0)
	{
		Account_AuthResult(self, 1, "Character doesn't exist");
		return FALSE;
	}
	if (loaded < 0)
	{
		Account_AuthResult(self, 1, "Character save is corrupted, please contact an admin");
		return FALSE;
	}

	// ========================================================
	// GUID CHECK
	// ========================================================

	file_guid = ReadSaveString("GUID");
	self.guid = infokey(self, INFOKEY_P_GUID);

	if (Account_GuidMultiInstance(self))
		return FALSE;

	// ========================================================
	// GUID LOCK
	// ========================================================
	// Characters are bound to the computer that last saved them.
	// To move a character, wipe the GUID line in its save, or set tremor_sv_guidlock 0.

	if (cvar("tremor_sv_guidlock") && file_guid != "" && self.guid != "" && file_guid != self.guid)
	{
		Account_AuthResult(self, 1, "This character is locked to another computer");
		return FALSE;
	}

	// Credentials live in the account file now; the entity carries none, so saves write
	// ACCOUNT= instead of the legacy per-character PASSWORD/TOKEN lines.
	self.password_hash = "";
	self.token_hash = "";

	// ========================================================
	// CHARACTER
	// ========================================================

	self.netname = self.loginname = ReadSaveString("LOGINNAME");
	self.gender = ReadSaveString("GENDER");
	self.spouse = ReadSaveString("SPOUSE"); // "" on old saves: unmarried
	self.lastlogin_days = ReadSaveFloat("LASTLOGIN_DAYS", 0); // 0 on old saves: never recorded
	self.lastplayed_day = ReadSaveFloat("LASTPLAYED_DAY", 0); // 0 on old saves: never recorded
	self.lastplayed_sec = ReadSaveFloat("LASTPLAYED_SEC", 0);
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

	self.reaper_marks =
		ReadSaveFloat("REAPER_MARKS",0);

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
	self.skintone = ReadSaveFloat("SKIN_TONE", 0);
	self.haircolor = ReadSaveFloat("HAIR_COLOR", 0);
	self.eyecolor = ReadSaveFloat("EYE_COLOR", 0);
	// Characters saved before the styles existed (2026-12-27) have no line: they keep the hair they always had
	self.hairstyle = ReadSaveFloat("HAIR_STYLE", HAIRSTYLE_CLASSIC);
	if (!Appearance_StyleValid(self.hairstyle))
		self.hairstyle = HAIRSTYLE_CLASSIC;
	if (!Appearance_Valid(self.skintone, 0, 0)) // hand edited / palette shrunk: fall back per field
		self.skintone = 0;
	if (!Appearance_Valid(0, self.haircolor, 0))
		self.haircolor = 0;
	if (!Appearance_Valid(0, 0, self.eyecolor))
		self.eyecolor = 0;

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

	self.skill_smithing =
		ReadSaveFloat("BLACKSMITHING",0);
	self.skill_herbalism =
		ReadSaveFloat("HERBALISM",0);
	self.riding = floor(Save_Clamp(ReadSaveFloat("RIDING", 0), 0, 2));
	self.mount = 0;
	self.potion_shards =
		bound(0, floor(ReadSaveFloat("POTION_SHARDS",0)), Shard_Bit(SHARDS) - 1);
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
	float food_saved_remaining = Save_Clamp(ReadSaveFloat("FOODREMAIN", 0), 0, Food_Duration(food_saved_type));
	if (food_saved_type > 0 && Food_Bonus(food_saved_type) > 0 && food_saved_remaining > 0)
	{
		self.food_buff_type = food_saved_type;
		self.food_damage_bonus = Food_Bonus(food_saved_type);
		self.food_buff_finished = time + food_saved_remaining;
	}

	Herb_Clear(self);
	float herb_saved = floor(Save_Clamp(ReadSaveFloat("HERBTYPE", 0), 0, HERB_POTIONS));
	float herb_left = Save_Clamp(ReadSaveFloat("HERBREMAIN", 0), 0, Herb_Table[herb_saved].duration);
	if (herb_saved > 0 && herb_left > 0)
	{
		self.herb_type = herb_saved;
		self.herb_finished = time + herb_left;
		self.herb_tick = time + 1;
	}
	self.herb_wait = time + Save_Clamp(ReadSaveFloat("HERBWAIT", 0), 0, HERB_WAIT);

	self.berserk_tier = 0;
	self.berserk_finished = 0;
	float berserk_saved = floor(Save_Clamp(ReadSaveFloat("BERSERKTIER", 0), 0, BERSERK_TIERS));
	float berserk_left = Save_Clamp(ReadSaveFloat("BERSERKREMAIN", 0), 0, Berserk_Duration(berserk_saved));
	if (berserk_saved > 0 && berserk_left > 0)
	{
		self.berserk_tier = berserk_saved;
		self.berserk_finished = time + berserk_left;
	}

	Aura_Clear(self);
	float aura_load;
	for (aura_load = 1; aura_load <= AURAS; aura_load++)
	{
		float aura_left = Save_Clamp(ReadSaveFloat(sprintf("AURA%g", aura_load), 0), 0, AURA_TIME_MAX);
		if (aura_left <= 0)
			continue;
		self.aura_end[aura_load] = time + aura_left;
		self.aura_by[aura_load] = ReadSaveString(sprintf("AURABY%g", aura_load));
	}
	Aura_Recount(self);
	Vamp_Load(self); // Blood Fever, Nightborn (sv_vampire.qc)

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

			item = Item_RenamedName(substring(save_lines[i], 0, split));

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

	// Spawn guard (2026-12-15): heal saves poisoned before dungeon saves
	// preserved the overworld position. On the overworld, a saved ZONE that
	// no trigger_zone on this map carries (e.g. "Elderfen Mines") means the
	// saved ORIGIN belongs to that other map: ignore it and spawn at
	// get_spawn_point() instead of blindly applying foreign coordinates.
	if (!resume_is_transfer && self.zonename != "")
	{
		if (Map_IsWorld())
		{
			entity zn;
			float zone_here = FALSE;
			// Coordinate zones have no trigger_zone entity; a saved
			// position inside one is legitimate, not a foreign map.
			// Accept any known coord-zone name even if the origin is
			// just outside its rect: zonename can be up to 0.5s stale
			// at save time, and logging out on a border must not
			// teleport the player to spawn on next login. Coord
			// zones only exist on the overworld, so these names can
			// never be a foreign map's zone.
			if (CoordZone_At(self.origin) == self.zonename)
				zone_here = TRUE;
			// Every name CoordZone_At / CoordZone_Dusk can return must
			// be listed here (sv_triggers.qc): the Duskmarch names
			// were missing, so logging out in the hysteresis band
			// just outside The Watch (27200,7900 r480), The Last
			// Candle (42500,5500 r460), Widow's Rest (35500,11400
			// r900), Borgo Pass or Harrow - zonename still the
			// settlement, origin already outside it - teleported
			// the player to spawn on login. Name-only acceptance
			// (no coords/radius re-check) matches the towns above:
			// a coord-zone name can only have been saved on the
			// overworld, and a warp followed by an immediate
			// logout legitimately pairs it with a far-away origin.
			if (self.zonename == "Aetherion" || self.zonename == "Elderfen Lake" ||
				self.zonename == "Dunewatch" || self.zonename == "Frosthaven" ||
				self.zonename == "The Sunscar Waste" || self.zonename == "Wilderness" ||
				self.zonename == "Frostfall" || self.zonename == "Verdant Highlands" ||
				self.zonename == "Stillmere" || self.zonename == "Titan Spine" ||
				self.zonename == "Mire Coast" || self.zonename == "Sunken Reach" ||
				self.zonename == "The Greymoor" || self.zonename == "Cinder Reach" ||
				self.zonename == "The Watch" || self.zonename == "The Last Candle" ||
				self.zonename == "Widow's Rest" || self.zonename == "Borgo Pass" ||
				self.zonename == "Harrow" || self.zonename == "The Duskmarch" ||
				self.zonename == "The Broken Gate" || self.zonename == "The Winding Cliff" ||
				self.zonename == "The Field of Stakes" || self.zonename == "The Weeping Wood" ||
				self.zonename == "The Red Mere")
				zone_here = TRUE;
			for (zn = world; (zn = find(zn, classname, "trigger_zone")); )
			{
				if (zn.zonename == self.zonename)
					zone_here = TRUE;
			}
			if (!zone_here)
			{
				entity spawn_spot = get_spawn_point();
				if (spawn_spot)
				{
					self.origin = spawn_spot.origin + '0 0 1';
					self.angles = spawn_spot.angles;
				}
				self.zonename = "";
			}
		}
	}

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
	// MARRIAGE_DIVORCE_DAYS away.
	float today = Marriage_TodayDays();
	float day_changed = FALSE;
	if (self.lastlogin_days != today)
	{
		self.lastlogin_days = today;
		day_changed = TRUE;
	}

	// Entering from the select screen always saves once: it stamps ACCOUNT= and the
	// last-played time and drops any legacy PASSWORD/TOKEN lines. A map transfer keeps
	// the old token-login behaviour (save only when the login day changed or a backup
	// was restored, so the live file is repaired) — SetChangeParms already saved.
	if (!resume_is_transfer)
		CSEv_Player_SaveChar(self, 1);
	else if (day_changed || resume_restored)
		CSEv_Player_SaveChar(self, 1);

	// Friends list and guild; friends / guild members are told "has come online" on a login (sv_social.qc)
	Social_PlayerLoaded(self, !resume_is_transfer);

	resume_ok = TRUE;
	return TRUE;
};

// Retired front-door handlers (pre-character-select clients). They must not load anything,
// and they must not reply with CSQC_AUTHRESULT: an old client has no dispatch case for
// event 50, so the payload would be left unread and desync it. sprint + centerprint is a
// defined, visible failure on every client version.
void(string LOGIN_NAME, string LOGIN_PASSWORD) CSEv_ResumeCharacter_ss =
{
	sprint(self, PRINT_HIGH, "^1Please update your client\n");
	centerprint(self, "^1Please update your client\n");
};

// Pre-appearance clients send CreateCharacter "ss"; fail visibly instead of silently.
void(string charname, string gender_in) CSEv_CreateCharacter_ss =
{
	sprint(self, PRINT_HIGH, "^1Please update your client\n");
	centerprint(self, "^1Please update your client\n");
};

// Clients from before eye colour (2026-12-26)
void(string charname, string gender_in, float skin_in, float hair_in) CSEv_CreateCharacter_ssff =
{
	CSEv_CreateCharacter_ssffff(charname, gender_in, skin_in, hair_in, 0, HAIRSTYLE_CLASSIC);
};

// and from before hair styles (2026-12-27)
void(string charname, string gender_in, float skin_in, float hair_in, float eyes_in) CSEv_CreateCharacter_ssfff =
{
	CSEv_CreateCharacter_ssffff(charname, gender_in, skin_in, hair_in, eyes_in, HAIRSTYLE_CLASSIC);
};

void(string LOGIN_NAME, string LOGIN_TOKEN) CSEv_ResumeCharacterToken_ss =
{
	sprint(self, PRINT_HIGH, "^1Please update your client\n");
	centerprint(self, "^1Please update your client\n");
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
	if (p.playtest)
	{
		// throwaway editor character: never write chr/<loginname> (the
		// name is ""), and don't retry the pending flags forever
		p.inv_save_pending = FALSE;
		p.hotbar_save_pending = FALSE;
		p.quest_save_pending = FALSE;
		p.save_pending_time = 0;
		return;
	}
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
