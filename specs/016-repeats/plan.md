# 016 Repeats (F12): plan

Status: APPROVED, tables and routes included (Tim, 2026-12-23). Builds on promises
(`modules/promises`), reminders and the minute ping job (`modules/reminders`, `rules/reminders.ts`), the nightly job
(`modules/nudges/night.ts`), the check-in and the star ledger (`modules/checkin`, `rules/stars.ts`), and the chat's
day reader (`rules/day-words.ts`).

## How the next one is made (spec, question 1)

- **Promises: made ahead.** The nightly job tops each rule up to the 7 days Today shows, and saving a rule makes its
  dates at once. Each date is a real promise (`bubbles` row with `regular_id`), so done, call-off, the check-in,
  stars, the streak, pips and rhythm use today's code unchanged. Unique (`regular_id`, `regular_day`) makes a resend
  or a second run make nothing twice.
- **Reminders: made ahead the same way** (Tim, 2026-12-23). The same job makes each date's `reminders` row with its own
  pings, up to 7 days ahead, so a ping up to 7 days early still works. The tray leaves a date out until its day, or its
  first ping's day, and after its day ends. No row moves or is reused.
- Why not "make the next one on done" for both: a reminder never marked done, or a promise never answered, would stop
  repeating. Why not every date at once: a rule with no end has no last date.

## Tables (the next migration number when it's built, 0040 or later; each with `created_at`, `updated_at` and its trigger, an index on each foreign key, limits as CHECKs
added NOT VALID then validated)

- **The repeat, columns on `regulars` only:** `every` (`day`, `week`, `month`), `interval` (1 or 2; 2 only
  with `week`), `weekdays` (int[] of 0 Sun to 6 Sat, 1 to 7 of them, only with `week`; Weekdays is 1 to 5),
  `month_day` (1 to 31, only with `month`), `starts_on` (the first date; Every 2 weeks counts from it), `ends_on`
  (null = Never; not before `starts_on`).
