//
// Quest handling - server side
//

float(entity targ, string itemname, float count) AddToInventory;
float(entity player, string itemname) GetItemCount; // sv_inventory.qc
void(entity targ, float type) CSEv_Player_SaveChar; // sv_saveload.qc, compiled after this file
void(entity player, entity q) Quest_SendDescription;
string(string filename) SaveFile_TempName; // sv_saveload.qc, compiled after this file
float(string filename) SaveFile_AtomicReplace; // sv_saveload.qc, compiled after this file
float(string filename) SaveFile_VerifyFileChecksum; // sv_saveload.qc, compiled after this file
float(string filename) SaveFile_CommitFile; // sv_saveload.qc, compiled after this file

//
// Quest status
//

#define QUEST_LOCKED    0
#define QUEST_AVAILABLE 1
#define QUEST_ACTIVE    2
#define QUEST_COMPLETE  3
#define QUEST_TURNEDIN  4

#define MAX_QUESTS 160 // 130 quests by 2026-12-28. The save file holds one line for each, by name: older characters keep theirs
#define MAX_QUEST_OBJECTIVES 8

//
// Quest definition fields
//

entity quest_list;
.string quest_id;
.string quest_name;
.string quest_description;
.string quest_objective;
.string quest_zone;
.string quest_giver;
.string quest_turnin;
.string quest_type;
.string quest_target;
.float quest_count;
.float quest_repeatable;
.float quest_cooldown; // repeatable quests: seconds (real time) after turn-in before it can be taken again
.float quest_level;
.float reward_exp;
.float reward_gold;
.string reward_item;
.float reward_item_count;
.string next_quest;
.string required_quest;
.string quest_filename;
.float quest_index;
.float quest_invalid; // set when the .qst is malformed; Quest_LoadAll drops it instead of linking it
.entity quest_next;

//
// Player quest fields
//

.float player_quest_count;
.float quest_next_action; // flood limit for the quest events (accept / turn-in / preview / description / abandon)

.string player_quest_id[160];
.float player_quest_status[160];
.float player_quest_completions[160]; // times turned in, so repeatable quests still count as done while being repeated
// Real time (UTC) of the last turn-in, for quest cooldowns. Kept as day + second of day because a single
// float can't hold a unix timestamp exactly (24 bit mantissa).
.float player_quest_done_day[160];
.float player_quest_done_sec[160];
.float quest_marker_refresh; // server time to resend NPC markers (a quest cooldown ran out), 0 = none
.float player_quest_objective_progress[1280]; // MAX_QUESTS * MAX_QUEST_OBJECTIVES

//
// Legacy single progress (can remove later)
//
.float player_quest_progress[160];

//
// Quest objectives
//

.entity quest_objectives;
.entity objective_next;

.string objective_type;
.string objective_target;
.string objective_text;

.float objective_count;

//
// Quest prototypes
//

void() Quest_LoadAll;
void(entity q, string filename) Quest_Load;
entity(string id) Quest_Find;
float(string id) Quest_Exists;
entity(entity player, float slot) Quest_PlayerDefinition;
float(entity player, string id) Quest_PlayerHas;
void(entity player) Quest_LoadPlayer;
void(entity player) Quest_SavePlayer;
void(entity player, string id) Quest_Accept;
void(entity player, string id) Quest_Complete;
void(entity player, string id) Quest_TurnIn;
void(entity player, string type, string target, float amount) Quest_Event;
void(entity player, string id) Quest_Unlock;
float(entity player, string id) Quest_CanOffer;
float(entity player, string id) Quest_CanTurnIn;
float(entity player, string id) Quest_IsActive;
float(entity player, string id) Quest_IsCompleted;
float(entity player, float slot) Quest_CooldownLeft;
void(entity player) Quest_ScheduleMarkerRefresh;

void(entity player) Quest_SendLog; // CSQC
void(entity player, string id) Quest_SendPreview;

// NPC helper (sv_npc.qc, compiled after this file): TRUE when the player is
// standing next to an NPC that offers this quest.
float(entity player, string id) NPC_OffersQuest;

//
// Helpers
//

// Does this flood check pass? (one quest action per QUEST_ACTION_DELAY, same
// pattern as Social_FloodOk in sv_social.qc). Quest accept / turn-in / abandon
// each do a full Quest_SavePlayer file write plus a log + marker resend, so a
// spamming client must not be able to force one per event.
#define QUEST_ACTION_DELAY 0.25
float(entity p) Quest_FloodOk =
{
	if (p.quest_next_action > time)
		return FALSE;
	p.quest_next_action = time + QUEST_ACTION_DELAY;
	return TRUE;
};

// Convert quest/objective pair into a single array index
float(float quest, float objective) Quest_ObjectiveIndex =
{
	return (quest * MAX_QUEST_OBJECTIVES) + objective;
};

//
// Real time clock for quest cooldowns
//
// Server time resets on every map/server restart, so cooldowns use the wall clock (UTC, no DST jumps).
// strftime is parsed with substring rather than tokenize, because callers (NPC_CollectQuests) are
// in the middle of their own argv() loop.
//

float quest_now_day;
float quest_now_sec;
float quest_now_stamp;
float quest_now_valid; // initialized globals are const in fteqcc, so use a flag

// Days since 1970-01-01 for a civil date (Howard Hinnant's days_from_civil)
float(float y, float m, float d) Quest_DaysFromCivil =
{
	float era, yoe, doy, doe;

	if (m <= 2)
		y -= 1;

	era = floor(y / 400);
	yoe = y - era * 400;

	if (m > 2)
		doy = floor((153 * (m - 3) + 2) / 5) + d - 1;
	else
		doy = floor((153 * (m + 9) + 2) / 5) + d - 1;

	doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy;

	return era * 146097 + doe - 719468;
};

// Fills quest_now_day / quest_now_sec, once per server frame
void() Quest_UpdateNow =
{
	string s;

	if (quest_now_valid && quest_now_stamp == time)
		return;

	quest_now_valid = TRUE;
	quest_now_stamp = time;

	s = strftime(FALSE, "%Y%m%d%H%M%S"); // always 14 characters

	quest_now_day = Quest_DaysFromCivil(stof(substring(s, 0, 4)), stof(substring(s, 4, 2)), stof(substring(s, 6, 2)));
	quest_now_sec = stof(substring(s, 8, 2)) * 3600 + stof(substring(s, 10, 2)) * 60 + stof(substring(s, 12, 2));
};

// Seconds until a turned in repeatable quest can be taken again, 0 = available now
float(entity player, float slot) Quest_CooldownLeft =
{
	entity q;
	float elapsed;

	if (slot < 0 || slot >= player.player_quest_count)
		return 0;

	if (player.player_quest_status[slot] != QUEST_TURNEDIN)
		return 0;

	q = Quest_PlayerDefinition(player, slot);

	if (!q || q.quest_cooldown <= 0)
		return 0;

	if (!player.player_quest_done_day[slot]) // never stamped (older save)
		return 0;

	Quest_UpdateNow();

	elapsed = (quest_now_day - player.player_quest_done_day[slot]) * 86400 + (quest_now_sec - player.player_quest_done_sec[slot]);

	// Clock moved backwards (server clock changed): don't lock the quest for that long
	if (elapsed < 0)
		return 0;

	if (elapsed >= q.quest_cooldown)
		return 0;

	return q.quest_cooldown - elapsed;
};

