# 016 Repeats (F12): plan

Status: DRAFT. **The tables and routes below are for Tim's OK** (no code before it). Builds on promises
(`modules/promises`), reminders and the minute ping job (`modules/reminders`, `rules/reminders.ts`), the nightly job
(`modules/nudges/night.ts`), the check-in and the star ledger (`modules/checkin`, `rules/stars.ts`), and the chat's
day reader (`rules/day-words.ts`).

## How the next one is made (spec, question 1)

- **Promises: made ahead.** The nightly job tops each rule up to the 7 days Today shows, and saving a rule makes its
  dates at once. Each date is a real promise (`bubbles` row with `regular_id`), so done, call-off, the check-in,
  stars, the streak, pips and rhythm use today's code unchanged. Unique (`regular_id`, `regular_day`) makes a resend
  or a second run make nothing twice.
- **Reminders: one row that moves.** A repeating reminder keeps its repeat on its own row. Marking it done, or its day
  passing without that (an hourly job after each person's 3 AM), moves `day` to the next date, deletes its unsent pings
  and makes the next date's from `repeat_pings`. No rows ahead, so nothing to tidy when it's changed or deleted.
- Why not "make the next one on done" for both: a reminder never marked done, or a promise never answered, would stop
  repeating. Why not every date at once: a rule with no end has no last date.

## Tables (for Tim's OK; migration 0029, after Notes' 0025 to 0027 and consent's 0028, renumbered if another
lands first; each with `created_at`, `updated_at` and its trigger, an index on each foreign key, limits as CHECKs
added NOT VALID then validated)

- **The repeat, the same columns in both tables:** `every` (`day`, `week`, `month`), `interval` (1 or 2; 2 only
  with `week`), `weekdays` (int[] of 0 Sun to 6 Sat, 1 to 7 of them, only with `week`; Weekdays is 1 to 5),
  `month_day` (1 to 31, only with `month`), `starts_on` (the first date; Every 2 weeks counts from it), `ends_on`
  (null = Never; not before `starts_on`).
- **`regulars`** (the main spec's `regular`; promises only): `id`, `user_id`, the repeat, `text` (1 to 40),
  `details`, `counts_as`, `place`, `time` (null = any time), `remind_on` (true), `pings` (jsonb, null = each date's
  default; else `[{ daysBefore: 0 to 7, time }]`), `made_through` (the last date made, for the job), `ended_at`
  (Stop repeating; Undo within 10 s), `action_id` (unique per user).
- **`regular_friends`**: `regular_id` (deleted with the rule), `user_id`, `friend_id` (deleted with the friend),
  unique (`regular_id`, `friend_id`); 0 to 5 a rule, as on a promise. *Why a table:* a promise can have up to 5
  friends, and deleting one has to take them off the rule.
- **`bubbles`**: `regular_id` (null; emptied if the rule goes) and `regular_day` (the rule's date it was made for;
  stays when the date is moved), partial unique where `regular_id` is set.
- **`reminders`**: the repeat (all null = doesn't repeat), `repeat_pings` (jsonb `[{ daysBefore, time }]`, from the
  card's pings), `done_on` (the day it was last done: it sits under "Done · N" until that day ends).
  A repeating promise's date gets its reminder through `promise_id`, as any promise does.

## Routes (for Tim's OK; all under `/v1`, Zod into `openapi.json`, then the Swift client)

- `GET /repeats/preview?every=&interval=&weekdays=&monthDay=&startsOn=&times=` → `{ words: "Mon, Wed, Fri",
  firstDay, line: "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23." }`: the tray's footer, worked out on the
  server, as `GET /reminders/default-pings` is.
- `POST /regulars` (`actionId`, `friendIds`, `text`, `details`, `countsAs`, `place`, `time`, `repeat`, `remind:
  { on, pings }`, optional `fromBubbleId`: a saved promise that becomes the first date) → 201 `{ regular, dates }`.
- `GET /regulars?friendId=` → `{ regulars }` for the friend's page. A `regular` is `{ id, friendIds, text, details,
  countsAs, place, time, repeat, words: "Every Tue", next, remind, endedAt }`.
- `PATCH /regulars/:id` (Every Tuesday from now: any field of `POST`, with `actionId`).
- `POST /regulars/:id/end` (Stop repeating), `POST /regulars/:id/undo` (within 10 s),
  `POST /regulars/:id/skip` (`actionId`, `day`: a date not made yet, such as Coming up's next monthly one, is made
  as called off) → `{ askToEnd }`, true on the second skip in a row.
- **Changed:** `POST /reminders` and `PATCH /reminders/:id` take `repeat` (null = doesn't repeat); done on a
  repeating one moves it and answers `{ reminder, next }`, and its Undo puts back the day and pings. A bubble and a
  reminder shape gain `repeat: { words, regularId? } | null`. Call-off of a rule date before its day answers
  `askToEnd`; `PATCH /bubbles/:id` refuses a date onto another of its rule (409 `same_rule_day`). `GET /today`'s
  tray never gives a repeating reminder `daysLate`. `GET /coming-up` gains `repeating: [{ kind, regular |
  reminder, next }]` and lists only each rule's next date in its days and months, with `repeat` set. The chat's card
  gains `repeat: { words, reading } | null`; code reads `words` with `repeatFor` and leaves Repeats empty when they
  differ. A repeating card saves through `POST /regulars` or `POST /reminders`, as a plain one does.

## API (`apps/api`)

- **`src/rules/repeats.ts`** (pure): the dates a repeat names between two days, the first on or after a day, the
  words ("Every Tue", "Weekdays", "Mon, Wed, Fri", "Every month on the 22nd"), the last day of a short month, the
  end from "for 4 weeks". fast-check across time zones, the 3 AM day end, daylight saving and Feb 29.
- **`src/rules/repeat-words.ts`** beside `day-words.ts`: "every day", "weekdays", "every Tuesday", "tuesdays",
  "every other week", "every 2 weeks", "monthly", "on the 21st of every month", "until Dec 31", "for 4 weeks".
- **`src/modules/regulars/`**: the routes, `makeDates(userId, through)` (one transaction, unique-safe; called on
  save, by `PATCH` and from the nightly job), Stop repeating, skip and its two-in-a-row count.
- **`src/modules/reminders/`**: the move on Done and the hourly move after 3 AM (one pg-boss job, cron `20 * * * *`).
- Tests: two accounts on every route, the job twice at once, a resend of every write. The chat's repeat cases go in
  `evals.md`, written and not run (AI tests paused 2026-12-20).

## iOS (`apps/ios`)

- NudgeUI first, each its own PR with previews and Tim's OK (tasks U1 to U5), then the screens (A1 to A4).
