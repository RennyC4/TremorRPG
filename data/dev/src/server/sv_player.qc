//
//	Player.qc - Various stuff done for the player, including per-frame functions like PlayerPreThink and PlayerPostThink, also client specific stuff like PutClientInServer etc
//

float(entity ePVEnt, float flChanged) Player_SendEntity;
.float sparm_read_pending;

void(entity pl) SendMOTD =
{
	// MOTD + holiday event line, sent on connect so the LOGIN screen
	// shows it (not just after entering the world).
	msg_entity = pl;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_MOTD);
	string fullmotd = motd;
	if (Holiday_Multiplier() > 1)
		fullmotd = strcat(motd, "\n^3Holiday event: ", holiday_name, "! +", ftos(bound(0, cvar("tremor_sv_holiday_bonus"), 4) * 100), "% EXP and gold.^7\n");
	WriteString(MSG_MULTICAST, fullmotd);
	multicast(pl.origin, MULTICAST_ONE_R);
};
void() ClientConnect = {SpinDown_ClientJoined(); SendMOTD(self);}; // sv_spindown.qc
float(entity player) NPC_PlayerNear;
void(entity npc, entity player, float farewell) NPC_PlayVoice;

void() CSEv_ShutDownMenus =
{
	// The login / character select screens are server-driven state, not closable menus:
	// shutting them down from the client would strand the player with no screen.
	if (self.menu == MENU_LOGIN || self.menu == MENU_CHARSELECT)
		return;

	Client_PlaySound(self, "menu/menu_close.wav");

	// Leaving an NPC window: the NPC says goodbye (sv_npc.qc)
	if (self.menu == MENU_DIALOGUE || self.menu == MENU_BUYSELL || self.menu == MENU_BANKING || self.menu == MENU_QUESTPREVIEW || self.menu == MENU_GUILDBANK || self.menu == MENU_BARBER || self.menu == MENU_SMITHING)
	{
		if (NPC_PlayerNear(self))
			NPC_PlayVoice(self.npc_last_talk, self, TRUE);
	}

	self.menu = MENU_OFF;
};
void(entity targ, float type) CSEv_Player_SaveChar;
void(entity player) SendPlayerInventory;
void(entity player) Shop_SendPrices; // sv_inventory.qc
void(entity player) SendMagicSpells;
void(entity p) Player_FlushPendingSaves; // sv_saveload.qc
void(entity p) Hotbar_Send; // sv_hotbar.qc
void(entity p) Hotbar_Clear; // sv_hotbar.qc
void() ClientKill = {};
void() SetNewParms = { SpinDown_PlayerComing(); };
void(float elapsedtime) SV_PausedTic = {};
void() info_player_start = {};
float(string charname) Character_LoadAndSpawn; // sv_saveload.qc: shared load+spawn core (caller verified ownership)

#define player_dimension_hit 1
#define player_dimension_solid 2

//
// Parms - for map transfers
//

void(string reads1, string reads2, string reads3, string reads4, string reads5) CSEv_SSQC_ReadsParms_sssss =
{
	if (self.classname != "player" || !self.loggedin || !self.sparm_read_pending)
		return;

	self.sparm_read_pending = FALSE;

	// Equipment is loaded from the server-side character save during map transfer.
	// Client string parms are only a consistency check and are never authoritative.
	if (reads1 != self.main_hand || reads2 != self.off_hand || reads3 != self.armorname ||
		reads4 != self.spell_equipped || reads5 != self.helmetname)
		return;
};

void() WipeParms =
{
	parm1 = 0;
	parm2 = 0;
	parm3 = 0;
	parm4 = 0;
	parm5 = 0;
	parm6 = 0;
	parm7 = 0;
	parm8 = 0;
	parm9 = 0;
	parm10 = 0;
	parm11 = 0;
	parm12 = 0;
	parm13 = 0;
	parm14 = 0;
	parm15 = 0;
	parm16 = 0;
	parm17 = 0;
	parm18 = 0;
	parm19 = 0;
	parm20 = 0;
	parm21 = 0;
	parm22 = 0;
	parm23 = 0;
	parm24 = 0;
	parm25 = 0;
	parm26 = 0;
};

void() SetChangeParms =
{
	Dracula_Leaves(); // the kill of the Count, if it has not been counted yet (sv_dracula.qc)
	CSEv_Player_SaveChar(self, 1); // map transfer save user character before map change (saves inventory/spells properly etc)

	// write updated client string parms
	msg_entity = self;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_WRITESPARM);
	multicast(self.origin, MULTICAST_ONE_R);
	//

	parm1 = self.loggedin;
	parm2 = self.spawnloc;
	parm3 = self.health;
	parm4 = self.max_health;
	parm5 = self.mana;
	parm6 = self.max_mana;
	parm7 = self.gold;
	parm8 = self.exp;
	parm9 = self.exp_next;
	parm10 = self.level;
	parm11 = self.skillpoints;
	parm12 = self.attack_power_min;
	parm13 = self.attack_power_max;
	parm14 = self.attack_speed;
	parm15 = self.attack_type;
	parm16 = self.attack_stamina;
	parm17 = self.attack_length;
	parm18 = self.armorvalue;
	parm19 = self.blockvalue;
	parm20 = self.spell_power_min;
	parm21 = self.spell_power_max;
	parm22 = self.skill_mining;
	parm23 = self.skill_fishing;
	parm24 = self.skill_woodcutting;
	parm25 = self.lantern;
	parm26 = self.camera_toggle;
};

// Cluster map transfer (FTE_SV_CLUSTER): the engine calls this instead of
// SetChangeParms when clustertransfer() sends a player to another node, so
// it must do everything SetChangeParms does (character save + sparms +
// spawn parms). The flag is the point: the destination accepting the
// player makes THIS node drop the client, so ClientDisconnect runs here
// for a transfer exactly as for a logout. Party_PlayerLeft reads the flag
// and keeps the party membership; without it every transfer removed the
// member (a party of two disbanded). ClientDisconnect reads it too and
// skips the combat-log death and the disconnect save (the save above
// already wrote the character; a second one from this stale entity could
// clobber the destination node's state). Cleared on arrival
// (Party_PlayerLoaded), on abort (Party_Think, engine no longer
// transferring), on logout-to-select, and after Party_PlayerLeft decides.
void() SetTransferParms =
{
	self.cluster_transferring = time + 30; // deadline: Party_Think clears it after this if the transfer aborted
	SetChangeParms();
};

void() SetCheckParms =
{
	// Parms are advisory, not authoritative: SetChangeParms saved the character right before
	// setting them, so an out-of-range parm is stale or defaulted (WipeParms zeroes them on
	// disconnect) and the value loaded from the save is the correct fallback. Each parm is only
	// applied if it is in range; otherwise the loaded value stands.
	// E3: maxima are now capped at the same SAVE_MAX_* bounds batch 1 uses in
	// Save_ValidatePlayer (which runs after this and would clamp the same values — this is
	// defense in depth, so a forged parm is never visible even between the two), and health
	// and mana are checked against the maxima loaded from the save, not the parm-supplied
	// ones: a forged parm4/parm6 can no longer raise the ceiling health/mana are checked
	// against. The loaded maxima are snapshotted first, before any parm is applied.
	float loaded_max_health = self.max_health;
	float loaded_max_mana = self.max_mana;

	if (parm1 == 1)
		self.loggedin = 1;
	if (parm2 >= 0)
		self.spawnloc = parm2;
	if (parm4 > 0)
	{
		if (parm4 > SAVE_MAX_HEALTH)
			self.max_health = SAVE_MAX_HEALTH;
		else
			self.max_health = parm4;
	}
	if (parm6 > 0)
	{
		if (parm6 > SAVE_MAX_MANA)
			self.max_mana = SAVE_MAX_MANA;
		else
			self.max_mana = parm6;
	}
	if (parm3 >= 1)
	{
		if (parm3 <= loaded_max_health)
			self.health = parm3;
	}
	if (parm5 >= 0)
	{
		if (parm5 <= loaded_max_mana)
			self.mana = parm5;
	}
	if (parm7 >= 0)
	{
		if (parm7 > SAVE_MAX_GOLD)
			self.gold = SAVE_MAX_GOLD;
		else
			self.gold = parm7;
	}
	if (parm8 >= 0)
	{
		if (parm8 > SAVE_MAX_EXP)
			self.exp = SAVE_MAX_EXP;
		else
			self.exp = parm8;
	}
	if (parm9 > 0)
	{
		if (parm9 > SAVE_MAX_EXP_NEXT)
			self.exp_next = SAVE_MAX_EXP_NEXT;
		else
			self.exp_next = parm9;
	}
	if (parm10 >= 1)
	{
		if (parm10 > SAVE_MAX_LEVEL)
			self.level = SAVE_MAX_LEVEL;
		else
			self.level = parm10;
	}
	if (parm11 >= 0)
	{
		if (parm11 > SAVE_MAX_SKILLPOINTS)
			self.skillpoints = SAVE_MAX_SKILLPOINTS;
		else
			self.skillpoints = parm11;
	}
	if (parm12 >= 0)
	{
		if (parm12 > SAVE_MAX_POWER)
			self.attack_power_min = SAVE_MAX_POWER;
		else
			self.attack_power_min = parm12;
	}
	if (parm13 >= 0)
	{
		if (parm13 > SAVE_MAX_POWER)
			self.attack_power_max = SAVE_MAX_POWER;
		else
			self.attack_power_max = parm13;
	}
	if (parm14 > 0)
	{
		if (parm14 < 0.1)
			self.attack_speed = 0.1;
		else
			self.attack_speed = parm14;
	}
	if (parm15 >= 0)
	{
		if (parm15 <= 4)
			self.attack_type = parm15;
	}
	if (parm16 >= 0)
	{
		if (parm16 > 100)
			self.attack_stamina = 100;
		else
			self.attack_stamina = parm16;
	}
	if (parm17 >= 0)
	{
		if (parm17 > 200)
			self.attack_length = 200;
		else
			self.attack_length = parm17;
	}
	if (parm18 >= 0)
		self.armorvalue = parm18;
	if (parm19 >= 0)
	{
		if (parm19 > 100)
			self.blockvalue = 100;
		else
			self.blockvalue = parm19;
	}
	if (parm20 >= 0)
	{
		if (parm20 > SAVE_MAX_POWER)
			self.spell_power_min = SAVE_MAX_POWER;
		else
			self.spell_power_min = parm20;
	}
	if (parm21 >= 0)
	{
		if (parm21 > SAVE_MAX_POWER)
			self.spell_power_max = SAVE_MAX_POWER;
		else
			self.spell_power_max = parm21;
	}
	if (parm22 >= 0)
	{
		if (parm22 > SAVE_MAX_JOB_SKILL)
			self.skill_mining = SAVE_MAX_JOB_SKILL;
		else
			self.skill_mining = parm22;
	}
	if (parm23 >= 0)
	{
		if (parm23 > SAVE_MAX_JOB_SKILL)
			self.skill_fishing = SAVE_MAX_JOB_SKILL;
		else
			self.skill_fishing = parm23;
	}
	if (parm24 >= 0)
	{
		if (parm24 > SAVE_MAX_JOB_SKILL)
			self.skill_woodcutting = SAVE_MAX_JOB_SKILL;
		else
			self.skill_woodcutting = parm24;
	}
	if (parm25 == 0 || parm25 == 1)
		self.lantern = parm25;
	if (parm26 == 0 || parm26 == 1)
		self.camera_toggle = parm26;
};

void() SetCheckStringParms = // read updated client string parms
{
	msg_entity = self;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_READSPARM);
	multicast(self.origin, MULTICAST_ONE_R);
};

//

.float climb_stamina_time; // climbing done since the last point of stamina was paid
.float climb_last;         // when the player last climbed: a jump key event arriving late is not a jump off the top
.float mantle_left;        // seconds of movement left to get over an edge, then give up

// Climb, if there's a wall in front to climb. Runs once for every movement command that holds INPUT_CLIMB
// (SV_RunClientCommand below), and once from the PlayerJump event for the first press. The moving itself is PM_ClimbMove in
// sh_physics.qc, which the client's prediction runs as well; dt is the length of the command and pays the stamina.
void(float dt) PlayerClimb =
{
	if (self.climbing == CLIMB_MANTLE)
		return; // already on the way over (PM_MantleMove, sh_physics.qc)
	if (self.climb_finished > time)
		return;
	if (self.levitate_finished > time)
		return;

	if (self.stamina <= 0)
	{
		if (PM_ClimbProbe(self, self.origin, self.v_angle_y) && PM_ClimbableHit())
		{
			self.stamina = 0;
			self.climb_finished = time + CLIMB_REST;
		}
		return;
	}

	if (!PM_ClimbMove(self, self.v_angle_y, self.skill_climb))
		return;

	self.inair_count = 0; // reset inair counter on climbing
	self.fall_maxspeed = 0;
	self.climb_last = time;
	// Jumping into a wall then climbing used to leave ANISTATE_JUMP set for the
	// whole climb (it only clears on landing): the climber's own client ignored
	// it and played Climb, but watchers route any nonzero anistate through
	// OtherPlayer_Anistate and saw the Jump clip replay up the wall.
	if (self.anistate == ANISTATE_JUMP)
		self.anistate = ANISTATE_NONE;

	// one point per stamcalc seconds of climbing, counted in command time: late commands arrive in a bunch
	float stamcalc = max(0.05, 0.01 + (self.skill_climb * 0.0005)) + 0.015;
	self.climb_stamina_time += dt;
	while (self.climb_stamina_time >= stamcalc)
	{
		self.climb_stamina_time -= stamcalc;
		self.stamina -= 1;
	}

	if (self.climbing == CLIMB_MANTLE)
		self.mantle_left = 1.1;
};

void() Player_RemoveCrouch =
{
	vector from = self.origin;
	vector mins = [-16, -16, 0];
	vector maxs = [16, 16, 56]; // standing bbox

	tracebox(from, mins, maxs, from, MOVE_NOMONSTERS, self);

	if (trace_fraction) // trace is clear
	{
		self.crouch = FALSE;
		self.view_ofs = [0, 0, 48];
		setsize (self, mins, maxs);
	}
};

void() CSEv_PlayerJump =
{
    if (!self.loggedin)
        return;
    if (self.bonfire)
        return;
    if (self.dodge_finished > time)
        return;
	if (self.spellani_finished > time)
		return;
    if (self.stagger_finished > time)
        return;

    PlayerClimb(0);

    if (self.climbing)
        return;
    if (self.climb_last + 0.25 > time)
        return; // the press that started the climb, delivered late
    if (self.melee_finished > time)
        return;
	if (self.fishcast_finished > time) // fishing
		return;
	if (self.fishing_finished > time) // fishing
		return;
    if (!(self.flags & FL_ONGROUND))
        return;
    if (self.menu == MENU_CHARACTER || self.menu == MENU_INVENTORY || self.menu == MENU_COOKING ||
        self.menu == MENU_MAGIC || self.menu == MENU_BANKING || self.menu == MENU_QUESTLOG || self.menu == MENU_SOCIAL
        || self.menu == MENU_GUILDBANK || self.menu == MENU_BARBER || self.menu == MENU_SMITHING || self.menu == MENU_ALCHEMY || self.menu == MENU_TRANSPORT || self.menu == MENU_WARGAMES || self.menu == MENU_WORLDMAP)
        return;

    // Skill-based calculations
    float stamcalc = self.skill_acrobatic * 0.35;
    float jumpcalc = self.skill_acrobatic * 1.1;

    // Cap
    if (stamcalc > 35)
        stamcalc = 35;

    // Cap jump bonus to avoid excessive height
    float maxJumpBonus = 150; // tweak as needed
    if (jumpcalc > maxJumpBonus)
        jumpcalc = maxJumpBonus;

    // Optional minimum stamina cost
    float staminaCost = max(5, 35 - stamcalc);

    if (self.stamina > 0) // DS-style: act on any positive stamina, go negative
    {
        Player_RemoveCrouch();
		// You should be able to jump out of spell casting
		if (self.cast_finished > time)
		{
			self.cast_finished = time;
			self.cast_finished_spell = ""; // important: always clear this after the spell is fired, or else it'll refire
			self.anistate = ANISTATE_NONE;
			sprint (self, PRINT_HIGH, "^1Spell cancelled!\n");
		}
		if (self.potion_use_finished > time) // cancel potion use
		{
			self.healthpot_heal_rate = self.healthpot_heal_remaining = 0;
			self.healthpot_finished = time;
			self.healthpot_buff_finished = time;
			self.manapot_heal_rate = self.manapot_heal_remaining = 0;
			self.manapot_finished = time;
			self.manapot_buff_finished = time;
			self.potion_use_finished = time;
		}

        // Perform jump
        self.velocity_z = (270 + jumpcalc);
        self.flags &= ~FL_ONGROUND; // take off: sh_physics.qc follows the ground over crests while FL_ONGROUND is set
        self.weaponframe = 0;
        self.pressedJump = TRUE; // Air melee check
        self.stamina = max(-30, self.stamina - staminaCost);
        self.stamina_spend_finished = time + 0.6;
		if (self.levitate_finished < time) // do not overwrite levitation state
			self.anistate = ANISTATE_JUMP;
    }
};

// Bump the transient-animation sequence for a dodge / step dodge / step counter clip.
// anim_trigger_prev keeps the clip before this one: entity updates are unreliable, so two
// bumps 0.5s apart (step dodge into its counter, repeated steps) can coalesce into a single
// delivered update with anim_seq jumping by 2, and the client needs both clip names to
// queue and play them instead of silently dropping the first (cl_playerani.qc).
void(float trig) Anim_BumpTrigger =
{
	self.anim_trigger_prev = self.anim_trigger;
	self.anim_trigger = trig;
	self.anim_seq++;
	if (self.anim_seq > 255)
		self.anim_seq = 1;
};

