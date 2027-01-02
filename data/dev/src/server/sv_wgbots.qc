//
// The bots of the War Games (2026-12-29). What they are: see sv_wargames.qc. They press the same "buttons" as a player: movement and view angles for the
// physics, CSEv_User_StartAttack_, CSEv_DoAttack_Melee_v and so on for the rest, so stamina, blocks, dodges and staggers hold for them too.
//
//   WG_BotThink   every frame, from PlayerPreThink: decides (a few times a second), then steers
//   WG_NavInit    links the info_wgnode points of the map: as tools/terrain/wargames.py worked them out on foot ("links"), else by what is in sight. WG_NavNext: the next point on the shortest way (a search from the goal outwards)
//

#define WGNAV_MAX 700
#define WGNAV_LINKS 12
#define WGNAV_DIST 365

.string links;         // numbers of the points one can walk to from here, 1 is the first in the map
entity wgnav[WGNAV_MAX];
float wgnav_count;
float wgnav_link[8400];   // WGNAV_MAX * WGNAV_LINKS, index + 1
float wgnav_from[WGNAV_MAX];
float wgnav_queue[WGNAV_MAX];

.float bot_next;       // next decision
.entity bot_enemy;
.vector bot_goal;
.float bot_direct;     // straight at the goal, no points in between
.float bot_node;       // the point it is walking to + 1
.float bot_nodetime;
.float bot_corner;     // goes right up to the point, looks again at this time
.float bot_climb;
.float bot_last;       // past the last point, straight at the goal until
.float bot_hit;        // when the running swing lands
.float bot_strafe;     // -1, 0, 1
.float bot_strafetime;
.float bot_guard;      // holding the shield up until
.float bot_skill;      // 0.5 .. 1
.float bot_seen;       // the enemy swing it has made up its mind about
.float bot_role;       // Capture the Flag: 0 goes for the flag, 1 stays at home
.float bot_stucktime;
.vector bot_stuckorg;
.vector bot_farorg;    // where it was when it last got somewhere, and when that was
.float bot_fartime;
.float bot_far;        // how often in a row it didn't
.float bot_detour;     // goes somewhere else first, until
.vector bot_detourto;
.float bot_aside;      // walking round something until
.float bot_asidedir;
.float bot_heal;
.float bot_cast;
.float bot_roam;       // point it wanders to + 1
.float bot_post;       // Conquest: the post it goes for + 1, until bot_posttime
.float bot_posttime;
.vector bot_spot;      // where it stands there, from the flag
.float bot_plan;       // what it does about the swing that is coming: BP_*, at the time bot_when
.float bot_when;
.entity bot_grudge;    // who hit it last, until bot_grudgetime
.float bot_grudgetime;
.float bot_reeling;    // the stagger it has made up its mind about
.float bot_potions;    // left in this life
.float bot_bash;       // the shield goes into a raised guard at this time
.float bot_flee;       // running from a lost fight until
#define BP_PARRY 1
#define BP_BLOCK 2
#define BP_STEP 3
#define BP_ROLL 4
float wg_heat;         // 0 .. 1: how far the best player is ahead of the best bot. They pull themselves together
float wg_heat_next;

// How quick and how clever, about 0.75 .. 1.6
float(entity b) WG_BotWits = { return b.bot_skill + wg_heat * 0.5; };

// Somebody hit it (DoDamage)
void(entity b, entity who) WG_BotHurt =
{
	if (!b.wg_isbot || who == b || who.classname != "player")
		return;
	b.bot_grudge = who;
	b.bot_grudgetime = time + 5;
	b.bot_next = min(b.bot_next, time + 0.15); // looks up at once
};

void() WG_BotHeat =
{
	entity e;
	float man = 0, bot = 0;
	if (time < wg_heat_next && wg_heat_next < time + 5)
		return;
	wg_heat_next = time + 2;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (!e.wg_in)
			continue;
		if (e.wg_isbot)
			bot = max(bot, e.wg_kills);
		else
			man = max(man, e.wg_kills);
	}
	wg_heat = bound(0, (man - bot - 1) / 5, 1);
};

void() info_wgnode =
{
	self.solid = SOLID_NOT;
	if (wgnav_count < WGNAV_MAX)
	{
		wgnav[wgnav_count] = self;
		wgnav_count++;
	}
};

float(vector a, vector b) WG_NavClear =
{
	tracebox(a + '0 0 22', '-14 -14 0', '14 14 30', b + '0 0 22', MOVE_NOMONSTERS, world);
	if (trace_fraction < 1 || trace_startsolid)
		return FALSE;
	return TRUE;
};

void() WG_NavInit =
{
	float i, j, n;
	vector a, b;
	for (i = 0; i < wgnav_count; i++)
	{
		n = 0;
		a = wgnav[i].origin;
		if (wgnav[i].links != "")
		{
			n = min(tokenize(wgnav[i].links), WGNAV_LINKS);
			for (j = 0; j < n; j++)
				wgnav_link[i * WGNAV_LINKS + j] = bound(1, stof(argv(j)), wgnav_count);
			for (; n < WGNAV_LINKS; n++)
				wgnav_link[i * WGNAV_LINKS + n] = 0;
			continue;
		}
		for (j = 0; j < wgnav_count; j++)
		{
			if (i == j || n >= WGNAV_LINKS)
				continue;
			b = wgnav[j].origin;
			if (vlen(b - a) > WGNAV_DIST)
				continue;
			if (!WG_NavClear(a, b))
				continue;
			wgnav_link[i * WGNAV_LINKS + n] = j + 1;
			n++;
		}
		for (; n < WGNAV_LINKS; n++)
			wgnav_link[i * WGNAV_LINKS + n] = 0;
	}
	print(sprintf("War Games: %g points to walk on\n", wgnav_count));
};

