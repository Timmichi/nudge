# 005 Promises and Coming up (F4): spec

Status: DRAFT for the founder's input (2026-12-06). The tables and the API below are **proposals**; nothing is built
until the questions at the end are answered. The behaviour comes from `nudge-rebuild-spec.md` F4 (and F6, F7, F11,
F12 where they touch promises) and the decisions of 2026-12-06 (titles, promises to yourself, the person chip, a failed
save rolls back); this file only adds what building needs. It builds on F3's `bubbles` and `bubble_members`
(`specs/004-today/spec.md`) and changes nothing they decided except where a 2026-12-06 decision says so (marked below).

## What you can do when F4 is done

1. **Make a promise** from Coming up's + or a friend's page: the card has the person chip (contact photo and first
   name, or "Just you"), What (at most 40 characters, a counter from 30, "Remove the name" if you type Sam's name),
   Details, the day on a month calendar (today or later), an optional time, Counts as (Nudge fills it in, you can
   change it), and a place for Help and Meet up. Promise it → it's in the strip or Coming up, or on Today if it's for
   today.
2. **Promise a nudge** (dropped on Promise, F6): the same card, filled in with the nudge's words and day; the nudge
   becomes the promise, it isn't copied.
3. **Move it or edit it** before its day, as often as you like, at no cost. Moving says first, and in its toast, that
   it drops the Kept your word bonus ("Moved to Sat · no Kept your word bonus"). On its day, what, day and counts as
   are locked; details, time and place still change.
4. **Keep it**, on its day or early (from the strip or Coming up): stars once, the bonus if earned, and it counts on
   the day you did it. A second tap gives nothing.
5. **Call it off** before its day: gone from Coming up, no cost. **"I can't make it"** on its day: the sheet says it
   counts as broken, with Keep the promise, Show up now instead, Call it off, and a quiet "Sam cancelled" (which
   doesn't count against you). After a break or "Sam cancelled", "Still want to…?" offers Pick a new day (next 7 days
   as tiles, or Another date…), Remind me (F11) and Skip.
6. **Coming up** tab: All · Promises · Reminders, the next 14 days by day, then one line per later month with a count.
   Tap a row to open its card. **Search** (top right) finds anything ahead by a friend's name or words.

Not in F4: "Make it a reminder instead" and the Remind me row (question G, F11), the check-in and everything that
happens at midnight (F7), repeating promises (F12), rhythm marks and warnings (F5), hold and drop (F6).

A failed save is undone on screen: the app retries quietly a couple of times, then puts things back as they were and
shows "Couldn't save · Try again" (decided 2026-12-06). Every call below is safe to repeat for that reason.

## Proposal 1: the tables

**`bubbles`**: F4 adds these columns (migration `0006_promises`).

| Column | Type | Why |
|---|---|---|
| `place` | text, 1 to 200 characters, or empty | Only for Help and Meet up (a CHECK); changing the kind to another one empties it. |
| `promised_on` | date, or empty | Your local date the bubble became a promise. Set exactly when `kind` is `promise`. |
| `first_day` | date, or empty | The promise's day as first set; never changes. Set exactly when `kind` is `promise`. |
| `moved_at` | timestamptz(3), or empty | When it was first moved to another day. Empty = never moved. Pick a new day sets it at once. |
| `makes_up_id` | uuid → `bubbles.id`, `ON DELETE SET NULL`, unique, or empty | The broken (or cancelled) promise this one makes up. |

And changes two of F3's: **`text` is 1 to 40 characters** (decided 2026-12-06; F3's draft says 120: if F3's migration
merges first, `0006` tightens it), and **`counts_as` stays required**, a promise to yourself included (#127: 5 stars
"whatever its kind").

**`bubble_members`**: F4 changes two things.

| Column | Change | Why |
|---|---|---|
| `friend_id` | becomes optional | Empty = a promise to yourself (decided 2026-12-06). Still checked to be your own friend when set. |
| `state` | adds `called_off` | Called off before its day: no cost, but the friend's history still shows it (F2; question D). |

