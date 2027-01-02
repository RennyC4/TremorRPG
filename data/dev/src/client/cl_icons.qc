//
// Item and spell icons (2026-12-07): inventory rows, magic rows and hotbar slots
//
// Every item and spell uses a 2D picture from gfx/icons/:
//   items:  gfx/icons/item_<name in lower case without spaces>.png    (item_unknown.png if it has none)
//   spells: gfx/icons/spell_<name in lower case without spaces>.png   (spell_unknown.png)
// "Spell - X" items (spells bought from NPCs, before they are learned) use the spell's picture.
// The pictures are made by dev/tools/icons/make_icons.py (python3 make_icons.py ../../../gfx/icons).
//
// (The first version rendered 3D models for items that have one; dropped the same day in favour of
// 2D pictures for everything. Backup: dev/src_backup_2026-12-07_icons3d/.)
//
// New item: add its key to ICON_ITEM_PICS and a picture to make_icons.py.
// New spell: add its key to ICON_SPELL_PICS and a picture to make_icons.py.
//

// Keys (lower case, no spaces) that have a picture in gfx/icons, each one between spaces
string ICON_ITEM_PICS = " pitbornhelmet pitbornshoulders pitbornarmor pitborngloves pitborngreaves pitbornboots reaperhelmet reapershoulders reaperarmor reapergloves reapergreaves reaperboots chestnuthorse greyhorse blackhorse ridinglesson masterridinglesson meadowbell mirewort stonethyme sunthistle frostleaf gravebloom meadowdraught runner'stea mirewortcure clearmindtea stoneskinbrew gatherer'sbrew emberwardpotion swiftfoottonic frostleafrestorative gravebloomelixir emberlashwhip ale honeymead elderwine dragonspirit nightsteelsword nightsteeldagger nightsteelwhip nightsteelmaul nightsteelbow nightsteelshield nightsteelarmor nightsteelhelmet nightsteelgreaves nightsteelshoulders nightsteelboots nightsteelgloves bloodforgedsword bloodforgeddagger bloodforgedwhip bloodforgedmaul bloodforgedbow bloodforgedshield bloodforgedarmor bloodforgedhelmet bloodforgedgreaves bloodforgedshoulders bloodforgedboots bloodforgedgloves redthread kindredring huntsmantally huntsmancape mereglass oathkeeperring stakewallshield porterring gatekeepermaul ninthchapter stitchedgloves minutehand lexxicrown mircalladagger bloodlinewhip capeofthecount signetofthecount heartofthenight firebeardmaul garlictonic holywater vialofblood anti-venom frayedwhip crackedmaul heartystew recipe-heartystew cinderfangsword hillbreakermaul starfallbow knuckleofgrumhold starofysmere cinderwingcape ravencape titanforgedcape barrowseal embergripring kragtooth heartoftheforge titanarmor titanhelmet titanbow titanshoulders titangreaves titanboots titangloves titanore titansword titandagger titanwhip titanmaul titanshield drownedsword drowneddagger drownedshield drownedmaul drownedwhip sunlesssword sunlessdagger sunlessshield sunlessmaul sunlesswhip tidebellring abbotrosary sunlesssignet eyeofazhar bandithood brokenbuckler brokensword copperore fishingrod fishstew flimsybuckler grilledfish hatchet healthpotion lantern lumber manapotion miningpick oldboot paddedarmor paddedboots paddedgloves paddedgreaves paddedshoulders paddedhelmet plainclothes recipe-fishstew recipe-grilledfish rustydagger scraparrow shortbow shortsword smallfish tatteredcape woolcape wolfpeltcape spidersilkcape drownedcape knightcape frostweavecape gravelordcape sunfirecape weddingband copperring anglercharm bonenecklace menderring wolffangnecklace scholarring clarityamulet fortunering duelistring marksmanring wardring wardingamulet windrunnerring emberring wardenpendant frostheartamulet sunfireamulet captainsignet woodclub ironore mithrilore sunstoneore hardwood elderwood frostpine rivertrout mirepike sunkenbass ironarmor irongreaves ironshoulders ironboots irongloves ironsword irondagger ironshield ironhelmet steelarmor steelgreaves steelshoulders steelboots steelgloves steelsword steeldagger steelshield steelhelmet longbow mithrilarmor mithrilgreaves mithrilshoulders mithrilboots mithrilgloves mithrilshield mithrilsword mithrildagger mithrilbow mithrilhelmet sunstonearmor sunstonegreaves sunstoneshoulders sunstoneboots sunstonegloves sunstoneshield sunstonesword sunstonedagger sunstonebow sunstonehelmet aetherarmor aethergreaves aethershoulders aetherboots aethergloves aethershield aethersword aetherdagger aetherbow aetherhelmet tincan seaweed brokenbottle driftwood rustyhook soggyledger tarnishedlocket sunkencoinpouch grilledtrout pikestew bassfeast recipe-grilledtrout recipe-pikestew recipe-bassfeast skyhallbanquet recipe-skyhallbanquet leatherwhip ironwhip steelwhip mithrilwhip sunstonewhip oakmaul ironmaul steelmaul mithrilmaul sunstonemaul ";
string ICON_SPELL_PICS = " bloodfever nightborn sunscorch thorn lightheal levitate fireball rain light'sgrace poison auraofmight auraofwisdom auraoflife auraofstone auraofkings aegisofdawn transport berserk1 berserk2 berserk3 berserk4 ";