// NPC "!" markers are only resent when quests change, so when a cooldown runs out nothing would update
// them. Remember when the next one ends; PlayerPostThink resends the markers then.
void(entity player) Quest_ScheduleMarkerRefresh =
{
	float i;
	float left;
	float soonest = 0;

	for (i = 0; i < player.player_quest_count; i++)
	{
		left = Quest_CooldownLeft(player, i);

		if (left > 0 && (!soonest || left < soonest))
			soonest = left;
	}

	if (soonest)
		player.quest_marker_refresh = time + soonest + 1;
	else
		player.quest_marker_refresh = 0;
};

float(entity player, string id) Quest_IsActive =
{
	float slot;
	slot = Quest_PlayerHas(player, id);

	if (slot < 0)
		return FALSE;

	return player.player_quest_status[slot] == QUEST_ACTIVE;
};

float(entity player, string id) Quest_IsCompleted =
{
	float slot;
	slot = Quest_PlayerHas(player, id);

	if (slot < 0)
		return FALSE;

	// Turned in at least once (a repeatable quest being redone still counts)
	return player.player_quest_status[slot] == QUEST_TURNEDIN || player.player_quest_completions[slot] > 0;
};

//
// Add objective to quest
//

void(entity q, string value) Quest_AddObjective =
{
	entity obj;
	entity last;

	string type;
	string target;
	string count;
	string text;

	float p1;
	float p2;
	float p3;

	// Already failed (a previous objective overflowed): don't pile on more errors.
	if (q.quest_invalid)
		return;

	//
	// Find commas
	//

	p1 = strstrofs(value, ",", 0);
	p2 = -1;
	p3 = -1;
	if (p1 >= 0)
		p2 = strstrofs(value, ",", p1 + 1);
	if (p2 >= 0)
		p3 = strstrofs(value, ",", p2 + 1);
	if (p3 < 0)
	{
		// Malformed objective: quest must not complete without it.
		dprint(sprintf("^1Quest %s (%s): malformed objective, disabling quest: %s\n",
			q.quest_id, q.quest_filename, value));
		q.quest_invalid = TRUE;
		return;
	}

	//
	// Split fields
	//

	type = strtrim(substring(value, 0, p1));
	target = strtrim(substring(value, p1 + 1, p2 - p1 - 1));
	count = strtrim(substring(value, p2 + 1, p3 - p2 - 1));
	text = strtrim(substring(value, p3 + 1, strlen(value) - p3));

	//
	// Each quest has room for MAX_QUEST_OBJECTIVES progress slots per player (Quest_ObjectiveIndex), so a
	// 9th objective cannot be stored. This used to be dropped with a server-console warning while the quest
	// still loaded: the quest then completed without the omitted objective ever being done. Treat it as a
	// hard definition error instead and let Quest_LoadAll drop the whole quest.
	//

	float existing = 0;
	for (last = q.quest_objectives; last; last = last.objective_next)
		existing++;
	if (existing >= MAX_QUEST_OBJECTIVES)
	{
		dprint(sprintf("^1Quest %s (%s): %g objectives exceeds MAX_QUEST_OBJECTIVES (%g), disabling quest: %s\n",
			q.quest_id, q.quest_filename, existing + 1, MAX_QUEST_OBJECTIVES, value));
		q.quest_invalid = TRUE;
		return;
	}

	//
	// Create objective
	//

	obj = spawn();

	if (type == "" || target == "" || stof(count) <= 0)
	{
		dprint(sprintf("^1Quest %s (%s): bad objective fields, disabling quest: %s\n",
			q.quest_id, q.quest_filename, value));
		q.quest_invalid = TRUE;
		return;
	}
	obj.objective_type = strtolower(type);
	obj.objective_target = strtolower(target);
	obj.objective_count = stof(count);
	obj.objective_text = text;

	//
	// Append
	//

	if (!q.quest_objectives)
		q.quest_objectives = obj;
	else
	{
		last = q.quest_objectives;

		while (last.objective_next)
			last = last.objective_next;

		last.objective_next = obj;
	}
};

//
// Send quest preview (accept/decline)
//

void(entity player, string id) Quest_SendPreview =
{
	entity q;
	entity obj;

	if (player.classname != "player")
		return;

	q = Quest_Find(id);

	if (!q)
		return;

	msg_entity = player;

	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUEST_PREVIEW);

	WriteString(MSG_MULTICAST, q.quest_id);
	WriteString(MSG_MULTICAST, q.quest_name);
	WriteString(MSG_MULTICAST, q.quest_description);

	//
	// First objective text
	//

	obj = q.quest_objectives;

	if (obj)
		WriteString(MSG_MULTICAST, obj.objective_text);
	else
		WriteString(MSG_MULTICAST, "");


	WriteFloat(MSG_MULTICAST, q.quest_level);

	WriteFloat(MSG_MULTICAST, q.reward_exp);
	WriteFloat(MSG_MULTICAST, q.reward_gold);

	WriteString(MSG_MULTICAST, q.reward_item);
	WriteFloat(MSG_MULTICAST, q.reward_item_count);

	multicast([0,0,0], MULTICAST_ONE_R);
};

void(string id) CSEv_QuestPreview_s =
{
    entity q;

    if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
        return;

    if (!Quest_FloodOk(self))
        return;

    id = strtolower(id);

    // Previews come from an NPC's dialogue window: only preview a quest that
    // NPC actually offers, while standing next to it. Without this any quest
    // id could be previewed from anywhere, and it forced MENU_QUESTPREVIEW
    // on a not-logged-in entity.
    if (!NPC_OffersQuest(self, id))
        return;

    q = Quest_Find(id);

    Quest_SendPreview(self, id);

    if (q)
        Quest_SendDescription(self, q);

    self.menu = MENU_QUESTPREVIEW;
};

void() CSEv_QuestPreviewCancel =
{
	self.menu = MENU_DIALOGUE;
};

//
// Send quest description - needs it's own packet as these can overflow and crash
//

void(entity player, entity q) Quest_SendDescription =
{
	if (!player || !q)
		return;

	msg_entity = player;

	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUESTDETAILS);

	WriteString(MSG_MULTICAST, q.quest_id);
	WriteString(MSG_MULTICAST, q.quest_description);

	multicast([0,0,0], MULTICAST_ONE_R);
};

//
// Send quest log to CSQC
//

