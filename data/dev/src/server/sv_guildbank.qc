//
// Guild Bank (2026-12-06): WoW style shared vault of items and gold for a guild, at any banker NPC
//
// NOTE: && and || don't short-circuit in this project (fteqcc.ini "flag lo false"): never put a call with
// side effects, or an index that's only valid when the left side is true, on the right of them.
//
// WHAT IT DOES
//   - Banker NPCs (type 1) show a "Guild Bank" button to players in a guild (cl_npc.qc).
//   - Tabs of GBANK_SLOTS slots. The first tab is free, the Guild Master buys up to GBANK_TABS with guild
//     gold (GBank_TabCost, enums.qc), names them and sets the lowest rank that may withdraw from each.
//   - Every member can deposit items and gold. Withdrawals have daily limits per rank (gold per day and
//     withdrawals per day, one withdrawal = one slot taken from, any amount, like WoW's stacks per day).
//     The Guild Master has no limits. The day is the server's local calendar day.
//   - The latest GBANK_LOG_MAX transactions are kept in a log every member can read.
//   - A guild can't be disbanded (or left by its last member) while its bank still holds anything.
//   - Hatchets and Mining Picks can't be stored: their durability is kept on the character, not the item.
//
// FILE: chr/gbank_<key>.gbk, one per guild (key = lowercase guild name, space -> "_", apostrophe -> "-")
//
//     NAME=Knights of the Fen
//     GOLD=1500
//     TABS=2
//     TAB=0:0:Supplies              (tab:withdraw rank:name)
//     LIMIT=0:0:2                   (rank:kind:value, kind 0 = gold per day, 1 = withdrawals per day, -1 = no limit)
//     SLOT=0:3:25:Scrap Arrow       (tab:slot:count:item)
//     USED=2026-12-06:100:1:RenegadeC (day:gold taken:withdrawals:name, only today's are kept)
//     LOG=12-06 23:17 RenegadeC deposited 25 Scrap Arrow (Supplies)
//
//   Like chr/guilds.gld the file is the master copy shared by every map node: each action reloads it,
//   changes it and writes it back in the same frame, then tells the other nodes ("tr_gbsync") so they
//   resend the bank to their players who have it open. Writes are atomic (temp file + rename,
//   sv_saveload.qc) and carry a REV= line that GBank_Save checks just before the swap, so a lost
//   race fails (and the player is refunded) instead of silently overwriting another node's change.
//
// NO DUPLICATES ON A CRASH
//   Depositing takes from the player and saves the character before the bank is written; withdrawing
//   writes the bank before the player gets anything and is saved. A crash between the two can lose a
//   transaction, but can never create items or gold. If the bank file can't be written (GBank_Save fails),
//   a deposit gives the items / gold back and a withdrawal gives nothing, so nothing is lost either way.
//
// Items taken out of the guild bank don't count for "collect" quest objectives (otherwise depositing
// and withdrawing over and over would complete them).
//
// CSQC side: cl_guildbank.qc. Shared constants: enums.qc. Guild data: sv_social.qc.
//

#define GBANK_ALL_SLOTS 240 // GBANK_TABS * GBANK_SLOTS
#define GBANK_USED_MAX 128 // members that took something today
#define GBANK_RANKS 3 // GUILD_RANK_MEMBER .. GUILD_RANK_LEADER

// The bank of one guild, loaded by GBank_Load (always reload before use: another node may have changed it)
string gb_guild;
float gb_gold;
float gb_tabs;
float gb_tabrank[GBANK_TABS];
string gb_tabname[GBANK_TABS];
float gb_limit_gold[GBANK_RANKS];
float gb_limit_items[GBANK_RANKS];
string gb_item[GBANK_ALL_SLOTS]; // index tab * GBANK_SLOTS + slot, "" = empty
float gb_count[GBANK_ALL_SLOTS];
string gb_day; // today, see GBank_Today
string gb_used_name[GBANK_USED_MAX];
float gb_used_gold[GBANK_USED_MAX];
float gb_used_items[GBANK_USED_MAX];
float gb_used_count;
string gb_log[GBANK_LOG_MAX]; // newest first
float gb_log_count;
float gb_rev; // REV= of the bank file as last loaded (0 for a legacy file with no REV line)

// =========================================================
// HELPERS
// =========================================================

string() GBank_Today =
{
	return strftime(TRUE, "%Y-%m-%d");
};

// The file of a guild's bank. Guild names only have letters, digits, spaces and apostrophes (Guild_NameError).
string(string gname) GBank_FileName =
{
	string key = "";
	string ch;
	float i;
	float len;

	gname = strtolower(gname);
	len = strlen(gname);
	for (i = 0; i < len; i++)
	{
		ch = substring(gname, i, 1);
		if (ch == " ")
			key = strcat(key, "_");
		else if (ch == "'")
			key = strcat(key, "-");
		else
			key = strcat(key, ch);
	}
	return strcat("chr/gbank_", key, ".gbk");
};

string(float t) GBank_TabLabel =
{
	if (gb_tabname[t] != "")
		return gb_tabname[t];
	return sprintf("Tab %g", t + 1);
};

// Fresh, empty bank in memory
void(string gname) GBank_Defaults =
{
	float i;

	gb_guild = gname;
	gb_gold = 0;
	gb_tabs = 1;
	for (i = 0; i < GBANK_TABS; i++)
	{
		gb_tabrank[i] = GUILD_RANK_MEMBER;
		gb_tabname[i] = "";
	}
	for (i = 0; i < GBANK_ALL_SLOTS; i++)
	{
		gb_item[i] = "";
		gb_count[i] = 0;
	}

	// Members: 2 withdrawals and no gold a day, Officers: 25 withdrawals and 500 gold, Guild Master: no limits
	gb_limit_gold[GUILD_RANK_MEMBER] = 0;
	gb_limit_items[GUILD_RANK_MEMBER] = 2;
	gb_limit_gold[GUILD_RANK_OFFICER] = 500;
	gb_limit_items[GUILD_RANK_OFFICER] = 25;
	gb_limit_gold[GUILD_RANK_LEADER] = GBANK_UNLIMITED;
	gb_limit_items[GUILD_RANK_LEADER] = GBANK_UNLIMITED;

	gb_day = GBank_Today();
	for (i = 0; i < gb_used_count; i++)
		gb_used_name[i] = "";
	gb_used_count = 0;
	for (i = 0; i < gb_log_count; i++)
		gb_log[i] = "";
	gb_log_count = 0;
	gb_rev = 0;
};

