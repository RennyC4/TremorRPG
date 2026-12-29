// Blood Fever and the Nightborn (2026-12-28), what players see and hear of it. What it is and all the numbers: sh_vampire.qc.
//
//   * your own state comes in one small packet when it changes (CSQC_VAMPIRE), everybody's look in spare bits of the afk byte (VL_*);
//   * the icon in the buff column (Vamp_BuffsDraw, called by Social_DrawBuffs);
//   * the fever: a heartbeat now and then, and the edge of the screen breathes red with it;
//   * night sight: two flat quads over the finished 3D view (shadows lifted, everything colder) and a brighter light on what has a pulse;
//   * the turning: nine seconds of darkness and three lines of a dream;
//   * mist where a Nightborn dodges at night, smoke where the sun has them. Drawn from what every client knows anyway: no network.
//
// The face (ashen skin, burning eyes, teeth) is made in glsl/tremor_body.glsl from the eye index: +64 pale, +128 Nightborn, +192 thirsty.
// The saved look is never touched, so the old face is simply back after a cure.

float vamp_state;                // VAMP_*
float vamp_stage;                // 1..3 while the fever runs
float vamp_thirst;               // 0..100, steps of 5
float vamp_bits;                 // VP_*

float vamp_sight;                // night sight, eases 0..1
float vamp_glare;                // under the open sky by day
float vamp_scorch;               // and in the sun
float vamp_beat;                 // when the heart beat last (cltime)
float vamp_beatnext;
float vamp_beatsleft;
float vamp_fedat;
float vamp_dreamt;               // when the dream began, 0 = none
float vamp_dreamkind;            // VE_*
float vamp_wokeat;               // the way back: a warm flash and two lines
float vamp_fx_mist;
float vamp_fx_smoke;
float vamp_fx_known;

.float vamp_look;                // VL_*, set by the entity reader (cl_main.qc)
.float vamp_wasdodge;            // the dodge is already making mist
.float vamp_mistuntil;
.float vamp_mistnext;
.float vamp_smokenext;
.float vamp_bloodmodel;          // the model vamp_blood was worked out for
.float vamp_blood;               // VB_*
.float vamp_oldabs;              // Vamp_SightPre / Post
.vector vamp_oldmod;
.float vamp_lit;

var float autocvar_tremor_nightsight = 1; // 0 = off, 1 = as made, 2 = twice as strong

void() Vamp_Init = // CSQC_WorldLoaded
{
	vamp_fx_mist = particleeffectnum("vamp_mist");
	vamp_fx_smoke = particleeffectnum("vamp_smoke");
	shaderforname("tremor_vampedge", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}");
	shaderforname("tremor_vampsight", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n blendfunc gl_dst_color gl_one\n }\n}"); // what is there, that much brighter: black stays black
	precache_sound("vamp_turn.wav");
	precache_sound("vamp_heart.wav");
	precache_sound("vamp_mist.wav");
	precache_sound("vamp_cure.wav");
	vamp_sight = vamp_glare = vamp_scorch = 0;
	vamp_dreamt = 0;
	vamp_wokeat = 0;
	vamp_beatsleft = 0;
	vamp_beatnext = cltime + 30;
};

void() Vamp_Read = // CSQC_VAMPIRE
{
	float state = readbyte();
	float value = readbyte();
	float bits = readbyte();
	float ev = readbyte();

	vamp_state = state;
	vamp_bits = bits;
	vamp_stage = (state == VAMP_FEVER || state == VAMP_RIPE) ? bound(1, value, 3) : 0;
	vamp_thirst = (state == VAMP_NIGHTBORN) ? min(value, 100) : 0;

	if (ev == VE_BITTEN)
	{
		vamp_beatnext = cltime + 0.5;
		vamp_beatsleft = 4;
	}
	else if (ev == VE_DREAM || ev == VE_DREAM_AGAIN)
	{
		vamp_dreamt = cltime;
		vamp_dreamkind = ev;
		vamp_sight = 0;
		localsound("vamp_turn.wav", CHAN_AUTO, 1);
	}
	else if (ev == VE_CURE)
	{
		vamp_wokeat = cltime;
		localsound("vamp_cure.wav", CHAN_AUTO, 1);
	}
	else if (ev == VE_FED)
		vamp_fedat = cltime;
};