void(entity player) Quest_SendLog =
{
	float i;
	float send_count;
	float obj_count;
	float objective;

	entity q;
	entity obj;

	if (player.classname != "player")
		return;

	//
	// Count quests that should appear in the quest log
	//

	send_count = 0;

	for (i = 0; i < player.player_quest_count; i++)
	{
		if (player.player_quest_status[i] == QUEST_AVAILABLE)
			continue;

		if (player.player_quest_status[i] == QUEST_TURNEDIN)
			continue;

		if (player.player_quest_status[i] == QUEST_LOCKED)
			continue;

		q = Quest_PlayerDefinition(player, i);

		if (!q)
			continue;

		//dprint(sprintf("quest=%s name=%g desc=%g\n", q.quest_id, strlen(q.quest_name), strlen(q.quest_description)));

		send_count++;
	}

	//
	// Send packet
	//

	//
	// Header: quest count. Each quest then follows in its own CSQC_QUESTENTRY packet,
	// so the log can't outgrow the size of a single message as quests are added.
	//

	if (send_count > MAX_QUESTS)
		send_count = MAX_QUESTS;

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUESTINFO);
	WriteByte(MSG_MULTICAST, send_count);
	multicast(player.origin, MULTICAST_ONE_R);

	//
	// Quest data
	//

	float sent;

	sent = 0;

	for (i = 0; i < player.player_quest_count; i++)
	{
		//
		// Don't send unavailable/history quests
		//

		if (player.player_quest_status[i] == QUEST_AVAILABLE)
			continue;
		if (player.player_quest_status[i] == QUEST_TURNEDIN)
			continue;
		if (player.player_quest_status[i] == QUEST_LOCKED)
			continue;

		q = Quest_PlayerDefinition(player, i);

		if (!q)
			continue;

		if (sent >= send_count)
			break;

		//
		// Basic quest information
		//

		msg_entity = player;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_QUESTENTRY);
		WriteString(MSG_MULTICAST, q.quest_id);
		WriteString(MSG_MULTICAST, q.quest_name);
		//WriteString(MSG_ONE, q.quest_description); // crashes, needs it's own packet

		//
		// Objectives
		//

		obj_count = 0;

		for (obj = q.quest_objectives; obj; obj = obj.objective_next)
			obj_count++;

		if (obj_count > MAX_QUEST_OBJECTIVES)
			obj_count = MAX_QUEST_OBJECTIVES;

		WriteByte(MSG_MULTICAST, obj_count);

		objective = 0;

		for (obj = q.quest_objectives; obj && objective < obj_count; obj = obj.objective_next)
		{
			WriteString(MSG_MULTICAST, obj.objective_text);
			WriteShort(MSG_MULTICAST, player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)]);
			WriteFloat(MSG_MULTICAST, obj.objective_count);

			objective++;
		}

		//
		// Status
		//

		WriteByte(MSG_MULTICAST, player.player_quest_status[i]);

		//
		// Rewards
		//

		WriteFloat(MSG_MULTICAST, q.reward_exp);
		WriteFloat(MSG_MULTICAST, q.reward_gold);

		WriteString(MSG_MULTICAST, q.reward_item);
		WriteFloat(MSG_MULTICAST, q.reward_item_count);
		WriteByte(MSG_MULTICAST, q.quest_repeatable ? TRUE : FALSE); // quest log draws repeatable names blue
		multicast(player.origin, MULTICAST_ONE_R);
		
		sent++;
		
		//dprint(sprintf("  %s desc length=%g\n", q.quest_id, strlen(q.quest_description)));
	}

	//dprint(sprintf("^5Quest_SendLog: sending %g quests\n", send_count));

	// Quests changed, so the "!" / "?" over NPCs may have too
	NPC_SendMarkers(player);

	//
	// Descriptions are sent on demand
	//
	// Sending all descriptions here can exceed the Quake message limit
	// when a player has multiple active quests.
	//
};

//
// Load all quests
//

void() Quest_LoadAll =
{
	float f;
	float index;

	string line;
	string filename;

	entity q;

	f = fopen("quest/index.txt", FILE_READ);
	if (f < 0)
	{
		dprint("^1Quest_LoadAll: Unable to open quest/index.txt\n");
		return;
	}

	index = 0;

	while ((line = fgets(f)))
	{
		line = strtrim(line);

		if (line == "")
			continue;

		// Ignore comments
		if (substring(line, 0, 1) == "#")
			continue;

		filename = strcat("quest/", line, ".qst");

		q = spawn();
		q.classname = "quest_definition";

		q.quest_index = index;
		q.quest_filename = filename;

		index = index + 1;

		Quest_Load(q, filename);

		//
		// Link only valid definitions. The old code linked first and then only logged a
		// missing id, leaving a malformed quest in quest_list where Quest_Find() could
		// still resolve it. Invalid quests are now never offered, never satisfy a chain
		// reference, and never appear in an NPC's list.
		//

		if (!q.quest_invalid && Quest_Find(q.quest_id))
		{
			dprint(sprintf("^1Duplicate quest id %s, skipped:^7 %s\n", q.quest_id, filename));
			q.quest_invalid = TRUE;
		}
		if (q.quest_invalid)
		{
			dprint(sprintf("^1Invalid quest file, skipped:^7 %s\n", filename));
			continue;
		}

		q.quest_next = quest_list;
		quest_list = q;

		// Show loaded quests (debugging)
		//dprint(sprintf("^2Loaded Quest:^7 %s\n", q.quest_id));
	}

	fclose(f);

	//
	// Chain validation has to wait until every definition is loaded: next= can point
	// forward or backward in index.txt. A dangling reference silently dead-ends a
	// quest chain, so report it loudly at boot.
	//

	for (q = quest_list; q; q = q.quest_next)
	{
		if (q.next_quest != "" && !Quest_Find(q.next_quest))
			dprint(sprintf("^3Quest %s: next=%s does not exist (chain stops here)\n", q.quest_id, q.next_quest));
	}

	// requires= pointing nowhere silently never offers the quest: drop it
	// (iterate: dropping one can dangle another's requires).
	{
		float dropped = TRUE;
		while (dropped)
		{
			dropped = FALSE;
			entity prev = world;
			for (q = quest_list; q; q = q.quest_next)
			{
				if (q.required_quest != "" && !Quest_Find(q.required_quest))
				{
					dprint(sprintf("^1Quest %s: requires=%s does not exist, disabling quest\n", q.quest_id, q.required_quest));
					if (prev)
						prev.quest_next = q.quest_next;
					else
						quest_list = q.quest_next;
					q.quest_invalid = TRUE;
					dropped = TRUE;
					break;
				}
				prev = q;
			}
		}
	}
};

//
// Load a single quest definition
//

