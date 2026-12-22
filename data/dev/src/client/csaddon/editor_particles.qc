
static float cureffect;
static float curmodified;
const textfield_linedesc_t fields[100] =
{
	{"shader", "shader <shadername>\\n{\\nshaderbody\\n}"},
	{"texture", "texture <shadername>"},
	{"tcoords", "tcoords <s1> <t1> <s2> <t2> [coordscale] [randcount] [randsinc]\ncoordscale is an optional divisor for more readable numbers.\nrandcount is a the number of images used in particlefont image.\nrandsinc is the amount to add to s coords to display each sequential randomized image."},
	{"rotationstart", "rotationstart <minangle> [maxangle]\nan angle of 45 will give you a particle aligned to screen coords"},
	{"rotationspeed", "rotationspeed <min> <max>\nspecifies a range of rotational speeds. You probably want to set the min value as negative."},
	{"beamtexstep",	"beamtexstep <documentme>"},
	{"scale",	"scale <min> [max]\nValues are 4 times higher than quake units"},
	{"scalerand",	"use scale instead"},
	{"scalefactor",	"scalefactor <factor>\nHow much the particle shrinks with distance.\n1=true scaling"},
	{"scaledelta",	"scaledelta <changepersecond>\nHow much the particle's scale changes per second"},
	{"step",	"step <dist>\nworld distance between each particle within a particle trail."},
	{"count",	"count <multiplier>\nProvides a multiplier value independant from the particle() builtin or other mechanisms"},
	{"alpha",	"alpha <val>\nInitial opacity of particle. 0 is invisible, 1 is fully visible."},
	{"alphachange",	"depricated. use alphadelta"},
	{"alphadelta",	"alphadelta <alphapersecond>\n How much the alpha value changes per second"},
	{"die",	"die <min> [max]\nHow long the particle lives for"},
	{"diesubrand",	"depricated. use die"},
	{"randomvel",	"<documentme>"},
	{"veladd",	"<documentme>"},
	{"orgadd",	"<documentme>"},
	{"friction",	"<documentme>"},
	{"gravity",	"gravity <grav>\nParticle's downwards velocity will be increased by this much per second"},
	{"clipbounce",	"<documentme>"},
	{"assoc",	"assoc <othereffectname>\nWhen the effect is spawned, the associated effect will also be spawned. Can chain."},
	{"inwater",	"inwater <othereffectname>\nIf the particle effect is spawned underwater, the named effect will be used instead."},
	{"model",	"model <modelname> <firstframe> <lastframe> <framerate> <alpha>\nSpawns a the sprite/model when the effect is spawned.\nCan be specified multiple times and a random model line will be used.\nModels with only 1 frame will animate skins instead."},
	{"colorindex",	"colourindex <min> <max>\nIf set, the particle's colour will be set to this palette index instead of the particle's rgb field."},
	{"colorrand",	"depricated"},
	{"citracer",	"citracer\nFlag that syncronizes colorindex-based palette indexes with spawn ordering ala quake."},
	{"red",	"depricated, use rgb."},
	{"green",	"depricated, use rgb."},
	{"blue",	"depricated, use rgb."},
	{"rgb",	"rgb <red> <green> <blue>\nInitial colour of particle, in a scale of 0 to 255."},
	{"reddelta",	"depricated, use rgbdelta."},
	{"greendelta",	"depricated, use rgbdelta."},
	{"bluedelta",	"depricated, use rgbdelta."},
	{"rgbdelta",	"rgbdelta <red> <green> <blue>\nSpecifies the change in particle colours over a second of time. The effective range is 0 to 255, but larger values might be needed for short-lived effects."},
	{"rgbdeltatime",	"rgbdeltatime <age>\nOnce the particle reaches this age, its rgb values will stop changing."},
	{"redrand",	"depricated"},
	{"greenrand",	"depricated"},
	{"bluerand",	"depricated"},
	{"rgbrand",	"rgbrand <red> <green> <blue>\nThis rgb value will be multiplied by a random value between 0 and 1 and added to the particle's initial rgb value. All three channels channels are scaled independantly."},
	{"rgbrandsync",	"rgbrandsync <red> <green> <blue>\nThis rgb value will be multiplied by a random value between 0 and 1 and added to the particle's initial rgb value. All three channels will be scaled the same."},
	{"redrandsync",	"depricated"},
	{"greenrandsync",	"depricated"},
	{"bluerandsync",	"depricated"},
	{"stains",	"stains <radius>\nSpecifies a multiplier for the radius of a stain if the particle impacts upon a wall"},
	{"blend",	"blend <blendmode>\nOne of add, subtract, blendcolour, or blendalpha. Particles with additive blend modes will render fastest due to no depth sorting requirement."},
	{"spawnmode",	"<documentme>"},
	{"type",	"type <rendertype>\nOne of:\nbeam - quads generated between particles\nspark - a single line drawn in direction of motion\nsparkfan - triangle fan oriented in direction of motion\ntexturedspark - quads extruded along line of motion\ndecal - motionless effect that attaches to surfaces around the center of the effect\nnormal - simple screen-facing quad"},
	{"isbeam",	"depricated, use type."},
	{"spawntime",	"<documentme>"},
	{"spawnchance",	"<documentme>"},
	{"cliptype",	"<documentme>"},
	{"clipcount",	"<documentme>"},
	{"emit",	"<documentme>"},
	{"emitinterval",	"<documentme>"},
	{"emitintervalrand",	"<documentme>"},
	{"emitstart",	"<documentme>"},
	{"areaspread",	"<documentme>"},
	{"areaspreadvert",	"<documentme>"},
	{"offsetspread",	"<documentme>"},
	{"offsetspreadvert",	"<documentme>"},
	{"spawnorg",	"<documentme>"},
	{"spawnvel",	"<documentme>"},
	{"spawnparm1",	"<documentme>"},
	{"spawnparm2",	"<documentme>"},
	{"up",	"<documentme>"},
	{"rampmode",	"<documentme>"},
	{"rampindexlist",	"<documentme>"},
	{"rampindex",	"<documentme>"},
	{"ramp",	"<documentme>"},
	{"perframe",	"<documentme>"},
	{"averageout",	"<documentme>"},
	{"nostate",	"<documentme>"},
	{"nospreadfirst",	"<documentme>"},
	{"nospreadlast",	"<documentme>"},
	{"lightradius",	"<documentme>"},
	{"lightradiusfade",	"<documentme>"},
	{"lightradiusrgb",	"<documentme>"},
	{"lightradiusrgbfade",	"<documentme>"},
	{"lighttime",	"<documentme>"},
	{__NULL__}
};


