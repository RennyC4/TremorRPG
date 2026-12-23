/* Brush editor (CSAddon) - PROTOTYPE / SESSION-ONLY.
   There is NO save back into the .bsp/.hmp: edits live in the running
   client only and are lost on map change / mode switch is safe only
   while the map stays loaded. brushedit_export[_selected] writes a
   .map text snapshot (data/data/csaddon_<map>_brushes.map, fopen sandbox) to merge in a
   real map editor; it does not clear the dirty flag.
   traceline/tracebox returns trace_brush_id and trace_brush_faceid


mod should track selected brush list instead of polling.
to move 50 brushes, mod needs to get+delete+transform+create
brush ids are ints. this allows different clients to use different ranges without float problems.
*/

#define FIXME

typedef struct
{
	int model;
	int id;
	int face;
	//fixme: do we need an array of faces here?
} selbrush_t;
selbrush_t *selectedbrushes;
int selectedbrushcount;

var int selectedbrushmodel = 1;	//by default, the worldmodel. this is only really needed for inserts.
vector facepoints[64];

var float autocvar_tremor_ca_brush_view = 0;		//0=normal, 1=x, 2=y, 3=z
var float autocvar_tremor_ca_brush_viewsize = 1024;	//for different views.
var string	autocvar_tremor_ca_newbrushtexture = "metal4_2";
var float	autocvar_tremor_ca_newbrushheight = 64;
var float	autocvar_tremor_ca_grid = 16;

#define BRUSH_MAXFACES 64i	//tmp_faces[] size; brushes over this are refused, never truncated
var string brush_status = "Select a brush (Shift+click adds). Edits are session-only.";
float brush_status_time;
float brush_valid_quiet;
static string bt_last_texshader;	//suppress validation messages during per-frame preview
void(string msg) brush_msg =
{
	if (brush_valid_quiet)
		return;
	brush_status = msg;
	brush_status_time = gettime(5);
	print(strcat("Brushes: ", msg, "\n"));
};
//real face count (brush_get with no buffer), 0 = no such brush
int(int mod, int id) brush_facecount =
{
	if (!mod || id <= 0)
		return 0;
	return brush_get(mod, id, __NULL__, 0, __NULL__);
};
//face count if editable (1..64), else 0 with an honest message
int(int mod, int id, string what) brush_check_editable =
{
	local int n;
	n = brush_facecount(mod, id);
	if (!n)
	{
		brush_msg(sprintf("%s: brush %i no longer exists", what, id));
		return 0;
	}
	if (n > BRUSH_MAXFACES)
	{
		brush_msg(sprintf("%s refused: brush has %i faces (editor limit %i) - left untouched", what, n, BRUSH_MAXFACES));
		return 0;
	}
	return n;
};
//at least 4 faces must have area and every normal must be sane;
//degenerate extra faces are fine (engine discards them, e.g. slice offcuts)
float(brushface_t *faces, int numfaces, string what) brush_faces_valid =
{
	local int f, good;
	if (numfaces < 4 || numfaces > BRUSH_MAXFACES)
	{
		brush_msg(sprintf("%s refused: %i faces (need 4-%i)", what, numfaces, BRUSH_MAXFACES));
		return FALSE;
	}
	good = 0;
	for (f = 0; f < numfaces; f++)
	{
		if (vlen(faces[f].planenormal) < 0.5)
		{
			brush_msg(sprintf("%s refused: face %i has a degenerate plane", what, f + 1i));
			return FALSE;
		}
		if (brush_calcfacepoints(f + 1, faces, numfaces, facepoints, facepoints.length) >= 3)
			good++;
	}
	if (good < 4)
	{
		brush_msg(sprintf("%s refused: result would be empty/concave (%i usable faces)", what, good));
		return FALSE;
	}
	return TRUE;
};

#define EPSILON (1.0 / 32)	//inprecision sucks.

int selectedbrushcap;
int(int modelidx, int brushid) brush_isselected =
{
	local int i;
	for (i = 0; i < selectedbrushcount; i++)
	{
		if (selectedbrushes[i].id == brushid)
		{
			if (selectedbrushes[i].model == modelidx)
				return i + 1;
		}
	}
	return 0;
};
int(int modelidx, int brushid) brush_deselect =
{
	local int i, j;
	i = brush_isselected(modelidx, brushid);
	if (!i)
		return FALSE;
	brush_selected(modelidx, brushid, -1, FALSE);
	for (j = i - 1; j < selectedbrushcount - 1; j++)
		selectedbrushes[j] = selectedbrushes[j + 1];
	selectedbrushcount--;
	return TRUE;
};
void() brush_deselectall =
{
	local int i;
	for (i = 0; i < selectedbrushcount; i++)
	{
		if (selectedbrushes[i].id > 0)
			brush_selected(selectedbrushes[i].model, selectedbrushes[i].id, -1, FALSE);
	}
	selectedbrushcount = 0;
};
void(int modelidx, int brushid) brush_select =
{
	selbrush_t *n;
	local int newcap;
	if (!modelidx || brushid <= 0)
		return;
	if (!brush_isselected(modelidx, brushid))
	{
		if (selectedbrushcount >= selectedbrushcap)
		{
			newcap = selectedbrushcap ? selectedbrushcap * 2 : 16;
			n = memalloc(sizeof(selbrush_t) * newcap);
			if (!n)
			{
				brush_msg("Out of memory selecting brush");
				return;
			}
			memcpy(n, selectedbrushes, sizeof(selbrush_t) * selectedbrushcount);
			memfree(selectedbrushes);
			selectedbrushes = n;
			selectedbrushcap = newcap;
		}
		selectedbrushes[selectedbrushcount].model = modelidx;
		selectedbrushes[selectedbrushcount].id = brushid;
		selectedbrushes[selectedbrushcount].face = 0;
		selectedbrushcount++;
		brush_selected(modelidx, brushid, -1, TRUE);
	}
	selectedbrushmodel = modelidx;
};
//record which face of a selected brush was clicked (push-face / scroll-texture)
void(int modelidx, int brushid, int face) brush_setface =
{
	local int i;
	i = brush_isselected(modelidx, brushid);
	if (i)
		selectedbrushes[i - 1].face = face;
};

//history is implemented using a ringbuffer. Entries from one user
//operation share a group id (explicit, not a timestamp: two ops in the
//same frame must not merge, and one op must never split).
typedef struct
{
	int group;
	int brushmodel;
	int wasdelete;
	int id;
	brushface_t *brushdata;
	int numfaces;
	int contents;
} history_t;
nosave history_t historyring[512];
int history_min;	//oldest we can go
int history;		//updated on each change
int history_max;	//max value for redo
float editor_brushes_dirty;	//session-only edits exist; export does NOT clear this (no map save)
int history_group_next;
int history_group_cur;
int history_group_depth;
void() brush_history_begin =
{
	if (!history_group_depth)
		history_group_cur = ++history_group_next;
	history_group_depth++;
};
void() brush_history_end =
{
	if (history_group_depth > 0)
		history_group_depth--;
};
static int() brush_history_group =
{
	if (history_group_depth)
		return history_group_cur;
	return ++history_group_next;
};

//when replaying history, ids get changed, which makes things fun.
//Only entries for the SAME model are remapped (ids collide across models),
//and a failed recreate (new == 0) must never be remapped into selection.
static void(int modelidx, int old, int new) history_remap =
{
	local int i;
	if (!new || old == new)
		return;
	for (i = history_min; i < history_max; i++)
	{
		history_t *h = &historyring[i & (historyring.length-1)];
		if (h->brushmodel == modelidx)
		{
			if (h->id == old)
				h->id = new;
		}
	}
	i = brush_isselected(modelidx, old);
	if (i)
	{
		i--;
		brush_selected(modelidx, old, -1, FALSE);
		brush_selected(modelidx, new, -1, TRUE);
		selectedbrushes[i].id = new;
		if (selectedbrushes[i].face > brush_facecount(modelidx, new))
			selectedbrushes[i].face = 0;
	}
};

void() brush_cancel_drag;
void() brush_undo =
{
	local int group, newid;
	history_t *h;
	if (history <= history_min)
	{
		brush_msg("Nothing to undo");
		return;
	}
	group = historyring[(history - 1) & (historyring.length-1)].group;
	do
	{
		h = &historyring[(history - 1) & (historyring.length-1)];
		if (h->group != group)
			break;
		//we're undoing, so deletes create and creates delete. weird, yes.
		if (h->wasdelete)
		{
			newid = brush_create(h->brushmodel, h->brushdata, h->numfaces, h->contents);
			if (!newid)
			{
				brush_msg("Undo failed: engine refused to recreate brush - history kept, try again");
				return;
			}
			history_remap(h->brushmodel, h->id, newid);
		}
		else
		{
			if (!brush_facecount(h->brushmodel, h->id))
			{
				brush_msg("Undo failed: brush already gone - history kept");
				return;
			}
			brush_deselect(h->brushmodel, h->id);
			brush_delete(h->brushmodel, h->id);
		}
		history--;
		editor_brushes_dirty = TRUE;
	} while (history > history_min);
	brush_cancel_drag();
	brush_msg("Undo");
};
void() brush_redo =
{
	local int group, newid;
	history_t *h;
	if (history >= history_max)
	{
		brush_msg("Nothing to redo");
		return;
	}
	group = historyring[history & (historyring.length-1)].group;
	do
	{
		h = &historyring[history & (historyring.length-1)];
		if (h->group != group)
			break;
		if (h->wasdelete)
		{
			if (!brush_facecount(h->brushmodel, h->id))
			{
				brush_msg("Redo failed: brush already gone - history kept");
				return;
			}
			brush_deselect(h->brushmodel, h->id);
			brush_delete(h->brushmodel, h->id);
		}
		else
		{
			newid = brush_create(h->brushmodel, h->brushdata, h->numfaces, h->contents);
			if (!newid)
			{
				brush_msg("Redo failed: engine refused to recreate brush - history kept, try again");
				return;
			}
			history_remap(h->brushmodel, h->id, newid);
		}
		history++;
		editor_brushes_dirty = TRUE;
	} while (history < history_max);
	brush_cancel_drag();
	brush_msg("Redo");
};
//create and journal. The engine create happens BEFORE journalling so a
//failure leaves selection and any pending redo untouched.
int(int mod, brushface_t *faces, int numfaces, int contents, float selectnow) brush_history_create =
{
	local int id, f;
	history_t *h;
	if (!brush_faces_valid(faces, numfaces, "Create"))
		return 0;
	for (f = 0; f < numfaces; f++)
	{
		if (!faces[f].shadername || faces[f].shadername == "")
			faces[f].shadername = autocvar_tremor_ca_newbrushtexture;
	}
	id = brush_create(mod, faces, numfaces, contents);
	if (!id)
	{
		brush_msg("Create failed: engine refused the brush (invalid/concave?) - nothing changed");
		return 0;
	}
	h = &historyring[history & (historyring.length-1)];
	h->group = brush_history_group();
	memfree(h->brushdata);
	h->brushdata = memalloc(sizeof(brushface_t) * numfaces);
	memcpy(h->brushdata, faces, sizeof(brushface_t) * numfaces);
	h->numfaces = numfaces;
	h->contents = contents;
	h->brushmodel = mod;
	h->wasdelete = FALSE;
	h->id = id;
	history++;
	editor_brushes_dirty = TRUE;
	history_max = history;	//a successful new op breaks pending redos
	if (history_min < history_max - historyring.length)
		history_min = history_max - historyring.length;
	if (selectnow)
		brush_select(mod, id);
	return id;
};
//delete and journal. Returns FALSE (no journal entry) if it did not exist
//or is over the face limit - a delete we cannot recreate must not happen.
float(int mod, int id) brush_history_delete =
{
	local int numfaces;
	history_t *h;
	numfaces = brush_check_editable(mod, id, "Delete");
	if (!numfaces)
		return FALSE;
	h = &historyring[history & (historyring.length-1)];
	h->group = brush_history_group();
	h->brushmodel = mod;
	h->id = id;
	h->contents = 0;
	h->wasdelete = TRUE;
	memfree(h->brushdata);
	h->brushdata = memalloc(sizeof(brushface_t) * numfaces);
	h->numfaces = brush_get(mod, id, h->brushdata, numfaces, &h->contents);
	if (h->numfaces != numfaces)
	{
		brush_msg("Delete aborted: brush changed while reading it");
		return FALSE;
	}
	brush_deselect(mod, id);
	brush_delete(mod, id);
	editor_brushes_dirty = TRUE;
	history++;
	history_max = history;
	if (history_min < history_max - historyring.length)
		history_min = history_max - historyring.length;
	return TRUE;
};

int(int mod, int id, brushface_t *faces, int numfaces, int contents) brush_history_edit =
{
	local int wasselected, newid, orignum, origcontents;
	static brushface_t orig_faces[BRUSH_MAXFACES];
	orignum = brush_check_editable(mod, id, "Edit");
	if (!orignum)
		return 0;
	if (!brush_faces_valid(faces, numfaces, "Edit"))
		return 0;
	//keep the original so a failed recreate can be rolled back in-group
	brush_get(mod, id, orig_faces, orignum, &origcontents);
	wasselected = brush_isselected(mod, id);
	if (wasselected)
		selectedbrushes[wasselected-1].id = -id;	//hack so brush_history_delete won't remove this entry
	brush_history_begin();
	if (!brush_history_delete(mod, id))
	{
		if (wasselected)
			selectedbrushes[wasselected-1].id = id;
		brush_history_end();
		return 0;
	}
	newid = brush_history_create(mod, faces, numfaces, contents, FALSE);
	if (!newid)
	{
		brush_msg("Edit failed - restoring original brush");
		newid = brush_history_create(mod, orig_faces, orignum, origcontents, FALSE);
	}
	brush_history_end();
	if (wasselected)
	{
		if (newid)
		{
			selectedbrushes[wasselected-1].id = newid;
			if (selectedbrushes[wasselected-1].face > numfaces)
				selectedbrushes[wasselected-1].face = 0;
			brush_selected(mod, newid, -1, TRUE);
		}
		else
		{
			//brush is gone but undoable; drop the ghost selection entry
			selectedbrushes[wasselected-1].id = id;
			brush_deselect(mod, id);
		}
	}
	return newid;
};

