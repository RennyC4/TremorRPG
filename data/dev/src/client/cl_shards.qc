//
// Potion shards (server/sv_shards.qc): a glowing crystal that turns above the ground. Teal = Vessel Shard, violet = Essence Shard
//
#define SHARD_SCALE 0.5

void(vector o, vector r, vector u, vector col, float a) Shard_Quad =
{
	R_BeginPolygon("tremor_shardglow", 0, FALSE);
	R_PolygonVertex(o - r + u, '0 0', col, a);
	R_PolygonVertex(o + r + u, '1 0', col, a);
	R_PolygonVertex(o + r - u, '1 1', col, a);
	R_PolygonVertex(o - r - u, '0 1', col, a);
	R_EndPolygon();
};

float() Shard_PreDraw =
{
	float fade = Net_FadeFactor(self, NET_CLASS_SCENERY);
	if (fade <= 0)
		return PREDRAW_NEXT;

	self.angles_y = cltime * 40;
	setorigin(self, self.oldorigin + [0, 0, 30 + sin(cltime * 1.7 + self.cnt) * 4]);
	self.alpha = fade;
	self.drawflags |= 7;
	self.abslight = 600; // shines by itself, day and night

	// the glow, facing the viewer, and a faint shaft of light to be spotted by
	vector gcol = Shard_IsVessel(self.cnt) ? '0.3 0.95 0.85' : '0.75 0.4 1';
	makevectors(getproperty(VF_ANGLES));
	float pulse = 0.5 + 0.12 * sin(cltime * 2.3);
	Shard_Quad(self.origin + '0 0 10', v_right * 48, v_up * 48, gcol, pulse * fade);
	Shard_Quad(self.origin + '0 0 90', v_right * 16, '0 0 170', gcol, 0.35 * pulse * fade);

	float near = vlen(self.origin - getproperty(VF_ORIGIN));
	if (near < 900)
	{
		dynamiclight_add(self.origin, 130 + sin(cltime * 2.3) * 15, gcol * 0.8);
	}
	return PREDRAW_AUTOADD;
};

void(float isnew) Shard_Parse =
{
	self.cnt = readbyte();
	self.oldorigin_x = readcoord();
	self.oldorigin_y = readcoord();
	self.oldorigin_z = readcoord();
	if (isnew)
	{
		self.classname = "potion_shard";
		self.movetype = MOVETYPE_NONE;
		self.solid = SOLID_NOT;
		setmodel(self, Shard_IsVessel(self.cnt) ? "models/crystal_teal.glb" : "models/crystal_violet.glb");
		self.scale = SHARD_SCALE;
			self.drawmask = MASK_ENGINE;
		self.predraw = Shard_PreDraw;
	}
	setorigin(self, self.oldorigin);
};

void() Shards_Precache =
{
	precache_model("models/crystal_teal.glb");
	precache_model("models/crystal_violet.glb");
};
