//
// Inventory
//

void() Item_Touch;

// Management checks
float(entity player, string itemname) HasItem =
{
    float i;

    for (i = 0; i < player.inv_count; i++)
        if (player.inventory[i] == itemname)
            return TRUE;

    return FALSE;
};

float(entity player, string itemname) GetItemCount =
{
    float i;

    for (i = 0; i < player.inv_count; i++)
        if (player.inventory[i] == itemname)
            return player.inventory_count[i];

    return 0;
};

// The hotbar only shows counts for bound items, so an inventory change only needs a
// hotbar resend when the changed item is actually bound to a slot (sv_hotbar.qc).
void(entity player, string itemname) Hotbar_MarkDirtyIfBound =
{
    float i;

    if (player.classname != "player")
        return;
    for (i = 0; i < HOTBAR_SLOTS; i++)
    {
        if (player.hotbar_type[i] == HOTBAR_ITEM && player.hotbar_name[i] == itemname)
        {
            player.hotbar_dirty = TRUE;
            return;
        }
    }
};
//

// How many of an item one purchase gives (arrows come in bundles of 10)
float(string itemname) Shop_BundleCount =
{
	if (strstrofs(string_tolower(itemname), "arrow", 0) != -1)
		return 10;
	return 1;
};

// What one purchase costs this player at a vendor whose stock price is 'stockprice'.
// Haggle discount is capped: the price never drops below 70% of stock (M-3, 2026-12-08),
// so a high Haggle skill cannot reduce cheap items to 1 gold. The 1-gold floor is a safety net.
float(entity player, float stockprice) Shop_BuyPrice =
{
	float price = stockprice - ceil(player.skill_haggle * 0.5);
	float floorprice = ceil(stockprice * 0.7);
	if (price < floorprice)
		price = floorprice;
	if (price < 1)
		price = 1;
	return price;
};

// The cheapest this player could buy ONE 'itemname' for at any vendor, -1 if no vendor sells it.
// Vendor stock is cached (VendorCache_Price, sv_itemcache.qc): each stock file is parsed once
// per server run, instead of on every sell. An NPC only loads its stock while someone talks to it,
// so the cache is what lets a sell price look at every vendor.
float(entity player, string itemname) Shop_LowestUnitBuyPrice =
{
	entity npc;
	float unit, stockprice;
	float best = -1;

	for (npc = find(world, classname, "npc"); npc; npc = find(npc, classname, "npc"))
	{
		if (npc.type != 0) // only regular NPCs sell items
			continue;

		stockprice = VendorCache_Price(npc.netname, itemname);
		if (stockprice < 0)
			continue;

		unit = Shop_BuyPrice(player, stockprice) / Shop_BundleCount(itemname);
		if (best < 0 || unit < best)
			best = unit;
	}

	return best;
};