// Nearest point one can walk to from org, or just the nearest. Never -1 on a map with points, however far away org is: that was a crash (2026-12-29)
float(vector org) WG_NavNearest =
{
	float i, d, best = -1, bestd = 700, any = wgnav_count ? 0 : -1, anyd = 999999;
	for (i = 0; i < wgnav_count; i++)
	{
		d = vlen(wgnav[i].origin - org);
		if (d < anyd)
		{
			anyd = d;
			any = i;
		}
		if (d < bestd)
		{
			if (WG_NavClear(org, wgnav[i].origin - '0 0 24'))
			{
				bestd = d;
				best = i;
			}
		}
	}
	return (best >= 0) ? best : any;
};

// Where to go next from point a on the way to point b
float(float a, float b) WG_NavNext =
{
	float head = 0, tail = 1, i, k, c;
	if (a == b || a < 0 || b < 0 || b >= wgnav_count)
		return max(0, a);
	for (i = 0; i < wgnav_count; i++)
		wgnav_from[i] = -1;
	wgnav_queue[0] = b;
	wgnav_from[b] = b;
	while (head < tail)
	{
		c = wgnav_queue[head];
		head++;
		for (k = 0; k < WGNAV_LINKS; k++)
		{
			i = wgnav_link[c * WGNAV_LINKS + k] - 1;
			if (i < 0)
				break;
			if (wgnav_from[i] >= 0)
				continue;
			wgnav_from[i] = c;
			if (i == a)
				return c;
			wgnav_queue[tail] = i;
			tail++;
		}
	}
	return b;
};

// ============================================================ MAKING THEM

#define WG_BOTNAMES 40
string WG_BotNames[WG_BOTNAMES] = {"Old Garrick", "Mad Tilda", "Black Osric", "Sly Merin", "Big Halla", "Grim Aldo", "Red Sunniva", "Lame Corvin", "Tall Berit", "Young Aske",
	"Quick Ylva", "Iron Dag", "Pale Rurik", "Loud Petra", "Sour Knut", "Lucky Wenna", "Bald Hroth", "Cold Isaura", "Broad Tormod", "Fair Elke", "Dark Yorick", "Bold Signe", "Wry Anselm", "Stout Grete",
	"Gaunt Ewald", "Merry Ingrid", "Blind Osgar", "Swift Runa", "One-Eyed Ulf", "Silent Maren", "Rusty Gorm", "Proud Helga", "Sleepy Ivo", "Wild Astrid", "Hungry Bodo", "Keen Solveig", "Crooked Jory", "Brave Liv", "Gruff Haldan", "Stern Edda"};
string WG_BotTiers[10] = {"Bloodforged ", "Nightsteel ", "Harrow ", "Aether ", "Titan ", "Sunstone ", "Mithril ", "Steel ", "Iron ", "Padded "};

float(string item) WG_ItemArmor =
{
	float c = ItemCache_Index(item);
	return (c >= 0) ? itemcache_armor[c] : 0;
};

string(float lv, string piece) WG_BestPiece =
{
	float i, c;
	string item;
	for (i = 0; i < 10; i++)
	{
		item = strcat(WG_BotTiers[i], piece);
		c = ItemCache_Index(item);
		if (c < 0)
			continue;
		if (itemcache_required_level[c] <= lv)
			return item;
	}
	return "";
};

void(entity b, float lv) WG_BotGear =
{
	string item, kind;
	float c, r = random();

	b.level = lv;
	b.max_health = 100 + 12 * (lv - 1);
	b.max_mana = 25 + 5 * (lv - 1);
	b.skill_slash = b.skill_pierce = b.skill_bash = b.skill_unarmed = b.skill_endurance = min(400, lv * 5);

	item = WG_BestPiece(lv, "Armor");     if (item != "") b.armorname = item;     b.armorvalue = WG_ItemArmor(item);
	item = WG_BestPiece(lv, "Greaves");   if (item != "") b.greavesname = item;   b.greavesvalue = WG_ItemArmor(item);
	item = WG_BestPiece(lv, "Boots");     if (item != "") b.bootsname = item;     b.bootsvalue = WG_ItemArmor(item);
	item = WG_BestPiece(lv, "Shoulders"); if (item != "") b.shouldersname = item; b.shouldersvalue = WG_ItemArmor(item);
	item = WG_BestPiece(lv, "Gloves");    if (item != "") b.glovesname = item;    b.glovesvalue = WG_ItemArmor(item);
	if (random() < 0.7) // the others show their face
	{
		item = WG_BestPiece(lv, "Helmet"); if (item != "") b.helmetname = item;   b.helmetvalue = WG_ItemArmor(item);
	}

	kind = (r < 0.5) ? "Sword" : (r < 0.68) ? "Dagger" : (r < 0.86) ? "Maul" : "Whip";
	item = WG_BestPiece(lv, kind);
	if (item == "")
		item = (kind == "Dagger") ? "Rusty Dagger" : (kind == "Maul") ? "Oak Maul" : (kind == "Whip") ? "Leather Whip" : "Short Sword";
	c = ItemCache_Index(item);
	if (c >= 0)
	{
		b.main_hand = item;
		b.attack_type = itemcache_attack_type[c];
		b.attack_power_min = itemcache_attack_min[c];
		b.attack_power_max = itemcache_attack_max[c];
		b.attack_speed = itemcache_attack_speed[c];
		b.attack_stamina = itemcache_attack_stamina[c];
		b.attack_length = itemcache_attack_length[c];
	}
	b.off_hand = "Empty";
	b.blockvalue = 0;
	if (kind != "Maul")
	{
		item = WG_BestPiece(lv, "Shield");
		if (item == "")
			item = "Flimsy Buckler";
		c = ItemCache_Index(item);
		if (c >= 0)
		{
			b.off_hand = item;
			b.blockvalue = itemcache_block[c];
		}
	}
	b.spell_equipped = (random() < 0.4) ? "Thorn" : "None";
};