strip static textfield_t tf_particle;

#define MAXPARTICLETYPES 512	//haze.cfg alone has 275 effects; 200 overflowed pdesc[]
typedef struct
{
	string efname;
	int start;
	int end;
} particledesc_t;
strip particledesc_t pdesc[MAXPARTICLETYPES];
int numptypes;
string particlesfile;
float editor_particles_dirty;	//unsaved particle edits (synced in overlay)
static float particles_loaded_ok;	//FALSE if set file missing/unread: save is blocked, never truncate
static float particles_overflow;	//effects beyond MAXPARTICLETYPES (indexed list truncated, file text intact)
static float particles_dupes;		//duplicate r_part names in the loaded set
static string particles_loaded_path;	//gamedir-relative path of loaded set, e.g. haze.cfg
static string particles_loaded_set;	//set name that particlesfile actually came from
static string particles_status;
static float particles_status_kind;	//0 info, 1 ok, 2 warn/error
static float particles_list_scroll;
static string particles_search_seen;
static float particles_set_focus_seen;
static float particles_init_done;
static string particles_insert_keys[5] = {"rgb 255 255 255", "scale 8", "die 1", "alpha 1", "blend add"};
//search slots: ents uses 0/1, particles uses 2 (effect filter) and 3 (set name)
#define CA_SLOT_PARTICLE_SEARCH 2
#define CA_SLOT_PARTICLE_SET 3

static void(string msg, float kind) particles_set_status =
{
	particles_status = msg;
	particles_status_kind = kind;
	print(msg, "\n");
};

//TRUE while the effect body textfield has an active cursor (shell typing gate)
float() editor_particles_editing =
{
	return tf_particle.cursorline >= 0;
};

