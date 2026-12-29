//
// Spin down (2026-12-06): use less CPU while nobody is connected
//
// Once no client has been connected for sv_spindown_delay seconds, the server's physics tick slows down to one
// every sv_spindown_tic seconds (through the engine cvars sv_mintic and sv_maxtic). The world keeps running (day/night
// clock, respawn timers, weather), just in fewer, larger steps. As soon as a client slot is in use again (someone is
// connecting, before they've even finished loading) the original sv_mintic / sv_maxtic values are put back.
//
// With mapcluster each map is its own server process, so each map spins down by itself when it's empty.
//
// Server cvars:
//   sv_spindown        1 = on (default), 0 = off (setting it to 0 also wakes a spun-down server)
//   sv_spindown_delay  seconds with nobody connected before spinning down (default 30, at least 5)
//   sv_nodeclose       minutes with nobody on this map before its server process closes, 0 = never (default 30).
//                      Only with +mapcluster, and never the overworld or node 1. The cluster starts the map again by
//                      itself the next time somebody goes there (a fresh map: monsters, ore and chests are back).
//   sv_spindown_tic    seconds between physics ticks while spun down (default 1 = 1 tick a second, 0.05 .. 2).
//                      1s is plenty for an empty map: respawn/chest/day-night timers all run on server
//                      time and nobody is there to see coarser steps. Wake-up can lag by up to one
//                      spun-down tick, so values above 1 trade a slower first response for less CPU.
//                      A change takes effect the next time the server spins down.
//
// Internal, don't set these by hand: tremor_sv_spindown_saved_mintic / tremor_sv_spindown_saved_maxtic hold the values to put back,
// and are empty while the server is awake. They're cvars rather than globals so that a map change or the daily restart
// while spun down still puts the original values back (SpinDown_Init). Don't change sv_mintic / sv_maxtic while the
// server is spun down: waking up puts back the values from before.
//
// The server console says when it spins down (with the tick rate it was running at) and when it wakes up.
//

#define SPINDOWN_CHECK_INTERVAL 1 // seconds between client counts while awake (while spun down: every tick)
#define SPINDOWN_RATE_WINDOW 5 // seconds over which the normal tick rate is measured, for the console message

float spindown_empty;        // TRUE while no client slot is in use
float spindown_empty_since;  // time the last client left (or the map started)
float spindown_next_check;
float spindown_frames;       // physics frames since spindown_rate_start
float spindown_rate_start;
float spindown_tickrate;     // last measured physics ticks per second while awake (0 = not measured yet)
float node_closing;          // the quit has been sent
float spindown_failed;       // the engine wouldn't take the change: don't retry until the next map

float() SpinDown_IsDown =
{
	return (cvar_string("tremor_sv_spindown_saved_mintic") != "");
};

float() SpinDown_Tic =
{
	return bound(0.05, cvar("sv_spindown_tic"), 2);
};

float() SpinDown_Delay =
{
	return max(5, cvar("sv_spindown_delay"));
};

// Same idea as Cvar_EnsureDefault (sv_main.qc): an existing but empty cvar gets the default
void(string name, string def) SpinDown_EnsureCvar =
{
	registercvar(name, def);
	if (cvar_string(name) == "")
		cvar_set(name, def);
};

// Client slots in use: connected, loading or playing (not the bots of the War Games). Client slots are the first entities,
// so the loop stops at the first entity that isn't one.
float() SpinDown_ClientCount =
{
	float n = 0;
	float ct;

	for (entity e = nextent(world); e; e = nextent(e))
	{
		ct = clienttype(e);
		if (ct == CLIENTTYPE_NOTACLIENT)
			break;
		if (ct != CLIENTTYPE_DISCONNECTED && ct != CLIENTTYPE_BOT)
			n += 1;
	}
	return n;
};

// Put the saved sv_mintic / sv_maxtic back and forget them. Returns FALSE if nothing was saved.
float() SpinDown_Restore =
{
	if (!SpinDown_IsDown())
		return FALSE;

	// cvar_string can point at the cvar's own text, so use the saved values before clearing them
	cvar_set("sv_mintic", cvar_string("tremor_sv_spindown_saved_mintic"));
	cvar_set("sv_maxtic", cvar_string("tremor_sv_spindown_saved_maxtic"));
	cvar_set("tremor_sv_spindown_saved_mintic", "");
	cvar_set("tremor_sv_spindown_saved_maxtic", "");

	spindown_frames = 0; // measure the normal tick rate afresh
	spindown_rate_start = time;
	return TRUE;
};

void(string why) SpinDown_Up =
{
	if (SpinDown_Restore())
		print("Spin down: ", why, ", back to the normal tick rate\n");
};

