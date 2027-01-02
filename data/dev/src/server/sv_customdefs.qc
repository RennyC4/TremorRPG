// put custom server-only globals and fields here

const float FL_JUMPRELEASED = 4096;

void() sub_remove =
{
	remove(self);
};

void() sub_noop = {};

void(float event) BeginEvent =
{
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, event);
};

void(vector vec) MulticastVector =
{
	WriteCoord(MSG_MULTICAST, vec_x);
	WriteCoord(MSG_MULTICAST, vec_y);
	WriteCoord(MSG_MULTICAST, vec_z);
};

void(float val) MulticastByte =
{
	WriteByte(MSG_MULTICAST, val);
};

void(float val) MulticastShort =
{
	WriteShort(MSG_MULTICAST, val);
};

void(float val) MulticastFloat =
{
	WriteFloat(MSG_MULTICAST, val);
};

void(entity e) MulticastEnt =
{
	WriteEntity(MSG_MULTICAST, e);
};

void(string s) MulticastString =
{
	WriteString(MSG_MULTICAST, s);
};

void() light =
{
	remove(self);
};

entity player_chain_head;
.entity player_chain_next;
.entity player_chain_prev;

// Put an entity as the first of the linked list
void(entity adding) player_chain_add =
{
	if (adding.player_chain_prev || adding.player_chain_next || (adding == player_chain_head && !adding.player_chain_next)) 
	{
		print("Trying to adding an entity into player chain while it already is in chain!\n");
		return;
	}
	if (player_chain_head)
		player_chain_head.player_chain_prev = adding;

	adding.player_chain_next = player_chain_head;
	player_chain_head = adding;
};

// Remove entity from linked list
void(entity removing) player_chain_remove =
{
	if (removing == player_chain_head)
	{
		player_chain_head = removing.player_chain_next;
	}
	
	if (removing.player_chain_next)
		removing.player_chain_next.player_chain_prev = removing.player_chain_prev;
	if (removing.player_chain_prev)
		removing.player_chain_prev.player_chain_next = removing.player_chain_next;
	removing.player_chain_next = world;
	removing.player_chain_prev = world;
};

.float attack_seq; // bumped on every monster attack so clients restart the attack clip
.float last_attack_seq;

void(entity player) NPC_SendMarkers; // sv_npc.qc: "!" / "?" over quest NPCs
float(entity npc, entity p) NPC_Shown; // sv_npc.qc: is this one there for this player ("show" / "hide")
float(entity player) NPC_PlayerNear; // sv_npc.qc
void(entity npc, entity player) NPC_SendDialogue; // sv_npc.qc

//
// Network optimizations (2026-12-03)
//

// Distance culling for networked entities. The overworld is terrain (.hmp): FTE itself only culls entities
// there at the terrain's "culldistance" (world.hmp sets _culldistance 16384, FTE's default is 4096).
// That engine cull now only matters for entities the engine draws itself (set_prop buildings).
// tremor_sv_netcull_dist: players, monsters, allies, arrows. 0 = off. Keep it >= 2000 (client lock-on range,
//   LOCK_ON_DIST in cl_lockon.qc).
// tremor_sv_netcull_scenery_dist: static things (NPCs, trees, ores, torches, bonfires, decor, dropped items).
//   0 = off (the terrain culldistance still applies). Keep it below the terrain culldistance so this cull happens first.
// Both are sent to clients as stats, which fade entities out over the last 400 units before the edge
// (cl_customdefs.qc Net_FadeFactor), so nothing pops in or out.
// Send-once (tremor_sv_sendonce_scenery, default 1): truly static CSQC scenery whose client predraw
// fades out at the scenery edge (trees/ore, wall torches, fountains - sv_misc.qc) skips the distance
// check in SendEntity entirely. The engine then sends it once when it first enters a client's PVS
// (and again on PVS re-entry / packet loss / state change) instead of retrying a FALSE return every
// snapshot for every far-away tree in the 16384 terrain PVS. The client keeps the entity and fades
// it, so what is drawn is unchanged; editor remove/respawn still works because PVSF_NOREMOVE is NOT
// set (remove sends CSQC_Remove as before). Set the cvar to 0 to restore per-snapshot distance gating.
#define STAT_NETCULL_DIST 109 // must match cl_customdefs.qc
#define STAT_NETCULL_SCENERY 110
float net_cull_dist;
float net_scenery_dist;
float net_cull_dist2; // squared, precomputed: these checks run per entity per client per snapshot
float net_scenery_dist2;
float net_prop_dist; // rock props: 2x scenery (Net_CustomizePropInRange below)
float net_prop_dist2;
float net_sendonce_scenery; // tremor_sv_sendonce_scenery: static CSQC scenery is sent once (sv_misc.qc)
float net_decor_csqc; // tremor_sv_decor_csqc: misc_model/barrel as send-once CSQC decor (sv_misc.qc); 0 = old engine-networked + customizeentityforclient
float net_cull_stat; // what clients see: the distance, or -1 when that cull is off (0 would mean "stats not here yet")
float net_scenery_stat;