// Buying an item from a vendor
void(string itemname, float price) CSEv_PlayerBuyItem_sf =
{
	// The price sent by the client can't be trusted. Must be near a vendor NPC,
	// the item must be in its stock, and the price is taken from the NPC's list.
	// A dead or not-yet-logged-in player can't buy (same guard as CSEv_UseItem_s).
	entity vendor;
	float stock_i;
	float in_stock;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!NPC_PlayerNear(self))
		return;

	vendor = self.npc_last_talk;

	if (vendor.type != 0)
		return;

	in_stock = FALSE;

	for (stock_i = 0; stock_i < vendor.inv_count; stock_i++)
	{
		if (vendor.inventory[stock_i] == itemname)
		{
			price = vendor.inventory_count[stock_i]; // NPCs use item count as the buying price
			in_stock = TRUE;
			break;
		}
	}

	if (!in_stock)
		return;

	price = Shop_BuyPrice(self, price); // haggle discount (Shop_LowestUnitBuyPrice uses the same rule)

	float gold_ok = FALSE;
	if (self.gold < price)
	{
		sprint(self, PRINT_HIGH, "Not enough ^3gold^7!\n");
		return;
	}
	else
		gold_ok = TRUE;

	float count = Shop_BundleCount(itemname); // arrows come in bundles

    float i;
    // first see if item already exists, then add it
    for (i = 0; i < self.inv_count; i++)
    {
        if (self.inventory[i] == itemname)
        {
			// Health potion check
			if (self.classname == "player" && itemname == "Health Potion" && self.inventory_count[i] >= Potion_Cap(self.potion_shards))
			{
				sprint(self, PRINT_HIGH, sprintf("Can only hold %g %ss\n", Potion_Cap(self.potion_shards), itemname));
				return;
			}
			// Mana potion check
			if (self.classname == "player" && itemname == "Mana Potion" && self.inventory_count[i] >= Potion_Cap(self.potion_shards))
			{
				sprint(self, PRINT_HIGH, sprintf("Can only hold %g %ss\n", Potion_Cap(self.potion_shards), itemname));
				return;
			}
			// Hatchet check
			if (self.classname == "player" && itemname == "Hatchet" && (HasItem(self, "Hatchet") || self.main_hand == "Hatchet"))
			{
				sprint(self, PRINT_HIGH, "Can only carry 1 Hatchet.\n");
				return;
			}
			// Mining Pick check
			if (self.classname == "player" && itemname == "Mining Pick" && (HasItem(self, "Mining Pick") || self.main_hand == "Mining Pick"))
			{
				sprint(self, PRINT_HIGH, "Can only carry 1 Mining Pick.\n");
				return;
			}

			if (gold_ok)
				self.gold -= price;

			string printgold = ftos(price);
			sprint (self, PRINT_HIGH, itemname, " bought!\n");
			string eventlog_print = strcat(itemname, " bought! ^1-^3", printgold, "g");
			EventLog(self, eventlog_print);

			Client_PlaySound(self, "menu/menu_buysell.wav"); // sound

            self.inventory_count[i] += count;
			self.inv_dirty = TRUE;
			Hotbar_MarkDirtyIfBound(self, itemname); // only if bound (sv_hotbar.qc)
			return;
        }
    }

	// Hatchet check
	if (self.classname == "player" && itemname == "Hatchet" && (HasItem(self, "Hatchet") || self.main_hand == "Hatchet"))
	{
		sprint(self, PRINT_HIGH, "Can only carry 1 Hatchet.\n");
		return;
	}
	// Mining Pick check
	if (self.classname == "player" && itemname == "Mining Pick" && (HasItem(self, "Mining Pick") || self.main_hand == "Mining Pick"))
	{
		sprint(self, PRINT_HIGH, "Can only carry 1 Mining Pick.\n");
		return;
	}

    // if new item, check space
    if (self.inv_count >= MAX_INVENTORY)
    {
        sprint(self, PRINT_HIGH, "Inventory full!\n");
        return;
    }

	if (gold_ok)
		self.gold -= price;

	string printgold = ftos(price);
	sprint (self, PRINT_HIGH, itemname, " bought!\n");
	string eventlog_print = strcat(itemname, " bought! ^1-^3", printgold, "g");
	EventLog(self, eventlog_print);

	Client_PlaySound(self, "menu/menu_buysell.wav"); // sound
	
    self.inventory[self.inv_count] = itemname;
    self.inventory_count[self.inv_count] = count;
    self.inv_count++;
	self.inv_dirty = TRUE;
	Hotbar_MarkDirtyIfBound(self, itemname); // only if bound (sv_hotbar.qc)
	
	if (itemname == "Hatchet")
		self.hatchet_durability = 100;
	if (itemname == "Mining Pick")
		self.pick_durability = 100;
};

// An item's base value: "price=" in its file (itm/<name>.txt), 0 if the file has no price line,
// -1 if there is no file. Only call it with names the server trusts (the player's own inventory):
// the name goes into a file path. Served from the item cache (sv_itemcache.qc): each item file
// is parsed once per server run, instead of once per carried item on every shop refresh.
float(string itemname) Shop_ItemFilePrice =
{
	return ItemCache_Price(itemname);
};

// What a vendor pays this player for ONE item worth 'baseprice' (Shop_ItemFilePrice). 'unit_buy' is the
// cheapest this player could buy one back for (Shop_LowestUnitBuyPrice, -1 = no vendor sells it).
// Never pay more than that: without the cap, buying and selling straight back was profitable (Scrap Arrows
// cost 10 gold for 10 but sold for 1 + haggle bonus EACH, and haggle lowers buy prices while raising sell
// prices with no limit).
float(entity player, float baseprice, float unit_buy) Shop_SellUnitPrice =
{
	// A zero-price item (file with no price= line) sells for 0: haggle must not
	// create gold from a worthless item. Priced items are unchanged.
	if (baseprice <= 0)
		return 0;

	float price = baseprice + ceil(player.skill_haggle * 0.5);

	// Haggle bonus is capped at +50% of the item's file price (M-3, 2026-12-08):
	// without the cap, a high Haggle skill made cheap loot sell for many times
	// its value (a 5g Bandit Hood sold for 60g).
	float sellcap = baseprice + floor(baseprice * 0.5);
	if (price > sellcap)
		price = sellcap;

	if (unit_buy >= 0)
	{
		// Floor the unit buy price: sell must never exceed buy per unit.
		// Rounding up (rint) made Scrap Arrows (0.9g each at Haggle 1) sell
		// for 1g each = infinite gold loop. Sub-1g unit items sell for 0.
		if (price > floor(unit_buy))
			price = floor(unit_buy);
	}
	if (price < 0)
		price = 0;
	return price;
};