float(string gname) GBank_ReadRev; // defined below; GBank_Load adopts the live REV when promoting a backup
float() GBank_Save; // defined below; GBank_Load promotes a backup through it

// Read guild gname's bank into memory (an empty one if it has no file yet)
void(string gname) GBank_Load =
{
	float f;
	string line;
	float sep;
	string key;
	string value;
	string itemname;
	float t;
	float s;
	float r;
	float k;
	float v;

	GBank_Defaults(gname);
	if (gname == "")
		return;

	string filename = GBank_FileName(gname);
	string loadfile = filename;
	float from_backup = FALSE;

	// Which copy do we trust? The live file if it verifies (a missing CHECKSUM line means a
	// legacy file, accepted on its contents); the backup if the live file is missing or fails
	// verification and the backup verifies. If neither verifies, refuse: loading partial data
	// would let the next save rewrite the file without it. A missing live file with no backup
	// is normal (nothing stored yet), not an error.
	float live = fopen(filename, FILE_READ);
	if (live >= 0)
	{
		fclose(live);
		if (!SaveFile_VerifyFileChecksum(filename))
		{
			if (SaveFile_VerifyFileChecksum(strcat(filename, ".bak")))
			{
				loadfile = strcat(filename, ".bak");
				from_backup = TRUE;
				print("^3Guild Bank: bank file failed its checksum, loading the backup\n");
			}
			else
			{
				print("^1Guild Bank: bank file and its backup failed their checksums, refusing to load\n");
				// The REV check in GBank_Save refuses to overwrite any file whose REV differs
				// from this, so a refused load can never be followed by a save that destroys
				// the corrupt file (the action just fails and refunds instead)
				gb_rev = -1;
				return;
			}
		}
	}
	else
	{
		float bak = fopen(strcat(filename, ".bak"), FILE_READ);
		if (bak < 0)
			return; // nothing stored yet
		fclose(bak);
		if (SaveFile_VerifyFileChecksum(strcat(filename, ".bak")))
		{
			loadfile = strcat(filename, ".bak");
			from_backup = TRUE;
			print("^3Guild Bank: no live bank file, loading the backup\n");
		}
		else
		{
			print("^1Guild Bank: no live bank file and its backup failed its checksum, refusing to load\n");
			gb_rev = -1;
			return;
		}
	}

	f = fopen(loadfile, FILE_READ);
	if (f < 0)
		return; // nothing stored yet

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		if (line == "")
			continue;

		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;

		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);

		if (key == "REV")
			gb_rev = stof(value);
		else if (key == "GOLD")
			gb_gold = bound(0, floor(stof(value)), GBANK_GOLD_MAX);
		else if (key == "TABS")
			gb_tabs = bound(1, floor(stof(value)), GBANK_TABS);
		else if (key == "TAB")
		{
			t = floor(stof(Social_Part(value, 0)));
			if (t < 0 || t >= GBANK_TABS)
				continue;
			gb_tabrank[t] = bound(GUILD_RANK_MEMBER, floor(stof(Social_Part(value, 1))), GUILD_RANK_LEADER);
			gb_tabname[t] = Social_Rest(value, 2);
		}
		else if (key == "LIMIT")
		{
			r = floor(stof(Social_Part(value, 0)));
			k = floor(stof(Social_Part(value, 1)));
			v = floor(stof(Social_Part(value, 2)));
			if (r < GUILD_RANK_MEMBER || r >= GUILD_RANK_LEADER) // the Guild Master has no limits
				continue;
			if (v < 0)
				v = GBANK_UNLIMITED;
			if (k == GBANK_LIMIT_GOLD)
				gb_limit_gold[r] = v;
			else if (k == GBANK_LIMIT_ITEMS)
				gb_limit_items[r] = v;
		}
		else if (key == "SLOT")
		{
			t = floor(stof(Social_Part(value, 0)));
			s = floor(stof(Social_Part(value, 1)));
			v = floor(stof(Social_Part(value, 2)));
			if (t < 0 || t >= GBANK_TABS)
				continue;
			if (s < 0 || s >= GBANK_SLOTS)
				continue;
			if (v <= 0)
				continue;
			// No per-slot stack cap exists in the code (enums.qc: stacks have no limit,
			// like the inventory), so reuse the largest sane value the bank already
			// uses: GBANK_GOLD_MAX (the GOLD bound and the SetLimit cap).
			if (v > GBANK_GOLD_MAX)
				v = GBANK_GOLD_MAX;
			itemname = Item_RenamedName(Social_Rest(value, 3));
			if (itemname == "")
				continue;
			if (gb_item[t * GBANK_SLOTS + s] != "")
				continue; // duplicate SLOT line for this tab/slot: the first one wins
			// A phantom item must not persist in the bank: it could never have been
			// deposited (deposits come from the player's inventory), and withdrawing
			// it would create items from nothing. "Debug ..." items used to be
			// exempt (the sv_cheats inventory test handed them out with no item
			// file); the cheat no longer adds them (2026-12-08), so they are
			// dropped here like any other item with no file.
			if (ItemCache_Index(itemname) < 0)
				continue;
			gb_item[t * GBANK_SLOTS + s] = itemname;
			gb_count[t * GBANK_SLOTS + s] = v;
		}
		else if (key == "USED")
		{
			if (Social_Part(value, 0) != gb_day)
				continue; // an earlier day: the limits start over
			if (gb_used_count >= GBANK_USED_MAX)
				continue;
			// A negative used amount would *increase* what the player may still
			// take today (GBank_GoldLeft / GBank_ItemsLeft subtract it), so clamp
			// at zero; the upper bound is the largest daily limit the bank can hold.
			gb_used_gold[gb_used_count] = bound(0, stof(Social_Part(value, 1)), GBANK_GOLD_MAX);
			gb_used_items[gb_used_count] = bound(0, stof(Social_Part(value, 2)), GBANK_GOLD_MAX);
			gb_used_name[gb_used_count] = Social_Rest(value, 3);
			gb_used_count = gb_used_count + 1;
		}
		else if (key == "LOG")
		{
			if (gb_log_count >= GBANK_LOG_MAX)
				continue;
			gb_log[gb_log_count] = value;
			gb_log_count = gb_log_count + 1;
		}
	}
	fclose(f);

	// The live file was corrupt (or missing): write the good backup data back now, so the
	// next load reads the live file and a crash before the next bank action can't lose the
	// repair. This also adopts the live file's REV first: GBank_Save refuses to overwrite a
	// file whose REV differs from the loaded one, and the backup's REV is older than the
	// live file's, so without this the next save would be refused forever. GBank_Load runs
	// before every bank action, but the promote only fires on the first load after the
	// corruption — after that the live file is good again.
	if (from_backup)
	{
		float live_rev = GBank_ReadRev(gname);
		gb_rev = (live_rev < 0) ? 0 : live_rev;
		if (!GBank_Save())
			print("^1Guild Bank: couldn't write the bank file back from its backup\n");
	}
};