//set name -> gamedir-relative file path. "weapons" -> particles/weapons.cfg
//(legacy). "haze" -> haze.cfg (gamedir root, where Tremor keeps it: repo
//data/haze.cfg, exec'd by cl_main). Any name containing "/" or ending ".cfg"
//is used as a path as-is (".cfg" appended if missing).
//
//FOPEN SANDBOX (verified against FTE QC_FixFileName + repo layout):
//gamedir is data/ (default.fmf basegame). QC fopen always prefixes "data/",
//so fopen WRITE "haze.cfg" lands in data/data/haze.cfg, NOT the data/haze.cfg
//the engine execs, and fopen READ "haze.cfg" only finds that data/data shadow
//(root .cfg files get no read fallback, anti-password rule). That was the
//data/data bug. Load therefore prefers search_fopen, which opens the real
//gamedir file (data/haze.cfg) directly; save still cannot escape the sandbox,
//so it writes data/data/<path> (+ .bak there) and says so exactly - copy it
//over data/<path> to ship. Same convention explains data/data/{itm,npc,chr}.
static string(string descname) particle_set_path =
{
	if (descname == "haze")
		return "haze.cfg";
	if (strstrofs(descname, "/") >= 0 || substring(descname, -4, 4) == ".cfg")
	{
		if (substring(descname, -4, 4) == ".cfg")
			return descname;
		return strcat(descname, ".cfg");
	}
	return strcat("particles/", descname, ".cfg");
};
//where a QC fopen WRITE of this path actually lands on disk (repo-relative)
static string(string path) particle_disk_write_path =
{
	return strcat("data/data/", path);
};
//where the engine reads it from (repo-relative)
static string(string path) particle_disk_read_path =
{
	return strcat("data/", path);
};

static entity ptrailent;

static float(string descname) saveparticle;
static void() applyparticles;

static void(float newef) selecteffect =
{
	if (!numptypes)
	{
		cureffect = -1;
		return;
	}
	if (newef >= numptypes)
		newef = numptypes - 1;
	if (newef < 0)
		newef = 0;
	newef = floor(newef);
	if (newef == cureffect)
		return;

	//never silently discard an unsaved edit: apply + save to the set it
	//came from (particles_loaded_set, never the possibly-changed cvar).
	//Unedited effects do not autosave.
	if (tf_particle.dirty)
		applyparticles();
	if (curmodified)
	{
		if (!saveparticle(particles_loaded_set))
		{
			particles_set_status("Switch blocked: unsaved edit could not be saved (see above)", 2);
			return;	//stay on this effect, keep the edit
		}
	}
	curmodified = FALSE;
	editor_particles_dirty = FALSE;

	cureffect = (int)newef;
	textfield_fill(&tf_particle, substring(particlesfile, pdesc[cureffect].start, pdesc[cureffect].end - pdesc[cureffect].start));
	if (tf_particle.truncated)
		particles_set_status(sprintf("WARNING: %s body exceeds 200 lines - save blocked to avoid losing lines", pdesc[cureffect].efname), 2);

	if (ptrailent)
		remove(ptrailent);
	ptrailent = world;
};

static int(string src, int *start) skipblock =
{
	string line;
	int ls, le;
	int level;
	ls = *start;
	level = 0;
	/*parse a string from the start of one { to its closing }*/
	while(1)
	{
		le = strstrofs(particlesfile, "\n", ls);
		if (le < 0)
			break;
		line = substring(particlesfile, ls, le - ls);
		tokenize_console(line);
		line = argv(0);
		if (line == "{")
		{
			if (!level)
				*start = le+1;
			level += 1;
		}
		else if (line == "}")
		{
			if (level == 1)
				return ls;
			if (level > 0)
				level -= 1;
		}
		else if (!level)
			return le+1;
		ls = le+1;
	}
	return ls;
};

static void() updateloadedparticles =
{
	string line;
	int ls, le, ce, i, j;
	ce = cureffect;
	while(numptypes > 0)
	{
		numptypes -= 1;
		strunzone(pdesc[numptypes].efname);
		pdesc[numptypes].efname = __NULL__;
	}
	particles_overflow = 0;
	particles_dupes = 0;
	ls = 0;
	while(1)
	{
		le = strstrofs(particlesfile, "\n", ls);
		if (le < 0)
			break;
		if (le - ls > 7)
		{
			if (substring(particlesfile, ls, 6) == "r_part")
			{
				line = substring(particlesfile, ls, le - ls);
				tokenize_console(line);
				if (argv(0) == "r_part")
				{
					if (numptypes >= MAXPARTICLETYPES)
					{
						//index full: count it, never write past pdesc[].
						//File text is untouched, so save still preserves these.
						particles_overflow += 1;
					}
					else
					{
						pdesc[numptypes].efname = strzone(argv(1));
						pdesc[numptypes].start = le+1;
						le = skipblock(particlesfile, &pdesc[numptypes].start);
						pdesc[numptypes].end = le;
						numptypes += 1;
					}
				}
			}
		}
		ls = le+1;
	}
	//duplicate r_part names: later definitions override earlier ones in the
	//engine, so editing an earlier duplicate may not take effect - warn.
	for (i = 0; i < numptypes; i++)
	{
		for (j = i + 1; j < numptypes; j++)
		{
			if (pdesc[i].efname == pdesc[j].efname)
				particles_dupes += 1;
		}
	}
	cureffect = -1;
	selecteffect(ce);
};
static float(int ef) particle_is_dupe =
{
	local int i;
	if (ef < 0 || ef >= numptypes)
		return FALSE;
	for (i = 0; i < numptypes; i++)
	{
		if (i != ef)
		{
			if (pdesc[i].efname == pdesc[ef].efname)
				return TRUE;
		}
	}
	return FALSE;
};

