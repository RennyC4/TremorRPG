//
// Castle Dracula, client side (2026-12-28), see server/sv_castle.qc: turning wheels, the pendulum, storm behind the windows, a harpsichord
// that stops when somebody comes in, painted eyes, statues that never move while you look, and the notes one can read.
// Everything arrives once (ENT_DUSK) and runs by the clock, so it costs no traffic.
//
// Hooks: CSQC_Ent_Update (Dusk_Read), CSQC_Parse_Event (Note_Parse), CSQC_InputEvent (Note_InputEvent), Player_Screen (Note_Draw, prompts)
//

.float dusk_kind, dusk_axis, dusk_amp, dusk_period, dusk_wait, dusk_radius, dusk_inner, dusk_next, dusk_yaw, dusk_turn;
.vector dusk_org;
.string dusk_noise;

float Draw_DuskUse; // 1 = a note, 2 = something one could move

#define DUSK_RANGE 88

// Is it within reach, in front of the player, and not behind a wall? The same test as Dusk_FindUse (sv_castle.qc)
float(vector c) Dusk_InReach =
{
	vector eye, d;
	if (!localplayer)
		return FALSE;
	if (wasfreed(localplayer))
		return FALSE;
	eye = localplayer.origin + localplayer.view_ofs;
	d = c - eye;
	if (vlen(d) > DUSK_RANGE)
		return FALSE;
	d_z = 0;
	makevectors([0, localplayer.angles_y, 0]);
	if (vlen(d) > 8)
		if (normalize(d) * v_forward < 0.5)
			return FALSE;
	traceline(eye, c, TRUE, localplayer);
	if (trace_fraction < 1 && vlen(trace_endpos - c) > 26)
		return FALSE;
	return TRUE;
};

float(void) Dusk_BrushPreDraw =
{
	float a;
	if (self.dusk_kind == DUSK_GEAR)
		a = anglemod(self.dusk_amp * time);
	else
		a = self.dusk_amp * sin(time / self.dusk_period * 6.2831853);
	self.angles = self.dusk_axis ? [a, 0, 0] : [0, 0, a];
	return PREDRAW_AUTOADD;
};

float(void) Dusk_LeverPreDraw =
{
	if (!Draw_DuskUse)
		if (Dusk_InReach((self.absmin + self.absmax) * 0.5))
			Draw_DuskUse = 2;
	return PREDRAW_AUTOADD;
};

float(void) Dusk_NotePreDraw =
{
	if (Draw_DuskUse != 1)
		if (Dusk_InReach(self.origin))
			Draw_DuskUse = 1;
	return PREDRAW_NEXT;
};

// A number 0..1 that is the same for everybody at the same time
float(float n) Dusk_Hash = { float x = sin(n * 127.1 + 311.7) * 43758.5453; return x - floor(x); };

// Lightning: about every 13 seconds, two or three flickers, the same moment in every window
float dusk_storm_thunder; // the flash that has had its thunder
float(void) Dusk_StormPreDraw =
{
	float slot, t, e, d, k;
	vector org;

	if (autocvar_tremor_lightning <= 0)
		return PREDRAW_NEXT;
	org = getproperty(VF_ORIGIN);
	d = vlen(org - self.dusk_org);
	if (d > 1100)
		return PREDRAW_NEXT;
	slot = floor(time / 13);
	t = time - slot * 13 - Dusk_Hash(slot) * 9;
	if (t < 0 || t > 5)
		return PREDRAW_NEXT;
	if (t < 0.9)
	{
		k = Dusk_Hash(slot + 0.5);
		e = max(0, 1 - t / 0.09);
		e = max(e, (t > 0.16 + k * 0.1) ? max(0, 1 - (t - 0.16 - k * 0.1) / 0.35) * 0.8 : 0);
		if (k > 0.55)
			e = max(e, (t > 0.5) ? max(0, 1 - (t - 0.5) / 0.25) * 0.6 : 0);
		if (e > 0.02 && autocvar_tremor_lightning_flash > 0)
			dynamiclight_add(self.dusk_org, 460, '0.95 1.05 1.5' * e * bound(0, autocvar_tremor_lightning_flash, 1), 0, "", PFLAGS_NOSHADOW);
	}
	else if (dusk_storm_thunder != slot && t > 1 + 2 * Dusk_Hash(slot + 0.7))
	{
		dusk_storm_thunder = slot;
		if (autocvar_tremor_lightning_volume > 0)
			pointsound(self.dusk_org, "ambience/thunder_mid.wav", 0.7 * bound(0, autocvar_tremor_lightning_volume, 1), 0.3);
	}
	return PREDRAW_NEXT;
};