void(entity q, string filename) Quest_Load =
{
	float f;
	float pos;

	string line;
	string key;
	string value;

	f = fopen(filename, FILE_READ);
	if (f < 0)
	{
		dprint(sprintf("^1Quest_Load: Unable to open %s\n", filename));
		q.quest_invalid = TRUE; // no phantom definition in quest_list
		return;
	}

	while ((line = fgets(f)))
	{
		line = strtrim(line);

		if (line == "")
			continue;

		if (substring(line, 0, 1) == "#")
			continue;

		//
		// Split key=value
		//

		pos = strstrofs(line, "=", 0);

		if (pos < 0)
			continue;

		key = substring(line, 0, pos);
		value = substring(line, pos + 1, strlen(line));

		//
		// Quest data
		//

		// Quest ids are matched with ==, so everything that stores an id has to be trimmed and
		// lowercased in exactly the same way. A "next=Bandit_Purge" used to be stored verbatim
		// and never matched the lowercased id, silently breaking the chain.
		if (key == "id")
			q.quest_id = strtolower(strtrim(value));
	
		else if (key == "name")
			q.quest_name = strtrim(value);

		else if (key == "giver")
			q.quest_giver = strtrim(value);

		else if (key == "turnin")
			q.quest_turnin = strtrim(value);

		else if (key == "description")
			q.quest_description = strtrim(value);

		else if (key == "objective")
			Quest_AddObjective(q, value);

		else if (key == "zone")
			q.quest_zone = strtrim(value);

		else if (key == "type")
			q.quest_type = strtrim(value);

		else if (key == "target")
			q.quest_target = strtolower(strtrim(value));

		else if (key == "count")
			q.quest_count = stof(value);

		else if (key == "repeatable")
			q.quest_repeatable = stof(value);

		else if (key == "cooldown")
			q.quest_cooldown = stof(value); // seconds

		else if (key == "level")
			q.quest_level = stof(value);

		//
		// Rewards
		//

		else if (key == "reward_exp")
			q.reward_exp = stof(value);

		else if (key == "reward_gold")
			q.reward_gold = stof(value);

		else if (key == "reward_item")
			q.reward_item = strtrim(value);

		else if (key == "reward_item_count")
			q.reward_item_count = stof(value);

		//
		// Quest chain
		//

		// Same normalization as id: next= and requires= are looked up with Quest_Find().
		else if (key == "next")
			q.next_quest = strtolower(strtrim(value));

		else if (key == "requires")
			q.required_quest = strtolower(strtrim(value));

		else if (key == "vampire") // who gets it offered, see Vamp_QuestAllowed (sv_vampire.qc)
			q.quest_vampire = stof(value);
	}

	fclose(f);

	//
	// Validation
	//

	// Malformed definitions are dropped by Quest_LoadAll rather than linked with missing
	// pieces, so a half-written .qst can never be offered to a player.
	if (q.quest_id == "")
	{
		dprint(sprintf("^1Quest (%s) missing id\n", filename));
		q.quest_invalid = TRUE;
	}

	if (q.quest_name == "")
	{
		dprint(sprintf("^1Quest %s (%s) missing name\n", q.quest_id, filename));
		q.quest_invalid = TRUE;
	}

	if (!q.quest_objectives)
	{
		dprint(sprintf("^1Quest %s (%s) has no objectives\n", q.quest_id, filename));
		q.quest_invalid = TRUE;
	}

	// reward_item with no count used to award nothing while still consuming the quest.
	if (q.reward_item != "" && q.reward_item_count <= 0)
		q.reward_item_count = 1;
};

//
// Find quest by ID
//

entity(string id) Quest_Find =
{
	entity q;

	for (q = quest_list; q; q = q.quest_next)
	{
		if (q.quest_id == id)
			return q;
	}

	return world;
};

//
// Quest exists?
//

float(string id) Quest_Exists =
{
	if (Quest_Find(id))
		return TRUE;

	return FALSE;
};

//
// Find player's quest slot
//

float(entity player, string id) Quest_PlayerHas =
{
	float i;

	for (i = 0; i < player.player_quest_count; i++)
	{
		if (player.player_quest_id[i] == id)
			return i;
	}

	return -1;
};

//
// Get quest definition from player slot
//

entity(entity player, float slot) Quest_PlayerDefinition =
{
	if (slot < 0 || slot >= player.player_quest_count)
		return world;

	return Quest_Find(player.player_quest_id[slot]);
};

//
// Can NPC offer quest?
//

float(entity player, string id) Quest_CanOffer =
{
	entity q;

	q = Quest_Find(id);

	if (!q)
		return FALSE;

	//
	// Has prerequisite?
	//

	if (q.required_quest != "") // an empty "requires=" line is a string too: a plain if () took it for a quest
	{
		if (!Quest_IsCompleted(player, q.required_quest))
			return FALSE;
	}

	if (q.quest_vampire)
	{
		if (!Vamp_QuestAllowed(player, q.quest_vampire)) // "vampire=" (sv_vampire.qc)
			return FALSE;
	}

	//
	// Already knows about it?
	//

	float slot;
	slot = Quest_PlayerHas(player, id);

	if (slot >= 0)
	{
		if (player.player_quest_status[slot] == QUEST_AVAILABLE)
			return TRUE;

		if (player.player_quest_status[slot] == QUEST_LOCKED)
			return TRUE;

		// Repeatable quests can be taken again once turned in (and the cooldown, if any, has passed)
		if (player.player_quest_status[slot] == QUEST_TURNEDIN && q.quest_repeatable)
			return Quest_CooldownLeft(player, slot) <= 0;

		return FALSE;
	}

	return TRUE;
};	

//
// Accept quest
//

void(entity player, string id) Quest_Accept =
{
	entity q;

	float i;
	float slot;
	float objective;

	slot = -1;

	if (player.classname != "player")
		return;

	q = Quest_Find(id);

	if (!q)
	{
		dprint(sprintf("^1Quest_Accept: Quest not found: %s\n", id));
		return;
	}

	//
	// Server side validation: prerequisites, already turned in, already active
	// (the client UI filters these, but the client can't be trusted)
	//

	if (!Quest_CanOffer(player, id))
	{
		dprint(sprintf("^3Quest_Accept: quest not available to player:^7 %s\n", id));
		return;
	}

	//
	// Level requirement
	//

	if (q.quest_level > player.level)
	{
		dprint(sprintf("^3Quest level too high:^7 %s\n", id));
		return;
	}

	//
	// Check existing quest slots
	//

	for (i = 0; i < player.player_quest_count; i++)
	{
		if (player.player_quest_id[i] != id)
			continue;

		//
		// Reuse abandoned quest slot
		//

		if (player.player_quest_status[i] == QUEST_LOCKED)
		{
			slot = i;
			break;
		}

		//
		// Accept previously unlocked quest
		//

		if (player.player_quest_status[i] == QUEST_AVAILABLE)
		{
			slot = i;
			break;
		}

		//
		// Repeat a turned in quest (Quest_CanOffer already checked it's repeatable)
		//

		if (player.player_quest_status[i] == QUEST_TURNEDIN)
		{
			slot = i;
			break;
		}

		//
		// Already active/completed
		//

		if (player.player_quest_status[i] == QUEST_ACTIVE ||
			player.player_quest_status[i] == QUEST_COMPLETE)
		{
			dprint("^3Quest already active\n");
			return;
		}
	}

	//
	// Quest limit
	//

	if (slot < 0)
	{
		if (player.player_quest_count >= MAX_QUESTS)
		{
			dprint("^1Quest_Accept: Quest limit reached\n");
			return;
		}

		slot = player.player_quest_count;
		player.player_quest_count++;
		player.player_quest_completions[slot] = 0;
		player.player_quest_done_day[slot] = 0;
		player.player_quest_done_sec[slot] = 0;
	}

	//
	// Add / reactivate quest
	//

	player.player_quest_id[slot] = q.quest_id;
	player.player_quest_status[slot] = QUEST_ACTIVE;
	player.player_quest_progress[slot] = 0;

	//
	// Reset objective progress
	//

	for (objective = 0; objective < MAX_QUEST_OBJECTIVES; objective++)
		player.player_quest_objective_progress[Quest_ObjectiveIndex(slot, objective)] = 0;

	//
	// Save and update client
	//

	Quest_SavePlayer(player);
	Quest_SendLog(player);
};