// ------------------------------------------------------------------------------------------------
// Buff column (Social_DrawBuffs): one row for the state, one for the day, one for the water
// ------------------------------------------------------------------------------------------------
float() Vamp_Buffs = // rows
{
	float n = 0;
	if (vamp_state != VAMP_MORTAL)
		n++;
	if (vamp_bits & VP_DAY)
		n++;
	if (vamp_bits & VP_HOLY)
		n++;
	return n;
};

float(vector pos, vector size, float gap) Vamp_BuffsDraw = // returns the next free y
{
	float y = pos_y;
	string tip, pic;

	if (vamp_state == VAMP_FEVER || vamp_state == VAMP_RIPE)
	{
		tip = "^1Blood Fever\n";
		if (vamp_state == VAMP_RIPE)
			tip = strcat(tip, "^7It is over. You feel nothing at all.");
		else if (vamp_stage == 1)
			tip = strcat(tip, "^7It is only a scratch.");
		else if (vamp_stage == 2)
			tip = strcat(tip, "^7You sleep badly. You don't mind the nights.");
		else
			tip = strcat(tip, "^7The light hurts. A healer should look at this.");
		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic("bloodfever"), "buff_vamp", tip);
		y += size_y + gap;
	}
	else if (vamp_state == VAMP_NIGHTBORN)
	{
		if (vamp_thirst >= 100)
			tip = "There is nothing left but the thirst.";
		else if (vamp_thirst >= 75)
			tip = "Very thirsty.";
		else if (vamp_thirst >= 40)
			tip = "Thirsty.";
		else
			tip = "The thirst sleeps.";
		Social_DrawBuffIcon([pos_x, y], size, Icon_SpellPic("nightborn"), "buff_vamp", strcat("^1Nightborn\n^7", tip));
		// what is left in the vial, under the icon
		vector bar = [pos_x, y + size_y + UI(1)];
		drawfill(bar, [size_x, UI(3)], '0.06 0.02 0.03', 0.85, 0);
		drawfill(bar + [UI(0.5), UI(0.5)], [(size_x - UI(1)) * (1 - vamp_thirst / 100), UI(2)], '0.78 0.05 0.09', 1, 0);
		y += size_y + gap;
	}
	if (vamp_bits & VP_DAY)
	{
		pic = Icon_SpellPic("sunscorch");
		if (vamp_bits & VP_BURN)
			tip = "^3Daylight\n^7The sun has found you.";
		else
			tip = "^3Daylight\n^7Wounds stay open, and everything is heavy.";
		Social_DrawBuffIcon([pos_x, y], size, pic, "buff_vampday", tip);
		if (vamp_bits & VP_BURN)
			drawfill([pos_x, y], size, '1 0.45 0.1', 0.18 + 0.14 * sin(cltime * 5), DRAWFLAG_ADD);
		y += size_y + gap;
	}
	if (vamp_bits & VP_HOLY)
	{
		Social_DrawBuffIcon([pos_x, y], size, Icon_ItemPic("holywater"), "buff_vampwater", "^5Holy Water\n^7Your weapon hums. Some won't like it.");
		y += size_y + gap;
	}
	return y;
};

// ------------------------------------------------------------------------------------------------
// The edge of the screen
// ------------------------------------------------------------------------------------------------

