# 006 Nudges from Nudge (F5, F5b): spec

Status: DRAFT; the founder answered every question, A to I and sections 1 to 8, on 2026-12-09 to 11. The behaviour comes from
`nudge-rebuild-spec.md` F5 and F5b (and F2, F4, F7 where they touch rhythm); this file only adds what building
needs. It builds on F3's and F4's tables (`specs/004-today`, `specs/005-promises`). Decisions: "Decided" near the end.

**Changed 2026-12-26** (`specs/008-stars-streak/spec.md` wins where this file differs): a rhythm nudge shows only on the due day, and
only when that friend has no other bubble; it has no Not today; "Covering" is gone, because a promise never moves a due
day (one dated from today to the due day stands in for the bubble until its day), and so is the move-past-due-day
warning below; overdue is now "late", with no pips; an idea for a friend who is due is a suggestion on the
rhythm nudge; and a just-in-time nudge expires at the end of its day with nothing to answer.

## What you can do when F5 is done

1. **Wake up to Nudge's nudges.** Overnight, before your day starts, Nudge adds:
   - a **rhythm nudge** for each friend whose rhythm is about to run out, a quarter of the rhythm early (at least 1
     day, at most 7): "RHYTHM · DUE FRI", with Nudge's idea ("Send that playlist") and "This, or any catch-up by Fri";
   - two **birthday nudges** per friend with a birthday: 7 days before ("Plan something special") and on the
     day ("Text happy birthday"), unless birthday nudges are off for that friend or you're taking a break from them.
2. **Answer a rhythm nudge** from its details sheet: Did it, Promise (any day up to the due day; once overdue, the
   next 7 days) or Not today (back tomorrow; gone on the due day, with the tip). It has no Skip.
3. **Answer a just-in-time or birthday nudge:** Did it, Promise or Skip (free, for good).
4. **Change the idea:** edit the words and Save (it stays a nudge with your words), or roll the dice (3 per rhythm
   nudge): like this, from what Nudge knows, surprise me, a challenge, make it a…, tell Nudge what you want.
5. **Any catch-up renews the rhythm:** do anything for Noah and his rhythm nudge floats off with "Rhythm with Noah
   renewed · next due Dec 16" once the done pill's Undo is gone. Undo puts the rhythm back, unless it has been
   changed on the rhythm sheet since: then, like any later change, Undo is too late. A promise with him dated after his clock started and on or before the due day hides it, with
   a rhythm chip on that promise ("↻ Renews rhythm", F); move it past the due day and Nudge warns first, and the
   nudge comes back.
6. **Overdue:** "RHYTHM · 9 DAYS OVERDUE", the same bubble every day until you catch up; it then closes as
   "Caught up with Priya · 9 days late" and the clock restarts.
7. **Per friend:** "Nudges about Noah a day": 1 (default), 2 or 3 (no Any: more is too much), and birthday nudges on or off, in the "Nudges about Noah"
   section of the friend's page (About tab), beside Take a break; a nudge's last row opens it.
8. **Test day by day** (Staging builds only): "Next day →" moves your Nudge a day ahead and runs that night's job, so
   a week of nudges takes a minute. "+7 days" beside it does exactly what seven Next days in a row would, one night
   at a time (Tim, 2026-12-15). There's no going back a day: "Start over" clears your test data instead (below).

Not in F5: holding and dropping (F6 calls F5's answers), pips and the check-in (F7: a rhythm running out costs a pip
when F7 settles the day; F7 comes straight after and uses Next day too), nudges from your notes (F8: the
just-in-time nudge Nudge "noticed" needs notes to notice it in), Remind me instead (F11), notifications (F11).

## The tables (migration `0010_nudges`, or the next free number when built)

**`bubbles`**: new columns.

| Column | Type | Why |
|---|---|---|
| `written_by` | `nudge` or `you`, `you` by default | Whose words the title is. Nudge's idea until you edit it or make it yourself; a reroll makes it `nudge` again. Only your own words get "Still want to do this?" when another catch-up renews the rhythm. Replaces section 6's "source". |
| `rerolls_left` | 0 to 3, or empty | 3 on a new rhythm nudge; empty on everything else. |
| `due_on` | date, or empty | A rhythm nudge's due day ("DUE MON", "1 DAY OVERDUE"); empty on everything else, and on "Catch up with Mom" after a promise you let go of (specs/008-stars-streak rule 6). Until now F3 kept it in `day`; the migration copies it across and F3's words and order read `due_on`. |