// The REV= of guild gname's bank file on disk right now. -1 if there is no file yet,
// 0 for a legacy file with no REV line.
float(string gname) GBank_ReadRev =
{
	float f;
	string line;
	float sep;
	string key;

	f = fopen(GBank_FileName(gname), FILE_READ);
	if (f < 0)
		return -1;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;
		key = substring(line, 0, sep);
		if (key == "REV")
		{
			fclose(f);
			return stof(substring(line, sep + 1, strlen(line) - sep - 1));
		}
	}
	fclose(f);
	return 0;
};

// TRUE when the live bank file still holds what GBank_Save just wrote: the guild name, the
// gold, and every filled slot with its count. Only used when GBank_Save committed a file that
// did not exist at check time (E2). Amounts are compared against what sprintf("%g") actually
// wrote, not the in-memory floats: %g prints six significant digits, so a large gold amount
// or stack count round-trips through the file with less precision than memory holds.
float() GBank_VerifySaved =
{
	float f;
	string line;
	float sep;
	string key;
	string value;
	float i;
	float t;
	float s;
	float v;
	float found_slot[GBANK_ALL_SLOTS];
	float name_ok = FALSE;
	float gold_ok = FALSE;
	float written_gold = stof(sprintf("%g", gb_gold));

	for (i = 0; i < GBANK_ALL_SLOTS; i++)
		found_slot[i] = FALSE;

	f = fopen(GBank_FileName(gb_guild), FILE_READ);
	if (f < 0)
		return FALSE;

	while ((line = fgets(f)))
	{
		line = Social_StripCR(line);
		sep = strstrofs(line, "=", 0);
		if (sep < 0)
			continue;
		key = substring(line, 0, sep);
		value = substring(line, sep + 1, strlen(line) - sep - 1);

		if (key == "NAME")
		{
			if (Social_SameName(value, gb_guild))
				name_ok = TRUE;
			continue;
		}
		if (key == "GOLD")
		{
			if (stof(value) == written_gold)
				gold_ok = TRUE;
			continue;
		}
		if (key == "SLOT")
		{
			t = floor(stof(Social_Part(value, 0)));
			s = floor(stof(Social_Part(value, 1)));
			v = floor(stof(Social_Part(value, 2)));
			if (t < 0 || t >= GBANK_TABS)
				continue;
			if (s < 0 || s >= GBANK_SLOTS)
				continue;
			i = t * GBANK_SLOTS + s;
			if (gb_item[i] == "")
				continue;
			if (!Social_SameName(Social_Rest(value, 3), gb_item[i]))
				continue;
			if (v != stof(sprintf("%g", gb_count[i])))
				continue;
			found_slot[i] = TRUE;
			continue;
		}
	}
	fclose(f);

	if (!name_ok)
		return FALSE;
	if (!gold_ok)
		return FALSE;
	for (i = 0; i < GBANK_ALL_SLOTS; i++)
	{
		if (gb_item[i] == "")
			continue;
		if (gb_count[i] <= 0)
			continue;
		if (!found_slot[i])
			return FALSE;
	}
	return TRUE;
};