typedef struct
{
	int numverts;
	int numidx;
	vector *p;
	int *i;
	
	int selectedvert1;
	int selectedvert2;
	
	int model;
	int brush;
} vertsoup_t;
vertsoup_t vertedit;
brushface_t tmp_faces[64];
int tmp_numfaces;
int tmp_contents;

//int selected;
int brushlist[2048];

enum brush_tool_e:int
{
	BT_NONE,
	BT_MOVE,
	BT_ROTATE,
	BT_MERGE,
	BT_PUSHFACE,
	BT_CREATE,
	BT_CREATEDRAG,
	BT_CLONEDISPLACE,
	BT_SLICE,
	BT_MOVETEXTURE,
	BT_VERTEXEDIT
};
int mousetool;
var int brushtool = BT_MOVE;
int bt_points;
vector bt_displace;
vector bt_point[64];
int nogrid;	//+nogrid, temporarily disables grid locks
vector bt_pivot;		//rotate pivot (selection bbox centre at drag start)
vector bt_rotate_angles;	//current rotate-drag euler angles (preview == commit)
vector bt_rotate_axis;
float bt_rotate_deg;
float bt_trace_hit;		//last brush_trace() actually hit something (not sky)
vector bt_vieworg;		//ortho view centre (pan), 0 = follow player
float bt_vieworg_set;
float vertedit_changed;		//vertex soup was actually moved since Debrushify
void() brush_cancel_drag =
{
	bt_points = 0;
	mousetool = BT_NONE;
	vertedit.numidx = 0;
	vertedit.numverts = 0;
	vertedit_changed = FALSE;
};

//basic cube plane normals, for selection.
static nosave const vector axis[6] = {
	'-1 0 0',
	'0 -1 0',
	'0 0 -1',
	'1 0 0',
	'0 1 0',
	'0 0 1'
};
float dists[6];

//generates default quakeed-style texture mapping for the given surface.
//this sucks for cylinders, but keeps slopes and things easy.
void(brushface_t *fa) reset_texturecoords =
{
	//figure out some default texture coords	
	fa->sdir = '0 0 0';
	fa->sbias = 0;
	fa->tdir = '0 0 0';
	fa->tbias = 0;
	float a=fabs(fa->planenormal[0]),b=fabs(fa->planenormal[1]),c=fabs(fa->planenormal[2]);
	if (a>=b&&a>=c)
		fa->sdir[1] = 1;
	else
		fa->sdir[0] = 1;
	if (c>a&&c>b)
		fa->tdir[1] = -1;
	else
		fa->tdir[2] = -1;
};

//validate a paint-create polygon: planar, convex, no dup/collinear turns.
//Returns 0 (with message) instead of building an empty/concave brush.
static float(vector *points, int numpoints, float height) BrushPointsValid =
{
	local int i, n, sign;
	local vector top, edge, turn;
	local float d;
	if (numpoints < 3)
	{
		brush_msg("Create: need at least 3 points, then Enter");
		return FALSE;
	}
	if (numpoints + 2 > BRUSH_MAXFACES)
	{
		brush_msg(sprintf("Create refused: %i points would exceed %i faces", numpoints, BRUSH_MAXFACES));
		return FALSE;
	}
	if (fabs(height) < 1)
	{
		brush_msg("Create refused: tremor_ca_newbrushheight is (near) zero");
		return FALSE;
	}
	top = crossproduct(points[2] - points[0], points[1] - points[0]);
	if (vlen(top) < 0.5)
	{
		brush_msg("Create refused: first 3 points are collinear/duplicate");
		return FALSE;
	}
	top = normalize(top);
	sign = 0;
	for (i = 0; i < numpoints; i++)
	{
		n = i + 1;
		if (n == numpoints)
			n = 0;
		edge = points[n] - points[i];
		if (vlen(edge) < 0.5)
		{
			brush_msg("Create refused: duplicate consecutive points");
			return FALSE;
		}
		d = (points[i] - points[0]) * top;
		if (fabs(d) > 1)
		{
			brush_msg("Create refused: points are not planar - click them on one surface");
			return FALSE;
		}
		turn = crossproduct(edge, points[(n + 1) % numpoints] - points[n]);
		d = turn * top;
		if (fabs(d) < 0.5)
		{
			brush_msg("Create refused: collinear turn in polygon");
			return FALSE;
		}
		if (!sign)
			sign = (d > 0) ? 1 : -1;
		else if ((d > 0) != (sign > 0))
		{
			brush_msg("Create refused: polygon is concave or self-intersecting");
			return FALSE;
		}
	}
	return TRUE;
};

static int(brushface_t *fa, int famax, vector *points, int numpoints, float height) BrushFromPoints =
{
	local int count, p, n;
	local vector top;
	if (!BrushPointsValid(points, numpoints, height))
		return 0;
	if (numpoints + 2 > famax)
		return 0;
	top = normalize(crossproduct(points[2] - points[0], points[1] - points[0]));
	fa->planenormal = top;
	fa->planedist = points[0] * fa->planenormal + height;
	fa->shadername = autocvar_tremor_ca_newbrushtexture;
	reset_texturecoords(fa);
	fa++;
	fa->planenormal = -top;
	fa->planedist = points[0] * fa->planenormal;
	fa->shadername = autocvar_tremor_ca_newbrushtexture;
	reset_texturecoords(fa);
	fa++;
	count = 2;
	for (p = 0; p < numpoints; p++)
	{
		n = p + 1;
		if (n == numpoints)
			n = 0;
		fa->planenormal = normalize(crossproduct(points[p] - points[n], top));
		fa->planedist = points[p] * fa->planenormal;
		fa->shadername = autocvar_tremor_ca_newbrushtexture;
		reset_texturecoords(fa);
		fa++;
		count++;
	}
	return count;
}

vector(vector guess) brush_snappoint =
{
	local int facenum, points, brushnum, point, numbrushes;
	local float bestdist, dist;
	local vector best, disp;
	if (nogrid)
		return guess;
	if (autocvar_tremor_ca_grid < 1)
		return guess;
	bestdist = autocvar_tremor_ca_grid * autocvar_tremor_ca_grid;
	best = guess * (1.0 / autocvar_tremor_ca_grid);
	best_x = rint(best_x);
	best_y = rint(best_y);
	best_z = rint(best_z);
	best *= autocvar_tremor_ca_grid;
	//a grid-snapped point is at most ~0.87*grid away; only a vertex
	//closer than that (and the nearest such) may win over the grid
	disp = best - guess;
	bestdist = disp * disp;
	for (facenum = 0; facenum < axis.length; facenum++)
		dists[facenum] = (guess * axis[facenum]) + autocvar_tremor_ca_grid;
	numbrushes = brush_findinvolume(selectedbrushmodel, axis, dists, 6, brushlist, __NULL__, brushlist.length);
	for (brushnum = 0; brushnum < numbrushes; brushnum++)
	{
		if (brush_isselected(selectedbrushmodel, brushlist[brushnum]))
			continue;	//never snap a drag onto the brush being dragged
		for (facenum = 0; ; )
		{
			points = brush_getfacepoints(selectedbrushmodel, brushlist[brushnum], ++facenum, facepoints, facepoints.length);
			if (!points)
				break;
			for (point = 0; point < points; point++)
			{
				disp = facepoints[point] - guess;
				dist = disp * disp;
				if (dist < bestdist)
				{
					bestdist = dist;	//was missing: last vertex won, not nearest
					best = facepoints[point];
				}
			}
		}
	}
	return best;
};

void(int brushid) editor_drawbbox =
{
	static vector bbox[2];
	int p = brush_getfacepoints(selectedbrushmodel, brushid, 0, bbox, bbox.length);
	if (p == 2)
	{
		R_BeginPolygon("chop");
#define line(x,y) 			R_PolygonVertex(x, '0 0', '1 0 0', 1);	R_PolygonVertex(y, '0 0', '1 0 0', 1);	R_EndPolygon()
		line(bbox[0], ([bbox[1][0], bbox[0][1], bbox[0][2]]));
		line(bbox[0], ([bbox[0][0], bbox[1][1], bbox[0][2]]));
		line(bbox[0], ([bbox[0][0], bbox[0][1], bbox[1][2]]));
		line(bbox[1], ([bbox[0][0], bbox[1][1], bbox[1][2]]));
		line(bbox[1], ([bbox[1][0], bbox[0][1], bbox[1][2]]));
		line(bbox[1], ([bbox[1][0], bbox[1][1], bbox[0][2]]));

		line(([bbox[1][0], bbox[0][1], bbox[0][2]]), ([bbox[1][0], bbox[1][1], bbox[0][2]]));
		line(([bbox[1][0], bbox[0][1], bbox[0][2]]), ([bbox[1][0], bbox[0][1], bbox[1][2]]));
		line(([bbox[0][0], bbox[1][1], bbox[0][2]]), ([bbox[0][0], bbox[1][1], bbox[1][2]]));
		line(([bbox[0][0], bbox[1][1], bbox[0][2]]), ([bbox[1][0], bbox[1][1], bbox[0][2]]));
		line(([bbox[0][0], bbox[0][1], bbox[1][2]]), ([bbox[0][0], bbox[1][1], bbox[1][2]]));
		line(([bbox[0][0], bbox[0][1], bbox[1][2]]), ([bbox[1][0], bbox[0][1], bbox[1][2]]));
#undef line
	}
};

//yay pointers!
//move a brush so that its planes all move without any translations in positions or texcoords
static void brushface_translate(brushface_t *fa, int numfaces, vector displacement)
{
	int i;
	for (i = 0; i < numfaces; i++, fa++)
	{
		fa->planedist += fa->planenormal * displacement;
		fa->sbias -= fa->sdir * displacement;
		fa->tbias -= fa->tdir * displacement;
	}
};
//rotates a list of faces by the current v_* vectors, around the origin.
//translate before+after first in order to deal with pivots.
static void brushface_rotate(brushface_t *fa, int numfaces)
{
	for (int i = 0; i < numfaces; i++, fa++)
	{
		vector orig = fa->planenormal;
		fa->planenormal[0] = orig * v_forward;
		fa->planenormal[1] = orig * -v_right;	//quake just isn't right...
		fa->planenormal[2] = orig * v_up;

		orig = fa->sdir;
		fa->sdir[0] = orig * v_forward;
		fa->sdir[1] = orig * -v_right;	//quake just isn't right...
		fa->sdir[2] = orig * v_up;

		orig = fa->tdir;
		fa->tdir[0] = orig * v_forward;
		fa->tdir[1] = orig * -v_right;	//quake just isn't right...
		fa->tdir[2] = orig * v_up;
	}
};

vector(vector dir) axialize =
{
	vector a;
	a_x = fabs(dir_x);
	a_y = fabs(dir_y);
	a_z = fabs(dir_z);
	if (a_x > a_y && a_x > a_z)
		return (dir_x > 0)?'1 0 0':'-1 0 0';
	if (a_y > a_x && a_y > a_z)
		return (dir_y > 0)?'0 1 0':'0 -1 0';
	return (dir_z > 0)?'0 0 1':'0 0 -1';
};

vector(vector in) channelizeangle =
{
	in_x = anglemod(in_x);
	in_y = anglemod(in_y);
	in_z = anglemod(in_z);
	if (in_x > 180)
		in_x -= 360;
	if (in_y > 180)
		in_y -= 360;
	if (in_z > 180)
		in_z -= 360;

	float fx = fabs(in_x);
	float fy = fabs(in_y);
	float fz = fabs(in_z);
	if (fx > fy && fx > fz)
		return [in_x,0,0];
	if (fy > fz)
		return [0,in_y,0];
	return [0,0,in_z];
}

vector(vector p1, vector p2, vector norm, float dist) planelinepoint =
{
	local float d1, d2, frac;
	d1 = p1*norm - dist;
	d2 = p2*norm - dist;
	if (d1 == d2)
		return p1;	//line parallel to plane
	frac = d1 / (d1 - d2);	//0 at p1, 1 at p2
	return p1 + (p2 - p1) * frac;
};

//trace the mouse ray; FALSE on sky/no-hit so callers never place points
//or clear selection from a trace that hit nothing. Ray is capped along
//normalize(t-o) (was normalize(t): wrong unless o was the origin).
float() brush_trace =
{
	local vector o, t;
	o = mousenear;
	t = mousefar;
	if (vlen(t - o) > 8192)
	{
		if (!autocvar_tremor_ca_brush_view)
			t = o + normalize(t - o) * 8192;
	}
	traceline(o, t, TRUE, world);
	bt_trace_hit = (trace_fraction < 1);
	if (trace_startsolid)
		bt_trace_hit = FALSE;
	return bt_trace_hit;
};


int(brushface_t *faces, int numfaces, vector *points, int numpoints) isconcave =
{
	int result = 0;

	//if any of the points are outside the brush, then we know that one of the planes cut straight through in a concavey kind of way
	for(int f = 0; f < numfaces; f++)
	{
		vector n = faces[f].planenormal;
		float d = faces[f].planedist + EPSILON; //epsilon to cover precision issues
		for (int p = 0; p < numpoints; p++)
		{
			if (points[p] * n > d)
			{
				result++;
				break;
			}
		}
	}

	return result;
};

