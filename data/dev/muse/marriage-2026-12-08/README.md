# Marriage — 2026-12-08

Players can marry each other. One spouse only, male + female only.

## How it works in game

- **Propose:** in cursor mode, right-click another player. The player menu gains a
  "Propose Marriage" row (only shown while you are unmarried). The other player
  gets a dialog with Accept / Decline, plus a chat line and a sound. Proposals
  expire after 60 seconds.
- **Name tag:** a married player's name tag shows `Married to <name>` under
  their name (below the `<Guild>` line when they are in a guild), in pink.
  The spouse name is networked with the player entity (ESF_SOCIAL).
- **Character screens:** your own Character, Magic and Inventory screens
  show `Married to <name>` in the header, on the same line as the guild
  tag — `<Guild> Married to <name>`, green then pink — or on its own line
  under your name when not in a guild. The Experience line and the model
  box shift down by that one line to make room, so nothing below moves.
  (The spouse had its own line until 2026-12-08, which pushed the model
  box down twice and cramped the paper doll.)
- **Bonus display (buff icons, WoW-style):** active effects show as small
  icons stacked down the very left edge of the screen, centred vertically
  — the Spouse Bond icon (`progs/spouse.png`) while your spouse is close
  enough for the bonuses, and the Levitate icon (the spell's picture)
  while levitating, with the seconds remaining under it. Hover an icon
  with the mouse cursor (toggle_cursor, or while a menu is open) for a
  tooltip: the Spouse Bond tooltip lists the four bonuses. The Social
  screen (Friends tab) lists the same bonuses under `Married to <name>` so
  you can read them any time. The icons are client-side (the spouse icon
  finds your spouse's networked position); the server is authoritative for
  the bonuses themselves, so an icon can lag if your spouse's entity is
  not networked to you, but the bonuses still apply. To add another buff,
  count it in `Social_DrawBuffs` and draw it with `Social_DrawBuffIcon`
  (cl_social.qc). No debuffs exist in the game yet; the column is built
  for buffs, and a debuff would need its own column when one is added.
- **Divorce:** the Social screen (Friends tab) shows "Married to <name>" and a
  "Request Divorce" button. The spouse gets a dialog with Accept / Decline.
  Both players must agree: declining keeps the marriage.
- **Divorce alone after 7 days:** if your spouse has not logged in for 7 days
  (or their character is gone), Request Divorce ends the marriage at once,
  with no need for them to agree. The other side is fixed when they next log
  in (see "Auto-void" below), so they are never left married to you.
- **Auto-void on deletion:** if a spouse's character is deleted, the marriage
  ends automatically. The surviving spouse is cleared and told "Your marriage
  to <name> has ended." — on their next login, on a map transfer, and also
  mid-session (the server re-checks once a minute while they are married).
  No action is needed from the surviving spouse, and they can remarry.
- **Bonuses (spouse within 2000 units):**
  - Shared Experience: +5% EXP
  - Shared Fortune: +3% monster gold drops
  - Combat Bond: 2% less damage taken
  - Companion's Blessing: +5% mana regeneration (ticks come 5% faster)
  - Gathering Bond was left out on purpose: there is no gathering system yet.

## Design decisions

- Marriage state lives in each character's `.chr` file (`SPOUSE=<loginname>`),
  set on marriage/divorce with an immediate full save of both characters
  (`CSEv_Player_SaveChar(..., 1)`, keeps the saved position like a map
  transfer save). Old saves without a SPOUSE line load as unmarried.
- Proposals and divorces are **same-node only**: you right-click the player
  to propose, and both spouses must be on the same map to finalize a divorce.
  This keeps the two `.chr` files from ever disagreeing. There are no cluster
  events for marriage (unlike guild invites). The player is told plainly when
  the spouse "is not on this map right now".
- The server is authoritative: the client only hides the Propose row while
  married. Same-gender, already-married, missing-gender and offline targets
  are all rejected server-side with a message.
- New server<->client events use IDs 42/43/44 (CSQC_SOCIAL_MARRIAGE /
  CSQC_SOCIAL_PROPOSE / CSQC_SOCIAL_DIVORCE). IDs 37/38/39 were already taken
  by the guild bank events — do not reuse them.
- The client dispatcher (cl_main.qc) routes events to Social_Parse by RANGE,
  not by individual id. The social range ends at CSQC_SOCIAL_INSPECT (36),
  so the marriage ids (42-44) need their own range block, added in cl_main.qc.
  An event id that is merely unused is NOT enough: an unrouted event leaves
  its payload in the stream and desyncs the client. This was the login crash
  on 2026-12-08 — the server sent CSQC_SOCIAL_MARRIAGE during login, the
  client had no route for it, and the unread string desynced everything
  after it. Any future event id must be added to a dispatch range, not just
  defined in enums.qc.
- The guild send flag was renamed ESF_GUILD -> ESF_SOCIAL (same bit, 16384):
  it now carries the guild name AND the spouse name, in that order. The flag
  fires when either changes. All 16 bits of the flags short were already used,
  so there was no free bit for a separate spouse flag.
- Last login is stored as `LASTLOGIN_DAYS` (days since 1970-01-01) in the
  `.chr`, set on login and saved right away when the day changed. The day
  number uses Howard Hinnant's days_from_civil (exact for leap years and
  century rules) on the server's local date via strftime — the same builtin
  the guild bank's "today" uses. A character whose last login was never
  recorded counts from 2026-12-08 (MARRIAGE_TRACKING_START, day 20795), so
  nobody is divorced on the first day after the update for a login that
  happened just before it.
- The `||` in the proposal/answer handlers has side-effect-free operands
  only (same as the existing guild-invite handler). Do not add side effects
  to either side: `&&` / `||` do not short-circuit in this codebase.
- Auto-void safety: the one-sided-marriage repair only clears when the
  spouse's file is gone or says they are married to someone else. Marriage
  and divorce save both `.chr` files synchronously in the same frame, so a
  periodic re-check can never run between the two saves and falsely void a
  fresh marriage. `.chr` writes are atomic (temp + rename), so a concurrent
  read always sees a complete file.

## Files changed

- `data/dev/src/enums.qc` — event IDs 42/43/44, MARRIAGE_* constants,
  ESF_GUILD renamed to ESF_SOCIAL
- `data/dev/src/server/sv_customdefs.qc` — `.spouse`, `.lastlogin_days`,
  proposal/divorce fields, `marriage_check_time`, `Marriage_SpouseNear` /
  `Marriage_TodayDays` forward declarations
- `data/dev/src/server/sv_saveload.qc` — SPOUSE + LASTLOGIN_DAYS save/load,
  login day recorded at login
- `data/dev/src/server/sv_social.qc` — proposal/divorce flow, `Marriage_*`
  helpers, Think expiry + periodic mutual-marriage re-check, PlayerLoaded
  repair, SendAll state
- `data/dev/src/server/sv_expsys.qc` — +5% EXP, +3% gold hooks
- `data/dev/src/server/sv_combat.qc` — 2% damage reduction in DoDamage
- `data/dev/src/server/sv_player.qc` — +5% mana regen hook, ESF_SOCIAL
  send (guild + spouse names)
- `data/dev/src/client/cl_social.qc` — Propose row, proposal/divorce dialogs,
  Friends tab "Married to" line + Request Divorce button
- `data/dev/src/client/cl_main.qc` — ESF_SOCIAL read (guild + spouse names)
- `data/dev/src/client/cl_customdefs.qc` — `.spouse` entity field
- `data/dev/src/client/cl_hud.qc` — "Married to <name>" name-tag line

## Rebuild

Server AND client changed, and the protocol changed (new CSQC events and the
ESF_SOCIAL payload now carries a second string), so rebuild **both**
`qwprogs.dat` and `csprogs.dat` from the same commit. A mixed old/new
client-server pair will misread the social-tags payload and the new events.

The 2026-12-08 crash fix (dispatch range in cl_main.qc) is client-only:
rebuilding `csprogs.dat` is the one that matters for it. Rebuilding both
from the same commit is fine too.

## Known edge cases (not yet handled)

- Characters with no gender stored (very old saves) cannot marry; the message
  says marriage needs both players to have a gender set.
- Divorce by agreement requires both spouses on the same map. If cross-map
  divorce is wanted later, it needs either a shared marriage file (like
  guilds.gld) or a two-phase cluster handshake — not a one-line change.
- The 7-day clock uses the server's local date. If the server clock is wrong,
  both the recording and the check use the same clock, so the comparison stays
  self-consistent, but the absolute 7 days follow the server's date.

## Verification done (no compiler on this machine)

- Brace/paren balance matches HEAD on all 11 files (sv_player.qc parens -1
  and sv_saveload.qc brackets +3 are pre-existing at HEAD).
- Full diff reviewed; event IDs checked unique across the whole source;
  ESF_GUILD fully renamed (no stale references); server writes guildname
  then spouse and the client reads them in the same order; sendevent names
  match the CSEv_ handler names; server sends exactly one string per new
  event and the client reads exactly one string.
- Bonus math simulated: XP 100 -> 105, gold 50 -> 52, damage 100 -> 98,
  mana tick 60s -> 57.14s (exactly 5% faster).
- Day-number math verified against Python's datetime for 12 dates including
  leap days (2000-02-29, 2024-02-29), year boundaries and the 2100
  non-leap century year; 2026-12-08 = day 20795, 7-day and 1-day differences
  exact.
