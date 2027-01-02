//
// Player HUD
//

float cl_helmet_toggle_finished;

// FPS round 2: cached "cur / max" bar texts (Draw_Health/Mana/Stamina/Exp rebuilt them
// with strcat+ftos every frame). Keyed on the displayed values: FloatToIntString cuts
// the decimals, so the key is the value truncated toward zero, exactly what it shows.
string hud_health_txt;  float hud_health_cur, hud_health_max;
string hud_mana_txt;    float hud_mana_cur, hud_mana_max;
string hud_stam_txt;    float hud_stam_cur;
string hud_exp_txt;     float hud_exp_cur, hud_exp_max;
float(float v) Hud_Trunc = { return (v < 0) ? ceil(v) : floor(v); };
.float nametag_los; // cached name-tag line-of-sight (staggered traces)
float doll_summary_seen_frame; // framecount UI_DrawPlayerSummary last drew (fresh-entry reset)

vector inventory_scroll_offset;
vector magic_scroll_offset;

// Protos
float(vector startpos, float max_width, string text) UI_DrawWrappedText;
void(vector pos, float turn_rate) Draw_3DPDoll; // cl_hud_doll.qc
float(vector pos, vector size, string id, float enabled, float turn_rate) Doll_DragUpdate; // cl_hud_doll.qc
void() Doll_ResetPreviewAngle; // cl_hud_doll.qc
void() Doll_DragResetState; // cl_hud_doll.qc
string(string s) StripColors;
float(float type, string name) Hotbar_IsPicking; // cl_hotbar.qc
void(float type, string name) Hotbar_TogglePick; // cl_hotbar.qc
float() Hotbar_TextBaseline; // cl_hotbar.qc
float() Hotbar_CancelPick; // cl_hotbar.qc
void(float type, string name, float slot) Hotbar_Bind; // cl_hotbar.qc
float() Hotbar_SlotUnderCursor; // cl_hotbar.qc
vector(float i) Hotbar_SlotPos; // cl_hotbar.qc
vector() Hotbar_SlotSize; // cl_hotbar.qc

//
// Quest log - client side
//

#define MAX_QUESTS 160 // paired with server MAX_QUESTS (sv_quest.qc); 96 silently truncated the log
#define MAX_QUEST_OBJECTIVES 8

#define QUEST_LOCKED    0
#define QUEST_AVAILABLE 1
#define QUEST_ACTIVE    2
#define QUEST_COMPLETE  3
#define QUEST_TURNEDIN  4

float quest_count;
float quest_expected; // quests announced by the last CSQC_QUESTINFO header (cl_main.qc)
float quest_selected;

string quest_id[MAX_QUESTS];
string quest_name[MAX_QUESTS];
string quest_description[MAX_QUESTS];

float quest_status[MAX_QUESTS];

float quest_progress[MAX_QUESTS];
float quest_needed[MAX_QUESTS];

float quest_reward_exp[MAX_QUESTS];
float quest_reward_gold[MAX_QUESTS];

string quest_reward_item[MAX_QUESTS];
float quest_reward_item_count[MAX_QUESTS];

struct questinfo
{
	string id;
	string name;
	string description;

	float objective_count;

	string objective_text[MAX_QUEST_OBJECTIVES];
	float objective_progress[MAX_QUEST_OBJECTIVES];
	float objective_needed[MAX_QUEST_OBJECTIVES];

	float status;

	float reward_exp;
	float reward_gold;

	string reward_item;
	float reward_item_count;

	float repeatable; // blue name in the quest log, like the blue NPC "!" / "?"
};

float g_width, g_height; /* Globals for screen width and height */

float() UI_Scale =
{
	float base_w = 800;
	float base_h = 600;

	float sx = g_width / base_w;
	float sy = g_height / base_h;

	if (sx < sy)
		return sx;
	return sy;
};

#define UI(x) ((x) * UI_Scale())

float() UI_TextScale =
{
	return UI_Scale() * 1.0; // tweak this for a slightly smaller/larger UI overall
};

struct questinfo quest_log[MAX_QUESTS];
float tracker_alpha;
float tracker_target;

// ===============
// Monster Plaques
// ===============

float MONSTER_PLAQUE_DIST = 2000;
float MONSTER_FADE_SPEED  = 6;
float LOCKON_SCALE_SPEED  = 8;

.float plaque_alpha;
.float lockon_reticle_scale;
.float plaque_los;      // cached plaque line-of-sight (staggered traces, batch C)
.float plaque_los_next; // next plaque LOS trace time
.string plaque_lvl;     // cached level text ("?" or ftos(level)), rebuilt on change
.float plaque_lvl_val;  // monster level plaque_lvl was built for
.float plaque_lvl_plyr; // player level plaque_lvl was built for
.float marker_los;      // cached quest-marker line-of-sight (staggered traces)
.float marker_los_next; // next marker LOS trace time

// The lock-on marker (2026-12-28, dev/tools/hud/lockon.py): a gold ring that closes in on the target and turns slowly round a small core.
// scale 2.5 -> 1 while it closes; near targets get a bigger one
void(vector at, float scale, float dist, float alpha) Draw_LockOn =
{
	float half = bound(15, 30 - dist * 0.013, 28) * scale;
	at_x = rint(at_x);
	at_y = bound(half, at_y, g_height * 0.84); // not under the hotbar
	at_z = 0;
	alpha *= bound(0, 2.9 - scale, 1);
	drawrotpic(at, [-half, -half], [half, half], "gfx/lockon_ring.png", '1 1 1', alpha * 0.95, cltime * 24 + (scale - 1) * 120);
	half = bound(15, 30 - dist * 0.013, 28);
	drawpic(at - [half, half], "gfx/lockon_core.png", [half * 2, half * 2], '1 1 1', alpha);
};

// Can the player see targ? From the eyes to its chest and head, then past the shoulder (the camera). It used to be one line from the FEET
// (view_ofs is 0 on this side) to the head: on uneven ground and in caves that ran into the floor, and the monster in front of you had no
// name plate and couldn't be locked on to (2026-12-28)
float(vector a, vector b, entity targ) Monster_LineFree =
{
	traceline(a, b, TRUE, world);
	if (trace_startsolid || trace_allsolid)
		return FALSE;
	return (trace_fraction >= 0.99 || trace_ent == targ);
};
float(entity targ) Monster_Visible =
{
	float vh = getstatf(STAT_VIEWHEIGHT);
	float tall = max(targ.maxs_z, 24);
	vector eye, chest;

	if (vh < 8 || vh > 72)
		vh = 48;
	eye = vPlayerOrigin + [0, 0, vh];
	chest = targ.origin + [0, 0, tall * 0.55];
	if (vlen(targ.origin - vPlayerOrigin) < 90)
		return TRUE; // at arm's length
	if (Monster_LineFree(eye, chest, targ))
		return TRUE;
	if (Monster_LineFree(eye, targ.origin + [0, 0, tall * 0.92], targ))
		return TRUE;
	return Monster_LineFree(getproperty(VF_ORIGIN), chest, targ);
};

// ============================================================
// QUEST MARKERS over NPCs: gold "!" / "?" available / ready to turn in, grey "?" / "!" in progress / unlocks soon
// ============================================================

#define NPC_MAX_MARKERS 64 // must match the server
float npc_marker_count;
float npc_marker_ent[NPC_MAX_MARKERS];
float npc_marker_type[NPC_MAX_MARKERS];

float(float entnum) NPC_MarkerType =
{
	float i;
	for (i = 0; i < npc_marker_count; i++)
	{
		if (npc_marker_ent[i] == entnum)
			return npc_marker_type[i];
	}
	return 0;
};

// 1 gold "!", 2 gold "?", 3 grey "?" (in progress), 4 grey "!" (unlocks soon),
// 5 light blue "!" (repeatable only), 6 light blue "?" (repeatable only).
// Shared by the over-head markers and the tremor_minimap markers so they always agree.
string(float m) NPC_MarkerSymbol =
{
	return (m == 2 || m == 3 || m == 6) ? "?" : "!";
};

vector(float m) NPC_MarkerColour =
{
	return (m == 5 || m == 6) ? '0.45 0.75 1' : ((m >= 3) ? '0.6 0.6 0.6' : '1 0.82 0.1');
};

void() CSQC_DrawNPCMarkers =
{
	entity npc;
	float m;
	float dist;
	float s;
	vector head;
	vector scr;
	vector sz;
	string mark;

	if (!npc_marker_count)
		return;

	for (npc = world; (npc = find(npc, classname, "npc")); )
	{
		// Cheap rejects first (batch C): distance, then frustum via project(),
		// then the marker-table scan, and the LOS trace last of all -- it used
		// to run for every marked NPC in range every frame, on screen or not.
		// LOS is cached per NPC and re-traced staggered (~5-8Hz), so a marker
		// can linger/vanish up to ~0.2s late at a wall edge.
		dist = vlen(npc.origin - vPlayerOrigin);
		if (dist > 1500)
			continue;

		head = npc.origin + [0, 0, 82 + sin(time * 3) * 2]; // above the head, gentle bob

		scr = project(head);
		if (scr_z <= 0)
			continue;
		if (scr_x < -64 || scr_x > g_width + 64 || scr_y < -64 || scr_y > g_height + 64)
			continue;

		m = NPC_MarkerType(npc.entnum);
		if (!m)
			continue;

		// hidden behind walls and terrain (cached, staggered by entnum)
		if (time >= npc.marker_los_next)
		{
			traceline(vPlayerOrigin + [0, 0, getstatf(STAT_VIEWHEIGHT)], head, TRUE, world);
			npc.marker_los = (trace_fraction >= 1);
			npc.marker_los_next = time + 0.12 + (npc.entnum % 5) * 0.03;
		}
		if (!npc.marker_los)
			continue;

		s = bound(14, 32 * (300 / max(dist, 1)), 32) * UI_Scale(); // bigger up close
		sz = [s, s];
		mark = NPC_MarkerSymbol(m);
		vector colour = NPC_MarkerColour(m);

		scr_x -= stringwidth(mark, FALSE, sz) * 0.5;
		scr_y -= s;

		// dark outline, then gold or grey like WoW
		drawstring(scr + [-2, 0], mark, sz, '0 0 0', 0.8, 0);
		drawstring(scr + [2, 0], mark, sz, '0 0 0', 0.8, 0);
		drawstring(scr + [0, -2], mark, sz, '0 0 0', 0.8, 0);
		drawstring(scr + [0, 2], mark, sz, '0 0 0', 0.8, 0);
		drawstring(scr, mark, sz, colour, 1, 0);
	}
};

void() CSQC_DrawMonsterPlaques =
{
    entity mon;
    float plyr_level = getstatf(STAT_LEVEL);

    for (mon = world; (mon = find(mon, classname, "monster")); )
    {
        if (!mon || mon.health <= 0)
            continue;

        float dist = vlen(mon.origin - vPlayerOrigin);
        if (dist > MONSTER_PLAQUE_DIST)
            continue;

        // ---- Frustum first (batch C): project before any trace, so
        // off-screen/behind-camera monsters cost no LOS trace at all.
        // On-screen LOS is cached per monster
        // and re-traced staggered (~5-10Hz; the lock-on target every frame),
        // instead of one trace per monster per frame.
        // ---- TRUE HEAD POSITION (prevents sinking into body)
        vector head_pos;
        head_pos = mon.origin;
        head_pos_z += mon.maxs_z + 48;
		if (mon.giant)
			head_pos = LockOn_GiantPoint(mon); // no plaque, it has a bar of its own (Giant_Bar): only the reticle

        vector plaque_coord = project(head_pos);
        float onscreen = TRUE;
        if (plaque_coord_z <= 0)
            onscreen = FALSE;
        else if (plaque_coord_x < -64 || plaque_coord_x > g_width + 64 ||
                 plaque_coord_y < -64 || plaque_coord_y > g_height + 64)
            onscreen = FALSE;

        // Off-screen: keep the last LOS result so alpha doesn't decay just
        // for looking away (turning back shows the plaque at once, re-traced
        // within the stagger interval); only the trace and draw are skipped.
        float visible = mon.plaque_los;
        if (onscreen)
        {
            float trace_now = (time >= mon.plaque_los_next);
            if (lock_on_active)
            {
                if (lock_on_target == mon)
                    trace_now = TRUE;
            }
            if (trace_now)
            {
                mon.plaque_los = Monster_Visible(mon);
                mon.plaque_los_next = time + 0.1 + (mon.entnum % 5) * 0.025;
            }
            visible = mon.plaque_los;
        }

        if (!mon.plaque_alpha)
            mon.plaque_alpha = 0;

        float target_alpha = visible ? 1 : 0;

        mon.plaque_alpha += (target_alpha - mon.plaque_alpha) *
                            min(1, MONSTER_FADE_SPEED * frametime);

        if (mon.plaque_alpha < 0.02)
            continue;
        if (!onscreen)
            continue; // fading out off-screen: nothing to draw at stale coords

        float alpha = mon.plaque_alpha;

        // Centering
        plaque_coord_x -= 25;
        plaque_coord_y -= 14;

		if (!mon.giant)
		{
        // -------------------
        // NAME
        // -------------------
        drawstring(plaque_coord + [1,-7,0], mon.displayname,
                   [10,10], '0 0 0', alpha, 0);
        drawstring(plaque_coord + [0,-8,0], mon.displayname,
                   [10,10], '1 1 1', alpha, 0);

        // -------------------
        // HEALTH BAR (shorter)
        // -------------------
        vector hbar_bg_size = '42 4 0';
        vector hbar_size    = '42 4 0';

        float hp_frac = (mon.max_health > 0) ? bound(0, mon.health / mon.max_health, 1) : 1;
        hbar_size_x *= hp_frac;

        vector hbar_pos = plaque_coord + [4, 8, 0];

        drawfill(hbar_pos + [1,1], hbar_bg_size, '0 0 0', alpha, 0);
        drawfill(hbar_pos, hbar_size,    '0.6 0 0', alpha, 0);

        // -------------------
        // LEVEL (fixed position)
        // -------------------
        // Level text cached: ftos() per plaque per frame was pure string churn
        if (mon.plaque_lvl_val != mon.level || mon.plaque_lvl_plyr != plyr_level || mon.plaque_lvl == "")
        {
            mon.plaque_lvl_val = mon.level;
            mon.plaque_lvl_plyr = plyr_level;
            mon.plaque_lvl = (mon.level >= plyr_level + 6) ? "?" : ftos(mon.level);
        }
        string lvl_display = mon.plaque_lvl;
        vector level_pos = plaque_coord + [48, 6, 0];

        drawstring(level_pos + [1,1,0], lvl_display,
                   [10,10], '0 0 0', alpha, 0);
        drawstring(level_pos, lvl_display,
                   [10,10], '1 .8 0', alpha, 0);
		}

        // -------------------
        // LOCK-ON RETICLE WITH SCALE
        // -------------------
        if (lock_on_active && lock_on_target == mon)
        {
            if (!mon.lockon_reticle_scale || mon.lockon_reticle_scale > 2.5)
                mon.lockon_reticle_scale = 2.5;

            float target_scale = 1.0;

            mon.lockon_reticle_scale +=
                (target_scale - mon.lockon_reticle_scale) *
                min(1, LOCKON_SCALE_SPEED * frametime);

            vector target_coord = project(mon.giant ? LockOn_GiantPoint(mon) : mon.origin + [0,0, mon.maxs_z * 0.6]);
            if (target_coord_z > 0)
            {
                Draw_LockOn(target_coord, mon.lockon_reticle_scale, dist, alpha);
            }
        }
        else
        {
            // Reset scale if not locked onto
            mon.lockon_reticle_scale = 2.5;
        }
    }

    // Player targets (PvP and sparring) use the same reticle as monsters.
    // The monster plaque loop above only visits classname \"monster\", so player
    // targets need their own draw path here.
    if (lock_on_active && lock_on_target && !wasfreed(lock_on_target) &&
        (lock_on_target.flags & FL_CLIENT) && lock_on_target.health > 0)
    {
        if (!lock_on_target.lockon_reticle_scale || lock_on_target.lockon_reticle_scale > 2.5)
            lock_on_target.lockon_reticle_scale = 2.5;

        lock_on_target.lockon_reticle_scale +=
            (1.0 - lock_on_target.lockon_reticle_scale) *
            min(1, LOCKON_SCALE_SPEED * frametime);

        vector player_target_coord = project(lock_on_target.origin + [0,0, lock_on_target.maxs_z * 0.6 + Rider_Lift(lock_on_target)]);
        if (player_target_coord_z > 0)
        {
            Draw_LockOn(player_target_coord, lock_on_target.lockon_reticle_scale, vlen(lock_on_target.origin - vPlayerOrigin), 1);
        }
    }
};


// ============================
// Floating Text + Name Tags
// ============================

#define FLOATTEXT_MAX_WIDTH 400
#define FLOATTEXT_VERTICAL_OFFSET 24

// Scale
vector FLOATTEXT_SCALE = [11,11];
float FLOATTEXT_SCALE_X = 11;
float FLOATTEXT_SCALE_Y = 11;

// Padding
vector FLOATTEXT_PADDING = [6,2,0];
float FLOATTEXT_PADDING_X = 6;
float FLOATTEXT_PADDING_Y = 2;

#define FLOATTEXT_LINEHEIGHT (FLOATTEXT_SCALE_Y + 2)

// ---------------------------
// Draw a floating text bubble
// ---------------------------
void(entity e) Draw_FloatingText =
{
    if (!e || e.floattext_time <= time || e.floattext_msg == "")
        return;

    // ----------------------
    // 0. Truncate message
    // ----------------------
    if (strlen(e.floattext_msg) > 255)
    {
        e.floattext_msg = substring(e.floattext_msg, 0, 252);
        e.floattext_msg = strcat(e.floattext_msg, " ...");
    }

    // ----------------------
    // 1. Smoothed draw position
    // ----------------------
    vector drawPos;
    if (e.entnum == player_localentnum)
        drawPos = vPlayerOrigin + [0, 0, -16]; // Move down a bit
    else
        drawPos = e.origin; // other players already interpolated

    vector top = drawPos + [0,0,e.maxs_z + Rider_Lift(e)] + [0,0,FLOATTEXT_VERTICAL_OFFSET];
    vector screen = project(top);
    if (screen_z <= 0)
        return;

    // ----------------------
    // 2. Fade factor
    // ----------------------
    float fade = bound(0, (e.floattext_time - time)/3, 1);

    // ----------------------
    // 3. Word wrap
    // ----------------------
    string clean = StripColors(e.floattext_msg);
    float msg_len = strlen(clean);

    string lines[64];
    float line_count = 0;
    float bubble_width = 0;

    float start_index = 0;
    while (start_index < msg_len && line_count < 64)
    {
        float end_index = start_index;
        string line = "";
        float line_width = 0;

        while (end_index < msg_len)
        {
            // Find next word
            float word_end = end_index;
            while (word_end < msg_len && substring(clean, word_end, 1) != " ")
                word_end++;

            string word = substring(clean, end_index, word_end - end_index); // cut the same string we measured
            string next_line = (line == "" ? word : strcat(line, " ", word));
            float w = stringwidth(next_line, TRUE, FLOATTEXT_SCALE);

            if (w > FLOATTEXT_MAX_WIDTH)
            {
                if (line != "") break;

                // Word too long: split by char
                float split_index = 0;
                while (split_index < strlen(word))
                {
                    float char_w = stringwidth(substring(word,0,split_index+1),TRUE,FLOATTEXT_SCALE);
                    if (char_w > FLOATTEXT_MAX_WIDTH) break;
                    split_index++;
                }

                line = substring(word,0,split_index);
                start_index += split_index;
                break;
            }

            line = next_line;
            line_width = w;
            end_index = word_end + 1;
        }

        if (line_count < 64)
        {
            lines[line_count++] = line;
            bubble_width = max(bubble_width, stringwidth(line,TRUE,FLOATTEXT_SCALE));
        }

        if (start_index < end_index) start_index = end_index;
    }

    float bubble_height = line_count * FLOATTEXT_LINEHEIGHT;

    // ----------------------
    // 4. Draw bubble background
    // ----------------------
    vector bg_pos = screen - [bubble_width / 2 + FLOATTEXT_PADDING_X, 0, 0];
    vector bg_size = [bubble_width + FLOATTEXT_PADDING_X*2, bubble_height + FLOATTEXT_PADDING_Y * 2,0];

    drawfill(bg_pos,bg_size,'0 0 0',fade*0.45);

    // Gold border
    float t = 1;
    drawfill(bg_pos + [0,bg_size_y,0],[bg_size_x,t,0],'1 0.84 0',fade); // top
    drawfill(bg_pos - [0,t,0],[bg_size_x,t,0],'1 0.84 0',fade);          // bottom
    drawfill(bg_pos - [t,0,0],[t,bg_size_y,0],'1 0.84 0',fade);          // left
    drawfill(bg_pos + [bg_size_x,0,0],[t,bg_size_y,0],'1 0.84 0',fade);  // right

    // ----------------------
    // 5. Draw each line
    // ----------------------
    vector line_pos = bg_pos + [FLOATTEXT_PADDING_X,FLOATTEXT_PADDING_Y,0];

    for (float i = 0; i < line_count; i++)
    {
        string msg = lines[i];
        w = stringwidth(msg, TRUE, FLOATTEXT_SCALE);
        vector draw_pos = line_pos + [bubble_width/2 - w/2,0,0];

        drawstring(draw_pos + [1,1,0], msg, FLOATTEXT_SCALE,'0 0 0',fade,0); // shadow
        drawstring(draw_pos, msg, FLOATTEXT_SCALE,'1 1 1',fade,0);

        line_pos_y += FLOATTEXT_LINEHEIGHT;
    }
};

