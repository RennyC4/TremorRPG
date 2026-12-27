//
// Cloth simulation (2026-12-07): the Tattered Cape and the Bandit Hood's mantle and point
//
// FTE has no cloth physics of its own, so it's done here: a small mass-spring cloth per worn item,
// integrated with Verlet in world space and written into the item model's skeleton object every frame
// (skel_set_bone). The models (models/cape0.glb, models/helmet0.glb) are skinned to "cloth bones" made for
// this by data/dev/tools/cloth/make_cloth.py, every one a direct child of the model's root bone, so a bone's
// matrix is simply its model space position and orientation.
//
//  Cape  CLOTH_CAPE_ROWS x CLOTH_CAPE_COLS particles. Row 0 (the collar) is pinned to the wearer's upper
//        body; the rest hang under gravity, held together by stretch / bend constraints, pushed out of the
//        wearer's body (capsules round the spine, thighs, shins and upper arms, plus the ground under the
//        feet), lifted by the air when the wearer runs and by the wind (tremor_wind, cl_wind.qc), and pulled
//        weakly towards the rest shape so it never tangles. Each bone gets a full orientation from its
//        neighbours, so the folds are lit the way they face.
//        The cape model carries four unweighted marker bones at the body's bind positions of Neck, Spine2,
//        LeftArm and RightArm. The rest shape is mapped onto the wearer through the frame those four bones
//        make (scaled by the shoulder width), so the same cape fits the male and the female rig, and nothing
//        depends on the engine's glTF unit scale: every length here is a fraction of the shoulder width.
//  Hood  8 bones round the mantle (the part over the neck and shoulders) and 1 in the point at the back.
//        Each is a damped spring towards its place on the head: it lags when the head moves or turns, sways
//        in the wind and the air of running, never further than a couple of cm from its place and never
//        inwards (into the neck); the ring bones are evened out with their neighbours so the mantle moves as
//        one piece. Translation only, the hood barely bends. Lengths are fractions of the hood's size.
//
// The same functions run the paper doll on the character screen (no wind, the doll turning gives it a
// gentle sway). A model drawn without a skeleton object shows its rest pose ("Rest" animation), so if this
// is switched off (tremor_cloth 0) or a skeleton can't be made, the items still look as they used to.
//
// Cost: the particles live in global pools (CLOTH_SLOTS items at once). Cloth further than tremor_cloth_dist
// from the camera isn't simulated, just held in its rest shape on the body. Fixed step (tremor_cloth_rate per
// second, at most CLOTH_MAXSTEPS steps a frame).
//

var float autocvar_tremor_cloth = 1;            // 0 = off: rest shapes, no simulation
var float autocvar_tremor_cloth_dist = 1500;    // simulate cloth this close to the camera
var float autocvar_tremor_cloth_rate = 60;      // simulation steps per second
var float autocvar_tremor_cloth_wind = 1;       // wind strength multiplier
var float autocvar_tremor_cloth_debug = 0;      // 1 = print setup info, 2 = cape simulation every 0.5 s

#define CLOTH_SLOTS 96                          // cloth items worn at once (more: the rest fall back to their rest pose)
#define CLOTH_MAXP 36                           // particles per item (cape 35, hood 9)
#define CLOTH_POOL 3456                         // CLOTH_SLOTS * CLOTH_MAXP
#define CLOTH_MAXSTEPS 3

#define CLOTH_KIND_HOOD 1
#define CLOTH_KIND_CAPE 2

#define CLOTH_CAPE_ROWS 7                       // must match make_cloth.py
#define CLOTH_CAPE_COLS 5
#define CLOTH_CAPE_N 35
#define CLOTH_HOOD_RING 8
#define CLOTH_HOOD_N 9                          // ring + peak

// Cape, in shoulder widths (sw) and seconds. The body's shoulder width (LeftArm to RightArm) is ~0.51 m.
#define CAPE_GRAVITY 19                         // 9.8 m/s^2
#define CAPE_DAMP 0.985                         // velocity kept per step
#define CAPE_AERO 1.0                           // push of the air through the cloth, per sw/s across it
#define CAPE_RELMAX 8                           // the air counts at most this fast (sw/s): a fast swing or spin
                                                // doesn't fling the cape over the head
#define CAPE_VMAX 14                            // fastest a particle moves (sw/s)
#define CAPE_HANG_SMOOTH 0.3                    // seconds: the way the cape hangs follows the chest's facing this
                                                // slowly (the shoulders swing +-35 degrees when running)
#define CAPE_WINDSPEED 12                       // sw/s of wind per unit of tremor_wind strength
#define CAPE_SHAPE_TOP 0.012                    // pull towards the hanging shape per step, row 1 ...
#define CAPE_SHAPE_BOTTOM 0.002                 // ... to the bottom row
#define CAPE_ITER 3                             // constraint passes per step
#define CAPE_BEND 0.5                           // stiffness of the skip-one (bending) links
// Capsule radii round the bones (2026-12-07 refinement 2: the body plus the padded armor plus ~2 cm, the
// first values were the bare body and the cape went into the back, legs and arms; forearms added)
#define CAPE_R_TORSO 0.34                       // Hips - Spine1 - Spine2 (back and seat, ~17 cm; two pieces so a
                                                // hunched back is covered)
#define CAPE_R_CHEST 0.31                       // Spine2 - Neck (shoulder blades)
#define CAPE_R_THIGH 0.24                       // UpLeg - Leg
#define CAPE_R_SHIN 0.17                        // Leg - Foot
#define CAPE_R_ARM 0.19                         // Arm - ForeArm
#define CAPE_R_FOREARM 0.13                     // ForeArm - Hand
#define CAPE_R_BLADE 0.22                       // Spine2 - LeftArm / RightArm (shoulder blades, out to the sides)
#define CAPE_R_HEAD 0.20                        // Neck - Head
#define CAPE_BACK -0.15                         // the cape stays this far behind the spine (sw, along the chest's
#define CAPE_BACK_SIDE 0.25                     // facing), its side edges up to this much less: never in front
#define CAPE_SHOULDER_FOLLOW 0.9                // how much the collar's ends follow the shoulders up / down
#define CAPE_TELEPORT 60                        // collar moved further than this in a frame (sw): a real teleport, start again.
                                                // Was 3: a lag correction or a slow frame at a run is more than that, and
                                                // the rest shape hangs straight down, through a runner's forward lean
