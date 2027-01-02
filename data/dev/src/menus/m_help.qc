//
// Help (main menu > Help), included by m_menu.qc
//
// Pages are plain text, one line per paragraph, wrapped to the window by Help_Build:
//   "# Title"   gold heading        "- text"   bullet        ""   half a line of space
//   {command}   the key bound to that console command right now, or the controller button while a pad is in use
// Keep numbers out unless the player needs them: they go stale when the balance changes.
//

#define HELP_LINES 220
#define HELP_LINE_H 11

string help_line[HELP_LINES];
float help_kind[HELP_LINES];	// 0 text, 1 heading, 2 first line of a bullet, 3 rest of a bullet, 4 space
float help_lines;
float help_page;
var float help_built_page = -1; // ("var": assigned at run time)
float help_built_pad;
float help_built_width;
float help_next_build;
vector help_scroll;

string help_pages[] = {
	"First Steps",
	"Controls",
	"Fighting",
	"Your Hero",
	"Magic",
	"Trades",
	"The World",
	"Dungeons",
	"Other Players",
	"Tips"
};

string help_first[] = {
	"# Welcome to Tremor",
	"You start in Elderfen with a broken sword, a broken buckler and a lot of work to do. This is a good first hour:",
	"",
	"# 1. Pick up the starter quests",
	"People with a ! over their head have a quest for you. Walk up and press {+button3}. Halvar (wood), Keldran (fishing, mining) and Chadvar (the bank) teach the basics and pay well for level 1. Toliver sends you round the town.",
	"",
	"# 2. Get better gear",
	"Spend your first gold at Keldran's shop: a Short Sword, then armor, one piece at a time. Hover an item to see if it beats what you wear.",
	"",
	"# 3. Fight close to town",
	"Bandits near Elderfen are the right first enemy, and Sarzac pays for them. Lead them away from their friends and fight one at a time.",
	"",
	"# 4. Rest at a bonfire",
	"Press {+button3} next to a bonfire to sit down. It heals you, it is where you spend skill points and cook, and you wake up there if you die.",
	"",
	"# 5. Keep your gold in the bank",
	"Dying costs a quarter of the gold you carry, and nothing else. Gold in the bank is safe."
};

string help_controls[] = {
	"# Moving",
	"- Move: {+forward} {+moveleft} {+back} {+moveright}",
	"- Jump: {+t_jump} standing still or moving forward",
	"- Dodge: {+t_jump} while moving sideways or back",
	"- Sprint: {+sprint}     Sneak: {toggle_crouch}",
	"- Climb: jump at a wall and hold forward and {+t_jump}",
	"",
	"# Fighting",
	"- Attack: {t_attack}     Block: hold {+button4}",
	"- Lock on: {target}     Next target: {targetcycle}",
	"- Cast the readied spell: {cast}",
	"- Hotbar: {hotbar 1} {hotbar 2} {hotbar 3} {hotbar 4} and so on. Drag items and spells onto it.",
	"- Second hotbar row: {hotbar 11} {hotbar 12} {hotbar 13} and so on. Empty slots stay hidden.",
	"",
	"# Everything else",
	"- Talk, open, pick up, rest: {+button3}",
	"- Inventory: {show_inventory}     Skills: {show_character}",
	"- Magic: {show_magic}     Quest log: {show_questlog}",
	"- Social (friends, party, guild): {show_social}",
	"- World map: {show_map}, or click the compass",
	"- Mouse cursor on or off: {toggle_cursor}",
	"- First or third person: {toggle_camera}",
	"- Chat: {chat_open}     Player list: {+showscores}",
	"",
	"Change any key in Settings. Controllers work too: press any button on it once, then see Settings > Controller."
};

string help_fight[] = {
	"# Stamina decides fights",
	"Attacking, blocking, dodging and sprinting all use the green bar. Run dry and you can't defend yourself. Stop swinging for a moment and it comes back.",
	"",
	"# Defending",
	"- Block: a raised shield takes damage off hits from the front. It costs stamina.",
	"- Parry: raise the shield just before the blow lands. Hard to time, but it beats everything, even a maul.",
	"- Dodge: step out of the way. It also cancels a spell you are casting.",
	"- Shield bash: attack while blocking to stagger an enemy.",
	"",
	"# Weapons",
	"- Swords cut through everyone in front of you. Best against groups.",
	"- Daggers are quick, and deal a lot more from behind.",
	"- Clubs hit hard and can stagger.",
	"- Whips are quick and reach far.",
	"- Mauls need both hands and are slow. The slam hits everyone near it and breaks a raised shield.",
	"- Bows go in the off hand, with arrows in the main hand.",
	"",
	"# In combat",
	"Health and mana come back at half speed. You can carry two health and two mana potions at first. Drink early: they work over time, and a dodge stops them."
};