// Sell 'count' of an item to the vendor (clamped to what the player carries). The price is worked out
// once for the whole stack.
void(string itemname, float count) Shop_SellItems =
{
	// Must be near an NPC and actually own the item (also keeps itemname out of the file path unless it's a real item).
	// A dead or not-yet-logged-in player can't sell (same guard as CSEv_UseItem_s).
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!NPC_PlayerNear(self))
		return;

	if (self.npc_last_talk.type != 0) // only regular vendor NPCs buy (mirrors Shop_Buy)
		return;

	if (!HasItem(self, itemname))
		return;

	// A married player can't sell their Wedding Band
	if (self.spouse != "" && itemname == MARRIAGE_BAND)
	{
		sprint(self, PRINT_HIGH, "You can't sell your Wedding Band while you're married.\n");
		return;
	}

	// An earned horse is yours alone (sh_mount.qc Mount_Earned)
	if (Mount_Earned(itemname))
	{
		sprint(self, PRINT_HIGH, "You can't sell a horse you earned. Nobody else could saddle it.\n");
		return;
	}

	// The count comes from the client: whole numbers from 1 up to what the player has
	// (written so a NaN also ends up in range: comparisons with NaN are false)
	float have = GetItemCount(self, itemname);
	count = floor(count);
	if (!(count >= 1))
		count = 1;
	if (!(count <= have))
		count = have;
	if (count < 1)
		return;

	float base = Shop_ItemFilePrice(itemname);
	if (base < 0)
	{
		print("Error: item file: itm/", string_tolower(string_remove_spaces(itemname)), ".txt not found\n");
		return;
	}

	float price = Shop_SellUnitPrice(self, base, Shop_LowestUnitBuyPrice(self, itemname));
	float total = price * count;

	self.gold += total;

	string eventlog_print;
	if (count == 1)
	{
		sprint(self, PRINT_HIGH, itemname, " sold!\n");
		eventlog_print = strcat(itemname, " sold! ^2+^3", ftos(total), "g");
	}
	else
	{
		sprint(self, PRINT_HIGH, ftos(count), " ", itemname, " sold!\n");
		eventlog_print = strcat(ftos(count), " ", itemname, " sold! ^2+^3", ftos(total), "g");
	}
	EventLog(self, eventlog_print);

	Client_PlaySound(self, "menu/menu_buysell.wav"); // sound

	// Lantern check: only extinguish when the whole stack is gone
	if (itemname == "Lantern" && self.lantern && have - count <= 0)
	{
		self.effects &= ~EF_BRIGHTLIGHT;
		self.lantern = FALSE;
	}

	float i;
	for (i = 0; i < self.inv_count; i++)
	{
		if (self.inventory[i] == itemname)
		{
			self.inv_dirty = TRUE;
			Hotbar_MarkDirtyIfBound(self, itemname); // only if bound (sv_hotbar.qc)
			self.inventory_count[i] -= count;
			if (self.inventory_count[i] <= 0)
			{
				// Shift everything down
				for (; i < self.inv_count - 1; i++)
				{
					self.inventory[i] = self.inventory[i+1];
					self.inventory_count[i] = self.inventory_count[i+1];
				}
				self.inv_count--;
			}

			// Equipped arrows are never removed from the inventory when equipped
			// (sv_items.qc), so selling the last of them would leave main_hand
			// pointing at arrows the player no longer owns. Unequip instead, the
			// same as firing the last arrow does (sv_combat.qc). Only when the
			// stack is actually gone: a partial sale still leaves arrows to shoot.
			if (strstrofs(string_tolower(itemname), "arrow", 0) != -1)
			{
				if (self.main_hand == itemname)
				{
					if (!HasItem(self, itemname))
						Player_UnequipMainhand(TRUE);
				}
			}
			return;
		}
	}
};

// Selling one item to a vendor (the shop screen's Sell button)
void(string itemname) CSEv_PlayerSellItem_s =
{
	Shop_SellItems(itemname, 1);
};

// Selling several at once (the shop screen's All button, or dragging a stack onto the vendor)
void(string itemname, float count) CSEv_PlayerSellItems_sf =
{
	Shop_SellItems(itemname, count);
};

