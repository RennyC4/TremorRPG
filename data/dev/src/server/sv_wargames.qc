//
// War Games (2026-12-29): the queue, the battle, the bots. Numbers: sh_wargames.qc. Window and score: client/cl_wargames.qc.
//
// THE QUEUE lives on the overworld, where everybody who can join is. A battle is a map of its own on a node of its own:
//   queue -> "your battle is ready" -> Enter: the spot is written to chr/<name>.stk (WG_*), the cluster starts the node and moves the player there
//   -> the battle -> everybody back to the spot they left -> the node closes ("quit"), the next battle starts a fresh one.
// The battlefield tells the other nodes how it stands every two seconds (cluster event tr_wg), so the queue knows whether it can be joined.
//
// THE BATTLE: everybody meets as equals. Damage is brought to the level of whoever is hit (WG_Scale), and armor takes a share instead of an amount
// (WG_Armor): out in the world a full set of plate swallows a sword of its own level whole. No gold, no gear and no experience is lost.
//
// BOTS are clients without a connection (spawnclient), so every rule for players counts for them as well. They are never saved (.playtest) and have
// names no character can have (a space in them). They find their way over the info_wgnode points of the map.
// Whoever has bots switched off only meets real players: such a battle waits for two of them (Conquest for six, WG_Least).
//
// CONQUEST (2027-01-02): five posts (info_wgpost). Whoever stands at one alone pulls it over to his side, more of them faster; both sides there and it stands
// still. Held posts give points all the time (WG_PostRate), and the fallen come back at the nearest one their side holds in peace.
//
// PARTIES (2026-12-29): the leader queues everybody in his party who is out on the overworld. Members of one party who are in the same queue are one
// group (WG_InGroup): they are called together or not at all, and stand on one side in Capture the Flag. The queue picks the side (.wg_side, goes along
// in chr/<name>.stk); somebody who comes later joins the side his party is on. One member with bots switched off makes it real players only for the group.
//

#define WG_WAIT_BOTS 12     // seconds in the queue before a battle with bots starts
#define WG_WAIT_REAL 8      // the same for one without, once there are two
#define WG_WAIT_EVEN 60     // without bots: how long Capture the Flag waits for sides that are about even
#define WG_READY_TIME 40    // to press Enter
#define WG_WARMUP 20        // on the field, before it starts
#define WG_WARMUP_REAL 60   // without bots: how long the first one waits for a second
#define WG_OVER_TIME 14     // the table, then home
#define WG_RESPAWN 5
#define WG_LATE 60          // seconds before the end nobody joins any more
#define WG_FLAG_LIE 20      // a dropped flag goes home by itself

// (sv_customdefs.qc: wg_go = on the way: mode + 1 to the battle, -1 home again. wg_nobots = the setting, 0 = bots are fine. wg_org / wg_yaw = where they
// stood. All of these and wg_wins, wg_games are saved in chr/<name>.stk)
.float wg_queue;     // overworld: mode + 1
.float wg_since;
.float wg_ready;     // deadline to press Enter, 0 = none
.float wg_readybots; // that battle has bots
.float wg_ui_next;

.float wg_kills;
.float wg_deaths;
.float wg_caps;
.float wg_returns;
.float wg_botkills;
.float wg_joined;    // time
.float wg_home_try;
.float wg_out_until; // outside the field: the forfeit falls at this time, 0 = inside (WG_OutsideFrame)
.float wg_out_left;  // grace left when they last got back in; dipping out again soon resumes it
.float wg_out_back;  // when they last got back in
.float wg_stuck_next; // /stuck on the field: not again before this (WG_Stuck)
.float wg_paid_kills; // human kills that pay marks (the victim still had kill-pay to give, WG_Killed)
.float wg_killpay;    // paid human kills this fighter can still give out (WG_KILLPAY_EACH a battle)

float wg_phase, wg_phase_end, wg_started, wg_bots, wg_empty, wg_closing;
float wg_score[3];
float wg_next, wg_next_score, wg_next_tell;

// what the overworld knows about the two fields
float wgn_time[WG_MODES], wgn_phase[WG_MODES], wgn_real[WG_MODES], wgn_bots[WG_MODES], wgn_left[WG_MODES], wgn_open[WG_MODES];
float wgn_crimson[WG_MODES], wgn_azure[WG_MODES], wgn_behind[WG_MODES]; // real players a side, and the side that is losing (0 = even)
float wgq_load[3]; // WG_Load: players who are there or on their way, by side (0 = all of them)

entity wg_flag[3];
vector wg_flag_home[3];
float wg_flag_state[3];  // 0 home, 1 carried, 2 on the ground
float wg_flag_time[3];

entity wgp_ent[WG_POSTS];
float wgp_own[WG_POSTS];   // who holds it, 0 nobody
float wgp_val[WG_POSTS];   // -1 all Crimson .. 1 all Azure
float wgp_crimson[WG_POSTS], wgp_azure[WG_POSTS]; // how many stand there now
float wgp_next, wgp_last, wgp_tell;
.vector wg_fell;           // where they died last, '0 0 0' = not yet
#define WG_POST_TIME 8     // seconds one fighter needs from neutral
void() WG_PostsReset;
void(entity p) WG_SendPosts;

void(entity p) WG_FlagDrop;
void(entity p, float flag_home) WG_Forfeit; // out of the battle, no reward, no queueing again until it would have ended
float(entity p) WG_Outside; // past the bounds (or above the ceiling): defined with the forfeit below, called from CSEv_WG_ff
void() WG_BotsFill;
void(entity bot) WG_BotStart;
void() WG_NavInit;
float wg_nav_done;

// ============================================================ DAMAGE

// About what one blow of a fighter of this level is worth: the sword of that level and a third of the skill points (itm/*.txt)
float(float lv) WG_Punch =
{
	float s;
	if (lv < 14) s = 4 + lv * 0.5;
	else if (lv < 22) s = 11 + (lv - 14) * 0.81;
	else if (lv < 38) s = 17.5 + (lv - 22) * 1.09;
	else if (lv < 60) s = 35 + (lv - 38) * 0.64;
	else s = 49 + (lv - 60) * 0.37;
	return s + Skill_DamageBonus(lv * 5);
};

// A full set of armor of this level
float(float lv) WG_ArmorOf =
{
	if (lv < 14) return 12 + lv * 1.4;
	if (lv < 38) return 32 + (lv - 14) * 2.67;
	if (lv < 60) return 96 + (lv - 38) * 1.23;
	return 123 + (lv - 60) * 0.91;
};

float(entity a, entity b) WG_Both =
{
	if (wg_mode < 0)
		return FALSE;
	return (a.classname == "player" && b.classname == "player");
};

// Brings a raw blow to the level of the one it hits
float(entity attacker, entity targ) WG_Scale =
{
	if (!WG_Both(attacker, targ))
		return 1;
	return WG_Punch(targ.level) / WG_Punch(attacker.level);
};

// The share of a blow armor lets through, against the full set of the wearer's
// level (over-armored caps at 1.25x). One factor for War Games and open-world
// PvP so the two can never drift: full PvE BiS at 100 (178) lets 0.686 through,
// Ascendant + cape (159) lets 0.751 through before Resolve.
float(entity targ) PvP_ArmorFactor =
{
	float a = targ.armorvalue + targ.helmetvalue + targ.greavesvalue + targ.capevalue + targ.bootsvalue + targ.shouldersvalue + targ.glovesvalue + targ.ring1value + targ.ring2value + targ.necklacevalue;
	return 1.3 - 0.55 * bound(0, a / WG_ArmorOf(targ.level), 1.25);
};

// What is left of a scaled blow after armor: a plain sword of one's own level takes about a sixth of somebody in full armor
float(entity targ, float damage) WG_Armor =
{
	float part = max(0, damage) / WG_Punch(targ.level) * 0.36 * PvP_ArmorFactor(targ);
	return max(1, ceil(targ.max_health * min(part, 0.45)));
};

// Open-world / sparring player-vs-player (2027-01-01): armor takes a share of
// the blow instead of subtracting flat, which had endgame frontal hits at the
// 1-damage floor both ways. Resolve is applied once, in DoDamage, after this.
// Capped at 30% of max health a blow (no level normalization out here).
float(entity targ, float damage) PvP_ArmorShare =
{
	return max(1, min(max(0, damage) * PvP_ArmorFactor(targ), targ.max_health * 0.30));
};

// Both ends players, and NOT a War Games battle (that path normalizes itself)
float(entity attacker, entity targ) PvP_BothPlayers =
{
	if (WG_Both(attacker, targ))
		return FALSE;
	return (attacker.classname == "player" && targ.classname == "player");
};

// Ascendant weapons hit players harder (player_damage= in the item file:
// "+10% damage against players"). The bonus belongs to the weapon actually
// used, never to whatever else is equipped: melee, Thorn, Fireball and the
// shield bash read the MAIN hand through PvP_WeaponMul (a sword in hand
// lends its bonus to a cast or a bash, as the item text promises), while an
// arrow captures PvP_WeaponMulOf(off_hand) at launch (sv_combat.qc), since
// the bow is the weapon that fired it. The old main-or-off-hand read let a
// plain sword swing at +10% just for wearing an Ascendant Bow on the other
// arm. Read through the item cache at the blow (or at launch, for arrows
// and fireballs), so equip/unequip/save/transfer can never leave a stale
// bonus behind.
float(entity attacker, string itemname) PvP_WeaponMulOf =
{
	float idx;
	if (attacker.classname != "player")
		return 1;
	idx = ItemCache_Index(itemname);
	if (idx < 0)
		return 1;
	if (itemcache_player_damage[idx] <= 0)
		return 1;
	return 1 + itemcache_player_damage[idx] / 100;
};

