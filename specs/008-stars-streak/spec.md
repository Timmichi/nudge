# 008 Stars and streak (F7): spec

Status: DRAFT (2026-12-14). Three questions for the founder (below). The tables and the API need his OK before building.
The behaviour comes from `nudge-rebuild-spec.md` F7 (section 8) and isn't repeated here; this file adds only what
building needs. It builds on F4's done, Undo and Kept your word, and on F5's rhythms and Next day (`specs/005-promises`,
`specs/006-nudges`).

## What you can do when F7 is done

1. **Stars with limits.** Every catch-up still earns its kind's stars, but only the biggest thing per friend per day counts, at
   most 800 a week (Monday 3 AM to Monday 3 AM, your time) and 30 a day from promises to yourself. The done pill says
   why when nothing was added ("Noah's stars already earned today", "Full week of stars"). Reaching 800 plays "Full week ★" once.
2. **A real streak.** The flame counts the days you showed up for someone. A day is cleared when everything on Today is
   answered and nothing broke. Never miss twice: one missed day leaves the streak as it is, and the day after shows
   the at-risk flame; a second miss in a row starts it over. A month with no miss gets the white-gold ring.
3. **The check-in.** When your day ends (3 AM), nothing is decided. Open things wait, and the next open starts with
   "Did these happen yesterday?" (or "Welcome back", a section per day, up to 7 days back). Each row has two answers,
   and Submit settles each day in order: pips, missed days and the streak, stars, rhythms. The "2 to settle · closes 8:40 PM"
   pill brings it back after Later.
4. **Pips that move.** Down one for a broken promise or a rhythm running out (then one more every rhythm length while overdue), up
   one for every three separate days you did something for that friend, at most one change per friend a day.
5. **Moments.** The flame swells when the streak goes up, the milestones (3, 7, 14, 30, 50, 100, 200, 365) are bigger,
   the streak-lost sheet shows once, and tapping the chips opens the streak and stars sheets.

Not in F7: the check-in's "Anything else happen? Tell Nudge…" understanding what you typed (F9: the line opens Tell Nudge
as it is today), the "closes in 1 hour" notification (F11), pausing (question B), stars buying anything (Q19, v1.1).

## Built already, and what's left