//merge two brushes sharing a plane (matchface). Returns new id or 0.
//Refuses (leaving both untouched) on >64 combined faces, no shared
//plane, or a concave result - never truncates either brush.
int(int model, int brush1, int brush2, int face1, int face2) mergebrushes =
{
	local int extrafaces, found, i, f, numpoints, contents2, n1, n2;
	brushface_t *fa;
	brushface_t *infa;
	vector *points;
	if (!brush1 || !brush2)
	{
		brush_msg("Merge: select a brush, then click the brush to merge it with");
		return 0;
	}
	if (brush1 == brush2)
	{
		brush_msg("Merge: cannot merge a brush with itself - click a different brush");
		return 0;
	}
	n1 = brush_check_editable(model, brush1, "Merge");
	n2 = brush_check_editable(model, brush2, "Merge");
	if (!n1 || !n2)
		return 0;
	if (n1 + n2 > BRUSH_MAXFACES)
	{
		brush_msg(sprintf("Merge refused: %i+%i faces exceeds editor limit %i", n1, n2, BRUSH_MAXFACES));
		return 0;
	}
	tmp_numfaces = brush_get(model, brush1, tmp_faces, tmp_faces.length, &tmp_contents);
	extrafaces = brush_get(model, brush2, &tmp_faces[tmp_numfaces], tmp_faces.length - tmp_numfaces, &contents2);
	if (contents2 != tmp_contents)
		brush_msg("Merge: contents differ, keeping the selected brush's contents");
	found = FALSE;
	for (infa = &tmp_faces[tmp_numfaces]; extrafaces > 0; infa++, extrafaces--)
	{
		for (fa = tmp_faces, i = 0; i < tmp_numfaces; i++, fa++)
		{
			if (fa->planenormal * infa->planenormal < -0.999)
			{
				if (fabs(fa->planedist + infa->planedist) < EPSILON)
				{
					//the shared plane: strip it out
					memcpy(fa, &fa[1], sizeof(brushface_t) * ((tmp_numfaces - i) - 1));
					tmp_numfaces--;
					i--;
					fa--;
					found = TRUE;
					break;
				}
			}
			else if (fa->planenormal * infa->planenormal > 0.999)
			{
				if (fabs(fa->planedist - infa->planedist) < EPSILON)
					break;	//coplanar: keep selected brush's texturing
			}
		}
		if (i == tmp_numfaces)
		{
			memcpy(fa, infa, sizeof(brushface_t));
			tmp_numfaces++;
		}
	}
	if (!found)
	{
		brush_msg("Merge refused: brushes do not share a plane (push a face flush first)");
		return 0;
	}
	points = memalloc(sizeof(vector) * 4096);
	numpoints = 0;
	for (f = 0; f < 128; f++)
	{
		i = brush_getfacepoints(model, brush1, f + 1, points + numpoints, 4096 - numpoints);
		if (!i)
			break;
		numpoints += i;
	}
	for (f = 0; f < 128; f++)
	{
		i = brush_getfacepoints(model, brush2, f + 1, points + numpoints, 4096 - numpoints);
		if (!i)
			break;
		numpoints += i;
	}
	if (isconcave(tmp_faces, tmp_numfaces, points, numpoints))
	{
		brush_msg("Merge refused: result would be concave");
		memfree(points);
		return 0;
	}
	memfree(points);
	if (!brush_faces_valid(tmp_faces, tmp_numfaces, "Merge"))
		return 0;
	brush_history_begin();
	brush_history_delete(model, brush1);
	brush_history_delete(model, brush2);
	i = brush_history_create(model, tmp_faces, tmp_numfaces, tmp_contents, TRUE);
	brush_history_end();
	if (i)
		brush_msg("Merged brushes (session-only, undoable)");
	return i;
};

void(int mod, int id) DrawEngineBrushWireframe =
{
	const vector col = '1 0 0';
	for(int facenum = 0;;)
	{
		int points = brush_getfacepoints(mod, id, ++facenum, &facepoints[0], facepoints.length);
		if (!points)
			break;	//end of face list, I guess

		R_BeginPolygon("chop");
		R_PolygonVertex(facepoints[0], '0 0', col, 1);
		for (int point = 1; point < points; point++)
		{
			R_PolygonVertex(facepoints[point], '0 0', col, 1);
			R_EndPolygon();
			R_PolygonVertex(facepoints[point], '0 0', col, 1);
		}
		R_PolygonVertex(facepoints[0], '0 0', col, 1);
		R_EndPolygon();
	}
};

void(brushface_t *faces, int numfaces, string shader, vector col, float alpha) DrawQCBrushWireframe =
{
	int f;
	int point, points;
	for(f = 0; f < numfaces;)
	{
		points = brush_calcfacepoints(++f, faces, numfaces, facepoints, facepoints.length);
		if (!points)
			continue;	//should probably warn somehow about this
		R_BeginPolygon(shader);
		R_PolygonVertex(facepoints[0], '0 0', col, alpha);
		for (point = 0; point < points-1; )
		{
			point++;
			R_PolygonVertex(facepoints[point], '0 0', col, alpha);
			R_EndPolygon();
			R_PolygonVertex(facepoints[point], '0 0', col, alpha);
		}
		R_PolygonVertex(facepoints[0], '0 0', col, alpha);
		R_EndPolygon();
	}
};
void(brushface_t *faces, int numfaces, string shader, vector col, float alpha) DrawQCBrushSolid =
{
	int f;
	int point, points;
	for(f = 0; f < numfaces;)
	{
		points = brush_calcfacepoints(++f, faces, numfaces, facepoints, facepoints.length);
		if (!points)
			continue;	//should probably warn somehow about this
		R_BeginPolygon(shader);
		for (point = 0; point < points; point++)
			R_PolygonVertex(facepoints[point], '0 0', col, alpha);
		R_EndPolygon();
	}
};
void(brushface_t *faces, int numfaces, vector col, float alpha) DrawQCBrushTextured =
{
	int f;
	int point, points;
	for(f = 0; f < numfaces; f++)
	{
		points = brush_calcfacepoints(1+f, faces, numfaces, facepoints, facepoints.length);
		if (points)
		{
			//this is unfortunate. the built in shaders expect to use lightmaps. we don't have those.
			//because lightmaps are special things, we end up in a real mess. so lets just make sure there's a shader now, because we can.
			//FIXME: we don't manage to pick up the size of the original wad image
			if (bt_last_texshader != faces[f].shadername)
			{
				bt_last_texshader = faces[f].shadername;
				shaderforname(bt_last_texshader,
					sprintf("{" "{\n" "map \"%s\"\n" "rgbgen vertex\n"
						"alphagen vertex\n" "}\n" "}", bt_last_texshader));
			}
			vector sz = drawgetimagesize(faces[f].shadername);
			if (sz_x < 1)
				sz_x = 64;
			if (sz_y < 1)
				sz_y = 64;
			R_BeginPolygon(faces[f].shadername);
			for (point = 0; point < points; point++)
				R_PolygonVertex(facepoints[point], [(facepoints[point] * faces[f].sdir + faces[f].sbias)/sz_x, (facepoints[point] * faces[f].tdir + faces[f].tbias)/sz_y], col, alpha);
			R_EndPolygon();
		}
	}
};

void(vector *p, int points, string shader, vector col, float alpha) DrawAxisExtensions =
{
	R_BeginPolygon(shader);
	for (int point = 0; point < points; point++)
	{
		R_PolygonVertex(p[point] + [ 64, 0, 0], '0 0', col, alpha);
		R_PolygonVertex(p[point] + [-64, 0, 0], '0 0', col, alpha);
		R_EndPolygon();
		R_PolygonVertex(p[point] + [0,  64, 0], '0 0', col, alpha);
		R_PolygonVertex(p[point] + [0, -64, 0], '0 0', col, alpha);
		R_EndPolygon();
		R_PolygonVertex(p[point] + [0, 0,  64], '0 0', col, alpha);
		R_PolygonVertex(p[point] + [0, 0, -64], '0 0', col, alpha);
		R_EndPolygon();
	}
};

static float(vertsoup_t *soup, int *idx, __inout vector norm, __inout float dist) planenormal =
{
	vector v1 = soup->p[idx[0]];
	vector v2 = soup->p[idx[1]];
	vector v3 = soup->p[idx[2]];
	vector d1 = v3 - v1;
	vector d2 = v2 - v1;
	vector d3 = v3 - v2;
	norm = normalize(crossproduct(d1, d2));
	dist = norm * v1;

	if (!d1 || !d2 || !d3 || !norm)
		return FALSE;
	return TRUE;
};

//returns FALSE (with message, soup kept) if the result cannot commit
float(vertsoup_t *soup, int drawit) Rebrushify =
{
	brushface_t faces[64];
	int numfaces, f, point;
	string shader = 0;
	
	vector n;
	float d;
		
	
	if (!brush_check_editable(soup->model, soup->brush, "Vertex edit"))
		return FALSE;
	tmp_numfaces = brush_get(soup->model, soup->brush, tmp_faces, tmp_faces.length, &tmp_contents);

	//if any triangle's neighbour opposes it, reform the edge across the quad to try to keep it convex.
	for(point = 0; point+2 < soup->numidx; point+=3)
	{
		int p1 = soup->i[point+0];
		int p2 = soup->i[point+1];
		int p3 = soup->i[point+2];
		if (!planenormal(soup, &soup->i[point], n, d))
			continue;	//degenerate
		d += EPSILON;
		for(f = point+3; f+2 < soup->numidx; f+=3)
		{
			int o1 = soup->i[f+0];
			int o2 = soup->i[f+1];
			int o3 = soup->i[f+2];
			int o;
p1p2edge:
			if (o2 == p1 && o1 == p2)
				o = o3;
			else if (o3 == p1 && o2 == p2)
				o = o1;
			else if (o1 == p1 && o3 == p2)
				o = o2;
			else
				goto p2p3edge;
			if (soup->p[o] * n > d)
			{
				soup->i[f+0] = p3;
				soup->i[f+1] = o;
				soup->i[f+2] = p2;
				p2 = o;
			}
			continue;
p2p3edge:
			if (o2 == p2 && o1 == p3)
				o = o3;
			else if (o3 == p2 && o2 == p3)
				o = o1;
			else if (o1 == p2 && o3 == p3)
				o = o2;
			else
				goto p3p1edge;
			if (soup->p[o] * n > d)
			{
				soup->i[f+0] = p1;
				soup->i[f+1] = o;
				soup->i[f+2] = p3;
				p3 = o;
			}
			continue;
p3p1edge:
			if (o2 == p3 && o1 == p1)
				o = o3;
			else if (o3 == p3 && o2 == p1)
				o = o1;
			else if (o1 == p3 && o3 == p1)
				o = o2;
			else
				continue;
			if (soup->p[o] * n > d)
			{
				soup->i[f+0] = p2;
				soup->i[f+1] = o;
				soup->i[f+2] = p1;
				p1 = o;
			}
			continue;
		}
		
		soup->i[point+0] = p1;
		soup->i[point+1] = p2;
		soup->i[point+2] = p3;
	}
	
	//generate the plane info
	numfaces = 0;
	for(point = 0; point+2 < soup->numidx; point+=3)
	{
		if (!planenormal(soup, &soup->i[point], n, d))
			continue;	//a degenerate triangle is one that probably got merged or something

		for (f = 0; f < numfaces; f++)
		{
			if (faces[f].planenormal == n && faces[f].planedist == d)
				break;
		}
		if (f < numfaces)
			continue;	//duplicate plane
			
		for (f = 0; f < tmp_numfaces; f++)
		{
			if (tmp_faces[f].planenormal * n > 0.999) //stupid inprecisions
			{
				if (numfaces == BRUSH_MAXFACES)
				{
					if (!drawit)
						brush_msg("Vertex edit refused: result exceeds 64 faces");
					return FALSE;
				}
					
				//note that we only care about the normal, not the dist. this means you can move the entire face forward+back without loosing textures.
				faces[numfaces].shadername = shader = tmp_faces[f].shadername;
				faces[numfaces].planenormal = n;
				faces[numfaces].planedist = d;
				faces[numfaces].sdir = tmp_faces[f].sdir;
				faces[numfaces].sbias = tmp_faces[f].sbias;
				faces[numfaces].tdir = tmp_faces[f].tdir;
				faces[numfaces].tbias = tmp_faces[f].tbias;
				numfaces++;
				break;
			}
		}
		if (f < tmp_numfaces)
			continue;	//matched a plane in the original brush
			
		if (numfaces == BRUSH_MAXFACES)
		{
			if (!drawit)
				brush_msg("Vertex edit refused: result exceeds 64 faces");
			return FALSE;
		}

		//FIXME: find aproximate faces to give corners or something

		//okay, it appears to be new. that's a pain.
		faces[numfaces].shadername = 0;
		faces[numfaces].planenormal = n;
		faces[numfaces].planedist = d;
		reset_texturecoords(&faces[numfaces]);
		numfaces++;
	}
	
	//any surface without a texture/shader yet should inherit one from some other surface
	if (!shader)
		shader = autocvar_tremor_ca_newbrushtexture;
	for(f = 0; f < numfaces; f++)
	{
		if (!faces[f].shadername)
			faces[f].shadername = shader;
	}

	int internals = 0;
	//If we have a point outside a plane, then we know we have a concave volume.
	//chop the points 
	for(f = 0; f < numfaces; f++)
	{
		n = faces[f].planenormal;
		d = faces[f].planedist;
		for (point = 0; point < soup->numidx; point++)	//would ideally use points, but I want to cover dead ones
		{
			if (soup->p[soup->i[point]] * n > d + EPSILON)
			{
				internals++;
				break;
			}
		}
	}
//	cprint(sprintf("%i internal splits, %i faces\n", internals, numfaces));
	
	if (numfaces <= 3)
	{
		if (!drawit)
			brush_msg("Vertex edit refused: result collapsed (<=3 faces)");
		return FALSE;
	}
	if (!drawit)
	{
		if (internals)
		{
			brush_msg("Vertex edit refused: result would be concave (red preview) - move the vertex back or Esc");
			return FALSE;
		}
		if (!brush_faces_valid(faces, numfaces, "Vertex edit"))
			return FALSE;
	}

	if (drawit)
	{
		//draw it wireframe WITH depth testing
		//DrawQCBrushWireframe(faces, numfaces, "terrainedit", '1 0 0', 1);
		
		//draw textured preview (yay for block lighting)
		DrawQCBrushTextured(faces, numfaces, '0.7 0.7 0.7', 1);
		
		//draw it wireframe without depth testing
		DrawQCBrushWireframe(faces, numfaces, "chop", internals?'1 0 0':'0 0 1', 1);
	}
	else
	{
		if (!brush_history_edit(soup->model, soup->brush, faces, numfaces, tmp_contents))
			return FALSE;
		soup->numidx = 0;
		soup->numverts = 0;
		vertedit_changed = FALSE;
	}
	return TRUE;
};