#define CAPE_SETTLE 14                          // steps run at once after starting again, so it lies on the body at once
#define CAPE_CARRY 24                           // sw/s: movement faster than this (lag, a correction from the server, a long
                                                // frame) carries the cloth along instead of dragging it by the collar
#define CAPE_STALE 0.5                          // seconds not updated (out of sight, paused): start again from the rest shape
#define CAPE_REACH 1.25                         // no particle further from its place on the collar than this times the
                                                // rest distance, whatever happened: the cape can't come off the back


// pools
vector cloth_pos[CLOTH_POOL];                   // world position
vector cloth_old[CLOTH_POOL];                   // last step's
vector cloth_rest[CLOTH_POOL];                  // cape: rest place in the body frame (sw), hood: model space rest place
vector cloth_rf1[CLOTH_POOL];                   // cape: rest orientation of the bone, model space (across ...
vector cloth_rf2[CLOTH_POOL];                   // ... down ...
vector cloth_rfn[CLOTH_POOL];                   // ... out of the cloth)
vector cloth_pin[CLOTH_POOL];                   // cape: collar position at the last frame / hood: radial (outward) direction
vector cloth_b0[CLOTH_POOL];                    // each particle bone's rest orientation in model space (its X / Y / Z
vector cloth_b1[CLOTH_POOL];                    // axes, as the engine built the rest pose): a bone is posed as
vector cloth_b2[CLOTH_POOL];                    // (turn * rest orientation), so nothing assumes it's the identity
float cloth_used[CLOTH_SLOTS];

.float cloth_slot;          // pool slot + 1, 0 = none
.float cloth_kind;
.float cloth_model;         // modelindex the skeleton and slot were set up for (or tried for)
.float cloth_ok;            // set up: has its skeleton object and pool slot (else the model's rest pose)
.float cloth_bone0;         // first particle bone
.float cloth_rsign;         // sign of v_right for a bone's +Y axis in skel_set_bone (worked out from the model)
.vector cloth_mo;           // the root bone's rest place in model space (bones are set relative to it) ...
.vector cloth_mi0, cloth_mi1, cloth_mi2; // ... and the rows of the inverse of its orientation
.float cloth_size;          // cape: rest shoulder width, hood: rest hood size (model units)
.vector cloth_ro;           // cape: rest frame origin (Neck marker), model space
.vector cloth_rx, cloth_ry, cloth_rz; // cape: rest frame axes (forward, left, up)
.vector cloth_lref, cloth_rref; // cape: the LeftArm / RightArm markers in the rest frame (sw)
.vector cloth_hxs;          // cape: the chest's level facing, smoothed (which way it hangs)
.float cloth_acc;           // unspent simulation time
.float cloth_live;          // particles hold a valid state
.vector cloth_anchor;       // last frame's anchor, teleport check
.float cloth_lasttime;
.float cloth_dbgtime, cloth_dbgframe, cloth_dbgcalls, cloth_dbgsteps; // tremor_cloth_debug 2
.float cloth_wearer_model;  // body tags below were found for this modelindex of the wearer
.float cloth_tag_neck, cloth_tag_spine2, cloth_tag_larm, cloth_tag_rarm, cloth_tag_hips, cloth_tag_spine1, cloth_tag_head;
.float cloth_tag_lupleg, cloth_tag_rupleg, cloth_tag_lleg, cloth_tag_rleg, cloth_tag_lfoot, cloth_tag_rfoot;
.float cloth_tag_lfore, cloth_tag_rfore, cloth_tag_lhand, cloth_tag_rhand;

vector cloth_wind_world;    // wind this frame: direction * tremor_wind strength (with gusts)
vector cloth_wind;          // the wind for the cloth being simulated (none on the paper doll)
float cloth_wind_time;
vector cloth_tmp[CLOTH_MAXP];   // scratch
vector cloth_tmp2[CLOTH_MAXP];

// flags for Cloth_CapeUpdate / Cloth_HoodUpdate
#define CLOTH_F_WIND 1          // blown by the wind (not on the paper doll)
#define CLOTH_F_ALWAYS 2        // simulate whatever the distance to the camera (the paper doll)

// ------------------------------------------------------------------ helpers

float() Cloth_SlotAlloc =
{
	float i;
	for (i = 0; i < CLOTH_SLOTS; i++)
		if (!cloth_used[i])
		{
			cloth_used[i] = TRUE;
			return i + 1;
		}
	return 0;
};

// Give back the pool slot and the skeleton object of a cloth item (call before removing the entity, or when
// its model changes). Only for entities with their own skeleton (never one sharing its wearer's).
void(entity e) Cloth_Release =
{
	if (e.cloth_slot)
		cloth_used[e.cloth_slot - 1] = FALSE;
	e.cloth_slot = 0;
	e.cloth_live = FALSE;
	e.cloth_ok = FALSE;
	e.cloth_model = 0;
	if (e.skeletonindex)
		skel_delete(e.skeletonindex);
	e.skeletonindex = 0;
};

// closest point on the segment a-b to p
vector(vector p, vector a, vector b) Cloth_SegPoint =
{
	vector ab = b - a;
	float l2 = ab * ab;
	if (l2 < 0.0001)
		return a;
	float t = bound(0, ((p - a) * ab) / l2, 1);
	return a + ab * t;
};

// push p out of the capsule a-b of radius r
vector(vector p, vector a, vector b, float r) Cloth_Capsule =
{
	vector c = Cloth_SegPoint(p, a, b);
	vector d = p - c;
	float l = vlen(d);
	if (l >= r)
		return p;
	if (l < 0.0001)
		return p; // on the bone line: no direction to push in, leave it to the other constraints
	return c + d * (r / l);
};