// The shop screen's prices for this player (CSQC_SHOP_PRICES, enums.qc), sent with the inventory while
// MENU_BUYSELL is open (PlayerPostThink, sv_player.qc):
//   byte n, n x (string item, float price): what one purchase of each of the vendor's items costs (haggle included)
//   byte n, n x (string item, float price): what the vendor pays for ONE of each carried item, -1 = can't tell
// Same rules as CSEv_PlayerBuyItem_sf / Shop_SellItems, so the screen shows exactly what you'll get.
void(entity player) Shop_SendPrices =
{
	entity vendor = player.npc_last_talk;
	entity npc;
	float best[MAX_INVENTORY]; // per inventory slot: cheapest unit buy price at any vendor, -1 = nobody sells it
	float nbuy = 0;
	float n, k, i, unit, base;
	string name;

	if (player.classname != "player")
		return;

	// Shop_LowestUnitBuyPrice for every carried item at once: each vendor's stock file is read only once
	// (VendorCache, sv_itemcache.qc), and after the first refresh not even that - the stock is cached.
	for (i = 0; i < MAX_INVENTORY; i++)
		best[i] = -1;

	for (npc = find(world, classname, "npc"); npc; npc = find(npc, classname, "npc"))
	{
		if (npc.type != 0) // only regular NPCs sell items
			continue;

		n = VendorCache_Count(npc.netname);
		for (k = 0; k < n; k++)
		{
			name = VendorCache_Item(npc.netname, k);
			for (i = 0; i < player.inv_count; i++)
			{
				if (player.inventory[i] != name)
					continue;

				unit = Shop_BuyPrice(player, VendorCache_ItemPrice(npc.netname, k)) / Shop_BundleCount(name);
				if (best[i] < 0)
					best[i] = unit;
				else if (unit < best[i])
					best[i] = unit;
			}
		}
	}

	if (vendor)
	{
		if (vendor.classname == "npc")
		{
			if (vendor.type == 0)
				nbuy = vendor.inv_count;
		}
	}

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_SHOP_PRICES);

	// Prices only, in the order of the two lists the client already has (SendNPCInventory when the talk began, SendPlayerInventory just
	// before this). With the names in it, Keldran's stock and a full bag made 1258 bytes: more than one message holds, and the player was
	// thrown off the server.
	WriteByte(MSG_MULTICAST, nbuy);
	for (k = 0; k < nbuy; k++)
		WriteFloat(MSG_MULTICAST, Shop_BuyPrice(player, vendor.inventory_count[k])); // NPCs use item count as the price

	WriteByte(MSG_MULTICAST, player.inv_count);
	for (i = 0; i < player.inv_count; i++)
	{
		base = Shop_ItemFilePrice(player.inventory[i]);
		if (base < 0)
			WriteFloat(MSG_MULTICAST, -1);
		else
			WriteFloat(MSG_MULTICAST, Shop_SellUnitPrice(player, base, best[i]));
	}

	multicast(player.origin, MULTICAST_ONE_R);
};

// Add an item, mainly used for item pick ups / buying items and equipping NPCs for selling items
// returns TRUE if player was able to grab the item
float(entity targ, string itemname, float count) AddToInventory =
{
    float i;

	// Empty equipment slot placeholders are never items (also drops any "None" an older save still has)
	if (itemname == "" || itemname == "Unarmed" || itemname == "Empty" || itemname == "None")
		return FALSE; // that'd be silly

	// Count must be finite, whole and >= 0 (0 allowed: NPC stock lists).
	// !(count >= 0) also rejects NaN; the upper bound rejects inf.
	if (!(count >= 0) || count > 1000000)
		return FALSE;
	count = floor(count);
	if (targ.classname == "player")
	{
		if (Herb_PotionId(itemname) && GetItemCount(targ, itemname) + count > HERB_CARRY)
		{
			sprint(targ, PRINT_HIGH, sprintf("You can only carry %g %ss.\n", HERB_CARRY, itemname));
			return FALSE;
		}
	}

    // first see if item already exists, then add it
    for (i = 0; i < targ.inv_count; i++)
    {
		if (targ.inventory[i] == itemname)
		{	
			targ.inventory_count[i] += count;
			targ.inv_dirty = TRUE;
			Hotbar_MarkDirtyIfBound(targ, itemname); // only if bound (sv_hotbar.qc)
			if (count > 0)
				Quest_Event(targ, "collect", strtolower(itemname), count); // stacking onto an existing item counts as collecting too
			return TRUE;
		}
    }

    // if new item, check space: player bags hold MAX_INVENTORY, vendor
    // stock lists hold MAX_VENDOR_STOCK (Keldran's 38 lines overflowed the
    // old shared 32 cap and silently dropped his helmets + Mithril weapons)
    float inv_cap = MAX_VENDOR_STOCK;
    if (targ.classname == "player")
        inv_cap = MAX_INVENTORY;
    if (targ.inv_count >= inv_cap)
    {
        if (targ.classname == "player")
            sprint(targ, PRINT_HIGH, "Inventory full!\n");
        return FALSE;
    }

	if (count > 0)
		Quest_Event(targ, "collect", strtolower(itemname), count); // a fresh stack credits the full count picked up, like the stacking path above

	targ.inventory[targ.inv_count] = itemname;
	targ.inventory_count[targ.inv_count] = count;
	targ.inv_count++;
	targ.inv_dirty = TRUE;
	Hotbar_MarkDirtyIfBound(targ, itemname); // only if bound (sv_hotbar.qc)
	return TRUE;
};

