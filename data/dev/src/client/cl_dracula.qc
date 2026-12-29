//
// Count Dracula, the last fight, as seen by a player (2026-12-28). Rules: server/sv_dracula.qc, moves, shapes and lines: sh_dracula.qc.
//
// The server says once which move has begun; everything else follows from that here: the clip, what is drawn on the floor (the very shape
// the server tests), bars, warnings, noise, fire. The floor of the room is level (dr_org_z), so nothing here traces the ground.
//
// Called from cl_main.qc: Dracula_Parse and DracPool_Parse (entities), Dracula_World (3D, before renderscene), Dracula_Hud (2D, after
// Giant_Bar), Dracula_WatchCam (the dead look on), Dracula_Shutdown; from cl_music.qc: Dracula_Music; from cl_hud.qc: Dracula_Watching.
//

#define DRAC_SEE 1700        // from the middle of the room: this near you see and hear the fight
#define DRAC_STRIDE 118      // units in one round of the clip "Walk" (CHANGE HERE if his feet slide)
#define DRAC_STRIDE_BEAST 210
#define DRAC_STRIDE_QUAZ 104
#define DRAC_STRIDE_QUAZRUN 215
#define DRAC_FLOOR 3         // the drawings lie this high

#define C_DANGER '1 0.24 0.08'
#define C_DEADLY '1 0.08 0.06'
#define C_SAFE '1 0.74 0.28'
#define C_BLOOD '0.85 0.04 0.06'

.float d_isdrac;
.float d_victim_n, d_target_n, d_healer_n; // entity numbers
.float d_mark_n0, d_mark_n1, d_mark_n2;
.float d_marks_n, d_marked_t0;
.float d_song_t0, d_fight_t0, d_mode_t0;
.float d_hidden, d_raging, d_out, d_wallfire;
.float d_say, d_say_t0;
.float d_oldt;       // of the running move, last frame
.float d_known;
.float d_step;       // walking clip, 0 .. 1
.float d_fade;
.float d_fx_next, d_fx2_next;
.float d_shape_mdl;  // form the model was set for
.float d_barhp, d_seen;
.float d_born, d_burnt;
.float d_popped;

entity dc_boss, dc_quaz;
float dc_ready;            // effects, shaders, font
float dc_font;
vector dc_right, dc_up;    // of the camera, for sprites
vector dc_col;             // of what is being drawn
float dc_fx_mist, dc_fx_bats, dc_fx_breath, dc_fx_blood, dc_fx_holy, dc_fx_ash, dc_fx_gust, dc_fx_ember, dc_fx_song, dc_fx_slam, dc_fx_rubble, dc_fx_burst;
float dc_len[21];          // how far each ball of Hellfire flies
float dc_len_t0;
vector dc_fan_org;
float dc_fan_yaw;
entity dc_bat[12];
float dc_light, dc_light_w, dc_light_was, dc_light_on, dc_light_next;
float dc_cracked;          // pillars, as of the last frame
float dc_crack_t[4];
float dc_relock;           // was locked on him when he vanished
float dc_enter_t;          // Quazzon came through the door
float dc_rage_t;
float dc_dead_t;
float dc_glow_next;
var float autocvar_tremor_dracula_dim = 1; // 0 = the room keeps its light

// ---- names of the sounds, all in one place. data/sound/dusk/
void(string what, vector org, float vol, float atten) Drac_Snd = { pointsound(org, strcat("dusk/", what, ".wav"), vol, atten); };
void(string what, float vol) Drac_SndMe = { pointsound(vPlayerOrigin, strcat("dusk/", what, ".wav"), vol, 0); };
void() Drac_PrecacheSounds =
{
	float i, n = tokenize("drac_laugh drac_claw drac_mist drac_fire drac_bats drac_mark drac_bite drac_drain drac_hurt drac_transform drac_eclipse drac_death drac_warn beast_roar beast_slam beast_sweep beast_wing beast_breath beast_hurt beast_death blood_pool shield_dome holy_burst hammer_ring phase_sting wipe kill_dracula heartbeat bell_toll");
	for (i = 0; i < n; i++)
		precache_sound(strcat("dusk/", argv(i), ".wav"));
	precache_sound("dusk/beast_breath.wav"); // (used by name below: the compiler wants to see it)
	for (i = 1; i <= 3; i++)
		precache_sound(sprintf("music/dracula/%g.ogg", i));
};

entity() Drac_Boss =
{
	if (!dc_boss)
		return world;
	if (wasfreed(dc_boss) || !dc_boss.d_isdrac)
		return world;
	return dc_boss;
};
entity() Drac_Quaz =
{
	if (!dc_quaz)
		return world;
	if (wasfreed(dc_quaz) || !dc_quaz.d_isdrac)
		return world;
	return dc_quaz;
};
float() Drac_Here = { return Drac_Flat(vPlayerOrigin - dr_org) < DRAC_SEE; };
float() Drac_InRoom = { return Drac_Inside(vPlayerOrigin, -40); };

// Where the player with this entity number stands. dc_found: is he anywhere at all?
float dc_found;
vector(float n) Drac_EntPos =
{
	entity e;
	dc_found = TRUE;
	if (n == player_localentnum)
		return vPlayerOrigin;
	if (n)
	{
		e = findfloat(world, entnum, n);
		if (e)
			return e.origin;
	}
	dc_found = FALSE;
	return dr_org;
};
string(float n) Drac_EntName =
{
	entity e;
	if (!n)
		return "";
	e = findfloat(world, entnum, n);
	if (!e)
		return "";
	if (e.netname != "")
		return e.netname;
	return "somebody";
};

