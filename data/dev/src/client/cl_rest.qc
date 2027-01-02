//
// Sitting down by a bonfire and getting up again (2027-01-02). The white flash is gone: a low warm glow comes up from below, sparks rise through it, and
// the camera glides to its circle round you and back, instead of jumping. The body goes down and up in Anim_FadeLength (cl_anim.qc).
//
#define REST_GLIDE 1.1   // seconds the camera takes
#define REST_GLOW 2.6    // seconds of glow and sparks
#define REST_SPARKS 26

float rest_was;
float rest_at;           // when it changed, 0 = not in this session
float rest_have;         // the last camera below is a real one
vector rest_org, rest_ang;
vector rest_fromorg, rest_fromang;

float(float a, float b, float k) Rest_LerpAngle =
{
	float d = anglemod(b - a);
	if (d > 180)
		d -= 360;
	return a + d * k;
};

// From CSQC_UpdateView, when the camera of this frame is set
void() Rest_Camera =
{
	float sits = (getstatf(STAT_BONFIRE) != 0);
	float k;
	vector o = getproperty(VF_ORIGIN), a = getproperty(VF_ANGLES);

	if (getstatf(STAT_HEALTH) <= 0)
	{
		rest_have = FALSE;
		rest_was = sits;
		return;
	}
	if (sits != rest_was)
	{
		rest_was = sits;
		if (rest_have)
		{
			rest_at = cltime;
			rest_fromorg = rest_org;
			rest_fromang = rest_ang;
		}
	}
	if (rest_at && cltime < rest_at + REST_GLIDE && vlen(rest_fromorg - o) < 400) // (not across the map: you were moved)
	{
		k = bound(0, (cltime - rest_at) / REST_GLIDE, 1);
		k = k * k * (3 - 2 * k);
		o = rest_fromorg + (o - rest_fromorg) * k;
		a_x = Rest_LerpAngle(rest_fromang_x, a_x, k);
		a_y = Rest_LerpAngle(rest_fromang_y, a_y, k);
		a_z = 0;
		setproperty(VF_ORIGIN, o);
		setproperty(VF_ANGLES, a);
	}
	rest_org = o;
	rest_ang = a;
	rest_have = TRUE;
};

float(float f) Rest_Frac = { return f - floor(f); };

// The glow and the sparks, under the HUD
void() Rest_Glow =
{
	float t, a, i, r, x, y, l;

	if (!rest_was || !rest_at)
		return;
	t = cltime - rest_at;
	if (t < 0 || t > REST_GLOW)
		return;
	a = bound(0, t / 0.7, 1) * bound(0, (REST_GLOW - t) / 1.5, 1);
	for (i = 0; i < 12; i++) // from the bottom edge up, thinner and thinner
		drawfill([0, g_height * (1 - (i + 1) / 24)], [g_width, g_height / 24 + 1], '1 0.42 0.12', a * 0.20 * (1 - i / 12) * (1 - i / 12), 1);
	for (i = 0; i < REST_SPARKS; i++)
	{
		r = Rest_Frac(i * 0.6180339);
		l = (t / REST_GLOW) * (0.8 + 0.7 * Rest_Frac(i * 0.377)) - 0.25 * Rest_Frac(i * 0.731); // how far up it is
		if (l <= 0 || l >= 1)
			continue;
		x = g_width * r + sin(t * (1.3 + r) + i * 2.1) * 14;
		y = g_height * (1 - l * 0.62);
		drawfill([x, y], [1.6, 1.6], '1 0.62 0.25', a * (1 - l) * 0.9, 1);
	}
};
