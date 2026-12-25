.float q_dummy;
.vector angles_dummy;
void() misc_nop = {};
void() func_illusionary_t = { setmodel(self, self.model); self.solid = SOLID_NOT; makestatic(self); };
void(string mdl, vector o, vector a) Prop =
{
	entity e = spawn(), c; string ent; float i;
	precache_model(mdl); e.solid = SOLID_BSP; e.movetype = MOVETYPE_PUSH; e.angles = [0, a_y, 0];
	setmodel(e, mdl); setorigin(e, o); e.classname = "prop";
	makevectors([0,a_y,0]);
	for (i = 1; i < 16; i++)
	{
		string n = sprintf("*%g:%s", i, mdl);
		// child models: taken from the entity lump by the harness (kids.txt)
	}
};
void() LoadKids =
{
	filestream f = fopen("kids.txt", FILE_READ); string s;
	while ((s = fgets(f)))
	{
		tokenize_console(s);
		entity e = spawn(); string m = strzone(argv(0));
		precache_model(m); e.angles = [0, stof(argv(4)), 0]; setmodel(e, m);
		setorigin(e, [stof(argv(1)), stof(argv(2)), stof(argv(3))]);
		if (argv(5) == "s") { e.solid = SOLID_BSP; e.movetype = MOVETYPE_PUSH; } else { if (substring(m,0,6) == "models") e.effects = 512; makestatic(e); }
	}
	fclose(f);
};
float *fq_a; float *fq_b; float *fq_c; float *fq_s;
#define CS 16
void(string nm, vector c, float R, vector st) Flood =
{
	float W = floor(R * 2 / CS), h = 0, t = 0, i, d, n = 0; vector mn = '-16 -16 -32', mx = '16 16 24', p, q; entity w = self;
	if (!fq_a) { fq_a = memalloc(100000*4); fq_b = memalloc(100000*4); fq_c = memalloc(100000*4); fq_s = memalloc(100000*4); }
	for (i = 0; i < W * W; i++) fq_s[i] = -99999;
	tracebox(st + '0 0 60', mn, mx, st - '0 0 300', TRUE, world);
	p = trace_endpos; bprint(PRINT_HIGH, sprintf("FLOOD %s start %v solid %g\n", nm, p - c, trace_startsolid));
	float ix = floor((p_x - c_x + R) / CS), iy = floor((p_y - c_y + R) / CS);
	fq_a[0] = ix; fq_b[0] = iy; fq_c[0] = p_z; t = 1; fq_s[iy * W + ix] = p_z;
	while (h < t)
	{
		p = [c_x - R + (fq_a[h] + .5) * CS, c_y - R + (fq_b[h] + .5) * CS, fq_c[h]];
		for (d = 0; d < 4; d++)
		{
			ix = fq_a[h] + (d == 0) - (d == 1); iy = fq_b[h] + (d == 2) - (d == 3);
			if (ix < 0) continue; if (iy < 0) continue; if (ix >= W) continue; if (iy >= W) continue;
			if (fq_s[iy * W + ix] > -90000) continue;
			tracebox(p, mn, mx, p + '0 0 18', TRUE, world); q = trace_endpos; vector q2 = [c_x - R + (ix + .5) * CS, c_y - R + (iy + .5) * CS, q_z];
			tracebox(q, mn, mx, q2, TRUE, world); if (trace_fraction < 1) continue; if (trace_startsolid) continue;
			tracebox(q2, mn, mx, q2 - '0 0 90', TRUE, world); if (trace_fraction == 1) continue; if (trace_plane_normal_z < .6) continue;
			fq_s[iy * W + ix] = trace_endpos_z; if (t < 99999) { fq_a[t] = ix; fq_b[t] = iy; fq_c[t] = trace_endpos_z; t++; }
		}
		h++;
	}
	bprint(PRINT_HIGH, sprintf("FLOOD %s reached %g cells\n", nm, t));
	filestream f = fopen(strcat("flood_", nm, ".txt"), FILE_WRITE);
	fputs(f, sprintf("%g %g %g %g %g\n", W, CS, c_x - R, c_y - R, c_z));
	for (i = 0; i < W * W; i++) fputs(f, sprintf("%g\n", fq_s[i]));
	fclose(f);
};
vector wk_p; string wk_n; float wk_bad, wk_len;
void(vector t) WalkTo = {
	vector mn = '-16 -16 0', mx = '16 16 56', d, q, a; float n = 0; 
	while (n < 400) {
		d = t - wk_p; d_z = 0; if (vlen(d) < 14) return; float s = min(12, vlen(d)); d = normalize(d) * s; n++;
		tracebox(wk_p, mn, mx, wk_p + d, TRUE, world);
		if (trace_startsolid) { if (trace_ent != world) wk_bad++; if (trace_ent != world) bprint(PRINT_HIGH, sprintf("WSOLID %s %v by %s\n", wk_n, wk_p, trace_ent.model)); wk_p = wk_p + '0 0 24'; n = n + 5; continue; }
		if (trace_fraction < 1) {
			string bl = trace_ent.model; vector nr = trace_plane_normal;
			tracebox(wk_p, mn, mx, wk_p + '0 0 18', TRUE, world); a = trace_endpos; tracebox(a, mn, mx, a + d, TRUE, world);
			if (trace_fraction < .5) {
				// slide round
				vector r = [d_y, -d_x, 0]; tracebox(a, mn, mx, a + r, TRUE, world); float f1 = trace_fraction; vector e1 = trace_endpos; tracebox(a, mn, mx, a - r, TRUE, world); wk_len++;
				if (wk_len > 40) { wk_bad++; bprint(PRINT_HIGH, sprintf("WBLOCK %s %v by %s n %v\n", wk_n, wk_p, bl, nr)); wk_p = t; wk_p_z = wk_p_z + 100; tracebox(wk_p + '0 0 200', mn, mx, wk_p - '0 0 3000', TRUE, world); wk_p = trace_endpos; wk_len = 0; return; }
				if (random() < .5) trace_endpos = e1; wk_p = trace_endpos; continue;
			}
		}
		q = trace_endpos; tracebox(q, mn, mx, q - '0 0 60', TRUE, world); wk_p = trace_endpos + '0 0 0.3';
		if (trace_fraction == 1) { tracebox(q, mn, mx, q - '0 0 4000', TRUE, world); if (q_z - trace_endpos_z > 100) { wk_bad++; bprint(PRINT_HIGH, sprintf("WFALL %s %v %g\n", wk_n, q, q_z - trace_endpos_z)); } wk_p = trace_endpos; }
		else if (trace_plane_normal_z < .65) { wk_bad++; if (wk_bad < 6) bprint(PRINT_HIGH, sprintf("WSTEEP %s %v n %g %s\n", wk_n, wk_p, trace_plane_normal_z, trace_ent.model)); }
	}
	wk_bad++; bprint(PRINT_HIGH, sprintf("WTIME %s %v\n", wk_n, wk_p)); wk_p = t; tracebox(wk_p + '0 0 400', mn, mx, wk_p - '0 0 3000', TRUE, world); wk_p = trace_endpos;
};
float(vector org) TF_GroundZ =
{
	// Start just above the feet, not high overhead: tracing from +160
	// snapped folk on top of roofs/awnings they were walking under.
	traceline(org + '0 0 40', org - '0 0 160', TRUE, world);
	if (trace_startsolid)
	{
		// Feet buried (e.g. seated on terrain before the town BSP
		// arrived, then the plaza floor materialised over them):
		// scan up for the first empty point and trace down from
		// there, so the surface they are sunk in is found instead
		// of returning org+40 and staying stuck forever.
		float up;
		for (up = 80; up <= 280; up += 40)
		{
			traceline(org + [0, 0, up], org - '0 0 160', TRUE, world);
			if (!trace_startsolid)
				break;
		}
	}
	if (trace_fraction < 1)
		return trace_endpos_z;
	return org_z;
};

