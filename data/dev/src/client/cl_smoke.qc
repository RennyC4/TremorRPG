// cl_smoke.qc - chimney smoke (2026-12-27), client only
//
// One soft puff every SMOKE_INTERVAL from each chimney near you, carried off by the same wind as the trees and grass
// (cl_wind.qc). The puffs are the particle effects chimney_smoke / _dusk / _night in haze.cfg: particles aren't lit by the
// world, so there is one for each brightness.
//
// Cost: a puff lives 7 seconds, so a chimney never has more than about 12 sprites up, and no town more than 7 chimneys:
// about 100 sprites, no lights, no network traffic. Nothing at all past SMOKE_DIST or with tremor_chimney_smoke 0.
//
// The spots are the tops of the chimneys, measured in the compiled .bsp files. If a house in dev/tools/maps/town1.py or
// towns.py (frosthaven) moves, change them here too. Not on the list on purpose: the ruined farmhouses (sr_house.bsp,
// nobody lives there). The houses of Dunewatch and Aetherion, the camp and the mills have no chimneys.

var float autocvar_tremor_chimney_smoke = 1;

#define SMOKE_CHIMNEYS 19
#define SMOKE_DIST 5000             // further away the fog hides it
#define SMOKE_INTERVAL 0.6
#define SMOKE_MAP "world.hmp"

float smoke_next[SMOKE_CHIMNEYS];
float smoke_flip;
float smoke_check;                  // next look at the list
float smoke_fx_ready;
float smoke_fx_day;
float smoke_fx_dusk;
float smoke_fx_night;

// top of chimney i. The first six (Elderfen) have two clay pots each, 'pot' 0 or 1
vector(float i, float pot) Smoke_Spot =
{
	vector elder = '-2194 -2046 60';    // bsps/town1.bsp in area_ents/elderfen/structs.ent
	vector frost = '15104 14080 230';   // bsps/frosthaven.bsp
	vector second = pot ? '17 0 -4' : '0 0 0';

	switch (i)
	{
	case 0: return elder + '-568 -620 696' + second;
	case 1: return elder + '426 690 528' + second; // the smithy's
	case 2: return elder + '1202 -300 536' + second;
	case 3: return elder + '1202 500 536' + second;
	case 4: return elder + '-1218 -760 566' + second;
	case 5: return elder + '-648 750 526' + second;
	case 6: return frost + '156 950 407';
	case 7: return frost + '-749.5 789 472';
	case 8: return frost + '740 766 391';
	case 9: return frost + '1076 -70 429';
	case 10: return frost + '-1011 0 369';
	case 11: return frost + '-768 -756 373';
	case 12: return frost + '618.5 -824.8 363';
	// smithies and restaurants (dev/tools/maps/trades.py prints these)
	case 13: return '-17112 -10088 291'; // smithy_d.bsp
	case 14: return '-18038 -11047 295'; // tavern_d.bsp
	case 15: return '15793 14297 451'; // smithy_f.bsp
	case 16: return '15568 13892 455'; // tavern_f.bsp
	case 17: return '-268 -1736 2819'; // smithy_a.bsp
	case 18: return '284 -1707 2823'; // tavern_a.bsp
	}
	return '0 0 0';
};

// Fires of the smithies (0-3) and the restaurants' ovens (4-7)
#define FORGE_FIRES 8
#define FORGE_DIST 1500
#define FORGE_INTERVAL 0.12
float forge_next;
float forge_fx;
float forge_oven_fx;
vector(float i) Forge_Spot =
{
	switch (i)
	{
	case 0: return '-1769 -1356 134'; // the smithy in town1.bsp (dev/tools/maps/town1.py)
	case 1: return '-17112 -10079 127'; // smithy_d.bsp
	case 2: return '15793 14306 287'; // smithy_f.bsp
	case 3: return '-259 -1736 2655'; // smithy_a.bsp
	case 4: return '-2751 -2666 356'; // tavern_e.bsp
	case 5: return '-18027 -11047 129'; // tavern_d.bsp
	case 6: return '15557 13892 289'; // tavern_f.bsp
	case 7: return '273 -1707 2657'; // tavern_a.bsp
	}
	return '0 0 0';
};

void(vector vieworg) Smoke_Update =
{
	float i, fx, late;
	vector org, vel;

	if (autocvar_tremor_chimney_smoke <= 0)
		return;
	if (cltime < smoke_check)
	{
		if (smoke_check - cltime < 1) // else the clock went back (new map)
			return;
	}
	smoke_check = cltime + 0.1;
	if (substring(world.model, -strlen(SMOKE_MAP), strlen(SMOKE_MAP)) != SMOKE_MAP)
		return;

	if (!smoke_fx_ready)
	{
		smoke_fx_day = particleeffectnum("chimney_smoke");
		smoke_fx_dusk = particleeffectnum("chimney_smoke_dusk");
		smoke_fx_night = particleeffectnum("chimney_smoke_night");
		smoke_fx_ready = TRUE;
	}

	// one small flame at a time, and only at the forge you stand near
	if (cltime >= forge_next || forge_next - cltime > 1)
	{
		forge_next = cltime + FORGE_INTERVAL;
		if (!forge_fx)
		{
			forge_fx = particleeffectnum("forge_fire");
			forge_oven_fx = particleeffectnum("oven_fire");
		}
		for (i = 0; i < FORGE_FIRES; i++)
		{
			org = Forge_Spot(i);
			if (vlen(org - vieworg) < FORGE_DIST)
				pointparticles((i < 4) ? forge_fx : forge_oven_fx, org, '0 0 1', 1);
		}
	}

	// world brightness, 0.1 at night .. 1 at noon (cl_daynight.qc)
	fx = smoke_fx_day;
	if (dn_lightmaps_w < 0.6)
		fx = smoke_fx_dusk;
	if (dn_lightmaps_w < 0.2)
		fx = smoke_fx_night;
	if (!fx) // client side effect numbers are negative: only 0 means "no such effect"
		return;

	// up, and along with the wind (tremor_wind: 0.25 = a slight breeze)
	vel = wind_dir * (6 + 34 * wind_str);
	vel_z = 27 - 7 * min(wind_str, 1);

	for (i = 0; i < SMOKE_CHIMNEYS; i++)
	{
		late = cltime - smoke_next[i];
		if (late < 0 && late > -2)
			continue;
		org = Smoke_Spot(i, smoke_flip);
		if (vlen(org - vieworg) > SMOKE_DIST)
			continue;
		pointparticles(fx, org, vel, 1);
		// never more than one puff to catch up; a little irregular, so the chimneys don't puff in step
		smoke_next[i] = cltime + SMOKE_INTERVAL * (0.8 + random() * 0.4);
		smoke_flip = !smoke_flip;
	}
};