// The wind for this frame (cl_wind.qc keeps tremor_wind = "x y strength", x y = where it blows to)
void() Cloth_WindUpdate =
{
	if (cloth_wind_time == time)
		return;
	cloth_wind_time = time;
	vector w = stov(cvar_string("tremor_wind"));
	vector d = [w_x, w_y, 0];
	if (vlen(d) < 0.001)
	{
		cloth_wind_world = '0 0 0';
		return;
	}
	// gusts: two slow waves
	float gust = 0.65 + 0.35 * sin(time * 1.13) * sin(time * 0.41 + 1.7);
	cloth_wind_world = normalize(d) * (w_z * gust * autocvar_tremor_cloth_wind);
};

// Is the cloth close enough to the camera to simulate?
float(vector org, float cf) Cloth_Near =
{
	if (autocvar_tremor_cloth <= 0)
		return FALSE;
	if (cf & CLOTH_F_ALWAYS)
		return TRUE;
	return vlen(org - getviewprop(VF_ORIGIN)) < autocvar_tremor_cloth_dist;
};

// Make the skeleton object for e's model and read the rest pose. FALSE if the model has no cloth bones.
float(entity e, string firstbone, float count, string lastbone) Cloth_SetupSkeleton =
{
	float s, b0;
	vector f, r, u;

	if (e.skeletonindex)
		skel_delete(e.skeletonindex);
	e.skeletonindex = 0;

	s = skel_create(e.modelindex);
	if (!s)
		return FALSE;
	b0 = skel_find_bone(s, firstbone);
	if (!b0 || skel_get_bonename(s, b0 + count - 1) != lastbone) // the particle bones must be in order
	{
		skel_delete(s);
		return FALSE;
	}
	e.frame = 0; // "Rest"
	e.frame2 = 0;
	e.lerpfrac = 0;
	e.frame1time = 0;
	skel_build(s, e, e.modelindex, 0, 0, 0, 1);

	// The root is the identity in the rest pose: whatever v_right comes back as is how +Y is given to
	// skel_set_bone (it's -Y in the Quake convention; worked out rather than assumed, like Anim_AxisY).
	skel_get_bonerel(s, 1);
	f = v_forward;
	r = v_right;
	u = v_up;
	if (vlen(f) < 0.000001 || vlen(u) < 0.000001)
	{
		skel_delete(s); // no rest pose to read: leave the model to its own animation
		return FALSE;
	}
	e.cloth_rsign = (r * crossproduct(u, f) < 0) ? -1 : 1;

	// The cloth bones hang directly under the root, so skel_set_bone takes them relative to the root.
	// Whatever the root's rest matrix is (the engine may put its glTF axis / unit conversion there), keep
	// its inverse so the bones can be given in model space.
	vector mo = skel_get_boneabs(s, 1);
	vector c0 = v_forward;
	vector c1 = v_right * e.cloth_rsign;
	vector c2 = v_up;
	// inverse of the matrix with columns c0 c1 c2: rows are the cross products over the determinant
	float det = c0 * crossproduct(c1, c2);
	if (fabs(det) < 0.000001)
	{
		skel_delete(s);
		return FALSE;
	}
	e.cloth_mo = mo;
	e.cloth_mi0 = crossproduct(c1, c2) * (1 / det);
	e.cloth_mi1 = crossproduct(c2, c0) * (1 / det);
	e.cloth_mi2 = crossproduct(c0, c1) * (1 / det);
	if (autocvar_tremor_cloth_debug)
		print(sprintf("cloth: %s: %g bones, %s = bone %g, root right %v, root at %v, det %g\n", e.model, skel_get_numbones(s), firstbone, b0, r, mo, det));
	e.skeletonindex = s;
	e.cloth_bone0 = b0;
	return TRUE;
};

// A model space vector in the root bone's space
vector(entity e, vector v) Cloth_RootVec =
{
	return [e.cloth_mi0 * v, e.cloth_mi1 * v, e.cloth_mi2 * v];
};

// Set bone b (a child of the root) to position org with axes ax (X), ay (Y), az (Z), all in model space
void(entity e, float b, vector org, vector ax, vector ay, vector az) Cloth_SetBone =
{
	skel_set_bone(e.skeletonindex, b, Cloth_RootVec(e, org - e.cloth_mo),
		Cloth_RootVec(e, ax), Cloth_RootVec(e, ay) * e.cloth_rsign, Cloth_RootVec(e, az));
};

// World point -> model space of an entity drawn at org with axes fw / rt / up (Quake: model +Y = -right)
vector(vector p, vector org, vector fw, vector rt, vector up, float sc) Cloth_ToLocal =
{
	vector d = p - org;
	return [d * fw, -(d * rt), d * up] * (1 / sc);
};

vector(vector d, vector fw, vector rt, vector up, float sc) Cloth_DirToLocal =
{
	return [d * fw, -(d * rt), d * up] * (1 / sc);
};

// Keep the rest orientation of particle bone b (just built) in pool entry k
void(entity e, float b, float k) Cloth_ReadBoneRest =
{
	skel_get_boneabs(e.skeletonindex, b);
	cloth_b0[k] = v_forward;
	cloth_b1[k] = v_right * e.cloth_rsign;
	cloth_b2[k] = v_up;
};

// ------------------------------------------------------------------ cape

// The wearer's upper body frame this frame (Cloth_CapeFrame): origin (Neck), axes (forward, left, up) and
// shoulder width
vector cape_fo, cape_fx, cape_fy, cape_fz;
float cape_sw;