//
// Unlock quest for player
//

void(entity player, string id) Quest_Unlock =
{
	entity q;
	float slot;

	if (player.classname != "player")
		return;

	q = Quest_Find(id);
	if (!q)
	{
		dprint(sprintf("^1Quest_Unlock: Quest not found %s\n", id));
		return;
	}

	//
	// Already knows quest?
	//

	slot = Quest_PlayerHas(player, id);
	if (slot >= 0)
		return;

	//
	// Quest limit
	//

	if (player.player_quest_count >= MAX_QUESTS)
	{
		dprint("^1Quest_Unlock: Quest limit reached\n");
		return;
	}

	slot = player.player_quest_count;

	player.player_quest_id[slot] = q.quest_id;
	player.player_quest_status[slot] = QUEST_AVAILABLE;
	player.player_quest_progress[slot] = 0;
	player.player_quest_completions[slot] = 0;
	player.player_quest_done_day[slot] = 0;
	player.player_quest_done_sec[slot] = 0;

	player.player_quest_count++;

	Quest_SavePlayer(player);
	//Quest_SendLog(player);
};

//
// Check if player can turn in quest
//
// Returns:
// TRUE  = quest is ready
// FALSE = not ready
//

float(entity player, string id) Quest_CanTurnIn =
{
	float slot;

	if (player.classname != "player")
		return FALSE;

	//
	// Find player's quest
	//

	slot = Quest_PlayerHas(player, id);
	if (slot < 0)
		return FALSE;

	//
	// Must be complete
	//

	if (player.player_quest_status[slot] != QUEST_COMPLETE)
		return FALSE;

	return TRUE;
};

// =================
// Give Quest Experience
// =================
void(entity targ, float amount) GiveQuestExperience =
{
    if (amount <= 0)
        return;

    // Server EXP Multiplier + holiday bonus
    if (exp_multiplier > 0)
        amount *= exp_multiplier;
    amount *= Holiday_Multiplier();
    // Renown catch-up, same as monster XP (GiveExperience, sv_expsys.qc):
    // quests fund most of the road, so the bonus has to live here too.
    amount *= 1 + min(0.5, 0.1 * targ.renown);

    amount = ceil(amount);

    targ.exp += amount;

    string eventlog_print = strcat("^2", ftos(amount), "^7 exp received!\n");
    EventLog(targ, eventlog_print);

    Player_CheckLevelUp(targ);
};

//
// Turn in a completed quest
//

void(entity player, string id) Quest_TurnIn =
{
	entity q;
	float slot;

	//
	// Find player's quest
	//

	slot = Quest_PlayerHas(player, id);
	if (slot < 0)
	{
		dprint(sprintf("^1Quest_TurnIn: Player does not have %s\n", id));
		return;
	}

	//
	// Must be complete
	//

	if (player.player_quest_status[slot] != QUEST_COMPLETE)
	{
		dprint(sprintf( "^3Quest not complete:^7 %s\n", id));
		return;
	}

	//
	// Get quest definition
	//

	q = Quest_PlayerDefinition(player, slot);
	if (!q)
	{
		dprint(sprintf("^1Quest_TurnIn: Missing definition %s\n", id));
		return;
	}

	//
	// Give the item reward first: if the inventory is full the reward
	// would be lost, so refuse the turn-in instead of consuming it.
	// The quest stays COMPLETE, so the player can free up space and
	// turn it in again.
	//

	string eventlog_print;
	float rewarded = FALSE;

	if (q.reward_item != "")
	{
		if (q.reward_item_count > 0)
		{
			// Same 2-potion carry cap as buying/looting (sv_inventory.qc):
			// Shadow in the Dark rewards 2 Health Potions, which used to
			// stack straight past the cap (2 carried + 2 reward = 4).
			// Refuse the turn-in like the inventory-full case below, so
			// the quest stays COMPLETE and no reward is lost; existing
			// over-cap stacks are never touched.
			if (q.reward_item == "Health Potion" || q.reward_item == "Mana Potion")
			{
				if (GetItemCount(player, q.reward_item) + q.reward_item_count > Potion_Cap(player.potion_shards))
				{
					sprint(player, PRINT_HIGH, sprintf("Can only hold %g %ss! Use or store some, then turn in the quest again.\n", Potion_Cap(player.potion_shards), q.reward_item));
					return;
				}
			}
			if (!AddToInventory(player, q.reward_item, q.reward_item_count))
			{
				sprint(player, PRINT_HIGH, "Your inventory is full! Free up some space, then turn in the quest again.\n");
				dprint(sprintf("^3Quest_TurnIn: %s inventory full, %s not turned in\n", player.netname, id));
				return;
			}
			// AddToInventory only marks inv_dirty; queue the deferred inventory save too so a
			// failed full save below still has a retry path for the item.
			Save_MarkInventory(player);
			Client_PlaySound(player, "item/get.wav"); // sound
			eventlog_print = strcat("Acquired ", ftos(q.reward_item_count), " ", q.reward_item, "\n");
			EventLog(player, eventlog_print);
			rewarded = TRUE;
		}
	}

	//
	// Update event box before quest rewards are given
	//

	eventlog_print = strcat("^3", q.quest_name, " completed\n");
	EventLog(player, eventlog_print);

	//
	// Give experience
	//

	if (q.reward_exp > 0)
	{
		GiveQuestExperience(player, q.reward_exp);
		rewarded = TRUE;
	}

	//
	// Give gold
	//

	if (q.reward_gold > 0)
	{
		GiveGold(player, world, q.reward_gold, q.reward_gold);
		rewarded = TRUE;
	}

	if (Vamp_QuestDone(player, q.quest_id)) // cure_nightborn: the way back (sv_vampire.qc)
		rewarded = TRUE;

	//
	// Mark complete
	//

	player.player_quest_status[slot] = QUEST_TURNEDIN;
	player.player_quest_completions[slot] += 1;

	// Cooldown starts now
	Quest_UpdateNow();
	player.player_quest_done_day[slot] = quest_now_day;
	player.player_quest_done_sec[slot] = quest_now_sec;

	//
	// Unlock next quest
	//

	if (q.next_quest != "")
		Quest_Unlock(player, q.next_quest);

	//
	// Save
	//
	// Order matters. Write the quest file (TURNEDIN) first, then the character file that holds the
	// reward. If the server dies between the two writes the player loses a reward, which is bad, but
	// the reverse order is worse: rewards persisted while the quest is still COMPLETE can be claimed
	// again after the crash.
	//
	// The full save is required because items, gold and exp live in the .chr file and AddToInventory /
	// GiveQuestExperience / GiveGold only change memory (inventory is deferred, gold and exp are not
	// marked at all). Saving just the .qst consumed the quest and left the reward vulnerable until the
	// next unrelated full save. Turn-ins are flood-limited and rare, so the extra write is cheap.
	//

	Quest_SavePlayer(player);
	if (rewarded)
	{
		save_silent = TRUE; // don't print "<name> character saved" after every turn-in
		CSEv_Player_SaveChar(player, 0);
		save_silent = FALSE;
	}

	Quest_SendLog(player);
	Quest_ScheduleMarkerRefresh(player);

	//
	// Completion popup
	//

	msg_entity = player;

	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUEST_COMPLETE);
	WriteString(MSG_MULTICAST, q.quest_name);

	multicast([0,0,0], MULTICAST_ONE_R);
};