**`day` now means the board a bubble is on, for every bubble** (decided 2026-12-09, 2a): a promise's day, a nudge's
first day on Today. An open nudge stays on Today after its day (F3). Not today sets a rhythm nudge's `day` to
tomorrow, so it leaves today's board and is on tomorrow's; Not today never touches `due_on`.

**`bubble_members`**: the state list gains **`not_needed`** (2b): a rhythm nudge that ended unanswered because
something else made it unnecessary: another catch-up, "Sam cancelled" on another promise, a rhythm change, or a
catch-up restored or added for a past day. Nothing earned or lost; not "skipped" to the AI; the day
can still clear. Hidden ones (behind a promise, Not today, a break) stay `open`.
And **`nudge_key`** (text, or empty; decided 2026-12-09, 1c D2), what a nudge from Nudge is for, so
nothing is made twice however often the job runs:
- `rhythm:<friend id>`, no date: unique among **open** rows only (a partial unique index). A friend has at most one
  open rhythm nudge; when dates change (a new rhythm, a catch-up deleted, restored or added for a past day, a break
  ending) the job re-dates that one instead of making another, and once it closes the next stretch's nudge can take the
  key. One waiting for a later day after a break is never left past its due day when that day moves sooner. Like Move to
  today, one that lands on a day already started can be left unanswered.
- `birthday:<friend id>:<year>:before` or `:day`: unique among **all** rows, so an answered one never comes back
  that year. Changing a birthday re-dates that year's open birthday nudges.

It lives here, not on `bubbles`, because the state it depends on does.

**`bubble_changes`**: kinds gain `skipped` and `not_today`, so both have Undo like F4's moves, and `rerolled`, which keeps a
reroll's `actionId` (7a) and what the nudge said before; it has no Undo (2c).

**`friends`** (the two columns F2 left for F5): `nudges_a_day` (1, 2 or 3, never empty, 1 by default; 3a) and
`birthday_nudges` (true by default); and for a rhythm change (5a): `rhythm_due_on` (date, or empty), the due day a
"more often" change set, used instead of start + rhythm until the clock starts again, then emptied; and
`next_rhythm_days` (or empty), the rhythm a "less often" change waits to apply: the current rhythm (its window, its
overdue pips) runs until the next catch-up, which moves it into `rhythm_days`. Undo of that catch-up puts both back.

**`users`**: `nudges_made_for` (date, or empty): the last of your days the nightly job finished; `days_ahead`
(integer, 0 by default): Next day's count, read only outside production (production always uses 0).