// Remove an item, mainly used for dropping items / arrows etc
void(entity player, string itemname, float count) RemoveFromInventory =
{
    float i;

    // Count must be finite, whole and >= 0 (0 = no-op). !(count >= 0)
    // also rejects NaN; the upper bound rejects inf.
    if (!(count >= 0) || count > 1000000)
        return;
    count = floor(count);
    if (count == 0)
        return;

    for (i = 0; i < player.inv_count; i++)
    {
        if (player.inventory[i] == itemname)
        {
            player.inv_dirty = TRUE;
            Hotbar_MarkDirtyIfBound(player, itemname); // only if bound (sv_hotbar.qc)
            // Clamp to holdings; a corrupt (NaN/negative) stack reads as 0
            if (!(player.inventory_count[i] >= 0))
                player.inventory_count[i] = 0;
            if (count > player.inventory_count[i])
                count = player.inventory_count[i];
            player.inventory_count[i] -= count;
            if (player.inventory_count[i] <= 0)
            {
                // Shift everything down
                for (; i < player.inv_count - 1; i++)
                {
                    player.inventory[i] = player.inventory[i+1];
                    player.inventory_count[i] = player.inventory_count[i+1];
                }
                player.inv_count--;
            }
            return;
        }
    }
};

void(entity player) DeleteInventory =
{
	float i;

	for (i = 0; i < player.inv_count; i++)
	{
		Hotbar_MarkDirtyIfBound(player, player.inventory[i]); // bound counts drop to 0
		player.inventory[i] = __NULL__;
		player.inventory_count[i] = 0;
	}

	player.inv_count = 0; // Reset inventory count
	player.inv_dirty = TRUE;
};

// item check thinking
// Monster loot chests own separate "chestloot" entities. Remove those along with the chest,
// otherwise they leak, and a new chest that reuses this entity slot would hand them out.
void() lootchest_expire =
{
	entity e;
	entity next;

	e = find(world, classname, "chestloot");
	while (e)
	{
		next = find(e, classname, "chestloot");
		if (e.owner == self)
			remove(e);
		e = next;
	}

	remove(self);
};

void() itemchest_think =
{
	self.owner = world; // allow original owner to grab item
	self.touch = Item_Touch;
	if (self.lootmode)
		self.think = lootchest_expire; // also cleans up the loot entities
	else
		self.think = sub_remove; // Dropped items remove after 30 seconds
	self.nextthink = time + 30;
};

// Spawn item chest
.float itemdrop_finished;
void(string itemname) CSEv_DropItem_s =
{
	// A dead or not-yet-logged-in player can't drop (same guard as CSEv_UseItem_s)
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (self.itemdrop_finished > time)
	{
		float remaining = self.itemdrop_finished - time;
		remaining = ceil(remaining);
		sprint(self, PRINT_HIGH, "You must wait ", ftos(remaining), " more seconds before dropping another item.\n");
		return;
	}

	// Can only drop what you own, otherwise items could be created from nothing
	if (!HasItem(self, itemname))
	{
		sprint(self, PRINT_HIGH, "You don't have any ", itemname, " to drop.\n");
		return;
	}

	// A married player can't drop their Wedding Band
	if (self.spouse != "" && itemname == MARRIAGE_BAND)
	{
		sprint(self, PRINT_HIGH, "You can't drop your Wedding Band while you're married.\n");
		return;
	}

	// An earned horse is yours alone (sh_mount.qc Mount_Earned): a drop
	// is a hand-off to whoever picks the chest up
	if (Mount_Earned(itemname))
	{
		sprint(self, PRINT_HIGH, "You can't drop a horse you earned. Nobody else could saddle it.\n");
		return;
	}

	float dropcount = 1; // regular drop count

	// special cases - example: scrap Arrows drop in bundles of 10
	if (!strcmp(itemname, "Scrap Arrow"))
	{
		float arrowcount = GetItemCount(self, "Scrap Arrow");

		if (arrowcount >= 10)
			dropcount = 10;
		else
			dropcount = arrowcount;
	}

	if (dropcount <= 0)
	{
		sprint(self, PRINT_HIGH, "You don't have any ", itemname, " to drop.\n");
		return;
	}

	makevectors(self.angles);

	entity itemchest = spawn();
	itemchest.owner = self;
	itemchest.movetype = MOVETYPE_TOSS;
	itemchest.solid = SOLID_TRIGGER;
	itemchest.classname = "item";
	itemchest.flags = FL_ITEM;
	itemchest.netname = itemname;
	itemchest.scale = 0.75;
	itemchest.angles_y = random() * 360;
	itemchest.modelflags = MF_ROTATE;
	itemchest.effects = 0; // no EF_BRIGHTLIGHT/DIMLIGHT glow: stacked drops = stacked dynamic lights

	itemchest.count = dropcount; // store the amount being dropped

	setmodel(itemchest, "models/chest.glb");
	setsize(itemchest, '-16 -16 -0', '16 16 16');
	setorigin(itemchest, self.origin);
	itemchest.velocity_z = 270;

	vector dir = normalize(v_forward);
	itemchest.velocity = itemchest.velocity + dir * random_range(100, 300);

	itemchest.think = itemchest_think;
	itemchest.nextthink = time + 1;
	Net_CullByDistance(itemchest); // not sent to clients further than tremor_sv_netcull_dist

	sound(self, CHAN_AUTO, "item/drop.wav", 1, ATTN_NORM);

	string eventlog_print = strcat("Dropped ", ftos(dropcount), " ", itemname, "\n");
	EventLog(self, eventlog_print);

	// Lantern check: only extinguish when the whole stack is gone
	if (!strcmp(itemname, "Lantern") && self.lantern && GetItemCount(self, itemname) - dropcount <= 0)
	{
		self.effects &= ~EF_BRIGHTLIGHT;
		self.lantern = FALSE;
	}

	// Remove number from inventory
	RemoveFromInventory(self, itemname, dropcount);

	self.itemdrop_finished = time + 1;
};

