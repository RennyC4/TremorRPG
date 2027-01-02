//
// NPCs, most are defined in the maps themselves (hmp / bsp)
//

void(entity targ, entity client) SendNPCInventory;
void(entity player) DeleteInventory;
void() npc_ai_think;
// Vendor stock cache (sv_itemcache.qc, compiled after this file).
float(string npcname) VendorCache_Count;
string(string npcname, float at) VendorCache_Item;
float(string npcname, float at) VendorCache_ItemPrice;
.string npc_dialog; // reference npc file scripts

.string npc_quests;
.string npc_turnins;

//
// People and the story (2026-12-28, The Long Night)
//
//   set_npc "show" "<condition>"  only players for whom it holds see this one, can talk to it, get its "!"
//   set_npc "hide" "<condition>"  the other way round
//   set_npc "nightonly" "1"       only at night
//   npc/<Name>_s.txt              lines that depend on the story. "@ a b" starts a block that is said instead of npc/<Name>_d.txt when all its
//                                 conditions hold (the last such block counts), "@+ a b" one that is added underneath. Text runs to the next "@".
// Conditions: <quest> = accepted, or past that. <quest>+ = its objectives are done, or past that. <quest>! = turned in. night, day, vampire.
//             "-" in front turns one round. None at all = always. Several people of one name share files: Quazzon stands in seven places, everybody sees one.
//
.string show;
.string hide;
.float nightonly;
.string npc_story;

float(entity p, string c) Story_Condition =
{
	float neg = FALSE, yes = FALSE, slot, st, kind = 0;
	string tail;

	if (substring(c, 0, 1) == "@") // "@vampire" in a map key
		c = substring(c, 1, strlen(c));
	if (substring(c, 0, 1) == "-")
	{
		neg = TRUE;
		c = substring(c, 1, strlen(c));
	}
	if (c == "")
		return TRUE;
	if (c == "night" || c == "day")
	{
		float h = DayNight_Hour();
		yes = (h >= DN_NIGHT_START || h < DN_NIGHT_END);
		if (c == "day")
			yes = !yes;
	}
	else if (c == "vampire")
	{
#ifdef VAMP_QUEST
		yes = Is_Vampire(p) ? TRUE : FALSE;
#endif
	}
	else
	{
		tail = substring(c, strlen(c) - 1, 1);
		if (tail == "+")
			kind = 1;
		else if (tail == "!")
			kind = 2;
		if (kind)
			c = substring(c, 0, strlen(c) - 1);
		slot = Quest_PlayerHas(p, c);
		if (slot >= 0)
		{
			st = p.player_quest_status[slot];
			if (p.player_quest_completions[slot] > 0 || st == QUEST_TURNEDIN)
				yes = TRUE;
			else if (st == QUEST_COMPLETE)
				yes = (kind < 2);
			else if (st == QUEST_ACTIVE)
				yes = (kind == 0);
		}
	}
	return neg ? !yes : yes;
};

// all of them, separated by spaces
float(entity p, string list) Story_Conditions =
{
	float pos;
	string c;
	list = strtrim(list);
	while (list != "")
	{
		pos = strstrofs(list, " ", 0);
		if (pos >= 0)
		{
			c = substring(list, 0, pos);
			list = strtrim(substring(list, pos + 1, strlen(list)));
		}
		else
		{
			c = list;
			list = "";
		}
		if (!Story_Condition(p, c))
			return FALSE;
	}
	return TRUE;
};

// Is this one there for this player?
float(entity npc, entity p) NPC_Shown =
{
	if (!npc.nightonly && npc.show == "" && npc.hide == "")
		return TRUE;
	if (!p)
		return TRUE; // demo recording
	if (p.classname != "player" || !p.loggedin)
		return FALSE;
	if (npc.nightonly)
		if (!Story_Condition(p, "night"))
			return FALSE;
	if (npc.show != "")
		if (!Story_Conditions(p, npc.show))
			return FALSE;
	if (npc.hide != "")
		if (Story_Conditions(p, npc.hide))
			return FALSE;
	return TRUE;
};

