// Horses: getting on, staying on, getting off (2026-12-29). Rules and numbers: sh_mount.qc.
//
//   Mount_UseItem    (CSEv_UseItem_s, sv_inventory.qc) a horse or a riding lesson was used
//   Mount_Dismount   first thing in every attack, cast, dodge and crouch event: TRUE = was riding, that key press only got him off
//   Mount_Think      (PlayerPreThink, after maxspeed is set) speed, and everything that ends the ride

// .mount: kind of horse under the player, 0 = on foot, networked in the flags (Player_NetFlags). .riding: lessons taken, 0..2, saved (sv_defs.qc)
.float mount_wait;   // not again before
.float mount_health; // health last frame: getting hurt throws you off
.float mount_roof;   // next look at the ceiling, and at the bags
.string mount_item;  // the item he sits on

// Towns (2027-01-01): horses auto-dismount in town and cannot be mounted
// there (Town_Name, sv_triggers.qc), except at Harlan's stable outside
// Elderfen's north gate (Harlan -1500 -850 in stable.ent, the rail drawn
// at -1330 -905 in cl_mount.qc): mounting at the stable must never be
// instantly undone, and the radius covers the yard and the gate road.
#define MOUNT_STABLE_ORG '-1415 -878 0'
#define MOUNT_STABLE_RADIUS 512

string(entity p) Mount_Town =
{
	vector d;

	d = p.origin - MOUNT_STABLE_ORG;
	d_z = 0;
	if (vlen(d) < MOUNT_STABLE_RADIUS)
		return "";
	return Town_Name(p);
};

float(entity p) Mount_Room =
{
	traceline(p.origin + '0 0 40', p.origin + [0, 0, MOUNT_HEADROOM], TRUE, p);
	return (trace_fraction == 1 && !trace_startsolid);
};

void(entity p) Mount_Off =
{
	vector v;

	if (!p.mount)
		return;
	p.mount = 0;
	p.mount_wait = time + 1.5;
	v = p.velocity;
	v_z = 0;
	if (vlen(v) > 200) // on his own feet
	{
		v = normalize(v) * 200;
		v_z = p.velocity_z;
		p.velocity = v;
	}
};

float(entity p) Mount_Dismount =
{
	if (!p.mount)
		return FALSE;
	Mount_Off(p);
	return TRUE;
};

string(entity p) Mount_Refusal =
{
	if (!p.riding)
		return "You can't ride yet. Harlan, at the stable in Elderfen, gives lessons.";
	if (Stk_NormMap(mapname) != TRANSPORT_MAP)
		return "You can't ride in here.";
	if (Mount_Town(p) != "")
		return "You can't mount in town. Lead your horse out first.";
	if (p.incombat || p.incombat_finished > time)
		return "You can't mount in combat.";
	if (p.spar_with != world || p.playtest)
		return "You can't ride now.";
	if (p.stk_xfer_deadline || p.cluster_transferring > time)
		return "You can't ride now.";
	if (p.bonfire)
		return "Stand up first.";
	if (p.waterlevel > 1)
		return "Your horse won't come into deep water.";
	if (WG_Active())
		return "No horses on the battlefield.";
	if (p.climbing || p.levitate_finished > time || !((p.flags & FL_ONGROUND) || p.pm_sliding))
		return "You need firm ground under your feet.";
	if (!Mount_Room(p))
		return "There is no room for a horse here.";
	return "";
};

// Anything that doesn't go with riding
float(entity p) Mount_Busy =
{
	if (p.melee_finished > time || p.cast_finished > time || p.dodge_finished > time || p.stagger_finished > time)
		return TRUE;
	if (p.fishcast_finished > time || p.fishing_finished > time || p.spellani_finished > time || p.potion_use_finished > time)
		return TRUE;
	if (p.blocking || p.crouch || p.climbing || p.bonfire)
		return TRUE;
	return (p.anistate == ANISTATE_SIT || Is_Emote(p.anistate));
};

void(string item) Mount_UseItem = // self = player, has the item
{
	float kind, lesson = Mount_Lesson(item);
	string why;

	if (lesson)
	{
		if (self.level < (lesson == 2 ? MOUNT_LEVEL2 : MOUNT_LEVEL1))
		{
			EventLog(self, sprintf("^1You must be level %g for that.", (lesson == 2) ? MOUNT_LEVEL2 : MOUNT_LEVEL1));
			return;
		}
		if (self.riding >= lesson)
		{
			EventLog(self, "^1You know all that already.");
			return;
		}
		if (self.riding < lesson - 1)
		{
			EventLog(self, "^1Take the first Riding Lesson before this one.");
			return;
		}
		self.riding = lesson;
		RemoveFromInventory(self, item, 1);
		Save_MarkInventory(self);
		Client_PlaySound(self, "learnspell.wav");
		if (lesson == 2)
			EventLog(self, "^5Riding:^2 your horse runs faster from now on");
		else
			EventLog(self, "^5Riding:^2 you can ride a horse now. Use the horse in your inventory to mount.");
		CSEv_Player_SaveChar(self, 1);
		return;
	}

	kind = Mount_Kind(item);
	if (!kind)
		return;
	if (self.mount)
	{
		Mount_Off(self);
		return;
	}
	if (self.mount_wait > time || self.menu == MENU_DIALOGUE || self.menu == MENU_BUYSELL)
		return;
	why = Mount_Refusal(self);
	if (why != "")
	{
		EventLog(self, strcat("^1", why));
		return;
	}
	if (Mount_Busy(self))
		return;
	self.mount = kind;
	self.mount_item = Mount_Item(kind);
	self.mount_wait = time + 0.5;
	self.mount_health = self.health;
	self.mount_roof = 0;
	if (self.menu != MENU_OFF)
		CSEv_ShutDownMenus(); // out of the inventory, into the saddle
	sound(self, CHAN_AUTO, (random() < 0.5) ? "horse/neigh0.wav" : "horse/neigh1.wav", 0.95, ATTN_NORM); // summon neigh up (clips also +4dB/brighter)
};

void() Mount_Think =
{
	if (!self.mount)
		return;
	if (self.health <= 0 || self.deadflag != DEAD_NO || !self.loggedin)
	{
		Mount_Off(self);
		return;
	}
	if (self.health < self.mount_health - 0.5 && self.health < self.max_health - 0.5) // (at full health: only the most he can have went down, armor off)
	{
		Mount_Off(self);
		EventLog(self, "^1You are thrown from the saddle!");
		sound(self, CHAN_AUTO, "horse/neigh1.wav", 0.5, ATTN_NORM); // thrown: vol down to offset hotter clip, absolute level unchanged (approved)
		return;
	}
	self.mount_health = self.health;
	if (Mount_Busy(self) || self.waterlevel > 1 || self.levitate_finished > time || self.spar_with != world)
	{
		Mount_Off(self);
		return;
	}
	if (self.mount_roof < time)
	{
		self.mount_roof = time + 0.2;
		if (Mount_Town(self) != "") // rode into town: off, once, privately
		{
			Mount_Off(self);
			EventLog(self, "You dismount in town.");
			return;
		}
		if (!HasItem(self, self.mount_item)) // sold, traded or put in the bank
		{
			Mount_Off(self);
			return;
		}
		if (!Mount_Room(self))
		{
			Mount_Off(self);
			EventLog(self, "Too low for a rider");
			return;
		}
	}
	if (self.maxspeed > 100) // a window that holds the player still holds the horse too
		self.maxspeed = (self.riding >= 2) ? MOUNT_SPEED2 : MOUNT_SPEED1;
};
