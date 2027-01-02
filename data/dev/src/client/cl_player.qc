void() Camera_IdleOrbit;
void() Compass_Draw;
void() Coords_Draw;
void() Player_Animate;
void() OtherPlayer_Anistate;
void() Skeleton_Animate;
void() CSQC_DayNight_Update;
void() Player_Think;
void() FootstepThink;

.float attack_released;
.float anim_attacking;
.float attack_finished;
.float respawn_finished;

string nightskybox = "night";
string dayskybox = "";
const float TIME_DAWN = 0;
const float TIME_DAY = 1;
const float TIME_DUSK = 2;
const float TIME_NIGHT = 3;

//
// Lantern light and flame (2026-12-03 optimization pass)
//
// The light used to be the first part of the "lantern" particle effect (haze.cfg, lighttime 0.1). A particle
// light has no key, so every pointparticles call (one per lantern per frame) made a NEW light that lived 0.1s:
// about 6 overlapping lights per lantern at 60 fps, 14 at 144 fps. Each one is a full extra lighting pass over
// everything within 250 units, and the engine's light pool is a fixed size, so a handful of lanterns filled it
// and lights started stealing each other's slots. It also made lanterns brighter at higher frame rates.
//
// Now:
// - one dynamiclight_add per lantern per frame (no stacking, so brightness doesn't depend on fps). Its colour
//   is scaled by tremor_lantern_brightness, since a single light is dimmer than the old stack.
// - your own lantern always lights. Other players' lanterns light only within tremor_lantern_lightdist, and
//   only the nearest tremor_lantern_maxlights of them (Lantern_SelectLights). A light fades in/out over
//   ~0.25s when it's picked or dropped, and fades over the last LANTERN_LIGHT_FADEBAND units of distance.
// - the flame particles are skipped for lanterns past tremor_lantern_partdist, past the network fade edge,
//   or well behind the camera. They live 0.01-0.15s, so skipping them off-screen isn't visible.
// - the particle effect number is looked up once in CSQC_Init, not with a string lookup every frame.
//

float PART_LANTERN; // particleeffectnum("lantern"), set in CSQC_Init

var float autocvar_tremor_lantern_maxlights = 8;     // other players' lantern lights at once (nearest first). 0 = only yours, -1 = no limit
var float autocvar_tremor_lantern_lightdist = 1200;  // other players' lanterns further than this give no light. 0 = no limit
var float autocvar_tremor_lantern_partdist = 1500;   // lanterns further than this draw no flame particles. 0 = no limit
var float autocvar_tremor_lantern_brightness = 3;    // colour multiplier for the lantern light

#define LANTERN_LIGHT_RADIUS 250
#define LANTERN_LIGHT_RGB '0.7 0.5 0.3'
#define LANTERN_LIGHT_FADEBAND 200   // distance fade at the edge of tremor_lantern_lightdist
#define LANTERN_LIGHT_FADERATE 4     // 1 / seconds to fade in or out when picked or dropped
#define LANTERN_BEHIND_CAMERA 256    // flame particles skipped this far behind the view plane (third person margin)

.float lantern_lit;       // TRUE while this player's lantern is drawn (set in Skeleton_ObjectDraw)
.float lantern_pick;      // TRUE if Lantern_SelectLights picked it to give light this frame
.float lantern_lightfrac; // 0..1, eased toward lantern_pick
.float lantern_dist2;     // squared distance to the local player, this frame
.float lantern_inrange;   // within tremor_lantern_lightdist this frame

vector lantern_viewfwd;   // view forward, for the behind-the-camera test (Lantern_SelectLights)

// Once per frame, before addentities: decide which lanterns give light (they're drawn from the player predraw).
void() Lantern_SelectLights =
{
	float maxl = autocvar_tremor_lantern_maxlights;
	float maxd = autocvar_tremor_lantern_lightdist;
	entity e;
	float candidates = 0;

	// view forward from view_angles without makevectors, so v_forward etc. aren't touched
	float p = view_angles_x * (M_PI / 180);
	float y = view_angles_y * (M_PI / 180);
	lantern_viewfwd = [cos(p) * cos(y), cos(p) * sin(y), -sin(p)];

	for (e = world; (e = findfloat(e, lantern_lit, TRUE));)
	{
		e.lantern_pick = FALSE;

		if (e.entnum == player_localentnum)
		{
			e.lantern_pick = TRUE; // your own lantern always lights, and doesn't count toward the limit
			continue;
		}

		vector d = e.origin - vPlayerOrigin;
		e.lantern_dist2 = d * d;
		e.lantern_inrange = (maxd <= 0 || e.lantern_dist2 <= maxd * maxd);

		if (e.lantern_inrange)
			candidates++;
	}

	if (!candidates || !maxl)
		return;

	if (maxl < 0 || candidates <= maxl)
	{
		// everything in range fits
		for (e = world; (e = findfloat(e, lantern_lit, TRUE));)
			if (e.lantern_inrange)
				e.lantern_pick = TRUE;
		return;
	}

	// more lanterns than lights: pick the nearest maxl (maxl passes, fine for the counts involved)
	for (float k = 0; k < maxl; k++)
	{
		entity best = world;
		float bestd = 0;

		for (e = world; (e = findfloat(e, lantern_lit, TRUE));)
		{
			if (e.lantern_pick || !e.lantern_inrange)
				continue;
			if (!best || e.lantern_dist2 < bestd)
			{
				best = e;
				bestd = e.lantern_dist2;
			}
		}

		if (!best)
			break;
		best.lantern_pick = TRUE;
	}
};

// Light and flame for one lantern at org. self = the player carrying it.
void(vector org) Lantern_Draw =
{
	float islocal = (self.entnum == player_localentnum);
	float dist = sqrt(self.lantern_dist2); // only used for other players

	// light: ease toward picked / not picked, so lights don't pop when the nearest set changes
	float target = self.lantern_pick ? 1 : 0;
	if (self.lantern_lightfrac < target)
		self.lantern_lightfrac = min(target, self.lantern_lightfrac + frametime * LANTERN_LIGHT_FADERATE);
	else if (self.lantern_lightfrac > target)
		self.lantern_lightfrac = max(target, self.lantern_lightfrac - frametime * LANTERN_LIGHT_FADERATE);

	float lev = self.lantern_lightfrac;
	if (!islocal)
	{
		lev *= self.net_fade;

		float maxd = autocvar_tremor_lantern_lightdist;
		if (maxd > 0)
			lev *= bound(0, (maxd - dist) / LANTERN_LIGHT_FADEBAND, 1);
	}

	if (lev > 0.02)
	{
		GroundLight_Add(org, LANTERN_LIGHT_RADIUS, LANTERN_LIGHT_RGB * (autocvar_tremor_lantern_brightness * lev), islocal ? 0 : dist); // grass and stones (cl_customdefs.qc)
		dynamiclight_add(org, LANTERN_LIGHT_RADIUS, LANTERN_LIGHT_RGB * (autocvar_tremor_lantern_brightness * lev), 0, "", PFLAGS_NOSHADOW);
	}

	// flame particles
	if (!islocal)
	{
		if (self.net_fade <= 0)
			return; // past the network culling edge, the lantern model isn't drawn either

		float pd = autocvar_tremor_lantern_partdist;
		if (pd > 0 && dist > pd)
			return;
	}

	if ((org - vPlayerOrigin) * lantern_viewfwd < -LANTERN_BEHIND_CAMERA)
		return; // behind the camera

	pointparticles(PART_LANTERN, org, [0, 0, 0]);
};

//
// Player skeleton attach objects
//

// Gear lighting (2026-12-08): an attachment is lit exactly like the body that wears it. Day / night
// (CSQC_DayNight_Update) only writes abslight when the light level moves by 3 or more, so a piece spawned
// in the steady part of the day (or in a dungeon) kept plain engine lighting until the next change and
// looked brighter or darker than the body. Copying the body's light mode bits (MLS_ABSLIGHT = 7) and
// abslight every frame keeps them identical. Client side only: two float copies per piece, nothing networked.
// Runs before Player_HoverApply, which raises the copied value for a hovered player (see Hover_ApplyTo).
void(entity att, entity body) Attach_MatchLight =
{
	if (!att)
		return;
	att.drawflags = (att.drawflags & ~7) | (body.drawflags & 7);
	att.abslight = body.abslight;
	// The engine puts a dark patch under every model: body, armor, helmet, boots, weapon ... nine on top of each other made a black hole
	// under your feet (2026-12-29). Only the body has one now. With "full" lighting the pieces do cast real shadows.
	if (autocvar_tremor_lighting == "simple")
		att.renderflags |= RF_NOSHADOW;
	else
		att.renderflags &= ~RF_NOSHADOW;
};

// Players at night in the open (2026-12-28): the world's night light (30 of 255) left them as black cut-outs. A lantern lights the ground
// ahead, not the back the camera looks at, so whoever carries a lit one gets some of its glow; you yourself never sink below NIGHT_SELF.
#define NIGHT_SELF 62
#define NIGHT_LANTERN 100
float dn_abslight; // cl_daynight.qc
float dn_was_hmp;
void() Player_NightLight =
{
	float least = 0;
	if (!dn_was_hmp || !self.worldlight)
		return;
	if (self.entnum == player_localentnum)
		least = NIGHT_SELF;
	if (self.effects & EF_BRIGHTLIGHT)
		least = NIGHT_LANTERN;
	self.abslight = max(dn_abslight, least);
};

