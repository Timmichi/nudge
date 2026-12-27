# 012 Reminders (F11 and F11a): plan

Status: approved by the founder on 2026-12-16, the tables and routes included. They replace the
reminder parts of `specs/010-nudge-agent/plan.md`, which now points here, so each is listed once. Builds on F4's
promises, Undo and Recently deleted, F7's check-in, and the jobs in `src/modules/jobs/boss.ts`.

## Tables (OK'd 2026-12-16; the next free migration number; each with `created_at`, `updated_at` and its
trigger, an index on each foreign key, limits as CHECKs added NOT VALID then validated)

- **`reminders`**: `id`, `user_id`, `friend_id` (null = Just me; wiped with the friend), `what` (1 to 140),
  `details` (default ''), `happens_on` (date, null), `promise_id` (null, unique: at most one per promise, set when
  made and never changed, Q33; wiped with the promise), `switched_off_at` (null = on; the promise card's Remind me
  row switched off keeps the reminder and its pings), `switched_by_hand` (default false; true once the user switches
  Remind me, so a change of the promise's time of day leaves the switch as it is; migration 0032), `day` (date, null = No day yet: WHEN IT HAPPENS, or with none
  the last ping's day, worked out on each save; set directly by New day), `undo` (jsonb, null: what the last done,
  New day or change sent with an `actionId` replaced, for Undo within 10 s; and `movedAt`, when it last moved to a later day, after
  which the pings sent before no longer show, hold it in the tray or move again), `action_id` (unique per user: a resend makes nothing twice), `done_at`, `deleted_at`. No
  `repeats` until F12 (spec, decision 6).
- **`reminder_pings`**: `id`, `reminder_id` (ON DELETE CASCADE), `day` (the calendar date the clock shows, not the
  Nudge day: a promise at 12:30 AM on its Monday is Tuesday 12:30 AM, so its hour-before ping is Monday 11:30 PM;
  `rules/day.ts` `dayOrderTime`), `time`, `claimed_at`, `sent_to` (text[], default empty: the device tokens that took
  it; each phone gets the ping, and a run that tries again sends only to the others; migration 0020, Tim, 2026-12-18),
  `sent_at` (once every phone left has it); unique (`reminder_id`, `day`, `time`).
