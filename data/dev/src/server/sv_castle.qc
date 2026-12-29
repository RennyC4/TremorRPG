//
// Castle Dracula (maps/castle.bsp, 2026-12-28): things that move, secrets, notes. Everything here is sent to a player once, when it comes
// into view, and moves by the client's own clock (client/cl_castle.qc). Any map may use it.
//
//   func_dusk_secret   brush, slides by "dusk_move" (x y z) when its lever is used, "speed", comes back after "wait" seconds (-1 = stays),
//                      never onto somebody. "message" goes to everybody near. "targetname"
//   func_dusk_lever    brush one uses (a book, a candle): opens every func_dusk_secret and every swinging func_rotate door named "target".
//                      "message" for those doors, which have no words of their own
//   func_dusk_gear     brush with an origin brush, turns for ever: "axis" x or y, "speed" degrees a second. Not solid
//   func_dusk_swing    the same, swings: "amp" degrees, "period" seconds. "dmg": whoever is hit by its end (further than 300 below the
//                      pivot, "radius" thick) is thrown aside and hurt. Without dmg: a cradle
//   func_dusk_sky      painted sky, several in one place: only the one with the "style" of the day is there (Dusk_Sky)
//   dusk_note          something to read: "noteid", text in data/notes/<noteid>.txt (first line = title)
//   dusk_storm         lightning outside a window. dusk_sound: "noise" every "wait" seconds, heard up to "radius", silent if somebody is
//                      nearer than "inner". dusk_eyes: the eyes of a painted face follow you ("scale" = height of the picture)
//   dusk_watcher       "model", "scale": a statue. It never moves. Not while you look
//

.vector dusk_move;
.float amp, period, radius, inner, dmg;
.string noteid;
.float dusk_kind, dusk_axis;
.float dusk_hit_finished;		// player: the pendulum doesn't hit twice in a row
.float dusk_note_next;			// player: flood limit
.float dusk_state;				// secret: 0 shut, 1 opening, 2 open, 3 closing
.vector dusk_base;
.float dusk_close_at;
.string dusk_text;				// the sheet on its way to the reader (dusk_page)
.float dusk_part, dusk_parts;

#define DUSK_RANGE 88			// use range from the eyes, the same as the prompt in cl_castle.qc
#define DUSK_NOTE_PART 700		// a reliable message stays under 1000 bytes

float(entity viewer, float bits) Dusk_SendEntity =
{
	WriteByte(MSG_ENTITY, ENT_DUSK);
	WriteByte(MSG_ENTITY, self.dusk_kind);
	WriteCoord(MSG_ENTITY, self.origin_x);
	WriteCoord(MSG_ENTITY, self.origin_y);
	WriteCoord(MSG_ENTITY, self.origin_z);
	if (self.dusk_kind == DUSK_GEAR || self.dusk_kind == DUSK_SWING)
	{
		WriteShort(MSG_ENTITY, self.modelindex);
		WriteByte(MSG_ENTITY, self.dusk_axis);
		WriteFloat(MSG_ENTITY, (self.dusk_kind == DUSK_GEAR) ? self.speed : self.amp);
		WriteFloat(MSG_ENTITY, self.period);
	}
	else if (self.dusk_kind == DUSK_LEVER)
		WriteShort(MSG_ENTITY, self.modelindex);
	else if (self.dusk_kind == DUSK_WATCHER)
	{
		WriteShort(MSG_ENTITY, self.modelindex);
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
		WriteShort(MSG_ENTITY, rint(self.scale * 1000));
	}
	else if (self.dusk_kind == DUSK_SOUND)
	{
		WriteString(MSG_ENTITY, self.noise);
		WriteFloat(MSG_ENTITY, self.wait);
		WriteShort(MSG_ENTITY, self.radius);
		WriteShort(MSG_ENTITY, self.inner);
	}
	else if (self.dusk_kind == DUSK_EYES || self.dusk_kind == DUSK_STORM)
	{
		WriteShort(MSG_ENTITY, Net_AngleQ(self.angles_y));
		WriteShort(MSG_ENTITY, rint(self.scale * 10));
	}
	return TRUE;
};

void(float kind) Dusk_Send =
{
	self.dusk_kind = kind;
	self.SendEntity = Dusk_SendEntity;
	self.SendFlags = 1;
};