//read a whole gamedir file via search_fopen (bypasses the fopen data/
//sandbox + root-.cfg fallback ban, so data/haze.cfg itself is readable).
//Returns "" if not found. fgets on a search handle is line-based.
static string(string path) particle_read_gamedir =
{
	local searchhandle h;
	local filestream f;
	local string out, line;
	local float guard;
	out = "";
	h = search_begin(path, 0, TRUE);
	if (h < 0)
		return "";
	if (search_getsize(h) <= 0)
	{
		search_end(h);
		return "";
	}
	f = search_fopen(h, 0);
	search_end(h);
	if (f < 0)
		return "";
	guard = 0;
	for (;;)
	{
		line = fgets(f);
		if (!line)
			break;
		out = strcat(out, line, "\n");
		guard += 1;
		if (guard > 40000)
			break;
	}
	fclose(f);
	return out;
};

static void(string descname) loadparticles =
{
	filestream f;
	string path;
	string content;
	string source;

	/*kill old string*/
	if notnull(particlesfile)
		strunzone(particlesfile);
	particlesfile = strzone("");
	cureffect = -1;
	numptypes = 0;
	particles_loaded_ok = FALSE;
	curmodified = FALSE;
	editor_particles_dirty = FALSE;
	particles_loaded_path = __NULL__;
	particles_loaded_set = descname;
	textfield_clean(&tf_particle);

	if (descname != "")
	{
		path = particle_set_path(descname);
		particles_loaded_path = strzone(path);
		content = particle_read_gamedir(path);
		source = particle_disk_read_path(path);
		if (content == "")
		{
			//fall back to QC fopen (finds data/data/<path> shadow, and
			//particles/*.cfg via the engine read fallback)
			f = fopen(path, FILE_READNL);
			if (f >= 0)
			{
				content = fgets(f);
				fclose(f);
				source = particle_disk_write_path(path);
			}
		}
		if (content != "")
		{
			strunzone(particlesfile);
			particlesfile = strzone(content);
			particles_loaded_ok = TRUE;
			particles_set_status(strcat("Loaded ", source), 1);
			if (fexists(path))
			{
				if (source == particle_disk_read_path(path))
					print("Note: sandbox shadow ", particle_disk_write_path(path),
						" also exists; loaded the real ", source, " instead.\n");
			}
		}
		else
			particles_set_status(strcat("Particle set not found: ", particle_disk_read_path(path), " (save blocked)"), 2);
	}

	/*and find out where the particles are*/
	updateloadedparticles();
	if (particles_overflow)
		print(sprintf("WARNING: %g effects beyond %g cap not indexed (file itself intact)\n", particles_overflow, (float)MAXPARTICLETYPES));
	if (particles_dupes)
		print(sprintf("WARNING: %g duplicate r_part name(s) in set - later definitions override earlier ones\n", particles_dupes));

	if (particles_loaded_ok)
	{
		localcmd(particlesfile);
		localcmd("\n");
	}
};

