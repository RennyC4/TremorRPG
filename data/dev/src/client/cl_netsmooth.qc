// Other players, monsters and guards, smooth on a bad line too (Paula's suggestion, 2027-01-02)
//
// All of it happens here, on the client: nothing more is sent for it. What the server says about a place goes into a short history with the
// SERVER's time on it, not the time it got here, and the picture runs a little behind that: as little as the line allows (NS_Frame). So a late or a
// lost packet falls into the margin and nobody notices. When even the margin runs out the body goes on the way it went (NS_Ahead), stopped by walls,
// for a quarter of a second, and the truth is eased in when it comes. Nothing snaps back, nothing freezes.
//
// The own player isn't in here: his movement is predicted (entity_predict, cl_defs.qc).
// tremor_netsmooth 0 = as it was before. tremor_netsmooth_show 1 = the line's numbers, once a second in the console.

var float autocvar_tremor_netsmooth = 1;
var float autocvar_tremor_netsmooth_show = 0;

#define NS_KEEP 8             // updates kept
#define NS_TICK 0.05          // the server's tick (sv_mintic)
const float NS_MARGIN_MIN = 0.060;
const float NS_MARGIN_MAX = 0.220;
const float NS_AHEAD = 0.25;      // longest way on without news
const float NS_EASE = 0.060;      // a correction shrinks by half in this time
const float NS_TELEPORT = 220;    // further than this between two updates, or off by this much: there at once

.float ns_t[NS_KEEP];        // oldest first
.vector ns_org[NS_KEEP];
.vector ns_vel[NS_KEEP];
.float ns_yaw[NS_KEEP];
.float ns_n;
.vector ns_err;              // what is left of a correction
.float ns_err_yaw;
.float ns_speed_known;       // the velocity the server sends is the real one (players)
.float ns_step;              // usual time between its updates: monsters think every 0.1 s

float ns_ahead;              // newest server time minus the local clock, by the quickest packets
float ns_margin;
float ns_extra;               // more of it for monsters on a bad line: one lost packet is two of their steps, and nobody tells when they stop
float ns_late;               // how late packets come: goes up at once, down slowly
float ns_tick;               // usual time between two packets: a little more than sv_mintic
float ns_seen;               // server time of the last packet
float ns_clock;              // the time that is shown
float ns_cl_last;
float ns_lost;               // for tremor_netsmooth_show
float ns_got;
float ns_show_next;

// A packet came with the server time s
void(float s) NS_Packet =
{
	float gap, late;

	if (s == ns_seen)
		return;
	if (!ns_seen || s < ns_seen || s > ns_seen + 2) // first one, another map, a long silence
	{
		ns_ahead = s - cltime;
		ns_margin = 0.1;
		ns_late = 0.02;
		ns_tick = NS_TICK;
		ns_clock = s - ns_margin;
		ns_seen = s;
		return;
	}
	gap = s - ns_seen;
	ns_seen = s;
	ns_got++;
	late = ns_ahead - (s - cltime);      // behind the quickest one
	if (late < 0)
	{
		ns_ahead = s - cltime;
		late = 0;
	}
	else
		ns_ahead -= gap * 0.004;         // the clocks drift, and the way can get longer for good
	if (gap > ns_tick * 1.6 && gap < 0.5)
	{
		ns_lost += rint(gap / ns_tick) - 1;
		late += gap - ns_tick;           // news was missing for that long
	}
	else if (gap < 0.5)
		ns_tick += (gap - ns_tick) * 0.03;
	if (late > ns_late)
		ns_late += (min(late, 0.3) - ns_late) * 0.5;
	else
		ns_late += (late - ns_late) * min(gap * 0.5, 1); // forgets in a few seconds
};

// Once a frame, before anything is drawn
void() NS_Frame =
{
	float want, target, dt = cltime - ns_cl_last, off;

	ns_cl_last = cltime;
	if (!ns_seen)
		return;
	if (servertime > ns_seen) // a packet without news about anybody counts too
		NS_Packet(servertime);
	dt = bound(0, dt, 0.25);
	want = bound(NS_MARGIN_MIN, ns_tick + ns_late * 1.15 + 0.014, NS_MARGIN_MAX);
	ns_margin += bound(-0.03 * dt, want - ns_margin, 0.20 * dt); // the clock never jumps: it runs a little slower or faster
	ns_extra += bound(-0.03 * dt, min(ns_late * 0.9, 0.09) - ns_extra, 0.15 * dt);
	target = cltime + ns_ahead - ns_margin;
	ns_clock += dt;
	off = target - ns_clock;
	if (fabs(off) > 0.5)
		ns_clock = target;
	else
		ns_clock += bound(-0.25 * dt, off * min(dt * 4, 1), 0.10 * dt);
	if (autocvar_tremor_netsmooth_show && cltime > ns_show_next)
	{
		ns_show_next = cltime + 1;
		print(sprintf("line: %g updates, %g lost, late %g ms, shown %g ms behind\n", ns_got, ns_lost, rint(ns_late * 1000), rint((cltime + ns_ahead - ns_clock) * 1000)));
		ns_got = ns_lost = 0;
	}
};