float(vector from, vector to, float half, float height) TF_StepClear =
{
	vector a = from + [0, 0, height * 0.5];
	vector b = to + [0, 0, height * 0.5];
	tracebox(a, [-half, -half, -height * 0.5], [half, half, height * 0.5], b, TRUE, world);
	if (trace_startsolid)
		return FALSE;
	return trace_fraction >= 1;
};

float(vector org, float half, float height) TF_SpotClear =
{
	vector p = org;
	p_z = TF_GroundZ(org);
	if (p_z < 16)
		return FALSE; // water / below the world
	if (p_z > org_z + 28)
		return FALSE; // roof, arch top, hillside above the intended spot
	if (p_z < org_z - 64)
		return FALSE; // pit far below the intended spot
	if (!TF_StepClear(p, p, half, height))
		return FALSE; // hull inside geometry
	if (fabs(TF_GroundZ(p + '24 0 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p - '24 0 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p + '0 24 0') - p_z) > 20)
		return FALSE;
	if (fabs(TF_GroundZ(p - '0 24 0') - p_z) > 20)
		return FALSE;
	return TRUE;
};

vector(vector org, float half, float height, float maxrad) TF_ClearSpot =
{
	vector p = org;
	p_z = TF_GroundZ(org);
	if (TF_SpotClear(org, half, height))
		return p;
	float r;
	float k;
	for (r = 32; r <= maxrad; r += 32)
	{
		for (k = 0; k < 8; k++)
		{
			float rad = k * (M_PI / 4);
			vector cand = org + [cos(rad) * r, sin(rad) * r, 0];
			if (TF_SpotClear(cand, half, height))
			{
				cand_z = TF_GroundZ(cand);
				return cand;
			}
		}
	}
	return p;
};