// What they say to this player. "said" is what they would say without the story: npc_dialog, and whatever others have added to it
string(entity npc, entity p, string said) NPC_StoryText =
{
	string story = npc.npc_story;
	string text = said;
	string before = "";
	string add = "", cur = "", line;
	float len = strlen(story), pos = 0, end, mode = 0;

	if (len < 1)
		return said;
	if (npc.npc_dialog != "")
	{
		end = strstrofs(said, npc.npc_dialog, 0);
		if (end > 0) // a remark in front of it stays in front (Vamp_NpcText, sv_vampire.qc)
		{
			before = substring(said, 0, end);
			text = npc.npc_dialog;
		}
	}
	while (pos <= len)
	{
		end = strstrofs(story, "\n", pos);
		if (end < 0)
			end = len;
		line = strtrim(substring(story, pos, end - pos));
		pos = end + 1;
		if (substring(line, 0, 1) != "@")
		{
			if (mode)
				cur = strcat(cur, line, "\n");
			if (pos <= len)
				continue;
		}
		// a block ends here
		cur = strtrim(cur);
		if (mode == 1)
			text = cur;
		else if (mode == 2)
			add = (add == "") ? cur : strcat(add, "\n\n", cur);
		cur = "";
		mode = 1;
		line = substring(line, 1, strlen(line));
		if (substring(line, 0, 1) == "+")
		{
			mode = 2;
			line = substring(line, 1, strlen(line));
		}
		if (!Story_Conditions(p, line))
			mode = 0;
		else if (strstrofs(line, "vampire", 0) >= 0 && strstrofs(line, "-vampire", 0) < 0)
			before = ""; // they have something of their own to say about that
	}
	text = strcat(before, strtrim(text));
	if (add == "")
		return text;
	return strcat(text, "\n\n", add);
};

// Everybody whose being there depends on something is looked at again. Quests: from NPC_SendMarkers. Night, and players who turn into vampires: this clock
.float npc_keyed;
entity npc_clock;
void() NPC_RefreshKeyed =
{
	entity n;
	for (n = world; (n = findfloat(n, npc_keyed, TRUE)); )
		n.SendFlags |= 1;
};
void() NPC_ClockThink =
{
	entity n;
	for (n = world; (n = findfloat(n, npc_keyed, TRUE)); )
	{
		if (n.nightonly || strstrofs(n.show, "vampire", 0) >= 0)
			n.SendFlags |= 1;
	}
	self.nextthink = time + 4;
};

#define NPC_USE_RANGE 160 // slightly more than USEDISTANCE to allow for hull size / small movements

// Is the player still close to the NPC they last talked to?
float(entity player) NPC_PlayerNear =
{
	entity npc;

	npc = player.npc_last_talk;

	if (!npc)
		return FALSE;

	if (npc.classname != "npc")
		return FALSE;

	if (vlen(player.origin - npc.origin) > NPC_USE_RANGE)
		return FALSE;

	return TRUE;
};

// Does a newline separated list (npc_quests / npc_turnins) contain this quest id?
float(string list, string id) NPC_ListHas =
{
	string line;
	string entry;
	float pos;

	line = list;

	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);

		if (pos >= 0)
		{
			entry = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			entry = line;
			line = "";
		}

		if (strtolower(entry) == id)
			return TRUE;
	}

	return FALSE;
};

// Is the player standing next to an NPC that offers this quest? Used by the
// quest preview handler in sv_quest.qc, which is compiled before the npc_*
// fields are declared here, so it can't read npc_quests itself.
float(entity player, string id) NPC_OffersQuest =
{
	if (!NPC_PlayerNear(player))
		return FALSE;
	return NPC_ListHas(player.npc_last_talk.npc_quests, id);
};

//
// Greeting / farewell voice lines, like WoW: a random line when the dialogue opens and when you leave.
// Files: sound/npc/greet_m1..12, bye_m1..10, greet_f1..12, bye_f1..10 (.wav)
// Played only to the player talking. Gender comes from the map key "gender" ("Male" / "Female"),
// otherwise from the model name (models/wizard_f.glb = female, anything else = male).
//
#define NPC_VOICE_GREET_M 12
#define NPC_VOICE_BYE_M 10
#define NPC_VOICE_GREET_F 12
#define NPC_VOICE_BYE_F 10
#define NPC_VOICE_GREET_DELAY 1.5 // spam-clicking an NPC doesn't stack greetings

.float npc_greet_last; // last line heard, never the same one twice in a row
.float npc_bye_last;
.float npc_greet_finished;

float(entity npc) NPC_IsFemale =
{
	string g;

	g = strtolower(npc.gender);
	if (g == "female" || g == "f")
		return TRUE;
	if (g == "male" || g == "m")
		return FALSE;

	if (strstrofs(strtolower(npc.model), "_f.", 0) >= 0)
		return TRUE;
	if (strstrofs(strtolower(npc.model), "folk_f", 0) >= 0) // folk_f1 .. folk_f3: Hazel and Rosie had a man's voice (2026-12-29)
		return TRUE;

	return FALSE;
};