float(void) Dusk_SoundPreDraw =
{
	float d;
	if (time < self.dusk_next)
		return PREDRAW_NEXT;
	d = vlen(getproperty(VF_ORIGIN) - self.dusk_org);
	if (d > self.dusk_radius || d < self.dusk_inner)
	{
		self.dusk_next = time + 1;
		return PREDRAW_NEXT;
	}
	pointsound(self.dusk_org, self.dusk_noise, 0.8, 1);
	self.dusk_next = time + self.dusk_wait * (self.dusk_wait > 20 ? 0.7 + 0.6 * random() : 1);
	return PREDRAW_NEXT;
};

// The first portrait of tr_gothport: its eyes lie at (.395, .368) and (.565, .368) of the picture. Dark eyes over the painted ones,
// moved towards whoever looks
void(vector c, vector r, float rx, float rz, vector col, float a) Dusk_Disc =
{
	float i, t;
	R_BeginPolygon("tremor_dusk_eye", 0, FALSE);
	for (i = 0; i < 10; i++)
	{
		t = i * 0.6283185;
		R_PolygonVertex(c + r * (cos(t) * rx) + [0, 0, sin(t) * rz], '0 0', col, a);
	}
	R_EndPolygon();
};
float(void) Dusk_EyesPreDraw =
{
	vector f, r, d, c, l;
	float i, side, up, s = self.dusk_amp / 92;

	d = getproperty(VF_ORIGIN) - self.dusk_org;
	if (vlen(d) > 700)
		return PREDRAW_NEXT;
	makevectors([0, self.dusk_yaw, 0]);
	f = v_forward;
	r = v_right * -1; // the picture's left to right is the wall's +y at yaw 0
	if (d * f < 4)
		return PREDRAW_NEXT;
	d = normalize(d);
	side = bound(-1, (d * r) * 1.5, 1);
	up = bound(-1, d_z * 1.5, 1);
	l = getlight(self.dusk_org + f * 12) * (1 / 255);
	l_x = bound(0.10, l_x, 1); l_y = bound(0.10, l_y, 1); l_z = bound(0.10, l_z, 1);
	for (i = 0; i < 2; i++)
	{
		c = self.dusk_org + r * ((i ? 0.565 : 0.395) - 0.5) * self.dusk_amp + f * 0.12;
		Dusk_Disc(c, r, 2.9 * s, 1.15 * s, [0.50 * l_x, 0.45 * l_y, 0.38 * l_z], 1);
		c += f * 0.05 + r * (side * 1.5 * s) + [0, 0, up * 0.35 * s];
		Dusk_Disc(c, r, 1.25 * s, 1.15 * s, [0.42 * l_x, 0.09 * l_y, 0.05 * l_z], 1);
		Dusk_Disc(c + f * 0.05, r, 0.55 * s, 0.6 * s, '0.01 0 0', 1);
		Dusk_Disc(c + f * 0.08 - r * 0.4 * s + [0, 0, 0.4 * s], r, 0.22 * s, 0.22 * s, [0.8 * l_x, 0.76 * l_y, 0.7 * l_z], 1);
	}
	return PREDRAW_NEXT;
};

// A statue. Nobody has ever seen it move
float(void) Dusk_WatcherPreDraw =
{
	vector org = getproperty(VF_ORIGIN), ang = getproperty(VF_ANGLES), d, q;
	float dist, w;

	d = self.origin + '0 0 60' - org;
	dist = vlen(d);
	makevectors(ang);
	if (dist < 900 && dist > 40)
	{
		if (normalize(d) * v_forward < 0.35) // well outside the picture
		{
			if (localplayer)
			{
				q = localplayer.origin - self.origin;
				w = vectoyaw(q);
				if (time > self.dusk_next) // not at once, and never all the way round
				{
					q_x = anglemod(w - self.dusk_yaw);
					if (q_x > 180)
						q_x -= 360;
					self.dusk_turn = bound(-65, q_x, 65);
					self.angles_y = self.dusk_yaw + self.dusk_turn;
				}
			}
		}
		else
			self.dusk_next = time + 1.5;
	}
	else if (dist > 1400)
		self.angles_y = self.dusk_yaw; // back as if nothing had been
	return PREDRAW_AUTOADD;
};