void(string name, string def) Cvar_EnsureDefault; // sv_main.qc

void() Net_UpdateCullVars =
{
	net_cull_dist = cvar("tremor_sv_netcull_dist");
	net_scenery_dist = cvar("tremor_sv_netcull_scenery_dist");
	net_cull_dist2 = net_cull_dist * net_cull_dist;
	net_scenery_dist2 = net_scenery_dist * net_scenery_dist;
	net_prop_dist = (net_scenery_dist > 0) ? max(8000, net_scenery_dist) : 0;
	net_prop_dist2 = net_prop_dist * net_prop_dist;
	net_sendonce_scenery = cvar("tremor_sv_sendonce_scenery");
	net_decor_csqc = cvar("tremor_sv_decor_csqc");
	net_cull_stat = (net_cull_dist > 0) ? net_cull_dist : -1;
	net_scenery_stat = (net_scenery_dist > 0) ? net_scenery_dist : -1;
};

// TRUE if 'self' is within 'dist' of 'viewer' (0 = no limit).
// Axis-first reject: most entities this is called for are far away (the
// terrain PVS is 16384, the cull distances 2500-8000), so one axis usually
// settles it without the full squared distance. Nested ifs, not && / ||:
// this codebase's fteqcc flags don't short-circuit, so a compound condition
// would still pay for every part. The named-distance versions below are
// single functions (no call chain) for the same reason: a SendEntity that
// returns FALSE is retried every snapshot, and customizeentityforclient
// runs every snapshot regardless, so the reject path is the hot path.
float(entity viewer, float dist) Net_InRangeDist =
{
	if (dist <= 0)
		return TRUE;
	if (!viewer)
		return TRUE; // world = demo (MVD) recording, which should see everything
	if (viewer == self)
		return TRUE; // never hide a player from themselves
	float dx = self.origin_x - viewer.origin_x;
	if (dx > dist)
		return FALSE;
	if (dx < -dist)
		return FALSE;
	float dy = self.origin_y - viewer.origin_y;
	if (dy > dist)
		return FALSE;
	if (dy < -dist)
		return FALSE;
	float dz = self.origin_z - viewer.origin_z;
	return (dx * dx + dy * dy + dz * dz) <= (dist * dist);
};

// Static scenery version of Net_InRange (tremor_sv_netcull_scenery_dist)
float(entity viewer) Net_InRangeScenery =
{
	if (net_scenery_dist <= 0)
		return TRUE;
	if (!viewer)
		return TRUE; // world = demo (MVD) recording, which should see everything
	if (viewer == self)
		return TRUE;
	float dx = self.origin_x - viewer.origin_x;
	if (dx > net_scenery_dist)
		return FALSE;
	if (dx < -net_scenery_dist)
		return FALSE;
	float dy = self.origin_y - viewer.origin_y;
	if (dy > net_scenery_dist)
		return FALSE;
	if (dy < -net_scenery_dist)
		return FALSE;
	float dz = self.origin_z - viewer.origin_z;
	return (dx * dx + dy * dy + dz * dz) <= net_scenery_dist2;
};

.entity wg_watch; // War Games: who killed you, networked to you past the cull while you are dead and watching them (sv_wargames.qc)
// TRUE if 'self' should be networked to 'viewer' (players, monsters, allies, arrows)
float(entity viewer) Net_InRange =
{
	if (net_cull_dist <= 0)
		return TRUE;
	if (!viewer)
		return TRUE; // world = demo (MVD) recording, which should see everything
	if (viewer == self)
		return TRUE; // never hide a player from themselves
	if (viewer.wg_watch == self)
		return TRUE; // War Games: the dead watch their killer, however far they run (sv_wargames.qc)
	float dx = self.origin_x - viewer.origin_x;
	if (dx > net_cull_dist)
		return FALSE;
	if (dx < -net_cull_dist)
		return FALSE;
	float dy = self.origin_y - viewer.origin_y;
	if (dy > net_cull_dist)
		return FALSE;
	if (dy < -net_cull_dist)
		return FALSE;
	float dz = self.origin_z - viewer.origin_z;
	return (dx * dx + dy * dy + dz * dz) <= net_cull_dist2;
};