//
// Turning wheels, the pendulum, a cradle
//

void() Dusk_BrushInit =
{
	setmodel(self, self.model);
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.dusk_axis = (self.axis == "y");
	// room to turn, or it is left out while a corner of it is still in sight
	float r = max(vlen(self.mins), vlen(self.maxs));
	setsize(self, [-r, -r, -r], [r, r, r]);
	setorigin(self, self.origin);
};

void() func_dusk_gear =
{
	if (!self.speed)
		self.speed = 10;
	Dusk_BrushInit();
	Dusk_Send(DUSK_GEAR);
};

void() Dusk_SwingThink =
{
	entity p;
	vector bob, d;
	float near = FALSE, a, speed;

	a = self.amp * sin(time / self.period * 6.2831853);
	speed = self.amp * cos(time / self.period * 6.2831853); // sign: the way it is going
	makevectors(self.dusk_axis ? [a, 0, 0] : [0, 0, a]);
	bob = self.origin - v_up * self.dusk_part;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (!p.loggedin || p.health <= 0 || p.deadflag != DEAD_NO)
			continue;
		d = p.origin + '0 0 28' - bob;
		if (vlen(d) < 1400)
			near = TRUE;
		if (p.dusk_hit_finished > time)
			continue;
		// along its way it reaches as far as it is thick and half a step more, across less, up and down the height of a body
		if (fabs(self.dusk_axis ? d_x : d_y) > self.radius + 14)
			continue;
		if (fabs(self.dusk_axis ? d_y : d_x) > 36 + 16)
			continue;
		if (fabs(d_z) > self.radius + 24)
			continue;
		p.dusk_hit_finished = time + 1.3;
		if (p.godmode_finished > time) // rolled through under it
			continue;
		d = self.dusk_axis ? [speed > 0 ? -1 : 1, 0, 0] : [0, speed > 0 ? 1 : -1, 0];
		p.velocity = d * 460 + '0 0 210';
		p.flags = p.flags - (p.flags & FL_ONGROUND);
		sound(p, CHAN_AUTO, "clubhit.wav", 1, ATTN_NORM);
		EventLog(p, "^1The pendulum does not stop for anybody.\n");
		DoDamage(p, world, self.dmg, TRUE);
	}
	self.think = Dusk_SwingThink;
	self.nextthink = time + (near ? 0.05 : 1);
};

void() func_dusk_swing =
{
	if (!self.amp)
		self.amp = 8;
	if (!self.period)
		self.period = 4;
	if (!self.radius)
		self.radius = 48;
	setmodel(self, self.model);
	self.dusk_part = -self.mins_z - self.radius; // how far the middle of the weight hangs below the pivot
	Dusk_BrushInit();
	Dusk_Send(DUSK_SWING);
	if (self.dmg)
	{
		precache_sound("clubhit.wav");
		self.think = Dusk_SwingThink;
		self.nextthink = time + 2;
	}
};

//
// Secrets
//

void() Secret_Think;
void(float opening) Secret_Go =
{
	vector to = self.dusk_base + (opening ? self.dusk_move : '0 0 0');
	float dist = vlen(to - self.origin);

	self.dusk_state = opening ? 1 : 3;
	if (dist < 0.5)
		dist = 0.5;
	self.velocity = normalize(to - self.origin) * self.speed;
	self.think = Secret_Think;
	self.nextthink = self.ltime + dist / self.speed;
	sound(self, CHAN_BODY, "gate_move.wav", 0.6, ATTN_NORM);
};

float() Secret_Occupied = // somebody where the closed door will be?
{
	entity e;
	vector c = self.dusk_base + (self.mins + self.maxs) * 0.5;
	for (e = findradius(c, vlen(self.size) * 0.5 + 40); e; e = e.chain)
	{
		if (e.solid != SOLID_SLIDEBOX && e.classname != "player")
			continue;
		if (e.health <= 0)
			continue;
		if (e.absmin_x > self.dusk_base_x + self.maxs_x + 8 || e.absmax_x < self.dusk_base_x + self.mins_x - 8)
			continue;
		if (e.absmin_y > self.dusk_base_y + self.maxs_y + 8 || e.absmax_y < self.dusk_base_y + self.mins_y - 8)
			continue;
		return TRUE;
	}
	return FALSE;
};