// Colour that comes in from the corners: clear in the middle, 'alpha' in the corners
#define VAMP_EDGE_SEGS 24
void(float width, float height, vector rgb, float alpha) Vamp_Edge =
{
	float i, r, a0, a1;
	vector c0, c1;
	vector mid = [width * 0.5, height * 0.5, 0];
	vector p0, p1;

	if (alpha <= 0.004)
		return;
	alpha = min(alpha, 1);
	R_BeginPolygon("tremor_vampedge", 0, TRUE);
	for (r = 0; r < 2; r++)
	{
		// two rings: an ellipse through the middle of the sides at 1, the corners lie at 1.42
		a0 = r ? alpha * 0.42 : 0;
		a1 = r ? alpha : alpha * 0.42;
		p0 = mid * (r ? 1.02 : 0.62);
		p1 = mid * (r ? 1.55 : 1.02);
		c1 = '1 0 0';
		for (i = 1; i <= VAMP_EDGE_SEGS; i++)
		{
			c0 = c1;
			c1 = [cos(i * 6.2831853 / VAMP_EDGE_SEGS), sin(i * 6.2831853 / VAMP_EDGE_SEGS), 0];
			R_PolygonVertex(mid + [c0_x * p0_x, c0_y * p0_y, 0], '0 0 0', rgb, a0);
			R_PolygonVertex(mid + [c1_x * p0_x, c1_y * p0_y, 0], '0 0 0', rgb, a0);
			R_PolygonVertex(mid + [c1_x * p1_x, c1_y * p1_y, 0], '0 0 0', rgb, a1);
			R_PolygonVertex(mid + [c0_x * p1_x, c0_y * p1_y, 0], '0 0 0', rgb, a1);
			R_EndPolygon();
		}
	}
};

void(float width, float height, vector rgb) Vamp_Lift = // everything brighter by this part of itself
{
	R_BeginPolygon("tremor_vampsight", 0, TRUE);
	R_PolygonVertex([0, 0, 0], '0 0 0', rgb, 1);
	R_PolygonVertex([width, 0, 0], '1 0 0', rgb, 1);
	R_PolygonVertex([width, height, 0], '1 1 0', rgb, 1);
	R_PolygonVertex([0, height, 0], '0 1 0', rgb, 1);
	R_EndPolygon();
};

float(float want, float have, float rate) Vamp_Ease =
{
	have += (want - have) * min(1, bound(0, frametime, 0.25) * rate);
	if (fabs(want - have) < 0.003)
		return want;
	return have;
};

// How dark it is where the camera is. Dungeons have no clock of their own on this side (DN_Weights(12) there)
float() Vamp_DarkHere =
{
	return Vamp_Dark(dn_hour, vPlayerOrigin, Map_IsWorld());
};

// The heart: a few beats now and then, sooner and louder with every stage. When it is over there are none
void() Vamp_Heart =
{
	if (vamp_state != VAMP_FEVER || cltime < vamp_beatnext)
		return;
	if (vamp_beatsleft <= 0)
		vamp_beatsleft = 2 + 2 * vamp_stage;
	localsound("vamp_heart.wav", CHAN_AUTO, 0.18 + 0.14 * vamp_stage);
	vamp_beat = cltime;
	vamp_beatsleft--;
	if (vamp_beatsleft > 0)
		vamp_beatnext = cltime + 1.05 - 0.1 * vamp_stage;
	else
		vamp_beatnext = cltime + ((vamp_stage == 1) ? 80 : (vamp_stage == 2) ? 50 : 28) * (0.7 + 0.8 * random());
};