float(entity attacker) PvP_WeaponMul =
{
	return PvP_WeaponMulOf(attacker, attacker.main_hand);
};

// Ascendant Shield: block 55, and 5% more of it against players
float(entity targ, entity attacker) PvP_BlockValue =
{
	if (attacker.classname == "player")
	{
		if (targ.off_hand == "Ascendant Shield")
			return targ.blockvalue * 1.05;
	}
	return targ.blockvalue;
};

// Final damage a raised shield actually keeps off targ in a player fight:
// the same armor-share pipeline the blow itself takes (WG_Armor in a
// battle, PvP_ArmorShare outside one), run with and without the block
// subtraction. unblocked / blocked are the raw blow as it enters that
// pipeline (weapon mul applied here, so callers pass the mul the blow will
// really get: main hand for melee, the arrow's captured mul for arrows).
// The block sites used to price stamina off the flat-armor model instead,
// which at endgame armor (159) put both terms on the 1-damage floor and
// pinned every PvP block at the 5-stamina minimum while the shield was
// really preventing most of the hit. PvE never calls this: monster blows
// keep the flat model, where flat armor is the real pipeline.
float(entity attacker, entity targ, float unblocked, float blocked, float mul) PvP_BlockPrevented =
{
	if (WG_Both(attacker, targ))
		return WG_Armor(targ, unblocked * mul) - WG_Armor(targ, blocked * mul);
	if (PvP_BothPlayers(attacker, targ))
		return PvP_ArmorShare(targ, unblocked * mul) - PvP_ArmorShare(targ, blocked * mul);
	return 0;
};

// Resolve: the Herald's gear, against players everywhere. Pitborn/Reaper 2% a
// piece, Ascendant 3% (18% the set). Cape/weapons/shield give none.
float(entity targ) WG_Resolve =
{
	float n = 0;
	n += WG_ResolveOf(targ.helmetname);
	n += WG_ResolveOf(targ.shouldersname);
	n += WG_ResolveOf(targ.armorname);
	n += WG_ResolveOf(targ.glovesname);
	n += WG_ResolveOf(targ.greavesname);
	n += WG_ResolveOf(targ.bootsname);
	return 1 - n / 100;
};

// ============================================================ MESSAGES

void(entity to, float what) WG_Begin =
{
	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_WARGAMES);
	WriteByte(MSG_MULTICAST, what);
};

float(float m) WG_NodeUp = { return (wgn_time[m] > 0 && time - wgn_time[m] < 10); };

void(entity p) WG_SendWindow =
{
	float i, n;
	entity e;

	if (!Net_IsClient(p))
		return;
	WG_Begin(p, WGM_WINDOW);
	WriteFloat(MSG_MULTICAST, p.reaper_marks);
	WriteByte(MSG_MULTICAST, p.wg_queue);
	WriteByte(MSG_MULTICAST, !p.wg_nobots);
	WriteShort(MSG_MULTICAST, p.wg_wins);
	WriteShort(MSG_MULTICAST, p.wg_games);
	WriteByte(MSG_MULTICAST, (NPC_PlayerNear(p) && p.npc_last_talk.type == WG_NPC) ? 1 : 0); // may buy
	for (i = 0; i < WG_MODES; i++)
	{
		n = 0;
		for (e = world; (e = find(e, classname, "player")); )
			if (e.wg_queue == i + 1)
				n++;
		WriteByte(MSG_MULTICAST, n);
		WriteByte(MSG_MULTICAST, WG_NodeUp(i) ? wgn_real[i] : 0);
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(entity p) WG_SendReady =
{
	if (!Net_IsClient(p))
		return;
	WG_Begin(p, WGM_READY);
	WriteByte(MSG_MULTICAST, p.wg_ready ? p.wg_queue : 0);
	WriteByte(MSG_MULTICAST, p.wg_ready ? bound(0, ceil(p.wg_ready - time), 250) : 0);
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(string line) WG_Tell =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		EventLog(e, strcat(line, "\n"));
};

string(entity p) WG_Name =
{
	return strcat((p.wg_team ? WG_TeamColor(p.wg_team) : "^7"), p.netname, "^7");
};

void(string sample) WG_Sound =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		Client_PlaySound(e, sample);
};

float() WG_CountReal =
{
	float n = 0;
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_in && !e.wg_isbot)
			n++;
	return n;
};

float(float t) WG_TeamReal;
// Without bots: is there still somebody to fight? A party alone on one side has nobody
float() WG_HasFoes =
{
	if (WG_Teams(wg_mode))
		return (WG_TeamReal(WG_CRIMSON) > 0 && WG_TeamReal(WG_AZURE) > 0);
	return (WG_CountReal() >= 2);
};

// The best of a Deathmatch
entity() WG_Leader =
{
	entity e, best = world;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		if (best == world || e.wg_kills > best.wg_kills || (e.wg_kills == best.wg_kills && e.wg_deaths < best.wg_deaths))
			best = e;
	}
	return best;
};

void(entity p) WG_SendScore =
{
	entity lead;
	if (!Net_IsClient(p))
		return;
	WG_Begin(p, WGM_SCORE);
	WriteByte(MSG_MULTICAST, wg_phase);
	WriteShort(MSG_MULTICAST, max(0, ceil(wg_phase_end - time)));
	if (WG_Teams(wg_mode))
	{
		WriteShort(MSG_MULTICAST, floor(wg_score[WG_CRIMSON]));
		WriteShort(MSG_MULTICAST, floor(wg_score[WG_AZURE]));
		WriteByte(MSG_MULTICAST, p.wg_team | (wg_flag_state[WG_CRIMSON] * 4) | (wg_flag_state[WG_AZURE] * 16));
	}
	else
	{
		lead = WG_Leader();
		WriteShort(MSG_MULTICAST, p.wg_kills);
		WriteShort(MSG_MULTICAST, lead ? lead.wg_kills : 0);
		WriteByte(MSG_MULTICAST, 0);
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

void(entity p) WG_SendBoard =
{
	entity e;
	float n = 0;
	if (!Net_IsClient(p))
		return;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_in)
			n++;
	WG_Begin(p, WGM_BOARD);
	WriteByte(MSG_MULTICAST, n);
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		WriteByte(MSG_MULTICAST, (e.wg_isbot ? 1 : 0) | (e == p ? 2 : 0) | (e.wg_team * 4));
		WriteShort(MSG_MULTICAST, e.wg_kills);
		WriteShort(MSG_MULTICAST, e.wg_deaths);
		WriteByte(MSG_MULTICAST, e.wg_caps);
		WriteString(MSG_MULTICAST, e.netname);
	}
	multicast('0 0 0', (wg_mode == WG_HOLD && wg_phase == WGP_FIGHT) ? MULTICAST_ONE : MULTICAST_ONE_R); // thirty-two of them: 700 bytes, every few seconds
};

void() WG_ScoreAll =
{
	entity e;
	wg_next_score = time + 2;
	for (e = world; (e = find(e, classname, "player")); )
	{
		WG_SendScore(e);
		WG_SendBoard(e);
	}
};

// ============================================================ THE QUEUE (overworld)

string(entity p) WG_Refusal =
{
	float ban;
	Quest_UpdateNow();
	ban = (p.wg_ban_day - quest_now_day) * 86400 + (p.wg_ban_sec - quest_now_sec);
	if (ban > 0 && ban < 1800) // a forfeit shuts the queue for the rest of that battle, never longer
		return sprintf("You forfeited your last battle. The Herald will call you again in %g minute%s.", ceil(ban / 60), (ceil(ban / 60) == 1) ? "" : "s");
	if (p.level < WG_LEVEL)
		return sprintf("The War Games are for level %g and up.", WG_LEVEL);
	if (p.health <= 0 || p.deadflag != DEAD_NO)
		return "Not while you are dead.";
	if (p.playtest)
		return "Not here.";
	if (!Map_IsWorld())
		return "Go outside first: the Herald's call reaches only the open land.";
	return "";
};

// ... and to leave for the battle
string(entity p) WG_EnterRefusal =
{
	if (p.health <= 0 || p.deadflag != DEAD_NO)
		return "Not while you are dead.";
	if (p.incombat || p.incombat_finished > time)
		return "Finish your fight first.";
	if (p.spar_with != world)
		return "Finish your spar first.";
	if (p.bonfire)
		return "Stand up first.";
	if (p.stk_xfer_deadline || p.cluster_transferring > time)
		return "You are already on your way.";
	if (p.cast_finished > time || p.levitate_finished > time)
		return "Finish your spell first.";
	return "";
};

void(entity p) WG_QueueOut =
{
	p.wg_queue = 0;
	p.wg_since = 0;
	if (p.wg_ready)
	{
		p.wg_ready = 0;
		WG_SendReady(p);
	}
};

void(entity p) WG_Enter =
{
	float m = p.wg_queue - 1;
	string why = WG_EnterRefusal(p);

	if (why != "")
	{
		EventLog(p, strcat("^1", why, "\n"));
		return;
	}
	if (!p.stk_loaded)
		return;
	if (p.mount)
		Mount_Off(p);
	p.wg_go = m + 1;
	p.wg_gobots = p.wg_readybots;
	p.wg_org = p.origin;
	p.wg_yaw = p.angles_y;
	Quest_UpdateNow();
	p.stk_arrive_day = quest_now_day;
	p.stk_arrive_sec = quest_now_sec;
	if (!Stk_Save(p)) // the battlefield reads it
	{
		p.wg_go = 0;
		EventLog(p, "^1The way did not open. Try again.\n");
		return;
	}
	p.stk_xfer_deadline = time + STK_XFER_WAIT + 25; // the node may have to start first
	WG_QueueOut(p);
	p.menu = MENU_OFF;
	wgn_open[m] = time + 60;
	EventLog(p, sprintf("^5To arms! ^7The way to %s opens.\n", WG_Table[m].place));
	clustertransfer(p, strcat(":", WG_Table[m].map));
};

