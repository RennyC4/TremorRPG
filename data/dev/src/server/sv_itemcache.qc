//
// Item and vendor caches (2026-12-08)
//
// Item files (itm/<name>.txt) and vendor stock files (npc/<name>_i.txt) used to be
// opened and parsed on every use: every equip, every sell, and every shop-price
// refresh (Shop_SendPrices re-read one item file per carried item, up to 32).
// The data is static while the server runs, so each file is now parsed at most
// once per server run and the results kept in the arrays below.
//
//   ItemCache_Index(itemname)  - slot for an item, -1 if it has no file (or the
//                                cache is full: bump ITEMCACHE_MAX, see below)
//   ItemCache_Price(itemname)  - "price=" from the item file, -1 if no file,
//                                0 if the file has no price line
//   VendorCache_Load(npcname)  - parse a vendor's stock file once (no-op after)
//   VendorCache_Price(npcname, itemname) - that vendor's stock price, -1 if it
//                                doesn't sell the item (or has no stock file)
//   VendorCache_Count(npcname) - how many stock lines a vendor has (loads it)
//   VendorCache_Item(npcname, i) / VendorCache_ItemPrice(npcname, i)
//                              - the i-th stock line, for filling npc_use
//
// Callers that need an item's equip stats read the itemcache_* arrays at the
// slot ItemCache_Index returns. A missing file is cached too (found = 0), so a
// bad name doesn't re-open the file on every call.
//
// Limits: 96 items exist today (2026-12-23). Bump ITEMCACHE_MAX /
// VENDORCACHE_MAX (and VENDORCACHE_NPCS_MAX, one entry per NPC name) before
// adding enough items to get near them: past the limit, new items read as
// "no file". Item or stock files edited while the server is running only take
// effect after a restart, the same as any other data file the server loads
// once (quests, loot tables).
//

// Item_Key / Item_Value live in sv_items.qc, compiled after this file.
string(string line) Item_Key;
string(string line) Item_Value;

#define ITEMCACHE_MAX 420 // 204 item files + about 55 for the Duskmarch, and every wrong name takes a place too.  was 256 // 96 item files today (2026-12-23 fishing expansion); was 64, past-limit items read as missing
string itemcache_key[ITEMCACHE_MAX]; // itm/<key>.txt, lowercased display name, spaces removed
string itemcache_name[ITEMCACHE_MAX]; // "name=" from the file, "" if the file has none
float itemcache_price[ITEMCACHE_MAX];
float itemcache_attack_type[ITEMCACHE_MAX];
float itemcache_attack_min[ITEMCACHE_MAX];
float itemcache_attack_max[ITEMCACHE_MAX];
float itemcache_attack_speed[ITEMCACHE_MAX];
float itemcache_attack_stamina[ITEMCACHE_MAX];
float itemcache_attack_length[ITEMCACHE_MAX];
float itemcache_armor[ITEMCACHE_MAX];
float itemcache_block[ITEMCACHE_MAX];
float itemcache_proj_min[ITEMCACHE_MAX];
float itemcache_proj_max[ITEMCACHE_MAX];
float itemcache_required_level[ITEMCACHE_MAX];
float itemcache_player_damage[ITEMCACHE_MAX]; // player_damage= percent more damage against players (Ascendant weapons)
float itemcache_found[ITEMCACHE_MAX]; // 1 = file exists, 0 = no such file (negative cache)
float itemcache_count;

float(string itemname) ItemCache_Find =
{
	string key = string_tolower(string_remove_spaces(itemname));
	float i;

	for (i = 0; i < itemcache_count; i++)
	{
		if (itemcache_key[i] == key)
			return i;
	}
	return -1;
};