void(entity npc, entity player, float farewell) NPC_PlayVoice =
{
	string prefix;
	float count, last, n;

	if (!npc || npc.classname != "npc")
		return;

	if (farewell)
	{
		last = player.npc_bye_last;
		if (NPC_IsFemale(npc))
		{
			prefix = "bye_f";
			count = NPC_VOICE_BYE_F;
		}
		else
		{
			prefix = "bye_m";
			count = NPC_VOICE_BYE_M;
		}
	}
	else
	{
		if (time < player.npc_greet_finished)
			return;

		last = player.npc_greet_last;
		if (NPC_IsFemale(npc))
		{
			prefix = "greet_f";
			count = NPC_VOICE_GREET_F;
		}
		else
		{
			prefix = "greet_m";
			count = NPC_VOICE_GREET_M;
		}
	}

	n = floor(random() * count) + 1;
	if (n > count)
		n = count;
	if (n == last && count > 1) // skip the line they just heard
	{
		n = n + 1;
		if (n > count)
			n = 1;
	}

	if (farewell)
		player.npc_bye_last = n;
	else
	{
		player.npc_greet_last = n;
		player.npc_greet_finished = time + NPC_VOICE_GREET_DELAY;
	}

	Client_PlaySound(player, sprintf("npc/%s%g.wav", prefix, n));
};

float(entity npc, entity player) NPC_CountAvailableQuests;
float(entity npc, entity player) NPC_CountTurnInQuests;

//
// Helper functions
//

void(entity npc) NPC_LoadDialogue =
{
	string contents = "";
	string line = "";
	string filename;
	float f;

	filename = strcat("npc/", npc.netname, "_d.txt");

	f = fopen(filename, FILE_READ);

	if (f < 0)
	{
		npc.npc_dialog = "";
		return;
	}

	while ((line = fgets(f)))
		contents = strcat(contents, line, "\n");

	fclose(f);

	npc.npc_dialog = contents;
};

// npc/<Name>_s.txt: lines that depend on the story (NPC_StoryText)
void(entity npc) NPC_LoadStory =
{
	string contents = "";
	string line;
	float f;

	npc.npc_story = "";
	f = fopen(strcat("npc/", npc.netname, "_s.txt"), FILE_READ);
	if (f < 0)
		return;
	while ((line = fgets(f)))
		contents = strcat(contents, line, "\n");
	fclose(f);
	npc.npc_story = contents;
};

#define NPC_MAX_LISTED_QUESTS 32 // must match the client's npc_available_id / npc_turnin_id arrays
#define NPC_DIALOGUE_CHUNK 1000 // characters per packet, keeps every message well under the size limit

string npc_send_id[NPC_MAX_LISTED_QUESTS];
string npc_send_name[NPC_MAX_LISTED_QUESTS];
float npc_send_repeatable[NPC_MAX_LISTED_QUESTS]; // dialogue marker colour: repeatable = blue, else green "!" / gold "?"
float npc_send_left[NPC_MAX_LISTED_QUESTS]; // NPC_CollectCooldowns: seconds until the quest can be taken again

// One pass over a newline separated quest list: keep the quests this player can be offered
// (or turn in), up to NPC_MAX_LISTED_QUESTS. Results go in npc_send_id / npc_send_name.
float(entity player, string list, float turnins) NPC_CollectQuests =
{
	float n = tokenizebyseparator(list, "\n");
	float count = 0;
	float i;
	string id;
	entity q;

	for (i = 0; i < n && count < NPC_MAX_LISTED_QUESTS; i++)
	{
		id = strtolower(strtrim(argv(i)));
		if (id == "")
			continue;

		if (turnins)
		{
			if (!Quest_CanTurnIn(player, id))
				continue;
		}
		else if (!Quest_CanOffer(player, id))
			continue;

		q = Quest_Find(id);
		if (!q)
			continue;

		// Offers are only listed once the player meets the quest's level
		// (Quest_Accept refuses below it anyway). The grey "soon" marker
		// still teases quests within NPC_MARKER_SOON_LEVELS levels.
		if (!turnins && q.quest_level > player.level)
			continue;

		npc_send_id[count] = q.quest_id;
		npc_send_name[count] = q.quest_name;
		npc_send_repeatable[count] = q.quest_repeatable ? TRUE : FALSE;
		count++;
	}

	return count;
};

// Repeatable quests this NPC offers that the player turned in and that are still on cooldown.
// They are listed greyed out with a timer in the dialogue window. Results go in npc_send_id /
// npc_send_name / npc_send_left.
float(entity player, string list) NPC_CollectCooldowns =
{
	float n = tokenizebyseparator(list, "\n");
	float count = 0;
	float i;
	float slot;
	float left;
	string id;
	entity q;

	for (i = 0; i < n && count < NPC_MAX_LISTED_QUESTS; i++)
	{
		id = strtolower(strtrim(argv(i)));
		if (id == "")
			continue;

		q = Quest_Find(id);
		if (!q || !q.quest_repeatable)
			continue;

		slot = Quest_PlayerHas(player, id);
		left = Quest_CooldownLeft(player, slot); // 0 unless turned in and still cooling down (no tokenize inside)
		if (left <= 0)
			continue;

		npc_send_id[count] = q.quest_id;
		npc_send_name[count] = q.quest_name;
		npc_send_left[count] = left;
		count++;
	}

	return count;
};

