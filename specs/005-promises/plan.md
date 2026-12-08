# 005 Promises and Coming up (F4): plan

Status: DECIDED 2026-12-07 (`spec.md`). Built as small
stacked PRs (`gh stack`), at most 400 hand-written lines each (generated OpenAPI and Swift client not counted), on top
of F3's bubble tables and `GET /v1/today`.

## API (`apps/api`)

1. **Migration `0007_promises`**: the new `bubbles` columns and `caught_up`; `bubble_members.promised_on`,
   `cancelled`, the new `done_on` CHECK and the unique key on `(bubble_id, user_id, friend_id) NULLS NOT DISTINCT`
   (built `CONCURRENTLY`; the old index is dropped `CONCURRENTLY` in its own file, `0008`, since that can't run in a
   transaction); `bubble_changes`; `bubble_members.stars_earned`; `users.stars_from_wiped`. New columns stay optional,
   because the running F3 image (and a rollback to it) writes sample promises without them (`specs/001-skeleton/
   plan.md`, safe migrations): 0007 backfills existing rows (`first_day` from `day`, the kind from `counts_as`,
   `promised_on` from the local date of `created_at`), the reader reads a missing value the same way, the API fills
   them from step 3, and the "set exactly for a promise" checks come in a later migration that backfills again first,
   once no rollback target writes promises without them. Tests: a place on a Text promise is refused, two rows for the same friend are
   refused, two promise-to-yourself rows are refused, the schema test passes.
2. **`src/rules/promises.ts`** (no database): what can change before and on its day, Kept your word per row (with
   the smaller kind), stars per friend at the doubled values (F3's `src/rules/stars.ts` goes from 5 to 40 to 10 to 80), same words pay once for promises to yourself, which call-offs break, the
   undo window. Each case from the spec as a unit test; dates in time zones ahead of and behind UTC with fast-check.
3. **Making and changing**: `POST /bubbles` (`friendIds`, the app's id), `PATCH /bubbles/:id` (moves write a
   `bubble_changes` row, on-its-day locks), `POST /bubbles/:id/promise`. Promise reads carry `friends: [...]`, and
   `GET /v1/today` switches to it (keeping F3's `friend` until step 8 reads `friends`). OpenAPI and the Swift client
   regenerated.
4. **Answering**: `done` (with "I went anyway", `last_caught_up_on`, `starTotal`), `call-off` with its midnight guard,
   `friend-cancelled`, `new-day`, `undo`, and `POST /friends/:id/caught-up`. Tests for each row of the state table,
   undo within and after 10 s, and that every retry gives the same answer.
5. **Deleting**: `DELETE /bubbles/:id`, `restore`, `GET /recently-deleted`, `DELETE /recently-deleted/bubbles/:id`,
   every read hiding deleted promises, and the pg-boss job (hourly) wiping what is 30 days old. Tests: hidden from
   Today, restored, wiped on day 31 and not day 30, stars unchanged by a delete.
6. **`GET /coming-up`**: everything ahead in one answer. Tests: the 14 days start tomorrow, months hold only what's
   after them, no nudges, no deleted promises, no one else's, order within a day.

F2 follow-up, by the friends session (its code): friends soft delete, restore, "Bring back your history?" on re-add.
It merges before step 8, so no promise made on the phone is lost to a friend's hard delete.

## iOS (`apps/ios`)

7. **NudgeUI first, for your approval**: the person chip with several friends ("Sam & Priya", "Sam +2", the 2026-12-06
   chip rule) and the What field with its counter and "Remove the name". Previews, screenshots, the Components page.
8. **The promise card** (`Promises/PromiseSheet.swift`): new and edit in one sheet, several friends or Just you, the
   month calendar listing what's on each day, the "Add Sam to it?" merge, the move sheet's bonus line, "Make it a
   reminder instead" with its "coming soon" pill.
9. **Answering sheets**: "I can't make it", Call it off, "Sam cancelled" then "I went anyway" / "Pick a new day with
   Sam", "Still want to…?", the same sheets for a promise to yourself; the Undo toast for move, call-off and done,
   gone after 6 s (a test with a fake clock).
10. **"We caught up"** in the friend menu: pick what you did, "Anything to remember about Leo?".
11. **Coming up tab** (`ComingUp/`): loaded with Friends in the background, in parallel, when Today loads; filter
    chips, days, month lines, search, the empty state, keep early from a row's card.
12. **Recently deleted** in Settings: restore and Delete now; delete from a promise's card before its day.
13. **A failed save rolls back**: one helper retries twice quietly, then puts the screen back with "Couldn't save ·
    Try again". Tests with a fake server that fails, then succeeds on Try again.

## Order and size

Steps 1 to 6 stack on the server; 7 goes up in parallel (it waits on your approval, not the server); 8 to 13 stack on
6 and 7. One PR per step. Step 4 or 9 is the likeliest to near 400 lines: it splits (keep and undo vs. call-off and
make-up), never squeezed.

## Checks for every PR

- `/code-review` before asking you, with what it found in the PR.
- Screenshots from the phone for 8 to 13, next to their frames.

## New dependencies

None.
