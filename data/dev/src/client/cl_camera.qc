//
// CSQC cameras
//

// ============================
// FREE ORBIT (Morrowind style)
// Hold the camera key and move the mouse to swing the camera around the player.
// A quick tap still switches between first and third person.
// Releasing the key eases the camera back behind the player.
// ============================
float camorbit_key;       // scan code of the held camera key, 0 when not held
float camorbit_presstime; // when it was pressed
float camorbit_movedist;  // degrees of mouse movement since it was pressed
float camorbit_active;    // the orbit view is showing this frame
float camorbit_yaw;       // camera offset from the view angles, degrees
float camorbit_pitch;
float camorbit_zoom;      // orbit zoom factor: 1 = normal distance/height, 0 = fully zoomed in (below)
float camorbit_zoom_have; // camorbit_zoom initialised yet (a global with an initialiser is a
                          // constant in fteqcc, so it starts at 1 via the flag below instead)
float camorbit_was_login; // TRUE while the login screen was up last frame (reset the camera on login, below)
float camorbit_restore_third; // server asked for third person (saved state) before login finished
const float CAMORBIT_HOLD_TIME = 0.35; // held at least this long = orbit, shorter = tap (toggle)
const float CAMORBIT_MOVE_MIN = 14;    // degrees of mouse movement that turn a press into an orbit (was 2: ordinary mouse drift during a tap cancelled the toggle and the orbit zoom flipped the view out and back)
const float CAMORBIT_PITCH_MIN = -60;  // camera low, looking up (+x is down)
const float CAMORBIT_PITCH_MAX = 80;   // camera high, looking down
const float CAMORBIT_RETURN_HALFLIFE = 0.06; // seconds, easing back behind the player
const float CAMORBIT_ZOOM_DIST = 0.75;   // camera distance while orbiting: 25% closer (100 -> 75)
const float CAMORBIT_ZOOM_HEIGHT = 0.36; // camera height while orbiting: 64% lower (20 -> 7.2); was 40% lower (20 -> 12)

// switch between first and third person (the "toggle_camera" bind / command)
void() Camera_ToggleMode =
{
	// Blocked on the login screen and while logged out. The camera key is "r",
	// and the login name RenegadeC starts with it, so a login-screen toggle would
	// leave the player in third person when they spawn. STAT_LOGGEDIN is a second,
	// independent signal from STAT_MENU, so a stale menu stat can't let a toggle
	// through. (The server also refuses the toggle unless the menu is off:
	// CSEv_CameraToggle_f, sv_player.qc.)
	if (!getstatf(STAT_LOGGEDIN))
		return;

	float player_menu = getstatf(STAT_MENU);
	float atbonfire = getstatf(STAT_BONFIRE);

	if (!player_menu && !atbonfire)
	{
		if (!camera_mode)
		{
			sendevent("CameraToggle", "f", 1); // send camera mode to SSQC for various reasons
			camera_mode = TRUE;
		}
		else
		{
			sendevent("CameraToggle", "f", 0);
			camera_mode = FALSE;
		}
	}
};

// The toggle_camera COMMAND (server stuffcmd restoring saved third person on
// login/transfer, sv_saveload/sv_player). A toggle here races the login reset
// below and flips the wrong way on transfer, so the command deterministically
// SETS third person; the key tap (CameraOrbit_KeyUp) still toggles. If login
// hasn't finished (menu up / not logged in) remember it and apply on leaving
// the login screen instead of dropping it.
void() Camera_RestoreThird =
{
	if (!getstatf(STAT_LOGGEDIN) || getstatf(STAT_MENU))
	{
		camorbit_restore_third = TRUE;
		return;
	}
	camorbit_restore_third = FALSE;
	if (!camera_mode)
	{
		camera_mode = TRUE;
		sendevent("CameraToggle", "f", 1);
	}
};

// key bound to toggle_camera pressed: start holding. TRUE = event handled
float(float scanx) CameraOrbit_KeyDown =
{
	if (camorbit_key == scanx)
		return TRUE; // key repeat while held
	if (camorbit_key)
		return FALSE; // a second camera key while one is held: leave it to the bind

	camorbit_key = scanx;
	camorbit_presstime = time;
	camorbit_movedist = 0;
	return TRUE;
};

// key released: a quick tap toggles the camera mode, a hold just ends the orbit. TRUE = event handled
float(float scanx) CameraOrbit_KeyUp =
{
	if (!camorbit_key || scanx != camorbit_key)
		return FALSE;

	float tap = FALSE;
	if (camorbit_movedist < CAMORBIT_MOVE_MIN && time - camorbit_presstime < CAMORBIT_HOLD_TIME)
		tap = TRUE;

	camorbit_key = 0;

	if (tap)
		Camera_ToggleMode();
	return TRUE;
};