void() Skeleton_ObjectDraw =
{
	string gender = "Male"; // from the body model, not STAT_GENDER (that is the local player's own)
	if (modelnameforindex(self.modelindex) == "models/player_f.glb")
		gender = "Female";

	// skin / hair colour: the body shader reads the palette indexes from .glowmod (glsl/tremor_body.glsl).
	// Nothing else uses glowmod on a player (the body has no emissive texture); monsters keep the default 1 1 1.
	if (self.classname == "player")
		self.glowmod = Appearance_Glowmod(self.skintone, self.haircolor, self.eyecolor + Vamp_EyeFlag(self)); // + pale, Nightborn (cl_vampire.qc)
	else
		self.glowmod = '1 1 1'; // reused slot / NPC on a player body: never inherit a player's tint

	// First time (or new model): start from Idle. Anim_Pose() then creates the skeleton object.
	if (self.modelindex && self.ablend_model != self.modelindex)
	{
		self.frame = frameforname(self.modelindex, "Idle");
		self.frame1time = 0;
		self.anim_state = ANIM_IDLE;
	}

	// build the skeleton, cross-fading between clips (cl_anim.qc)
	if (self.classname == "player")
	{
		Anim_PosePlayer(self); // legs and upper body can play separate clips, and swimming (sets .swim_on)
		Anim_Orthonormalize(self); // undo matrix-lerp axis shrink before turn/lean/IK/tags
		if (!self.swim_on)
			Anim_TurnInPlace(self); // standing: legs stay planted and shuffle round when turning
	}
	else
	{
		Anim_Pose(self);
		Anim_Orthonormalize(self);
	}
	Skeleton_Animate();  // dodge rotation on top
	if (self.classname == "player")
	{
		Anim_SwimTilt(self); // the body points where it swims, and eases out of that after leaving the water
		if (!self.swim_on)
		{
			Maul_Bend(self);
			Anim_Lean(self); // bend the spine with the look pitch
			Anim_FootIK(self); // feet on the real ground (slopes), hips down to let them reach
			if (!Is_Emote(self.anistate) && !self.mount) // empty hands
				Anim_TwoHands(self); // left hand on the haft of a maul (cl_anim.qc)
			Anim_HeadTrack(self); // look at nearby players, monsters, NPCs and allies
		}
	}
	else
		Maul_Bend(self); // monsters with a maul

	// draw lantern
	if (self.effects & EF_BRIGHTLIGHT)
	{
		self.lantern_lit = TRUE; // Lantern_SelectLights

		if (!self.lantern_vfx)
		{
			self.lantern_vfx = spawn();
			self.lantern_vfx.owner = self;
			self.lantern_vfx.drawmask = MASK_VIEWMODEL;
			self.lantern_vfx.worldlight = TRUE;
			setmodel(self.lantern_vfx, "models/lantern.glb");
		}
		else
		{
			vector org = gettaginfo(self, gettagindex(self, "mixamorig:RightUpLeg"));
			if (gender == "Male") // offset relative to the bone
				vector offset = '24 -26 0';
			else
				offset = '16 -18 0';

			// local offset into world space
			org += v_forward * offset_x;
			org += v_right   * offset_y;
			org += v_up      * offset_z;
			self.lantern_vfx.origin = org;

			// fix angles
			vector ang = vectoangles(v_forward, v_up);
			ang_z += (-1 * ang_z); // flip
			self.lantern_vfx.angles = ang;

			Lantern_Draw(org); // light + flame particles
		}
	}
	else
	{
		self.lantern_lit = FALSE;
		self.lantern_pick = FALSE;
		self.lantern_lightfrac = 0; // fades in again next time it's lit

		if (self.lantern_vfx)
		{
			remove(self.lantern_vfx);
			self.lantern_vfx = world;
		}
	}

	//
	// draw weapon
	//

	if (self.main_hand != "" && self.main_hand != "Unarmed")
	{
		if (!self.weapon_vfx)
		{
			self.weapon_vfx = spawn();
			self.weapon_vfx.owner = self;
			self.weapon_vfx.drawmask = MASK_VIEWMODEL;
			self.weapon_vfx.worldlight = TRUE;
		}
		else
		{
			//
			// Models to draw
			//
			string lname = string_tolower(self.main_hand); // case insensitivity

			if (!self.bonfire)
			{
				// Misc
				if (self.main_hand == "Hatchet")
					setmodel(self.weapon_vfx, "models/hatchet0.glb");
				if (self.main_hand == "Mining Pick")
					setmodel(self.weapon_vfx, "models/pick0.glb");
				if (self.main_hand == "Fishing Rod")
					setmodel(self.weapon_vfx, "models/fishrod.glb");

				// Swords
				if (self.main_hand == "Broken Sword")
					setmodel(self.weapon_vfx, "models/sword0.glb");
				if (self.main_hand == "Short Sword" || self.main_hand == "Iron Sword" || self.main_hand == "Steel Sword" || self.main_hand == "Mithril Sword" || self.main_hand == "Sunstone Sword" || self.main_hand == "Drowned Sword" || self.main_hand == "Sunless Sword" || self.main_hand == "Titan Sword" || self.main_hand == "Aether Sword" || self.main_hand == "Harrow Sword" || self.main_hand == "Nightsteel Sword" || self.main_hand == "Bloodforged Sword" || self.main_hand == "Minute Hand" || self.main_hand == "Cinderfang Sword" || self.main_hand == "Ascendant Sword")
					setmodel(self.weapon_vfx, Gear_HandModel(self.main_hand, "sword", "models/sword1.glb"));

				// Daggers
				if (self.main_hand == "Rusty Dagger" || self.main_hand == "Iron Dagger" || self.main_hand == "Steel Dagger" || self.main_hand == "Mithril Dagger" || self.main_hand == "Sunstone Dagger" || self.main_hand == "Drowned Dagger" || self.main_hand == "Sunless Dagger" || self.main_hand == "Titan Dagger" || self.main_hand == "Aether Dagger" || self.main_hand == "Harrow Dagger" || self.main_hand == "Nightsteel Dagger" || self.main_hand == "Bloodforged Dagger" || self.main_hand == "Mircalla Dagger" || self.main_hand == "Ascendant Dagger")
					setmodel(self.weapon_vfx, Gear_HandModel(self.main_hand, "dagger", "models/dagger0.glb"));

				// Whips: coiled in the hand, only the handle while it swings (cl_whip.qc draws the lash)
				if (Is_Whip(self.main_hand))
					setmodel(self.weapon_vfx, Whip_Model(self));

				if (Is_Maul(self.main_hand))
					setmodel(self.weapon_vfx, Gear_HandModel(self.main_hand, "maul", "models/maul0.glb"));
				self.weapon_vfx.colormod = Gear_Tint(self.main_hand);

				// Clubs
				if (self.main_hand == "Wood Club")
					setmodel(self.weapon_vfx, "models/club0.glb");

				// Arrows
				float is_arrow = (strstrofs(lname, "arrow", 0) != -1);
				if (is_arrow) // check if this is an arrow-type item
				{
					// prevent player model intrusion
					if (self.entnum == player_localentnum)
					{
						if (!camera_mode && thirdcam_dist < 30) // First-person mode
						{
							// In first-person: use world layer, hide model from camera
							self.weapon_vfx.drawmask = MASK_ENGINE;
							self.weapon_vfx.renderflags |= RF_EXTERNALMODEL;
						}
						else // Third-person mode
						{
							if (camera_gdist > 24) // Normal distance: show armor
							{
								self.weapon_vfx.drawmask = MASK_ENGINE;
								self.weapon_vfx.renderflags &= ~RF_EXTERNALMODEL;
							}
							else // Too close: completely hide armor
							{
								self.weapon_vfx.drawmask = 0; // <- hide entity
								self.weapon_vfx.renderflags &= ~RF_EXTERNALMODEL;
							}
						}
					}

					setmodel(self.weapon_vfx, "models/quiver.glb");
				}
				else
					self.weapon_vfx.renderflags &= ~RF_EXTERNALMODEL;
				
				// Show arrow in hand before firing
				float duration = frameduration(self.modelindex, self.frame);
				if (self.frame == frameforname(self.modelindex, "Archery") && self.frame1time <= duration * 0.5)
				{
					if (!self.arrow_vfx)
					{
						self.arrow_vfx = spawn();
						self.arrow_vfx.owner = self;
						self.arrow_vfx.drawmask = MASK_VIEWMODEL;
					}
					setmodel(self.arrow_vfx, "models/arrow2.glb");

					vector arrow_org = gettaginfo(self, gettagindex(self, "mixamorig:RightHand"));
					vector arrow_offset = '0 0 0';

					// local offset into world space
					arrow_org += v_forward * arrow_offset_x;
					arrow_org += v_right   * arrow_offset_y;
					arrow_org += v_up      * arrow_offset_z;
					self.arrow_vfx.origin = arrow_org;

					// angles
					vector arrow_ang = vectoangles(v_forward, v_up);
					self.arrow_vfx.angles = arrow_ang;
				}
				else if (self.arrow_vfx)
				{
					remove(self.arrow_vfx);
					self.arrow_vfx = world;
				}
			}
			else
				setmodel(self.weapon_vfx, __NULL__);
			//
			//
			//

			if (is_arrow) // check if this is an arrow-type item
				org = gettaginfo(self, gettagindex(self, "mixamorig:Spine1"));			
			else
				org = gettaginfo(self, gettagindex(self, "mixamorig:RightHand"));
			offset = '0 0 0';  // offset relative to the bone
			if (gender == "Female")
				offset = '0 10 0';

			// local offset into world space
			org += v_forward * offset_x;
			org += v_right   * offset_y;
			org += v_up      * offset_z;
			self.weapon_vfx.origin = org;

			// angles
			ang = vectoangles(v_forward, v_up);
			self.weapon_vfx.angles = ang;
			
			// Stealth causes objects to alpha, same with monsters running back to their spawn point
			if (self.crouch || self.ai_mode == AI_RUNBACK)
			{
				self.weapon_vfx.effects = self.effects;
				self.weapon_vfx.alpha = self.alpha;
			}
			else
				self.weapon_vfx.effects = 0;
		}
	}
	else if (self.weapon_vfx)
	{
		remove(self.weapon_vfx);
		self.weapon_vfx = world;
	}

	//
	// draw offhand
	//

	if (self.off_hand != "" && self.off_hand != "Empty")
	{
		if (!self.offhand_vfx)
		{
			self.offhand_vfx = spawn();
			self.offhand_vfx.owner = self;
			self.offhand_vfx.drawmask = MASK_VIEWMODEL;
			self.offhand_vfx.worldlight = TRUE;
		}
		else
		{
			//
			// Models to draw
			//

			if (!self.bonfire)
			{
				// Shields
				if (self.off_hand == "Broken Buckler")
					setmodel(self.offhand_vfx, "models/shield0.glb");
				if (self.off_hand == "Flimsy Buckler" || self.off_hand == "Iron Shield" || self.off_hand == "Steel Shield" || self.off_hand == "Mithril Shield" || self.off_hand == "Sunstone Shield" || self.off_hand == "Drowned Shield" || self.off_hand == "Sunless Shield" || self.off_hand == "Titan Shield" || self.off_hand == "Aether Shield" || self.off_hand == "Harrow Shield" || self.off_hand == "Nightsteel Shield" || self.off_hand == "Bloodforged Shield" || self.off_hand == "Stakewall Shield" || self.off_hand == "Ascendant Shield")
					setmodel(self.offhand_vfx, Gear_HandModel(self.off_hand, "shield", "models/shield1.glb"));

				// Bows
				if (self.off_hand == "Short Bow" || self.off_hand == "Long Bow" || self.off_hand == "Mithril Bow" || self.off_hand == "Sunstone Bow" || self.off_hand == "Titan Bow" || self.off_hand == "Aether Bow" || self.off_hand == "Harrow Bow" || self.off_hand == "Nightsteel Bow" || self.off_hand == "Bloodforged Bow" || self.off_hand == "Starfall Bow" || self.off_hand == "Ascendant Bow")
					setmodel(self.offhand_vfx, Gear_HandModel(self.off_hand, "bow", "models/bow0.glb"));
				self.offhand_vfx.colormod = Gear_Tint(self.off_hand);
			}
			else
				setmodel(self.offhand_vfx, __NULL__);
			//
			//
			//

			org = gettaginfo(self, gettagindex(self, "mixamorig:LeftHand"));
			offset = '0 0 0';  // offset relative to the bone

			// local offset into world space
			org += v_forward * offset_x;
			org += v_right   * offset_y;
			org += v_up      * offset_z;

			self.offhand_vfx.origin = org;

			// angles
			ang = vectoangles(v_forward, v_up);
			self.offhand_vfx.angles = ang;

			// Stealth causes objects to alpha, same with monsters running back to their spawn point
			if (self.crouch || self.ai_mode == AI_RUNBACK)
			{
				self.offhand_vfx.effects = self.effects;
				self.offhand_vfx.alpha = self.alpha;
			}
			else
				self.offhand_vfx.effects = 0;
		}
	}
	else if (self.offhand_vfx)
	{
		remove(self.offhand_vfx);
		self.offhand_vfx = world;
	}

	//
	// draw armor
	//

	if (self.armorname != "" && self.armorname != "Plain Clothes")
	{
		if (!self.armor_vfx)
		{
			self.armor_vfx = spawn();
			self.armor_vfx.owner = self;
			self.armor_vfx.worldlight = TRUE;
			self.armor_vfx.drawmask = MASK_ENGINE; // visible for other players, the local player block below overrides this
		}

		// Skinned to our skeleton (see Armor_Pose): same origin and angles as the body, posed by its bones
		if (!Armor_Pose(self.armor_vfx, self, Armor_SkinnedModel(self.armorname, self.modelindex), self.armorname))
			self.armor_vfx.drawmask = 0; // no armor model for this body, or no skeleton yet
		else if (self.entnum == player_localentnum) // prevent player model intrusion
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				// In first-person: use world layer, hide model from camera
				self.armor_vfx.drawmask = MASK_ENGINE;
				self.armor_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else // Third-person mode
			{
				if (camera_gdist > 24) // Normal distance: show armor
				{

					self.armor_vfx.drawmask = MASK_ENGINE;
					self.armor_vfx.renderflags &= ~RF_EXTERNALMODEL;
				}
				else // Too close: completely hide armor
				{
					self.armor_vfx.drawmask = 0; // <- hide entity
					self.armor_vfx.renderflags &= ~RF_EXTERNALMODEL;
				}
			}
		}
		else
			self.armor_vfx.drawmask = MASK_ENGINE;

		// Stealth causes objects to alpha, same with monsters running back to their spawn point
		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.armor_vfx.effects = self.effects;
			self.armor_vfx.alpha = self.alpha;
		}
		else
			self.armor_vfx.effects = 0;
	}
	else if (self.armor_vfx)
	{
		self.armor_vfx.skeletonindex = 0; // our own skeleton object (Armor_Pose), not the armor's to delete

		remove(self.armor_vfx);
		self.armor_vfx = world;
	}

	//
	// draw greaves (2026-12-07): skinned like the armor
	//

	if (self.greavesname != "" && self.greavesname != "None") // monsters don't send greaves, "" means none
	{
		if (!self.greaves_vfx)
		{
			self.greaves_vfx = spawn();
			self.greaves_vfx.owner = self;
			self.greaves_vfx.worldlight = TRUE;
			self.greaves_vfx.drawmask = MASK_ENGINE;
		}

		if (!Armor_Pose(self.greaves_vfx, self, Greaves_SkinnedModel(self.greavesname, self.modelindex), self.greavesname))
			self.greaves_vfx.drawmask = 0; // no greaves model for this body, or no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.greaves_vfx.drawmask = MASK_ENGINE;
				self.greaves_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.greaves_vfx.drawmask = MASK_ENGINE;
				self.greaves_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.greaves_vfx.drawmask = 0;
				self.greaves_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.greaves_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.greaves_vfx.effects = self.effects;
			self.greaves_vfx.alpha = self.alpha;
		}
		else
			self.greaves_vfx.effects = 0;
	}
	else if (self.greaves_vfx)
	{
		self.greaves_vfx.skeletonindex = 0; // the wearer's skeleton object, not ours to delete

		remove(self.greaves_vfx);
		self.greaves_vfx = world;
	}

	//
	// draw boots (2026-12-07): skinned like the armor and greaves
	//

	if (self.bootsname != "" && self.bootsname != "None") // monsters don't send boots, "" means none
	{
		if (!self.boots_vfx)
		{
			self.boots_vfx = spawn();
			self.boots_vfx.owner = self;
			self.boots_vfx.worldlight = TRUE;
			self.boots_vfx.drawmask = MASK_ENGINE;
		}

		if (!Armor_Pose(self.boots_vfx, self, Boots_SkinnedModel(self.bootsname, self.modelindex), self.bootsname))
			self.boots_vfx.drawmask = 0; // no boots model for this body, or no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.boots_vfx.drawmask = MASK_ENGINE;
				self.boots_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.boots_vfx.drawmask = MASK_ENGINE;
				self.boots_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.boots_vfx.drawmask = 0;
				self.boots_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.boots_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.boots_vfx.effects = self.effects;
			self.boots_vfx.alpha = self.alpha;
		}
		else
			self.boots_vfx.effects = 0;
	}
	else if (self.boots_vfx)
	{
		self.boots_vfx.skeletonindex = 0; // the wearer's skeleton object, not ours to delete

		remove(self.boots_vfx);
		self.boots_vfx = world;
	}

	//
	// draw shoulders (2026-12-07): skinned like the armor, greaves and boots
	//

	if (self.shouldersname != "" && self.shouldersname != "None") // monsters don't send shoulders, "" means none
	{
		if (!self.shoulders_vfx)
		{
			self.shoulders_vfx = spawn();
			self.shoulders_vfx.owner = self;
			self.shoulders_vfx.worldlight = TRUE;
			self.shoulders_vfx.drawmask = MASK_ENGINE;
		}

		if (!Armor_Pose(self.shoulders_vfx, self, Shoulders_SkinnedModel(self.shouldersname, self.modelindex), self.shouldersname))
			self.shoulders_vfx.drawmask = 0; // no shoulders model for this body, or no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.shoulders_vfx.drawmask = MASK_ENGINE;
				self.shoulders_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.shoulders_vfx.drawmask = MASK_ENGINE;
				self.shoulders_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.shoulders_vfx.drawmask = 0;
				self.shoulders_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.shoulders_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.shoulders_vfx.effects = self.effects;
			self.shoulders_vfx.alpha = self.alpha;
		}
		else
			self.shoulders_vfx.effects = 0;
	}
	else if (self.shoulders_vfx)
	{
		self.shoulders_vfx.skeletonindex = 0; // the wearer's skeleton object, not ours to delete

		remove(self.shoulders_vfx);
		self.shoulders_vfx = world;
	}

	//
	// draw gloves (2026-12-07): skinned like the armor, greaves, boots and shoulders
	//

	if (self.glovesname != "" && self.glovesname != "None") // monsters don't send gloves, "" means none
	{
		if (!self.gloves_vfx)
		{
			self.gloves_vfx = spawn();
			self.gloves_vfx.owner = self;
			self.gloves_vfx.worldlight = TRUE;
			self.gloves_vfx.drawmask = MASK_ENGINE;
		}

		if (!Armor_Pose(self.gloves_vfx, self, Gloves_SkinnedModel(self.glovesname, self.modelindex), self.glovesname))
			self.gloves_vfx.drawmask = 0; // no gloves model for this body, or no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.gloves_vfx.drawmask = MASK_ENGINE;
				self.gloves_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.gloves_vfx.drawmask = MASK_ENGINE;
				self.gloves_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.gloves_vfx.drawmask = 0;
				self.gloves_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.gloves_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.gloves_vfx.effects = self.effects;
			self.gloves_vfx.alpha = self.alpha;
		}
		else
			self.gloves_vfx.effects = 0;
	}
	else if (self.gloves_vfx)
	{
		self.gloves_vfx.skeletonindex = 0; // the wearer's skeleton object, not ours to delete

		remove(self.gloves_vfx);
		self.gloves_vfx = world;
	}
	
	//
	// Blink (2026-12-08): an eyelid patch over the painted eyes for a moment (Blink_Stage, cl_customdefs.qc),
	// skinned to our skeleton like the armor. The entity is kept between blinks, hidden.
	//

	float blink = 0;
	string eyelids = "";
	if (frametoname(self.modelindex, self.frame) != "Death") // the dead don't blink
	if (self.entnum == player_localentnum || self.net_fade > 0) // others: only while drawn
	if (self.entnum == player_localentnum || autocvar_tremor_blink_dist <= 0 || vlen(self.origin - vPlayerOrigin) <= autocvar_tremor_blink_dist)
		blink = Blink_Stage(self);
	if (blink)
		eyelids = Eyelids_Model(self.modelindex, blink); // "" for models without eyelids (monsters...)

	if (eyelids != "")
	{
		if (!self.eyelid_vfx)
		{
			self.eyelid_vfx = spawn();
			self.eyelid_vfx.owner = self;
			self.eyelid_vfx.worldlight = TRUE;
			self.eyelid_vfx.drawmask = MASK_ENGINE;
		}

		self.eyelid_vfx.glowmod = self.glowmod; // the lids are skin: same recolour as the face they cover
		if (!Armor_Pose(self.eyelid_vfx, self, eyelids, ""))
			self.eyelid_vfx.drawmask = 0; // no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.eyelid_vfx.drawmask = MASK_ENGINE;
				self.eyelid_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.eyelid_vfx.drawmask = MASK_ENGINE;
				self.eyelid_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.eyelid_vfx.drawmask = 0;
				self.eyelid_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.eyelid_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.eyelid_vfx.effects = self.effects;
			self.eyelid_vfx.alpha = self.alpha;
		}
		else
			self.eyelid_vfx.effects = 0;
	}
	else if (self.eyelid_vfx)
		self.eyelid_vfx.drawmask = 0; // eyes open

	//
	// Hair (2026-12-27): its own model on the wearer's skeleton, same rules as the armor. A helmet hides all of it or all
	// but what hangs out below (Appearance_HairModel, enums.qc)
	//

	string hair_mdl = Hair_SkinnedModel(self.modelindex, (self.classname == "player") ? self.hairstyle : HAIRSTYLE_CLASSIC, self.helmet_visible ? self.helmetname : "");

	if (hair_mdl != "")
	{
		if (!self.hair_vfx)
		{
			self.hair_vfx = spawn();
			self.hair_vfx.owner = self;
			self.hair_vfx.worldlight = TRUE;
			self.hair_vfx.drawmask = MASK_ENGINE;
		}

		self.hair_vfx.glowmod = self.glowmod; // hair colour
		if (!Armor_Pose(self.hair_vfx, self, hair_mdl, ""))
			self.hair_vfx.drawmask = 0; // no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.hair_vfx.drawmask = MASK_ENGINE;
				self.hair_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.hair_vfx.drawmask = MASK_ENGINE;
				self.hair_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.hair_vfx.drawmask = 0;
				self.hair_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.hair_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.hair_vfx.effects = self.effects;
			self.hair_vfx.alpha = self.alpha;
		}
		else
			self.hair_vfx.effects = 0;
	}
	else if (self.hair_vfx)
		self.hair_vfx.drawmask = 0; // bald, or all under the helmet

	// beard or make-up: the same
	string face_mdl = Face_SkinnedModel(self.modelindex, (self.classname == "player") ? self.hairstyle : 0, self.helmet_visible ? self.helmetname : "");

	if (face_mdl != "")
	{
		if (!self.face_vfx)
		{
			self.face_vfx = spawn();
			self.face_vfx.owner = self;
			self.face_vfx.worldlight = TRUE;
			self.face_vfx.drawmask = MASK_ENGINE;
		}

		self.face_vfx.glowmod = self.glowmod; // skin and hair colour
		if (!Armor_Pose(self.face_vfx, self, face_mdl, ""))
			self.face_vfx.drawmask = 0; // no skeleton yet
		else if (self.entnum == player_localentnum) // same rules as the armor
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.face_vfx.drawmask = MASK_ENGINE;
				self.face_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.face_vfx.drawmask = MASK_ENGINE;
				self.face_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.face_vfx.drawmask = 0;
				self.face_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.face_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.face_vfx.effects = self.effects;
			self.face_vfx.alpha = self.alpha;
		}
		else
			self.face_vfx.effects = 0;
	}
	else if (self.face_vfx)
		self.face_vfx.drawmask = 0; // bare

	//
	// Draw helmet
	//

	if (self.helmet_visible && self.helmetname != "None" && self.helmetname != "") // monsters don't send a helmet, "" means none
	{
		if (!self.helmet_vfx)
		{
			self.helmet_vfx = spawn();
			self.helmet_vfx.owner = self;
			self.helmet_vfx.worldlight = TRUE;
			self.helmet_vfx.drawmask = MASK_ENGINE; // visible for other players, the local player block below overrides this
		}
		else
		{
			org = gettaginfo(self, gettagindex(self, "mixamorig:Head"));
			offset = '0 0 0';  // offset relative to the bone

			//
			// Models to draw
			//

			if (Helmet_ModelPath(self.helmetname) != "")
			{
				setmodel(self.helmet_vfx, Helmet_GearModel(self.helmetname, gender == "Female"));
				self.helmet_vfx.colormod = Gear_Tint(self.helmetname);
				self.helmet_vfx.scale = 1;
				if (gender == "Female")
				{
					if (self.helmetname == "Bandit Hood")
					{
						self.helmet_vfx.scale = 0.935;
						offset = '0.95 0 -2.5';  // offset relative to the bone
					}
					else
						offset = '0.3 0 -0.3'; // tier helmets are sized for both heads
				}
			}
			else
				setmodel(self.helmet_vfx, __NULL__);
		}

		// local offset into world space
		org += v_forward * offset_x;
		org += v_right   * offset_y;
		org += v_up      * offset_z;

		self.helmet_vfx.origin = org;

		// angles
		ang = vectoangles(v_forward, v_up);
		self.helmet_vfx.angles = ang;

		// cloth (2026-12-07): the hood's mantle and point, in the head bone's axes (still in v_forward ...)
		if (self.helmetname == "Bandit Hood")
			Cloth_HoodUpdate(self.helmet_vfx, org, v_forward, v_right, v_up, self.helmet_vfx.scale, CLOTH_F_WIND);
		else if (self.helmet_vfx.cloth_slot)
			Cloth_Release(self.helmet_vfx); // rigid tier helmet: no cloth skeleton

		// prevent player model intrusion
		if (self.entnum == player_localentnum)
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				// In first-person: use world layer, hide model from camera
				self.helmet_vfx.drawmask = MASK_ENGINE;
				self.helmet_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else // Third-person mode
			{
				if (camera_gdist > 24) // Normal distance: show helmet
				{

					self.helmet_vfx.drawmask = MASK_ENGINE;
					self.helmet_vfx.renderflags &= ~RF_EXTERNALMODEL;
				}
				else // Too close: completely hide helmet
				{
					self.helmet_vfx.drawmask = 0; // <- hide entity
					self.helmet_vfx.renderflags &= ~RF_EXTERNALMODEL;
				}
			}
		}

		// Stealth causes objects to alpha, same with monsters running back to their spawn point
		if (self.crouch || self.ai_mode == AI_RUNBACK)
		{
			self.helmet_vfx.effects = self.effects;
			self.helmet_vfx.alpha = self.alpha;
		}
		else
			self.helmet_vfx.effects = 0;
	}
	else if (self.helmet_vfx)
	{
		Cloth_Release(self.helmet_vfx); // its own skeleton object (cl_cloth.qc) and cloth pool slot

		remove(self.helmet_vfx);
		self.helmet_vfx = world;
	}

	//
	// cape (2026-12-07): a cloth simulated model with its own skeleton object (cl_cloth.qc), drawn where the
	// wearer is. Same first / third person rules as the armor.
	//

	string cape_mdl = (self.capename != "" && self.capename != "None") ? Cape_Model(self.capename) : ""; // monsters send no cape
	if (cape_mdl != "")
	{
		if (!self.cape_vfx)
		{
			self.cape_vfx = spawn();
			self.cape_vfx.owner = self;
			self.cape_vfx.worldlight = TRUE;
			self.cape_vfx.drawmask = MASK_ENGINE;
		}
		if (self.cape_vfx.model != cape_mdl)
			setmodel(self.cape_vfx, cape_mdl);

		self.cape_vfx.colormod = Gear_Tint(self.capename);
		Cloth_CapeUpdate(self.cape_vfx, self, CLOTH_F_WIND);

		if (self.entnum == player_localentnum)
		{
			if (!camera_mode && thirdcam_dist < 30) // First-person mode
			{
				self.cape_vfx.drawmask = MASK_ENGINE;
				self.cape_vfx.renderflags |= RF_EXTERNALMODEL;
			}
			else if (camera_gdist > 24) // Third-person, normal distance
			{
				self.cape_vfx.drawmask = MASK_ENGINE;
				self.cape_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
			else // Too close
			{
				self.cape_vfx.drawmask = 0;
				self.cape_vfx.renderflags &= ~RF_EXTERNALMODEL;
			}
		}
		else
			self.cape_vfx.drawmask = MASK_ENGINE;

		if (self.crouch || self.ai_mode == AI_RUNBACK)
			self.cape_vfx.effects = self.effects;
		else
			self.cape_vfx.effects = 0;
	}
	else if (self.cape_vfx)
	{
		Cloth_Release(self.cape_vfx);
		remove(self.cape_vfx);
		self.cape_vfx = world;
	}

	// Attachment transparency, set every frame: stealth / runback alpha (as above) combined with the
	// network culling distance fade (self.net_fade, set by the predraw). Setting it every frame also stops
	// a stealth alpha from sticking after standing back up.
	float att_base = (self.crouch || self.ai_mode == AI_RUNBACK) ? self.alpha : 0; // 0 = opaque
	if (self.lantern_vfx)
		self.lantern_vfx.alpha = Net_FadedAlpha(0, self.net_fade);
	if (self.arrow_vfx)
		self.arrow_vfx.alpha = Net_FadedAlpha(0, self.net_fade);
	if (self.weapon_vfx)
		self.weapon_vfx.alpha = (Is_Emote(self.anistate) || self.mount) ? -1 : Net_FadedAlpha(att_base, self.net_fade); // empty hands to wave with
	if (self.offhand_vfx)
		self.offhand_vfx.alpha = (Is_Emote(self.anistate) || self.mount) ? -1 : Net_FadedAlpha(att_base, self.net_fade);
	if (self.armor_vfx)
		self.armor_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.helmet_vfx)
		self.helmet_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.greaves_vfx)
		self.greaves_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.cape_vfx)
		self.cape_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.boots_vfx)
		self.boots_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.shoulders_vfx)
		self.shoulders_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.gloves_vfx)
		self.gloves_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);
	if (self.eyelid_vfx)
		self.eyelid_vfx.alpha = Net_FadedAlpha(att_base, self.net_fade);

	// same brightness as the body (Attach_MatchLight)
	Player_NightLight();
	Attach_MatchLight(self.lantern_vfx, self);
	Attach_MatchLight(self.weapon_vfx, self);
	Attach_MatchLight(self.arrow_vfx, self);
	Attach_MatchLight(self.offhand_vfx, self);
	Attach_MatchLight(self.armor_vfx, self);
	Attach_MatchLight(self.helmet_vfx, self);
	Attach_MatchLight(self.greaves_vfx, self);
	Attach_MatchLight(self.cape_vfx, self);
	Attach_MatchLight(self.boots_vfx, self);
	Attach_MatchLight(self.shoulders_vfx, self);
	Attach_MatchLight(self.gloves_vfx, self);
	Attach_MatchLight(self.eyelid_vfx, self);
	Attach_MatchLight(self.hair_vfx, self);
	Attach_MatchLight(self.face_vfx, self);
};

