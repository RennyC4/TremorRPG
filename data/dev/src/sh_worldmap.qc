// The world map (2026-12-29): click the compass or press N. The land starts blank and fills in where you have been. Shared by SSQC and CSQC.
// Server: server/sv_worldmap.qc (finding land, chr/<name>.map). Window: client/cl_worldmap.qc. The picture: dev/tools/terrain/worldmap.py.

const float MENU_WORLDMAP = 25;
#define CSQC_WORLDMAP 77 // byte: 1 = forget what you have first; byte rows; for each: byte row, 12 bytes (a bit per cell, west first)

#define WM_CELL 1024     // units
#define WM_W 96          // cells, west to east from WM_X
#define WM_H 64          // south to north from WM_Y
#define WM_X -32768
#define WM_Y -32768
#define WM_SIGHT 1.9     // cells you see around you ...
#define WM_SIGHT_UP 1400 // ... and one more for every so many units you stand up high
#define WM_SIGHT_MAX 3   // ... at most