`done_on` (F3) is the day you kept it. Nothing else is new: no new table (questions A and C).

**State, on your `bubble_members` row** (question B):

| From | Action | To | Cost (worked out by F7, not stored here) |
|---|---|---|---|
| `open` | Kept, on its day or early | `done`, `done_on` = today | Stars, catch-up, streak day (not for a promise to yourself) |
| `open` | Call it off, before its day | `called_off` | None |
| `open` | Call it off, on its day | `missed` | Broken: a pip off that friend, the day not cleared |
| `open` | "Sam cancelled", on its day | `friend_cancelled` | None; counts as answered |
| `open`, past its day | Check-in (F7) | `done`, `missed` or `friend_cancelled` | As above |

Once it leaves `open` it never comes back to `open` in F4 (Undo: question I).

**Kept your word** is decided when it's kept, by a rule with no database (`src/rules/promises.ts`): the bonus is earned
when `promised_on` is before `first_day`, `moved_at` is empty, and `done_on` is on or before `first_day`. It is +50% of
the kind's stars, half stars rounding up (Text 5 → 8; a promise to yourself 5 → 8). The bubble always says whether
the bonus is still on offer. Stars themselves are stored by F7 (question H).

**Making up**: Pick a new day makes a new promise with `makes_up_id` pointing at the broken one, copying its what,
details, kind, place and friend. F7 reads the link to give the pip back when it's kept within 7 days. "Did it another
day" in the check-in needs no link: it marks the same promise `done` with a later `done_on` (F7).

**Day and time** follow F3: `day` and every `*_on` are your local dates, worked out from the time zone on `users`;
`time` is a clock time that stays 6 PM wherever you are. "Today" in every rule below means today in your time zone.

**Keeping the friend up to date**: keeping a promise for a friend sets `friends.last_caught_up_on` to the later of
it and `done_on`, in the same transaction (F2 left it for F4).

**Checks** (the database refuses what the API would): `place` only with Help or Meet up; `promised_on`, `first_day`
set exactly for a promise; `makes_up_id` never the bubble itself; the `state` list with `called_off`. **Indexes:** the
unique index on `makes_up_id` leads its foreign key; F3's indexes cover the rest. F2's schema test checks the
timestamps, the `set_updated_at` trigger and the foreign key indexes as before.

**Left for F11** (reminders): the `reminder` and `reminder_ping` tables, the Remind me row on the promise card and its
pings moving with the promise, "Make it a reminder instead", and Remind me on "Still want to…?". Nothing in F4's
tables has to change for them: the reminder points at its promise, not the other way round.

## Proposal 2: the API

All under `/v1`, signed in, only your own bubbles (a row of yours on `bubble_members`): someone else's bubble or
friend id is 404, never 403, with a two-account test for every route. 404 before your account exists (`PUT /v1/me`).
Requests never send `null`: a field left out means no change, and clearing is said with `remove: [...]`, the form
#126 uses for friends. Bodies are zod schemas, which make the OpenAPI, which makes the Swift client.