string help_hero[] = {
	"# Levels",
	"Quests and monsters give experience. Each level adds health, mana and 15 skill points. Monsters far below your level give very little, so move on when it gets easy.",
	"",
	"# Skill points",
	"Sit at a bonfire, open Skills ({show_character}) and spend them. Pick one kind of weapon and stay with it for a while:",
	"- Slash: swords. Pierce: daggers and whips. Bash: clubs and mauls. Archery: bows.",
	"- Endurance makes attacks, blocks and dodges cheaper. Good for everyone.",
	"- Health Regen and Mana Regen: less waiting between fights.",
	"- Backstab, for anyone with a dagger.",
	"- Haggle: better prices. Climb, Swim, Acrobatics: getting around.",
	"A skill can't go much higher than your level allows, so you will spread out over time.",
	"",
	"# Gear",
	"Weapons and armor come in tiers: Iron, Steel, Mithril, Sunstone, Titan, Aether. Better pieces need a higher level. Armor, helmet, shoulders, gloves, greaves and boots all add up. Rings and necklaces give special bonuses, and wearing two of the same ring counts once.",
	"",
	"# Renown",
	"At level 100 you can start over at level 1 in return for skill points that are worth more, forever, and experience that comes faster every time."
};

string help_magic[] = {
	"# Learning spells",
	"Sarzac in Elderfen sells scrolls. Use a scroll from your bags to learn it, open Magic ({show_magic}) to ready a spell, then press {cast}.",
	"Jumping or dodging cancels a spell before it is done.",
	"",
	"# Three schools",
	"- Offensive: Thorn is cheap and good to start with. Fireball is slow, but explodes and burns.",
	"- Defensive: Light Heal for yourself, Light's Grace for a friend.",
	"- Neutral: auras that strengthen you and your party for minutes, and Aegis of Dawn, a ward that soaks up damage. The Neutral Magic skill makes them last longer.",
	"- Transport (Neutral, level 16) takes you back to town, or to the last bonfire you rested at. It is a long cast: moving or being hurt stops it. You can use it every 10 minutes, but not in combat.",
	"",
	"# Mana",
	"The blue bar comes back slowly, and at half speed in combat. Mana potions, the Mana Regen skill, the Aura of Wisdom and some jewelry help."
};

string help_trades[] = {
	"Trades get better by doing them. They never cost skill points.",
	"",
	"# Wood cutting",
	"Hold a Hatchet and hit trees. Halvar buys the wood. Hardwood, Frostpine and Elderwood need more skill.",
	"",
	"# Mining",
	"Hold a Mining Pick and hit ore. Start with copper, in the Elderfen Mines or in rocky places. Iron takes 40 Mining, Mithril 80, Sunstone 150 and Titan 200. Tools wear out, so carry a spare.",
	"",
	"# Fishing",
	"Hold a Fishing Rod, face the water where fish swim and attack to cast. Attack again to reel in.",
	"",
	"# Cooking",
	"Learn recipes from the cards that restaurants sell. Sit at a bonfire to cook. A good meal strengthens you for a while, so eat before a hard fight.",
	"",
	"# Smithing",
	"Every town has a forge. Bring ore and wood to make weapons and armor, often for less than the shops ask. Titan armor is only made, never sold.",
	"",
	"# Herbalism",
	"Walk up to a herb and press the use button, no tool needed. Meadowbell grows around Elderfen, Mirewort (15) in the eastern marshes, Stonethyme (35) in the Verdant Highlands, Sunthistle (60) in the desert, Frostleaf (90) in Frostfall, Gravebloom (120) on the Greymoor and in the Duskmarch.",
	"Brew potions at an alchemy table. Hazel's stands behind Keldran's store in Elderfen, the other towns have one too. One herbal potion works at a time, there is a short wait before the next one, and you can carry 3 of each.",
	"",
	"# Horses",
	"Harlan keeps a stable outside the north gate of Elderfen. At level 20 he has work for you, and a horse at the end of it. To ride it you need a Riding Lesson, he sells them. At level 40 there is a second one that makes every horse faster, and at level 45 there is a horse nobody else can ride.",
	"Use the horse in your inventory or on your hotbar to mount. It runs faster than you can sprint and costs no stamina. Attacking, casting, blocking, dodging and crouching get you off, and so does getting hurt. You can only ride outdoors, and not in combat.",
	"",
	"# Selling",
	"Talk to a merchant to sell what you don't need. The Haggle skill gets you better prices."
};