// "Health Potion" -> "healthpotion"
string(string name) Icon_Key =
{
	return strtolower(string_remove_spaces(name));
};

// Ascendant icons are the Reaper/Bloodforged pictures recoloured at draw time
// (Icon_Tint) until Claude replaces the set; no new PNGs to precache.
vector(string key) Icon_Tint =
{
	if (substring(key, 0, 9) == "ascendant")
		return '1.35 0.5 0.55';
	if (substring(key, 0, 6) == "harrow")
		return '1.3 0.85 0.55';
	return '1 1 1';
};

string(string key) Icon_ItemPic =
{
	if (substring(key, 0, 9) == "ascendant")
	{
		string piece = substring(key, 9, -1);
		if (piece == "cape")
			key = "capeofthecount";
		else if (piece == "dagger" || piece == "sword" || piece == "bow" || piece == "whip" || piece == "maul" || piece == "shield")
			key = strcat("bloodforged", piece);
		else
			key = strcat("reaper", piece);
	}
	if (substring(key, 0, 6) == "harrow") // Harrow icons are the Nightsteel pictures recoloured at draw time (Icon_Tint)
		key = strcat("nightsteel", substring(key, 6, -1));
	// Name-derived keys for the pike/bass dishes are longer than their picture files
	if (key == "mirepikestew")
		key = "pikestew";
	if (key == "sunkenbassfeast")
		key = "bassfeast";
	if (key == "recipe-mirepikestew")
		key = "recipe-pikestew";
	if (key == "recipe-sunkenbassfeast")
		key = "recipe-bassfeast";
	if (strstrofs(ICON_ITEM_PICS, strcat(" ", key, " "), 0) != -1)
		return strcat("gfx/icons/item_", key, ".png");
	return "gfx/icons/item_unknown.png";
};

string(string key) Icon_SpellPic =
{
	if (strstrofs(ICON_SPELL_PICS, strcat(" ", key, " "), 0) != -1)
		return strcat("gfx/icons/spell_", key, ".png");
	return "gfx/icons/spell_unknown.png";
};

// Load every icon now (CSQC_WorldLoaded), so they don't pop in the first time a screen opens
void() Icons_Precache =
{
	float n;
	float i;

	n = tokenize(ICON_ITEM_PICS);
	for (i = 0; i < n; i++)
		precache_pic(Icon_ItemPic(argv(i)));

	n = tokenize(ICON_SPELL_PICS);
	for (i = 0; i < n; i++)
		precache_pic(Icon_SpellPic(argv(i)));

	precache_pic("gfx/icons/item_unknown.png");
	precache_pic("gfx/icons/spell_unknown.png");
};

//
// Draw the icon of an item (is_spell FALSE) or a spell into pos / size, in screen coordinates.
// 'name' is the item or spell name as the server sends it ("Health Potion", "Thorn", "Spell - Thorn").
//
void(vector pos, vector size, string name, float is_spell) Icon_Draw =
{
	if (name == "")
		return;

	if (substring(name, 0, 8) == "Spell - ")
	{
		is_spell = TRUE;
		name = Hotbar_SpellName(name);
	}

	string key = Icon_Key(name);

	if (is_spell)
		drawpic(pos, Icon_SpellPic(key), size, '1 1 1', 1, 0);
	else
		drawpic(pos, Icon_ItemPic(key), size, Icon_Tint(key), 1, 0);
};