// Proximity voice chat (cl_voice.qc, compiled after this file): is this entity
// transmitting right now? Used for the mic icon beside the name tag below.
float(float entnum) Voice_EntSpeaking;

// ----------------------
// Draw all name tags + chat bubbles
// ----------------------
// Floating damage numbers (tremor_damagenumbers 1 = on, default)
var float autocvar_tremor_damagenumbers = 1;
// Show Framerate (tremor_show_framerate 1 = FPS row under the clock/coords rows,
// Fps_Draw in cl_compass.qc; 0 = off, the default). Declared here, early in
// cl_progs.src, so the System/PvP buttons below and the quest tracker
// (cl_hud_quest.qc) can step down when the row is showing. The default must
// match m_menu.qc's (Settings > Graphics) and default.cfg's.
var float autocvar_tremor_show_framerate = 0;
#define DMGNUM_MAX 32
vector dmgnum_org[DMGNUM_MAX];
float dmgnum_amt[DMGNUM_MAX];
float dmgnum_kind[DMGNUM_MAX];
float dmgnum_born[DMGNUM_MAX];
float dmgnum_head;
void(vector org, float amt, float kind) DamageNum_Add =
{
	dmgnum_org[dmgnum_head] = org + [crandom() * 14, crandom() * 14, 0];
	dmgnum_amt[dmgnum_head] = amt;
	dmgnum_kind[dmgnum_head] = kind;
	dmgnum_born[dmgnum_head] = time;
	dmgnum_head = (dmgnum_head + 1) % DMGNUM_MAX;
};
void() Draw_DamageNumbers =
{
	if (autocvar_tremor_damagenumbers <= 0)
		return;
	float i;
	for (i = 0; i < DMGNUM_MAX; i++)
	{
		float age = time - dmgnum_born[i];
		if (!dmgnum_born[i] || age > 1.1)
			continue;
		vector pos = dmgnum_org[i] + [0, 0, age * 42];
		vector screen = project(pos);
		if (screen_z <= 0)
			continue;
		float fade = bound(0, 1.1 - age, 1);
		string txt = ftos(dmgnum_amt[i]);
		vector scale = [15, 15];
		if (dmgnum_amt[i] >= 50)
			scale = [19, 19];
		vector col = '1 0.9 0.4'; // dealt: gold
		if (dmgnum_kind[i] == 1)
			col = '1 0.25 0.2'; // taken: red
		vector spos = screen - [stringwidth(txt, FALSE, scale) * 0.5, 0, 0];
		drawstring(spos + [1, 1, 0], txt, scale, '0 0 0', fade * 0.8, 0);
		drawstring(spos, txt, scale, col, fade, 0);
	}
};

void() Draw_NameTag_ChatBubble =
{
    entity b;
    for (b = world; (b = find(b, classname,"player")); )
    {
        if (vlen(b.origin - vPlayerOrigin) > 1250) continue;
        if (b.modelindex == 0 || b.netname == "") continue;
        // LOS: no name tags through walls (PvP position leak), like markers.
        // Stagger traces by entnum so only a slice runs each frame; cache on ent.
        if (b.entnum != player_localentnum)
        {
            if ((floor(time * 20) + b.entnum) % 4 == 0)
            {
                traceline(vPlayerOrigin + [0,0,48], b.origin + [0,0,48], TRUE, world);
                b.nametag_los = (trace_fraction >= 1);
            }
            if (!b.nametag_los)
                continue;
        }

        // Smoothed draw position
        vector drawPos;
        if (b.entnum == player_localentnum)
            drawPos = vPlayerOrigin;
        else
            drawPos = b.origin;

        // ----------------------
        // Name tag
        // ----------------------
        vector top = drawPos + [0,0,b.maxs_z + Rider_Lift(b)] + [0,0,10];
        vector scale = [10,10];
        float w = stringwidth(b.netname,TRUE,scale);
        vector pos = project(top) - [w*0.5,0,0];

		// Don't draw local players name tag
		if (b.entnum != player_localentnum && pos_z > 0)
		{
			drawstring(pos + [1,1,0], b.netname, scale,'0 0 0',1,0); // shadow
			if (b.is_admin)
				drawstring(pos,b.netname,scale,'1 0.84 0',1,0); // admin / GM: gold, over the PvP colour
			else if (b.wg_team)
				drawstring(pos,b.netname,scale, (b.wg_team == WG_CRIMSON) ? '1 0.36 0.28' : '0.38 0.68 1',1,0); // War Games: the team's colour
			else if (b.pvp != 1)
				drawstring(pos,b.netname,scale,'.5 .5 1',1,0);
			else
				drawstring(pos,b.netname,scale,'1 .25 .25',1,0);

			// Mic icon beside the name while they are transmitting (cl_voice.qc):
			// left of the name on the name line, clear of the guild/spouse lines below.
			if (Voice_EntSpeaking(b.entnum))
			{
				vector micpos = pos - [15, 1, 0];
				drawpic(micpos + [1,1,0], "progs/mic.png", [12,12], '0 0 0', 0.6, 0); // shadow
				drawpic(micpos, "progs/mic.png", [12,12], '0.55 1 0.55', 1, 0);
			}

			// Guild name under the name, like WoW (cl_social.qc)
			float tag_y = -11; // next tag line below the name, in pixels
			if (b.guildname != "")
			{
				string gtag = strcat("<", b.guildname, ">");
				vector gscale = [9,9];
				vector gpos = project(top) - [stringwidth(gtag, FALSE, gscale) * 0.5, -11, 0];

				drawstring(gpos + [1,1,0], gtag, gscale, '0 0 0', 1, 0); // shadow
				drawstring(gpos, gtag, gscale, '.55 .9 .55', 1, 0);
				tag_y = -22;
			}

			// Spouse name under the guild tag (or under the name when not in a guild)
			if (b.spouse != "")
			{
				string mtag = strcat("Married to ", b.spouse);
				vector mscale = [9,9];
				vector mpos = project(top) - [stringwidth(mtag, FALSE, mscale) * 0.5, tag_y, 0];

				drawstring(mpos + [1,1,0], mtag, mscale, '0 0 0', 1, 0); // shadow
				drawstring(mpos, mtag, mscale, '.95 .65 .75', 1, 0);
			}

			// Away from keyboard (/afk): above the name, so the lines below don't move
			if (b.afk)
			{
				vector ascale = [9,9];
				vector apos = project(top) - [stringwidth("<AFK>", FALSE, ascale) * 0.5, 11, 0];

				drawstring(apos + [1,1,0], "<AFK>", ascale, '0 0 0', 1, 0); // shadow
				drawstring(apos, "<AFK>", ascale, '1 .8 .3', 1, 0);
			}
		}

        // ----------------------
        // Floating chat
        // ----------------------
        Draw_FloatingText(b);
    }
};

vector tt_anchor; // instead of beside the pointer, for one frame: x, y, 1 = its left edge / 2 = its right edge there
void() Draw_ToolTip =
{
	vector anchor = tt_anchor;
	tt_anchor = '0 0 0';
	if (!tt_contents)
		return;

	tt_pos = [_cursor_position_x, _cursor_position_y, 0];
	tt_pos += [14, 14];

	float i;
	float numlines;
	float largest_x = 0;
	vector linepos = [0, 0];

	numlines = tokenizebyseparator(tt_contents, "\n");

	for (i = 0; i < numlines; i = i + 1)
	{
		string tt_line = argv(i);

		float tt_fix_x;
		tt_fix_x = stringwidth(tt_line, 1);

		if (tt_fix_x > largest_x)
			largest_x = tt_fix_x;

		linepos_y += 10;
	}

	tt_size[0] = largest_x * 1.7;
	tt_size[1] = linepos_y + 20; // the last line used to hang out of the box

	if (_cursor_position_x > g_width / 1.5)
	{
		tt_pos_x = _cursor_position_x - (g_width / 12) - tt_size[0];
	}

	if (anchor_z)
	{
		tt_pos_x = max(0, (anchor_z == 2) ? anchor_x - tt_size[0] : min(anchor_x, g_width - tt_size[0]));
		tt_pos_y = anchor_y;
	}

	// keep long tooltips (equip comparison, 2026-12-07) on screen: move up when it would run off the bottom
	if (tt_pos_y + tt_size[1] > g_height)
		tt_pos_y = max(0, g_height - tt_size[1]);
	// and to the sides (both rings compared make it tall and wide)
	tt_pos_x = max(0, min(tt_pos_x, g_width - tt_size[0]));

	drawfill(tt_pos, [tt_size[0], tt_size[1]], MENU_BG_DARK, 0.9, 0);
	drawtextfield(tt_pos+[2.5,2.5], [tt_size[0],tt_size[1]], 3, tt_contents);
};

float lowhealth_display_until;
float lowmana_display_until;
float lowhealth_display_start;
float lowmana_display_start;
void() Draw_PlayerAlerts =
{
	vector screen;
	screen_x = g_width;
	screen_y = g_height;

	float cx = screen_x * 0.5;
	float cy = screen_y * 0.25;

	float duration = 3;

	// Each warning is an icon (24 tall, 28 above the text) over 16 tall
	// text. The old fixed offsets (health text cy-20, mana text cy) put
	// the mana icon right on top of the health text when both showed.
	// Single warnings keep their original position; when both are active
	// they stack with a 52 pitch (health above mana) so the blocks,
	// including shake, never overlap at any resolution.
	float health_y = cy - 20;
	float mana_y = cy;
	if (time < lowhealth_display_until && time < lowmana_display_until)
	{
		health_y = cy - 46;
		mana_y = cy + 6;
	}
	// Keep the top icon on screen at very low resolutions.
	if (health_y - 28 < 2)
	{
		float shift = 2 - (health_y - 28);
		health_y += shift;
		mana_y += shift;
	}

	// =========================================================
	// LOW HEALTH
	// =========================================================
	if (time < lowhealth_display_until)
	{
		float t = (time - lowhealth_display_start) / duration;
		t = bound(0, t, 1);

		float fade = pow(1 - t, 2);
		float shake = pow(1 - t, 2) * 1.5;

		string msg = "LOW HEALTH";
		vector size = '16 16 0';

		float text_width = stringwidth(msg, 0, size);

		vector pos;
		pos_x = floor(cx - text_width * 0.5);
		pos_y = floor(health_y);

		pos_x += sin(time * 25) * shake;
		pos_y += cos(time * 20) * shake;

		// -------------------------
		// ICON (above text)
		// -------------------------
		vector icon_pos;
		icon_pos_x = pos_x + (text_width * 0.5) - 12; // center 24 wide icon
		icon_pos_y = pos_y - 28;

		drawpic(icon_pos, "progs/lowhealth.png", '24 24 0', '1 1 1', fade, 0);

		// shadow
		vector shadow_pos;
		shadow_pos_x = pos_x + 1;
		shadow_pos_y = pos_y + 1;
		drawstring(shadow_pos, msg, size, '0 0 0', fade, 0);

		// main
		drawstring(pos, msg, size, '1 0 0', fade, 0);
	}

	// =========================================================
	// LOW MANA
	// =========================================================
	if (time < lowmana_display_until)
	{
		t = (time - lowmana_display_start) / duration;
		t = bound(0, t, 1);

		fade = pow(1 - t, 2);
		shake = pow(1 - t, 2) * 1.2;

		msg = "LOW MANA";
		size = '16 16 0';

		text_width = stringwidth(msg, 0, size);

		pos_x = floor(cx - text_width * 0.5);
		pos_y = floor(mana_y);

		pos_x += sin(time * 22) * shake;
		pos_y += cos(time * 18) * shake;

		// -------------------------
		// ICON (above text)
		// -------------------------
		icon_pos_x = pos_x + (text_width * 0.5) - 12; // 24 wide icon
		icon_pos_y = pos_y - 28;

		drawpic(icon_pos, "progs/lowmana.png", '24 24 0', '1 1 1', fade, 0);

		// shadow
		shadow_pos_x = pos_x + 1;
		shadow_pos_y = pos_y + 1;
		drawstring(shadow_pos, msg, size, '0 0 0', fade, 0);

		// main
		drawstring(pos, msg, size, '0 0.4 1', fade, 0);
	}
};

// =========================================================
// DEATH SCREEN (2026-12-16): RE2-original style. The world darkens under a
// blood-splatter vignette, YOU ARE DEAD (gfx/death_title.png, procedural
// blood serif with drips) fades in left-to-right in staggered strips, then
// the gold loss and respawn prompt fade in below. Camera stays visible.
// Gold amount arrives as STAT_DEATH_GOLD (sv_player.qc PlayerDeath); the
// old server centerprint is gone. Respawn input is unchanged (attack press,
// cl_player.qc Player_DoAttack).
// =========================================================
float death_screen_start; // time health first read <= 0 this death, 0 = alive
float death_screen_precached;

void() Draw_DeathScreen =
{
	float health = getstatf(STAT_HEALTH);
	float menu = getstatf(STAT_MENU);
	float t, dark, blood_a, i, strip_a, title_w, title_h, title_x, title_y;
	float gold_a, prompt_a, pulse, tw;
	float watch;
	string msg;
	vector size;

	if (!getstatf(STAT_LOGGEDIN))
	{
		death_screen_start = 0;
		return;
	}
	if (menu == MENU_LOGIN)
	{
		death_screen_start = 0;
		return;
	}
	if (menu == MENU_CHARSELECT)
	{
		death_screen_start = 0;
		return;
	}
	if (health > 0)
	{
		death_screen_start = 0;
		return;
	}
	if (!death_screen_start)
		death_screen_start = time;
	if (!death_screen_precached)
	{
		precache_pic("gfx/death_blood.png");
		precache_pic("gfx/death_title.png");
		death_screen_precached = TRUE;
	}
	t = time - death_screen_start;
	if (t < 0)
		t = 0;

	// World darkens to near-black red over 1.4s, camera still visible under it
	dark = bound(0, t / 1.4, 1);
	dark = dark * dark * (3 - 2 * dark); // smoothstep
	watch = 1 - max(Dracula_Watching(), WG_KillCamWatching()); // look on: the last fight (cl_dracula.qc), your killer in the War Games (cl_wargames.qc)
	drawfill([0, 0], [g_width, g_height], '0.05 0.005 0.01', dark * 0.78 * watch, 0);

	// Blood splatter / vignette / top drips
	blood_a = bound(0, (t - 0.25) / 1.3, 1) * (0.25 + 0.75 * watch);
	if (blood_a > 0)
		drawpic([0, 0], "gfx/death_blood.png", [g_width, g_height], '1 1 1', blood_a, 0);

	// YOU ARE DEAD: 24 vertical strips, each fades in 70ms after the last,
	// so the letters materialise left to right; gentle pulse once settled
	title_w = g_width * 0.78;
	if (title_w > 1500)
		title_w = 1500;
	title_h = title_w * 0.25;
	title_x = (g_width - title_w) * 0.5;
	title_y = g_height * 0.30;
	pulse = 1;
	if (t > 3)
		pulse = 0.92 + 0.08 * sin(time * 1.6);
	for (i = 0; i < 24; i++)
	{
		strip_a = bound(0, (t - 0.6 - i * 0.07) / 0.8, 1) * watch;
		if (strip_a > 0)
			drawsubpic([title_x + title_w * i / 24, title_y],
				[title_w / 24 + 1, title_h], "gfx/death_title.png",
				[i / 24, 0], [1 / 24, 1], '1 1 1', strip_a * pulse, 0);
	}

	// Gold loss, fading in after the title (never in the War Games: nothing is lost there,
	// and WG_DrawKilled carries the respawn line instead of the prompt below)
	gold_a = WG_InBattle() ? 0 : bound(0, (t - 2.4) / 0.9, 1);
	if (gold_a > 0)
	{
		msg = strcat("You've lost ^3", ftos(getstatf(STAT_DEATH_GOLD)), "^7 gold!");
		size = [18, 18];
		tw = stringwidth(msg, 1, size);
		drawstring([(g_width - tw) * 0.5 + 1, g_height * 0.66 + 1], msg, size, '0 0 0', gold_a, 0);
		drawstring([(g_width - tw) * 0.5, g_height * 0.66], msg, size, '0.88 0.80 0.70', gold_a, 0);
	}

	// Respawn prompt last, slow pulse
	prompt_a = WG_InBattle() ? 0 : bound(0, (t - 3.1) / 0.9, 1);
	if (prompt_a > 0)
	{
		msg = Pad_Icons() ? "Press A to respawn" : "Press Attack to respawn";
		size = [15, 15];
		tw = stringwidth(msg, 1, size);
		pulse = 0.65 + 0.35 * sin(time * 2.2);
		drawstring([(g_width - tw) * 0.5 + 1, g_height * 0.73 + 1], msg, size, '0 0 0', prompt_a, 0);
		drawstring([(g_width - tw) * 0.5, g_height * 0.73], msg, size, '0.75 0.68 0.65', prompt_a * pulse, 0);
	}
};

void() Draw_CastingStat =
{
	float casting = getstatf(STAT_CASTING);
	string disp_magicspell = getstats(STAT_SPELLEQUIPPED);
	float remaining = (casting - time);
	string cast_string = strcat("^6", disp_magicspell, (sprintf("^7: %.2f", remaining)));

	// position
	float str_width = stringwidth(cast_string, 1, [12, 12]);
	vector text_pos = [(g_width / 2) - (str_width / 2), Hotbar_TextBaseline() - 15]; // above the hotbar (cl_hotbar.qc)

	// text effects
	float wobble = sin(time * 3) * 0.5;
	vector pulse = [sin(time * 2) * 0.1, sin(time * 2) * 0.1];
	vector color_main = [0.8, 0.5 + 0.25 * sin(time), 0.8];
	vector color_shadow = [0, 0, 0];

	// dark box behind the text so the light-purple cast name stays legible
	// over bright terrain. drawfill (not sui_fill): the text is drawn with
	// drawstring in absolute screen coordinates, and the box must use the
	// same coordinates — sui_fill runs through the SUI frame transform, so
	// the box could land offset from the text. The wobble/pulse only move
	// the text ~0.5px, well inside the padding.
	float box_pad_x = 6;
	float box_pad_y = 3;
	drawfill([text_pos_x - box_pad_x, text_pos_y - box_pad_y],
		[str_width + box_pad_x * 2, 12 + box_pad_y * 2], '0 0 0', 0.65, 0);

	drawstring(text_pos + [1, 1 + wobble], cast_string, '12 12'+pulse, color_shadow, 1, 1); // shadow
	drawstring(text_pos + [0, wobble], cast_string, '12 12'+pulse, color_main, 1, 1);

	// sparkles
	int i = 0;
	while (i < strlen(cast_string))
	{
		if (random() < 0.05) // 5% chance per letter per frame
		{
			float offset_x = stringwidth(substring(cast_string, 0, i), 1, [12, 12]) + crandom() * 2;
			float offset_y = wobble - random()*4; // float above text
			drawstring(text_pos + [offset_x, offset_y], "*", [8, 8], [1,1,1], 1, 1);
		}
		i += 1;
	}
};