void() Tests =
{
	filestream f = fopen("tests.txt", FILE_READ); string s; string k;
	while ((s = fgets(f)))
	{
		tokenize_console(s); k = argv(0); vector p = [stof(argv(2)), stof(argv(3)), stof(argv(4))];
		if (k == "go") { if (wk_n != "") bprint(PRINT_HIGH, sprintf("WALKED %s bad %g\n", wk_n, wk_bad)); wk_n = strzone(argv(1)); wk_bad = 0; wk_len = 0; tracebox(p + '0 0 60', '-16 -16 0', '16 16 56', p - '0 0 400', TRUE, world); wk_p = trace_endpos; }
		else if (k == "to") { wk_len = 0; WalkTo(p); }
		else if (k == "flood") { vector st = [stof(argv(6)), stof(argv(7)), stof(argv(8))]; float RR = stof(argv(5)); string nm = strzone(argv(1)); Flood(nm, p, RR, st); }
		else if (k == "spot") { vector cs = TF_ClearSpot(p, 14, 56, 96); bprint(PRINT_HIGH, sprintf("SPOT %s clear %g moved %g floor %g ok %g\n", argv(1), TF_SpotClear(p, 14, 56), vlen([cs_x-p_x,cs_y-p_y,0]), cs_z - p_z, TF_SpotClear(cs, 14, 56))); }
		else {
			string nn = strzone(argv(1));
			tracebox(p, '-16 -16 -32', '16 16 24', p - '0 0 400', TRUE, world);
			bprint(PRINT_HIGH, sprintf("PT %s startsolid %g feet %g\n", nn, trace_startsolid, trace_endpos_z - 32));
		}
	}
	fclose(f); bprint(PRINT_HIGH, "TESTS DONE\n");
};
void() worldspawn =
{
	filestream f = fopen("props.txt", FILE_READ); string s;
	precache_model("progs/player.mdl");
	while ((s = fgets(f))) { tokenize_console(s); string m = strzone(argv(0)); Prop(m, [stof(argv(1)), stof(argv(2)), stof(argv(3))], [0, stof(argv(4)), 0]); }
	fclose(f); LoadKids();
	entity e = spawn(); e.think = Tests; e.nextthink = time + 1;
	if (cvar("t_notest") > 0) remove(e);
};
void() StartFrame = {};
void() PutClientInServer = { self.classname = "player"; self.solid = SOLID_NOT; self.movetype = MOVETYPE_NOCLIP; self.health = 100; self.view_ofs = '0 0 22'; setorigin(self, [cvar("cam_x"), cvar("cam_y"), cvar("cam_z")]); setsize(self,'-16 -16 -32','16 16 24'); };
void() ClientConnect = {}; void() ClientDisconnect = {}; void() SetNewParms = {}; void() SetChangeParms = {}; void() main = {};
void() PlayerPreThink = { setorigin(self, [cvar("cam_x"), cvar("cam_y"), cvar("cam_z")]); }; void() PlayerPostThink = {};
void() ClientKill = {}; void() info_player_start = {}; void() set_monster = {remove(self);};  void() light = {remove(self);};
