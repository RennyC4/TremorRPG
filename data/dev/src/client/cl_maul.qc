// Mauls (2026-12-27): what the blow does to the ground, for every maul in sight. Client only: it follows the attack clip, so the cracks
// come at the same moment as the hammer. The damage is server/sv_combat.qc (MAUL_*, sh_customdefs.qc).

#define MAUL_FX_DIST 2500
#define MAUL_SHAKE_DIST 420

.float maul_slammed;   // this swing has hit the ground already
float maul_fx;
float maul_shake;      // 0 .. 1, fades
var float autocvar_tremor_camera_shake = 1; // 0 = off

void(entity e, vector cam) Maul_Check =
{
	float d, p;
	vector ahead;

	if (!Is_Maul(e.main_hand))
		return;
	if (!Trail_Swinging(e) || e.frame != frameforname(e.modelindex, "Smash"))
	{
		e.maul_slammed = FALSE;
		return;
	}
	d = frameduration(e.modelindex, e.frame);
	if (d <= 0)
		return;
	p = e.frame1time / d;
	if (p < Attack_HitFraction(3))
	{
		e.maul_slammed = FALSE;
		return;
	}
	if (e.maul_slammed)
		return;
	e.maul_slammed = TRUE;
	if (vlen(e.origin - cam) > MAUL_FX_DIST)
		return;

	makevectors([0, e.angles_y, 0]);
	ahead = e.origin + v_forward * MAUL_AHEAD + '0 0 24';
	traceline(ahead, ahead - '0 0 90', MOVE_NOMONSTERS, e);
	if (trace_fraction >= 1)
		return; // over an edge: nothing to hit
	if (!maul_fx)
		maul_fx = particleeffectnum("maul_slam");
	pointparticles(maul_fx, trace_endpos + trace_plane_normal * 2, trace_plane_normal, 1);

	d = vlen(trace_endpos - vPlayerOrigin);
	if (d < MAUL_SHAKE_DIST)
	{
		maul_shake = max(maul_shake, 1 - 0.8 * (d / MAUL_SHAKE_DIST));
		Gamepad_Rumble(0.9 * maul_shake, 0.4 * maul_shake, 0.3);
	}
};

var float autocvar_tremor_drunk = 0; // seconds left
float drunk_wait;
void() Maul_Update =
{
	entity e;
	vector cam = getproperty(VF_ORIGIN);
	vector ang;
	float a;

	for (e = world; (e = find(e, classname, "player")); )
		Maul_Check(e, cam);
	for (e = world; (e = find(e, classname, "monster")); )
		Maul_Check(e, cam);

	// one too many at the bar (Drink_Have, server/sv_items.qc)
	if (autocvar_tremor_drunk > 0)
	{
		a = min(1, autocvar_tremor_drunk / 25) * bound(0, autocvar_tremor_camera_shake, 2);
		ang = getproperty(VF_ANGLES);
		ang_x += a * 1.6 * sin(cltime * 0.9);
		ang_y += a * 2.6 * sin(cltime * 0.63 + 1);
		ang_z += a * 5.5 * sin(cltime * 0.77 + 2);
		setproperty(VF_ANGLES, ang);
		drunk_wait += frametime;
		if (drunk_wait > 0.5)
		{
			cvar_set("tremor_drunk", ftos(max(0, autocvar_tremor_drunk - drunk_wait)));
			drunk_wait = 0;
		}
	}
	if (maul_shake <= 0.01)
		return;
	a = maul_shake * maul_shake * 2.6 * bound(0, autocvar_tremor_camera_shake, 2);
	ang = getproperty(VF_ANGLES);
	ang_x += a * sin(cltime * 61);
	ang_y += a * 0.6 * sin(cltime * 47 + 1);
	ang_z += a * 0.8 * sin(cltime * 53 + 2);
	setproperty(VF_ANGLES, ang); // for drawing only, like lock-on's
	maul_shake = max(0, maul_shake - frametime * 2.6);
};

// The body goes with the blow (2026-12-28): the Smash clip is made for a club and stops at hip height. With a maul the back leans away while the
// hammer goes up and folds down with it, so the head meets the ground when the damage does. After the skeleton is posed, before the weapon is placed
.float maulbend_model;
.float maulbend_b0, maulbend_b1, maulbend_b2;
void(entity e) Maul_Bend =
{
	float d, p, h, bend;

	if (!e.skeletonindex || !Is_Maul(e.main_hand))
		return;
	if (e.frame != frameforname(e.modelindex, "Smash"))
		return;
	d = frameduration(e.modelindex, e.frame);
	if (d <= 0)
		return;
	if (e.maulbend_model != e.modelindex)
	{
		e.maulbend_model = e.modelindex;
		e.maulbend_b0 = skel_find_bone(e.skeletonindex, "mixamorig:Spine");
		e.maulbend_b1 = skel_find_bone(e.skeletonindex, "mixamorig:Spine1");
		e.maulbend_b2 = skel_find_bone(e.skeletonindex, "mixamorig:Spine2");
	}
	if (!e.maulbend_b0)
		return;
	p = e.frame1time / d;
	h = Attack_HitFraction(3);
	if (p < h * 0.6)
		bend = -14 * Anim_Ease(bound(0, p / (h * 0.6), 1));
	else if (p < h)
		bend = -14 + 58 * Anim_Ease((p - h * 0.6) / (h * 0.4));
	else if (p < h + 0.16)
		bend = 44; // stays down a moment, the weight has to come up again
	else
		bend = 44 * (1 - Anim_Ease(bound(0, (p - h - 0.16) / 0.34, 1)));
	Anim_BendBone(e.skeletonindex, e.maulbend_b0, bend * 0.4);
	Anim_BendBone(e.skeletonindex, e.maulbend_b1, bend * 0.35);
	Anim_BendBone(e.skeletonindex, e.maulbend_b2, bend * 0.25);
};