float(string n) WG_NameUsed =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.netname == n)
			return TRUE;
	return FALSE;
};

void(float team) WG_BotAdd =
{
	entity b, e, me = self;
	float i, n, lv = 0;

	b = spawnclient();
	if (!b)
		return;
	n = 0;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.wg_isbot || !e.wg_in)
			continue;
		n++;
		if (random() * n <= 1) // one of the players on the field, each as likely
			lv = e.level;
	}
	if (!lv)
		lv = 20;
	lv = bound(1, lv + floor(random() * 4.99) - 2, 100); // within two levels of that one (Jeremy)

	self = b;
	Playtest_InitChar(b);
	b.playtest = TRUE; // never saved
	b.wg_isbot = TRUE;
	b.combatlog_exempt = TRUE;
	i = floor(random() * (WG_BOTNAMES - 0.01));
	for (n = 0; n < WG_BOTNAMES; n++)
	{
		if (!WG_NameUsed(WG_BotNames[(i + n) % WG_BOTNAMES]))
			break;
	}
	i = (i + n) % WG_BOTNAMES;
	b.netname = WG_BotNames[i];
	forceinfokey(b, "name", b.netname);
	b.gender = (i % 2) ? "Female" : "Male"; // the names are listed in turn
	if (b.netname == "Sly Merin" || b.netname == "Lame Corvin")
		b.gender = "Male";
	b.skintone = floor(random() * 3);
	b.haircolor = floor(random() * 5);
	b.eyecolor = floor(random() * 3);
	b.helmet_visible = 1;
	WG_BotGear(b, lv);
	b.exp = b.exp_oldnext;
	b.gold = 0;
	Spell_SetPower(b);
	player_chain_add(b);
	b.SendEntity = Player_SendEntity;
	PlayerSpawn(1);
	b.health = b.max_health;
	b.mana = b.max_mana;
	b.wg_team = team;
	b.bot_skill = 0.75 + random() * 0.35;
	b.bot_potions = 2;
	b.bot_role = 0;
	if (team)
	{	// about every third stays at home, always somebody
		n = lv = 0;
		for (e = world; (e = find(e, classname, "player")); )
			if (e != b && e.wg_isbot && e.wg_in && e.wg_team == team)
			{
				n++;
				lv += (e.bot_role != 0);
			}
		b.bot_role = (lv < ceil(n / 3));
	}
	b.bot_enemy = world;
	b.bot_goal = b.origin;
	b.bot_next = b.bot_node = b.bot_hit = b.bot_guard = b.bot_aside = b.bot_roam = b.bot_heal = b.bot_cast = b.bot_post = b.bot_posttime = 0;
	WG_Join(b);
	Player_SendFlags(TRUE);
	self = me;
	wg_next_score = 0;
};

void(entity b) WG_BotRemove =
{
	WG_FlagDrop(b);
	b.wg_in = FALSE;
	b.wg_isbot = FALSE;
	dropclient(b);
	wg_next_score = 0;
};

// The field is full with bots, and every player who comes takes the place of one
void() WG_BotsFill =
{
	entity e, worst;
	float t, n, want, k;

	for (t = WG_Teams(wg_mode) ? 1 : 0; t <= (WG_Teams(wg_mode) ? 2 : 0); t++)
	{
		want = WG_Table[wg_mode].fighters / (WG_Teams(wg_mode) ? 2 : 1);
		n = WG_TeamCount(t);
		for (k = 0; k < 2 && n < want; k++) // two at a time: no hitch
		{
			WG_BotAdd(t);
			n++;
		}
		if (n > want)
		{
			worst = world;
			for (e = world; (e = find(e, classname, "player")); )
			{
				if (!e.wg_isbot || e.wg_team != t || e.wg_carry)
					continue;
				if (worst == world || e.wg_kills < worst.wg_kills)
					worst = e;
			}
			if (worst)
				WG_BotRemove(worst);
		}
	}
};

// ============================================================ WHAT THEY DO

float(entity b, entity e) WG_BotSees =
{
	traceline(b.origin + '0 0 44', e.origin + '0 0 36', MOVE_NOMONSTERS, b);
	return (trace_fraction >= 1);
};

