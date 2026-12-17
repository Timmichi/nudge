# 008 Stars and streak (F7): spec

Status: DRAFT (2026-12-14). The founder OK'd the tables and the API and answered A, B and C (2026-12-14).
The behaviour comes from `nudge-rebuild-spec.md` F7 (section 8) and isn't repeated here; this file adds only what
building needs. It builds on F4's done, Undo and Kept your word, and on F5's rhythms and Next day (`specs/005-promises`,
`specs/006-nudges`).

## What you can do when F7 is done

1. **Stars with limits.** Only the biggest thing per friend per day counts, at most 800 a week (Monday 3 AM to Monday
   3 AM, your time) and 30 a day from promises to yourself. A friend's bubbles show what they'd still earn, live: text
   Sam and his meet-up drops from ★80 to ★70, and its pill says "Met up with Sam ★ +70". The weekly limit never changes
   a bubble: within 100 of it the stars chip shows "770 / 800" (the date beside it then reads "TUE 24"), the pill
   that reaches it says "★ +30", and a gold "Full week ★" pill slides in under it, once (Tim, 2026-12-15). The done pill still says why when nothing was added ("Already got stars for
   Noah today", "Full week of stars"). A bubble that would add nothing before the weekly limit shows no number, never
   ★ 0 (at the weekly limit it keeps its number), and the app never explains the math beyond that pill and the stars
   sheet's values (Tim, 2026-12-15).
2. **A real streak.** The flame counts the days you showed up for someone. A day is cleared when everything on Today is
   answered and nothing broke. Promises to yourself, and a nudge Nudge made, re-dated or reopened after the day had
   started (not one your own Undo brought back), never stop a day clearing or put the streak on hold (main spec F7). Never miss twice: one missed day leaves the streak as it is, and the day after shows
   the at-risk flame; a second miss in a row starts it over. A month with no miss gets the white-gold ring.
3. **The check-in.** When your day ends (3 AM), nothing is decided. Open things wait, and the next open starts with
   "Did these happen yesterday?" (or "Welcome back", a section per day, up to 7 days back). Each row has two answers,
   and Submit settles each day in order: pips, missed days and the streak, stars, rhythms. The "2 to settle · Monday counts as
   missed at 8:40 PM" pill ("Settle by 8:40 PM to keep your 12-day streak" when that day would end it; "closes at 8:40 PM" when only rows you can leave wait; "tomorrow at 3:05 AM" when it closes after today) brings it back after Later.
4. **Pips that move.** Down one for a broken promise or a rhythm running out (then one more every rhythm length while overdue), up
   one for every three separate days you did something for that friend, at most one change per friend a day.
5. **Moments.** Every day the streak goes up takes over the screen for a moment: the flame grows in the middle, the
   number ticks up, and a tap dismisses it. Milestones (3, 7, 14, 30, 50, 100, 200, 365) get a bigger version. The
   streak-lost sheet shows once, and tapping the chips opens the streak and stars sheets.

Not in F7: the check-in's "Anything else happen? Tell Nudge…" understanding what you typed (F9: the line opens Tell Nudge
as it is today), the "closes in 1 hour" notification (F11), pausing (none in v1: Q37, answered 2026-12-14), stars buying anything (Q19, v1.1).

## Built already, and what's left