// The transfer never happened (Stuck_Think)
void(entity p) WG_TransferFailed =
{
	p.wg_go = 0;
	Stk_Save(p);
	if (wg_mode < 0)
		EventLog(p, "^1The way to the battlefield did not open. You can queue again.\n");
};

void(entity p, float bots) WG_CallUp =
{
	p.wg_ready = time + WG_READY_TIME;
	p.wg_readybots = bots;
	WG_SendReady(p);
	Client_PlaySound(p, "wargames/horn.wav");
	EventLog(p, sprintf("^5Your battle is ready: ^7%s.\n", WG_Table[p.wg_queue - 1].name));
};

// Waiting in the same queue as head, and of the same party (or head himself)
float(entity e, entity head) WG_InGroup =
{
	if (e.wg_queue != head.wg_queue || e.wg_ready)
		return FALSE;
	if (e == head)
		return TRUE;
	if (head.party_id == "")
		return FALSE;
	return (e.party_id == head.party_id);
};

// The first of the group stands for all of it
float(entity e) WG_IsHead =
{
	entity q;
	for (q = world; (q = find(q, classname, "player")); )
		if (WG_InGroup(q, e))
			return (q == e);
	return FALSE;
};

float(entity head) WG_GroupSize =
{
	entity e;
	float n = 0;
	for (e = world; (e = find(e, classname, "player")); )
		if (WG_InGroup(e, head))
			n++;
	return n;
};

// Somebody in it has bots switched off
float(entity head) WG_GroupNoBots =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		if (WG_InGroup(e, head))
			if (e.wg_nobots)
				return TRUE;
	return FALSE;
};

// How long the one who has waited longest has
float(entity head) WG_GroupWait =
{
	entity e;
	float w = 0;
	for (e = world; (e = find(e, classname, "player")); )
		if (WG_InGroup(e, head))
			w = max(w, time - e.wg_since);
	return w;
};

// Who is on the field, has been called or is travelling there
void(float m) WG_Load =
{
	entity e;
	wgq_load[0] = wgq_load[WG_CRIMSON] = wgq_load[WG_AZURE] = 0;
	if (WG_NodeUp(m))
	{
		wgq_load[0] = wgn_real[m];
		wgq_load[WG_CRIMSON] = wgn_crimson[m];
		wgq_load[WG_AZURE] = wgn_azure[m];
	}
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.wg_go != m + 1)
			if (e.wg_queue != m + 1 || !e.wg_ready)
				continue;
		wgq_load[0]++;
		if (e.wg_side)
			wgq_load[e.wg_side]++;
	}
};

// Calls the whole group, or nobody when there is no room for all of it
float(entity head, float m, float bots) WG_CallGroup =
{
	entity e;
	float n = WG_GroupSize(head), side = 0, most = WG_Table[m].fighters / 2;

	if (wgq_load[0] + n > WG_Table[m].fighters)
		return FALSE;
	if (WG_Teams(m))
	{
		if (wgq_load[WG_CRIMSON] == wgq_load[WG_AZURE])
		{
			side = WG_NodeUp(m) ? wgn_behind[m] : 0;
			if (!side)
				side = (random() < 0.5) ? WG_CRIMSON : WG_AZURE;
		}
		else
			side = (wgq_load[WG_CRIMSON] < wgq_load[WG_AZURE]) ? WG_CRIMSON : WG_AZURE;
		if (wgq_load[side] + n > most)
			side = 3 - side;
		if (wgq_load[side] + n > most)
			return FALSE;
		wgq_load[side] += n;
	}
	wgq_load[0] += n;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!WG_InGroup(e, head)) // (head may have been called already: he still stands for the rest)
			continue;
		e.wg_side = side;
		WG_CallUp(e, bots);
	}
	return TRUE;
};

// Everybody who fits, big groups first: small ones fill the gaps. which: 0 = all groups, 1 = only those who are fine with bots
float(float m, float bots, float which) WG_CallAll =
{
	entity e;
	float size, called = 0;

	WG_Load(m);
	for (size = PARTY_MAX; size >= 1; size--)
	{
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (e.wg_queue != m + 1 || e.wg_ready)
				continue;
			if (!WG_IsHead(e))
				continue;
			if (WG_GroupSize(e) != size)
				continue;
			if (which)
				if (WG_GroupNoBots(e))
					continue;
			if (WG_CallGroup(e, m, bots))
				called += size;
		}
	}
	return called;
};

void(float m) WG_QueueMode =
{
	entity e;
	float n = 0, real = 0, oldbots = 0, oldreal = 0, largest = 0, size, ok;

	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.wg_queue != m + 1 || e.wg_ready)
			continue;
		if (!WG_IsHead(e))
			continue;
		size = WG_GroupSize(e);
		n += size;
		largest = max(largest, size);
		if (WG_GroupNoBots(e))
		{
			real += size;
			oldreal = max(oldreal, WG_GroupWait(e));
		}
		else
			oldbots = max(oldbots, WG_GroupWait(e));
	}
	if (!n)
		return;

	if (WG_NodeUp(m)) // one is running: join it if there is room and it isn't about to end
	{
		if (wgn_phase[m] == WGP_OVER || (wgn_phase[m] == WGP_FIGHT && wgn_left[m] < WG_LATE))
			return;
		WG_CallAll(m, wgn_bots[m], wgn_bots[m]);
		return;
	}
	if (wgn_open[m] > time) // somebody has just been called: the node is on its way up
		return;

	if (real) // at least one wants real players only: no bots, once there is somebody to fight
	{
		ok = (n >= WG_Least(m));
		if (WG_Teams(m)) // a party stands on one side: it takes others for the second one, about as many
		{
			if (largest == n)
				ok = FALSE;
			else if (largest * 2 > n + 1 && oldreal < WG_WAIT_EVEN)
				ok = FALSE;
		}
		if (ok)
		{
			if (oldreal < WG_WAIT_REAL)
				return;
			if (WG_CallAll(m, FALSE, 0))
				wgn_open[m] = time + WG_READY_TIME;
			return;
		}
	}
	if (real == n || oldbots < WG_WAIT_BOTS)
		return;
	if (WG_CallAll(m, TRUE, 1))
		wgn_open[m] = time + 15;
};

void() WG_QueueThink =
{
	entity e;
	float i;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.wg_ready)
		{
			if (time > e.wg_ready)
			{
				WG_QueueOut(e);
				EventLog(e, "^1You did not answer the call and left the queue.\n");
			}
		}
		if (e.menu == MENU_WARGAMES) // an open window keeps up with the queues
			WG_SendWindow(e);
	}
	for (i = 0; i < WG_MODES; i++)
		WG_QueueMode(i);
};

// One player into a queue
void(entity p, float m) WG_QueueIn =
{
	WG_QueueOut(p);
	p.wg_queue = m + 1;
	p.wg_since = time;
	p.wg_side = 0;
};

// The leader queues: everybody of the party who can come along does. p himself is in already
void(entity p, float m) WG_PartyIn =
{
	float slot, idx, i, came = 0, nobots = p.wg_nobots;
	string why, who = "";
	entity e;

	Party_LoadIfChanged();
	slot = Party_MemberSlot(p.loginname);
	if (slot < 0)
		return;
	idx = pmem_party[slot];
	if (!Social_SameName(party_reg_leader[idx], p.loginname))
	{
		EventLog(p, "^7You queue for yourself. The leader can queue the whole party.\n");
		return;
	}
	for (i = 0; i < pmem_high; i++)
	{
		if (pmem_name[i] == "" || pmem_party[i] != idx)
			continue;
		if (Social_SameName(pmem_name[i], p.loginname))
			continue;
		e = Party_LocalMember(pmem_name[i]);
		if (!e)
		{
			EventLog(p, sprintf("^3%s can't come along: not in the open land.\n", pmem_name[i]));
			continue;
		}
		if (e.level < WG_LEVEL)
		{
			EventLog(p, sprintf("^3%s can't come along: the War Games are for level %g and up.\n", e.loginname, WG_LEVEL));
			continue;
		}
		why = WG_Refusal(e);
		if (why != "") // dead, forfeit ban, not in the open land: the reason is theirs to see, not the leader's
		{
			EventLog(p, sprintf("^3%s can't come along right now.\n", e.loginname));
			continue;
		}
		// Never steal a member's own queue: already queued (either mode),
		// called to a ready battle, or on the way there, they stay put.
		// The leader queues only members who have not chosen for themselves.
		if (e.wg_queue || e.wg_ready || e.wg_go)
		{
			EventLog(p, sprintf("^3%s can't come along: already in a War Games queue.\n", e.loginname));
			continue;
		}
		// Nor drag somebody out of a fight they are in: queueing is the
		// leader's choice, so a member mid-fight (or sparring, or resting)
		// is left alone. (Queueing yourself mid-fight stays allowed: the
		// Enter gate, WG_EnterRefusal, still holds you until it is over.)
		if (e.incombat || e.incombat_finished > time || e.spar_with != world || e.bonfire)
		{
			EventLog(p, sprintf("^3%s can't come along: busy right now.\n", e.loginname));
			continue;
		}
		WG_QueueIn(e, m);
		came++;
		EventLog(e, sprintf("^5%s ^7puts the party in the queue for ^5%s^7. /wargames to leave it.\n", p.loginname, WG_Table[m].name));
		if (e.wg_nobots && !nobots)
		{
			nobots = TRUE;
			who = e.loginname;
		}
	}
	if (came)
		EventLog(p, sprintf("^5Your party is in the queue with you, %g of you in all.\n", came + 1));
	if (who != "")
		EventLog(p, sprintf("^3%s has bots switched off, so your party waits for real players.\n", who));
	else if (came && nobots && WG_Teams(m))
		EventLog(p, "^3Without bots your party needs other players to fight against.\n");
};