// Where it would be dt after its last news: on, slower and slower
vector(entity e, vector p, vector v, float dt) NS_Ahead =
{
	vector to;
	dt = bound(0, dt, NS_AHEAD);
	if (vlen(v) < 8 || !dt)
		return p;
	if (e.flags & FL_ONGROUND)
		v_z = 0;
	to = p + v * (NS_AHEAD * (1 - pow(2.71828, -dt / NS_AHEAD)));
	if (!(e.flags & FL_ONGROUND) && e.ns_speed_known && !e.climbing && e.levitate_finished < time && e.waterlevel < 2)
		to_z -= 400 * dt * dt; // half of sv_gravity
	if (dt > 0.03)
	{	// not through a wall, and over the ground
		tracebox(p + '0 0 18', '-12 -12 0', '12 12 36', to + '0 0 18', MOVE_NOMONSTERS, e);
		if (trace_startsolid)
			return p;
		to = trace_endpos;
		if (e.flags & FL_ONGROUND)
		{
			tracebox(to, '-12 -12 0', '12 12 36', to - '0 0 44', MOVE_NOMONSTERS, e);
			to_z = (trace_fraction < 1 && !trace_startsolid) ? trace_endpos_z : p_z;
		}
		else
			to_z -= 18;
	}
	return to;
};

// What thinks less often than the server ticks is shown that much later
float(entity e) NS_Time = { return ns_clock - (e.ns_speed_known ? 0 : max(0, e.ns_step - ns_tick) + ns_extra); };

vector ns_out_vel;
float ns_out_yaw;

// Its place at the server time t: a curve through the updates, so that it doesn't turn a corner at each of them
vector(entity e, float t) NS_At =
{
	float i, n = e.ns_n, h, f, f2, f3, d0;
	vector a, b, ma, mb;

	i = n - 1;
	if (t >= e.ns_t[i] || n < 2)
	{
		ns_out_yaw = e.ns_yaw[i];
		a = e.ns_vel[i];
		if (n >= 2 && !e.ns_speed_known)
		{
			h = e.ns_t[i] - e.ns_t[i - 1];
			a = (h > 0 && h < 0.3) ? (e.ns_org[i] - e.ns_org[i - 1]) * (1 / h) : '0 0 0';
			// no news from something that thinks every 0.1 s means that it stands, unless nothing came at all
			if (ns_seen > e.ns_t[i] + e.ns_step * 1.8)
				a = '0 0 0';
		}
		ns_out_vel = a;
		if (t <= e.ns_t[i])
			return e.ns_org[i];
		return NS_Ahead(e, e.ns_org[i], a, t - e.ns_t[i]);
	}
	for (i = n - 2; i > 0; i--)
		if (e.ns_t[i] <= t)
			break;
	a = e.ns_org[i];
	b = e.ns_org[i + 1];
	h = e.ns_t[i + 1] - e.ns_t[i];
	f = bound(0, (t - e.ns_t[i]) / h, 1);
	ns_out_yaw = LerpAngle(e.ns_yaw[i], e.ns_yaw[i + 1], f);
	ma = mb = (b - a) * (1 / h);
	ns_out_vel = e.ns_speed_known ? e.ns_vel[i] + (e.ns_vel[i + 1] - e.ns_vel[i]) * f : ma;
	if (vlen(b - a) < 0.2)
		return a + (b - a) * f;
	// slopes at both ends, from the stretches before and after. One that stands or turns back gets a straight line there: no overshoot
	if (i > 0)
	{
		d0 = e.ns_t[i] - e.ns_t[i - 1];
		ma = (a - e.ns_org[i - 1]) * (1 / d0);
		ma = (vlen(ma) < 1 || ma * mb <= 0) ? mb : (ma * h + mb * d0) * (1 / (h + d0));
	}
	vector straight = mb;
	if (i + 2 < n)
	{
		d0 = e.ns_t[i + 2] - e.ns_t[i + 1];
		mb = (e.ns_org[i + 2] - b) * (1 / d0);
		mb = (vlen(mb) < 1 || mb * straight <= 0) ? straight : (mb * h + straight * d0) * (1 / (h + d0));
	}
	f2 = f * f;
	f3 = f2 * f;
	return a * (2 * f3 - 3 * f2 + 1) + ma * ((f3 - 2 * f2 + f) * h) + b * (3 * f2 - 2 * f3) + mb * ((f3 - f2) * h);
};