// Rings (2026-12-08): which ring slot a ring goes in. Item_EquipSlot lists every ring as EQUIP_RING1;
// equip_ring_choice is set only while CSEv_User_EquipRing_sf runs (the ring was dropped on one slot).
float equip_ring_choice; // 0 = pick: the first empty ring slot, Ring 1 when both are full
float(entity p) Player_RingSlot =
{
	if (equip_ring_choice == EQUIP_RING1 || equip_ring_choice == EQUIP_RING2)
		return equip_ring_choice;
	if (p.ring1name == "" || p.ring1name == "None")
		return EQUIP_RING1;
	if (p.ring2name == "" || p.ring2name == "None")
		return EQUIP_RING2;
	return EQUIP_RING1;
};

void(string itemname) CSEv_UseItem_s =
{
    if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
        return;

	// Shared one-second cooldown for main hand / off hand changes, checked before inventory or
	// item lookups so packet spam cannot repeatedly equip and unequip weapons.
	float equip_slot = Item_EquipSlot(itemname);
	if (equip_slot == EQUIP_MAINHAND || equip_slot == EQUIP_OFFHAND)
	{
		if (self.weapon_switch_finished > time)
			return;
	}

    if (!HasItem(self, itemname))
    {
        sprint(self, PRINT_HIGH, strcat("You don't have a ", itemname, "\n"));
        return;
    }

    // Block repeated Lantern requests before they can toggle, play sounds, or count as quest uses.
    if (itemname == "Lantern" && self.lantern_toggle_finished > time)
        return;

    // No drinking mid dodge / step dodge: the DRINK anistate overwrote the dodge clip (and the
    // dodge then cancelled the potion anyway). Refused before dispatch, so no quest credit either.
    if (self.dodge_finished > time)
    {
        if (itemname == "Health Potion" || itemname == "Mana Potion")
        {
            sprint(self, PRINT_HIGH, "You can't drink while dodging\n");
            return;
        }
    }

	// IMPORTANT: Capital letters are considered in itemname string!

	//
	// Consumables
	//
    if (itemname == "Health Potion")
		Player_UseItem(0, itemname);
    if (itemname == "Lantern")
		Player_UseItem(1, itemname);
    if (itemname == "Mana Potion")
		Player_UseItem(2, itemname);
	// Fish
	if (itemname == "Small Fish" || itemname == "River Trout" || itemname == "Mire Pike" || itemname == "Sunken Bass")
		Player_UseItem(4, itemname);
	if (itemname == "Grilled Fish")
		Player_UseItem(5, itemname);
	if (itemname == "Fish Stew")
		Player_UseItem(6, itemname);
	if (itemname == "Grilled Trout")
		Player_UseItem(7, itemname);
	if (itemname == "Mire Pike Stew")
		Player_UseItem(8, itemname);
	if (itemname == "Sunken Bass Feast")
		Player_UseItem(9, itemname);
	if (itemname == "Skyhall Banquet")
		Player_UseItem(10, itemname);
	if (itemname == "Anti-Venom")
		Player_UseItem(11, itemname);
	if (itemname == VAMP_ITEM_TONIC)
		Player_UseItem(12, itemname);
	if (itemname == VAMP_ITEM_WATER)
		Player_UseItem(13, itemname);
	if (itemname == VAMP_ITEM_BLOOD)
		Player_UseItem(14, itemname);
	if (Drink_Strength(itemname))
		Player_UseItem(15, itemname);
	if (Herb_PotionId(itemname))
		Player_UseItem(16, itemname);
	if (Mount_Kind(itemname) || Mount_Lesson(itemname))
		Mount_UseItem(itemname); // sv_mount.qc

	// Magic spells
	if (itemname == "Spell - Thorn" || itemname == "Spell - Light Heal" || itemname == "Spell - Levitate" || itemname == "Spell - Fireball" || itemname == "Spell - Light's Grace"
		|| itemname == "Spell - Aegis of Dawn" || itemname == "Spell - Transport" || Aura_Find(Hotbar_SpellName(itemname)))
		Player_UseItem(3, itemname);

	// Equippables: main hand, armor, off hand, helmet, greaves, cape, boots, shoulders, gloves, rings, necklace. The item -> slot list is shared with the
	// client's drag and drop (Item_EquipSlot, enums.qc).
	if (equip_slot == EQUIP_RING1)
		equip_slot = Player_RingSlot(self); // Ring 1 or Ring 2 (2026-12-08)
	if (equip_slot != EQUIP_NONE)
		Player_EquipItem(itemname, equip_slot);
	
	Quest_Event(self, "use", strtolower(itemname), 1);
};