//
// String parms
//

void() sParms_Read =
{
	string line;

	float v = fopen("sparms", FILE_READ); // read sParms
	if (v >= 0) // fopen returns -1 on failure
	{
		if ((line = fgets(v))) // skip account line
		if ((line = fgets(v))) // skip character line
		if ((line = fgets(v))) // skip token line
		if ((line = fgets(v)))
			sparm1 = line;
		if ((line = fgets(v)))
			sparm2 = line;
		if ((line = fgets(v)))
			sparm3 = line;
		if ((line = fgets(v)))
			sparm4 = line;
		if ((line = fgets(v)))
			sparm5 = line;
		fclose(v);
	}
	sendevent("SSQC_ReadsParms", "sssss", sparm1, sparm2, sparm3, sparm4, sparm5); // send sParms to SSQC
};

// write/update sparm file
void() sParms_Write =
{
    sparm1 = getstats(STAT_MAINHAND);
    sparm2 = getstats(STAT_OFFHAND);
    sparm3 = getstats(STAT_ARMORNAME);
    sparm4 = getstats(STAT_SPELLEQUIPPED);
    sparm5 = getstats(STAT_HELMETNAME);

    float v = fopen("sparms", FILE_WRITE);

    if (v >= 0) // fopen returns -1 on failure
    {
        fputs(v, LOGIN_NAME, "\n"); // account name
        fputs(v, LOGIN_CHARACTER, "\n"); // character being played
        fputs(v, LOGIN_TOKEN, "\n"); // account login token for the map transfer, never the password

        fputs(v, sparm1, "\n");
        fputs(v, sparm2, "\n");
        fputs(v, sparm3, "\n");
        fputs(v, sparm4, "\n");
        fputs(v, sparm5, "\n");

        fclose(v);
    }
}