// Write the bank file atomically (temp file + rename, see SaveFile_CommitFile in sv_saveload.qc),
// with a revision check just before the swap: if another map node saved since we loaded, refuse
// instead of silently overwriting their change. Every bank action already handles FALSE by
// refunding the player and telling them to retry, so a contested action fails safe. Honest limit:
// two nodes can still both pass the check in the same instant and the last rename wins, but the
// window is microseconds instead of a whole action (which includes a character save). When no
// file existed at check time there was nothing to compare a REV against, so after the swap
// GBank_VerifySaved confirms the live file still holds what we wrote (E2).
float() GBank_Save =
{
	float f;
	float i;
	float t;
	float r;
	float newrev = gb_rev + 1;
	string tmp;

	if (gb_guild == "")
		return FALSE;

	tmp = SaveFile_TempName(GBank_FileName(gb_guild));
	f = fopen(tmp, FILE_WRITE);
	if (f < 0)
	{
		print("^1Guild Bank: can't write ", GBank_FileName(gb_guild), "\n");
		return FALSE;
	}

	fputs(f, sprintf("REV=%g\n", newrev));
	fputs(f, "NAME=", gb_guild, "\n");
	fputs(f, sprintf("GOLD=%g\n", gb_gold));
	fputs(f, sprintf("TABS=%g\n", gb_tabs));
	for (t = 0; t < GBANK_TABS; t++)
		fputs(f, sprintf("TAB=%g:%g:%s\n", t, gb_tabrank[t], gb_tabname[t]));
	for (r = GUILD_RANK_MEMBER; r < GUILD_RANK_LEADER; r++)
	{
		fputs(f, sprintf("LIMIT=%g:%g:%g\n", r, GBANK_LIMIT_GOLD, gb_limit_gold[r]));
		fputs(f, sprintf("LIMIT=%g:%g:%g\n", r, GBANK_LIMIT_ITEMS, gb_limit_items[r]));
	}
	for (i = 0; i < GBANK_ALL_SLOTS; i++)
	{
		if (gb_item[i] == "")
			continue;
		if (gb_count[i] <= 0)
			continue;
		t = floor(i / GBANK_SLOTS);
		fputs(f, sprintf("SLOT=%g:%g:%g:%s\n", t, i - t * GBANK_SLOTS, gb_count[i], gb_item[i]));
	}
	for (i = 0; i < gb_used_count; i++)
		fputs(f, sprintf("USED=%s:%g:%g:%s\n", gb_day, gb_used_gold[i], gb_used_items[i], gb_used_name[i]));
	for (i = 0; i < gb_log_count; i++)
		fputs(f, "LOG=", gb_log[i], "\n");

	fclose(f);

	// Another node saved since we loaded: don't overwrite their change
	float rev = GBank_ReadRev(gb_guild);
	float skipped = FALSE;
	if (rev >= 0)
	{
		if (rev != gb_rev)
		{
			fremove(tmp);
			print("^1Guild Bank: bank file changed on another node, not overwriting\n");
			return FALSE;
		}
	}
	else
		skipped = TRUE; // no file yet: nothing to compare a REV against (E2)

	// Checksum the temp file and swap it in atomically (SaveFile_CommitFile, sv_saveload.qc),
	// keeping the previous good copy as <filename>.bak
	if (!SaveFile_CommitFile(GBank_FileName(gb_guild)))
	{
		fremove(tmp);
		print("^1Guild Bank: can't write ", GBank_FileName(gb_guild), "\n");
		return FALSE;
	}

	// The check above was skipped when no file existed yet (E2): confirm the file that is
	// live now is the one we just wrote, instead of a simultaneous first deposit's. A file
	// that does not hold our gold and slots means another node overwrote us after our check
	// (or our swap did not stick): report failure so the caller refunds the player and they
	// retry, instead of silently losing the deposit. Do not touch the live file here: it is
	// the winner's valid file, not ours to remove. Same honest limit as Guild_Save: two
	// nodes that both check before either commits still end with last-rename-wins.
	if (skipped)
	{
		if (!GBank_VerifySaved())
		{
			print("^1Guild Bank: bank file changed on another node, not overwriting\n");
			return FALSE;
		}
	}

	gb_rev = newrev;
	return TRUE;
};

// An empty bank for gname: a new guild must not find a deleted guild's leftovers (prototype in sv_customdefs.qc)
// A wipe intentionally overwrites: it reads the current revision first so the check in GBank_Save passes,
// and an in-flight deposit on another node then fails its own check and refunds instead of resurrecting
// items into the deleted guild's bank.
void(string gname) GBank_Wipe =
{
	float cur;

	if (gname == "")
		return;
	cur = GBank_ReadRev(gname);
	GBank_Defaults(gname);
	if (cur >= 0)
		gb_rev = cur;
	GBank_Save();
};

// Does guild gname's bank still hold gold or items? (prototype in sv_customdefs.qc)
float(string gname) GBank_HasContents =
{
	float i;

	GBank_Load(gname);
	if (gb_gold > 0)
		return TRUE;
	for (i = 0; i < GBANK_ALL_SLOTS; i++)
	{
		if (gb_item[i] != "")
		{
			if (gb_count[i] > 0)
				return TRUE;
		}
	}
	return FALSE;
};

void(string text) GBank_LogAdd =
{
	float i;

	if (gb_log_count < GBANK_LOG_MAX)
		gb_log_count = gb_log_count + 1;
	for (i = gb_log_count - 1; i > 0; i--)
		gb_log[i] = gb_log[i - 1];
	gb_log[0] = strcat("^8", strftime(TRUE, "%m-%d %H:%M"), " ^7", text);
};

// Today's entry of pname, -1 if they took nothing yet (create: make one)
float(string pname, float create) GBank_UsedIndex =
{
	float i;

	for (i = 0; i < gb_used_count; i++)
	{
		if (Social_SameName(gb_used_name[i], pname))
			return i;
	}
	if (!create)
		return -1;
	if (gb_used_count >= GBANK_USED_MAX)
		return -1;

	i = gb_used_count;
	gb_used_count = gb_used_count + 1;
	gb_used_name[i] = pname;
	gb_used_gold[i] = 0;
	gb_used_items[i] = 0;
	return i;
};

// What a member of this rank may still take today (GBANK_UNLIMITED = no limit)
float(string pname, float rank) GBank_GoldLeft =
{
	float u;
	float left;

	if (rank >= GUILD_RANK_LEADER)
		return GBANK_UNLIMITED;
	if (gb_limit_gold[rank] < 0)
		return GBANK_UNLIMITED;

	left = gb_limit_gold[rank];
	u = GBank_UsedIndex(pname, FALSE);
	if (u >= 0)
		left = left - gb_used_gold[u];
	if (left < 0)
		left = 0;
	return left;
};

float(string pname, float rank) GBank_ItemsLeft =
{
	float u;
	float left;

	if (rank >= GUILD_RANK_LEADER)
		return GBANK_UNLIMITED;
	if (gb_limit_items[rank] < 0)
		return GBANK_UNLIMITED;

	left = gb_limit_items[rank];
	u = GBank_UsedIndex(pname, FALSE);
	if (u >= 0)
		left = left - gb_used_items[u];
	if (left < 0)
		left = 0;
	return left;
};

