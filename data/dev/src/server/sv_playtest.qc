// sv_playtest.qc - LOCAL editor playtest character (2026-12-17)
//
// Spawns the editor client as a real, throwaway player at a chosen spot
// so placed/area content can be playtested in place, then restores the
// unspawned developer body. Gate is the placed-editor trust model:
// server developer > 0 only (never live) + real client + overworld only.
//
// The character is NEVER saved: .playtest is set before PlayerSpawn and
// CSEv_Player_SaveChar (sv_saveload.qc) and Quest_SavePlayer
// (sv_quest.qc) refuse playtest entities outright; loginname is "" so
// even an unguarded chr/<loginname> path cannot name a real character
// file. ClientDisconnect skips combat-log death + save for playtest and
// clears the flag; death respawn (PlayerSpawn type 3, sv_player.qc)
// returns to .playtest_org instead of the map spawn point.
//
// Protocol (client editor_ents.qc):
//   sendevent PlaytestSpawn "vf" origin, yaw
//                (origin is traced down to the ground server-side)
//   sendevent PlaytestEnd   ""   restore the unspawned editor body
//   CSQC_PLAYTEST (56): byte state (1 = spawned, 0 = ended/refused),
//                string message, coord org x/y/z, float yaw
//
// Throwaway stats mirror a fresh character (sv_saveload.qc creation
// defaults) plus 100 gold for shop testing: level 1, 100 hp, 25 mana,
// Broken Sword / Broken Buckler, Plain Clothes, 25 skillpoints.

void(float type) PlayerSpawn; // sv_player.qc
float(entity ePVEnt, float flChanged) Player_SendEntity; // sv_player.qc
void(entity p) CombatLog_ClearAttackers; // sv_player.qc

void(entity player, float state, string msg, vector org, float yaw) Playtest_Send =
{
	if (!Net_IsClient(player))
		return;
	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_PLAYTEST);
	WriteByte(MSG_MULTICAST, state);
	WriteString(MSG_MULTICAST, msg);
	WriteCoord(MSG_MULTICAST, org_x);
	WriteCoord(MSG_MULTICAST, org_y);
	WriteCoord(MSG_MULTICAST, org_z);
	WriteFloat(MSG_MULTICAST, yaw);
	multicast('0 0 0', MULTICAST_ONE_R);
};

float(entity player) Playtest_FloodOk =
{
	// stale pre-map-restart timestamp must not lock the editor out
	if (player.playtest_next > time && player.playtest_next < time + 1)
		return FALSE;
	player.playtest_next = time + 0.5;
	return TRUE;
};