// open and wipe sParm file
void() sParms_Wipe =
{
	float v = fopen("sparms", FILE_WRITE);
	if (v >= 0) // fopen returns -1 on failure
	{
		fputs(v, "");
		fclose(v);
	}
};

//
//

// Climbing: hold jump and forward against a wall. The intent goes into every movement command as INPUT_CLIMB (sh_physics.qc).
float climb_rest;	// out of stamina on a wall: the server refuses to climb until then, so don't predict it either (PlayerClimb)
float climb_held;	// INPUT_CLIMB of the newest command

float() Player_ClimbHeld =
{
	if (!User_DoJump || !button_up || button_left || button_right || button_down) // forward only, the others are dodges
		return FALSE;
	if (!localplayer || localplayer.health <= 0 || localplayer.bonfire)
		return FALSE;
	if (localplayer.melee_finished > time || localplayer.levitate_finished > time || climb_rest > cltime)
		return FALSE;
	if (localplayer.anistate == ANISTATE_DODGE || localplayer.anistate == ANISTATE_STEPDODGE)
		return FALSE;
	return TRUE;
};

// Replaying one movement command (entity_predict_from, cl_defs.qc). The newest one isn't through CSQC_Input_Frame yet.
void(entity e, float newest) PM_PredictClimb =
{
	pm_climbed = FALSE;
	if (newest && climb_held)
		input_buttons |= INPUT_CLIMB;
	if (!(input_buttons & INPUT_CLIMB) || getstatf(STAT_STAMINA) <= 0)
		return;
	if (e.movetype != MOVETYPE_WALK || !getstatf(STAT_PM_ENABLED))
		return;
	PM_ClimbMove(e, input_angles_y, getstatf(STAT_SKILL_CLIMB));
};

void() Gamepad_InputFrame;
void() Rest_Glow;
float mount_side;
void() CSQC_Input_Frame =
{
	input_movevalues_x = bound(-350, input_movevalues_x, 350);
	input_movevalues_y = bound(-350, input_movevalues_y, 350);
	input_movevalues_z = bound(-350, input_movevalues_z, 350);

	Gamepad_InputFrame(); // the controller's left stick (cl_gamepad.qc)
	mount_side = bound(-1, input_movevalues_y / 350, 1); // in the saddle left and right turn the horse (Mount_Steer, cl_mount.qc)

	if (autocvar_tremor_ca_show)	//when we're using the UI, don't send any attack or jump stuff. these are generally annoying modifiers or so
		input_buttons = 0;

	climb_held = Player_ClimbHeld();
	if (climb_held)
	{
		input_buttons |= INPUT_CLIMB;
		if (localplayer.climbing == CLIMB_WALL && getstatf(STAT_STAMINA) <= 0)
			climb_rest = cltime + CLIMB_REST;
	}
	else
		input_buttons &= ~INPUT_CLIMB;
};

// Screen tints, all compiled after this file: time of day (cl_daynight.qc), rain (cl_weather.qc),
// storm darkening and lightning flashes (cl_storm.qc)
void(vector scrsz) DayNight_DrawOverlay;
void(vector scrsz) Weather_DrawOverlay;
void(vector scrsz) Storm_DrawOverlay;
void() Clock_Draw;
void() Fps_Draw; // framerate row under the clock/coords rows (cl_compass.qc)

// Day / night now runs every frame from CSQC_UpdateView (DayNight_Update, cl_daynight.qc): the light, fog and
// sky change smoothly with the server's clock and keep changing while a menu is open. This only draws the
// screen tints, under the HUD.
void() Player_DayNightHandler =
{
	if (substring(world.model, -3, 3) != "hmp")
		return;

	vector scrsz = [g_width, g_height];

	DayNight_DrawOverlay(scrsz); // night blue, dawn haze, sunset glow
	Weather_DrawOverlay(scrsz); // overcast tint while it rains
	Storm_DrawOverlay(scrsz); // storm darkening, lightning flash
};

// Name of the key that talks / interacts (e.g. "F"), for the "Press <key> to ..." prompts.
// The default binds put that on +button3 (bindlevel f 30 "+button3"); +use is checked as a fallback.
// Re-read every 2 seconds so a rebind shows up without a restart; "USE" if nothing is bound.
string player_use_key;
float player_use_key_next;

string() Player_UseKeyName =
{
	if (time >= player_use_key_next || player_use_key == "")
	{
		player_use_key_next = time + 2;
		string k = "USE";
		if (tokenize(findkeysforcommandex("+button3")) > 0)
			k = strtoupper(argv(0));
		else if (tokenize(findkeysforcommandex("+use")) > 0)
			k = strtoupper(argv(0));
		if (k != player_use_key)
		{
			if (player_use_key != "")
				strunzone(player_use_key);
			player_use_key = strzone(k);
		}
	}
	return player_use_key;
};

// "Press <F> to talk ..." in the lower middle of the screen. With a controller the key is its button picture.
void() Note_Draw; // cl_castle.qc
void(string postText) Draw_UsePrompt =
{
	string preText = "Press ";
	string keyText;
	float pad_key = 0;
	float twKey;

	if (Pad_Icons())
	{
		pad_key = Pad_KeyFor("+button3");
		if (!pad_key)
			pad_key = Pad_KeyFor("+use");
	}
	keyText = strcat("<", Player_UseKeyName(), ">");
	if (pad_key)
		keyText = "";

	float twPre = stringwidth(preText, 0, [12,12]);
	if (pad_key)
		twKey = 20;
	else
		twKey = stringwidth(keyText, 0, [14,14]); // key slightly bigger
	float twTotal = twPre + twKey + stringwidth(postText, 0, [12,12]);
	vector txtpos = [(g_width * 0.5) - (twTotal / 2), g_height * 0.65];

	// Pulsing yellow for key
	float pulse = 0.5 + 0.5 * sin(time * 3);
	vector keyColour = [1, 1, 0] * pulse;

	// Draw shadow
	drawstring(txtpos + [1,1], preText, [12,12], '0 0 0', 1, 0);
	drawstring(txtpos + [1 + twPre, -1], keyText, [14,14], '0 0 0', 1, 0);
	drawstring(txtpos + [1 + twPre + twKey,1], postText, [12,12], '0 0 0', 1, 0);

	// Draw main text
	drawstring(txtpos, preText, [12,12], [1,1,1], 1, 0);
	drawstring(txtpos + [twPre, -2], keyText, [14,14], keyColour, 1, 0);
	drawstring(txtpos + [twPre + twKey,0], postText, [12,12], [1,1,1], 1, 0);
	if (pad_key)
		Pad_Icon(txtpos + [twPre, -4], 20, pad_key, 0.75 + 0.25 * pulse);
};

// The controller (cl_gamepad.qc, compiled after this file)
void() Gamepad_DrawHUD;
void(float player_menu) Gamepad_DrawMenuHints;

float cl_last_menu; // menu state from the last frame, to see menus open and close