// ... and takes it out again. Those who have been called decide for themselves
void(entity p) WG_PartyOut =
{
	entity e;
	float m = p.wg_queue;
	if (!m || !p.party_leader || p.party_id == "")
		return;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e == p || e.wg_queue != m || e.wg_ready || e.party_id != p.party_id)
			continue;
		WG_QueueOut(e);
		EventLog(e, sprintf("^5%s ^7takes the party out of the queue.\n", p.loginname));
	}
};

// Everything the window and the "ready" box can ask for
void(float what, float num) CSEv_WG_ff =
{
	string why;

	if (!Social_CanAct(self) || self.wg_isbot)
		return;
	if (self.wg_ui_next > time && self.wg_ui_next < time + 1)
		return;
	self.wg_ui_next = time + 0.15;
	num = floor(num);

	if (what == WGO_OPEN)
	{
		if (self.menu != MENU_OFF && self.menu != MENU_DIALOGUE && self.menu != MENU_WARGAMES)
		if (self.menu != MENU_CHARACTER && self.menu != MENU_INVENTORY && self.menu != MENU_MAGIC && self.menu != MENU_QUESTLOG && self.menu != MENU_SOCIAL)
			return;
		if (self.health <= 0 || WG_Active()) // on horseback too: the PvP switch is in this window
			return;
		WG_SendWindow(self);
		if (self.menu != MENU_WARGAMES)
			Client_PlaySound(self, "menu/menu_next.wav");
		self.menu = MENU_WARGAMES;
		return;
	}
	if (what == WGO_QUIT)
	{
		if (!WG_Active() || !self.wg_in)
			return;
		EventLog(self, "^3You leave the field without a reward.\n");
		WG_Forfeit(self, WG_Outside(self)); // flag homes if quitting from outside the rim
		return;
	}
	if (WG_Active())
		return;

	if (what == WGO_QUEUE)
	{
		if (num < 0 || num >= WG_MODES || num != num)
			return;
		why = WG_Refusal(self);
		if (why != "")
		{
			EventLog(self, strcat("^1", why, "\n"));
			return;
		}
		if (self.wg_ready > time && self.wg_queue) // a ready battle is not thrown away by queueing for the other mode
		{
			EventLog(self, "^1Your battle is ready. Enter it, or decline it first.\n");
			return;
		}
		WG_QueueIn(self, num);
		EventLog(self, sprintf("^5You are in the queue for ^7%s^5.%s\n", WG_Table[num].name, self.wg_nobots ? sprintf(" Real players only: it starts once there are %g of you.", WG_Least(num)) : ""));
		WG_PartyIn(self, num);
	}
	else if (what == WGO_LEAVE)
	{
		WG_PartyOut(self);
		WG_QueueOut(self);
	}
	else if (what == WGO_BOTS)
	{
		self.wg_nobots = !num;
		Stk_Save(self);
	}
	else if (what == WGO_ENTER)
	{
		if (self.wg_ready > time && self.wg_queue)
			WG_Enter(self);
		return;
	}
	else if (what == WGO_DECLINE)
		WG_QueueOut(self);
	else if (what == WGO_BUY)
	{
		if (num < 0 || num >= WG_SHOPS || num != num || self.menu != MENU_WARGAMES)
			return;
		if (!NPC_PlayerNear(self))
			return;
		if (self.npc_last_talk.type != WG_NPC)
			return;
		if (self.reaper_marks < WG_Shop[num].marks)
		{
			EventLog(self, "^1You don't have enough Reaper Marks.\n");
			return;
		}
		// Ascendant armor is an upgrade: the Reaper piece is handed in with the
		// marks. It must be in the bags (unequip it first); checked here and
		// consumed only after the new piece lands, so a full-bags refusal or a
		// hand-sent buy index can never eat the trade piece or dupe the upgrade.
		// Cook pass B: HasItem alone is not enough, a 0-count stack (corrupt or
		// leftover) passed it and RemoveFromInventory clamped to removing
		// nothing, so the upgrade went through with no piece handed in. Count
		// the stack. And full bags whose only free slot is the trade piece
		// itself: handing it in first frees exactly the slot the upgrade
		// needs, so that one order is remove-then-add (the add cannot then
		// fail: the item is a plain gear piece, no carry cap, and the slot
		// is proven free; if it somehow did, the piece is put back).
		if (WG_Shop[num].trade != "")
		{
			if (GetItemCount(self, WG_Shop[num].trade) < 1)
			{
				EventLog(self, sprintf("^1Oswin needs your %s in your bags to upgrade it.\n", WG_Shop[num].trade));
				return;
			}
			if (self.inv_count >= MAX_INVENTORY && GetItemCount(self, WG_Shop[num].item) < 1 && GetItemCount(self, WG_Shop[num].trade) == 1)
			{
				RemoveFromInventory(self, WG_Shop[num].trade, 1);
				if (!AddToInventory(self, WG_Shop[num].item, 1))
				{
					AddToInventory(self, WG_Shop[num].trade, 1); // never eat the piece
					return;
				}
				self.reaper_marks -= WG_Shop[num].marks;
				Client_PlaySound(self, "menu/menu_buysell.wav");
				EventLog(self, sprintf("^2%s ^7for %g Reaper Marks.\n", WG_Shop[num].item, WG_Shop[num].marks));
				CSEv_Player_SaveChar(self, 1);
				WG_SendWindow(self);
				return;
			}
		}
		if (!AddToInventory(self, WG_Shop[num].item, 1)) // says it when the bags are full
			return;
		if (WG_Shop[num].trade != "")
			RemoveFromInventory(self, WG_Shop[num].trade, 1);
		self.reaper_marks -= WG_Shop[num].marks;
		Client_PlaySound(self, "menu/menu_buysell.wav");
		EventLog(self, sprintf("^2%s ^7for %g Reaper Marks.\n", WG_Shop[num].item, WG_Shop[num].marks));
		CSEv_Player_SaveChar(self, 1);
	}
	else
		return;
	WG_SendWindow(self);
};

// Cluster event tr_wg from a battlefield: mode:phase:real players:bots:seconds left:real ones in Crimson:in Azure:side that is behind
void(string info) WG_NodeNews =
{
	float m;
	if (tokenizebyseparator(info, ":") < 8)
		return;
	m = stof(argv(0));
	if (m < 0 || m >= WG_MODES)
		return;
	wgn_phase[m] = stof(argv(1));
	wgn_real[m] = stof(argv(2));
	wgn_bots[m] = stof(argv(3));
	wgn_left[m] = stof(argv(4));
	wgn_crimson[m] = stof(argv(5));
	wgn_azure[m] = stof(argv(6));
	wgn_behind[m] = stof(argv(7));
	wgn_time[m] = (wgn_phase[m] < 0) ? 0 : time; // -1: it has closed
	if (wgn_phase[m] < 0)
		wgn_open[m] = time + 4; // the cluster needs a moment to forget the node
	else
		wgn_open[m] = 0;
};

// ============================================================ FLAGS

void() info_wgflag =
{
	float t = self.cnt;
	if (t != WG_CRIMSON && t != WG_AZURE)
		return;
	precache_model("models/wg_flag1.glb");
	precache_model("models/wg_flag2.glb");
	setmodel(self, (t == WG_CRIMSON) ? "models/wg_flag1.glb" : "models/wg_flag2.glb");
	setsize(self, '-16 -16 0', '16 16 150');
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.effects |= EF_FULLBRIGHT; // to be seen from across the field
	tracebox(self.origin + '0 0 80', '-4 -4 0', '4 4 4', self.origin - '0 0 200', MOVE_NOMONSTERS, self);
	setorigin(self, trace_endpos);
	wg_flag[t] = self;
	wg_flag_home[t] = self.origin;
};

void(float t) WG_FlagHome =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_carry == t)
			e.wg_carry = 0;
	wg_flag_state[t] = 0;
	setorigin(wg_flag[t], wg_flag_home[t]);
	wg_flag[t].angles = [0, (t == WG_CRIMSON) ? 0 : 180, 0];
	wg_next_score = 0;
};

void(entity p) WG_FlagDrop =
{
	float t = p.wg_carry;
	if (!t)
		return;
	p.wg_carry = 0;
	wg_flag_state[t] = 2;
	wg_flag_time[t] = time + WG_FLAG_LIE;
	tracebox(p.origin + '0 0 40', '-4 -4 0', '4 4 4', p.origin - '0 0 600', MOVE_NOMONSTERS, p);
	setorigin(wg_flag[t], trace_endpos);
	wg_flag[t].angles = [0, p.angles_y, 12];
	wg_next_score = 0;
	WG_Tell(strcat(WG_Name(p), " drops the ", WG_TeamColor(t), WG_TeamName(t), "^7 flag."));
};

