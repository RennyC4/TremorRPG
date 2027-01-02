// The world map on the server (2026-12-29): which land a character has seen. A bit per cell, WM_WORDS numbers of 24 bits for each player slot,
// saved in chr/<name>.map with every character save. Only sent while the map is open. Hooks: Stuck_Think, CSEv_Player_SaveChar.

#define WM_WORDS 256 // WM_W / 24 * WM_H
#define WM_SLOTS 256
float *wm_pool;
.float wm_cell;      // the cell they stand in + 1
.float wm_dirty;
.float wm_ready;     // loaded for this login
.float wm_load_failed; // a .map copy existed but neither verified: WorldMap_Save refuses (cook pass B)
.float wm_next;

float(entity p) WM_Base =
{
	float n = num_for_edict(p) - 1;
	if (n < 0 || n >= WM_SLOTS)
		return -1;
	if (!wm_pool)
		wm_pool = memalloc(WM_SLOTS * WM_WORDS * 4);
	return n * WM_WORDS;
};

float(entity p, string filename) WM_Read =
{
	float f, i, n, k, base = WM_Base(p);
	string line;

	if (!SaveFile_VerifyFileChecksum(filename))
		return FALSE;
	f = fopen(filename, FILE_READ);
	if (f < 0)
		return FALSE;
	n = 0;
	while ((line = fgets(f)))
	{
		if (substring(line, 0, 4) != "MAP=")
			continue;
		k = tokenize(substring(line, 4, -1));
		for (i = 0; i < k; i++)
		{
			if (n < WM_WORDS)
				wm_pool[base + n] = bound(0, floor(stof(argv(i))), 16777215);
			n++;
		}
	}
	fclose(f);
	return TRUE;
};

void(entity p) WorldMap_Load =
{
	float i, f, base = WM_Base(p);
	string filename;

	p.wm_cell = p.wm_dirty = p.wm_ready = 0;
	p.wm_load_failed = FALSE; // re-decided from the files on disk below
	if (base < 0 || p.loginname == "" || p.playtest)
		return;
	if (!CharName_IsSafe(p.loginname))
		return;
	for (i = 0; i < WM_WORDS; i++)
		wm_pool[base + i] = 0;
	p.wm_ready = TRUE;
	filename = strcat("chr/", p.loginname, ".map");
	f = fopen(filename, FILE_READ);
	if (f >= 0)
	{
		fclose(f);
		if (WM_Read(p, filename))
			return;
		p.wm_load_failed = TRUE; // unless the backup verifies below
	}
	f = fopen(strcat(filename, ".bak"), FILE_READ);
	if (f < 0)
	{
		if (p.wm_load_failed)
			print("^1WorldMap: ", filename, " failed its checksum and has no backup, starting empty (saves refused, file kept)\n");
		return; // never had one (or only a corrupt live copy, kept above)
	}
	fclose(f);
	if (WM_Read(p, strcat(filename, ".bak")))
	{
		p.wm_load_failed = FALSE; // the backup carried it
		return;
	}
	print("^1WorldMap: ", filename, " and its backup failed their checksums, starting empty (saves refused, file kept)\n");
	p.wm_load_failed = TRUE;
};

void(entity p) WorldMap_Save =
{
	float f, i, j, base;
	string filename, line;

	if (!p.wm_dirty || !p.wm_ready)
		return;
	if (!CharName_IsSafe(p.loginname))
		return;
	// A load that failed verification on every copy on disk must not be
	// followed by a save (cook pass B, mirroring Quest_SavePlayer): the
	// explored map started empty in memory, and writing it would overwrite
	// the corrupt-but-recoverable file for good. wm_dirty stays set.
	if (p.wm_load_failed)
	{
		print("^1WorldMap: not saving chr/", p.loginname, ".map, the file failed verification\n");
		return;
	}
	base = WM_Base(p);
	filename = strcat("chr/", p.loginname, ".map");
	f = fopen(SaveFile_TempName(filename), FILE_WRITE);
	if (f < 0)
		return;
	for (i = 0; i < WM_WORDS; i += 16)
	{
		line = "MAP=";
		for (j = 0; j < 16; j++)
			line = sprintf("%s%d ", line, wm_pool[base + i + j]);
		fputs(f, line, "\n");
	}
	fclose(f);
	if (SaveFile_CommitFile(filename))
		p.wm_dirty = FALSE;
};