// How many of its own are already at this one
float(entity b, entity e) WG_BotsOn =
{
	entity f;
	float n = 0;
	for (f = world; (f = find(f, classname, "player")); )
		if (f != b && f.wg_isbot && f.wg_in && f.bot_enemy == e && f.health > 0 && WG_Allies(b, f))
			n++;
	return n;
};

// Nobody near, nobody in sight, no blow for a while: time for a potion. (A free-for-all has no friends who cover you)
float(entity b) WG_BotSafe =
{
	entity e;
	float d;
	if (b.bot_grudgetime > time + 1) // hit in the last 4 seconds
		return FALSE;
	if (b.stagger_finished > time || b.onfire_finished > time)
		return FALSE;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e == b || !e.wg_in || e.health <= 0 || e.deadflag != DEAD_NO)
			continue;
		if (WG_Allies(b, e))
			continue;
		d = vlen(e.origin - b.origin);
		if (d < 450)
			return FALSE;
		if (d < 1300)
		{
			if (WG_BotSees(b, e))
				return FALSE;
		}
	}
	return TRUE;
};

// The one of their side who carries a flag
entity(float flag) WG_BotCarrier =
{
	entity e;
	for (e = world; (e = find(e, classname, "player")); )
		if (e.wg_in && e.wg_carry == flag && e.health > 0)
			return e;
	return world;
};

// Its place in the line of its own team's bots who are free to go (not at home, no flag in hand), nearest to a place first: 0, 1, 2 ...
float(entity b, vector spot) WG_BotRank =
{
	entity f;
	float n = 0, d = vlen(b.origin - spot);
	for (f = world; (f = find(f, classname, "player")); )
	{
		if (f == b || !f.wg_isbot || !f.wg_in || f.wg_team != b.wg_team || f.health <= 0 || f.wg_carry || f.bot_role)
			continue;
		if (vlen(f.origin - spot) < d)
			n++;
	}
	return n;
};

entity(entity b) WG_BotFindEnemy =
{
	entity e, best = world;
	float d, bestd = 1100;
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e == b || !e.wg_in || e.health <= 0 || e.deadflag != DEAD_NO)
			continue;
		if (WG_Allies(b, e) || e.alpha < 0.5)
			continue;
		d = vlen(e.origin - b.origin);
		if (e == b.bot_enemy)
			d *= 0.7; // stays with the one it is fighting
		if (e.wg_carry)
			d *= 0.25; // the thief before anybody else
		else if (b.wg_team)
		{	// together: one or two on the same man, not the whole side, and whoever is at our own flag carrier
			float on = WG_BotsOn(b, e);
			if (on == 1 || on == 2)
				d *= 0.8;
			else if (on > 2)
				d *= 1.3;
			if (e.wg_isbot)
			{
				if (e.bot_enemy.wg_carry)
					d *= 0.6;
			}
		}
		if (e == b.bot_grudge && b.bot_grudgetime > time)
			d *= 0.4; // hits back
		if (!e.wg_isbot)
			d *= 0.85;
		if (e.health < e.max_health * 0.35)
			d *= 0.8;
		if (d >= bestd)
			continue;
		if (!WG_BotSees(b, e))
			continue;
		bestd = d;
		best = e;
	}
	return best;
};

// Somewhere round the flag, and on this side of the fences: two stood behind the palisade of the Watch Camp (2027-01-02)
vector(vector flag) WG_BotSpot =
{
	float i;
	vector v;
	for (i = 0; i < 6; i++)
	{
		v = [crandom() * 120, crandom() * 120, 0];
		if (vlen(v) < 30) // the pole
			continue;
		if (WG_NavClear(flag + normalize(v) * 30, flag + v))
			return v;
	}
	return '30 0 0';
};

// Conquest. Each picks the post where it is needed most: near, not held, or held and under attack, and not where enough of its own already go
void(entity b) WG_BotHold =
{
	entity e;
	float i, own, foes, mates, want, worth, best = -1, bestw = -999, d;
	float n[WG_POSTS];

	i = b.bot_post - 1;
	if (i >= 0) // done here, or lost in the meantime: thinks again
	{
		own = (wgp_own[i] == b.wg_team);
		if (own != b.bot_role)
			b.bot_posttime = 0;
	}
	if (time >= b.bot_posttime || i < 0)
	{
		for (i = 0; i < WG_POSTS; i++)
			n[i] = 0;
		for (e = world; (e = find(e, classname, "player")); )
			if (e != b && e.wg_isbot && e.wg_in && e.wg_team == b.wg_team && e.bot_post > 0)
				n[e.bot_post - 1]++;
		for (i = 0; i < WG_POSTS; i++)
		{
			if (!wgp_ent[i])
				continue;
			own = (wgp_own[i] == b.wg_team);
			foes = (b.wg_team == WG_CRIMSON) ? wgp_azure[i] : wgp_crimson[i];
			mates = n[i];
			if (own)
			{
				want = foes ? 2 + foes : 1;
				worth = foes ? 1.6 : 0.9; // one keeps watch
			}
			else
			{
				want = 4 + foes;
				worth = 1.3;
			}
			if (mates >= want)
				worth -= 0.7 * (mates - want + 1);
			if (i == b.bot_post - 1)
				worth += 0.3;
			worth += random() * 0.3 - vlen(wgp_ent[i].origin - b.origin) * 0.0003;
			if (worth > bestw)
			{
				bestw = worth;
				best = i;
			}
		}
		if (best < 0)
			return;
		if (b.bot_post != best + 1)
			b.bot_spot = WG_BotSpot(wgp_ent[best].origin);
		b.bot_post = best + 1;
		b.bot_role = (wgp_own[best] == b.wg_team);
		b.bot_posttime = time + 6 + random() * 5;
	}
	i = b.bot_post - 1;
	d = vlen(b.origin - wgp_ent[i].origin);
	if (d < 320 && !b.bot_enemy && random() < 0.05) // doesn't stand like a post itself
		b.bot_spot = WG_BotSpot(wgp_ent[i].origin);
	b.bot_goal = wgp_ent[i].origin + b.bot_spot;
	if (b.bot_enemy)
	{	// fights round the post, and whoever gets in the way or hits it. Doesn't run after the others
		if (vlen(b.bot_enemy.origin - wgp_ent[i].origin) > 520 && vlen(b.bot_enemy.origin - b.origin) > 190 && !(b.bot_enemy == b.bot_grudge && b.bot_grudgetime > time + 2))
			b.bot_enemy = world;
	}
};