// customizeentityforclient version for regular (non-CSQC) entities: self = entity, other = client.
// Engine entities can't be faded client-side, so they use the larger scenery distance to keep the pop far away.
// Same check as Net_InRangeScenery inlined: the engine calls this for every
// decor / barrel / rock / dropped item, per client, every snapshot, before
// any PVS cull, so it must not pay for a second function call.
float() Net_CustomizeInRange =
{
	if (net_scenery_dist <= 0)
		return TRUE;
	if (!other)
		return TRUE; // world = demo (MVD) recording, which should see everything
	float dx = self.origin_x - other.origin_x;
	if (dx > net_scenery_dist)
		return FALSE;
	if (dx < -net_scenery_dist)
		return FALSE;
	float dy = self.origin_y - other.origin_y;
	if (dy > net_scenery_dist)
		return FALSE;
	if (dy < -net_scenery_dist)
		return FALSE;
	float dz = self.origin_z - other.origin_z;
	return (dx * dx + dy * dy + dz * dz) <= net_scenery_dist2;
};

// Rock props (set_prop bsps/rocks1.bsp, ~770 of them): engine-networked
// with only the terrain _culldistance 16384 before, so ~130 BSP entities
// were sent/drawn around town. Cull at 2x the scenery distance (8000
// default): engine entities can't fade, so keep the pop twice as far
// as fading CSQC scenery, still half the old radius (~1/4 the count).
float() Net_CustomizePropInRange =
{
	if (net_prop_dist <= 0)
		return TRUE;
	if (!other)
		return TRUE; // world = demo (MVD) recording, which should see everything
	float dx = self.origin_x - other.origin_x;
	if (dx > net_prop_dist)
		return FALSE;
	if (dx < -net_prop_dist)
		return FALSE;
	float dy = self.origin_y - other.origin_y;
	if (dy > net_prop_dist)
		return FALSE;
	if (dy < -net_prop_dist)
		return FALSE;
	float dz = self.origin_z - other.origin_z;
	return (dx * dx + dy * dy + dz * dz) <= net_prop_dist2;
};

// Distance culling for a regular (non-CSQC) entity such as a dropped item.
// The compiler flags customizeentityforclient as deprecated (F326) because CSQC entities should use
// SendEntity instead, which the CSQC entities here do. For plain engine entities (loot chests, ore,
// lumber) it is still the right tool, so F326 is switched off for this one function only and switched
// back on after it: any other use of a deprecated name still warns.
#pragma warning disable F326
void(entity e) Net_CullByDistance =
{
	e.customizeentityforclient = Net_CustomizeInRange;
};
void(entity e) Net_CullPropByDistance =
{
	e.customizeentityforclient = Net_CustomizePropInRange;
};
#pragma warning enable F326

// Is this entity a connected client we can send to?
float(entity to) Net_IsClient =
{
	return (to && clienttype(to) == CLIENTTYPE_REAL);
};

// One line for the client's "event" console. Same output as the old
// stuffcmd(to, sprintf("conecho event %s\n", text)), without running a console command.
void(entity to, string text) EventLog =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_EVENTLOG);
	WriteString(MSG_MULTICAST, text);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Common event lines as a byte id + value, the client formats the text (EVLOG_* in enums.qc)
void(entity to, float id, float value) EventLogId =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_EVENTLOG_ID);
	WriteByte(MSG_MULTICAST, id);
	WriteFloat(MSG_MULTICAST, value);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Play a sample on one client only. Same result as the old stuffcmd(to, "play <sample>\n").
void(entity to, string sample) Client_PlaySound =
{
	if (!Net_IsClient(to))
		return;

	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_LOCALSOUND);
	WriteString(MSG_MULTICAST, sample);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// Inventory / spell list changed: resend it the next time the matching menu is open (see PlayerPreThink)
.float inv_dirty;
.float spells_dirty;
.float menu_last_seen;

// Deferred saves: item pickups and quest progress don't write files on the spot,
// they are written within SAVE_DEFER_TIME seconds (or sooner by any full save).
#define SAVE_DEFER_TIME 10
.float inv_save_pending;
.float quest_save_pending;
.float save_pending_time;

// Set while a scripted full save runs (quest turn-in): suppresses the "character saved"
// success line so routine saves don't spam the player. Failure messages still print.
float save_silent;

void(entity p) Save_MarkInventory =
{
	p.inv_save_pending = TRUE;
	if (!p.save_pending_time)
		p.save_pending_time = time + SAVE_DEFER_TIME;
};

void(entity p) Save_MarkQuests =
{
	p.quest_save_pending = TRUE;
	if (!p.save_pending_time)
		p.save_pending_time = time + SAVE_DEFER_TIME;
};