void(entity w, entity e) Cloth_FindTags =
{
	if (e.cloth_wearer_model == w.modelindex)
		return;
	e.cloth_wearer_model = w.modelindex;
	e.cloth_tag_neck = gettagindex(w, "mixamorig:Neck");
	e.cloth_tag_spine2 = gettagindex(w, "mixamorig:Spine2");
	e.cloth_tag_spine1 = gettagindex(w, "mixamorig:Spine1");
	e.cloth_tag_head = gettagindex(w, "mixamorig:Head");
	e.cloth_tag_larm = gettagindex(w, "mixamorig:LeftArm");
	e.cloth_tag_rarm = gettagindex(w, "mixamorig:RightArm");
	e.cloth_tag_lfore = gettagindex(w, "mixamorig:LeftForeArm");
	e.cloth_tag_rfore = gettagindex(w, "mixamorig:RightForeArm");
	e.cloth_tag_lhand = gettagindex(w, "mixamorig:LeftHand");
	e.cloth_tag_rhand = gettagindex(w, "mixamorig:RightHand");
	e.cloth_tag_hips = gettagindex(w, "mixamorig:Hips");
	e.cloth_tag_lupleg = gettagindex(w, "mixamorig:LeftUpLeg");
	e.cloth_tag_rupleg = gettagindex(w, "mixamorig:RightUpLeg");
	e.cloth_tag_lleg = gettagindex(w, "mixamorig:LeftLeg");
	e.cloth_tag_rleg = gettagindex(w, "mixamorig:RightLeg");
	e.cloth_tag_lfoot = gettagindex(w, "mixamorig:LeftFoot");
	e.cloth_tag_rfoot = gettagindex(w, "mixamorig:RightFoot");
};

// Read the cape's rest shape from its skeleton (just built) into the pool slot
void(entity e) Cloth_CapeReadRest =
{
	float i, r, c, base, s;
	vector p, rn, rs, rl, rra, ax, ay, az, ra, rb, rc;

	s = e.skeletonindex;
	base = (e.cloth_slot - 1) * CLOTH_MAXP;

	rn = skel_get_boneabs(s, skel_find_bone(s, "CapeRef_Neck"));
	rs = skel_get_boneabs(s, skel_find_bone(s, "CapeRef_Spine2"));
	rl = skel_get_boneabs(s, skel_find_bone(s, "CapeRef_LeftArm"));
	rra = skel_get_boneabs(s, skel_find_bone(s, "CapeRef_RightArm"));

	e.cloth_size = vlen(rl - rra);
	ay = normalize(rl - rra);                         // left
	az = rn - rs;
	az = normalize(az - ay * (az * ay));               // up
	ax = crossproduct(ay, az);                         // forward
	e.cloth_ro = rn;
	e.cloth_rx = ax;
	e.cloth_ry = ay;
	e.cloth_rz = az;
	p = rl - rn;
	e.cloth_lref = [p * ax, p * ay, p * az] * (1 / e.cloth_size);
	p = rra - rn;
	e.cloth_rref = [p * ax, p * ay, p * az] * (1 / e.cloth_size);

	for (i = 0; i < CLOTH_CAPE_N; i++)
		cloth_tmp[i] = skel_get_boneabs(s, e.cloth_bone0 + i); // rest positions, model space

	for (r = 0; r < CLOTH_CAPE_ROWS; r++)
		for (c = 0; c < CLOTH_CAPE_COLS; c++)
		{
			i = r * CLOTH_CAPE_COLS + c;
			p = cloth_tmp[i] - rn;
			cloth_rest[base + i] = [p * ax, p * ay, p * az] * (1 / e.cloth_size);

			// rest orientation of this bone: across (to the next column), down (to the next row), out
			ra = cloth_tmp[r * CLOTH_CAPE_COLS + min(c + 1, CLOTH_CAPE_COLS - 1)] - cloth_tmp[r * CLOTH_CAPE_COLS + max(c - 1, 0)];
			rb = cloth_tmp[min(r + 1, CLOTH_CAPE_ROWS - 1) * CLOTH_CAPE_COLS + c] - cloth_tmp[max(r - 1, 0) * CLOTH_CAPE_COLS + c];
			ra = normalize(ra);
			rc = normalize(crossproduct(ra, rb));
			cloth_rf1[base + i] = ra;
			cloth_rf2[base + i] = crossproduct(rc, ra);
			cloth_rfn[base + i] = rc;
			Cloth_ReadBoneRest(e, e.cloth_bone0 + i, base + i);
		}

	if (autocvar_tremor_cloth_debug)
		print(sprintf("cloth: cape set up, slot %g, first bone %g, shoulder width %g, rsign %g\n",
			e.cloth_slot, e.cloth_bone0, e.cloth_size, e.cloth_rsign));
};

// Keep particles a and b at their rest distance (scaled to the wearer). pina: a is pinned (only b moves).
// stiff: how much of the error to correct.
void(float base, float a, float b, float pina, float stiff) Cloth_Link =
{
	vector pa = cloth_pos[base + a];
	vector pb = cloth_pos[base + b];
	vector d = pb - pa;
	float l = vlen(d);
	if (l < 0.0001)
		return;
	float l0 = vlen(cloth_rest[base + b] - cloth_rest[base + a]) * cape_sw;
	d = d * (((l - l0) / l) * stiff);
	if (pina)
		cloth_pos[base + b] = pb - d;
	else
	{
		cloth_pos[base + a] = pa + d * 0.5;
		cloth_pos[base + b] = pb - d * 0.5;
	}
};

// The wearer's upper body frame this frame: origin (Neck), axes and scale (model sw per rest sw).
float(entity w, entity e) Cloth_CapeFrame =
{
	vector n, s2, la, ra;
	n = gettaginfo(w, e.cloth_tag_neck);
	s2 = gettaginfo(w, e.cloth_tag_spine2);
	la = gettaginfo(w, e.cloth_tag_larm);
	ra = gettaginfo(w, e.cloth_tag_rarm);
	cape_sw = vlen(la - ra);
	if (cape_sw < 0.001)
		return FALSE;
	cape_fo = n;
	cape_fy = (la - ra) * (1 / cape_sw);
	cape_fz = n - s2;
	cape_fz = cape_fz - cape_fy * (cape_fz * cape_fy);
	if (vlen(cape_fz) < 0.001)
		return FALSE;
	cape_fz = normalize(cape_fz);
	cape_fx = crossproduct(cape_fy, cape_fz);
	return TRUE;
};

// rest place of particle i in the world, this frame, carried rigidly by the upper body
vector(float base, float i) Cloth_CapeRestWorld =
{
	vector c = cloth_rest[base + i];
	return cape_fo + (cape_fx * c_x + cape_fy * c_y + cape_fz * c_z) * cape_sw;
};