string help_world[] = {
	"# Where to go",
	"- Elderfen, level 1 and up: the first town, with bandits and wolves around it.",
	"- Elderfen Mines, about level 8: goblins, ore and the first dungeon.",
	"- Sunken Reach and Mire Coast, about 17 to 24: spiders and the drowned.",
	"- Verdant Highlands, about 16 to 22: wide hills and wolves.",
	"- Frostfall and the town of Frosthaven, about 23 to 32: skeletons and the cold north.",
	"- Dunewatch and the Sunscar Waste, about 24 to 30: the desert.",
	"- The Greymoor, about 41 to 49: wolves, reavers and barrows on the moor north of the lake, past the last bonfire.",
	"- Cinder Reach, about 50 to 58: burning country at the foot of the Titan Spine, east of Stillmere. The only place with Titan Ore.",
	"- Aetherion, level 60: a city in the sky with the best gear in any shop. The way up is south-east of Elderfen.",
	"- Borgo Pass and the Duskmarch, about 60 to 95: a country in the far east where it is always night. A wall of thorns closes the pass. Quazzon in Elderfen knows more, and his story begins long before level 60.",
	"- Harrow, in the Duskmarch: the last village. There is an inn with a bonfire, a smith, a doctor and a church. Rest there before you go on.",
	"",
	"# Finding your way",
	"Follow the roads and read the signs. The compass shows north, and your coordinates are under it. Your quest log says who sent you and what is left to do.",
	"",
	"# Potion shards",
	"Glowing crystals are hidden in ten places. A teal Vessel Shard lets you carry one more of each potion, a violet Essence Shard makes them stronger. Look near stone circles, obelisks, ruins, caves and mountain tops.",
	"",
	"# Day and night",
	"Nights are dark outside the towns. Buy a Lantern and put it on your hotbar.",
	"",
	"# The Blood Fever",
	"From level 20 on, a vampire's bite can give you the Blood Fever. A Garlic Tonic or a prayer at a shrine cures it, as long as you are quick.",
	"If you wait too long you become one of the Nightborn: strong at night, weak by day, burned by the sun, and thirsty. It can be undone. Ask Quazzon or Doctor Weir.",
	"",
	"# Towns are safe",
	"Guards fight any monster that follows you in. If you are in trouble, run to them."
};

string help_dungeons[] = {
	"Dungeons have more and tougher monsters than the land around them, and better loot.",
	"",
	"# The dungeons",
	"- Elderfen Mines, level 8 to 12. Small, and fine alone.",
	"- The Drowned Crypt, level 20 to 28. Under the ruined chapel in the Sunken Reach. Ask Omar in Dunewatch about the bell.",
	"- Tomb of the Sun King, level 33 to 41. In the dunes west of Dunewatch. Ask Sef about his couriers.",
	"- The Titan's Forge, level 50 to 60. Behind an iron gate in the Cinder Reach. Ask Keldran about the warm wind. Keep out of the lava: it burns until you are out, and a little longer.",
	"- Castle Dracula, level 95 and up. Follow the cliff road from the Duskmarch to the broken gate. Bring friends, food and full bottles, read what lies about, and rest at every fire you find.",
	"",
	"# How they work",
	"- In the Crypt, the Tomb and the Forge, a sealed gate guards the last boss. It opens when both of the lesser bosses are dead.",
	"- The last boss calls the dead for help when it is hurt. Deal with the helpers first, or finish the boss quickly.",
	"- Open the chests: some of the best things are in them.",
	"- Behind the last boss is a way back to the entrance.",
	"",
	"# Before you go in",
	"Rest at a bonfire, eat something, bring potions and a lantern, and take friends. Boss weapons are found nowhere else."
};

string help_players[] = {
	"# Chat",
	"Press {chat_open} and type. Start with one of these to pick who hears it:",
	"- /s say, /y yell, /1 everyone on this map",
	"- /p party, /g guild, /w Name whisper, /r reply",
	"- /help lists all commands",
	"",
	"# Party",
	"Type /party invite Name, or use the Social window. Up to five players share experience and gold when they fight near each other, with a small bonus for every extra member.",
	"",
	"# Guilds",
	"A guild has its own chat and a shared bank. See the Social window.",
	"",
	"# Fighting other players",
	"PvP is your choice: the PvP button is at the edge of the screen, by the clock. Attacking a player marks you too. Dying to a player costs extra gold, and logging out in the middle of a fight counts as dying.",
	"",
	"# Stuck?",
	"Type /stuck if you can't move. It works once every 30 minutes, and not in combat."
};