void(float isnew) Dusk_Read =
{
	float mdl = 0;
	self.dusk_kind = readbyte();
	self.dusk_org_x = readcoord();
	self.dusk_org_y = readcoord();
	self.dusk_org_z = readcoord();
	self.classname = "dusk";
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.drawmask = MASK_ENGINE;
	setorigin(self, self.dusk_org);
	if (self.dusk_kind == DUSK_GEAR || self.dusk_kind == DUSK_SWING)
	{
		mdl = readshort();
		self.dusk_axis = readbyte();
		self.dusk_amp = readfloat();
		self.dusk_period = max(0.1, readfloat());
		self.predraw = Dusk_BrushPreDraw;
	}
	else if (self.dusk_kind == DUSK_LEVER)
	{
		mdl = readshort();
		self.solid = SOLID_BSP;
		self.predraw = Dusk_LeverPreDraw;
	}
	else if (self.dusk_kind == DUSK_WATCHER)
	{
		mdl = readshort();
		self.dusk_yaw = readshort() / 100;
		self.scale = readshort() / 1000;
		self.angles = [0, self.dusk_yaw, 0];
		self.predraw = Dusk_WatcherPreDraw;
	}
	else if (self.dusk_kind == DUSK_SOUND)
	{
		self.dusk_noise = strzone(readstring());
		self.dusk_wait = readfloat();
		self.dusk_radius = readshort();
		self.dusk_inner = readshort();
		self.dusk_next = time + self.dusk_wait * 0.3 * random();
		self.predraw = Dusk_SoundPreDraw;
	}
	else if (self.dusk_kind == DUSK_EYES || self.dusk_kind == DUSK_STORM)
	{
		self.dusk_yaw = readshort() / 100;
		self.dusk_amp = readshort() / 10;
		self.predraw = (self.dusk_kind == DUSK_EYES) ? Dusk_EyesPreDraw : Dusk_StormPreDraw;
	}
	else
		self.predraw = Dusk_NotePreDraw;
	if (mdl)
	{
		setmodel(self, modelnameforindex(mdl));
		setorigin(self, self.dusk_org);
	}
};

//
// The notes
//

string note_title, note_body;
string note_buf;			// what has arrived so far
float note_open;			// time it was opened, 0 = shut
float note_scroll, note_scroll_max;
vector note_at;				// where the reader stood
#define NOTE_W 300
#define NOTE_H 236
#define NOTE_FONT 9.5

void() Note_Close =
{
	note_open = 0;
};

void() Note_Parse =
{
	float part = readbyte(), parts = readbyte(), nl;
	string t = readstring(), s;

	if (part == 0)
		s = t;
	else
		s = strcat(note_buf, t);
	s = strzone(s);
	if (note_buf != "")
		strunzone(note_buf);
	note_buf = s;
	if (part + 1 < parts)
		return;
	nl = strstrofs(note_buf, "\n", 0);
	if (note_title != "")
		strunzone(note_title);
	if (note_body != "")
		strunzone(note_body);
	if (nl < 0)
	{
		note_title = strzone("");
		note_body = strzone(note_buf);
	}
	else
	{
		note_title = strzone(strreplace("\r", "", substring(note_buf, 0, nl)));
		note_body = strzone(strreplace("\r", "", substring(note_buf, nl + 1, -1)));
	}
	note_open = time;
	note_scroll = 0;
	if (localplayer)
		note_at = localplayer.origin;
	localsound("dusk/page.wav");
};

