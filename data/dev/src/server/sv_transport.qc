// Transport (2026-12-29): the spell that takes you back to town, or to the last bonfire you rested at. Numbers and the list of fires: sh_transport.qc.
//
//   cast key (CSEv_DoAttack_Magic_v, sv_magic.qc) -> Transport_Open: checks, then the choice window (client/cl_transport.qc)
//   CSEv_Transport_f: the choice, all checks again, the cast starts (cast_finished, like the other spells)
//   Transport_Think: every frame of the cast, anything that must break it does
//   Transport_Finish (Magic postthink): last checks, mana, cooldown, off you go
//
// The last fire and the cooldown are saved with /stuck's bonfire in chr/<name>.stk (sv_stuck.qc). From another map it is the same
// map change that /stuck and a death use: Stk_Arrive finishes it over there, a change that never happens gives mana and cooldown back.
// Leaving a dungeon this way is fine (out of combat only). Dracula's hall lets nobody go.

#define TRANSPORT_MOVE 24 // units from where the cast began that break it

.float tpt_slot;  // where the running cast goes
.vector tpt_org;  // where it began
.float tpt_glow;  // next glow

// The last fire p rested at, as an index into Fire_Table. -1: none, or one that isn't listed (the castle's hearth)
float(entity p) Transport_Last =
{
	float i, d, best = -1, bestd = 400;

	if (p.stk_bmap == "")
		return -1;
	if (Stk_NormMap(p.stk_bmap) != TRANSPORT_MAP)
		return -1;
	for (i = 0; i < TRANSPORT_FIRES; i++)
	{
		d = vlen(Fire_Table[i].org - p.stk_borg);
		if (d < bestd)
		{
			bestd = d;
			best = i;
		}
	}
	return best;
};

// Town, or their own last fire
float(entity p, float slot) Transport_MayGo =
{
	if (slot == TRANSPORT_TOWN)
		return TRUE;
	return (slot == Transport_Last(p));
};

float(entity p) Transport_HasSpell =
{
	float i;
	for (i = 0; i < p.spell_count; i++)
		if (Hotbar_SpellName(p.spell[i]) == TRANSPORT_NAME)
			return TRUE;
	return FALSE;
};

float(entity p) Transport_CooldownLeft =
{
	float elapsed;

	if (!p.tpt_day)
		return 0;
	Quest_UpdateNow();
	elapsed = (quest_now_day - p.tpt_day) * 86400 + (quest_now_sec - p.tpt_sec);
	if (elapsed < 0 || elapsed >= TRANSPORT_COOLDOWN) // a clock that went back doesn't lock it
		return 0;
	return TRANSPORT_COOLDOWN - elapsed;
};

// Why p can't use it now, "" = can. Checked when the window opens, when the cast starts and when it ends.
string(entity p) Transport_Refusal =
{
	float left;

	if (p.incombat || p.incombat_finished > time)
		return "You can't use Transport in combat.";
	if (p.spar_with != world)
		return "You can't use Transport during a spar.";
	if (p.playtest || WG_Active())
		return "You can't use Transport here.";
	if (p.stk_xfer_deadline || p.cluster_transferring > time)
		return "You are already on your way.";
	if (Stk_NormMap(mapname) == "castle")
	{
		if (Drac_Inside(p.origin, -30))
			return "Something in this hall holds you here.";
	}
	if (p.bonfire)
		return "Stand up first.";
	if (p.climbing || p.levitate_finished > time || p.waterlevel > 1)
		return "You need firm ground under your feet.";
	if (!((p.flags & FL_ONGROUND) || p.pm_sliding))
		return "You need firm ground under your feet.";
	left = Transport_CooldownLeft(p);
	if (left > 0)
		return sprintf("Transport is ready again in %s.", Played_FormatDuration(left));
	if (p.mana < TRANSPORT_MANA)
		return "Not enough mana!";
	return "";
};

float(entity p) Transport_Ok =
{
	string why = Transport_Refusal(p);
	if (why == "")
		return TRUE;
	EventLog(p, strcat("^1", why, "\n"));
	return FALSE;
};

// The cast key with Transport ready
void() Transport_Open =
{
	float last;

	if (self.menu != MENU_OFF)
		return;
	self.cancast_finished = time + 0.5; // a held or hammered key
	if (!self.stk_loaded)
		return;
	if (!Transport_Ok(self))
		return;
	last = Transport_Last(self);
	if (last == TRANSPORT_TOWN)
		last = -1; // the same place twice

	msg_entity = self;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_TRANSPORT);
	WriteByte(MSG_MULTICAST, last + 1);
	multicast('0 0 0', MULTICAST_ONE_R);

	self.menu = MENU_TRANSPORT;
	Client_PlaySound(self, "menu/menu_next.wav");
};

// A bonfire was chosen
void(float slot) CSEv_Transport_f =
{
	if (!Social_CanAct(self))
		return;
	if (self.menu != MENU_TRANSPORT)
		return;
	if (self.health <= 0 || self.deadflag != DEAD_NO)
		return;
	if (slot != floor(slot) || slot < 0 || slot >= TRANSPORT_FIRES)
		return;
	self.menu = MENU_OFF;

	if (!self.stk_loaded || self.spell_equipped != TRANSPORT_NAME)
		return;
	if (!Transport_HasSpell(self))
		return;
	if (self.cast_finished > time || self.cast_finished_spell != "" || self.cancast_finished > time)
		return;
	if (self.dodge_finished > time || self.melee_finished > time || self.stagger_finished > time || self.potion_use_finished > time)
		return;
	if (self.fishcast_finished > time || self.fishing_finished > time || self.spellani_finished > time)
		return;
	if (!Transport_MayGo(self, slot))
		return;
	if (!Transport_Ok(self))
		return;

	self.tpt_slot = slot;
	self.tpt_org = self.origin;
	self.tpt_glow = 0;
	self.cast_finished_spell = TRANSPORT_NAME;
	self.cast_finished = time + TRANSPORT_CAST_TIME;
	EventLog(self, sprintf("^6You reach for the fire of ^5%s^6. Stand still.\n", Fire_Table[slot].name));
};