// Player network delta: quantized values last flagged for sending
.float last_yaw_q;
.float last_pitch_q; // players: Player_PitchQ, sent with the yaw (other clients bend the spine with it)
.vector last_angles_q; // monsters / allies: Net_AngleQ of each angle
.float last_alpha_q;

//
// Hotbar (2026-12-04): see sv_hotbar.qc and enums.qc
//
.float hotbar_type[HOTBAR_SLOTS]; // HOTBAR_EMPTY / HOTBAR_ITEM / HOTBAR_SPELL
.string hotbar_name[HOTBAR_SLOTS]; // item name, or spell name without the "Spell - " prefix
.float hotbar_sent; // the client has a full copy: Hotbar_Send only sends what differs from hotbar_sent_* below
.float hotbar_sent_type[HOTBAR_SLOTS];
.string hotbar_sent_name[HOTBAR_SLOTS];
.float hotbar_sent_count[HOTBAR_SLOTS];
.float hotbar_dirty; // send the bar to its owner on the next PlayerPreThink (binding or bound item count changed)
.float hotbar_save_pending; // bindings changed, written within SAVE_DEFER_TIME (or by any full save)
.float hotbar_next_use; // flood limit for CSEv_HotbarUse_f
.float hotbar_slot_next[HOTBAR_SLOTS]; // per slot: not before this time (HOTBAR_USE_COOLDOWN, sv_hotbar.qc)

void(entity p) Save_MarkHotbar =
{
	p.hotbar_save_pending = TRUE;
	if (!p.save_pending_time)
		p.save_pending_time = time + SAVE_DEFER_TIME;
};

//
// Social (2026-12-04): friends, guilds, inspect, emotes. See sv_social.qc and enums.qc
//
.string friend_name[SOCIAL_MAX_FRIENDS]; // friends list (chr/<name>.fri)
.float friend_count;
.string guildname; // networked with ESF_SOCIAL and drawn under the player's name, "" = not in a guild
.string last_guildname; // last sent (Player_SendFlags)
.string last_spouse; // last sent (Player_SendFlags)
.float guild_rank; // GUILD_RANK_*
.string ginvite_guild; // pending guild invitation, "" = none
.string ginvite_from;
.float ginvite_expire;
.string ginvite_wait_name; // invited someone on another map node: says "not online" if no node answers
.float ginvite_wait_time;

// Marriage (2026-12-08): one spouse, opposite genders only. See sv_social.qc and enums.qc
.string spouse; // married to this character (loginname), "" = unmarried; saved in chr/<name>.chr, networked with ESF_SOCIAL
.float is_admin; // admin / GM (sv_admin.qc, admins.txt): gold name tag, can kick / ban; set at login in Social_PlayerLoaded, networked with ESF_SOCIAL
.float last_admin; // last sent (Player_SendFlags)
.float helmet_visible; // character preference: TRUE = render the equipped helmet
.float skintone; // appearance (sv_appearance.qc): index into the skin palette (enums.qc), 0 = natural; saved in the .chr, networked with ESF_SOCIAL
.float haircolor; // same for the hair palette
.float eyecolor; // same for the eye palette
.float hairstyle; // HAIRSTYLE_* (enums.qc), HAIR_STYLE in the .chr
.float last_skintone; // last sent (Player_SendFlags)
.float last_haircolor;
.float last_eyecolor;
.float last_hairstyle;
.float barber_next; // flood limit for the barber events
.float barber_ui_next; // flood limit for opening/backing out of the barber window
.float barber_quoted; // price quoted when the barber window opened (charged at apply, even if the cvar changes)
.float placed_id; // CSAddon live placement id (sv_placed.qc), 0 = not a placed entity
.float placed_template; // palette template id for placed entities (sv_placed.qc)
.float place_next; // flood limit for the Place* editor events (sv_placed.qc)
.float placed_list_active; // paced CSQC_PLACED list transfer in flight (sv_placed.qc)
.float placed_list_chunk; // next chunk index to send
.float placed_list_chunks; // chunk count for this snapshot
.float placed_list_idx; // next record index in this snapshot
.float placed_list_total; // record count in this snapshot
.float placed_list_rev; // placed_rev the snapshot was built from
.string placed_list_ack; // chunk 0 ack text
.float area_id; // CSAddon existing-entity edit id (sv_areaedit.qc), 0 = not an area .ent entity
.float area_next; // flood limit for the Area* editor events, separate from Place* (sv_areaedit.qc)
.float area_list_active; // paced CSQC_AREA list transfer in flight (sv_areaedit.qc)
.float area_list_chunk;
.float area_list_chunks;
.float area_list_idx;
.float area_list_total;
.float area_list_rev;
.string area_list_ack;
.string area_list_csv;
.float playtest; // TRUE while this client is a throwaway editor playtest character (sv_playtest.qc); never saved
.vector playtest_org; // playtest spawn / death-respawn origin (sv_playtest.qc)
.float playtest_next; // flood limit for the Playtest* editor events (sv_playtest.qc)
.float playtest_movetype; // editor body movetype before playtest (sv_playtest.qc); restored on PlaytestEnd
.float last_helmet_visible; // last sent (Player_SendFlags)
.float lastlogin_days; // day number (days since 1970-01-01) this character last logged in, 0 = never recorded; saved in chr/<name>.chr
.float marry_day; // marriage tab: day number (days since 1970-01-01) this character married, 0 = never recorded; saved in chr/<name>.chr
.float marry_tp_day; // marriage tab: UTC day number of the last teleport to the spouse, 0 = never; saved in chr/<name>.chr
.float marry_tp_sec; // marriage tab: seconds since midnight UTC of the last teleport to the spouse; saved in chr/<name>.chr
.float playtime_total; // total seconds played, stored; saved in chr/<name>.chr as PLAYTIME
.float playtime_session_total; // seconds accumulated in the current login, saved across map transfers
.float playtime_session_start; // server time the current segment started counting, 0 = not counting
.string mpropose_from; // pending marriage proposal from this character, "" = none
.float mpropose_expire;
.string mdivorce_from; // pending divorce request from this character, "" = none
.float mdivorce_expire;
.float marriage_check_time; // next time to re-check the marriage is still mutual (Social_Think)