// News about e (CSQC_Ent_Update, after its fields are read). known: .velocity is its real one. step: usual time between its updates
void(entity e, float isnew, float known, float step) NS_Update =
{
	float i, n, t = servertime, yaw0, back;
	vector was;

	NS_Packet(t);
	if (isnew)
		e.ns_n = e.ns_step = 0;
	e.ns_speed_known = known;
	if (!e.ns_step)
		e.ns_step = step;
	n = e.ns_n;
	if (n)
		if (t < e.ns_t[n - 1] || vlen(e.last_origin - e.ns_org[n - 1]) > NS_TELEPORT)
			n = e.ns_n = 0;
	if (!n)
	{
		e.ns_err = '0 0 0';
		e.ns_err_yaw = 0;
	}
	else
	{
		was = NS_At(e, NS_Time(e));
		yaw0 = ns_out_yaw;
		back = t - e.ns_t[n - 1];
		if (!known && back > 0.03 && back < e.ns_step * 1.6) // what it really is: thinks wait for the server's next tick
			e.ns_step += (back - e.ns_step) * 0.1;
		step = e.ns_step;
		// It stood (nothing is sent then) and now moves: it left its place one step ago, not back when it was last heard of
		if (t - e.ns_t[n - 1] > step * 1.5 && (!known || vlen(e.ns_vel[n - 1]) < 8))
		{
			back = t - step;
			if (n == NS_KEEP)
			{
				for (i = 1; i < n; i++)
				{
					e.ns_t[i - 1] = e.ns_t[i];
					e.ns_org[i - 1] = e.ns_org[i];
					e.ns_vel[i - 1] = e.ns_vel[i];
					e.ns_yaw[i - 1] = e.ns_yaw[i];
				}
				n--;
			}
			e.ns_t[n] = back;
			e.ns_org[n] = e.ns_org[n - 1];
			e.ns_vel[n] = e.ns_vel[n - 1];
			e.ns_yaw[n] = e.ns_yaw[n - 1];
			n++;
		}
	}
	float twice = FALSE;
	if (n) // (&& looks at both sides here)
		twice = (t == e.ns_t[n - 1]);
	if (twice)
		n--; // twice in one packet: the last word counts
	else if (n == NS_KEEP)
	{
		for (i = 1; i < n; i++)
		{
			e.ns_t[i - 1] = e.ns_t[i];
			e.ns_org[i - 1] = e.ns_org[i];
			e.ns_vel[i - 1] = e.ns_vel[i];
			e.ns_yaw[i - 1] = e.ns_yaw[i];
		}
		n--;
	}
	e.ns_t[n] = t;
	e.ns_org[n] = e.last_origin;
	e.ns_vel[n] = e.last_velocity;
	e.ns_yaw[n] = e.last_angles_y;
	n++;
	if (e.ns_n)
	{	// what this changes about the picture right now is eased in
		e.ns_n = n;
		e.ns_err += was - NS_At(e, NS_Time(e));
		if (vlen(e.ns_err) > NS_TELEPORT)
			e.ns_err = '0 0 0';
		e.ns_err_yaw += LerpAngle(0, yaw0 - ns_out_yaw, 1);
		e.ns_err_yaw = anglemod(e.ns_err_yaw + 180) - 180;
	}
	e.ns_n = n;
};

// This frame's place: .origin, .angles_y and .velocity. FALSE = not for this one, do as before
float(entity e) NS_Place =
{
	float k;
	if (!autocvar_tremor_netsmooth || !e.ns_n)
		return FALSE;
	k = pow(0.5, frametime / NS_EASE);
	e.ns_err = e.ns_err * k;
	e.ns_err_yaw *= k;
	e.origin = NS_At(e, NS_Time(e)) + e.ns_err;
	e.angles_x = 0;
	e.angles_z = LerpAngle(e.angles_z, e.last_angles_z, min(1, frametime * 10));
	e.angles_y = ns_out_yaw + e.ns_err_yaw;
	e.velocity = ns_out_vel; // the legs go with the body that is seen
	return TRUE;
};
