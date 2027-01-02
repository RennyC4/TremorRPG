//
//	Area Load - Keeping things organized, these are called from worldspawn();
//

string(string filename) ReadFileToString =
{
    // Whole-file memalloc+fread, NOT strcat(fgets) line by line:
    // structs.ent spawns stopped after the vista_arch 4600 entry
    // (~byte 1900 of 3552) on Jeremy's server 2026-12-23, dropping
    // Dunewatch/Frosthaven/windmill/Aetherion/pads, while his seed
    // file on disk was current. Whether the truncation was strcat/
    // tempstring limits in his engine build or a stale shadow file,
    // reading the raw bytes in one fread removes the whole class and
    // is far faster for trees.ent (460KB) / monsters.ent (326KB).
    // The [area] byte-count print in LoadEntityFile shows exactly
    // how many bytes were read vs the seed file size.
    filestream fh;
    __variant *buf;
    int size, readlen;
    string data;

    fh = fopen(filename, FILE_READ);
    if (fh < 0)
    {
        dprint(strcat("Failed to open ", filename, "\n"));
        return "";
    }
    size = fsize(fh);
    if (size <= 0)
    {
        fclose(fh);
        return "";
    }
    buf = memalloc(size + 1);
    if (!buf)
    {
        fclose(fh);
        print(sprintf("[area] memalloc failed reading %s (%i bytes)\n", filename, size));
        return "";
    }
    memfill8(buf, 0, size + 1);
    readlen = fread(fh, buf, size);
    fclose(fh);
    if (readlen != size)
        print(sprintf("[area] short read %s: %i of %i bytes\n", filename, readlen, size));
    data = strcat((string)buf, ""); // copy out of the memalloc buffer (persistent tempstring)
    memfree(buf);
    return data;
};

// sv_areaedit.qc (compiled after sv_placed.qc, at the end of sv_progs.src):
// existing-entity editing registers every Elderfen .ent block before its
// spawnfunc runs, keeping the raw file text + block span so edits can be
// spliced back into a complete shadow copy preserving style/comments.
// file_id order MUST match area_files[] in sv_areaedit.qc and the files_csv
// in the CSQC_AREA packet: 0 structs, 1 trees, 2 monsters, 3 mining,
// 4 fish, 5 decor, 6 bonfires, 7 dusk, 8 herbs, 9 stable, 10 wargames
// (AREA_FILES in sv_areaedit.qc must cover all 11 or the tail files
// silently never register with the editor - that was live for
// stable/wargames until 2027-01-01). placed.ent is NOT registered here; it is
// owned by sv_placed.qc.
void(float file_id, string filename, string data) AreaEdit_FileBegin;
void(float file_id, entity e, float start, float end, float datalen) AreaEdit_Register;

// expected: seed block count for this file (every block has a known
// spawnfunc, so spawned must equal blocks). Checked loudly below:
// silent truncation of a large .ent is the Dec 23 precedent, and a
// stale editor shadow under data/data/area_ents/ overriding the seed
// shows up here first. A legitimate local .ent edit must update the
// expected count in LoadArea_Elderfen in the same change.
void(string filename, float file_id, float expected) LoadEntityFile =
{
    string data;
    float datalen;
    float pos;
    float ent_count;
    float unknown_count;
    float failed;

    entity oself = self; // restored at the end: the spawn functions run with self = the new entity
    data = ReadFileToString(filename);
    datalen = strlen(data);
    print(sprintf("[area] %s: %g bytes\n", filename, datalen));
    AreaEdit_FileBegin(file_id, filename, data);

    if (!data)
    {
        dprint(strcat("No entity file: ", filename, "\n"));
        return;
    }

    // Parse in ~8KB chunks, NOT against the whole file string.
    // FTE's strlen/substring/parseentitydata(offset) each scan the
    // ENTIRE string they are handed (PF_strlen/PF_substring/
    // PF_parseentitydata in pr_bgcmd.c are plain strlen), so the old
    // per-entity loop over trees.ent (456KB, 6116 ents) did ~8
    // full-file scans per entity - ~22GB of char scanning, the
    // 2026-12-23 load-time regression once the loader fix made all
    // ~7800 ents actually spawn. Chunking bounds every per-entity
    // scan to the chunk; spans registered with the editor stay in
    // whole-file offsets (pos + local). Chunk ends extend forward
    // to just past the next line-start closing brace so a chunk
    // never splits a block (.ent values are single-line quoted
    // strings, so "\n}" cannot occur inside a value; if a block
    // closes inline the chunk just grows to a later block end).
    pos = 0;
    ent_count = 0;
    unknown_count = 0;
    failed = FALSE;
    while (pos < datalen && !failed)
    {
        string chunk;
        float chunk_end;
        float chunklen;
        float cpos;
        float nl;

        chunk_end = pos + 8192;
        if (chunk_end < datalen)
        {
            nl = strstrofs(data, "\n}", chunk_end);
            if (nl >= 0)
                chunk_end = nl + 2;
            else
                chunk_end = datalen;
        }
        else
            chunk_end = datalen;
        chunk = substring(data, pos, chunk_end - pos);
        chunklen = chunk_end - pos;
        cpos = 0;

        while (cpos < chunklen)
        {
            entity e;
            float next;
            float start;

            e = spawn();

            // block span in the raw text: first '{' at a line start
            // at/after cpos (a '{' inside a leading comment is not
            // the block), end is where parseentitydata stopped
            // (just past the matching '}')
            next = parseentitydata(e, chunk, cpos);
            if (next <= cpos)
            {
                removeinstant(e);
                failed = TRUE;
                break;
            }
            start = strstrofs(chunk, "{", cpos);
            while (start >= 0 && start < next && start > cpos)
            {
                if (chunk[start - 1] == '\n')
                    break;
                start = strstrofs(chunk, "{", start + 1);
            }
            if (start < cpos || start >= next)
                start = cpos;
            // clamp the span to the closing brace: parseentitydata
            // may skip trailing whitespace/comments, and a splice
            // must never eat the comments between blocks
            while (next > start && chunk[next - 1] != '}')
                next--;

            if (!e.classname)
            {
                removeinstant(e);
                cpos = next;
                continue;
            }
            if (!isfunction(e.classname))
            {
                unknown_count++;
                dprint(strcat("Unknown entity classname: ", e.classname, "\n"));
                removeinstant(e);
                cpos = next;
                continue;
            }

            // No block substring here: the editor slices block/keys
            // from the retained raw text on first use
            // (Area_Materialize), so load pays neither the per-entity
            // chunk scan + copy nor the key parsing.
            AreaEdit_Register(file_id, e, pos + start, pos + next, datalen);
            cpos = next;

            ent_count++;
            self = e;
            callfunction(e.classname);
            self = oself;
        }
        pos = chunk_end;
    }
    self = oself;
    print(sprintf("[area] %s: %g entities spawned (seed expects %g)\n", filename, ent_count, expected));
    if (failed || unknown_count > 0 || ent_count != expected)
        print(sprintf("[area] ERROR %s: spawned %g of %g expected, %g unknown classname(s), parse %s - truncated file, stale data\\data\\area_ents shadow, or an .ent edit that did not update the expected count in sv_areaload.qc LoadArea_Elderfen\n", filename, ent_count, expected, unknown_count, failed ? "FAILED partway" : "completed"));
};