| Call | Body | Answers |
|---|---|---|
| `POST /bubbles` | `{ id, text, details?, countsAs, day, time?, place?, friendId? }` | 201 the promise. 200 the same promise if `id` is already yours (a retry). 400 bad fields or a day before today. 404 not your friend. 409 `id_taken`. Question F. |
| `PATCH /bubbles/:id` | any of `text`, `details`, `countsAs`, `day`, `time`, `place`, `friendId`, `remove: ["time" \| "place" \| "friend"]` | 200 the promise. 409 `locked_on_its_day` (text, day, kind or friend on its day; question J), 409 `not_open`. |
| `POST /bubbles/:id/done` | | 200 `{ bubble, stars: { kind, keptYourWord }, starTotal, streak }`. Already done: 200, nothing new. 409 `not_open`, 409 `in_check_in` (its day has passed). |
| `POST /bubbles/:id/call-off` | `{ countsAsBroken? }` | 200 the bubble, `called_off` before its day. On its day: 409 `would_break` without `countsAsBroken: true`, else `missed`. Already called off or missed: 200. |
| `POST /bubbles/:id/friend-cancelled` | | 200 the bubble. 409 `not_its_day` (before its day, call it off instead), 409 `no_friend` (a promise to yourself). |
| `POST /bubbles/:id/new-day` | `{ id, day, time? }` | 201 the new promise, `makesUpId` set, no bonus. 409 unless the old one is `missed` or `friend_cancelled`, or already made up (with the same `id`: 200). |
| `POST /bubbles/:id/promise` | `{ day, time?, text?, details?, countsAs?, place? }` | 200 the bubble, now a promise. Already a promise: 200 as it is. 400 a day before today. |
| `GET /coming-up?filter=all\|promises\|reminders` | | 200 `{ days: [{ date, name, items }], months: [{ month, name, count }] }`. Question E. |
| `GET /coming-up/month?filter=&month=2027-01` | | 200 `{ month, days }`. Only if question E is A. |
| `GET /coming-up/search?q=` | | 200 `{ items }`, soonest first, at most 50, any filter. Only if question E is A. |