void(float whichdir) CSEv_PlayerDodge_f =
{
	if (!self.loggedin)
		return;
	if (Mount_Dismount(self))
		return;
	if (self.bonfire)
		return;
	if (self.spellani_finished > time)
		return;
	if (self.climbing)
		return;

// You should be able to dodge out of stagger
//	if (self.stagger_finished > time)
//		return;

	if (self.dodge_finished > time)
		return;
	if (self.melee_finished > time)
		return;
	if (self.fishcast_finished > time) // fishing
		return;
	if (self.fishing_finished > time) // fishing
		return;
	if (!(self.flags & FL_ONGROUND))
		return;
	if (self.menu == MENU_CHARACTER || self.menu == MENU_INVENTORY || self.menu == MENU_COOKING || self.menu == MENU_MAGIC || self.menu == MENU_BANKING
	|| self.menu == MENU_QUESTLOG || self.menu == MENU_SOCIAL || self.menu == MENU_GUILDBANK || self.menu == MENU_BARBER || self.menu == MENU_SMITHING || self.menu == MENU_ALCHEMY || self.menu == MENU_TRANSPORT || self.menu == MENU_WARGAMES || self.menu == MENU_WORLDMAP)
		return;

	float dodge_cost = max(5, 25 - (self.skill_endurance * 0.015));
	if (self.stamina > 0)
	{
		// You should be able to dodge out of spell casting
		if (self.cast_finished > time)
		{
			self.cast_finished = time;
			self.cast_finished_spell = ""; // important: always clear this after the spell is fired, or else it'll refire
			self.anistate = ANISTATE_NONE;
			sprint (self, PRINT_HIGH, "^1Spell cancelled!\n");
		}

		if (self.potion_use_finished > time) // cancel potion use
		{
			self.healthpot_heal_rate = self.healthpot_heal_remaining = 0;
			self.healthpot_finished = time;
			self.healthpot_buff_finished = time;
			self.manapot_heal_rate = self.manapot_heal_remaining = 0;
			self.manapot_finished = time;
			self.manapot_buff_finished = time;
			self.potion_use_finished = time;
		}

		self.stamina = max(-30, self.stamina - dodge_cost);
		self.stamina_spend_finished = time + 0.6;
		self.dodgedir = whichdir;
		self.stepcounter_hit_finished = 0; // a new dodge supersedes any late counter hit still owed
		self.stepcounter_attack_active = FALSE;
		//print (ftos(self.dodgedir), "\n");

		if (whichdir == 8)
		{
			self.godmode_finished = time + 0.35;
			self.dodge_finished = time + 0.5;
			// Counter window runs a full second past the END of the step dodge (it used to
			// end 1s after the step started, so attacks were blocked for the first 0.5s of
			// it and latency ate most of the rest: online the usable window was ~0.45s-RTT).
			if (self.main_hand != "Fishing Rod")
				self.stepdodge_counter = self.dodge_finished + 1;
			else
				self.stepdodge_counter = time; // no counter with the rod out, clear any stale window
			self.anistate = ANISTATE_STEPDODGE;
			Anim_BumpTrigger(ANISTATE_STEPDODGE);
		}
		else
		{
			self.godmode_finished = time + 0.2;
			self.dodge_finished = time + 0.8;
			self.anistate = ANISTATE_DODGE;
			Anim_BumpTrigger(ANISTATE_DODGE);
		}

		self.velocitypush_finished = self.dodge_finished;
		self.lockview_finished = self.dodge_finished;
		self.stagger_finished = time; // remove stagger on dodge

		Player_RemoveCrouch(); // remove crouch
	}
};

// camera toggle from csqc -> ssqc for various reasons
void(float on) CSEv_Sprint_f =
{
	self.sprinting = on;
};

void(float toggle) CSEv_CameraToggle_f =
{
	if (self.menu != MENU_OFF)
		return;

	if (!toggle)
		self.camera_toggle = FALSE;
	else
		self.camera_toggle = TRUE;
};

// pitch update from CSQC
void(vector ang) CSEv_PitchUpdate_v =
{
	if (!ang)
		return;

	makevectors (ang);
	self.angles_x = ang_x;
	self.fixangle = TRUE;
};

void() CSEv_PlayerCrouch =
{
	if (!self.loggedin)
		return;
	if (Mount_Dismount(self))
		return;
	if (self.blocking)
		return;
	if (self.deadflag == DEAD_DEAD || self.health <= 0)
		return;
	if (self.potion_use_finished > time)
		return;
	if (self.bonfire)
		return;
	if (self.melee_finished > time)
		return;
	if (self.fishcast_finished > time) // fishing
		return;
	if (self.fishing_finished > time) // fishing
		return;
	if (self.stagger_finished > time)
		return;
	if (self.cancast_finished > time) // for insta-cast spells
		return;
	if (self.cast_finished > time)
		return;
	if (self.spellani_finished > time)
		return;

	// --- Entering crouch ---
	if (!self.crouch)
	{
		setsize(self, [-16, -16, 0], [16, 16, 28]);
		self.view_ofs = [0, 0, 24];
		self.crouch = TRUE;
	}
	else
		Player_RemoveCrouch();
};

void() SV_RunClientCommand =
{
	input_buttons &= ~2; // taking over +jump

	// Climbing travels in the movement commands (INPUT_CLIMB, sh_physics.qc), not as an event per frame: events are
	// reliable, so one lost packet held them all back while the commands went on, and the player slid off the wall.
	self.v_angle = input_angles; // PlayerClimb aims with it
	pm_climbed = FALSE;
	if ((input_buttons & INPUT_CLIMB) && pm_enabled && self.loggedin && self.health > 0 && !self.bonfire && self.movetype == MOVETYPE_WALK
		&& self.dodge_finished <= time && self.spellani_finished <= time && self.stagger_finished <= time)
		PlayerClimb(input_timelength);
	if (self.climbing == CLIMB_MANTLE)
		self.mantle_left -= input_timelength;

	Tremor_PlayerPhysics(self); // sh_physics.qc, also used by client prediction
};

// Impulse 1, split in two (CSAddon batch, 2026-12-17):
//   coords print - placement workflow. Available to developer / sv_cheats
//     (local + singleplayer dev, where those are the operator's own cvars)
//     and to admins on a live server (self.is_admin, set from admins.txt at
//     login in Social_PlayerLoaded - sv_admin.qc), where developer/sv_cheats
//     stay off. Harmless information, so no sv_cheats requirement.
//   stat grant - cheats proper (99999 gold/skillpoints, level+1, heal,
//     potions/fish). sv_cheats ONLY, deliberately no admin requirement:
//     Admin_IsAdmin reads admins.txt next to chr/, which is not in the repo
//     and need not exist on a local/singleplayer install, so requiring it
//     would break the local cheat workflow for anyone who never created
//     that file. sv_cheats is itself an explicit server-operator opt-in;
//     a live server simply never sets it.
void() Player_DeveloperBind =
{
	if (cvar("developer") > 0 || cvar("sv_cheats") > 0 || self.is_admin)
	{
		string pos_x = ftos(self.origin_x);
		string pos_y = ftos(self.origin_y);
		string pos_z = ftos(self.origin_z);

		string ang_x = ftos(self.angles_x);
		string ang_y = ftos(self.angles_y);
		string ang_z = ftos(self.angles_z);

		sprint(self, PRINT_HIGH, "Coords: ", pos_x, " ", pos_y, " ", pos_z);
		sprint(self, PRINT_HIGH, "\nAngles: ", ang_x, " ", ang_y, "\n");
	}

	if (cvar("sv_cheats") > 0) // give cheat stats - sv_cheats only, see header
	{
		self.skillpoints = 99999;
		self.gold = 99999;

		// Jump straight to level 99 and keep the EXP bar in a valid state.
		// EXP is cumulative; level 99 starts at the level-98 threshold.
		self.level = 99;
		self.exp_oldnext = ceil(100 * (98 * 98 * 1.15));
		self.exp = self.exp_oldnext;
		self.exp_next = ceil(100 * (99 * 99 * 1.15));

		self.mana = self.max_mana;
		self.health = self.max_health;

		AddToInventory(self, "Health Potion", 1);
		AddToInventory(self, "Mana Potion", 1);
		AddToInventory(self, "Small Fish", 10); // debug item

		AddToInventory(self, "Health Potion", 1);
		AddToInventory(self, "Mana Potion", 1);
		AddToInventory(self, "Small Fish", 10); // debug item

	}
};

// Cheat teleport: console "tp x y z" / "teleport x y z" (cl_main.qc).
// sv_cheats ONLY, same policy as the stat grant above: a live server
// never sets sv_cheats, so this is inert there. No admin requirement,
// so local/singleplayer dev works without admins.txt.
void(vector dest) CSEv_CheatTeleport_v =
{
	if (cvar("sv_cheats") <= 0)
	{
		sprint(self, PRINT_HIGH, "tp: sv_cheats is off on this server\n");
		return;
	}
	if (!self.loggedin)
		return;
	// Reject NaN / absurd destinations (world is ~57k units across).
	if (dest_x != dest_x || dest_y != dest_y || dest_z != dest_z)
		return;
	if (dest_x < -40000 || dest_x > 40000 || dest_y < -40000 || dest_y > 40000 || dest_z < -2000 || dest_z > 8000)
	{
		sprint(self, PRINT_HIGH, "tp: destination out of range\n");
		return;
	}
	// Destination inside solid geometry: setorigin there makes the
	// engine unstick the player back to oldorigin, so tp printed
	// success while the character never moved (Aetherion pad coords
	// inside the town east hillside, 2026-12-23). Lift until the hull
	// is clear; if still solid, refuse honestly instead of lying.
	tracebox(dest, self.mins, self.maxs, dest, MOVE_NORMAL, self);
	if (trace_startsolid)
	{
		float lift;
		for (lift = 64; lift <= 512; lift += 64)
		{
			tracebox(dest + [0, 0, lift], self.mins, self.maxs,
				dest + [0, 0, lift], MOVE_NORMAL, self);
			if (!trace_startsolid)
				break;
		}
		if (trace_startsolid)
		{
			sprint(self, PRINT_HIGH, "tp: destination is inside solid geometry\n");
			return;
		}
		dest_z += lift;
		sprint(self, PRINT_HIGH, sprintf("tp: destination was solid, lifted %g units\n", lift));
	}
	pointparticles(PART_TELEPORT, self.origin);
	pointsound(self.origin, "magic/levitate.wav", 1, ATTN_NORM);
	setorigin(self, dest);
	Bonfire_StandUp(self);
	self.oldorigin = dest;
	self.velocity = '0 0 0';
	self.fall_maxspeed = 0;
	self.inair_count = 0;
	self.pm_landed = FALSE;
	self.pm_landspeed = 0;
	self.pm_sliding = FALSE;
	pointparticles(PART_TELEPORT, dest);
	pointsound(dest, "magic/levitateend.wav", 1, ATTN_NORM);
	sprint(self, PRINT_HIGH, sprintf("Teleported to %g %g %g\n", dest_x, dest_y, dest_z));
};

// called from CSQC ("show_character" console command)
void() CSEv_ToggleHelmetDisplay =
{
	if (!self.loggedin || self.deadflag != DEAD_NO || self.health <= 0)
		return;

	// Ignore repeated click events during the one-second toggle cooldown.
	if (self.helmet_toggle_finished > time)
		return;

	self.helmet_toggle_finished = time + 1;
	self.helmet_visible = !self.helmet_visible;
};

void() CSEv_PlayerShowStats = 
{
	if (self.deadflag != DEAD_NO)
		return;
	
	if (self.menu == MENU_CHARACTER)
	{
		self.menushut_finished = time + 0.2; // prevent +attack misfire
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav"); // sound
	}
	else if (self.menu == MENU_INVENTORY || self.menu == MENU_MAGIC || self.menu == MENU_QUESTLOG || self.menu == MENU_SOCIAL || self.menu == MENU_OFF)
	{
		if (self.menu == MENU_OFF)
			Client_PlaySound(self, "menu/menu_open.wav"); // sound
		else
			Client_PlaySound(self, "menu/menu_next.wav"); // sound
		self.menu = MENU_CHARACTER;
	}
};

// called from CSQC ("show_inventory" console command + button)
void() CSEv_PlayerShowInventory = 
{
	if (self.deadflag != DEAD_NO)
		return;

	if (self.menu == MENU_INVENTORY)
	{
		self.menushut_finished = time + 0.2; // prevent +attack misfire
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav"); // sound
	}
	else if (self.menu == MENU_CHARACTER || self.menu == MENU_MAGIC || self.menu == MENU_QUESTLOG || self.menu == MENU_SOCIAL || self.menu == MENU_OFF)
	{
		if (self.menu == MENU_OFF)
			Client_PlaySound(self, "menu/menu_open.wav"); // sound
		else
			Client_PlaySound(self, "menu/menu_next.wav"); // sound
		self.menu = MENU_INVENTORY;
	}		
};

// called from CSQC ("show_magic" console command)
void() CSEv_PlayerShowMagic = 
{
	if (self.deadflag != DEAD_NO)
		return;

	if (self.menu == MENU_MAGIC)
	{
		self.menushut_finished = time + 0.2; // prevent +attack misfire
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav"); // sound
	}
	else if (self.menu == MENU_CHARACTER || self.menu == MENU_INVENTORY || self.menu == MENU_QUESTLOG || self.menu == MENU_SOCIAL || self.menu == MENU_OFF)
	{
		if (self.menu == MENU_OFF)
			Client_PlaySound(self, "menu/menu_open.wav"); // sound
		else
			Client_PlaySound(self, "menu/menu_next.wav"); // sound
		self.menu = MENU_MAGIC;
	}
};

// called from CSQC ("show_questlog" console command + button)
void() CSEv_PlayerShowQuestLog = 
{
	if (self.deadflag != DEAD_NO)
		return;

	if (self.menu == MENU_QUESTLOG)
	{
		self.menushut_finished = time + 0.2; // prevent +attack misfire
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav");
	}
	else if (self.menu == MENU_CHARACTER || self.menu == MENU_INVENTORY || self.menu == MENU_MAGIC || self.menu == MENU_SOCIAL || self.menu == MENU_OFF)
	{
		if (self.menu == MENU_OFF)
			Client_PlaySound(self, "menu/menu_open.wav");
		else
			Client_PlaySound(self, "menu/menu_next.wav");

		self.menu = MENU_QUESTLOG;
	}
};

// called from CSQC button
void() CSEv_PlayerShowBuySell = {if (!self.loggedin) return; Client_PlaySound(self, "menu/menu_next.wav");self.menu = MENU_BUYSELL;};
void() CSEv_PlayerShowDialogue = {if (!self.loggedin) return; Client_PlaySound(self, "menu/menu_next.wav");self.menu = MENU_DIALOGUE;};
void() CSEv_PlayerShowBanking = {if (!self.loggedin) return; Client_PlaySound(self, "menu/menu_next.wav");self.menu = MENU_BANKING;};

void() CSEv_CookingOpen =
{
	if (self.classname != "player" || !self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD || !self.bonfire)
		return;
	if (self.menu != MENU_OFF)
		return; // the Cooking button only exists with no other window open
	self.menu = MENU_COOKING;
	Client_PlaySound(self, "menu/menu_open.wav");
};

// PvP flag (Jeremy, 2027-01-01: chat /pvp to flick it on and off fast). One
// shared path for the War Games window switch (cl_wargames.qc) and the /pvp
// chat command (sv_chat.qc), so the rules can never drift between them.
// .pvp: 0 = safe zone/town (zone-owned, flag unavailable), 1 = flagged,
// 2 = PvP-capable wilds with the flag off (the 7.5-minute auto-flag clock
// in PlayerPostThink runs only in state 2). Persisted in the .chr as PVP /
// PVP_ENABLE_COUNT / PVP_AUTOFLAGGED (sv_saveload.qc); nameplate colour and
// the HUD icon follow via ESF_PVP / STAT_PVP replication, nothing extra.
#define COMBATLOG_PVP_WINDOW 30 // seconds: PvP incombat lock, also the combat-log window below

// Seconds until p may flick PvP off, 0 = now. Reuses the existing locks, no
// new timer: incombat_finished (PvP hits set it +30, monsters +15) and the
// per-attacker last-hit stamps (RegisterAttacker, sv_combat.qc), which are
// refreshed by every PvP hit even on paths that only stamp incombat_finished
// when it has expired (DoDamage engage) — without them a player under
// continuous fire could flick off 30 s after the first hit. Sparring hits
// stamp 0, so a spar never arms this.
float(entity p) PvP_OffLockLeft =
{
	float left = 0;
	float i;
	float hit;

	if (p.incombat_finished > time)
		left = p.incombat_finished - time;
	for (i = 0; i < 8; i++)
	{
		hit = p.attacker_time[i];
		if (hit > 0)
			if (hit + COMBATLOG_PVP_WINDOW - time > left)
				left = hit + COMBATLOG_PVP_WINDOW - time;
		hit = p.overflow_time[i];
		if (hit > 0)
			if (hit + COMBATLOG_PVP_WINDOW - time > left)
				left = hit + COMBATLOG_PVP_WINDOW - time;
	}
	return left;
};