void(entity b) WG_BotDecide =
{
	float mine = b.wg_team, theirs = 3 - b.wg_team, d;
	entity e;

	b.bot_next = time + 0.25 + random() * 0.15;
	b.bot_enemy = WG_BotFindEnemy(b);
	b.bot_direct = FALSE;

	if (wg_mode == WG_HOLD)
	{
		WG_BotHold(b);
		return;
	}
	if (wg_mode == WG_CTF)
	{
		if (b.wg_carry) // home with it, whoever is in the way
		{
			b.bot_goal = wg_flag_home[mine];
			d = b.bot_enemy ? vlen(b.bot_enemy.origin - b.origin) : 9999;
			if (d > 90)
				b.bot_enemy = world;
			if (wg_flag_state[mine] != 0 && vlen(b.origin - wg_flag_home[mine]) < 260) // can't score without our own: holds out at home
				b.bot_enemy = (d < 260) ? WG_BotFindEnemy(b) : world;
			return;
		}
		entity thief = (wg_flag_state[mine] == 1) ? WG_BotCarrier(mine) : world;
		entity mate = (wg_flag_state[theirs] == 1) ? WG_BotCarrier(theirs) : world;
		if (thief)
		{	// everybody goes for the thief, but one (or two, when he is near) stays with our own carrier
			float with = 0;
			if (mate && !b.bot_role)
				with = (WG_BotRank(b, mate.origin) < 1);
			if (!with)
			{
				b.bot_goal = thief.origin + thief.velocity * bound(0, vlen(thief.origin - b.origin) / 700, 1.2); // cuts him off
				if (vlen(thief.origin - b.origin) < 700)
				{
					if (WG_BotSees(b, thief))
						b.bot_enemy = thief;
				}
				if (b.bot_enemy && b.bot_enemy != thief)
					if (vlen(b.bot_enemy.origin - b.origin) > 130) // only stops for those who stand in the way
						b.bot_enemy = world;
				return;
			}
		}
		if (wg_flag_state[mine] == 2 && (b.bot_role || vlen(wg_flag[mine].origin - b.origin) < 900))
		{
			b.bot_goal = wg_flag[mine].origin;
			if (vlen(b.bot_goal - b.origin) < 260)
				b.bot_enemy = world;
			return;
		}
		if (b.bot_role)
		{
			d = vlen(b.origin - wg_flag_home[mine]);
			if (d > 700)
				b.bot_goal = wg_flag_home[mine];
			else if (vlen(b.bot_goal - b.origin) < 90 || vlen(b.bot_goal - wg_flag_home[mine]) > 560 || random() < 0.03)
			{
				b.bot_goal = wg_flag_home[mine] + [crandom() * 330, crandom() * 330, 0];
				d = WG_NavNearest(b.bot_goal); // the flag stands on something: a point of the net beside it, on the ground
				if (d >= 0)
					b.bot_goal = wgnav[d].origin - '0 0 24';
			}
			if (b.bot_enemy)
				if (vlen(b.bot_enemy.origin - wg_flag_home[mine]) > 1100)
					b.bot_enemy = world;
			return;
		}
		if (mate) // one of ours has it: beside and behind him, and at whoever comes near him
		{
			makevectors([0, mate.v_angle_y, 0]);
			d = WG_BotRank(b, mate.origin);
			b.bot_goal = mate.origin - v_forward * 70 + v_right * ((d % 2) ? 90 : -90);
			if (!WG_NavClear(mate.origin, b.bot_goal))
				b.bot_goal = mate.origin;
			if (b.bot_enemy)
				if (vlen(b.bot_enemy.origin - mate.origin) > 520 && vlen(b.bot_enemy.origin - b.origin) > 160)
					b.bot_enemy = world; // doesn't get drawn away from him
			return;
		}
		else
			b.bot_goal = wg_flag[theirs].origin;
		if (b.bot_enemy && wg_flag_state[theirs] != 1)
		{	// the two nearest to their flag run for it, the rest keep the others busy. A runner only fights who blocks the way
			if (WG_BotRank(b, wg_flag[theirs].origin) < 2)
			{
				d = vlen(b.bot_enemy.origin - b.origin);
				if (d > 75 || vlen(wg_flag[theirs].origin - b.origin) < 350)
				{
					b.bot_enemy = world;
					return;
				}
			}
		}
		if (b.bot_enemy)
			if (vlen(b.bot_enemy.origin - b.origin) > 420 && wg_flag_state[theirs] != 1 && !(b.bot_enemy == b.bot_grudge && b.bot_grudgetime > time))
				b.bot_enemy = world; // doesn't run after everybody it sees
		return;
	}

	if (b.bot_enemy)
	{
		b.bot_roam = 0;
		b.bot_goal = b.bot_enemy.origin; // where it goes if he dies before the next decision
		return;
	}
	if (!b.bot_roam || vlen(wgnav[max(0, b.bot_roam - 1)].origin - b.origin) < 160)
	{
		e = world;
		if (random() < 0.6) // towards somebody
		{
			for (e = world; (e = find(e, classname, "player")); )
				if (e != b && e.wg_in && e.health > 0 && random() < 0.3)
					break;
		}
		if (e)
			b.bot_roam = WG_NavNearest(e.origin) + 1;
		else
			b.bot_roam = floor(random() * (wgnav_count - 0.01)) + 1;
	}
	b.bot_goal = wgnav[max(0, b.bot_roam - 1)].origin;
};