- **`devices`** (the main spec's `device`; 010 called it `push_devices`): `id`, `user_id`, `token` (unique),
  `environment` (`sandbox` or `production`). *Why:* pings go by APNs from the server, which needs each iPhone's address.
- **`users`, eight columns**: `opened_at` (set by `PUT /me`, sent on every open; "3 days without opening"),
  `review_on` / `review_at` (true, 20:00), `still_open_on` / `still_open_at` (true, 18:00), `check_in_warning_on`
  (true), and `review_sent_for` / `still_open_sent_for` (dates: each goes once a day). **`check_in_days.warned_at`**.

## Routes (OK'd 2026-12-16; all under `/v1`, into `openapi.json`, then the Swift client)

- `POST /reminders` (`actionId`, `friendId`, `what`, `details`, `happensOn`, `pings`, optional `fromBubbleId`: a
  just-in-time or birthday nudge it answers in the same transaction, Remind me instead). `pings` left out = the
  default (`happensOn` alone: no ping; otherwise today, or the day, at 9 AM or an hour from now); `pings: []` with no
  `happensOn` = No day yet, with one = that day with no ping (Tim, 2026-12-22). A `happensOn` before today is 400.
- `PATCH /reminders/:id` (any field; `pings` replaces the ones not yet sent; `on` for a promise's reminder; optional
  `actionId`, on one made by hand: the old day, WHEN IT HAPPENS and pings not sent yet are kept in `undo`, so `POST /reminders/:id/undo` gives
  them back within 10 s, Tim, 2026-12-23. Without it, a change has no Undo and ends the last one's).
- `POST /reminders/:id/done` (with a ping still to come the app asks first: Keep it sends nothing, so the reminder
  stays in the tray with its next ping, Tim, 2026-12-16; Mark it done sends this), `POST /reminders/:id/new-day` (`day`: a date, or null for
  No day yet; its pings move with it, each as early as before, Tim 2026-12-22), `POST /reminders/:id/undo` (the last of those, or of
  the changes sent with an `actionId`, within 10 s, as a bubble's).
- `DELETE /reminders/:id`, `POST /reminders/:id/restore`, `DELETE /recently-deleted/reminders/:id`;
  `GET /recently-deleted` lists reminders too.
- `GET /reminders/default-pings?for=&day=&time=&partOfDay=&happensOn=` → `{ pings }` (`for`: `promise` or `reminder`, required:
  the two differ for a day more than 7 days ahead; 2026-12-16), so the card shows the server's default before
  saving, as `GET /friends/:id/rhythm-choices` does for the rhythm picker. The rule stays on the server.
  `partOfDay` is for a promise only, and never with a `time` (400).
- `POST /devices` (`token`, `environment`) → 204, upserted by token. `PATCH /me` (the notification settings; the
  first `PATCH /me`, which changes only the fields sent, as the main spec planned).
- **Changed:** `GET /today` gains `reminders` (the tray, each with `daysLate` from 3 on, for "Still need it?") and
  each promise's `reminder` (`on`, `pings`, and `byHand`: `{ times, switch }`, which of the two you changed yourself, so
  the card can say what a new time of day does before it's saved; Tim, 2026-12-27; left out on one made by hand); `GET /coming-up` gains items `{ type: "reminder", reminder }` and a
  `noDayYet` list (a new value in an existing list, so the app build that
  reads it ships first, section 9); `POST /bubbles` takes `reminder` (left out = the default, `{ on: false }`, or
  pings); `PATCH /bubbles/:id` takes `reminder: "move" | "keep"` when the day or time of day changes; done marks it done,
  stopping its pings even one still to come (Tim, 2026-12-22); call-off deletes its unsent pings, kept in the `bubble_changes` row so Undo puts them back;
  `POST /bubbles/:id/make-reminder` (before its day: called off and the reminder kept, in one transaction).
- **Not added** (from 010's draft): `GET /reminders` (the tray comes with `GET /today`, Coming up with
  `GET /coming-up`), `promiseId` on `POST /reminders` (a promise's reminder is made with the promise, in one
  transaction), `PUT /me/push-device` (the main spec's `POST /devices`).

## API (`apps/api`)

- **`src/rules/reminders.ts`**: the default pings (by a promise's time or `part_of_day`), a reminder's day, the tray (from its day, or the Nudge day of its first
  ping if earlier, until ticked), "Still need it?" (3 days after its day), New day's dates, shifting pings on a move. Plain values, fast-check across time zones, the 3 AM day end and daylight saving.
- **`src/modules/reminders/`**: the routes, and one pg-boss job **each minute** (cron `* * * * *`; the others are
  hourly). It works out each ping's moment from the owner's current time zone, as promises do (`specs/002`: after a
  flight, the old zone until the app opens). At least once: a ping is claimed, sent, then marked; one claimed over
  5 minutes ago and not marked is sent again, and the APNs `collapse-id` is the ping's id, so a repeat replaces the
  first. Over an hour late, it isn't sent. The same job sends the evening review, the 6 PM one (Today's open count
  from the bubbles module's exported function) and the check-in warning (`closes_at` within the hour, not
  `warned_at`), skipping the first two when `opened_at` is over 72 hours old.
- **APNs** with Node's own `http2` and `crypto` (an ES256 token from the .p8 key): no new package. A token Apple
  calls gone (410) is deleted.
- Tests: two accounts on every route; a fake APNs and clock; a crash between send and mark; two runs at once.

## iOS (`apps/ios`), the second track

- **NudgeUI first, each its own PR** with previews of every state and Tim's OK: the reminder card (F11a; also used
  by 010's chat); the tray with its rows (the approved `ReminderRow` design, tick, day mark, the "Still need it?" row, +); the bell on `Bubble`
  and Time of day, with its reminder line, on the promise card.
- **Screens:** "Soon" tags and "Reminders are coming soon" go (promise sheet, nudge sheet, check-in, call-off,
  rhythm-kept sheet, Coming up, the tray, ＋ Reminder); Coming up's Reminders chip, "No day yet" and search; Settings › Notifications.
- **Notifications:** the Push Notifications capability (`aps-environment` in `project.yml`), the token to
  `POST /devices` on each open, iOS's question at the first save that pings (spec, decision 7), a tap opening the tray,
  tomorrow or the check-in, and `providesAppNotificationSettings` so iOS Settings links to ours.

## Setup only the founder can do

- An APNs key (.p8) from Apple Developer into Railway for staging and production (moved here from 010's plan), and
  Push Notifications switched on for `so.trynudge.app`. I'll give the clicks.