// Fresh-character field set (creation defaults, sv_saveload.qc), so no
// state from a previous occupant of this client slot leaks into playtest.
void(entity p) Playtest_InitChar =
{
	float i;
	p.loginname = "";
	p.account_name = "";
	p.account_authed = FALSE;
	p.auth_time = 0;
	p.enemy = world;
	p.npc_last_talk = world;
	p.spar_with = world;
	p.death_gold_lost = 0;
	p.reaper_marks = 0;
	p.marry_day = 0;
	p.marry_tp_day = 0;
	p.marry_tp_sec = 0;
	p.lastlogin_days = 0;
	p.playtime_total = 0;
	p.playtime_session_total = 0;
	p.playtime_session_start = 0;
	p.netname = "Playtest";
	p.gender = "Male";
	p.password_hash = "";
	p.token_hash = "";
	p.spouse = "";
	p.guildname = "";
	p.zonename = "";
	p.is_admin = 0;
	p.skintone = 0;
	p.haircolor = 0;
	p.eyecolor = 0;
	p.hairstyle = HAIRSTYLE_CLASSIC;
	p.afk = 0;
	p.spawnloc = 0;
	p.lantern = 0;
	p.camera_toggle = 0;
	p.music = 0;

	p.health = p.max_health = 100;
	p.mana = p.max_mana = 25;
	p.level = 1;
	p.exp = 0;
	p.exp_next = 100;
	p.exp_oldnext = 0;
	p.stamina = 100;
	p.skillpoints = 25;
	p.renown = 0;
	p.gold = 100;
	p.gold_bank = 0;

	p.attack_power_min = 2;
	p.attack_power_max = 6;
	p.attack_speed = 1.2;
	p.attack_stamina = 25;
	p.attack_type = 1;
	p.attack_length = 64;
	p.main_hand = "Broken Sword";
	p.off_hand = "Broken Buckler";
	p.blockvalue = 4;
	p.projectile_power_min = 0;
	p.projectile_power_max = 0;
	p.spell_equipped = "None";
	p.spell_power_min = 0;
	p.spell_power_max = 0;

	p.armorname = "Plain Clothes";
	p.armorvalue = 0;
	p.helmetname = "None";
	p.helmetvalue = 0;
	p.helmet_visible = 1;
	p.greavesname = "None";
	p.greavesvalue = 0;
	p.capename = "None";
	p.capevalue = 0;
	p.bootsname = "None";
	p.bootsvalue = 0;
	p.shouldersname = "None";
	p.shouldersvalue = 0;
	p.glovesname = "None";
	p.glovesvalue = 0;
	p.ring1name = "None";
	p.ring1value = 0;
	p.ring2name = "None";
	p.ring2value = 0;
	p.necklacename = "None";
	p.necklacevalue = 0;
	p.hatchet_durability = 100;
	p.pick_durability = 100;

	p.pvp = 0;
	p.pvpenable_count = 0;
	p.pvp_autoflagged = 0;
	p.poison_finished = 0;
	p.incombat = FALSE;
	p.deadflag = DEAD_NO;
	p.menu = MENU_OFF;
	p.bonfire = FALSE;
	p.cast_finished = 0;
	p.cast_finished_spell = "";
	p.melee_finished = 0;
	p.dodge_finished = 0;
	p.stagger_finished = 0;
	p.anistate = ANISTATE_NONE;
	p.food_buff_type = 0;
	p.food_damage_bonus = 0;
	p.food_buff_finished = 0;
	p.food_buff_paused = 0;
	p.food_buff_client_synced = FALSE;
	// invested skills from a previous playtest on this slot must not
	// carry into the fresh character alongside a fresh 25 points
	p.skill_unarmed = 0;
	p.skill_slash = 0;
	p.skill_pierce = 0;
	p.skill_bash = 0;
	p.skill_stealth = 0;
	p.skill_backstab = 0;
	p.skill_offensivemagic = 0;
	p.skill_defensivemagic = 0;
	p.skill_neutralmagic = 0;
	p.skill_endurance = 0;
	p.skill_spellresist = 0;
	p.skill_archery = 0;
	p.skill_healthregen = 0;
	p.skill_manaregen = 0;
	p.skill_haggle = 0;
	p.skill_climb = 0;
	p.skill_swim = 0;
	p.skill_acrobatic = 0;
	p.skill_mining = 0;
	p.skill_fishing = 0;
	p.skill_woodcutting = 0;
	p.skill_cooking = 0;
	p.skill_smithing = 0;
	p.skill_herbalism = 0;
	Herb_Clear(p);
	p.potion_shards = 0;
	Aura_Clear(p);
	Vamp_Reset(p);
	p.inv_count = 0;
	for (i = 0; i < MAX_INVENTORY; i++)
	{
		p.inventory[i] = "";
		p.inventory_count[i] = 0;
		p.last_inventory[i] = "";
		p.last_inventory_count[i] = 0;
	}
	p.spell_count = 0;
	for (i = 0; i < MAX_SPELLS; i++)
		p.spell[i] = "";
	p.player_quest_count = 0;
	Hotbar_Clear(p);
	p.inv_save_pending = FALSE;
	p.quest_save_pending = FALSE;
	p.hotbar_save_pending = FALSE;
	p.save_pending_time = 0;
	p.inv_full_resend = TRUE;
};