void(float winner) WG_End;
void(entity p) WG_FlagTouch =
{
	float mine = p.wg_team, theirs = 3 - p.wg_team;
	vector d;

	if (p.health <= 0 || p.deadflag != DEAD_NO || !mine)
		return;
	if (p.levitate_finished > time && p.wg_carry) // no flying home with it
		WG_FlagDrop(p);
	d = p.origin - wg_flag[theirs].origin;
	if (wg_flag_state[theirs] != 1 && !p.wg_carry && p.levitate_finished < time && p.godmode_finished < time)
	{
		if (vlen([d_x, d_y, 0]) < 60 && fabs(d_z) < 80)
		{
			p.wg_carry = theirs;
			wg_flag_state[theirs] = 1;
			wg_next_score = 0;
			WG_Tell(strcat(WG_Name(p), " has taken the ", WG_TeamColor(theirs), WG_TeamName(theirs), "^7 flag!"));
			WG_Sound("wargames/taken.wav");
			return;
		}
	}
	d = p.origin - wg_flag[mine].origin;
	if (wg_flag_state[mine] == 2)
	{
		if (vlen([d_x, d_y, 0]) < 60 && fabs(d_z) < 80)
		{
			WG_FlagHome(mine);
			p.wg_returns++;
			WG_Tell(strcat(WG_Name(p), " brings the ", WG_TeamColor(mine), WG_TeamName(mine), "^7 flag back."));
			WG_Sound("wargames/return.wav");
		}
	}
	else if (wg_flag_state[mine] == 0 && p.wg_carry)
	{
		if (vlen([d_x, d_y, 0]) < 80 && fabs(d_z) < 80)
		{
			WG_FlagHome(theirs);
			p.wg_caps++;
			wg_score[mine]++;
			WG_Tell(strcat(WG_Name(p), " captures the ", WG_TeamColor(theirs), WG_TeamName(theirs), "^7 flag! ", ftos(wg_score[WG_CRIMSON]), " : ", ftos(wg_score[WG_AZURE])));
			WG_Sound("wargames/capture.wav");
			Quest_Event(p, "wargames", "capture", 1);
			if (wg_score[mine] >= WG_Table[WG_CTF].goal)
				WG_End(mine);
		}
	}
};

void() WG_FlagsFrame =
{
	entity e;
	float t;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		WG_FlagTouch(e);
		if (e.wg_carry)
		{
			makevectors([0, e.angles_y, 0]);
			setorigin(wg_flag[e.wg_carry], e.origin - v_forward * 12 + '0 0 6');
			wg_flag[e.wg_carry].angles = [0, e.angles_y, 0];
		}
	}
	for (t = 1; t <= 2; t++)
	{
		if (wg_flag_state[t] == 2)
			if (time > wg_flag_time[t])
			{
				WG_FlagHome(t);
				WG_Tell(strcat("The ", WG_TeamColor(t), WG_TeamName(t), "^7 flag is back at its place."));
			}
	}
};

// ============================================================ THE POSTS (Conquest)

// Points a second for this many posts
float(float n) WG_PostRate =
{
	if (n <= 0) return 0;
	if (n == 1) return 0.7;
	if (n == 2) return 1;
	if (n == 3) return 1.5;
	if (n == 4) return 3;
	return 10;
};

void(entity f, float t) WG_PostFlag =
{
	setmodel(f, t ? ((t == WG_CRIMSON) ? "models/wg_flag1.glb" : "models/wg_flag2.glb") : "models/wg_flag0.glb");
	setsize(f, '-16 -16 0', '16 16 150');
	f.worldlight = TRUE; // lit like the banners at the bases, by the time of day: dark in the shade before
};

void() info_wgpost =
{
	if (self.cnt < 0 || self.cnt >= WG_POSTS)
		return;
	precache_model("models/wg_flag0.glb");
	precache_model("models/wg_flag1.glb");
	precache_model("models/wg_flag2.glb");
	WG_PostFlag(self, 0);
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.effects |= EF_FULLBRIGHT;
	tracebox(self.origin + '0 0 80', '-4 -4 0', '4 4 4', self.origin - '0 0 200', MOVE_NOMONSTERS, self);
	setorigin(self, trace_endpos);
	wgp_ent[self.cnt] = self;
};

void() WG_PostsReset =
{
	float i;
	for (i = 0; i < WG_POSTS; i++)
	{
		wgp_own[i] = wgp_val[i] = wgp_crimson[i] = wgp_azure[i] = 0;
		if (wgp_ent[i])
			WG_PostFlag(wgp_ent[i], 0);
	}
	wgp_last = time;
	wgp_next = wgp_tell = 0;
};

float(float t) WG_PostsOf =
{
	float i, n = 0;
	for (i = 0; i < WG_POSTS; i++)
		if (wgp_own[i] == t)
			n++;
	return n;
};

void(entity p) WG_SendPosts =
{
	float i;
	vector d;
	if (!Net_IsClient(p))
		return;
	WG_Begin(p, WGM_POSTS);
	WriteByte(MSG_MULTICAST, WG_POSTS);
	for (i = 0; i < WG_POSTS; i++)
	{
		WriteByte(MSG_MULTICAST, wgp_own[i] | ((wgp_crimson[i] && wgp_azure[i]) ? 4 : 0));
		WriteByte(MSG_MULTICAST, 100 + rint(wgp_val[i] * 100));
		d = wgp_ent[i] ? wgp_ent[i].origin - WG_Table[wg_mode].middle : '0 0 0';
		WriteShort(MSG_MULTICAST, d_x);
		WriteShort(MSG_MULTICAST, d_y);
		WriteShort(MSG_MULTICAST, d_z);
	}
	multicast('0 0 0', MULTICAST_ONE); // twice a second: may get lost. Reliable, it threw out whoever took long to load
};

// It has gone over to t (0 = lost to nobody yet)
void(float i, float t) WG_PostTurns =
{
	entity e;
	float was = wgp_own[i];
	vector d;

	wgp_own[i] = t;
	WG_PostFlag(wgp_ent[i], t);
	wgp_tell = 0;
	if (!t)
	{
		WG_Tell(strcat(WG_TeamColor(was), WG_TeamName(was), "^7 loses the ", WG_Post[i], "."));
		return;
	}
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in || e.wg_team != t || e.health <= 0 || e.deadflag != DEAD_NO)
			continue;
		d = e.origin - wgp_ent[i].origin;
		if (vlen([d_x, d_y, 0]) < WG_POST_RADIUS && fabs(d_z) < 130)
			e.wg_caps++;
	}
	WG_Tell(strcat(WG_TeamColor(t), WG_TeamName(t), "^7 takes the ", WG_Post[i], "! ", sprintf("%g of %g posts.", WG_PostsOf(t), WG_POSTS)));
	WG_Sound("wargames/taken.wav");
	wg_next_score = 0;
};

// Every frame, looks ten times a second
void() WG_PostsFrame =
{
	entity e;
	float i, dt, n, to, rate;
	vector d;

	if (time < wgp_next)
		return;
	wgp_next = time + 0.1;
	dt = bound(0, time - wgp_last, 1);
	wgp_last = time;
	if (time >= wgp_tell)
	{
		wgp_tell = time + 0.5;
		for (e = world; (e = find(e, classname, "player")); )
			if (e.wg_in)
				WG_SendPosts(e);
	}
	if (wg_phase != WGP_FIGHT)
		return;

	for (i = 0; i < WG_POSTS; i++)
		wgp_crimson[i] = wgp_azure[i] = 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in || !e.wg_team || e.health <= 0 || e.deadflag != DEAD_NO || e.levitate_finished > time)
			continue;
		for (i = 0; i < WG_POSTS; i++)
		{
			if (!wgp_ent[i])
				continue;
			d = e.origin - wgp_ent[i].origin;
			if (vlen([d_x, d_y, 0]) > WG_POST_RADIUS || fabs(d_z) > 130)
				continue;
			if (e.wg_team == WG_CRIMSON)
				wgp_crimson[i]++;
			else
				wgp_azure[i]++;
			break;
		}
	}
	for (i = 0; i < WG_POSTS; i++)
	{
		if (!wgp_ent[i])
			continue;
		if (wgp_crimson[i] && wgp_azure[i])
			continue; // stands still while both are there
		n = wgp_crimson[i] + wgp_azure[i];
		if (n)
		{
			to = wgp_azure[i] ? 1 : -1;
			rate = (1 + 0.35 * (min(n, 5) - 1)) / WG_POST_TIME;
		}
		else
		{
			to = (wgp_own[i] == WG_CRIMSON) ? -1 : (wgp_own[i] == WG_AZURE) ? 1 : 0; // left alone it goes back
			rate = 1 / 20;
		}
		wgp_val[i] = wgp_val[i] + bound(-rate * dt, to - wgp_val[i], rate * dt);
		if (wgp_own[i] == WG_CRIMSON && wgp_val[i] >= 0)
			WG_PostTurns(i, 0);
		else if (wgp_own[i] == WG_AZURE && wgp_val[i] <= 0)
			WG_PostTurns(i, 0);
		if (wgp_val[i] <= -0.999 && wgp_own[i] != WG_CRIMSON)
			WG_PostTurns(i, WG_CRIMSON);
		else if (wgp_val[i] >= 0.999 && wgp_own[i] != WG_AZURE)
			WG_PostTurns(i, WG_AZURE);
	}
	wg_score[WG_CRIMSON] += WG_PostRate(WG_PostsOf(WG_CRIMSON)) * dt;
	wg_score[WG_AZURE] += WG_PostRate(WG_PostsOf(WG_AZURE)) * dt;
	to = WG_Table[WG_HOLD].goal;
	if (wg_score[WG_CRIMSON] >= to || wg_score[WG_AZURE] >= to)
	{
		i = (wg_score[WG_CRIMSON] >= wg_score[WG_AZURE]) ? WG_CRIMSON : WG_AZURE;
		wg_score[i] = to;
		wg_score[3 - i] = min(wg_score[3 - i], to - 1);
		WG_End(i);
	}
};

// ============================================================ THE BATTLE

// Party members in the open world, the team here (Party_SameParty, sv_social.qc)
float(entity a, entity b) WG_Allies =
{
	if (a == b || !a.wg_team)
		return FALSE;
	return (a.wg_team == b.wg_team);
};