// A ring dropped on one of the two ring slots (cl_hud.qc, 2026-12-08): which = 1 or 2.
// Otherwise the same as using it (all of CSEv_UseItem_s's checks).
void(string itemname, float which) CSEv_User_EquipRing_sf =
{
	if (Item_EquipSlot(itemname) != EQUIP_RING1)
		return; // not a ring

	if (which == 2)
		equip_ring_choice = EQUIP_RING2;
	else
		equip_ring_choice = EQUIP_RING1;
	CSEv_UseItem_s(itemname);
	equip_ring_choice = 0;
};

// called whenever we need to send player/client ONLY inventory data to CSQC.
// Full list (mode 0) only when the client has no valid delta baseline (login / transfer /
// character switch sets inv_full_resend, sv_player.qc) or when the delta would not be
// smaller than the full list. Otherwise a delta (mode 1) of the changed slots, including
// when the item count changed: the client reader (cl_main.qc CSQC_INVENTORY) sets its
// inv_count from the packet and applies each changed slot by index, so a shifted list
// (item added/removed) syncs as long as every differing slot is in the delta. Slots at
// or past the last sent count are always included: the client's stale tail contents
// there are not part of the baseline.
void(entity player) SendPlayerInventory =
{
    float i;
    float nchanged = 0;
    float delta_bytes = 0;
    float full_bytes = 0;

    if (!player.inv_full_resend)
    {
        for (i = 0; i < player.inv_count; i++)
        {
            // string + NUL + float count, in both forms
            full_bytes += strlen(player.inventory[i]) + 5;
            if (i >= player.last_inv_count || player.inventory[i] != player.last_inventory[i] || player.inventory_count[i] != player.last_inventory_count[i])
            {
                nchanged++;
                delta_bytes += strlen(player.inventory[i]) + 6; // + slot index byte
            }
        }
        // Packet headers: full = SVC + event + mode + count; delta adds the changed count.
        full_bytes += 4;
        delta_bytes += 5;

        // Nothing changed since the last send (e.g. reopening the inventory menu):
        // the client's copy is already exact, so send nothing at all.
        if (nchanged == 0 && player.inv_count == player.last_inv_count)
            return;
    }

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_INVENTORY);

	if (player.inv_full_resend || delta_bytes >= full_bytes)
	{
		WriteByte(MSG_MULTICAST, 0); // full list
		WriteByte(MSG_MULTICAST, player.inv_count);
		for (i = 0; i < player.inv_count; i++)
		{
			WriteString(MSG_MULTICAST, player.inventory[i]);
			WriteFloat(MSG_MULTICAST, player.inventory_count[i]);
		}
	}
	else
	{
		WriteByte(MSG_MULTICAST, 1); // delta: only the changed slots
		WriteByte(MSG_MULTICAST, player.inv_count);
		WriteByte(MSG_MULTICAST, nchanged);
		for (i = 0; i < player.inv_count; i++)
		{
			if (i >= player.last_inv_count || player.inventory[i] != player.last_inventory[i] || player.inventory_count[i] != player.last_inventory_count[i])
			{
				WriteByte(MSG_MULTICAST, i);
				WriteString(MSG_MULTICAST, player.inventory[i]);
				WriteFloat(MSG_MULTICAST, player.inventory_count[i]);
			}
		}
	}
	multicast(self.origin, MULTICAST_ONE_R);

	// Remember what the client has now, so the next send is a delta against it
	for (i = 0; i < player.inv_count; i++)
	{
		player.last_inventory[i] = player.inventory[i];
		player.last_inventory_count[i] = player.inventory_count[i];
	}
	player.last_inv_count = player.inv_count;
	player.inv_full_resend = FALSE;
};

// called whenever we need to send inventory data to CSQC from an NPC ONLY
void(entity targ, entity client) SendNPCInventory =
{
	if (client.classname != "player")
		return;

	float i = 0, k, n, bytes;

	// As many packets as it takes: one reliable message may not be longer than about 1200 bytes, or the client is dropped
	do
	{
		bytes = 0;
		for (n = 0; i + n < targ.inv_count; n++)
		{
			bytes += strlen(targ.inventory[i + n]) + 5; // string + NUL + float
			if (bytes > NET_MESSAGE_MAX)
				break;
		}
		msg_entity = client;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_INVENTORY_NPC);
		WriteByte(MSG_MULTICAST, i); // first line of this packet
		WriteByte(MSG_MULTICAST, n);
		for (k = 0; k < n; k++)
		{
			WriteString(MSG_MULTICAST, targ.inventory[i + k]);
			WriteFloat(MSG_MULTICAST, targ.inventory_count[i + k]);
		}
		multicast(self.origin, MULTICAST_ONE_R);
		i += n;
	} while (i < targ.inv_count && n > 0);
};

