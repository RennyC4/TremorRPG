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
// mines). The mines map (data/maps/mines.bsp, cluster name "mines" - see
// sv_stuck.qc) loads no external spawns at all; every other map (the
// overworld is world.hmp) keeps the Elderfen behaviour unchanged. Future
// dungeon maps need adding to this gate (or invert it once the overworld
// mapname is confirmed in game via the dprint below).
void() LoadArea_ForMap =
{
	if (strstrofs(strtolower(mapname), "mines", 0) >= 0)
		dprint(strcat("LoadArea: dungeon map, no external spawns for ", mapname, "\n"));
	else
	{
		dprint(strcat("LoadArea: elderfen spawns for map ", mapname, "\n"));
		LoadArea_Elderfen();
	}
};