void(vector org, float yaw) CSEv_PlaytestSpawn_vf =
{
	string why;
	vector ground;
	why = Placed_Gate(self); // developer + client + overworld
	if (why != "")
	{
		Playtest_Send(self, 0, why, self.origin, self.angles_y);
		return;
	}
	if (!Playtest_FloodOk(self))
		return;
	if (!self.playtest && (self.loggedin || self.loginname != ""))
	{
		// never wipe a real logged-in character in memory to make room
		// for the throwaway (it is never saved, so the real character's
		// unsaved progress would simply be gone)
		Playtest_Send(self, 0, "Playtest: a real character is logged in on this client, log out first", self.origin, self.angles_y);
		return;
	}
	if (!Placed_OrgOk(org) || yaw != yaw || fabs(yaw) > 3600)
	{
		Playtest_Send(self, 0, "Playtest: origin/yaw out of bounds", self.origin, self.angles_y);
		return;
	}
	// trace to the ground under the requested origin
	traceline(org + '0 0 64', org - '0 0 512', TRUE, self);
	if (trace_fraction >= 1)
	{
		Playtest_Send(self, 0, "Playtest: no ground under that origin", self.origin, self.angles_y);
		return;
	}
	ground = trace_endpos + '0 0 1';
	{
		float was_playtest;
		was_playtest = self.playtest;
		Playtest_InitChar(self);
		self.playtest = was_playtest; // restored below; chain add is once-only
	}
	self.playtest_org = ground;
	// developer mode skipped PutClientInServer: wire the send path and
	// player chain the way it would have, then spawn as a real player
	if (!self.playtest)
	{
		self.playtest_movetype = self.movetype; // preserve editor noclip/fly state
		player_chain_add(self);
	}
	self.playtest = TRUE;
	self.SendEntity = Player_SendEntity;
	PlayerSpawn(1);
	setorigin(self, ground);
	self.angles = [0, Placed_NormYaw(yaw), 0];
	self.fixangle = TRUE;
	self.velocity = '0 0 0';
	self.health = self.max_health;
	self.mana = self.max_mana;
	self.stamina = 100;
	print(sprintf("Playtest: spawned at %v yaw %g\n", ground, self.angles_y));
	Playtest_Send(self, 1, "Playtest: spawned (throwaway character, never saved)", ground, self.angles_y);
};

void() CSEv_PlaytestEnd =
{
	// Deliberately no developer gate: ending playtest only restores the
	// editor body, and if developer was turned off mid-playtest the
	// throwaway must not be trapped (its saves are refused, so a real
	// login on top of it would lose progress). Spawn stays gated.
	if (!Net_IsClient(self))
		return;
	if (!Playtest_FloodOk(self))
		return;
	if (!self.playtest)
	{
		Playtest_Send(self, 0, "Playtest: not in playtest", self.origin, self.angles_y);
		return;
	}
	// monsters/players/alleys drop the playtest body as a target, and
	// attacker-credit / dialogue / spar references are cleared before
	// the body changes identity (sv_placed.qc sweep)
	Placed_ClearRefs(self);
	CombatLog_ClearAttackers(self);
	self.playtest = FALSE;
	self.playtest_org = '0 0 0';
	// restore the unspawned developer body (PutClientInServer returns
	// immediately in developer mode, so this is its resting state)
	self.classname = "notloggedin";
	self.loggedin = FALSE;
	self.loginname = "";
	self.menu = MENU_OFF;
	self.solid = SOLID_NOT;
	self.movetype = self.playtest_movetype; // restore editor noclip/fly state
	self.playtest_movetype = MOVETYPE_WALK;
	self.takedamage = DAMAGE_NO;
	self.radius_candamage = FALSE;
	self.dimension_hit = 0;
	self.dimension_solid = 0;
	self.deadflag = DEAD_NO;
	self.health = self.max_health = 100;
	self.velocity = '0 0 0';
	self.effects = 0;
	self.alpha = 1;
	self.incombat = FALSE;
	self.bonfire = FALSE;
	self.cast_finished = 0;
	self.cast_finished_spell = "";
	self.melee_finished = 0;
	self.dodge_finished = 0;
	self.stagger_finished = 0;
	self.anistate = ANISTATE_NONE;
	self.food_buff_type = 0;
	self.food_buff_finished = 0;
	self.food_buff_paused = 0;
	Herb_Clear(self);
	self.inv_save_pending = FALSE;
	self.quest_save_pending = FALSE;
	self.hotbar_save_pending = FALSE;
	self.save_pending_time = 0;
	self.view_ofs = [0, 0, 48];
	setsize(self, [-16, -16, 0], [16, 16, 56]);
	setmodel(self, string_null);
	self.modelindex = 0;
	self.SendEntity = 0;
	player_chain_remove(self); // back to the never-chained developer body
	print("Playtest: ended, editor body restored\n");
	Playtest_Send(self, 0, "Playtest: ended, editor body restored", self.origin, self.angles_y);
};