// The next place to walk to on the way to goal
vector(entity b, vector goal) WG_BotSteerTo =
{
	float a, g, n, near = 999;
	vector d = goal - b.origin;

	if (vlen(d) < 380)
		if (WG_NavClear(b.origin, goal))
			return goal;
	if (!wgnav_count || b.bot_last > time)
		return goal;
	if (b.bot_node)
	{
		d = wgnav[b.bot_node - 1].origin - b.origin;
		d_z = 0;
		near = vlen(d);
		if (time < b.bot_nodetime && (near > 64 || b.bot_corner > time))
			return wgnav[b.bot_node - 1].origin;
	}
	a = (b.bot_node && time < b.bot_nodetime) ? b.bot_node - 1 : WG_NavNearest(b.origin);
	g = WG_NavNearest(goal);
	if (a == g && near <= 64 && a == b.bot_node - 1) // no point is nearer: the rest straight on. It used to walk round that point for ever when the goal stood on something
	{
		b.bot_last = time + 2.5;
		return goal;
	}
	n = WG_NavNext(a, g);
	if (!WG_NavClear(b.origin, wgnav[n].origin - '0 0 24'))
	{
		if (!b.bot_node || time >= b.bot_nodetime) // back on the net first, unless the one after can be reached straight away
			n = a;
		else if (near > 20) // round a corner: doesn't cut it
		{
			b.bot_corner = time + 0.2;
			return wgnav[a].origin;
		}
	}
	b.bot_node = n + 1;
	b.bot_nodetime = time + 3;
	return wgnav[n].origin;
};

float(float now, float want, float most) WG_TurnTo =
{
	float d = anglemod(want - now);
	if (d > 180)
		d -= 360;
	return anglemod(now + bound(-most, d, most));
};

