//Various globals that are used in this FTEQW example are defined here, they are not used by the engine itself

#pragma warning disable Q302
#pragma warning disable F302

vector cursor_pos; /* Current mouse cursor position, updated in csqc_inputevent */
float g_width, g_height; /* Globals for screen width and height */

//Menu stuff
float in_menu; //what menu are we in
float time_in_menu;

// for keybinding
float active_bind_index;
float menu_click_held;

const float MENU_NONE = 0;
const float MENU_MAIN = 1;
const float MENU_JOIN = 2;
const float MENU_SETTINGS = 4;
const float MENU_BUY = 8;
const float MENU_HOST = 16;
const float MENU_PREGAME = 32;
const float MENU_POSTGAME = 64;

float in_input_box;
float input_cursor;

vector campos;
vector camang;

entity localplayer;

vector() readvector =
{
	vector r = '0 0 0';
	r_x = readcoord();
	r_y = readcoord();
	r_z = readcoord();
	return r;
};

// Monster attack clip restarts
.float attack_seq;
.float attack_restart;

// Local attack prediction: a swing only counts once the server has started it
.float attack_confirm_base;  // server melee_finished when the attack was sent
.float attack_confirm_until; // drop the predicted swing if the server hasn't started it by then
.float attack_confirmed;

// Other players' attack clips
.float seen_melee_finished; // last melee_finished seen, a change means a new attack
.float attack_cycle;        // length of that attack, the clip is played over it