float(string itemname) ItemCache_Index =
{
	float idx = ItemCache_Find(itemname);

	if (idx >= 0)
	{
		if (itemcache_found[idx])
			return idx;
		return -1; // known missing file: don't open it again
	}

	if (itemcache_count >= ITEMCACHE_MAX)
		return -1;

	string key = string_tolower(string_remove_spaces(itemname));
	float v = fopen(strcat("itm/", key, ".txt"), FILE_READ);

	idx = itemcache_count;
	itemcache_count++;
	itemcache_key[idx] = key;
	// Same defaults Player_EquipItem used while parsing (sv_items.qc): speed 1,
	// required level 1, everything else 0 / "".
	itemcache_name[idx] = "";
	itemcache_price[idx] = 0;
	itemcache_attack_type[idx] = 0;
	itemcache_attack_min[idx] = 0;
	itemcache_attack_max[idx] = 0;
	itemcache_attack_speed[idx] = 1;
	itemcache_attack_stamina[idx] = 0;
	itemcache_attack_length[idx] = 0;
	itemcache_armor[idx] = 0;
	itemcache_block[idx] = 0;
	itemcache_proj_min[idx] = 0;
	itemcache_proj_max[idx] = 0;
	itemcache_required_level[idx] = 1;
	itemcache_player_damage[idx] = 0;
	itemcache_found[idx] = 0;

	if (v < 0)
		return -1;

	itemcache_found[idx] = 1;

	string line;
	while ((line = fgets(v)))
	{
		string k = Item_Key(line);
		string val = Item_Value(line);

		if (k == "price")
		{
			float price = stof(val);
			// Reject NaN/inf/negative: a poisoned price mints or NaNs gold.
			// !(price >= 0) catches NaN; upper bound catches inf.
			if (!(price >= 0) || price > 1000000000)
			{
				dprint(sprintf("^1ItemCache: invalid price '%s' in itm/%s.txt, using 0\n", val, key));
				price = 0;
			}
			itemcache_price[idx] = price;
		}
		else if (k == "name")
			itemcache_name[idx] = val;
		else if (k == "attack_type")
			itemcache_attack_type[idx] = stof(val);
		else if (k == "attack_power_min")
			itemcache_attack_min[idx] = stof(val);
		else if (k == "attack_power_max")
			itemcache_attack_max[idx] = stof(val);
		else if (k == "attack_speed")
			itemcache_attack_speed[idx] = stof(val);
		else if (k == "attack_stamina")
			itemcache_attack_stamina[idx] = stof(val);
		else if (k == "attack_length")
			itemcache_attack_length[idx] = stof(val);
		else if (k == "armor")
			itemcache_armor[idx] = stof(val);
		else if (k == "block")
			itemcache_block[idx] = stof(val);
		else if (k == "projectile_power_min")
			itemcache_proj_min[idx] = stof(val);
		else if (k == "projectile_power_max")
			itemcache_proj_max[idx] = stof(val);
		else if (k == "required_level")
			itemcache_required_level[idx] = stof(val);
		else if (k == "player_damage")
		{
			float pd = stof(val);
			if (!(pd >= 0) || pd > 100) // NaN/inf/absurd in a data file must not mint damage
				pd = 0;
			itemcache_player_damage[idx] = pd;
		}
	}
	fclose(v);

	return idx;
};

// "price=" from the item file, -1 if there is no file, 0 if the file has no price line.
float(string itemname) ItemCache_Price =
{
	float idx = ItemCache_Index(itemname);

	if (idx < 0)
		return -1;
	return itemcache_price[idx];
};

// "required_level=" from the item file, 1 if there is no file or no line.
// Lets sv_magic.qc enforce spell scroll level requirements (Fireball 2,
// Levitate 6) without duplicating the values.
float(string itemname) ItemCache_RequiredLevel =
{
	float idx = ItemCache_Index(itemname);

	if (idx < 0)
		return 1;
	return itemcache_required_level[idx];
};

//
// Vendor stock
//

