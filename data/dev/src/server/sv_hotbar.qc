//
// Hotbar (2026-12-04): 22 quick slots bound to items or spells, like a WoW action bar
//
// The bindings live on the player (sv_customdefs.qc) and are saved with the character in a [HOTBAR]
// section (sv_saveload.qc). The client only sends slot numbers: what a slot does is always taken from
// the server's copy, and a slot only does what the inventory "Use" / magic screen "Equip" buttons can do.
// An equipped weapon / armor slot toggles: pressing it again unequips the item (Hotbar_Unequip),
// with a one second per-slot cooldown (HOTBAR_USE_COOLDOWN).
//
// CSQC side: cl_hotbar.qc. Shared constants: enums.qc.
//

// The player is holding / wearing this item (equipping moves an item out of the inventory)
float(entity p, string itemname) Hotbar_IsEquipped =
{
	if (itemname == "" || itemname == "None" || itemname == "Unarmed" || itemname == "Empty")
		return FALSE;

	return (p.main_hand == itemname || p.off_hand == itemname || p.armorname == itemname || p.helmetname == itemname || p.greavesname == itemname || p.capename == itemname || p.bootsname == itemname || p.shouldersname == itemname || p.glovesname == itemname
		|| p.ring1name == itemname || p.ring2name == itemname || p.necklacename == itemname);
};

// Pressing the slot again takes this item off. The starter armor has nothing under it and arrows are
// consumed rather than returned (CSEv_User_UnequipMainhand_, sv_items.qc), so neither is a toggle.
float(entity p, string itemname) Hotbar_TogglesUnequip =
{
	if (itemname == "" || itemname == "Plain Clothes")
		return FALSE;
	if (strstrofs(string_tolower(itemname), "arrow", 0) != -1)
		return FALSE;
	return Hotbar_IsEquipped(p, itemname);
};

// Take off whatever this slot holds. self is the player (the CSEv_HotbarUse_f caller), so the
// CSEv_User_Unequip* handlers can run unchanged. Returns FALSE when it was not equipped.
float(string itemname) Hotbar_Unequip =
{
	if (itemname == "")
		return FALSE;

	if (self.main_hand == itemname)
	{
		CSEv_User_UnequipMainhand_();
		return TRUE;
	}
	if (self.off_hand == itemname)
	{
		CSEv_User_UnequipOffhand_();
		return TRUE;
	}
	if (self.armorname == itemname)
	{
		CSEv_User_UnequipArmor_();
		return TRUE;
	}
	if (self.helmetname == itemname)
	{
		CSEv_User_UnequipHelmet_();
		return TRUE;
	}
	if (self.greavesname == itemname)
	{
		CSEv_User_UnequipGreaves_();
		return TRUE;
	}
	if (self.capename == itemname)
	{
		CSEv_User_UnequipCape_();
		return TRUE;
	}
	if (self.bootsname == itemname)
	{
		CSEv_User_UnequipBoots_();
		return TRUE;
	}
	if (self.shouldersname == itemname)
	{
		CSEv_User_UnequipShoulders_();
		return TRUE;
	}
	if (self.glovesname == itemname)
	{
		CSEv_User_UnequipGloves_();
		return TRUE;
	}
	// Both rings can be the same item: the first one comes off, the next press takes the second
	if (self.ring1name == itemname)
	{
		CSEv_User_UnequipRing1_();
		return TRUE;
	}
	if (self.ring2name == itemname)
	{
		CSEv_User_UnequipRing2_();
		return TRUE;
	}
	if (self.necklacename == itemname)
	{
		CSEv_User_UnequipNecklace_();
		return TRUE;
	}
	return FALSE;
};

// The player has learned this spell (name without the "Spell - " prefix)
float(entity p, string spellname) Hotbar_KnowsSpell =
{
	float i;

	if (spellname == "" || spellname == "None")
		return FALSE;

	for (i = 0; i < p.spell_count; i++)
	{
		if (RemoveSpellPrefix(p.spell[i]) == spellname)
			return TRUE;
	}
	return FALSE;
};

// Empty every slot (new character, client slot freed)
void(entity p) Hotbar_Clear =
{
	float i;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		p.hotbar_type[i] = HOTBAR_EMPTY;
		p.hotbar_name[i] = "";
		p.hotbar_slot_next[i] = 0; // a reused client slot starts with no equipment cooldown
	}
	p.hotbar_sent = FALSE;
	p.hotbar_dirty = TRUE;
	p.hotbar_save_pending = FALSE;
};