// want: -1 = toggle, 0 = off, 1 = on. Replies privately in p's chat box.
void(entity p, float want) PvP_Set =
{
	float target;
	float left;

	if (!p.loggedin)
		return;
	if (WG_Active())
	{
		// The battle owns .pvp (sv_wargames.qc sets it by phase); flicking it
		// here would be instant immunity mid-fight. The window switch is
		// already unreachable in a battle, this also closes a hand-sent event.
		Social_Notify(p, "^3PvP is set by the War Games here. /leavebattle to get out.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}
	if (p.spar_with != world)
	{
		Social_Notify(p, "^3Finish your spar first - PvP is untouched while sparring.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}
	if (p.deadflag != DEAD_NO)
	{
		Social_Notify(p, "^3PvP: you are dead.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}

	if (want < 0)
		target = (p.pvp == 1) ? 0 : 1;
	else
		target = want;

	if (target == 1 && p.pvp == 1)
	{
		if (p.pvp_autoflagged)
			Social_Notify(p, "^1PvP is ON ^7- the wilds flagged you. It ends when you reach a town.");
		else
			Social_Notify(p, "^1PvP is already ON ^7- other flagged players can attack you.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}
	if (target == 0 && p.pvp != 1)
	{
		if (!p.pvp)
			Social_Notify(p, "^2PvP is OFF ^7- towns and safe zones keep it that way.");
		else
			Social_Notify(p, "^2PvP is already OFF.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}

	if (target == 0)
	{
		if (p.pvp_autoflagged)
		{
			Social_Notify(p, "^3The wilds have flagged you. It ends when you reach a town.");
			Client_PlaySound(p, "menu/btn_generic.wav");
			return;
		}
		// Not mid-fight: toggling off was instant immunity
		left = PvP_OffLockLeft(p);
		if (left > 0)
		{
			Social_Notify(p, sprintf("^3Can't disable PvP while in combat - %g more seconds.", ceil(left)));
			Client_PlaySound(p, "menu/btn_generic.wav");
			return;
		}
		p.pvp = 2;
		// pvpenable_count is deliberately not reset (existing design, saved):
		// flicking on and off must not restart the wilds' auto-flag clock.
		if (p.pvpenable_count >= 360)
			Social_Notify(p, "^2PvP OFF. ^3The wilds will auto-flag you soon - reach a town to reset that clock.");
		else
			Social_Notify(p, "^2PvP OFF.");
		Client_PlaySound(p, "menu/btn_pvp.wav");
		return;
	}

	// target == 1 from here
	if (!p.pvp)
	{
		// Safe zone owns the flag (CoordZone_Check / trigger_zone clear it
		// within half a second), so refuse rather than flicker.
		Social_Notify(p, "^8PvP unavailable here ^7- towns and safe zones keep it off. Flag up out in the wilds.");
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}

	// switch dimension hit then run the trace: never flag up inside another
	// player, who would suddenly become solid to us (postthink recomputes
	// dimension_hit every frame from .pvp, so this only gates the switch)
	p.dimension_hit = player_dimension_hit + 1;
	tracebox(p.origin, p.mins, p.maxs, p.origin, MOVE_NORMAL, p);

	if (trace_startsolid)
	{
		Social_Notify(p, "^3Can't enable PvP, too close to another player!");
		p.dimension_hit = player_dimension_hit;
		Client_PlaySound(p, "menu/btn_generic.wav");
		return;
	}

	p.pvp = 1;
	Social_Notify(p, "^1PvP ON ^7- other flagged players can attack you.");
	Client_PlaySound(p, "menu/btn_pvp.wav");
};

// called from CSQC (PVP button in the War Games window)
void() CSEv_User_TogglePVP_ = { PvP_Set(self, -1); };

void() CheckImpulses =
{
	switch (self.impulse)
	{
		case 1:
			Player_DeveloperBind(); // Debugging
		break;
		default:
			break;
	}
	self.impulse = 0;
};

entity() get_spawn_point =
{
	entity spawnpoint;

	for (spawnpoint = world; (spawnpoint = find(spawnpoint, classname, "info_player_start"));)
	{
		if (spawnpoint.spawnloc == self.spawnloc)
			return spawnpoint;
	}
	return find(world, classname, "info_player_start"); // fallback: just return the first info_player_start
};

//
// Use button
//

// Treasure-chest fallback for Player_Use (2026-12-17): the generic use
// trace is a zero-width 72u ray from eye height (origin+48), but the chest
// bbox is only 44x32x32, so a level-aim F press sails over the lid and the
// player had to pitch down and stand close. Chests instead get a pitch-free
// proximity check: within CHEST_USE_RANGE origin-to-origin, roughly facing
// it horizontally (CHEST_USE_DOT), with world line of sight to its middle.
// Only used when the normal trace found nothing usable, so NPC/bonfire
// priority and ranges are unchanged. The client prompt (Chest_PreDraw)
// uses the same range/cone so prompt and collect agree.
entity() Player_FindChestUse =
{
	entity chest;
	entity best;
	vector dir;
	float dist;
	float best_dist;
	float facing;

	best = world;
	best_dist = CHEST_USE_RANGE + 1;
	makevectors([0, self.angles_y, 0]); // yaw only: pitch must not matter for a floor chest
	for (chest = world; (chest = find(chest, classname, "set_chest"));)
	{
		dist = vlen(chest.origin - self.origin);
		if (dist <= CHEST_USE_RANGE)
		{
			if (dist < best_dist)
			{
				dir = chest.origin - self.origin;
				dir_z = 0;
				facing = TRUE; // standing on top of it counts as facing it
				if (vlen(dir) >= 1)
					facing = (normalize(dir) * v_forward) > CHEST_USE_DOT;
				if (facing)
				{
					// world-only LOS to the chest middle: walls block, players/monsters don't
					traceline(self.origin + self.view_ofs, chest.origin + [0, 0, 16], TRUE, self);
					if (trace_fraction >= 1)
					{
						best = chest;
						best_dist = dist;
					}
				}
			}
		}
	}
	return best;
};

// Burning knocks you off your seat at a bonfire (Fireball_OnFireTick, sv_magic.qc): the same stand-up as pressing F in
// Player_Use below, without waiting out bonfire_finished.
// Clear bonfire sitting state without a message/save: teleports (spouse, pads,
// tp cheat, /stuck) stand you up at the destination instead of arriving seated
// with MOVETYPE_NONE + crouch hull + SIT anim and no way to move (2026-12-23).
// Rest benefits were already granted on sitting; bonfire_finished keeps the
// 1s input-bleed guard, cooking menu auto-closes when !bonfire (postthink).
void(entity p) Bonfire_StandUp =
{
	entity oldself;

	if (!p.bonfire)
		return;
	oldself = self;
	self = p;
	Player_RemoveCrouch();
	self.movetype = MOVETYPE_WALK;
	self.anistate = ANISTATE_NONE;
	self.bonfire = FALSE;
	self.bonfire_finished = time + 1; // fixes input bleed
	self.pvp_autoflagged = FALSE;
	self.pvpenable_count = 0;
	self = oldself;
};

void(entity p) Bonfire_ForceStand =
{
	Bonfire_StandUp(p);
	EventLog(p, "^1The flames force you to your feet!\n");
	CSEv_Player_SaveChar(p, 0); // full save
};

// Bonfires are triggers now (you walk through the flames and catch fire, bonfire_touch in sv_npc.qc) and a trace never hits
// a trigger, so the use trace below can't find them. Same idea as Player_FindChestUse: proximity and roughly facing it
// horizontally, with world line of sight. Range / cone are a bit wider than the client prompt (Bonfire_PreDraw, cl_misc.qc:
// USEDISTANCE * 1.13, strict cone). Only used when the trace found nothing usable, so NPC priority is unchanged.
entity() Player_FindBonfireUse =
{
	entity fire;
	entity best = world;
	float best_dist = USEDISTANCE * 1.25;
	float dist;
	float facing;
	vector dir;

	makevectors([0, self.angles_y, 0]);
	for (fire = world; (fire = find(fire, classname, "set_bonfire"));)
	{
		dist = vlen(fire.origin - self.origin);
		if (dist <= best_dist)
		{
			dir = fire.origin - self.origin;
			dir_z = 0;
			facing = TRUE; // standing in it counts as facing it
			if (vlen(dir) >= 1)
				facing = (normalize(dir) * v_forward) > CHEST_USE_DOT;
			if (facing)
			{
				traceline(self.origin + self.view_ofs, fire.origin + '0 0 40', TRUE, self); // world only
				if (trace_fraction >= 1)
				{
					best = fire;
					best_dist = dist;
				}
			}
		}
	}
	return best;
};

// An NPC you're facing within arm's reach whatever the camera's pitch, e.g. a merchant behind a stall's counter (the use trace
// hits the counter when you look down a little). Only used when the trace found nothing usable. World line of sight to
// the face or the chest, so it doesn't work through walls.
entity() Player_FindNPCUse =
{
	entity n;
	entity best = world;
	float best_dist = USEDISTANCE * 1.13; // the client prompt's range (cl_misc.qc)
	float dist;
	vector dir;

	makevectors([0, self.angles_y, 0]);
	for (n = world; (n = find(n, classname, "npc"));)
	{
		if (!n.th_use)
			continue;
		if (!NPC_Shown(n, self))
			continue;
		dist = vlen(n.origin - self.origin);
		if (dist > best_dist)
			continue;
		dir = n.origin - self.origin;
		dir_z = 0;
		if (vlen(dir) >= 1)
			if ((normalize(dir) * v_forward) <= CHEST_USE_DOT)
				continue;
		traceline(self.origin + self.view_ofs, n.origin + '0 0 52', TRUE, self);
		if (trace_fraction < 1)
			traceline(self.origin + self.view_ofs, n.origin + '0 0 36', TRUE, self);
		if (trace_fraction >= 1)
		{
			best = n;
			best_dist = dist;
		}
	}
	return best;
};

entity() Dusk_FindUse; // sv_castle.qc: notes and levers
void() Player_Use =
{
	// E1: a dead or not-yet-logged-in client must not open dialogue / use NPCs, like
	// CSEv_UseItem_s and CSEv_EquipSpell_s already refuse.
	if (!self.loggedin || self.health <= 0 || self.deadflag == DEAD_DEAD)
		return;

	if (self.bonfire && self.bonfire_finished < time)
	{
		Player_RemoveCrouch(); // remove crouch
		self.movetype = MOVETYPE_WALK; // start movement

		string eventlog_print = "^5You stand back up ...\n";
		EventLog(self, eventlog_print);
		self.anistate = ANISTATE_NONE;
		self.bonfire = FALSE;
		self.bonfire_finished = time + 1; // fixes input bleed
		self.pvp_autoflagged = FALSE;
		self.pvpenable_count = 0;
		CSEv_Player_SaveChar(self, 0); // full save
		return;
	}

	if (self.menu)
		return;

	if (Vamp_TryFeed()) // the Nightborn, on somebody who can't fend them off (sv_vampire.qc)
	{
		self.button3_pressed = TRUE;
		return;
	}

	makevectors (self.angles);
	vector source = self.origin;
	source = self.origin + self.view_ofs;
	traceline (source, source + v_forward * USEDISTANCE, MOVE_ENTCHAIN, self);

	if (trace_ent.th_use)
	{
		trace_ent.user = self;
		trace_ent.think = trace_ent.th_use;
		trace_ent.nextthink = time + 0.1;
	}
	else
	{
		entity fire = Player_FindBonfireUse();
		entity chest = world;
		entity npc;
		if (!fire)
			chest = Player_FindChestUse();
		if (fire)
		{
			fire.user = self;
			fire.think = fire.th_use;
			fire.nextthink = time + 0.1;
		}
		else if (chest)
		{
			chest.user = self;
			chest.think = chest.th_use;
			chest.nextthink = time + 0.1;
		}
		else if ((npc = Player_FindNPCUse()))
		{
			npc.user = self;
			npc.think = npc.th_use;
			npc.nextthink = time + 0.1;
		}
		else if ((npc = Dusk_FindUse()))
		{
			npc.user = self;
			npc.think = npc.th_use;
			npc.nextthink = time + 0.1;
		}
		else if (!Herb_TryUse()) // herbs and alchemy tables (sv_job_herbs.qc)
			sprint(self, PRINT_HIGH, "There's nothing there ...\n");
	}

	self.button3_pressed = TRUE;
};

//
// Block button
//

void() Player_ShieldBlock =
{
	if (self.blockvalue <= 0)
		return;
	if (self.fishcast_finished > time) // fishing
		return;
	if (self.fishing_finished > time) // fishing
		return;

	if (self.melee_finished < time && self.stagger_finished < time)
	{
		if (!self.blocking)
		{
			if (self.parry_finished < time && self.parry_cooldown_finished < time)
			{
				self.parry_finished = time + 0.135; // success window
				self.parry_cooldown_finished = time + 0.8;
			}			
		}
		self.blocking = TRUE;
	}
	else
		self.blocking = FALSE;
};

//
// Fall Damage
//

float() FallDamage_MediumMul =
{
    if (self.waterlevel >= 3)
        return FALL_WATER_MUL_LVL3;
    if (self.waterlevel >= 2)
        return FALL_WATER_MUL_LVL2;
    if (self.watertype == CONTENT_SLIME)
        return FALL_SLIME_MUL;
    if (self.watertype == CONTENT_LAVA)
        return FALL_LAVA_MUL;
    return 1; // normal air
};

// Sliding down a steep slope (sh_physics.qc) counts as being on the ground: it isn't a fall, and only
// the landing onto it can hurt. The physics measures each landing (pm_landspeed, PM_LandImpact): mostly
// the speed straight into the surface, so dropping onto a steep slope hurts less than onto flat ground
// (a long drop onto one still hurts), and jumping off a cliff onto flat ground hurts as before.
void() FallDamage_Update =
{
    float grounded = (self.flags & FL_ONGROUND) || self.pm_sliding;

    if (self.movetype == MOVETYPE_NOCLIP || self.health <= 0 || self.deadflag == DEAD_DEAD)
    {
        self.fall_maxspeed = 0;
        self.pm_landed = FALSE;
        self.pm_landspeed = 0;
        self.was_onground = grounded;
        return;
    }

    // While airborne, keep the largest downward speed seen this airtime
    if (!grounded && !self.climbing)
    {
		self.inair_count += frametime; // seconds airborne (was a frame count: jump-attack timing depended on server ticrate)
		if (self.inair_count >= 0.15 && !self.waterlevel && !self.climbing && self.levitate_finished < time)
			self.lockview_finished = time + 0.1; // lock view when leaving ground, but not over small inclines (climbing is fine)
        float down = - self.velocity_z; // positive when falling
        if (down > self.fall_maxspeed)
            self.fall_maxspeed = down;
    }

    // Landing
    if (grounded && !self.was_onground)
    {
		self.inair_count = 0;
        // small guard against multiple hits in the same frame slice
        if (time - self.last_landtime > LAND_COOLDOWN)
        {
            // Tremor physics measured the landing; engine physics (water etc) didn't, use the fall speed
            float impact = self.pm_landed ? self.pm_landspeed : self.fall_maxspeed;
            impact = impact - (self.skill_acrobatic / 2);
            float mul = FallDamage_MediumMul(); // cushion media reduces impact
            impact *= mul;

            // Reset for next airtime *before* any early exits
            self.fall_maxspeed = 0;
            self.last_landtime = time;

            // Soft landing sound only
            if (impact > FALL_SOFT_SPEED && impact <= FALL_DAMAGE_SPEED)
			{
				if (time >= self.land_sound_next) // not a rattle on steps and slopes
					if (self.mount) // hooves and tack, not boots (horse sounds 2027-01-01)
						sound (self, CHAN_AUTO, "horse/land0.wav", bound(0.5, impact / FALL_DAMAGE_SPEED, 1), ATTN_NORM);
					else
						sound (self, CHAN_AUTO, "land1.wav", 1, ATTN_NORM);
				self.land_sound_next = time + 0.35;
			}
            // Damage
            else if (impact > FALL_DAMAGE_SPEED)
            {
                float dmg = (impact - FALL_DAMAGE_SPEED) * FALL_SCALE;
				dmg = ceil(dmg);
				float rode = self.mount; // the blow throws him from the saddle: still hooves that land, not boots
				DoDamage(self, world, dmg, TRUE);
                if (rode)
                    sound (self, CHAN_AUTO, "horse/land1.wav", bound(0.7, impact / 700, 1), ATTN_NORM);
                else
                    sound (self, CHAN_AUTO, "land2.wav", 1, ATTN_NORM);
            }
        }
        self.fall_maxspeed = 0;
    }

    if (grounded)
    {
        self.pm_landed = FALSE;
        self.pm_landspeed = 0;
    }
    self.was_onground = grounded;
};

// Lava (the Titan's Forge): burns away a part of your health twice a second for as long as you are in it, more the deeper you are,
// and leaves you on fire. A slip costs a third of your health, falling in and staying there kills in five seconds.
void(entity targ) Bonfire_Ignite; // sv_npc.qc
.float lava_finished;
void() Lava_Burn =
{
	if (self.waterlevel < 1 || self.watertype != CONTENT_LAVA || self.lava_finished > time)
		return;
	if (self.health <= 0 || self.deadflag != DEAD_NO || (self.flags & FL_GODMODE) || self.godmode_finished > time)
		return;
	self.lava_finished = time + 0.5;
	sound(self, CHAN_BODY, "magic/fireball_explode.wav", 0.5, ATTN_NORM);
	Bonfire_Ignite(self);
	DoDamage(self, world, ceil(self.max_health * (0.05 + 0.03 * self.waterlevel)), TRUE);
};

.float swim_stamina_finished;
.float drowning_finished;
void() WaterUpdate =
{
	Lava_Burn();

	// The underwater sound loop is played by the client now (Player_UnderwaterSound, cl_player.qc).
	// It used to be stuffcmd "play"/"stopsound" from here, but FTE's stopsound command stops EVERY
	// sound (it ignores the name), so coming up for air killed the music.

	if (self.waterlevel > 1)
	{
		if (self.lantern)
		{
			sound(self, CHAN_AUTO, "lantern.wav", 0.25, ATTN_NORM);
			sprint(self, PRINT_HIGH, strcat("Lantern is unlit\n"));
			self.effects &= ~EF_BRIGHTLIGHT;
			self.lantern = FALSE;
		}

		// Waist-deep wading (waterlevel 2, feet on the ground) costs nothing
		// and cannot drown you: drain only when actually swimming, drown
		// only with your head under (waterlevel 3).
		float swimming = (self.waterlevel >= 3) || !(self.flags & FL_ONGROUND);
		// Swimming skill stretches stamina: 0 skill drains 20/s, 20/s max at 0 skill, 100 skill ~4/s, 300 skill ~1.3/s.
		float stamcalc = max(0.05, 0.01 + (self.skill_swim * 0.0025)); // floored: max 20/s drain at 0 skill (was 100/s)
		float tireless = (self.flags & FL_GODMODE); // console "god": swimming costs nothing, and no sinking
		if (tireless && self.stamina < 1)
			self.stamina = 1;
		if (swimming && self.stamina <= 0 && self.health > 0)
		{
			// Exhausted swimmers sink: no treading water, weak strokes.
			// Higher Swimming skill sinks slower and keeps more stroke.
			float sink = 70 - bound(0, self.skill_swim, 300) * 0.15; // 70..25 u/s
			if (self.velocity_z > -sink)
				self.velocity_z = -sink;
			float drag = bound(0, 1 - frametime * (2.5 - bound(0, self.skill_swim, 300) * 0.005), 1);
			self.velocity_x *= drag;
			self.velocity_y *= drag;
		}
		if (swimming && self.stamina > 0)
		{
			if (self.swim_stamina_finished < time && !tireless)
			{
				self.stamina -= 1;
				self.swim_stamina_finished = time + stamcalc;
			}
		}
		else if (self.waterlevel >= 3)
		{
			if (self.drowning_finished < time)
			{
				if (self.health > ceil(self.max_health / 5))
					DoDamage(self, world, ceil(self.max_health / 5), TRUE); // drowning
				else
					DoDamage(self, world, self.max_health, TRUE); // drowned
				self.drowning_finished = time + 3;
			}
		}
	}
};

void(float speed) Player_VelocityPush =
{
	// Extra check to ensure that players dodgedir doesn't hang
	if (self.dodge_finished < time && self.dodgedir != 0)
		self.dodgedir = 0;

    if (self.velocitypush_finished < time)
        return;
    if (!(self.flags & FL_ONGROUND))
        return;
    if (self.deadflag == DEAD_DEAD)
        return;

    makevectors([0, self.angles_y, 0]);

	if (!self.dodgedir)
		self.velocity = v_forward * speed;
	else if (self.dodgedir == 1)
		self.velocity = -v_right * speed;
	else if (self.dodgedir == 2)
		self.velocity = v_right * speed;
	else if (self.dodgedir == 3)
		self.velocity = -v_forward * speed;
	else if (self.dodgedir == 4)
		self.velocity = normalize((-v_right) + (-v_forward)) * speed;
	else if (self.dodgedir == 5)
		self.velocity = normalize((-v_right) + (v_forward)) * speed;
	else if (self.dodgedir == 6)
		self.velocity = normalize((v_right) + (-v_forward)) * speed;
	else if (self.dodgedir == 7)
		self.velocity = normalize((v_right) + (v_forward)) * speed;
	else
		self.velocity = -v_forward * speed;

	// Stays FL_ONGROUND: the physics moves the push along the ground, so dodging down a slope
	// follows it instead of launching you off it
};

// Helper: Check if all attack cooldowns are ready
float() CanAttack =
{
    return (self.melee_finished < time &&
            self.cancast_finished < time &&
			self.stagger_finished < time &&
            self.cast_finished < time &&
			self.potion_use_finished < time &&
            self.menushut_finished < time);
};

// Main SSQC attack function
void() CSEv_User_StartAttack_ =
{
	if (Mount_Dismount(self)) // off the horse first
		return;
	// E1: attacking needs a logged-in player (dead / menu / bonfire are checked below;
	// a dead player is still logged in, so the respawn branch below still runs).
	if (!self.loggedin)
		return;

	if (self.dodge_finished > time || self.menu != MENU_OFF || self.bonfire)
		return;

	// Dead / respawn check
	if (self.deadflag == DEAD_DEAD || self.health <= 0)
	{
		if (self.respawn_finished < time)
		{
			PlayerSpawn(3); // respawn
			// Reset timers to avoid stuck states
			self.melee_finished = time + 1;
			self.cancast_finished = time;
			self.cast_finished = time;
			self.lockview_finished = time;
			self.velocitypush_finished = time;
			self.stepdodge_counter = time;
			self.stepcounter_hit_finished = 0;
			self.stepcounter_attack_active = FALSE;
			self.anistate = ANISTATE_NONE;
			// E17: also reset the fishing timers, or a player who died while fishing
			// respawns still "fishing" (weapon changes / dodging / jumping blocked until
			// the 9999 s cast timer lapses). Fishing_ForceOff is not used here: it would
			// also reset melee_finished to time, undoing the anti-attack guard above.
			self.fishcast_finished = time;
			self.fishing_finished = time;
			return;
		}
		else
			return;
	}

    // Blocking with shield
    if (self.blocking && self.blockvalue > 0)
    {
        self.airmelee_bonus = FALSE;
        self.stepcounter_hit_finished = 0;
        self.stepcounter_attack_active = FALSE;
        self.anistate = ANISTATE_BASH;
        DoAttack_ShieldBash();
        return;
    }

    // Main attack logic
    if (!self.blocking && CanAttack())
    {
        float stamcalc = self.skill_endurance * 0.015;
        float requiredStamina = self.attack_stamina - stamcalc;
        if (requiredStamina < 1)
            requiredStamina = 1; // floor: a swing always costs at least 1 stamina (NEW-2, 2026-12-09)

        if (self.stamina <= 0 || self.button4) // DS-style negative stamina
            return;

        // Deduct stamina
        self.stamina = max(-30, self.stamina - requiredStamina);
        self.stamina_spend_finished = time + 0.6;
        self.attack_event_fired = FALSE;
        self.attack_event_next = time;
        self.airmelee_bonus = FALSE; // re-latched below only for a real air-melee swing
        self.sprint_attack = (self.sprinting && self.maxspeed > 220); // (a Swiftfoot walk is 216) momentum bonus latch
        // A new swing supersedes any counter-hit grace left from a previous counter.
        self.stepcounter_hit_finished = 0;
        self.stepcounter_attack_active = FALSE;

		// Air melee attack priority with ground distance check
		if (!(self.flags & FL_ONGROUND) && self.attack_type != 4 && self.pressedJump)
		{
			if (self.main_hand != "Fishing Rod")
			{
				// Latch jump-attack eligibility NOW, at swing start: this
				// branch already requires airborne + pressedJump (a real
				// jump, not a ledge fall or levitate). The bonus then
				// applies whenever a sweep connects, including the
				// landing sweep after FL_ONGROUND/inair_count reset.
				// The window covers the rest of the jump arc plus the
				// landing sweep's trip back from the client.
				self.airmelee_bonus = TRUE;
				self.airmelee_until = time + max(self.attack_speed, 1.25);
				self.anistate = ANISTATE_AIRMELEE;
				self.melee_finished = time + self.attack_speed;
				self.velocitypush_finished = time + (self.attack_speed / 4);
				self.lockview_finished = time + self.attack_speed;
				return;
			}
			else
			{
				self.anistate = ANISTATE_JUMP;
				self.melee_finished = time;
				self.velocitypush_finished = time;
				self.lockview_finished = time + self.attack_speed;

			}
		}

        // Ground attacks
        float nobow = FALSE;

        if (self.stepdodge_counter >= time)
        {
            // Step counter interrupts normal attack
            self.anistate = ANISTATE_STEPCOUNTER;
            Anim_BumpTrigger(ANISTATE_STEPCOUNTER);
            self.melee_finished = time + 1.5;
            self.lockview_finished = time + 1.5;
            self.velocitypush_finished = time + 0.75;
            self.stepdodge_counter = time; // Turn off counter
            // The client's hit event arrives at 40% of the clip. Keep accepting it for
            // a short grace even if the clip was queued / late-played and the server
            // anistate has already returned to NONE (packet loss / superseding state).
            self.stepcounter_hit_finished = time + 4.0;
        }
        else
        {
            // Select attack type
            if (self.attack_type == 0)
			{
				if (self.main_hand == "Fishing Rod")
				{
					self.anistate = ANISTATE_FISHCAST;
					self.fishcast_started = time;
				}
				else
					self.anistate = ANISTATE_PUNCH;
			}
            else if (self.attack_type == 1)
                self.anistate = ANISTATE_SLASH;
            else if (self.attack_type == 2)
                self.anistate = ANISTATE_STAB;
            else if (self.attack_type == 3)
                self.anistate = ANISTATE_SMASH;
            else if (self.attack_type == 4)
            {
                string lname = string_tolower(self.off_hand);
                if (strstrofs(lname, "bow", 0) != -1 && self.flags & FL_ONGROUND)
                    self.anistate = ANISTATE_ARCHERY;
                else
                    nobow = TRUE;
            }
            else
            {
                print("Error: Unknown attack_type in User_StartAttack\n");
                self.stamina = min(100, self.stamina + requiredStamina); // refused: refund
                return;
            }

            // Set cooldown timers. Sprint attack: ground melee comes out 25% faster
            // (interval x0.75); CSQC plays the clip 1.33x so the hit lands earlier too.
            // Bow / fishing keep their normal timing.
            if (!nobow)
            {
                float swing_speed = self.attack_speed;
                if (self.sprint_attack && self.attack_type != 4 && self.main_hand != "Fishing Rod")
                    swing_speed *= 0.75;

                // Sprint + attack: tiny hop as the swing fires (Jeremy, 2026-12-24).
                // vz 165 at gravity 800 peaks ~17u for ~0.41s, vs a real jump's
                // 270 / ~45u, and under the 18u step height, so it reads as a
                // lunging skip without gaining ledges. Ground melee only, same
                // exclusions as the sprint swing speed (bow / fishing) plus the
                // job tools that don't velocity-push; shield bash and the step
                // counter take their own branches above and never reach here.
                // FL_ONGROUND is the anti-double-jump gate: a swing pressed
                // mid-hop (or mid-jump/fall) gets no second hop, and pressedJump
                // is deliberately not set, so the hop grants no air-melee bonus.
                // Horizontal speed >220 (walk 200, 216 with a Swiftfoot Tonic, sprint 300) matches the
                // client's attack_sprint_fast latch, so holding sprint against
                // a wall doesn't hop in place. Server-only like the jump itself:
                // client prediction replays from the server's velocity, and the
                // prediction smoothing eases the correction when it lands.
                if (self.sprint_attack && self.attack_type != 4 &&
                    self.main_hand != "Fishing Rod" && self.main_hand != "Hatchet" &&
                    self.main_hand != "Mining Pick" &&
                    (self.flags & FL_ONGROUND) && !self.climbing && !self.crouch &&
                    !self.waterlevel && self.levitate_finished < time &&
                    vlen([self.velocity_x, self.velocity_y, 0]) > 220)
                {
                    self.velocity_z = max(self.velocity_z, 165);
                    self.flags &= ~FL_ONGROUND; // take off, or sh_physics glues us to the ground
                    self.flags &= ~FL_PARTIALGROUND;
                }
				if (self.main_hand == "Fishing Rod")
						Fishing_Lock(self, FISH_SWING_MAX); // until the bobber is out (sv_job_fishing.qc)
					else
						self.melee_finished = time + swing_speed;

                if (self.attack_type != 4)
				{
					if (self.main_hand != "Hatchet" && self.main_hand != "Mining Pick" && self.main_hand != "Fishing Rod") // job equippables do not push players
						self.velocitypush_finished = time + (swing_speed / 4);

					if (self.main_hand == "Fishing Rod")
						self.lockview_finished = time + FISH_SWING_MAX;
					else
						self.lockview_finished = time + swing_speed; // bows don't lock player view
				}
            }
            else
            {
                // No bow / airborne bow press refused: no anistate, no cooldown,
                // and the stamina deducted above comes back.
                self.stamina = min(100, self.stamina + requiredStamina);
            }
        }
    }
};

//
// Special animation states sent to CSQC
//

void() Anistate_Handler =
{
	// Expire the jump-attack latch (sv_combat.qc airmelee_bonus). It outlives
	// ANISTATE_AIRMELEE on purpose so the landing sweep still counts.
	if (self.airmelee_bonus && self.airmelee_until <= time)
		self.airmelee_bonus = FALSE;

	// Tied to stagger_finished
	if (self.anistate == ANISTATE_STUNNED || self.anistate == ANISTATE_IMPACT)
	{
		if (self.stagger_finished < time)
			self.anistate = ANISTATE_NONE;
	}

	if (self.anistate == ANISTATE_FISHCAST || self.anistate == ANISTATE_FISHIDLE)
	{
		if (self.anistate == ANISTATE_FISHCAST && self.fishing_finished > time)
			self.anistate = ANISTATE_FISHIDLE;
		if (self.fishing_bobber)
		{
			if (self.fishcast_finished > time)
				return;
		}
		else if (self.fishcast_finished > time)
		{
			// The swing is over but the client never sent its cast event: cast here, or nothing ever would
			if (!self.attack_event_fired && time > self.fishcast_started + FISH_SWING_LATE)
			{
				self.attack_event_fired = TRUE;
				DoJob_Fishing();
			}
			return;
		}
		Fishing_ForceOff(self); // nothing left to wait for: never stay stuck in the pose
		return;
	}

	// Archery watchdog: a shot is 1.6s (sv_items.qc). If melee_finished was
	// extended far past that while ANISTATE_ARCHERY (parry/block timers, a
	// fishing 9999 leaking across a swap), the pose and the attack gate would
	// stick; cap it so the state always returns to NONE and firing works.
	if (self.anistate == ANISTATE_ARCHERY && self.melee_finished > time + 2.5)
	{
		self.anistate = ANISTATE_NONE;
		self.melee_finished = time;
	}

	// Tied to melee_finished
	if (self.anistate == ANISTATE_SLASH || self.anistate == ANISTATE_STAB || self.anistate == ANISTATE_PUNCH || self.anistate == ANISTATE_BASH
	|| self.anistate == ANISTATE_PARRY || self.anistate == ANISTATE_SMASH || self.anistate == ANISTATE_ARCHERY || self.anistate == ANISTATE_BLOCK
	|| self.anistate == ANISTATE_AIRMELEE || self.anistate == ANISTATE_STEPCOUNTER)// || self.anistate == ANISTATE_FISHCAST)
	{
		if (self.anistate == ANISTATE_AIRMELEE)
		{
			if (self.melee_finished < time && self.flags & FL_ONGROUND)
			{
				Player_RemoveCrouch();
				self.anistate = ANISTATE_NONE;
			}
		}
		else
		{
			if (self.melee_finished < time)
			{
				Player_RemoveCrouch();
				self.anistate = ANISTATE_NONE;
			}
		}
	}

	// Tied to spellani_finished
	if (self.anistate == ANISTATE_CASTAOE || self.anistate == ANISTATE_CASTTARGET || self.anistate == ANISTATE_CASTSELF)
	{
		if (self.spellani_finished < time)
			self.anistate = ANISTATE_NONE;
	}

	// Tied to potion_use_finished
	if (self.anistate == ANISTATE_DRINK)
	{
		if (self.potion_use_finished < time)
			self.anistate = ANISTATE_NONE;
	}

	// Tied to dodge_finished
	if (self.anistate == ANISTATE_DODGE || self.anistate == ANISTATE_STEPDODGE)
	{
		if (self.dodge_finished + 0.05 < time)
		{
			self.anistate = ANISTATE_NONE;
			self.dodgedir = 0;
			if (self.flags & FL_ONGROUND)
			{
				// Come out of the roll at walking pace or less, and let friction do the rest. It used to be set to 0.
				float rollspeed = vlen([self.velocity_x, self.velocity_y, 0]);
				if (rollspeed > 180)
				{
					self.velocity_x = self.velocity_x * (180 / rollspeed);
					self.velocity_y = self.velocity_y * (180 / rollspeed);
				}
			}
			self.melee_finished = time;
		}
	}

	if (self.climbing == CLIMB_MANTLE && (self.mantle_left < 0 || self.health <= 0))
		self.climbing = FALSE; // something is in the way: let go

	if (self.flags & FL_ONGROUND || self.levitate_finished > time)
	{
		if (self.anistate == ANISTATE_JUMP)
			self.anistate = ANISTATE_NONE;
		self.climbing = FALSE;
	}
};

.float name_next; // next try to get the login name back

// Ran before physics
void() PlayerPreThink =
{
	if (self.wg_isbot)
		WG_BotThink(); // sv_wgbots.qc: presses the buttons read below

	// Console "god" (engine command, sv_cheats 1 only): DoDamage already took no health for FL_GODMODE, but hits still staggered,
	// broke casts and showed numbers. Refreshing the dodge immunity every tick makes them miss altogether.
	if (self.flags & FL_GODMODE)
		self.godmode_finished = time + 0.25;

	// use button
	if (self.button3)
	{
		if (!self.button3_pressed)
			Player_Use();
	}
	else
		self.button3_pressed = FALSE;
	
	// block button
	if (self.button4 && self.potion_use_finished < time && !self.menu && self.blockvalue > 0)
	{
		if (!self.crouch)
			Player_ShieldBlock();
	}
	else
		self.blocking = FALSE;

	// player movement + speed checks
	if (self.stagger_finished < time)
	{
		// attack / dodge / magic commitment / npc interaction menus
		if (self.melee_finished > time || self.menu == MENU_DIALOGUE || self.menu == MENU_BUYSELL || self.menu == MENU_BANKING || self.menu == MENU_GUILDBANK || self.menu == MENU_BARBER || self.menu == MENU_SMITHING || self.menu == MENU_ALCHEMY || self.menu == MENU_COOKING || self.menu == MENU_TRANSPORT || self.menu == MENU_WARGAMES
			|| self.cast_finished > time || self.spellani_finished > time || self.potion_use_finished > time
			|| self.dodge_finished > time || self.fishcast_finished > time || self.fishing_finished > time)
			self.maxspeed = 1;
		else
		{
			if (self.maxspeed != 200 && !self.crouch)
				self.maxspeed = 200; // walk (was 225; sprint 300 is now 1.5x)
			if (self.sprinting && !self.crouch && !self.blocking && self.stamina > 0 && (self.flags & FL_ONGROUND))
			{
				// Forward-only (DS-style): velocity mostly along facing.
				// Backpedal/strafe keep normal speed and don't drain.
				makevectors(self.angles);
				vector vel2d = [self.velocity_x, self.velocity_y, 0];
				vector fwd2d = [v_forward_x, v_forward_y, 0];
				if (vlen(vel2d) > 10 && dotproduct(vel2d / vlen(vel2d), fwd2d) > 0.5)
					self.maxspeed = 300; // sprint (shift), drains stamina below
			}
			if (Herb_Has(self, HERB_SWIFTFOOT) && !self.incombat && !self.crouch && !self.blocking)
				self.maxspeed *= HERB_SPEED; // set anew above every time
			if (self.maxspeed != 135 && self.blocking)
				self.maxspeed = 135;
			if ((self.crouch) && self.maxspeed != 100)
				self.maxspeed = 100;
		}
	}
	else // stagger is active
	{
		if (self.anistate != ANISTATE_IMPACT && self.anistate != ANISTATE_STUNNED)
		{
			self.anistate = ANISTATE_IMPACT;
			self.impact_frame = time + 1; // impact frame duration
		}
		if (self.anistate == ANISTATE_IMPACT && self.impact_frame < time)
			self.anistate = ANISTATE_STUNNED;

		self.maxspeed = 1; // staggered speed
	}
	Mount_Think(); // sv_mount.qc

	// removes console spam in developer mode (cached per frame in StartFrame, sv_main.qc)
	if (developer_cached == 0)
	{
		if (self.loggedin && !self.wg_isbot) // enforce name
		{
			// once a second at most: the engine may refuse it (the same name is still connected: "(1)Name"), and every try goes to every player
			if (self.loginname != self.netname)
				if (time > self.name_next || self.name_next > time + 2)
				{
					self.name_next = time + 1;
					forceinfokey(self, "name", self.loginname);
				}
		}
		//else
		//		forceinfokey(self, "name", "");
	}

	// Inventory / spell list go to CSQC only when they changed (inv_dirty / spells_dirty) or a menu
	// was just opened. They used to be resent on the reliable channel every frame while the menu was open.
	if (self.menu != self.menu_last_seen)
	{
		self.menu_last_seen = self.menu;
		self.inv_dirty = TRUE;
		self.spells_dirty = TRUE;
		// No full inventory resend on a menu change: the delta baseline (last_inventory) stays
		// valid while connected, so SendPlayerInventory can delta against it. Full sends are
		// only for login / transfer / character switch, where the client has no baseline.
	}
	if ((self.menu == MENU_INVENTORY || self.menu == MENU_BUYSELL || self.menu == MENU_GUILDBANK || self.menu == MENU_COOKING || self.menu == MENU_SMITHING || self.menu == MENU_ALCHEMY) && self.inv_dirty)
	{
		SendPlayerInventory(self); // send inventory to CSQC
		if (self.menu == MENU_BUYSELL)
			Shop_SendPrices(self); // buy / sell prices for the shop screen (sv_inventory.qc)
		self.inv_dirty = FALSE;
	}
	if (self.menu == MENU_MAGIC && self.spells_dirty)
	{
		SendMagicSpells(self); // send magic spells to CSQC
		self.spells_dirty = FALSE;
	}
	// The hotbar is on screen all the time, so it goes out whenever a binding or a bound item's count changed
	if (self.hotbar_dirty && self.loggedin && self.classname == "player")
	{
		Hotbar_Send(self); // sv_hotbar.qc
		self.hotbar_dirty = FALSE;
	}

	// Guild invitations, Social screen refresh (sv_social.qc)
	if (self.loggedin)
	{
		if (self.classname == "player")
			Social_Think(self);
	}

	CheckImpulses();
};

// The only .flags bits the client reads from the network: 1 = FL_ONGROUND, 2 = FL_CLIENT
float(entity e) Player_NetFlags =
{
	float f = 0;
	if (e.flags & FL_ONGROUND)
		f |= PMNET_ONGROUND;
	if (e.flags & FL_CLIENT)
		f |= PMNET_CLIENT;
	if (e.pm_sliding)
		f |= PMNET_SLIDING; // client prediction needs it (sh_physics.qc)
	f |= e.mount * PMNET_MOUNT;
	return f;
};

// The view pitch as sent to other clients: -90..90 degrees (+ = looking down) in 2 degree steps, fits
// WriteChar. Other clients only use it to bend the spine (cl_anim.qc Anim_Lean), and smooth it there.
float(entity p) Player_PitchQ =
{
	float a = anglemod(p.v_angle_x);
	if (a > 180)
		a -= 360;
	return rint(bound(-90, a, 90) / 2);
};

// Decides which parts of the player entity changed and need sending, then remembers the sent
// values (last_*). This is the only place last_* is written: SendEntity is called once per client
// (and again after packet loss), so it must only write data.
// Angles, velocity and flags are compared in (about) the form they're sent in, so changes that can't be
// seen on the other end (yaw under a tenth of a degree, pitch under 2 degrees, tiny velocity
// changes, FL_JUMPRELEASED etc) send nothing. Yaw is compared in tenths but sent exact (hundredths).
// PLAYER_ORG_SEND_EPSILON_SQ lives in sv_defs.qc now (shared with monsters / allies).

#define NET_MASK_TIME 1 // seconds
#define NET_MANA_WAIT 0.5

// Health as clients get it: whole, and never 0 while there is some left (0 = dead over there)
float(entity p) Player_HealthQ =
{
	if (p.health > 0)
		return max(1, floor(p.health));
	return floor(p.health);
};

// PvP state, and in the War Games the team (4 ..) and whose flag is carried (16 ..)
float(entity p) Player_PvpByte = { return (p.pvp & 3) | (p.wg_team * 4) | (p.wg_carry * 16); };

void(float flIsNew) Player_SendFlags =
{
	float hp_q = Player_HealthQ(self), mana_q = floor(self.mana);
    float flChanged = 0;
    // Yaw compared in tenths of a degree (rint(yaw*10) bucket): sub-tenth jitter sends nothing,
    // but when it does send, Player_SendEntity still writes the exact hundredths value.
    float yaw_norm = anglemod(self.v_angle_y);
    if (yaw_norm > 180)
        yaw_norm -= 360;
    float yaw_q = rint(yaw_norm * 10);
    float pitch_q = Player_PitchQ(self);
    vector vel_q = [rint(self.velocity_x), rint(self.velocity_y), rint(self.velocity_z)];
    float netflags = Player_NetFlags(self);
    float alpha_q = rint(self.alpha * 255);

    // On first spawn, send all fields
    if (flIsNew)
    {
        flChanged = ESF_ORIGIN | ESF_ANGLES | ESF_VELOCITY | ESF_FLAGS | ESF_EFFECTS |
                    ESF_HEALTH | ESF_LEVEL | ESF_PVP | ESF_EQUIPMENT | ESF_ANIMATION |
                    ESF_MISC | ESF_MODEL | ESF_NAME | ESF_SOCIAL;
        self.equip_send_mask = 0; // 0 = everything
        self.vital_send_mask = 0;
        self.net_mask_until = 0;
    }
    else
    {
        // ORIGIN. Moves under 1/8 unit (what other clients can see) aren't sent on their own: terrain traces can
        // leave a standing player shifting by tiny fractions, and every one of those used to cost a full origin
        // to every client in range. When the velocity or ground state changes too (stopping, landing) the exact
        // origin goes with it, so the owner's prediction still starts from where the server really stopped.
        vector org_d = self.origin - self.last_origin;
        if (fabs(org_d_x) > 1000 || fabs(org_d_y) > 1000 || fabs(org_d_z) > 1000)
            flChanged |= ESF_ORIGIN | ESF_MODEL; // teleported: the position goes in full (Net_WriteOrgNear)
        if (org_d * org_d > PLAYER_ORG_SEND_EPSILON_SQ)
            flChanged |= ESF_ORIGIN;
        else if (org_d != '0 0 0' && (vel_q != self.last_velocity || netflags != self.last_flags))
            flChanged |= ESF_ORIGIN;

        // ANGLES (yaw turns the model, the pitch only bends its spine, see Player_PreDraw / Anim_Lean)
        if (yaw_q != self.last_yaw_q || pitch_q != self.last_pitch_q)
            flChanged |= ESF_ANGLES;

        // VELOCITY (sent in whole units)
        if (vel_q != self.last_velocity)
            flChanged |= ESF_VELOCITY;

        // FLAGS (only FL_ONGROUND / FL_CLIENT are used by the client) / EFFECTS + ALPHA
        if (netflags != self.last_flags)
            flChanged |= ESF_FLAGS;
        if (self.effects != self.last_effects || alpha_q != self.last_alpha_q)
            flChanged |= ESF_EFFECTS;

        // HEALTH (+ mana, whole units: the target frame's bars, cl_social.qc)
        // The masks (here and for the equipment) collect every change for a second and are forgotten after that, which means "all of
        // it". So an update that waited for the next snapshot or got lost never misses a slot that changed just before another one.
        if (self.net_mask_until < time)
        {
            self.vital_send_mask = 0;
            self.equip_send_mask = 0;
        }
        float vital = 0;
        if (hp_q != self.last_health)
            vital |= PV_HEALTH;
        if (self.max_health != self.last_max_health)
            vital |= PV_MAXHEALTH;
        if (rint(self.max_mana) != self.last_max_mana)
            vital |= PV_MAXMANA | PV_MANA;
        if (mana_q != self.last_mana)
            if (self.net_mana_next < time || mana_q <= 0 || self.mana >= self.max_mana)
                vital |= PV_MANA;
        if (vital)
        {
            self.vital_send_mask |= vital;
            flChanged |= ESF_HEALTH;
        }

        // LEVEL
        if (self.level != self.last_level)
            flChanged |= ESF_LEVEL;

        // PVP
        if (Player_PvpByte(self) != self.last_pvp)
            flChanged |= ESF_PVP;

        // EQUIPMENT: only the changed slots are written (mask, see Player_SendEntity and above)
        float eq_was = self.equip_send_mask;
        self.equip_send_mask = 0;
        if (self.main_hand != self.last_main_hand) self.equip_send_mask |= EQUIP_SEND_MAINHAND;
        if (self.off_hand != self.last_off_hand) self.equip_send_mask |= EQUIP_SEND_OFFHAND;
        if (self.armorname != self.last_armorname) self.equip_send_mask |= EQUIP_SEND_ARMOR;
        if (self.helmetname != self.last_helmetname) self.equip_send_mask |= EQUIP_SEND_HELMET;
        if (self.greavesname != self.last_greavesname) self.equip_send_mask |= EQUIP_SEND_GREAVES;
        if (self.capename != self.last_capename) self.equip_send_mask |= EQUIP_SEND_CAPE;
        if (self.bootsname != self.last_bootsname) self.equip_send_mask |= EQUIP_SEND_BOOTS;
        if (self.shouldersname != self.last_shouldersname) self.equip_send_mask |= EQUIP_SEND_SHOULDERS;
        if (self.glovesname != self.last_glovesname) self.equip_send_mask |= EQUIP_SEND_GLOVES;
        if (self.equip_send_mask) flChanged |= ESF_EQUIPMENT;
        self.equip_send_mask |= eq_was;
        if (flChanged & (ESF_EQUIPMENT | ESF_HEALTH))
            self.net_mask_until = time + NET_MASK_TIME;

        // ANIMATION
        if (self.anistate != self.last_anistate ||
            self.anim_seq != self.last_anim_seq ||
            self.anim_trigger != self.last_anim_trigger ||
            self.anim_trigger_prev != self.last_anim_trigger_prev ||
            self.cast_finished != self.last_cast_finished ||
            self.attack_type != self.last_attack_type ||
            self.blocking != self.last_blocking)
            flChanged |= ESF_ANIMATION;

        // MISC small flags
        if (self.climbing != self.last_climbing ||
            self.bonfire != self.last_bonfire ||
            self.crouch != self.last_crouch ||
            self.dodgedir != self.last_dodgedir ||
            self.stepdodge_counter != self.last_stepdodge ||
			self.waterlevel != self.last_waterlevel ||
			self.levitate_finished != self.last_levitate_finished ||
			self.melee_finished != self.last_melee_finished)
            flChanged |= ESF_MISC;

        // MODEL & NAME
        if (self.modelindex != self.last_modelindex)
            flChanged |= ESF_MODEL;
        if (self.netname != self.last_netname)
            flChanged |= ESF_NAME;

        // SOCIAL tags (sv_social.qc): guild and spouse names, drawn under the name;
        // admin flag (sv_admin.qc), drawn as a gold name tag
        if (self.guildname != self.last_guildname)
            flChanged |= ESF_SOCIAL;
        if (self.spouse != self.last_spouse)
            flChanged |= ESF_SOCIAL;
        if (self.is_admin != self.last_admin)
            flChanged |= ESF_SOCIAL;
        if (self.helmet_visible != self.last_helmet_visible)
            flChanged |= ESF_SOCIAL;
        if (self.skintone != self.last_skintone || self.haircolor != self.last_haircolor || self.eyecolor != self.last_eyecolor || self.hairstyle != self.last_hairstyle)
            flChanged |= ESF_SOCIAL;
        if (self.afk != self.last_afk || self.vamp_look != self.last_vamp_look) // <AFK> on the name tag (sv_chat.qc); pale, Nightborn (sv_vampire.qc)
            flChanged |= ESF_SOCIAL;
    }

    // --- Remember what is being sent ---
    if (flChanged & ESF_ORIGIN)       self.last_origin = self.origin;
    if (flChanged & ESF_ANGLES)
    {
        self.last_yaw_q = yaw_q;
        self.last_pitch_q = pitch_q;
    }
    if (flChanged & ESF_VELOCITY)     self.last_velocity = vel_q;
    if (flChanged & ESF_FLAGS)        self.last_flags = netflags;
    if (flChanged & ESF_EFFECTS)
    {
        self.last_effects = self.effects;
        self.last_alpha_q = alpha_q;
    }
    if (flChanged & ESF_MODEL)        self.last_modelindex = self.modelindex;
    if (flChanged & ESF_NAME)         self.last_netname = self.netname;
    if (flChanged & ESF_SOCIAL)
    {
        self.last_guildname = self.guildname;
        self.last_spouse = self.spouse;
        self.last_admin = self.is_admin;
        self.last_helmet_visible = self.helmet_visible;
        self.last_skintone = self.skintone;
        self.last_haircolor = self.haircolor;
        self.last_eyecolor = self.eyecolor;
        self.last_hairstyle = self.hairstyle;
        self.last_afk = self.afk;
        self.last_vamp_look = self.vamp_look;
    }
    if (flChanged & ESF_HEALTH)
    {
        self.last_health = hp_q;
        self.last_max_health = self.max_health;
        if (!self.vital_send_mask || (self.vital_send_mask & PV_MANA)) // (a mana change that has to wait stays noticed)
        {
            if (mana_q != self.last_mana)
                self.net_mana_next = time + NET_MANA_WAIT;
            self.last_mana = mana_q;
        }
        self.last_max_mana = rint(self.max_mana);
    }
    if (flChanged & ESF_LEVEL)        self.last_level = self.level;
    if (flChanged & ESF_PVP)          self.last_pvp = Player_PvpByte(self);
    if (flChanged & ESF_EQUIPMENT)
    {
        self.last_main_hand = self.main_hand;
        self.last_off_hand = self.off_hand;
        self.last_armorname = self.armorname;
        self.last_helmetname = self.helmetname;
        self.last_greavesname = self.greavesname;
        self.last_capename = self.capename;
        self.last_bootsname = self.bootsname;
        self.last_shouldersname = self.shouldersname;
        self.last_glovesname = self.glovesname;
    }
    if (flChanged & ESF_ANIMATION)
    {
        self.last_anistate = self.anistate;
        self.last_anim_seq = self.anim_seq;
        self.last_anim_trigger = self.anim_trigger;
        self.last_anim_trigger_prev = self.anim_trigger_prev;
        self.last_cast_finished = self.cast_finished;
        self.last_attack_type = self.attack_type;
        self.last_blocking = self.blocking;
    }
    if (flChanged & ESF_MISC)
    {
        self.last_climbing = self.climbing;
        self.last_bonfire = self.bonfire;
        self.last_crouch = self.crouch;
        self.last_dodgedir = self.dodgedir;
        self.last_stepdodge = self.stepdodge_counter;
        self.last_waterlevel = self.waterlevel;
        self.last_levitate_finished = self.levitate_finished;
		self.last_melee_finished = self.melee_finished;
    }

    // OR in: assigning would wipe bits raised earlier this frame that the engine hasn't picked up yet
    self.SendFlags |= flChanged;
};

void() PlayerPostThink_Game;

// Send the active food state directly to the owning CSQC client. Unlike an
// absolute server timestamp, the client can count this duration down locally.
void(entity p) FoodBuff_Send =
{
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_FOODBUFF);
	WriteByte(MSG_MULTICAST, p.food_buff_type);
	WriteFloat(MSG_MULTICAST, max(0, p.food_buff_finished - time));
	multicast(p.origin, MULTICAST_ONE_R);
};

// Ran after physics
void() PlayerPostThink =
{
	// developer mode skips game post-think for the unspawned editor body,
	// but a playtest character is a real player: it needs regen, water,
	// fall damage, anistate and SendFlags like anyone else
	if (developer_cached > 0 && !self.playtest) // cached per frame in StartFrame (sv_main.qc)
		return;

	// Character select idle timeout (2026-12-15): an authenticated session sitting on
	// the select screen holds the account's one login, so drop it after
	// ACCOUNT_IDLE_TIMEOUT without a select action (auth_time refreshes on each one).
	if (self.account_authed && !self.loggedin && self.auth_time > 0)
	{
		if (time - self.auth_time > ACCOUNT_IDLE_TIMEOUT)
		{
			sprint(self, PRINT_HIGH, "^1Disconnected for idling on the character select screen\n");
			dropclient(self);
			return;
		}
	}

	PlayerPostThink_Game();
	Sit_Think(); // /sit (sv_items.qc)
	// STAT_STAMINA mirror: whole numbers only (the client bar/thresholds are integer), so a
	// fractional attack cost doesn't resend the stat every regen tick (sv_main.qc / sv_defs.qc)
	self.stamina_stat = rint(self.stamina);
	self.health_stat = Player_HealthQ(self);
	self.mana_stat = floor(self.mana); // rounded down: what the spell checks can really spend

	// Last, so the update sent for this tick includes what PostThink itself changed (animation state, landing,
	// dodge pushes, stealth alpha, regen). It used to run first, so those went out one input packet later.
	Player_SendFlags(FALSE);
};

void() PlayerPostThink_Game =
{
	if (!self.loggedin)
	{
		self.food_buff_client_synced = FALSE;
		return;
	}

	if (!self.food_buff_client_synced)
	{
		FoodBuff_Send(self);
		self.food_buff_client_synced = TRUE;
	}

	// Clear expired food state so the client can reliably hide its icon without
	// depending on client and server clocks having identical offsets. A paused buff
	// (dead player) has food_buff_finished = 0 and keeps its remaining time in
	// food_buff_paused until PlayerSpawn resumes it.
	if (self.food_buff_type > 0 && !self.food_buff_paused && self.food_buff_finished <= time)
	{
		self.food_buff_type = 0;
		self.food_damage_bonus = 0;
		self.food_buff_finished = 0;
		FoodBuff_Send(self);
	}

	// The cooking window only makes sense while resting at the bonfire: close it when the player stands up
	if (self.menu == MENU_COOKING && !self.bonfire)
		self.menu = MENU_OFF;

	// Deferred saves (item pickups, quest progress): written at most SAVE_DEFER_TIME seconds later
	if (self.save_pending_time && time >= self.save_pending_time)
		Player_FlushPendingSaves(self);

	// A repeatable quest's cooldown ran out: show its "!" again
	if (self.quest_marker_refresh && time >= self.quest_marker_refresh)
	{
		NPC_SendMarkers(self);
		Quest_ScheduleMarkerRefresh(self);

		// Still talking to an NPC: refresh its quest list so the greyed out quest becomes clickable
		if (self.menu != MENU_OFF && NPC_PlayerNear(self))
			NPC_SendDialogue(self.npc_last_talk, self);
	}

	float calc;

	CoordZone_Check(); // coordinate regions (sv_triggers.qc), throttled inside
	WaterUpdate();
	FallDamage_Update();
	Anistate_Handler();

	if (self.deadflag == DEAD_DEAD)
	{
		if (WG_Active())
			WG_PlayerFrame(self); // up again by itself
		self.anistate = ANISTATE_NONE; // CSQC handles death animation
		return;
	}

	if (self.frags != self.level) // HACK: used to display level on the scoreboard
		self.frags = self.level;
 	
	// Players only collide with (and trace-hit) other players while PvP is on, or while
	// an active spar is running. Every player is dimension_solid 2; dimension_hit gains
	// bit 2 to make other players solid to this one. Without this a spar's Spar_CanFight
	// bypass is never reached: melee / shield bash / Thorn tracelines pass straight through
	// the opponent. The spar bit is only added once the two aren't overlapping (same
	// tracebox guard as CSEv_User_TogglePVP_), so it can never trap anyone inside another
	// player; recomputed every frame, so it drops by itself when the spar ends.
	float want_collide = (self.pvp == 1);
	if (!want_collide && self.spar_with != world)
	{
		if (Spar_CanFight(self, self.spar_with))
		{
			if (self.dimension_hit & 2)
				want_collide = TRUE; // already colliding
			else
			{
				self.dimension_hit = player_dimension_hit + 1;
				tracebox(self.origin, self.mins, self.maxs, self.origin, MOVE_NORMAL, self);
				if (!trace_startsolid)
					want_collide = TRUE;
			}
		}
	}

	if (want_collide)
 		self.dimension_hit = player_dimension_hit + 1;
 	else
 		self.dimension_hit = player_dimension_hit;

	//
	// velocity push on player: melee/dodges
	//
	Player_VelocityPush(Vamp_PushSpeed(self)); // 200, step dodge 150; the Nightborn go farther at night (sv_vampire.qc)
	//
	
	// Health potion: ticks every 0.25 s instead of 0.1 s, healing 2.5x per tick — same total healing
	// over the same time, but the health stat (sent on change) goes out 4x a second instead of 10x.
	if (self.healthpot_heal_remaining > 0 && time > self.healthpot_finished) // health potion - apply ongoing healing
	{
		if (self.health >= self.max_health)
		{
			self.healthpot_heal_remaining = 0;
			self.healthpot_buff_finished = time; // buff icon off: nothing left to heal
		}

		float tick_heal = self.healthpot_heal_rate * 2.5;
		self.health = min(self.max_health, self.health + tick_heal);
		self.healthpot_heal_remaining -= tick_heal;
		self.healthpot_finished = time + 0.25; // how fast to tick
		if (self.healthpot_heal_remaining <= 0)
			self.healthpot_buff_finished = time; // pool spent, buff icon off
	}

	Herb_Think(); // the herbal potion at work (sv_job_herbs.qc)
	if (self.berserk_tier > 0 && self.berserk_finished <= time) // Berserk wears off
	{
		self.berserk_tier = 0;
		self.berserk_finished = 0;
		EventLog(self, "Berserk wears off");
	}

	// Mana potion: same 0.25 s tick as the health potion above.
	if (self.manapot_heal_remaining > 0 && time > self.manapot_finished) // mana potion - apply ongoing increase
	{
		if (self.mana >= self.max_mana)
		{
			self.manapot_heal_remaining = 0;
			self.manapot_buff_finished = time; // buff icon off: nothing left to restore
		}

		tick_heal = self.manapot_heal_rate * 2.5;
		self.mana = min(self.max_mana, self.mana + tick_heal);
		self.manapot_heal_remaining -= tick_heal;
		self.manapot_finished = time + 0.25; // how fast to tick
		if (self.manapot_heal_remaining <= 0)
			self.manapot_buff_finished = time; // pool spent, buff icon off
	}

	// Combat music gate: a safe zone (Elderfen Lake, towns) clears the
	// PvP incombat flag on entry, which used to wipe combat music
	// mid-PvE-fight until the monster's next hit re-flagged it (Jeremy
	// 2026-12-24). Music therefore also counts a living monster still
	// hunting this player as "in combat"; zone touches meanwhile only
	// update old_music, so the correct zone track resumes when the
	// fight really ends (monster dead / leashed / gave up). Scan is
	// throttled - it only runs while combat music is up or flagged.
	if (self.music == MUSIC_COMBAT || self.incombat)
	{
		if (time >= self.music_hunted_next)
		{
			entity hm;
			self.music_hunted_next = time + 0.5;
			self.music_hunted = FALSE;
			for (hm = world; (hm = find(hm, classname, "monster")); )
			{
				if (hm.enemy == self && hm.health > 0 && hm.deadflag == DEAD_NO && hm.ai_mode != AI_RUNBACK && hm.ai_mode != AI_RETURN)
				{
					// still a fight? Not when it can't get here, or is far behind and nobody has landed a blow for a while
					if (!Monster_StillFighting(hm, self))
						continue;
					self.music_hunted = TRUE;
					break;
				}
			}
		}
	}
	else
		self.music_hunted = FALSE;

	float fighting = (self.incombat || self.music_hunted);

	// health regeneration, slower in combat (COMBAT_HEALTH_REGEN, enums.qc; none at all before 2026-12-27)
	if (self.healthregen_finished < time && !self.vamp_noregen) // not for the Nightborn under the open sky by day (sv_vampire.qc)
	{
		calc = max(12 - (self.skill_healthregen * 0.04375), 1.5); // balance 2026-12-22: smooth curve, no 10x cliff at cap (5/min base, 40/min at 240)
		calc /= 1 + Jewel_Bonus(self, JEWEL_HEALTH) / 100;
		if (self.berserk_finished > time) // Berserk: mend faster (enums.qc)
			calc /= 1 + Berserk_HealthRegenPct(self.berserk_tier) / 100;
		if (fighting)
			calc /= COMBAT_HEALTH_REGEN;
		// 1 point, or 1% of the maximum once that is more: it took a level 30 four times as long as a level 1 (2026-12-27)
		if (self.health < self.max_health)
			self.health = min(self.max_health, self.health + max(1, floor(self.max_health * REGEN_PART)));
		else
			self.health = self.max_health;
		self.healthregen_finished = time + calc;
	}

	// not in combat
	if (!fighting)
	{
		if (self.music == MUSIC_COMBAT) // not in combat, return to previous music
			self.music = self.old_music;
	}
	else // players in combat
	{
		if (self.music != MUSIC_DUNGEON && self.music != MUSIC_COMBAT)
		{
			self.old_music = self.music;
			self.music = MUSIC_COMBAT;
		}
	}

	// mana regeneration
	if (self.manaregen_finished < time)
	{
		calc = max(12 - (self.skill_manaregen * 0.04375), 1.5); // balance 2026-12-22: 5/min base, 18.5/min at 200, 40/min at 240, no cliff
		// Companion's Blessing: +5% mana regeneration when your spouse is within MARRIAGE_BONUS_DIST (sv_social.qc)
		if (Marriage_SpouseNear(self))
			calc /= 1.05; // a shorter wait between ticks is 5% faster regeneration
		calc /= 1 + Jewel_Bonus(self, JEWEL_MANA) / 100;
		calc = max(calc, 1.0); // never zero or negative (Mana Regen hard cap 240 would make it 0)
		if (self.berserk_finished > time) // Berserk after the clamp, or capped casters pay nothing (recheck)
			calc /= 1 - Berserk_ManaRegenPct(self.berserk_tier) / 100;
		if (fighting)
			calc /= COMBAT_MANA_REGEN;
		if (self.mana < self.max_mana)
			self.mana = min(self.max_mana, self.mana + max(1, rint(self.max_mana * REGEN_PART)));
		else
			self.mana = self.max_mana;
		self.manaregen_finished = time + calc;
	}

	// "On Fire" debuff (Fireball): ticks damage while the burn is active, in or out
	// of combat. Fireball_OnFireTick (sv_magic.qc) is a no-op once the burn ends.
	Fireball_OnFireTick(self);
	Poison_Think(self); // spider poison (sv_combat.qc)
	Aura_Frame(self); // party auras (sv_auras.qc)
	Vamp_Frame(self); // Blood Fever, the Nightborn (sv_vampire.qc)

	// stamina regeneration (2026-12-22 DS pass): faster base rate, 0.6s
	// delay after spending, exhausted state, food buff doubles regen
	if (self.stamina <= 0)
		self.stamina_exhausted = TRUE;
	if (self.stamina >= 30)
		self.stamina_exhausted = FALSE;
	// sprint drain
	if (self.sprinting && !self.mount && self.maxspeed > 220 && vlen(self.velocity) > 50 && self.sprint_drain_finished < time)
	{
		self.stamina = max(0, self.stamina - 1); // ~8/s
		self.stamina_spend_finished = time + 0.6;
		self.sprint_drain_finished = time + 0.125;
	}
	if (self.staminaregen_finished < time && self.stamina_spend_finished < time)
	{
		if (!self.blocking)
			calc = 0.08 - (self.skill_endurance * 0.0001); // 12.5/s base
		else
			calc = 0.16 - (self.skill_endurance * 0.0001); // 6.25/s blocking
		calc = max(calc, 0.03);
		if (self.stamina_exhausted)
			calc *= 2; // half regen until recovered to 30
		if (self.food_buff_finished > time)
			calc *= 0.5; // Green Blossom analogue: cooked food doubles regen
		else if (Herb_Has(self, HERB_RUNNER)) // doesn't add to food
			calc /= HERB_RUNNER_REGEN;

		if (self.climbing || self.waterlevel > 1)
			calc = -1;

		if (calc != -1)
		{
			if (vlen(self.velocity) < 1)
			{
				calc *= 0.6667;
				calc = max(calc, 0.02);
			}
			// jewelry adds to the amount, not the interval: the interval is only a few server frames long, so
			// a 5% shorter one would round away to nothing
			if (self.stamina < 99)
				self.stamina = min(100, self.stamina + 1 + Jewel_Bonus(self, JEWEL_STAMINA) / 100);
			else
				self.stamina = 100;
		}
		self.staminaregen_finished = time + max(calc, 0.02);
	}

	if (WG_Active())
		WG_PlayerFrame(self); // sv_wargames.qc

	// PVP
	if (self.pvp == 2 && !Monster_InDungeon()) // nobody is flagged by the clock in a dungeon (2026-12-28)
	{
		if (self.pvpenable_count >= 450) // 7.5 minutes (15 until 2026-12-26)
		{
			// No autoflagged guard here on purpose: a player stuck at pvp 2 with
			// autoflagged already set (e.g. a zone touch reset them after flagging)
			// re-flags here instead of staying stuck forever. Fires once per stuck
			// episode - once pvp is 1 this block no longer runs.
			self.pvp = 1;
			self.pvp_autoflagged = TRUE;
			string eventlog_print = "^1You've been auto flagged for PVP!\n";
			EventLog(self, eventlog_print);
		}
		else // count
		{
			if (self.pvpenable_finished < time && !self.bonfire)
			{
				self.pvpenable_count += 1;
				self.pvpenable_finished = time + 1;
			}
		}
	}
	if (self.incombat_finished < time && self.incombat)
	{
		self.incombat = FALSE;
		self.incombat_finished = time;
		eventlog_print = (strcat("^2You've left combat\n"));
		EventLog(self, eventlog_print);
	}

	// Alpha transparency handler for crouch/sneaking
	if (self.crouch && !self.bonfire)
	{
		if (self.skill_stealth >= 25) // 25 is when stealth mechanics actually kick in
		{
			if (!self.lantern)
			{
				self.alpha = 1 - (self.skill_stealth * 0.004);
				self.colormod_x = self.colormod_y = self.colormod_z = self.alpha;
				if (self.alpha < 0.1)
					self.alpha = 0.1;
				self.effects |= EF_ADDITIVE;
			}
			else
			{
				self.alpha = 1;
				self.colormod_x = self.colormod_y = self.colormod_z = self.alpha;
				self.effects &= ~EF_ADDITIVE;
			}
		}
	}
	else
	{
		self.alpha = 1;
		self.colormod_x = self.colormod_y = self.colormod_z = self.alpha;
		self.effects &= ~EF_ADDITIVE;
	}

	if (self.cleave_pending && self.airmelee_until <= time)
		Cleave_Flush(self); // air cleave compile: one line for the whole swing
	if (self.flags & FL_ONGROUND)
	{
		// Not while a latched air swing is still owed its landing sweep: resetting
		// here replayed the weapon sound (and wall FX) on touchdown.
		if (self.airmelee_until <= time)
		{
			if (self.inair_swing_sfx)
				self.inair_swing_sfx = FALSE;
			if (self.inair_wall_sfx)
				self.inair_wall_sfx = FALSE;
		}
		if (self.pressedJump)
			self.pressedJump = FALSE;
	}
	
	// levitate handler
	if (self.levitate_finished > time)
	{
		if (self.movetype != MOVETYPE_FLY)
			self.movetype = MOVETYPE_FLY;
	}
	else
	{
		// Only revert if we were actually levitating
		if (self.movetype == MOVETYPE_FLY)
		{
			self.movetype = MOVETYPE_WALK;
			sound(self, CHAN_AUTO, "magic/levitateend.wav", 1, ATTN_NORM);
		}
	}

	Player_CastMagic();
};

// Wipe a player's attacker tracking (both arrays). Called on death, disconnect
// and logout-to-select: attackers[] otherwise never expires, so a respawned
// player could combat-log-die to a hit from before their death, and the next
// character / client to reuse this entity would inherit someone else's fight.
void(entity p) CombatLog_ClearAttackers =
{
	float i;
	for (i = 0; i < 8; i++)
	{
		p.attackers[i] = world;
		p.attacker_damage[i] = 0;
		p.attacker_time[i] = 0;
		p.attacker_name[i] = "";
		p.overflow_attackers[i] = world;
		p.overflow_damage[i] = 0;
		p.overflow_time[i] = 0;
		p.overflow_name[i] = "";
	}
};

void() PlayerDeath =
{
	self.respawn_finished = time + 5;
	CombatLog_ClearAttackers(self); // the fight that killed them is over

	float g = ceil(self.gold * 0.25);
	self.death_gold_lost = 0;
	if (WG_Active())
		WG_Died(self); // sv_wargames.qc: nothing is lost there
	else if (self.gold > 1)
	{
		self.gold -= g; // drop some gold
		self.death_gold_lost = g; // shown on the client death screen (STAT_DEATH_GOLD)
	}

	string eventlog_print = "^1You're dead!\n";
	EventLog(self, eventlog_print);

	self.menu = MENU_OFF; // flip all menus off
	self.incombat = FALSE;
	self.deadflag = DEAD_DEAD;

	// Dying cancels a charged spell, like jumping or dodging does: without this the cast would
	// still fire (and charge mana) when its timer expired, from a corpse
	self.cast_finished_spell = "";
	self.cast_finished = 0;
	self.radius_candamage = FALSE;
	self.movetype = MOVETYPE_TOSS;
	self.view_ofs = [0, 0, 4];
	self.healthpot_heal_remaining = 0;
	self.healthpot_heal_rate = 0;
	self.healthpot_finished = time;
	self.healthpot_buff_finished = time;
	self.manapot_heal_remaining = 0;
	self.manapot_heal_rate = 0;
	self.manapot_finished = time;
	self.manapot_buff_finished = time;
	self.lantern = FALSE;

	// E17: dying also cancels fishing (DoDamage already does, but a death that doesn't go
	// through DoDamage — fall / lava / drowning — would otherwise leave the player fishing
	// on respawn). Same call ClientDisconnect makes for a reused client slot.
	Fishing_ForceOff(self);
	Aura_Clear(self); // auras and the Aegis end with their wearer
	Herb_Clear(self);
	self.berserk_tier = 0; // Berserk ends with the drinker (unlike food, which pauses)
	self.berserk_finished = 0;
	Vamp_Died(self); // dying with a full fever is the other way to turn (sv_vampire.qc)

	// Dying pauses the food buff instead of burning its remaining time: the countdown
	// resumes on respawn (PlayerSpawn) and the character save keeps it across logins.
	if (!self.food_buff_paused)
	{
		if (self.food_buff_finished > time)
			self.food_buff_paused = self.food_buff_finished - time;
		self.food_buff_finished = 0;
	}

	// No centerprint: the client draws the RE2-style death screen itself
	// (Draw_DeathScreen, cl_hud.qc) from STAT_HEALTH + STAT_DEATH_GOLD.
};

void(float type) PlayerSpawn =
{
	entity spawn_spot = get_spawn_point();

	self.weapon_switch_finished = 0; // a fresh spawn / character starts with no switch cooldown
	self.stepcounter_hit_finished = 0; // no late counter hit may carry across a spawn / respawn
	self.stepcounter_attack_active = FALSE;

	if (!type) // login screen
	{
		self.classname = "notloggedin";
		self.solid = SOLID_NOT;
		setmodel(self, string_null);
		self.modelindex = 0;
		if (cvar("developer") == 0)
			self.movetype = MOVETYPE_NONE;
		else
			self.movetype = MOVETYPE_WALK;
		self.health = 100;
		self.max_health = 100;
		self.takedamage = DAMAGE_NO;
		setorigin(self, spawn_spot.origin + '0 0 1');
		self.angles = spawn_spot.angles;
		self.fixangle = TRUE;
		setsize(self, [-16, -16, 0], [16, 16, 56]);
		self.view_ofs = [0, 0, 48];
		self.velocity = '0 0 0';

		self.menu = MENU_LOGIN;
		self.loggedin = FALSE;
		self.radius_candamage = FALSE;

		stuffcmd (self, sprintf("music sound/music/login.ogg\n")); // login screen music
	}
	else if (type == 1) // new or resumed character entry
	{
		self.flags |= FL_CLIENT;
		self.classname = "player";
		self.takedamage = DAMAGE_AIM;
		self.movetype = MOVETYPE_WALK;
		setsize(self, [-16, -16, 0], [16, 16, 56]);
		self.view_ofs = [0, 0, 48];
		self.menu = MENU_OFF;
		self.loggedin = TRUE;
		self.radius_candamage = TRUE;
		self.solid = SOLID_SLIDEBOX;

		self.dimension_hit = player_dimension_hit;
		self.dimension_solid = player_dimension_solid;

		self.flags |= FL_FINDABLE_NONSOLID;
		self.crouch = FALSE;
		self.alpha = 1;
		self.canbackstab = TRUE; // can be backstabbed
		self.th_die = PlayerDeath;

		if (self.gender == "Male")
		{
			setmodel(self, "models/player_m.glb");
			modelindex_player_m = self.modelindex;
		}
		else
		{
			setmodel(self, "models/player_f.glb");
			modelindex_player_f = self.modelindex;
		}
		bprint(PRINT_HIGH, self.netname);
		bprint(PRINT_HIGH, " enters the zone\n");

		stuffcmd (self, sprintf("stopmusic\n")); // stop music playback, CSQC handles the rest

		string mdl = world.model;
		float len = strlen(mdl);
		float is_hmp = Map_IsWorld();

		if (is_hmp)
			self.music = 2; // overwrite possible dungeon music, this will be overwritten by a trigger on load if in a town etc
	}
	else if (type == 2) // map transition spawn
	{	
		self.flags |= FL_CLIENT;
		self.classname = "player";
		self.takedamage = DAMAGE_AIM;
		self.movetype = MOVETYPE_WALK;
		setsize(self, [-16, -16, 0], [16, 16, 56]);
		self.view_ofs = [0, 0, 48];
		self.menu = MENU_OFF;
		self.radius_candamage = TRUE;
		self.solid = SOLID_SLIDEBOX;

		self.dimension_hit = player_dimension_hit;
		self.dimension_solid = player_dimension_solid;

		self.flags |= FL_FINDABLE_NONSOLID;
		self.crouch = FALSE;
		self.alpha = 1;
		self.canbackstab = TRUE; // can be backstabbed
		self.th_die = PlayerDeath;

		if (self.gender == "Male")
		{
			setmodel(self, "models/player_m.glb");
			modelindex_player_m = self.modelindex;
		}
		else
		{
			setmodel(self, "models/player_f.glb");
			modelindex_player_f = self.modelindex;
		}
		bprint(PRINT_HIGH, self.netname);
		bprint(PRINT_HIGH, " enters the zone\n");

		setorigin(self, spawn_spot.origin + '0 0 1');
		self.angles = spawn_spot.angles;
		self.fixangle = TRUE;
		self.velocity = '0 0 0';
	}
	else // respawning from death
	{
		float bonfire_respawn;
		centerprint (self, ""); // clear centerprint
		self.melee_finished = time + 1; // prevent attack on respawn

		self.classname = "player";
		self.health = self.max_health;
		self.takedamage = DAMAGE_AIM;
		self.movetype = MOVETYPE_WALK;
		setsize(self, [-16, -16, 0], [16, 16, 56]); // standing hull (death may have caught a crouch/sit hull)
		self.view_ofs = [0, 0, 48];
		self.deadflag = DEAD_NO;
		self.radius_candamage = TRUE;
		self.solid = SOLID_SLIDEBOX;

		self.dimension_hit = player_dimension_hit;
		self.dimension_solid = player_dimension_solid;
		
		self.flags |= FL_FINDABLE_NONSOLID;
		self.stamina = 100;
		self.poison_finished = 0;
		Vamp_Respawned(self);
		self.pvp_autoflagged = FALSE;
		self.pvp = 0;
		self.mana = self.max_mana;
		self.incombat_finished = time;
		self.crouch = FALSE;
		self.alpha = 1;
		self.canbackstab = TRUE; // can be backstabbed

		bonfire_respawn = 0;
		if (self.playtest)
		{
			// editor playtest: respawn where playtest started, not at the
			// map spawn point (sv_playtest.qc); the save below is refused
			// for playtest entities, so no chr file is written
			setorigin(self, self.playtest_org);
			self.angles = [0, self.angles_y, 0];
			if (self.wg_isbot)
				WG_PlaceAtStart(self, FALSE);
		}
		else if (WG_Active())
			WG_PlaceAtStart(self, FALSE);
		else
		{
			// Wake at the last bonfire rested at (sv_stuck.qc), not the
			// map spawn point: spawnloc is whatever the last changelevel
			// trigger set (e.g. the Elderfen Mines entrance), which is
			// where deaths used to dump everyone. 1 = placed at the
			// bonfire, 2 = transfer to its map started (Stk_Arrive
			// finishes there), 0 = never rested / spot blocked.
			bonfire_respawn = Stk_RespawnAtBonfire(self, TRUE);
			if (!bonfire_respawn)
			{
				if (spawn_spot)
				{
					setorigin(self, spawn_spot.origin + '0 0 1');
					self.angles = spawn_spot.angles;
				}
			}
		}
		self.fixangle = TRUE;
		self.velocity = '0 0 0';

		// Resume the food buff that PlayerDeath paused, with the time that was left
		if (self.food_buff_paused > 0 && self.food_buff_type > 0)
		{
			self.food_buff_finished = time + self.food_buff_paused;
			self.food_buff_client_synced = FALSE; // resend the resumed duration
		}
		self.food_buff_paused = 0;

		// Cross-map bonfire: SetTransferParms saves (type 1, preserving
		// the overworld anchor) as the transfer leaves; saving type 0
		// here would first write the corpse origin over that anchor.
		if (bonfire_respawn != 2)
			CSEv_Player_SaveChar(self, 0); // full save on respawn
	}
};

// ======================================
// Send only changed entity data
// Called once per client that needs an update (and again after packet loss),
// so it only writes: the change bookkeeping is in Player_SendFlags.
// Must match the ENT_PLAYER reader in cl_main.qc CSQC_Ent_Update.
// ======================================
float(entity ePVEnt, float flChanged) Player_SendEntity =
{
	// Too far away from this client: hide it (the engine removes it on their side and
	// sends it again in full when it comes back in range)
	if (!Net_InRange(ePVEnt))
		return FALSE;

	// Full precision position / velocity only for the player's own client (prediction) and demos (world).
	// Everyone else gets the compact form (enums.qc ESF_FULLPREC).
	float fullprec = (!ePVEnt || ePVEnt == self);

	// Only the bits this function really writes data for. When the entity is new to a client (first sight,
	// back in range, after a reconnect) FTE asks for EVERY send flag (0xffffff), and that includes 32768 =
	// ESF_FULLPREC. Unmasked, other players' clients were told "full precision" while getting the compact
	// origin / velocity: they read 6 bytes too many, so angles, velocity, flags, effects and the modelindex
	// were garbage (broken skeleton) and the name lost its first 6 letters ("RenegadeC" -> "deC").
	flChanged &= ESF_ORIGIN | ESF_ANGLES | ESF_VELOCITY | ESF_FLAGS | ESF_EFFECTS | ESF_MODEL | ESF_NAME |
		ESF_HEALTH | ESF_LEVEL | ESF_PVP | ESF_EQUIPMENT | ESF_ANIMATION | ESF_MISC | ESF_SOCIAL;

	// The owner's own client already knows its view angles (it sent them), so ESF_ANGLES
	// is never sent back to it. Demos (ePVEnt == world) and other clients/spectators keep it.
	if (ePVEnt == self)
		flChanged &= ~ESF_ANGLES;

	// First sight, or the changes the masks know about are too old: every slot
	float allslots = (flChanged & ESF_MODEL) || (self.net_mask_until < time);

    // Unique identifier for player entity
    WriteByte(MSG_ENTITY, ENT_PLAYER);
	if (fullprec)
		WriteShort(MSG_ENTITY, flChanged | ESF_FULLPREC); // 32768+: read back as negative, cl_main.qc adds 65536
	else
		WriteShort(MSG_ENTITY, flChanged);

    // --- ORIGIN ---
    if (flChanged & ESF_ORIGIN)
    {
		if (fullprec)
		{
			WriteCoord(MSG_ENTITY, self.origin_x);
			WriteCoord(MSG_ENTITY, self.origin_y);
			WriteCoord(MSG_ENTITY, self.origin_z);
		}
		else if (flChanged & ESF_MODEL) // first sight, teleport
		{
			Net_WriteOrgQ(self.origin_x);
			Net_WriteOrgQ(self.origin_y);
			Net_WriteOrgQ(self.origin_z);
		}
		else
		{
			Net_WriteOrgNear(self.origin_x);
			Net_WriteOrgNear(self.origin_y);
			Net_WriteOrgNear(self.origin_z);
		}
    }

    // --- ANGLES --- yaw in hundredths of a degree, then the view pitch in 2 degree steps (other clients draw
    // players with no pitch / roll, the pitch only bends the spine)
    if (flChanged & ESF_ANGLES)
    {
        WriteShort(MSG_ENTITY, Net_AngleQ(self.v_angle_y));
        WriteChar(MSG_ENTITY, Player_PitchQ(self));
    }

    // --- VELOCITY --- whole units for the owner (prediction), 8 unit steps for everyone else
    // (they only use it to extrapolate a few ms and to pick the run / jump animation)
    if (flChanged & ESF_VELOCITY)
    {
		if (fullprec)
		{
			WriteShort(MSG_ENTITY, rint(self.velocity_x));
			WriteShort(MSG_ENTITY, rint(self.velocity_y));
			WriteShort(MSG_ENTITY, rint(self.velocity_z));
		}
		else
		{
			Net_WriteVelQ(self.velocity_x);
			Net_WriteVelQ(self.velocity_y);
			Net_WriteVelQ(self.velocity_z);
		}
    }

    // --- FLAGS & EFFECTS ---
    if (flChanged & ESF_FLAGS)   WriteByte(MSG_ENTITY, Player_NetFlags(self)); // 1 = FL_ONGROUND, 2 = FL_CLIENT
    if (flChanged & ESF_EFFECTS)
    {
        WriteFloat(MSG_ENTITY, self.effects);
        WriteByte(MSG_ENTITY, rint(self.alpha * 255)); // stealth transparency, 0 = opaque
    }

    // --- MODEL & NAME ---
    if (flChanged & ESF_MODEL) WriteShort(MSG_ENTITY, self.modelindex);
    if (flChanged & ESF_NAME)  WriteString(MSG_ENTITY, self.netname);

    // --- HEALTH + MANA --- (mana rides this flag: no send-flag bit was free)
    if (flChanged & ESF_HEALTH)
    {
        float vital = self.vital_send_mask;
        if (!vital || allslots)
            vital = PV_ALL;
        WriteByte(MSG_ENTITY, vital);
        if (vital & PV_HEALTH) WriteShort(MSG_ENTITY, Player_HealthQ(self));
        if (vital & PV_MAXHEALTH) WriteShort(MSG_ENTITY, self.max_health);
        if (vital & PV_MANA) WriteShort(MSG_ENTITY, floor(self.mana));
        if (vital & PV_MAXMANA) WriteShort(MSG_ENTITY, rint(self.max_mana));
    }

    // --- LEVEL & PVP ---
    if (flChanged & ESF_LEVEL) WriteByte(MSG_ENTITY, self.level);
    if (flChanged & ESF_PVP)   WriteByte(MSG_ENTITY, Player_PvpByte(self));

    // --- EQUIPMENT --- only the slots in the mask (Player_SendFlags). Mask 0 means a full send:
    // a client seeing the entity for the first time, a reconnect, or a re-send after packet loss.
    if (flChanged & ESF_EQUIPMENT)
    {
        float eqmask = self.equip_send_mask;
        if (eqmask == 0 || allslots)
            eqmask = EQUIP_SEND_ALL;
        WriteShort(MSG_ENTITY, eqmask);
        if (eqmask & EQUIP_SEND_MAINHAND) WriteString(MSG_ENTITY, self.main_hand);
        if (eqmask & EQUIP_SEND_OFFHAND) WriteString(MSG_ENTITY, self.off_hand);
        if (eqmask & EQUIP_SEND_ARMOR) WriteString(MSG_ENTITY, self.armorname);
        if (eqmask & EQUIP_SEND_HELMET) WriteString(MSG_ENTITY, self.helmetname);
        if (eqmask & EQUIP_SEND_GREAVES) WriteString(MSG_ENTITY, self.greavesname);
        if (eqmask & EQUIP_SEND_CAPE) WriteString(MSG_ENTITY, self.capename);
        if (eqmask & EQUIP_SEND_BOOTS) WriteString(MSG_ENTITY, self.bootsname);
        if (eqmask & EQUIP_SEND_SHOULDERS) WriteString(MSG_ENTITY, self.shouldersname);
        if (eqmask & EQUIP_SEND_GLOVES) WriteString(MSG_ENTITY, self.glovesname);
    }

    // --- ANIMATION & ACTION STATES ---
    if (flChanged & ESF_ANIMATION)
    {
        WriteByte(MSG_ENTITY, self.anistate);
        WriteByte(MSG_ENTITY, self.anim_seq);
        WriteByte(MSG_ENTITY, self.anim_trigger); // last transient clip, for late play after packet loss
        WriteByte(MSG_ENTITY, self.anim_trigger_prev); // clip before it, for coalesced double bumps
        float pa = (self.attack_type & 7) | (self.blocking ? PA_BLOCK : 0);
        if (self.cast_finished > time - 1) // timers: a second longer than they run, clocks differ a little
            pa |= PA_CAST;
        WriteByte(MSG_ENTITY, pa);
        if (pa & PA_CAST)
            WriteFloat(MSG_ENTITY, self.cast_finished);
    }

    // --- MISC small flags ---
    if (flChanged & ESF_MISC)
    {
        float pm = (self.climbing & 3) | (self.bonfire ? PM_BONFIRE : 0) | (self.crouch ? PM_CROUCH : 0) | ((self.waterlevel & 3) * 16);
        float pm2 = self.dodgedir & 15;
        if (self.levitate_finished > time - 1)
            pm |= PM_LEVITATE;
        if (self.melee_finished > time - 1)
            pm |= PM_MELEE;
        if (fullprec) // the counter window after a step: nobody else needs it
            if (self.stepdodge_counter > time - 1)
                pm2 |= PM2_STEP;
        WriteByte(MSG_ENTITY, pm);
        WriteByte(MSG_ENTITY, pm2);
        if (pm & PM_LEVITATE) WriteFloat(MSG_ENTITY, self.levitate_finished);
        if (pm & PM_MELEE) WriteFloat(MSG_ENTITY, self.melee_finished);
        if (pm2 & PM2_STEP) WriteFloat(MSG_ENTITY, self.stepdodge_counter);
    }

    // --- SOCIAL tags --- (sv_social.qc) guild and spouse names, "" = none;
    // admin flag (sv_admin.qc) "1" = admin (gold name tag), "" = not
    if (flChanged & ESF_SOCIAL)
    {
        WriteString(MSG_ENTITY, self.guildname);
        WriteString(MSG_ENTITY, self.spouse);
        if (self.is_admin)
            WriteString(MSG_ENTITY, "1");
        else
            WriteString(MSG_ENTITY, "");
        WriteByte(MSG_ENTITY, self.helmet_visible);
        WriteByte(MSG_ENTITY, self.skintone); // appearance palette indexes (enums.qc), the shader recolours with them
        WriteByte(MSG_ENTITY, self.haircolor);
        WriteByte(MSG_ENTITY, self.eyecolor);
        WriteByte(MSG_ENTITY, self.hairstyle);
        WriteByte(MSG_ENTITY, self.afk | self.vamp_look); // bit 0 afk, the others VL_* (sh_vampire.qc)
    }

    return TRUE;
};

void() PutClientInServer =
{
    if (cvar("developer") > 0)
        return;

    // a playtest flag carried over a map change into a non-developer
    // server would refuse every save of the real character who logs in
    // on this slot; playtest cannot legitimately continue here
    self.playtest = FALSE;
    self.playtest_org = '0 0 0';
    self.playtest_movetype = MOVETYPE_WALK;

    // Fresh client (login or map-transfer arrival): it has no inventory delta baseline,
    // so the first SendPlayerInventory must be the full list.
    self.inv_full_resend = TRUE;

    // Character select (2026-12-15): a reused client slot must never inherit the
    // previous occupant's authenticated account session. Cleared here and in
    // ClientDisconnect; a map transfer re-authenticates from sparms in
    // CSEv_ResumeCharacterMapTransfer_sss.
    self.account_name = "";
    self.account_authed = FALSE;
    self.auth_time = 0;
    self.account_action_next = 0;
    self.loginname = "";
    self.skintone = self.haircolor = self.last_skintone = self.last_haircolor = self.barber_next = 0;
    self.hairstyle = self.last_hairstyle = 0;
    self.eyecolor = self.last_eyecolor = self.afk = self.last_afk = 0;
    self.afk_msg = "";

    player_chain_add(self);

    // IMPORTANT: Register sender first
    if (cvar("developer") == 0)
        self.SendEntity = Player_SendEntity;

    // Now force a full delta AFTER SendEntity exists
    Player_SendFlags(TRUE);

    // this is important, do not remove
    self.loggedin = parm1;
    self.spawnloc = parm2;
	//

	if (cvar("developer") == 0)
		self.SendEntity = Player_SendEntity;

	// map transition
	if (self.loggedin)
	{
		msg_entity = self;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_LASTLOGIN);
		multicast(self.origin, MULTICAST_ONE_R);

		self.sparm_read_pending = TRUE;
		SetCheckStringParms();

		if (parm26)
			stuffcmd (self, sprintf("toggle_camera\n")); // carry 3rd person camera state
		return;
	}
	else // wipe string parms on first entrance
	{
		msg_entity = self;
		WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
		WriteByte(MSG_MULTICAST, CSQC_WIPESPARM);
		multicast(self.origin, MULTICAST_ONE_R);
	}

	self.guid = infokey(self, INFOKEY_P_GUID);
	if (!self.guid)
	{
		sprint(self, PRINT_HIGH, "Please set cl_sendguid to 1\n");
		dropclient(self);
		return;
	}
	else
		PlayerSpawn(0);

	SendMOTD(self); // refresh on entry (holiday may have rolled over)

	// Send time of day to players CSQC
	msg_entity = self;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_TIMEOFDAY);
	WriteByte(MSG_MULTICAST, timeofday);
	multicast(self.origin, MULTICAST_ONE_R);

	self.worldlight = TRUE;
};


// Combat-log death (Jeremy, 2026-12-15): logging out / disconnecting while in a
// fight kills the character, so disconnect/reconnect is not a free escape.
// Two scopes:
//  - Dungeon (any non-overworld map; world.model is not the .hmp terrain, same
//    check trigger_zone / PlayerSpawn use): "in a fight" = the incombat flag is
//    live (monster aggro refreshes it for 15 s, PvP damage for 30 s) OR a living
//    monster currently has this player as its enemy. Monster or PvP, unchanged.
//  - Overworld PvP (Jeremy, same day: PvP combat-logging is cheap too): the
//    player took damage from another player within COMBATLOG_PVP_WINDOW and is
//    still PvP-flagged at logout (self.pvp != 0). pvp 1 = flag on, pvp 2 =
//    PvP-capable zone with the flag disabled, pvp 0 = safe zone/town (exempt).
//    Counting pvp 2 is deliberate: every player-damage path requires both
//    players at pvp 1 (sparring aside, and spar hits stamp no window - see
//    RegisterAttacker), so a recent player hit at pvp 2 means they were flagged
//    when hit and toggled the flag off mid-fight; that must not launder the
//    logout. "Recently" is the attacker's own last-hit stamp (attacker_time[]),
//    NOT the shared incombat timer, so monster hits refreshing incombat cannot
//    keep a stale PvP hit alive, and a stale attacker cannot kill. Monster-only
//    overworld fights never stamp a player attacker, so they stay safe.
// Exempt both scopes: map transfer (ClientDisconnect DOES run on the old
// node once the destination accepts the player - the cluster_transferring
// flag set by SetTransferParms is what keeps it from reaching here, see
// ClientDisconnect), login/select screen (not a
// logged-in player), already dead, sparring (logout is already a forfeit),
// sitting at a bonfire, godmode, admin kick/ban (combatlog_exempt, sv_admin.qc),
// and overworld safe zones (pvp 0). A connection drop / crash in a fight takes
// the same path and also dies - the server cannot tell it from a quit.
//
// Attacker credit, mirroring DoDeath: the top-damage player attacker (overworld:
// top among those whose last hit is inside the window) gets reaper marks and
// steals a quarter of the gold, but only if still living and online at the
// logout, and still the same character who landed the hits (attacker_name[] -
// a reused client slot inherits nothing). If the attacker already logged off
// or died, the death still applies - logging off first must not grant the
// victim a free escape either - but nobody is credited; only the death tax is
// lost. The window is 30 s, so waiting it out is always an option.
//
// The death is applied to the saved state, exactly once, before the disconnect
// save: normal death penalties (PvP steal + reaper marks, then the 25% gold
// tax, mirroring DoDeath -> PlayerDeath order), food buff paused, lantern out,
// and the character saved respawned at full health/mana. The penalty state
// is saved, but the saved ORIGIN is not the dungeon respawn point: dungeon
// saves preserve the last overworld position (sv_saveload.qc spawn fix,
// 2026-12-15), so a dungeon combat-log death wakes on Elderfen at the last
// overworld spot, not at the dungeon entrance. Overworld PvP death saves
// the respawn origin as before. Returns TRUE if the character died.
// COMBATLOG_PVP_WINDOW is defined with PvP_Set above (one value for the
// PvP off-lock and this combat-log window, so they cannot drift).
float combatlog_gold_lost;
float combatlog_pvp; // TRUE when the death was the overworld PvP rule (message wording)
float() CombatLog_ApplyDeath =
{
	entity m;
	entity attacker;
	entity spawn_spot;
	float i;
	float dmg;
	float hit_time;
	string hit_name;
	float best_dmg;
	float steal;
	float tax;
	float in_dungeon;
	float pvp_recent;

	combatlog_gold_lost = 0;
	combatlog_pvp = FALSE;

	if (self.classname != "player" || !self.loggedin)
		return FALSE;
	if (self.health <= 0 || self.deadflag != DEAD_NO)
		return FALSE;
	if (self.combatlog_exempt || self.bonfire || self.spar_with != world)
		return FALSE;
	if ((self.flags & FL_GODMODE) || self.godmode_finished > time)
		return FALSE;

	in_dungeon = (!Map_IsWorld());

	if (in_dungeon)
	{
		if (!(self.incombat && self.incombat_finished > time))
		{
			// Flag lapsed but a monster is still actively hunting them: still a fight.
			for (m = world; (m = find(m, classname, "monster")); )
			{
				if (m.enemy == self && m.health > 0 && m.deadflag == DEAD_NO)
					break;
			}
			if (!m)
				return FALSE;
		}
	}
	else
	{
		// Overworld: PvP only. Safe zone/town (pvp 0) is exempt even with a
		// live window - reaching town is reaching safety. The trigger scan
		// deliberately does not require the attacker to still be online/alive
		// (see credit note above); the stamp, damage and name are the record
		// of the hit. Sparring hits stamp 0 and never count.
		if (!self.pvp)
			return FALSE;
		pvp_recent = FALSE;
		for (i = 0; i < 16; i++)
		{
			if (i < 8)
			{
				m = self.attackers[i];
				dmg = self.attacker_damage[i];
				hit_time = self.attacker_time[i];
				hit_name = self.attacker_name[i];
			}
			else
			{
				m = self.overflow_attackers[i - 8];
				dmg = self.overflow_damage[i - 8];
				hit_time = self.overflow_time[i - 8];
				hit_name = self.overflow_name[i - 8];
			}
			if (!m || m == self || dmg <= 0 || hit_name == "" || hit_name == self.loginname)
				continue;
			if (hit_time > 0 && hit_time + COMBATLOG_PVP_WINDOW > time)
			{
				pvp_recent = TRUE;
				break;
			}
		}
		if (!pvp_recent)
			return FALSE;
		combatlog_pvp = TRUE;
	}

	// PvP credit, mirroring DoDeath: top living online player who damaged them
	// gets reaper marks and steals a quarter of their gold. Overworld, only
	// attackers inside the window compete, so a stale attacker's accumulated
	// damage cannot steal credit from the player actually being logged from.
	attacker = world;
	best_dmg = 0;
	for (i = 0; i < 16; i++)
	{
		if (i < 8)
		{
			m = self.attackers[i];
			dmg = self.attacker_damage[i];
			hit_time = self.attacker_time[i];
			hit_name = self.attacker_name[i];
		}
		else
		{
			m = self.overflow_attackers[i - 8];
			dmg = self.overflow_damage[i - 8];
			hit_time = self.overflow_time[i - 8];
			hit_name = self.overflow_name[i - 8];
		}
		if (!m || m == self || m.classname != "player" || !m.loggedin)
			continue;
		if (m.health <= 0 || m.deadflag != DEAD_NO)
			continue;
		if (hit_name != m.loginname)
			continue; // client slot reused by another character since the hits
		if (combatlog_pvp && !(hit_time > 0 && hit_time + COMBATLOG_PVP_WINDOW > time))
			continue;
		if (dmg > best_dmg)
		{
			best_dmg = dmg;
			attacker = m;
		}
	}
	if (attacker)
	{
		attacker.reaper_marks += self.level;
		if (self.gold > 1)
		{
			steal = ceil(self.gold / 4);
			if (steal > self.gold)
				steal = self.gold;
			self.gold -= steal;
			attacker.gold += steal;
			combatlog_gold_lost += steal;
			EventLog(attacker, strcat("^3", ftos(steal), "^7 gold stolen!\n"));
		}
	}

	// Death tax, mirroring PlayerDeath: 25% of remaining gold.
	tax = ceil(self.gold * 0.25);
	if (self.gold > 1)
	{
		self.gold -= tax;
		combatlog_gold_lost += tax;
	}

	// Respawned state, as PlayerSpawn(3) leaves it.
	if (!self.food_buff_paused)
	{
		if (self.food_buff_finished > time)
			self.food_buff_paused = self.food_buff_finished - time;
		self.food_buff_finished = 0;
	}
	Aura_Clear(self);
	Vamp_Died(self);
	self.health = self.max_health;
	self.mana = self.max_mana;
	self.stamina = 100;
	self.pvp = 0;
	self.pvp_autoflagged = FALSE;
	self.incombat = FALSE;
	self.incombat_finished = time;
	self.lantern = FALSE;
	self.deadflag = DEAD_NO;
	self.velocity = '0 0 0';
	// Same bonfire rule as a normal death, minus the transfer (they are
	// disconnecting): same-map bonfire is the saved origin, cross-map
	// sets the persisted arrival marker so the next login on that map
	// wakes at the bonfire. Only no-bonfire/blocked falls back to spawn.
	if (Stk_RespawnAtBonfire(self, FALSE) != 1)
	{
		spawn_spot = get_spawn_point();
		if (spawn_spot)
		{
			setorigin(self, spawn_spot.origin + '0 0 1');
			self.angles = spawn_spot.angles;
		}
	}

	CombatLog_ClearAttackers(self); // spent: the respawned character starts clean

	bprint(PRINT_HIGH, self.netname);
	if (combatlog_pvp)
		bprint(PRINT_HIGH, " died combat-logging from PvP\n");
	else
		bprint(PRINT_HIGH, " died combat-logging in the dungeon\n");
	return TRUE;
};

void() ClientDisconnect =
{
	entity m; // E30: monster being swept for this player's attacker entries
	float ai; // E30: attacker slot index
	float combatlog_died;
	float transferring;
	string dest;

	// A cluster map transfer reaches here too: the destination accepting
	// the player makes this node drop the client, exactly like a logout
	// (sv_social.qc Party_PlayerLeft). It must not combat-log-die for
	// leaving through a portal mid-fight - transfers are exempt - and it
	// must not save again: SetTransferParms already saved before the
	// player left, and this entity is now a stale snapshot that could
	// overwrite whatever the destination node has since loaded or saved.
	// Detection mirrors Party_PlayerLeft (flag, with the clustertransfer()
	// query as belt to its braces) and must be read here, before
	// Social_PlayerLeft -> Party_PlayerLeft clears the flag. An aborted
	// transfer leaves the flag set until its deadline (Party_Think clears
	// it), so a genuine disconnect inside that window is mistaken for a
	// transfer - the same bounded hole Party_PlayerLeft already accepts;
	// the SetTransferParms save stands, so at most seconds of progress
	// and the combat-log penalty are lost. Logout-to-select never comes
	// through here and clears the flag itself, so it stays punished.
	transferring = self.cluster_transferring;
	Dracula_Leaves(); // the kill of the Count, if it has not been counted yet (sv_dracula.qc)
	if (!transferring)
	{
		dest = clustertransfer(self);
		if (dest != __NULL__)
			if (dest != "")
				transferring = TRUE;
	}

	if (self.playtest)
	{
		// Editor playtest body: throwaway character, no combat-log death
		// and no save on disconnect (sv_playtest.qc); cleanup below still
		// runs so the slot is clean for its next occupant.
		self.playtest = FALSE;
		self.playtest_org = '0 0 0';
		self.playtest_movetype = MOVETYPE_WALK;
	}
	else if (!transferring)
	{
		// Combat-log death first, so the save below writes the dead/respawned
		// penalty state, not a free escape. Dungeon saves preserve the last
		// overworld origin (sv_saveload.qc), so reconnect wakes on Elderfen.
		combatlog_died = CombatLog_ApplyDeath();
		CSEv_Player_SaveChar(self, combatlog_died ? 0 : 1); // save character on disconnect, do not update X/Y position unless combat-log respawn
	}
	CombatLog_ClearAttackers(self); // next client in this slot inherits no fight

	// A cast left running (fishcast_finished = time + 9999) would carry over to whoever gets this client slot
	// next: frozen movement and, since 2026-12-08, locked weapons. Also makes the bobber remove itself.
	Fishing_ForceOff(self);

	// E30: the disconnecting player otherwise stays in monsters' attacker tracking
	// (attackers[] / attacker_damage[]) until the monster dies and MonsterReward wipes it.
	// A later player reusing this client slot could then inherit the credit, and a monster
	// killed after the disconnect would reward a gone player. Clear this player's entries
	// now; MonsterReward and DoDeath already skip empty slots, and RegisterAttacker treats
	// an empty slot as free.
	for (m = world; (m = find(m, classname, "monster")); )
	{
		for (ai = 0; ai < 8; ai++)
		{
			if (m.attackers[ai] == self)
			{
				m.attackers[ai] = world;
				m.attacker_damage[ai] = 0;
				m.attacker_time[ai] = 0;
				m.attacker_name[ai] = "";
			}
			if (m.overflow_attackers[ai] == self)
			{
				m.overflow_attackers[ai] = world;
				m.overflow_damage[ai] = 0;
				m.overflow_time[ai] = 0;
				m.overflow_name[ai] = "";
			}
		}
		if (m.enemy == self) // still chasing this player's frozen entity: give up (run back / walk home)
			Monster_DropTarget(m);
	}

	// The full save above already wrote inventory and quests. Don't let deferred saves
	// or stale menu state carry over to whoever gets this client slot next.
	self.player_quest_count = 0; // next slot occupant inherits no quests
	self.inv_save_pending = FALSE;
	self.quest_save_pending = FALSE;
	self.save_pending_time = 0;
	self.menu_last_seen = 0;
	self.inv_full_resend = TRUE; // next character/client in this slot has no inventory delta baseline
	// Food buff and cooking cooldown must not carry over to whoever gets this client slot next
	self.food_buff_type = 0;
	self.food_damage_bonus = 0;
	self.food_buff_finished = 0;
	self.food_buff_paused = 0;
	self.food_buff_client_synced = FALSE;
	self.cooking_cooldown_finished = 0;
	self.berserk_tier = 0;
	self.berserk_finished = 0;
	Herb_Clear(self);
	Aura_Clear(self);
	Vamp_Reset(self);
	Hotbar_Clear(self); // also clears hotbar_save_pending, the full save above wrote the bar
	Social_PlayerLeft(self, TRUE); // disconnect: may be a map transfer, party removal deferred to the arrival check (sv_social.qc)

	// A cast/combat state left running would carry over to whoever gets this slot next
	// (and, since character select, to the next character entered after a logout).
	self.cast_finished = 0;
	self.cast_finished_spell = "";
	self.melee_finished = 0;
	self.dodge_finished = 0;
	self.stagger_finished = 0;
	self.stepcounter_hit_finished = 0;
	self.stepcounter_attack_active = FALSE;
	self.anistate = ANISTATE_NONE;
	self.healthpot_heal_remaining = 0;
	self.healthpot_buff_finished = 0;
	self.manapot_heal_remaining = 0;
	self.manapot_buff_finished = 0;
	self.levitate_finished = 0;
	self.godmode_finished = 0;
	self.incombat = FALSE;
	self.combatlog_exempt = FALSE;
	self.effects = 0;
	self.alpha = 1;
	self.colormod_x = self.colormod_y = self.colormod_z = 1;

	player_chain_remove(self); // clean up removed player
	setmodel (self, string_null);
	self.modelindex = 0;
	self.solid = SOLID_NOT;
	self.classname = "notloggedin";
	self.loggedin = FALSE;
	// Character select (2026-12-15): the account session ends with the connection; the
	// next occupant of this slot starts unauthenticated (also cleared in PutClientInServer).
	self.account_name = "";
	self.account_authed = FALSE;
	self.auth_time = 0;
	self.account_action_next = 0;
	self.loginname = "";
	self.skintone = self.haircolor = self.last_skintone = self.last_haircolor = self.barber_next = 0;
	self.hairstyle = self.last_hairstyle = 0;
	self.eyecolor = self.last_eyecolor = self.afk = self.last_afk = 0;
	self.afk_msg = "";
	WipeParms();
	self.SendEntity = 0; // wipe this so CSQC can clean up player ents

	Dungeon_ResetIfEmpty(self); // last player out of a dungeon: alive monsters warp home

	bprint(PRINT_HIGH, self.netname);
	bprint(PRINT_HIGH, " has left the zone\n");
};

//
// Saving / Loading / Map Transfer / Character creation
//

// Map transfer resume (2026-12-15 character select): sparms now carry account +
// character + account token. The token is verified against the account record and the
// character must be on that account; selection is bypassed entirely and the character
// loads directly, exactly like the old token resume. Any failure lands on the login
// panel (auth failed) or the select screen (auth fine, character load failed) instead
// of spawning.
void(string account, string charname, string token) CSEv_ResumeCharacterMapTransfer_sss =
{
	float loaded;

	if (cvar("developer") > 0)
		return;

	// Only valid while transferring between maps
	if (self.classname == "player" && self.loggedin)
		return;

	if (account == "" || charname == "" || token == "" ||
		strlen(account) > CHARNAME_MAX || strlen(charname) > CHARNAME_MAX ||
		!CharName_IsSafe(account) || !CharName_IsSafe(charname))
	{
		self.loggedin = FALSE;
		PlayerSpawn(0);
		Account_AuthResult(self, 1, "Saved login is no longer valid, please log in with your password");
		return;
	}

	if (Admin_IsBanned(account) || Admin_IsBanned(charname))
	{
		self.loggedin = FALSE;
		PlayerSpawn(0);
		Account_AuthResult(self, 1, "You are banned from this server");
		return;
	}

	loaded = Account_Load(account);
	if (loaded != 1 || acc_password_hash == "" || acc_token_hash == "" ||
		digest_hex("SHA2-256", token) != acc_token_hash ||
		Account_SlotOf(charname) < 0)
	{
		// Bad token, unknown account, or a character that isn't on the account (old
		// sparms from before the update land here too): fail safe to the login panel.
		Login_FailedAttempt(self);
		self.account_name = "";
		self.account_authed = FALSE;
		self.loggedin = FALSE;
		PlayerSpawn(0);
		Account_AuthResult(self, 1, "Saved login is no longer valid, please log in with your password");
		return;
	}

	if (Account_AlreadyOnline(self, acc_name))
	{
		self.loggedin = FALSE;
		PlayerSpawn(0);
		Account_AuthResult(self, 1, "Account already logged in");
		return;
	}

	self.account_name = acc_name;
	self.account_authed = TRUE;
	self.auth_time = time;
	self.loginname = charname;
	self.netname = charname;

	resume_is_transfer = TRUE; // no "has come online" for friends (sv_social.qc)
	Character_LoadAndSpawn(charname);
	resume_is_transfer = FALSE;

	if (!resume_ok)
	{
		// Authenticated but the character wouldn't load (corrupt save, GUID lock):
		// the select screen is the useful place to land, not the login panel.
		self.loggedin = FALSE;
		PlayerSpawn(0);
		self.menu = MENU_CHARSELECT;
		Account_SendCharList(self, -1);
		return;
	}
	self.zonename = ""; // clear after load
	PlayerSpawn(2);
	SetCheckParms(); // grab and restore parms AFTER character is resumed
	Save_ValidatePlayer(); // no parm may leave the player in a state the loader would have rejected

	if (parm25)
		self.effects |= EF_BRIGHTLIGHT;

	// Preselect this character next login. acc_* still holds the account (the load core
	// only clobbers the parser globals).
	acc_lastchar = charname;
	if (!Account_Save())
		print(strcat("^1Account: couldn't save LASTCHAR for ", acc_name, "\n"));
	self.auth_time = time;
};

// Retired pre-character-select handlers: defined, visible failure, nothing loaded.
// No CSQC_AUTHRESULT here — an old client has no dispatch case for event 50 and the
// unread payload would desync it.
void(string LOGIN_NAME, string LOGIN_PASSWORD) CSEv_ResumeCharacterMapTransfer_ss =
{
	self.loggedin = FALSE;
	PlayerSpawn(0);
	sprint(self, PRINT_HIGH, "^1Please update your client\n");
	centerprint(self, "^1Please update your client\n");
};

void(string LOGIN_NAME, string LOGIN_GENDER, string LOGIN_PASSWORD) CSEv_CreateNewCharacter_sss =
{
	sprint(self, PRINT_HIGH, "^1Please update your client\n");
	centerprint(self, "^1Please update your client\n");
};

// Log out to the character select screen (2026-12-15): save and leave the world exactly
// like a disconnect, but keep the account session authenticated and show the list with
// the character just left preselected. Presence fires offline here and online again on
// the next EnterWorld, so friends/guild never see a stale character.

// Logout safeguard (2026-12-15): the Log Out button refuses while in a fight.
// In combat = live incombat flag, a living monster hunting the player, recent
// PvP damage (30s attacker stamps), or an active spar. Bonfires are always
// safe (Jeremy's rule): sitting at one allows logout even if the flag lingers.
// Full disconnect in combat still combat-log dies (CombatLog_ApplyDeath);
// this only stops the button being an escape.
float() Logout_InCombat =
{
	entity m;
	float i;
	float hit_time;

	if (self.bonfire)
		return FALSE;
	if (self.spar_with != world)
		return TRUE;
	if (self.incombat && self.incombat_finished > time)
		return TRUE;
	for (m = world; (m = find(m, classname, "monster")); )
	{
		if (m.enemy == self && m.health > 0 && m.deadflag == DEAD_NO)
			return TRUE;
	}
	for (i = 0; i < 16; i++)
	{
		if (i < 8)
			hit_time = self.attacker_time[i];
		else
			hit_time = self.overflow_time[i - 8];
		if (hit_time > 0 && hit_time + COMBATLOG_PVP_WINDOW > time)
			return TRUE;
	}
	return FALSE;
};

void() CSEv_LogoutToSelect =
{
	entity m; // monster being swept for this player's attacker entries (as ClientDisconnect)
	float ai;
	string oldname;
	float slot;
	float combatlog_died;

	if (cvar("developer") > 0)
		return;
	if (!self.loggedin || self.classname != "player")
		return;
	if (!self.account_authed || self.account_name == "")
		return;
	if (time < self.logout_next) // spam guard: one attempt per 2s
		return;
	self.logout_next = time + 2;
	if (Logout_InCombat())
	{
		sprint(self, PRINT_HIGH, "^1You can't log out while in combat!\n");
		return;
	}

	Dracula_Leaves(); // the kill of the Count, if it has not been counted yet (sv_dracula.qc)
	oldname = self.loginname;

	// Combat-log death applies to logout-to-select too (see CombatLog_ApplyDeath);
	// the player is told on the select screen below.
	combatlog_died = CombatLog_ApplyDeath();
	CSEv_Player_SaveChar(self, combatlog_died ? 0 : 1); // same save a disconnect makes (stamps last played)
	CombatLog_ClearAttackers(self); // next character entered inherits no fight
	Fishing_ForceOff(self);

	for (m = world; (m = find(m, classname, "monster")); )
	{
		for (ai = 0; ai < 8; ai++)
		{
			if (m.attackers[ai] == self)
			{
				m.attackers[ai] = world;
				m.attacker_damage[ai] = 0;
				m.attacker_time[ai] = 0;
				m.attacker_name[ai] = "";
			}
			if (m.overflow_attackers[ai] == self)
			{
				m.overflow_attackers[ai] = world;
				m.overflow_damage[ai] = 0;
				m.overflow_time[ai] = 0;
				m.overflow_name[ai] = "";
			}
		}
		if (m.enemy == self) // still chasing this player's frozen entity: give up (run back / walk home)
			Monster_DropTarget(m);
	}

	self.player_quest_count = 0; // next slot occupant inherits no quests
	self.inv_save_pending = FALSE;
	self.quest_save_pending = FALSE;
	self.save_pending_time = 0;
	self.menu_last_seen = 0;
	self.inv_full_resend = TRUE; // next character/client in this slot has no inventory delta baseline
	self.food_buff_type = 0;
	self.food_damage_bonus = 0;
	self.food_buff_finished = 0;
	self.food_buff_paused = 0;
	self.food_buff_client_synced = FALSE;
	self.cooking_cooldown_finished = 0;
	self.berserk_tier = 0;
	self.berserk_finished = 0;
	Herb_Clear(self);
	Aura_Clear(self);
	Vamp_Reset(self);
	Hotbar_Clear(self);
	self.cluster_transferring = FALSE; // logout-to-select leaves for good, even mid-transfer
	Social_PlayerLeft(self, FALSE); // logout-to-select: leaves for good, party removal immediate

	bprint(PRINT_HIGH, self.netname);
	bprint(PRINT_HIGH, " has left the zone\n");

	// Pre-login entity state, account session kept. PlayerSpawn(0) resets model,
	// movement, menu and login music; the menu is then pointed at character select.
	self.loginname = "";
	self.netname = "";
	self.displayname = "";
	self.gender = "";
	self.password_hash = "";
	self.token_hash = "";
	self.zonename = "";
	self.guildname = "";
	self.inv_count = 0;
	self.spell_count = 0;
	self.player_quest_count = 0;
	self.deadflag = DEAD_NO;
	// No combat state may leak into the next character entered on this entity: a cast
	// left running would fire from the select screen's next EnterWorld.
	self.cast_finished = 0;
	self.cast_finished_spell = "";
	self.melee_finished = 0;
	self.dodge_finished = 0;
	self.stagger_finished = 0;
	self.stepcounter_hit_finished = 0;
	self.stepcounter_attack_active = FALSE;
	self.anistate = ANISTATE_NONE;
	self.healthpot_heal_remaining = 0;
	self.healthpot_buff_finished = 0;
	self.manapot_heal_remaining = 0;
	self.manapot_buff_finished = 0;
	self.levitate_finished = 0;
	self.godmode_finished = 0;
	self.incombat = FALSE;
	self.effects = 0;
	self.alpha = 1;
	self.colormod_x = self.colormod_y = self.colormod_z = 1;
	WipeParms();
	PlayerSpawn(0);
	Dungeon_ResetIfEmpty(self); // logout-to-select also empties the dungeon
	self.menu = MENU_CHARSELECT;
	self.auth_time = time;
	Player_SendFlags(TRUE); // other clients see the model/name go now, not next delta

	slot = -1;
	if (Account_Load(self.account_name) == 1)
		slot = Account_SlotOf(oldname);
	Account_SendCharList(self, slot);
	if (combatlog_died && combatlog_pvp)
		Account_AuthResult(self, 1, strcat("You died combat-logging from PvP and lost ", ftos(combatlog_gold_lost), " gold"));
	else if (combatlog_died)
		Account_AuthResult(self, 1, strcat("You died combat-logging in the dungeon and lost ", ftos(combatlog_gold_lost), " gold. You wake on Elderfen."));
};

//
//
//
