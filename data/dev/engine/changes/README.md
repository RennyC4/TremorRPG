# Engine changes (network), 2027-01-02

`apply.py <engine folder>` puts them into `source4-4` (Windows client) and into `FTE118-Handoff-v2` (Linux server). It stops when a
place isn't exactly as expected, so it can't half apply. New versions of the archives should get the changes built in.

Build: GitHub, Actions, **Engine**, Run workflow. It makes no release and touches nothing live. It also rebuilds the untouched source and
compares that with the live files (`compare.py`): only the build dates and two unused numbers in a list differ for the client.

What they do
- **Fast events** (`PEXT2_FASTEVENTS`, `pext_fastevents 1`): attacks, spells and other csqc events are numbered and repeated in the next
  packets until the server confirms them, instead of waiting a round trip behind one lost packet. Each number runs once, in order. While
  anything reliable waits they go the old way, ahead of it. 3 to 5 copies of some 20 bytes per event, 3 bytes back, nothing when idle.
- **Map changes**: ask again after 1 second instead of 5, ignore the old map's goodbye while the new one hasn't answered (5 s at most), and
  the new map answers a second time.
- **Reconnect** after a lost connection goes to the address the player connected to, not to the port of the map he was on.
- **Names**: a name that the server turns into the one it already has isn't sent to everybody again.

Old client with new server and new client with old server work as before (all four pairs tested).
