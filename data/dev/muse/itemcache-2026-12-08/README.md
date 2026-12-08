# Item / vendor cache — 2026-12-08

## What changed
Item files (`itm/<name>.txt`) and vendor stock files (`npc/<name>_i.txt`) used
to be opened and parsed on every use: every equip, every sell, and every
shop-price refresh (one item file per carried item, up to 32, plus every
vendor's stock file). The data is static while the server runs, so each file
is now parsed at most once per server run.

- New file `data/dev/src/server/sv_itemcache.qc` (full copy in this folder):
  lazy item cache (`ItemCache_Index`, `ItemCache_Price`) and vendor-stock
  cache (`VendorCache_Load`, `VendorCache_Price`, `VendorCache_Count`,
  `VendorCache_Item`, `VendorCache_ItemPrice`). Missing files are cached
  too, so a bad name doesn't re-open the file on every call.
  Limits: 64 items, 64 vendor stock lines, 16 vendor names (29 items and
  21 stock lines exist today — bump the `*_MAX` defines before getting
  near them).
- `data/dev/src/server/sv_inventory.qc`: `Shop_ItemFilePrice`,
  `Shop_LowestUnitBuyPrice`, and `Shop_SendPrices` now read the caches.
  After the first shop refresh, a buy/sell opens no item or stock files.
- `data/dev/src/server/sv_items.qc`: `Player_EquipItem` reads all 12
  equip slots' stats from the cache instead of re-parsing the item file.
  Same values, same defaults (attack speed 1, required level 1, rest 0).
- `data/dev/src/server/sv_npc.qc`: `npc_use` fills a vendor's stock from
  the cache instead of re-reading its stock file on every talk.
- `data/dev/src/sv_progs.src`: added `server/sv_itemcache.qc` before
  `sv_items.qc`. `sv_npc.qc` forward-declares the vendor cache functions
  it uses (it compiles before the cache file); the cache file
  forward-declares `Item_Key` / `Item_Value` from `sv_items.qc`.

## Files in this folder
- `sv_itemcache.qc` — full copy of the new cache file
- `itemcache.patch` — full diff of this change against commit `054eb91`
- `README.md` — this file

## To apply
Pull this commit on your PC (`git pull`), then recompile with fteqcc to
regenerate `data/qwprogs.dat` — the server runs the compiled file, not the
`.qc` source. The change was reviewed by hand (brace balance, full diff
read-through, all 29 item files simulated through the cache parser) but
not compiled on this machine: the repo's compiler is the Windows GUI
`fteqccgui64.exe`, so compile it on your PC and watch for errors before
running the server.

## Behaviour notes
- Item or stock files edited while the server is running only take effect
  after a restart.
- Prices, haggle, bundle counts, and sell caps are unchanged — the cache
  returns the same numbers the file parses did.
- Dialogue and quest files are untouched; they still load per NPC as before.