void() User_WorldMapScreen; // cl_worldmap.qc
void() WorldMap_CompassButton;
void() Player_Screen =
{
	float player_loggedin = getstatf(STAT_LOGGEDIN);
	float player_menu = getstatf(STAT_MENU);
	float atbonfire = getstatf(STAT_BONFIRE);

	// Audio device Refresh / speaker change (snd_restart) kills the music
	// channels; restart them here, every frame, so it also works while
	// dead or on the login screens where Player_Think's music update
	// doesn't run.
	Music_SndRestartCheck();

	// Login / character select: in-game music fades out (server plays the
	// login track). Player_Think's music update only runs while logged in,
	// so without this the channels kept playing over the select screen.
	if (player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
	{
		Music_LogoutStop();
		Music_FadeUpdate();
	}

	// AFK/idle, computed once at the top of the frame from the last input time so
	// every HUD element (main HUD block below, bonfire Cooking button) hides on
	// exactly the same frame. Previously player_idle was only set TRUE late in
	// the regular-gameplay branch, after the HUD block had already drawn.
	if (player_menu == MENU_OFF && !chat_input_active && (time - last_input_time > idle_threshold))
		player_idle = TRUE; // turn on camera orbit, hide HUD
	else if (time - last_input_time <= idle_threshold)
		player_idle = FALSE;

	// Mouse cursor follows the real menu state: on when a menu opens (keys, HUD icons, NPCs, login),
	// stays on while switching between menus, off when every menu is closed (Escape, X, death...)
	if (player_menu != cl_last_menu)
	{
		if (player_menu && !cl_last_menu)
			cursor_mode = TRUE;
		else if (!player_menu && cl_last_menu)
			cursor_mode = FALSE;
		cl_last_menu = player_menu;
	}

	Hotbar_BeginFrame(player_menu); // cl_hotbar.qc: cancels a binding whose screen closed
	Social_BeginFrame(player_menu); // cl_social.qc: the player menu / inspect window close when a menu opens
	ChatInput_BeginFrame(); // cl_chat.qc: the chat input box closes when a menu opens

	if (player_menu > 0)
	{
		setcursormode(TRUE,Pad_CursorImage(), [5, 5], cvar("vid_conautoscale")); // enable mouse cursor when menus are active

		if (player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
			User_LoginScreen(); // account panel / character select (cl_login.qc)
		else
		{
			Rest_Glow();
			Player_DayNightHandler(); // keep the time-of-day tint under menus too, so it doesn't pop when one opens
			Draw_Health();
			Draw_Mana();
			Draw_Stamina();
			Draw_Exp();
			Draw_InCombatorPVP();
			// The tremor_minimap stays up on every menu except the login screen (2026-12-08):
			// same draw as regular gameplay, under the menu panels. This block sits
			// in the non-login branch, so the login screen never draws it.
			if (autocvar_tremor_minimap != "off" && autocvar_tremor_minimap != "")
			{
				if (Map_IsWorld()) // mini-map only on over world
				{
					// centred on the compass (same anchor as Compass_Draw) and scaled with the UI like it
					// (menu_mm_* names: this function already declares mm_scale / mm_half /
					// mm_center in the gameplay branch below, and locals are function-scoped)
					float menu_mm_scale = UI_Scale();
					float menu_mm_half = 56.25 * menu_mm_scale;
					vector menu_mm_center = [g_width - 65 * menu_mm_scale, 65 * menu_mm_scale];
					WorldMap_Draw(menu_mm_center - [menu_mm_half, menu_mm_half], [menu_mm_half, menu_mm_half] * 2);
				}
			}
			Compass_Draw();
			Coords_Draw();
			Clock_Draw(); // in-game time, under the coordinates (cl_compass.qc)
			Fps_Draw(); // framerate, under the coordinates (only when tremor_show_framerate is on)
		}

		if (player_menu == MENU_CHARACTER)
		{
			Draw_EventLog();
			User_SkillsScreen();
			Draw_HUDIcons();
			Hotbar_Draw(player_menu); // cl_hotbar.qc
			InvDrag_Draw(); // the item being dragged follows the cursor, over the hotbar (cl_hud.qc)
		}
		if (player_menu == MENU_INVENTORY)
		{
			Draw_EventLog();
			User_InventoryScreen();
			Draw_HUDIcons();
			Hotbar_Draw(player_menu); // after the screen: drawn over its backdrop, slots clickable for binding
			InvDrag_Draw(); // the item being dragged follows the cursor, over the hotbar (cl_hud.qc)
		}
		if (player_menu == MENU_MAGIC)
		{
			Draw_EventLog();
			User_MagicScreen();
			Draw_HUDIcons();
			Hotbar_Draw(player_menu); // after the screen: drawn over its backdrop, slots clickable for binding
			InvDrag_Draw(); // the item being dragged follows the cursor, over the hotbar (cl_hud.qc)
		}
		if (player_menu == MENU_DIALOGUE)
		{
			QuestTracker_Update(); // must be called before Draw_QuestTracker
			Draw_QuestTracker();
			User_NPCDialogue();
		}
		if (player_menu == MENU_BUYSELL)
		{
			User_NPCBuySell();
		}
		if (player_menu == MENU_BANKING)
		{
			QuestTracker_Update(); // must be called before Draw_QuestTracker
			Draw_QuestTracker();
			User_NPCBanking();
		}
		if (player_menu == MENU_QUESTLOG)
		{
			Draw_EventLog();
			User_QuestLogScreen();
			Draw_HUDIcons();
			Hotbar_Draw(player_menu); // cl_hotbar.qc
		}		
		if (player_menu == MENU_QUESTPREVIEW)
		{
			QuestTracker_Update(); // must be called before Draw_QuestTracker
			Draw_QuestTracker();
			User_NPCQuestPreview();
		}		
		if (player_menu == MENU_GUILDBANK)
		{
			Draw_EventLog();
			User_GuildBankScreen(); // cl_guildbank.qc
		}
		if (player_menu == MENU_COOKING)
		{
			User_CookingScreen(); // cl_cooking.qc
		}
		if (player_menu == MENU_SMITHING)
		{
			Draw_EventLog();
			User_SmithingScreen(); // cl_smithing.qc
		}
		if (player_menu == MENU_WARGAMES)
		{
			Draw_EventLog();
			User_WarGamesScreen(); // cl_wargames.qc
		}
		if (player_menu == MENU_WORLDMAP)
			User_WorldMapScreen(); // cl_worldmap.qc
		if (player_menu == MENU_TRANSPORT)
		{
			Draw_EventLog();
			User_TransportScreen(); // cl_transport.qc
		}
		if (player_menu == MENU_ALCHEMY)
		{
			Draw_EventLog();
			User_AlchemyScreen(); // cl_herbs.qc
		}
		if (player_menu == MENU_BARBER)
		{
			Draw_EventLog();
			User_BarberScreen(); // cl_appearance.qc
		}
		if (player_menu == MENU_SOCIAL)
		{
			Draw_EventLog();
			User_SocialScreen(); // cl_social.qc
			Draw_HUDIcons();
			Hotbar_Draw(player_menu); // cl_hotbar.qc
		}

		// Tooltips draw over everything else, once per frame for every menu: the buff
		// icons (Social_DrawBuffs, above) and the equip/item slots set tt_contents
		// when hovered (cl_social.qc, cl_hud.qc, cl_npc.qc), and a stale one is
		// dropped once its 0.1s hold has passed. Previously only CHARACTER /
		// INVENTORY / MAGIC / BUYSELL drew it, so buff tooltips never appeared on
		// DIALOGUE / BANKING / QUESTLOG / QUESTPREVIEW / GUILDBANK / SOCIAL.
		if (tt_clear_finished < time)
			tt_contents = "";
		Draw_ToolTip();

	}
	else // Regular gameplay
	{
		Player_DayNightHandler();
		Rest_Glow(); // sitting down by a bonfire (cl_rest.qc)

		// A hovered buff icon sets tt_contents (cl_social.qc); drop it once its 0.1s hold
		// has passed, as the menu branches do, so it never sticks after the mouse moves away.
		if (tt_clear_finished < time)
			tt_contents = "";

		float zonedisplay_finished = getstatf(STAT_ZONENAME_TIME);
		float health = getstatf(STAT_HEALTH);
		float casting = getstatf(STAT_CASTING);
		float skillpoints = getstatf(STAT_SKILLPOINTS);

		if (zonedisplay_finished > time)
			Draw_ZoneName(g_width, g_height);
		else
			ZoneName_alpha.doalpha = 0;

		Draw_NameTag_ChatBubble();
		if (!player_idle && health > 0)
		{
			QuestTracker_Update(); // must be called before Draw_QuestTracker
			Draw_QuestTracker();
			Draw_EventLog();
			Draw_ChatLog();
			Draw_Health();
			Draw_Mana();
			Draw_Stamina();
			Draw_Exp();
			Draw_InCombatorPVP();
			Draw_PlayerAlerts();
			if (autocvar_tremor_minimap != "off" && autocvar_tremor_minimap != "")
			{
				if (Map_IsWorld()) // mini-map only on over world
				{
					// centred on the compass (same anchor as Compass_Draw) and scaled with the UI like it
					float mm_scale = UI_Scale();
					float mm_half = 56.25 * mm_scale;
					vector mm_center = [g_width - 65 * mm_scale, 65 * mm_scale];
					WorldMap_Draw(mm_center - [mm_half, mm_half], [mm_half, mm_half] * 2);
				}
			}
			Compass_Draw();
			Coords_Draw();
			Clock_Draw(); // in-game time, under the coordinates (cl_compass.qc)
			Fps_Draw(); // framerate, under the coordinates (only when tremor_show_framerate is on)
			Draw_HUDIcons(); // draw hud icons last!
			WorldMap_CompassButton(); // the compass opens the world map (cl_worldmap.qc)
			Voice_DrawHUDMic(); // mic icon while transmitting (cl_voice.qc), end of the icon row
			Hotbar_Draw(player_menu); // cl_hotbar.qc, before the casting text which sits above it
			if (casting > time)
				Draw_CastingStat();
			Draw_DamageNumbers();
			Gamepad_DrawHUD(); // LT help, controller messages (cl_gamepad.qc)
			Draw_ToolTip(); // buff icon tooltips (and any other tt_contents) draw over everything else
		}

		ChatInput_Draw(); // the chat input box while typing, over the bottom of the chat box (cl_chat.qc)

		float pet_suppressed = (Draw_BonfireUse || Draw_NPCUse || Draw_ChestUse || Draw_HerbUse); // real use prompt wins over petting

		// Bonfire skill point reminder.
		if (atbonfire)
		{
			if (skillpoints > 0)
			{
				string msg1 = "You possess skill points!";
				float tw = (stringwidth(msg1, 0, [12,12]) / 2);
				vector txtpos = [(g_width * 0.5) - tw, Hotbar_TextBaseline() - 25]; // above the hotbar (cl_hotbar.qc)
				float fade = 0.5 + 0.5 * sin(time * 2);
				vector colour = [fade, 0, 0];

				drawstring (txtpos + [1,1], msg1, [12, 12], '0 0 0', 1, 0);
				drawstring (txtpos, msg1, [12, 12], colour, 1, 0);
			}
			Draw_BonfireUse = FALSE;
		}
		else if (Draw_BonfireUse)
		{
			Draw_UsePrompt(" to rest at the bonfire ...");
			Draw_BonfireUse = FALSE;
		}

		if (Draw_HerbUse && !Draw_BonfireUse && !Draw_NPCUse && !Draw_ChestUse && !atbonfire)
			Draw_UsePrompt((Draw_HerbUse == 1) ? sprintf(" to pick %s ...", Herb_Name(Draw_HerbKind)) : " to brew potions ...");
		Draw_HerbUse = 0;

		if (Draw_NPCUse)
		{
			Draw_UsePrompt(" to talk ...");
			Draw_NPCUse = FALSE;
		}

		if (Draw_ChestUse)
		{
			Draw_UsePrompt(Draw_ChestOpen ? " to collect the treasure ..." : " to open the treasure chest ...");
			Draw_ChestUse = FALSE;
			Draw_ChestOpen = FALSE;
		}

		Note_Draw(); // notes and levers of Castle Dracula (cl_castle.qc)

		if (Draw_PetUse && !pet_suppressed && !atbonfire)
			Draw_UsePrompt(Draw_PetCat ? " to pet the cat ..." : " to pet the dog ...");
		Draw_PetUse = FALSE;
			
		// player_idle is computed at the top of Player_Screen (see there).

		if (!cursor_mode)
			setcursormode(FALSE,"", 0, 0);
		else
			setcursormode(TRUE,Pad_CursorImage(), [5, 5], cvar("vid_conautoscale")); // enable mouse by user
	}

	// Draw buff icons once in a fresh screen-space frame so the effects stay visible
	// during gameplay and above menu panels, but not while AFK/idle in the orbit
	// camera (Jeremy, 2026-12-17): the rest of the HUD hides then, buffs too.
	// Never on the login screen: STAT_HEALTH still holds the last character's
	// value there, which left the whole buff/debuff column floating over the
	// login panel. (player_menu check: opening a menu while idle keeps buffs.)
	if (getstatf(STAT_HEALTH) > 0 && player_menu != MENU_LOGIN && player_menu != MENU_CHARSELECT
		&& !(player_idle && player_menu == MENU_OFF))
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_push_frame([0, 0], [g_width, g_height]);
		Social_DrawBuffs();
		sui_pop_frame();
	}

	// Keep the manual cooking control in a stable screen-space position. The
	// explicit full-screen frame avoids inheriting alignment from other HUDs.
	// Hidden while AFK/idle with the rest of the HUD (Jeremy, 2026-12-15).
	// Belt and braces: check the idle timer directly as well as the flag, so
	// the button can never outlive the HUD it belongs to.
	if (atbonfire && player_menu == MENU_OFF && !player_idle && (time - last_input_time <= idle_threshold))
	{
		sui_set_align([SUI_ALIGN_START, SUI_ALIGN_START]);
		sui_push_frame([0, 0], [g_width, g_height]);
		if (my_button("bonfire_cooking", [(g_width - UI(72)) * 0.5, Hotbar_TextBaseline() - UI(60)], [UI(72), UI(15)], "Cooking", ""))
			sendevent("CookingOpen", "");
		sui_pop_frame();
	}

	Draw_QuestAccepted();
	Draw_QuestComplete();
	Draw_QuestObjectiveComplete();

	Draw_DeathScreen(); // bloody YOU ARE DEAD overlay while dead (cl_hud.qc), under party frames
	Social_DrawOverlays(player_menu); // right-click player menu, inspect window, guild invitation (cl_social.qc)
	Gamepad_DrawMenuHints(player_menu); // what the controller's buttons do in this menu (cl_gamepad.qc)
	Vamp_DrawOver(); // the dream of the turning, over everything (cl_vampire.qc)
};

// Spell charging orb at the caster's hand. The server used to send this as a pointparticles
// to every client on every frame of the cast; cast_finished already arrives with ESF_ANIMATION.
.float cast_orb_next;
void() Player_CastingFX =
{
	if (self.cast_finished <= time || self.cast_orb_next > time || self.health <= 0)
		return;

	makevectors([0, self.angles_y, 0]);
	pointparticles(PART_MAGIC_CASTING_ORB, self.origin + v_right * 12 + v_up * 16);
	self.cast_orb_next = time + (1 / 60);
};

//
// Hover highlight: the other player under the mouse cursor (hover_player, Social_HoverUpdate in cl_social.qc)
// is drawn brighter with a warm tint, so it stands out by day and by night. The body gets it only for its
// own addentity call (Player_PreDraw), the attachments (drawn by the engine) get it set here every frame.
//
// Players and their gear are world-lit (cl_daynight.qc: drawflags 7 = MLS_ABSLIGHT, light = abslight / 255).
// FTE's R_CalcModelLighting returns on MLS_ABSLIGHT before it ever looks at RF_FULLBRIGHT, so EF_FULLBRIGHT
// alone does nothing on them (that was why the highlight didn't show). The highlight raises abslight instead.
// EF_FULLBRIGHT is still added for entities not world-lit yet (drawflags 0), where it is what works.
//
#define HOVER_TINT '1.3 1.25 1.05'
#define HOVER_LIGHT_SCALE 2.25  // hovered: 2.25x the current world light...
#define HOVER_LIGHT_MIN 480     // ...but at least this much (night is 30, so the player clearly lights up)

.float hover_fb;        // TRUE if the hover highlight added EF_FULLBRIGHT to this attachment's effects
.float hover_abs;       // TRUE while the hover highlight has raised this attachment's abslight
.float hover_abs_base;  // its abslight before that (what it gets back)
.float hover_abs_set;   // the raised value we wrote, to see if day / night has written a new one since

// The highlighted light level for an entity whose normal light level is base
float(float base) Hover_AbsLight =
{
	return max(base * HOVER_LIGHT_SCALE, HOVER_LIGHT_MIN);
};

void(entity e, float lit) Hover_ApplyTo =
{
	if (!e)
		return;

	if (lit)
	{
		e.colormod = HOVER_TINT;
		if (!(e.effects & EF_FULLBRIGHT))
		{
			e.effects |= EF_FULLBRIGHT;
			e.hover_fb = TRUE;
		}

		if (!e.hover_abs)
		{
			e.hover_abs = TRUE;
			e.hover_abs_base = e.abslight;
		}
		else if (e.abslight != e.hover_abs_set)
			e.hover_abs_base = e.abslight; // day / night (CSQC_DayNight_Update) gave it a new light level meanwhile
		e.hover_abs_set = Hover_AbsLight(e.hover_abs_base);
		e.abslight = e.hover_abs_set;
	}
	else
	{
		e.colormod = '1 1 1';
		if (e.hover_fb)
		{
			e.effects &= ~EF_FULLBRIGHT; // only take away what we added
			e.hover_fb = FALSE;
		}
		if (e.hover_abs)
		{
			if (e.abslight == e.hover_abs_set)
				e.abslight = e.hover_abs_base; // put back the world light (unless day / night already has)
			e.hover_abs = FALSE;
		}
	}
};

// After Skeleton_ObjectDraw, which (re)creates the attachments and resets some of their effects
void(entity pl, float lit) Player_HoverApply =
{
	// players don't network a colormod, so this is ours to set
	if (lit)
		pl.colormod = HOVER_TINT;
	else
		pl.colormod = '1 1 1';
	Hover_ApplyTo(pl.lantern_vfx, lit);
	Hover_ApplyTo(pl.weapon_vfx, lit);
	Hover_ApplyTo(pl.arrow_vfx, lit);
	Hover_ApplyTo(pl.offhand_vfx, lit);
	Hover_ApplyTo(pl.armor_vfx, lit);
	Hover_ApplyTo(pl.helmet_vfx, lit);
	Hover_ApplyTo(pl.greaves_vfx, lit);
	Hover_ApplyTo(pl.cape_vfx, lit);
	Hover_ApplyTo(pl.boots_vfx, lit);
	Hover_ApplyTo(pl.shoulders_vfx, lit);
	Hover_ApplyTo(pl.gloves_vfx, lit);
	Hover_ApplyTo(pl.eyelid_vfx, lit);
	Hover_ApplyTo(pl.hair_vfx, lit);
	Hover_ApplyTo(pl.face_vfx, lit);
};

// Fishing (2027-01-02): which way the angler looks. Along yaw while the rod swings, then at the float. Before, the model kept whatever yaw the last
// server update had left in .angles, often one from before you had turned to the water.
.float bobber_owner;
float(entity p, float yaw) Fishing_Yaw =
{
	entity b;
	vector d;
	if (p.anistate != ANISTATE_FISHCAST && p.anistate != ANISTATE_FISHIDLE)
		return yaw;
	for (b = world; (b = find(b, classname, "bobber")); )
	{
		if (b.bobber_owner != p.entnum)
			continue;
		d = b.origin - p.origin;
		d_z = 0;
		if (vlen(d) < 20)
			return yaw;
		d = vectoangles(d);
		return d_y;
	}
	return yaw;
};

// The own shield goes up and down with the button, not when the server's answer comes back (a ping later). Only what is seen: the server decides what it
// stops. The same gates as there (Player_ShieldBlock, sv_player.qc). If the two don't agree for longer than an answer takes, the server is right.
.float block_unsure;     // since when they don't agree
void(entity p) Player_PredictBlock =
{
	float up = FALSE, ping;
	if (button4 && !p.crouch && p.health > 0 && !p.anim_attacking)
		if (getstatf(STAT_BLOCKVALUE) > 0 && !getstatf(STAT_MENU) && !getstatf(STAT_BONFIRE))
			if (p.melee_finished < time && p.pred_anim_until < time && !p.mount)
				up = (p.anistate == ANISTATE_NONE || p.anistate == ANISTATE_BLOCK || p.anistate == ANISTATE_RUN);
	if (up == p.net_blocking)
		p.block_unsure = 0;
	else if (!p.block_unsure)
		p.block_unsure = time;
	else
	{
		ping = stof(getplayerkeyvalue(player_localnum, "ping")); // milliseconds
		if (time - p.block_unsure > 0.25 + ping * 0.0015)
			up = p.net_blocking;
	}
	p.blocking = up;
};

float SERVER_FRAME_INTERVAL = 0.05;
float(void) Player_PreDraw =
{
    if (self.entnum == player_localentnum)
    {
		// Prediction already ran this frame in CSQC_UpdateView (LocalPlayer_Predict), before the camera was placed.
		// Face the current view yaw instead of the server's echo of it, which arrives at network rate + ping
		// and makes the model turn in steps against the camera.
		self.angles_x = 0;
		self.angles_y = Fishing_Yaw(self, view_angles_y); // the angler faces the float, only the camera turns
		self.renderflags = RF_EXTERNALMODEL;
		self.net_fade = 1; // never faded
		Player_PredictBlock(self);
		if (self.mount) Mount_Rider(); else
		Player_Animate();      // pick this frame's clip first...
		Skeleton_ObjectDraw(); // ...then pose the skeleton and attachments from it (was a frame behind)
		Player_Think();
		Player_CastingFX();
		Vamp_PlayerDraw(); // mist, smoke (cl_vampire.qc)
		Mount_Draw(); // (cl_mount.qc)

		addentity(self);
    }
    else
    {
        // -------------------------------
        // Other players: interpolate normally
        // -------------------------------
        self.angles_x = 0;
        float placed = NS_Place(self); // first: the legs go by the speed of the body that is seen (cl_netsmooth.qc)
        if (self.mount) Mount_Rider(); else if (self.anistate) OtherPlayer_Anistate(); else Player_Animate();

        float flTimeSinceUpdate = time - self.last_update_time;
        if (flTimeSinceUpdate < 0) flTimeSinceUpdate = 0;

        vector vInterpolated;
        if (placed)
            vInterpolated = self.origin;
        else if (flTimeSinceUpdate > SERVER_FRAME_INTERVAL * 2)
        {
            vInterpolated = self.last_origin;
            self.angles_y = self.last_angles_y; // no recent update: snap, like the origin
        }
        else
        {
            float flInterpFactor = flTimeSinceUpdate / SERVER_FRAME_INTERVAL;
            if (flInterpFactor > 1) flInterpFactor = 1;
            vInterpolated = self.prev_origin + (self.last_origin - self.prev_origin) * flInterpFactor;
            float flExtrapTime = min(max(flTimeSinceUpdate - SERVER_FRAME_INTERVAL, 0), SERVER_FRAME_INTERVAL);
            vInterpolated += self.velocity * flExtrapTime;
            // Yaw, with the same factor as the origin above (so the body turns when it moves, not
            // before or after). The server only sends the yaw at 20 Hz, and the cape's collar is
            // pinned to the chest bones, so an unsmoothed yaw step swings the whole cape: a player
            // turning at 90 degrees a second jumps 4.5 degrees per update, which is ~2 cm at the
            // shoulders and ~8 cm at the hem, 20 times a second. The history (prev_angles /
            // last_angles) is already kept by the entity parse (entity_state_update, cl_main.qc),
            // the same one the origin uses; the model turns smoothly with it too, which the
            // turn-in-place system already expects (it reads .angles_y).
            self.angles_y = LerpAngle(self.prev_angles_y, self.last_angles_y, flInterpFactor);
        }

        self.origin = vInterpolated;
        setorigin(self, self.origin);

        self.net_fade = Net_FadeFactor(self, NET_CLASS_DYNAMIC); // fade near the network culling edge
        // Past the culling edge the body isn't drawn (Net_AddEntityFaded
        // below), so skip the whole pose stack: Anim_PosePlayer's
        // skel_builds, orthonormalize, turn/lean/foot-IK/head-track and
        // every attachment placement. Clip state above (Player_Animate /
        // OtherPlayer_Anistate: frame, frame1time, attack timing) and
        // origin/yaw interpolation still update every frame, so the
        // player fades back in mid-clip, not frozen. Attachments are
        // mask-drawn separately, so fade them out exactly as
        // Skeleton_ObjectDraw's tail does, and clear the lantern flag
        // so Lantern_SelectLights doesn't light from a stale origin.
        Mount_Draw(); // (cl_mount.qc)
        if (self.net_fade > 0)
            Skeleton_ObjectDraw();
        else
        {
            self.lantern_lit = FALSE;
            if (self.lantern_vfx)  self.lantern_vfx.alpha  = Net_FadedAlpha(0, 0);
            if (self.arrow_vfx)    self.arrow_vfx.alpha    = Net_FadedAlpha(0, 0);
            if (self.weapon_vfx)   self.weapon_vfx.alpha   = Net_FadedAlpha(0, 0);
            if (self.offhand_vfx)  self.offhand_vfx.alpha  = Net_FadedAlpha(0, 0);
            if (self.armor_vfx)    self.armor_vfx.alpha    = Net_FadedAlpha(0, 0);
            if (self.helmet_vfx)   self.helmet_vfx.alpha   = Net_FadedAlpha(0, 0);
            if (self.greaves_vfx)  self.greaves_vfx.alpha  = Net_FadedAlpha(0, 0);
            if (self.cape_vfx)     self.cape_vfx.alpha     = Net_FadedAlpha(0, 0);
            if (self.boots_vfx)    self.boots_vfx.alpha    = Net_FadedAlpha(0, 0);
            if (self.shoulders_vfx) self.shoulders_vfx.alpha = Net_FadedAlpha(0, 0);
            if (self.gloves_vfx)   self.gloves_vfx.alpha   = Net_FadedAlpha(0, 0);
            if (self.eyelid_vfx)   self.eyelid_vfx.alpha   = Net_FadedAlpha(0, 0);
        }
		FootstepThink(); // Hear other players walking
		if (self.net_fade > 0)
		{
			Player_CastingFX();
			Vamp_PlayerDraw(); // mist, smoke (cl_vampire.qc)
		}

		float hover_lit = (hover_player != world && self == hover_player);
		if (self.net_fade > 0)
			Player_HoverApply(self, hover_lit);

		// brighter only for this draw: .effects is the server's (lantern bit etc.) and .abslight is day / night's,
		// so both are put back after. abslight is what counts on world-lit players (see Hover_ApplyTo).
		float hover_oldfx = self.effects;
		float hover_oldabs = self.abslight;
		if (hover_lit)
		{
			self.effects |= EF_FULLBRIGHT;
			self.abslight = Hover_AbsLight(self.abslight);
		}
		if (!hover_lit)
			Vamp_SightPre(); // what has a pulse, in the eyes of the Nightborn (cl_vampire.qc)
        Net_AddEntityFaded(self, self.net_fade);
		if (!hover_lit)
			Vamp_SightPost();
		self.effects = hover_oldfx;
		self.abslight = hover_oldabs;
    }

    return PREDRAW_NEXT;
};

// How long a predicted swing waits for the server to start the attack before it's dropped
float() Attack_ConfirmWindow =
{
	float ping = stof(getplayerkeyvalue(player_localnum, "ping")); // milliseconds
	return 0.25 + (ping / 1000) * 1.5;
};

// Has the server started the attack we predicted? (its melee_finished moves forward when it does)
float() Attack_Confirmed =
{
	if (!self.anim_attacking)
		return TRUE; // animation is coming from the server's state, not a prediction

	if (self.attack_confirmed)
		return TRUE;

	if (self.melee_finished != self.attack_confirm_base && self.melee_finished > time)
		self.attack_confirmed = TRUE;

	return self.attack_confirmed;
};

// Drop every field that belongs to one local dodge / step dodge / step counter prediction.
// The clip itself may already be playing; callers that want it to finish (a new dodge press
// closing the echo window) use Player_SupersedePrediction instead.
void() Player_ClearPrediction =
{
	self.pred_anim_state = 0;
	self.pred_anim_until = 0;
	self.pred_anim_echo_until = 0;
	self.pred_anim_seq = 0;
	self.pred_anim_resolved = FALSE;
	self.pred_anim_cut = FALSE;
	self.pred_anim_live = FALSE;
	self.pred_counter_hit_pending = FALSE;
};

// A new dodge press while a prediction is still on screen. The next trigger of that type is
// the new press's clip, not the old prediction's echo: close the echo window so the live
// branch restarts it. The old clip keeps playing until its own time runs out, which covers
// the case where the new press is refused by the server.
void() Player_SupersedePrediction =
{
	if (!self.pred_anim_state)
		return;
	if (self.pred_anim_state == ANISTATE_STEPCOUNTER)
		return; // a dodge press cannot replace a counter the server already started

	self.pred_anim_resolved = TRUE;
};

// Send the one hit event a step counter owns. The server validates the state and dedupes
// with attack_event_fired, so a speculative event from a prediction that the server refused
// is harmless, while an echo that was lost in transit no longer costs the player the hit.
void() Player_StepCounterHit =
{
	if (self.attack_triggered)
		return;
	if (self.health <= 0 || self.bonfire)
		return;

	if (lock_on_active)
		sendevent("DoAttack_Melee", "v", lockon_angles);
	else
		sendevent("DoAttack_Melee", "v", [0,0,0]);
	self.attack_triggered = TRUE;
};

// The predicted counter sends its hit at the same point of the clip the live counter would
// (40%). It runs here rather than only in the live branch so an intervening block / impact
// update cannot swallow the hit before the clip gets there. If the server refused the
// counter, CSEv_DoAttack_Melee_v rejects the event.
void() Player_StepCounterThink =
{
	if (!self.pred_counter_hit_pending)
		return;

	if (self.health <= 0 || self.bonfire)
	{
		self.pred_counter_hit_pending = FALSE;
		return;
	}
	if (getstatf(STAT_MENU))
	{
		self.pred_counter_hit_pending = FALSE;
		return;
	}
	if (time < self.pred_counter_hit_time)
		return;

	self.pred_counter_hit_pending = FALSE;
	Player_StepCounterHit();
};

// Start a dodge / step dodge / step counter clip locally on the press, before the server
// echo (which used to be the first sign anything happened, so a silently rejected dodge
// looked exactly like a missing animation). Movement stays authoritative: if the server
// rejects it the clip simply finishes visually. The matching echo continues the clip
// without restarting it (cl_playerani.qc branches); a lost echo is not late-played again
// (pred_anim_echo_until grace, Anim_QueueCaptured). The predicted counter sends its own hit
// (Player_StepCounterThink) and the echo never re-arms it, so it cannot double-hit.
void(float trig) Player_PredictTransient =
{
	float duration;

	self.pred_counter_hit_pending = FALSE;

	if (trig == ANISTATE_DODGE)
	{
		self.frame = frameforname(self.modelindex, "Dodge");
		self.anim_state = ANIM_DODGE;
		duration = frameduration(self.modelindex, self.frame);
		self.pred_anim_until = time + max(duration / 1.5, 0.85); // server dodge is 0.8s + anistate tail
		Jump_Sound();
	}
	else if (trig == ANISTATE_STEPDODGE)
	{
		self.frame = frameforname(self.modelindex, "StepDodge");
		self.anim_state = ANIM_STEPDODGE;
		duration = frameduration(self.modelindex, self.frame);
		self.pred_anim_until = time + max(duration / 1.5, 0.55); // server step dodge is 0.5s + tail
	}
	else if (trig == ANISTATE_STEPCOUNTER)
	{
		self.frame = frameforname(self.modelindex, "StepCounter");
		self.anim_state = ANIM_STEPCOUNTER;
		duration = frameduration(self.modelindex, self.frame);
		self.pred_anim_until = time + max(duration, 0.4);
		self.attack_triggered = FALSE; // this prediction owns the hit
		self.pred_counter_hit_pending = TRUE;
		self.pred_counter_hit_time = time + duration * 0.4;
	}
	else
		return;

	self.pred_anim_state = trig;
	self.pred_anim_seq = self.anim_seq;
	self.pred_anim_resolved = FALSE;
	self.pred_anim_cut = FALSE;
	self.pred_anim_live = FALSE;
	// A lost echo is normally a few packets late; keeping the window short means a later
	// real dodge / counter of the same type is not mistaken for the old echo and swallowed.
	self.pred_anim_echo_until = self.pred_anim_until + 0.5;
	self.frame1time = 0;
	self.anim_attacking = FALSE;
};

// Fishing: a movement key or the stick pressed anew, or a jump, reels the line in. So does attack, once the bobber floats.
// Keys that were already down when the rod swung don't count until they are let go.
float fish_dir_was;
float fish_reel_next;
void(float attack) Fishing_ReelInput =
{
	float dir = (button_up || button_down || button_left || button_right || User_DoJump);
	float pressed = (dir && !fish_dir_was);

	fish_dir_was = dir;
	if (self.anistate != ANISTATE_FISHCAST && self.anistate != ANISTATE_FISHIDLE)
		return;
	if (attack && self.anistate == ANISTATE_FISHIDLE)
		pressed = TRUE;
	if (!pressed || cltime < fish_reel_next)
		return;
	fish_reel_next = cltime + 0.3;
	sendevent("FishingReel", "");
};

void() Player_DoAttack =
{
	Fishing_ReelInput(User_DoAttack);

	float player_menu = getstatf(STAT_MENU);
	float atbonfire = getstatf(STAT_BONFIRE);

	if (player_menu)
	{
		self.attack_buffer_until = 0; // a press buffered before the menu opened must not fire after it
		self.attack_buffer_counter = FALSE;
		User_DoAttack = FALSE;
		return;
	}

	if (User_DoAttack && self.mount) // the first press only gets you off the horse
	{
		sendevent("User_StartAttack", "");
		User_DoAttack = FALSE;
	}
	float press = User_DoAttack;
	User_DoAttack = FALSE;

	if (press && self.health <= 0)
	{
		self.attack_buffer_until = 0;
		self.attack_buffer_counter = FALSE;
		if (self.attack_released)
		{
			self.respawn_finished = time + 1; // prevent +attack on respawn
			sendevent("User_StartAttack", "");
		}
		self.attack_released = FALSE;
		return;
	}

	if (self.health <= 0 || atbonfire || self.respawn_finished >= time)
	{
		self.attack_buffer_until = 0;
		self.attack_buffer_counter = FALSE;
		if (press)
			self.attack_released = FALSE;
		else
			self.attack_released = TRUE;
		return;
	}

	float stamina = getstatf(STAT_STAMINA);
	float skill_endurance = getstatf(STAT_SKILL_ENDURANCE);
	float attack_stamina = getstatf(STAT_ATTACKSTAM);
	float attackspeed = getstatf(STAT_ATTACKSPEED);
	float stamcalc = skill_endurance * 0.015; // calculation
	// Negative stamina (DS-style): any positive stamina can swing/bash,
	// the bar just goes negative. Server is authoritative.
	float stamina_ok = (stamina > 0);

	// Step-dodge / counter context: the press means "counter as soon as the step ends".
	// The counter window itself (stepdodge_counter) is already open during the step, but
	// the server refuses attacks until dodge_finished, so these presses buffer until the
	// step anistate clears / the predicted step runs out, however long that takes.
	float counter_context = FALSE;
	if (self.anistate == ANISTATE_STEPDODGE)
		counter_context = TRUE; // also while blocking: the bash fires once the step ends
	else if (self.pred_anim_state == ANISTATE_STEPDODGE && self.pred_anim_until > time)
		counter_context = TRUE;
	else if (self.main_hand != "Fishing Rod" && !button4 && self.stepdodge_counter >= time)
		counter_context = TRUE;

	// Also wait for the server's own cooldown and states that block attacks there,
	// otherwise the server rejects the attack and the swing plays with no hit
	float server_ready = (self.melee_finished < time && getstatf(STAT_CASTING) < time &&
		self.anistate != ANISTATE_IMPACT && self.anistate != ANISTATE_STUNNED &&
		self.anistate != ANISTATE_DRINK && self.anistate != ANISTATE_DODGE &&
		self.anistate != ANISTATE_STEPDODGE && self.anistate != ANISTATE_STEPCOUNTER);
	if (self.pred_anim_until > time)
	{
		if (self.pred_anim_state == ANISTATE_DODGE || self.pred_anim_state == ANISTATE_STEPDODGE ||
			self.pred_anim_state == ANISTATE_STEPCOUNTER)
			server_ready = FALSE; // predicted dodge / counter still running, server gate may still be shut
	}
	// A counter clip that is still queued or late-playing owes the server's counter
	// hit. Do not start a new attack (which clears that grace token on the server)
	// until the clip has played and sent its hit.
	if (self.late_anim_state == ANISTATE_STEPCOUNTER && self.late_anim_until > time)
		server_ready = FALSE;
	if (self.pending_anim1 == ANISTATE_STEPCOUNTER || self.pending_anim2 == ANISTATE_STEPCOUNTER ||
		self.pending_anim3 == ANISTATE_STEPCOUNTER)
		server_ready = FALSE;
	if (self.attack_type == 4 && (!(self.flags & FL_ONGROUND))) // bow air check
		server_ready = FALSE;

	float ready = (stamina_ok && self.attack_finished < time && server_ready);

	// A buffered counter press stays alive while the step is still showing (a lost NONE
	// update must not expire it), then has a short grace to fire once the step clears
	if (self.attack_buffer_counter && self.attack_buffer_until > 0)
	{
		if (self.anistate == ANISTATE_STEPDODGE)
			self.attack_buffer_until = max(self.attack_buffer_until, time + 0.35);
		else if (self.pred_anim_state == ANISTATE_STEPDODGE && self.pred_anim_until > time)
			self.attack_buffer_until = max(self.attack_buffer_until, self.pred_anim_until + 0.35);
	}

	float want_attack = FALSE;

	if (press && self.attack_released)
	{
		if (ready)
			want_attack = TRUE;
		else if (counter_context)
		{
			// Buffer the counter press instead of eating it (the old behaviour discarded
			// every press during the step, and the held-key latch ate the retry too)
			self.attack_buffer_counter = TRUE;
			self.attack_buffer_until = time + 0.75;
			if (self.pred_anim_state == ANISTATE_STEPDODGE && self.pred_anim_until > time)
				self.attack_buffer_notbefore = self.pred_anim_until;
			else
				self.attack_buffer_notbefore = 0;
		}
		else if (stamina_ok && !(self.attack_type == 4 && (!(self.flags & FL_ONGROUND))))
		{
			// Short general input buffer: a press just before a swing / cooldown ends
			// fires when it opens instead of being eaten. 0.3s only, so a press during
			// a long cast or stagger still expires harmlessly.
			self.attack_buffer_counter = FALSE;
			self.attack_buffer_until = time + 0.3;
			self.attack_buffer_notbefore = 0;
		}
		else if (!stamina_ok)
			cprint("^b^1Out of stamina ...\n");
	}

	if (press)
		self.attack_released = FALSE;
	else
		self.attack_released = TRUE;

	if (!want_attack && self.attack_buffer_until > 0)
	{
		if (time > self.attack_buffer_until)
		{
			// Expired un-fired: say so if stamina was the reason it never went off
			if (!stamina_ok)
				cprint("^b^1Out of stamina ...\n");
			self.attack_buffer_until = 0;
			self.attack_buffer_counter = FALSE;
		}
		else if (ready && time >= self.attack_buffer_notbefore)
			want_attack = TRUE;
	}

	if (want_attack)
	{
		self.attack_buffer_until = 0;
		self.attack_buffer_counter = FALSE;
		sendevent("User_StartAttack", "");
		if (self.health > 0 && !button4) // no attack animation if blocking
		{
			// A step counter is NOT locally predicted: its clip only starts from the
			// server's STEPCOUNTER trigger, and the live / late-played animation sends
			// the hit at 40% of the clip. That guarantees an animation can never play
			// for a counter the server refused (stale client gates, stamina rounding,
			// menu-close lock, a hit/stagger race), and every clip that does play is
			// backed by a server counter swing that accepts its hit event.
			// Archery is not locally predicted either: its clip only starts from
			// the server's ANISTATE_ARCHERY (cl_playerani.qc), which sends the
			// arrow at 50%. Predicting it set anim_attacking with attack_type 4,
			// which the generic attack section has no frame branch for, and the
			// pose froze after the shot when anistate returned to NONE.
			if (self.stepdodge_counter < time && self.attack_type != 4)
			{
				self.anim_attacking = TRUE;
				self.attack_confirmed = FALSE;
				self.attack_confirm_base = self.melee_finished;
				self.attack_confirm_until = time + Attack_ConfirmWindow();
			}
		}
		// Sprint attack comes out 25% faster (server swing interval x0.75 for ground
		// melee; walk is 200, sprint 300, so >205 means sprinting). Latch it for the
		// clip rate in Player_Animate; bow/fishing excluded like the server.
		self.attack_sprint_fast = (vlen(self.velocity) > 220 && (self.flags & FL_ONGROUND) &&
			self.attack_type != 4 && self.main_hand != "Fishing Rod" && self.stepdodge_counter < time);
		self.attack_finished = time + attackspeed * (self.attack_sprint_fast ? 0.75 : 1);
	}
};

// Predict the dodge / step dodge clip on the press when the server will plausibly accept
// it (same gates CSEv_PlayerDodge_f checks that the client can see). When it is not
// plausible nothing is predicted and the server echo, if any, plays the clip as before.
void(float whichdir) Player_PredictDodge =
{
	if (self.health <= 0 || self.bonfire || getstatf(STAT_BONFIRE))
		return;
	if (getstatf(STAT_MENU))
		return;
	// Negative stamina: dodge fires on any positive stamina.
	if (getstatf(STAT_STAMINA) <= 0)
		return;
	if (!(self.flags & FL_ONGROUND))
		return;
	if (self.climbing)
		return;
	if (self.melee_finished > time)
		return; // server refuses a dodge while its melee gate is closed
	if (self.pred_anim_until > time)
		return; // a predicted dodge / counter is already playing, the server would refuse another
	if (self.anim_attacking)
		return; // predicted swing in flight: the server's melee gate would refuse the dodge
	if (self.anistate == ANISTATE_DODGE || self.anistate == ANISTATE_STEPDODGE ||
		self.anistate == ANISTATE_STEPCOUNTER || self.anistate == ANISTATE_FISHCAST ||
		self.anistate == ANISTATE_FISHIDLE || self.anistate == ANISTATE_CASTAOE ||
		self.anistate == ANISTATE_CASTTARGET || self.anistate == ANISTATE_CASTSELF ||
		self.anistate == ANISTATE_SIT)
		return;

	if (whichdir == 8)
		Player_PredictTransient(ANISTATE_STEPDODGE);
	else
		Player_PredictTransient(ANISTATE_DODGE);
};

float JumpPress;
void() Player_DoJump =
{
	if (!User_DoJump)
	{
		JumpPress = FALSE;
		return;
	}

	// Treat jump/dodge as a press, not a held action. Without this latch, holding
	// the key sends PlayerJump again as soon as the player lands, causing rapid
	// repeated hops and landing sounds.
	if (JumpPress)
		return; // climbing on a held key goes with the movement commands (INPUT_CLIMB), not from here
	JumpPress = TRUE;

	// Keep observing key-up while attacking or levitating, but don't act during either state.
	if (self.melee_finished > time || self.levitate_finished > time)
		return;

	{
		// Any press other than a plain jump is a dodge: close the previous prediction's
		// echo window so a trigger arriving for this press restarts the clip instead of
		// being swallowed as the old prediction's echo.
		if (!button_up || button_left || button_right || button_down)
			Player_SupersedePrediction();

		// step dodge
		if (!button_left && !button_right && !button_down && !button_up)
		{
			sendevent("PlayerDodge", "f", 8);
			Player_PredictDodge(8);
			return;
		}

		// lets do multi-angle rolls fist
		if (button_left && button_down)
		{
			sendevent("PlayerDodge", "f", 4);
			Player_PredictDodge(4);
			return;
		}
		if (button_left && button_up)
		{
			sendevent("PlayerDodge", "f", 5);
			Player_PredictDodge(5);
			return;
		}
		if (button_right && button_down)
		{
			sendevent("PlayerDodge", "f", 6);
			Player_PredictDodge(6);
			return;
		}
		if (button_right && button_up)
		{
			sendevent("PlayerDodge", "f", 7);
			Player_PredictDodge(7);
			return;
		}

		// finish with direct angle roll checks
		if (button_left)
		{
			sendevent("PlayerDodge", "f", 1);
			Player_PredictDodge(1);
		}
		if (button_right)
		{
			sendevent("PlayerDodge", "f", 2);
			Player_PredictDodge(2);
		}
		if (button_down)
		{
			sendevent("PlayerDodge", "f", 3);
			Player_PredictDodge(3);
		}

		// jump
		if (button_up)
			sendevent("PlayerJump", "", 0);
	}
};

//
// Footstep sound handler
//

.float nextfootstep_finished;
void() FootstepThink =
{
	float player_menu = getstatf(STAT_MENU);

    if (!(self.flags & FL_ONGROUND))
        return;
	if (self.mount) // hooves instead (cl_mount.qc)
		return;
	if (player_menu == MENU_LOGIN || player_menu == MENU_CHARSELECT)
		return;
	if (self.anistate == ANISTATE_STEPCOUNTER || self.anistate == ANISTATE_DODGE)
		return;
	if (self.levitate_finished > time)
		return;

	string s;
    vector vel = self.velocity;
    float speed = vlen(vel);

	if (speed < 5)
		return;

    if (time >= self.nextfootstep_finished)
    {
        if (self.waterlevel >= 1)
            s = strcat("move_wade", ftos(floor(random()*2)), ".wav");
        else
            s = strcat("move_step", ftos(floor(random()*2)), ".wav");

		if (!self.waterlevel)
		{
			if (!self.crouch)
			{
				if (!self.blocking)
					self.nextfootstep_finished = time + 0.35 * bound(0.6, 200 / max(speed, 1), 1.4); // sprint = faster steps
				else
					self.nextfootstep_finished = time + 0.5;
				sound(self, CHAN_BODY, s, 0.15, ATTN_NORM);
			}
			else
			{
				self.nextfootstep_finished = time + 0.5;
				sound(self, CHAN_BODY, s, 0.05, ATTN_NORM);
			}
		}
		else
		{
			
			if (self.crouch)
			{
				sound(self, CHAN_AUTO, s, 0.1, ATTN_NORM); // water sounds need CHAN_AUTO
				self.nextfootstep_finished = time + 0.5;
			}
			else
			{
				sound(self, CHAN_AUTO, s, 0.25, ATTN_NORM); // water sounds need CHAN_AUTO
				self.nextfootstep_finished = time + 0.35;
			}
		}
    }
};

//
// On screen Alerts (health / mana)
//
float lowhealth_warned;
float lowmana_warned;

void() Player_Alerts =
{
	float health = getstatf(STAT_HEALTH);
	float max_health = getstatf(STAT_MAXHEALTH);
	float mana = getstatf(STAT_MANA);
	float max_mana = getstatf(STAT_MAXMANA);

	float health_threshold = max_health * 0.25;
	float mana_threshold = max_mana * 0.25;

	// -------------------------
	// LOW HEALTH ALERT
	// -------------------------
	if (health <= health_threshold)
	{
		if (!lowhealth_warned)
		{
			sound(self, CHAN_AUTO, "lowhealth.wav", 1, ATTN_NORM);
			lowhealth_warned = TRUE;
			lowhealth_display_start = time;
			lowhealth_display_until = time + 3; // show for 3 seconds
		}
	}
	else
		lowhealth_warned = FALSE;

	// -------------------------
	// LOW MANA ALERT
	// -------------------------
	if (mana <= mana_threshold)
	{
		if (!lowmana_warned)
		{
			sound(self, CHAN_AUTO, "lowmana.wav", 1, ATTN_NORM);
			lowmana_warned = TRUE;
			lowmana_display_start = time;
			lowmana_display_until = time + 3;
		}
	}
	else
		lowmana_warned = FALSE;
};

//
// Underwater ambience, heard only by this player.
// The server used to send stuffcmd "play inwater.wav" / "stopsound inwater.wav", but FTE's stopsound
// command stops EVERY sound (it ignores the name), so surfacing (or bobbing at the surface) killed
// the music. It now plays on its own channel of the local player and only that channel is stopped.
//
#define CHAN_UNDERWATER 12      // and 13. Music uses 10 and 11.
#define UNDERWATER_LOOP 9.9     // restart interval, same as the server used. inwater.wav is 11.3 s, so
                                // consecutive copies overlap; they alternate channels so neither is cut.
#define UNDERWATER_GRACE 0.25   // keep playing this long after the head comes up (bobbing at the surface)

float underwater_started;      // when the loop was last (re)started, 0 = not playing
float underwater_out_since;    // when the head came up, 0 = still under
float underwater_alt;          // which of the two channels the next copy goes on
float underwater_snd_seq;      // tremor_snd_restart_seq last seen

void() Player_UnderwaterSound =
{
	// snd_restart killed the playing copy; restart now instead of
	// waiting out the 9.9 s loop interval in silence
	if (autocvar_tremor_snd_restart_seq != underwater_snd_seq)
	{
		underwater_snd_seq = autocvar_tremor_snd_restart_seq;
		underwater_started = 0;
	}

	if (self.waterlevel >= 3 && self.health > 0)
	{
		underwater_out_since = 0;
		if (!underwater_started || time >= underwater_started + UNDERWATER_LOOP || time < underwater_started)
		{
			sound(self, CHAN_UNDERWATER + underwater_alt, "inwater.wav", 1, ATTN_NONE, 100, 0, 0);
			underwater_alt = 1 - underwater_alt;
			underwater_started = time;
		}
		return;
	}

	if (!underwater_started)
		return;

	if (!underwater_out_since)
		underwater_out_since = time;

	if (self.health <= 0 || time - underwater_out_since >= UNDERWATER_GRACE || time < underwater_out_since)
	{
		// stop only these two channels
		soundupdate(self, CHAN_UNDERWATER, "", -1, 0, 100, 0, 0);
		soundupdate(self, CHAN_UNDERWATER + 1, "", -1, 0, 100, 0, 0);
		underwater_started = 0;
		underwater_out_since = 0;
		underwater_alt = 0;
	}
};

void() Player_Think =
{
	float player_loggedin = getstatf(STAT_LOGGEDIN);
	if (!player_loggedin)
		return;

	// update doll equips
	if (doll_weapon != self.main_hand)
		doll_weapon  = self.main_hand;
	if (doll_offhand != self.off_hand)
		doll_offhand  = self.off_hand;
	if (doll_armor != self.armorname)
		doll_armor  = self.armorname;
	if (doll_helmet != self.helmetname)
		doll_helmet  = self.helmetname;
	if (doll_greaves != self.greavesname)
		doll_greaves = self.greavesname;
	if (doll_cape != self.capename)
		doll_cape = self.capename;
	if (doll_boots != self.bootsname)
		doll_boots = self.bootsname;
	if (doll_shoulders != self.shouldersname)
		doll_shoulders = self.shouldersname;
	if (doll_gloves != self.glovesname)
		doll_gloves = self.glovesname;
	//
	
	if (self.flags & FL_ONGROUND)
		PlayerOnGround = TRUE;
	else
		PlayerOnGround = FALSE;

	Player_DoAttack(); // attack goes before health check for respawning
	Player_StepCounterThink(); // predicted step counter hit, independent of the echo / live branch

	Player_UnderwaterSound(); // before the health check, so dying underwater stops it

	if (self.health <= 0)
		return;

	Player_Alerts(); // sounds

	// music
	Player_Music();
	Music_Update();
	Music_FadeUpdate();
	//

	float levitating = (self.levitate_finished > time);
	// Attacks used to switch prediction to MOVETYPE_FLY because the client didn't know the server
	// drops maxspeed during attacks. It does now (STAT_PM_MAXSPEED), so only levitation flies.
	if (!levitating)
	{
		if (self.health <= 0)
			self.movetype = MOVETYPE_TOSS;
		else
			self.movetype = MOVETYPE_WALK;
	}
	else // levitation movetype handler
	{
		if (self.movetype != MOVETYPE_FLY)
			self.movetype = MOVETYPE_FLY;

		self.gravity = 0;
		self.velocity_z = 0;
	}

	Player_DoJump(); // also tracks key release while attacks / levitation suppress the action

	FootstepThink();

	if (deathcam_dist != 45)
		deathcam_dist = 45; // initial z start org for death camera

	if (LockOn_Toggle) // binding stuff work around
	{
		CSQC_LockOn_Toggle();
		LockOn_Toggle = FALSE;
	}
	if (LockOn_CycleToggle)
	{
		CSQC_LockOn_Cycle();
		LockOn_CycleToggle = FALSE;
	}
	if (LockOn_FlickDir)
	{
		CSQC_LockOn_Flick(LockOn_FlickDir);
		LockOn_FlickDir = 0;
	}
};
