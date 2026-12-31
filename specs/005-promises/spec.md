# 005 Promises and Coming up (F4): spec

Status: DECIDED by the founder on 2026-12-07. The behaviour comes from
`nudge-rebuild-spec.md` F4 (and F2, F5, F7, F11, F12 where they touch promises); this file only adds what building
needs. It builds on F3's `bubbles` and `bubble_members` (`specs/004-today/spec.md`); what it changes there is marked.
Why each rule was chosen: `docs/history.md`, decision log, 2026-12-07.

## What you can do when F4 is done

1. **Make a promise** from ＋ Promise on Today, Coming up's + or a friend's page (since 2026-12-16 it opens on
   "Who's it for?", then What, Day and Time on the keyboard: `specs/014-quick-promise`): who it's for (one or more friends; with nobody picked the sheet asks "Who's it for?" and Promise it stays faint),
   What (at most 40 characters, a counter from 30, "Remove the name"), Details, the day on a month calendar that
   shows what's on each day (two faces then "+3", maroon sections, "Show less" / "Show month"; any day can be picked,
   with no warning; it starts on the day Today's strip shows when ＋ Promise is tapped there, else today, Tim
   2026-12-15), an optional time of day (Morning, Afternoon, Evening or an exact time, which also sets the reminder:
   `specs/012-reminders`, point 7; Tim, 2026-12-26), Counts as (each kind with its stars, F7), and a place for Help and Meet
   up. With friends on it, the card says "Only you see this. Nobody on it is told." If the words match one already on that day (ignoring capitals and extra spaces): "You already have 'Go
   for a run' on Tue. Add Sam to it?"; yes adds Sam to that promise.
   One of the same kind already open for that friend on that day, with other words, asks "You already promised to call Mom on
   Fri." (`specs/008-stars-streak`, "A second promise of the same kind"); the two never show together.
2. **Promise a nudge** in one tap, from its sheet or a drop (2026-12-15, `specs/011-one-tap-promise`): the nudge becomes
   the promise, it isn't copied. A rhythm nudge can't be promised (`specs/008-stars-streak`, "Bubbles").
3. **Move or edit it** before its day, freely. A move past its first day (which ends the Kept your word bonus) or to
   today (which locks it) says so first and waits for "Move to Sat" (2026-12-16,
   `specs/013-edit-in-place`, "Moving the day"). On its day the day is locked; everything else can change (the "Counts as · Meet up · Change" row; another kind than you promised loses Kept your word, Tim 2026-12-26), and you can add a person but not
   swap one. Who's on it is the row of faces under the title (2026-12-21, `nudge-rebuild-spec.md` F4 "Everyone on a promise"):
   tap a face on the swiped-up card for "Remove". ＋ Add shows your closest four who aren't on it, then "+37 More" for
   the whole list with search (2026-12-23).
4. **Keep it**, on its day or early: stars once, counted on the day you did it. Early keeps the bonus
   (Tim, 2026-12-27), whether you mark it from its later day or move it to today first; only the day you made it doesn't.
5. **Call it off** before its day (no cost), or **"I can't make it"** on its day (counts as broken; Keep the promise,
   then "Sam cancelled" with Sam's face and "No penalty", then Call it off with "Counts as broken": bordered options
   with a second line, 2026-12-14). Both are quiet buttons, like Skip: setting a promise aside is never maroon (2026-12-13). Then "Still want to…?": Pick a new day, Remind me, Skip. After "Sam cancelled":
   "Sam can't make it. Another day?" / "Plans change. Pick one that works for you both.", the next 7 days as tiles,
   "Another date…", and a quiet "Went anyway? Mark it done" ("I went anyway").
6. **Undo** a move, a call-off or a done for 6 s, from the toast under the strip (F7's toast).
7. **"We caught up"** from a friend's menu: pick what you did, the date (today, or "Earlier?" for the six days
   before as tiles), an optional "Anything to remember about Leo?".
8. **Delete** a promise before its day; it waits 30 days in Settings → Recently deleted, where it can be restored or
   deleted now.
9. **Coming up**: All · Promises · Reminders, the next 14 days, then one line per later month; search on the phone.

Not in F4: reminders ("Make it a reminder instead" shows with a small "Soon" tag; tapping it shows the title-only
pill "Reminders are coming soon" under the day strip and changes nothing until F11; placed as the final frame shows), the check-in and midnight (F7), repeating promises (F12), rhythm marks (F5), hold and drop
(F6), shared promises (v1.1).