// Sparring (2026-12-09): WoW-style duels. See sv_social.qc and enums.qc.
// Session-only state, never saved to .chr (like mpropose_from).
.string spar_challenge_from; // pending spar challenge from this character, "" = none
.float spar_challenge_expire;
.entity spar_with; // spar opponent once a challenge is accepted, world = none
.float spar_start; // time the match becomes active (time + SPAR_COUNTDOWN at accept); spar_with set and spar_start > time = countdown, <= time = active
.float social_next_action; // flood limit for the Social events

// Party (2026-12-15): WoW-style groups. Session-only, never saved to .chr;
// the shared registry is chr/parties.pty (sv_social.qc), so a party
// survives map transfers between cluster nodes.
.string party_id; // party registry id, "" = not in a party
.float party_leader; // TRUE when this player leads their party
.string pinvite_from; // pending party invitation from this character, "" = none
.string pinvite_party; // party id invited to, "" = a new party with pinvite_from as leader
.float pinvite_expire;
.float pinvite_wait_time; // invited someone on another map node: says "not online" if no node answers
.string pinvite_wait_name;
.float party_next_update; // next throttled party-frame state send (Social_Think)
.float angle; // map "angle" key: parseentitydata (set_prop BSP children) has no angles_y mapping for it, so sv_misc converts it
.float cluster_transferring; // deadline (server time) set by SetTransferParms, 0 = not transferring: this node's ClientDisconnect is a map transfer, not a logout (sv_player.qc ClientDisconnect, sv_social.qc Party_PlayerLeft)
.string party_last_sig; // signature of the last party state sent, so unchanged frames aren't resent
.string party_bcast_sig; // last tr_pstate heartbeat sent to other nodes, so unchanged state isn't rebroadcast every second
.float party_bcast_time; // when that heartbeat went out (5s keepalive: transfer-arrival check reads its age)
.float social_next_emote;
.float social_refresh_time; // next online state refresh while the Social screen is open