//Save splices ONLY the edited effect body back into the loaded file text, so
//comments, unknown keys and all other effects are preserved verbatim.
//Cross-file guard: descname must be the set particlesfile was loaded from;
//a changed tremor_ca_particleset can never receive the old set's splice. Before
//overwriting, the pre-edit loaded text is written to <path>.bak (sandbox
//data/data/<path>.bak); if the backup cannot be made, save is aborted.
//Splice write itself is non-atomic (fopen truncates on fclose in FTE, the
//buffer is written in one go) - the .bak is the recovery path, kept as-is.
static float(string descname) saveparticle =
{
	filestream f;
	string newfile;
	string path;

	if (cureffect < 0 || cureffect >= numptypes)
	{
		particles_set_status("Particle save blocked: no effect selected.", 2);
		return FALSE;
	}
	if (!particles_loaded_ok || descname == "")
	{
		particles_set_status("Particle save blocked: set was not loaded from disk.", 2);
		return FALSE;
	}
	if (descname != particles_loaded_set)
	{
		particles_set_status(strcat("Particle save BLOCKED: edit belongs to set '",
			particles_loaded_set, "', refusing to write it over '", descname, "'."), 2);
		return FALSE;
	}
	if (tf_particle.truncated)
	{
		particles_set_status("Particle save blocked: effect body exceeds 200-line textfield cap.", 2);
		return FALSE;
	}
	path = particle_set_path(descname);
	if (path != particles_loaded_path)
	{
		particles_set_status("Particle save BLOCKED: loaded path mismatch.", 2);
		return FALSE;
	}

	/*backup the pre-edit loaded text first*/
	f = fopen(strcat(path, ".bak"), FILE_WRITE);
	if (f < 0)
	{
		particles_set_status(strcat("Particle save aborted: cannot write backup ",
			particle_disk_write_path(strcat(path, ".bak"))), 2);
		return FALSE;
	}
	fputs(f, particlesfile);
	fclose(f);

	newfile = textfield_strcat(&tf_particle);
	newfile = strcat(substring(particlesfile, 0, pdesc[cureffect].start), newfile, substring(particlesfile, pdesc[cureffect].end, -1));

	f = fopen(path, FILE_WRITE);
	if (f < 0)
	{
		particles_set_status(strcat("Particle save FAILED: cannot write ",
			particle_disk_write_path(path), " (backup at ",
			particle_disk_write_path(strcat(path, ".bak")), ")"), 2);
		return FALSE;
	}
	fputs(f, newfile);
	fclose(f);

	strunzone(particlesfile);
	particlesfile = strzone(newfile);
	curmodified = FALSE;
	editor_particles_dirty = FALSE;
	tf_particle.dirty = FALSE;
	particles_set_status(strcat("Saved ", particle_disk_write_path(path),
		" (backup ", particle_disk_write_path(strcat(path, ".bak")),
		") - copy over ", particle_disk_read_path(path), " to ship"), 1);

	/*and recalculate where the particles are*/
	updateloadedparticles();
	return TRUE;
};

static void() applyparticles =
{
	string sln;
	int i;
	if (!tf_particle.dirty)
		return;
	if (cureffect < 0 || cureffect >= numptypes)
		return;
	if (tf_particle.truncated)
	{
		particles_set_status("Apply blocked: effect body exceeds 200-line cap.", 2);
		return;
	}
	localcmd("r_part \"");
	localcmd(pdesc[cureffect].efname);
	localcmd("\"\n{\n");
	textfield_localcmd(&tf_particle);
	localcmd("}\n");

	sln = strcat("+", pdesc[cureffect].efname);
	for (i = cureffect + 1; i < numptypes; i+=1)
	{
		if (pdesc[i].efname == sln)
		{
			localcmd("r_part \"");
			localcmd(pdesc[i].efname);
			localcmd("\"\n{\n");
			localcmd(substring(particlesfile, pdesc[i].start, pdesc[i].end - pdesc[i].start));
			localcmd("}\n");
		}
	}
	tf_particle.dirty = FALSE;
	curmodified = TRUE;
	editor_particles_dirty = TRUE;
};

//explicit Save button / set switch: apply pending text, then splice-save.
//Failure is surfaced in the status line and the edit is kept.
static float() particles_save_now =
{
	if (tf_particle.dirty)
		applyparticles();
	if (!curmodified)
	{
		particles_set_status("Nothing to save (no unsaved edit)", 0);
		return TRUE;
	}
	return saveparticle(particles_loaded_set);
};

//load a (possibly different) set, saving any unsaved edit to its own set
//first; if that save fails the switch is refused and the cvar restored.
static void(string newset) particles_switch_set =
{
	if (newset == particles_loaded_set)
	{
		if (particles_loaded_ok)
			return;
	}
	if (tf_particle.dirty)
		applyparticles();
	if (curmodified)
	{
		if (!saveparticle(particles_loaded_set))
		{
			cvar_set("tremor_ca_particleset", particles_loaded_set);
			ca_search_text[CA_SLOT_PARTICLE_SET] = particles_loaded_set;
			particles_set_status("Set switch refused: unsaved edit could not be saved", 2);
			return;
		}
	}
	cvar_set("tremor_ca_particleset", newset);
	ca_search_text[CA_SLOT_PARTICLE_SET] = newset;
	particles_list_scroll = 0;
	if (newset == "")
		particles_set_status("Particle set unloaded (empty name)", 0);
	loadparticles(newset);
};