void(entity npc, entity player) NPC_SendDialogue =
{
	float i;
	float count;
	float len;
	string text;

	text = npc.npc_dialog;
	if (text == "")
		text = "I have nothing to say.";
	text = Vamp_NpcText(npc, player, text); // people notice (sv_vampire.qc)

	text = NPC_StoryText(npc, player, text); // what they say depends on the story

	//
	// Dialogue text in its own packets, split so any amount of text fits
	//

	len = strlen(text);
	for (i = 0; i == 0 || i < len; i += NPC_DIALOGUE_CHUNK)
	{
		msg_entity = player;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_NPCDIALOGUE);
		WriteByte(MSG_MULTICAST, (i == 0) ? 0 : 1); // 0 = new text, 1 = append
		WriteString(MSG_MULTICAST, substring(text, i, NPC_DIALOGUE_CHUNK));
		multicast([0,0,0], MULTICAST_ONE_R);
	}

	//
	// NPC name and quest lists
	//

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_NPCINFO);

	WriteString(MSG_MULTICAST, npc.netname);

	count = NPC_CollectQuests(player, npc.npc_quests, FALSE); // available
	WriteByte(MSG_MULTICAST, count);
	for (i = 0; i < count; i++)
	{
		WriteString(MSG_MULTICAST, npc_send_id[i]);
		WriteString(MSG_MULTICAST, npc_send_name[i]);
		WriteByte(MSG_MULTICAST, npc_send_repeatable[i]);
	}

	count = NPC_CollectQuests(player, npc.npc_turnins, TRUE); // ready to turn in
	WriteByte(MSG_MULTICAST, count);
	for (i = 0; i < count; i++)
	{
		WriteString(MSG_MULTICAST, npc_send_id[i]);
		WriteString(MSG_MULTICAST, npc_send_name[i]);
		WriteByte(MSG_MULTICAST, npc_send_repeatable[i]);
	}

	count = NPC_CollectCooldowns(player, npc.npc_quests); // repeatable, on cooldown (shown greyed out)
	WriteByte(MSG_MULTICAST, count);
	for (i = 0; i < count; i++)
	{
		WriteString(MSG_MULTICAST, npc_send_id[i]);
		WriteString(MSG_MULTICAST, npc_send_name[i]);
		WriteFloat(MSG_MULTICAST, npc_send_left[i]); // seconds left
	}

	multicast([0,0,0], MULTICAST_ONE_R);
};

float(entity npc, entity player) NPC_CountAvailableQuests =
{
	string line;
	string id;
	float count;
	float pos;

	count = 0;

	line = npc.npc_quests;
	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);

		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(id);
		if (Quest_CanOffer(player, id))
			count++;
	}

	return count;
};


float(entity npc, entity player) NPC_CountTurnInQuests =
{
	string line;
	string id;
	float count;
	float pos;

	count = 0;

	line = npc.npc_turnins;
	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);

		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(id);
		if (Quest_CanTurnIn(player, id))
			count++;
	}

	return count;
};

//
// NPC_CommitState - Networking, mostly used for monsters / npcs
//
// Snapshot of the last sent values. Origin / velocity are NOT snapshotted here: they have dead zones
// (Monster_SendFlags / Ally_SendFlags), so they are snapshotted there, only when actually sent —
// snapshotting them here every think would move the baseline under unsent drift and the client
// would never catch up.
//
void(entity e) NPC_CommitState =
{
    e.last_angles = e.angles;
    e.last_angles_q = [Net_AngleQ(e.angles_x), Net_AngleQ(e.angles_y), Net_AngleQ(e.angles_z)]; // angles as sent
    e.last_flags = e.flags;
    e.last_effects = e.effects;
    e.last_health = e.health;
    e.last_max_health = e.max_health;
    e.last_modelindex = e.modelindex;
    e.last_main_hand = e.main_hand;
    e.last_off_hand = e.off_hand;
    e.last_anistate = e.anistate;
    e.last_attack_speed = e.attack_speed;
    e.last_attack_seq = e.attack_seq;
	e.last_alpha = e.alpha;
	e.last_displayname = e.displayname;
	e.last_speed = e.speed;
	e.last_level = e.level;
	e.last_ai_mode = e.ai_mode;
	e.last_movetype = e.movetype;
};