- **`regulars`** (the main spec's `regular`; promises and reminders): `id`, `user_id`, `makes` (`promise`,
  `reminder`), the repeat, `text` (promises 40 characters,
  reminders 140, as each has now; checked in the API, with a looser CHECK of 160 code points), `details`, `counts_as` and `place` (promises only), `time` (null = any
  time), `part_of_day` (`morning`, `afternoon`, `evening` or null; promises only, never with a `time`; migration
  `0053_part_of_day`), `remind_on` (true), `pings` (jsonb, null = each date's default; else `[{ daysBefore: 0 to 7, time }]`),
  `made_through` (the last date made, for the job), `ended_at` (Stop repeating; Undo within 10 s), `action_id` (unique
  per user).
- **`regular_friends`**: `regular_id` (deleted with the rule), `user_id`, `friend_id` (deleted with the friend),
  unique (`regular_id`, `friend_id`); 1 to 5 for a promise, 0 or 1 for a reminder. *Why a table:* a promise can have up to 5
  friends, and deleting one has to take them off the rule.
- **`bubbles`**: `regular_id` (null; emptied if the rule goes) and `regular_day` (the rule's date it was made for;
  stays when the date is moved), partial unique where `regular_id` is set.
- **`reminders`**: `regular_id` and `regular_day`, as on `bubbles`, with the same partial unique. No repeat columns.
  A repeating promise's date gets its reminder through `promise_id`, as any promise does.

## Routes (all under `/v1`, Zod into `openapi.json`, then the Swift client)

- `GET /repeats/preview?every=&interval=&weekdays=&monthDay=&startsOn=&times=` → `{ words: "Mon, Wed, Fri",
  firstDay, line: "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23." }`: the tray's footer, worked out on the
  server, as `GET /reminders/default-pings` is.
- `POST /regulars` (`actionId`, `friendIds`, `text`, `details`, `countsAs`, `place`, `time`, `partOfDay`, `repeat`, `remind:
  { on, pings }`, optional `fromBubbleId`: a saved promise that becomes the first date) → 201 `{ regular, dates }`.
- `GET /regulars?friendId=` → `{ regulars }` for the friend's page. A `regular` is `{ id, friendIds, text, details,
  countsAs, place, time, partOfDay, repeat, words: "Every Tue", next, remind, endedAt, recent }`; `recent` is `{ done, of }` over
  a reminder rule's last 7 dates, null for a promise or before its first date has passed. The list leaves out one
  that has stopped or has no date to come, soonest first. It also has `shortSentence`, its line with its friends as
  its dates have it ("Gym with Priya"; Tim, 2026-12-25), so a date not made yet reads the same as one that is.
- `PATCH /regulars/:id` (Every Tuesday from now: any field of `POST`; `remove` empties the `time`, the `partOfDay` or the `place`; a time and
  a part replace each other as in `specs/005-promises`) → `{ regular,
  dates }`. It takes no `actionId`: the same change sent twice changes nothing more.
- `POST /regulars/:id/end` (Stop repeating), `POST /regulars/:id/undo` (within 10 s),
  `POST /regulars/:id/skip` (`actionId`, `day`: a date not made yet, such as Coming up's next monthly one, is made
  as called off) → `{ askToEnd, bubbleId, changeId }`; `askToEnd` is true on the second skip in a row, and the ids are
  what Undo needs (`POST /bubbles/:id/undo`), since the app has no id for a date not made yet (Tim, 2026-12-25).
  Skip refuses as `/bubbles/:id/call-off` does: 409 `not_open`, `would_break` (its day has come) or `in_check_in`.
  Stop also calls off what's left of a later date you've answered part of, and Undo opens it again.
- **Changed:** `POST /regulars` also takes `makes`, and `fromReminderId` for a saved reminder that becomes the first
  date. Done on a rule's reminder answers the reminder with one more field, `next`, the rule's next date (not
  wrapped in `{ reminder, next }`, which app builds already in use couldn't read). A bubble and a reminder shape gain
  `repeat: { words, regularId? }`, left out when it doesn't repeat. Call-off of a rule date before its day answers
  `askToEnd`; `PATCH /bubbles/:id` refuses a date onto another of its rule (409 `same_rule_day`), and
  so do `POST /reminders/:id/new-day`, `POST /bubbles/:id/new-day` and the check-in's `newDay` (400, as their other
  refusals); Undo of a move answers 409 `too_late` once another date took the day. `GET /today`'s
  tray never gives a repeating reminder `daysLate`. `GET /coming-up` gains `repeating`, a list of
  `regular` as `GET /regulars` gives it, each rule once, soonest first (`next` is today's date while it's still open;
  `countsAs` is null for a reminder's), and lists only each rule's next date after today in its days and months, with
  `repeat` set, and any later date moved by itself (its day isn't its `regular_day`). A next date not made yet, such as next month's, is an item `{ type: "repeat", repeat: regular }` on its
  day, its `next` that day.
- **The chat's card** (`/v1/agent/messages`) gains an optional `repeat`, sent and answered, its day the first date. The
  AI's form is as long as it can be (`test/tell-format.test.ts`), so it has no repeat field: the AI copies your repeat
  words as the card's day ("every Tuesday"), with the first date as its reading. Code reads the words with `repeatFor`
  and works out that date. When the two differ or code can't read the words, the card has no repeat and `needed` says
  "repeats". An open card that repeats goes back to the AI in the words it writes itself ("every tue from 2026-12-29"),
  its pings counted from each date ("the day before"). It saves through `POST /regulars`, for a promise or a reminder.

## API (`apps/api`)

- **`src/rules/repeats.ts`** (pure): the dates a repeat names between two days, the first on or after a day, the
  words ("Every Tue", "Weekdays", "Mon, Wed, Fri", "Every month on the 22nd"), the last day of a short month, the
  end from "for 4 weeks". fast-check across time zones, the 3 AM day end, daylight saving and Feb 29.
- **`src/rules/repeat-words.ts`** beside `day-words.ts`: "every day", "weekdays", "every Tuesday", "tuesdays",
  "every other week", "every 2 weeks", "monthly", "on the 21st of every month", "until Dec 31", "for 4 weeks".
- **`src/modules/regulars/`**: the routes, `makeDates(userId, through)` (one transaction, unique-safe; called on
  save, by `PATCH` and from the nightly job), Stop repeating, skip and its two-in-a-row count.
- **`src/modules/reminders/`**: the tray leaves out a rule's reminder once its day ends. No new job.
- Tests: two accounts on every route, the job twice at once, a resend of every write. The chat's repeat cases go in
  `evals.md`, written and not run (AI tests paused 2026-12-20).

## iOS (`apps/ios`)

- NudgeUI first, each its own PR with previews and Tim's OK (tasks U1 to U5), then the screens (A1 to A4).