void() WG_BotThink = // self, from PlayerPreThink
{
	entity e;
	vector to, d, ang;
	float dist, reach, yaw, fwd = 0, side = 0, dt = bound(0.01, frametime, 0.1), busy;

	self.movement = '0 0 0';
	self.button0 = self.button2 = self.button3 = 0;
	self.button4 = 0;
	self.sprinting = FALSE;
	if (!self.wg_in)
		return;

	if (self.deadflag != DEAD_NO || self.health <= 0)
	{
		self.bot_hit = self.bot_node = self.bot_plan = self.bot_bash = self.bot_flee = self.bot_grudgetime = 0;
		self.bot_potions = 2;
		self.bot_enemy = world;
		self.bot_fartime = time + 8; self.bot_far = 0; self.bot_detour = 0;
		if (time > self.respawn_finished + self.bot_skill)
		{
			PlayerSpawn(3);
			self.angles_x = 0;
		}
		return;
	}
	if (wg_phase != WGP_FIGHT)
	{
		self.bot_fartime = time + 8;
		return;
	}

	WG_BotHeat();
	if (time >= self.bot_next)
		WG_BotDecide(self);
	e = self.bot_enemy;
	if (e)
		if (e.health <= 0 || e.deadflag != DEAD_NO)
			e = self.bot_enemy = world;

	float wits = WG_BotWits(self);

	// hit and reeling: rolls out of it, as players do
	if (self.stagger_finished > time + 0.15 && self.stagger_finished != self.bot_reeling)
	{
		self.bot_reeling = self.stagger_finished;
		self.bot_hit = self.bot_plan = self.bot_bash = 0;
		if (random() < 0.45 * wits && self.stamina > 30)
		{
			self.bot_plan = BP_ROLL;
			self.bot_when = time + 0.12 + random() * 0.25 / wits;
		}
	}

	busy = (self.melee_finished > time || self.stagger_finished > time || self.dodge_finished > time || self.spellani_finished > time || self.cast_finished > time);
	reach = max(48, self.attack_length) + 18;

	if (self.stamina_spend_finished < time) // gets its breath back a little sooner than a player: it can't plan ahead as well
		self.stamina = min(100, self.stamina + 7 * dt * wits);

	if (e)
	{
		to = e.origin;
		d = to - self.origin;
		dist = vlen([d_x, d_y, 0]);
		if (dist > 420 || !WG_NavClear(self.origin, to))
			to = WG_BotSteerTo(self, to);
	}
	else
	{
		dist = 9999;
		to = WG_BotSteerTo(self, (self.bot_detour > time) ? self.bot_detourto : self.bot_goal);
	}

	// a lost fight: gets away once in a while, and drinks when nobody is near
	if (self.health < self.max_health * 0.4 && self.bot_potions > 0 && !busy)
	{
		if (self.potion_use_finished < time && self.bot_flee < time && WG_BotSafe(self))
		{
			self.bot_potions--;
			self.bot_flee = 0;
			self.healthpot_heal_rate = self.max_health * 0.01; // as the potion of a player (sv_items.qc)
			self.healthpot_heal_remaining += ceil(self.max_health * 0.25);
			self.potion_use_finished = time + 3;
			self.healthpot_finished = time + 3;
			self.healthpot_buff_finished = time + 6;
			self.anistate = ANISTATE_DRINK;
			pointparticles(PART_HEALTHPOTION, self.origin);
		}
		else if (e && dist < 260 && self.bot_flee < time - 6 && self.stamina > 45 && e.health > self.health && random() < 0.9 * dt)
			self.bot_flee = time + 2.2 + random() * 1.5;
	}
	if (self.bot_flee > time && e)
	{
		to = self.origin + normalize([self.origin_x - e.origin_x, self.origin_y - e.origin_y, 0]) * 200;
		if (!WG_NavClear(self.origin, to))
			self.bot_flee = 0;
	}

	// look: at the enemy when he is near, else where it is going
	float run = (self.bot_flee > time && e);
	d = ((e && dist < 420 && !run) ? e.origin + e.velocity * (self.bot_hit ? max(0, self.bot_hit - time) : 0.12) : to) - self.origin; // where he will be
	ang = vectoangles(d);
	yaw = WG_TurnTo(self.v_angle_y, ang_y, ((e && dist < 200) ? 430 * wits : 540) * dt);
	if (self.lockview_finished > time) // a swing holds the view. A player comes to it on his lock-on, so it may follow a little until it lands
		yaw = self.bot_hit ? WG_TurnTo(self.v_angle_y, ang_y, 140 * wits * dt) : self.v_angle_y;
	self.v_angle = [0, yaw, 0];

	// the running swing lands: the client of a player reports it at 40% of the clip
	if (self.bot_hit)
		if (time >= self.bot_hit)
		{
			self.bot_hit = 0;
			self.angles = [0, self.v_angle_y, 0];
			CSEv_DoAttack_Melee_v('0 0 0');
		}

	// walk
	makevectors([0, self.v_angle_y, 0]);
	d = to - self.origin;
	d_z = 0;
	d = normalize(d);
	if (e && dist < reach + 60 && !run)
	{
		if (time > self.bot_strafetime)
		{
			self.bot_strafetime = time + 0.5 + random();
			self.bot_strafe = floor(random() * 3) - 1;
		}
		d = d * ((dist < 34) ? -0.4 : (dist < reach * 0.62) ? 0.1 : 1) + v_right * self.bot_strafe * ((dist < reach) ? 0.55 : 0.3); // in his face, not at arm's length
	}
	else if (run || (self.stamina > 40 && dist > 150)) // a runner is out of breath when he gets there
		self.sprinting = TRUE;
	if (self.bot_aside > time)
		d = d * 0.3 + [d_y, -d_x, 0] * self.bot_asidedir;
	fwd = d * v_forward;
	side = d * v_right;
	self.movement = [fwd * 400, side * 400, 0];
	float there = FALSE; // where it wants to be: stands
	if (!e && wg_mode == WG_HOLD)
	{
		d = self.bot_goal - self.origin;
		if (vlen([d_x, d_y, 0]) < 40)
		{
			there = TRUE;
			self.movement = '0 0 0';
			self.sprinting = FALSE;
		}
	}

	// the flag stands on a block: up there, without waiting until it is stuck
	if (self.bot_last > time && !e && !busy && self.bot_goal_z > self.origin_z + 24 && time > self.bot_climb)
	{
		d = self.bot_goal - self.origin;
		if (vlen([d_x, d_y, 0]) < 180 && vlen([self.velocity_x, self.velocity_y, 0]) < 60)
		{
			self.bot_climb = time + 0.35;
			CSEv_PlayerJump();
		}
	}

	// standing still though it wants to go: round it, or over it
	if (time > self.bot_stucktime)
	{
		if (!busy && !there && vlen(self.origin - self.bot_stuckorg) < 40 && (!e || dist > reach + 60))
		{
			self.bot_aside = time + 0.7;
			self.bot_asidedir = (random() < 0.5) ? -1 : 1;
			self.bot_nodetime = 0;
			CSEv_PlayerJump();
		}
		self.bot_stuckorg = self.origin;
		self.bot_stucktime = time + 0.8;
	}
	// and not for long: another way, and when that doesn't help either it comes back as if it had fallen
	if (there || busy || vlen(self.origin - self.bot_farorg) > 130 || (e && dist < reach + 60) || vlen(self.origin - self.bot_goal) < 130)
	{
		if (vlen(self.origin - self.bot_farorg) > 400 || there)
			self.bot_far = 0;
		if (vlen(self.origin - self.bot_farorg) > 130 || !busy)
		{
			self.bot_farorg = self.origin;
			self.bot_fartime = time + 5;
		}
	}
	else if (time > self.bot_fartime)
	{
		self.bot_fartime = time + 5;
		self.bot_far++;
		self.bot_node = self.bot_posttime = self.bot_roam = 0;
		if (self.bot_far < 3)
		{
			self.bot_detour = time + 4;
			self.bot_detourto = wgnav[max(0, wgnav_link[max(0, WG_NavNearest(self.origin)) * WGNAV_LINKS + floor(random() * 2.99)] - 1)].origin;
		}
		else
		{
			dprint(sprintf("War Games: %s got stuck at %v\n", self.netname, self.origin));
			self.bot_far = 0;
			WG_FlagDrop(self);
			self.wg_fell = self.origin; WG_PlaceAtStart(self, FALSE);
			self.bot_farorg = self.origin;
			return;
		}
	}

	if (!e)
		return;
	d = e.origin - self.origin;
	d_z = 0;
	float facing = normalize(d) * v_forward;

	// He swings: once for each blow it makes up its mind, and then waits for the moment
	if (e.melee_finished > time && e.melee_finished != self.bot_seen && dist < 140)
	{
		self.bot_seen = e.melee_finished;
		makevectors([0, e.v_angle_y, 0]);
		if (normalize(d) * v_forward < -0.35) // at me
		{
			float lands = time + (e.melee_finished - time) * 0.4;
			float mind = random() / wits;
			self.bot_plan = 0;
			if (mind < 0.24 && self.blockvalue > 0 && self.stamina > 20)
			{
				self.bot_plan = BP_PARRY;
				self.bot_when = lands - 0.09 + crandom() * 0.09 / wits; // the window is 0.135 s long
			}
			else if (mind < 0.40 && self.stamina > 30)
			{
				self.bot_plan = BP_STEP;
				self.bot_when = lands - 0.22 + crandom() * 0.08;
			}
			else if (mind < 0.52 && self.blockvalue > 0 && self.stamina > 25)
			{
				self.bot_plan = BP_BLOCK;
				self.bot_when = time + 0.1;
			}
			else if (mind < 0.62 && self.stamina > 45)
			{
				self.bot_plan = BP_ROLL;
				self.bot_when = lands - 0.12;
			}
			self.bot_when = max(self.bot_when, time + 0.08); // nobody is quicker than that
		}
		makevectors([0, self.v_angle_y, 0]);
	}
	if (self.bot_plan && time >= self.bot_when)
	{
		float plan = self.bot_plan;
		self.bot_plan = 0;
		if (self.melee_finished < time && self.dodge_finished < time)
		{
			if (plan == BP_STEP || plan == BP_ROLL)
			{
				CSEv_PlayerDodge_f((plan == BP_STEP) ? 8 : (random() < 0.4) ? 3 : (random() < 0.5) ? 1 : 2);
				return;
			}
			if (self.stagger_finished < time)
				self.bot_guard = time + ((plan == BP_PARRY) ? 0.3 : 0.4 + random() * 0.4);
		}
	}
	if (self.bot_guard > time)
	{
		self.button4 = 1;
		return;
	}
	if (busy || run || self.potion_use_finished > time)
		return;

	// He hides behind his shield: the own shield goes into it
	if (self.bot_bash)
	{
		self.button4 = 1;
		if (time >= self.bot_bash)
		{
			self.bot_bash = 0;
			if (self.blocking)
				CSEv_User_StartAttack_();
		}
		return;
	}
	if (e.blocking && dist < 80 && facing > 0.8 && self.blockvalue > 0 && self.stamina > 30)
	{
		if (random() < 2.5 * wits * dt)
			self.bot_bash = time + 0.2;
	}

	if (self.spell_equipped == "Thorn" && dist > 150 && dist < 480 && self.mana >= 12 && time > self.bot_cast && facing > 0.95)
	{
		self.bot_cast = time + 2 + random() * 3;
		if (WG_BotSees(self, e))
			CSEv_DoAttack_Magic_v(vectoangles(e.origin + '0 0 30' - self.origin - '0 0 48'));
		return;
	}

	// The blow: right after a step aside it is a counter, at a run a lunge, and a man who reels or drinks gets no time to recover
	float counter = (self.stepdodge_counter >= time);
	float open_ = (e.stagger_finished > time || e.potion_use_finished > time || e.cast_finished > time);
	float lunge = (self.sprinting && dist < reach + 65 && self.stamina > 45);
	if ((dist < reach || (counter && dist < reach + 45) || lunge) && facing > 0.78 && self.stamina > 10 && fabs(e.origin_z - self.origin_z) < 70)
	{
		if (!counter && !open_ && random() > wits * dt * (lunge ? 5 : 12)) // a moment to react
			return;
		CSEv_User_StartAttack_();
		if (self.melee_finished > time)
			self.bot_hit = time + max(0.1, (self.melee_finished - time) * 0.4);
	}
};