void(string id) CSEv_QuestAccept_s =
{
	entity q;

	id = strtolower(id);

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!Quest_FloodOk(self))
		return;

	// Must be near an NPC that actually offers this quest
	if (!NPC_PlayerNear(self) || !NPC_ListHas(self.npc_last_talk.npc_quests, id))
		return;

	Quest_Accept(self, id);
	q = Quest_Find(id);

	// Quest_Accept can refuse (level too low, prerequisite, etc), don't show the accepted popup in that case
	if (!Quest_IsActive(self, id))
	{
		if (self.npc_last_talk)
			NPC_SendDialogue(self.npc_last_talk, self);

		self.menu = MENU_DIALOGUE;
		return;
	}

	msg_entity = self;

	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUEST_NOTIFY); // the client uses progs/q_acpt.png itself (the path used to be sent every time)

	if (q)
		WriteString(MSG_MULTICAST, q.quest_name);
	else
		WriteString(MSG_MULTICAST, "");

	multicast([0,0,0], MULTICAST_ONE_R);

	if (self.npc_last_talk)
		NPC_SendDialogue(self.npc_last_talk, self);

	self.menu = MENU_DIALOGUE;
};

void(string id) CSEv_QuestTurnIn_s =
{
	id = strtolower(id);

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!Quest_FloodOk(self))
		return;

	// Must be near an NPC that actually takes this quest. The dialogue is only
	// re-sent when the turn-in actually proceeded: it used to be sent
	// unconditionally, even when refused for distance or when npc_last_talk
	// was world. (Quest_TurnIn itself is void, so "proceeded" here means the
	// near-NPC + turn-in-list gate passed.)
	if (NPC_PlayerNear(self) && NPC_ListHas(self.npc_last_talk.npc_turnins, id))
	{
		Quest_TurnIn(self, id);
		if (self.npc_last_talk)
			NPC_SendDialogue(self.npc_last_talk, self);
	}
};

// Talking to an NPC whose repeatable quest is on cooldown: say when it's back
void(entity npc, entity player) NPC_NotifyCooldowns =
{
	string line;
	string id;
	float pos;
	float slot;
	float left;
	entity q;

	line = npc.npc_quests;
	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);
		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(strtrim(id));
		if (id == "")
			continue;

		slot = Quest_PlayerHas(player, id);
		left = Quest_CooldownLeft(player, slot);
		if (left <= 0)
			continue;

		q = Quest_Find(id);
		if (!q)
			continue;

		EventLog(player, sprintf("^3%s^7 can be repeated in %g min\n", q.quest_name, ceil(left / 60)));
	}
};

void() npc_use =
{
	if (!self.user)
		return;
	// A dead or not-yet-logged-in player can't talk to an NPC (same guard as
	// CSEv_UseItem_s / CSEv_EquipSpell_s). self.user is the player pressing use.
	if (self.user.classname != "player" || !self.user.loggedin || self.user.health <= 0 || self.user.deadflag == DEAD_DEAD)
		return;
	if (self.user.menu != MENU_OFF)
		return;
	if (!NPC_Shown(self, self.user))
		return;

	self.user.npc_last_talk = self;
	self.user.velocity = [0, 0];

	DeleteInventory(self); // clear any inventory first, fixes gold doubling

	if (!self.type) //type 0, regular NPC; may or may not buy/sell items
	{
		// Grab NPC inventory from the vendor cache (sv_itemcache.qc): each stock file is
		// parsed once per server run, instead of on every talk. NPCs use item count as the
		// buying price, so the stock price is added as the item's count, as before.
		self.read_inv_count = VendorCache_Count(self.netname);
		if (self.read_inv_count > 0)
		{
			float i;
			for (i = 0; i < self.read_inv_count; i++)
			{
				AddToInventory(self, VendorCache_Item(self.netname, i), 0);
				AddToInventory(self, VendorCache_Item(self.netname, i), VendorCache_ItemPrice(self.netname, i));
			}
			SendNPCInventory(self, self.user); // Send NPC inventory to CSQC
			self.user.npc_vendor = 1; // Buy/Sell button
		}
		else // no item list found for npc
		{
			SendNPCInventory(self, self.user); // Clear NPC inventory when they have nothing either
			self.user.npc_vendor = 0; // CSQC: don't draw buy button for player
		}
	}
	else if (self.type == 1) // type 1, banking npc
		self.user.npc_vendor = 2; // Banking button
	else if (self.type == 2)
		self.user.npc_vendor = 3; // Sell wood button
	else if (self.type == 3)
		self.user.npc_vendor = 4; // Barber button (skin / hair colour, sv_appearance.qc)
	else if (self.type == 4)
		self.user.npc_vendor = 5; // Smithing button (sv_job_smithing.qc)
	else if (self.type == WG_NPC)
		self.user.npc_vendor = 6; // War Games button (sv_wargames.qc)

	Quest_Event(self.user, "talk", strtolower(self.netname), 1); // quest update tracking
	NPC_NotifyCooldowns(self, self.user);

	// Open player NPC window
	NPC_SendDialogue(self, self.user);

	self.user.menu = MENU_DIALOGUE;
	Client_PlaySound(self.user, "menu/menu_open.wav");
	NPC_PlayVoice(self, self.user, FALSE); // greeting
};