void() SpinDown_Down =
{
	float tic = SpinDown_Tic();
	string old_min, old_max;

	if (SpinDown_IsDown() || spindown_failed)
		return;
	if (cvar("sv_mintic") >= tic)
		return; // already ticking at least this slowly, nothing to save

	old_min = cvar_string("sv_mintic");
	old_max = cvar_string("sv_maxtic");
	if (old_min == "" || old_max == "")
		return; // engine without these cvars: leave it alone

	// save first (sv_mintic / sv_maxtic are only changed after old_min / old_max have been used)
	cvar_set("tremor_sv_spindown_saved_maxtic", old_max);
	cvar_set("tremor_sv_spindown_saved_mintic", old_min); // set last: a non-empty saved_mintic means "spun down"

	// sv_maxtic the same as sv_mintic: one fixed tick each time, rather than several shorter catch-up ticks
	cvar_set("sv_mintic", ftos(tic));
	cvar_set("sv_maxtic", ftos(tic));

	if (fabs(cvar("sv_mintic") - tic) > 0.001 || fabs(cvar("sv_maxtic") - tic) > 0.001)
	{
		SpinDown_Restore(); // the engine didn't take the change: put everything back as it was
		spindown_failed = TRUE; // and don't try again every second
		print("Spin down: the engine didn't accept the new sv_mintic / sv_maxtic, not spinning down on this map\n");
		return;
	}

	string was = "";
	if (spindown_tickrate > 0)
		was = strcat(" (was about ", ftos(rint(spindown_tickrate)), " a second)");
	print("Spin down: nobody connected for ", ftos(rint(SpinDown_Delay())), " s, one physics tick every ",
		cvar_string("sv_mintic"), " s until someone connects", was, "\n");
};

// Close this map's server process once nobody has been here for sv_nodeclose minutes. The root process notices and forgets
// the node, and MSV_FindSubServerName (engine) starts a new one when a player asks for the map again.
float() Area_IsOverworld; // sv_areaload.qc

void() Node_CheckClose =
{
	float mins = cvar("sv_nodeclose");

	if (mins <= 0 || node_closing)
		return;
	if (serverid <= 1) // not a cluster node (0), or the first one: that's where everybody logs in
		return;
	if (Area_IsOverworld())
		return;
	if (time - spindown_empty_since < mins * 60)
		return;

	node_closing = TRUE;
	print("Node ", itos(serverid), " (", mapname, "): nobody here for ", ftos(mins), " minutes, closing. It starts again when someone comes back.\n");
	localcmd("quit\n");
};

// SetNewParms: the cluster has just reserved a slot for somebody on their way here. They don't count as a client until
// they've connected, a few seconds later, so without this the node could close with a player at the door.
void() SpinDown_PlayerComing =
{
	spindown_empty_since = time;
};

// worldspawn
void() SpinDown_Init =
{
	SpinDown_EnsureCvar("sv_spindown", "1");
	SpinDown_EnsureCvar("sv_spindown_delay", "30");
	SpinDown_EnsureCvar("sv_spindown_tic", "1");
	SpinDown_EnsureCvar("sv_nodeclose", "30");
	node_closing = FALSE;
	registercvar("tremor_sv_spindown_saved_mintic", ""); // empty = awake
	registercvar("tremor_sv_spindown_saved_maxtic", "");

	// The previous map (or the 24 hour restart) happened while spun down: start this one at the normal rate.
	// If it's still empty it spins down again after sv_spindown_delay.
	SpinDown_Up("new map");

	spindown_empty = TRUE; // counted from the map start. Players coming over from the previous map are still
	spindown_empty_since = time; // connected, so the first check (in a second) sees them.
	spindown_next_check = time + SPINDOWN_CHECK_INTERVAL;
	spindown_frames = 0;
	spindown_rate_start = time;
	spindown_tickrate = 0;
	spindown_failed = FALSE;
};

// StartFrame, every physics tick
void() SpinDown_Frame =
{
	float down = SpinDown_IsDown();

	if (!down)
	{
		spindown_frames += 1;
		if (time - spindown_rate_start >= SPINDOWN_RATE_WINDOW)
		{
			spindown_tickrate = spindown_frames / (time - spindown_rate_start);
			spindown_frames = 0;
			spindown_rate_start = time;
		}

		if (time < spindown_next_check)
			return;
	}
	spindown_next_check = time + SPINDOWN_CHECK_INTERVAL;

	if (SpinDown_ClientCount() > 0)
	{
		spindown_empty = FALSE;
		SpinDown_Up("a player is connecting");
		return;
	}

	if (!spindown_empty)
	{
		spindown_empty = TRUE;
		spindown_empty_since = time;
	}

	Node_CheckClose();

	if (!cvar("sv_spindown"))
	{
		SpinDown_Up("sv_spindown is 0");
		return;
	}

	if (!down && time - spindown_empty_since >= SpinDown_Delay())
		SpinDown_Down();
};

// ClientConnect: someone finished loading. Normally the check above has already woken the server while they were
// connecting; this makes sure.
void() SpinDown_ClientJoined =
{
	spindown_empty = FALSE;
	SpinDown_Up("a player joined");
};