| Built (merged) | Still to build in F7 |
|---|---|
| Stars per kind, doubled (`rules/stars.ts`); the Kept your word bonus and its second beat; a promise to yourself pays 10, and the same words twice a day pay once (`rules/promises.ts`) | Once per friend a day (the biggest counts), 800 a week, 30 a day from promises to yourself; the done pill's "why no stars" line from the server |
| The done pills and Undo (F4); Today's "done of what's still for today" count | The star ledger (`star_events`) and a total computed from it |
| The living flame in five colours, the drawn rainbow star (#260, #285); the faded flame at 0 | A real streak number; the at-risk, on-hold and evening-pulse states; the month ring; the moments when it goes up and at milestones; haptics and the fire sound |
| `friends.pips` (a new friend starts at 3) and the `pip_changes` history (only `new_friend` so far); pips on the hold stage | Every other pip rule, written by the settling code only |
| Rhythm renewal and overdue (F5) | A rhythm running out costs a pip when its day settles |
| Next day and Start over (F5) | Next day moves the check-in's clocks too (below) |

## The tables (migration `0013_stars_streak`; for the founder's OK)

The main spec's section 6 already names `star_event`, `check_in_day` and `strike`. One change is proposed: `settled_days`
replaces `strike`. The streak sheet's month shows every settled day (flame, dot or missed), not only the missed ones,
so one row per settled day is simpler than computing cleared days back from the bubbles.

**`star_events`** (new): user, friend (empty for a promise to yourself), bubble (emptied if the bubble is ever wiped),
reason (`kind` or `kept_your_word`), amount (0 or more), kind (copied), source (`bubble`), day (the user's date it counts on),
created at. Unique per user, bubble, friend and reason. A ledger: the total, the week's total and a friend's day are
sums. On a second, bigger thing for the same friend on the same day, the new row pays only the difference (question A),
so the day's sum is always the biggest. Undo deletes its rows in the same transaction. Migration: one `kind` row per
existing `bubble_members.stars_earned`, plus `users.stars_from_wiped` kept as it is until a later contract migration
drops both (expand-only, as `0006` did).

**`check_in_days`** (new): user, day, first shown at, closes at (first shown + 12 h, never past 7 days after the day
ended), settled at, settled by (`submit`, `closed` or `unvisited`: nobody came back within 7 days). Unique per user and
day. "Settled by" is the product-market-fit report's "check-in answered or closed unanswered".

**`settled_days`** (new; replaces `strike`): user, day, result (`showed_up`, `quiet` or `missed`), left open (for a
missed day: the titles of what was left or broke, copied, as `strike` would have held them; for the streak sheet's
"Tue · missed · 'Bring Noah some soup' wasn't answered"), settled at. Unique per user and day. Append-only. The streak,
the best streak, days showed up, the at-risk flame and the month ring are all computed from it.

**`users`** gains `streak_seen` (the streak the app last showed: the number ticks up, or the lost sheet shows, when the
real streak differs) and `full_week_shown_on` (the Monday of the week "Full week ★" last played).

**`pip_changes`**: the reason CHECK gains `broken_promise`, `rhythm_ran_out`, `overdue`, `earned` and `made_up`, and a
`bubble` column (optional). `at` is the day things happened, not when the check-in was answered.

The product-market-fit report needs no other column: the done time and kind come from `bubble_changes` (kind `done`)
and `star_events`, the check-in from `check_in_days.settled_by`, and the pip changes with their dates from `pip_changes`.

## The rules (`src/rules/`, no database)

- **`stars.ts`**: one function, the facts in (what you did, the friend's stars today, the week so far, your own
  promises today, same words), the award out: amount, reason and why none (`friend_today`, `week_full`, `yourself_today`).
- **`streak.ts`**: a day's result from its rows; the streak from the settled days (never miss twice, quiet days skipped);
  best, days showed up, at risk, month ring, the next milestone and the flame's colour.
- **`pips.ts`**: a friend's change for a settled day: one at most, a loss beats a gain, a day with a loss doesn't count
  toward the next pip, never below 1 or above 5, "made up" cancels its own loss.
- **`checkin.ts`**: which days wait, each one's closing time, which answers each row offers, and what Submit settles.
- **Property tests (fast-check)**, as section 9 requires: a friend never earns more than their biggest thing in a day;
  a week never passes 800; any order of done and Undo ends with the same total as doing only what's left; the
  streak never drops after a single miss; two misses in a row always end it, and a quiet day between them doesn't count as one; every
  rule gives the same answer in UTC−10, UTC+14 and on both daylight-saving nights; nothing settles before 3 AM.

## Settling

An hourly job (the F5 job's queue) settles every check-in day past its closing time, and every day 7 days old that nobody
came back for, oldest first, in one transaction per user. Submit settles the same way at once. A day with something
still waiting puts the streak "on hold": no strike and no pip until it settles.

**Next day** counts as 24 hours passing: anything a check-in has already shown closes at the next Next day if it's still open, and
a day nobody came back to settles itself after 7 Next days. So a week with a miss, a win-back and a second miss takes a
minute to test.

## The API (for the founder's OK)

| Route | New or changed | Answer |
|---|---|---|
| `GET /today` (F3's) | adds `streak`, `stars`, `toSettle` | `streak: { days, state: going \| at_risk \| on_hold \| none, monthRing, wentUp: { from, to, milestone } \| null, lost: { from, best } \| null }`; `stars: { total, week }`; `toSettle: { count, closesAt } \| null` |
| `POST /bubbles/:id/done`, `/caught-up` (F4's) | the stars | `stars: { kind, keptYourWord, noneBecause }`, written to `star_events` |
| `GET /check-in` | new | the waiting days, oldest first, each `{ day, closesAt, rows: [{ bubbleId, friendId, title, kind, answers }] }`; the first read sets `first_shown_at` |
| `POST /check-in` | new | `{ actionId, answers: [{ bubbleId, friendId, answer }] }`; 400 until every row of a day has an answer; settles those days in order and returns, per day, the pip changes, the stars and the streak |
| `GET /stars` | new | this week against 800 and the values, for the stars sheet |
| `GET /streak?month=2026-12` | new | each day's result (with what was left, on a missed day), best, days showed up, next milestone |
| `POST /streak/seen` | new | `{ days }`: the app has shown this number (ends `wentUp` and `lost`) |

Every new route has the two-account test (B never sees or answers A's check-in).

## Screens (frames in `nudge-v1-final.pen`)

Drawn: `Sheet/check-in · open`, `· picking`, `· ready`, `· after a No`, `· welcome back, several days`, `Toast · to settle`,
`Notify/check-in-closing` (F11), `Sheet/streak`, `Sheet/streak · missed day`, `Streak/lost`, `Sheet/stars`,
`Celebrate/done · stars full`, `Celebrate/did-it · stars already earned`, `Header · streak at 0`, `Tell/welcome-back · what happened`.

Not drawn yet: the header chip at risk and on hold, the evening pulse, the month ring on the chip, the streak going up,
and a milestone. These are motion, so they're drawn in the motion prototype first, like Today was, unless the founder wants
them on a board (and question C decides whether a milestone takes the full screen).

## Questions for the founder

**A. Two things for the same friend on the same day.** Only the biggest earns. You text Sam (+10), then meet up with him
(worth 80). What does the second done pill say?
- a. "Met up with Sam ★ +70": the extra only, so the numbers add up to 80. (Recommended: what you see is what you got.)
- b. "Met up with Sam ★ +80", and the 10 from the text quietly comes off your total.
- c. "Met up with Sam ★ +80" with a second line, "Replaces the 10 from texting Sam".

**B. Pausing and grace (Q37).** What happens if you go on holiday?
- a. No pause in v1. Never miss twice is the grace, the check-in goes back 7 days, and Take a break covers a friend.
  We watch for "nagging" with the testers. (Recommended: build for now, and the testers will tell us.)
- b. An "Away" switch in Settings, up to 14 days: those days are quiet (no miss, no streak), rhythm clocks stop, promises stay.
- c. One free "freeze" a month that turns a missed day into a quiet one, like Duolingo's streak freeze.

**C. Milestones on the full screen?** The main spec leaves this to F7.
- a. On the flame only, bigger, with four wisps and a stronger haptic (as the spec says now).
- b. The big ones (30, 100, 365) take the full screen for a moment; the others stay on the flame. (Recommended: rare enough
  to feel special, and they never get in the way.)
- c. Every milestone takes the full screen.

## Acceptance criteria

- The rules above, each as a fast-check property or a test written from this spec, in time zones ahead of and behind UTC.
- Any order of done and Undo leaves `star_events` matching what's still done; the total never goes down when a row is wiped.
- A check-in Submit sent twice settles once; B can't read or answer A's check-in; nothing settles before 3 AM.
- On your iPhone, with Next day: a day with a miss and the at-risk flame, the next day cleared (the streak kept), two
  misses in a row (the lost sheet once), the check-in after three days away, a pip down for a broken promise and up after three days,
  "Noah's stars already earned today", the streak and stars sheets (screenshots).