void(entity p, float first, float r0, float r1) WM_Send =
{
	float r, j, v, n, base = WM_Base(p);

	if (base < 0 || !p.wm_ready)
		return;
	n = r1 - r0 + 1;
	msg_entity = p;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_WORLDMAP);
	WriteByte(MSG_MULTICAST, first);
	WriteByte(MSG_MULTICAST, n);
	for (r = r0; r <= r1; r++)
	{
		WriteByte(MSG_MULTICAST, r);
		for (j = 0; j < 4; j++)
		{
			v = wm_pool[base + r * 4 + j];
			WriteByte(MSG_MULTICAST, v & 255);
			WriteByte(MSG_MULTICAST, floor(v / 256) & 255);
			WriteByte(MSG_MULTICAST, floor(v / 65536) & 255);
		}
	}
	multicast('0 0 0', MULTICAST_ONE_R);
};

// New land in sight
void(entity p) WM_Look =
{
	float cx, cy, x, y, dx, dy, r, w, b, base = WM_Base(p);
	float lo = WM_H, hi = -1;
	vector o = p.origin;

	cx = (o_x - WM_X) / WM_CELL;
	cy = (o_y - WM_Y) / WM_CELL;
	b = floor(cy) * WM_W + floor(cx) + 1;
	if (b == p.wm_cell)
		return;
	p.wm_cell = b;
	r = WM_SIGHT + bound(0, o_z / WM_SIGHT_UP, WM_SIGHT_MAX);
	for (y = max(0, floor(cy - r)); y <= min(WM_H - 1, floor(cy + r)); y++)
	{
		for (x = max(0, floor(cx - r)); x <= min(WM_W - 1, floor(cx + r)); x++)
		{
			dx = x + 0.5 - cx;
			dy = y + 0.5 - cy;
			if (dx * dx + dy * dy > r * r)
				continue;
			w = base + y * 4 + floor(x / 24);
			b = pow(2, x % 24);
			if (floor(wm_pool[w] / b) % 2)
				continue;
			wm_pool[w] = wm_pool[w] + b;
			p.wm_dirty = TRUE;
			lo = min(lo, y);
			hi = max(hi, y);
		}
	}
	if (hi >= lo && p.menu == MENU_WORLDMAP)
		WM_Send(p, FALSE, lo, hi);
};

void(entity p) WorldMap_Think = // every frame (Stuck_Think)
{
	if (p.wm_next > time && p.wm_next < time + 1)
		return;
	p.wm_next = time + 0.5;
	if (!p.wm_ready || p.health <= 0)
		return;
	if (Map_IsWorld())
		WM_Look(p);
};

// The compass was clicked, or N
void() CSEv_PlayerShowWorldMap =
{
	if (self.deadflag != DEAD_NO || !Social_CanAct(self))
		return;
	if (self.menu == MENU_WORLDMAP)
	{
		self.menushut_finished = time + 0.2;
		self.menu = MENU_OFF;
		Client_PlaySound(self, "menu/menu_close.wav");
		return;
	}
	if (self.menu != MENU_OFF && self.menu != MENU_CHARACTER && self.menu != MENU_INVENTORY && self.menu != MENU_MAGIC && self.menu != MENU_QUESTLOG && self.menu != MENU_SOCIAL)
		return;
	if (WG_Active() || !self.wm_ready)
		return;
	if (!Social_FloodOk(self))
		return;
	WM_Send(self, TRUE, 0, 15);
	WM_Send(self, FALSE, 16, 31);
	WM_Send(self, FALSE, 32, 47);
	WM_Send(self, FALSE, 48, 63);
	self.menu = MENU_WORLDMAP;
	Client_PlaySound(self, "menu/menu_open.wav");
};