//
// Quest Event Handler
//
// Called when a gameplay event happens
// Examples:
//   Quest_Event(player, "kill", "bandit", 1);
//   Quest_Event(player, "collect", "herb", 1);
//

// Objective progress changed: send just that number (CSQC_QUEST_PROGRESS) instead of the whole quest log.
// The log only carries MAX_QUEST_OBJECTIVES objectives of a quest, same limit as Quest_SendLog.
void(entity player, entity quest, float slot, float objective) Quest_SendProgress =
{
	if (objective >= MAX_QUEST_OBJECTIVES)
		return;

	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_QUEST_PROGRESS);
	WriteString(MSG_MULTICAST, quest.quest_id);
	WriteByte(MSG_MULTICAST, objective);
	WriteShort(MSG_MULTICAST, player.player_quest_objective_progress[Quest_ObjectiveIndex(slot, objective)]);
	multicast([0,0,0], MULTICAST_ONE_R);
};

float(string id) Nightborn_Kin; // sv_nightborn.qc
void(entity player, string type, string target, float amount) Quest_Event =
{
	entity quest;
	entity obj;

	float i;
	float objective;
	float complete;
	float changed;
	float updated;
	float status_changed = FALSE;

	if (!player)
		return;
	if (player.classname != "player")
		return;

	target = strtolower(target);

	if (amount <= 0)
		amount = 1;

	updated = FALSE;

	//
	// Check active quests
	//

	for (i = 0; i < player.player_quest_count; i++)
	{
		changed = FALSE;

		if (player.player_quest_status[i] != QUEST_ACTIVE)
		{
			// Bank withdraw must also demote a COMPLETE deposit quest
			// (deposit 100 -> withdraw 100 -> turn in was free).
			if (!(player.player_quest_status[i] == QUEST_COMPLETE && !strcmp(type, "bank") && !strcmp(target, "withdraw")))
				continue;
		}

		quest = Quest_PlayerDefinition(player, i);

		if (!quest)
			continue;

		//
		// Special handling:
		// Bank withdrawals reduce bank deposit objectives
		//

		if (!strcmp(type, "bank") && !strcmp(target, "withdraw"))
		{
			objective = 0;

			for (obj = quest.quest_objectives; obj; obj = obj.objective_next)
			{
				if (!strcmp(obj.objective_type, "bank") &&
					!strcmp(obj.objective_target, "deposit"))
				{
					player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] -= amount;

					if (player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] < 0)
						player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] = 0;

					Quest_SendProgress(player, quest, i, objective);
					changed = TRUE;
					updated = TRUE;

					break;
				}

				objective++;
			}
		}
		else
		{
			//
			// Find matching objective
			//

			objective = 0;

			for (obj = quest.quest_objectives; obj; obj = obj.objective_next)
			{
				float oldprogress;

				if (strcmp(obj.objective_type, type))
				{
					objective++;
					continue;
				}

				if (strcmp(obj.objective_target, target))
				{
					objective++;
					continue;
				}

				oldprogress = player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)];

				player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] += amount;

				if (player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] > obj.objective_count)
					player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] = obj.objective_count;

				//
				// Objective just completed
				//

				if (oldprogress < obj.objective_count &&
					player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] >= obj.objective_count)
				{
					msg_entity = player;

					WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
					WriteByte(MSG_MULTICAST, CSQC_QUEST_OBJECTIVE_COMPLETE);
					WriteString(MSG_MULTICAST, obj.objective_text);

					multicast([0,0,0], MULTICAST_ONE_R);
				}

				Quest_SendProgress(player, quest, i, objective);
				changed = TRUE;
				updated = TRUE;

				break;
			}
		}

		if (!changed)
			continue;

		//
		// Check if all objectives are complete
		//

		complete = TRUE;
		objective = 0;

		for (obj = quest.quest_objectives; obj; obj = obj.objective_next)
		{
			if (player.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] < obj.objective_count)
			{
				complete = FALSE;
				break;
			}

			objective++;
		}

		if (complete)
		{
			if (player.player_quest_status[i] != QUEST_COMPLETE)
			{
				player.player_quest_status[i] = QUEST_COMPLETE;
				status_changed = TRUE;
			}
		}
		else if (player.player_quest_status[i] == QUEST_COMPLETE)
		{
			player.player_quest_status[i] = QUEST_ACTIVE; // bank withdraw below target
			status_changed = TRUE;
		}
	}

	//
	// Update client and save
	//
	// Progress numbers already went out with Quest_SendProgress. The whole log (and the NPC "!" / "?"
	// markers, which only depend on quest status and level) is only resent when a quest's status changed.
	// Plain progress is saved within SAVE_DEFER_TIME seconds, a status change is saved right away.
	//

	if (updated)
	{
		if (status_changed)
		{
			Quest_SavePlayer(player);
			Quest_SendLog(player);
		}
		else
			Save_MarkQuests(player);
	}

	// "kill,nightborn,8": any of them, anywhere
	if (type == "kill")
	{
		if (Nightborn_Kin(target))
			Quest_Event(player, "kill", "nightborn", amount);
	}
};

//
// Save player quest progress
//

// Login name whose quest file failed verification on both copies (see Quest_LoadPlayer).
// Quest_SavePlayer refuses while this is set, so a refused load can never be followed by a
// save that overwrites the corrupt file with an empty quest list. Cleared by a later
// successful load of the same name. Single slot: two players failing at once keeps only the
// latest name (rare; both failures are logged). Character-select creation/deletion also
// clears it (Quest_ClearLoadFailed): a deleted character's files are removed outright, and
// a brand-new character reusing a name starts with a fresh empty .qst either way.
string quest_load_failed_name;

// Allow a fresh .qst save for this name (character created/deleted on the select screen)
void(string pname) Quest_ClearLoadFailed =
{
	if (quest_load_failed_name == pname)
		quest_load_failed_name = "";
};