// mouse moved: while the key is held it turns the camera, not the player. TRUE = event handled
float(float dx, float dy) CameraOrbit_MouseDelta =
{
	if (!camorbit_key || lock_on_active)
		return FALSE;

	float sens = cvar("sensitivity");
	float dyaw = dx * sens * cvar("m_yaw");
	float dpitch = dy * sens * cvar("m_pitch");

	camorbit_yaw = anglemod(camorbit_yaw - dyaw + 180) - 180; // keep in -180..180 so the return takes the short way
	camorbit_pitch = bound(CAMORBIT_PITCH_MIN - CAMORBIT_PITCH_MAX, camorbit_pitch + dpitch, CAMORBIT_PITCH_MAX - CAMORBIT_PITCH_MIN);
	camorbit_movedist += fabs(dyaw) + fabs(dpitch);
	return TRUE;
};

// right stick moved (cl_gamepad.qc): same as the mouse version above but the caller already works in degrees,
// so there is no sensitivity / m_yaw scaling. TRUE = event handled
float(float dyaw, float dpitch) CameraOrbit_Degrees =
{
	if (!camorbit_key || lock_on_active)
		return FALSE;

	camorbit_yaw = anglemod(camorbit_yaw - dyaw + 180) - 180;
	camorbit_pitch = bound(CAMORBIT_PITCH_MIN - CAMORBIT_PITCH_MAX, camorbit_pitch + dpitch, CAMORBIT_PITCH_MAX - CAMORBIT_PITCH_MIN);
	camorbit_movedist += fabs(dyaw) + fabs(dpitch);
	return TRUE;
};