// ============================================================
// MINI-MAP
// ============================================================
// The terrain is rendered from above into a texture only now and then (every MINIMAP_REFRESH seconds
// or after moving MINIMAP_REFRESH_DIST units), north up, and that texture is drawn rotated to your
// facing every frame. Drawing a saved texture is almost free; rendering the world a second time
// every frame was the framerate cost.
// "tremor_minimap full" also shows buildings (.bsp props), and draws monsters, NPCs, allies and other players as dots. It used to render their
// models again, which ran every entity's predraw (animation and movement prediction) twice a frame.
// Quest NPCs show their "!" / "?" marker on the tremor_minimap in both modes (WorldMap_DrawQuestMarkers).
// "tremor_minimap_cache 0" renders the terrain every frame instead, in case render targets misbehave.

#define MINIMAP_HEIGHT 1500       // camera height above the player
#define MINIMAP_HALFWIDTH 1500    // world units from the centre of the tremor_minimap to its edge
#define MINIMAP_RT_SIZE 256       // texture resolution
#define MINIMAP_RT_FOV 109.4712   // 2 * atan(sqrt 2): renders sqrt 2 wider so rotated corners stay filled
#define MINIMAP_REFRESH 0.25      // old defaults, kept as the kill-switch values (below)
#define MINIMAP_REFRESH_DIST 64

var float autocvar_tremor_minimap_cache = 1; // "var" so it stays a cvar, not a constant
// FPS round 2: the terrain texture re-render is a whole second renderscene (256x256, plus
// a drawmask save/restore loop over every entity in "full" mode). At 0.25s / 64 units it
// ran 4-6x a second while moving. The texture is drawn shifted by how far you've moved
// since (WorldMap_Draw) and covers sqrt(2)x the map, so 0.5s / 128 units shows the same
// map; only dynamic props baked into the texture (doors etc.) and the far edge can be up
// to half a second staler. Kill switch: tremor_minimap_refresh 0.25 +
// tremor_minimap_refresh_dist 64 restores the old rate exactly.
var float autocvar_tremor_minimap_refresh = 0.5;      // seconds between terrain renders
var float autocvar_tremor_minimap_refresh_dist = 128; // ...or after moving this far
float minimap_rendered_time;
vector minimap_rendered_origin;
float minimap_shader_ready;
float minimap_prerendered; // Minimap_PreRender looked after the texture this frame

// SetListener (#351) with its velocity argument, which cl_defs.qc's declaration leaves out
void(vector origin, vector forward, vector right, vector up, float reverbtype, vector velocity) Minimap_SetListener = #351;

.float minimap_drawmask; // drawmask saved while the tremor_minimap adds the engine's entities

void(vector centre, float local_waves) Water_DrawPlane; // cl_water.qc

void(vector vmin, vector vsize, vector org, float yaw, float fov, float with_buildings) WorldMap_RenderTerrain =
{
	clearscene();
	Water_DrawPlane(org, FALSE); // terrain water, flat on the tremor_minimap (the engine's own is hidden, see cl_water.qc)

	// Buildings (.bsp props from set_prop) are networked by the engine, not CSQC. addentities(MASK_ENGINE)
	// adds those, but also every CSQC entity with that drawmask, which would run their predraw (animation,
	// movement prediction) a second time. So hide the CSQC entities for this one call.
	if (with_buildings)
	{
		entity e;
		for (e = nextent(world); e; e = nextent(e))
		{
			e.minimap_drawmask = e.drawmask;
			e.drawmask = 0;
		}

		addentities(MASK_ENGINE);

		for (e = nextent(world); e; e = nextent(e))
			e.drawmask = e.minimap_drawmask;
	}

	setviewprop(VF_MIN, vmin);
	setviewprop(VF_SIZE, vsize);
	setviewprop(VF_PERSPECTIVE, 1);
	setviewprop(VF_AFOV, fov);
	setviewprop(VF_ORIGIN, org + [0, 0, MINIMAP_HEIGHT]);
	setviewprop(VF_ANGLES, [90, yaw, 0]); // straight down, yaw is the direction at the top
	setviewprop(VF_DRAWCROSSHAIR, 0);
	setviewprop(VF_DRAWWORLD, TRUE);
	setviewprop(VF_VIEWENTITY, 0);

	// No particles on the tremor_minimap. There's no per-view switch for them, so turn the particle cvar off
	// just for this render, if this FTE build has one.
	float hide_particles = (cvar_type("r_drawparticles") & CVAR_TYPEFLAG_EXISTS);
	string particles_was = "";
	if (hide_particles)
	{
		particles_was = cvar_string("r_drawparticles");
		cvar_set("r_drawparticles", "0");
	}

	renderscene();

	if (hide_particles)
		cvar_set("r_drawparticles", particles_was);
};

// FPS round 2: cos/sin of the view yaw, worked out once per WorldMap_Draw instead of
// per dot/marker (WorldMap_Project ran both for every monster/NPC/ally/player dot).
float worldmap_cos, worldmap_sin;

// World position -> tremor_minimap position, rotated the same way as the map
vector(vector worldpos, vector center, float scale) WorldMap_Project =
{
	vector d = worldpos - vPlayerOrigin;
	float fwd = d_x * worldmap_cos + d_y * worldmap_sin;
	float right = d_x * worldmap_sin - d_y * worldmap_cos;
	return center + [right * scale, -fwd * scale];
};

// A dot for an entity, placed and rotated the same way as the map
void(vector worldpos, vector colour, vector center, float scale, float half_px) WorldMap_Dot =
{
	vector p = WorldMap_Project(worldpos, center, scale);

	if (fabs(p_x - center_x) > half_px - 2 || fabs(p_y - center_y) > half_px - 2)
		return; // off the map

	drawfill(p - '1.5 1.5', '3 3', '0 0 0', 0.8, 0);
	drawfill(p - '1 1', '2 2', colour, 1, 0);
};

// Quest "!" / "?" over quest NPCs on the tremor_minimap, like WoW: same symbol and colour as the
// over-head marker (NPC_MarkerSymbol/Colour). Drawn in both "on" and "full" tremor_minimap modes
// (the dots are "full" only). NPCs are networked well past the tremor_minimap's edge, so the map
// square itself is the range limit: a marker at the edge is clipped by it, not hidden early.
void(vector center, float scale, float half_px) WorldMap_DrawQuestMarkers =
{
	entity e;
	float m;
	float s;
	vector p;
	vector sz;
	string mark;

	if (!npc_marker_count)
		return;

	s = half_px * 2 / 112.5 * 14; // 14px at the tremor_minimap's base size, scaled with it
	sz = [s, s];

	drawsetcliparea(center_x - half_px, center_y - half_px, half_px * 2, half_px * 2);
	for (e = world; (e = find(e, classname, "npc")); )
	{
		m = NPC_MarkerType(e.entnum);
		if (!m)
			continue;

		p = WorldMap_Project(e.origin, center, scale);
		if (fabs(p_x - center_x) > half_px + s * 0.5 || fabs(p_y - center_y) > half_px + s * 0.5)
			continue; // off the map (the clip area handles the partially-visible edge case)

		mark = NPC_MarkerSymbol(m);
		p_x -= stringwidth(mark, FALSE, sz) * 0.5;
		p_y -= s * 0.5;

		// dark outline, then the marker colour, as over the NPC's head
		drawstring(p + [-1, 0], mark, sz, '0 0 0', 0.8, 0);
		drawstring(p + [1, 0], mark, sz, '0 0 0', 0.8, 0);
		drawstring(p + [0, -1], mark, sz, '0 0 0', 0.8, 0);
		drawstring(p + [0, 1], mark, sz, '0 0 0', 0.8, 0);
		drawstring(p, mark, sz, NPC_MarkerColour(m), 1, 0);
	}
	drawresetcliparea();
};

void(vector center, float scale, float half_px) WorldMap_DrawDots =
{
	entity e;

	for (e = world; (e = find(e, classname, "monster")); )
	{
		if (e.health > 0 && !e.giant)
			WorldMap_Dot(e.origin, '1 0.25 0.2', center, scale, half_px);
		if (e.health > 0 && e.giant)
		{
			WorldMap_Dot(e.origin + [1.5 / scale, 0, 0], '0.85 0.3 1', center, scale, half_px);
			WorldMap_Dot(e.origin - [1.5 / scale, 0, 0], '0.85 0.3 1', center, scale, half_px);
			WorldMap_Dot(e.origin + [0, 1.5 / scale, 0], '0.85 0.3 1', center, scale, half_px);
			WorldMap_Dot(e.origin - [0, 1.5 / scale, 0], '0.85 0.3 1', center, scale, half_px);
		}
	}
	for (e = world; (e = find(e, classname, "npc")); )
	{
		if (!NPC_MarkerType(e.entnum)) // quest NPCs get their "!" / "?" instead of a dot
			WorldMap_Dot(e.origin, '1 0.85 0.2', center, scale, half_px);
	}
	for (e = world; (e = find(e, classname, "ally")); )
		WorldMap_Dot(e.origin, '0.4 1 0.4', center, scale, half_px);
	for (e = world; (e = find(e, classname, "player")); )
	{
		if (e.entnum != player_localentnum)
			WorldMap_Dot(e.origin, '0.4 0.7 1', center, scale, half_px);
	}
};

// Is the cached tremor_minimap texture due for a re-render?
float() Minimap_Due =
{
	float refresh = bound(0.05, autocvar_tremor_minimap_refresh, 5);
	float refresh_dist = bound(16, autocvar_tremor_minimap_refresh_dist, 1024);
	return (time - minimap_rendered_time >= refresh || time < minimap_rendered_time ||
		vlen(vPlayerOrigin - minimap_rendered_origin) >= refresh_dist);
};

// Render the terrain into the "tremor_minimap" texture, centred on the player
void() Minimap_RenderTexture =
{
	minimap_rendered_time = time;
	minimap_rendered_origin = vPlayerOrigin;

	setviewprop(VF_RT_DESTCOLOUR, "tremor_minimap", IMGFMT_R8G8B8A8, [MINIMAP_RT_SIZE, MINIMAP_RT_SIZE]);
	WorldMap_RenderTerrain([0, 0], [MINIMAP_RT_SIZE, MINIMAP_RT_SIZE], minimap_rendered_origin, 90, MINIMAP_RT_FOV, autocvar_tremor_minimap == "full");
	setviewprop(VF_RT_DESTCOLOUR, ""); // back to drawing on the screen
};

// The underwater screen flash (2026-12-07):
// Every renderscene() sets the engine's underwater colour tint (v_cshift_water) from where ITS camera is
// (FTE Surf_SetupFrame -> V_SetContentsColor), and the tint that gets shown is whatever the LAST
// renderscene of the frame left. The tremor_minimap used to re-render from the HUD, after the main view, with its
// camera 1500 units up in the air. So every 0.25 s (or 64 units moved) the "in air" tint won and the
// underwater tint vanished for a frame: a flash 4+ times a second while swimming under water.
// So the texture is rendered here instead, at the start of CSQC_UpdateView, before the main view.
// FTE's sound listener has the opposite rule (the FIRST renderscene of the frame sets it), so after the
// main renderscene Minimap_RestoreListener puts the listener back on the main camera.
// Returns TRUE if it rendered this frame (then Minimap_RestoreListener must be called).
float() Minimap_PreRender =
{
	minimap_prerendered = FALSE;

	// the same conditions as the HUD's tremor_minimap (Player_Screen, cl_player.qc), except that it also keeps
	// the texture fresh behind menus and while idle, so it's never stale when the tremor_minimap comes back
	if (!autocvar_tremor_minimap_cache)
		return FALSE;
	if (autocvar_tremor_minimap == "off" || autocvar_tremor_minimap == "")
		return FALSE;
	if (substring(world.model, -3, 3) != "hmp")
		return FALSE;
	if (getstatf(STAT_HEALTH) <= 0)
		return FALSE;

	minimap_prerendered = TRUE;
	if (!Minimap_Due())
		return FALSE;

	Minimap_RenderTexture();
	return TRUE;
};

// After the main renderscene, on a frame Minimap_PreRender rendered: the tremor_minimap's render (the first one this
// frame) took the sound listener up to its camera, so set it to the main camera, as the engine would have.
void() Minimap_RestoreListener =
{
	vector old_fw, old_rt, old_up, vel;

	old_fw = v_forward; // makevectors below mustn't change these for later code
	old_rt = v_right;
	old_up = v_up;
	vel = '0 0 0';

	makevectors(getproperty(VF_ANGLES));
	if (localplayer)
		vel = localplayer.velocity; // the engine uses the player's velocity (only for doppler, s_doppler is 0)
	Minimap_SetListener(getproperty(VF_ORIGIN), v_forward, v_right, v_up, 0, vel);

	v_forward = old_fw;
	v_right = old_rt;
	v_up = old_up;
};

void(vector pos, vector canvas_size) WorldMap_Draw =
{
	vector center = pos + canvas_size * 0.5;
	float half_px = canvas_size_x * 0.5;
	float scale = canvas_size_x / (MINIMAP_HALFWIDTH * 2); // pixels per world unit

	if (autocvar_tremor_minimap_cache)
	{
		// The texture is normally re-rendered by Minimap_PreRender, before the main view (see there).
		// This is only a fallback for a frame where that didn't run (e.g. tremor_minimap_cache just switched on).
		if (!minimap_prerendered && Minimap_Due())
			Minimap_RenderTexture();

		// the texture is centred where it was rendered, shift it by how far we've moved since
		vector delta = minimap_rendered_origin - vPlayerOrigin;
		vector offset = [delta_x * scale, -delta_y * scale];
		float tex_half = MINIMAP_HALFWIDTH * 1.41421356 * scale;

		// render targets can only be reached from a shader ($rt: prefix), make one to draw it with
		if (!minimap_shader_ready)
		{
			shaderforname("minimap_rt", "{\nprogram default2d\n{\nmap $rt:tremor_minimap\n}\n}");
			minimap_shader_ready = TRUE;
		}

		drawsetcliparea(pos_x, pos_y, canvas_size_x, canvas_size_y);
		drawrotpic(center, offset - [tex_half, tex_half], offset + [tex_half, tex_half], "minimap_rt", '1 1 1', 1, view_angles_y - 90);
		drawresetcliparea();
	}
	else
		WorldMap_RenderTerrain(pos, canvas_size, vPlayerOrigin, view_angles_y, 90, autocvar_tremor_minimap == "full"); // every frame, straight to the screen

	float yaw_rad = view_angles_y * 0.0174533;
	worldmap_cos = cos(yaw_rad);
	worldmap_sin = sin(yaw_rad);

	if (autocvar_tremor_minimap == "full")
		WorldMap_DrawDots(center, scale, half_px);

	WorldMap_DrawQuestMarkers(center, scale, half_px); // "!" / "?" over quest NPCs, both tremor_minimap modes

	// player marker in the middle, sized with the tremor_minimap (it was a fixed screen position before)
	float marker_scale = canvas_size_x / 112.5;
	drawstring(center + [-1.75, -8.25] * marker_scale, ".", [12, 12] * marker_scale, '1 1 1', 1, 0);
};

void(float screenwidth, float screenheight) Draw_ZoneName =
{
	string zonename = getstats(STAT_ZONENAME);
	vector pos = [(screenwidth - stringwidth(zonename, TRUE, '18 18 0'))/2, (screenheight - 18)/3];

	if (ZoneName_alpha.doalpha < 7.8)
		ZoneName_alpha.doalpha += (2.5 * frametime);
	else
		ZoneName_alpha.doalpha = 0;

	drawstring(pos - '1 1', zonename, '18 18', '0 0 0', (sin(ZoneName_alpha.doalpha*0.40)*1), 0); // shadow
	drawstring(pos + '1 1', zonename, '18 18', '0 0 0', (sin(ZoneName_alpha.doalpha*0.40)*1), 0); // shadow
	drawstring(pos, zonename, '18 18', '.9 .1 0', (sin(ZoneName_alpha.doalpha*0.40)*1), 0);
};

// =========================================================
// CHAT BOX WORD WRAP
// Wraps by measured width (stringwidth, colour codes ignored), so a line never
// runs past the box whatever the font, resolution or UI scale.
// A continued line keeps the colour that was active where the line broke.
// =========================================================

// Length of the colour code starting at idx (0 when there is none)
float(string s, float idx) Chat_ColorCodeLen =
{
	string c;

	if (substring(s, idx, 1) != "^")
		return 0;

	c = substring(s, idx + 1, 1);
	if (c == "^")
		return 2; // escaped caret
	if (str2chr(c, 0) >= 48 && str2chr(c, 0) <= 57)
		return 2; // ^0 .. ^9
	if (c == "x" && idx + 4 < strlen(s))
		return 5; // ^xRGB
	return 0;
};

// Colour code still active at the end of s (starting from cur)
string(string cur, string s) Chat_LastColor =
{
	float i, n, len;

	len = strlen(s);
	i = 0;
	while (i < len)
	{
		n = Chat_ColorCodeLen(s, i);
		if (n > 0)
		{
			if (substring(s, i + 1, 1) != "^")
				cur = substring(s, i, n);
			i += n;
		}
		else
			i += 1;
	}
	return cur;
};

void(string line) Chat_PushLine =
{
	float i;

	if (line == "")
		return;

	if (chat_lines[MAX_CHAT_LINES - 1] != "")
		strunzone(chat_lines[MAX_CHAT_LINES - 1]);

	for (i = MAX_CHAT_LINES - 1; i > 0; i--)
		chat_lines[i] = chat_lines[i - 1];

	chat_lines[0] = strzone(line);
};

// Break one message into lines no wider than maxw and push them
void(string msg, float maxw, vector fsize) Chat_WrapMessage =
{
	float pos, len, e, n, cut, has_text;
	string line, word, cand, color;

	len = strlen(msg);
	pos = 0;
	line = "";
	color = "";
	has_text = FALSE;

	while (pos <= len)
	{
		e = strstrofs(msg, " ", pos);
		if (e < 0)
			e = len;
		word = substring(msg, pos, e - pos);
		pos = e + 1;

		if (!has_text)
			cand = strcat(line, word);
		else
			cand = strcat(line, " ", word);

		if (!has_text || stringwidth(cand, TRUE, fsize) <= maxw)
		{
			line = cand;
			has_text = TRUE;
		}
		else
		{
			Chat_PushLine(line);
			color = Chat_LastColor(color, line);
			line = strcat(color, word);
		}

		// a single word wider than the box: cut it by characters
		while (stringwidth(line, TRUE, fsize) > maxw)
		{
			cut = 0;
			n = 0;
			while (n < strlen(line))
			{
				e = Chat_ColorCodeLen(line, n);
				if (e == 0)
					e = 1;
				if (stringwidth(substring(line, 0, n + e), TRUE, fsize) > maxw)
					break;
				n += e;
				if (e == 1 || substring(line, n - e + 1, 1) == "^")
					cut = n; // only cut after a visible character
			}
			if (cut <= 0)
				break; // box narrower than one character, give up

			Chat_PushLine(substring(line, 0, cut));
			color = Chat_LastColor(color, substring(line, 0, cut));
			line = strcat(color, substring(line, cut, -1));
		}
	}

	if (has_text)
		Chat_PushLine(line);
};