void(entity player) Quest_SavePlayer =
{
	float f;
	float i;
	float objective;

	entity quest;
	entity obj;

	string filename;
	string line;
	string progress;

	if (player.playtest)
		return; // editor playtest character is throwaway, never saved (sv_playtest.qc)
	if (player.classname != "player")
		return;

	// NOTE: quest_save_pending is cleared only after a successful write at the end of
	// this function (same pattern as CSEv_Player_SaveChar, sv_saveload.qc). Every
	// return below leaves it set, so a failed save stays pending and is retried
	// instead of silently lost.

	// NOTE: do NOT reset player_quest_count here. Sweep batch 1 (a8af05b)
	// put a load-time "previous client-slot occupant" reset in this save
	// function by mistake: every save (login, accept, turn-in, logout)
	// zeroed the in-memory quest list and wrote an empty .qst, so NPCs
	// re-offered completed quests forever and no quest could progress.
	// The reset belongs in Quest_LoadPlayer, before its early returns.

	filename = strcat("chr/", player.loginname, ".qst");

	// A load that failed verification on both copies (see Quest_LoadPlayer) must not be
	// followed by a save: the in-memory list is empty and writing it would destroy the
	// corrupt file for good. CSEv_Player_SaveChar calls this on every login / logout /
	// map transfer, so without this check a corrupt quest file would be wiped in the same
	// login that refused to load it.
	if (quest_load_failed_name != "" && quest_load_failed_name == player.loginname)
	{
		dprint(sprintf("^1Quest_SavePlayer: not saving %s, the quest file failed verification\n", filename));
		return;
	}

	// Write to a temp file and swap it in atomically (sv_saveload.qc): a crash must not
	// truncate the live quest file
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);

	if (f < 0)
	{
		dprint(sprintf("^1Quest_SavePlayer: Unable to open %s\n", filename));
		return;
	}

	fputs(f, "#QUESTS\n");

	for (i = 0; i < player.player_quest_count; i++)
	{
		quest = Quest_PlayerDefinition(player, i);

		//
		// Build objective progress string
		//

		progress = "";
		objective = 0;

		if (quest)
		{
			for (obj = quest.quest_objectives; obj; obj = obj.objective_next)
			{
				if (progress != "")
					progress = strcat(progress, ",");

				progress = strcat(progress, ftos(player.player_quest_objective_progress[(i * MAX_QUEST_OBJECTIVES) + objective]));

				objective++;
			}
		}
		else
		{
			// No definition (removed/renamed quest): write back every stored progress
			// value so the player's progress survives in the file and resumes if the
			// definition comes back. Dropping the slot here used to destroy that
			// progress on the next save.
			dprint(sprintf("^3Quest_SavePlayer: keeping progress for removed quest %s\n", player.player_quest_id[i]));

			for (objective = 0; objective < MAX_QUEST_OBJECTIVES; objective++)
			{
				if (progress != "")
					progress = strcat(progress, ",");

				progress = strcat(progress, ftos(player.player_quest_objective_progress[(i * MAX_QUEST_OBJECTIVES) + objective]));
			}
		}

		//
		// Save:
		// quest_id|status|objective1,objective2,...|completions|turnin_day|turnin_sec
		//

		line = sprintf(
			"%s|%g|%s|%g|%g|%g\n",
			player.player_quest_id[i],
			player.player_quest_status[i],
			progress,
			player.player_quest_completions[i],
			player.player_quest_done_day[i],
			player.player_quest_done_sec[i]
		);

		fputs(f, line);
	}

	fclose(f);
	// Checksum the temp file and swap it in atomically (SaveFile_CommitFile, sv_saveload.qc),
	// keeping the previous good copy as <filename>.bak. Only clear the pending flag on a
	// successful write: on failure the save stays pending so Player_FlushPendingSaves /
	// the next full character save retries it instead of silently losing the change.
	if (!SaveFile_CommitFile(filename))
	{
		dprint(sprintf("^1Quest_SavePlayer: failed to save %s, keeping save pending\n", filename));
		// Record the unsaved change (a direct call may not have come through
		// Save_MarkQuests), so the next flush / full save retries it.
		player.quest_save_pending = TRUE;
		return;
	}

	player.quest_save_pending = FALSE;
};

//
// Load player quest progress
//