#define VENDORCACHE_MAX 256 // total stock lines across all vendors (120 today)
#define VENDORCACHE_NPCS_MAX 64 // one entry per vendor name (9 today)
string vendorcache_npc[VENDORCACHE_MAX];
string vendorcache_item[VENDORCACHE_MAX];
float vendorcache_price[VENDORCACHE_MAX];
float vendorcache_count;
string vendorcache_loaded[VENDORCACHE_NPCS_MAX];
float vendorcache_loaded_count;

// One warning per vendor-load failure at most every VENDORCACHE_WARN_DELAY
// seconds: a broken stock file is re-tried on every lookup until it parses,
// so an unthrottled warning would flood the log.
#define VENDORCACHE_WARN_DELAY 10
float vendorcache_warn_finished;

void(string npcname) VendorCache_Load =
{
	float i;

	for (i = 0; i < vendorcache_loaded_count; i++)
	{
		if (vendorcache_loaded[i] == npcname)
			return; // already loaded (also covers NPCs with no stock file)
	}

	if (vendorcache_loaded_count >= VENDORCACHE_NPCS_MAX)
		return;

	float f = fopen(strcat("npc/", npcname, "_i.txt"), FILE_READ);

	if (f < 0)
	{
		// Mark it loaded even when there is no file, so NPCs without a stock file
		// don't re-open a missing file on every talk / sell / price refresh.
		vendorcache_loaded[vendorcache_loaded_count] = npcname;
		vendorcache_loaded_count++;
		return;
	}

	// Parse first, mark loaded only once the whole file read cleanly. A
	// truncated file used to create phantom "" stock lines priced 0 (fgets
	// past EOF yields ""), and an over-full file silently lost its tail lines
	// while still counting as loaded. On failure the lines read so far are
	// rolled back and the vendor stays unloaded, so a fixed file is picked
	// up by the next lookup instead of staying broken until restart.
	float start = vendorcache_count;
	float failed = FALSE;
	string reason = "";

	string first = fgets(f); // item count, then name / price line pairs
	if (first == "")
	{
		failed = TRUE;
		reason = "empty or truncated (no item count line)";
	}

	float n = 0;
	if (!failed)
	{
		n = stof(first);
		if (n < 0)
		{
			failed = TRUE;
			reason = "negative item count";
		}
		if (n > MAX_VENDOR_STOCK)
		{
			failed = TRUE;
			reason = sprintf("item count %g exceeds MAX_VENDOR_STOCK %g (sv_defs.qc / cl_defs.qc)", n, MAX_VENDOR_STOCK);
		}
	}

	for (i = 0; i < n; i++)
	{
		if (vendorcache_count >= VENDORCACHE_MAX)
		{
			failed = TRUE;
			reason = "more stock lines than VENDORCACHE_MAX";
			break;
		}

		string name = strtrim(fgets(f));
		string line = fgets(f);
		if (name == "" || line == "")
		{
			failed = TRUE;
			reason = "truncated (fewer name/price lines than the item count)";
			break;
		}
		float price = stof(line);
		// Reject NaN/inf/negative stock prices (negative is the
		// "not sold here" sentinel and would poison sell-cap math)
		if (!(price >= 0) || price > 1000000000)
		{
			failed = TRUE;
			reason = "invalid (negative/NaN/inf) stock price";
			break;
		}
		vendorcache_npc[vendorcache_count] = npcname;
		vendorcache_item[vendorcache_count] = name;
		vendorcache_price[vendorcache_count] = price;
		vendorcache_count++;
	}
	// Trailing non-empty lines mean the count header undercounts the file
	// (Sarzac listed 15 with 16 entries: Spell - Transport silently never
	// loaded). Fail loudly instead of dropping the tail.
	if (!failed)
	{
		string extra = strtrim(fgets(f));
		while (extra == "")
		{
			extra = fgets(f);
			if (extra == "")
				break; // clean EOF (fgets past EOF yields "")
			extra = strtrim(extra);
		}
		if (extra != "")
		{
			failed = TRUE;
			reason = sprintf("item count %g undercounts the file (extra stock lines follow, first: %s) - bump the count header", n, extra);
		}
	}
	fclose(f);

	if (failed)
	{
		vendorcache_count = start; // roll back the partial lines
		if (time >= vendorcache_warn_finished)
		{
			dprint(sprintf("^1VendorCache: not loading %s, stock file npc/%s_i.txt %s\n", npcname, npcname, reason));
			vendorcache_warn_finished = time + VENDORCACHE_WARN_DELAY;
		}
		return; // not marked loaded: a fixed file is picked up on retry
	}

	// Mark it loaded only now that the file parsed cleanly.
	vendorcache_loaded[vendorcache_loaded_count] = npcname;
	vendorcache_loaded_count++;
};