// every frame, before the cameras
void(float health, float atbonfire, float player_menu) CameraOrbit_Update =
{
	// Leaving the login screen: reset to first person. camera_mode is a client
	// global that is never reset, so a player who logged out in third person came
	// back in third person — while the server starts a fresh character in first
	// person (camera_toggle is FALSE on a new entity, sv_player.qc), so the two
	// disagreed. Resetting here matches the server and stops the "I start in
	// third person" surprise. The event keeps the server in sync (it accepts it
	// now that the menu is off).
	if (player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
		camorbit_was_login = TRUE;
	else if (camorbit_was_login)
	{
		camorbit_was_login = FALSE;
		if (camorbit_restore_third)
		{
			// Server restored saved third person: keep it, don't reset under it.
			camorbit_restore_third = FALSE;
			if (!camera_mode)
			{
				camera_mode = TRUE;
				sendevent("CameraToggle", "f", 1);
			}
		}
		else if (camera_mode)
		{
			camera_mode = FALSE;
			sendevent("CameraToggle", "f", 0);
		}
	}

	// cancel (without toggling) if anything takes over the camera or the keyboard
	if (camorbit_key)
	{
		if (health <= 0 || atbonfire || player_menu || cursor_mode)
			camorbit_key = 0;
	}

	camorbit_active = FALSE;
	if (camorbit_key && !lock_on_active)
	{
		if (camorbit_movedist >= CAMORBIT_MOVE_MIN || time - camorbit_presstime >= CAMORBIT_HOLD_TIME)
			camorbit_active = TRUE;
	}

	// not orbiting: ease back behind the player
	if (!camorbit_active)
	{
		float k = pow(0.5, frametime / CAMORBIT_RETURN_HALFLIFE);
		camorbit_yaw = camorbit_yaw * k;
		camorbit_pitch = camorbit_pitch * k;
		if (fabs(camorbit_yaw) < 0.1)
			camorbit_yaw = 0;
		if (fabs(camorbit_pitch) < 0.1)
			camorbit_pitch = 0;
	}
};

// death camera
void() Camera_DeathCam =
{
	if (cvar("developer") > 0)
		return;

	vector plyr_pos = getproperty(VF_ORIGIN);
	vector ang = [90, cltime * 16, 0];

	makevectors(ang);

	if (deathcam_dist < 120)
		deathcam_dist += (35 * frametime);

	vector cam_start = plyr_pos;
	vector cam_end = plyr_pos - v_forward * deathcam_dist;

    tracebox(cam_start, '-8 -8 -8', '8 8 8', cam_end, MOVE_NOMONSTERS, self);

	vector cam_pos;
	if (trace_fraction <= 1) // hit wall
		cam_pos = trace_endpos;
	else
		cam_pos = cam_end;

	setviewprop(VF_VIEWENTITY, 0);
	setviewprop(VF_ORIGIN, cam_pos);
	setviewprop(VF_ANGLES, ang);
};

// idle + bonfire camera
void() Camera_IdleOrbit =
{
	if (cvar("developer") > 0)
		return;

    float health = getstatf(STAT_HEALTH);
	float atbonfire = getstatf(STAT_BONFIRE);

    if (health <= 0)
        return;

    vector plyr_pos = getproperty(VF_ORIGIN);
	vector ang;
	if (!atbonfire)
		ang = [0, cltime * 16, 0];
	else
		ang = [16, cltime * 16, 0];

    makevectors(ang);

	vector cam_offset;
	if (!atbonfire)
		cam_offset = -v_forward * 64 - v_up * 16;
	else
		cam_offset = -v_forward * 128 + v_up * 32;
    vector cam_target = plyr_pos + cam_offset;

	tracebox(plyr_pos, [-4, -4, -4], [4, 4, 4], cam_target, MOVE_NOMONSTERS, world); // buildings and terrain only: trees and creatures don't push the camera

	vector final_pos;
    if (trace_fraction <= 1) // hit wall
        final_pos = trace_endpos + trace_plane_normal * 2;
	else
		final_pos = cam_target;

    setviewprop(VF_VIEWENTITY, 0);
    setviewprop(VF_ORIGIN, final_pos);
    setviewprop(VF_ANGLES, ang);
};

// regular 3rd person camera
void() Camera_Third =
{
	if (cvar("developer") > 0)
		return;

	float health = getstatf(STAT_HEALTH);
	if (health <= 0)
		return;

	vector plyr_pos = getproperty(VF_ORIGIN);
	vector ang = getproperty(VF_ANGLES);

	// free orbit offset (held camera key, or easing back after it)
	if (camorbit_yaw || camorbit_pitch)
	{
		float basepitch = ang_x;
		ang_y = ang_y + camorbit_yaw;
		ang_x = bound(CAMORBIT_PITCH_MIN, ang_x + camorbit_pitch, CAMORBIT_PITCH_MAX);
		if (camorbit_active)
			camorbit_pitch = ang_x - basepitch; // don't wind up past the limits
		setproperty(VF_ANGLES, ang);
	}

	makevectors(ang);

	// Orbit zoom (2026-12-08): while the orbit view is showing, the camera glides 25%
	// closer and 40% lower, and glides back when the hold ends. Same half-life easing
	// as the orbit return, so it never snaps either way. Applied here only, to the
	// values used for cam_pos: thirdcam_dist / thirdcam_distz and their animation in
	// cl_main.qc are untouched. Driven off camorbit_active (the orbit view actually
	// showing), not the key, so the zoom starts with the orbit, not the press.
	if (!camorbit_zoom_have) // first frame: start unzoomed, so login / map transfer never starts zoomed
	{
		camorbit_zoom = 1;
		camorbit_zoom_have = TRUE;
	}
	float zoom_target = camorbit_active ? 0 : 1;
	float zoom_k = pow(0.5, frametime / CAMORBIT_RETURN_HALFLIFE);
	camorbit_zoom = zoom_target + (camorbit_zoom - zoom_target) * zoom_k;
	if (fabs(camorbit_zoom - zoom_target) < 0.01)
		camorbit_zoom = zoom_target;
	float dist_mult = CAMORBIT_ZOOM_DIST + (1 - CAMORBIT_ZOOM_DIST) * camorbit_zoom;
	float height_mult = CAMORBIT_ZOOM_HEIGHT + (1 - CAMORBIT_ZOOM_HEIGHT) * camorbit_zoom;

    vector cam_pos = getproperty(VF_ORIGIN) - v_forward * (thirdcam_dist * dist_mult) + v_up * (thirdcam_distz * height_mult);
    tracebox(plyr_pos, '-16 -16 -16', '16 16 16', cam_pos, MOVE_NOMONSTERS, self);

	self.hitcontentsmaski = CONTENTBIT_BODY|CONTENTBIT_SOLID|CONTENTBIT_PLAYERCLIP|CONTENTBIT_SKY; // Do not go into clip brushes

	if (trace_fraction <= 1) // hit wall
		setproperty(VF_ORIGIN, trace_endpos);
	else
		setproperty(VF_ORIGIN, cam_pos);

    setproperty(VF_AFOV, 90);

	// prevent player model intrusion
	float dist = vlen(trace_endpos - plyr_pos);
	if (dist < 24)
		setviewprop(VF_VIEWENTITY, player_localentnum);
	else
		setviewprop(VF_VIEWENTITY, 0.0);

	camera_gdist = dist;
};