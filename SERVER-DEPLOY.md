# Tremor RPG — Linux server deploy notes

Captured 2026-12-17 after the node-3 bug was fixed on the live server.
The fix lives in the server's systemd unit, which is **not** in this repo —
only `server_start.bat` (Windows) is. If the box is ever rebuilt from the
repo alone, the bug comes back. This file + `tremor.service` close that gap.

## The one rule that matters

Start the cluster with **`+mapcluster world.hmp`**, never `+map world`.

- With `+mapcluster`, the root process is gateway-only and the overworld
  runs as leaf node **1**, announced as `world.hmp`. The mines are node
  **2** (`mines`), and the mines exit asks for `:world.hmp`, finds node 1,
  and returns there.
- With plain `+map`, the root process runs the overworld itself. On the
  first transfer to the mines, the engine registers the root as loopback
  node 1 but names it from the worldspawn `message` field (`main world`
  in `world.hmp`), not the filename. The exit's `:world.hmp` lookup
  misses, so the engine forks a **second overworld** as node 3 — new
  logins land on the root, mines exits land on node 3. Two overworlds,
  split player state.

Canonical cluster names: `world.hmp` (overworld, keep the `.hmp`) and
`mines` (bare `.bsp` name). Do not strip `.hmp`.

## Install

```bash
sudo cp tremor.service /etc/systemd/system/tremor.service
# edit <SERVER_IP> in ExecStart to the box's public IP first
sudo systemctl daemon-reload
sudo systemctl enable --now tremor
sudo journalctl -u tremor -f -o cat
```

Paths in the unit assume the server lives at `/opt/tremor/server` and runs
as user/group `tremor`, matching the live Oracle box as of 2026-12-17.

## Verify after any restart / rebuild

Fresh whole-cluster restart, then in the server console:

1. At login, log lines are prefixed `1(world.hmp):` — if the initial
   world lines are **unprefixed**, the root is running the map directly
   and you are back in `+map` mode.
2. Enter the mines: `2(mines):` appears.
3. Exit the mines: back on node 1, no `3(world.hmp):`, no
   `new node initialised` line.
4. `ssv` shows exactly two nodes: `1: world.hmp`, `2: mines`.

A node-only restart does not clear a forked node 3 — restart the whole
service.

## Other notes from the 2026-12-17 log

- Early runs in that log printed `couldn't exec ftesrv.cfg`; the later
  run exec'd it on a Dec 14 2026 FTE build. If behaviour differs between
  restarts, confirm which binary/config pair is actually live.
- Spin-down reporting in the log put the awake ticrate at ~10 Hz, below
  the 20 Hz the game is tuned around (see `data/default.cfg`). Worth
  pinning deliberately rather than inheriting whatever the box does.
- `sv_autooffload 1` in `data/default.cfg` enables the mapcluster
  offload — do not disable it.