A save that can't get through is tried again quietly, then waits on the phone and is sent later
(`specs/020-offline`). What needs a connection is undone on screen, with "Couldn't save · Try again" (decided
2026-12-06). Every call below is safe to repeat for that reason.

## Decided 2026-12-07

1. One `bubbles` table for nudges and promises; each person's state on their own `bubble_members` row.
2. Moves: `day` (current), `first_day` (never changes), `moved_at` (first move); history from `bubble_changes`.
3. Calling off is a state, never a delete: `cancelled` in the database, "Call it off" / "Called off" on screen.
4. Promises and friends (later notes and reminders) are soft-deleted for 30 days; account deletion stays immediate.
5. Coming up loads everything ahead in one call, in the background with Friends when Today loads.
6. A resent promise id answers with the promise already made.
7. "Make it a reminder instead" shows a "coming soon" pill until F11.
8. No star table yet: the done answer carries a total worked out from your done bubbles; F7 adds star records.
9. Undo for move, call-off and done, through `bubble_changes`.
10. On its day only the day is locked; a person can be added, not swapped.
11. Several friends on one private promise in v1; `visibility` is `private` until v1.1.
12. Replaced 2026-12-22: there are no promises to yourself. A promise has at least one friend.
13. "Sam cancelled" costs nothing; "I went anyway" earns stars and a streak day but isn't a catch-up with Sam.
14. "We caught up" is a done bubble of kind `caught_up`, built in F4.
15. Retry ids, 404 not 403, and no `null` in requests stay as drafted.
16. `makes_up_for_bubble_id` names the promise a Pick a new day promise makes up for.
17. Stars per friend on a promise with several friends; at most 5 friends, checked by the server.
18. Replaced by F7 (2026-12-26): the star values and Kept your word are in `specs/008-stars-streak`, "Stars".
19. Kept your word is 10, and only for the kind you promised (Tim, 2026-12-26).
20. A promise restored after its day passed comes back `cancelled`, so restoring never breaks a promise.

## The tables (migration `0007_promises`)

A foreign key is named `<role>_<table singular>_id`, or `<table singular>_id` when there's no role.

**`bubbles`**: new columns, and `kind` gains `caught_up`.

| Column | Type | Why |
|---|---|---|
| `place` | text, 1 to 200 characters, or empty | Only for Help and Meet up (a CHECK); changing the kind to another one empties it. |
| `part_of_day` | `morning`, `afternoon`, `evening`, or empty | Only on a promise, and never with a `time` (CHECKs; migration `0053_part_of_day`). It holds the choice, so "Evening" stays when the reminder is moved. |
| `first_day` | date, or empty | A promise's day as first set; never changes. Set exactly when `kind` is `promise`. |
| `moved_at` | timestamptz(3), or empty | When it was first moved. Empty = never moved, or moved back to `first_day` (2026-12-16). Pick a new day sets it at once, and moving a make-up back never empties it. |
| `promised_counts_as` | a kind, or empty | What it counted as when promised: follows every change before its day, stays put on its day and after. Kept your word needs `counts_as` to match it. Set exactly for a promise. |
| `makes_up_for_bubble_id` | uuid → `bubbles.id`, `ON DELETE SET NULL`, or empty | A promise made with Pick a new day points at the broken (or friend-cancelled) promise it makes up for. One per friend: Sam's and later Priya's make-ups both point at it. |
| `visibility` | `private`, the default and only value in v1 | v1.1 adds `shared` (linked friends see it), which needs linking. |
| `deleted_at` | timestamptz(3), or empty | In Recently deleted since then. |

**`bubble_members`**: one row of yours per friend on the promise, at least one.