// After Cloth_CapeFrame: the horizontal "hanging" axes (the chest's forward, levelled; and left), how far
// each shoulder is above / in front of where the rigid frame puts it (a shrug, arms raised), and the
// collar's places this frame (cape_collar).
vector cape_hx, cape_hy, cape_dl, cape_dr;
vector cape_fhx;            // the chest's level facing right now (cape_hx is the smoothed one)
vector cape_collar[CLOTH_CAPE_COLS];

void(entity w, entity e, float base) Cloth_CapeCollar =
{
	vector la, ra, c;
	float i, u, wl, wr;

	cape_fhx = [cape_fx_x, cape_fx_y, 0];
	if (vlen(cape_fhx) < 0.2) // lying down: the chest's up, levelled, points where the cape hangs from
		cape_fhx = [-cape_fz_x, -cape_fz_y, 0];
	if (vlen(cape_fhx) < 0.001)
		cape_fhx = '1 0 0';
	cape_fhx = normalize(cape_fhx);

	// hang the cape by the smoothed facing (once a frame: this can run more than once per frame)
	if (vlen(e.cloth_hxs) < 0.5 || !e.cloth_live)
		e.cloth_hxs = cape_fhx;
	else if (cltime > e.cloth_lasttime)
	{
		e.cloth_hxs = e.cloth_hxs + (cape_fhx - e.cloth_hxs) * (1 - pow(2.718281828, -min(cltime - e.cloth_lasttime, 0.1) / CAPE_HANG_SMOOTH));
		e.cloth_hxs_z = 0;
		if (vlen(e.cloth_hxs) < 0.001)
			e.cloth_hxs = cape_fhx;
		e.cloth_hxs = normalize(e.cloth_hxs);
	}
	cape_hx = e.cloth_hxs;
	cape_hy = crossproduct('0 0 1', cape_hx);

	la = gettaginfo(w, e.cloth_tag_larm);
	ra = gettaginfo(w, e.cloth_tag_rarm);
	c = e.cloth_lref;
	cape_dl = la - (cape_fo + (cape_fx * c_x + cape_fy * c_y + cape_fz * c_z) * cape_sw);
	cape_dl = cape_dl - cape_fy * (cape_dl * cape_fy); // not sideways: that's the frame's own axis
	c = e.cloth_rref;
	cape_dr = ra - (cape_fo + (cape_fx * c_x + cape_fy * c_y + cape_fz * c_z) * cape_sw);
	cape_dr = cape_dr - cape_fy * (cape_dr * cape_fy);

	for (i = 0; i < CLOTH_CAPE_COLS; i++)
	{
		u = -1 + 2 * i / (CLOTH_CAPE_COLS - 1); // -1 = the wearer's right, 1 = left (make_cloth.py)
		wl = (u > 0) ? u * u * CAPE_SHOULDER_FOLLOW : 0;
		wr = (u < 0) ? u * u * CAPE_SHOULDER_FOLLOW : 0;
		cape_collar[i] = Cloth_CapeRestWorld(base, i) + cape_dl * wl + cape_dr * wr;
	}
};

// Where particle i would hang this frame: the collar on the body, and below it the rest shape hanging from
// its collar column, kept level (turned by the chest's facing only), so it never leans into the body when
// the wearer bends forward or crouches.
vector(float base, float i) Cloth_CapeTarget =
{
	float r = floor(i / CLOTH_CAPE_COLS);
	float c = i - r * CLOTH_CAPE_COLS;
	if (r == 0)
		return cape_collar[c];
	vector d = cloth_rest[base + i] - cloth_rest[base + c];
	return cape_collar[c] + (cape_hx * d_x + cape_hy * d_y + '0 0 1' * d_z) * cape_sw;
};

// The clock of the simulation is cltime, NOT time (2026-12-26 fix). time is the server's clock as far as it is known:
// it stands still while packets are lost, but the local player keeps moving (prediction). The cape then stayed where it
// was in the world, and because the anchor had followed the player nothing brought it back afterwards.