string help_tips[] = {
	"- Fight one enemy at a time. Three weak ones are worse than one strong one.",
	"- Don't hold the attack button. Hit, step back, let your stamina fill, hit again.",
	"- A ? where an enemy's level should be means it is at least six levels above you. Leave it alone.",
	"- Rest at every new bonfire you find. It becomes the place where you wake up.",
	"- Bank your gold before you try something dangerous.",
	"- Put health potions on the hotbar before you need them.",
	"- Always carry a few quests. They pay more than hunting alone.",
	"- Some quests can be done again after a while. They are good steady income.",
	"- Keep your ore and wood: the forge turns them into better gear.",
	"- Spiders in the marsh are poisonous. An Anti-Venom or a rest at a bonfire cures it.",
	"- Archers and casters first, or put a wall between you and them.",
	"- If an enemy raises its shield, walk round it, bash it, or bring a maul.",
	"- Can't get up a hill? Most walls can be climbed.",
	"- Slow game? Lower Draw Distance, Grass Distance or Render Scale in Settings."
};

// Friendlier than the engine's key names
string(string k) Help_KeyName =
{
	switch (k)
	{
		case "MOUSE1": return "Left Mouse";
		case "MOUSE2": return "Right Mouse";
		case "MOUSE3": return "Middle Mouse";
		case "MWHEELUP": case "MWHEELDOWN": return "Mouse Wheel";
		case "LSHIFT": return "Shift";
		case "SPACE": return "Space";
		case "ENTER": return "Enter";
		case "CTRL": case "LCTRL": return "Ctrl";
		case "TAB": return "Tab";
		case "GP_A": return "A";
		case "GP_B": return "B";
		case "GP_X": return "X";
		case "GP_Y": return "Y";
		case "GP_LSHOULDER": return "LB";
		case "GP_RSHOULDER": return "RB";
		case "GP_LTRIGGER": return "LT";
		case "GP_RTRIGGER": return "RT";
		case "GP_LTHUMB": return "Left Stick Click";
		case "GP_RTHUMB": return "Right Stick Click";
		case "GP_VIEW": case "GP_BACK": return "View";
		case "GP_MENU": case "GP_START": return "Menu";
		case "GP_DPAD_UP": return "D-pad Up";
		case "GP_DPAD_DOWN": return "D-pad Down";
		case "GP_DPAD_LEFT": return "D-pad Left";
		case "GP_DPAD_RIGHT": return "D-pad Right";
	}
	return (strlen(k) == 1) ? strtoupper(k) : k;
};

// The key for a command on the device in use. Pad buttons that work by holding LT aren't binds (cl_gamepad.qc)
string(string cmd) Help_Key =
{
	if (pad_active)
	{
		switch (cmd)
		{
			case "+forward": return "Left Stick";
			case "+moveleft": case "+back": case "+moveright": return "";
			case "show_inventory": return "LT + A";
			case "show_character": return "LT + B";
			case "show_magic": return "LT + X";
			case "show_questlog": return "LT + Y";
			case "show_social": return "LT + Menu";
			case "toggle_crouch": return "LT + Left Stick Click";
			case "chat_open": return "LT + View";
			case "+showscores": return "Tab";
		}
	}
	float n = tokenize(findkeysforcommandex(cmd));
	for (float i = 0; i < n; i++)
	{
		string k = strtoupper(argv(i));
		if ((substring(k, 0, 3) == "GP_") == (pad_active != 0))
			return Help_KeyName(k);
	}
	return pad_active ? "(keyboard)" : "(no key)";
};

string(string s) Help_FillKeys =
{
	float a, b, guard = 0;
	while ((a = strstrofs(s, "{", 0)) >= 0 && guard < 12)
	{
		b = strstrofs(s, "}", a);
		if (b < 0)
			break;
		string key = Help_Key(substring(s, a + 1, b - a - 1));
		if (key != "")
			key = strcat("^3", key, "^7");
		s = strcat(substring(s, 0, a), key, substring(s, b + 1, -1));
		guard++;
	}
	return s;
};

void(string s, float kind) Help_AddLine =
{
	if (help_lines >= HELP_LINES)
		return;
	help_line[help_lines] = s;
	help_kind[help_lines] = kind;
	help_lines++;
};

