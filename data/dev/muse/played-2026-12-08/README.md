# `/played` — total and session play time (2026-12-08)

Jeremy: record each player's overall play time and show it by typing
`/played` in chat. Two private lines, e.g.:

```
Total time played: 2 days, 3 hours, 14 minutes
This session: 3 hours, 14 minutes
```

Base: GitHub main `3188e008` (hotbar-drag push). 5 files, +144/−0.
Both `qwprogs.dat` and `csprogs.dat` need rebuilding from the same commit
after pulling (server + client both changed; no protocol change).

## Design: why it costs no network traffic

- The server is authoritative; the client never computes or stores play time.
- No new CSQC event, no new networked field, no new stat, no periodic save,
  no periodic network update. The only traffic is on demand, reusing two
  existing packets: the `Chat` event up and the private-notify (`CSQC_SAY`)
  packet down.
- State is two entity fields (`sv_customdefs.qc`, next to the marriage fields):
  `playtime_total` (stored seconds) and `playtime_session_start` (server
  `time` the current session started counting, 0 = not counting). The total
  is persisted as one new key, `PLAYTIME=`, in the `[CHARACTER]` section of
  `chr/<name>.chr` — the only save-format change.

## How it works

### Session clock

- `Social_PlayerLoaded` (`sv_social.qc`) sets `playtime_session_start = time`.
  Login, token login, map-transfer resume and new character all come through
  here, exactly once per session (the resume refuses a second load once the
  entity is a `player`), so the clock starts exactly once per session.
- `Social_PlayerLeft` (`sv_social.qc`) clears it to 0. Safe on both paths out:
  logout saves (and folds) in `ClientDisconnect` before calling here, and a
  map transfer saves (and folds) in `SetChangeParms` before the client leaves
  the node — the disconnect save folds the seconds since then. The new node
  restarts the clock in `Social_PlayerLoaded`. (Verified: `Social_PlayerLeft`
  is only called from `ClientDisconnect`, and transfer is a same-cluster
  `clustertransfer` out of the old node, whose `ClientDisconnect` runs after
  the `SetChangeParms` save.)
- `Social_NewCharacter` clears `playtime_total = 0` (and the session start)
  so a fresh character on a reused client slot never inherits a deleted
  character's time.

### Folding on save

- `Played_Fold` (`sv_saveload.qc`): if the session clock is running, adds
  `max(0, time - session_start)` to `playtime_total` and restarts the clock
  at `time`. Called at the top of `CSEv_Player_SaveChar` (after the
  `!loggedin` return), so EVERY full save — logout, transfer, respawn,
  creation, marriage, login-token — persists a current total and the session
  keeps accumulating from the save point with no double count. It touches
  entity fields only; the type-1 save still reads the old position from the
  live file through the parser globals, untouched.
- Save: `SaveFloat(f, "PLAYTIME", targ.playtime_total)` right after
  `LASTLOGIN_DAYS`. Load: `ReadSaveFloat("PLAYTIME", 0)` right after it —
  0 on old saves. Partial saves (`SaveInventory`/`SaveHotbar`/`Quest_SavePlayer`)
  copy file lines verbatim, so they preserve the last folded `PLAYTIME`.
- `Save_ValidatePlayer` clamps it like the other loaded stats: negative → 0,
  above `SAVE_MAX_PLAYTIME` (10 years in seconds) → capped. A tampered value
  can neither break the login nor inflate the report past the cap.

### The command

- Client (`cl_chat.qc`, `ChatInput_Submit`): a `/played` branch before the
  unknown-command fallthrough sends the existing `Chat` event directly —
  `sendevent("Chat", "fs", CHATTYPE_SAY, "/played")` — WITHOUT going through
  `ChatInput_SendTo`, so it never changes the sticky channel. `lcmd` is
  already lowercased, so it is case-insensitive; arguments are ignored.
  `/played` is also listed in `ChatInput_Help`. Verified
  `ChatInput_CheckSwitch` cannot treat it as a channel switch (it only
  switches on channel / whisper / reply commands), and no emote is named
  "played", so the branch is reached. Without this branch the client would
  print "Unknown command" locally and the text would never reach the server.
