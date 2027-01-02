// Skin / hair colour (2026-12-15), eye colour (2026-12-26), hair style (2026-12-27).
//
// The look is three palette indexes on the player (.skintone, .haircolor, .eyecolor; the palette is in enums.qc, index 0 =
// natural = the painted texture) and a hair style with the beard or make-up in it (.hairstyle, HAIRSTYLE_* and FACE_PACK in enums.qc). They are chosen on the character creation screen (CSEv_CreateCharacter_ssffff in
// sv_saveload.qc validates them) and can be changed later at a barber: an NPC with the map key "type" "3".
// The barber asks gold (cvar sv_barber_price, default 50, 0 = free).
//
// Saved in the .chr as SKIN_TONE / HAIR_COLOR / EYE_COLOR / HAIR_STYLE (sv_saveload.qc), sent to every client with ESF_SOCIAL (Player_SendFlags),
// drawn by glsl/tremor_body.glsl through .glowmod on the client (cl_appearance.qc).

float barber_cvar_ready;

// gold the barber charges for one change
float() Barber_Price =
{
	if (!barber_cvar_ready)
	{
		Cvar_EnsureDefault("sv_barber_price", "50"); // sv_main.qc
		barber_cvar_ready = TRUE;
	}
	float p = floor(cvar("sv_barber_price"));
	if (p < 0)
		p = 0;
	return p;
};

// Is this player standing at a barber with the dialogue / barber window open?
float(entity player, float menu_wanted) Barber_Access =
{
	if (player.classname != "player" || !player.loggedin || player.health <= 0 || player.deadflag == DEAD_DEAD)
		return FALSE;
	if (player.menu != menu_wanted)
		return FALSE;
	if (!NPC_PlayerNear(player)) // sv_npc.qc: the NPC the player last talked to, within NPC_USE_RANGE
		return FALSE;
	if (player.npc_last_talk.type != 3)
		return FALSE;
	return TRUE;
};

void(entity player) Barber_SendInfo =
{
	if (!Net_IsClient(player)) // sv_customdefs.qc
		return;
	player.barber_quoted = Barber_Price(); // apply charges the quoted price
	msg_entity = player;
	WriteByte(MSG_MULTICAST, SVC_CGAMEPACKET);
	WriteByte(MSG_MULTICAST, CSQC_BARBER_INFO);
	WriteFloat(MSG_MULTICAST, player.barber_quoted);
	multicast('0 0 0', MULTICAST_ONE_R);
};

// "Barber" button in the NPC dialogue
void() CSEv_PlayerShowBarber =
{
	if (self.barber_ui_next > time)
		return;
	self.barber_ui_next = time + 0.5;
	if (!Barber_Access(self, MENU_DIALOGUE))
		return;
	Client_PlaySound(self, "menu/menu_next.wav");
	Barber_SendInfo(self);
	self.menu = MENU_BARBER;
};

// "Back" in the barber window
void() CSEv_PlayerBarberBack =
{
	// Back must always escape the window, even if pushed out of barber range
	if (self.menu != MENU_BARBER)
		return;
	Client_PlaySound(self, "menu/menu_next.wav");
	self.menu = MENU_DIALOGUE;
};

// "Apply": the new look. Gold is only taken together with the change.
void(float skin, float hair, float eyes, float style) CSEv_BarberApply_ffff =
{
	if (self.menu != MENU_BARBER)
		return;
	if (!Barber_Access(self, MENU_BARBER))
	{
		sprint(self, PRINT_HIGH, "You need to be at the barber.\n");
		self.menu = MENU_OFF;
		return;
	}
	if (self.barber_next > time) // flood limit (each apply is a full character save)
		return;
	self.barber_next = time + 2;

	if (!Appearance_Valid(skin, hair, eyes) || !Appearance_StyleValid(style)) // a client can send anything
		return;
	if (skin == self.skintone && hair == self.haircolor && eyes == self.eyecolor && style == self.hairstyle)
	{
		sprint(self, PRINT_HIGH, "That is how you look already.\n");
		return;
	}

	float price = self.barber_quoted; // the price shown when the window opened
	if (self.gold < price)
	{
		sprint(self, PRINT_HIGH, "Not enough ^3gold^7!\n");
		return;
	}

	self.gold -= price;
	self.skintone = skin;
	self.haircolor = hair;
	self.eyecolor = eyes;
	self.hairstyle = style;
	CSEv_Player_SaveChar(self, 1); // gold and look are saved together (sv_saveload.qc)

	if (price > 0)
		EventLog(self, strcat("Appearance changed! ^1-^3", ftos(price), "g"));
	else
		EventLog(self, "Appearance changed!");
	Client_PlaySound(self, "menu/menu_buysell.wav");
	self.menu = MENU_DIALOGUE; // back to the barber's dialogue
};
