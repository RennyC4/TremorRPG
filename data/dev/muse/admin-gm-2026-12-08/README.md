# Admins / GMs (2026-12-08)

Server operators designate admins, admins get a gold name tag and can kick / ban players.

## How the operator designates an admin

Edit `admins.txt` in the server's own directory, next to `chr/` — one character
name per line, `#` lines are comments. It is **not** in `data/`, so admin names never
enter the repo. There is no in-game promotion: only the server operator designates
admins, and there is no server-console command for it (the engine gives QC no
server-console hook — the file is the way in).

The server re-reads `admins.txt` every time it needs to know, so the operator's
edit takes effect without a restart:

- on the next login (the gold tag and the powers are set in `Social_PlayerLoaded`,
  which runs for password login, token login, map-transfer resume and new character);
- on the next `/kick` / `/ban` / `/unban` (the command re-reads the file to check
  the sender is still an admin).

A player made an admin while online gets the tag and the powers on their next
login; one who is removed keeps them until they log out (their next admin command
already fails). The flag is cleared in `Social_PlayerLeft` and
`Social_NewCharacter`, so it can't leak onto a reused client slot or a new
character with the same name (same class as audit batch 1 fix #6).

To make the first admin: put your character name in `admins.txt` (create the file
if it doesn't exist — a missing file just means nobody is an admin) and log in.

## Admin powers

Chat commands, from any channel, flood-protected, not muted (like `/played`):

- `/kick <name> [reason]` — drop the player from the game.
- `/ban <name> [reason]` — ban the character and kick them if they're online.
- `/unban <name>` — lift a ban.

The name is the first word after the command and the rest is the reason, the same
convention as `/w`: a character name with a space in it can't be targeted by these
commands, just as it can't be whispered to. Non-admins who try get "You are not
an admin." and the text never goes out as chat. The commands are listed in `/help`
as "(admins only)". Every kick / ban / unban is also printed to the server console
(`[Kicked]`, `[Banned]`, `[Unbanned]`).

## Gold name tags

An admin's name tag is drawn in gold (`1 0.84 0`), overriding the PvP blue/red.
The flag travels in `ESF_SOCIAL` as a third string (`"1"` / `""`), after the guild
and spouse names — the same pattern marriage used for the spouse. All 16 ESF bits
were already used, so there was no free bit for a separate flag. **Protocol
change**: the server writes three strings under `ESF_SOCIAL` and the client reads
three, so a mixed old/new client-server pair would misread the entity stream.
Rebuild both `qwprogs.dat` and `csprogs.dat` from the same commit.

## Bans

- By character name, not by IP: the game logs in by character.
- Stored in `banned.txt`, same directory as `admins.txt`, one name per line.
  `/ban` appends the canonical name (if not already listed); `/unban` rewrites the
  file without it (temp file + rename, so a crash can't truncate the live list).
  The operator can also edit `banned.txt` by hand.
- Enforced at login in `CSEv_ResumeCharacter_ss` (sv_saveload.qc), after the login
  throttle and before the character file is read — so it covers password and token
  login. A banned player is told "You are banned from this server".
- `/ban` validates the name with `Social_CanonicalName` (it must be a real
  character) and refuses if already banned. `/unban` refuses if the name isn't
  banned.

## Kick / ban across map nodes

The game is a cluster, so a kick is sent to the other nodes as a `tr_kick`
cluster event (`Admin_ClusterEvent`, hooked in `SV_ParseClusterEvent` next to
`Chat_ClusterEvent`) when the target isn't on this node. The event carries
`banned:target:reason`, so a reason with colons in it survives (target can't
contain `:` — `CharName_IsSafe` forbids it). The issuing node doesn't re-process
its own event (it finds the sender there and returns, the `tr_ping` pattern).
If the target is offline everywhere the event just finds nobody.

## Files

- `data/dev/src/server/sv_admin.qc` (new) — the whole system: list reads, ban/unban
  file writes, kick/ban/unban commands, cluster event.
- `data/dev/src/sv_progs.src` — `sv_admin.qc` between `sv_social.qc` and `sv_chat.qc`.
- `data/dev/src/server/sv_customdefs.qc` — `.float is_admin` / `.float last_admin`,
  forward declarations for `Admin_IsAdmin`, `Admin_IsBanned`, `Admin_ClusterEvent`
  (called from files compiled before `sv_admin.qc`) and `CheckChatFlood`
  (defined in `sv_chat.qc`, compiled after `sv_admin.qc`).
- `data/dev/src/server/sv_saveload.qc` — ban check in `CSEv_ResumeCharacter_ss`.
- `data/dev/src/server/sv_social.qc` — set the flag in `Social_PlayerLoaded`,
  clear it in `Social_PlayerLeft` / `Social_NewCharacter`, hook the cluster event.
- `data/dev/src/server/sv_player.qc` — `ESF_SOCIAL` set when the admin flag changes,
  snapshot it, write the third string in `Player_SendEntity`.
- `data/dev/src/server/sv_chat.qc` — admin command intercept in `CSEv_Chat_fs`.
- `data/dev/src/enums.qc` — `ESF_SOCIAL` comment.
- `data/dev/src/client/cl_customdefs.qc` — `.float is_admin`.
- `data/dev/src/client/cl_main.qc` — read the third string under `ESF_SOCIAL`.
- `data/dev/src/client/cl_hud.qc` — gold name tag.
- `data/dev/src/client/cl_chat.qc` — `/help` line.
- Backup copies + `admin-gm.patch` in this folder.

## Verification (2026-12-08)

- Full diff reviewed. Every changed file balanced; the two known pre-existing
  imbalances are preserved exactly (`sv_player.qc` parens −1, `sv_saveload.qc`
  brackets +3).
- Compiled with the Linux fteqcc build against a pristine-`a15edea9` baseline,
  scratch copies: server exit 0, menu exit 0, client exit 1 with the same 2
  pre-existing errors in both. The server log differs only in the pre-existing
  `tick_heal` warning's line numbers (shifted by the 4 added lines in
  `sv_player.qc`) and the `compiling server/sv_admin.qc` line. Client and menu
  logs byte-identical.
- One real bug caught by that compile: `strcat` takes at most 8 arguments and
  the server-console log line in `Admin_DropPlayer` passed 9, so the trailing
  `"\n"` would have been dropped. Fixed with `sprintf` and re-verified (the
  second compile is the clean one above).
- The command parsing and the cluster-event packing were simulated in Python:
  `/kick Bob griefing the town` → name `Bob`, reason `griefing the town`;
  `1:Alice:griefing: twice` → banned 1, target `Alice`, reason `griefing: twice`
  (colons preserved); `/kickfoo`, `/banned`, `/unbanfoo` do not match any command.
- QuakeC gotcha caught in review: `Admin_SplitTarget` first took the name and
  reason as parameters and assigned to them — QuakeC passes strings by value, so
  the caller would have kept empty strings. The results now come back in globals
  (`admin_split_name` / `admin_split_reason`).
- Not run in-game.

## Push

Protocol change (ESF_SOCIAL payload): pull, rebuild **both** `qwprogs.dat` and
`csprogs.dat` from the same commit. Also create `admins.txt` next to `chr/` on
the server with the first admin's character name (one per line), or nobody is
an admin.

## Test (in game)

1. Put a character name in `admins.txt`, log that character in: their name tag
   (seen from another player) should be gold. Remove the name, log out and back
   in: the tag should be blue/red again.
2. As a non-admin, type `/kick Someone`: you should get "You are not an admin."
   and nothing should be said in chat.
3. As an admin, `/kick <online player> testing`: the target should be dropped
   with "You have been kicked by <you>. Reason: testing", and you should get
   "Kicked <name>. Reason: testing".
4. As an admin, `/ban <player>`: they should be dropped, told they're banned,
   and unable to log back in ("You are banned from this server"). `/unban
   <player>`: they can log in again.
5. Kick a player who is on a different map than you: they should still be dropped.