float(entity ePVEnt, float flChanged) NPC_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;
	if (self.npc_keyed)
		if (!NPC_Shown(self, ePVEnt)) // "show" / "hide"
			return FALSE;

	WriteByte(MSG_ENTITY, ENT_NPC);

	WriteShort(MSG_ENTITY, self.modelindex);

	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);

	WriteCoord(MSG_ENTITY, self.angles_x);
	WriteCoord(MSG_ENTITY, self.angles_y);
	WriteCoord(MSG_ENTITY, self.angles_z);

	WriteByte(MSG_ENTITY, self.part_vfx + (self.npc_keyed ? 128 : 0)); // 128: not solid, some players don't see this one

	return TRUE;
};

void(entity npc) NPC_LoadQuests =
{
	float f;
	string line;
	string filename;

	// Prevent duplicates if called again
	npc.npc_quests = "";
	npc.npc_turnins = "";

	filename = strcat("npc/", npc.netname, "_q.txt");

	f = fopen(filename, FILE_READ);

	if (f < 0)
		return;


	while ((line = fgets(f)))
	{
		line = strtrim(line);

		if (line == "")
			continue;


		if (substring(line, 0, 6) == "offer=")
		{
			npc.npc_quests =
				strcat(npc.npc_quests,
				substring(line, 6, strlen(line)),
				"\n");
		}

		else if (substring(line, 0, 7) == "turnin=")
		{
			npc.npc_turnins =
				strcat(npc.npc_turnins,
				substring(line, 7, strlen(line)),
				"\n");
		}
	}

	fclose(f);
};

//
// Check if NPC has an available quest
//
// Returns quest id or ""
//

// ============================================================
// QUEST MARKERS ("!" / "?" over NPC heads, like World of Warcraft)
// ============================================================

#define NPC_MARKER_NONE 0
#define NPC_MARKER_AVAILABLE 1 // gold "!" a quest can be accepted
#define NPC_MARKER_TURNIN 2 // gold "?" a finished quest can be turned in
#define NPC_MARKER_INPROGRESS 3 // grey "?" a quest for this NPC is still in progress
#define NPC_MARKER_SOON 4 // grey "!" a quest unlocks within NPC_MARKER_SOON_LEVELS levels
#define NPC_MARKER_AVAILABLE_REPEATABLE 5 // light blue "!" only repeatable quests can be accepted
#define NPC_MARKER_TURNIN_REPEATABLE 6 // light blue "?" only repeatable quests can be turned in
#define NPC_MARKER_SOON_LEVELS 3
#define NPC_MAX_MARKERS 64 // must match the client's npc_marker arrays

.float npc_marker_tmp;

// Which marker this NPC shows for this player, most important first (like WoW):
// gold "?" ready to turn in > gold "!" can accept > grey "?" in progress > grey "!" unlocks soon.
// Repeatable-only markers are light blue, and only show when NO non-repeatable
// quest can be turned in or accepted: any non-repeatable quest wins over them.
float(entity npc, entity player) NPC_MarkerFor =
{
	string line;
	string id;
	float pos;
	entity q;
	float in_progress = FALSE;
	float soon = FALSE;
	float repeatable_turnin = FALSE;
	float repeatable_available = FALSE;

	line = npc.npc_turnins;
	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);
		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(strtrim(id));
		if (id == "")
			continue;

		if (Quest_CanTurnIn(player, id))
		{
			q = Quest_Find(id);
			if (q)
			{
				if (!q.quest_repeatable)
					return NPC_MARKER_TURNIN;
				repeatable_turnin = TRUE;
			}
			else
				return NPC_MARKER_TURNIN;
		}

		if (Quest_IsActive(player, id))
			in_progress = TRUE;
	}

	line = npc.npc_quests;
	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);
		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(strtrim(id));
		if (id == "" || !Quest_CanOffer(player, id))
			continue;

		q = Quest_Find(id);
		if (!q)
			continue;

		if (q.quest_level <= player.level) // Quest_Accept refuses quests above your level
		{
			if (!q.quest_repeatable)
				return NPC_MARKER_AVAILABLE;
			repeatable_available = TRUE;
		}

		if (q.quest_level <= player.level + NPC_MARKER_SOON_LEVELS)
			soon = TRUE;
	}

	if (repeatable_turnin)
		return NPC_MARKER_TURNIN_REPEATABLE;
	if (repeatable_available)
		return NPC_MARKER_AVAILABLE_REPEATABLE;

	if (in_progress)
		return NPC_MARKER_INPROGRESS;
	if (soon)
		return NPC_MARKER_SOON;

	return NPC_MARKER_NONE;
};