//take a brush apart and generate trisoup from it.
//note that the trisoup does not have textures. they will be reconciled when reforming the brush.
static vector vert_p_buf[1024];
static int vert_i_buf[8192];
static vector lite_p_buf[512];
void(vertsoup_t *vertedit, int model, int brush) Debrushify =
{
	local int i, j, k, points;
	local vector p;
	local int fi[64];
	vertedit->model = model;
	vertedit->brush = brush;
	vertedit->numidx = 0;
	vertedit->numverts = 0;
	vertedit->selectedvert1 = -1;
	vertedit->selectedvert2 = -1;
	vertedit->p = vert_p_buf;
	vertedit->i = vert_i_buf;
	vertedit_changed = FALSE;
	if (!brush_check_editable(model, brush, "Vertex edit"))
		return;
	for (i = 0; ; )
	{
		points = brush_getfacepoints(model, brush, ++i, facepoints, facepoints.length);
		if (!points)
			break;
		if (points > 64 || vertedit->numidx + 3 * (points - 2) > vert_i_buf.length)
		{
			brush_msg("Vertex edit refused: brush too complex for vertex soup");
			vertedit->numidx = 0;
			vertedit->numverts = 0;
			return;
		}
		for (j = 0; j < points; j++)
		{
			p = facepoints[j];
			p_x = floor(p_x + 0.5);
			p_y = floor(p_y + 0.5);
			p_z = floor(p_z + 0.5);
			for (k = 0; k < vertedit->numverts; k++)
			{
				if (vertedit->p[k] == p)
					break;
			}
			if (k == vertedit->numverts)
			{
				if (vertedit->numverts >= vert_p_buf.length)
				{
					brush_msg("Vertex edit refused: too many vertices");
					vertedit->numidx = 0;
					vertedit->numverts = 0;
					return;
				}
				vertedit->p[vertedit->numverts] = p;
				vertedit->numverts++;
			}
			fi[j] = k;
		}
		for (j = 2; j < points; j++)
		{
			vertedit->i[vertedit->numidx++] = fi[0];
			vertedit->i[vertedit->numidx++] = fi[j - 1];
			vertedit->i[vertedit->numidx++] = fi[j];
		}
	}
	if (vertedit->numidx)
		brush_msg("Vertex edit: drag a vertex/edge, Enter commits, Esc cancels");
};

//unique points of a face set, for axis-extension drawing (static buffer,
//no per-frame allocation; capped, drawing only)
void(brushface_t *faces, int numfaces) DebrushifyLite =
{
	local int points, k, i, j;
	local vector p;
	vertedit.numidx = 0;
	vertedit.numverts = 0;
	vertedit.p = lite_p_buf;
	for (i = 0; i < numfaces; i++)
	{
		points = brush_calcfacepoints(i + 1, faces, numfaces, facepoints, facepoints.length);
		for (j = 0; j < points; j++)
		{
			p = facepoints[j];
			p_x = floor(p_x + 0.5);
			p_y = floor(p_y + 0.5);
			p_z = floor(p_z + 0.5);
			for (k = 0; k < vertedit.numverts; k++)
			{
				if (vertedit.p[k] == p)
					break;
			}
			if (k == vertedit.numverts)
			{
				if (vertedit.numverts >= lite_p_buf.length)
					return;
				vertedit.p[vertedit.numverts] = p;
				vertedit.numverts++;
			}
		}
	}
};

/*
void(vector org, vector ang) editor_brushes_simpleclone =
{
	vector midpoint;
	if (!selectedbrush)
		return;

	tmp_numfaces = brush_get(selectedbrushmodel, selectedbrush, tmp_faces, tmp_faces.length, &tmp_contents);
	if (ang != '0 0 0')
	{
		brush_getfacepoints(selectedbrushmodel, selectedbrush, 0, &midpoint, 1);
		brushface_translate(tmp_faces, tmp_numfaces, -midpoint);
		makevectors(ang);
		brushface_rotate(tmp_faces, tmp_numfaces);
		brushface_translate(tmp_faces, tmp_numfaces, midpoint + org);
	}
	else
		brushface_translate(tmp_faces, tmp_numfaces, org);
	brush_history_create(selectedbrushmodel, tmp_faces, tmp_numfaces, tmp_contents, TRUE);
};
*/

void() brushedit_subtract =
{
	local int discard, sb, mod, brush, planecount, numbrushes, br, counto, counts, i, victims, refused;
	local vector selnormals[BRUSH_MAXFACES];
	local float seldists[BRUSH_MAXFACES];
	local int cuttercount;
	local selbrush_t cutters[256];
	if (!selectedbrushcount)
	{
		brush_msg("Subtract: select the cutter brush(es) first");
		return;
	}
	cuttercount = selectedbrushcount;
	if (cuttercount > 256)
		cuttercount = 256;
	for (sb = 0; sb < cuttercount; sb++)
		cutters[sb] = selectedbrushes[sb];
	victims = 0;
	refused = 0;
	brush_history_begin();
	for (sb = 0; sb < cuttercount; sb++)
	{
		mod = cutters[sb].model;
		brush = cutters[sb].id;
		planecount = brush_check_editable(mod, brush, "Subtract cutter");
		if (!planecount)
		{
			refused++;
			continue;
		}
		brush_get(mod, brush, tmp_faces, tmp_faces.length, &discard);
		for (i = 0; i < planecount; i++)
		{
			selnormals[i] = tmp_faces[i].planenormal;
			seldists[i] = tmp_faces[i].planedist;
		}
		numbrushes = brush_findinvolume(mod, selnormals, seldists, planecount, brushlist, __NULL__, brushlist.length);
		while (numbrushes-- > 0)
		{
			br = brushlist[numbrushes];
			if (brush_isselected(mod, br))
				continue;
			counto = brush_facecount(mod, br);
			if (!counto)
				continue;
			if (counto > BRUSH_MAXFACES || counto + planecount > BRUSH_MAXFACES)
			{
				//victim guard: never delete a brush we cannot fully read
				refused++;
				continue;
			}
			counto = brush_get(mod, br, tmp_faces, tmp_faces.length, &tmp_contents);
			counts = counto + brush_get(mod, brush, tmp_faces + counto, tmp_faces.length - counto, &discard);
			if (!brush_history_delete(mod, br))
			{
				refused++;
				continue;
			}
			victims++;
			while (counts-- > counto)
			{
				if (brush_calcfacepoints(1 + counts, tmp_faces, counts + 1, facepoints, facepoints.length))
				{
					tmp_faces[counts].planenormal *= -1;
					tmp_faces[counts].planedist *= -1;
					brush_valid_quiet = TRUE;
					brush_history_create(mod, tmp_faces, counts + 1, tmp_contents, FALSE);
					brush_valid_quiet = FALSE;
				}
			}
		}
	}
	brush_history_end();
	if (victims)
		brush_msg(sprintf("Subtract: carved %i brush(es)%s (session-only, undoable)", victims, refused ? ", some refused (>64 faces)" : ""));
	else if (refused)
		brush_msg("Subtract: nothing carved - overlapping brushes exceed the 64-face editor limit");
	else
		brush_msg("Subtract: no unselected brush overlaps the selection");
};

static void() brushedit_resettextures =
{
	local int sb, model, brush, face, planecount, i, changed;
	if (!selectedbrushcount)
	{
		brush_msg("Reset texcoords: nothing selected");
		return;
	}
	changed = 0;
	brush_history_begin();
	for (sb = 0; sb < selectedbrushcount; sb++)
	{
		model = selectedbrushes[sb].model;
		brush = selectedbrushes[sb].id;
		face = selectedbrushes[sb].face;
		planecount = brush_check_editable(model, brush, "Reset texcoords");
		if (!planecount)
			continue;
		brush_get(model, brush, tmp_faces, tmp_faces.length, &tmp_contents);
		for (i = 0; i < planecount; i++)
		{
			if (!face || face == i + 1)
				reset_texturecoords(&tmp_faces[i]);
		}
		if (brush_history_edit(model, brush, tmp_faces, planecount, tmp_contents))
			changed++;
	}
	brush_history_end();
	if (changed)
		brush_msg(sprintf("Reset texture coords on %i brush(es) (clicked face, or all faces)", changed));
};

//apply tremor_ca_newbrushtexture to the clicked face (or every face if none clicked)
static void() brushedit_settexture =
{
	local int sb, model, brush, face, planecount, i, changed;
	if (!selectedbrushcount)
	{
		brush_msg("Set texture: select a brush first (texture = tremor_ca_newbrushtexture cvar)");
		return;
	}
	if (!autocvar_tremor_ca_newbrushtexture || autocvar_tremor_ca_newbrushtexture == "")
	{
		brush_msg("Set texture: tremor_ca_newbrushtexture is empty");
		return;
	}
	changed = 0;
	brush_history_begin();
	for (sb = 0; sb < selectedbrushcount; sb++)
	{
		model = selectedbrushes[sb].model;
		brush = selectedbrushes[sb].id;
		face = selectedbrushes[sb].face;
		planecount = brush_check_editable(model, brush, "Set texture");
		if (!planecount)
			continue;
		brush_get(model, brush, tmp_faces, tmp_faces.length, &tmp_contents);
		for (i = 0; i < planecount; i++)
		{
			if (!face || face == i + 1)
				tmp_faces[i].shadername = autocvar_tremor_ca_newbrushtexture;
		}
		if (brush_history_edit(model, brush, tmp_faces, planecount, tmp_contents))
			changed++;
	}
	brush_history_end();
	if (changed)
		brush_msg(sprintf("Set texture '%s' on %i brush(es)", autocvar_tremor_ca_newbrushtexture, changed));
};

//--- .map snapshot export -------------------------------------------------
//The brush API can list brushes (brush_findinvolume over a huge box) and
//read faces/points, so a Quake .map text snapshot is feasible. It is NOT
//a save: texture alignment is approximated from sdir/sbias, contents and
//entity assignment are lost, and the dirty flag stays set.
static string() brush_mapbase =
{
	local string base;
	local int i, n;
	base = mapname;
	for (i = strlen(base) - 1; i >= 0; i--)
	{
		if (base[i] == '/')
		{
			base = substring(base, i + 1, -1);
			break;
		}
	}
	n = strlen(base);
	for (i = n - 1; i > 0; i--)
	{
		if (base[i] == '.')
		{
			base = substring(base, 0, i);
			break;
		}
	}
	if (base == "")
		base = "map";
	return base;
};
static float(filestream fh, int mod, int id) brush_export_one =
{
	local int n, f, pts, a, b, c;
	local string tex;
	n = brush_facecount(mod, id);
	if (!n || n > BRUSH_MAXFACES)
		return FALSE;
	brush_get(mod, id, tmp_faces, tmp_faces.length, &tmp_contents);
	fputs(fh, "{\n");
	for (f = 0; f < n; f++)
	{
		pts = brush_getfacepoints(mod, id, f + 1, facepoints, facepoints.length);
		if (pts < 3)
			continue;
		//first three non-collinear points define the plane
		a = 0; b = 1; c = 2;
		while (c < pts)
		{
			if (vlen(crossproduct(facepoints[b] - facepoints[a], facepoints[c] - facepoints[a])) > 0.5)
				break;
			c++;
		}
		if (c >= pts)
			continue;
		tex = tmp_faces[f].shadername;
		if (!tex || tex == "")
			tex = autocvar_tremor_ca_newbrushtexture;
		fputs(fh, sprintf("( %g %g %g ) ( %g %g %g ) ",
			facepoints[a][0], facepoints[a][1], facepoints[a][2],
			facepoints[b][0], facepoints[b][1], facepoints[b][2]));
		fputs(fh, sprintf("( %g %g %g ) %s %g %g 0 1 1\n",
			facepoints[c][0], facepoints[c][1], facepoints[c][2],
			tex, tmp_faces[f].sbias, tmp_faces[f].tbias));
	}
	fputs(fh, "}\n");
	return TRUE;
};
void(float selectedonly) brushedit_export =
{
	local string fname;
	local filestream fh;
	local int i, count, skipped, numbrushes;
	local vector planes[6];
	local float dists2[6];
	if (selectedonly)
	{
		if (!selectedbrushcount)
		{
			brush_msg("Export: nothing selected");
			return;
		}
		fname = strcat("csaddon_", brush_mapbase(), "_brushes_selected.map");
	}
	else
		fname = strcat("csaddon_", brush_mapbase(), "_brushes.map");
	fh = fopen(fname, FILE_WRITE);
	if (fh < 0)
	{
		brush_msg(sprintf("Export FAILED: cannot open data/%s", fname));
		return;
	}
	fputs(fh, "// CSAddon brush snapshot - prototype export, merge into your .map manually\n");
	fputs(fh, "// texture alignment approximate; contents/entities not preserved\n");
	fputs(fh, "{\n\"classname\" \"worldspawn\"\n");
	count = 0;
	skipped = 0;
	if (selectedonly)
	{
		for (i = 0; i < selectedbrushcount; i++)
		{
			if (brush_export_one(fh, selectedbrushes[i].model, selectedbrushes[i].id))
				count++;
			else
				skipped++;
		}
	}
	else
	{
		for (i = 0; i < 6; i++)
		{
			planes[i] = axis[i];
			dists2[i] = 32768;
		}
		numbrushes = brush_findinvolume(selectedbrushmodel, planes, dists2, 6, brushlist, __NULL__, brushlist.length);
		if (numbrushes >= brushlist.length)
			brush_msg(sprintf("Export warning: brush list capped at %i, snapshot may be incomplete", brushlist.length));
		for (i = 0; i < numbrushes; i++)
		{
			if (brush_export_one(fh, selectedbrushmodel, brushlist[i]))
				count++;
			else
				skipped++;
		}
	}
	fputs(fh, "}\n");
	fclose(fh);
	brush_msg(sprintf("Exported %i brush(es) to data/data/%s (%i skipped >64 faces) - snapshot only, edits still session-only", count, fname, skipped));
};