// Rebuild the visible lines from the stored messages, oldest first
void(float maxw, vector fsize) Chat_Rewrap =
{
	float i;
	float old_count = chat_line_count;

	for (i = 0; i < MAX_CHAT_LINES; i++)
	{
		if (chat_lines[i] != "")
			strunzone(chat_lines[i]);
		chat_lines[i] = "";
	}

	for (i = MAX_CHAT_MSGS - 1; i >= 0; i--)
	{
		if (chat_msgs[i] != "")
			Chat_WrapMessage(chat_msgs[i], maxw, fsize);
	}

	chat_line_count = 0;
	for (i = 0; i < MAX_CHAT_LINES; i++)
	{
		if (chat_lines[i] != "")
			chat_line_count += 1;
	}

	// A message arrived while the player is reading scrollback: shift the view by the
	// new lines so the same text stays on screen instead of yanking to the bottom.
	// (A rewrap for a resize / font change doesn't move the view.)
	if (chat_wrap_newmsg)
	{
		if (chat_scroll > 0)
		{
			float added = chat_line_count - old_count;
			if (added > 0)
			{
				chat_scroll += added;
				chat_scroll_unseen += added;
			}
		}
	}
	chat_wrap_newmsg = FALSE;

	chat_wrap_width = maxw;
	chat_wrap_font = drawfont;
	chat_wrap_dirty = FALSE;
};

// Top edge of the exp bar (Draw_Exp). The chat box sits directly on it.
float() ExpBar_Top =
{
	return g_height * 0.99;
};

// Chat box size and top-left corner, also used by the chat input box drawn inside it (cl_chat.qc)
vector() ChatBox_Size =
{
	return [UI(230), UI(100)];
};

vector() ChatBox_Pos =
{
	vector size = ChatBox_Size();

	float offset_right = UI(0);

	// bottom-right anchored, bottom edge flush with the top of the exp bar
	return [g_width - size_x - offset_right, ExpBar_Top() - size_y];
};

void() Draw_ChatLog =
{
	// =========================================================
	// PANEL SIZE AND POSITION (scaled, bottom-right)
	// =========================================================
	vector size = ChatBox_Size();
	vector pos = ChatBox_Pos();

	// =========================================================
	// FRAME
	// =========================================================
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, '0 0 0', 0.5, 0);
	sui_border_box([0, 0], size, 2, '0 0 0', 0.1, 0);

	// =========================================================
	// CHAT TEXT (wrapped to the box, re-wrapped when the box or font changes)
	// =========================================================
	float text_x = UI(2);
	float wrap_w = size_x - text_x * 2 - UI(2);

	if (chat_wrap_dirty || fabs(wrap_w - chat_wrap_width) > 0.5 || drawfont != chat_wrap_font)
		Chat_Rewrap(wrap_w, MENU_TEXT_SMALL);

	float y = UI(4);
	float i;

	float line_step = UI(12);

	// The chat input box (cl_chat.qc) covers the bottom of the box: one line less above it
	float visible = CHAT_VISIBLE_LINES;
	if (chat_input_active)
		visible = CHAT_VISIBLE_LINES - 1;

	// Scrollback window: chat_scroll lines up from the newest, clamped to the history
	float max_scroll = chat_line_count - visible;
	if (max_scroll < 0)
		max_scroll = 0;
	if (chat_scroll > max_scroll)
		chat_scroll = max_scroll;
	if (chat_scroll < 0)
		chat_scroll = 0;
	if (chat_scroll == 0)
		chat_scroll_unseen = 0;

	for (i = chat_scroll + visible - 1; i >= chat_scroll; i--)
	{
		if (i >= MAX_CHAT_LINES)
			continue;
		if (chat_lines[i] == "")
			continue;

		sui_text([text_x, y], MENU_TEXT_SMALL, chat_lines[i], '1 1 1', 1, 0);

		y += line_step;
	}

	// Scrollbar on the right edge, once there is more history than fits
	if (chat_line_count > visible)
	{
		float track_h = size_y - UI(4);
		float thumb_h = track_h * visible / chat_line_count;
		if (thumb_h < UI(8))
			thumb_h = UI(8);
		// thumb at the bottom = newest; scrolled up moves it up
		float thumb_y = UI(2) + (track_h - thumb_h) * (1 - chat_scroll / max_scroll);
		vector bar_rgb = '0.45 0.45 0.45';
		if (chat_scroll > 0)
			bar_rgb = '1 0.8 0.3'; // reading history: make it obvious

		sui_fill([size_x - UI(4), UI(2)], [UI(3), track_h], '0 0 0', 0.4, 0);
		sui_fill([size_x - UI(4), thumb_y], [UI(3), thumb_h], bar_rgb, 0.9, 0);
	}

	// Lines arrived below while reading history
	if (chat_scroll_unseen > 0)
	{
		string badge = strcat(FloatToIntString(chat_scroll_unseen), " new below - scroll down");
		float bw = stringwidth(badge, TRUE, MENU_TEXT_SMALL);
		sui_fill([size_x - bw - UI(10), UI(2)], [bw + UI(6), UI(13)], '0 0 0', 0.75, 0);
		sui_text([size_x - bw - UI(7), UI(3)], MENU_TEXT_SMALL, strcat("^xFF0", badge), '1 1 1', 1, 0);
	}

	sui_pop_frame();
};

void() WG_HudButton; // cl_wargames.qc
void() Draw_HUDIcons =
{
	// =========================================================
	// BASE ICON SIZE (scaled)
	// =========================================================
	vector size = [UI(32), UI(32)];

	// =========================================================
	// BOTTOM LEFT BUTTONS (Skills / Magic / Inventory)
	// =========================================================
	vector pos = [UI(8), UI(-145)];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);

	my_button_gfx("button_char", pos, size, "progs/char.png", "Skills") ? sendevent("PlayerShowStats", "") : 0;

	pos_x += UI(38);

	my_button_gfx("button_magic", pos, size, "progs/magic.png", "Magic") ? sendevent("PlayerShowMagic", "") : 0;

	pos_x += UI(38);

	my_button_gfx("button_inventory", pos, size, "progs/inventory.png", "Inventory") ? sendevent("PlayerShowInventory", "") : 0;

	pos_x += UI(38);

	my_button_gfx("button_questlog", pos, size, "progs/questlog.png", "Quest Log") ? sendevent("PlayerShowQuestLog", "") : 0;

	pos_x += UI(38);

	my_button_gfx("button_social", pos, size, "progs/social.png", "Social") ? sendevent("PlayerShowSocial", "") : 0; // friends, guild, emotes (cl_social.qc)

	// =========================================================
	// TOP LEFT BUTTONS (System / PvP)
	// =========================================================
	pos = [0, 0];

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

	pos_x -= UI(8);
	pos_y += UI(162); // below the clock and coordinates rows (cl_compass.qc)
	if (autocvar_tremor_show_framerate > 0)
		pos_y += UI(18); // ...and below the framerate row under them, when it is showing

	my_button_gfx("button_system", pos, size, "progs/gear.png", "System") ? localcmd("togglemenu\n") : 0;

	pos_x -= UI(40);

	my_button_gfx("button_pvp", pos, size, "progs/pvp.png", "War Games / PvP") ? WG_HudButton() : 0; // the PvP switch is in that window

};

void() Draw_EventLog =
{
	// ==========
	// PANEL SIZE
	// ==========
	vector pos = [0, UI(-45)];
	vector size = [UI(230), UI(100)];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);
	sui_border_box([0, 0], size, 2, MENU_BORDER, 0.3, 0);

	sui_pop_frame();

	// =============
	// TEXT POSITION
	// =============
	vector tpos = [UI(5), g_height - UI(146)];
	vector tsize = [size_x - 2 * tpos_x, UI(100)]; // the same margin on the right: it was wider than the box, so a full line ran over the edge

	// ===========
	// FONT SWITCH
	// ===========
	if (drawfont != drawfont2)
		drawfont = drawfont2;

	con_draw("event", tpos, (tsize - [1,1,1]), UI(12));

	if (drawfont != drawfont1)
		drawfont = drawfont1;
};

void() Draw_InCombatorPVP =
{
	float incombat = getstatf(STAT_INCOMBAT);
	float pvp = getstatf(STAT_PVP);

	// =========================================================
	// SCALED HUD POSITION (BOTTOM-LEFT CLUSTER)
	// =========================================================
	vector pos;
	pos_x = UI_Scale() * 195;
	pos_y = -UI_Scale() * 145;

	vector size = [UI_Scale() * 35, UI_Scale() * 35];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_END]);

	// =========================================================
	// RENDER LOGIC
	// =========================================================
	if (!pvp || pvp == 2)
	{
		if (incombat)
			sui_pic(pos, size, "progs/combat.png", '1 1 1', 1, 0);
	}
	else if (pvp == 1)
	{
		sui_pic(pos, size, "progs/combat.png", '1 .25 .25', 1, 0);
	}
};

//
// Draw Health
//