// How far out they are, in bounds: 1 = on the line. The fields are rimmed with rising ground
// (dev/tools/terrain/wargames.py: the Ashen Ring's edge is about 1760 out, Bannerfell's ellipse
// q = 1), and the bounds sit partway up that rim, so crossing them is climbing or flying out,
// not straying. Spawns (r <= 1500 / q <= 0.89) and flags (q = 0.74) are well inside.
float(entity p) WG_OutsideDist =
{
	vector d = p.origin - WG_Table[wg_mode].middle;
	if (wg_mode == WG_DM)
		return vlen([d_x, d_y, 0]) / 2150;
	if (wg_mode == WG_HOLD)
		return vlen([d_x / 2300, d_y / 4750, 0]) / 1.19;
	return vlen([d_x / 3050, d_y / 1560, 0]) / 1.24;
};

float(entity p) WG_Outside =
{
	if (p.origin_z > WG_OUT_CEIL) // levitated up out of the fight, however central
		return TRUE;
	return (WG_OutsideDist(p) > 1);
};

void(entity p, float left) WG_SendOut =
{
	if (!Net_IsClient(p))
		return;
	WG_Begin(p, WGM_OUT);
	WriteByte(MSG_MULTICAST, bound(0, ceil(left), 250));
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Out of the battle for good: sent home by WG_Frame (wg_in FALSE), and WG_Pay at the end only
// pays those still in, so no Reaper Marks however it finishes. The queue stays shut to them
// until this battle would have ended, so they cannot rejoin it and earn after all.
void(entity p, float flag_home) WG_Forfeit =
{
	float left, t;
	if (p.wg_carry)
	{
		if (flag_home)
		{
			t = p.wg_carry;
			p.wg_carry = 0;
			WG_FlagHome(t);
			WG_Tell(strcat("The ", WG_TeamColor(t), WG_TeamName(t), "^7 flag is back at its place."));
		}
		else
			WG_FlagDrop(p);
	}
	p.wg_out_until = p.wg_out_left = p.wg_out_back = 0;
	p.wg_watch = world; // killcam cull exemption ends with the battle (recheck)
	WG_SendOut(p, 0);
	p.wg_in = FALSE;
	p.wg_home_try = time;
	if (wg_phase == WGP_FIGHT && !p.wg_isbot)
	{
		Quest_UpdateNow();
		left = max(0, wg_phase_end - time) + 60;
		p.wg_ban_day = quest_now_day + floor((quest_now_sec + left) / 86400);
		p.wg_ban_sec = (quest_now_sec + left) - floor((quest_now_sec + left) / 86400) * 86400;
		Stk_Save(p); // the overworld queue reads it there
	}
	wg_next_score = 0;
};

// Every frame of a living fighter (WG_PlayerFrame): outside the field the clock runs
void(entity p) WG_OutsideFrame =
{
	float left, t;
	vector d;

	if (wg_phase != WGP_FIGHT || p.wg_isbot)
	{
		// Warm-up, the table, and bots (a nav failure is not a forfeit): put back, as before.
		// The battle ending mid-countdown cancels it: they were in at the end and get paid.
		if (p.wg_out_until)
			WG_SendOut(p, 0);
		p.wg_out_until = p.wg_out_left = p.wg_out_back = 0;
		if (WG_Outside(p))
		{
			if (p.wg_carry)
			{
				t = p.wg_carry;
				p.wg_carry = 0;
				WG_FlagHome(t);
			}
			WG_PlaceAtStart(p, FALSE);
			if (!p.wg_isbot)
				EventLog(p, "^3There is nothing beyond the field.\n");
		}
		return;
	}
	if (!WG_Outside(p))
	{
		if (p.wg_out_until)
		{
			p.wg_out_left = p.wg_out_until - time;
			p.wg_out_back = time;
			p.wg_out_until = 0;
			WG_SendOut(p, 0);
			EventLog(p, "^2Back inside the field.\n");
		}
		return;
	}
	if (p.wg_carry) // the flag does not leave the field, even for the grace seconds
	{
		t = p.wg_carry;
		p.wg_carry = 0;
		WG_FlagHome(t);
		WG_Tell(strcat(WG_Name(p), " leaves the field: the ", WG_TeamColor(t), WG_TeamName(t), "^7 flag goes home."));
	}
	// Far = 700u past the line in absolute units, any direction: the old
	// 1.4x ellipse ratio was 1513u past on x but ~229u on y, so a knockback
	// off the short-axis ends forfeited instantly (recheck 2027-01-01).
	d = p.origin - WG_Table[wg_mode].middle;
	if ((WG_OutsideDist(p) - 1) * (vlen([d_x, d_y, 0]) / max(WG_OutsideDist(p), 0.001)) > WG_OUT_FAR)
	{
		EventLog(p, "^1You have left the arena. You forfeit the battle: no Reaper Marks.\n");
		WG_Tell(strcat(WG_Name(p), " has left the arena and forfeits the battle."));
		WG_Forfeit(p, TRUE);
		return;
	}
	if (!p.wg_out_until)
	{
		left = WG_OUT_GRACE;
		if (p.wg_out_left > 0)
			if (time - p.wg_out_back < WG_OUT_REFILL)
				left = p.wg_out_left; // out again at once: the same clock, not a fresh one
		p.wg_out_until = time + left;
		WG_SendOut(p, left);
		Client_PlaySound(p, "wargames/horn.wav");
		EventLog(p, sprintf("^1Return to the arena! ^7Leave the field and you forfeit: no Reaper Marks. (%g seconds)\n", ceil(left)));
	}
	else if (time >= p.wg_out_until)
	{
		EventLog(p, "^1You have left the arena. You forfeit the battle: no Reaper Marks.\n");
		WG_Tell(strcat(WG_Name(p), " has left the arena and forfeits the battle."));
		WG_Forfeit(p, TRUE);
	}
};

// Conquest: the nearest post of ours to where we fell that nobody is fighting over, or home
float(entity p) WG_PostStart =
{
	float i, d, best = p.wg_team, bestd = 99999;
	if (p.wg_fell == '0 0 0')
		return p.wg_team;
	for (i = 0; i < WG_POSTS; i++)
	{
		if (!wgp_ent[i] || wgp_own[i] != p.wg_team)
			continue;
		if ((p.wg_team == WG_CRIMSON) ? wgp_azure[i] : wgp_crimson[i])
			continue;
		if (fabs(wgp_val[i]) < 0.99)
			continue;
		d = vlen(wgp_ent[i].origin - p.wg_fell);
		if (d < bestd)
		{
			bestd = d;
			best = 10 + i;
		}
	}
	return best;
};

// A free place to start: at home, or as far from everybody as there is one
void(entity p, float at_once) WG_PlaceAtStart =
{
	entity s, e, best = world;
	float d, near, bestd = -1, loc = p.wg_team;

	if (wg_mode == WG_HOLD && wg_phase == WGP_FIGHT)
		loc = WG_PostStart(p);
	for (s = world; (s = find(s, classname, "info_player_start")); )
	{
		if (s.spawnloc != loc)
			continue;
		tracebox(s.origin, '-16 -16 0', '16 16 56', s.origin, MOVE_NORMAL, p);
		if (trace_startsolid)
			continue;
		near = 5000;
		for (e = world; (e = find(e, classname, "player")); )
		{
			if (e == p || e.health <= 0 || !e.wg_in)
				continue;
			d = vlen(e.origin - s.origin);
			near = min(near, d);
		}
		near = (wg_mode == WG_DM) ? min(near, 1500) + random() * 400 : random() * 100;
		if (near > bestd)
		{
			bestd = near;
			best = s;
		}
	}
	if (!best && loc >= 10) // every place at the post is taken: home
	{
		p.wg_fell = '0 0 0';
		WG_PlaceAtStart(p, at_once);
		return;
	}
	if (!best)
		best = find(world, classname, "info_player_start");
	setorigin(p, best.origin);
	p.oldorigin = best.origin;
	p.angles = p.v_angle = best.angles;
	p.fixangle = TRUE;
	p.velocity = '0 0 0';
	p.fall_maxspeed = 0;
	p.inair_count = 0;
	p.godmode_finished = time + 2;
	if (!at_once)
	{
		pointparticles(PART_TELEPORT, best.origin);
		sound(p, CHAN_AUTO, "magic/levitateend.wav", 0.7, ATTN_NORM);
	}
};

// /stuck on the field (sv_stuck.qc): back to a start point, but in a
// running battle it is a rescue, not a free reposition: once a minute,
// and no spawn godmode for choosing to move. Warmup/over: free, nobody
// can be hurt then anyway.
void(entity p) WG_Stuck =
{
	if (p.health <= 0 || p.deadflag != DEAD_NO || p.wg_carry || !p.wg_in)
		return;
	if (wg_phase == WGP_FIGHT)
	{
		if (p.wg_stuck_next > time)
		{
			EventLog(p, sprintf("^1You can use /stuck again in %g seconds.\n", ceil(p.wg_stuck_next - time)));
			return;
		}
		p.wg_stuck_next = time + 60;
		WG_PlaceAtStart(p, FALSE);
		p.godmode_finished = time; // the move was your choice: no 2s of godmode on top of it
		return;
	}
	WG_PlaceAtStart(p, FALSE);
};

float(float t) WG_TeamCount =
{
	entity e;
	float n = 0;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_in && e.wg_team == t)
			n++;
	return n;
};

float(float t) WG_TeamReal =
{
	entity e;
	float n = 0;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_in && e.wg_team == t && !e.wg_isbot)
			n++;
	return n;
};