// Simulate and pose a cape entity worn by w. Call every frame after w's skeleton is built, with the cape
// model set. FALSE if it can't be posed (then don't draw it, or draw it without a skeleton).
float(entity e, entity w, float cflags) Cloth_CapeUpdate =
{
	float base, i, r, c, n, step, dt, k, iter, a, l, sw, gz;
	vector p, o, v, d, nrm, rel, fw, rt, up, org, rw, f1, f2, fn, r1, r2, rnn, hips, sp2, nk, lul, rul, ll, rl, lf, rf, lfa, rfa, la2, ra2, lh, rh;
	vector b0, b1, b2, sp1, hd;
	float sc, lim, u;
	float settle = FALSE;
	vector delta;

	// the cape entity is drawn where the wearer is, turned only by its yaw (also its rest pose's place
	// when there's no simulation)
	sc = w.scale ? w.scale : 1;
	e.origin = w.origin;
	e.angles = [0, w.angles_y, 0];
	e.scale = sc;

	if (e.cloth_model != e.modelindex)
	{
		Cloth_Release(e);
		if (Cloth_SetupSkeleton(e, "Cloth_0_0", CLOTH_CAPE_N, "Cloth_6_4"))
		{
			e.cloth_slot = Cloth_SlotAlloc();
			if (e.cloth_slot)
			{
				e.cloth_kind = CLOTH_KIND_CAPE;
				Cloth_CapeReadRest(e);
				e.cloth_ok = TRUE;
			}
			else
			{
				skel_delete(e.skeletonindex);
				e.skeletonindex = 0;
			}
		}
		e.cloth_model = e.modelindex; // tried: not again until the model changes
		e.cloth_wearer_model = 0;
	}
	if (!e.cloth_ok)
		return FALSE; // no cloth bones (or the pools are full): the model's rest pose has to do

	if (!w.skeletonindex)
		return FALSE;
	Cloth_FindTags(w, e);
	if (!Cloth_CapeFrame(w, e))
		return FALSE;

	base = (e.cloth_slot - 1) * CLOTH_MAXP;
	sw = cape_sw;
	k = cape_sw / e.cloth_size; // the wearer's size against the cape's (female rig: smaller)
	Cloth_CapeCollar(w, e, base);

	makevectors(e.angles);
	fw = v_forward;
	rt = v_right;
	up = v_up;
	org = e.origin;

	// tremor_cloth_debug 2: twice a second per cape, how it's being simulated (to compare your own with others')
	float dbg = (autocvar_tremor_cloth_debug >= 2 && !(cflags & CLOTH_F_ALWAYS));
	if (dbg)
	{
		if (e.cloth_dbgframe == time)
			e.cloth_dbgcalls += 1;
		else
		{
			if (time >= e.cloth_dbgtime)
			{
				e.cloth_dbgtime = time + 0.5;
				// (builtins take at most 8 parameters: the format + 7 values, anything past that prints as 0)
				print(sprintf("cape w%d%s: jump %.2f sw  cam %.0f  dt %.4f  calls %d  steps/0.5s %d\n",
					w.entnum, (w.entnum == player_localentnum) ? "(local)" : "",
					vlen(cape_fo - e.cloth_anchor) / sw, vlen(cape_fo - getviewprop(VF_ORIGIN)), cltime - e.cloth_lasttime,
					e.cloth_dbgcalls, e.cloth_dbgsteps));
				e.cloth_dbgsteps = 0;
			}
			e.cloth_dbgframe = time;
			e.cloth_dbgcalls = 1;
		}
	}

	// start again: first frame, after a teleport (or the map / doll changed), or too far to simulate
	// (2026-12-07 fix: this also reset on every frame with frametime 0. FTE has those often at high frame rates and
	// when an entity is drawn twice, so every cape was put back to its rest shape all the time and its unspent
	// time thrown away: no simulation step ever ran. A frame where the clock didn't move now just doesn't step.)
	if (!e.cloth_live || vlen(cape_fo - e.cloth_anchor) > CAPE_TELEPORT * sw || !Cloth_Near(cape_fo, cflags)
		|| cltime - e.cloth_lasttime > CAPE_STALE)
	{
		if (dbg)
			print(sprintf("cape w%d%s RESET: live %d  jump %.2f sw  cam %.0f  dt %.4f\n",
				w.entnum, (w.entnum == player_localentnum) ? "(local)" : "", e.cloth_live,
				vlen(cape_fo - e.cloth_anchor) / sw, vlen(cape_fo - getviewprop(VF_ORIGIN)), cltime - e.cloth_lasttime));
		for (i = 0; i < CLOTH_CAPE_N; i++)
		{
			p = Cloth_CapeTarget(base, i);
			cloth_pos[base + i] = p;
			cloth_old[base + i] = p;
			cloth_pin[base + i] = p;
		}
		e.cloth_acc = 0;
		e.cloth_live = Cloth_Near(cape_fo, cflags);
		settle = e.cloth_live;
	}
	if (settle || (e.cloth_live && e.cloth_lasttime != cltime)) // (once a frame, however many times it's drawn)
	{
		// Lag, a correction from the server or a long frame can move the wearer further than the cloth steps can
		// follow. What is beyond a fast run is carried: the whole cape moves along, its shape and swing kept.
		delta = cape_fo - e.cloth_anchor;
		l = vlen(delta);
		lim = CAPE_CARRY * sw * bound(0, cltime - e.cloth_lasttime, 0.05);
		if (l > lim && !settle)
		{
			delta = delta * ((l - lim) / l);
			for (i = 0; i < CLOTH_CAPE_N; i++)
			{
				cloth_pos[base + i] += delta;
				cloth_old[base + i] += delta;
				cloth_pin[base + i] += delta;
			}
		}

		cloth_wind = '0 0 0';
		if (cflags & CLOTH_F_WIND)
		{
			Cloth_WindUpdate();
			cloth_wind = cloth_wind_world;
		}

		// the body's collision shapes, world space
		hips = gettaginfo(w, e.cloth_tag_hips);
		sp2 = gettaginfo(w, e.cloth_tag_spine2);
		sp1 = gettaginfo(w, e.cloth_tag_spine1);
		hd = gettaginfo(w, e.cloth_tag_head);
		nk = cape_fo;
		lul = gettaginfo(w, e.cloth_tag_lupleg);
		rul = gettaginfo(w, e.cloth_tag_rupleg);
		ll = gettaginfo(w, e.cloth_tag_lleg);
		rl = gettaginfo(w, e.cloth_tag_rleg);
		lf = gettaginfo(w, e.cloth_tag_lfoot);
		rf = gettaginfo(w, e.cloth_tag_rfoot);
		la2 = gettaginfo(w, e.cloth_tag_larm);
		ra2 = gettaginfo(w, e.cloth_tag_rarm);
		lfa = gettaginfo(w, e.cloth_tag_lfore);
		rfa = gettaginfo(w, e.cloth_tag_rfore);
		lh = gettaginfo(w, e.cloth_tag_lhand);
		rh = gettaginfo(w, e.cloth_tag_rhand);
		gz = min(lf_z, rf_z) - 0.06 * sw; // the ground, about at the soles (the foot bone is the ankle)

		dt = 1 / max(15, autocvar_tremor_cloth_rate);
		e.cloth_acc = min(e.cloth_acc + bound(0, cltime - e.cloth_lasttime, 0.1), dt * CLOTH_MAXSTEPS); // real time since the last update (frametime can be 0)
		n = floor(e.cloth_acc / dt);
		e.cloth_acc -= n * dt;
		if (settle)
		{
			n = CAPE_SETTLE;
			e.cloth_acc = 0;
		}
		e.cloth_dbgsteps += n; // tremor_cloth_debug 2

		for (step = 1; step <= n; step++)
		{
			a = step / n; // how far through this frame's body movement

			for (i = 0; i < CLOTH_CAPE_N; i++)
			{
				rw = Cloth_CapeTarget(base, i);
				if (i < CLOTH_CAPE_COLS)
				{
					// collar: pinned, moved along with the body over the frame's steps
					p = cloth_pin[base + i] + (rw - cloth_pin[base + i]) * a;
					cloth_old[base + i] = cloth_pos[base + i];
					cloth_pos[base + i] = p;
					continue;
				}

				p = cloth_pos[base + i];
				o = cloth_old[base + i];
				v = (p - o) * CAPE_DAMP;
				l = vlen(v);
				if (l > CAPE_VMAX * sw * dt)
					v = v * (CAPE_VMAX * sw * dt / l);

				// the cloth's facing here, from its neighbours
				r = floor(i / CLOTH_CAPE_COLS);
				c = i - r * CLOTH_CAPE_COLS;
				f1 = cloth_pos[base + r * CLOTH_CAPE_COLS + min(c + 1, CLOTH_CAPE_COLS - 1)] - cloth_pos[base + r * CLOTH_CAPE_COLS + max(c - 1, 0)];
				f2 = cloth_pos[base + min(r + 1, CLOTH_CAPE_ROWS - 1) * CLOTH_CAPE_COLS + c] - cloth_pos[base + (r - 1) * CLOTH_CAPE_COLS + c];
				nrm = crossproduct(f1, f2);
				l = vlen(nrm);
				if (l > 0.0001)
					nrm = nrm * (1 / l);

				// air: the wind against the cloth's own movement, pushing across the cloth only
				rel = cloth_wind * (CAPE_WINDSPEED * sw) - v * (1 / dt);
				l = vlen(rel);
				if (l > CAPE_RELMAX * sw)
					rel = rel * (CAPE_RELMAX * sw / l);
				d = nrm * ((rel * nrm) * CAPE_AERO);
				d_z -= CAPE_GRAVITY * sw;

				o = p;
				p = p + v + d * (dt * dt);

				// weak pull towards the hanging shape, stronger near the collar
				l = CAPE_SHAPE_TOP + (CAPE_SHAPE_BOTTOM - CAPE_SHAPE_TOP) * ((r - 1) / (CLOTH_CAPE_ROWS - 2));
				p = p + (rw - p) * l;

				cloth_old[base + i] = o;
				cloth_pos[base + i] = p;
			}

			// links: stretch (rows and columns) and bend (skip one, down the cape)
			for (iter = 0; iter < CAPE_ITER; iter++)
			{
				for (r = 0; r < CLOTH_CAPE_ROWS; r++)
					for (c = 0; c < CLOTH_CAPE_COLS; c++)
					{
						a = r * CLOTH_CAPE_COLS + c;
						if (c + 1 < CLOTH_CAPE_COLS && r > 0) // (the collar row is pinned at both ends)
							Cloth_Link(base, a, a + 1, FALSE, 1);
						if (r + 1 < CLOTH_CAPE_ROWS)
							Cloth_Link(base, a, a + CLOTH_CAPE_COLS, r == 0, 1);
						if (r + 2 < CLOTH_CAPE_ROWS)
							Cloth_Link(base, a, a + 2 * CLOTH_CAPE_COLS, r == 0, CAPE_BEND);
					}

				// the body
				for (i = CLOTH_CAPE_COLS; i < CLOTH_CAPE_N; i++)
				{
					p = cloth_pos[base + i];

					// behind the body, never in front of it (the side edges may come round a little)
					c = i - floor(i / CLOTH_CAPE_COLS) * CLOTH_CAPE_COLS;
					u = -1 + 2 * c / (CLOTH_CAPE_COLS - 1);
					lim = (CAPE_BACK + CAPE_BACK_SIDE * fabs(u)) * sw;
					l = (p - Cloth_SegPoint(p, hips, nk)) * cape_fhx;
					if (l > lim)
						p = p - cape_fhx * (l - lim);

					p = Cloth_Capsule(p, hips, sp1, CAPE_R_TORSO * sw);
					p = Cloth_Capsule(p, sp1, sp2, CAPE_R_TORSO * sw);
					p = Cloth_Capsule(p, sp2, nk, CAPE_R_CHEST * sw);
					p = Cloth_Capsule(p, sp2, la2, CAPE_R_BLADE * sw);
					p = Cloth_Capsule(p, sp2, ra2, CAPE_R_BLADE * sw);
					p = Cloth_Capsule(p, nk, hd, CAPE_R_HEAD * sw);
					p = Cloth_Capsule(p, lul, ll, CAPE_R_THIGH * sw);
					p = Cloth_Capsule(p, rul, rl, CAPE_R_THIGH * sw);
					p = Cloth_Capsule(p, ll, lf, CAPE_R_SHIN * sw);
					p = Cloth_Capsule(p, rl, rf, CAPE_R_SHIN * sw);
					p = Cloth_Capsule(p, la2, lfa, CAPE_R_ARM * sw);
					p = Cloth_Capsule(p, ra2, rfa, CAPE_R_ARM * sw);
					p = Cloth_Capsule(p, lfa, lh, CAPE_R_FOREARM * sw);
					p = Cloth_Capsule(p, rfa, rh, CAPE_R_FOREARM * sw);
					if (p_z < gz)
					{
						p_z = gz;
						// friction on the ground
						o = cloth_old[base + i];
						p_x = p_x + (o_x - p_x) * 0.5;
						p_y = p_y + (o_y - p_y) * 0.5;
					}
					cloth_pos[base + i] = p;
				}
			}
		}

		// remember where the collar ended up for the next frame's steps
		for (i = 0; i < CLOTH_CAPE_COLS; i++)
			cloth_pin[base + i] = cape_collar[i];
		if (!n)
			for (i = 0; i < CLOTH_CAPE_COLS; i++)
				cloth_pos[base + i] = cloth_pin[base + i]; // no step this frame: keep the collar on the body

		// last resort: nothing hangs further from the collar than the cloth is long
		for (i = CLOTH_CAPE_COLS; i < CLOTH_CAPE_N; i++)
		{
			c = i - floor(i / CLOTH_CAPE_COLS) * CLOTH_CAPE_COLS;
			d = cloth_pos[base + i] - cape_collar[c];
			l = vlen(d);
			lim = vlen(cloth_rest[base + i] - cloth_rest[base + c]) * sw * CAPE_REACH;
			if (l > lim)
			{
				d = d * ((l - lim) / l);
				cloth_pos[base + i] -= d;
				cloth_old[base + i] -= d;
			}
		}
	}
	e.cloth_anchor = cape_fo;
	e.cloth_lasttime = cltime;

	// pose the bones: position, and the turn from the rest orientation to the cloth's orientation here
	for (r = 0; r < CLOTH_CAPE_ROWS; r++)
		for (c = 0; c < CLOTH_CAPE_COLS; c++)
		{
			i = r * CLOTH_CAPE_COLS + c;
			f1 = cloth_pos[base + r * CLOTH_CAPE_COLS + min(c + 1, CLOTH_CAPE_COLS - 1)] - cloth_pos[base + r * CLOTH_CAPE_COLS + max(c - 1, 0)];
			f2 = cloth_pos[base + min(r + 1, CLOTH_CAPE_ROWS - 1) * CLOTH_CAPE_COLS + c] - cloth_pos[base + max(r - 1, 0) * CLOTH_CAPE_COLS + c];
			f1 = normalize(Cloth_DirToLocal(f1, fw, rt, up, 1));
			f2 = Cloth_DirToLocal(f2, fw, rt, up, 1);
			fn = crossproduct(f1, f2);
			if (vlen(fn) < 0.0001)
				fn = cloth_rfn[base + i];
			fn = normalize(fn);
			f2 = crossproduct(fn, f1);

			r1 = cloth_rf1[base + i];
			r2 = cloth_rf2[base + i];
			rnn = cloth_rfn[base + i];
			// the turn R = F * Frest^T (scaled to the wearer), applied to the bone's rest orientation
			b0 = cloth_b0[base + i];
			b1 = cloth_b1[base + i];
			b2 = cloth_b2[base + i];
			p = (f1 * (r1 * b0) + f2 * (r2 * b0) + fn * (rnn * b0)) * k;
			o = (f1 * (r1 * b1) + f2 * (r2 * b1) + fn * (rnn * b1)) * k;
			v = (f1 * (r1 * b2) + f2 * (r2 * b2) + fn * (rnn * b2)) * k;
			Cloth_SetBone(e, e.cloth_bone0 + i, Cloth_ToLocal(cloth_pos[base + i], org, fw, rt, up, sc), p, o, v);
		}
	return TRUE;
};