// Wrap one paragraph to maxw, measured with the menu's font
void(string s, float maxw) Help_AddText =
{
	float kind = 0;
	if (s == "")
	{
		Help_AddLine(" ", 4);
		return;
	}
	if (substring(s, 0, 2) == "# ")
	{
		Help_AddLine(substring(s, 2, -1), 1);
		return;
	}
	if (substring(s, 0, 2) == "- ")
	{
		kind = 2;
		s = substring(s, 2, -1);
		maxw -= 10;
	}
	s = Help_FillKeys(s);

	string out = "";
	float start = 0;
	float len = strlen(s);
	while (start <= len)
	{
		float sp = strstrofs(s, " ", start);
		if (sp < 0)
			sp = len;
		string word = substring(s, start, sp - start);
		string try = (out == "") ? word : strcat(out, " ", word);
		if (out != "" && stringwidth(try, TRUE, MENU_TEXT_SMALL) > maxw)
		{
			Help_AddLine(out, kind);
			if (kind == 2)
				kind = 3;
			out = word;
		}
		else
			out = try;
		start = sp + 1;
	}
	if (out != "")
		Help_AddLine(out, kind);
};

#define HELP_ADD(arr) for (i = 0; i < arr.length; i++) Help_AddText(arr[i], maxw)

void(float maxw) Help_Build =
{
	int i;
	help_lines = 0;
	switch (help_page)
	{
		case 0: HELP_ADD(help_first); break;
		case 1: HELP_ADD(help_controls); break;
		case 2: HELP_ADD(help_fight); break;
		case 3: HELP_ADD(help_hero); break;
		case 4: HELP_ADD(help_magic); break;
		case 5: HELP_ADD(help_trades); break;
		case 6: HELP_ADD(help_world); break;
		case 7: HELP_ADD(help_dungeons); break;
		case 8: HELP_ADD(help_players); break;
		default: HELP_ADD(help_tips); break;
	}
	help_built_page = help_page;
	help_built_pad = pad_active;
	help_built_width = maxw;
	help_next_build = time + 2; // a key bound in Settings meanwhile shows up
};

void() help_menu =
{
	vector realsize = getproperty(VF_SCREENVSIZE);
	vector size = [min(440, realsize_x - 8), min(330, realsize_y - 8)];
	vector view, pos;
	float tabw = 92;
	float i;

	sui_pic([0,0], [realsize_x, realsize_y], "textures/background.jpg", '0.5 0.5 0.5', 1, 0);

	sui_push_frame([0, 0], size);
	sui_fill([0, 0], size, MENU_BG, 0.85, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_START]);
	sui_text([0, 5], MENU_TEXT_MEDIUM, "Help", MENU_TEXT_1, 1, 0);
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	// Page buttons on the left
	float step = min(24, (size_y - 28 - 34) / help_pages.length);
	for (i = 0; i < help_pages.length; i++)
	{
		pos = [8, 28 + i * step];
		if (my_button(strcat("hlp_p", ftos(i)), pos, [tabw, step - 4], help_pages[i]) && help_page != i)
		{
			help_page = i;
			help_scroll = '0 0 0';
		}
		if (help_page == i)
		{
			sui_fill(pos, [tabw, step - 4], MENU_HIGHLIGHT, 0.18, 0);
			sui_fill(pos, [2, step - 4], '1 0.8 0.35', 1, 0);
		}
	}

	// The page. LT / RT and the wheel scroll it
	view = [size_x - tabw - 24, size_y - 36];
	if (help_built_page != help_page || help_built_pad != pad_active || help_built_width != view_x - 20 || time >= help_next_build)
		Help_Build(view_x - 20);

	sui_fill([tabw + 16, 28], view, MENU_BG_DARK, 0.75, 0);
	sui_list_view_begin("hlp_text", [tabw + 16, 28], view, [view_x - 8, HELP_LINE_H], help_lines + 1, help_scroll, [0, 6]);
	vector lp = '0 0 0';
	for (i = sui_list_item(lp); i > -1; i = sui_list_item(lp))
	{
		if (i >= help_lines)
			continue; // room below the last line
		if (help_kind[i] == 1)
			sui_text(lp + [6, 3], MENU_TEXT_SMALL, help_line[i], '1 0.8 0.35', 1, 0);
		else if (help_kind[i] == 2 || help_kind[i] == 3)
		{
			if (help_kind[i] == 2)
				sui_fill(lp + [8, 6], [2, 2], '1 0.8 0.35', 0.9, 0);
			sui_text(lp + [16, 3], MENU_TEXT_SMALL, help_line[i], MENU_TEXT_1, 1, 0);
		}
		else if (help_kind[i] == 0)
			sui_text(lp + [6, 3], MENU_TEXT_SMALL, help_line[i], MENU_TEXT_1, 1, 0);
	}
	sui_list_view_end();

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	my_button("hlp_back", [8, -8], [tabw, 20], "Back") ? current_menu = MENU_MAIN : 0;

	sui_set_default_kb_focus("hlp_p0");
	if (sui_listen_back())
		current_menu = MENU_MAIN;

	sui_pop_frame();
};