**`ai_calls`** (new, section 6's `ai_call`): one row per call to the model. It holds no words, only what the caps
and the bill need.

| Column | Type |
|---|---|
| `id` | uuid |
| `user_id` | → `users.id`, `ON DELETE SET NULL` (question G) |
| `purpose` | `nightly_nudges`, `reroll` (F9 adds `tell`, `draft`; F8 `notes`) |
| `model` | text, `claude-haiku-5-5` |
| `input_tokens`, `output_tokens` | integers |
| `cost_usd` | `numeric` (exact decimal, no fixed number of places): what the call cost in dollars, worked out in SQL from the tokens and the price list in code; rounded only for display |
| `result` | `ok`, `failed`, `refused`, `bad_answer`, `capped` |
| `duration_ms` | integer, or empty: how long the call took (added by F9, `specs/010-nudge-agent`, "The AI calls") |
| `hedge` | won, lost, or empty: a safety check sent twice, which copy was used (F9, `specs/010-nudge-agent`, "The AI calls") |
| `created_at`, `updated_at` | timestamps |

Indexes: `(user_id, created_at)` (the daily cap), `(created_at)` (the monthly cap); on `bubble_members`,
`(nudge_key) WHERE state = 'open' AND nudge_key LIKE 'rhythm:%'` unique and `(nudge_key) WHERE nudge_key LIKE
'birthday:%'` unique.

**Example rows** (you are Tim; Noah weekly, last caught up Mon Dec 7, so due Mon Dec 14, shows from Sat Dec 12;
Priya's birthday Sat Dec 19):

| Bubble | kind · nudge_type | text | day | due_on | written_by | rerolls | Tim's row: friend · state · nudge_key |
|---|---|---|---|---|---|---|---|
| A | nudge · rhythm | Send that playlist | Dec 12 | Dec 14 | nudge | 3 | Noah · open · rhythm:noah |
| A, after Not today on Sat | | | Dec 13 | Dec 14 | | | |
| A, after you roll twice and edit | nudge · rhythm | Ask how the climb went | Dec 13 | Dec 14 | you | 1 | (same) |
| B | nudge · birthday | Plan something special | Dec 12 | – | nudge | – | Priya · open · birthday:priya:2026:before |
| C, made the night of Dec 19 | nudge · birthday | Text happy birthday | Dec 19 | – | nudge | – | Priya · open · birthday:priya:2026:day |
| D, then: dinner with Noah kept Sun | promise | Dinner | Dec 13 | – | you | – | Noah · done · – |
| A, floated off by D | | | | | | | Noah · not_needed · rhythm:noah |

## The rules (`src/rules/rhythm.ts`, `src/rules/nudges.ts`; no database)

- **Nudge's day ends at 3 AM** (decided 2026-12-09, for every feature): 12:40 AM Tuesday is still Monday, so a
  late call counts for Monday and "tomorrow" said at 1 AM means Tuesday. **Today** for a person is their local date,
  or the day before it while their local clock reads before 3 AM (read on the local clock, never by subtracting
  hours, so a daylight-saving night lands on the right day), plus `days_ahead`; every rule and route takes it from one function, never the computer's clock.
  F3's and F4's date code moves to it in F5's first PR; `nudge-rebuild-spec.md`'s midnight rules (F3, F4, F7) change
  first. A promise timed 12 AM to 2:59 AM is the end of its day's board, after 11 PM.
- **Pretend days only move forward.** Going back would leave things dated in the future: a catch-up on Dec 16
  starting the rhythm clock a week ahead, `nudges_made_for` stopping tonight's job, Undo and Not today pointing past
  today. So **Start over** deletes your bubbles and their changes, clears each friend's last catch-up and "Sam
  cancelled" day and `rhythm_due_on` and `next_rhythm_days`, removes a break started on a pretend day, sets
  `nudges_made_for` empty and `days_ahead` to 0, and runs tonight's job; friends, rhythms, birthdays and other breaks
  stay as they stand (a break ended or moved on a pretend day keeps that change: it's a test account, and keeping
  every old value isn't worth a history table). Every friend's clock starts again on the real day you press it, as if
  you added them that day (Tim, 2026-12-15): a weekly friend is due in 7 days, so 7 Next days make them due today and
  8 overdue, whatever the real date. Counting from the stored added day showed "394 days overdue" (the samples move
  it 400 days back); counting from the real one left a friend more overdue after every Start over. **Next day is refused** (409 `shares_bubbles`) while you share a bubble with another
  account, so pretend days never reach someone else's data. The daily AI cap counts real days, so after 40 steps in
  one real day ideas come from the hand-written list. Recently deleted counts real days too, as its wipe does, so
  Next days never hide or wipe something early.
- **The clock** starts at the latest of: the last catch-up (`last_caught_up_on`), the day you added them, the end of
  a break, and a "Sam cancelled" day, but a "Sam cancelled" only counts if the catch-up before it wasn't also one
  (F4: once in a row). **Due day** = start + rhythm. **Shows from** = due day − a quarter of the rhythm, rounded,
  at least 1 and at most 7 (weekly 2, every 2 weeks 4, monthly 7).
- **The nightly job** makes a rhythm nudge with `day` = its shows-from day and `due_on` = its due day.
- **Changing the rhythm** (decided 2026-12-10, 5a; like a phone plan: an upgrade now, a downgrade at the next bill):
  more often applies now, due = the sooner of the old due day and today + the new rhythm, so a rhythm that isn't
  overdue never becomes overdue at once, and one already overdue stays overdue (no change helps with what's due);
  less often waits in `next_rhythm_days` until the next catch-up, and until then the current rhythm runs as it was
  (its due day, window and overdue pips; overdue stays overdue; the friend's page says "Weekly · monthly after your
  next catch-up"); None applies now, empties both, and the open rhythm nudge goes (`not_needed`). Changing again
  before the catch-up applies the same rule to the rhythm now running. An open rhythm nudge's `due_on` follows the
  due day; its `day` stays, so a nudge on Today stays there (2026-12-13). With none open, a change that brings the
  window to today makes its nudge the next night, like the week-before birthday nudge (5c). No limit on changes: none helps with what's due. Example, Mon Dec 14: monthly due
  Dec 24 → weekly, due Dec 21; weekly due tomorrow → monthly, still due tomorrow, monthly from the catch-up on.
- **Covering:** an open promise with that friend dated after the day their clock started and on or before the due
  day hides the rhythm nudge and gets `renewsRhythm` for them. One dated on or before the day the clock started (an
  old one still open from before the last catch-up) can't move the clock when kept, so it covers nothing. Once overdue, an open promise with them dated today to 7 days ahead covers it (the days
  Promise offers then; one months away is no help, 2026-12-12): it hides the nudge and stops further overdue pips until the promise's day (`nudge-rebuild-spec.md`, Q35). It comes back the moment nothing covers it, with "Back: dinner moved to Sat" for that day.
- **Any catch-up** (a bubble done for them, "We caught up", "I went anyway" excluded, F4) closes their open rhythm
  nudge only when it starts a new stretch whose window begins after today: `done` if it was the one done, else
  `not_needed`. A backdated one that moves the clock less re-dates the open nudge instead; one dated before the clock's
  start (a break's end, a "Sam cancelled") moves nothing, but still starts a waiting less-often rhythm (5a), closing the
  nudge if that puts its window after today. Undo of that catch-up reopens it.
- **Not today:** only on a rhythm nudge, never on its due day; from the day after, again every day. `day` =
  tomorrow; it shows on tomorrow's board and, with its friend's photo, on tomorrow in the strip (Tim, 2026-12-22; a
  later day's strip pill counts its promises and these nudges, the only nudges a later day's board holds).
- **Promise from a rhythm nudge:** a day up to the due day; overdue, today to 7 days ahead.
- **Skip:** just-in-time and birthday only. No repeat check on the server (5b): the AI sees the last 10 bubbles with
  that friend, whatever happened to them (done, skipped, expired, not needed, still open), and is told not to repeat
  or closely echo them. The hand-written list takes its ideas in turn, passing over any among those 10; when all are among them, it
  takes the one used longest ago, so an idea always comes. On one night it also passes over the nudges already given
  to your other friends, while another is free, so two friends don't get the same one.
- **Nudges a day** counts Nudge's own nudges for that friend on the board today, except a rhythm nudge that's due or
  overdue. Over the setting, the one dated today wins, then birthday, then rhythm; the rest wait for a later night.
- **Birthday:** Feb 29 falls on Feb 28 in other years. The day's nudge counts as Text (F5b); the week-before one
  counts as Think of them (nothing reaches them yet, by the F5 pick order). The label: "BIRTHDAY · DEC 19" the week
  before (the date: a weekday would read as today, being the same one, 2026-12-12), none on the day; the line: "Turns 30" with a year, else none (each fact once, 2026-12-12). Neither rerolls (only rhythm nudges do). A birthday added (or a friend added)
  under 7 days before it still gets the week-before nudge if it's 2 or more days away, from the next night (5c).
  Switching a friend's birthday nudges off hides their open ones (still `open`, like a break); on again before the
  day, they're back; on again once the birthday has passed, they end `not_needed` (5e; the server doesn't keep when
  the switch went off, so one already past when it went off ends too, 2026-12-13), and so do all of them when the
  friend has no birthday any more. The job makes each birthday nudge
  on the night its own day starts (`day` = 7 days before, or the birthday), never earlier, so neither waits unseen.
- **Taking a break:** no new nudges for that friend, and their open nudges leave the board until it ends (F2);
  the rhythm nudge then gets the new stretch's dates (`specs/003-friends`, "Taking a break from a friend").
  A hidden nudge (a break, birthday nudges off) needs no answer: it never stops a day clearing.
- **Titles from Nudge:** verb first, about 30 characters, at most 40 (F4's count); a name is allowed when it
  reads better (2026-12-09; the chip already shows who, so the prompt prefers none); "Counts as" by the
  F5 pick order. The server checks each idea and drops one that breaks a rule.

## The nightly job and the AI

- **pg-boss**, every hour at :05 UTC, prepares for each person the day that is theirs an hour from now (their today
  at now + 1 hour), if it is after their `nudges_made_for` (3d). So a day's nudges are made in the hour before it
  starts (2:05 AM local, 2:35 in India's half-hour zone) and show from 3 AM, as the main spec's "before the day
  starts, never during it" asks. Today shows only open nudges whose `day` is today or earlier, so the coming day's
  never sit on the last hour of the day before. If that run is missed (a deploy), the next hour's makes them, just
  after 3 AM: the one exception. Saving a birthday that falls today, or on a coming day already prepared, makes that
  day's "Text happy birthday" at once (no AI needed), so one added on the day or at 2:30 AM isn't skipped (switching
  birthday nudges on, or a break ending, does the same, 2026-12-13); the
  week-before nudge keeps the next-night rule (5c), and a birthday already past this year waits for next year.
- **One set of rules however a nudge is made** (the night run, a late catch-up run, a saved birthday): none during a
  break or with birthday nudges off; nudges a day applies (a birthday's own-day nudge is dated today, so it wins);
  and one Nudge itself made, re-dated or reopened after its day has started (not one your own Undo brought back)
  needs no answer for that day to clear, so you're never marked for a nudge
  you may not have seen. Clearing a birthday, or changing it so a nudge's new day has passed, ends that open birthday
  nudge (`not_needed`); if a later change gives it a day that hasn't passed, that same row is re-dated and reopens,
  so `nudge_key` still never brings back one you answered. A missed hour (a deploy) is picked up the next hour; running twice makes nothing twice (`nudge_key`).
- **One call per person a night** (question C), only when someone needs an idea: `claude-haiku-5-5`, effort `low`,
  structured output (a JSON schema: three ideas per friend, each `text`, `details`, `countsAs`), checked again with
  Zod. The first idea that passes the checks is used; the other two are thrown away, never stored (6a). Not the Batch API: half the price, but it can take hours, and the nudges must be there before you wake.
- **What it is sent** (question B): for each friend needing an idea, their short name (no surname, no birthday,
  no contact details), the rhythm, the due day's date and weekday ("due Sat Dec 19", 6d), and the last 10 bubbles
  with them (title, kind, what happened to it). A reroll adds
  the current idea and how to roll ("tell Nudge" adds your words). Phone numbers and emails in any of it are swapped for
  markers ("[phone 1]", `specs/010-nudge-agent`, decision 11) and never put back: an idea holding a marker is thrown
  away. Only with Allow on Nudge's consent sheet
  (`specs/010-nudge-agent`, "What Allow covers"): without it nothing is sent, and the words come from the hand-written
  list.
- **When a call fails** (6b): the Anthropic SDK's own quick retries (2, within seconds) for an outage, overload or
  timeout; at night, one more try about a minute later, then the hand-written list. A refusal or a bad answer isn't
  retried. A **reroll** (6c) waits at most 15 seconds; if it fails, "Couldn't get another idea · Try again" and
  the roll isn't used; at the daily limit the dice say "More ideas at 3 AM" and the menu doesn't open. With no rolls
  left they say "No more ideas for Noah this time".
- **When AI can't help** (cap reached, Anthropic down, a refusal, a bad answer): an idea from a short list written by
  hand (`src/rules/fallbacks.ts`, 3 to 5 per kind, for you to read in the PR), so a rhythm nudge always comes.
- **Caps** (section 5): 40 calls per account a Nudge day, all back at 3 AM (nightly and rerolls together, all
  friends), 20,000 a month for
  the whole app; capped calls aren't made. Cost per call is about $0.0003 (1,500 in, 400 out at $0.10 / $0.50 per million), so 10 testers cost cents a month and the
  monthly cap's worst case is about $6.
- **The key** is `ANTHROPIC_API_KEY` in Railway (staging and production), never in the app.

## The API

All under `/v1`, signed in, only your own (404 for anyone else's, with a two-account test per route). Requests never
send `null`; F4's `actionId` makes every answer safe to resend.

| Call | Body | Answers |
|---|---|---|
| `POST /bubbles/:id/skip` | `{ actionId }` | 200 the bubble, `changeId`. 409 `not_skippable` (a rhythm nudge or a promise), 409 `not_open`. |
| `POST /bubbles/:id/not-today` | `{ actionId }` | 200 the bubble, `changeId`. 409 `due_today`, 409 `not_rhythm`, 409 `not_open`. |
| `POST /bubbles/:id/reroll` | `{ actionId, how, kind?, words? }` (7a: a resend answers the same nudge); `how`: `like_this`, `what_nudge_knows`, `surprise`, `challenge`, `make_it` (needs `kind`), `tell` (needs `words`, up to 300 characters, else 400) | 200 the bubble with new text, details and counts as, `rerollsLeft`. 409 `no_rerolls_left`, 409 `not_rhythm`, 409 `not_open` (answered), 409 `daily_limit`, 409 `no_consent` before Allow (no call, the roll not used); 503 `nudge_unavailable`, the roll not used (7b), also at the app's monthly cap. |
| `PATCH /bubbles/:id` (F4's) on a nudge | `text`, `details`, `countsAs` | 200 the bubble, still a nudge, now `writtenBy: "you"` (Today reads it). 400 for a day, time, place or friends: those are Nudge's (Promise picks a day). 409 `not_open` once answered. |
| `POST /bubbles/:id/done` (F4's) | | Also answers `rhythmRenewed: [{ friendId, shortName, nextDueOn }]` and `stillWant: { bubbleId, text } \| null`. |
| `POST /bubbles/:id/promise` (F4's) | | 400 `past_due_day` for a rhythm nudge promised after its due day (overdue: after today plus 7). |
| `PATCH /friends/:id` (F2's) | adds `nudgesADay: 1 \| 2 \| 3`, `birthdayNudges`; `rhythm` now follows 5a | A friend reads with both, `rhythmDueOn` (the running rhythm's due day, or null) and `nextRhythm` (or null). |
| `GET /friends/:id/rhythm-choices` | | `{ choices }` (7c): for every rhythm from 1 to 365 days and None, `{ rhythm, dueOn, waitsForCatchUp }` by 5a's rule, for the picker's live line. Its own read, so the list and every other read stay small (2026-12-13). |
| `POST /debug/run-nudges` | | Staging and the Mac only (404 in production): runs tonight's job for you now. 200 what it made. |
| `POST /debug/next-day` | | Same rule: `days_ahead` + 1, then tonight's job; `?days=` 1 to 7 repeats that, one night at a time. 200 your new today. |
| `POST /debug/start-over` | | Same rule: clears your test data (below) and sets `days_ahead` to 0. 409 `shares_bubbles` like Next day, so it never deletes your part of someone else's bubble. |

**Today** (F3's answer) gains `rerollsPaused`, true while you're at the daily limit (7b), so the dice say "More
ideas at 3 AM" before you tap.

**A bubble reads** (Today, F3) with, added: `writtenBy`, `rerollsLeft` (rhythm only), `renewsRhythmFor` (`[{ friendId,
nextDueOn }]`: whose rhythm it renews, and the next due day if it's done on its day), `notToday` (`allowed`,
`locked_due_today`, or absent), and `backLine` ("Back: dinner moved to Sat") or absent. A rhythm nudge's `label` and `line` are F3's words already; a birthday nudge's are
"BIRTHDAY · DEC 19" (on the day the server still sends "Birthday · today", so older builds keep loading, and the app hides it when `birthdayToday` is true) and "Turns 30" (absent without a year), and it reads `birthdayToday` (true on the
birthday's own nudge), which draws the rainbow look. A promise's friends gain `rhythmDueOn` (for an overdue friend, the last day that still
covers: today plus 7) and `rhythmOverdue` (true once today is past the rhythm's due day), so the app can warn before a move past it. Both are sent only while this promise is what hides the friend's rhythm
nudge: not for a promise already past the limit (moving it further loses nothing), and not when another open promise
with that friend also covers. The warning is a small line with a caution icon under the date picker, shown as
soon as a day after `rhythmDueOn` is picked; Save still works. `rhythmOverdue` picks the words (copy approved
2026-12-13):
- Before the due day (Noah due Fri Dec 11, Sat Dec 12 picked): "Saturday is after Noah's due day" over "To keep your
  rhythm with Noah, pick Fri Dec 11 or earlier. Saturday still works, but Noah will show as due on Friday." When the
  due day is today, the end reads "…but Noah will show as due today."
- Overdue (it's Sat Dec 5; Sat Dec 12 is the last day that covers; Sun Dec 13 picked): "Sunday is too late to catch up
  with Noah" over "You're overdue with Noah, so pick Sat Dec 12 or earlier to get back on track. Sunday still works,
  but Noah's nudge stays on Today until Sun Dec 6." The covering week moves with each day, so the promise hides the
  nudge from 7 days before its day; the line names that day, the picked day minus 7 (Tim, 2026-12-13: the exact date,
  not "a week before").

## Screens

Already final in `nudge-v1-final.pen` (built as drawn): `Sheet/details · rhythm nudge`, `Sheet/details · nudge`,
`Sheet/rhythm-nudge` and its reroll menu, "Make it a…" and kind menu, `UpNext/hold-rhythm-due · tip`,
`UpNext/other-day · rhythm floating off`, `UpNext/rhythm-kept line`, `Sheet/rhythm-kept · still want to?`,
`Friends/list · keeps rhythm` (frame ids keep "keeps"; their words change to "renews", F), and `Friend/rhythm`
apart from its new live line (5 below).

Need designing first (one board in `nudge-explore-social.pen`, options for each):
1. **The birthday nudge: DECIDED 2026-12-12.** The week before: the blue nudge with a blue cake stamp. On the day: a soap
   bubble's rainbow film and a rainbow cake on a white stamp (the usual size; the cake a little bigger, 17 pt not 13), no label. Words above (each fact once).
2. **Nudges about Noah: DECIDED 2026-12-12.** No sheet of its own: a section on the friend's page (About tab), opened
   from a nudge's last row. "A nudge is an idea for keeping up with Noah, like 'Ask how the new job is going'.
   Each one shows up on Today as a bubble." Then Rhythm ("Rhythm · Every 2 weeks ›", opens the rhythm sheet; added
   2026-12-13), Nudges a day (1 2 3), Birthday nudges ("Noah's birthday is Mar 4…";
   "Add Noah's birthday" when none) and Take a break from Noah (opens F2's sheet), each with one plain sentence.
3. **After a done: DECIDED 2026-12-12.** Never more than two pills: "Met up with Noah ★ +80" with Undo, and the gold
   "Kept your word ★ +40" if earned. When Undo runs out (6 s) they leave, then "Rhythm with Noah renewed · next due
   Dec 16" slides in: the same dark pill, rhythm icon, no button, 3 s, then fades. Gold is the only other colour.
4. **Colours on a nudge's sheet: DECIDED 2026-12-12, Show up now changed 2026-12-13.** Did it filled maroon (the one
   main button), Promise and Show up now maroon outlines (maroon is doing something for the friend), Not today and
   Skip quiet (white, soft grey edge, ink soft at medium weight); the dice blue; Fixed, Add a day, Optional and Change
   ink soft. Save on the edit sheet stays maroon. A promise's own sheet keeps its maroon, apart from Call it off
   (and "I can't make it" on its day), which is quiet like Skip (2026-12-13).
5. **The rhythm sheet: DECIDED 2026-12-13.** A sheet over the friend's page, opened from the Rhythm row (screen 2),
   from the rhythm line under their name, and from Friends → hold → Change rhythm. The six choices, Any rhythm (1 to
   365 days, − and +) and No rhythm; under them a line saying what Save will do, from `rhythm-choices`: "Next due Sat
   Dec 19" (more often), "Monthly after your next catch-up" over "Still due Mon Dec 21" (less often), "No rhythm
   nudges for Noah", and "Due Mon Dec 21 · no change" with Save dimmed. It replaces "A change starts from the next
   round." (board "Exploring · F5 rhythm picker live line").

## Decided (2026-12-09)

- **A.** The AI writes rhythm ideas and rerolls only; nudges from your notes come with F8.
- **B.** The AI is sent short names, so later features can connect friends; its ideas may use one.
- **1a.** The column is `written_by` (`nudge` or `you`). **1b.** `rerolls_left`, counting down. **1c.** D2: the
  key on `bubble_members` above. **2a.** `day` is the board a bubble is on; a rhythm nudge's due day is `due_on`. **2b.** `not_needed`. **2c.** Undo for Skip and Not today only; rerolls and edits have none.
- **3a.** Nudges a day is 1 to 3, no Any (changes F5 in `nudge-rebuild-spec.md` and the sheet's design). **3b.**
  `birthday_nudges`, true = on. **3c.** No history for either setting.
- **The day ends at 3 AM** for everything (rules above). **3d.** `nudges_made_for` on `users`. **3e.** `days_ahead` on `users`.
- **4a.** The AI log keeps no words, on staging or production; idea quality is checked with evals on made-up
  friends, never by reading what people sent. **4d.** The daily limit is 40 per account per Nudge day, all back at
  3 AM their time (the real day: Next day doesn't refill it); the app-wide one is the calendar month (UTC), as
  Anthropic bills. **4b.** Each call's cost is stored at the time, in dollars as an exact decimal (`numeric`). **4c.**
  A call the limit stopped is logged as `capped`, $0, and never counts toward a limit. **4e.** F5 adds a small eval:
  about 20 made-up friends, rule checks plus the ideas printed to read, run by hand when the prompt changes.
- **5a.** A rhythm change: more often now, less often after the next catch-up, None now, with the picker's live
  line (rules above). **5b.** No server repeat check; the AI is told to avoid the last 10 bubbles' ideas (changes
  F5's 30-day rule in `nudge-rebuild-spec.md`). **5c.** A late birthday still gets "plan something" if 2 or more
  days away. **5d.** Each friend's birthday switch now; the Settings one later (below). **5e.** Switching off hides
  an open birthday nudge, never ends it at once. `friends.rhythm_due_on` approved 2026-12-10. `next_rhythm_days` added in review (2026-12-11), so "less
  often" truly waits: the current rhythm's window and overdue pips run until the catch-up.
- **6a.** Three ideas a friend, the first that passes is used, the rest thrown away. **6b.** Quick retries, one more
  at night, then hand-written. **6c.** A failed reroll keeps the roll; the limit shows on the dice. **6d.** The AI
  is told the due day's date and weekday. **6e.** Only calls that got an answer (`ok`, `refused`, `bad_answer`) count toward
  the limits; `failed` (an outage or a timeout) is logged and doesn't.
- **7a.** Reroll sends `actionId`. **7b.** `daily_limit`, `nudge_unavailable`, and Today's `rerollsPaused`. **7c.**
  `GET /friends/:id/rhythm-choices`, worked out on the server; the app never computes a due day.
- **C.** One AI call per account a night, covering only the friends whose rhythm nudge starts that night.
- **D.** A rhythm nudge renewed by another catch-up floats off as `not_needed` and leaves today's count; it comes back
  if nothing renews the rhythm any more.
- **E.** An unanswered nudge stays on Today until F7's check-in; Next day and Start over make that testable now.
- **G.** AI log rows stay, with no owner, when an account is deleted.
- **H.** The birthday nudges switch is in the friend's "Nudges about Noah" section (screen 2, decided 2026-12-12).
- **I.** F7 takes the pip, together with the check-in.
- **F, 8a** (2026-12-11). A catch-up **renews** a rhythm (a new full stretch, nothing lost), and the date says
  "next due", not "till": chip "↻ Renews rhythm", after a done "Rhythm with Noah renewed · next due Dec 16", the
  sheet "Any catch-up with Noah by Fri renews it", Friends "Promise Thu · ↻ renews rhythm". Changes the Words table,
  `nudge-rebuild-spec.md` and the final frames' "kept" before building.
- **8b.** The server is built now; the screens above are designed one board at a time meanwhile, birthday first.

## Open

None.

## Acceptance criteria

- The clock, the window, Not today, covering, "Sam cancelled" once in a row and a rhythm change each way, each a test written from this spec,
  in time zones ahead of and behind UTC; fast-check that the job run twice makes nothing new.
- No title from Nudge over 40 characters reaches a bubble (a test feeds bad answers).
- At the cap no call is made and a hand-written idea comes; two accounts never see each other's nudges.
- On your iPhone, after `run-nudges`: a rhythm nudge, Not today, reroll, Did it with the rhythm line, a promise that
  renews the rhythm, a rhythm change each way with the picker's line, a birthday nudge and Skip (screenshots), stepping through the days with Next day.

## Later

- F8: just-in-time nudges from tagged note lines, through the same job and caps. F11: Remind me instead,
  notifications. F7: pips when a rhythm runs out, `expired` at check-in close, the streak month's "wasn't answered".
- Evaluate ScaleDown's cheaper model against `claude-haiku-5-5` on the same ideas (memory note; a stack change).
- "Birthday nudges for everyone" in Settings (5d): a master switch over each friend's, never changing them; while
  off, each friend's switch is greyed with "Off for everyone in Settings"; on again, each friend's choice is back.
  No confirmation; the line under it: "Your choice for each friend is kept." Changes line 220 of
  `nudge-rebuild-spec.md` with this feature.
- F9 (chat) gets its own limits, separate from the nudges' 40 a day, when it's specced. A failed answer there shows
  in the chat with Try again and keeps what you typed, as chat apps do; never a hand-written stand-in.
- The Batch API's half price, once there are enough people that cost matters more than timing.
- The daily AI cap counts by today's time zone and today's account row, so a time-zone change mid-day, or an account
  deleted and made again on the same day, can give a few more calls that day (the month's count is unchanged).
- An account with a time zone Node doesn't know is reported to Sentry by every hourly run until it's fixed; the API
  refuses such zones, so none exists today.
- Pretend days: a shared bubble made after stepping ahead (sharing is v1.1) still carries a pretend day. A Next day
  whose job fails keeps its step: run-nudges before the next step makes that day's nudges (runs only make the day
  they're on). Restoring a friend compares their real deleted day with the pretend today, so a promise already overdue
  when they were deleted after some Next days comes back called off instead of waiting for the check-in.
- Task 9 left (2026-12-13): "Sam cancelled" closes the rhythm nudge but its answer doesn't carry `rhythmRenewed` or
  `stillWant`; deleting or restoring a catch-up from Recently deleted doesn't re-date the rhythm (2b); Coming up and
  the Friends list don't hide a covered rhythm nudge or show "↻ renews rhythm"; a birthday nudge's words follow the
  friend's birthday as it is now; the back line counts real days, so it's lost after a Next day.
- Staging samples: a "Sam cancelled" day after the sample's catch-up still moves that friend's due day, so the
  three due days can drift on an account with recent cancels.
- Task 13 left (2026-12-13): the move warning on a promise's card comes from Today, which reads 7 days ahead, so a
  covering promise further out (a monthly friend) doesn't show it, and a second covering promise further out doesn't
  stop it.
  "We caught up" from Friends renews the rhythm but doesn't yet show the renewed line or ask "Still want to do
  this?" (its answer carries both); and with another sheet open when Undo ends, the question isn't asked.