void() Secret_Think =
{
	if (self.dusk_state == 1)
	{
		self.velocity = '0 0 0';
		setorigin(self, self.dusk_base + self.dusk_move);
		sound(self, CHAN_BODY, "gate_stop.wav", 0.6, ATTN_NORM);
		self.dusk_state = 2;
		self.dusk_close_at = self.ltime + self.wait;
	}
	else if (self.dusk_state == 3)
	{
		self.velocity = '0 0 0';
		setorigin(self, self.dusk_base);
		sound(self, CHAN_BODY, "gate_stop.wav", 0.6, ATTN_NORM);
		self.dusk_state = 0;
	}
	if (self.dusk_state == 2 && self.wait > 0)
	{
		self.think = Secret_Think;
		self.nextthink = self.ltime + 1;
		if (self.ltime >= self.dusk_close_at)
		{
			if (!Secret_Occupied())
				Secret_Go(FALSE);
		}
	}
};

void() Secret_Blocked =
{
	if (self.dusk_state == 3)
		Secret_Go(TRUE); // back: nobody is ever crushed or shut in a wall
};

void() func_dusk_secret =
{
	precache_sound("gate_move.wav");
	precache_sound("gate_stop.wav");
	precache_sound("dusk/secret_open.wav");
	self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_PUSH;
	setmodel(self, self.model);
	setorigin(self, self.origin);
	self.dusk_base = self.origin;
	if (!self.speed)
		self.speed = 60;
	if (!self.wait)
		self.wait = 240;
	self.blocked = Secret_Blocked;
};

// Words and a sound for everybody near
void(vector org, string msg) Secret_Tell =
{
	entity p;
	pointsound(org, "dusk/secret_open.wav", 1, 0.6);
	if (msg == "")
		return;
	for (p = world; (p = find(p, classname, "player")); )
	{
		if (p.loggedin)
			if (vlen(p.origin - org) < 900)
				EventLog(p, strcat(msg, "\n"));
	}
};

void() Lever_Use =
{
	entity t, me = self, by = self.user;
	float did = FALSE;
	string msg = self.message;

	for (t = world; (t = find(t, targetname, me.target)); )
	{
		if (t.classname == "func_dusk_secret")
		{
			if (t.dusk_state == 0 || t.dusk_state == 3)
			{
				did = TRUE;
				if (msg == "")
					msg = t.message;
				self = t;
				Secret_Go(TRUE);
				self = me;
			}
			else if (t.dusk_state == 2)
				t.dusk_close_at = t.ltime + t.wait;
		}
		else if (t.classname == "func_rotate")
		{
			if (t.rotate_state == ROTATE_CLOSED || t.rotate_state == ROTATE_CLOSING)
			{
				did = TRUE;
				self = t;
				t.use();
				self = me;
			}
		}
	}
	if (did)
	{
		Secret_Tell((me.absmin + me.absmax) * 0.5, msg);
		Quest_Event(by, "secret", me.target, 1);
	}
	else if (by)
		sprint(by, PRINT_HIGH, "It has been moved already.\n");
	me.think = func_rotate_noop;
	me.nextthink = 0;
};

void() func_dusk_lever =
{
	precache_sound("dusk/secret_open.wav");
	setmodel(self, self.model);
	self.solid = SOLID_BSP;
	self.movetype = MOVETYPE_NONE;
	setorigin(self, self.origin);
	self.th_use = Lever_Use;
	Dusk_Send(DUSK_LEVER);
};

//
// Notes. The server reads the text (the clients don't have it) and sends it in pieces
//

void() Page_Think =
{
	entity to = self.owner;
	if (!to || to.classname != "player" || !to.loggedin)
	{
		remove(self);
		return;
	}
	msg_entity = to;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_DUSKNOTE);
	WriteByte(MSG_MULTICAST, self.dusk_part);
	WriteByte(MSG_MULTICAST, self.dusk_parts);
	WriteString(MSG_MULTICAST, substring(self.dusk_text, self.dusk_part * DUSK_NOTE_PART, DUSK_NOTE_PART));
	multicast('0 0 0', MULTICAST_ONE_R);
	self.dusk_part++;
	if (self.dusk_part >= self.dusk_parts)
	{
		remove(self);
		return;
	}
	self.think = Page_Think;
	self.nextthink = time + 0.1;
};