void(entity player) Quest_LoadPlayer =
{
	float f;

	float objective;
	float start;
	float end;
	float slot;
	float i;

	string filename;
	string line;

	string id;
	string status;
	string progress;
	string value;

	float pos1;
	float pos2;
	float comma;

	entity quest;
	entity obj;
	float obj_total;
	float obj_count[MAX_QUEST_OBJECTIVES]; // target count of each objective, for clamping loaded progress

	string loadfile;
	float from_backup = FALSE;

	// Reset first: every early return below (no file, corrupt file) must not
	// leave the previous client-slot occupant's quests in memory. (This is
	// where sweep batch 1 meant to put this; it landed in Quest_SavePlayer
	// instead and wiped every player's quests on every save - see there.)
	player.player_quest_count = 0;

	filename = strcat("chr/", player.loginname, ".qst");

	// Which copy do we trust? The live file if it verifies (a missing CHECKSUM line means a
	// legacy file, accepted on its contents); the backup if the live file is missing or fails
	// verification and the backup verifies. If neither verifies, refuse: loading partial data
	// would let the next save rewrite the file without it. A missing live file with no backup
	// is normal (no quests yet), not an error.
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
				dprint("^3Quest_LoadPlayer: quest file failed its checksum, loading the backup\n");
			}
			else
			{
				dprint("^1Quest_LoadPlayer: quest file and its backup failed their checksums, refusing to load\n");
				quest_load_failed_name = player.loginname; // Quest_SavePlayer refuses while this is set
				return;
			}
		}
		else
			loadfile = filename;
	}
	else
	{
		float bak = fopen(strcat(filename, ".bak"), FILE_READ);
		if (bak < 0)
			return; // No quest file yet
		fclose(bak);
		if (SaveFile_VerifyFileChecksum(strcat(filename, ".bak")))
		{
			loadfile = strcat(filename, ".bak");
			from_backup = TRUE;
			dprint("^3Quest_LoadPlayer: no live quest file, loading the backup\n");
		}
		else
		{
			dprint("^1Quest_LoadPlayer: no live quest file and its backup failed its checksum, refusing to load\n");
			quest_load_failed_name = player.loginname; // Quest_SavePlayer refuses while this is set
			return;
		}
	}

	f = fopen(loadfile, FILE_READ);

	if (f < 0)
		return; // No quest file yet

	// A good load clears a previous failure for this name (the file was repaired, or the
	// backup below was just promoted back to the live file)
	if (quest_load_failed_name == player.loginname)
		quest_load_failed_name = "";

	//
	// Reset current quests
	//

	player.player_quest_count = 0;

	// Zero all stored objective progress first: only the values present in the file
	// are overwritten below, so without this a save listing fewer values than a
	// previous session's quest at the same slot would leave stale progress behind.
	for (i = 0; i < MAX_QUESTS * MAX_QUEST_OBJECTIVES; i++)
		player.player_quest_objective_progress[i] = 0;

	while ((line = fgets(f)))
	{
		line = strtrim(line);


		if (line == "")
			continue;

		//
		// Ignore comments
		//

		if (substring(line, 0, 1) == "#")
			continue;

		//
		// Split:
		//
		// quest_id|status|progress
		//

		pos1 = strstrofs(line, "|", 0);

		if (pos1 < 0)
			continue;

		pos2 = strstrofs(line, "|", pos1 + 1);

		if (pos2 < 0)
			continue;

		id = substring(line, 0, pos1);
		status = substring(line, pos1 + 1, pos2 - pos1 - 1);

		// Optional 4th field: completions (older saves don't have it)
		float pos3;
		float pos4;
		float pos5;
		float completions;
		float done_day;
		float done_sec;
		done_day = 0;
		done_sec = 0;
		pos3 = strstrofs(line, "|", pos2 + 1);
		if (pos3 >= 0)
		{
			progress = substring(line, pos2 + 1, pos3 - pos2 - 1);

			// Optional 5th/6th fields: time of the last turn-in, for cooldowns (older saves don't have them)
			pos4 = strstrofs(line, "|", pos3 + 1);
			if (pos4 >= 0)
			{
				completions = stof(substring(line, pos3 + 1, pos4 - pos3 - 1));

				pos5 = strstrofs(line, "|", pos4 + 1);
				if (pos5 >= 0)
				{
					done_day = stof(substring(line, pos4 + 1, pos5 - pos4 - 1));
					done_sec = stof(substring(line, pos5 + 1, strlen(line)));
				}
			}
			else
				completions = stof(substring(line, pos3 + 1, strlen(line)));
		}
		else
		{
			progress = substring(line, pos2 + 1, strlen(line));
			completions = (stof(status) == QUEST_TURNEDIN) ? 1 : 0;
		}

		//
		// Validate quest exists. A quest whose definition was removed or renamed is
		// NOT dropped: it stays in the player's list with its saved progress, and
		// Quest_SavePlayer writes it back, so the progress survives until the
		// definition comes back. Gameplay code already skips slots with no
		// definition (Quest_SendLog, Quest_Event, Quest_TurnIn), so an orphaned
		// quest is inert while its definition is gone.
		//

		quest = Quest_Find(id);

		if (!quest)
			dprint(sprintf("^3Unknown quest in save, keeping its progress:^7 %s\n", id));

		//
		// Quest limit
		//

		if (player.player_quest_count >= MAX_QUESTS)
		{
			dprint("^1Quest_LoadPlayer: Quest limit reached\n");
			break;
		}

		//
		// Duplicate id: the same quest must not occupy two of the MAX_QUESTS slots
		//

		if (Quest_PlayerHas(player, id) >= 0)
		{
			dprint(sprintf("^3Quest_LoadPlayer: duplicate quest in save, skipping:^7 %s\n", id));
			continue;
		}

		//
		// Add quest
		//

		slot = player.player_quest_count;

		// Clamp everything the file can forge. Status is 0-4 (QUEST_LOCKED..QUEST_TURNEDIN);
		// anything else leaves a quest that can never be offered, turned in or abandoned.
		// Completions and the turn-in stamp are bounded too: a future turn-in date would
		// make Quest_CooldownLeft treat the cooldown as already over (its elapsed < 0
		// branch), so the stamp is pulled back to now. done_day 0 keeps its existing
		// meaning of "never stamped (older save)".
		Quest_UpdateNow();

		player.player_quest_id[slot] = id;
		player.player_quest_status[slot] = bound(0, stof(status), QUEST_TURNEDIN);
		player.player_quest_completions[slot] = bound(0, completions, 1000000);
		player.player_quest_done_day[slot] = bound(0, done_day, quest_now_day);
		player.player_quest_done_sec[slot] = bound(0, done_sec, 86399);
		if (player.player_quest_done_day[slot] == quest_now_day && player.player_quest_done_sec[slot] > quest_now_sec)
			player.player_quest_done_sec[slot] = quest_now_sec;

		//
		// Load objective progress, clamped to each objective's target count.
		// Values past the quest's own objective count are ignored, and slots the
		// file doesn't list stay at the zero set above. A quest with no definition
		// has no known objectives: keep all 8 stored values (bounded only by a
		// sane cap) so they round-trip through the save.
		//

		obj_total = 0;
		if (quest)
		{
			for (obj = quest.quest_objectives; obj; obj = obj.objective_next)
			{
				if (obj_total >= MAX_QUEST_OBJECTIVES)
					break;
				obj_count[obj_total] = obj.objective_count;
				obj_total++;
			}
		}
		else
		{
			for (obj_total = 0; obj_total < MAX_QUEST_OBJECTIVES; obj_total++)
				obj_count[obj_total] = 1000000;
		}

		objective = 0;
		start = 0;

		while (objective < MAX_QUEST_OBJECTIVES)
		{
			comma = strstrofs(progress, ",", start);

			if (comma < 0)
				value = substring(progress, start, strlen(progress));
			else
				value = substring(progress, start, comma);

			if (value != "" && objective < obj_total)
				player.player_quest_objective_progress[Quest_ObjectiveIndex(slot, objective)] = bound(0, stof(value), obj_count[objective]);

			objective++;

			if (comma < 0)
				break;

			start = comma + 1;
		}

		// Increase quest count
		player.player_quest_count++;
	}
	fclose(f);

	// The live file was corrupt (or missing): write the good backup data back now, so the
	// next load reads the live file and a crash before logout can't lose the repair. The
	// quest file has no revision check, so the next normal save would do this anyway.
	if (from_backup)
		Quest_SavePlayer(player);

	Quest_ScheduleMarkerRefresh(player);
};

void(string id) CSEv_QuestDescription_s =
{
	entity q;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!Quest_FloodOk(self))
		return;

	// No near-NPC check here: the quest log sends this too (cl_hud_quest.qc),
	// for quests the player already has, away from any NPC.

	q = Quest_Find(id);

	if (!q)
	{
		dprint(sprintf("^1Quest description not found: %s\n", id));
		return;
	}

	Quest_SendDescription(self, q);
};

//
// Abandon Quest
//

void(string id) CSEv_User_AbandonQuest_s =
{
	float i;
	float objective;

	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (!Quest_FloodOk(self))
		return;

	// No near-NPC check here: abandoning comes from the quest log (cl_hud_quest.qc).

	for (i = 0; i < self.player_quest_count; i++)
	{
		if (self.player_quest_id[i] != id)
			continue;

		// Only quests in progress can be abandoned, otherwise turned in quests could be reset and farmed
		if (self.player_quest_status[i] != QUEST_ACTIVE && self.player_quest_status[i] != QUEST_COMPLETE)
			break;

		self.player_quest_status[i] = QUEST_LOCKED;
		self.player_quest_progress[i] = 0;

		for (objective = 0; objective < MAX_QUEST_OBJECTIVES; objective++)
			self.player_quest_objective_progress[Quest_ObjectiveIndex(i, objective)] = 0;

		break;
	}

	Quest_SavePlayer(self);
	Quest_SendLog(self);
};