// The side p's party already fights on, 0 = none of them is here
float(entity p) WG_PartySide =
{
	entity e;
	float a, b;
	Party_LoadIfChanged();
	a = Party_MemberSlot(p.loginname);
	if (a < 0)
		return 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e == p || !e.wg_in || e.wg_isbot || !e.wg_team)
			continue;
		b = Party_MemberSlot(e.loginname);
		if (b < 0)
			continue;
		if (pmem_party[b] == pmem_party[a])
			return e.wg_team;
	}
	return 0;
};

void(entity p) WG_Join =
{
	p.wg_kills = p.wg_deaths = p.wg_caps = p.wg_returns = p.wg_botkills = p.wg_carry = p.wg_hurt = 0;
	p.wg_paid_kills = 0;
	p.wg_killpay = WG_KILLPAY_EACH;
	p.wg_stuck_next = 0;
	p.wg_out_until = p.wg_out_left = p.wg_out_back = 0;
	p.wg_joined = time;
	p.wg_home_try = 0;
	p.wg_fell = '0 0 0';
	if (WG_Teams(wg_mode) && !p.wg_isbot)
	{
		float a = WG_TeamReal(WG_CRIMSON), b = WG_TeamReal(WG_AZURE), side = WG_PartySide(p);
		if (!side)
			side = p.wg_side; // what the queue has planned
		if (side && ((side == WG_CRIMSON) ? a : b) < WG_Table[wg_mode].fighters / 2)
			p.wg_team = side;
		else if (a == b)
			p.wg_team = (wg_score[WG_CRIMSON] > wg_score[WG_AZURE]) ? WG_AZURE : (wg_score[WG_CRIMSON] < wg_score[WG_AZURE]) ? WG_CRIMSON : (random() < 0.5) ? WG_CRIMSON : WG_AZURE;
		else
			p.wg_team = (a < b) ? WG_CRIMSON : WG_AZURE;
	}
	p.wg_in = TRUE;
	WG_PlaceAtStart(p, FALSE);
};

// A player has arrived on the field (Stuck_Think, first frame: the .stk file has just been read)
void(entity p) WG_Arrive =
{
	entity me = self;
	// Only somebody the queue sent here joins: wg_go is written by
	// WG_Enter before the transfer and read back from chr/<name>.stk.
	// Landing on the field any other way (a stale arrival, an admin
	// move, a spouse teleport gone astray) used to enrol anybody, at
	// any level, mid-battle. They go home again instead (WG_Frame
	// sends !wg_in players home). A single test server (no cluster)
	// keeps the old join-anybody path: that is how the field is tested.
	if (serverid)
	{
		if (p.wg_go != wg_mode + 1 || p.level < WG_LEVEL)
		{
			p.wg_go = -1; // home again, wherever home was recorded
			p.wg_home_try = 0;
			Stk_Save(p);
			EventLog(p, "^3The Herald did not call you to this battle. You are sent home.\n");
			return;
		}
	}
	if (!WG_CountReal() && wg_phase == WGP_WAIT) // the first one brings the rule with him
	{
		wg_bots = p.wg_gobots;
		wg_phase_end = time + (wg_bots ? WG_WARMUP : WG_WARMUP_REAL);
	}
	p.wg_go = -1; // from here on: home again, whatever happens
	Stk_Save(p);
	p.wg_queue = 0;
	if (p.mount)
		Mount_Off(p);
	if (wg_phase == WGP_OVER)
		return; // sent home by the frame below
	WG_Join(p);
	p.health = p.max_health;
	p.mana = p.max_mana;
	WG_Tell(strcat(WG_Name(p), " joins the battle."));
	self = me;
	wg_next_score = 0;
};

// Back on the overworld
void(entity p) WG_ArriveHome =
{
	p.wg_go = 0;
	Stk_Save(p);
	if (!Map_IsWorld())
		return;
	if (vlen(p.wg_org) < 1)
		return;
	if (!Stk_FindSpot(p, p.wg_org, 64, 32))
		if (!Stk_FindSpot(p, p.wg_org, 256, 128))
			return;
	Stk_MoveTo(p, stk_dest);
	p.angles = [0, p.wg_yaw, 0];
	p.fixangle = TRUE;
	pointparticles(PART_TELEPORT, stk_dest);
	CSEv_Player_SaveChar(p, 0);
};

void(entity p) WG_SendHome =
{
	entity me = self;
	WG_FlagDrop(p);
	if (p.health <= 0 || p.deadflag != DEAD_NO)
	{
		self = p;
		PlayerSpawn(3);
		self = me;
	}
	p.health = p.max_health;
	p.mana = p.max_mana;
	p.incombat = FALSE;
	p.incombat_finished = 0;
	p.wg_team = 0;
	p.wg_home_try = time + 12;
	p.wg_go = -1;
	Stk_Save(p);
	p.stk_xfer_deadline = time + STK_XFER_WAIT;
	if (serverid) // (a single test server has nowhere to send them)
		clustertransfer(p, ":world.hmp");
};

// Killed on the field. attacker may be anybody or nobody (a fall)
void(entity targ, entity attacker) WG_Killed =
{
	// Who the dead player watches until they respawn (WG_Died sends it, cl_wargames.qc WG_KillCam).
	// A fall, your own hand or a creature leaves nobody to watch: the old death camera stays.
	targ.wg_watch = world;
	if (attacker.classname == "player")
		if (attacker != targ)
			targ.wg_watch = attacker;
	if (wg_phase != WGP_FIGHT)
		return;
	if (attacker.classname == "player" && attacker != targ)
	{
		attacker.wg_kills++;
		if (targ.wg_isbot)
			attacker.wg_botkills++;
		else if (targ.wg_killpay > 0) // a human victim only pays out so many kill marks a battle (alt kill-trading)
		{
			targ.wg_killpay--;
			attacker.wg_paid_kills++;
		}
		if (wg_mode == WG_HOLD) // thirty-two of them: only the two it is about
		{
			EventLog(attacker, strcat("^7You defeat ", WG_Name(targ), ".\n"));
			EventLog(targ, strcat(WG_Name(attacker), " defeats you.\n"));
		}
		else
			WG_Tell(strcat(WG_Name(attacker), " defeats ", WG_Name(targ), "."));
		Client_PlaySound(attacker, "wargames/kill.wav");
		Quest_Event(attacker, "wargames", "kill", 1);
		if (wg_mode == WG_DM && attacker.wg_kills >= WG_Table[WG_DM].goal)
			WG_End(0);
	}
	wg_next_score = min(wg_next_score, time + ((wg_mode == WG_HOLD) ? 1.2 : 0.3));
};

void(entity p) WG_Died = // every death (PlayerDeath)
{
	p.respawn_finished = time + WG_RESPAWN;
	p.wg_fell = p.origin;
	if (p.wg_out_until) // died out there: death is the penalty, they respawn inside
	{
		p.wg_out_until = p.wg_out_left = p.wg_out_back = 0;
		WG_SendOut(p, 0);
	}
	if (wg_phase == WGP_FIGHT)
		p.wg_deaths++;
	WG_FlagDrop(p);
	if (Net_IsClient(p)) // watch your killer until you are up again (cl_wargames.qc WG_KillCam)
	{
		WG_Begin(p, WGM_KILLED);
		WriteByte(MSG_MULTICAST, WG_RESPAWN);
		WriteEntity(MSG_MULTICAST, p.wg_watch);
		WriteString(MSG_MULTICAST, p.wg_watch ? p.wg_watch.netname : "");
		multicast('0 0 0', MULTICAST_ONE_R);
	}
};

void(entity p, float place, float won) WG_Pay =
{
	entity e;
	float part, marks, bots_here, real_here, winpay, humankills;

	Quest_Event(p, "wargames", "battle", 1);
	p.wg_games++;
	if (won)
	{
		p.wg_wins++;
		Quest_Event(p, "wargames", "win", 1);
	}
	if (!p.wg_kills && !p.wg_caps && !p.wg_returns && !p.wg_hurt)
	{
		EventLog(p, "^3No Reaper Marks for standing by.\n");
		return;
	}
	part = bound(0.25, (time - p.wg_joined) / max(60, time - wg_started), 1);
	marks = WG_PAY_FIGHT;
	// Human matches pay more (balance: Ascendant chase ~16h at a 50% win rate -> ~12h, ~8h winning);
	// bot matches keep the old rate, out-buffed rather than nerfed.
	// Judged by who is actually on the field at the end, not by the
	// bots-allowed flag the first arrival brought: a full field of real
	// players who merely allowed bots earns the human rate, and the
	// human rate needs WG_PAY_HUMAN_MIN real fighters, so two accounts
	// trading wins pay the bot rate instead.
	bots_here = 0;
	real_here = 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		if (e.wg_isbot)
			bots_here++;
		else
			real_here++;
	}
	winpay = WG_PAY_WIN;
	if (!bots_here)
		if (real_here >= WG_PAY_HUMAN_MIN)
			winpay = WG_PAY_WIN_HUMAN;
	if (won)
		marks += winpay;
	else if (wg_mode == WG_DM && place <= 3)
		marks += winpay / 2;
	humankills = min(p.wg_kills - p.wg_botkills, p.wg_paid_kills);
	if (humankills < 0)
		humankills = 0;
	marks = marks * part + humankills * WG_PAY_KILL + p.wg_botkills * WG_PAY_BOTKILL + ((wg_mode == WG_HOLD) ? min(p.wg_caps, WG_PAY_POSTS) * WG_PAY_POST : p.wg_caps * WG_PAY_CAPTURE) + p.wg_returns * WG_PAY_RETURN;
	marks = ceil(marks);
	p.reaper_marks += marks;
	EventLog(p, sprintf("^5You earn ^7%g Reaper Marks^5. You have %g.\n", marks, p.reaper_marks));
};

