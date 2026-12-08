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
// FILE PARSER
// ============================================================

string save_lines[4096];
float save_line_count;

// Load file into memory
float(string filename) LoadCharacterFile =
{
	float f;
	string line;

	save_line_count = 0;

	f = fopen(filename, FILE_READ);

	if (f < 0)
		return FALSE;

	while ((line = fgets(f)))
	{
		save_lines[save_line_count] = line;
		save_line_count++;

		if (save_line_count >= 4096)
			break;
	}

	fclose(f);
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
			targ.hotbar_type[i] = HOTBAR_ITEM;
		else if (substring(value, 0, 2) == "S:")
			targ.hotbar_type[i] = HOTBAR_SPELL;
		else
			continue;

		targ.hotbar_name[i] = name;
	}

	targ.hotbar_dirty = TRUE; // send the loaded bar to CSQC
	targ.hotbar_save_pending = FALSE;
};

// ============================================================
// SAVE CHARACTER
// ============================================================
void(entity targ, float type) CSEv_Player_SaveChar =
{
	if (!targ.loggedin)
		return;

	string filename;
	float f;
	float i;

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
		}

		// Safety fallback for missing old saves

		if (old_origin_x == "")
			old_origin_x = ftos(targ.origin_x);

		if (old_origin_y == "")
			old_origin_y = ftos(targ.origin_y);

		if (old_origin_z == "")
			old_origin_z = ftos(targ.origin_z);


		if (old_angle_x == "")
			old_angle_x = ftos(targ.angles_x);

		if (old_angle_y == "")
			old_angle_y = ftos(targ.angles_y);

		if (old_angle_z == "")
			old_angle_z = ftos(targ.angles_z);
	}

	f = fopen(filename, FILE_WRITE);
	if (f < 0)
		return;

	// ========================================================
	// CHARACTER
	// ========================================================

	SaveSection(f, "CHARACTER");

	SaveString(f, "GUID", targ.guid);
	SaveString(f, "LOGINNAME", targ.loginname);
	SaveString(f, "GENDER", targ.gender);

	SaveFloat(f, "MUSIC", targ.music);
	SaveString(f, "ZONE", targ.zonename);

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

	sprint(targ, PRINT_HIGH, strcat(targ.loginname, " character saved\n"));
	targ.inv_save_pending = FALSE; // the inventory was just written
	targ.hotbar_save_pending = FALSE; // and the hotbar
	Quest_SavePlayer(targ); // clears quest_save_pending

	if (!targ.inv_save_pending && !targ.quest_save_pending)
		targ.save_pending_time = 0;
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

	float i;

	string filename;
	string file_password;
	string encoded_password;

	filename = strcat("chr/", LOGIN_NAME, ".chr");

	// ========================================================
	// LOAD FILE
	// ========================================================

	if (!LoadCharacterFile(filename))
	{
		sprint(self, PRINT_HIGH, "Character doesn't exist\n");
		return;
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
			return;
		}
	}
	else if (file_password != "")
	{
		encoded_password = EncodePassword(LOGIN_NAME, LOGIN_PASSWORD);

		if (encoded_password != file_password)
		{
			sprint(self, PRINT_HIGH, "^1Incorrect password\n");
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
	self.music = ReadSaveFloat("MUSIC",0);
	self.zonename = ReadSaveString("ZONE");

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

	PlayerSpawn(1);

	sprint(self, PRINT_HIGH, strcat(self.loginname, " character resumed\n"));
	Quest_LoadPlayer(self);
	Quest_SendLog(self);

	// A password login gets a new login token, which also invalidates any old one
	if (!resume_by_token)
	{
		IssueLoginToken(self);
		CSEv_Player_SaveChar(self, 1); // store the new token hash right away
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

	targ.inv_save_pending = FALSE; // see Save_MarkInventory / Player_FlushPendingSaves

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

	f = fopen(filename, FILE_WRITE);
	if (f < 0)
		return;

	// ========================================================
	// Write everything before inventory
	// ========================================================

	for (i = 0; i < inventory_section; i++)
	{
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
		fputs(f, save_lines[i], "\n");
	}

	fclose(f);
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

	targ.hotbar_save_pending = FALSE; // see Save_MarkHotbar / Player_FlushPendingSaves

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

	f = fopen(filename, FILE_WRITE);
	if (f < 0)
		return;

	// Everything before the hotbar
	for (i = 0; i < hotbar_section; i++)
		fputs(f, save_lines[i], "\n");

	// The hotbar
	fputs(f, "[HOTBAR]\n");
	Hotbar_WriteEntries(f, targ);
	if (next_section < save_line_count)
		fputs(f, "\n"); // blank line before the next section, like SaveSection writes

	// Everything after the hotbar
	for (i = next_section; i < save_line_count; i++)
		fputs(f, save_lines[i], "\n");

	fclose(f);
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
	p.save_pending_time = 0;
};