void() Drac_Prepare =
{
	string glow = "rgbgen vertex\n alphagen vertex\n blendfunc gl_src_alpha gl_one\n }\n}";
	string mix = "rgbgen vertex\n alphagen vertex\n blendfunc blend\n }\n}";
	if (dc_ready)
		return;
	dc_ready = TRUE;
	dc_fx_mist = particleeffectnum("drac_mist");
	dc_fx_bats = particleeffectnum("drac_bats");
	dc_fx_breath = particleeffectnum("drac_breath");
	dc_fx_blood = particleeffectnum("drac_blood");
	dc_fx_holy = particleeffectnum("drac_holy");
	dc_fx_ash = particleeffectnum("drac_ash");
	dc_fx_gust = particleeffectnum("drac_gust");
	dc_fx_ember = particleeffectnum("drac_ember");
	dc_fx_song = particleeffectnum("drac_song");
	dc_fx_slam = particleeffectnum("giant_slam");
	dc_fx_rubble = particleeffectnum("giant_rubble");
	dc_fx_burst = particleeffectnum("fireball_explode");
	shaderforname("drac_dark", strcat("{\n cull disable\n polygonoffset\n {\n map $whiteimage\n ", mix));
	shaderforname("drac_glow", strcat("{\n cull disable\n polygonoffset\n {\n map $whiteimage\n ", glow));
	shaderforname("drac_solid", "{\n cull disable\n {\n map $whiteimage\n rgbgen vertex\n }\n}");
	shaderforname("drac_pool", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/blood_floor3.png\n ", mix));
	shaderforname("drac_crack", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/wallcracks_white.png\n ", mix));
	shaderforname("drac_ring", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/circle_02.png\n ", glow));
	shaderforname("drac_rune", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/magic_02.png\n ", glow));
	shaderforname("drac_star", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/magic_01.png\n ", glow));
	shaderforname("drac_twirl", strcat("{\n cull disable\n polygonoffset\n {\n clampmap textures/particles/twirl_02.png\n ", glow));
	shaderforname("drac_flame1", strcat("{\n cull disable\n {\n clampmap textures/particles/muzzle_02.png\n ", glow));
	shaderforname("drac_flame2", strcat("{\n cull disable\n {\n clampmap textures/particles/muzzle_04.png\n ", glow));
	shaderforname("drac_ball", strcat("{\n cull disable\n {\n clampmap textures/particles/circle_05.png\n ", glow));
	shaderforname("drac_flare", strcat("{\n cull disable\n {\n clampmap textures/particles/star_08.png\n ", glow));
	shaderforname("drac_drip", strcat("{\n cull disable\n {\n clampmap textures/particles/blood_drip.png\n ", mix));
	shaderforname("drac_2d", strcat("{\n cull disable\n {\n map $whiteimage\n ", mix));
	dc_font = loadfont("", "fonts/trpg", "16 24 32 48", -1, 0, 0);
	Drac_PrecacheSounds();
	precache_model("models/dracula_count.glb");
	precache_model("models/dracula_beast.glb");
	precache_model("models/quazzon_m.glb");
	precache_model("models/quazzon_out_m.glb");
	precache_model("models/bat_dusk.glb");
};

// ------------------------------------------------------------------------------------------------
// Drawing on the floor and in the room
// ------------------------------------------------------------------------------------------------
vector(vector v) Drac_OnFloor = { v_z = dr_org_z + DRAC_FLOOR; return v; };

// part of a ring round org, half degrees to both sides of yaw (180 = all of it), in dc_col, alpha a0 inside to a1 outside
void(string sh, vector org, float r0, float r1, float yaw, float half, float a0, float a1) Drac_Band =
{
	float i, n;
	vector d, p, q, lp = '0 0 0', lq = '0 0 0';
	if (r1 <= r0 || half <= 0)
		return;
	org = Drac_OnFloor(org);
	n = bound(3, ceil(half / ((r1 > 300) ? 4 : 5.5)), 45);
	for (i = 0; i <= n; i++)
	{
		d = Drac_Dir(yaw - half + 2 * half * i / n);
		p = org + d * r0;
		q = org + d * r1;
		if (i)
		{
			R_BeginPolygon(sh, 0, FALSE);
			R_PolygonVertex(lp, '0 0', dc_col, a0);
			R_PolygonVertex(p, '1 0', dc_col, a0);
			R_PolygonVertex(q, '1 1', dc_col, a1);
			R_PolygonVertex(lq, '0 1', dc_col, a1);
			R_EndPolygon();
		}
		lp = p;
		lq = q;
	}
};
// a straight strip, w to both sides
void(string sh, vector a, vector b, float w, float a0, float a1) Drac_Strip =
{
	vector d = b - a, s;
	d_z = 0;
	if (vlen(d) < 1)
		return;
	d = normalize(d);
	s = [0 - d_y, d_x, 0] * w;
	R_BeginPolygon(sh, 0, FALSE);
	R_PolygonVertex(a + s, '0 0', dc_col, a0);
	R_PolygonVertex(b + s, '1 0', dc_col, a1);
	R_PolygonVertex(b - s, '1 1', dc_col, a1);
	R_PolygonVertex(a - s, '0 1', dc_col, a0);
	R_EndPolygon();
};
// a picture lying on the floor
void(string sh, vector org, float r, float yaw, float a) Drac_Decal =
{
	vector x = Drac_Dir(yaw) * r, y = [0 - x_y, x_x, 0];
	org = Drac_OnFloor(org) + '0 0 1';
	R_BeginPolygon(sh, 0, FALSE);
	R_PolygonVertex(org - x + y, '0 0', dc_col, a);
	R_PolygonVertex(org + x + y, '1 0', dc_col, a);
	R_PolygonVertex(org + x - y, '1 1', dc_col, a);
	R_PolygonVertex(org - x - y, '0 1', dc_col, a);
	R_EndPolygon();
};
// a picture that faces you, w and h to every side of org
void(string sh, vector org, float w, float h, float a) Drac_Sprite =
{
	vector r = dc_right * w, u = dc_up * h;
	R_BeginPolygon(sh, 0, FALSE);
	R_PolygonVertex(org - r + u, '0 0', dc_col, a);
	R_PolygonVertex(org + r + u, '1 0', dc_col, a);
	R_PolygonVertex(org + r - u, '1 1', dc_col, a);
	R_PolygonVertex(org - r - u, '0 1', dc_col, a);
	R_EndPolygon();
};
// a flame standing on org
void(vector org, float w, float h, float seed, float a) Drac_Flame =
{
	vector r = normalize([dc_right_x, dc_right_y, 0]) * w;
	float f = 0.82 + 0.18 * sin(cltime * 9 + seed * 5.1) + 0.1 * sin(cltime * 23 + seed * 2.3);
	float lean = sin(cltime * 3.1 + seed * 1.7) * w * 0.35;
	vector u = [0, 0, h * f];
	if (sin(cltime * 7 + seed * 3.7) < 0)
		r = '0 0 0' - r;
	org_z -= h * 0.1;
	R_BeginPolygon((floor(cltime * 11 + seed) % 2) ? "drac_flame1" : "drac_flame2", 0, FALSE);
	R_PolygonVertex(org - r + u + normalize(dc_right) * lean, '0 0', dc_col, a);
	R_PolygonVertex(org + r + u + normalize(dc_right) * lean, '1 0', dc_col, a);
	R_PolygonVertex(org + r, '1 1', dc_col, a);
	R_PolygonVertex(org - r, '0 1', dc_col, a);
	R_EndPolygon();
};
// a wall of light standing on a circle
void(string sh, vector org, float r, float h, float a0, float a1) Drac_Wall =
{
	float i, n = 40;
	vector d, p, lp = '0 0 0', u = [0, 0, h];
	org = Drac_OnFloor(org);
	for (i = 0; i <= n; i++)
	{
		d = Drac_Dir(360 * i / n);
		p = org + d * r;
		if (i)
		{
			R_BeginPolygon(sh, 0, FALSE);
			R_PolygonVertex(lp, '0 1', dc_col, a0);
			R_PolygonVertex(p, '1 1', dc_col, a0);
			R_PolygonVertex(p + u, '1 0', dc_col, a1);
			R_PolygonVertex(lp + u, '0 0', dc_col, a1);
			R_EndPolygon();
		}
		lp = p;
	}
};
// arrow heads that run over the floor from a to b
void(vector a, vector b, float w, float alpha) Drac_Chevrons =
{
	vector d, s, p;
	float len, u, k, f;
	a = Drac_OnFloor(a);
	b = Drac_OnFloor(b);
	d = b - a;
	len = vlen(d);
	if (len < 40)
		return;
	d = d * (1 / len);
	s = [0 - d_y, d_x, 0] * w;
	u = cltime * 1.6 - floor(cltime * 1.6);
	for (k = 0; k < 12; k++)
	{
		f = (k + u) * 64;
		if (f > len - 10)
			return;
		p = a + d * f;
		f = alpha * bound(0, f / 50, 1) * bound(0, (len - f) / 60, 1);
		R_BeginPolygon("drac_glow", 0, FALSE);
		R_PolygonVertex(p + d * w, '0 0', dc_col, f);
		R_PolygonVertex(p + s - d * w * 0.2, '1 0', dc_col, f);
		R_PolygonVertex(p + s - d * w * 0.8, '1 1', dc_col, f * 0.4);
		R_PolygonVertex(p + d * w * 0.4, '0 1', dc_col, f * 0.6);
		R_EndPolygon();
		R_BeginPolygon("drac_glow", 0, FALSE);
		R_PolygonVertex(p + d * w, '0 0', dc_col, f);
		R_PolygonVertex(p - s - d * w * 0.2, '1 0', dc_col, f);
		R_PolygonVertex(p - s - d * w * 0.8, '1 1', dc_col, f * 0.4);
		R_PolygonVertex(p + d * w * 0.4, '0 1', dc_col, f * 0.6);
		R_EndPolygon();
	}
};

// The shape ds_* (Drac_Shape) as a warning. part 0 .. 1: how much of the time until the blow is over. First a dark layer (a bright floor),
// then light (a dark one), an edge, and a fill that reaches the edge at the blow
void(float part, float a) Drac_Tele =
{
	float yaw = ds_yaw, half = ds_half, r1 = ds_r1, r0 = ds_r0;
	vector org = ds_org, keep = dc_col;
	float pulse = (part > 0.65) ? 0.75 + 0.25 * sin(cltime * 26) : 1;
	part = bound(0, part, 1);
	dc_col = '0.05 0 0.01';
	Drac_Band("drac_dark", org, r0, r1, yaw, half, 0.42 * a, 0.42 * a);
	dc_col = keep;
	Drac_Band("drac_glow", org, r0, r1, yaw, half, 0.05 * a, 0.15 * a);
	Drac_Band("drac_glow", org, r0, r0 + (r1 - r0) * part, yaw, half, 0.06 * a, 0.34 * a * pulse);
	Drac_Band("drac_glow", org, max(r0, r1 - 9), r1, yaw, half, 0.5 * a * pulse, 0.95 * a * pulse);
	if (r0 > 0)
		Drac_Band("drac_glow", org, r0, r0 + 7, yaw, half, 0.9 * a * pulse, 0.4 * a * pulse);
	if (half < 180)
	{
		org = Drac_OnFloor(org);
		Drac_Strip("drac_glow", org, org + Drac_Dir(yaw - half) * r1, 3.5, 0.5 * a, 0.9 * a);
		Drac_Strip("drac_glow", org, org + Drac_Dir(yaw + half) * r1, 3.5, 0.5 * a, 0.9 * a);
	}
};
// a safe place: gold, calm
void(vector org, float r, float a) Drac_Haven =
{
	float pulse = 0.85 + 0.15 * sin(cltime * 5);
	dc_col = C_SAFE;
	Drac_Band("drac_glow", org, 0, r, 0, 180, 0.10 * a, 0.20 * a * pulse);
	Drac_Band("drac_glow", org, r - 9, r, 0, 180, 0.45 * a, 0.95 * a * pulse);
	Drac_Wall("drac_glow", org, r, 46, 0.30 * a * pulse, 0);
};

// a round thing of iron: profile radius / height, for braziers the map doesn't have
void(vector org, float r0, float z0, float r1, float z1, vector col) Drac_Lathe =
{
	float i, n = 10, s;
	vector d, p, q, lp = '0 0 0', lq = '0 0 0', c;
	for (i = 0; i <= n; i++)
	{
		d = Drac_Dir(360 * i / n);
		p = org + d * r0 + [0, 0, z0];
		q = org + d * r1 + [0, 0, z1];
		if (i)
		{
			s = 0.7 + 0.3 * (d * '0.6 0.8 0');
			c = col * s;
			R_BeginPolygon("drac_solid", 0, FALSE);
			R_PolygonVertex(lp, '0 0', c, 1);
			R_PolygonVertex(p, '1 0', c, 1);
			R_PolygonVertex(q, '1 1', c, 1);
			R_PolygonVertex(lq, '0 1', c, 1);
			R_EndPolygon();
		}
		lp = p;
		lq = q;
	}
};

// ------------------------------------------------------------------------------------------------
// What the server says. Must match Dracula_SendEntity (sv_dracula.qc)
// ------------------------------------------------------------------------------------------------
vector() Drac_ReadPos =
{
	vector v;
	v_x = readshort();
	v_y = readshort();
	v_z = readshort();
	return v;
};
string(entity e) Drac_ModelOf =
{
	if (e.d_who)
		return e.d_out ? "models/quazzon_out_m.glb" : "models/quazzon_m.glb";
	return e.d_form ? "models/dracula_beast.glb" : "models/dracula_count.glb";
};
float() Drac_PreDraw;
void(float isnew) Dracula_Parse =
{
	float bits = readbyte(), a, k, was;
	vector v;

	if (bits & DF_INFO)
	{
		self.d_who = readbyte();
		v = Drac_ReadPos();
		a = readshort() / 100;
		Drac_Room(v, a);
		dr_pillar = readbyte();
		dr_ownfires = readbyte();
		for (k = 0; k < DRAC_BRAZIERS; k++)
			dr_brazier[k] = Drac_ReadPos();
	}
	if (bits & DF_HEALTH)
	{
		a = readshort() / 30000;
		self.max_health = readfloat();
		self.health = ceil(self.max_health * a);
	}
	if (bits & DF_MOVE)
	{
		self.d_from = Drac_ReadPos();
		self.d_to = Drac_ReadPos();
		self.d_mv_t0 = readfloat();
		self.d_speed = readshort();
		self.d_arc = readbyte() * 4;
		self.d_face = readshort() / 100;
	}
	if (bits & DF_ACT)
	{
		was = self.d_act;
		self.d_act = readbyte();
		a = readfloat();
		if (a != self.d_act_t0 || was != self.d_act)
			self.d_oldt = (time - a > 1) ? time - a : 0; // came into sight in the middle of it: what is past stays past
		self.d_act_t0 = a;
		self.d_act_yaw = readshort() / 100;
		self.d_act_org = Drac_ReadPos();
		self.d_aim = Drac_ReadPos();
		self.d_act_n = readbyte();
		self.d_act_hit = readbyte() / 10;
		self.d_target_n = readentitynum();
	}
	if (bits & DF_STATE)
	{
		was = self.d_mode;
		self.d_mode = readbyte();
		self.d_phase = readbyte();
		a = readbyte();
		self.d_form = a & 1;
		self.d_hidden = (a & 2) ? TRUE : FALSE;
		self.d_raging = (a & 4) ? TRUE : FALSE;
		self.d_out = (a & 8) ? TRUE : FALSE;
		self.d_wallfire = (a & 16) ? TRUE : FALSE;
		a = readbyte();
		self.d_pillars = a & 15;
		self.d_fires = floor(a / 16);
		self.d_fight_t0 = readfloat();
		self.d_mode_t0 = readfloat();
		self.d_victim_n = readentitynum();
		self.d_healer_n = readentitynum();
		self.d_song_t0 = readfloat();
		if (!isnew && self.d_who && was == QS_AWAY && self.d_mode == QS_RUN)
			dc_enter_t = time;
	}
	if (bits & DF_MARK)
	{
		self.d_marks_n = readbyte();
		self.d_marked_t0 = readfloat();
		self.d_mark_n0 = readentitynum();
		self.d_mark_n1 = readentitynum();
		self.d_mark_n2 = readentitynum();
	}
	if (bits & DF_SAY)
	{
		self.d_say = readbyte();
		self.d_say_t0 = readfloat();
	}
	if (isnew)
	{
		Drac_Prepare();
		self.d_isdrac = TRUE;
		if (self.d_who)
		{
			self.classname = "quazzon";
			self.displayname = "Quazzon the Firebeard";
			dc_quaz = self;
		}
		else
		{
			self.classname = "monster"; // for lock-on and everything else that looks for enemies
			self.giant = TRUE;          // ... but no plaque, he has a bar of his own (Dracula_Hud)
			self.displayname = "Count Dracula";
			dc_boss = self;
			dc_cracked = self.d_pillars;
			self.d_barhp = 1;
		}
		self.movetype = MOVETYPE_NONE;
		self.solid = SOLID_NOT;
		self.drawmask = MASK_ENGINE;
		self.predraw = Drac_PreDraw;
		self.worldlight = TRUE;
		self.d_shape_mdl = -1;
		self.d_known = FALSE;
		setorigin(self, Drac_MovePos(self, time));
		self.angles = [0, self.d_face, 0];
		if (timeofday_received)
			DayNight_ApplyLight(self);
	}
};

// ------------------------------------------------------------------------------------------------
// Clips
// ------------------------------------------------------------------------------------------------
float(string clip) Drac_ClipLen =
{
	float f = frameforname(self.modelindex, clip);
	return frameduration(self.modelindex, (f < 0) ? 0 : f);
};
void(string clip, float t, float loop, float ease) Drac_Clip =
{
	float f = frameforname(self.modelindex, clip), d;
	if (f < 0)
		f = max(0, frameforname(self.modelindex, "Idle"));
	d = frameduration(self.modelindex, f);
	if (f != self.frame)
	{
		self.frame2 = self.frame;
		self.frame2time = self.frame1time;
		self.g_blend = self.g_blend0 = self.d_known ? ease : 0;
		self.frame = f;
	}
	if (d <= 0.05)
		self.frame1time = 0;
	else if (loop)
		self.frame1time = t - floor(t / d) * d;
	else
		self.frame1time = bound(0, t, d - 0.04); // past its last frame a clip starts over
	self.g_blend = max(0, self.g_blend - frametime);
	if (self.g_blend0 > 0)
	{
		f = self.g_blend / self.g_blend0;
		self.lerpfrac = f * f * (3 - 2 * f);
	}
	else
		self.lerpfrac = 0;
};
void(float speed) Drac_Pose =
{
	float t = time - self.d_act_t0, stride, run;

	if (!self.d_who && !self.d_hidden && !self.d_form) // black clothes in a dark hall: a cold light of his own, from where you stand
		dynamiclight_add(self.origin + '0 0 78' + normalize(vPlayerOrigin - self.origin) * 58, 170, '0.62 0.50 0.54');

	if (self.d_act && !(self.d_mode == DM_WIPE && !self.d_who && t > 2.6))
	{
		Drac_Act(self.d_act);
		if (da_loop)
			Drac_Clip(da_clip, t, TRUE, 0.25);
		else
			Drac_Clip(da_clip, Drac_ClipPart(self.d_act, t) * Drac_ClipLen(da_clip), FALSE, 0.18);
		return;
	}
	if (!self.d_who)
	{
		if (self.d_mode == DM_THRONE || self.d_mode == DM_TALK || self.d_mode == DM_WIPE)
		{
			Drac_Clip("Sit", time, TRUE, 0.5);
			return;
		}
		if (self.d_mode == DM_DYING || self.d_mode == DM_GONE)
		{
			Drac_Clip("Death", 999, FALSE, 0.2);
			return;
		}
	}
	if (speed > 12)
	{
		run = (self.d_who && speed > 170);
		stride = self.d_who ? (run ? DRAC_STRIDE_QUAZRUN : DRAC_STRIDE_QUAZ) : (self.d_form ? DRAC_STRIDE_BEAST : DRAC_STRIDE);
		self.d_step += frametime * speed / stride;
		self.d_step -= floor(self.d_step);
		Drac_Clip(run ? "Run" : "Walk", self.d_step * Drac_ClipLen(run ? "Run" : "Walk"), TRUE, 0.25);
		return;
	}
	Drac_Clip("Idle", time, TRUE, 0.35);
};

#define Drac_When(x) (self.d_oldt < (x) && t >= (x))

vector() Drac_ChestAt = // the middle of his body
{
	return self.origin + [0, 0, self.d_who ? 40 : self.d_form ? 105 : 44];
};
vector() Drac_Mouth =
{
	float tag = gettagindex(self, "Head");
	if (tag)
		return gettaginfo(self, tag);
	return self.origin + Drac_Dir(self.angles_y) * (self.d_form ? 70 : 6) + [0, 0, self.d_form ? 140 : 62];
};

// ------------------------------------------------------------------------------------------------
// The moves: noise, dust, fire, and what is drawn on the floor. t seconds into the move
// ------------------------------------------------------------------------------------------------
void(float t) Drac_BossFX =
{
	float act = self.d_act, k, i, u, d0, d1, yaw, hit;
	vector v, w, dir;

	Drac_Act(act);
	hit = self.d_act_hit ? self.d_act_hit : da_t[0];
	if (da_sev >= 2 && Drac_When(0.01))
		Drac_SndMe("drac_warn", (da_sev == 3) ? 0.9 : 0.55);

	// the blow and its shape
	if (act == DA_CLAW || act == DA_COMBO || act == DA_AMBUSH || act == DA_SWEEP)
	{
		for (k = 0; k < da_n; k++)
		{
			if (Drac_When(da_t[k] - 0.10))
			{
				Drac_Snd((act == DA_SWEEP) ? "beast_sweep" : "drac_claw", self.origin + '0 0 40', 1, 0.7);
				if (act == DA_SWEEP)
					Giant_Shake(self.origin, 0.35, 700);
			}
		}
		d0 = 0;
		for (k = 0; k < da_n; k++)
		{
			if (t < da_t[k])
			{
				u = (t - d0) / (da_t[k] - d0);
				self.d_act_org = self.origin; // goes with him: as the server does it
				self.d_act_yaw = self.angles_y;
				Drac_Shape(self);
				dc_col = C_DANGER;
				Drac_Tele(u, (act == DA_CLAW) ? 0.55 : 0.85);
				break;
			}
			d0 = da_t[k];
		}
	}
	else if (act == DA_SLAM || act == DA_STOMP || act == DA_FALL || act == DA_TRANSFORM)
	{
		if (t < hit)
		{
			Drac_Shape(self);
			dc_col = (act == DA_FALL) ? C_DEADLY : C_DANGER;
			Drac_Tele(t / hit, 1);
			Drac_Decal("drac_rune", ds_org, ds_r1 * 1.02, cltime * 24, 0.55);
			if (act == DA_FALL)
				Drac_Decal("drac_twirl", ds_org, ds_r1 * 1.3 * (1.4 - 0.7 * t / hit), cltime * -260, 0.8);
		}
		if (Drac_When(hit))
		{
			Drac_Shape(self);
			v = ds_org;
			v_z = dr_org_z + 4;
			Drac_Snd("beast_slam", v, 1, 0.3);
			pointparticles(dc_fx_slam, v, '0 0 1', (act == DA_TRANSFORM) ? 0.5 : 1);
			pointparticles(dc_fx_rubble, v, '0 0 1', 1);
			Giant_Shake(v, (act == DA_FALL) ? 1.4 : 1, 1500);
			if (act == DA_TRANSFORM)
			{
				Drac_Snd("beast_roar", v, 1, 0.2);
				pointparticles(dc_fx_blood, self.origin + '0 0 80', '0 0 1', 6);
				pointparticles(dc_fx_bats, self.origin + '0 0 80', '0 0 1', 2);
			}
		}
		if (act == DA_STOMP && t >= hit) // the ring that runs over the floor
		{
			u = ds_r1 = 175 + (t - hit) * DRAC_WAVE_SPEED;
			if (u < DRAC_WAVE_MAX + 60)
			{
				i = bound(0, (DRAC_WAVE_MAX + 60 - u) / 160, 1);
				dc_col = '0.05 0 0.01';
				Drac_Band("drac_dark", self.d_act_org, max(0, u - 30), u + 26, 0, 180, 0.5 * i, 0.5 * i);
				dc_col = C_DANGER;
				Drac_Wall("drac_glow", self.d_act_org, u, 34, 0.9 * i, 0.05);
				Drac_Band("drac_glow", self.d_act_org, max(0, u - 90), u, 0, 180, 0, 0.55 * i);
			}
		}
		if (act == DA_TRANSFORM && t < hit)
		{
			if (Drac_When(0.05))
				Drac_Snd("drac_transform", self.origin, 1, 0.2);
			if (self.d_fx_next < time)
			{
				self.d_fx_next = time + 0.08;
				pointparticles(dc_fx_blood, self.origin + [crandom() * 26, crandom() * 26, 10 + random() * 70], '0 0 1', 1);
			}
			dynamiclight_add(self.origin + '0 0 60', 160 + 300 * t / hit, '1.1 0.12 0.08' * (t / hit));
		}
	}
	else if (act == DA_MISTOUT || act == DA_ASCEND)
	{
		if (Drac_When(0.05))
			Drac_Snd((act == DA_ASCEND) ? "beast_wing" : "drac_mist", self.origin, 1, 0.5);
		if (act == DA_MISTOUT && self.d_fx_next < time)
		{
			self.d_fx_next = time + 0.03;
			pointparticles(dc_fx_mist, self.origin + '0 0 34', '0 0 1', 1);
		}
	}
	else if (act == DA_GONE)
	{
		if (self.d_aim != '0 0 0' && self.d_fx_next < time) // he gathers here
		{
			self.d_fx_next = time + 0.03;
			pointparticles(dc_fx_mist, self.d_aim + '0 0 30', '0 0 1', 1);
		}
		if (self.d_aim != '0 0 0')
		{
			dc_col = C_DANGER;
			Drac_Decal("drac_ring", self.d_aim, 60, cltime * 60, 0.8);
			Drac_Decal("drac_twirl", self.d_aim, 92, cltime * -300, 0.7);
		}
	}
	else if (act == DA_MISTIN)
	{
		if (Drac_When(0.01))
		{
			Drac_Snd("drac_mist", self.origin, 1, 0.5);
			pointparticles(dc_fx_mist, self.origin + '0 0 34', '0 0 1', 8);
			pointparticles(dc_fx_bats, self.origin + '0 0 40', '0 0 1', 0.6);
		}
	}
	else if (act == DA_HELLFIRE)
	{
		if (dc_len_t0 != self.d_act_t0)
		{
			dc_len_t0 = self.d_act_t0;
			dc_fan_org = self.d_act_org;
			dc_fan_yaw = self.d_act_yaw;
			v = self.d_act_org + '0 0 44';
			for (k = 0; k < 3; k++)
				for (i = 0; i < Drac_FanBalls(k); i++)
				{
					traceline(v, v + Drac_Dir(Drac_FanYaw(self.d_act_yaw, k, i)) * DRAC_BALL_REACH, MOVE_NOMONSTERS, world);
					dc_len[k * 7 + i] = trace_fraction * DRAC_BALL_REACH;
				}
		}
		v = Drac_OnFloor(self.d_act_org);
		for (k = 0; k < 3; k++)
		{
			hit = DRAC_FAN_FIRST + DRAC_FAN_EVERY * k;
			if (t < hit - 1.3 || t >= hit)
				continue;
			u = (t - hit + 1.3) / 1.3;
			for (i = 0; i < Drac_FanBalls(k); i++)
			{
				dir = Drac_Dir(Drac_FanYaw(self.d_act_yaw, k, i));
				w = v + dir * dc_len[k * 7 + i];
				dc_col = '0.05 0 0.01';
				Drac_Strip("drac_dark", v + dir * 34, w, DRAC_BALL_LANE, 0.36 * u, 0.36 * u);
				dc_col = C_DANGER;
				Drac_Strip("drac_glow", v + dir * 34, w, DRAC_BALL_LANE, 0.24 * u, 0.12 * u);
				Drac_Strip("drac_glow", v + dir * 34, v + dir * (34 + (dc_len[k * 7 + i] - 34) * u), 7, 0.8 * u, 0.5 * u);
			}
		}
		if (Drac_When(DRAC_FAN_FIRST) || Drac_When(DRAC_FAN_FIRST + DRAC_FAN_EVERY) || Drac_When(DRAC_FAN_FIRST + 2 * DRAC_FAN_EVERY))
		{
			Drac_Snd("drac_fire", self.origin + '0 0 44', 1, 0.4);
			Giant_Shake(self.origin, 0.3, 800);
		}
		dynamiclight_add(self.origin + '0 0 50', 220, '1 0.4 0.1' * 0.8);
	}
	else if (act == DA_BATSTORM)
	{
		Drac_Shape(self);
		if (Drac_When(DRAC_BATS_FROM - 0.4))
			Drac_Snd("drac_bats", self.origin, 1, 0.3);
		dc_col = C_DANGER;
		if (t < DRAC_BATS_TO)
			Drac_Tele((t < DRAC_BATS_FROM) ? t / DRAC_BATS_FROM : 1, (t < DRAC_BATS_FROM) ? 0.9 : 0.6);
		Drac_Shape(self);
		if (t < DRAC_BATS_FROM)
			Drac_Haven(ds_org, DRAC_BATS_R0 - 8, 0.4);
	}
	else if (act == DA_MARK && Drac_When(hit))
		Drac_Snd("drac_mark", self.origin, 1, 0.2);
	else if ((act == DA_CALL || act == DA_LAUGH) && Drac_When(0.05))
	{
		Drac_Snd("drac_laugh", self.origin, 1, 0.3);
		if (act == DA_LAUGH) // nobody is left
			Drac_SndMe("wipe", 1);
	}
	else if (act == DA_BITE)
	{
		v = Drac_EntPos(self.d_target_n);
		if (t < hit && dc_found)
		{
			dc_col = '0.05 0 0.01';
			Drac_Strip("drac_dark", Drac_OnFloor(self.origin), Drac_OnFloor(v), 20, 0.4, 0.4);
			dc_col = C_DANGER;
			Drac_Strip("drac_glow", Drac_OnFloor(self.origin), Drac_OnFloor(v), 20, 0.12, 0.35);
			Drac_Chevrons(self.origin, v, 18, 0.9);
			Drac_Decal("drac_ring", v, 62, 0, 0.6 + 0.4 * sin(cltime * 14));
		}
		if (Drac_When(hit))
			Drac_Snd("drac_bite", self.origin, 1, 0.5);
	}
	else if (act == DA_DRAIN)
	{
		v = Drac_EntPos(self.d_target_n) + '0 0 48';
		if (Drac_When(0.01))
			Drac_Snd("drac_drain", self.origin, 1, 0.4);
		if (self.d_fx_next < time)
		{
			self.d_fx_next = time + 0.1;
			pointparticles(dc_fx_blood, v, normalize(self.origin + '0 0 50' - v), 0.6);
		}
		dc_col = C_BLOOD;
		Drac_Sprite("drac_ball", v, 40 + 8 * sin(cltime * 12), 40, 0.7);
		dc_col = C_DANGER;
		Drac_Decal("drac_ring", self.origin, 70, cltime * 90, 0.8);
	}
	else if (act == DA_SHAKEN || act == DA_STUN || act == DA_HEART)
	{
		if (Drac_When(0.01))
			Drac_Snd((act == DA_HEART) ? "beast_hurt" : "drac_hurt", self.origin, 1, 0.4);
		if (act == DA_HEART) // it beats, and you can see it
		{
			u = cltime * 1.7 - floor(cltime * 1.7);
			d1 = max(0, 1 - u * 3) + max(0, 0.7 - fabs(u - 0.32) * 5);
			v = Drac_ChestAt();
			dc_col = '1 0.12 0.10';
			Drac_Sprite("drac_ball", v, 60 + 50 * d1, 60 + 50 * d1, 0.75);
			dc_col = '1 0.7 0.5';
			Drac_Sprite("drac_flare", v, 46 + 34 * d1, 46 + 34 * d1, 0.9);
			dynamiclight_add(v, 260 + 160 * d1, '1.2 0.14 0.1');
			if (dc_glow_next < time)
			{
				dc_glow_next = time + 0.59;
				Drac_Snd("heartbeat", v, 0.9, 0.4);
			}
		}
	}
	else if (act == DA_ECLIPSE)
	{
		if (Drac_When(0.02))
			Drac_Snd("drac_eclipse", self.origin, 1, 0);
		if (Drac_When(hit))
		{
			Drac_SndMe("beast_slam", 1);
			Giant_Shake(vPlayerOrigin, 1.2, 1000);
			pointparticles(dc_fx_bats, dr_org + '0 0 300', '0 0 -1', 3);
		}
		if (self.d_fx_next < time)
		{
			self.d_fx_next = time + 0.06;
			pointparticles(dc_fx_mist, self.origin + '0 0 20', '0 0 -1', 1);
		}
		dynamiclight_add(self.origin + '0 0 60', 330, '0.9 0.08 0.14');
	}
	else if (act == DA_BREATH)
	{
		dir = Drac_Dir(self.d_act_n ? 1 : -1);
		yaw = Drac_BreathYaw(self, t);
		dc_col = C_DANGER;
		if (t < DRAC_BREATH_TO)
		{
			// what will still burn
			d0 = self.d_act_yaw + (self.d_act_n ? 1 : -1) * (DRAC_BREATH_SWING * 0.5 + DRAC_BREATH_HALF); // where it ends
			d1 = angle_diff(yaw, d0);
			if (self.d_act_n)
				d1 = d1 - floor(d1 / 360) * 360;
			else
				d1 = d1 - ceil(d1 / 360) * 360;
			dc_col = '0.05 0 0.01';
			Drac_Band("drac_dark", self.d_act_org, 60, DRAC_BREATH_REACH, yaw + d1 * 0.5, fabs(d1) * 0.5, 0.36, 0.30);
			dc_col = C_DANGER;
			Drac_Band("drac_glow", self.d_act_org, 60, DRAC_BREATH_REACH, yaw + d1 * 0.5, fabs(d1) * 0.5, 0.05, 0.10);
			// where it is, or starts
			u = (t < DRAC_BREATH_FROM) ? 0.35 + 0.3 * sin(cltime * 12) : 0.9;
			Drac_Band("drac_glow", self.d_act_org, 60, DRAC_BREATH_REACH, yaw, DRAC_BREATH_HALF, 0.20 * u, 0.42 * u);
			Drac_Strip("drac_glow", Drac_OnFloor(self.d_act_org), Drac_OnFloor(self.d_act_org) + Drac_Dir(yaw - DRAC_BREATH_HALF) * DRAC_BREATH_REACH, 5, 0.5, 0.9);
			Drac_Strip("drac_glow", Drac_OnFloor(self.d_act_org), Drac_OnFloor(self.d_act_org) + Drac_Dir(yaw + DRAC_BREATH_HALF) * DRAC_BREATH_REACH, 5, 0.5, 0.9);
			// which way: arrow heads along two arcs
			for (k = 0; k < 7; k++)
			{
				u = (k + cltime * 1.1 - floor(cltime * 1.1)) * 26 + 16;
				if (u > fabs(d1) - 6)
					break;
				u = yaw + (self.d_act_n ? u : 0 - u);
				v = Drac_OnFloor(self.d_act_org);
				w = Drac_Dir(u + (self.d_act_n ? 7 : -7));
				Drac_Strip("drac_glow", v + Drac_Dir(u) * 215, v + w * 250, 5, 0.3, 1);
				Drac_Strip("drac_glow", v + Drac_Dir(u) * 285, v + w * 250, 5, 0.3, 1);
				Drac_Strip("drac_glow", v + Drac_Dir(u) * 425, v + w * 460, 6, 0.3, 1);
				Drac_Strip("drac_glow", v + Drac_Dir(u) * 495, v + w * 460, 6, 0.3, 1);
			}
		}
		if (Drac_When(DRAC_BREATH_FROM - 0.1))
			sound(self, CHAN_WEAPON, "dusk/beast_breath.wav", 1, 0.2);
		if (t >= DRAC_BREATH_FROM - 0.1 && t < DRAC_BREATH_TO && self.d_fx_next < time)
		{
			self.d_fx_next = time + 0.03;
			v = Drac_Mouth();
			w = self.d_act_org + Drac_Dir(yaw) * 620;
			w_z = dr_org_z + 14;
			dir = normalize(w - v);
			pointparticles(dc_fx_breath, v + dir * 40, dir, 1);
			dynamiclight_add(v + dir * 330, 420 + random() * 60, '1 0.36 0.10');
			Giant_Shake(self.origin, 0.16, 1200);
		}
	}
	else if (act == DA_LEAP)
	{
		if (Drac_When(0.25))
			Drac_Snd("beast_wing", self.origin, 1, 0.3);
		if (t < 1.3)
		{
			dc_col = C_DANGER;
			Drac_Decal("drac_ring", self.d_aim, 110, 0, 0.7);
		}
		if (Drac_When(1.3))
		{
			Drac_Snd("beast_slam", self.d_aim, 0.7, 0.4);
			pointparticles(dc_fx_slam, Drac_OnFloor(self.d_aim), '0 0 1', 0.4);
			Giant_Shake(self.d_aim, 0.6, 1100);
		}
	}
	else if (act == DA_GUST)
	{
		if (t < hit)
		{
			// behind a pillar the wind can't reach you
			for (k = 0; k < 4; k++)
			{
				v = Drac_PillarPos(k) - self.d_act_org;
				d0 = Drac_Flat(v);
				if (d0 < dr_pillar + 40)
					continue;
				dc_col = C_SAFE;
				u = atan2(dr_pillar * 0.92, d0) * (180 / M_PI);
				Drac_Band("drac_glow", self.d_act_org, d0 + dr_pillar * 0.9, 980, Drac_YawOf(v), u, 0.34, 0.16);
			}
			dc_col = C_DANGER;
			for (k = 0; k < 12; k++)
				Drac_Chevrons(self.d_act_org + Drac_Dir(k * 30 + 15) * 90, self.d_act_org + Drac_Dir(k * 30 + 15) * 560, 16, 0.45 + 0.4 * t / hit);
			if (Drac_When(0.5) || Drac_When(1.3) || Drac_When(2.0))
				Drac_Snd("beast_wing", self.origin, 0.8, 0.3);
		}
		if (Drac_When(hit))
		{
			Drac_Snd("beast_wing", self.origin, 1, 0.1);
			Drac_Snd("beast_roar", self.origin, 0.7, 0.3);
			Giant_Shake(self.origin, 0.9, 1500);
			for (k = 0; k < 16; k++)
				pointparticles(dc_fx_gust, self.origin + Drac_Dir(k * 22.5) * 70 + '0 0 40', Drac_Dir(k * 22.5), 1);
		}
	}
	else if (act == DA_SHADOW)
	{
		v = Drac_EntPos(self.d_target_n);
		if (dc_found)
		{
			u = bound(0, t / DRAC_SHADOW_TIME, 1);
			dc_col = '0 0 0';
			Drac_Band("drac_dark", v, 0, 90 + 60 * u, 0, 180, 0.75, 0.5);
			Drac_Band("drac_dark", v, 90 + 60 * u, DRAC_DIVE_R, 0, 180, 0.5, 0);
			dc_col = C_DANGER;
			Drac_Band("drac_glow", v, DRAC_DIVE_R - 7, DRAC_DIVE_R, 0, 180, 0.4, 0.4 + 0.5 * u);
			Drac_Decal("drac_twirl", v, DRAC_DIVE_R * 0.9, cltime * -220, 0.5);
		}
		// the pillars he has not broken yet
		for (k = 0; k < 4; k++)
		{
			if (self.d_pillars & Drac_Bit(k))
				continue;
			dc_col = C_SAFE;
			Drac_Band("drac_glow", Drac_PillarPos(k), DRAC_DIVE_PILLAR - 12, DRAC_DIVE_PILLAR - 4, 0, 180, 0.2, 0.55 + 0.3 * sin(cltime * 6));
		}
		if (self.d_fx2_next < time)
		{
			self.d_fx2_next = time + 0.9;
			Drac_Snd("beast_wing", dr_org + '0 0 400', 0.8, 0.2);
		}
	}
	else if (act == DA_ROAR)
	{
		if (t < hit)
		{
			for (k = 0; k < DRAC_BRAZIERS; k++)
				if (self.d_fires & Drac_Bit(k))
					Drac_Haven(dr_brazier[k], DRAC_FIRELIGHT, 1);
			dc_col = C_DEADLY;
			u = t * 0.9 - floor(t * 0.9);
			Drac_Band("drac_glow", self.origin, 700 * (1 - u), 700 * (1 - u) + 60, 0, 180, 0, 0.3 * u); // he draws breath
			if (Drac_When(0.05))
				Drac_Snd("beast_wing", self.origin, 0.6, 0.3);
		}
		if (Drac_When(hit))
		{
			Drac_Snd("beast_roar", self.origin, 1, 0);
			Giant_Shake(self.origin, 1.3, 1800);
		}
	}
	else if (act == DA_COLLAPSE)
	{
		if (Drac_When(0.05))
		{
			Drac_Snd("beast_death", self.origin, 1, 0.1);
			Drac_Snd("phase_sting", dr_org, 1, 0);
		}
		if (self.d_fx_next < time && t > 1.6)
		{
			self.d_fx_next = time + 0.04;
			pointparticles(dc_fx_mist, self.origin + [crandom() * 70, crandom() * 70, random() * 90], '0 0 1', 2);
			pointparticles(dc_fx_ash, self.origin + [crandom() * 60, crandom() * 60, random() * 80], '0 0 1', 1);
		}
	}
	else if (act == DA_RISE && Drac_When(1.6))
		Drac_Snd("phase_sting", dr_org, 1, 0);
	else if (act == DA_DEATH)
	{
		if (Drac_When(0.02))
		{
			Drac_SndMe("kill_dracula", 1);
			Giant_Shake(self.origin, 0.7, 1500);
		}
		for (k = 0; k < 6; k++) // the clock in the tower: it has never struck before
			if (Drac_When(2.6 + k * 1.5))
				Drac_Snd("bell_toll", dr_org + '0 0 700', 1, 0);
		if (t > 1.2 && t < 9 && self.d_fx_next < time)
		{
			self.d_fx_next = time + 0.05;
			pointparticles(dc_fx_ash, self.origin + [crandom() * 14, crandom() * 14, 8 + random() * 54], '0 0 1', bound(0.3, (t - 1.2) / 3, 2));
		}
	}

	// fire of the last stand: he bleeds light
	if (self.d_phase == 3 && !self.d_hidden && self.d_mode == DM_FIGHT && self.d_fx2_next < time)
	{
		self.d_fx2_next = time + 0.12;
		pointparticles(dc_fx_ember, self.origin + [crandom() * 12, crandom() * 12, 20 + random() * 40], '0 0 1', 1);
	}
};

// Hellfire's balls fly on when the move is over
void() Drac_Balls =
{
	float k, i, d, od, t;
	vector org, dir;
	if (dc_len_t0 <= 0)
		return;
	t = time - dc_len_t0;
	if (t < DRAC_FAN_FIRST || t > 8)
		return;
	for (k = 0; k < 3; k++)
	{
		d = (t - DRAC_FAN_FIRST - DRAC_FAN_EVERY * k) * DRAC_BALL_SPEED;
		if (d <= 0)
			continue;
		od = d - frametime * DRAC_BALL_SPEED;
		for (i = 0; i < Drac_FanBalls(k); i++)
		{
			dir = Drac_Dir(Drac_FanYaw(dc_fan_yaw, k, i));
			org = dc_fan_org + '0 0 44' + dir * min(d, dc_len[k * 7 + i]);
			if (d >= dc_len[k * 7 + i])
			{
				if (od < dc_len[k * 7 + i])
				{
					pointparticles(dc_fx_burst, org, '0 0 0' - dir, 0.3);
					if (i % 2)
						pointsound(org, "magic/fireball_explode.wav", 0.5, 0.8);
				}
				continue;
			}
			dc_col = '1 0.35 0.08';
			Drac_Sprite("drac_ball", org, 44, 44, 0.85);
			Drac_Sprite("drac_ball", org - dir * 26, 30, 30, 0.5);
			Drac_Sprite("drac_ball", org - dir * 46, 20, 20, 0.3);
			dc_col = '1 0.85 0.55';
			Drac_Sprite("drac_ball", org, 20, 20, 1);
			// its lane, burning out behind it
			dc_col = C_DANGER;
			Drac_Strip("drac_glow", Drac_OnFloor(org - dir * min(d, 200)), Drac_OnFloor(org), DRAC_BALL_LANE * 0.8, 0, 0.35);
			Drac_Strip("drac_glow", Drac_OnFloor(org), Drac_OnFloor(dc_fan_org + dir * dc_len[k * 7 + i]), DRAC_BALL_LANE, 0.22, 0.10);
			if (i % 3 == 1)
				dynamiclight_add(org, 210, '0.9 0.34 0.09');
		}
	}
};

void(vector org, float r, float a) Drac_Dome;
void(float t) Drac_QuazFX =
{
	float act = self.d_act, u;
	vector v, w;

	if (act == QA_SMASH && Drac_When(0.6))
	{
		Drac_Snd("hammer_ring", self.origin + '0 0 40', 0.8, 0.7);
		pointparticles(dc_fx_holy, self.origin + Drac_Dir(self.angles_y) * 60 + '0 0 30', '0 0 1', 0.6);
	}
	else if (act == QA_THROW)
	{
		w = self.origin + Drac_Dir(self.angles_y) * 20 + '0 0 60';
		if (t >= 0.6 && t < 0.6 + DRAC_VIAL_FLY)
		{
			u = (t - 0.6) / DRAC_VIAL_FLY;
			v = w + (self.d_aim - w) * u + [0, 0, 260 * u * (1 - u)];
			dc_col = '1 0.9 0.6';
			Drac_Sprite("drac_flare", v, 22, 22, 0.9);
			dynamiclight_add(v, 120, '0.8 0.6 0.25');
		}
		if (Drac_When(0.6 + DRAC_VIAL_FLY))
		{
			Drac_Snd("holy_burst", self.d_aim, 1, 0.5);
			pointparticles(dc_fx_holy, self.d_aim + '0 0 8', '0 0 1', 3);
		}
	}
	else if (act == QA_PLANT || act == QA_HOLD)
	{
		if (act == QA_PLANT && Drac_When(0.58))
		{
			Drac_Snd("hammer_ring", self.origin, 1, 0.2);
			Drac_Snd("shield_dome", self.origin, 1, 0.2);
			pointparticles(dc_fx_slam, Drac_OnFloor(self.origin), '0 0 1', 0.4);
			pointparticles(dc_fx_holy, self.origin + '0 0 20', '0 0 1', 5);
			Giant_Shake(self.origin, 0.6, 1100);
		}
		if (act == QA_HOLD || t > 0.58)
		{
			u = (act == QA_HOLD) ? bound(0, t / 0.5, 1) * 0.7 + 0.3 : 0.3;
			Drac_Dome(self.origin, self.d_act_n, u);
			dynamiclight_add(self.origin + '0 0 70', 420, '1.1 0.62 0.22');
			if (self.d_fx_next < time)
			{
				self.d_fx_next = time + 0.09;
				w = Drac_Dir(random() * 360) * self.d_act_n;
				pointparticles(dc_fx_ember, self.origin + w + '0 0 6', '0 0 1', 1);
			}
		}
	}
	if (!self.d_out && !self.d_hidden) // the fire in his beard gives a little light
		dynamiclight_add(self.origin + '0 0 62', 150 + 12 * sin(cltime * 17), '0.7 0.32 0.1');
};
// Quazzon's fire: half a ball over the hammer
void(vector org, float r, float a) Drac_Dome =
{
	float i, k, e0, e1, c0, s0, c1, s1, a0, a1, spin = cltime * 14;
	vector d, p, q, lp = '0 0 0', lq = '0 0 0';
	org = Drac_OnFloor(org);
	for (k = 0; k < 5; k++)
	{
		e0 = k / 5 * M_PI * 0.5;
		e1 = (k + 1) / 5 * M_PI * 0.5;
		c0 = cos(e0) * r;
		s0 = sin(e0) * r * 0.8;
		c1 = cos(e1) * r;
		s1 = sin(e1) * r * 0.8;
		a0 = a * (0.42 - 0.075 * k);
		a1 = a * (0.42 - 0.075 * (k + 1));
		for (i = 0; i <= 24; i++)
		{
			d = Drac_Dir(spin + i * 15);
			dc_col = (i % 2) ? '1 0.62 0.20' : '1 0.84 0.46';
			p = org + d * c0 + [0, 0, s0];
			q = org + d * c1 + [0, 0, s1];
			if (i)
			{
				R_BeginPolygon("drac_glow", 0, FALSE);
				R_PolygonVertex(lp, '0 0', dc_col, a0);
				R_PolygonVertex(p, '1 0', dc_col, a0 * 0.75);
				R_PolygonVertex(q, '1 1', dc_col, a1 * 0.75);
				R_PolygonVertex(lq, '0 1', dc_col, a1);
				R_EndPolygon();
			}
			lp = p;
			lq = q;
		}
	}
	dc_col = C_SAFE;
	Drac_Band("drac_glow", org, 0, r, 0, 180, 0.30 * a, 0.16 * a);
	Drac_Band("drac_glow", org, r - 10, r, 0, 180, 0.5 * a, a);
	Drac_Decal("drac_star", org, r * 0.95, cltime * -20, 0.7 * a);
	Drac_Decal("drac_rune", org, r * 0.62, cltime * 34, 0.6 * a);
};

// ------------------------------------------------------------------------------------------------
// Every frame: the Count, the Beast, Quazzon
// ------------------------------------------------------------------------------------------------
float() Drac_PreDraw =
{
	float t = time - self.d_act_t0, yaw, k, speed = 0, fade = 1, act = self.d_act, rate;
	vector p, d;
	string mdl;

	k = self.d_form + self.d_out * 2;
	if (k != self.d_shape_mdl)
	{
		self.d_shape_mdl = k;
		mdl = Drac_ModelOf(self);
		setmodel(self, mdl);
		if (self.d_who)
			setsize(self, '-16 -16 0', '16 16 60');
		else
			setsize(self, [self.d_form ? -66 : -16, self.d_form ? -66 : -16, 0], [self.d_form ? 66 : 16, self.d_form ? 66 : 16, Drac_Tall(self.d_form)]);
		self.view_ofs = [0, 0, self.d_form ? 105 : 44];
		self.d_known = FALSE; // no blend from a clip of the other body
		self.frame = self.frame2 = 0;
		self.lerpfrac = 0;
		self.g_blend = 0;
		if (!self.d_who)
			self.displayname = self.d_form ? "Dracula, the Beast" : "Count Dracula";
	}

	// place
	p = Drac_MovePos(self, time);
	d = p - self.origin;
	if (frametime > 0)
		speed = min(900, Drac_Flat(d) / frametime);
	if (self.d_known && vlen(d) < 170 && self.d_speed < 500 && !self.d_hidden)
		p = self.origin + d * min(1, frametime * 14); // a new way starts where the server had him, not where we have
	d = self.d_to - self.d_from;
	if (time - self.d_mv_t0 > vlen(d) / max(1, self.d_speed))
		speed = 0; // has arrived
	else if (time >= self.d_mv_t0)
		speed = self.d_speed;
	setorigin(self, p);

	yaw = self.d_face;
	if (act)
	{
		Drac_Act(act);
		if (!da_live && da_n)
			yaw = self.d_act_yaw;
	}
	else if (speed > 12 && self.d_who)
		yaw = Drac_YawOf(d);
	if (act == DA_BREATH)
		yaw = Drac_BreathYaw(self, t);
	k = angle_diff(self.angles_y, yaw);
	rate = self.d_known ? 420 * frametime : 360;
	self.angles_y = anglemod(self.angles_y + bound(0 - rate, k * (self.d_known ? min(1, frametime * 12) : 1), rate));
	self.angles_x = self.angles_z = 0;

	// how much of him is there
	if (self.d_mode == DM_GONE && !self.d_who)
		fade = 0;
	else if (self.d_hidden && act != DA_FALL)
		fade = 0;
	else if (act == DA_MISTOUT)
		fade = 1 - bound(0, (t - 0.25) / 0.45, 1);
	else if (act == DA_MISTIN)
		fade = bound(0, t / 0.4, 1);
	else if (act == DA_FALL)
		fade = bound(0, (t - 0.95) / 0.1, 1);
	else if (act == DA_ASCEND)
		fade = 1 - bound(0, (t - 0.95) / 0.25, 1);
	else if (act == DA_COLLAPSE)
		fade = 1 - bound(0, (t - 2.6) / 0.7, 1);
	else if (act == DA_DEATH)
		fade = 1 - bound(0, (t - 6.2) / 2.6, 1);
	else if (self.d_mode == DM_WIPE && !self.d_who && act == DA_NONE)
		fade = bound(0, (time - self.d_mode_t0 - 4.4) / 0.6, 1);
	if (self.d_who) // Quazzon comes and goes softly: at the window the map's own takes his place
	{
		self.d_fade = bound(0, self.d_fade + (self.d_hidden ? -2 : 3) * frametime, 1);
		fade = self.d_fade;
	}

	if (Drac_Here())
	{
		makevectors(getproperty(VF_ANGLES));
		dc_right = v_right;
		dc_up = v_up;
		if (act)
		{
			if (self.d_who)
				Drac_QuazFX(t);
			else
				Drac_BossFX(t);
		}
		else if (self.d_who)
			Drac_QuazFX(t);
	}
	if (act)
		self.d_oldt = t;
	if (fade <= 0)
	{
		self.d_known = FALSE;
		return PREDRAW_NEXT;
	}
	Drac_Pose(speed);
	self.d_known = TRUE;
	Net_AddEntityFaded(self, fade);
	return PREDRAW_NEXT;
};

// ---- pools of blood. Must match DracPool_SendEntity
float() DracPool_PreDraw =
{
	float age = time - self.d_born, r, a, burn;
	if (age > DRAC_POOL_TIME || !Drac_Here())
		return PREDRAW_NEXT;
	r = Drac_PoolR(age);
	burn = self.d_burnt ? bound(0, (time - self.d_burnt) / 1.1, 1) : 0;
	a = bound(0, age / 0.4, 1) * (1 - burn);
	if (!self.d_popped)
	{
		self.d_popped = TRUE;
		if (age < 1)
			Drac_Snd("blood_pool", self.origin, 0.8, 0.8);
	}
	dc_col = '0.30 0.005 0.02';
	Drac_Decal("drac_pool", self.origin, r * 1.22, self.angles_y, 0.92 * a);
	dc_col = '0.55 0.02 0.03';
	Drac_Decal("drac_pool", self.origin + '0 0 0.5', r * 0.86, self.angles_y + 70, 0.6 * a);
	// its real edge
	dc_col = (age < DRAC_POOL_SAFE) ? C_DANGER : C_DEADLY;
	Drac_Band("drac_glow", self.origin, r - 6, r, 0, 180, 0.25 * a, (0.6 + 0.25 * sin(cltime * 6)) * a);
	if (age < DRAC_POOL_SAFE) // not yet: how far it will reach
		Drac_Band("drac_glow", self.origin, DRAC_POOL_R - 6, DRAC_POOL_R, 0, 180, 0.2, 0.5);
	if (self.d_burnt)
	{
		dc_col = '1 0.8 0.4';
		Drac_Band("drac_glow", self.origin, 0, DRAC_POOL_R, 0, 180, 0.8 * (1 - burn), 0.3 * (1 - burn));
	}
	else if (self.d_fx_next < time)
	{
		self.d_fx_next = time + 0.22;
		pointparticles(dc_fx_blood, Drac_OnFloor(self.origin + Drac_Dir(random() * 360) * r * random()), '0 0 1', 0.25);
	}
	return PREDRAW_NEXT;
};
void(float isnew) DracPool_Parse =
{
	vector v = Drac_ReadPos();
	float a = readfloat(), b = readfloat();
	self.d_born = a;
	self.d_burnt = b;
	if (!isnew)
		return;
	Drac_Prepare();
	self.classname = "dracpool";
	self.solid = SOLID_NOT;
	self.movetype = MOVETYPE_NONE;
	self.drawmask = MASK_ENGINE;
	self.predraw = DracPool_PreDraw;
	self.angles = [0, floor(a * 97) % 360, 0];
	setorigin(self, v);
};

// ------------------------------------------------------------------------------------------------
// The room: braziers, fire along the walls, broken pillars, the black sun, morning
// ------------------------------------------------------------------------------------------------
void(vector org, float lit, float big, float seed) Drac_Brazier =
{
	float i;
	if (!dr_ownfires)
	{
		Drac_Lathe(org, 22, 0, 9, 8, '0.10 0.09 0.09');
		Drac_Lathe(org, 7, 8, 7, 34, '0.12 0.10 0.09');
		Drac_Lathe(org, 9, 34, 27, 54, '0.13 0.10 0.08');
		Drac_Lathe(org, 27, 54, 21, 52, lit ? '0.9 0.32 0.08' : '0.05 0.05 0.05');
		org_z += 50;
	}
	else
		org_z += 60; // the map's own: flames in its bowl
	if (!lit)
		return;
	dc_col = '1 0.40 0.10';
	for (i = 0; i < 4; i++)
		Drac_Flame(org + Drac_Dir(i * 90 + seed * 40) * 9, 20 * big, 46 * big, seed + i * 1.37, 0.75);
	dc_col = '1 0.78 0.40';
	Drac_Flame(org, 13 * big, 34 * big, seed + 0.7, 0.9);
	dc_col = '1 0.45 0.12';
	Drac_Sprite("drac_ball", org + '0 0 22', 74 * big, 74 * big, 0.28);
	if (!dr_ownfires || big > 1) // (the map's have a light of their own)
		dynamiclight_add(org + '0 0 40', (240 + 160 * (big - 1)) * (1 + 0.05 * sin(cltime * 13 + seed)), '1 0.48 0.16' * (dr_ownfires ? 0.5 : 1));
};
void() Drac_WallFire =
{
	float i, s, x, n, a;
	vector p;
	a = 0.8;
	// the strip that burns
	dc_col = C_DANGER;
	for (s = -1; s <= 1; s += 2)
	{
		Drac_Strip("drac_glow", Drac_OnFloor(Drac_World(0 - DRAC_HX, s * (DRAC_HY - DRAC_WALLFIRE * 0.5))), Drac_OnFloor(Drac_World(DRAC_HX, s * (DRAC_HY - DRAC_WALLFIRE * 0.5))), DRAC_WALLFIRE * 0.5, 0.34, 0.34);
		Drac_Strip("drac_glow", Drac_OnFloor(Drac_World(s * (DRAC_HX - DRAC_WALLFIRE * 0.5), 0 - DRAC_HY)), Drac_OnFloor(Drac_World(s * (DRAC_HX - DRAC_WALLFIRE * 0.5), DRAC_HY)), DRAC_WALLFIRE * 0.5, 0.34, 0.34);
		// its edge
		Drac_Strip("drac_glow", Drac_OnFloor(Drac_World(DRAC_WALLFIRE - DRAC_HX, s * (DRAC_HY - DRAC_WALLFIRE))), Drac_OnFloor(Drac_World(DRAC_HX - DRAC_WALLFIRE, s * (DRAC_HY - DRAC_WALLFIRE))), 3, 0.8, 0.8);
		Drac_Strip("drac_glow", Drac_OnFloor(Drac_World(s * (DRAC_HX - DRAC_WALLFIRE), DRAC_WALLFIRE - DRAC_HY)), Drac_OnFloor(Drac_World(s * (DRAC_HX - DRAC_WALLFIRE), DRAC_HY - DRAC_WALLFIRE)), 3, 0.8, 0.8);
	}
	// flames, one every hundred units
	n = 15;
	for (i = 0; i < n; i++)
	{
		x = (i + 0.5) / n * 2 * DRAC_HX - DRAC_HX;
		for (s = -1; s <= 1; s += 2)
		{
			p = Drac_OnFloor(Drac_World(x + sin(i * 7.7 + s) * 18, s * (DRAC_HY - 26 - 16 * fabs(sin(i * 3.1)))));
			dc_col = '1 0.34 0.08';
			Drac_Flame(p, 44, 86 + 30 * sin(i * 2.9 + s), i + s * 0.4, a);
			dc_col = '1 0.66 0.28';
			Drac_Flame(p + [0, 0, 2], 26, 52, i * 1.3 + s, a);
		}
	}
	n = 12;
	for (i = 0; i < n; i++)
	{
		x = (i + 0.5) / n * 2 * DRAC_HY - DRAC_HY;
		for (s = -1; s <= 1; s += 2)
		{
			p = Drac_OnFloor(Drac_World(s * (DRAC_HX - 26 - 16 * fabs(sin(i * 4.3))), x + sin(i * 5.7 + s) * 18));
			dc_col = '1 0.34 0.08';
			Drac_Flame(p, 44, 86 + 30 * sin(i * 3.7 + s), i + 20 + s * 0.4, a);
			dc_col = '1 0.66 0.28';
			Drac_Flame(p + [0, 0, 2], 26, 52, i * 1.7 + s + 9, a);
		}
	}
	for (s = -1; s <= 1; s += 2)
	{
		dynamiclight_add(Drac_World(s * 420, DRAC_HY - 60) + '0 0 60', 330 + 20 * sin(cltime * 11 + s), '0.9 0.3 0.08');
		dynamiclight_add(Drac_World(s * 420, 60 - DRAC_HY) + '0 0 60', 330 + 20 * sin(cltime * 12 + s), '0.9 0.3 0.08');
	}
};
void(float k, float bits) Drac_Crack = // a pillar he has flown into
{
	float i, h = dr_pillar + 1.5, age = time - dc_crack_t[k], z, hot;
	vector c = Drac_PillarPos(k), n, s, p;
	if (!(bits & Drac_Bit(k)))
		return;
	hot = dc_crack_t[k] ? bound(0, 1 - age / 9, 1) : 0;
	for (i = 0; i < 4; i++)
	{
		n = (i == 0) ? dr_ax : (i == 1) ? dr_ay : (i == 2) ? '0 0 0' - dr_ax : '0 0 0' - dr_ay;
		s = [0 - n_y, n_x, 0] * dr_pillar;
		z = 14 + (i * 23) % 40;
		p = c + n * h;
		dc_col = '0.02 0.015 0.015';
		R_BeginPolygon("drac_crack", 0, FALSE);
		R_PolygonVertex(p - s + [0, 0, z + dr_pillar * 2.6], '0 0', dc_col, 0.95);
		R_PolygonVertex(p + s + [0, 0, z + dr_pillar * 2.6], '1 0', dc_col, 0.95);
		R_PolygonVertex(p + s + [0, 0, z], '1 1', dc_col, 0.95);
		R_PolygonVertex(p - s + [0, 0, z], '0 1', dc_col, 0.95);
		R_EndPolygon();
	}
	if (hot > 0)
		dynamiclight_add(c + (dr_org - c) * 0.3 + '0 0 90', 240 * hot, '0.9 0.3 0.1');
};
void(entity b) Drac_BlackSun = // the Eclipse, under the ceiling
{
	float t = time - b.d_act_t0, hit = b.d_act_hit ? b.d_act_hit : DRAC_ECLIPSE_CAST, u, r = 150, i, a;
	vector c = dr_org + '0 0 560', side = dr_ax, d, p, lp = '0 0 0';
	if (t > hit + 1.2)
		return;
	u = bound(0, t / hit, 1);
	a = bound(0, t / 0.8, 1) * bound(0, (hit + 1.2 - t) / 1, 1);
	// red moon, its light, and the disc that slides over it
	dc_col = '0.9 0.10 0.08';
	Drac_Sprite("drac_ball", c, r * (3 - 1.2 * u), r * (3 - 1.2 * u), 0.35 * a);
	dc_col = '1 0.25 0.16';
	Drac_Sprite("drac_ball", c, r * 1.5, r * 1.5, 0.9 * a);
	dc_col = '1 0.75 0.6';
	Drac_Sprite("drac_ring", c, r * 1.75, r * 1.75, (0.2 + 0.8 * u * u) * a);
	p = c + (dc_right * -260 + dc_up * 90) * (1 - u) * (1 - u) + normalize(vPlayerOrigin - c) * 6;
	for (i = 0; i <= 28; i++)
	{
		d = p + (dc_right * cos(i / 28 * M_PI * 2) + dc_up * sin(i / 28 * M_PI * 2)) * r;
		if (i)
		{
			R_BeginPolygon("drac_dark", 0, FALSE);
			R_PolygonVertex(p, '0.5 0.5', '0 0 0', a);
			R_PolygonVertex(lp, '0 0', '0 0 0', a);
			R_PolygonVertex(d, '1 0', '0.03 0 0', a);
			R_EndPolygon();
		}
		lp = d;
	}
	side = c;
	dynamiclight_add(c - '0 0 60', 700, '0.8 0.08 0.10' * (1 - 0.7 * u));
};
void(float a) Drac_Morning = // shafts of sun across the hall
{
	float i;
	vector s, e, w;
	if (a <= 0)
		return;
	dc_col = '1 0.78 0.46';
	for (i = -2; i <= 2; i++) // from the window behind the throne towards the door
	{
		s = Drac_World(20 - DRAC_HX, i * 130) + '0 0 520';
		e = Drac_World(i * i * -60 + 60, i * 215) + [0, 0, DRAC_FLOOR];
		w = dr_ay * 58;
		R_BeginPolygon("drac_glow", 0, FALSE);
		R_PolygonVertex(s - w * 0.7, '0 0', dc_col, 0.34 * a);
		R_PolygonVertex(s + w * 0.7, '1 0', dc_col, 0.34 * a);
		R_PolygonVertex(e + w * 1.4, '1 1', dc_col, 0.04 * a);
		R_PolygonVertex(e - w * 1.4, '0 1', dc_col, 0.04 * a);
		R_EndPolygon();
		Drac_Band("drac_glow", e, 0, 120, 0, 180, 0.35 * a, 0);
	}
	dynamiclight_add(dr_org + '0 0 260', 900, '1 0.74 0.44' * a);
};

// Light of the whole room: the lightmaps' brightness, 1 = as the map was lit
void(float want) Drac_Light =
{
	if (!autocvar_tremor_dracula_dim)
		want = 1;
	if (!dc_light_on)
	{
		dc_light_on = TRUE;
		dc_light_was = cvar("r_shadow_realtime_world_lightmaps");
		dc_light = dc_light_w = dc_light_was;
	}
	dc_light += (want - dc_light) * min(1, frametime * 2.2);
	if (cltime < dc_light_next || fabs(dc_light - dc_light_w) < 0.006)
		return;
	dc_light_next = cltime + 0.05;
	dc_light_w = dc_light;
	cvar_set("r_shadow_realtime_world_lightmaps", sprintf("%.3f", dc_light));
};
void() Drac_LightBack =
{
	if (!dc_light_on)
		return;
	dc_light_on = FALSE;
	cvar_set("r_shadow_realtime_world_lightmaps", sprintf("%.3f", dc_light_was));
};
float(entity b) Drac_LightWanted =
{
	float t = time - b.d_act_t0, hit;
	if (b.d_mode == DM_DYING)
		return bound(0.4, 0.4 + (t - 1.2) * 0.35, 1.7);
	if (b.d_mode == DM_GONE)
		return 1.5;
	if (b.d_mode == DM_KNEEL)
		return 0.5;
	if (b.d_mode != DM_FIGHT)
		return 1;
	if (b.d_act == DA_ECLIPSE)
	{
		hit = b.d_act_hit ? b.d_act_hit : DRAC_ECLIPSE_CAST;
		return (t < hit) ? 0.45 - 0.37 * bound(0, t / hit, 1) : 0.04;
	}
	if (b.d_act == DA_TRANSFORM)
		return 0.7 - 0.45 * bound(0, t / 2.8, 1);
	if (b.d_form)
		return (b.d_act == DA_ROAR) ? 0.12 : 0.30;
	return (b.d_phase == 3) ? 0.45 : 0.62; // a little darker than before the fight, so that what is drawn on the red floor stands out
};

// One marked player: the ring everybody else has to be out of
void(float n, float part) Drac_MarkRing =
{
	vector v;
	float a;
	if (!n)
		return;
	v = Drac_EntPos(n);
	if (!dc_found)
		return;
	ds_kind = DS_CIRCLE;
	ds_org = v;
	ds_yaw = 0;
	ds_half = 180;
	ds_r0 = 0;
	ds_r1 = DRAC_MARK_R;
	dc_col = C_BLOOD;
	Drac_Tele(part, 0.9);
	dc_col = '1 0.12 0.14';
	Drac_Decal("drac_star", v, DRAC_MARK_R * 0.9, cltime * 40, 0.5);
	if (n == player_localentnum)
		return;
	a = 0.75 + 0.25 * sin(cltime * 10);
	dc_col = '1 1 1';
	Drac_Sprite("drac_drip", v + [0, 0, 92 + 3 * sin(cltime * 4)], 12, 24, a);
};
void(entity b) Drac_BatRing =
{
	float i, t = time - b.d_act_t0, a, r, f;
	entity e;
	if (b.d_act != DA_BATSTORM || t < DRAC_BATS_FROM - 0.6 || t > DRAC_BATS_TO + 0.5)
		return;
	for (i = 0; i < 12; i++)
	{
		e = dc_bat[i];
		if (!e || wasfreed(e))
		{
			e = dc_bat[i] = spawn();
			e.classname = "dracbat";
			e.solid = SOLID_NOT;
			e.movetype = MOVETYPE_NONE;
			setmodel(e, "models/bat_dusk.glb");
			e.scale = 0.7;
			e.worldlight = TRUE;
			if (timeofday_received)
				DayNight_ApplyLight(e);
			f = frameforname(e.modelindex, "Run");
			e.frame = max(0, (f < 0) ? frameforname(e.modelindex, "Idle") : f);
		}
		a = cltime * (190 + (i % 4) * 26) + i * 30;
		r = DRAC_BATS_R0 + 24 + (DRAC_BATS_R1 - DRAC_BATS_R0 - 50) * ((i * 0.618) - floor(i * 0.618));
		r *= bound(0.1, (t - DRAC_BATS_FROM + 0.7) / 0.7, 1);
		setorigin(e, b.d_act_org + Drac_Dir(a) * r + [0, 0, 44 + 26 * sin(cltime * 3 + i * 2.1)]);
		e.angles = [0, a + 90, -20];
		f = max(0.1, frameduration(e.modelindex, e.frame));
		e.frame1time = cltime * 1.6 + i * 0.37;
		e.frame1time -= floor(e.frame1time / f) * f;
		addentity(e);
	}
	if (b.d_fx2_next < time)
	{
		b.d_fx2_next = time + 0.06;
		pointparticles(dc_fx_bats, b.d_act_org + Drac_Dir(random() * 360) * (DRAC_BATS_R0 + 30 + random() * (DRAC_BATS_R1 - DRAC_BATS_R0 - 40)) + '0 0 40', '0 0 1', 0.3);
	}
};
// Locked on him when he turns to mist or into the air: the lock lets go, and takes hold again when he is back
void(entity b) Drac_Lock =
{
	float away = (b.d_hidden && b.d_mode == DM_FIGHT) || (b.d_act == DA_MISTOUT && time - b.d_act_t0 > 0.4) || (b.d_act == DA_ASCEND && time - b.d_act_t0 > 0.7);
	if (away)
	{
		if (!lock_on_active || lock_on_target != b)
			return;
		sendevent("PitchUpdate", "v", lockon_angles);
		lock_on_active = FALSE;
		lock_on_target = world;
		if (lockon_focus)
		{
			remove(lockon_focus);
			lockon_focus = world;
		}
		dc_relock = TRUE;
		return;
	}
	if (!dc_relock)
		return;
	dc_relock = FALSE;
	if (lock_on_active || getstatf(STAT_HEALTH) <= 0 || b.health <= 0 || b.d_mode != DM_FIGHT)
		return;
	lock_on_target = b;
	lock_on_active = TRUE;
	if (!lockon_focus)
		lockon_focus = spawn();
	lockon_focus.origin = LockOn_FocusPoint(b);
	lockon_angles = getproperty(VF_ANGLES);
};

// Every frame, before renderscene
void() Dracula_World =
{
	entity b = Drac_Boss(), q, oself = self, e;
	float k, lit, t;
	vector v = '0 0 0', w;

	if (!b)
	{
		Drac_LightBack();
		return;
	}
	if (!Drac_Here())
	{
		Drac_LightBack();
		dc_cracked = b.d_pillars;
		return;
	}
	makevectors(getproperty(VF_ANGLES));
	dc_right = v_right;
	dc_up = v_up;
	Drac_Light(Drac_LightWanted(b));
	Drac_Lock(b);

	for (k = 0; k < DRAC_BRAZIERS; k++)
	{
		lit = b.d_form ? ((b.d_fires & Drac_Bit(k)) ? 1 : 0) : (b.d_phase != 3 && b.d_mode != DM_GONE && b.d_mode != DM_DYING);
		Drac_Brazier(dr_brazier[k], lit, b.d_form ? 1.35 : 1, k * 3.3);
	}
	if (b.d_wallfire)
		Drac_WallFire();
	for (k = 0; k < 4; k++)
	{
		if ((b.d_pillars & Drac_Bit(k)) && !(dc_cracked & Drac_Bit(k)))
		{
			dc_crack_t[k] = time;
			v = Drac_PillarPos(k) + '0 0 90';
			pointsound(v, "giants/boulder.wav", 1, 0.2);
			for (t = 0; t < 4; t++)
				pointparticles(dc_fx_rubble, v + Drac_Dir(t * 90) * (dr_pillar + 12), Drac_Dir(t * 90), 1);
		}
		Drac_Crack(k, b.d_pillars);
	}
	dc_cracked = b.d_pillars;

	self = b;
	Drac_Balls();
	self = oself;
	Drac_BatRing(b);
	if (b.d_marks_n && b.d_marked_t0)
	{
		t = (time - b.d_marked_t0) / DRAC_MARK_TIME;
		if (t < 1.05)
		{
			Drac_MarkRing(b.d_mark_n0, t);
			Drac_MarkRing(b.d_mark_n1, t);
			Drac_MarkRing(b.d_mark_n2, t);
		}
	}
	if (b.d_mode == DM_FIGHT)
	{
		// the singer: her song goes to him as a thread
		if (b.d_healer_n)
		{
			e = findfloat(world, entnum, b.d_healer_n);
			if (e)
			{
				v = e.origin + '0 0 46';
				w = b.origin + [0, 0, b.d_form ? 100 : 44];
				dc_col = '1 0.25 0.45';
				Drac_Decal("drac_ring", e.origin, 44, cltime * 50, 0.8);
				Drac_Strip("drac_glow", v, w, 3 + 2 * sin(cltime * 8), 0.8, 0.5);
				if (dc_glow_next < time)
				{
					dc_glow_next = time + 0.15;
					pointparticles(dc_fx_song, v + '0 0 20', normalize(w - v), 1);
				}
			}
		}
		q = Drac_Quaz();
		if (b.d_act == DA_ECLIPSE)
		{
			Drac_BlackSun(b);
			t = time - b.d_act_t0;
			if (t < (b.d_act_hit ? b.d_act_hit : DRAC_ECLIPSE_CAST) + 0.3 && !(b.d_act_hit == DRAC_ECLIPSE_FIRST && t < DRAC_QUAZ_ENTER + 0.3))
			{
				v = b.d_aim;
				if (q)
				{
					if (q.d_mode == QS_DOWN || q.d_mode == QS_UP || q.d_mode == QS_PLANT)
						v = q.origin; // where he kneels, there it will be
				}
				Drac_Haven(v, b.d_act_n, 1);
				dc_col = C_SAFE;
				Drac_Sprite("drac_ball", v + '0 0 180', 26, 420, 0.5); // to be seen from everywhere
				if (Drac_Flat(vPlayerOrigin - v) > b.d_act_n)
					Drac_Chevrons(vPlayerOrigin + normalize(v - vPlayerOrigin) * 60, v, 22, 1);
			}
		}
		if (b.d_act == DA_ROAR && !Drac_InFirelight(vPlayerOrigin, b.d_fires) && Drac_InRoom())
		{
			// the nearest one that burns
			t = 99999;
			for (k = 0; k < DRAC_BRAZIERS; k++)
				if ((b.d_fires & Drac_Bit(k)) && Drac_Flat(dr_brazier[k] - vPlayerOrigin) < t)
				{
					t = Drac_Flat(dr_brazier[k] - vPlayerOrigin);
					v = dr_brazier[k];
				}
			if (t < 99999)
			{
				dc_col = C_SAFE;
				Drac_Chevrons(vPlayerOrigin + normalize(v - vPlayerOrigin) * 60, v, 22, 1);
			}
		}
	}
	if (b.d_mode == DM_DYING)
		Drac_Morning(bound(0, (time - b.d_mode_t0 - 1.4) / 3, 1));
	else if (b.d_mode == DM_GONE)
		Drac_Morning(1);
};

// ------------------------------------------------------------------------------------------------
// The screen: his bar, his next move, warnings, what is said
// ------------------------------------------------------------------------------------------------
// centred on x, with a dark edge so that it can be read on anything
void(string s, float x, float y, float size, vector col, float a) Drac_Text =
{
	float keep = drawfont, w;
	vector sz = [size, size], p;
	if (a <= 0 || s == "")
		return;
	if (size >= 15 && dc_font > 0)
		drawfont = dc_font;
	w = stringwidth(s, TRUE, sz);
	p = [x - w * 0.5, y];
	drawstring(p + '1 1', s, sz, '0 0 0', a * 0.9, 0);
	drawstring(p + '-1 1', s, sz, '0 0 0', a * 0.6, 0);
	drawstring(p + '0 -1', s, sz, '0 0 0', a * 0.6, 0);
	drawstring(p, s, sz, col, a, 0);
	drawfont = keep;
};
void(vector a, vector b, vector c, vector d, vector col, float a0, float a1) Drac_Quad2D = // a b on the strong side
{
	R_BeginPolygon("drac_2d", 0, TRUE);
	R_PolygonVertex(a, '0 0', col, a0);
	R_PolygonVertex(b, '1 0', col, a0);
	R_PolygonVertex(c, '1 1', col, a1);
	R_PolygonVertex(d, '0 1', col, a1);
	R_EndPolygon();
};
void(vector col, float a, float part) Drac_Edges = // the borders of the screen
{
	float x = g_width * part, y = g_height * part * 1.3;
	if (a <= 0)
		return;
	Drac_Quad2D('0 0', [g_width, 0], [g_width, y], [0, y], col, a, 0);
	Drac_Quad2D([0, g_height], [g_width, g_height], [g_width, g_height - y], [0, g_height - y], col, a, 0);
	Drac_Quad2D('0 0', [0, g_height], [x, g_height], [x, 0], col, a, 0);
	Drac_Quad2D([g_width, 0], [g_width, g_height], [g_width - x, g_height], [g_width - x, 0], col, a, 0);
};
// ---- a line over the head of whoever says it; when that is not on the screen, below in the middle
void(entity e) Drac_Speech =
{
	float t, a, w, len, i, best, y;
	string s, s1, s2;
	vector p;
	if (!e || !e.d_say)
		return;
	t = time - e.d_say_t0;
	len = Drac_LineTime(e.d_say);
	if (t < 0 || t > len + 0.5)
		return;
	s = Drac_Line(e.d_say);
	a = bound(0, t / 0.25, 1) * bound(0, (len + 0.5 - t) / 0.5, 1);
	s1 = s;
	s2 = "";
	if (strlen(s) > 44) // two lines, broken near the middle
	{
		best = 0;
		for (i = 1; i < strlen(s); i++)
			if (substring(s, i, 1) == " " && fabs(i - strlen(s) * 0.5) < fabs(best - strlen(s) * 0.5))
				best = i;
		if (best)
		{
			s1 = substring(s, 0, best);
			s2 = substring(s, best + 1, strlen(s));
		}
	}
	w = max(stringwidth(s1, TRUE, '15 15'), (s2 != "") ? stringwidth(s2, TRUE, '15 15') : 0) * 0.5 + 8;
	p = project(e.origin + [0, 0, e.d_who ? 82 : e.d_form ? 205 : (e.d_mode == DM_THRONE || e.d_mode == DM_TALK) ? 74 : 86]);
	y = (s2 != "") ? 34 : 17;
	if (p_z <= 0 || p_x < w || p_x > g_width - w || p_y < 190 || p_y > g_height * 0.62 || e.d_hidden)
		p = [g_width * 0.5, g_height * (e.d_who ? 0.74 : 0.68) + y, 1];
	Drac_Text(s1, p_x, p_y - y, 15, e.d_who ? '1 0.80 0.52' : '0.94 0.86 0.90', a);
	if (s2 != "")
		Drac_Text(s2, p_x, p_y - 17, 15, e.d_who ? '1 0.80 0.52' : '0.94 0.86 0.90', a);
};
string(float secs) Drac_Clock =
{
	secs = max(0, floor(secs));
	return sprintf((secs % 60 < 10) ? "%g:0%g" : "%g:%g", floor(secs / 60), secs % 60);
};
void(entity b) Drac_Bar =
{
	float w = min(470, g_width * 0.52), h = 11, a, part, x, k, t, want;
	vector p, col;
	string s;

	want = (b.d_mode == DM_FIGHT || b.d_mode == DM_KNEEL || (b.d_mode == DM_DYING && time - b.d_mode_t0 < 2.5)) && Drac_Here();
	b.d_seen = bound(0, b.d_seen + (want ? 1 : -1) * frametime * 1.6, 1);
	a = b.d_seen;
	if (a <= 0)
	{
		b.d_barhp = 1;
		return;
	}
	p = [g_width * 0.5 - w * 0.5, 106]; // where the giants have theirs
	part = bound(0, b.health / max(1, b.max_health), 1);
	b.d_barhp = max(part, b.d_barhp - frametime * 0.10);
	col = b.d_form ? '0.84 0.27 0.05' : (b.d_phase == 3) ? '0.74 0.05 0.30' : '0.62 0.03 0.07';
	if (b.d_act == DA_HEART || b.d_act == DA_STUN)
		col = '1 0.70 0.20';
	Drac_Text(b.d_form ? "Dracula, the Beast" : "Count Dracula", g_width * 0.5, p_y - 22, 18, b.d_raging ? '1 0.25 0.15' : '0.95 0.87 0.72', a);

	drawfill(p - '4 4', [w + 8, h + 8], '0 0 0', 0.8 * a, 0);
	drawfill(p - '3 3', [w + 6, 1], '0.72 0.56 0.28', a, 0); // a thin frame of gold
	drawfill([p_x - 3, p_y + h + 2], [w + 6, 1], '0.72 0.56 0.28', a, 0);
	drawfill(p - '3 3', [1, h + 6], '0.72 0.56 0.28', a, 0);
	drawfill([p_x + w + 2, p_y - 3], [1, h + 6], '0.72 0.56 0.28', a, 0);
	drawfill(p, [w, h], '0.10 0.02 0.03', a, 0);
	drawfill(p, [w * b.d_barhp, h], '0.88 0.78 0.62', 0.85 * a, 0);
	drawfill(p, [w * part, h], col, a, 0);
	drawfill(p, [w * part, 3], '1 1 1', 0.17 * a, 0);
	drawfill([p_x, p_y + h - 3], [w * part, 3], '0 0 0', 0.25 * a, 0);
	for (k = 0; k < 2; k++) // where he changes
	{
		x = p_x + w * (k ? DRAC_PHASE3 : DRAC_PHASE2);
		t = (b.d_phase > k + 1);
		drawfill([x - 1, p_y - 5], [3, h + 10], '0 0 0', a, 0);
		drawfill([x, p_y - 4], [1, h + 8], t ? '0.45 0.36 0.22' : '1 0.84 0.46', a, 0);
		drawfill([x - 2, p_y - 6], [5, 3], t ? '0.45 0.36 0.22' : '1 0.84 0.46', a, 0);
	}
	if (b.d_mode != DM_FIGHT)
		return;
	// who has his attention, and the time
	if (b.d_victim_n == player_localentnum)
		Drac_Text("He is after you", p_x + 46, p_y + h + 5, 12, '1 0.35 0.25', a * (0.8 + 0.2 * sin(cltime * 6)));
	else if (b.d_victim_n)
	{
		s = strcat("After ", Drac_EntName(b.d_victim_n));
		drawstring([p_x, p_y + h + 6], s, '11 11', '0 0 0', a, 0);
		drawstring([p_x - 1, p_y + h + 5], s, '11 11', '0.74 0.66 0.60', a, 0);
	}
	t = time - b.d_fight_t0;
	if (b.d_fight_t0 > 0 && t >= 0)
	{
		s = Drac_Clock(t);
		x = p_x + w - stringwidth(s, TRUE, '11 11');
		drawstring([x + 1, p_y + h + 6], s, '11 11', '0 0 0', a, 0);
		drawstring([x, p_y + h + 5], s, '11 11', (t > DRAC_ENRAGE - 60) ? '1 0.3 0.2' : '0.74 0.66 0.60', a, 0);
	}
};
// his move: a bar that fills until it lands, its name, what to do about it
var float autocvar_tremor_dracula_tips = 0; // 1 = what to do against it, under the name of each move
void(string name, string tip, float part, float sev, float y) Drac_CastBar =
{
	float w = min(300, g_width * 0.34), x = g_width * 0.5 - w * 0.5;
	vector col = (sev >= 3) ? '1 0.16 0.10' : (sev == 2) ? '1 0.48 0.12' : '0.80 0.62 0.36';
	float pulse = (sev >= 3) ? 0.7 + 0.3 * sin(cltime * 12) : 1;
	part = bound(0, part, 1);
	drawfill([x - 2, y - 2], [w + 4, 12], '0 0 0', 0.75, 0);
	drawfill([x, y], [w, 8], '0.12 0.05 0.05', 0.9, 0);
	drawfill([x, y], [w * part, 8], col, pulse, 0);
	drawfill([x + w * part - 1, y - 1], [2, 10], '1 1 1', 0.8, 0);
	Drac_Text(name, g_width * 0.5, y - 17, (sev >= 3) ? 18 : 15, (sev >= 3) ? '1 0.42 0.32' : '1 0.92 0.80', 1);
	if (tip != "" && autocvar_tremor_dracula_tips) // off: finding out is part of the fight
		Drac_Text(tip, g_width * 0.5, y + 11, 12, '0.94 0.86 0.72', 0.95);
};
void(entity b) Drac_Casts =
{
	float t = time - b.d_act_t0, k, from = 0, to, y = 154;
	string tip;
	if (b.d_mode != DM_FIGHT)
		return;
	if (b.d_act)
	{
		Drac_Act(b.d_act);
		if (da_sev)
		{
			to = b.d_act_hit ? b.d_act_hit : da_n ? da_t[0] : da_len;
			for (k = 1; k < da_n; k++)
				if (t >= da_t[k - 1])
				{
					from = da_t[k - 1];
					to = da_t[k];
				}
			if (b.d_act == DA_BATSTORM && t >= to)
			{
				from = to;
				to = DRAC_BATS_TO;
			}
			if (b.d_act == DA_BREATH && t >= to)
			{
				from = to;
				to = DRAC_BREATH_TO;
			}
			tip = da_tip;
			if (b.d_act == DA_ECLIPSE && Drac_Quaz())
			{
				if (dc_quaz.d_mode == QS_DOWN)
					tip = "HELP QUAZZON UP, OR THERE IS NO DOME";
				else if (b.d_act_hit == DRAC_ECLIPSE_FIRST && t < DRAC_QUAZ_ENTER)
					tip = "...";
			}
			if (t < to + 0.25)
			{
				if (b.d_act == DA_HEART || b.d_act == DA_STUN) // runs out instead
					Drac_CastBar(da_name, da_tip, 1 - t / da_len, 1, y);
				else
					Drac_CastBar(da_name, tip, (t - from) / max(0.1, to - from), da_sev, y);
				y += 44;
			}
		}
	}
	if (b.d_healer_n)
		Drac_CastBar("Her song", "Strike the singer: it heals him", (time - b.d_song_t0) / DRAC_SONG_TIME, 2, y);
};
// The one thing that matters to you right now, big, in the middle
string dw_text;
vector dw_col;
float dw_size;
void(string s, float size, vector col) Drac_Want = { dw_text = s; dw_size = size; dw_col = col; };
void(entity b) Drac_Warnings =
{
	float t = time - b.d_act_t0, act = b.d_act, me = player_localentnum, k, n, hit, d, marked = FALSE;
	entity q = Drac_Quaz();
	vector v, feet = vPlayerOrigin;
	vector red = '1 0.26 0.16', gold = '1 0.82 0.42';

	if (getstatf(STAT_HEALTH) <= 0)
		return;
	if (b.d_mode == DM_KNEEL)
	{
		if (time - b.d_mode_t0 > 3)
			Drac_Text("One last blow", g_width * 0.5, g_height * 0.30, 24, gold, 0.75 + 0.25 * sin(cltime * 4));
		return;
	}
	if (b.d_mode != DM_FIGHT || !Drac_InRoom())
		return;
	dw_text = "";
	dw_size = 24;
	dw_col = red;
	Drac_Act(act);
	hit = b.d_act_hit ? b.d_act_hit : da_t[0];

	if (b.d_raging)
	{
		if (!dc_rage_t)
			dc_rage_t = time;
		if (time - dc_rage_t < 5)
			Drac_Want("He has lost his patience", 26, red);
	}
	else
		dc_rage_t = 0;

	// marks
	d = DRAC_MARK_TIME - (time - b.d_marked_t0);
	if (b.d_marks_n && b.d_marked_t0 && d > -0.3)
	{
		for (k = 0; k < b.d_marks_n; k++)
		{
			n = (k == 0) ? b.d_mark_n0 : (k == 1) ? b.d_mark_n1 : b.d_mark_n2;
			if (n == me)
				marked = TRUE;
		}
		for (k = 0; k < b.d_marks_n; k++)
		{
			n = (k == 0) ? b.d_mark_n0 : (k == 1) ? b.d_mark_n1 : b.d_mark_n2;
			if (n == me || !n)
				continue;
			v = Drac_EntPos(n);
			if (dc_found && Drac_Flat(v - feet) < DRAC_MARK_R + 14)
				Drac_Want(marked ? "" : strcat("AWAY FROM ", strtoupper(Drac_EntName(n))), 26, red);
		}
		if (marked)
		{
			Drac_Want(sprintf("MARKED: AWAY FROM THE OTHERS  %g", max(0, ceil(d))), 26, red);
			Drac_Edges(C_BLOOD, 0.55 + 0.2 * sin(cltime * 9), 0.16);
		}
	}

	if (act == DA_BITE && b.d_target_n == me && t < hit + DRAC_GRACE)
		Drac_Want("SHIELD UP", 34, red);
	else if ((act == DA_GONE || act == DA_MISTIN || act == DA_AMBUSH) && b.d_target_n == me && (act != DA_AMBUSH || t < hit))
		Drac_Want("BEHIND YOU", 34, red);
	else if (act == DA_DRAIN)
	{
		if (b.d_target_n == me)
		{
			Drac_Want("HE HOLDS YOU", 28, red);
			Drac_Edges(C_BLOOD, 0.7, 0.2);
		}
		else
			Drac_Want(strcat("STRIKE HIM: FREE ", strtoupper(Drac_EntName(b.d_target_n))), 26, gold);
	}
	else if (act == DA_SHADOW && b.d_target_n == me)
	{
		Drac_Want((t < DRAC_SHADOW_TIME - 0.7) ? "LEAD HIM TO A PILLAR" : "NOW RUN", 30, (t < DRAC_SHADOW_TIME - 0.7) ? gold : red);
		Drac_Edges('0 0 0', 0.6, 0.18);
	}
	else if (act == DA_ROAR && t < hit)
	{
		if (Drac_InFirelight(feet, b.d_fires))
			Drac_Want("STAY IN THE LIGHT", 20, gold);
		else
		{
			Drac_Want("INTO THE FIRELIGHT", 34, red);
			Drac_Edges('0 0 0', 0.5 + 0.3 * t / hit, 0.3);
		}
	}
	else if (act == DA_ECLIPSE && t < hit + DRAC_GRACE)
	{
		v = b.d_aim;
		k = FALSE;
		if (q)
		{
			k = (q.d_mode == QS_DOWN);
			if (k || q.d_mode == QS_UP || q.d_mode == QS_PLANT)
				v = q.origin;
		}
		d = Drac_Flat(feet - v);
		if (k)
			Drac_Want("HELP QUAZZON UP", 34, red);
		else if (hit == DRAC_ECLIPSE_FIRST && t < DRAC_QUAZ_ENTER)
			dw_text = "";
		else if (d > b.d_act_n)
		{
			Drac_Want("INTO THE FIRE DOME", 34, red);
			Drac_Edges('0.1 0 0.02', 0.6 + 0.3 * t / hit, 0.3);
		}
		else
			Drac_Want("STAY WITH THE HAMMER", 20, gold);
	}
	else if ((act == DA_SLAM || act == DA_FALL || act == DA_STOMP) && t < hit + DRAC_GRACE)
	{
		Drac_Shape(b);
		if (Drac_InShape(feet, b.d_fires))
			Drac_Want("OUT OF THE CIRCLE", 34, red);
	}
	else if (act == DA_BATSTORM && t < DRAC_BATS_TO)
	{
		Drac_Shape(b);
		if (Drac_InShape(feet, b.d_fires))
			Drac_Want("OUT OF THE RING", 30, red);
	}
	if (act == DA_STOMP && t > hit)
	{
		d = Drac_Flat(feet - b.d_act_org) - (175 + (t - hit) * DRAC_WAVE_SPEED);
		if (d > 0 && d < 260 && Drac_Flat(feet - b.d_act_org) < DRAC_WAVE_MAX)
			Drac_Want("JUMP", 38, (d < 110) ? '1 1 0.6' : red);
	}
	if (dw_text != "")
		Drac_Text(dw_text, g_width * 0.5, g_height * 0.31, dw_size, dw_col, 0.86 + 0.14 * sin(cltime * 14));
};

// 2D, after Giant_Bar
void() Dracula_Hud =
{
	entity b = Drac_Boss(), q = Drac_Quaz();
	float t, health = getstatf(STAT_HEALTH), a;
	vector p;

	if (!b)
		return;
	if (getstatf(STAT_MENU) == MENU_LOGIN || getstatf(STAT_MENU) == MENU_CHARSELECT)
		return;
	if (!Drac_Here())
	{
		b.d_seen = 0;
		return;
	}
	t = time - b.d_act_t0;

	// the air itself
	if (b.d_mode == DM_FIGHT)
	{
		if (b.d_phase == 3)
			drawfill('0 0', [g_width, g_height], '0.55 0.02 0.06', 0.055, 0);
		if (b.d_act == DA_ECLIPSE)
		{
			a = b.d_act_hit ? b.d_act_hit : DRAC_ECLIPSE_CAST;
			drawfill('0 0', [g_width, g_height], '0 0 0', (t < a) ? 0.34 * bound(0, t / a, 1) : 0.85 * bound(0, 1 - (t - a) / 1.2, 1), 0);
		}
		if (b.d_raging)
			Drac_Edges('0.7 0.02 0.02', 0.35 + 0.1 * sin(cltime * 3), 0.14);
	}
	else if (b.d_mode == DM_DYING)
		drawfill('0 0', [g_width, g_height], '1 0.86 0.62', 0.55 * bound(0, (t - 1.2) / 1.2, 1) * bound(0, 1 - (t - 2.4) / 3.5, 1), 0);

	Drac_Speech(b);
	Drac_Speech(q);
	Drac_Bar(b);
	Drac_Casts(b);
	Drac_Warnings(b);

	if (q && health > 0)
	{
		if (q.d_mode == QS_DOWN && !q.d_hidden)
		{
			p = project(q.origin + '0 0 96');
			if (p_z > 0)
				Drac_Text("A hand up!", p_x, p_y, 15, '1 0.82 0.42', 0.7 + 0.3 * sin(cltime * 7));
		}
		if (q.d_mode == QS_DOWN && vlen(q.origin - vPlayerOrigin) < USEDISTANCE * 1.13 && !getstatf(STAT_MENU))
			Draw_UsePrompt(" to help Quazzon up ...");
	}
	if (health <= 0 && Dracula_Watching())
	{
		a = bound(0, (time - dc_dead_t - 4) / 1, 1);
		Drac_Text("You may stay and watch. The door is shut until it is over.", g_width * 0.5, g_height * 0.79, 13, '0.80 0.72 0.66', a * 0.9);
	}
};

// ------------------------------------------------------------------------------------------------
// The dead look on: their camera circles over the fight (hook in cl_main.qc), the blood on the screen thins out (cl_hud.qc)
// ------------------------------------------------------------------------------------------------
float() Dracula_Watching = // 0 .. 1
{
	entity b = Drac_Boss();
	if (getstatf(STAT_HEALTH) > 0)
	{
		dc_dead_t = 0;
		return 0;
	}
	if (!b)
		return 0;
	if ((b.d_mode != DM_FIGHT && b.d_mode != DM_KNEEL && b.d_mode != DM_DYING && b.d_mode != DM_WIPE) || !Drac_InRoom())
		return 0;
	if (!dc_dead_t)
		dc_dead_t = time;
	return bound(0, (time - dc_dead_t - 2.6) / 1.4, 1);
};
vector dc_cam_mid;
float() Dracula_WatchCam =
{
	entity b = Drac_Boss();
	vector mid, eye, d;
	if (Dracula_Watching() <= 0 || !b)
	{
		dc_cam_mid = '0 0 0';
		return FALSE;
	}
	mid = b.origin;
	mid_z = dr_org_z + 40;
	mid = mid + (dr_org + '0 0 40' - mid) * 0.35;
	if (dc_cam_mid == '0 0 0')
		dc_cam_mid = mid;
	dc_cam_mid = dc_cam_mid + (mid - dc_cam_mid) * min(1, frametime * 1.2);
	eye = dc_cam_mid + Drac_Dir(cltime * 7) * 330 + '0 0 390';
	tracebox(dc_cam_mid, '-8 -8 -8', '8 8 8', eye, MOVE_NOMONSTERS, world);
	if (!trace_startsolid)
		eye = trace_endpos;
	d = normalize(dc_cam_mid - eye);
	setviewprop(VF_VIEWENTITY, 0);
	setviewprop(VF_ORIGIN, eye);
	setviewprop(VF_ANGLES, [LockOn_ViewPitch(d), LockOn_ViewYaw(d), 0]);
	return TRUE;
};

// Music: his three pieces instead of the dungeon's. 0 = nothing to say about it, -1 = silence
#define MUSIC_DRACULA 20 // + 1 .. 3 (cl_music.qc: Music_PoolTrack, Music_PoolCount)
float() Dracula_Music =
{
	entity b = Drac_Boss();
	if (!b || !Drac_Here())
		return 0;
	switch (b.d_mode)
	{
	case DM_FIGHT: return MUSIC_DRACULA + bound(1, b.d_phase, 3);
	case DM_KNEEL: return MUSIC_DRACULA + 3;
	case DM_WIPE: return (time - b.d_mode_t0 < 8) ? -1 : 0;
	case DM_TALK: return -1;
	case DM_DYING: return -1;
	}
	return 0;
};
void() Dracula_Shutdown = { Drac_LightBack(); };