// Items that keep state on the character instead of the item, can't go into the bank
float(string itemname) GBank_ItemAllowed =
{
	if (itemname == "Hatchet")
		return FALSE;
	if (itemname == "Mining Pick")
		return FALSE;
	return TRUE;
};

// "Amount" field text -> whole number, 0 when empty / not a number (= the whole stack)
float(string input) GBank_ParseAmount =
{
	string clean = String_StripNonNumeric(input);

	if (clean == "")
		return 0;
	return floor(stof(clean));
};

// =========================================================
// NETWORK (to cl_guildbank.qc)
// =========================================================

// Header. Uses the loaded bank and the player's rank.
void(entity p, float rank) GBank_SendInfo =
{
	float t;
	float r;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_GBANK_INFO);
	WriteString(MSG_MULTICAST, gb_guild);
	WriteFloat(MSG_MULTICAST, gb_gold);
	WriteByte(MSG_MULTICAST, gb_tabs);
	WriteByte(MSG_MULTICAST, rank);
	WriteFloat(MSG_MULTICAST, GBank_GoldLeft(p.loginname, rank));
	WriteFloat(MSG_MULTICAST, GBank_ItemsLeft(p.loginname, rank));
	for (t = 0; t < GBANK_TABS; t++)
	{
		WriteByte(MSG_MULTICAST, gb_tabrank[t]);
		WriteString(MSG_MULTICAST, gb_tabname[t]);
	}
	for (r = GUILD_RANK_MEMBER; r < GUILD_RANK_LEADER; r++)
	{
		WriteFloat(MSG_MULTICAST, gb_limit_gold[r]);
		WriteFloat(MSG_MULTICAST, gb_limit_items[r]);
	}
	WriteByte(MSG_MULTICAST, p.gbank_view);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// The contents of one tab
void(entity p, float t) GBank_SendTab =
{
	float s;
	float n = 0;
	float base;

	if (!Net_IsClient(p))
		return;
	if (t < 0 || t >= GBANK_TABS)
		return;

	base = t * GBANK_SLOTS;
	for (s = 0; s < GBANK_SLOTS; s++)
	{
		if (gb_item[base + s] != "")
			n = n + 1;
	}

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_GBANK_TAB);
	WriteByte(MSG_MULTICAST, t);
	WriteByte(MSG_MULTICAST, n);
	for (s = 0; s < GBANK_SLOTS; s++)
	{
		if (gb_item[base + s] == "")
			continue;
		WriteByte(MSG_MULTICAST, s);
		WriteString(MSG_MULTICAST, gb_item[base + s]);
		WriteFloat(MSG_MULTICAST, gb_count[base + s]);
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

// The log, one line per packet (a whole log can be larger than one message)
void(entity p) GBank_SendLog =
{
	float i;

	if (!Net_IsClient(p))
		return;

	if (!gb_log_count)
	{
		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_GBANK_LOG);
		WriteByte(MSG_MULTICAST, 0);
		WriteByte(MSG_MULTICAST, 0);
		WriteString(MSG_MULTICAST, "");
		multicast('0 0 0', MULTICAST_ONE_R);
		return;
	}

	for (i = 0; i < gb_log_count; i++)
	{
		msg_entity = p;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_GBANK_LOG);
		WriteByte(MSG_MULTICAST, gb_log_count);
		WriteByte(MSG_MULTICAST, i);
		WriteString(MSG_MULTICAST, gb_log[i]);
		multicast('0 0 0', MULTICAST_ONE_R);
	}
};

// Everything the player's current view needs (uses the loaded bank)
void(entity p, float rank) GBank_SendView =
{
	GBank_SendInfo(p, rank);
	if (p.gbank_view < GBANK_TABS)
		GBank_SendTab(p, p.gbank_view);
	else if (p.gbank_view == GBANK_VIEW_LOG)
		GBank_SendLog(p);
	p.inv_dirty = TRUE; // their own inventory too (PlayerPreThink sends it while the guild bank is open)
};

// Players on this node looking at guild gname's bank get it again (after a change here or on another node).
// Loads that bank. (prototype in sv_customdefs.qc)
void(string gname) GBank_RefreshViewers =
{
	entity p;
	float loaded = FALSE;

	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin)
			continue;
		if (p.menu != MENU_GUILDBANK)
			continue;
		if (!Social_SameName(p.guildname, gname))
			continue;

		if (!loaded)
		{
			GBank_Load(gname);
			loaded = TRUE;
		}
		GBank_SendView(p, p.guild_rank);
	}
};

// The player's guild or rank changed (Guild_RefreshLocal, sv_social.qc): out of the guild bank if they
// left the guild, otherwise show it again with what the new rank allows (prototype in sv_customdefs.qc)
void(entity p) GBank_GuildChanged =
{
	if (p.menu != MENU_GUILDBANK)
		return;

	if (p.guildname == "")
	{
		p.menu = MENU_DIALOGUE;
		Social_Notify(p, "^1You are no longer in a guild.");
		return;
	}
	GBank_Load(p.guildname);
	GBank_SendView(p, p.guild_rank);
};

// Saved: let the other nodes resend it and resend it here
void() GBank_Commit =
{
	string gname = gb_guild;

	clusterevent("", Social_NodeToken(), "tr_gbsync", gname);
	GBank_RefreshViewers(gname); // reloads, so call it last
};

// =========================================================
// ACCESS
// =========================================================

float gbank_rank; // set by GBank_Access