void(float winner) WG_End = // winner: the team, 0 in a Deathmatch
{
	entity e, q;
	float place;

	if (wg_phase != WGP_FIGHT)
		return;
	wg_phase = WGP_OVER;
	wg_phase_end = time + WG_OVER_TIME;
	if (WG_Teams(wg_mode))
	{
		if (winner)
			WG_Tell(strcat("^5The battle is over: ", WG_TeamColor(winner), WG_TeamName(winner), "^5 wins!"));
		else
			WG_Tell("^5The battle is over. Neither side has won.");
	}
	else
	{
		e = WG_Leader();
		if (e)
			WG_Tell(strcat("^5The battle is over: ", WG_Name(e), "^5 wins with ", ftos(e.wg_kills), " kills!"));
	}
	WG_Sound("wargames/horn.wav");
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in || e.wg_isbot)
			continue;
		place = 1;
		for (q = world; (q = find(q, classname, "player")); )
			if (q.wg_in && q != e && (q.wg_kills > e.wg_kills || (q.wg_kills == e.wg_kills && q.wg_deaths < e.wg_deaths)))
				place++;
		WG_Pay(e, place, WG_Teams(wg_mode) ? (winner && e.wg_team == winner) : (place == 1 && e.wg_kills > 0));
	}
	WG_ScoreAll();
};

void() WG_Begins =
{
	entity e;
	wg_phase = WGP_FIGHT;
	wg_phase_end = time + WG_Table[wg_mode].seconds;
	wg_started = time;
	wg_score[WG_CRIMSON] = wg_score[WG_AZURE] = 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		e.wg_kills = e.wg_deaths = e.wg_caps = e.wg_returns = e.wg_botkills = e.wg_hurt = 0;
		e.wg_paid_kills = 0;
		e.wg_killpay = WG_KILLPAY_EACH;
		e.wg_stuck_next = 0;
		e.wg_out_until = e.wg_out_left = e.wg_out_back = 0;
		e.wg_joined = time;
		e.wg_fell = '0 0 0';
		e.health = e.max_health;
		e.mana = e.max_mana;
		e.stamina = 100;
		WG_PlaceAtStart(e, FALSE);
	}
	if (wg_mode == WG_CTF)
	{
		WG_FlagHome(WG_CRIMSON);
		WG_FlagHome(WG_AZURE);
	}
	if (wg_mode == WG_HOLD)
		WG_PostsReset();
	WG_Tell("^5Fight!");
	WG_Sound("wargames/horn.wav");
	wg_next_score = 0;
};

void() WG_TellNodes =
{
	wg_next_tell = time + 2;
	clusterevent("", Social_NodeToken(), "tr_wg", strcat(sprintf("%g:%g:%g:%g:%g", wg_mode, wg_closing ? -1 : wg_phase, WG_CountReal(), wg_bots, max(0, ceil(wg_phase_end - time))),
		sprintf(":%g:%g:%g", WG_TeamReal(WG_CRIMSON), WG_TeamReal(WG_AZURE), (wg_score[WG_CRIMSON] == wg_score[WG_AZURE]) ? 0 : (wg_score[WG_CRIMSON] < wg_score[WG_AZURE]) ? WG_CRIMSON : WG_AZURE)));
};

void() WG_Close =
{
	entity e;
	if (wg_closing)
		return;
	wg_closing = TRUE;
	WG_TellNodes();
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_isbot)
			dropclient(e);
	print("War Games: ", WG_Table[wg_mode].place, " is empty, this node closes\n");
	localcmd("wait\nwait\nwait\nwait\nquit\n"); // the news goes out first
};

// Every player, every frame (PlayerPostThink_Game)
void(entity p) WG_PlayerFrame =
{
	if (!p.wg_in)
		return;
	p.zonename = WG_Table[wg_mode].place;
	p.combatlog_exempt = TRUE; // leaving a battle costs its reward, not gold
	p.pvp = (wg_phase == WGP_FIGHT) ? 1 : 0;
	p.pvp_autoflagged = FALSE;
	p.pvpenable_count = 0;
	p.music = p.old_music = MUSIC_COMBAT;
	if (wg_phase != WGP_FIGHT)
		p.godmode_finished = max(p.godmode_finished, time + 0.3);
	if (p.deadflag != DEAD_NO)
	{
		if (time > p.respawn_finished + 1 && !p.wg_isbot) // up again without a key
		{
			entity me = self;
			self = p;
			PlayerSpawn(3);
			self = me;
		}
		return;
	}
	p.wg_watch = world; // up again: nobody to watch, and the cull exemption ends
	WG_OutsideFrame(p); // leaving the field forfeits the battle (grace, then the boot)
};

// StartFrame, on every map
void() WG_Frame =
{
	entity e;
	float n;

	if (wg_mode < 0)
	{
		if (Map_IsWorld() && time >= wg_next)
		{
			wg_next = time + 1;
			WG_QueueThink();
		}
		return;
	}
	if (!wg_nav_done)
	{
		wg_nav_done = TRUE;
		WG_NavInit();
	}
	if (wg_closing)
		return;
	if (wg_mode == WG_CTF && wg_phase == WGP_FIGHT)
		WG_FlagsFrame();
	if (wg_mode == WG_HOLD)
		WG_PostsFrame();
	if (time >= wg_next_score)
		WG_ScoreAll();
	if (time >= wg_next_tell)
		WG_TellNodes();
	if (time < wg_next)
		return;
	wg_next = time + 0.5;

	// those who want to go, or came when it was over
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.wg_isbot || !e.loggedin || !e.stk_loaded)
			continue;
		if (!e.wg_in || (wg_phase == WGP_OVER && time > wg_phase_end))
			if (time >= e.wg_home_try)
				WG_SendHome(e);
	}

	n = WG_CountReal();
	if (SpinDown_ClientCount() > 0)
		wg_empty = 0;
	else
	{
		if (!wg_empty)
			wg_empty = time;
		if (serverid && time - wg_empty > ((wg_phase == WGP_WAIT) ? 75 : 3)) // over and everybody gone, or nobody ever came
		{
			WG_Close();
			return;
		}
	}

	if (wg_phase == WGP_WAIT)
	{
		if (!n)
		{
			wg_phase_end = time + WG_WARMUP;
			return;
		}
		if (wg_bots)
			WG_BotsFill();
		if (time < wg_phase_end)
		{
			if (!wg_bots && wg_phase_end > time + WG_WARMUP && WG_HasFoes())
				wg_phase_end = time + WG_WARMUP; // the second one is here
			return;
		}
		if (!wg_bots && !WG_HasFoes())
		{
			WG_Tell("^3Nobody else has come. Back to where you were.");
			wg_phase = WGP_OVER;
			wg_phase_end = time + 3;
			return;
		}
		WG_Begins();
	}
	else if (wg_phase == WGP_FIGHT)
	{
		if (wg_bots)
			WG_BotsFill();
		if (time > wg_phase_end)
			WG_End((wg_score[WG_CRIMSON] == wg_score[WG_AZURE]) ? 0 : (wg_score[WG_CRIMSON] > wg_score[WG_AZURE]) ? WG_CRIMSON : WG_AZURE);
		else if (!wg_bots && !WG_HasFoes())
		{
			WG_Tell("^3Everybody else has left the field.");
			WG_End(WG_Teams(wg_mode) ? (WG_TeamReal(WG_CRIMSON) ? WG_CRIMSON : WG_AZURE) : 0);
		}
	}
	else if (!serverid && time > wg_phase_end + 2) // a single test server: the next one
	{
		for (e = world; (e = find(e, classname, "player")); )
			if (!e.wg_in && e.loggedin)
				WG_Join(e);
		wg_phase = WGP_WAIT;
		wg_phase_end = time + WG_WARMUP;
	}
};

// worldspawn
void() WG_Init =
{
	WG_FindMode();
	if (wg_mode >= 0) // the engine's own limit is 8 players. Slots, bots included: sv_playerslots in default.cfg
		if (cvar("maxclients") < 48)
			cvar_set("maxclients", "48");
	precache_sound("wargames/horn.wav");
	precache_sound("wargames/taken.wav");
	precache_sound("wargames/return.wav");
	precache_sound("wargames/capture.wav");
	precache_sound("wargames/kill.wav");
	wg_phase = WGP_WAIT;
	wg_phase_end = time + WG_WARMUP;
	wg_bots = TRUE;
	wg_closing = wg_empty = wg_next = wg_next_score = wg_next_tell = 0;
};

// The player leaves this node, or logs out
void(entity p) WG_PlayerLeft =
{
	// Disconnecting mid-fight is a forfeit like any other (recheck
	// 2027-01-01): no marks, queue shut until the battle would have
	// ended -- Alt-F4 must not dodge the ban /leavebattle earns.
	// Gated on FIGHT so the legit transfer home after the battle
	// (phase OVER, or already forfeited wg_in FALSE) never bans.
	if (p.wg_in && !p.wg_isbot && wg_phase == WGP_FIGHT)
	{
		WG_Tell(strcat(WG_Name(p), " has left the battle and forfeits it."));
		WG_Forfeit(p, WG_Outside(p));
	}
	else
		WG_FlagDrop(p);
	p.wg_watch = world;
	if (p.wg_in && !p.wg_isbot && wg_mode >= 0)
		WG_Tell(strcat(WG_Name(p), " has left the battle."));
	p.wg_in = p.wg_queue = p.wg_ready = p.wg_go = p.wg_team = p.wg_carry = p.wg_side = 0;
	p.wg_out_until = p.wg_out_left = p.wg_out_back = 0;
	p.wg_nobots = p.wg_wins = p.wg_games = 0;
	p.wg_ban_day = p.wg_ban_sec = 0; // reloaded from chr/<name>.stk on the next node
	p.wg_org = '0 0 0';
	wg_next_score = 0;
};