// TRUE = used up. Use and escape close it, the wheel scrolls; everything else goes on as usual (one can walk away)
float(float evtype, float scanx) Note_InputEvent =
{
	string b;
	if (!note_open || evtype != IE_KEYDOWN)
		return FALSE;
	if (scanx == K_ESCAPE)
	{
		Note_Close();
		return TRUE;
	}
	if (scanx == K_MWHEELUP || scanx == K_MWHEELDOWN || scanx == K_PGUP || scanx == K_PGDN)
	{
		if (note_scroll_max <= 0)
			return FALSE;
		note_scroll = bound(0, note_scroll + ((scanx == K_MWHEELUP || scanx == K_PGUP) ? -3 : 3), note_scroll_max);
		return TRUE;
	}
	b = getkeybind(scanx);
	if (b == "+button3" || b == "+use")
	{
		if (time - note_open > 0.25)
			Note_Close();
		return TRUE;
	}
	return FALSE;
};

// Draws the wrapped text from line `from` on, returns the number of lines. Whole words, an empty line stays an empty line
float(string t, vector pos, float w, float lines, float from, vector sz, float a) Note_Text =
{
	float n = 0, i, k, nl, len = strlen(t);
	string para, line, word, try_;

	i = 0;
	while (i < len)
	{
		nl = strstrofs(t, "\n", i);
		if (nl < 0)
			nl = len;
		para = substring(t, i, nl - i);
		i = nl + 1;
		line = "";
		k = 0;
		while (k <= strlen(para))
		{
			nl = strstrofs(para, " ", k);
			if (nl < 0)
				nl = strlen(para);
			word = substring(para, k, nl - k);
			k = nl + 1;
			try_ = (line == "") ? word : strcat(line, " ", word);
			if (line != "" && stringwidth(try_, FALSE, sz) > w)
			{
				if (n >= from && n < from + lines)
					drawstring(pos + [0, (n - from) * sz_y * 1.28], line, sz, '0.16 0.09 0.05', a, 0);
				n++;
				line = word;
			}
			else
				line = try_;
		}
		if (n >= from && n < from + lines)
			drawstring(pos + [0, (n - from) * sz_y * 1.28], line, sz, '0.16 0.09 0.05', a, 0);
		n++;
	}
	return n;
};

// From Player_Screen: the prompts, and the sheet over everything else
void() Note_Draw =
{
	float a, n, lines, tw;
	vector p, sz = [NOTE_FONT, NOTE_FONT], ts = [13, 13];
	string foot;

	if (Draw_DuskUse && !note_open)
		Draw_UsePrompt((Draw_DuskUse == 1) ? " to read ..." : " to take a closer look ...");
	Draw_DuskUse = 0;
	if (!note_open)
		return;
	if (localplayer)
	{
		if (vlen(localplayer.origin - note_at) > 140) // walked off
		{
			Note_Close();
			return;
		}
	}
	a = bound(0, (time - note_open) * 6, 1);
	p = [rint((g_width - NOTE_W) * 0.5), rint((g_height - NOTE_H) * 0.42 + (1 - a) * 10)];
	drawpic(p - '14 12 0', "textures/dusk_parchment.png", [NOTE_W + 28, NOTE_H + 24], '1 1 1', a, 0);
	tw = stringwidth(note_title, FALSE, ts);
	if (tw > NOTE_W - 40)
	{
		ts = ts * ((NOTE_W - 40) / tw);
		tw = NOTE_W - 40;
	}
	drawstring(p + [(NOTE_W - tw) * 0.5, 15], note_title, ts, '0.38 0.05 0.05', a, 0);
	drawfill(p + [NOTE_W * 0.5 - 50, 34], [100, 1], '0.38 0.05 0.05', 0.5 * a, 0);
	lines = floor((NOTE_H - 74) / (sz_y * 1.28));
	n = Note_Text(note_body, p + [26, 45], NOTE_W - 52, lines, note_scroll, sz, a);
	note_scroll_max = max(0, n - lines);
	foot = (note_scroll_max > note_scroll) ? "...  wheel: read on" : strcat(Player_UseKeyName(), ": put it back");
	drawstring(p + [NOTE_W - 24 - stringwidth(foot, FALSE, '7 7'), NOTE_H - 19], foot, '7 7', '0.30 0.18 0.10', 0.8 * a, 0);
};