// How many of a pile of loot this player can take: potions up to what they can carry, anything else all of it.
// (Until 2026-12-27 a pile bigger than the room left was refused whole, so the 3-5 potions of a boss could never be picked up.)
float(entity player, string item, float amount) Loot_Fits =
{
	if (item != "Health Potion" && item != "Mana Potion")
		return amount;
	return bound(0, Potion_Cap(player.potion_shards) - GetItemCount(player, item), amount);
};

void() Item_Touch =
{
    if (other.classname != "player" || !other.loggedin)
        return;

    // Cooldown for items that couldn't be picked up, touch runs every frame and would spam the console
    if (self.stagger_finished > time)
        return;

	// =========================
	// MONSTER LOOT CHEST
	// =========================
	if (self.lootmode)
	{
		entity e = find(world, classname, "chestloot");
		entity e_next;
		float all_collected = TRUE;
		float inventory_full = FALSE;

		while (e)
		{
			e_next = find(e, classname, "chestloot"); // before e can be removed below
			if (e.owner == self)
			{
				float amount;

				amount = e.loot_amount;

				if (amount <= 0)
					amount = 1;

				// Potions: only as many as fit, the rest stays in the chest
				float fits = Loot_Fits(other, e.netname, amount);
				if (fits > 0)
				{
					if (AddToInventory(other, e.netname, fits))
					{
						string eventlog_print = strcat("Acquired ", ftos(fits), " ", e.netname, "\n");
						EventLog(other, eventlog_print);
						sound(other, CHAN_AUTO, "item/get.wav", 1, ATTN_NORM);
						Save_MarkInventory(other); // written within SAVE_DEFER_TIME, see sv_customdefs.qc
						if (fits < amount)
						{
							e.loot_amount = amount - fits;
							all_collected = FALSE;
						}
						else
							remove(e);
					}
					else
					{
						inventory_full = TRUE;
						all_collected = FALSE;
					}
				}
				else
				{
					sprint(other, PRINT_HIGH, sprintf("You can only hold %g %ss.\n", Potion_Cap(other.potion_shards), e.netname));
					all_collected = FALSE;
				}
			}

			e = e_next;
		}

		if (all_collected)
			remove(self);
		else
		{
			if (inventory_full)
				sprint(other, PRINT_HIGH, "Your inventory is full.\n");
			self.stagger_finished = time + 3;
		}
		return;
	}

    if (self.stagger_finished > time) // prevent console spam on items that cannot be picked up
        return;

    float check;
    float h;

    // Only allow 1 hatchet per player
    if (self.netname == "Hatchet" && (HasItem(other, "Hatchet") || other.main_hand == "Hatchet"))
    {
        sprint(other, PRINT_HIGH, "You can only carry one Hatchet.\n");
        self.stagger_finished = time + 3;
        return;
    }
    // Only allow 1 mining pick per player
    if (self.netname == "Mining Pick" && (HasItem(other, "Mining Pick") || other.main_hand == "Mining Pick"))
    {
        sprint(other, PRINT_HIGH, "You can only carry one Mining Pick.\n");
        self.stagger_finished = time + 3;
        return;
    }

    // Try adding the item first
    amount = self.count;
    if (amount <= 0)
        amount = 1;

    check = TRUE;

    // Only enforce potion limits if the item being picked up IS a potion
    // This must happen BEFORE adding to the inventory, otherwise the potion is added even though the pickup is refused
    if (!strcmp(self.netname, "Health Potion") || !strcmp(self.netname, "Mana Potion"))
    {
        if (HasItem(other, self.netname))
        {
            h = GetItemCount(other, self.netname);

            if (h + amount > Potion_Cap(other.potion_shards))
                check = FALSE;
        }
    }

    if (check)
        check = AddToInventory(other, self.netname, amount);

    if (check) // player can grab item
    {
        amount = self.count;
        if (amount <= 0)
            amount = 1;

        eventlog_print = strcat("Acquired ", ftos(amount), " ", self.netname, "\n");
        EventLog(other, eventlog_print);

        sound(other, CHAN_AUTO, "item/get.wav", 1, ATTN_NORM);

        Save_MarkInventory(other); // written within SAVE_DEFER_TIME, see sv_customdefs.qc
        remove(self);
    }
    else if (self.stagger_finished < time)
    {
        sprint(other, PRINT_HIGH, "Cannot hold item: ", self.netname, "\n");
        self.stagger_finished = time + 3;
    }
};