// A vendor's stock price for one item, -1 if it doesn't sell it.
float(string npcname, string itemname) VendorCache_Price =
{
	VendorCache_Load(npcname);

	float i;
	for (i = 0; i < vendorcache_count; i++)
	{
		if (vendorcache_npc[i] == npcname)
		{
			if (vendorcache_item[i] == itemname)
				return vendorcache_price[i];
		}
	}
	return -1;
};

// How many stock lines a vendor has (loads its file first).
float(string npcname) VendorCache_Count =
{
	VendorCache_Load(npcname);

	float n = 0;
	float i;
	for (i = 0; i < vendorcache_count; i++)
	{
		if (vendorcache_npc[i] == npcname)
			n++;
	}
	return n;
};

// The i-th stock item of a vendor, "" if there is none.
string(string npcname, float at) VendorCache_Item =
{
	VendorCache_Load(npcname);

	float n = 0;
	float i;
	for (i = 0; i < vendorcache_count; i++)
	{
		if (vendorcache_npc[i] == npcname)
		{
			if (n == at)
				return vendorcache_item[i];
			n++;
		}
	}
	return "";
};

// The price of the i-th stock item of a vendor, -1 if there is none.
float(string npcname, float at) VendorCache_ItemPrice =
{
	VendorCache_Load(npcname);

	float n = 0;
	float i;
	for (i = 0; i < vendorcache_count; i++)
	{
		if (vendorcache_npc[i] == npcname)
		{
			if (n == at)
				return vendorcache_price[i];
			n++;
		}
	}
	return -1;
};

// The weapon a new character picked (StartKit_*, sh_customdefs.qc): everything that Player_EquipItem would set, straight from the item files
void(float kit) Starter_Equip =
{
	float c = ItemCache_Index(StartKit_Main(kit));
	string off = StartKit_Off(kit);

	self.main_hand = "Broken Sword"; // if an item file is missing: what everybody used to start with
	self.off_hand = "Empty";
	self.attack_type = 1;
	self.attack_power_min = 2;
	self.attack_power_max = 6;
	self.attack_speed = 1.2;
	self.attack_stamina = 25;
	self.attack_length = 64;
	self.blockvalue = 0;
	self.projectile_power_min = 0;
	self.projectile_power_max = 0;
	if (c >= 0)
	{
		self.main_hand = StartKit_Main(kit);
		self.attack_type = itemcache_attack_type[c];
		self.attack_power_min = itemcache_attack_min[c];
		self.attack_power_max = itemcache_attack_max[c];
		self.attack_speed = (self.attack_type == 4) ? 1.6 : itemcache_attack_speed[c]; // bows: as in Player_EquipItem
		self.attack_stamina = itemcache_attack_stamina[c];
		self.attack_length = itemcache_attack_length[c];
	}
	if (off == "Empty")
		return;
	c = ItemCache_Index(off);
	if (c < 0)
		return;
	self.off_hand = off;
	self.blockvalue = itemcache_block[c];
	self.projectile_power_min = itemcache_proj_min[c];
	self.projectile_power_max = itemcache_proj_max[c];
};