void() LoadArea_Elderfen =
{
	setprop_count = 0;
	setprop_has_windmill = setprop_has_aetherion = setprop_has_dunewatch = setprop_has_frosthaven = 0;
	LoadEntityFile("area_ents/elderfen/structs.ent", 0, 91); // structures
	// Loud (print, not dprint) one-glance check: 74 set_props in the
	// seed structs.ent (town/mill/bridge, vistas, Dunewatch,
	// Frosthaven, 7 windmills, Aetherion). Fewer = a stale editor shadow
	// at data/data/area_ents/elderfen/structs.ent is overriding the
	// seed, or the server wasn't restarted after pulling.
	print(sprintf("[structs] %g set_props spawned (seed structs.ent has 74) windmill=%g/7 aetherion=%g dunewatch=%g frosthaven=%g - any 0 = stale structs.ent: delete data\\data\\area_ents\\elderfen\\structs.ent shadow if present, git checkout origin/main -- data/area_ents/elderfen/structs.ent, restart server\n", setprop_count, setprop_has_windmill, setprop_has_aetherion, setprop_has_dunewatch, setprop_has_frosthaven));
	LoadEntityFile("area_ents/elderfen/trees.ent", 1, 5055); // trees
	LoadEntityFile("area_ents/elderfen/monsters.ent", 2, 597); // monsters
	LoadEntityFile("area_ents/elderfen/mining.ent", 3, 217); // mining nodes
	LoadEntityFile("area_ents/elderfen/fish.ent", 4, 34); // fishing nodes
	LoadEntityFile("area_ents/elderfen/decor.ent", 5, 2326); // world decor
	LoadEntityFile("area_ents/elderfen/bonfires.ent", 6, 15); // bonfires
	LoadEntityFile("area_ents/elderfen/dusk.ent", 7, 1485); // the Duskmarch, all of it (made by dev/tools/dusk/place.py)
	LoadEntityFile("area_ents/elderfen/herbs.ent", 8, 168); // herbs and alchemy tables (made by dev/tools/herbs/place.py)
	LoadEntityFile("area_ents/elderfen/stable.ent", 9, 1); // Harlan's stable
	LoadEntityFile("area_ents/elderfen/wargames.ent", 10, 1); // Oswin, Herald of the War Games
	// 91+5055+597+217+34+2326+15+1485+168+1+1 = 9990 seed ents,
	// under AREA_MAX 16384 (sv_areaedit.qc editor registration cap;
	// spawning itself is uncapped). Keep this sum in step with the
	// expected counts above: crossing AREA_MAX would make the tail
	// files uneditable, loudly (area_max_warned), never unspawned.
	print("[area] elderfen seed total 9990 ents expected across 11 files (AREA_MAX 16384)\n");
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
		if (substring(m, i, 1) == "/" || substring(m, i, 1) == "\\")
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
		{
			// basename must be exactly world.hmp, not e.g. fakeworld.hmp
			if (substring(mdl, n - 9, 9) == "world.hmp")
				overworld = (n == 9 || substring(mdl, n - 10, 1) == "/" ||
					substring(mdl, n - 10, 1) == "\\");
		}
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