| Column | Change | Why |
|---|---|---|
| unique key | `(bubble_id, user_id)` → `(bubble_id, user_id, friend_id)` `NULLS NOT DISTINCT` | Several friends on a promise. Postgres 15+ syntax, written by hand in the migration (Prisma can't say `NULLS NOT DISTINCT`); the old index is dropped in its own migration (`0008`). |
| `promised_on` | new: date, or empty | Your local date this friend was promised (the bubble became a promise, or they were added). The API sets it for every promise row. |
| `state` | adds `cancelled` | Called off before its day: no cost; the friend's history still shows it. |
| `stars_earned` | new: integer, or empty | What this row earned when done (kind and bonus), fixed then, so a later move or edit of the others' part never changes it. |
| `done_on` | also set on `friend_cancelled` ("I went anyway") | F3's CHECK becomes: `done` has `done_on`; only `done` and `friend_cancelled` may have one. |

**`bubble_changes`** (new): one row per move, call-off or done, written in the same transaction. Undo reads it, and it
is a promise's move history.

| Column | Type |
|---|---|
| `id` | uuid |
| `user_id` | → `users.id`, cascade |
| `bubble_id` | → `bubbles.id`, cascade |
| `kind` | `moved`, `cancelled`, `done` |
| `action_id` | the app's id for the action; a resend with it changes nothing, so a retry after Undo can't redo it |
| `old`, `new` | jsonb: every value the action changed, before and after (a move with a new title keeps both) |
| `undone_at` | timestamptz(3), or empty |
| `created_at`, `updated_at` | timestamps |

Indexes: `(bubble_id, created_at)`, `(user_id, action_id)` unique, `bubbles (makes_up_for_bubble_id)`. F2's schema test checks the
timestamps, the trigger and that every foreign key leads an index.

**`friends.deleted_at`** comes with the F2 follow-up below, which merges before F4's first iOS step (plan); F4's
reads hide a deleted friend's rows. **`users.stars_from_wiped`** (integer, 0): see Stars.

## The rules

**State, on each of your rows** (worked-out costs are F7's):

| From | Action | To |
|---|---|---|
| `open` | Kept, on its day or early | `done`, `done_on` = today |
| `open` | Call it off, before its day | `cancelled` (no cost) |
| `open` | Call it off, on its day | `missed` (broken) |
| `open` | "Sam cancelled", on its day (Sam's row only) | `friend_cancelled` (no miss; the streak is safe) |
| `friend_cancelled` | "I went anyway" | stays, `done_on` = today |

Undo puts a row back as it was. Done and call-off change all your open rows, or only `friendIds` when sent.

- **Kept your word** (`src/rules/promises.ts`, no database): a row earns it when its `promised_on` is before
  `first_day`, `day` isn't after `first_day`, it isn't a make-up, `counts_as` is still `promised_counts_as`, and `done_on` is
  after `promised_on` and no later than `first_day`, or than the earlier day it's on now (Tim, 2026-12-27: done early keeps the bonus, but not on the day you made it). The bonus is 10 whatever the kind (F7, 2026-12-26), on top of
  the stars for what you did. Promised Meet up and changed it to a Text on its day or later: 10, no bonus; changed back to Meet
  up, 40 + 10 (Tim, 2026-12-26). A person added on its day earns no bonus for their part.
- **Stars** are per friend: each of your rows earns its kind's stars (Text and think of them 10, call and play 20, give, help and meet up 40; F7). They show on the bubble, in the done pill and
  beside each kind while you pick one (counts as, "We caught up"; Tim, 2026-12-26), in the Day page's bonus line
  (2026-12-16, OK'd by Tim). "I went
  anyway" earns as if for Sam, bonus included. Until F7 there are no limits and no star records: the total is the sum of your rows'
  `stars_earned` (done and "went anyway", deleted ones included) plus `users.stars_from_wiped`, which a wipe (Delete now or
  the 30-day job) adds their stars to first, so deleting never takes back stars. F7 turns it into one star record.
- **Catch-ups**: keeping a promise sets each friend's `friends.last_caught_up_on` in the same transaction; Undo
  works it out again from the done rows left, so it never erases a later catch-up. "I went
  anyway" doesn't (no catch-up with Sam: the due day is unchanged). "Sam cancelled" keeps Sam's rhythm as if caught
  up, with no stars, once in a row; a second in a row lets it run out (F5 reads the rows).
- **Editing**: before its day, anything, as often as you like. On its day: what, details, time of day, place and counts as (another
  kind loses the bonus);
  the day is locked (to change it, call it off, which counts as broken, then Pick a new day). Who: on its day you can
  add a person (promised that day); swapping is "Sam cancelled" plus a new promise.
- **Making up**: Pick a new day makes a new promise with `makes_up_for_bubble_id` set, for the friends whose rows are
  `missed`, `friend_cancelled` or `cancelled` and not yet made up (a miss stays a miss, F7), copying what, details, kind and place; it counts as moved.
  With `friendIds` it makes up only those friends' parts, so friends can be made up on different days (the check-in
  sends, for each promise, the friends who picked the same day; F7).
- **Deleting**: only an open promise, only before its day (on its day: "I can't make it" or call it off). It's hidden
  everywhere, restored from Recently deleted, or wiped by "Delete now" or by a pg-boss job 30 days on (it runs
  hourly, so day 31 is day 31 in every time zone).
  Deleting never takes back stars or streak days. A friend's delete hides only their rows, notes and history (a
  promise also with Leo stays for Leo). A row restored after its day passed, open when hidden, comes back `cancelled`,
  so restoring never breaks a promise.
- **"We caught up"**: a bubble of kind `caught_up`, already `done`, on the date picked (today unless changed; at
  most six days back, never ahead): its `day` and `done_on` are that date, and it counts there (rhythm: the later of
  `last_caught_up_on` and that date; its stars count on that day, under F7's limits). The days since are counted again, so it can
  take a miss away and bring the streak back (F7, "Logging an earlier day", 2026-12-26); title "Caught up" unless typed; counts as is
  required and sets the stars; the "Anything to remember" line goes in `details` until notes exist (F8).
- **Day and time** follow F3: local dates from the time zone on `users`; a time is clock time. A part of the day belongs to the promise's day,
  and Evening lasts until that day ends at 3 AM. The time of day is only when you mean to do it: missing it costs nothing, and
  you have until the day ends.
- **Checks** (the database refuses what the API would): place only with Help or Meet up; `first_day` and
  `promised_counts_as` exactly for a promise (a later migration, plan step 1); `makes_up_for_bubble_id` never the bubble itself; `visibility` = `private`; the
  state list with `cancelled`; the new `done_on` rule.

## The API

All under `/v1`, signed in, only your own (a row of yours on `bubble_members`): anyone else's id is 404, never 403, with
a two-account test per route. 404 before `PUT /v1/me`. Requests never send `null`: a field left out means no change;
clearing is `remove: [...]` (#126). Zod schemas make the OpenAPI, which makes the Swift client.

| Call | Body | Answers |
|---|---|---|
| `POST /bubbles` | `{ id, text, details?, countsAs, day, time?, partOfDay?, place?, friendIds }` (1 to 5) | 201 the promise. 200 if `id` is already yours (a retry). 400 `no_friend` with nobody on it, `past_day`, or `bad_request`. 404 not your friend. 409 `id_taken`. |
| `PATCH /bubbles/:id` | `actionId` with a move; any of `text`, `details`, `countsAs`, `day`, `time`, `partOfDay`, `place`, `friendIds`, `remove: ["time" \| "partOfDay" \| "place"]` | 200 the promise and, for a move, `changeId`. 404 not your friend. 409 `locked_on_its_day` (the day, or a friend removed, on its day), 409 `not_open`. |
| `POST /bubbles/:id/done` | `{ actionId, friendIds?, day? }` (`day` on a late promise only: "I did it earlier", specs/008-stars-streak) | 200 `{ bubble, stars: { kind, keptYourWord }, starTotal, changeId }` (`streak` joins in F7, which builds it). On a `friend_cancelled` row: "I went anyway" (the follow-up sends Sam's id). A known `actionId`: 200, nothing new. 409 `not_open`, 409 `in_check_in`. |
| `POST /bubbles/:id/call-off` | `{ actionId, friendIds?, countsAsBroken? }` | 200 the bubble and `changeId`: `cancelled` before its day; on its day 409 `would_break` without `countsAsBroken: true`, else `missed`. A known `actionId`: 200. |
| `POST /bubbles/:id/friend-cancelled` | `{ friendId }` | 200 the bubble. 409 `not_its_day`, 409 `no_friend`. |
| `POST /bubbles/:id/new-day` | `{ id, day, time?, partOfDay?, friendIds? }` | 201 the new promise. 409 `nothing_to_make_up` unless a row is `missed`, `friend_cancelled` or `cancelled` and not made up (same `id`: 200). With `friendIds` (at least one), only those friends' parts; 400 `not_missed` when one of them isn't such a part. |
| `POST /bubbles/:id/promise` | `{ day, time?, partOfDay?, text?, details?, countsAs?, place? }` | 200 the bubble, now a promise. Already one: 200. 400 a past day. |
| `POST /bubbles/:id/undo` | `{ changeId }` | 200 the bubble as before. Already undone: 200. 409 `too_late` (over 10 s, or the bubble changed since, by any edit or action). The toast offers it for 6 s; the server allows 10 so a late tap on a slow connection still lands. |
| `DELETE /bubbles/:id` | | 204, to Recently deleted. 409 `on_its_day`, 409 `not_open`. Already deleted: 204. |
| `POST /bubbles/:id/restore` | | 200 the promise. Not deleted: 200. |
| `POST /friends/:id/caught-up` | `{ id, countsAs, day?, text?, details? }` (`day` today − 6 to today, else 400) | 201 `{ bubble, stars, starTotal, changeId }` (`streak` in F7). Same `id` again: 200, as it is, checked before the date, so a retry after midnight still finds it. Undo turns its row `cancelled`, which hides it, takes back its stars and works out `last_caught_up_on` again. |
| `GET /recently-deleted` | | 200 `{ promises }`, each with `deletedAt` and `wipedOn`; `friends` joins with the F2 follow-up's soft delete. |
| `DELETE /recently-deleted/bubbles/:id` | | 204, gone for good. 404 if not in Recently deleted. |
| `GET /coming-up` | | 200 `{ days: [{ date, name, items }], months: [{ month, name, count, days }] }`: everything ahead. |

**A time and a part of the day replace each other**, on a promise and on one that repeats: sending `time` clears the saved
part, and sending `partOfDay` clears the saved time. Both at once is 400 `bad_request`. `remove: ["time"]` leaves a part
as it is, so an app from before Time of day never wipes one.

- **A promise reads** as F3's bubble plus `place`, `firstDay`, `keptYourWord` (the bonus is still on offer),
  `bonusStars`, `makesUpForBubbleId`, and `friends: [{ id, shortName, contactId, state, doneOn }]`, at least one. On Today it replaces F3's single friend once the app reads it (step 8); until then Today also sends
  `friend`, the first friend still on it, so the app builds unchanged (each merge's Nudge Staging build reads the new
  fields; a build that includes the change opening the server's answers (2026-12-13) skips fields it doesn't know; an earlier
  build can't read them).
- **Moving** sets `moved_at` the first time; moving back to `first_day` empties it, except on a make-up. The bonus
  goes only while the promise is on a day after `first_day` (Tim, 2026-12-16 and 2026-12-27).
  `POST /bubbles/:id/promise` sets `first_day`, `promised_counts_as` and each row's `promised_on`.
- **`countsAsBroken`** guards midnight: a free call-off sent at 11:59 PM that arrives at 12:00 would break the
  promise, so the server asks first.
- **Coming up** lists your open, undeleted promises after today, items as `{ type: "promise", promise }` (reminders
  join in F11). Within a day: timed before untimed, earliest first, then oldest. The 14 days start tomorrow; months
  hold what's after them. Nudges never. The app filters, searches (friends' names, what and details) and fills the day
  picker from what it already has.
- **F2 follow-up** (friends code belongs to the friends session): `DELETE /friends/:id` moves the friend to Recently
  deleted; `POST /friends/:id/restore`; `DELETE /recently-deleted/friends/:id`; every friends read hides deleted ones;
  `POST /friends` with the same contact or name as a recently deleted friend answers 409 `in_recently_deleted` with
  its id (the app asks "Bring back your history with Sam?"; no resends with `startFresh: true`).

## Acceptance criteria

- Two accounts: B can't read, change, keep, undo, delete, restore or name A's promises or friends (404, per route).
- The rules, each a test written from this spec: the bonus (made ahead, moved later, moved back, moved earlier, kept early, kept the day it was made (none), made on its
  day, a friend added on the day, Pick a new day, counts as changed on its day (none) and changed back), what is locked on its day, call-off
  before and on its day, "I went anyway", Undo within and after 10 s, deleting and restoring, in time zones ahead of
  and behind UTC.
- Retrying any call gives the same result and never a second promise or a second award.
- On your iPhone: make, merge, move, undo, keep early, call off, "I can't make it", "We caught up", delete and
  restore, Coming up and search (screenshots).

## Later

- F5: a promise covering a rhythm, the move-past-due-day warning, what a rhythm nudge allows. F6: Show up now
  instead, the drop onto Promise. F7: the check-in, misses, star records with limits (which must land within 30 days of
  F4, before the first wipe could lower the worked-out total). F11: reminders. F12: repeating promises, in Coming up
  and the day picker.
- v1.1: shared promises (`visibility` `shared`, `plan_state`, `made_by`), several days in a row.
- Smarter matching of the same promise (AI) and the merge flow in the chat (F9).
- Calendar tagging (v1.1, `nudge-rebuild-spec.md` section 4).
- At most 5 friends on a promise: raise if testers hit it (dinner parties).
- `GET /bubbles/:id`, once something opens a card by itself (F11); the phone's time zone with each call (F3).