void() Draw_Health =
{
	float h = getstatf(STAT_HEALTH);
	float hmax = getstatf(STAT_MAXHEALTH);

	if (hud_health_txt == "" || Hud_Trunc(h) != hud_health_cur || hmax != hud_health_max)
	{
		hud_health_cur = Hud_Trunc(h);
		hud_health_max = hmax;
		hud_health_txt = strcat(FloatToIntString(h), " / ", ftos(hmax));
	}
	string htext = hud_health_txt;

	// Label
	vector tpos = [UI(10), g_height - UI(36)];

	drawstring(tpos + [UI(1), UI(1)], "Health", MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(tpos, "^1Health", MENU_TEXT_SMALL, '1 1 1', 1, 0);

	// Bar
	vector hbarpos = [UI(70), g_height - UI(38)];
	vector hbar_size = [UI(100), UI(8)];

	drawfill(hbarpos + [UI(1), UI(1)], hbar_size, '0.5 0 0', 0.35, 0);

	vector fill = hbar_size;
	fill_x = ((hmax > 0) ? bound(0, h / hmax, 1) : 0) * fill_x; // max is 0 until the stats arrive

	drawfill(hbarpos + [UI(1), UI(1)], fill, '0.5 0 0', 1, 0);

	// Center value on bar
	float text_width = stringwidth(htext, FALSE, MENU_TEXT_SMALL);
	vector vpos = [hbarpos_x + (hbar_size_x - text_width) * 0.5, g_height - UI(37)];

	drawstring(vpos + [UI(1), UI(1)], htext, MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(vpos, htext, MENU_TEXT_SMALL, '1 1 1', 1, 0);
};

//
// Draw Mana
//

void() Draw_Mana =
{
	float m = getstatf(STAT_MANA);
	float mmax = getstatf(STAT_MAXMANA);

	if (hud_mana_txt == "" || Hud_Trunc(m) != hud_mana_cur || mmax != hud_mana_max)
	{
		hud_mana_cur = Hud_Trunc(m);
		hud_mana_max = mmax;
		hud_mana_txt = strcat(FloatToIntString(m), " / ", ftos(mmax));
	}
	string mtext = hud_mana_txt;

	// Label
	vector tpos = [UI(10), g_height - UI(26)];

	drawstring(tpos + [UI(1), UI(1)], "Mana", MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(tpos, "^4Mana", MENU_TEXT_SMALL, '1 1 1', 1, 0);

	// Bar
	vector mbarpos = [UI(70), g_height - UI(28)];
	vector mbar_size = [UI(100), UI(8)];

	drawfill(mbarpos + [UI(1), UI(1)], mbar_size, '0 0 0.5', 0.35, 0);

	vector fill = mbar_size;
	fill_x = ((mmax > 0) ? bound(0, m / mmax, 1) : 0) * fill_x; // max is 0 until the stats arrive

	drawfill(mbarpos + [UI(1), UI(1)], fill, '0 0 0.5', 1, 0);

	// Center value on bar
	float text_width = stringwidth(mtext, FALSE, MENU_TEXT_SMALL);

	vector vpos = [mbarpos_x + (mbar_size_x - text_width) * 0.5, g_height - UI(27)];

	drawstring(vpos + [UI(1), UI(1)], mtext, MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(vpos, mtext, MENU_TEXT_SMALL, '1 1 1', 1, 0);

	// Spell name
	string disp_magicspell = getstats(STAT_SPELLEQUIPPED);

	if (disp_magicspell != "")
	{
		vector spos = [mbarpos_x + mbar_size_x + UI(8), g_height - UI(26)];

		drawstring(spos + [UI(1), UI(1)], disp_magicspell, MENU_TEXT_SMALL, '0 0 0', 1, 0);
		drawstring(spos, disp_magicspell, MENU_TEXT_SMALL, '0 .75 .75', 1, 0);
	}
};

//
// Draw Stamina
//

void() Draw_Stamina =
{
	float s = getstatf(STAT_STAMINA);
	float smax = 100;

	if (hud_stam_txt == "" || Hud_Trunc(s) != hud_stam_cur)
	{
		hud_stam_cur = Hud_Trunc(s);
		hud_stam_txt = strcat(FloatToIntString(s), " / ", ftos(smax));
	}
	string stext = hud_stam_txt;

	// Label
	vector tpos = [UI(10), g_height - UI(16)];

	drawstring(tpos + [UI(1), UI(1)], "Stamina", MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(tpos, "^2Stamina", MENU_TEXT_SMALL, '1 1 1', 1, 0);

	// Bar
	vector sbarpos = [UI(70), g_height - UI(18)];
	vector sbar_size = [UI(100), UI(8)];

	drawfill(sbarpos + [UI(1), UI(1)], sbar_size, '0 0.5 0', 0.35, 0);

	vector fill = sbar_size;
	fill_x = ((smax > 0) ? bound(0, s / smax, 1) : 0) * fill_x; // max is 0 until the stats arrive

	drawfill(sbarpos + [UI(1), UI(1)], fill, '0 0.5 0', 1, 0);

	// Center value on bar
	float text_width = stringwidth(stext, FALSE, MENU_TEXT_SMALL);

	vector vpos = [sbarpos_x + (sbar_size_x - text_width) * 0.5, g_height - UI(17)];

	drawstring(vpos + [UI(1), UI(1)], stext, MENU_TEXT_SMALL, '0 0 0', 1, 0);
	drawstring(vpos, stext, MENU_TEXT_SMALL, '1 1 1', 1, 0);
};

//
// Draw Experience
//

void() Draw_Exp =
{
    float e  = getstatf(STAT_EXP);
    float e2 = getstatf(STAT_EXPNEEDED);
    float e3 = getstatf(STAT_EXPOLDNEEDED);

    float disp = e - e3;
    float disp_max = e2 - e3;
    float ratio = (disp_max > 0) ? bound(0, disp / disp_max, 1) : 0; // prevents overflow if exp > next (and 0/0 before the stats arrive)

    // Bar positions and dimensions
    vector pos;
    pos_x = g_width * 0.0001;
    pos_y = ExpBar_Top();
    pos_z = 0;

    float bar_height = 8;
    float bar_width  = g_width;

    // Full bar background
    vector full_size = [bar_width, bar_height, 0];
    drawfill(pos, full_size, '0 0 0', 0.35, 0);

    // Filled exp portion
    vector fill_size = [bar_width * ratio, bar_height, 0];
    drawfill(pos, fill_size, '1 1 0', 0.25, 0);

    // Experience text (cached: exp only changes on a kill/quest)
    if (hud_exp_txt == "" || e != hud_exp_cur || e2 != hud_exp_max)
    {
        hud_exp_cur = e;
        hud_exp_max = e2;
        hud_exp_txt = strcat(ftos(e), " / ", ftos(e2));
    }
    string exp_text = hud_exp_txt;
    float text_width = stringwidth(exp_text, FALSE, MENU_TEXT_SMALL);

    vector text_pos;
    text_pos_x = (bar_width - text_width) * 0.5;
    text_pos_y = pos_y - UI(1);
    text_pos_z = 0;

    // Shadow
    drawstring(text_pos + [UI(1), UI(1)], exp_text, MENU_TEXT_SMALL, '0 0 0', 1, 0);

    // Text
    drawstring(text_pos, exp_text, MENU_TEXT_SMALL, '1 1 1', 1, 0);
};

//==============================================================
// Character Skills / Magic / Inventory screens
//==============================================================

// =================
// SKILL DATA ACCESS
// =================

string(float i) SkillName =
{
	switch (i)
	{
		case 0: return "Unarmed";
		case 1: return "Slashing";
		case 2: return "Piercing";
		case 3: return "Bashing";
		case 4: return "Stealth";
		case 5: return "Backstab";
		case 6: return "Offensive Magic";
		case 7: return "Defensive Magic";
		case 8: return "Neutral Magic";
		case 9: return "Endurance";
		case 10: return "Spell Resist";
		case 11: return "Archery";
		case 12: return "Health Regen";
		case 13: return "Mana Regen";
		case 14: return "Haggling";
		case 15: return "Climbing";
		case 16: return "Swimming";
		case 17: return "Acrobatics";

		// passive skills
		case 18: return "Mining";
		case 19: return "Fishing";
		case 20: return "Wood Cutting";
		case 21: return "Cooking";
		case 22: return "Blacksmithing";
		case 23: return "Herbalism";
	}
	return "Unknown";
};

float(float i) SkillValue =
{
	switch (i)
	{
		case 0: return getstatf(STAT_SKILL_UNARMED);
		case 1: return getstatf(STAT_SKILL_SLASH);
		case 2: return getstatf(STAT_SKILL_PIERCE);
		case 3: return getstatf(STAT_SKILL_BASH);
		case 4: return getstatf(STAT_SKILL_STEALTH);
		case 5: return getstatf(STAT_SKILL_BACKSTAB);
		case 6: return getstatf(STAT_SKILL_OFFENSIVEMAGIC);
		case 7: return getstatf(STAT_SKILL_DEFENSIVEMAGIC);
		case 8: return getstatf(STAT_SKILL_NEUTRALMAGIC);
		case 9: return getstatf(STAT_SKILL_ENDURANCE);
		case 10: return getstatf(STAT_SKILL_SPELLRESIST);
		case 11: return getstatf(STAT_SKILL_ARCHERY);
		case 12: return getstatf(STAT_SKILL_HEALTHREGEN);
		case 13: return getstatf(STAT_SKILL_MANAREGEN);
		case 14: return getstatf(STAT_SKILL_HAGGLE);
		case 15: return getstatf(STAT_SKILL_CLIMB);
		case 16: return getstatf(STAT_SKILL_SWIM);
		case 17: return getstatf(STAT_SKILL_ACROBATIC);

		// passive skills
		case 18: return getstatf(STAT_MINING);
		case 19: return getstatf(STAT_FISHING);
		case 20: return getstatf(STAT_WOODCUTTING);
		case 21: return getstatf(STAT_COOKING);
		case 22: return getstatf(STAT_SMITHING);
		case 23: return getstatf(STAT_HERBALISM);
	}
	return 0;
};

//
// Helper DPS Calculation function
//

void(float atmin, float atmax, float atspd, float atype, float projmin, float projmax, float unarmed, float slash, float pierce, float bash, float archery, float &dps_out, string &type_out) Calc_DPS =
{
	// Average hit (same bonuses the server adds per hit) divided by seconds per attack
	float avg = (atmin + atmax) * 0.5;
	float dps;

	if (atspd <= 0)
		atspd = 1; // stats not here yet: avoid dividing by 0

	if (!atype)
		dps = (avg + Skill_DamageBonus(unarmed) * 0.55 * atspd) / atspd; // server: bonus interval-scaled (sv_combat.qc)
	else if (atype == 1)
		dps = (avg + Skill_DamageBonus(slash) * atspd) / atspd;
	else if (atype == 2)
		dps = (avg + Skill_DamageBonus(pierce) * atspd) / atspd;
	else if (atype == 3)
		dps = (avg + Skill_DamageBonus(bash) * atspd) / atspd;
	else
		dps = (avg + ((projmin + projmax) * 0.5) + Skill_DamageBonus(archery) * atspd) / atspd;

	string type;
	if (!atype) type = "Unarmed";
	else if (atype == 1) type = "Slash";
	else if (atype == 2) type = "Pierce";
	else if (atype == 3) type = "Bash";
	else if (atype == 4) type = "Projectile";
	else type = "Unknown";

	dps_out = dps;
	type_out = type;
};

//
// Paper doll equipment slots + drag and drop (2026-12-07)
//
// A column of slots right of the 3D doll: Helmet, Shoulders, Armor, Cape, Gloves, Greaves, Boots, Main Hand, Off Hand, each showing the
// equipped item's icon (cl_icons.qc), and a second, shorter column beside it: Necklace, Ring 1, Ring 2 (2026-12-08).
// Drag and drop (Skills / Inventory / Magic screens):
//  - drag an inventory row onto its slot (or onto the doll) = equip it (same "UseItem" event as the Use button);
//  - drag a slot onto the inventory list = unequip it (the User_Unequip* events, inventory screen only);
//  - drag an inventory row, an equipped slot, or a spell row onto a hotbar slot = bind it there
//    (same "HotbarSet" event as the Bind button; the server checks it and re-sends the real bar, 2026-12-08);
//  - a plain click on a slot also unequips it (the summary on the Skills / Magic screens too).
// While dragging, the slot the item fits in is outlined, and the item's icon follows the cursor.
// A press only becomes a drag after the mouse moves INVDRAG_START pixels. The server checks everything.
//

#define EQ_SLOT_SIZE 22 // UI units
#define EQ_COL1_ROWS 9 // slots in the first column (rows 0-8 of EqSlot_AtRow); the rest go in the second (2026-12-08)

#define INVDRAG_NONE 0
#define INVDRAG_ITEM 1 // an inventory row: drop on its slot / the doll = equip, on a hotbar slot = bind
#define INVDRAG_SLOT 2 // an equipped slot: drop on the inventory list = unequip, on a hotbar slot = bind
#define INVDRAG_HOTBAR 4 // something on the hotbar: to another slot = the two change places, off the bar = taken off (2026-12-28)
#define INVDRAG_SPELL 3 // a spell row: drop on a hotbar slot = bind (2026-12-08)
#define INVDRAG_START 6 // pixels the mouse must move before a held row / slot becomes a drag

float invdrag_from; // INVDRAG_*
float invdrag_active; // moved far enough: a drag, not a click
string invdrag_item;
float invdrag_slot; // EQUIP_* of a dragged slot
vector invdrag_start; // screen position of the press
float invdrag_enabled; // one of the drag screens (Skills / Inventory / Magic) is drawing this frame
float invdrag_seen; // framecount of the last InvDrag_Update

// screen rects, refreshed every frame they're drawn
vector eqslot_pos[EQUIP_SLOTS];
vector eqslot_size[EQUIP_SLOTS];
vector eqdoll_pos;
vector eqdoll_size;
vector invpanel_pos;
vector invpanel_size;

// Slot order down the column, top to bottom
float(float i) EqSlot_AtRow =
{
	if (i == 0) return EQUIP_HELMET;
	if (i == 1) return EQUIP_SHOULDERS;
	if (i == 2) return EQUIP_ARMOR;
	if (i == 3) return EQUIP_CAPE;
	if (i == 4) return EQUIP_GLOVES;
	if (i == 5) return EQUIP_GREAVES;
	if (i == 6) return EQUIP_BOOTS;
	if (i == 7) return EQUIP_MAINHAND;
	if (i == 8) return EQUIP_OFFHAND;
	// second column (2026-12-08)
	if (i == 9) return EQUIP_NECKLACE;
	if (i == 10) return EQUIP_RING1;
	return EQUIP_RING2;
};

string(float slot) EqSlot_Label =
{
	if (slot == EQUIP_HELMET) return "Head";
	if (slot == EQUIP_ARMOR) return "Chest";
	if (slot == EQUIP_GREAVES) return "Legs";
	if (slot == EQUIP_CAPE) return "Back";
	if (slot == EQUIP_BOOTS) return "Feet";
	if (slot == EQUIP_SHOULDERS) return "Shldr";
	if (slot == EQUIP_GLOVES) return "Hands";
	if (slot == EQUIP_NECKLACE) return "Neck";
	if (slot == EQUIP_RING1) return "Ring";
	if (slot == EQUIP_RING2) return "Ring";
	if (slot == EQUIP_MAINHAND) return "Main";
	return "Off";
};

string(float slot) EqSlot_Name =
{
	if (slot == EQUIP_HELMET) return "Helmet";
	if (slot == EQUIP_ARMOR) return "Armor";
	if (slot == EQUIP_GREAVES) return "Greaves";
	if (slot == EQUIP_CAPE) return "Cape";
	if (slot == EQUIP_BOOTS) return "Boots";
	if (slot == EQUIP_SHOULDERS) return "Shoulders";
	if (slot == EQUIP_GLOVES) return "Gloves";
	if (slot == EQUIP_NECKLACE) return "Necklace";
	if (slot == EQUIP_RING1) return "Ring 1";
	if (slot == EQUIP_RING2) return "Ring 2";
	if (slot == EQUIP_MAINHAND) return "Main Hand";
	return "Off Hand";
};

// What's in a slot, from the stats. "" = nothing (the placeholder names Unarmed / Empty / None)
string(float slot) EqSlot_Item =
{
	string s;
	if (slot == EQUIP_HELMET) s = getstats(STAT_HELMETNAME);
	else if (slot == EQUIP_ARMOR) s = getstats(STAT_ARMORNAME);
	else if (slot == EQUIP_GREAVES) s = getstats(STAT_GREAVESNAME);
	else if (slot == EQUIP_CAPE) s = getstats(STAT_CAPENAME);
	else if (slot == EQUIP_BOOTS) s = getstats(STAT_BOOTSNAME);
	else if (slot == EQUIP_SHOULDERS) s = getstats(STAT_SHOULDERSNAME);
	else if (slot == EQUIP_GLOVES) s = getstats(STAT_GLOVESNAME);
	else if (slot == EQUIP_NECKLACE) s = getstats(STAT_NECKLACENAME);
	else if (slot == EQUIP_RING1) s = getstats(STAT_RING1NAME);
	else if (slot == EQUIP_RING2) s = getstats(STAT_RING2NAME);
	else if (slot == EQUIP_MAINHAND) s = getstats(STAT_MAINHAND);
	else s = getstats(STAT_OFFHAND);

	if (s == "Unarmed" || s == "Empty" || s == "None")
		return "";
	return s;
};

// Can this slot be taken off? (Plain Clothes is the starter armor: there's nothing under it)
float(float slot) EqSlot_CanUnequip =
{
	string s = EqSlot_Item(slot);
	if (s == "")
		return FALSE;
	if (slot == EQUIP_ARMOR && s == "Plain Clothes")
		return FALSE;
	return TRUE;
};

void(float slot) EqSlot_Unequip =
{
	if (slot == EQUIP_HELMET) sendevent("User_UnequipHelmet", "");
	else if (slot == EQUIP_ARMOR) sendevent("User_UnequipArmor", "");
	else if (slot == EQUIP_GREAVES) sendevent("User_UnequipGreaves", "");
	else if (slot == EQUIP_CAPE) sendevent("User_UnequipCape", "");
	else if (slot == EQUIP_BOOTS) sendevent("User_UnequipBoots", "");
	else if (slot == EQUIP_SHOULDERS) sendevent("User_UnequipShoulders", "");
	else if (slot == EQUIP_GLOVES) sendevent("User_UnequipGloves", "");
	else if (slot == EQUIP_NECKLACE) sendevent("User_UnequipNecklace", "");
	else if (slot == EQUIP_RING1) sendevent("User_UnequipRing1", "");
	else if (slot == EQUIP_RING2) sendevent("User_UnequipRing2", "");
	else if (slot == EQUIP_MAINHAND) sendevent("User_UnequipMainhand", "");
	else sendevent("User_UnequipOffhand", "");
};

// The ring slot "Use" puts a ring in (2026-12-08): the first empty one, Ring 1 when both are full.
// Same rule as Player_RingSlot (sv_inventory.qc).
float() EqSlot_RingTarget =
{
	if (EqSlot_Item(EQUIP_RING1) == "")
		return EQUIP_RING1;
	if (EqSlot_Item(EQUIP_RING2) == "")
		return EQUIP_RING2;
	return EQUIP_RING1;
};

//
// Equip comparison in item tooltips (2026-12-07)
//
// Hovering an equippable item (inventory rows, both shop lists) adds an "If equipped:" block under its
// description: what it replaces and how your stats change, green = better, red = worse. Same numbers the
// server uses: Player_EquipItem (sv_items.qc) for the item, the hit formulas (sv_combat.qc) through
// Calc_DPS for DPS. The item file is read once per hovered item (EqCmp_Parse caches it); the text itself
// is rebuilt every frame from the stats, so it follows what you're wearing while the tooltip is up.
//
string ecmp_key; // item key (name without spaces) of the file parsed below, "" = nothing parsed yet
string ecmp_name;
float ecmp_slot; // EQUIP_*, EQUIP_NONE = not equippable (or no item file)
float ecmp_armor;
float ecmp_block;
float ecmp_atype;
float ecmp_min;
float ecmp_max;
float ecmp_speed;
float ecmp_stamina;
float ecmp_projmin;
float ecmp_projmax;
float ecmp_reqlevel;
float ecmp_playerdamage; // player_damage= (Ascendant weapons)

// fgets keeps a Windows line ending's carriage return on some builds: drop it so "name=" matches Item_EquipSlot
string(string s) EqCmp_TrimCR =
{
	float n = strlen(s);
	while (n > 0)
	{
		float c = str2chr(s, n - 1);
		if (c != 13)
		{
			if (c != 10)
				break;
		}
		n = n - 1;
	}
	return substring(s, 0, n);
};

// Read itm/<key>.txt the way Player_EquipItem does (same keys, same defaults)
void(string itemkey) EqCmp_Parse =
{
	string line;
	string key;
	string value;
	float p;
	float v;

	if (itemkey == ecmp_key)
		return;

	ecmp_key = itemkey;
	ecmp_name = "";
	ecmp_slot = EQUIP_NONE;
	ecmp_armor = 0;
	ecmp_block = 0;
	ecmp_atype = 0;
	ecmp_min = 0;
	ecmp_max = 0;
	ecmp_speed = 1;
	ecmp_stamina = 0;
	ecmp_projmin = 0;
	ecmp_projmax = 0;
	ecmp_reqlevel = 1;
	ecmp_playerdamage = 0;

	v = fopen(strcat("itm/", strtolower(itemkey), ".txt"), FILE_READ);
	if (v < 0)
		return;

	while ((line = fgets(v)))
	{
		line = EqCmp_TrimCR(line);
		p = strstrofs(line, "=", 0);
		if (p < 0)
			continue;

		key = strtolower(substring(line, 0, p));
		value = substring(line, p + 1, strlen(line));

		if (key == "name")
			ecmp_name = value;
		else if (key == "armor")
			ecmp_armor = stof(value);
		else if (key == "block")
			ecmp_block = stof(value);
		else if (key == "attack_type")
			ecmp_atype = stof(value);
		else if (key == "attack_power_min")
			ecmp_min = stof(value);
		else if (key == "attack_power_max")
			ecmp_max = stof(value);
		else if (key == "attack_speed")
			ecmp_speed = stof(value);
		else if (key == "attack_stamina")
			ecmp_stamina = stof(value);
		else if (key == "projectile_power_min")
			ecmp_projmin = stof(value);
		else if (key == "projectile_power_max")
			ecmp_projmax = stof(value);
		else if (key == "required_level")
			ecmp_reqlevel = stof(value);
		else if (key == "player_damage")
			ecmp_playerdamage = stof(value);
	}
	fclose(v);

	if (ecmp_name != "")
		ecmp_slot = Item_EquipSlot(ecmp_name);
};

// Armor value of a slot, from the stats (not for the hands)
float(float slot) EqCmp_SlotArmor =
{
	if (slot == EQUIP_ARMOR) return getstatf(STAT_ARMORVALUE);
	if (slot == EQUIP_HELMET) return getstatf(STAT_HELMETVALUE);
	if (slot == EQUIP_GREAVES) return getstatf(STAT_GREAVESVALUE);
	if (slot == EQUIP_CAPE) return getstatf(STAT_CAPEVALUE);
	if (slot == EQUIP_BOOTS) return getstatf(STAT_BOOTSVALUE);
	if (slot == EQUIP_SHOULDERS) return getstatf(STAT_SHOULDERSVALUE);
	if (slot == EQUIP_GLOVES) return getstatf(STAT_GLOVESVALUE);
	if (slot == EQUIP_NECKLACE) return getstatf(STAT_NECKLACEVALUE);
	if (slot == EQUIP_RING1) return getstatf(STAT_RING1VALUE);
	if (slot == EQUIP_RING2) return getstatf(STAT_RING2VALUE);
	return 0;
};

// Same sum as the "Total Armor" line of the summary
float() EqCmp_TotalArmor =
{
	return getstatf(STAT_ARMORVALUE) + getstatf(STAT_HELMETVALUE) + getstatf(STAT_GREAVESVALUE) + getstatf(STAT_CAPEVALUE)
		+ getstatf(STAT_BOOTSVALUE) + getstatf(STAT_SHOULDERSVALUE) + getstatf(STAT_GLOVESVALUE)
		+ getstatf(STAT_RING1VALUE) + getstatf(STAT_RING2VALUE) + getstatf(STAT_NECKLACEVALUE);
};

// Arrows only fly with a bow in the off hand: same name test as User_StartAttack (sv_player.qc)
float(string offhand) EqCmp_IsBow =
{
	if (strstrofs(strtolower(offhand), "bow", 0) != -1)
		return TRUE;
	return FALSE;
};

// Seconds per attack as the server uses it: arrows 1.6 (Player_EquipItem), unarmed-type items (fists, fishing rod)
// from the Unarmed skill on every swing (sv_combat.qc), anything else the item's attack_speed
float(float atype, float spd) EqCmp_Speed =
{
	float s;

	if (atype == 4)
		return 1.6;
	if (!atype)
	{
		s = 3 - (getstatf(STAT_SKILL_UNARMED) * 0.0145);
		if (s < 0.3) // server swing floor is 0.3s (sv_combat.qc), not 0.1
			s = 0.3;
		return s;
	}
	if (spd <= 0)
		return 1;
	return spd;
};

float(float atype, float amin, float amax, float spd, float pmin, float pmax, float hasbow) EqCmp_DPS =
{
	float dps;
	string dtype;

	if (atype == 4)
	{
		if (!hasbow)
			return 0; // arrows without a bow don't shoot
	}

	Calc_DPS(amin, amax, EqCmp_Speed(atype, spd), atype, pmin, pmax,
		getstatf(STAT_SKILL_UNARMED),
		getstatf(STAT_SKILL_SLASH),
		getstatf(STAT_SKILL_PIERCE),
		getstatf(STAT_SKILL_BASH),
		getstatf(STAT_SKILL_ARCHERY),
		dps, dtype);
	return dps;
};

// Gear Score (Jeremy, 2026-12-17): one number for equipped gear strength, empty slots 0.
// Total Armor + half Block + raw weapon DPS + the effects of the rings and the necklace (Jewel_Score, enums.qc,
// 2026-12-26), rounded. 1 armor point prevents ~1 damage
// per incoming hit, about the same as dealing 1 DPS; Block is the same reduction but
// only while blocking, so half. Raw DPS only, no skill bonuses: training never moves
// the score, only gear does. Type 0 (unarmed/Fishing Rod) and arrows without a bow
// score 0 (skill-derived speed, or can't shoot). Naked 0, Plain Clothes/Broken gear 5
// (0 armor + 2 half-block + 3.33 DPS), full padded + Short Sword ~24.
// True when an equipment slot has a real item, not one of the empty-slot names
float(string item) GearScore_SlotFilled =
{
	if (item == "")
		return FALSE;
	if (item == "Unarmed")
		return FALSE;
	if (item == "Empty")
		return FALSE;
	if (item == "None")
		return FALSE;
	return TRUE;
};

// Shared gear score calculation: local character and inspected players use the same rules.
// totalarmor: the armor of every slot plus Jewel_TotalScore of the three jewelry slots.
float(float totalarmor, float block, string mainhand, string offhand, float atype, float atmin, float atmax, float atspd, float projmin, float projmax) GearScore_Calc =
{
	float weapon_dps = 0;
	float b = 0;
	float spd = atspd;

	// Gate on the item name: an empty main hand still reports 1-1 unarmed damage
	if (GearScore_SlotFilled(mainhand))
	{
		if (atype >= 1)
		{
			if (atype <= 4)
			{
				if (spd <= 0)
					spd = 1;
				weapon_dps = (atmin + atmax) * 0.5;
				if (atype == 4)
				{
					if (EqCmp_IsBow(offhand))
						weapon_dps += (projmin + projmax) * 0.5;
					else
						weapon_dps = 0;
				}
				weapon_dps = weapon_dps / spd;
			}
		}
	}
	if (GearScore_SlotFilled(offhand))
		b = max(0, block);

	return floor(max(0, totalarmor) + 0.5 * b + max(0, weapon_dps) + 0.5);
};

// The PvP part of the score, shared by the character screen and inspect-other
// (cook pass B, 2027-01-01: inspect used to skip this whole term, so the same
// gear scored lower on somebody else). Resolve on the six armor pieces, the
// main hand's player_damage= on its DPS, a bow's player_damage= on the
// projectile DPS (the arrow captures the bow's bonus, sv_wargames.qc), and the
// Ascendant Shield's +5% block against players on its half-block share. Each
// term matches ItemGearScore_Text below, so the items sum to the character.
float(string helmet, string shoulders, string armor, string gloves, string greaves, string boots, string mainhand, string offhand, float block, float atmin, float atmax, float atspd, float projmin, float projmax) GearScore_PvpScore =
{
	float score = WG_ResolveOf(helmet) + WG_ResolveOf(shoulders) + WG_ResolveOf(armor) + WG_ResolveOf(gloves) + WG_ResolveOf(greaves) + WG_ResolveOf(boots);

	EqCmp_Parse(string_remove_spaces(mainhand));
	if (ecmp_playerdamage > 0)
		score += (atmin + atmax) * 0.5 / max(0.1, atspd) * ecmp_playerdamage / 100;
	if (EqCmp_IsBow(offhand))
	{
		EqCmp_Parse(string_remove_spaces(offhand));
		if (ecmp_playerdamage > 0)
			score += (projmin + projmax) * 0.5 / 1.6 * ecmp_playerdamage / 100; // bow interval 1.6s (sv_items.qc)
	}
	if (offhand == "Ascendant Shield")
		score += 0.5 * max(0, block) * 0.05;
	return score;
};

float() GearScore =
{
	float jewels = Jewel_TotalScore(EqSlot_Item(EQUIP_RING1), EqSlot_Item(EQUIP_RING2), EqSlot_Item(EQUIP_NECKLACE));
	float pvpscore = GearScore_PvpScore(EqSlot_Item(EQUIP_HELMET), EqSlot_Item(EQUIP_SHOULDERS), EqSlot_Item(EQUIP_ARMOR), EqSlot_Item(EQUIP_GLOVES), EqSlot_Item(EQUIP_GREAVES), EqSlot_Item(EQUIP_BOOTS), EqSlot_Item(EQUIP_MAINHAND), EqSlot_Item(EQUIP_OFFHAND), getstatf(STAT_BLOCKVALUE), getstatf(STAT_ATTACKMIN), getstatf(STAT_ATTACKMAX), getstatf(STAT_ATTACKSPEED), getstatf(STAT_PROJ_MIN), getstatf(STAT_PROJ_MAX));

	return pvpscore + GearScore_Calc(EqCmp_TotalArmor() + jewels, getstatf(STAT_BLOCKVALUE), EqSlot_Item(EQUIP_MAINHAND), EqSlot_Item(EQUIP_OFFHAND), getstatf(STAT_ATTACKTYPE), getstatf(STAT_ATTACKMIN), getstatf(STAT_ATTACKMAX), getstatf(STAT_ATTACKSPEED), getstatf(STAT_PROJ_MIN), getstatf(STAT_PROJ_MAX));
};

// Per-item Gear Score (Jeremy, 2026-12-17, WoW GearScore addon style): the item's own
// contribution to the character score above, from its parsed file stats (EqCmp_Parse).
// Armor piece = its armor, ring / necklace = its armor + its effects, off hand = half its block, main hand = raw DPS (arrows and
// bow split the projectile DPS between them, so the pair sums to the character total).
// Display rounds each item, the character score rounds the unrounded sum, so a set of
// displayed item scores can differ from the total by a point. Broken Sword 3 + Broken
// Buckler 2 + Plain Clothes 0 = starter 5. "" for things you can't equip.
string(string itemkey) ItemGearScore_Text =
{
	float raw = 0;
	float spd;

	if (itemkey == "")
		return "";

	EqCmp_Parse(itemkey);
	if (ecmp_slot == EQUIP_NONE)
		return "";

	if (ecmp_slot == EQUIP_MAINHAND)
	{
		if (ecmp_atype >= 1)
		{
			if (ecmp_atype <= 3)
			{
				spd = ecmp_speed;
				if (spd <= 0)
					spd = 1;
				raw = (ecmp_min + ecmp_max) * 0.5 / spd * (1 + ecmp_playerdamage / 100);
			}
			else if (ecmp_atype == 4)
				raw = (ecmp_min + ecmp_max) * 0.5 / 1.6; // arrows: bow interval is 1.6s (sv_items.qc; was 2s before 2026-12-22)
		}
	}
	else if (ecmp_slot == EQUIP_OFFHAND)
	{
		raw = 0.5 * max(0, ecmp_block);
		if (ecmp_name == "Ascendant Shield")
			raw *= 1.05; // +5% block against players
		if (EqCmp_IsBow(ecmp_name))
			raw += (ecmp_projmin + ecmp_projmax) * 0.5 / 1.6 * (1 + ecmp_playerdamage / 100); // bow interval 1.6s; its player_damage= rides the arrow
	}
	else
	{
		raw = max(0, ecmp_armor) + WG_ResolveOf(ecmp_name);
		if (ecmp_slot == EQUIP_RING1 || ecmp_slot == EQUIP_NECKLACE)
			raw += Jewel_Score(ecmp_name);
	}

	return strcat("^6Gear Score: ^xFAB", ftos(floor(max(0, raw) + 0.5)), "\n"); // purple label, pink value (Jeremy emphasis)
};

string(float atype) EqCmp_TypeName =
{
	if (!atype) return "Unarmed";
	if (atype == 1) return "Slash";
	if (atype == 2) return "Pierce";
	if (atype == 3) return "Bash";
	if (atype == 4) return "Projectile";
	return "Unknown";
};

string(float f, float decimals) EqCmp_Num =
{
	if (decimals)
		return sprintf("%.2f", f);
	return ftos(f);
};

// " (+2)" in green when better, " (-0.20s)" in red when worse, "" when it doesn't change
string(float d, float decimals, float lower_is_better, string unit) EqCmp_Delta =
{
	float good;
	string num;

	if (fabs(d) < 0.005)
		return "";

	good = (d > 0);
	if (lower_is_better)
		good = !good;

	num = EqCmp_Num(d, decimals);
	if (d > 0)
		num = strcat("+", num);

	return strcat(" ", good ? "^2" : "^1", "(", num, unit, ")");
};

// "old -> new" (strcat takes at most 8 arguments: the lines below are built from these pieces)
string(string oldtext, string newtext) EqCmp_Arrow =
{
	return strcat(oldtext, " -> ", newtext);
};

// "^5Label: ^7old -> new (+delta)" + newline
string(string label, float oldv, float newv, float decimals, float lower_is_better, string unit) EqCmp_Line =
{
	string change = EqCmp_Arrow(strcat(EqCmp_Num(oldv, decimals), unit), strcat(EqCmp_Num(newv, decimals), unit));
	return strcat("^5", label, ": ^7", change, EqCmp_Delta(newv - oldv, decimals, lower_is_better, unit), "\n");
};

// "^5Label: ^7a-b -> c-d (+avg delta)" + newline, for damage ranges
string(string label, float omin, float omax, float nmin, float nmax) EqCmp_RangeLine =
{
	string change = EqCmp_Arrow(strcat(ftos(omin), "-", ftos(omax)), strcat(ftos(nmin), "-", ftos(nmax)));
	return strcat("^5", label, ": ^7", change, EqCmp_Delta((nmin + nmax) * 0.5 - (omin + omax) * 0.5, FALSE, FALSE, " avg"), "\n");
};

// What a ring or necklace would change in one slot: cur = what is worn there, other = the ring on the other hand
string(string cur, string other) EqCmp_JewelLines =
{
	string t = "";
	float je, jnew, jold;
	if (other == ecmp_name)
		t = "^1You already wear one: a second adds nothing\n";
	for (je = 1; je <= JEWEL_EFFECTS; je++)
	{
		jnew = (other == ecmp_name) ? 0 : Jewel_Effect(ecmp_name, je);
		jold = Jewel_Effect(cur, je);
		if (jnew > jold)
			t = strcat(t, sprintf("^2+%g%s\n", jnew - jold, Jewel_EffectName(je)));
		if (jnew < jold)
			t = strcat(t, sprintf("^1-%g%s\n", jold - jnew, Jewel_EffectName(je)));
	}
	return (t == "") ? "^8No change\n" : t;
};

// The tooltip block for an item key (the item name without spaces), "" if it isn't equippable
string(string itemkey) EquipCompare_Text =
{
	string t;
	string cur;
	float slot;
	float plevel;

	if (itemkey == "")
		return "";

	EqCmp_Parse(itemkey);
	if (ecmp_slot == EQUIP_NONE)
		return "";

	slot = ecmp_slot;
	if (slot == EQUIP_RING1)
		slot = EqSlot_RingTarget(); // the ring slot "Use" would fill (2026-12-08)
	cur = EqSlot_Item(slot);
	plevel = getstatf(STAT_LEVEL);

	// per-item Gear Score above the comparison (also shown when already equipped)
	t = strcat("\n", ItemGearScore_Text(itemkey), "\n^3If equipped:\n");

	// Both ring slots taken: what it does in either of them
	if (ecmp_slot == EQUIP_RING1)
	{
		string r1 = EqSlot_Item(EQUIP_RING1);
		string r2 = EqSlot_Item(EQUIP_RING2);
		if (r1 != "" && r2 != "" && r1 != ecmp_name && r2 != ecmp_name)
		{
			t = strcat(t, "^8Ring 1, replaces ^7", r1, "\n", EqCmp_JewelLines(r1, r2));
			t = strcat(t, "^8Ring 2, replaces ^7", r2, "\n", EqCmp_JewelLines(r2, r1));
			t = strcat(t, "^8Use puts it on Ring 1, drag it to choose\n");
			if (plevel < ecmp_reqlevel)
				t = strcat(t, "^1Requires level ", ftos(ecmp_reqlevel), " (you are ", ftos(plevel), ")\n");
			return t;
		}
	}

	if (cur == ecmp_name)
		return strcat(t, "^8You already have this equipped\n");

	if (cur == "")
		t = strcat(t, "^8Your ", EqSlot_Name(slot), " slot is empty\n");
	else
		t = strcat(t, "^8Replaces ^7", cur, "\n");

	if (slot == EQUIP_MAINHAND)
	{
		float c_type = getstatf(STAT_ATTACKTYPE);
		float c_min = getstatf(STAT_ATTACKMIN);
		float c_max = getstatf(STAT_ATTACKMAX);
		float c_spd = EqCmp_Speed(c_type, getstatf(STAT_ATTACKSPEED));
		float n_spd = EqCmp_Speed(ecmp_atype, ecmp_speed);
		float hasbow = EqCmp_IsBow(getstats(STAT_OFFHAND));
		float pmin = 0;
		float pmax = 0;
		if (hasbow)
		{
			pmin = getstatf(STAT_PROJ_MIN);
			pmax = getstatf(STAT_PROJ_MAX);
		}

		float c_dps = EqCmp_DPS(c_type, c_min, c_max, c_spd, pmin, pmax, hasbow);
		float n_dps = EqCmp_DPS(ecmp_atype, ecmp_min, ecmp_max, ecmp_speed, pmin, pmax, hasbow);

		t = strcat(t, EqCmp_Line("DPS", c_dps, n_dps, TRUE, FALSE, ""));
		if (c_type != ecmp_atype)
			t = strcat(t, "^5Type: ^7", EqCmp_Arrow(EqCmp_TypeName(c_type), EqCmp_TypeName(ecmp_atype)), "\n");
		t = strcat(t, EqCmp_RangeLine("Damage", c_min, c_max, ecmp_min, ecmp_max));
		t = strcat(t, EqCmp_Line("Speed", c_spd, n_spd, TRUE, TRUE, "s"));
		t = strcat(t, EqCmp_Line("Stamina Use", getstatf(STAT_ATTACKSTAM), ecmp_stamina, FALSE, TRUE, ""));

		if (ecmp_atype == 4)
		{
			if (!hasbow)
				t = strcat(t, "^1Needs a bow in your off hand to shoot\n");
		}
	}
	else if (slot == EQUIP_OFFHAND)
	{
		float c_bow = EqCmp_IsBow(getstats(STAT_OFFHAND));
		float n_bow = EqCmp_IsBow(ecmp_name);
		float c_pmin = 0;
		float c_pmax = 0;
		float n_pmin = 0;
		float n_pmax = 0;
		// only a bow's power counts (the server can leave an old bow's numbers behind after a shield goes on)
		if (c_bow)
		{
			c_pmin = getstatf(STAT_PROJ_MIN);
			c_pmax = getstatf(STAT_PROJ_MAX);
		}
		if (n_bow)
		{
			n_pmin = ecmp_projmin;
			n_pmax = ecmp_projmax;
		}

		t = strcat(t, EqCmp_Line("Block", getstatf(STAT_BLOCKVALUE), ecmp_block, FALSE, FALSE, ""));

		if (c_pmin + c_pmax + n_pmin + n_pmax > 0)
			t = strcat(t, EqCmp_RangeLine("Bow Power", c_pmin, c_pmax, n_pmin, n_pmax));

		// with arrows in the main hand the bow decides the DPS
		float m_type = getstatf(STAT_ATTACKTYPE);
		if (m_type == 4)
		{
			float m_min = getstatf(STAT_ATTACKMIN);
			float m_max = getstatf(STAT_ATTACKMAX);
			float m_spd = getstatf(STAT_ATTACKSPEED);
			t = strcat(t, EqCmp_Line("DPS",
				EqCmp_DPS(m_type, m_min, m_max, m_spd, c_pmin, c_pmax, c_bow),
				EqCmp_DPS(m_type, m_min, m_max, m_spd, n_pmin, n_pmax, n_bow), TRUE, FALSE, ""));
			if (!n_bow)
				t = strcat(t, "^1Your arrows need a bow to shoot\n");
		}
	}
	else
	{
		// Rings and necklaces (2026-12-26): effects instead of armor
		if (slot >= EQUIP_RING1)
		{
			string other = "";
			if (slot == EQUIP_RING1)
				other = EqSlot_Item(EQUIP_RING2);
			if (slot == EQUIP_RING2)
				other = EqSlot_Item(EQUIP_RING1);
			t = strcat(t, EqCmp_JewelLines(cur, other));
			if (plevel < ecmp_reqlevel)
				t = strcat(t, "^1Requires level ", ftos(ecmp_reqlevel), " (you are ", ftos(plevel), ")\n");
			return t;
		}

		float c_arm = EqCmp_SlotArmor(slot);
		float total = EqCmp_TotalArmor();

		t = strcat(t, EqCmp_Line("Armor", c_arm, ecmp_armor, FALSE, FALSE, ""));
		t = strcat(t, EqCmp_Line("Total Armor", total, total - c_arm + ecmp_armor, FALSE, FALSE, ""));
	}

	if (plevel < ecmp_reqlevel)
		t = strcat(t, "^1Requires level ", ftos(ecmp_reqlevel), " (you are ", ftos(plevel), ")\n");

	return t;
};

void(float a, float b) Hotbar_Swap;
void() InvDrag_Reset =
{
	invdrag_from = INVDRAG_NONE;
	invdrag_active = FALSE;
	invdrag_item = "";
	invdrag_slot = EQUIP_NONE;
};

// A mouse press on this action element starts a (possible) drag. Only while a drag screen is drawing.
void(string id, float from, string item, float slot) InvDrag_Check =
{
	if (!invdrag_enabled)
		return;
	if (invdrag_from != INVDRAG_NONE)
		return;
	if (!_cursor_is_mouse_active)
		return; // keyboard "confirm" also holds, but never drags
	if (!sui_click_held())
		return;
	if (sui_hold_index(id) < 0)
		return;

	invdrag_from = from;
	invdrag_active = FALSE;
	invdrag_item = item;
	invdrag_slot = slot;
	invdrag_start = _cursor_click;
};

float(vector pos, vector size) InvDrag_CursorIn =
{
	return is_2dpoint_in_bbox(_cursor_position, pos, size);
};

// The ring slot under the cursor, EQUIP_NONE when it's over neither (2026-12-08)
float() InvDrag_RingSlotUnder =
{
	if (InvDrag_CursorIn(eqslot_pos[EQUIP_RING1], eqslot_size[EQUIP_RING1]))
		return EQUIP_RING1;
	if (InvDrag_CursorIn(eqslot_pos[EQUIP_RING2], eqslot_size[EQUIP_RING2]))
		return EQUIP_RING2;
	return EQUIP_NONE;
};

// The slot a dragged inventory item would go in: its own slot; for a ring the ring slot under the cursor,
// or (over the doll) the one "Use" would fill (2026-12-08). EQUIP_NONE = not equippable.
float() InvDrag_ItemSlot =
{
	float slot = Item_EquipSlot(invdrag_item);
	if (slot == EQUIP_RING1)
	{
		float under = InvDrag_RingSlotUnder();
		if (under != EQUIP_NONE)
			return under;
		return EqSlot_RingTarget();
	}
	return slot;
};

// Is the dragged thing over somewhere it can be dropped? The hotbar takes every drag kind
// (items, equipped slots, spells); the equip targets are inventory-item only, and the inventory
// panel is only a target on the inventory screen: its rect is stale from the last visit anywhere
// else, and must never count there (2026-12-08).
float() InvDrag_OverTarget =
{
	float slot;

	if (Hotbar_SlotUnderCursor() >= 0)
		return TRUE;

	if (invdrag_from == INVDRAG_ITEM)
	{
		slot = InvDrag_ItemSlot();
		if (slot == EQUIP_NONE)
			return FALSE;
		if (InvDrag_CursorIn(eqslot_pos[slot], eqslot_size[slot]))
			return TRUE;
		return InvDrag_CursorIn(eqdoll_pos, eqdoll_size); // anywhere on the doll is fine too
	}
	if (invdrag_from == INVDRAG_SLOT)
	{
		if (getstatf(STAT_MENU) != MENU_INVENTORY)
			return FALSE;
		return InvDrag_CursorIn(invpanel_pos, invpanel_size);
	}
	return FALSE;
};

void(vector pos, vector size, float thick, float alpha) InvDrag_Outline =
{
	drawfill(pos, [size_x, thick], MENU_HIGHLIGHT, alpha, 0);
	drawfill(pos + [0, size_y - thick], [size_x, thick], MENU_HIGHLIGHT, alpha, 0);
	drawfill(pos, [thick, size_y], MENU_HIGHLIGHT, alpha, 0);
	drawfill(pos + [size_x - thick, 0], [thick, size_y], MENU_HIGHLIGHT, alpha, 0);
};

// Once per frame, after the slots and the inventory list: start the drag when the mouse has moved,
// light up where it can go, drop it when the button comes up.
void() InvDrag_Update =
{
	float i;
	float found;
	float slot;
	float pulse;
	float hslot; // hotbar slot under the cursor, if any

	invdrag_seen = framecount;

	if (invdrag_from == INVDRAG_NONE)
		return;

	if (sui_click_held())
	{
		if (!invdrag_active)
		{
			if (vlen(_cursor_position - invdrag_start) >= INVDRAG_START)
			{
				invdrag_active = TRUE;
				// A drag replaces the pick: the Bind button's item / spell no longer waits for a slot.
				// Not at claim time (InvDrag_Check): a plain click must not cancel a pick, and claiming
				// happens on press, before anyone knows whether it becomes a drag.
				Hotbar_CancelPick();
			}
		}

		if (invdrag_active)
		{
			tt_contents = ""; // no item tooltips while carrying something
			pulse = 0.6 + 0.4 * sin(time * 6);

			// The hotbar slot under the cursor, if any: every drag kind can bind there
			hslot = Hotbar_SlotUnderCursor();
			if (hslot >= 0)
			{
				vector hpos = Hotbar_SlotPos(hslot);
				vector hsz = Hotbar_SlotSize();
				drawfill(hpos, hsz, MENU_HIGHLIGHT, 0.35, 0);
				InvDrag_Outline(hpos - '2 2 0', hsz + '4 4 0', 2, pulse);
			}

			if (invdrag_from == INVDRAG_ITEM)
			{
				slot = InvDrag_ItemSlot();
				if (slot != EQUIP_NONE)
				{
					// Fill only over the equip target itself (slot or doll), not over the hotbar:
					// the hotbar slot already has its own fill above
					if (InvDrag_CursorIn(eqslot_pos[slot], eqslot_size[slot]) || InvDrag_CursorIn(eqdoll_pos, eqdoll_size))
						drawfill(eqslot_pos[slot], eqslot_size[slot], MENU_HIGHLIGHT, 0.35, 0);
					if (Item_EquipSlot(invdrag_item) == EQUIP_RING1)
					{
						// a ring fits either ring slot: outline both (2026-12-08)
						InvDrag_Outline(eqslot_pos[EQUIP_RING1] - '2 2 0', eqslot_size[EQUIP_RING1] + '4 4 0', 2, pulse);
						InvDrag_Outline(eqslot_pos[EQUIP_RING2] - '2 2 0', eqslot_size[EQUIP_RING2] + '4 4 0', 2, pulse);
					}
					else
						InvDrag_Outline(eqslot_pos[slot] - '2 2 0', eqslot_size[slot] + '4 4 0', 2, pulse);
					InvDrag_Outline(eqdoll_pos, eqdoll_size, 1, 0.35);
				}
			}
			else if (invdrag_from == INVDRAG_SLOT)
			{
				// The inventory panel is only a target on the inventory screen: its rect is stale
				// from the last visit anywhere else, and must never light up there (2026-12-08)
				if (getstatf(STAT_MENU) == MENU_INVENTORY)
				{
					if (InvDrag_CursorIn(invpanel_pos, invpanel_size))
						drawfill(invpanel_pos, invpanel_size, MENU_HIGHLIGHT, 0.12, 0);
					InvDrag_Outline(invpanel_pos, invpanel_size, 2, pulse);
				}
			}
			// INVDRAG_SPELL: the hotbar is its only target, highlighted above
		}
		return;
	}

	// Button released. A plain click was handled by the row / slot itself.
	if (invdrag_active)
	{
		// The hotbar takes every drag kind, and wins over the equip / inventory targets
		hslot = Hotbar_SlotUnderCursor();
		if (hslot >= 0)
		{
			if (invdrag_from == INVDRAG_HOTBAR)
				Hotbar_Swap(invdrag_slot, hslot);
			else if (invdrag_from == INVDRAG_SPELL)
				Hotbar_Bind(HOTBAR_SPELL, invdrag_item, hslot);
			else
				Hotbar_Bind(HOTBAR_ITEM, invdrag_item, hslot);
			localsound("menu/menu_next.wav");
		}
		else if (InvDrag_OverTarget())
		{
			if (invdrag_from == INVDRAG_ITEM)
			{
				// still carrying it?
				found = FALSE;
				for (i = 0; i < inv_count; i++)
				{
					if (inventory[i] == invdrag_item)
					{
						if (inventory_count[i] > 0)
							found = TRUE;
					}
				}
				if (found)
				{
					// a ring dropped on a ring slot goes in that one (2026-12-08); anything else is "Use"
					slot = EQUIP_NONE;
					if (Item_EquipSlot(invdrag_item) == EQUIP_RING1)
						slot = InvDrag_RingSlotUnder();
					if (slot == EQUIP_RING1)
						sendevent("User_EquipRing", "sf", invdrag_item, 1);
					else if (slot == EQUIP_RING2)
						sendevent("User_EquipRing", "sf", invdrag_item, 2);
					else
						sendevent("UseItem", "s", invdrag_item);
					localsound("menu/menu_next.wav");
				}
			}
			else if (invdrag_from == INVDRAG_SLOT)
			{
				// still wearing it?
				if (EqSlot_Item(invdrag_slot) == invdrag_item)
				{
					EqSlot_Unequip(invdrag_slot);
					localsound("menu/menu_next.wav");
				}
			}
		}
	}

	InvDrag_Reset();
};

// The dragged item's icon under the mouse. Screen coordinates: call after every sui frame is popped,
// after the hotbar so it's drawn over it.
void() InvDrag_Draw =
{
	vector isize;

	if (!invdrag_active)
		return;
	if (invdrag_from == INVDRAG_NONE)
		return;
	if (invdrag_seen < framecount - 1)
		return; // no drag screen is up

	isize = [UI(EQ_SLOT_SIZE), UI(EQ_SLOT_SIZE)] * 1.4;
	drawfill(_cursor_position - isize * 0.5 - '1 1 0', isize + '2 2 0', MENU_BG_DARK, 0.7, 0);
	Icon_Draw(_cursor_position - isize * 0.5, isize, invdrag_item, (invdrag_from == INVDRAG_SPELL));
};

// The slot column, right of the doll box (box = the doll's frame in the current sui frame)
void(vector boxpos, vector boxsz) UI_DrawEquipSlots =
{
	float i;
	float slot;
	string item;
	string id;
	vector spos;
	vector ssize = [UI(EQ_SLOT_SIZE), UI(EQ_SLOT_SIZE)];
	vector ipos;
	vector isize;
	// rows of the first column; the second column (necklace, rings, 2026-12-08) uses the same rows from the top
	float step = (boxsz_y - UI(2)) / EQ_COL1_ROWS;
	float col;
	float row;
	// 7+ slots (boots, shoulders, gloves, 2026-12-07) no longer fit at full size: shrink them to the row height, 1 unit apart
	if (ssize_y > step - UI(1))
		ssize = [step - UI(1), step - UI(1)];
	float hovered;
	vector tpos;
	vector tsize;

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]); // boxpos / boxsz are top-left based

	// the doll is a drop target too
	eqdoll_pos = boxpos;
	eqdoll_size = boxsz;
	sui_transform_box(eqdoll_pos, eqdoll_size);

	for (i = 0; i < EQUIP_SLOTS; i++)
	{
		slot = EqSlot_AtRow(i);
		item = EqSlot_Item(slot);
		id = strcat("eqslot_", ftos(slot));

		col = 0;
		row = i;
		if (i >= EQ_COL1_ROWS)
		{
			col = 1;
			row = i - EQ_COL1_ROWS;
		}
		spos = [boxpos_x + boxsz_x + UI(4) + col * (ssize_x + UI(2)), boxpos_y + UI(1) + row * step + (step - ssize_y) * 0.5];

		sui_action_element(spos, ssize, id, sui_noop);
		hovered = sui_is_hovered(id);

		sui_fill(spos, ssize, MENU_BG_DARK, 0.8, 0);
		sui_border_box(spos, ssize, 1, hovered ? MENU_HIGHLIGHT : MENU_BORDER, hovered ? 0.9 : 0.45, 0);

		if (item != "")
		{
			ipos = spos + [1, 1];
			isize = ssize - [2, 2];
			sui_transform_box(ipos, isize);
			Icon_Draw(ipos, isize, item, FALSE);
		}
		else
		{
			sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
			// 9 slots (gloves, 2026-12-07) are small: a label wider than its slot is drawn smaller, centred the same
			vector eq_lsz = MENU_TEXT_SMALL * UI_TextScale() * 0.62;
			float eq_lh = eq_lsz_y;
			string eq_lbl = strcat("^8", EqSlot_Label(slot));
			float eq_lw = stringwidth(eq_lbl, TRUE, eq_lsz);
			if (eq_lw > ssize_x - UI(3))
				eq_lsz = eq_lsz * ((ssize_x - UI(3)) / eq_lw);
			sui_text(spos + [UI(2), ssize_y * 0.5 - UI(3) + (eq_lh - eq_lsz_y) * 0.5], eq_lsz, eq_lbl, MENU_TEXT_1, 0.8, 0);
		}

		// screen rect for drops
		tpos = spos;
		tsize = ssize;
		sui_transform_box(tpos, tsize);
		eqslot_pos[slot] = tpos;
		eqslot_size[slot] = tsize;

		// tooltip: the item's description + what you can do with the slot
		if (hovered && !invdrag_active)
		{
			string tid = strcat("eqslot/", ftos(slot), "/", item);
			if (tid != tt_cache_id)
			{
				tt_cache_id = tid;
				if (item != "")
				{
					tt_cache = Tooltip_ItemText(string_remove_spaces(item));
					if (tt_cache == "")
						tt_cache = strcat("^2", item, "\n");
					tt_cache = strcat(tt_cache, "\n", ItemGearScore_Text(string_remove_spaces(item)));
					if (EqSlot_CanUnequip(slot))
						tt_cache = strcat(tt_cache, "\n^8Click or drag to your inventory to unequip\n");
				}
				else
					tt_cache = strcat("^5", EqSlot_Name(slot), "\n^8Drag an item here to equip it\n");
			}
			tt_contents = tt_cache;
			tt_clear_finished = time + 0.1;
		}

		// press: maybe a drag (inventory screen); click without dragging: unequip
		if (EqSlot_CanUnequip(slot))
		{
			InvDrag_Check(id, INVDRAG_SLOT, item, slot);
			if (sui_is_clicked(id) && !invdrag_active)
			{
				EqSlot_Unequip(slot);
				localsound("menu/menu_next.wav");
			}
		}
	}
};

// Left column shared by the character (skills), inventory and magic
// screens: header, paper doll with equipment slots, stats. The doll can
// be drag-rotated (Doll_DragUpdate, cl_hud_doll.qc, same behaviour as the
// login preview); doll_drag_enabled is FALSE while a modal dialog is up
// over the window (the Renown confirm), so the model can't be spun
// behind it.
void(float doll_drag_enabled) UI_DrawPlayerSummary =
{
	// Fresh entry (summary not drawn last frame): doll starts facing the
	// camera with the turntable running, like the login preview. Switching
	// between the character/inventory/magic screens draws the summary on
	// consecutive frames, so the angle is kept across those.
	if (doll_summary_seen_frame < framecount - 1)
	{
		Doll_DragResetState();
		Doll_ResetPreviewAngle();
	}
	doll_summary_seen_frame = framecount;

	string name = LOGIN_NAME;
	string gender = getstats(STAT_GENDER);

	float level = getstatf(STAT_LEVEL);
	float exp = getstatf(STAT_EXP);
	float expneed = getstatf(STAT_EXPNEEDED);
	float renown = getstatf(STAT_RENOWN);

	float gold = getstatf(STAT_GOLD);
	float bank = getstatf(STAT_GOLD_BANK);
	float skillpoints = getstatf(STAT_SKILLPOINTS);
	float reapermarks = getstatf(STAT_REAPERMARK);

	string mainhand = getstats(STAT_MAINHAND);
	string offhand = getstats(STAT_OFFHAND);

	float atmin = getstatf(STAT_ATTACKMIN);
	float atmax = getstatf(STAT_ATTACKMAX);
	float atspd = getstatf(STAT_ATTACKSPEED);
	float atype = getstatf(STAT_ATTACKTYPE);

	float projmin = getstatf(STAT_PROJ_MIN);
	float projmax = getstatf(STAT_PROJ_MAX);

	float blocking = getstatf(STAT_BLOCKVALUE);

	// Armor / helmet names were shown on their own lines here until 2026-12-08; the values
	// still feed Total Armor below, so only the names are gone
	float armorval = getstatf(STAT_ARMORVALUE);
	float helmetval = getstatf(STAT_HELMETVALUE);

	// Only the values are read now: the equipment names have no line of their own on this
	// screen since 2026-12-08, but the values still feed Total Armor below
	float greavesval = getstatf(STAT_GREAVESVALUE);
	float capeval = getstatf(STAT_CAPEVALUE);
	float bootsval = getstatf(STAT_BOOTSVALUE);
	float shouldersval = getstatf(STAT_SHOULDERSVALUE);
	float glovesval = getstatf(STAT_GLOVESVALUE);
	float jewelryval = getstatf(STAT_NECKLACEVALUE) + getstatf(STAT_RING1VALUE) + getstatf(STAT_RING2VALUE);

	string spell_selected = getstats(STAT_SPELLEQUIPPED);
	float spmin = getstatf(STAT_SPELLMIN);
	float spmax = getstatf(STAT_SPELLMAX);

	// DPS
	float dps;
	string dps_type;
	Calc_DPS(atmin, atmax, atspd, atype, projmin, projmax,
		getstatf(STAT_SKILL_UNARMED),
		getstatf(STAT_SKILL_SLASH),
		getstatf(STAT_SKILL_PIERCE),
		getstatf(STAT_SKILL_BASH),
		getstatf(STAT_SKILL_ARCHERY),
		dps, dps_type);

	string dpss = sprintf("%.2f", dps);

	// =================
	// HEADER
	// =================
	vector header = [UI_Scale()*3.5, UI_Scale()*5];

	string headertext = strcat("^5Level ", ftos(level), " ^7", gender, " ^1", name);

	// Guild tag and spouse on ONE line under the name: "<Guild> Married to <name>", green then pink
	// (same colours as the name-tag lines, cl_social.qc). The spouse had its own line until
	// 2026-12-08, which pushed the model box down twice and cramped the paper doll.
	// Read from our own player entity (ESF_SOCIAL is networked to everyone, including the owner).
	// Its own line because the left column is only as wide as the model box; on the header line a long
	// guild name ran into the Skills / Inventory panel.
	string subtext = "";
	entity me;
	for (me = world; (me = find(me, classname, "player")); )
	{
		if (me.entnum != player_localentnum)
			continue;
		if (me.guildname != "")
			subtext = strcat("^x8e8<", me.guildname, ">");
		if (me.spouse != "")
		{
			if (subtext != "")
				subtext = strcat(subtext, " ");
			subtext = strcat(subtext, "^xFABMarried to ", me.spouse);
		}
		break;
	}
	float sub_off = (subtext != "") ? UI(10) : 0; // pushes Experience and the model box down
	string exptext = strcat("^5Experience: ^7", ftos(exp), " / ", ftos(expneed));

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	// Shadow
	sui_text(header + [0,1], (MENU_TEXT_MEDIUM - [4, 4]) * UI_TextScale(), headertext, MENU_TEXT_SHADOW, 1, 0);
	sui_text(header + [0, UI_Scale()*14 + sub_off + 1], MENU_TEXT_SMALL * UI_TextScale() * 0.85, exptext, MENU_TEXT_SHADOW, 1, 0);
	if (subtext != "")
		sui_text(header + [0, UI_Scale()*13 + 1], MENU_TEXT_SMALL * UI_TextScale() * 0.9, subtext, MENU_TEXT_SHADOW, 1, 0);

	// Text
	sui_text(header, (MENU_TEXT_MEDIUM - [4, 4]) * UI_TextScale(), headertext, MENU_TEXT_1, 1, 0);
	sui_text(header + [0, UI_Scale()*14 + sub_off], MENU_TEXT_SMALL * UI_TextScale() * 0.85, exptext, MENU_TEXT_2, 1, 0);
	if (subtext != "")
		sui_text(header + [0, UI_Scale()*13], MENU_TEXT_SMALL * UI_TextScale() * 0.9, subtext, MENU_TEXT_1, 1, 0);


	// =================
	// MODEL
	// =================
	
	vector modelpos = [UI(2.5), UI(25)];
	vector modelsz = [UI(125), UI(150)];

	// With a guild tag and/or spouse the box starts lower (room for that one line) but ends in
	// the same place, so the equipment list below doesn't move. The doll stays where it was;
	// there's headroom above it.
	vector boxpos = modelpos + [0, sub_off];
	vector boxsz = modelsz - [0, sub_off];

	sui_border_box(boxpos, boxsz, 2, MENU_BORDER, 0.3, 0);
	sui_fill(boxpos, boxsz, MENU_BG_DARK, 0.75, 0);

	// Drag-to-rotate over the visible doll box, 50deg/s turntable pausing
	// while dragging and for 3s after release (login preview behaviour).
	// Registered BEFORE the equipment slots and the Show Helmet toggle
	// below: SUI hit-tests front-to-back, so those later elements are
	// topmost where they overlap the box (the helmet toggle overlaps its
	// bottom edge) and keep their clicks, hovers and tooltips. A press
	// that starts on a slot, button or inventory item never holds this
	// element, so item drag-and-drop onto the doll is unaffected.
	float doll_turn_rate = Doll_DragUpdate(boxpos, boxsz, "character_doll_drag", doll_drag_enabled, 50);

	Draw_3DPDoll(modelpos - [UI_Scale()*25, 0], doll_turn_rate);

	// =================
	// EQUIPMENT SLOTS (paper doll column, drag and drop)
	// =================
	UI_DrawEquipSlots(boxpos, boxsz);

	// Bright, compact checkbox aligned close to the bottom edge of the paper-doll preview.
	if (me)
	{
		vector helmet_toggle_pos = [UI(4), UI(163)];
		vector helmet_toggle_size = [UI(76), UI(13)];
		sui_push_frame(helmet_toggle_pos, helmet_toggle_size);
		float helmet_hovered = cursor_mode ? sui_is_hovered("helmet_display") : 0;
		vector helmet_box_color = me.helmet_visible ? '1.00 0.78 0.18' : MENU_BUTTON_BORDER;
		sui_fill([0, UI(2)], [UI(9), UI(9)], helmet_box_color, me.helmet_visible ? 1 : 0.9, 0);
		sui_border_box([0, UI(2)], [UI(9), UI(9)], 1, helmet_hovered ? '0.45 0.85 1.00' : MENU_HIGHLIGHT, 1, 0);
		sui_text([UI(13), UI(3)], MENU_TEXT_SMALL * UI_TextScale() * 0.9, "Show Helmet", '1 1 1', 1, 0);
		sui_action_element([0, 0], helmet_toggle_size, "helmet_display", sui_noop);
		sui_pop_frame();
		if (sui_is_clicked("helmet_display") && cl_helmet_toggle_finished <= time)
		{
			cl_helmet_toggle_finished = time + 1;
			sendevent("ToggleHelmetDisplay", "");
			localsound("menu/menu_next.wav");
		}
	}


	// =================
	// INFO
	// =================
	vector info = [UI_Scale()*3, UI_Scale()*20];

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_CENTER]);

	float line_h = 10; // line spacing (UI units)

	#define LINE(str) \
		sui_text(info, MENU_TEXT_SMALL * UI_TextScale(), str, MENU_TEXT_1, 1, 0); \
		info_y += UI_Scale()*line_h;

	// Renown (sv_expsys.qc): how many times the player renown'd. The per-point value
	// is 1 + 0.2*renown. (LINE is two statements, so each branch needs braces or the else has no if.)
	if (renown > 0)
	{
		LINE(strcat("^5Renown: ^7", ftos(renown), " ^8(", sprintf("%.1f", 1 + 0.2 * renown), " per skill point)"))
	}
	else
	{
		LINE(strcat("^5Renown: ^70"))
	}
	LINE(strcat("^5Skill Points: ^7", ftos(skillpoints)))
	LINE(strcat("^5Gold: ^7", ftos(gold), "^8 Bank: ", ftos(bank)))

	info_y += UI_Scale()*2;

	//
	// Equipment: only Main Hand / Off Hand get their own lines. The rest (armor, helmet, shoulders,
	// greaves, cape, gloves, boots, necklace, rings) has no line here since 2026-12-08; their values
	// still feed Total Armor below, and the equipment itself is still shown and unequipped in the
	// paper doll slots next to the character.
	//
	line_h = 8.2;
	LINE(strcat("^5Main Hand: ^7", mainhand, " (^8", ftos(atmin), "-", ftos(atmax), "^7)"))
	LINE(strcat("    ^1DPS: ^7", dpss, " (^8", dps_type, "^7)"))
	LINE(strcat("^5Off Hand: ^7", offhand, " (^2+", ftos(blocking), "^7)"))
	LINE("");
	LINE(strcat("^5Total Armor: ^7", ftos(armorval + helmetval + greavesval + capeval + bootsval + shouldersval + glovesval + jewelryval)))
	LINE(strcat("^6Gear Score: ^xFAB", ftos(GearScore()))) // purple label, pink value, matches item tooltips
	line_h = 10;

	// 1 unit gaps instead of 5 keep the block compact; the blank line adds space
	// between Gear Score and Magic Spell while Reaper Marks stays inside the window.
	info_y += UI_Scale()*1;

	LINE("");
	LINE(strcat("^5Magic Spell: ^7", spell_selected, " (^8", ftos(spmin), "-", ftos(spmax), "^7)"))

	info_y += UI_Scale()*1;

	LINE("");
	LINE(strcat("^1Reaper Marks: ^7", ftos(reapermarks)))

	#undef LINE
};

//
// Skills Screen
//

// Renown confirm dialog (User_SkillsScreen): TRUE while the "are you sure?" box is open
float renown_confirm;
float logout_clicked_time; // Log Out debounce: button disabled 2s after a click (spam guard)

// Same look as my_button, but dimmed and not clickable (like the guild bank / NPC versions)
void(vector pos, vector size, string text) HUD_DisabledButton =
{
	sui_push_frame(pos, size);
	sui_fill([0, 0], size, MENU_BUTTON, 0.3, 0);
	sui_border_box([0, 0], size, 1, MENU_TEXT_2, 0.25, 0);
	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_text([0, 0], MENU_TEXT_SMALL, text, MENU_TEXT_2, 0.6, 0);
	sui_pop_frame();
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
};

void() User_SkillsScreen =
{
	float hp = getstatf(STAT_HEALTH);
	float skillpoints = getstatf(STAT_SKILLPOINTS);
	float atbonfire = getstatf(STAT_BONFIRE);
	float sp_focus = FALSE; // a "+" button already took the controller's start position
	float level = getstatf(STAT_LEVEL);
	float renown = getstatf(STAT_RENOWN);

	if (hp <= 0)
		return;

	// =========================================================
	// BACKDROP
	// =========================================================
	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	// Drag and drop (UI_DrawEquipSlots / InvDrag_*): the paper-doll slots can be dragged to the
	// hotbar from here too. A drag left over from the last time the screen was open is dropped.
	if (invdrag_seen < framecount - 1)
		InvDrag_Reset();
	invdrag_enabled = !renown_confirm; // modal: no drags behind the confirm

	// =========================================================
	// MAIN WINDOW
	// =========================================================
	vector pos = [0, 0];
	vector size = [UI(450), UI(325)];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	UI_DrawPlayerSummary(!renown_confirm); // no doll drag behind the Renown confirm dialog

	// =========================================================
	// SKILLS PANEL
	// =========================================================

	vector panel = [UI(75), 0];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(panel, [UI_Scale() * 250, UI_Scale() * 300]);

	sui_fill([0, 0], [UI_Scale() * 250, UI_Scale() * 300], MENU_BG, 0.75, 0);
	sui_border_box([0, 0], [UI_Scale() * 250, UI_Scale() * 300], 2, MENU_BORDER, 0.3, 0);

	// =========================================================
	// TITLE
	// =========================================================

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

	vector title_off = [UI_Scale() * 1, UI_Scale() * -12];

	sui_text(title_off + [0, UI_Scale() * 1], (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Skills", MENU_TEXT_SHADOW, 1, 0);
	sui_text(title_off, (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Skills", MENU_TEXT_1, 1, 0);

	// =========================================================
	// SKILL LIST
	// =========================================================

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	vector row = [UI(5), UI(2)];

	float i;
	float MAX_SKILLS = 24;

	for (i = 0; i < MAX_SKILLS; i++)
	{
		string sname = SkillName(i);
		float sval = SkillValue(i);
		string sval_str;

		if (i > 17)
			sval_str = sprintf("%.1f", sval);
		else
			sval_str = ftos(sval);

		float is_passive = (i > 17);
		string col;

		if (is_passive)
			col = "^8";
		else
			col = "^5";

		sui_text(row, (MENU_TEXT_SMALL + [1,1]) * UI_TextScale(), strcat(col, sname, ": ^7", sval_str), MENU_TEXT_1, 1, 0);

		// =====================================================
		// SPEND SKILL POINT BUTTON
		// =====================================================

		if (!renown_confirm && atbonfire && skillpoints > 0 && !is_passive) // modal: SUI clicks hit every overlapping element, a dim alone blocks nothing
		{
			sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

			vector btn_size = [UI(25), UI(10)];
			if (!sp_focus)
			{
				sp_focus = TRUE;
				sui_set_default_kb_focus(strcat("sp_", ftos(i))); // the controller starts here
			}
			if (my_button(strcat("sp_", ftos(i)), row - [UI(8), UI(1)], btn_size, "+", strcat("^3", sname)))
			{
				localsound("menu/btn_generic.wav");
				sendevent("User_AddSkillPoint", "f", i);
			}

			// Restore left alignment for the next row
			sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		}

		// =====================================================
		// GAP BEFORE PASSIVE SKILLS
		// =====================================================

		if (i == 17)
			row_y += UI(12);

		row_y += UI(11);
	}

	// =====================================================
	// RENOWN BUTTON (bottom of the skills panel)
	// The skill list ends around UI(245) and the panel is UI(300) tall, so there
	// is room for one button here. It is always visible; below level 100 it is
	// dimmed and not clickable, and it becomes a live button at level 100.
	// =====================================================

	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		vector renown_btn_size = [UI(90), UI(16)];
		vector renown_btn_pos = [(UI(250) - renown_btn_size_x) * 0.5, UI(272)];
		if (level >= RENOWN_MIN_LEVEL && !renown_confirm)
		{
			if (my_button("renown", renown_btn_pos, renown_btn_size, "^3Renown", "Start over stronger: level and skills reset, Renown +1"))
			{
				localsound("menu/btn_generic.wav");
				renown_confirm = TRUE;
				sui_focus("renown_no"); // controller: on the safe button
			}
		}
		else
		{
			HUD_DisabledButton(renown_btn_pos, renown_btn_size, "Renown");
		}
	}

	// Drag and drop: highlight targets, drop on release (screen coordinates)
	InvDrag_Update();

	// =========================================================
	// CLOSE BUTTON
	// =========================================================

	sui_pop_frame();

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	if (!renown_confirm && my_button("close", [0, 0], [UI(15), UI(15)], "X", ""))
	{
		renown_confirm = FALSE; // don't reopen the dialog if the screen is opened again
		sendevent("ShutDownMenus", "");
	}

	// =========================================================
	// RENOWN CONFIRM DIALOG (over the whole character window)
	// =========================================================

	if (renown_confirm)
	{
		// Short lines on purpose: at MENU_TEXT_SMALL each character is ~8 units
		// wide, so a 320-wide box fits ~37 characters per line.
		vector rsize = [UI(320), UI(145)];
		vector rpos = [(UI(450) - rsize_x) * 0.5, (UI(325) - rsize_y) * 0.5];
		float new_renown = renown + 1;

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_fill([0, 0], [UI(450), UI(325)], '0 0 0', 0.4, 0);
		sui_fill(rpos, rsize, MENU_BG_DARK, 0.95, 0);
		sui_border_box(rpos, rsize, 1, MENU_BORDER, 0.6, 0);

		sui_text(rpos + [UI(10), UI(10)], MENU_TEXT_MEDIUM * UI_TextScale(), "^1Renown?", MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(30)], MENU_TEXT_SMALL * UI_TextScale(), "Level and skills return to 0.", MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(42)], MENU_TEXT_SMALL * UI_TextScale(), "Job skills are kept:", MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(54)], MENU_TEXT_SMALL * UI_TextScale(), "(Mining, Wood, Fishing, Cooking, Smithing,", MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(64)], MENU_TEXT_SMALL * UI_TextScale(), " Herbalism)", MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(74)], MENU_TEXT_SMALL * UI_TextScale(), sprintf("Renown becomes %g.", new_renown), MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(85)], MENU_TEXT_SMALL * UI_TextScale(), sprintf("Each point is now worth %.1f.", 1 + 0.2 * new_renown), MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(97)], MENU_TEXT_SMALL * UI_TextScale(), sprintf("Experience +%g%% from now on.", min(50, 10 * new_renown)), MENU_TEXT_1, 1, 0);
		sui_text(rpos + [UI(10), UI(108)], MENU_TEXT_SMALL * UI_TextScale(), "^1This can't be undone.", MENU_TEXT_1, 1, 0);

		if (my_button("renown_yes", rpos + [UI(60), UI(112)], [UI(80), UI(18)], "^2Confirm", ""))
		{
			renown_confirm = FALSE;
			sendevent("User_Renown", "");
		}
		if (my_button("renown_no", rpos + [UI(180), UI(112)], [UI(80), UI(18)], "Cancel", ""))
			renown_confirm = FALSE;
	}

	sui_frame_9slice([0, 0], size, UI(36));

	// Log Out to character select, under the character window (moved off the
	// HUD 2026-12-15 at Jeremy's request; no hover text). The character is
	// saved server-side; Disconnect (full) stays in the System menu and on
	// the select screen.
	// Drawn AFTER the ornate frame and below it: the frame art extends
	// ~UI(47) past the window's bottom edge (to ~UI(372) in window
	// coords), so a button at UI(333) drawn before the frame was buried
	// under the bottom chevron. UI(378) clears the frame and still sits
	// above the hotbar at base 800x600 (button ends UI(394) of the
	// window, hotbar panel top is ~UI(412) in the same coords).
	if (!renown_confirm && getstatf(STAT_LOGGEDIN))
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		// Combat safeguard + spam guard, mirrored server-side: greyed while
		// in combat (bonfire always safe) and for 2s after a click.
		if ((getstatf(STAT_INCOMBAT) && !atbonfire) || time < logout_clicked_time + 2)
			HUD_DisabledButton([UI(180), UI(378)], [UI(90), UI(16)], "Log Out");
		else if (my_button("button_logout", [UI(180), UI(378)], [UI(90), UI(16)], "Log Out", ""))
		{
			LOGIN_PASSWORD = "";
			logout_clicked_time = time;
			sendevent("LogoutToSelect", "");
			localsound("menu/btn_login.wav");
		}
	}

	sui_pop_frame();

	invdrag_enabled = FALSE; // drags only live while one of the three screens is drawing
};