// ------------------------------------------------------------------ hood

// Read the hood's rest shape (just built) into the pool slot
void(entity e) Cloth_HoodReadRest =
{
	float i, s, base;
	vector p, c, peak;

	s = e.skeletonindex;
	base = (e.cloth_slot - 1) * CLOTH_MAXP;
	peak = skel_get_boneabs(s, e.cloth_bone0 + CLOTH_HOOD_RING);
	e.cloth_size = vlen(peak);
	if (e.cloth_size < 0.001)
		e.cloth_size = 1;

	// the mantle's centre line: the average of the ring
	c = '0 0 0';
	for (i = 0; i < CLOTH_HOOD_RING; i++)
		c += skel_get_boneabs(s, e.cloth_bone0 + i);
	c = c * (1 / CLOTH_HOOD_RING);

	for (i = 0; i < CLOTH_HOOD_N; i++)
	{
		p = skel_get_boneabs(s, e.cloth_bone0 + i);
		cloth_rest[base + i] = p;
		Cloth_ReadBoneRest(e, e.cloth_bone0 + i, base + i);
		if (i < CLOTH_HOOD_RING)
			cloth_pin[base + i] = normalize([p_x - c_x, p_y - c_y, 0]); // outward, model space
		else
			cloth_pin[base + i] = '0 0 0';
	}

	if (autocvar_tremor_cloth_debug)
		print(sprintf("cloth: hood set up, slot %g, first bone %g, size %g, rsign %g\n",
			e.cloth_slot, e.cloth_bone0, e.cloth_size, e.cloth_rsign));
};