static float(string name, string filter) particle_match =
{
	if (filter == "")
		return TRUE;
	if (strstrofs(strtolower(name), strtolower(filter)) >= 0)
		return TRUE;
	return FALSE;
};

float(float keyc, float unic, vector m) editor_particles_key =
{
	//middle mouse: test-spawn trail at cursor. Always consumed here so it
	//can never fall through to a game target bind (shell also consumes
	//unclaimed MMB + its keyup; mousedown=3 is cleared by the shell).
	if (keyc == K_MOUSE3)
	{
		if (!ca_over_panel(m))
		{
			mousedown = 3;
			applyparticles();
		}
		return TRUE;
	}
	if (keyc == K_MOUSE1)
		return FALSE;	//panel clicks consumed by ca_ui widgets in overlay;
				//world clicks are the shell's (look/place), not ours
	//typing into the effect body: route by active cursor, not mouse hover,
	//so moving the mouse away mid-edit does not leak keys to binds.
	//(Set/search fields are ca_search slots; the shell routes those first.)
	if (tf_particle.cursorline >= 0)
	{
		if (textfield_key(&tf_particle, keyc, unic, m))
			return TRUE;
	}
	if (keyc == K_ESCAPE)
		return FALSE;	//shell closes the editor
	return FALSE;
};