//when we're drawing sideviews, we normally need them wireframe in order to actually see anything
static void(vector sizes) drawwireframeview =
{
	//figure out the planes that we care about.
	vector org = getviewprop(VF_ORIGIN);
	vector vaxis[6];
	vaxis[0] = v_right;
	vaxis[1] = v_up;
	vaxis[2] = v_forward;
	for (int i = 0; i < 3; i++)
		dists[i] = (org*vaxis[i]) + sizes[i];
	for (int i = 0; i < 3; i++)
	{
		vaxis[i+3] = -vaxis[i];
		dists[i+3] = (org*vaxis[i+3]) + sizes[i];
	}

	int numbrushes = brush_findinvolume(selectedbrushmodel, vaxis, dists, dists.length, &brushlist[0], __NULL__, brushlist.length);
	
	//this can be a bit slow with lots of brushes. would be nice to batch them a bit better.
	while(numbrushes --> 0)
		DrawEngineBrushWireframe(selectedbrushmodel, brushlist[numbrushes]);
	setviewprop(VF_DRAWWORLD, FALSE);
};

static void() editor_brushes_drawselected =
{
	float intensity = (sin(gettime(5)*4)+1)*0.05;
	int facenum, point, points;
	vector col;
	
	//draw all selected brush faces.
	for (int sb = 0; sb < selectedbrushcount; sb++)
	{
		int model = selectedbrushes[sb].model;
		int brush = selectedbrushes[sb].id;
		int face = selectedbrushes[sb].face;
		if (brush <= 0)
			continue;
		for(facenum = 0;;)
		{
			points = brush_getfacepoints(model, brush, ++facenum, facepoints, facepoints.length);
			if (!points)
				break;	//end of face list, I guess

			if (facenum == face)
				col = [0,intensity,0];
			else
				col = [intensity,0,0];

			R_BeginPolygon("terrainedit");
			for (point = 0; point < points; point++)
				R_PolygonVertex(facepoints[point], '0 0', col, 1);
			R_EndPolygon();
		}
	}
	
	for (int sb = 0; sb < selectedbrushcount; sb++)
	{
		int model = selectedbrushes[sb].model;
		int brush = selectedbrushes[sb].id;
		
		//now draw wireframe
		DrawEngineBrushWireframe(model, brush);
	}
	
//	tmp_numfaces = brush_get(selectedbrushmodel, selectedbrush, tmp_faces, tmp_faces.length, &tmp_contents);
//	DebrushifyLite(tmp_faces, tmp_numfaces);
	DrawAxisExtensions(vertedit.p, vertedit.numverts, "terrainedit", '0 0 0.3', 1);
};

static selbrush_t dragsel[512];

void(vector mousepos) editor_brushes_addentities =
{
	local vector col, displace, tmp, mid, fwd, rgt, up, bbox0, bbox1;
	local vector vmn, vsz, ang, fov, sz, avec, bvec;
	local int points, point, facenum, sb, model, brush, face, count, committing, changed;
	local float intensity;
	static vector bbox[2];
	static float shaders_done;
	col = '0 0 0';
	displace = '0 0 0';
	intensity = (sin(gettime(5) * 4) + 1) * 0.05;

	autocvar_tremor_ca_brush_view = fabs(autocvar_tremor_ca_brush_view) % 4f;
	if (autocvar_tremor_ca_brush_view)
	{
		//ortho wireframe view: pan (toolbar arrows / Center) + zoom
		//(toolbar +/- or tremor_ca_brush_viewsize). Editing still traces the
		//real brushes; there is no separate 2D selection model.
		autocvar_tremor_ca_brush_viewsize = bound(128, autocvar_tremor_ca_brush_viewsize, 8192);
		vmn = (vector)getproperty(VF_MIN);
		vsz = (vector)getproperty(VF_SIZE);
		ang = vectoangles([autocvar_tremor_ca_brush_view == 1, autocvar_tremor_ca_brush_view == 2, autocvar_tremor_ca_brush_view == 3]);
		if (vsz_x > vsz_y)
			fov = [autocvar_tremor_ca_brush_viewsize, autocvar_tremor_ca_brush_viewsize * (vsz_y / vsz_x), 8192];
		else
			fov = [autocvar_tremor_ca_brush_viewsize * (vsz_x / vsz_y), autocvar_tremor_ca_brush_viewsize, 8192];
		makevectors(ang);
		if (!bt_vieworg_set)
		{
			bt_vieworg = getviewprop(VF_ORIGIN);
			bt_vieworg_set = TRUE;
		}
		drawfill(vmn, vsz, '0 0 0', 1, 0);
		setviewprop(VF_VIEWENTITY, 0);
		setviewprop(VF_PERSPECTIVE, FALSE);
		setviewprop(VF_ORIGIN, bt_vieworg);
		setviewprop(VF_ANGLES, ang);
		setviewprop(VF_MAXDIST, fov_z * 0.5);
		setviewprop(VF_MINDIST, -fov_z * 0.5);
		setviewprop(VF_FOV, fov);
		if (curmousepos_x >= vmn_x && curmousepos_x <= vmn_x + vsz_x)
		{
			if (curmousepos_y >= vmn_y && curmousepos_y <= vmn_y + vsz_y)
			{
				mousefar = unproject(curmousepos + '0 0 1');
				mousenear = unproject(curmousepos);
			}
		}
		drawwireframeview(fov * 0.5);
	}
	else
	{
		bt_vieworg_set = FALSE;
		makevectors(input_angles);
	}

	if (!shaders_done)
	{
		shaders_done = TRUE;
		shaderforname("terrainedit",
			"{" "{\n" "map terrainedit\n" "blendfunc add\n"
			"rgbgen vertex\n" "alphagen vertex\n" "}\n" "}");
		shaderforname("chop",
			"{" "cull disable\n" "{\n" "map terrainedit\n" "blendfunc add\n"
			"rgbgen vertex\n" "alphagen vertex\n" "sort nearest\n"
			"nodepthtest\n" "}\n" "}");
	}

	//--- drag displacement (axial, snapped as a target point) ---
	if (bt_points && mousetool != BT_NONE)
	{
		fwd = axialize(v_forward);
		rgt = v_right - (v_right * fwd) * fwd;
		rgt = axialize(rgt);
		up = v_up - (v_up * fwd) * fwd - (v_up * rgt) * rgt;
		up = axialize(up);
		tmp = mousenear + normalize(mousefar - mousenear);
		tmp = planelinepoint(mousenear, tmp, v_forward, bt_point[0] * v_forward);
		displace = tmp - bt_point[0];
		if (mousetool == BT_ROTATE)
		{
			//angle about the axial view axis through the pivot
			bt_rotate_axis = fwd;
			avec = bt_point[0] - bt_pivot;
			avec = avec - (avec * fwd) * fwd;
			bvec = tmp - bt_pivot;
			bvec = bvec - (bvec * fwd) * fwd;
			if (vlen(avec) < 1 || vlen(bvec) < 1)
				bt_rotate_deg = 0;
			else
			{
				bt_rotate_deg = acos(bound(-1, (avec * bvec) / (vlen(avec) * vlen(bvec)), 1)) * 57.29578;
				if (crossproduct(avec, bvec) * fwd < 0)
					bt_rotate_deg = -bt_rotate_deg;
			}
			if (!nogrid)
				bt_rotate_deg = rint(bt_rotate_deg / 15) * 15;
			if (fwd_z)
				bt_rotate_angles = [0, bt_rotate_deg * fwd_z, 0];
			else if (fwd_y)
				bt_rotate_angles = [bt_rotate_deg * fwd_y, 0, 0];
			else
				bt_rotate_angles = [0, 0, bt_rotate_deg * fwd_x];
			displace = '0 0 0';
		}
		else
		{
			if (mousetool != BT_VERTEXEDIT && mousetool != BT_CREATEDRAG)
			{
				//snap the target point, not the displacement vector
				displace = brush_snappoint(bt_point[0] + displace) - bt_point[0];
			}
			if (altdown)
				bt_displace_x = displace * fwd;
			else
			{
				bt_displace_y = displace * rgt;
				bt_displace_z = displace * up;
			}
			displace = bt_displace_x * fwd + bt_displace_y * rgt + bt_displace_z * up;
			if (mousetool == BT_VERTEXEDIT)
				displace = brush_snappoint(displace + bt_point[0]);
		}
	}

	if (vertedit.numidx)
	{
		if (brushtool != BT_VERTEXEDIT && mousetool != BT_VERTEXEDIT)
		{
			vertedit.numidx = 0;
			vertedit.numverts = 0;
			vertedit_changed = FALSE;
		}
	}

	if (vertedit.numidx && (brushtool == BT_VERTEXEDIT || mousetool == BT_VERTEXEDIT))
	{
		R_BeginPolygon("chop");
		for (point = 0; point + 2 < vertedit.numidx; point += 3)
		{
			col = '0 0.1 0';
			R_PolygonVertex(vertedit.p[vertedit.i[point + 0]], '0 0', col, 1);
			R_PolygonVertex(vertedit.p[vertedit.i[point + 1]], '0 0', col, 1);
			R_EndPolygon();
			R_PolygonVertex(vertedit.p[vertedit.i[point + 1]], '0 0', col, 1);
			R_PolygonVertex(vertedit.p[vertedit.i[point + 2]], '0 0', col, 1);
			R_EndPolygon();
			R_PolygonVertex(vertedit.p[vertedit.i[point + 2]], '0 0', col, 1);
			R_PolygonVertex(vertedit.p[vertedit.i[point + 0]], '0 0', col, 1);
			R_EndPolygon();
		}
		DrawAxisExtensions(vertedit.p, vertedit.numverts, "terrainedit", '1 0.3 0.3', 1);
		if (mousedown && mousetool == BT_VERTEXEDIT)
		{
			if (bt_points == 1 && vertedit.selectedvert1 != -1)
			{
				if (vertedit.selectedvert2 != -1)
					vertedit.p[vertedit.selectedvert2] = displace + bt_point[2];
				vertedit.p[vertedit.selectedvert1] = displace + bt_point[1];
				if (displace != bt_point[0])
					vertedit_changed = TRUE;
			}
		}
		else
			bt_points = 0;
		brush_valid_quiet = TRUE;
		Rebrushify(&vertedit, TRUE);
		brush_valid_quiet = FALSE;
	}
	else if (brushtool == BT_CREATE)
	{
		editor_brushes_drawselected();
		if (bt_points > 2)
		{
			brush_valid_quiet = TRUE;
			tmp_numfaces = BrushFromPoints(tmp_faces, tmp_faces.length, bt_point, bt_points, autocvar_tremor_ca_newbrushheight);
			brush_valid_quiet = FALSE;
			if (tmp_numfaces)
				DrawQCBrushWireframe(tmp_faces, tmp_numfaces, "chop", '1 0 0', 1);
		}
	}
	else if (mousetool == BT_CREATEDRAG && bt_points)
	{
		displace = displace - axialize(v_forward) * autocvar_tremor_ca_grid;
		mid = brush_snappoint(bt_point[0]);
		displace = brush_snappoint(mid + displace) - mid;
		tmp_faces[0].planenormal = '1 0 0';
		tmp_faces[1].planenormal = '-1 0 0';
		tmp_faces[2].planenormal = '0 1 0';
		tmp_faces[3].planenormal = '0 -1 0';
		tmp_faces[4].planenormal = '0 0 1';
		tmp_faces[5].planenormal = '0 0 -1';
		tmp_faces[0].planedist = mid[0];
		tmp_faces[1].planedist = -mid[0];
		tmp_faces[2].planedist = mid[1];
		tmp_faces[3].planedist = -mid[1];
		tmp_faces[4].planedist = mid[2];
		tmp_faces[5].planedist = -mid[2];
		tmp_numfaces = 6;
		tmp_contents = 1;
		tmp_faces[0 + (displace_x < 0)].planedist += fabs(displace_x);
		tmp_faces[2 + (displace_y < 0)].planedist += fabs(displace_y);
		tmp_faces[4 + (displace_z < 0)].planedist += fabs(displace_z);
		for (facenum = 0; facenum < tmp_numfaces; facenum++)
		{
			tmp_faces[facenum].shadername = autocvar_tremor_ca_newbrushtexture;
			reset_texturecoords(&tmp_faces[facenum]);
		}
		DrawQCBrushWireframe(tmp_faces, tmp_numfaces, "chop", '1 0 0', 1);
		if (!mousedown)
		{
			if (fabs(displace_x) < 1 || fabs(displace_y) < 1 || fabs(displace_z) < 1)
				brush_msg("Draw-create cancelled: brush would have zero thickness - drag further");
			else if (brush_history_create(selectedbrushmodel, tmp_faces, tmp_numfaces, tmp_contents, TRUE))
				brush_msg("Created brush (session-only, undoable)");
			bt_points = 0;
			mousetool = BT_NONE;
		}
	}
	else if (brushtool == BT_SLICE)
	{
		editor_brushes_drawselected();
		if (bt_points >= 1)
		{
			tmp = crossproduct(bt_point[2] - bt_point[0], bt_point[1] - bt_point[0]);
			if (vlen(tmp) > 0.5)
			{
				for (sb = 0; sb < selectedbrushcount; sb++)
				{
					model = selectedbrushes[sb].model;
					brush = selectedbrushes[sb].id;
					if (brush_facecount(model, brush) >= BRUSH_MAXFACES)
						continue;	//preview would write tmp_faces[64]
					tmp_numfaces = brush_get(model, brush, tmp_faces, tmp_faces.length - 1, &tmp_contents);
					tmp_faces[tmp_numfaces].planenormal = normalize(tmp);
					tmp_faces[tmp_numfaces].planedist = bt_point[0] * tmp_faces[tmp_numfaces].planenormal;
					tmp_faces[tmp_numfaces].shadername = tmp_faces[0].shadername;
					reset_texturecoords(&tmp_faces[tmp_numfaces]);
					DrawQCBrushWireframe(tmp_faces, tmp_numfaces + 1, "chop", '1 0 0', 1);
					tmp_faces[tmp_numfaces].planenormal *= -1;
					tmp_faces[tmp_numfaces].planedist *= -1;
					DrawQCBrushWireframe(tmp_faces, tmp_numfaces + 1, "chop", '0 1 0', 1);
				}
			}
		}
	}
	else if (bt_points && (mousetool == BT_PUSHFACE || mousetool == BT_MOVETEXTURE || mousetool == BT_MOVE || mousetool == BT_CLONEDISPLACE || mousetool == BT_ROTATE))
	{
		committing = !mousedown;
		count = selectedbrushcount;
		if (count > dragsel.length)
			count = dragsel.length;
		for (sb = 0; sb < count; sb++)
			dragsel[sb] = selectedbrushes[sb];
		changed = 0;
		if (committing)
			brush_history_begin();
		for (sb = 0; sb < count; sb++)
		{
			model = dragsel[sb].model;
			brush = dragsel[sb].id;
			face = dragsel[sb].face;
			if (brush <= 0)
				continue;
			if (brush_facecount(model, brush) > BRUSH_MAXFACES)
				continue;	//refused at drag start with a message
			tmp_numfaces = brush_get(model, brush, tmp_faces, tmp_faces.length, &tmp_contents);
			if (!tmp_numfaces)
				continue;
			if (mousetool == BT_PUSHFACE || mousetool == BT_MOVETEXTURE)
			{
				if (face < 1 || face > tmp_numfaces)
					continue;
			}
			if (mousetool == BT_PUSHFACE)
				tmp_faces[face - 1].planedist += tmp_faces[face - 1].planenormal * displace;
			else if (mousetool == BT_MOVETEXTURE)
			{
				tmp_faces[face - 1].sbias -= tmp_faces[face - 1].sdir * displace;
				tmp_faces[face - 1].tbias -= tmp_faces[face - 1].tdir * displace;
			}
			else if (mousetool == BT_MOVE || mousetool == BT_CLONEDISPLACE)
				brushface_translate(tmp_faces, tmp_numfaces, displace);
			else if (mousetool == BT_ROTATE)
			{
				makevectors(bt_rotate_angles);
				brushface_translate(tmp_faces, tmp_numfaces, -bt_pivot);
				brushface_rotate(tmp_faces, tmp_numfaces);
				brushface_translate(tmp_faces, tmp_numfaces, bt_pivot);
				makevectors(input_angles);
				if (autocvar_tremor_ca_brush_view)
					makevectors(ang);
			}
			if (mousetool == BT_MOVETEXTURE)
			{
				points = brush_calcfacepoints(face, tmp_faces, tmp_numfaces, facepoints, facepoints.length);
				if (points)
				{
					if (bt_last_texshader != tmp_faces[face - 1].shadername)
					{
						bt_last_texshader = tmp_faces[face - 1].shadername;
						shaderforname(bt_last_texshader,
							sprintf("{" "{\n" "map \"%s\"\n" "rgbgen vertex\n"
								"alphagen vertex\n" "}\n" "}", bt_last_texshader));
					}
					sz = drawgetimagesize(tmp_faces[face - 1].shadername);
					if (sz_x < 1)
						sz_x = 64;
					if (sz_y < 1)
						sz_y = 64;
					R_BeginPolygon(tmp_faces[face - 1].shadername);
					for (point = 0; point < points; point++)
						R_PolygonVertex(facepoints[point] + tmp_faces[face - 1].planenormal * 0.1,
							[(facepoints[point] * tmp_faces[face - 1].sdir + tmp_faces[face - 1].sbias) / sz_x,
							 (facepoints[point] * tmp_faces[face - 1].tdir + tmp_faces[face - 1].tbias) / sz_y],
							'0.7 0.7 0.7', 1);
					R_EndPolygon();
				}
			}
			else
			{
				for (facenum = 0; facenum < tmp_numfaces;)
				{
					points = brush_calcfacepoints(++facenum, tmp_faces, tmp_numfaces, facepoints, facepoints.length);
					if (!points)
						continue;
					col = (facenum == face) ? '1 0 0' : '0 0.5 0';
					R_BeginPolygon("chop");
					R_PolygonVertex(facepoints[0], '0 0', col, 1);
					for (point = 0; point < points - 1;)
					{
						point++;
						R_PolygonVertex(facepoints[point], '0 0', col, 1);
						R_EndPolygon();
						R_PolygonVertex(facepoints[point], '0 0', col, 1);
					}
					R_PolygonVertex(facepoints[0], '0 0', col, 1);
					R_EndPolygon();
				}
			}
			DrawQCBrushWireframe(tmp_faces, tmp_numfaces, "terrainedit", '0 0 1', 1);
			if (!sb)
			{
				DebrushifyLite(tmp_faces, tmp_numfaces);
				DrawAxisExtensions(vertedit.p, vertedit.numverts, "terrainedit", '0 0 0.3', 1);
				vertedit.numverts = 0;
			}
			if (committing)
			{
				if (mousetool == BT_ROTATE)
				{
					if (fabs(bt_rotate_deg) < 0.01)
						continue;	//zero-rotation click: no history churn
					if (brush_history_edit(model, brush, tmp_faces, tmp_numfaces, tmp_contents))
						changed++;
				}
				else if (displace * displace < 0.01)
					continue;	//zero-displacement click: no history churn
				else if (mousetool == BT_CLONEDISPLACE)
				{
					if (brush_history_create(model, tmp_faces, tmp_numfaces, tmp_contents, TRUE))
						changed++;
				}
				else if (brush_history_edit(model, brush, tmp_faces, tmp_numfaces, tmp_contents))
					changed++;
			}
		}
		if (committing)
		{
			brush_history_end();
			if (changed)
				brush_msg(sprintf("%s %i brush(es) (session-only, undoable)",
					(mousetool == BT_CLONEDISPLACE) ? "Cloned" :
					(mousetool == BT_ROTATE) ? "Rotated" :
					(mousetool == BT_PUSHFACE) ? "Pushed face on" :
					(mousetool == BT_MOVETEXTURE) ? "Scrolled texture on" : "Moved", changed));
			bt_points = 0;
			mousetool = BT_NONE;
			bt_rotate_deg = 0;
			bt_rotate_angles = '0 0 0';
		}
	}
	else if (selectedbrushcount)
		editor_brushes_drawselected();

	//mouse trace for point previews; sky hits place nothing
	brush_trace();
	points = bt_points;
	if (brushtool == BT_SLICE && bt_points >= 1)
		points = 3;
	if (brushtool == BT_CREATE && bt_trace_hit && points < bt_point.length)
		bt_point[points++] = brush_snappoint(trace_endpos);
	if (points > 1)
	{
		R_BeginPolygon("chop");
		for (point = 0; point < points; point++)
			R_PolygonVertex(bt_point[point], '0 0', '0 0 1', 1);
		R_EndPolygon();
	}
	if (mousetool == BT_ROTATE && bt_points)
		DrawAxisExtensions(&bt_pivot, 1, "chop", '1 0.84 0', 1);
};