void(entity p) Transport_Break =
{
	p.cast_finished_spell = "";
	p.cast_finished = time;
	if (p.anistate == ANISTATE_CASTING)
		p.anistate = ANISTATE_NONE;
	EventLog(p, "^1Transport was interrupted!\n");
};

// Every frame (Stuck_Think)
void(entity p) Transport_Think =
{
	if (p.cast_finished_spell != TRANSPORT_NAME)
		return;
	if (p.health <= 0 || p.deadflag != DEAD_NO)
		return; // the death handler clears casts
	if (p.incombat || p.incombat_finished > time || p.spar_with != world || p.bonfire || vlen(p.origin - p.tpt_org) > TRANSPORT_MOVE)
	{
		Transport_Break(p);
		return;
	}
	if (p.tpt_glow < time)
	{
		p.tpt_glow = time + 0.7;
		pointparticles(PART_TRANSPORT_CAST, p.origin - '0 0 20'); // (Levitate's burst blinded whoever stood still in it)
	}
};

// Put p beside fire slot of this map, facing it. FALSE: no room anywhere near.
float(entity p, float slot) Transport_Place =
{
	entity fire;
	vector org, dir, cand;
	float r, dz, i, ang;
	string firezone;

	org = Fire_Table[slot].org;
	for (fire = world; (fire = find(fire, classname, "set_bonfire")); )
	{
		if (vlen(fire.origin - org) < 300)
		{
			org = fire.origin; // it may stand a little off the listed place
			break;
		}
	}
	// A fire in a safe town must land you in that town: the Harrow Inn
	// fire stands 440 from The Last Candle's centre (radius 460), so an
	// unconstrained ring up to 264 out could set a traveller down in the
	// Harrow wilderness, pvp-flagged, beside the inn they paid to reach.
	firezone = CoordZone_At(org);
	if (!Zone_IsSafeCoord(firezone))
		firezone = "";

	// rings well clear of the flames, level ground first
	for (dz = 16; dz <= 144; dz += 32)
	{
		for (r = 72; r <= 264; r += 24)
		{
			for (i = 0; i < 12; i++)
			{
				ang = i * 30 * 0.0174533;
				dir = [cos(ang), sin(ang), 0];
				cand = org + dir * r;
				cand_z = org_z + dz;
				if (!Stk_TrySpot(p, cand))
					continue;
				if (firezone != "")
					if (CoordZone_At(stk_dest) != firezone)
						continue;
				Stk_MoveTo(p, stk_dest);
				p.oldorigin = stk_dest;
				p.pm_sliding = FALSE;
				p.angles = [0, ang * 57.29578 + 180, 0];
				p.fixangle = TRUE;
				pointparticles(PART_TELEPORT, stk_dest);
				pointsound(stk_dest, "magic/levitateend.wav", 1, ATTN_NORM);
				EventLog(p, sprintf("^6You step out beside the fire of ^5%s^6.\n", Fire_Table[slot].name));
				return TRUE;
			}
		}
	}
	return FALSE;
};

// The cast is over (Magic postthink, sv_magic.qc): self is the caster, alive and logged in
void() Transport_Finish =
{
	float slot = self.tpt_slot;
	vector from = self.origin;

	self.cast_finished_spell = "";
	self.anistate = ANISTATE_NONE;
	if (vlen(self.origin - self.tpt_org) > TRANSPORT_MOVE)
	{
		Transport_Break(self);
		return;
	}
	if (!Transport_Ok(self))
		return;
	if (!Transport_MayGo(self, slot))
		return;

	if (Stk_NormMap(mapname) == TRANSPORT_MAP)
	{
		if (!Transport_Place(self, slot))
		{
			EventLog(self, "^1There is no room at that bonfire right now.\n");
			return;
		}
		pointparticles(PART_TELEPORT, from);
		pointsound(from, "magic/levitate.wav", 1, ATTN_NORM);
		self.mana -= TRANSPORT_MANA;
		Quest_UpdateNow();
		self.tpt_day = quest_now_day;
		self.tpt_sec = quest_now_sec;
		Stk_Save(self);
		CSEv_Player_SaveChar(self, 1); // the new place, like the spouse teleport
		return;
	}

	// another map
	pointparticles(PART_TELEPORT, from);
	pointsound(from, "magic/levitate.wav", 1, ATTN_NORM);
	self.mana -= TRANSPORT_MANA;
	Quest_UpdateNow();
	self.tpt_day = self.stk_arrive_day = quest_now_day;
	self.tpt_sec = self.stk_arrive_sec = quest_now_sec;
	self.stk_arrive = TRANSPORT_MAP;
	self.stk_arrive_respawn = FALSE;
	self.stk_arrive_fire = slot + 1;
	self.stk_xfer_deadline = time + STK_XFER_WAIT;
	Stk_Save(self); // before the change: the other map reads it
	clustertransfer(self, strcat(":", TRANSPORT_MAP));
};