// After the 3D view, before the HUD (CSQC_UpdateView)
void(float width, float height) Vamp_DrawSight =
{
	float want = 0;
	float alive = (getstatf(STAT_HEALTH) > 0 && getstatf(STAT_LOGGEDIN));
	float dark, t, a;

	if (vamp_state == VAMP_MORTAL && vamp_sight <= 0 && !vamp_wokeat)
		return;
	if (width < 1 || height < 1)
		return;

	if (vamp_state == VAMP_NIGHTBORN && alive && autocvar_tremor_nightsight > 0)
	{
		dark = Vamp_DarkHere();
		want = dark * Vamp_ThirstPower(vamp_thirst);
	}
	vamp_sight = Vamp_Ease(want, vamp_sight, 0.8); // eyes need a moment
	if (vamp_sight > 0.01)
	{
		a = vamp_sight * bound(0, autocvar_tremor_nightsight, 2);
		Vamp_Lift(width, height, '0.42 0.56 0.86' * a);
		drawfill([0, 0], [width, height], '0.10 0.14 0.24', 0.055 * a, DRAWFLAG_ADD);
		Vamp_Edge(width, height, '0.01 0.01 0.04', 0.45 * vamp_sight);
	}

	// the day: too bright, and it burns in from the edges
	vamp_glare = Vamp_Ease((alive && (vamp_bits & VP_DAY)) ? 1 : 0, vamp_glare, 1.5);
	vamp_scorch = Vamp_Ease((alive && (vamp_bits & VP_BURN)) ? 1 : 0, vamp_scorch, 3);
	if (vamp_glare > 0.01)
	{
		Vamp_Lift(width, height, '0.22 0.19 0.12' * vamp_glare);
		Vamp_Edge(width, height, '1 0.93 0.76', (0.16 + vamp_scorch * (0.34 + 0.08 * sin(cltime * 3.1))) * vamp_glare);
	}

	if (!alive)
		return;

	// the fever breathes with the heart
	Vamp_Heart();
	t = cltime - vamp_beat;
	if (vamp_state == VAMP_FEVER && t >= 0 && t < 1.1)
	{
		a = (t < 0.12) ? t / 0.12 : bound(0, 1 - (t - 0.12) / 0.9, 1);
		Vamp_Edge(width, height, '0.5 0.01 0.03', a * (0.12 + 0.12 * vamp_stage));
	}
	// very thirsty: a slow dark red that never quite goes away
	if (vamp_state == VAMP_NIGHTBORN && vamp_thirst >= 75)
		Vamp_Edge(width, height, '0.35 0 0.02', (0.14 + 0.06 * sin(cltime * 1.1)) * (vamp_thirst - 65) / 35);
	t = cltime - vamp_fedat;
	if (vamp_fedat && t < 1.4)
		Vamp_Edge(width, height, '0.62 0 0.03', 0.7 * bound(0, 1 - t / 1.4, 1));
	// the way back: morning
	t = cltime - vamp_wokeat;
	if (vamp_wokeat && t < 7)
	{
		a = bound(0, t / 0.8, 1) * bound(0, (7 - t) / 4, 1);
		Vamp_Lift(width, height, '0.5 0.42 0.24' * a);
		Vamp_Edge(width, height, '1 0.86 0.55', 0.75 * a);
	}
	else if (vamp_wokeat)
		vamp_wokeat = 0;
};

// ------------------------------------------------------------------------------------------------
// The dream
// ------------------------------------------------------------------------------------------------
string(float kind, float line) Vamp_DreamLine =
{
	if (kind == VE_DREAM)
	{
		if (line == 0) return "A long table, laid for forty. Nobody looks up.";
		if (line == 1) return "One plate is clean. Your name is next to it.";
		return "Then you wake up, and it is night, and you are thirsty.";
	}
	if (kind == VE_DREAM_AGAIN)
	{
		if (line == 0) return "The same table. The same chair.";
		if (line == 1) return "Somebody has kept it warm.";
		return "You wake up, and it is night. You had almost forgotten.";
	}
	if (line == 0) return "Somewhere a cock crows.";
	if (line == 1) return "Your hands are warm.";
	return "";
};

void(float kind, float t, float total, vector rgb) Vamp_DrawLines =
{
	float i, a, w;
	vector size = [UI(13), UI(13)];
	string s;
	vector pos;

	for (i = 0; i < 3; i++)
	{
		s = Vamp_DreamLine(kind, i);
		if (s == "")
			continue;
		a = bound(0, (t - 1.3 - i * 1.9) / 1.1, 1) * bound(0, (total - 0.9 - t) / 0.9, 1);
		if (a <= 0)
			continue;
		w = stringwidth(s, FALSE, size);
		if (w > g_width * 0.92) // narrow window
		{
			size = size * (g_width * 0.92 / w);
			w = g_width * 0.92;
		}
		pos = [(g_width - w) * 0.5, g_height * 0.40 + i * UI(26)];
		drawstring(pos + [UI(1), UI(1)], s, size, '0 0 0', a, 0);
		drawstring(pos, s, size, rgb, a, 0);
	}
};