void(entity p, float fresh) Social_PlayerLoaded; // sv_social.qc: character loaded (fresh = login, FALSE = map change)
void(entity p) Social_NewCharacter; // sv_social.qc: brand new character
void(entity p) Social_PurgeNewCharacter; // sv_social.qc: name-reuse purge only, no online notices (character select creation)
void(entity p, float defer_party) Social_PlayerLeft; // sv_social.qc: logout (defer FALSE) / disconnect (defer TRUE: may be a map transfer)
float(string a, string b) Social_SameName; // sv_social.qc: case-insensitive name compare
entity(string pname) Social_FindPlayer; // sv_social.qc: player in world by character name, world if none
void(string pname) Social_PurgeDeletedCharacter; // sv_social.qc: guild purge for a deleted character name
void(string pname) Quest_ClearLoadFailed; // sv_quest.qc: allow saving a fresh .qst for a reused name
void(entity p) Hotbar_Clear; // sv_hotbar.qc: empty hotbar (character creation on the select screen)
void(entity p, float selected_slot) Account_SendCharList; // sv_saveload.qc: character list packet (-1 = default selection)
void(entity p, float code, string msg) Account_AuthResult; // sv_saveload.qc: on-panel login/select feedback
float(entity p, string account) Account_AlreadyOnline; // sv_saveload.qc: one login per account, this node
string() Social_NodeToken; // sv_social.qc: this node's token in cluster events (sv_saveload.qc sends tr_login)
float(string from, string cmd, string info) Account_ClusterEvent; // sv_saveload.qc: TRUE when the cluster event was a tr_login
float(string charname) Character_LoadAndSpawn; // sv_saveload.qc: shared load+spawn core (caller verified ownership)
float(string name) Account_Load; // sv_saveload.qc: load chr/<name>.acc into acc_* globals (1 ok, 0 missing, -1 corrupt)
float() Account_Save; // sv_saveload.qc: write acc_* globals back to chr/<acc_name>.acc
float(string pname) Account_SlotOf; // sv_saveload.qc: slot of a character in the loaded account, -1 if none
void(entity to, string text) Social_Notify; // sv_social.qc: a line in one player's chat box
void(entity p) Social_Think; // sv_social.qc: every frame from PlayerPreThink
.float guard_damage; // monsters: damage town guards did to it in this fight. XP and gold go down by their share (MonsterReward, sv_expsys.qc)
float(entity targ, entity attacker) Combat_RestingFrom; // sv_combat.qc: targ rests at a bonfire and attacker is a monster
void(entity p) Monster_ForgetPlayer; // sv_enemy_ai.qc: every monster after this player gives up
float(entity who, float effect) Jewel_Bonus; // sv_combat.qc: total of a ring / necklace effect (JEWEL_*, enums.qc)
float(entity p) Marriage_SpouseNear; // sv_social.qc: TRUE when the player's spouse is online on this node and within MARRIAGE_BONUS_DIST
float(entity a, entity b) Spar_CanFight; // sv_social.qc: TRUE when a and b are each other's spar partner and the match is active (countdown over)
void(entity winner, entity loser, string drawmsg) Spar_EndMatch; // sv_social.qc: end a spar, winner wins; winner == world means a draw, both get drawmsg ("" = generic draw line)
float() Marriage_TodayDays; // sv_social.qc: today's day number (days since 1970-01-01), from the server's local date
float(string name) Admin_IsAdmin; // sv_admin.qc: TRUE when the character is listed in admins.txt
float(string name) Admin_IsBanned; // sv_admin.qc: TRUE when the character is listed in banned.txt
float(string from, string cmd, string info) Admin_ClusterEvent; // sv_admin.qc: TRUE when the cluster event was a tr_kick
float(entity e) CheckChatFlood; // sv_chat.qc: TRUE = too fast, drop the line (sv_admin.qc is compiled before sv_chat.qc)
void(entity targ, float type) CSEv_Player_SaveChar; // sv_saveload.qc: full character save (sv_expsys.qc renown is compiled before sv_saveload.qc)
float(entity p) Marriage_DaysMarried; // sv_social.qc: days this player has been married (0 if unmarried)
float(entity p) Marriage_TeleportCooldownLeft; // sv_social.qc: seconds until the spouse teleport is available again, 0 = ready
void(entity p) Transport_Break; // sv_transport.qc: a hurt caster (sv_combat.qc)
vector stk_dest; // sv_stuck.qc: result of Stk_TrySpot / Stk_FindSpot (defined here: sv_social.qc compiles first)
float(entity p, vector centre, float maxr, float maxdz) Stk_FindSpot;
void(entity p) Stk_RecordBonfire; // sv_stuck.qc: resting sets the respawn bonfire (persisted chr/<name>.stk)
float(entity p, float allow_transfer) Stk_RespawnAtBonfire; // sv_stuck.qc: 0 = no/blocked bonfire (use map spawn), 1 = placed at last bonfire, 2 = cross-map respawn transfer/marker set
void(entity p) Bonfire_StandUp; // sv_player.qc: clear bonfire sitting state (teleports stand you up) // sv_stuck.qc: nearest clear standing spot around centre, result in stk_dest

//
// Chat (2026-12-07): see sv_chat.qc and enums.qc
//
.string whisper_wait_name; // whispered someone on another map node: "not playing" if no node answers in time
.float whisper_wait_time;