| Built (merged) | Still to build in F7 |
|---|---|
| Stars per kind, doubled (`rules/stars.ts`); the Kept your word bonus and its second beat; a promise to yourself pays 10, and the same words twice a day pay once (`rules/promises.ts`) | Once per friend a day (the biggest counts), 800 a week, 30 a day from promises to yourself; the done pill's "why no stars" line from the server |
| The done pills and Undo (F4); Today's "done of what's still for today" count | The star ledger (`star_events`) and a total computed from it |
| The living flame in five colours, the drawn rainbow star (#260, #285); the faded flame at 0 | A real streak number; the at-risk, on-hold and evening-pulse states; the month ring; the full-screen moment each time it goes up, bigger at milestones; haptics and the fire sound |
| `friends.pips` (a new friend starts at 3) and the `pip_changes` history (only `new_friend` so far); pips on the hold stage | Every other pip rule, written by the settling code only |
| Rhythm renewal and overdue (F5) | A rhythm running out costs a pip when its day settles |
| Next day and Start over (F5) | Next day moves the check-in's clocks too (below) |

## The tables (migration `0013_stars_streak`; OK'd 2026-12-14)

The main spec's section 6 names `star_event`, `check_in_day` and `settled_day`. `settled_days` replaced `strike`
(OK'd 2026-12-14). The streak sheet's month shows every settled day (flame, dot or missed), not only the missed ones,
so one row per settled day is simpler than computing cleared days back from the bubbles.

**`star_events`** (new): user, friend (empty for a promise to yourself), bubble (emptied if the bubble is ever wiped),
reason (`kind` or `kept_your_word`), worth (what it was worth before any limit: the kind's stars or the bonus, so a
friend's day can be its biggest thing and an Undo can pass a same-words award on), amount (what it paid, 0 or
more), kind (copied), source (`bubble`, or `wiped` for stars kept from before the ledger), day (the user's date it
counts on; empty on a `wiped` row, so no week counts it), created at. Unique per user, bubble, friend and reason.

- **Sums.** The total and the week's total are sums of `amount`. A friend's day is the biggest worth of any one bubble
  done for them that day (its kind and Kept your word rows together), so a meet-up cut to 30 by the week's limit still
  counts as 80 for Sam, and a text with its bonus counts as 15 whether its rows were migrated or new. A second, bigger
  thing for the same friend that day pays only the difference.
- **Undo** removes its rows and works out again, from the rows left and in done order, that friend's day and every row
  earned after it this week, in the same transaction: undo the text and the meet-up's row goes back to 80; at 790 for
  the week, undo Sam's text and Priya's call that paid 0 pays its 10.
- **Wipes** keep the wiped bubble's rows (bubble emptied), so the ledger never loses stars.
- **Moving to the ledger, in two steps.** Task 1 (`0013`): one `kind` row per existing `bubble_members.stars_earned`
  (worth and amount both what it earned), one `wiped` row per user for `users.stars_from_wiped`, and done, caught-up and
  Undo writing `star_events` beside `stars_earned` from then on; the total, wipes and the counter work as today. The limits
  start when task 2 ships. Stars earned before then stay as earned, even where the new rules would have paid less (two
  things for Sam on one day keep 10 + 80): the rules are new, and nobody loses stars they were shown. Those rows count
  toward their week as they stand (a week already past 800 pays nothing more that week). Task 2 first reconciles the ledger with `stars_earned` for every row from
  before the switch (adds what's missing, fixes what changed, removes what was undone), so anything the previous release
  wrote or undid during the deploy is caught, checks that the totals match for every user, then switches the total to
  the ledger. Every wipe path (a bubble, "Delete now", a friend) keeps adding to the counter until the contract
  migration, so rolling back to task 1 never loses stars; the ledger total never reads the counter. A later contract
  migration drops `stars_earned` and `stars_from_wiped` (expand-only, as `0006` did).

**`check_in_days`** (new): user, day, first shown at, closes at (first shown + 12 h, never past 7 days after the day
ended), settled at, settled by (`submit`, `closed` or `unvisited`: nobody came back within 7 days). Unique per user and
day. "Settled by" is the product-market-fit report's "check-in answered or closed unanswered".

**`settled_days`** (new): user, day, result (`showed_up`, `quiet` or `missed`), left open (for a
missed day: the titles of what was left or broke, copied, as `strike` would have held them; for the streak sheet's
missed-day card, a line each: "Bring Noah some soup" / "You didn't answer it."), settled at. Unique per user and day. Append-only. The streak,
the best streak, days showed up, the at-risk flame and the month ring are all computed from it.

**`users`** gains `streak_seen` (the streak the app last showed, so the number ticks up on the next open),
`streak_lost` (set when settling ends a streak: the day it ended, the streak it ended and the best; `POST /streak/seen`
sends that day back and clears it only if it still matches, so the lost sheet shows once even if several days settle
at once and the streak climbs back, and a late acknowledgement never clears a newer loss) and `full_week_shown_on` (the Monday of the week "Full week ★" last played).

**`pip_changes`**: the reason CHECK gains `broken_promise`, `rhythm_ran_out`, `overdue`, `earned` and `made_up`, and a
`bubble` column (optional). `at` is the day things happened, not when the check-in was answered.

The product-market-fit report needs no other column: the done time and kind come from `bubble_changes` (kind `done`)
and `star_events`, the check-in from `check_in_days.settled_by`, and the pip changes with their dates from `pip_changes`.

## The rules (`src/rules/`, no database)

- **`stars.ts`**: one function, the facts in (what you did, the friend's stars today, the week so far, your own
  promises today, same words), the award out: amount, reason, why none (`friend_today`, `week_full`, `yourself_today`;
  the last also for the same words already paid that day) and whether it reached the week's 800. The same function gives each bubble its live number (what it would earn now,
  leaving the week out), so the bubble and the pill agree, except at the week's limit (a ★80 bubble can pay +30 there,
  and the pill says why). A bubble that would add nothing shows no number. Each friend on a bubble earns on their own
  row, as today; a bubble with several friends shows the most any one of them would still add, and the pill shows
  what was paid in all, also when only some of them were there.
- **`streak.ts`**: a day's result from its rows; the streak from the settled days (never miss twice, quiet days skipped);
  best, days showed up, at risk, month ring, the next milestone and the flame's colour.
- **`pips.ts`**: a friend's change for a settled day: one at most, a loss beats a gain, a day with a loss doesn't count
  toward the next pip, never below 1 or above 5, "made up" cancels its own loss.
- **`checkin.ts`**: which days wait, each one's closing time, which answers each row offers, and what Submit settles.
- **Property tests (fast-check)**, as section 9 requires: a friend never earns more than their biggest thing in a day;
  a week that started after task 2 shipped never passes 800; any order of done and Undo ends with the same total as doing only what's left; the
  streak never drops after a single miss; two misses in a row always end it, and a quiet day between them doesn't count as one; every
  rule gives the same answer in UTC−10, UTC+14 and on both daylight-saving nights; nothing settles before 3 AM.

## Settling

An hourly job (the F5 job's queue) settles, oldest first and in one transaction per user: every day that ended (3 AM)
with nothing waiting, at once, unless an earlier day is still waiting (days always settle in date order, so pips come
out the same whatever order things were answered in: a later finished day waits for the earlier check-in); every check-in day past its closing time; and every day 7 days old that nobody came back
for. Submit settles the same way at once. A day with something still waiting (promises to yourself and late nudges
aside, as in Submit) puts the streak "on hold": no strike and no pip until it settles.

**Before 3 AM**, today isn't settled, but the streak can already go up: when the last open thing on Today is answered on
a day you showed up for someone, the done answer carries `streak: { days, wentUp }`, counting today as cleared. It
stays provisional until the day settles, so an Undo that reopens something takes it back down.

**Next day** counts as 24 hours passing: anything a check-in has already shown closes at the next Next day if it's still open, and
a day nobody came back to settles itself after 7 Next days. So a week with a miss, a win-back and a second miss takes a
minute to test.

**Late answers** (each follows the 2026-12-07 rule, main spec F2 "We caught up": a day that has already settled keeps
its streak result; a late answer counts on the day it happened for stars, pip progress and rhythm):
- A late Yes on an optional row of a settled day: the stars, pip progress and rhythm count on that day; its result stays.
- Did it another day on a day that has already settled: that day's result stays; stars, pip progress and rhythm count on it.
- Making up (main spec F4 "Making it up"): only the new promise picked from the 7 tiles and kept, or Did it another day
  for a later day, gives the pip back; a day from Another date… beyond those 7 is a new promise with no pip back.

**Later** (fixed before production; CodeRabbit on the F7 stack, 2026-12-15):
- A Yes on a later day's rhythm nudge is skipped when an earlier promise's catch-up already closed it (#371).
- Submit doesn't store its `actionId`, so a retry after a new day can answer that day's nudge (#360).
- The 31-day cleanup of old waiting rows can close a later required day as quiet (#356).
- After more than 31 days away, one read settles only 31 days, so an older promise can wait past its closing time (#359).
- A birthday nudge turned off and on again can come back to a settled day and wait there (#359).
- Undo on a make-up after its day settled keeps the pip it gave back (#368).
- A friend added to an older promise after a day ended can make it cover that day's rhythm (#371).
- Only a friend's latest break is kept, so a second break un-hides a nudge the first one hid (#372; needs break history).
- A rhythm nudge left open through a break doesn't come back when the break ends (#366).
- The hourly job settles with the time zone it read when listing accounts, not the one at its turn (#366).
- Next day: a check-in read still running during Start over can mark the new days settled (#366).
- Next day: on a daylight-saving night, a make-up's day can be dated one day later than the one shown (#373).
- A rhythm loss reads the friend's rhythm as it is now, not as it was on the day settling (#357, #372).
- A birthday nudge re-dated by an edit still counts as seen before its new day, so it must be answered (#355).
- An older row shown again (a birthday turned back on) can keep a check-in open past its closing time (#359).
- A Submit's answer reports nothing for a day its own first settling pass settled (#360).
- A Yes that renews a rhythm can close your own edited nudge without asking "Still want to do this?" (#360).
- A make-up moved to a later day is judged by its new day, not the day it was picked (#373): check both that the day
  picked (first_day) is within 7 days and that it was kept within 7 days.
- A promise reopened by restoring a friend waits on a day already settled (#356): a Yes still marks it done and pays
  stars, but that day's settled result stays as it was.
- An answer's streak is read after it's saved, under the same per-person lock settling takes; if the hourly job holds
  it for long, the answer comes back later and less of Undo's window is left (CodeRabbit on #397).
- `POST /streak/seen` keeps whatever `days` the app sends; a value above the real streak would hide the went-up moment
  until the streak passes it (your own account only; Claude review of #396).
- A Submit whose answer is lost on the way back is retried as "no longer waiting", so a new day picked under a No is
  never asked for and nothing says so (#364; keep the pick until its own call goes through).
- "Full week ★" plays again after Undo and a second done reach 800 in the same week: the server keeps
  `full_week_shown_on` but no answer says it already played (#419).
- The streak sheet shows this month only, with no way back to earlier months (#423).
- Pips show on the friend page, the hold stage and the check-in's lines, not on Friends' rows (task 12).

## The API (OK'd 2026-12-14)

| Route | New or changed | Answer |
|---|---|---|
| `GET /today` (F3's) | adds `streak` (its `days` count today once it's cleared, provisional as in "Before 3 AM"), `stars`, `toSettle` (settling what's due first, never starting a check-in day's 12 hours: `closesAt` is null until the check-in has shown it); each bubble's `stars` is now its live value for its friend today (the week's limit left out) | `streak: { days, state: going \| at_risk \| on_hold \| none, monthRing, wentUp: { from, to, milestone } \| null, lost: { on, from, best } \| null }`; `stars: { total, week }` (the chip shows `week` / 800 from 700); `toSettle: { count, closesAt } \| null` |
| `POST /bubbles/:id/done`, `/caught-up` (F4's) | the stars, the streak | `stars: { kind, keptYourWord, noneBecause, weekFull }`: the amounts after both limits ("+30" when it reaches 800), `weekFull` true on the pill that reaches it; written to `star_events`. `streak: { days, wentUp } \| null`: the streak as it is after the answer, when today counts then (provisional, above), so also on a later answer that day (`wentUp` only until `POST /streak/seen`). It's read live, not kept with the answer: a resend gets it as it is by then. Null while an earlier day hasn't settled; `GET /today` then has it once that day can settle (a day still waiting in the check-in keeps the streak on hold). Skip, not today, promise and call off carry the same `streak`. Undo and "Sam cancelled" answer with the bare bubble for now (wrapping them changes their shape; Tim's call): after them the app reads `GET /today` |
| `GET /check-in` | new | the waiting days, oldest first, each `{ day, closesAt, rows: [{ bubbleId, friendId, shortName, contactId?, title, kind: promise \| rhythm \| just_in_time \| birthday, day, required, answers }] }`; `required` is false for what may be left blank (main spec F7: a promise to yourself, a nudge Nudge made after the day started); each day also has `streakAtRisk` (settling it as missed, after any earlier waiting days settle missed too, would end the streak) and `streak` (the streak's length now), for the pill's and the closing notification's words (Tim, 2026-12-15); the first read sets `first_shown_at` |
| `POST /check-in` | new | `{ actionId, answers: [{ bubbleId, friendId, answer: yes \| no \| move_to_today \| skip, after?, doneOn? }] }`; after a No on a promise with a friend, `after` is `another_day` (with `doneOn`, one of the last 7 days) or `friend_cancelled` (main spec F4's question under the row; Pick a new day and Remind me stay their own routes, after Submit); 400 until every row of a day has an answer, apart from promises to yourself and nudges Nudge made, re-dated or reopened after the day started (not one your own Undo brought back), which may be left blank and settle as they stand; settles those days in order and returns `{ days: [{ day, result, pips: [{ friendId, from, to, reason }], stars }], streak: { days, best, atRisk } }` (`result` null on a day that had already settled, whose result stands); 409 `not_waiting` when none of it waits any more (sent again, or its check-in closed by itself) |
| `POST /bubbles/:id/new-day` (F4's) | optional `friendIds` | makes up only those friends' parts; 400 `not_missed` when one isn't missed (or is made up already). Left out, every part as before. The check-in's Pick a new day sends, per promise, the friends who picked the same day: Priya on Monday and Noah on Tuesday make two promises, and Noah left on Skip makes none (OK'd 2026-12-16). |
| `GET /stars` | new | this week against 800 and the values, for the stars sheet: `{ total, week, weekLimit, values: { text, call, … }, yourself }` |
| `GET /streak?month=2026-12` | new | each day's result (with what was left, on a missed day), best, days showed up, next milestone: `{ days, best, daysShowedUp, nextMilestone, month: [{ day, result, leftOpen: [{ title, how: unanswered \| broken }] }] }`; a quiet day has its own row, and so has today once it counts (`showed_up`, provisional like `days`, so the flames match the numbers; Tim, 2026-12-16); a day with none isn't settled (today before it counts, one still waiting, or before you joined) |
| `POST /streak/seen` | new | `{ days, lostOn }`: the app has shown this number, and the lost sheet for the loss on `lostOn` if any (ends `wentUp`; clears `streak_lost` only when its day matches) |

Every new route has the two-account test (B never sees or answers A's check-in).

## Screens (frames in `nudge-v1-final.pen`)

Drawn: `Sheet/check-in · open`, `· picking`, `· ready`, `· after a No`, `· welcome back, several days`, `Toast · to settle`,
`Notify/check-in-closing` (F11), `Sheet/streak`, `Sheet/streak · missed day`, `Streak/lost`, `Sheet/stars`,
`Celebrate/done · stars full`, `Celebrate/did-it · stars already earned`, `Header · streak at 0`, `Tell/welcome-back · what happened`.

Not drawn yet: the full-screen moment when the streak goes up, its bigger milestone version (with the colour change at
day 7, 30, 100 and 365), the header chip at risk and on hold, the evening pulse, and the month ring on the chip. They're
motion, so they're tried in the motion prototype first, like Today was, then drawn on a board for the Components page.

## Questions for the founder

**Answered (2026-12-14):**
- **A. Two things for the same friend on the same day:** a, the extra only ("Met up with Sam ★ +70"), with that
  friend's other bubbles updating live so the pill matches the bubble. The weekly limit never rewrites bubbles (above).
- **B. Pausing and grace (Q37):** a, no pause in v1. Never miss twice is the grace; the testers show whether more is needed.
- **C. Streak moments:** every day the streak goes up takes over the screen for a moment (the flame grows, the number
  ticks up, a tap dismisses it), and milestones get a bigger version. Tried in the motion prototype first.

## Acceptance criteria

- The rules above, each as a fast-check property or a test written from this spec, in time zones ahead of and behind UTC.
- Any order of done and Undo leaves `star_events` matching what's still done; the total never goes down when a row is wiped.
- A check-in Submit sent twice settles once; B can't read or answer A's check-in; nothing settles before 3 AM.
- On your iPhone, with Next day: a day with a miss and the at-risk flame, the next day cleared (the streak kept), two
  misses in a row (the lost sheet once), the check-in after three days away, a pip down for a broken promise and up after three days,
  "Already got stars for Noah today", Sam's meet-up dropping to ★70 after a text, "770 / 800" and "Full week ★", the streak going up full screen, the streak and stars sheets (screenshots).