string(int tool) brush_tool_name =
{
	switch (tool)
	{
	case BT_MOVE: return "Move";
	case BT_CLONEDISPLACE: return "Clone";
	case BT_CREATEDRAG: return "Draw-create";
	case BT_CREATE: return "Paint-create";
	case BT_SLICE: return "Slice";
	case BT_ROTATE: return "Rotate";
	case BT_PUSHFACE: return "Push face";
	case BT_MOVETEXTURE: return "Scroll texture";
	case BT_VERTEXEDIT: return "Vertex edit";
	case BT_MERGE: return "Merge";
	default: return "Select";
	}
};
void(int tool) brush_set_tool =
{
	brushtool = tool;
	bt_points = 0;
	mousetool = BT_NONE;
	if (tool != BT_VERTEXEDIT)
	{
		vertedit.numidx = 0;
		vertedit.numverts = 0;
		vertedit_changed = FALSE;
	}
	if (tool == BT_SLICE && !selectedbrushcount)
		brush_msg("Slice: select brush(es) first, then click 3 points and press Enter");
	else if (tool == BT_VERTEXEDIT && !vertedit.numidx)
		brush_msg("Vertex edit: click a brush (no preselection needed)");
	else if (tool == BT_MERGE)
		brush_msg("Merge: select one brush, then click the brush sharing a plane with it");
	else if (tool == BT_CREATE)
		brush_msg("Paint-create: click convex planar points, Enter creates, Esc cancels");
	else if (tool == BT_PUSHFACE || tool == BT_MOVETEXTURE)
		brush_msg(sprintf("%s: drag the clicked face (Alt = depth)", brush_tool_name(tool)));
	else
		brush_msg(sprintf("%s tool (Alt drag = depth, Shift+click = add to selection)", brush_tool_name(tool)));
};

static float(vector pos, vector size, string label, float active, float destructive, string tip) bt_button =
{
	local float clicked;
	clicked = ca_button(pos, size, label, active, destructive);
	if (ca_hovered(pos, size))
		ca_tooltip(tip);
	return clicked;
};

void(vector mousepos) editor_brushes_overlay =
{
	local int point, i, selcount, face;
	local vector mid, pos, size, bpos, bsize;
	local float dist, bestdist, w, y, bh, gap, bw;
	local string txt;
	//vertex hover picking (runs even with panels hidden)
	if (vertedit.numidx && !mousedown)
	{
		vertedit.selectedvert1 = -1;
		vertedit.selectedvert2 = -1;
		bestdist = 16 * 16;
		for (point = 0; point < vertedit.numverts; point++)
		{
			mid = project(vertedit.p[point]);
			dist = (mousepos_x - mid_x) * (mousepos_x - mid_x) + (mousepos_y - mid_y) * (mousepos_y - mid_y);
			if (dist < bestdist && mid_z > 0)
			{
				bestdist = dist;
				vertedit.selectedvert1 = point;
			}
		}
		for (point = 0; point + 2 < vertedit.numidx; point += 3)
		{
			for (i = 0; i < 3; i++)
			{
				mid = project(0.5 * (vertedit.p[vertedit.i[point + i]] + vertedit.p[vertedit.i[point + ((i + 1) % 3)]]));
				dist = (mousepos_x - mid_x) * (mousepos_x - mid_x) + (mousepos_y - mid_y) * (mousepos_y - mid_y);
				if (dist < bestdist && mid_z > 0)
				{
					bestdist = dist;
					vertedit.selectedvert1 = vertedit.i[point + i];
					vertedit.selectedvert2 = vertedit.i[point + ((i + 1) % 3)];
				}
			}
		}
	}
	if (vertedit.selectedvert1 != -1 && vertedit.numidx)
	{
		mid = project(vertedit.p[vertedit.selectedvert1]);
		if (mid_z >= 0)
			drawfill([mid_x, mid_y] - '2 2', [4, 4], [0.2, 0.2, 1], 1, 0);
	}
	if (vertedit.selectedvert2 != -1 && vertedit.numidx)
	{
		mid = project(vertedit.p[vertedit.selectedvert2]);
		if (mid_z >= 0)
			drawfill([mid_x, mid_y] - '2 2', [4, 4], [0.2, 0.2, 1], 1, 0);
	}

	if (!ca_panels_visible)
	{
		if (editor_brushes_dirty)
			ca_text([8 * ca_scale_f, ca_top_h() + 4 * ca_scale_f, 0], ca_row_h(),
				"Brush edits SESSION-ONLY (Tab: toolbar / export)", CA_WARN);
		return;
	}

	//--- left toolbar (ca_panel registers its rect: clicks never fall through) ---
	w = 212 * ca_scale_f;
	bh = 22 * ca_scale_f;
	gap = 3 * ca_scale_f;
	bw = (w - 16 * ca_scale_f - gap) * 0.5;
	pos = [8 * ca_scale_f, ca_top_h() + 8 * ca_scale_f, 0];
	size = [w, 6 * ca_row_h() + 14 * (bh + gap) + (autocvar_tremor_ca_brush_view ? bh + gap : 0) + 20 * ca_scale_f, 0];
	ca_panel(pos, size, "Brushes (prototype)");
	y = pos_y + ca_row_h() + 6 * ca_scale_f;
	ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
		editor_brushes_dirty ? "SESSION-ONLY edits - not saved to map!" : "Session-only: no save to .bsp/.hmp",
		editor_brushes_dirty ? CA_WARN : CA_TEXT_2);
	y += ca_row_h();
	ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
		"Export .map snapshot to keep work", CA_TEXT_2);
	y += ca_row_h() + 2 * ca_scale_f;