// Send the bar to its owner: all of it once, then only the slots that changed (every arrow shot changes a count, and the
// whole bar is up to half a kilobyte, reliable). Item slots carry the current inventory count, so the client can show stack
// sizes and grey out items that ran out. Called from PlayerPreThink when hotbar_dirty is set.
// CSQC_HOTBAR: byte slots, then per slot: byte slot, byte type, [string name], [float count for items]
void(entity p) Hotbar_Send =
{
	float i, n = 0;
	float change[HOTBAR_SLOTS];
	float count[HOTBAR_SLOTS];

	if (!Net_IsClient(p))
		return;

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		count[i] = (p.hotbar_type[i] == HOTBAR_ITEM) ? GetItemCount(p, p.hotbar_name[i]) : 0;
		change[i] = (!p.hotbar_sent || p.hotbar_type[i] != p.hotbar_sent_type[i] || p.hotbar_name[i] != p.hotbar_sent_name[i] || count[i] != p.hotbar_sent_count[i]);
		if (change[i])
			n++;
	}
	p.hotbar_sent = TRUE;
	if (!n)
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_HOTBAR);
	WriteByte(MSG_MULTICAST, n);
	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		if (!change[i])
			continue;
		p.hotbar_sent_type[i] = p.hotbar_type[i];
		p.hotbar_sent_name[i] = p.hotbar_name[i];
		p.hotbar_sent_count[i] = count[i];
		WriteByte(MSG_MULTICAST, i);
		WriteByte(MSG_MULTICAST, p.hotbar_type[i]);
		if (p.hotbar_type[i] != HOTBAR_EMPTY)
			WriteString(MSG_MULTICAST, p.hotbar_name[i]);
		if (p.hotbar_type[i] == HOTBAR_ITEM)
			WriteFloat(MSG_MULTICAST, count[i]);
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Bind (or clear, type HOTBAR_EMPTY) a slot. Sent by the inventory / magic screens (cl_hotbar.qc).
// slot: 0-21. Items must be in the inventory or equipped, spells must be known.
void(float slot, float type, string name) CSEv_HotbarSet_ffs =
{
	if (self.classname != "player" || !self.loggedin)
		return;

	// Always answer with the real bar: the client shows a change right away, so a refused one must revert there
	self.hotbar_dirty = TRUE;

	if (slot < 0 || slot >= HOTBAR_SLOTS || slot != floor(slot))
		return;
	self.hotbar_sent_type[slot] = -1; // whatever comes of it, this slot is sent again

	if (type == HOTBAR_EMPTY)
	{
		if (self.hotbar_type[slot] == HOTBAR_EMPTY)
			return;

		self.hotbar_type[slot] = HOTBAR_EMPTY;
		self.hotbar_name[slot] = "";
		Save_MarkHotbar(self);
		Client_PlaySound(self, "menu/menu_close.wav");
		return;
	}

	if (type == HOTBAR_ITEM)
	{
		if (!HasItem(self, name) && !Hotbar_IsEquipped(self, name))
		{
			sprint(self, PRINT_HIGH, "You don't have a ", name, "\n");
			return;
		}
	}
	else if (type == HOTBAR_SPELL)
	{
		name = RemoveSpellPrefix(name);
		if (!Hotbar_KnowsSpell(self, name))
		{
			sprint(self, PRINT_HIGH, "You have not learned that spell\n");
			return;
		}
	}
	else
		return; // unknown type

	self.hotbar_type[slot] = type;
	self.hotbar_name[slot] = name;
	Save_MarkHotbar(self);
	Client_PlaySound(self, "menu/menu_next.wav");
};

// Use a slot: key 1-0 ("hotbar N" command) or a click on the bar. slot: 0-21.
void(float slot) CSEv_HotbarUse_f =
{
	string name;
	float equip_slot;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag != DEAD_NO)
		return;

	if (slot < 0 || slot >= HOTBAR_SLOTS || slot != floor(slot))
		return;

	if (!Hotbar_MenuAllows(self.menu)) // not while talking to an NPC, trading or banking
		return;

	name = self.hotbar_name[slot];

	// Each use can open item files (equipping), so don't let a flood of events through
	if (self.hotbar_next_use > time)
		return;
	self.hotbar_next_use = time + 0.1;

	// Equipment: the same slot toggles, so one second per slot. This is what stops a double-tap (or
	// a held key) from equipping and instantly unequipping again.
	equip_slot = EQUIP_NONE;
	if (self.hotbar_type[slot] == HOTBAR_ITEM)
		equip_slot = Item_EquipSlot(name);
	if (equip_slot != EQUIP_NONE)
	{
		if (self.hotbar_slot_next[slot] > time)
			return;
		self.hotbar_slot_next[slot] = time + HOTBAR_USE_COOLDOWN;
	}

	if (self.hotbar_type[slot] == HOTBAR_ITEM)
	{
		// Already holding / wearing it: the second press takes it off (checked before the inventory:
		// equipping moved the item out of the inventory)
		if (Hotbar_TogglesUnequip(self, name))
		{
			Hotbar_Unequip(name);
			return;
		}

		if (!HasItem(self, name))
		{
			// Equipped but not a toggle (starter armor, ammo): nothing to do. Otherwise it ran out.
			if (!Hotbar_IsEquipped(self, name))
				sprint(self, PRINT_HIGH, "You don't have any ", name, " left\n");
			return;
		}
		CSEv_UseItem_s(name); // same as the inventory "Use" button
	}
	else if (self.hotbar_type[slot] == HOTBAR_SPELL)
	{
		if (self.spell_equipped == name) // already memorized, don't replay the sound / message
			return;
		CSEv_EquipSpell_s(name); // same as the magic screen "Equip" button, checks the spell is known
	}
};