void(entity to, string id) Note_Send =
{
	string t = "", l;
	entity e;
	float f = fopen(strcat("notes/", id, ".txt"), FILE_READ);
	if (f >= 0)
	{
		while ((l = fgets(f)))
			t = strcat(t, l, "\n");
		fclose(f);
	}
	if (strlen(t) < 2)
		t = "A sheet of paper\nThe ink has run. Nobody will ever read this again.\n";
	if (strlen(t) > DUSK_NOTE_PART * 8)
		t = substring(t, 0, DUSK_NOTE_PART * 8);
	e = spawn();
	e.classname = "dusk_page";
	e.owner = to;
	e.dusk_text = t;
	e.dusk_part = 0;
	e.dusk_parts = ceil(strlen(t) / DUSK_NOTE_PART);
	e.think = Page_Think;
	e.nextthink = time + 0.05;
};

void() Note_Use =
{
	entity by = self.user;
	if (by && by.classname == "player")
	{
		if (by.dusk_note_next < time)
		{
			by.dusk_note_next = time + 0.5;
			Note_Send(by, self.noteid);
			Quest_Event(by, "read", self.noteid, 1);
		}
	}
	self.think = func_rotate_noop;
	self.nextthink = 0;
};

void() dusk_note =
{
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.modelindex = 0;
	setsize(self, '-12 -12 -8', '12 12 12');
	setorigin(self, self.origin);
	self.th_use = Note_Use;
	Dusk_Send(DUSK_NOTE);
};

// Player_Use (sv_player.qc): the use trace found nothing. A note or a lever near the player, roughly in front of him, not behind a wall
entity() Dusk_FindUse =
{
	entity e, best = world;
	vector eye = self.origin + self.view_ofs, c, d;
	float dist, bd = DUSK_RANGE, k;

	makevectors([0, self.angles_y, 0]);
	for (k = 0; k < 2; k++)
	{
		for (e = world; (e = find(e, classname, k ? "func_dusk_lever" : "dusk_note")); )
		{
			c = (e.absmin + e.absmax) * 0.5;
			d = c - eye;
			dist = vlen(d);
			if (dist > bd)
				continue;
			d_z = 0;
			if (vlen(d) > 8)
				if (normalize(d) * v_forward < 0.5)
					continue;
			traceline(eye, c, TRUE, self);
			if (trace_fraction < 1 && vlen(trace_endpos - c) > 26)
				continue;
			best = e;
			bd = dist;
		}
	}
	return best;
};

//
// Points that only the client does something with
//

void() Dusk_Point =
{
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.modelindex = 0;
	setsize(self, '-8 -8 -8', '8 8 8');
	setorigin(self, self.origin);
};

void() dusk_storm = { Dusk_Point(); Dusk_Send(DUSK_STORM); };
void() dusk_eyes = { Dusk_Point(); Dusk_Send(DUSK_EYES); };
void() dusk_sound =
{
	precache_sound(self.noise);
	if (!self.wait)
		self.wait = 30;
	if (!self.radius)
		self.radius = 900;
	Dusk_Point();
	Dusk_Send(DUSK_SOUND);
};
void() dusk_watcher =
{
	PrecacheModelOnce(self.model);
	setmodel(self, self.model);
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	if (!self.scale)
		self.scale = 1;
	setsize(self, '-40 -40 0', '40 40 130');
	setorigin(self, self.origin);
	Dusk_Send(DUSK_WATCHER);
};

//
// The sky behind the throne: 0 the red moon, 1 the eclipse, 2 sunrise. Call it from the fight
//

float dusk_sky_now;
void(float n) Dusk_Sky =
{
	entity e;
	dusk_sky_now = n;
	for (e = world; (e = find(e, classname, "func_dusk_sky")); )
	{
		if (e.style == n)
			setmodel(e, e.noise1);
		else
			setmodel(e, __NULL__);
		setorigin(e, e.origin);
	}
};

void() func_dusk_sky =
{
	self.noise1 = self.model;
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	setmodel(self, self.model);
	setorigin(self, self.origin);
	if (self.style != dusk_sky_now)
		setmodel(self, __NULL__);
};