#define BTBTN(col, label, tool, tip) \
	bpos = [pos_x + 8 * ca_scale_f + col * (bw + gap), y, 0]; \
	bsize = [bw, bh, 0]; \
	if (bt_button(bpos, bsize, label, brushtool == tool, FALSE, tip)) \
		brush_set_tool(tool);
	BTBTN(0, "Move", BT_MOVE, "Drag selected brushes (Alt = depth)")
	BTBTN(1, "Clone", BT_CLONEDISPLACE, "Drag to clone selected brushes")
	y += bh + gap;
	BTBTN(0, "Draw", BT_CREATEDRAG, "Drag on a surface to draw a box brush")
	BTBTN(1, "Paint", BT_CREATE, "Click convex planar points, Enter creates")
	y += bh + gap;
	BTBTN(0, "Slice", BT_SLICE, "Select, click 3 points, Enter slices")
	BTBTN(1, "Rotate", BT_ROTATE, "Drag around view axis (15 deg snap, Alt free via nogrid)")
	y += bh + gap;
	BTBTN(0, "Push face", BT_PUSHFACE, "Drag the clicked face in/out")
	BTBTN(1, "Scroll tex", BT_MOVETEXTURE, "Drag to scroll clicked face texture")
	y += bh + gap;
	BTBTN(0, "Vertex", BT_VERTEXEDIT, "Click a brush, drag verts, Enter commits")
	BTBTN(1, "Merge", BT_MERGE, "Select one brush, click its plane-sharing neighbour")
	y += bh + gap;
#undef BTBTN

#define BTAct(col, label, destructive, tip) \
	bpos = [pos_x + 8 * ca_scale_f + col * (bw + gap), y, 0]; \
	bsize = [bw, bh, 0];
	BTAct(0, "Subtract", FALSE, "Carve selection out of overlapping brushes")
	if (bt_button(bpos, bsize, "Subtract", FALSE, FALSE, "Carve selection out of overlapping brushes"))
		brushedit_subtract();
	BTAct(1, "Delete", TRUE, "Delete selected brushes (undoable)")
	if (bt_button(bpos, bsize, "Delete", FALSE, TRUE, "Delete selected brushes (undoable)"))
		localcmd("brushedit_delete\n");
	y += bh + gap;
	BTAct(0, "Undo", FALSE, "Undo last brush operation")
	if (bt_button(bpos, bsize, "Undo", FALSE, FALSE, "Undo last brush operation"))
		brush_undo();
	BTAct(1, "Redo", FALSE, "Redo undone brush operation")
	if (bt_button(bpos, bsize, "Redo", FALSE, FALSE, "Redo undone brush operation"))
		brush_redo();
	y += bh + gap;
	BTAct(0, "Set texture", FALSE, "Apply tremor_ca_newbrushtexture to clicked face / brush")
	if (bt_button(bpos, bsize, "Set texture", FALSE, FALSE,
		sprintf("Apply '%s' (tremor_ca_newbrushtexture) to clicked face, else whole brush", autocvar_tremor_ca_newbrushtexture)))
		brushedit_settexture();
	BTAct(1, "Reset tex", FALSE, "Reset texture coords (clicked face / brush)")
	if (bt_button(bpos, bsize, "Reset tex", FALSE, FALSE, "Reset texture coords (clicked face, else whole brush)"))
		brushedit_resettextures();
	y += bh + gap;
	BTAct(0, "Export sel", FALSE, "Write selected brushes to data/*.map snapshot")
	if (bt_button(bpos, bsize, "Export sel", FALSE, FALSE, "Write selected brushes to a data/*.map snapshot (not a save)"))
		brushedit_export(TRUE);
	BTAct(1, "Export all", FALSE, "Write all brushes to data/*.map snapshot")
	if (bt_button(bpos, bsize, "Export all", FALSE, FALSE, "Write all world brushes to a data/*.map snapshot (not a save)"))
		brushedit_export(FALSE);
	y += bh + gap + 2 * ca_scale_f;
#undef BTAct

	//grid / snap / height
	if (bt_button([pos_x + 8 * ca_scale_f, y, 0], [34 * ca_scale_f, bh, 0], "-", FALSE, FALSE, "Halve grid"))
		autocvar_tremor_ca_grid = bound(1, autocvar_tremor_ca_grid * 0.5, 256);
	ca_text_c([pos_x + 42 * ca_scale_f, y, 0], [w - 84 * ca_scale_f, bh, 0],
		sprintf("Grid %g", autocvar_tremor_ca_grid), CA_TEXT_1);
	if (bt_button([pos_x + w - 42 * ca_scale_f, y, 0], [34 * ca_scale_f, bh, 0], "+", FALSE, FALSE, "Double grid"))
		autocvar_tremor_ca_grid = bound(1, autocvar_tremor_ca_grid * 2, 256);
	y += bh + gap;
	if (ca_toggle([pos_x + 8 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, bh, 0], "Snap to grid/verts", !nogrid))
		nogrid = !nogrid;
	if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, bh, 0]))
		ca_tooltip("Grid + nearest-vertex snap (+brushedit_nogrid hold also disables)");
	y += bh + gap;
	ca_slider("ca_brush_height", [pos_x + 8 * ca_scale_f, y, 0],
		[w - 16 * ca_scale_f, bh, 0], "Height", autocvar_tremor_ca_newbrushheight, 8, 256, 0);
	if (ca_hovered([pos_x + 8 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, bh, 0]))
		ca_tooltip("Paint-create extrusion height (tremor_ca_newbrushheight)");
	y += bh + gap;

	//view: perspective / ortho X Y Z, zoom + pan (ortho only)
	bw = (w - 16 * ca_scale_f - 3 * gap) * 0.25;
	for (i = 0; i < 4; i++)
	{
		txt = (i == 0) ? "Persp" : (i == 1) ? "Top" : (i == 2) ? "Front" : "Side";
		bpos = [pos_x + 8 * ca_scale_f + i * (bw + gap), y, 0];
		if (bt_button(bpos, [bw, bh, 0], txt, autocvar_tremor_ca_brush_view == i, FALSE,
			i ? "Ortho wireframe view (pan/zoom below)" : "Normal perspective view"))
		{
			autocvar_tremor_ca_brush_view = i;
			bt_vieworg_set = FALSE;
		}
	}
	y += bh + gap;
	bw = (w - 16 * ca_scale_f - 5 * gap) / 6;
	if (bt_button([pos_x + 8 * ca_scale_f, y, 0], [bw, bh, 0], "-", FALSE, FALSE, "Ortho zoom in"))
		autocvar_tremor_ca_brush_viewsize = bound(128, autocvar_tremor_ca_brush_viewsize * 0.5, 8192);
	if (bt_button([pos_x + 8 * ca_scale_f + (bw + gap), y, 0], [bw, bh, 0], "+", FALSE, FALSE, "Ortho zoom out"))
		autocvar_tremor_ca_brush_viewsize = bound(128, autocvar_tremor_ca_brush_viewsize * 2, 8192);
	//pan along the ortho view's right/up
	makevectors(vectoangles([autocvar_tremor_ca_brush_view == 1, autocvar_tremor_ca_brush_view == 2, autocvar_tremor_ca_brush_view == 3]));
	if (bt_button([pos_x + 8 * ca_scale_f + 2 * (bw + gap), y, 0], [bw, bh, 0], "<", FALSE, FALSE, "Pan ortho view left"))
		bt_vieworg = bt_vieworg - v_right * autocvar_tremor_ca_brush_viewsize * 0.25;
	if (bt_button([pos_x + 8 * ca_scale_f + 3 * (bw + gap), y, 0], [bw, bh, 0], ">", FALSE, FALSE, "Pan ortho view right"))
		bt_vieworg = bt_vieworg + v_right * autocvar_tremor_ca_brush_viewsize * 0.25;
	if (bt_button([pos_x + 8 * ca_scale_f + 4 * (bw + gap), y, 0], [bw, bh, 0], "^", FALSE, FALSE, "Pan ortho view up"))
		bt_vieworg = bt_vieworg + v_up * autocvar_tremor_ca_brush_viewsize * 0.25;
	if (bt_button([pos_x + 8 * ca_scale_f + 5 * (bw + gap), y, 0], [bw, bh, 0], "v", FALSE, FALSE, "Pan ortho view down"))
		bt_vieworg = bt_vieworg - v_up * autocvar_tremor_ca_brush_viewsize * 0.25;
	makevectors(input_angles);
	y += bh + gap + 2 * ca_scale_f;
	if (autocvar_tremor_ca_brush_view)
	{
		if (bt_button([pos_x + 8 * ca_scale_f, y, 0], [w - 16 * ca_scale_f, bh, 0],
			"Ortho: wireframe only - Centre on player", FALSE, FALSE,
			"Ortho is a wireframe aid; editing traces real brushes"))
			bt_vieworg_set = FALSE;
		y += bh + gap;
	}

	//status info
	selcount = 0;
	face = 0;
	for (i = 0; i < selectedbrushcount; i++)
	{
		if (selectedbrushes[i].id > 0)
		{
			selcount++;
			face = selectedbrushes[i].face;
		}
	}
	ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
		sprintf("%s | sel %i%s | model %i", brush_tool_name(brushtool), selcount,
			face ? sprintf(" face %i", face) : "", selectedbrushmodel), CA_GOLD);
	y += ca_row_h();
	ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
		sprintf("Undo %i  Redo %i  Tex %s", history - history_min, history_max - history,
			autocvar_tremor_ca_newbrushtexture), CA_TEXT_2);
	y += ca_row_h();
	ca_text([pos_x + 8 * ca_scale_f, y, 0], ca_row_h(),
		ca_clip(brush_status, w - 16 * ca_scale_f), CA_TEXT_1);
};

#define brusheditormodes
#append brusheditormodes brusheditormode("move", BT_MOVE)
#append brusheditormodes brusheditormode("clone", BT_CLONEDISPLACE)
#append brusheditormodes brusheditormode("draw", BT_CREATEDRAG)
#append brusheditormodes brusheditormode("rotate", BT_ROTATE)
#append brusheditormodes brusheditormode("pushface", BT_PUSHFACE)
#append brusheditormodes brusheditormode("scrolltex", BT_MOVETEXTURE)
#append brusheditormodes brusheditormode("vertex", BT_VERTEXEDIT)

void() editor_brushes_registercommands =
{
#define brusheditormode(n,v) registercommand("+brushedit_"n, ""); registercommand("-brushedit_"n, "");
brusheditormodes
#undef brusheditormode
	registercommand("brushedit_undo", "");
	registercommand("brushedit_redo", "");
	registercommand("brushedit_delete", "");
	registercommand("brushedit_create", "");
	registercommand("brushedit_slice", "");
	registercommand("brushedit_matchface", "");
	registercommand("brushedit_resettexcoords", "");
	registercommand("brushedit_settexture", "");
	registercommand("brushedit_subtract", "");
	registercommand("brushedit_export", "");
	registercommand("brushedit_export_selected", "");
	registercommand("brushedit_binds", "");
	registercommand("brushedit_binds_default", "");
	registercommand("+brushedit_nogrid", "");
	registercommand("-brushedit_nogrid", "");
};

float() editor_brushes_command =
{
	local int i, model, brush;
	switch (argv(0))
	{
#define brusheditormode(n,v) case "+brushedit_"n: brush_set_tool(v); break; case "-brushedit_"n: if (brushtool == v) { brushtool = BT_MOVE; bt_points = 0; } break;
brusheditormodes
#undef brusheditormode
	case "brushedit_undo": brush_undo(); break;
	case "brushedit_redo": brush_redo(); break;
	case "brushedit_create": brush_set_tool(BT_CREATE); break;
	case "brushedit_slice": brush_set_tool(BT_SLICE); break;
	case "+brushedit_nogrid": nogrid = TRUE; break;
	case "-brushedit_nogrid": nogrid = FALSE; break;
	case "brushedit_matchface":
		//merge first selected brush with the brush under the cursor
		if (!selectedbrushcount)
		{
			brush_msg("Merge: select a brush first, then aim at its neighbour");
			break;
		}
		if (!brush_trace() || !trace_brush_id)
		{
			brush_msg("Merge: aim at the brush to merge with (nothing hit)");
			break;
		}
		model = selectedbrushes[0].model;
		brush = selectedbrushes[0].id;
		if ((int)trace_ent.modelindex != model)
		{
			brush_msg("Merge: brushes are in different models");
			break;
		}
		mergebrushes(model, brush, trace_brush_id, selectedbrushes[0].face, trace_brush_faceid);
		break;
	case "brushedit_resettexcoords": brushedit_resettextures(); break;
	case "brushedit_settexture": brushedit_settexture(); break;
	case "brushedit_subtract": brushedit_subtract(); break;
	case "brushedit_export": brushedit_export(FALSE); break;
	case "brushedit_export_selected": brushedit_export(TRUE); break;
	case "brushedit_delete":
		if (!selectedbrushcount)
		{
			brush_msg("Delete: nothing selected");
			break;
		}
		i = 0;
		brush_history_begin();
		while (selectedbrushcount)
		{
			model = selectedbrushes[0].model;
			brush = selectedbrushes[0].id;
			if (brush_history_delete(model, brush))
				i++;
			else
				brush_deselect(model, brush);	//stale/oversized: drop entry, keep going
		}
		brush_history_end();
		vertedit.numidx = 0;
		vertedit.numverts = 0;
		if (i)
			brush_msg(sprintf("Deleted %i brush(es) (session-only, undoable)", i));
		break;
	case "brushedit_binds_default":
		localcmd("echo Setting default brusheditor bindings (session-only editor)\\n");
		localcmd("bind ctrl+z brushedit_undo\n");
		localcmd("bind ctrl+y brushedit_redo\n");
		localcmd("bind ctrl+i brushedit_create\n");
		localcmd("bind ctrl+s brushedit_slice\n");
		localcmd("bind ctrl+m brushedit_matchface\n");
		localcmd("bind ctrl+e brushedit_export_selected\n");
		localcmd("bind ctrl+delete brushedit_delete\n");
		localcmd("bind ctrl+backspace brushedit_subtract\n");
		localcmd("bind ctrl+g +brushedit_move\n");
		localcmd("bind ctrl+c +brushedit_clone\n");
		localcmd("bind ctrl+d +brushedit_draw\n");
		localcmd("bind ctrl+r +brushedit_rotate\n");
		localcmd("bind ctrl+f +brushedit_pushface\n");
		localcmd("bind ctrl+t +brushedit_scrolltex\n");
		localcmd("bind ctrl+v +brushedit_vertex\n");
		break;
	case "brushedit_binds":
		localcmd("conmenu \"\"\n");
		i = 0;
		localcmd(sprintf("menutext 0 %i \"Brushes: SESSION-ONLY prototype, export .map to keep work\" \"\"\n", i += 8));
		localcmd(sprintf("menutext 0 %i \"Set Default Bindings\" \"brushedit_binds_default\"\n", i += 8));
		i += 8;
		localcmd(sprintf("menubind 0 %i \"brushedit_create\" \"Paint-create\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_slice\" \"Slice\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_matchface\" \"Merge with aimed brush\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_settexture\" \"Set texture (tremor_ca_newbrushtexture)\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_export_selected\" \"Export selected .map snapshot\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_delete\" \"Delete\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_subtract\" \"Subtract\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_undo\" \"Undo\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"brushedit_redo\" \"Redo\"\n", i += 8));
		localcmd(sprintf("menubind 0 %i \"+brushedit_nogrid\" \"Hold: disable grid\"\n", i += 8));
#define brusheditormode(n,v) localcmd(sprintf("menubind 0 %i \"+brushedit_"n"\" \"Hold: "n"\"\n", i += 8));
brusheditormodes
#undef brusheditormode
		break;
	default:
		return FALSE;
	}
	cvar_set("tremor_ca_show", "1");
	cvar_set("tremor_ca_editormode", ftos(MODE_BRUSHEDIT));
	return TRUE;
};