void(vector mousepos) editor_particles_overlay =
{
	local float s, rowh, btnh, x, y, w, h, i, ef, shown, total, content_h;
	local float list_y, list_h, firstrow, rx, rw;
	local vector pos, size, t, o, tfpos, scol;
	local string setname, filter;
	local float ry, bw, gap, k;
	s = ca_scale_f;
	rowh = ca_row_h();
	btnh = ca_btn_h();

	//first open: default to haze (275 effects) if no set was chosen
	if (!particles_init_done)
	{
		particles_init_done = TRUE;
		if (cvar_string("tremor_ca_particleset") == "")
			cvar_set("tremor_ca_particleset", "haze");
		ca_search_text[CA_SLOT_PARTICLE_SET] = cvar_string("tremor_ca_particleset");
		ca_search_cursor[CA_SLOT_PARTICLE_SET] = strlen(ca_search_text[CA_SLOT_PARTICLE_SET]);
		particles_loaded_set = "";
	}
	setname = cvar_string("tremor_ca_particleset");

	//set-name field commit: ca_ui unfocuses on Enter/Esc/click-away and the
	//frozen API cannot tell them apart, so focus-loss with changed text is
	//the commit (Enter-to-load, never per-keystroke). Load button also works.
	if (particles_set_focus_seen)
	{
		if (ca_search_focus != CA_SLOT_PARTICLE_SET)
		{
			particles_set_focus_seen = FALSE;
			if (ca_search_text[CA_SLOT_PARTICLE_SET] != particles_loaded_set)
				particles_switch_set(ca_search_text[CA_SLOT_PARTICLE_SET]);
			setname = cvar_string("tremor_ca_particleset");
		}
	}
	if (ca_search_focus == CA_SLOT_PARTICLE_SET)
		particles_set_focus_seen = TRUE;

	//console changed tremor_ca_particleset while a set is loaded: reload the new
	//set (saving/refusing per particles_switch_set), never splice old->new
	if (setname != particles_loaded_set)
	{
		if (ca_search_focus != CA_SLOT_PARTICLE_SET)
			particles_switch_set(setname);
	}
	if (curmodified || tf_particle.dirty)
		editor_particles_dirty = TRUE;
	else
		editor_particles_dirty = FALSE;

	//--- left panel: set field + Load, search, effect list ---
	x = 8 * s;
	y = ca_top_h() + 8 * s;
	w = 300 * s;
	h = vidsize_y - ca_top_h() - ca_bottom_h() - 16 * s;
	pos = [x, y, 0];
	size = [w, h, 0];
	ca_panel(pos, size, sprintf("Particles (%i)", numptypes));
	y += rowh + 6 * s;
	x += 8 * s;
	w -= 16 * s;
	ca_search_field(CA_SLOT_PARTICLE_SET, [x, y, 0], [w - 76 * s, btnh, 0],
		"set: haze / weapons / path.cfg");
	if (ca_hovered([x, y, 0], [w - 76 * s, btnh, 0]))
		ca_tooltip("Particle set name - Enter or Load to switch (no per-keystroke reload)");
	if (ca_button([x + w - 68 * s, y, 0], [68 * s, btnh, 0], "Load", FALSE, FALSE))
	{
		ca_search_focus = -1;
		particles_set_focus_seen = FALSE;
		particles_switch_set(ca_search_text[CA_SLOT_PARTICLE_SET]);
	}
	y += btnh + 4 * s;
	if notnull(particles_loaded_path)
		ca_text([x, y, 0], rowh, ca_clip(strcat(particle_disk_read_path(particles_loaded_path),
			sprintf("  (%i effects)", numptypes)), w), CA_TEXT_2);
	else
		ca_text([x, y, 0], rowh, "No set loaded", CA_WARN);
	y += rowh;
	if (!particles_loaded_ok)
	{
		if (setname != "")
			ca_text([x, y, 0], rowh, "SET NOT LOADED - save blocked", CA_DANGER);
		y += rowh;
	}
	else if (particles_overflow)
	{
		ca_text([x, y, 0], rowh, sprintf("WARNING: %g effects past cap not shown", particles_overflow), CA_DANGER);
		y += rowh;
	}
	else if (particles_dupes)
	{
		ca_text([x, y, 0], rowh, sprintf("WARNING: %g duplicate effect name(s)", particles_dupes), CA_WARN);
		y += rowh;
	}
	ca_search_field(CA_SLOT_PARTICLE_SEARCH, [x, y, 0], [w, btnh, 0],
		"Search effects...");
	y += btnh + 4 * s;
	filter = ca_search_text[CA_SLOT_PARTICLE_SEARCH];
	if (filter != particles_search_seen)
	{
		particles_search_seen = filter;
		particles_list_scroll = 0;
	}
	total = 0;
	for (i = 0; i < numptypes; i++)
	{
		if (particle_match(pdesc[(int)i].efname, filter))
			total += 1;
	}
	list_y = y;
	list_h = pos_y + size_y - y - 8 * s;
	if (list_h < rowh * 3)
		list_h = rowh * 3;
	content_h = total * rowh;
	ca_list_begin("pt_effects", [x, list_y, 0], [w, list_h, 0], content_h, particles_list_scroll);
	firstrow = floor(particles_list_scroll / rowh);
	shown = 0;
	ef = 0;
	for (i = 0; i < numptypes; i++)
	{
		if (!particle_match(pdesc[(int)i].efname, filter))
			continue;
		if (ef >= firstrow)
		{
			ry = list_y + ef * rowh - particles_list_scroll;
			if (ry < list_y + list_h)
			{
				if (ry + rowh > list_y)
				{
					if (ca_row([x, ry, 0], [w - 12 * s, rowh, 0],
						pdesc[(int)i].efname, i == cureffect))
						selecteffect(i);
					shown += 1;
				}
			}
		}
		ef += 1;
	}
	if (total == 0)
		ca_text([x, list_y, 0], rowh, "No effects match", CA_TEXT_2);
	ca_list_end([x, list_y, 0], [w, list_h, 0], content_h, particles_list_scroll);

	//--- right panel: grouped inspector + body textfield + Test/Save ---
	rx = 316 * s;
	rw = 560 * s;
	if (rx + rw > vidsize_x - 8 * s)
		rw = vidsize_x - 8 * s - rx;
	if (rw < 320 * s)
		rw = 320 * s;
	pos = [rx, ca_top_h() + 8 * s, 0];
	size = [rw, h, 0];
	if (cureffect >= 0 && cureffect < numptypes)
		ca_panel(pos, size, sprintf("Effect: %s", pdesc[cureffect].efname));
	else
		ca_panel(pos, size, "Effect: none");
	x = rx + 8 * s;
	w = rw - 16 * s;
	y = pos_y + rowh + 6 * s;
	//group: identity
	if (cureffect >= 0 && cureffect < numptypes)
	{
		ca_text([x, y, 0], rowh, sprintf("#%i of %i%s%s", (int)cureffect + 1i, numptypes,
			particle_is_dupe(cureffect) ? "  DUPLICATE NAME" : "",
			(curmodified || tf_particle.dirty) ? "  *UNSAVED*" : ""),
			particle_is_dupe(cureffect) ? CA_WARN : CA_TEXT_1);
	}
	else
		ca_text([x, y, 0], rowh, "Click an effect in the list", CA_TEXT_2);
	y += rowh;
	ca_text([x, y, 0], rowh, "Body (r_part keys - click to edit, MMB previews):", CA_TEXT_2);
	y += rowh;
	//body textfield; panel click places the cursor via the recorded click
	{
		tfpos = [x, y, 0];
		if (ca_click_pending)
		{
			if (ca_in_rect(tfpos, [w, h * 0.55, 0], ca_click_pos))
			{
				if (ca_search_focus < 0)
				{
					textfield_key(&tf_particle, K_MOUSE1, 0, ca_click_pos - tfpos);
					ca_click_pending = FALSE;
				}
			}
		}
		textfield_draw(tfpos, &tf_particle, &fields[0]);
		y += h * 0.55;
	}
	//group: quick-insert common keys
	ca_text([x, y, 0], rowh, "Insert key:", CA_TEXT_2);
	y += rowh;
	{
		gap = 4 * s;
		bw = (w - gap * 4) / 5;
		for (k = 0; k < 5; k++)
		{
			if (ca_button([x + k * (bw + gap), y, 0], [bw, btnh, 0],
				ca_clip(particles_insert_keys[(int)k], bw - 8 * s), FALSE, FALSE))
			{
				if (cureffect >= 0 && cureffect < numptypes)
				{
					if (tf_particle.linecount < TEXTFIELD_LINES)
					{
						tf_particle.lines[tf_particle.linecount] = strzone(particles_insert_keys[(int)k]);
						tf_particle.linecount += 1;
						tf_particle.cursorline = tf_particle.linecount - 1;
						tf_particle.cursorcol = strlen(particles_insert_keys[(int)k]);
						tf_particle.dirty = TRUE;
					}
					else
						particles_set_status("Insert blocked: 200-line cap", 2);
				}
			}
		}
		y += btnh + 6 * s;
		//group: test / save (big Test button)
		if (ca_button([x, y, 0], [w * 0.58, btnh * 1.8, 0], "TEST EFFECT (MMB trail)", FALSE, FALSE))
		{
			if (cureffect >= 0 && cureffect < numptypes)
			{
				applyparticles();
				t = unproject((vidsize * 0.5) + '0 0 8192');
				o = unproject(vidsize * 0.5);
				traceline(o, t, TRUE, world);
				pointparticles(particleeffectnum(pdesc[cureffect].efname),
					trace_endpos + trace_plane_normal * 4, '0 0 -1', 1);
				particles_set_status(strcat("Tested ", pdesc[cureffect].efname), 0);
			}
		}
		if (ca_button([x + w * 0.58 + gap, y, 0], [w * 0.42 - gap, btnh * 1.8, 0],
			"SAVE SET", editor_particles_dirty, FALSE))
			particles_save_now();
		if (ca_hovered([x + w * 0.58 + gap, y, 0], [w * 0.42 - gap, btnh * 1.8, 0]))
		{
			if notnull(particles_loaded_path)
				ca_tooltip(strcat("Splice-save to ", particle_disk_write_path(particles_loaded_path),
					" (+.bak); copy over ", particle_disk_read_path(particles_loaded_path)));
		}
		y += btnh * 1.8 + 6 * s;
	}
	if (particles_status != "")
	{
		scol = CA_TEXT_1;
		if (particles_status_kind == 1)
			scol = CA_OK;
		if (particles_status_kind == 2)
			scol = CA_DANGER;
		ca_text([x, y, 0], rowh, ca_clip(particles_status, w), scol);
		y += rowh;
	}
	ca_text([x, y, 0], rowh, "Switching effect auto-saves an unsaved edit; unedited = no save.", CA_TEXT_2);

	//MMB test-spawn trail (mousedown=3 claimed in editor_particles_key)
	if (mousedown == 3 && cureffect >= 0 && cureffect < numptypes)
	{
		t = unproject(mousepos + '0 0 8192');
		o = unproject(mousepos);
		traceline(o, t, TRUE, world);
		trace_endpos += trace_plane_normal * 4;
		if (!ptrailent)
		{
			ptrailent = spawn();
			ptrailent.origin = trace_endpos;
			pointparticles(particleeffectnum(pdesc[cureffect].efname), trace_endpos, '0 0 -1', 1);
		}
		trailparticles(particleeffectnum(pdesc[cureffect].efname), ptrailent, ptrailent.origin, trace_endpos);
		ptrailent.origin = trace_endpos;
	}
	else if (ptrailent)
	{
		remove(ptrailent);
		ptrailent = world;
	}
};
