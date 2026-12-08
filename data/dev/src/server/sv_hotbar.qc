//
// Hotbar (2026-12-04): 10 quick slots bound to items or spells, like a WoW action bar
//
// The bindings live on the player (sv_customdefs.qc) and are saved with the character in a [HOTBAR]
// section (sv_saveload.qc). The client only sends slot numbers: what a slot does is always taken from
// the server's copy, and a slot only does what the inventory "Use" / magic screen "Equip" buttons can do.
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
	}
	p.hotbar_dirty = TRUE;
	p.hotbar_save_pending = FALSE;
};

// Send the whole bar to its owner. Item slots carry the current inventory count, so the client can
// show stack sizes and grey out items that ran out. Called from PlayerPreThink when hotbar_dirty is set.
void(entity p) Hotbar_Send =
{
	float i;

	if (!Net_IsClient(p))
		return;

	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_HOTBAR);

	for (i = 0; i < HOTBAR_SLOTS; i++)
	{
		WriteByte(MSG_MULTICAST, p.hotbar_type[i]);
		if (p.hotbar_type[i] != HOTBAR_EMPTY)
			WriteString(MSG_MULTICAST, p.hotbar_name[i]);
		if (p.hotbar_type[i] == HOTBAR_ITEM)
			WriteFloat(MSG_MULTICAST, GetItemCount(p, p.hotbar_name[i]));
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Bind (or clear, type HOTBAR_EMPTY) a slot. Sent by the inventory / magic screens (cl_hotbar.qc).
// slot: 0-9. Items must be in the inventory or equipped, spells must be known.
void(float slot, float type, string name) CSEv_HotbarSet_ffs =
{
	if (self.classname != "player" || !self.loggedin)
		return;

	// Always answer with the real bar: the client shows a change right away, so a refused one must revert there
	self.hotbar_dirty = TRUE;

	if (slot < 0 || slot >= HOTBAR_SLOTS || slot != floor(slot))
		return;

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

// Use a slot: key 1-0 ("hotbar N" command) or a click on the bar. slot: 0-9.
void(float slot) CSEv_HotbarUse_f =
{
	string name;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag != DEAD_NO)
		return;

	if (slot < 0 || slot >= HOTBAR_SLOTS || slot != floor(slot))
		return;

	if (!Hotbar_MenuAllows(self.menu)) // not while talking to an NPC, trading or banking
		return;

	// Each use can open item files (equipping), so don't let a flood of events through
	if (self.hotbar_next_use > time)
		return;
	self.hotbar_next_use = time + 0.1;

	name = self.hotbar_name[slot];

	if (self.hotbar_type[slot] == HOTBAR_ITEM)
	{
		if (!HasItem(self, name))
		{
			// Already holding / wearing it: nothing to do. Otherwise it ran out.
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