- Server (`sv_chat.qc`, `CSEv_Chat_fs`): right after `Chat_Clean` and the
  empty-text return, before the channel validation — so it works from any
  channel. Matches `strtolower(text) == "/played"` or a `"/played "` prefix
  (arguments ignored). Flood-protected with `CheckChatFlood` (silent return
  if tripped); the mute check is deliberately NOT applied — the mute penalty
  is for talking, and `/played` is not talking. Then `Played_Report` answers
  and returns before any chat dispatch.
- Answer (`Played_Report`, `sv_saveload.qc`): total =
  `playtime_total + max(0, time - session_start)`, session =
  `max(0, time - session_start)`. Two `Social_Notify` lines — private to the
  asker, never broadcast. `Played_FormatDuration` renders "2 days, 3 hours,
  14 minutes" (days only when >= 1 day, zero parts skipped, singular/plural
  handled) and "less than a minute" under 60 seconds. Raw seconds are never
  shown. `Social_Notify` is forward-declared in `sv_customdefs.qc`
  (`sv_saveload.qc` compiles before `sv_social.qc`); `Played_Report` needs no
  forward declaration for `sv_chat.qc` (`sv_saveload.qc` compiles first).

## Edge cases (verified by code review)

- Brand-new character: no `PLAYTIME` key, starts at 0 (cleared in
  `Social_NewCharacter` before the creation save).
- Old save without the key: loads as 0.
- Map transfer mid-session: no loss, no double count — the pre-transfer save
  folds, the resume loads the folded total, the new node restarts the clock
  (server `time` restarts on the new map; a stale start would clamp to 0
  anyway via `max(0, ...)`).
- Logout then login: time resumes from the stored total.
- `/played` while dead: answers — `Social_CanAct` requires logged-in player,
  not alive.
- `/played` at the login screen / not logged in: no answer, no crash —
  `Social_CanAct` returns FALSE and `CSEv_Chat_fs` returns.
- Two characters / same player relogging quickly: the clock is reset in
  `Social_PlayerLoaded` on every login and each character's total comes from
  its own file.
- Tampered `PLAYTIME`: clamped in `Save_ValidatePlayer`, login not broken.
- `/played` with trailing spaces / different case / extra words: answers
  (trimmed by `Chat_Clean`, lowercased, `"/played "` prefix).
- `/playedfoo` and `I played yesterday`: do NOT answer (no space after
  `/played`; no leading slash).

## Crash window

Session time since the last full save is lost if the server crashes — there
is no periodic full save, only deferred partial saves flushed by
`Player_FlushPendingSaves`. Same class of limitation as the quest turn-in
crash window. A crash loses at most the current session's unfolded time; the
stored total (folded at the last full save) survives in the `.chr` / `.bak`.

## Verification

- Full diff reviewed: 5 files, +144/−0, only the feature. No unrelated code
  changed.
- Brace/paren/bracket balance matches HEAD on all 5 files (counts differ
  only by the added balanced constructs).
- Compiled with the Linux fteqcc build (`~/workspace/tools/fteqcc.bin`,
  git-30-f09ac7c) against a pristine-HEAD baseline and the merged tree, in
  scratch copies so the repo's `.dat` files were untouched: server exit 0
  (only the pre-existing `tick_heal` Q207 warning), menu exit 0 (0 warnings),
  client exit 1 with the same 2 pre-existing errors in both (`DrawFloatingText`
  and `renderscene_helper` have no body). All three compile logs are
  byte-identical between baseline and merged: no new errors or warnings.
- Not run in-game — Jeremy needs to test as usual.

## Testing

1. Log in, play a few minutes, type `/played` — total and session should
   both show the minutes played.
2. Log out, log back in, `/played` again — the total should include the
   earlier session, and "This session" should start near zero.
3. Walk through a map-transfer trigger, `/played` — the total must not drop
   and must not jump (no loss, no double count).
4. `/played` while dead — should still answer.
5. `/played PLEASE`, `/PLAYED`, `/played  ` — should all answer; `/playedfoo`
   and typing `I played yesterday` in say — should not.
6. Rebuild note: both `qwprogs.dat` AND `csprogs.dat` from the same commit
   after pulling (server + client changed, no protocol change).