// Pose a hood entity. org / fw / rt / up: where it's drawn and its axes (the head bone's, v_forward / v_right /
// v_up from gettaginfo), sc its scale. 2026-12-07 15:16: the hood has NO cloth physics any more (user: it looked
// wrong moving). It's still a skinned model with cloth bones, so every bone is put at its rest place each frame:
// the hood sits rigidly on the head, exactly as modelled. cflags is unused, kept so the callers don't change.
void(entity e, vector org, vector fw, vector rt, vector up, float sc, float cflags) Cloth_HoodUpdate =
{
	float base, i;
	vector p;

	if (e.cloth_model != e.modelindex)
	{
		Cloth_Release(e);
		if (Cloth_SetupSkeleton(e, "HoodRing0", CLOTH_HOOD_N, "HoodPeak"))
		{
			e.cloth_slot = Cloth_SlotAlloc();
			if (e.cloth_slot)
			{
				e.cloth_kind = CLOTH_KIND_HOOD;
				Cloth_HoodReadRest(e);
				e.cloth_ok = TRUE;
			}
			else
			{
				skel_delete(e.skeletonindex);
				e.skeletonindex = 0;
			}
		}
		e.cloth_model = e.modelindex;
	}
	if (!e.cloth_ok)
		return;

	if (!sc)
		sc = 1;
	base = (e.cloth_slot - 1) * CLOTH_MAXP;
	fw = normalize(fw);
	rt = normalize(rt);
	up = normalize(up);

	// every bone at its rest place (model +Y is world -right), translation only, rest orientation
	for (i = 0; i < CLOTH_HOOD_N; i++)
	{
		p = cloth_rest[base + i];
		p = org + (fw * p_x - rt * p_y + up * p_z) * sc;
		Cloth_SetBone(e, e.cloth_bone0 + i, Cloth_ToLocal(p, org, fw, rt, up, sc),
			cloth_b0[base + i], cloth_b1[base + i], cloth_b2[base + i]);
	}
	e.cloth_lasttime = time;
};
