//
//	Area Load - Keeping things organized, these are called from worldspawn();
//

string(string filename) ReadFileToString =
{
    string line;
    string data = "";

    float f = fopen(filename, FILE_READ);

    if (f < 0)
    {
        dprint(strcat("Failed to open ", filename, "\n"));
        return "";
    }

    while (1)
    {
        line = fgets(f);

        if (!line)
            break;

        data = strcat(data, line, "\n");
    }

    fclose(f);
    return data;
};

void(string filename) LoadEntityFile =
{
    string data;
    float pos;

    entity oself = self; // restored at the end: the spawn functions run with self = the new entity
    data = ReadFileToString(filename);

    if (!data)
    {
        dprint(strcat("No entity file: ", filename, "\n"));
        return;
    }

    pos = 0;

    while (pos < strlen(data))
    {
        entity e;
        float next;

        e = spawn();

        next = parseentitydata(e, data, pos);

        if (next <= pos)
        {
            removeinstant(e);
            break;
        }

        pos = next;

        if (!e.classname)
        {
            removeinstant(e);
            continue;
        }

        if (!isfunction(e.classname))
        {
            dprint(strcat("Unknown entity classname: ", e.classname, "\n"));
            removeinstant(e);
            continue;
        }

        self = e;
        callfunction(e.classname);
        self = oself;
    }
    self = oself;
};

void() LoadArea_Elderfen =
{
	LoadEntityFile("area_ents/elderfen/structs.ent"); // structures
	LoadEntityFile("area_ents/elderfen/trees.ent"); // trees
	LoadEntityFile("area_ents/elderfen/monsters.ent"); // monsters
	LoadEntityFile("area_ents/elderfen/mining.ent"); // mining nodes
	LoadEntityFile("area_ents/elderfen/fish.ent"); // fishing nodes
	LoadEntityFile("area_ents/elderfen/decor.ent"); // world decor
	LoadEntityFile("area_ents/elderfen/bonfires.ent"); // bonfires
};

// Dungeons are self-contained Quake maps: all their entities live inside the
// .map, no external entity loading. The Elderfen .ent files are overworld-only
// and must never load in a dungeon (they used to load on every map, spawning
// overworld trees / nodes / bonfires / bandits at void coordinates inside the
// mines).
//
// This is an ALLOWLIST, not a denylist: only the Elderfen overworld loads
// elderfen/*.ent, every other map (mines today, any future dungeon BSP)
// loads nothing external, with no gate edit needed when a dungeon is added.
//
// What the overworld is called at runtime, per the node-routing work
// (sv_stuck.qc / sv_triggers.qc / m_menu.qc): the heightmap announces its
// filename, so the cluster node (dedicated +mapcluster and the singleplayer
// menu button alike) is "world.hmp"; a .bsp announces its bare name
// ("mines"). A bare "world" also occurs (old saves, a dev `map world`), and
// is already treated as the overworld everywhere else (Stk_NormMap maps
// "world" -> "world.hmp"). So: normalize mapname (lowercase, drop any
// directory prefix, drop a trailing .hmp/.bsp) and allow exactly "world".
// Belt and braces, also allow when world.model ends in "world.hmp" - the
// same suffix test cl_grass.qc / cl_rocks.qc use client-side - in case
// mapname ever reports some other form on the overworld node. Neither test
// can fire in a dungeon: its mapname is its own bare name and its
// world.model is not the Elderfen heightmap.
void() Placed_Load; // sv_placed.qc, compiled after this file

float() Area_IsOverworld =
{
	string m;
	string mdl;
	float n;
	float i;
	float overworld;

	overworld = 0;
	m = strtolower(mapname);
	// drop any directory prefix ("maps/world.hmp" -> "world.hmp"): slice
	// once, after the last '/', so indices stay valid while scanning
	n = strlen(m);
	for (i = 0; i < n; i++)
	{
		if (substring(m, i, 1) == "/")
			overworld = i + 1; // reuse as "basename starts here" for now
	}
	if (overworld > 0)
		m = substring(m, overworld, n - overworld);
	// drop a trailing .hmp / .bsp ("world.hmp" -> "world", "world" stays)
	n = strlen(m);
	if (n > 4)
	{
		if (substring(m, n - 4, 4) == ".hmp" || substring(m, n - 4, 4) == ".bsp")
			m = substring(m, 0, n - 4);
	}

	overworld = (m == "world");
	if (!overworld)
	{
		mdl = strtolower(world.model);
		n = strlen(mdl);
		if (n >= 9)
			overworld = (substring(mdl, n - 9, 9) == "world.hmp");
	}
	return overworld;
};

void() LoadArea_ForMap =
{
	if (Area_IsOverworld())
	{
		dprint(strcat("LoadArea: elderfen spawns for map ", mapname, " (", world.model, ")\n"));
		LoadArea_Elderfen();
		Placed_Load(); // CSAddon live placements, after repo ents (sv_placed.qc)
	}
	else
		dprint(strcat("LoadArea: not the overworld, no external spawns for ", mapname, " (", world.model, ")\n"));
};