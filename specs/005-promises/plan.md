# 005 Promises and Coming up (F4): plan

Status: DRAFT, waiting on the founder's answers in `spec.md`. Written for the recommended answers; a different answer
changes the step it names. Built as small stacked PRs (`gh stack`), at most 400 hand-written lines each (generated
OpenAPI and Swift client not counted), on top of F3's bubble tables and `GET /v1/today`.

## API (`apps/api`)

1. **Migration `0006_promises`** (Proposal 1): the new `bubbles` columns, `text` at most 40, `friend_id` optional,
   `called_off` in the state list, every rule as a CHECK. Rows already there (staging samples) get `promised_on` and
   `first_day` from their `day`, so the new checks hold. Tests: a promise without `first_day` is refused, a place on a
   Text promise is refused, a promise to yourself saves, the schema test passes.
2. **`src/rules/promises.ts`** (no database): what can change before and on its day, the Kept your word rule, stars
   with half stars rounding up (5 for a promise to yourself), and which call-offs break. Each case from the spec as a
   unit test; dates checked in a time zone ahead of and behind UTC with fast-check.
3. **`src/modules/promises/`, making and changing**: `POST /bubbles` (the app's id, a retry answers 200),
   `PATCH /bubbles/:id` (`remove: [...]`, locks on its day), `POST /bubbles/:id/promise`. Two-account test per route.
   OpenAPI and the Swift client regenerated.
4. **Answering**: `done` (with `friends.last_caught_up_on` in the same transaction), `call-off` with its midnight
   guard, `friend-cancelled`, `new-day`. Tests for each state move in the spec's table, and that every retry gives
   the same answer.
5. **`GET /coming-up?filter=`** (question E, B): everything ahead in one answer, days then months. Tests: the 14 days
   start tomorrow, months count only what's after them, nudges and other people's promises never appear, order
   within a day.

## iOS (`apps/ios`)

6. **NudgeUI first, for your approval** (CLAUDE.md, UI components): the person chip on the bubble (contact photo and
   `shortName`, none for a promise to yourself) and the What field with its counter and "Remove the name". Each with
   previews of every state, screenshots and the board's Components page. Chip and NudgeSheet are reused as they are.
7. **The promise card** (`Promises/PromiseSheet.swift`): new and edit in one sheet, the day on a month calendar, time,
   Counts as, place for Help and Meet up, "Just you". A move asks first and its toast names the lost bonus.
8. **Call it off and "I can't make it"**: the sheet with Keep the promise, Call it off, "Sam cancelled"; then "Still
   want to…?" with Pick a new day (`Sheet/pick-a-new-day`) and Skip. Remind me waits for F11 (question G).
9. **Coming up tab** (`ComingUp/`): the filter chips, days, month lines opened in place, search on the phone, tap a
   row to open its card, the empty state ("Nothing coming up…"). Keep early from a row's card.
10. **A failed save rolls back**: one helper the screens share retries twice quietly, then puts the screen back and
    shows "Couldn't save · Try again". Tests with a fake server that fails, then succeeds on Try again.

## Order and size

Steps 1 to 5 stack on the server; 6 goes up in parallel (it waits on your approval, not on the server); 7 to 10 stack
on 5 and 6. Each step is one PR with its own tests. Step 3 or 9 is the one most likely to near 400 lines: if it does,
it splits (making vs. editing; the list vs. search), never squeezed.

## Checks for every PR

- `/code-review` before asking you, with what it found in the PR.
- Screenshots from the phone for 7 to 10, next to their frames.

## New dependencies

None.