// Send this player the markers for every NPC that has one. Called whenever their quests change
// (Quest_SendLog), on level up and on character creation.
void(entity player) NPC_SendMarkers =
{
	entity npc;
	float count = 0;
	float sent = 0;

	if (player.classname != "player")
		return;

	for (npc = find(world, classname, "npc"); npc; npc = find(npc, classname, "npc"))
	{
		npc.npc_marker_tmp = NPC_MARKER_NONE;
		if (!npc.npc_keyed || NPC_Shown(npc, player))
			npc.npc_marker_tmp = NPC_MarkerFor(npc, player);
		if (npc.npc_marker_tmp != NPC_MARKER_NONE)
			count++;
	}

	if (count > NPC_MAX_MARKERS)
		count = NPC_MAX_MARKERS;

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_NPCMARKERS);
	WriteByte(MSG_MULTICAST, count);

	for (npc = find(world, classname, "npc"); npc && sent < count; npc = find(npc, classname, "npc"))
	{
		if (npc.npc_marker_tmp == NPC_MARKER_NONE)
			continue;

		WriteEntity(MSG_MULTICAST, npc);
		WriteByte(MSG_MULTICAST, npc.npc_marker_tmp);
		sent++;
	}

	multicast([0,0,0], MULTICAST_ONE_R);
	NPC_RefreshKeyed(); // a quest changed: who is there may have, too
};

string(entity npc, entity player) NPC_HasAvailableQuest =
{
	string line;
	float pos;
	string id;

	line = npc.npc_quests;

	while (line != "")
	{
		pos = strstrofs(line, "\n", 0);

		if (pos >= 0)
		{
			id = substring(line, 0, pos);
			line = substring(line, pos + 1, strlen(line));
		}
		else
		{
			id = line;
			line = "";
		}

		id = strtolower(id);

		if (Quest_CanOffer(player, id))
			return id;
	}

	return "";
};


//
// npc entity
//
void() set_npc =
{
	precache_model(self.model);

	self.solid = SOLID_SLIDEBOX;
	self.movetype = MOVETYPE_STEP;

	if (!self.max_health)
		self.health = 1;
	else
		self.health = self.max_health;

	self.takedamage = DAMAGE_NO;
	self.classname = "npc";

	// Load NPC data once
	NPC_LoadDialogue(self);
	NPC_LoadStory(self);
	NPC_LoadQuests(self);

	self.th_use = npc_use;
	self.view_ofs = '0 0 48';

	setmodel(self, self.model);
	setsize(self, [-16,-16,0], [16,16,56]);

	droptofloor();

	self.npc_keyed = (self.nightonly || self.show != "" || self.hide != "");
	if (self.npc_keyed)
	{
		self.solid = SOLID_NOT; // walked through by those who don't see him. Player_FindNPCUse finds him
		setorigin(self, self.origin);
		if (!npc_clock)
		{
			npc_clock = spawn();
			npc_clock.classname = "npc_clock";
			npc_clock.think = NPC_ClockThink;
			npc_clock.nextthink = time + 4;
		}
	}

	self.SendEntity = NPC_SendEntity;
	self.SendFlags = 1;
};

//
// Bonfire NPC
//

float(entity ePVEnt, float flChanged) Bonfire_SendEntity =
{
	if (!Net_InRangeScenery(ePVEnt)) // too far from this client, see sv_customdefs.qc
		return FALSE;

	WriteByte(MSG_ENTITY, ENT_BONFIRE);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	return TRUE;
};

// Walking into the flames: "On Fire" for BONFIRE_BURN_DURATION seconds after the last contact, BONFIRE_BURN_DAMAGE per tick.
// It is the same debuff Fireball applies (Fireball_OnFireTick in sv_magic.qc does the ticking from the player's postthink, and
// STAT_ONFIRE shows the icon), so nothing new is networked.
#define BONFIRE_BURN_RADIUS 18   // player origin this close (flat) to the fire's centre = standing in the flames
#define BONFIRE_BURN_HEIGHT 40   // feet above this = jumping over the fire, no burn
#define BONFIRE_BURN_DURATION 3  // seconds
#define BONFIRE_BURN_DAMAGE 3    // per tick (ticks are FIREBALL_DOT_TICK apart)

// Is player p standing in the flames of bonfire fire? (burn check in bonfire_touch, and no sitting down in it: bonfire_use)
float(entity fire, entity p) Bonfire_InFlames =
{
	if (p.origin_z > fire.origin_z + BONFIRE_BURN_HEIGHT)
		return FALSE;

	vector d = p.origin - fire.origin;
	d_z = 0;
	if (vlen(d) > BONFIRE_BURN_RADIUS)
		return FALSE;
	return TRUE;
};