- **A promise reads** as F3's bubble (`id, kind, nudgeType, text, details, countsAs, stars, day, time, state, label,
  line`) plus `place`, `firstDay`, `doneOn`, `keptYourWord` (the bonus is still on offer), `bonusStars` (what it adds),
  `makesUpId`, and `friend: { id, shortName, contactId } | null` (null for a promise to yourself; `shortName` is
  "Sam" or "Sam K.", #126). `stars` is 5 for a promise to yourself.
- **Making and moving**: `day` is today or later. Moving to another day sets `moved_at` the first time; moving back to
  `first_day` doesn't bring the bonus back. `POST /bubbles/:id/promise` sets `promised_on` and `first_day`, so a nudge
  promised for a later day can earn the bonus. F5 adds what a rhythm nudge allows (up to its due day).
- **`countsAsBroken`** guards midnight: "Call it off" sent at 11:59 PM for tomorrow that arrives at 12:00 would break a
  promise the sheet said was free, so the server asks first instead.
- **Done** sets `done_on` to today, so a promise kept early leaves its day and counts today. `starTotal` and `streak`
  are the header chips' new numbers (F3's note for F7); they read 0 until F7 stores stars.
- **Coming up** lists your open promises after today (F11 adds reminders; until then `reminders` is empty). Items are
  `{ type: "promise", promise }`, so a reminder is one more type later. Within a day: a time before no time, earliest
  first, then oldest. The 14 days start tomorrow; a month line counts what's after them. Nudges are never listed.
  Search matches the friend's first, middle and last name and the words in what and details.

## Questions for you

**A. One table for nudges and promises, or a separate `promises` table?**
- A (recommended). One `bubbles` table, as F3 built it. Promising a nudge just changes its kind, so "Ask how the offer
  went" keeps its history when it becomes a promise. Today, the strip and Coming up read one list.
- B. A `promises` table. Promising a nudge copies it and deletes the nudge, and every screen reads two lists. The spec
  calls this a choice that's hard to change later, and F3 already chose A.

**B. Where a promise's state lives**
- A (recommended). One `state` on your row (F3's), plus `called_off`. Example: kept → `done`; called off on Tuesday for
  Friday → `called_off`. The bubble itself gets no state until shared promises (v1.1), where "the plan is off for
  everyone" is a different thing from "I'm not going".
- B. Also add the bubble-level `plan_state` the main spec lists, now. In v1 it would always say the same as your row.
- C. No state column: work it out from dates. Every reader has to repeat the rules, and the database can't check them.

**C. Keeping track of moves**
- A (recommended). Two columns: `first_day` (never changes) and `moved_at`. Enough for the bonus and for "first set
  for Fri". Example: made Mon for Fri, moved to Sat, moved back to Fri: `first_day` Fri, `moved_at` set, no bonus.
- B. A history table like `friend_changes`, one row per move ("Fri → Sat"). Only worth it if a friend's page should
  say "moved twice"; nothing in the spec shows that yet.

**D. Calling off: a state or a delete?**
- A (recommended). A state, `called_off`. Sam's page can later say "Called off: dinner, Dec 12", which F2's friend
  history lists, and the promise counts as answered.
- B. Delete it. Simpler, but the friend's history loses it.

**E. Coming up: loaded month by month, or all at once?**
- A. As the spec says: three calls. Opening Coming up loads the 14 days and the month counts; tapping "January · 2"
  loads January; search asks the server.
- B (recommended, for now). One call answers everything ahead in the same shape, with each month's items inside its
  line, and the app searches what it already has. You have tens of things ahead, not thousands; one call is quicker
  to build and test, and the app needs no loading state when a month opens. When lists grow, the month and search
  calls come back without the app changing how it shows them.

**F. Making sure a retry doesn't make two promises**
- A (recommended). The app makes the promise's id and sends it. If the answer is lost and the app retries, the server
  sees the same id and answers with the promise it already made.
- B. An `Idempotency-Key` header, which the server remembers for a day. Same result, one more thing to store.
- C. Nothing: a lost answer on a bad connection can make "Dinner with Sam" twice.

**G. "Make it a reminder instead": F4 or F11?**
- A (recommended). F11. It needs the reminders table, which F11 builds. F4 doesn't show the button until then.
- B. F4 builds a small reminders table early. Pulls part of F11 forward with nothing else to use it.
Either way, when it's built, the promise is deleted as the reminder is made (nothing was at stake before its day).

**H. Are stars saved from F4, or only from F7?**
- A (recommended). F7. F4 works out what a kept promise earns and the app shows "+40"; the chips stay at 0, as on F3,
  until F7 adds the star history with its limits (once per friend a day, 400 a week, 15 a day from promises to
  yourself). Star history rows are never edited, so writing them before the limits exist would store wrong numbers.
- B. F4 saves star rows now, without the limits. The chip counts up sooner, but some early rows would break the rules.

**I. Undo after a move or a call-off**
- A (recommended). No Undo in F4: both already ask before anything changes (the move sheet names the lost bonus; the
  call-off sheet names the cost), so the toast just says what happened. Undo is designed once with F7, for done too,
  where stars make it harder.
- B. Undo on the toast for 6 s, putting everything back, the bonus included. Needs one more call and a rule for how
  long the server allows it.

**J. Changing who a promise is for**
- A (recommended). Allowed before its day (you picked the wrong Sam); locked on its day, like what and day.
- B. Never: call it off and make a new one.

## Acceptance criteria

- Two accounts: B can't read, change, keep or call off A's promise, or name A's friend (404, a test per route).
- The rules, written from the spec, each a test: the bonus (made ahead, moved, moved back, kept early, made on the
  day, Pick a new day), half stars round up, what is locked on its day, call-off before and on its day, in a time zone
  ahead of and behind UTC.
- Retrying any call gives the same result and never a second promise or a second award (tests).
- On your iPhone: make, move, keep early, call off and "I can't make it", Coming up and search (screenshots).

## Later

- F5: a promise covering a rhythm, the move-past-due-day warning, "↻ Keeps his rhythm", what a rhythm nudge allows.
- F6: Show up now instead, Already showed up, the drop onto Promise. F7: the check-in, pips, the pip back for a
  make-up, Did it another day, stars and streak, Undo on done. F11: everything in "Left for F11". F12: Repeating.
- "We caught up" (F2 sent it to F4): it needs its own decision on what it stores; a short follow-up spec.
- v1.1: `plan_state` and `made_by` on the bubble (backfilled from the one member), promises over several days.
- `GET /bubbles/:id`, once something opens a card by itself (a notification, F11).
- The phone's time zone sent with each call (F3's "Later").