// May the player use the guild bank right now? Reloads the guild file and the guild's bank.
// TRUE with the player's rank in gbank_rank.
float(entity p, float need_menu) GBank_Access =
{
	float m;

	if (!Social_CanAct(p))
		return FALSE;
	if (p.deadflag != DEAD_NO)
		return FALSE;
	if (need_menu)
	{
		if (p.menu != MENU_GUILDBANK)
			return FALSE;
	}
	if (!NPC_PlayerNear(p))
		return FALSE;
	if (p.npc_last_talk.type != 1) // banker NPCs only
		return FALSE;

	m = Guild_MySlot(p); // reloads the guild file, tells them if they're not in a guild
	if (m < 0)
	{
		if (p.menu == MENU_GUILDBANK)
			p.menu = MENU_DIALOGUE;
		return FALSE;
	}

	gbank_rank = gm_rank[m];
	p.guild_rank = gbank_rank;
	GBank_Load(guild_name[gm_guild[m]]);
	return TRUE;
};

// Flood check + access for an action from the guild bank screen
float(entity p) GBank_ActionOk =
{
	if (!Social_CanAct(p))
		return FALSE;
	if (!Social_FloodOk(p))
		return FALSE;
	return GBank_Access(p, TRUE);
};

// The player's character goes to disk right away (see "NO DUPLICATES ON A CRASH" at the top)
void(entity p) GBank_SavePlayer =
{
	CSEv_Player_SaveChar(p, 1); // full save, keeps the saved position like a map transfer save
	p.inv_dirty = TRUE;
	p.hotbar_dirty = TRUE; // bound item counts (sv_hotbar.qc)
};

// Put amount of itemname in the player's inventory. Not AddToInventory: that counts as collecting for quests
// (see the top of this file). The caller checks there is room for a new stack.
void(entity p, string itemname, float amount) GBank_GiveItem =
{
	float u;

	if (!HasItem(p, itemname))
	{
		p.inventory[p.inv_count] = itemname;
		p.inventory_count[p.inv_count] = amount;
		p.inv_count = p.inv_count + 1;
	}
	else
	{
		for (u = 0; u < p.inv_count; u++)
		{
			if (p.inventory[u] == itemname)
			{
				p.inventory_count[u] = p.inventory_count[u] + amount;
				break;
			}
		}
	}
	p.inv_dirty = TRUE;
	p.hotbar_dirty = TRUE;
};

// =========================================================
// OPEN / VIEW
// =========================================================

// "Guild Bank" button on a banker NPC's dialogue or the banking screen (cl_npc.qc)
void() CSEv_PlayerShowGuildBank =
{
	if (self.menu != MENU_DIALOGUE)
	{
		if (self.menu != MENU_BANKING)
			return;
	}
	if (!Social_FloodOk(self)) // opening forces bank file reload + checksum
		return;
	if (!GBank_Access(self, FALSE))
		return;

	self.menu = MENU_GUILDBANK;
	self.gbank_view = 0;
	Client_PlaySound(self, "menu/menu_next.wav");
	GBank_SendView(self, gbank_rank);
};

// A tab, the log or the settings (Guild Master)
void(float view) CSEv_GBankView_f =
{
	if (view != view)
		return; // NaN
	if (!Social_CanAct(self))
		return;
	if (self.menu != MENU_GUILDBANK)
		return;

	view = floor(view);
	if (view < 0)
		return;
	if (view >= GBANK_TABS)
	{
		if (view != GBANK_VIEW_LOG)
		{
			if (view != GBANK_VIEW_SETTINGS)
				return;
		}
	}
	// Already looking at it: usually nothing to do, every change is pushed to viewers. But a client that asks again is missing it
	// (GBank_DrawTabView asks twice a second while it shows "Loading ..."), so it gets the view again, behind the same flood gate
	// A real switch reloads the guild file and the bank file (checksum
	// included) and resends the view - the log alone is a packet a line -
	// so flood-gate it like the other guild bank actions (0.25s)
	if (!Social_FloodOk(self))
		return;
	if (!GBank_Access(self, TRUE))
		return;
	if (view < GBANK_TABS)
	{
		if (view >= gb_tabs)
			return; // not bought
	}
	if (view == GBANK_VIEW_SETTINGS)
	{
		if (gbank_rank != GUILD_RANK_LEADER)
			return;
	}

	self.gbank_view = view;
	GBank_SendView(self, gbank_rank);
};

// =========================================================
// ITEMS
// =========================================================

