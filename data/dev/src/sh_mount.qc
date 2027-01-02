// Horses (2026-12-29). A horse is an item: use it to mount, use it again (or fight, block, dodge, crouch, swim, get hit) to be on foot.
// Earned like a mount should be: riding lessons cost gold and need a level, the first horse is the reward of a quest (Harlan's stable, Elderfen).
// Server: server/sv_mount.qc. Client: client/cl_mount.qc. Models: tools/giants/horse.py, rider clips: tools/anim/make_ride.py.

#define PMNET_MOUNT 8         // player net flags (sh_physics.qc): kind of horse * 8, 0..7
#define MOUNT_KINDS 3
#define MOUNT_SPEED1 400      // sprint is 300 and costs stamina, a horse costs none
#define MOUNT_SPEED2 500      // Master Riding Lesson
#define MOUNT_LEVEL1 20
#define MOUNT_LEVEL2 40
#define MOUNT_HEADROOM 86     // rider's head over the ground

// Which horse an item is, 0 = none
float(string item) Mount_Kind =
{
	switch (item)
	{
	case "Chestnut Horse": return 1;
	case "Grey Horse": return 2;
	case "Black Horse": return 3;
	}
	return 0;
};

// Earned horses (quest rewards: Chestnut, Black) are bound to whoever
// earned them: they cannot be sold, dropped or guild-banked, so the
// earn gate can't be handed to another character. The Grey is bought
// from Harlan and stays transferable like any bought gear.
float(string item) Mount_Earned =
{
	return (item == "Chestnut Horse" || item == "Black Horse");
};

string(float kind) Mount_Item =
{
	switch (kind)
	{
	case 2: return "Grey Horse";
	case 3: return "Black Horse";
	}
	return "Chestnut Horse";
};

string(float kind) Mount_Model =
{
	switch (kind)
	{
	case 2: return "models/horse_grey.glb";
	case 3: return "models/horse_black.glb";
	}
	return "models/horse_chestnut.glb";
};

// Which lesson an item is, 0 = none
float(string item) Mount_Lesson =
{
	switch (item)
	{
	case "Riding Lesson": return 1;
	case "Master Riding Lesson": return 2;
	}
	return 0;
};