// /afk (sv_chat.qc)
.float afk; // away from keyboard: <AFK> on the name tag and in chat; networked with ESF_SOCIAL
.float last_afk; // last sent (Player_SendFlags)
.string afk_msg; // what whisperers are told
.vector afk_org; // where they stood when they went AFK: moving off that spot ends it
.float afk_grace; // moving / attacking doesn't end it before this time (still sliding to a stop)
void(entity p) Chat_Think; // sv_chat.qc: every frame, from Social_Think
float(string from, string cmd, string info) Chat_ClusterEvent; // sv_chat.qc: TRUE = it was a chat event
float(entity p, float ctype) Chat_TypeFrom; // sv_chat.qc
void(entity p) Chat_PlayerLeft; // sv_chat.qc: from Social_PlayerLeft
// War Games (sv_wargames.qc)
void() WG_Init;
void() WG_Frame;
void(entity p) WG_PlayerFrame;
void(entity p) WG_PlayerLeft;
void(entity p) WG_Arrive;
void(entity p) WG_ArriveHome;
void(entity p) WG_TransferFailed;
void(entity p) WG_Died;
void(entity targ, entity attacker) WG_Killed;
void(entity p, float at_once) WG_PlaceAtStart;
void(entity p) WG_Stuck; // /stuck on the field: cooldown + no godmode in a running battle
void(string info) WG_NodeNews;
void() WG_BotThink;
float(entity a, entity b) WG_Allies;
float(entity a, entity b) WG_Both;
float(entity attacker, entity targ) WG_Scale;
float(entity targ, float damage) WG_Armor;
float(entity targ) WG_Resolve;
float(entity attacker, entity targ) PvP_BothPlayers;
float(entity targ, float damage) PvP_ArmorShare;
float(entity attacker) PvP_WeaponMul;
float(entity attacker, string itemname) PvP_WeaponMulOf;
float(entity targ, entity attacker) PvP_BlockValue;
float(entity attacker, entity targ, float unblocked, float blocked, float mul) PvP_BlockPrevented;
void(entity b, entity who) WG_BotHurt;
.float d_healed; // Dracula: healing done in the fight (sv_magic.qc adds, sv_dracula.qc reads for the reward share)
.float wg_isbot;
.float wg_team;
.float wg_carry;
.float wg_hurt;
.float wg_in;
.float wg_go; // chr/<name>.stk, with the ones below
.float wg_gobots;
.float wg_nobots;
.float wg_side; // the side the queue has picked for the next battle, 0 = none
.float wg_wins;
.float wg_games;
.float wg_ban_day; // forfeited a battle (left the field / quit): no queueing again until this UTC day/second, chr/<name>.stk WG_BAN_*
.float wg_ban_sec;
.vector wg_org;
.float wg_yaw;
float(entity a, entity b) Party_SameParty; // sv_social.qc: both in the same party (friendly fire / sharing)
void(entity to, float ctype, string cname, string ctext, entity speaker) Chat_Send; // sv_chat.qc: one chat line for one player
// Dungeon bosses and gates (sv_dungeon.qc)
.string guards;     // set_monster: name of the func_gate it keeps shut
.string summon;     // set_monster: a boss, calls the group "summoned" with this name
.string summoned;
.float summon_stage;
void() Boss_Think;
void() Summon_LieDown;
void(string group) Summon_Dismiss;

float(entity player, string item, float amount) Loot_Fits; // sv_inventory.qc
entity() get_spawn_point; // sv_player.qc: info_player_start for self.spawnloc
void(entity p, string text) Party_Chat; // sv_social.qc: party chat line from p, all map nodes
float(entity p, string text) Party_HandleChatCommand; // sv_social.qc: /party ... commands, TRUE = handled

//
// Guild Bank (2026-12-06): see sv_guildbank.qc and enums.qc
//
.float gbank_view; // tab being looked at (0 .. GBANK_TABS-1), GBANK_VIEW_LOG or GBANK_VIEW_SETTINGS
void(string gname) GBank_Wipe; // sv_guildbank.qc: empty bank for a guild that's created / deleted
float(string gname) GBank_HasContents; // sv_guildbank.qc: gold or items left in it?
void(string gname) GBank_RefreshViewers; // sv_guildbank.qc: resend to this node's players who have it open
void(entity p) GBank_GuildChanged; // sv_guildbank.qc: the player's guild / rank changed