void(entity e) editor_brush_set_entity
{
};

float(float key, float unic, vector mousepos) editor_brushes_key =
{
	local int i, sb, model, brush, tracemodel, oldcount, sliced, pt, pts;
	local float d;
	local vector bbox0, bbox1, nrm;
	static vector bbox[2];
	static selbrush_t slice_sel[512];

	if (key == K_ESCAPE)
	{
		//nothing to cancel: let the shell close the editor
		if (!bt_points)
		{
			if (brushtool == BT_MOVE)
			{
				if (!selectedbrushcount)
				{
					if (!vertedit.numidx)
						return FALSE;
				}
			}
		}
		bt_points = 0;
		mousetool = BT_NONE;
		mousedown = FALSE;
		vertedit.numidx = 0;
		vertedit.numverts = 0;
		vertedit_changed = FALSE;
		if (brushtool != BT_MOVE)
			brush_set_tool(BT_MOVE);
		else
			brush_deselectall();
		return TRUE;
	}
	if (key == K_MOUSE1)
	{
		if (ca_over_panel(mousepos))
			return TRUE;	//toolbar clicks never fall through to the world
		if (vertedit.numidx)
		{
			if (vertedit.selectedvert1 != -1)
			{
				mousedown = TRUE;
				mousetool = BT_VERTEXEDIT;
				if (vertedit.selectedvert2 != -1)
				{
					bt_point[0] = 0.5 * (vertedit.p[vertedit.selectedvert1] + vertedit.p[vertedit.selectedvert2]);
					bt_point[1] = vertedit.p[vertedit.selectedvert1] - bt_point[0];
					bt_point[2] = vertedit.p[vertedit.selectedvert2] - bt_point[0];
				}
				else
				{
					bt_point[0] = vertedit.p[vertedit.selectedvert1];
					bt_point[1] = '0 0 0';
					bt_point[2] = '0 0 0';
				}
				bt_points = 1;
				bt_displace = '0 0 0';
			}
			else
				brush_msg("Vertex edit: hover a vertex/edge to drag it, Enter commits, Esc cancels");
			return TRUE;
		}

		if (!brush_trace() || !trace_brush_id || !trace_ent.modelindex)
		{
			//sky / no hit: never place points or clear selection
			if (brushtool == BT_CREATE || brushtool == BT_SLICE)
				brush_msg("No surface hit - point not placed");
			return TRUE;
		}
		tracemodel = (int)trace_ent.modelindex;

		if (brushtool == BT_MERGE)
		{
			if (!selectedbrushcount)
			{
				brush_select(tracemodel, trace_brush_id);
				brush_setface(tracemodel, trace_brush_id, trace_brush_faceid);
				brush_msg("Merge: now click the brush sharing a plane with it");
			}
			else if (selectedbrushes[0].model != tracemodel)
				brush_msg("Merge: brushes are in different models");
			else
				mergebrushes(tracemodel, selectedbrushes[0].id, trace_brush_id,
					selectedbrushes[0].face, trace_brush_faceid);
			return TRUE;
		}
		if (brushtool == BT_SLICE || brushtool == BT_CREATE)
		{
			if (brushtool == BT_SLICE && !selectedbrushcount)
			{
				brush_msg("Slice: select brush(es) first (Move tool), then click 3 points");
				return TRUE;
			}
			if (brushtool == BT_SLICE && bt_points > 2)
				bt_points = 2;
			if (bt_points < bt_point.length)
			{
				bt_point[bt_points] = brush_snappoint(trace_endpos);
				bt_points++;
			}
			else
				brush_msg("Create: point limit reached - Enter to create");
			if (brushtool == BT_SLICE && bt_points == 1)
			{
				//auto-fill points 2/3 from the clicked brush bbox so the
				//preview plane is valid before further clicks
				if (brush_getfacepoints(tracemodel, trace_brush_id, 0, bbox, bbox.length) == 2)
				{
					bbox0 = bbox[0];
					bbox1 = bbox[1];
					i = 0;
					if (fabs(trace_plane_normal[1]) > fabs(trace_plane_normal[i]))
						i = 1;
					if (fabs(trace_plane_normal[2]) > fabs(trace_plane_normal[i]))
						i = 2;
					bt_point[1] = bt_point[0];
					bt_point[1][i] = (trace_plane_normal[i] < 0) ? bbox0[i] : bbox1[i];
					i = (i + 1) % 3;
					bt_point[2] = bt_point[0];
					bt_point[2][i] = (trace_plane_normal[i] < 0) ? bbox0[i] : bbox1[i];
				}
			}
			return TRUE;
		}
		if (brushtool == BT_CREATEDRAG)
		{
			selectedbrushmodel = tracemodel;
			mousedown = TRUE;
			mousetool = BT_CREATEDRAG;
			bt_point[0] = brush_snappoint(trace_endpos);
			bt_points = 1;
			bt_displace = '0 0 0';
			return TRUE;
		}
		if (shiftdown)
		{
			if (brush_isselected(tracemodel, trace_brush_id))
				brush_deselect(tracemodel, trace_brush_id);
			else
			{
				brush_select(tracemodel, trace_brush_id);
				brush_setface(tracemodel, trace_brush_id, trace_brush_faceid);
			}
			return TRUE;
		}
		if (!brush_isselected(tracemodel, trace_brush_id))
		{
			brush_deselectall();
			brush_select(tracemodel, trace_brush_id);
			brush_setface(tracemodel, trace_brush_id, trace_brush_faceid);
			if (brushtool == BT_VERTEXEDIT)
				Debrushify(&vertedit, tracemodel, trace_brush_id);
			return TRUE;
		}
		//already selected: record clicked face, then start the tool drag
		brush_setface(tracemodel, trace_brush_id, trace_brush_faceid);
		if (brushtool == BT_VERTEXEDIT)
		{
			Debrushify(&vertedit, tracemodel, trace_brush_id);
			return TRUE;
		}
		if (brushtool == BT_NONE)
			return TRUE;
		for (sb = 0; sb < selectedbrushcount; sb++)
		{
			if (brush_facecount(selectedbrushes[sb].model, selectedbrushes[sb].id) > BRUSH_MAXFACES)
			{
				brush_msg(sprintf("%s refused: a selected brush exceeds %i faces - left untouched",
					brush_tool_name(brushtool), BRUSH_MAXFACES));
				return TRUE;
			}
		}
		if (brushtool == BT_PUSHFACE || brushtool == BT_MOVETEXTURE)
		{
			if (trace_brush_faceid < 1)
			{
				brush_msg(sprintf("%s: click a specific face first", brush_tool_name(brushtool)));
				return TRUE;
			}
		}
		//rotate pivot: bbox centre of the whole selection
		bt_pivot = '0 0 0';
		for (sb = 0; sb < selectedbrushcount; sb++)
		{
			if (brush_getfacepoints(selectedbrushes[sb].model, selectedbrushes[sb].id, 0, bbox, bbox.length) == 2)
			{
				if (!sb)
				{
					bbox0 = bbox[0];
					bbox1 = bbox[1];
				}
				else
				{
					for (i = 0; i < 3; i++)
					{
						if (bbox[0][i] < bbox0[i])
							bbox0[i] = bbox[0][i];
						if (bbox[1][i] > bbox1[i])
							bbox1[i] = bbox[1][i];
					}
				}
			}
		}
		bt_pivot = (bbox0 + bbox1) * 0.5;
		bt_rotate_deg = 0;
		bt_rotate_angles = '0 0 0';
		mousedown = TRUE;
		mousetool = brushtool;
		vertedit.selectedvert1 = -1;
		vertedit.selectedvert2 = -1;
		bt_point[0] = brush_snappoint(trace_endpos);
		bt_points = 1;
		bt_displace = '0 0 0';
		return TRUE;
	}

	if (key == K_ENTER)
	{
		if (vertedit.numidx)
		{
			if (!vertedit_changed)
			{
				brush_msg("Vertex edit: no change - nothing committed");
				vertedit.numidx = 0;
				vertedit.numverts = 0;
			}
			else if (Rebrushify(&vertedit, FALSE))
				brush_msg("Vertex edit committed (session-only, undoable)");
			//on failure the soup is kept so the vertex can be fixed
			mousetool = BT_NONE;
			bt_points = 0;
			mousedown = FALSE;
			return TRUE;
		}
		if (brushtool == BT_CREATE)
		{
			if (bt_points < 3)
			{
				brush_msg("Paint-create: click at least 3 convex planar points first");
				return TRUE;
			}
			tmp_numfaces = BrushFromPoints(tmp_faces, tmp_faces.length, bt_point, bt_points, autocvar_tremor_ca_newbrushheight);
			if (!tmp_numfaces)
				return TRUE;	//points kept; Esc clears
			brush_deselectall();
			if (brush_history_create(selectedbrushmodel, tmp_faces, tmp_numfaces, 1, TRUE))
			{
				bt_points = 0;
				brush_msg("Created brush (session-only, undoable)");
			}
			return TRUE;
		}
		if (brushtool == BT_SLICE)
		{
			if (bt_points < 3)
			{
				brush_msg("Slice: click 3 points first (Enter with no points does nothing)");
				return TRUE;
			}
			if (!selectedbrushcount)
			{
				brush_msg("Slice: nothing selected");
				return TRUE;
			}
			nrm = crossproduct(bt_point[2] - bt_point[0], bt_point[1] - bt_point[0]);
			if (vlen(nrm) < 0.5)
			{
				brush_msg("Slice refused: points are collinear");
				return TRUE;
			}
			nrm = normalize(nrm);
			oldcount = selectedbrushcount;
			if (oldcount > slice_sel.length)
				oldcount = slice_sel.length;
			for (sb = 0; sb < oldcount; sb++)
				slice_sel[sb] = selectedbrushes[sb];
			sliced = 0;
			brush_history_begin();
			for (sb = 0; sb < oldcount; sb++)
			{
				model = slice_sel[sb].model;
				brush = slice_sel[sb].id;
				if (brush_facecount(model, brush) >= BRUSH_MAXFACES)
				{
					brush_msg(sprintf("Slice refused for one brush: %i+ faces (limit %i with the cut)",
						brush_facecount(model, brush), BRUSH_MAXFACES));
					continue;
				}
				tmp_numfaces = brush_get(model, brush, tmp_faces, tmp_faces.length - 1, &tmp_contents);
				if (!tmp_numfaces)
					continue;
				//plane must actually cut: points on both sides, not coplanar
				bbox0 = '0 0 0';	//reused as min/max dot holders via x/y
				bbox0_x = 999999;
				bbox0_y = -999999;
				for (i = 1; brush_getfacepoints(model, brush, i, facepoints, facepoints.length); i++)
				{
					pts = brush_getfacepoints(model, brush, i, facepoints, facepoints.length);
					for (pt = 0; pt < pts; pt++)
					{
						d = facepoints[pt] * nrm - bt_point[0] * nrm;
						if (d < bbox0_x)
							bbox0_x = d;
						if (d > bbox0_y)
							bbox0_y = d;
					}
				}
				if (bbox0_x > -EPSILON || bbox0_y < EPSILON)
				{
					brush_msg("Slice: plane does not cut a selected brush - skipped");
					continue;
				}
				tmp_faces[tmp_numfaces].planenormal = nrm;
				tmp_faces[tmp_numfaces].planedist = bt_point[0] * nrm;
				tmp_faces[tmp_numfaces].shadername = tmp_faces[0].shadername;
				reset_texturecoords(&tmp_faces[tmp_numfaces]);
				tmp_numfaces++;
				if (!brush_history_edit(model, brush, tmp_faces, tmp_numfaces, tmp_contents))
					continue;
				tmp_faces[tmp_numfaces - 1].planenormal *= -1;
				tmp_faces[tmp_numfaces - 1].planedist *= -1;
				brush_history_create(model, tmp_faces, tmp_numfaces, tmp_contents, TRUE);
				sliced++;
			}
			brush_history_end();
			if (sliced)
			{
				bt_points = 0;
				brush_msg(sprintf("Sliced %i brush(es) (session-only, undoable)", sliced));
			}
			return TRUE;
		}
		return FALSE;
	}
	return FALSE;
};