// Store amount of itemname (0 = the whole stack) in the tab being viewed
void(string itemname, float amount) CSEv_GBankDeposit_sf =
{
	float t;
	float s;
	float slot = -1;
	float empty = -1;
	float have;
	float lantern_was_lit;

	if (amount != amount)
		return; // NaN would poison stack/bank counts
	if (!GBank_ActionOk(self))
		return;

	t = self.gbank_view;
	if (t >= gb_tabs)
	{
		Social_Notify(self, "^1Open a guild bank tab first.");
		return;
	}
	if (!HasItem(self, itemname))
		return;
	// A married player can't deposit their Wedding Band (any guild member could withdraw it)
	if (self.spouse != "" && itemname == MARRIAGE_BAND)
	{
		Social_Notify(self, "^1You can't deposit your Wedding Band while you're married.");
		return;
	}
	// An earned horse is yours alone (sh_mount.qc Mount_Earned)
	if (Mount_Earned(itemname))
	{
		Social_Notify(self, "^1You can't deposit a horse you earned. Nobody else could saddle it.");
		return;
	}
	if (!GBank_ItemAllowed(itemname))
	{
		Social_Notify(self, sprintf("^1A %s can't be stored in the guild bank.", itemname));
		return;
	}
	if (strstrofs(itemname, "\n", 0) >= 0)
		return;

	have = GetItemCount(self, itemname);
	amount = floor(amount);
	if (amount <= 0 || amount > have)
		amount = have;
	if (amount <= 0)
		return;

	// Same item already in this tab: add to it, otherwise the first empty slot
	for (s = 0; s < GBANK_SLOTS; s++)
	{
		if (gb_item[t * GBANK_SLOTS + s] == itemname)
		{
			slot = t * GBANK_SLOTS + s;
			break;
		}
		if (empty < 0)
		{
			if (gb_item[t * GBANK_SLOTS + s] == "")
				empty = t * GBANK_SLOTS + s;
		}
	}
	if (slot < 0)
		slot = empty;
	if (slot < 0)
	{
		Social_Notify(self, sprintf("^1%s is full.", GBank_TabLabel(t)));
		return;
	}

	// Player first, then the bank
	lantern_was_lit = self.lantern;
	if (itemname == "Lantern")
	{
		if (self.lantern)
		{
			if (have - amount <= 0)
			{
				self.effects &= ~EF_BRIGHTLIGHT;
				self.lantern = FALSE;
			}
		}
	}
	RemoveFromInventory(self, itemname, amount);
	GBank_SavePlayer(self);

	gb_item[slot] = itemname;
	gb_count[slot] = gb_count[slot] + amount;
	GBank_LogAdd(sprintf("%s deposited ^5%g %s ^7(%s)", self.loginname, amount, itemname, GBank_TabLabel(t)));
	if (!GBank_Save())
	{
		// The bank file wasn't written: give the items back (the file still holds the old bank)
		GBank_GiveItem(self, itemname, amount);
		if (itemname == "Lantern")
		{
			if (lantern_was_lit)
			{
				if (!self.lantern)
				{
					self.effects |= EF_BRIGHTLIGHT;
					self.lantern = TRUE;
				}
			}
		}
		GBank_SavePlayer(self);
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was stored.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}

	EventLog(self, sprintf("Stored %g %s in the guild bank", amount, itemname));
	Client_PlaySound(self, "menu/menu_buysell.wav");
	GBank_Commit();
};

// Take amount (0 = all) from slot of the tab being viewed. itemname guards against a screen that's out of date.
void(string itemname, float slot, float amount) CSEv_GBankWithdraw_sff =
{
	float t;
	float idx;
	float u;
	float have;
	float left;

	if (slot != slot || amount != amount)
		return; // NaN index/amount
	if (!GBank_ActionOk(self))
		return;

	t = self.gbank_view;
	slot = floor(slot);
	if (t >= gb_tabs)
		return;
	if (slot < 0 || slot >= GBANK_SLOTS)
		return;

	idx = t * GBANK_SLOTS + slot;
	if (gb_item[idx] == "" || gb_item[idx] != itemname)
	{
		Social_Notify(self, "^3The guild bank has changed, try again.");
		GBank_SendView(self, gbank_rank);
		return;
	}

	if (gbank_rank < gb_tabrank[t])
	{
		Social_Notify(self, sprintf("^1Only %ss and above can take items from %s.", Guild_RankName(gb_tabrank[t]), GBank_TabLabel(t)));
		return;
	}

	left = GBank_ItemsLeft(self.loginname, gbank_rank);
	if (left == 0)
	{
		Social_Notify(self, "^1You have no guild bank withdrawals left today.");
		return;
	}

	amount = floor(amount);
	if (amount <= 0 || amount > gb_count[idx])
		amount = gb_count[idx];

	// Same rules as buying them (sv_inventory.qc)
	if (itemname == "Health Potion" || itemname == "Mana Potion")
	{
		have = GetItemCount(self, itemname);
		if (have >= Potion_Cap(self.potion_shards))
		{
			Social_Notify(self, sprintf("^1You can only hold %g %ss.", Potion_Cap(self.potion_shards), itemname));
			return;
		}
		if (amount > Potion_Cap(self.potion_shards) - have)
			amount = Potion_Cap(self.potion_shards) - have;
	}

	if (Herb_PotionId(itemname)) // the same for herbal potions
	{
		have = GetItemCount(self, itemname);
		if (have >= HERB_CARRY)
		{
			Social_Notify(self, sprintf("^1You can only hold %g %ss.", HERB_CARRY, itemname));
			return;
		}
		amount = min(amount, HERB_CARRY - have);
	}

	// Tool cap, same as buying/pickup: 1 Hatchet / 1 Mining Pick total
	if (itemname == "Hatchet" || itemname == "Mining Pick")
	{
		if (HasItem(self, itemname) || self.main_hand == itemname)
		{
			Social_Notify(self, sprintf("^1You can only carry 1 %s.", itemname));
			return;
		}
		amount = 1;
	}

	if (!HasItem(self, itemname))
	{
		if (self.inv_count >= MAX_INVENTORY)
		{
			Social_Notify(self, "^1Your inventory is full.");
			return;
		}
	}

	if (left != GBANK_UNLIMITED)
	{
		u = GBank_UsedIndex(self.loginname, TRUE);
		if (u < 0)
		{
			Social_Notify(self, "^1The guild bank can't take more withdrawals today.");
			return;
		}
		gb_used_items[u] = gb_used_items[u] + 1;
	}

	// Bank first, then the player
	gb_count[idx] = gb_count[idx] - amount;
	if (gb_count[idx] <= 0)
	{
		gb_item[idx] = "";
		gb_count[idx] = 0;
	}
	GBank_LogAdd(sprintf("%s withdrew ^5%g %s ^7(%s)", self.loginname, amount, itemname, GBank_TabLabel(t)));
	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was taken.");
		GBank_Load(gb_guild); // drop the change
		return;
	}

	GBank_GiveItem(self, itemname, amount);
	GBank_SavePlayer(self);

	EventLog(self, sprintf("Took %g %s from the guild bank", amount, itemname));
	Client_PlaySound(self, "menu/menu_buysell.wav");
	GBank_Commit();
};

// =========================================================
// GOLD
// =========================================================