// Over the whole screen, HUD included (end of Player_Screen)
void() Vamp_DrawOver =
{
	float t, a;

	if (vamp_dreamt)
	{
		t = cltime - vamp_dreamt;
		if (t >= VAMP_TURN_TIME || getstatf(STAT_HEALTH) <= 0 || !getstatf(STAT_LOGGEDIN))
		{
			vamp_dreamt = 0;
			return;
		}
		a = DN_Smooth(t / 1.1) * DN_Smooth((VAMP_TURN_TIME - t) / 1.4);
		drawfill([0, 0], [g_width, g_height], [0.09 * bound(0, 1 - t / 2.5, 1), 0, 0.004], a, 0);
		Vamp_DrawLines(vamp_dreamkind, t, VAMP_TURN_TIME, '0.86 0.72 0.70');
		return;
	}
	if (vamp_wokeat)
	{
		t = cltime - vamp_wokeat;
		if (t < 7)
			Vamp_DrawLines(VE_CURE, t, 7, '1 0.93 0.74');
	}
};

// ------------------------------------------------------------------------------------------------
// Bodies
// ------------------------------------------------------------------------------------------------

// Added to the eye index of a player's glowmod (Appearance_Glowmod): the shader makes the face from it
float(entity e) Vamp_EyeFlag =
{
	if (e.vamp_look & VL_NIGHTBORN)
		return (e.vamp_look & VL_THIRST) ? 192 : 128;
	if (e.vamp_look & VL_PALE)
		return 64;
	return 0;
};

// self = a player about to be drawn: mist behind a dodge at night, smoke in the sun
void() Vamp_PlayerDraw =
{
	float dodging, dark;

	if (!(self.vamp_look & VL_NIGHTBORN))
		return;

	dodging = (self.anistate == ANISTATE_DODGE);
	if (dodging && !self.vamp_wasdodge)
	{
		dark = Vamp_Dark(dn_hour, self.origin, Map_IsWorld());
		if (dark > 0.35)
		{
			self.vamp_mistuntil = cltime + 0.55;
			self.vamp_mistnext = 0;
			sound(self, CHAN_AUTO, "vamp_mist.wav", 0.55, ATTN_NORM);
		}
	}
	self.vamp_wasdodge = dodging;
	if (self.vamp_mistuntil > cltime && self.vamp_mistnext <= cltime)
	{
		self.vamp_mistnext = cltime + 0.05;
		pointparticles(vamp_fx_mist, self.origin + '0 0 26', self.velocity);
	}

	if ((self.vamp_look & VL_SMOKE) && self.vamp_smokenext <= cltime)
	{
		self.vamp_smokenext = cltime + 0.28 + random() * 0.2;
		pointparticles(vamp_fx_smoke, self.origin + [crandom() * 7, crandom() * 7, 34 + random() * 16], '0 0 1');
	}
};

// self = a monster or another player about to be drawn. Whoever hunts at night sees what has a pulse: it gets more light than the night
// gives, a little red in it. Prey that can't fend you off any more throbs. Undone right after (Vamp_SightPost)
void() Vamp_SightPre =
{
	float weak;

	self.vamp_lit = FALSE;
	if (vamp_sight < 0.08 || self.health <= 0)
		return;
	if (self.vamp_bloodmodel != self.modelindex)
	{
		self.vamp_bloodmodel = self.modelindex;
		self.vamp_blood = Vamp_BloodOf(strtolower(modelnameforindex(self.modelindex)));
	}
	if (self.vamp_blood == VB_NONE || self.vamp_blood == VB_NIGHT)
		return;
	if (self.vamp_look & VL_NIGHTBORN)
		return; // cold
	self.vamp_lit = TRUE;
	self.vamp_oldabs = self.abslight;
	self.vamp_oldmod = self.colormod;
	weak = 0;
	if (self.vamp_blood == VB_MAN && self.classname == "monster")
	{
		if (self.anistate == ANISTATE_STUNNED || self.health <= self.max_health * VAMP_FEED_LOW)
			weak = 0.5 + 0.5 * sin(cltime * 7);
	}
	self.abslight = max(self.abslight, self.abslight + (165 - self.abslight) * vamp_sight) + 110 * weak * vamp_sight;
	self.colormod = [1 + 0.22 * vamp_sight + 0.5 * weak, 1 - 0.06 * vamp_sight, 1 - 0.02 * vamp_sight];
};

void() Vamp_SightPost =
{
	if (!self.vamp_lit)
		return;
	self.abslight = self.vamp_oldabs;
	self.colormod = self.vamp_oldmod;
};
