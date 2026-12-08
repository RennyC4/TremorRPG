# Networking optimizations — 2026-12-08

All 6 optimizations from the networking audit (`~/workspace/tremor-rpg-networking-audit.md`).
`netopt.patch` is the full diff against GitHub `main` at `6a3249b`.

## What changed

1. **Lightning range limit** — `sv_weather.qc`: `Lightning_Strike` no longer broadcasts
   every strike to every player (`MULTICAST_ALL`). It unicasts (`MULTICAST_ONE`) only
   to logged-in players within `LIGHTNING_SEND_DIST` (14000 — the client's
   `BOLT_MAX_DIST`, so nothing visible changes), and the bolt-shape seed is computed
   once so players standing together still see the same bolt. The near-player timer
   sharing (`LIGHTNING_SHARE_DIST`) is unchanged.
2. **Equipment per-slot mask** — `sv_player.qc` + `cl_main.qc`: equipping one item used
   to resend all 9 equipment names. `Player_SendFlags` now builds a slot mask
   (`EQUIP_SEND_*`, `sv_defs.qc`), `Player_SendEntity` writes the mask + only the
   changed names, and the client reader reads the mask + only those names. Mask 0
   means a full send (new client, reconnect, re-send after loss).
3. **Monster origin epsilon** — `sv_enemy.qc`: same 1/8-unit dead zone as players
   (`PLAYER_ORG_SEND_EPSILON_SQ`, moved to `sv_defs.qc`), with the exact origin still
   going with a velocity/flags change. `last_origin` is now snapshotted in
   `Monster_SendFlags` only when actually sent (it is also the AI stuck-detection
   baseline — it still updates every think while the monster moves, and freezes while
   stuck, as before).
4. **Monster velocity quantization** — `sv_enemy.qc`: velocity is compared in whole
   units (was exact floats, resent on every knockback-decay tick). `last_velocity`
   stores the quantized value.
5. **Ally origin epsilon** — `sv_ally.qc`: same 1/8-unit dead zone, XY/Z kept separate.
6. **Inventory delta sends** — `sv_inventory.qc` + `cl_main.qc`: `SendPlayerInventory`
   sends the full list only when a menu opens or the count changed / >12 slots
   changed; otherwise only changed slots (mode byte + slot indexes). The client
   reader handles both modes. Reliable channel, in order, so the lists stay in sync.
7. **Potion ticks** — `sv_player.qc`: health/mana potion ticks every 0.25 s instead
   of 0.1 s, healing 2.5x per tick — same total healing over the same time, health/
   mana stats sent 4x/s instead of 10x while a potion is active.
8. **`NPC_CommitState`** — `sv_npc.qc`: no longer snapshots `last_origin` /
   `last_velocity` (they have dead zones now; see 3/4).

## Notes

- Protocol changes (2, 6) need server AND client rebuilt together: `qwprogs.dat`
  and `csprogs.dat` from the same commit. Items 1, 3, 4, 5(server-side), 7 are
  server-only in effect but ship in the same batch.
- Not pushed to GitHub yet.