void(string input) CSEv_GBankDepositGold_s =
{
	float amount;

	if (!GBank_ActionOk(self))
		return;

	amount = GBank_ParseAmount(input);
	if (amount <= 0)
	{
		Social_Notify(self, "^1Enter an amount of gold.");
		return;
	}
	if (self.gold < amount)
	{
		Social_Notify(self, "^1You don't have that much gold.");
		return;
	}
	if (gb_gold + amount > GBANK_GOLD_MAX)
	{
		Social_Notify(self, sprintf("^1The guild bank can hold at most %g gold.", GBANK_GOLD_MAX));
		return;
	}

	// Player first, then the bank
	self.gold = self.gold - amount;
	GBank_SavePlayer(self);

	gb_gold = gb_gold + amount;
	GBank_LogAdd(sprintf("%s deposited ^3%g gold", self.loginname, amount));
	if (!GBank_Save())
	{
		// The bank file wasn't written: give the gold back (the file still holds the old bank)
		self.gold = self.gold + amount;
		GBank_SavePlayer(self);
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was stored.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}

	EventLog(self, sprintf("Stored ^3%g^7 gold in the guild bank", amount));
	Client_PlaySound(self, "menu/menu_buysell.wav");
	GBank_Commit();
};

void(string input) CSEv_GBankWithdrawGold_s =
{
	float amount;
	float left;
	float u;

	if (!GBank_ActionOk(self))
		return;

	amount = GBank_ParseAmount(input);
	if (amount <= 0)
	{
		Social_Notify(self, "^1Enter an amount of gold.");
		return;
	}
	if (gb_gold < amount)
	{
		Social_Notify(self, "^1The guild bank doesn't have that much gold.");
		return;
	}

	left = GBank_GoldLeft(self.loginname, gbank_rank);
	if (left != GBANK_UNLIMITED)
	{
		if (amount > left)
		{
			if (left <= 0)
				Social_Notify(self, "^1You can't take any more gold from the guild bank today.");
			else
				Social_Notify(self, sprintf("^1You can take at most %g more gold today.", left));
			return;
		}
		u = GBank_UsedIndex(self.loginname, TRUE);
		if (u < 0)
		{
			Social_Notify(self, "^1The guild bank can't take more withdrawals today.");
			return;
		}
		gb_used_gold[u] = gb_used_gold[u] + amount;
	}

	// Bank first, then the player
	gb_gold = gb_gold - amount;
	GBank_LogAdd(sprintf("%s withdrew ^3%g gold", self.loginname, amount));
	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was taken.");
		GBank_Load(gb_guild);
		return;
	}

	self.gold = self.gold + amount;
	GBank_SavePlayer(self);

	EventLog(self, sprintf("Took ^3%g^7 gold from the guild bank", amount));
	Client_PlaySound(self, "menu/menu_buysell.wav");
	GBank_Commit();
};

// =========================================================
// GUILD MASTER SETTINGS
// =========================================================

// Like GBank_ActionOk, and the player must be the Guild Master
float(entity p) GBank_LeaderOk =
{
	if (!GBank_ActionOk(p))
		return FALSE;
	if (gbank_rank != GUILD_RANK_LEADER)
	{
		Social_Notify(p, "^1Only the Guild Master can do that.");
		return FALSE;
	}
	return TRUE;
};

void() CSEv_GBankBuyTab =
{
	float cost;

	if (!GBank_LeaderOk(self))
		return;

	if (gb_tabs >= GBANK_TABS)
	{
		Social_Notify(self, "^3The guild bank has all of its tabs.");
		return;
	}

	cost = GBank_TabCost(gb_tabs);
	if (gb_gold < cost)
	{
		Social_Notify(self, sprintf("^1The next tab costs %g gold from the guild bank (it has %g).", cost, gb_gold));
		return;
	}

	gb_gold = gb_gold - cost;
	gb_tabs = gb_tabs + 1;
	GBank_LogAdd(sprintf("%s bought %s for ^3%g gold", self.loginname, GBank_TabLabel(gb_tabs - 1), cost));
	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was changed.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}

	self.gbank_view = gb_tabs - 1;
	Client_PlaySound(self, "menu/btn_login.wav");
	Guild_Message(gb_guild, sprintf("^2[Guild] ^5%s ^7bought a new guild bank tab.", self.loginname));
	GBank_Commit();
};

void(float t, float rank) CSEv_GBankSetTabRank_ff =
{
	if (t != t || rank != rank)
		return;
	t = floor(t);
	rank = floor(rank);

	if (!GBank_LeaderOk(self))
		return;
	if (t < 0 || t >= gb_tabs)
		return;
	if (rank < GUILD_RANK_MEMBER || rank > GUILD_RANK_LEADER)
		return;

	gb_tabrank[t] = rank;
	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was changed.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}
	GBank_Commit();
};

void(float rank, float kind, float value) CSEv_GBankSetLimit_fff =
{
	if (rank != rank || kind != kind || value != value)
		return;
	rank = floor(rank);
	kind = floor(kind);
	value = floor(value);

	if (!GBank_LeaderOk(self))
		return;
	if (rank < GUILD_RANK_MEMBER || rank >= GUILD_RANK_LEADER)
		return;
	if (value < 0)
		value = GBANK_UNLIMITED;
	if (value > GBANK_GOLD_MAX)
		value = GBANK_GOLD_MAX;

	if (kind == GBANK_LIMIT_GOLD)
		gb_limit_gold[rank] = value;
	else if (kind == GBANK_LIMIT_ITEMS)
		gb_limit_items[rank] = value;
	else
		return;

	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was changed.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}
	GBank_Commit();
};

void(float t, string tname) CSEv_GBankRenameTab_fs =
{
	if (t != t)
		return;
	t = floor(t);

	if (!GBank_LeaderOk(self))
		return;
	if (t < 0 || t >= gb_tabs)
		return;

	gb_tabname[t] = GBank_CleanTabName(tname);
	if (!GBank_Save())
	{
		Social_Notify(self, "^1The guild bank can't be written right now, nothing was changed.");
		GBank_Load(gb_guild); // drop the change
		GBank_SendView(self, gbank_rank);
		return;
	}
	GBank_Commit();
};