//
// Undead by day (2026-12-26): in daylight zombies and skeletons are 25% slower and take 3x fire damage (Fireball, its burn, a
// bonfire). At night they are what they were: zombies still take 2x (fire_vuln in monsters.ent). Overworld only, the sun
// doesn't reach a dungeon. "Day" is the clock's day phase, about 6:30 AM to 6:05 PM.
//   tremor_sv_undead_dayspeed  speed by day, 0.75 = 25% slower, 1 = off
//   tremor_sv_undead_dayfire   fire damage by day, 3 = triple, 0 = off
//
// A monster that still has a target but can't get to it: up a mountain, over the river, on a roof. It used to stand at the
// bottom for good, as long as the player stayed inside its leash, and kept combat music on and health regeneration off.
// Overworld ones give up and run home now; dungeon ones keep waiting (no leash there) but no longer count as a fight.
#define CHASE_STALL_TIME 12   // seconds without a blow, an attack or getting anywhere
#define CHASE_STALL_MOVE 200  // "getting anywhere": this far from where the clock started
#define HUNT_MUSIC_DIST 1200  // farther away than this with no blow for HUNT_MUSIC_TIME, it isn't combat any more
#define HUNT_MUSIC_TIME 8
.vector chase_org;
.float chase_since;
.entity chase_target;
.float chase_stalled;
float(entity m, entity p) Monster_StillFighting; // sv_enemy_ai.qc

#define LEASH_FIGHT_TIME 4 // seconds after the last blow either way that still count as fighting

.float fight_time;   // when this one last hit something or was hit
.float undead_kind;  // 0 = not looked at yet, 1 = undead, -1 = not
float leash_min, undead_dayspeed, undead_dayfire; // cvars, read once a frame (Creature_UpdateVars)

float() Area_IsOverworld; // sv_areaload.qc
float undead_daylight;    // the sun is up on this map, updated with the cvars
float undead_overworld, undead_overworld_known;

float(entity e) Is_Undead =
{
	if (!e.undead_kind)
	{
		string id = strtolower(e.monster_id);
		if (id == "mire_zombie" || id == "drowned_zombie" || id == "frost_skeleton" || id == "skeleton_captain"
			|| strstrofs(id, "zombie", 0) >= 0 || strstrofs(id, "skeleton", 0) >= 0 || strstrofs(id, "undead", 0) >= 0)
			e.undead_kind = 1;
		else
			e.undead_kind = -1;
	}
	return e.undead_kind > 0;
};

float(entity e) Undead_SpeedMul =
{
	if (undead_daylight && undead_dayspeed > 0)
		if (Is_Undead(e) && Dusk_At(e.origin) < 0.5) // no day in the Duskmarch
			return undead_dayspeed;
	return 1;
};

float(entity e) Fire_Mul =
{
	float mul = (e.fire_vuln > 0) ? e.fire_vuln : 1;
	if (undead_daylight && (e.flags & FL_MONSTER))
		if (Is_Undead(e) && Dusk_At(e.origin) < 0.5)
			mul = max(mul, undead_dayfire);
	if (e.vamp_state == VAMP_NIGHTBORN)
		mul *= VAMP_FIRE_MUL; // (sh_vampire.qc)
	return mul;
};

void() Creature_UpdateVars = // StartFrame
{
	leash_min = cvar("tremor_sv_leash_min");
	undead_dayspeed = cvar("tremor_sv_undead_dayspeed");
	undead_dayfire = cvar("tremor_sv_undead_dayfire");
	if (!undead_overworld_known)
	{
		undead_overworld_known = TRUE;
		undead_overworld = Area_IsOverworld();
	}
	undead_daylight = (undead_overworld && timeofday == TIME_DAY);
};

//
// Fishing locks (sv_job_fishing.qc)
//
// Every fishing lock has a real end (2026-12-27). They used to be "time + 9999" from the moment the rod swung, to be cleared by
// the bobber. If the client's cast event never came (a lost update right after a catch, a hit during the swing) there was no
// bobber, and the player could not move, dodge or change weapons any more.
#define FISH_SWING_MAX 4    // the swing, until the bobber is out
#define FISH_SWING_LATE 2.5 // no cast event from the client by then: the server casts by itself (Anistate_Handler)
#define FISH_FLIGHT_MAX 12  // bobber in the air (it gives up after 10)

.entity fishing_bobber; // player: the bobber of the current cast, cleared when fishing is cancelled
.float fishcast_started; // when the rod was swung
void(entity e, float duration) Fishing_Lock; // sv_job_fishing.qc

//
// The three giants that roam the world (sv_giants.qc). They are "monster" entities like the others, with .giant set
//
.float giant;
.float g_kind;    // GIANT_* (sh_giants.qc)
vector giant_hit; // where a blow met it (Giant_Trace)
entity(vector a, vector b, float pad) Giant_Trace;      // the giant that a line from a to b passes within pad of
vector(entity g, vector p) Giant_Near;                  // the nearest place of its body
float(entity g) Giant_Soft;                             // damage multiplier, more while it is down
void(entity g, entity by, float dmg) Giant_Struck;      // it was hurt
void(entity g) Giant_CountChests;
void() Giants_Precache;
void() Giants_Spawn;
void() Nightborn_Spawn; // sv_nightborn.qc