void() bonfire_use =
{
	if (self.user && self.user.dodge_finished > time)
		return; // no sitting mid dodge / step dodge: SIT overwrote the dodge anistate; press use again
	// no resting mid-air: jumping, falling, climbing or levitating into the
	// use trace used to sit the player at the bonfire from the air (sliding
	// down a slope counts as grounded, same as fall damage)
	if (self.user && self.user.bonfire == FALSE)
	{
		if (!((self.user.flags & FL_ONGROUND) || self.user.pm_sliding))
			return;
		if (self.user.climbing || self.user.levitate_finished > time)
			return;
		// not inside the flames: you'd sit in the fire, and catch fire again as soon as you stood up
		if (Bonfire_InFlames(self, self.user))
		{
			EventLog(self.user, "^1You can't rest in the flames!\n");
			return;
		}
	}
	if (self.user && self.user.bonfire_finished < time)
	{
		if (self.user.bonfire == FALSE)
		{
			self.user.lantern = FALSE;
			self.user.effects &= ~EF_BRIGHTLIGHT;

			// Restore stats
			self.user.health = self.user.max_health;
			self.user.mana = self.user.max_mana;
			self.user.stamina = 100;
			// Resting by the fire puts out any burn (the bonfire's own or a Fireball). onfire_finished drives both the ticks
			// and the debuff icon (STAT_ONFIRE), so zeroing it is all it takes.
			self.user.onfire_finished = 0;
			self.user.poison_finished = 0; // and draws the poison (sv_combat.qc)
			// Remove pvp auto flag
			self.user.pvp_autoflagged = FALSE;
			self.user.pvpenable_count = 0;
			// Remove combat
			self.user.incombat_finished = time;
			self.user.incombat = FALSE;

			// Simulate sitting (we're enabling crouch, without alpha)
			setsize(self.user, [-16, -16, 0], [16, 16, 28]);
			self.user.view_ofs = [0, 0, 24];
			self.user.crouch = TRUE;
			self.user.movetype = MOVETYPE_NONE; // Stop user movement
			self.user.velocity = '0 0 0';
			self.user.anistate = ANISTATE_SIT;

			CSEv_Player_SaveChar(self.user, 0); // full save

			string eventlog_print = "^5You rest by the bonfire.\n";
			EventLog(self.user, eventlog_print);
			// (the white flash is gone: cl_rest.qc has a warm glow and sparks instead)

			self.user.bonfire = TRUE;
			Monster_ForgetPlayer(self.user); // everything that was after you gives up right now (sv_enemy_ai.qc)
			Stk_RecordBonfire(self.user); // resting sets the death-respawn point, persisted at once
			self.user.bonfire_finished = time + 3;
			sound (self, CHAN_AUTO, "bonfire1.wav", 1, ATTN_NORM);
		}
		/*
		else
			// Moved to sv_player.qc for various reasons
		*/
	}
};

void(entity targ) Bonfire_Ignite =
{
	if (targ.onfire_finished > time)
	{
		// Already burning (this bonfire's, or a Fireball): only extend it. The tick timer must not be reset, because
		// touch runs every frame (it would never tick), and a stronger burn keeps its damage.
		if (targ.onfire_finished < time + BONFIRE_BURN_DURATION)
			targ.onfire_finished = time + BONFIRE_BURN_DURATION;
		if (targ.onfire_damage < BONFIRE_BURN_DAMAGE)
			targ.onfire_damage = BONFIRE_BURN_DAMAGE;
		return;
	}

	targ.onfire_finished = time + BONFIRE_BURN_DURATION;
	targ.onfire_tick = time + FIREBALL_DOT_TICK; // first tick one second in, like Fireball_Ignite
	targ.onfire_damage = BONFIRE_BURN_DAMAGE;
	targ.onfire_attacker = world; // the fire hurts, it just has no one to credit (DoDamage handles a world attacker)
	EventLog(targ, "^1You are on fire!\n");
	pointparticles(PART_FIREBALL, targ.origin + '0 0 24');
};

void() bonfire_touch =
{
	if (other.classname != "player")
		return;
	if (!other.loggedin || other.health <= 0 || other.deadflag != DEAD_NO)
		return;
	if (other.bonfire) // resting by the fire is safe
		return;
	if (!Bonfire_InFlames(self, other))
		return;

	Bonfire_Ignite(other);
};

void() set_bonfire =
{
	self.SendEntity = Bonfire_SendEntity;
	self.solid = SOLID_SLIDEBOX; // only for droptofloor's trace below
	self.th_use = bonfire_use;
	setsize(self, [-16, -16, 0], [16, 16, 80]);
	droptofloor();

	// Not solid any more: you can walk into the flames (and catch fire, bonfire_touch). A trigger is never hit by a
	// trace, so Player_Use finds bonfires with Player_FindBonfireUse (sv_player.qc). The client makes it SOLID_NOT too.
	self.solid = SOLID_TRIGGER;
	self.touch = bonfire_touch;
	setorigin(self, self.origin); // relink as a trigger

	self.SendFlags = 1;
};