//
// Icon rows of the inventory and magic lists (icons: cl_icons.qc)
//

#define LIST_ICON_ROW 20     // row height, UI units
#define LIST_ICON_SIZE 18    // icon square, left of the name
#define LIST_ICON_TEXT_X 24  // the name starts right of the icon
#define LIST_ICON_BTN_Y 5    // the name and the buttons (10 high) are centred in the row

// Icon box at the left of a list row. The current frame must be aligned top left (SUI_ALIGN_START).
void(vector row, string name, float is_spell) List_DrawIcon =
{
	vector ipos = row + [UI(2), UI(1)];
	vector isize = [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)];

	sui_fill(ipos, isize, MENU_BG_DARK, 0.7, 0);
	sui_border_box(ipos, isize, 1, MENU_BORDER, 0.4, 0);

	vector spos = ipos + [1, 1];
	vector ssize = isize - [2, 2];
	sui_transform_box(spos, ssize); // to screen coordinates
	Icon_Draw(spos, ssize, name, is_spell);
};

//
// Magic Screen
//

void() User_MagicScreen =
{
	float hp = getstatf(STAT_HEALTH);
	if (hp <= 0)
		return;

	// =========================================================
	// BACKDROP
	// =========================================================

	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	// Drag and drop (UI_DrawEquipSlots / InvDrag_*): the paper-doll slots and the spell rows can
	// be dragged to the hotbar from here too. A drag left over from the last time the screen was
	// open is dropped.
	if (invdrag_seen < framecount - 1)
		InvDrag_Reset();
	invdrag_enabled = TRUE;

	// =========================================================
	// MAIN WINDOW
	// =========================================================

	vector pos = [0, 0];
	vector size = [UI(450), UI(325)];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	UI_DrawPlayerSummary(TRUE);

	// =========================================================
	// MAGIC PANEL
	// =========================================================

	vector panel = [UI(75), 0];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(panel, [UI_Scale() * 250, UI_Scale() * 300]);

	sui_fill([0, 0], [UI_Scale() * 250, UI_Scale() * 300], MENU_BG, 0.75, 0);
	sui_border_box([0, 0], [UI_Scale() * 250, UI_Scale() * 300], 2, MENU_BORDER, 0.3, 0);

	// =========================================================
	// TITLE
	// =========================================================

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

	vector title_off = [UI_Scale() * 1, UI_Scale() * -12];
	sui_text(title_off + [0, UI_Scale() * 1], (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Magic", MENU_TEXT_SHADOW, 1, 0);
	sui_text(title_off, (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Magic", MENU_TEXT_1, 1, 0);

	// =========================================================
	// SCROLLABLE SPELL LIST
	// =========================================================

	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	vector list_pos = [UI(5), UI(0)];
	vector list_size = [UI(250), UI(300)];
	vector spell_size = [UI(250), UI(LIST_ICON_ROW)];

	sui_list_view_begin("magic_scroll", list_pos, list_size, spell_size, spell_count, magic_scroll_offset, [UI(4), UI(4)]);

	vector row;
	float list_index;
	while ((list_index = sui_list_item(row)) >= 0)
	{
		string s = spell[list_index];

		if (!s)
			continue;

		string desc = strcat("desc/", string_remove_spaces(s));
		string btn  = strcat("spell_", ftos(list_index));

		// =====================================================
		// ICON (cl_icons.qc) + SPELL NAME + TOOLTIP
		// =====================================================

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

		// Drag handle: the icon and name part of the row (not the buttons). Registered before the
		// icon / tooltip so the tooltip still gets the hover; a press on either starts a possible
		// drag. Drop on a hotbar slot to bind the spell (InvDrag_*, same as the inventory rows).
		string drag_id = strcat("spellrow_", ftos(list_index));
		sui_action_element(row, [spell_size_x - UI(130), UI(LIST_ICON_ROW)], drag_id, sui_noop);
		InvDrag_Check(drag_id, INVDRAG_SPELL, s, EQUIP_NONE);

		List_DrawIcon(row, s, TRUE);

		// The icon is a tooltip hover area too: sui_tooltip only registers the name text
		// rect, so hovering the icon showed nothing. Same id as the name, so the same
		// tooltip text (and its cache) is shared; the two rects don't overlap, so only
		// one of them is ever the topmost hover.
		sui_action_element(row + [UI(2), UI(1)], [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)], desc, sui_noop);

		float w = stringwidth(s, 1);
		sui_tooltip(desc, row + [UI(LIST_ICON_TEXT_X), UI(LIST_ICON_BTN_Y)], [w + 2, UI(10)], strcat("^5", s));

		// =====================================================
		// EQUIP BUTTON
		// =====================================================

		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

		vector btn_size = [UI(32), UI(10)];
		if (list_index == 0)
			sui_set_default_kb_focus(btn); // the controller starts here
		my_button(btn, row + [-UI(8), UI(LIST_ICON_BTN_Y)], btn_size, "Equip", "") ? sendevent("EquipSpell", "s", s) : 0;

		// Hotbar: pick this spell, then a slot (cl_hotbar.qc). Yellow while it waits for the slot.
		string bind_btn = strcat("spellbind_", ftos(list_index));
		string bind_label = Hotbar_IsPicking(HOTBAR_SPELL, s) ? "^3Bind" : "Bind";
		if (my_button(bind_btn, row + [-UI(50), UI(LIST_ICON_BTN_Y)], btn_size, bind_label, ""))
			Hotbar_TogglePick(HOTBAR_SPELL, s);
	}

	sui_list_view_end();

	// Drag and drop: highlight targets, drop on release (screen coordinates)
	InvDrag_Update();

	// =========================================================
	// CLOSE BUTTON
	// =========================================================

	sui_pop_frame();

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	my_button("close", [0, 0], [UI(15), UI(15)], "X", "") ? sendevent("ShutDownMenus", "") : 0;

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();

	invdrag_enabled = FALSE; // drags only live while one of the three screens is drawing
};

//
// Inventory Screen
//

void() User_InventoryScreen =
{
	float hp = getstatf(STAT_HEALTH);
	if (hp <= 0)
		return;

	// =========================================================
	// BACKDROP
	// =========================================================

	vector scrsz = [g_width, g_height];
	drawfill('0 0', scrsz, '0 0 0', 0.65);

	// Drag and drop (UI_DrawEquipSlots / InvDrag_*): this screen starts inventory-row and
	// equipped-slot drags. A drag left over from the last time the screen was open is dropped.
	if (invdrag_seen < framecount - 1)
		InvDrag_Reset();
	invdrag_enabled = TRUE;

	// =========================================================
	// MAIN WINDOW
	// =========================================================

	vector pos = [0, 0];
	vector size = [UI(450), UI(325)];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(pos, size);

	sui_fill([0, 0], size, MENU_BG, 0.75, 0);

	UI_DrawPlayerSummary(TRUE);

	// =========================================================
	// INVENTORY PANEL
	// =========================================================
	vector panel = [UI(75), 0];

	sui_set_align([SUI_ALIGN_CENTER, SUI_ALIGN_CENTER]);
	sui_push_frame(panel, [UI_Scale() * 250, UI_Scale() * 300]);

	sui_fill([0, 0], [UI_Scale() * 250, UI_Scale() * 300], MENU_BG, 0.75, 0);
	sui_border_box([0, 0], [UI_Scale() * 250, UI_Scale() * 300], 2, MENU_BORDER, 0.3, 0);

	// screen rect: drop an equipped slot here to unequip it
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
	invpanel_pos = [0, 0];
	invpanel_size = [UI(250), UI(300)];
	sui_transform_box(invpanel_pos, invpanel_size);

	// =========================================================
	// TITLE
	// =========================================================

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);

	vector title_off = [UI_Scale() * 1, UI_Scale() * - 12];

	sui_text(title_off + [0, UI_Scale() * 1], (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Inventory", MENU_TEXT_SHADOW, 1, 0);
	sui_text(title_off, (MENU_TEXT_MEDIUM - [2,2]) * UI_TextScale(), "^2Inventory", MENU_TEXT_1, 1, 0);

	// =========================================================
	// BUILD COMPACT INVENTORY LIST
	// =========================================================

	string inv_items[256];
	float inv_amounts[256];

	float item_count = 0;
	float i;

	for (i = 0; i < inv_count; i++)
	{
		if (inventory_count[i] <= 0)
			continue;

		inv_items[item_count] = inventory[i];
		inv_amounts[item_count] = inventory_count[i];

		item_count++;
	}

	// =========================================================
	// SCROLLABLE INVENTORY LIST
	// =========================================================
	
	sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

	vector list_pos = [UI(5), UI(0)];
	vector list_size = [UI(250), UI(300)];
	vector item_size = [UI(250), UI(LIST_ICON_ROW)];

	sui_list_view_begin("inventory_scroll", list_pos, list_size, item_size, item_count, inventory_scroll_offset, [UI(4), UI(4)]);

	vector row;
	float list_index;

	while ((list_index = sui_list_item(row)) >= 0)
	{
		string item = inv_items[list_index];

		string use_btn  = strcat("u_", item);
		string drop_btn = strcat("d_", item);

		string desc = strcat("desc/", string_remove_spaces(item));
		string label = strcat("^5", item, " ^7[^2", ftos(inv_amounts[list_index]), "^7]");
		if (item == "Health Potion" || item == "Mana Potion") // how many fit (potion shards, sv_shards.qc)
			label = sprintf("^5%s ^7[^2%g^7/%g]", item, inv_amounts[list_index], Potion_Cap(getstatf(STAT_SHARDS)));
		else if (Herb_PotionId(item))
			label = sprintf("^5%s ^7[^2%g^7/%g]", item, inv_amounts[list_index], HERB_CARRY);

		// =====================================================
		// ICON (cl_icons.qc) + ITEM NAME + TOOLTIP
		// =====================================================

		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);

		// Drag handle: the icon and name part of the row (not the buttons). Registered before the
		// tooltip so the tooltip still gets the hover; a press on either starts a possible drag.
		string drag_id = strcat("invrow_", item);
		sui_action_element(row, [item_size_x - UI(130), UI(LIST_ICON_ROW)], drag_id, sui_noop);
		InvDrag_Check(drag_id, INVDRAG_ITEM, item, EQUIP_NONE);

		List_DrawIcon(row, item, FALSE);

		// The icon is a tooltip hover area too: sui_tooltip only registers the name text
		// rect, so hovering the icon showed nothing. Same id as the name, so the same
		// tooltip text (and its cache) is shared; the two rects don't overlap, so only
		// one of them is ever the topmost hover. The drag handle (registered above) still
		// starts drags from the icon: InvDrag_Check uses sui_hold_index, not topmost.
		sui_action_element(row + [UI(2), UI(1)], [UI(LIST_ICON_SIZE), UI(LIST_ICON_SIZE)], desc, sui_noop);

		float w = stringwidth(item, 1);
		sui_tooltip(desc, row + [UI(LIST_ICON_TEXT_X), UI(LIST_ICON_BTN_Y)], [w + 2, UI(10)], label);

		// =====================================================
		// BUTTONS
		// =====================================================

		sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
		vector btn_size = [UI(32), UI(10)];

		if (list_index == 0)
			sui_set_default_kb_focus(use_btn); // the controller starts here
		my_button(use_btn, row + [-UI(8), UI(LIST_ICON_BTN_Y)], btn_size, "Use", "") ? sendevent("UseItem", "s", item) : 0;
		my_button(drop_btn, row + [-UI(50), UI(LIST_ICON_BTN_Y)], btn_size, "Drop", "") ? sendevent("DropItem", "s", item) : 0;

		// Hotbar: pick this item, then a slot (cl_hotbar.qc). Yellow while it waits for the slot.
		string bind_btn = strcat("b_", item);
		string bind_label = Hotbar_IsPicking(HOTBAR_ITEM, item) ? "^3Bind" : "Bind";
		if (my_button(bind_btn, row + [-UI(92), UI(LIST_ICON_BTN_Y)], btn_size, bind_label, ""))
			Hotbar_TogglePick(HOTBAR_ITEM, item);
	}

	sui_list_view_end();

	// Drag and drop: highlight targets, drop on release (screen coordinates)
	InvDrag_Update();

	// =========================================================
	// CLOSE BUTTON
	// =========================================================

	sui_pop_frame();

	sui_set_align([SUI_ALIGN_END, SUI_ALIGN_START]);
	my_button("close", [0, 0], [UI(15), UI(15)], "X", "" ) ? sendevent("ShutDownMenus", "") : 0;

	sui_frame_9slice([0, 0], size, UI(36));
	sui_pop_frame();

	invdrag_enabled = FALSE; // drags only live while one of the three screens is drawing
};
