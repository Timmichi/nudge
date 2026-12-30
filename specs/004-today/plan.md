# 004 Today (F3): plan

Status: DECIDED (2026-12-06). How `spec.md` gets built, for today's users only (CLAUDE.md, "Build for now").

## API (`apps/api`)

- **Migration `0005_bubbles`**: `bubbles` and `bubble_members` as in the spec. Every limit is also a CHECK (kinds,
  states, text lengths, a nudge has a nudge type, a promise has a day, `done_on` set exactly when `done`), so a bug in
  the API can't save what the API would refuse.
  - **Your own friend only:** `friends` gains a unique `(id, user_id)`, and `bubble_members (friend_id, user_id)`
    references it, so a row can never point at someone else's friend. `friend_id` may be empty: a promise to yourself
    (decision B).
  - **The last person out takes the bubble:** an `AFTER DELETE` trigger on `bubble_members` deletes the bubble when no
    rows are left. Deleting a friend or an account cascades to the rows and the trigger tidies the bubbles.
  - `set_updated_at` triggers on both tables; F2's schema test then covers them.
- **`src/rules/today.ts`** (no database): which bubbles are on a day's board and their order, from plain values and
  your local date. Their words (`label`, `line`) are `src/rules/words.ts`; stars per kind, and a flat 5 for a promise to yourself (decision B), `src/rules/stars.ts`.
  - The 20 order fixtures: each a small board written out by hand with the expected order from the spec, run twice
    and shuffled, so the order never depends on how the database returned the rows.
- **`src/modules/today/`**: the store (one query for your open bubbles, nudges and promises alike, and everything
  done today, from which all 7 days are built, so today's card counts a nudge done at 9 AM too; one for whether you
  have friends) and `GET /v1/today`. Your time zone from `users`; 404 before `PUT /v1/me`, as F2 does.
  - **Two accounts:** none of B's 7 days shows A's bubbles.
  - The route goes into `openapi.json`, and the Swift client is regenerated.
- **Staging samples** (decision G): `POST /v1/debug/sample-today`, signed in, registered when `APP_ENV` is `staging` or
  `local` (the Mac), never production.
  It replaces your open sample bubbles with seven new ones for your first three friends and you: a promise to yourself
  at 7 AM ("Go for a run"), a promise at 6 PM, a birthday, a rhythm nudge due today, one due in 3 days, a just-in-time
  nudge, and a promise in 2 days (for the strip). No title holds a name; the chip shows who. With no friends, it
  answers 409 `add_a_friend_first`. Samples are marked by their `details`, so
  making them again replaces them and nothing new is stored to mark them.

## iOS (`apps/ios`)

- **`TodayScreen`**: loads `GET /v1/today` after each time-zone send (on open and on coming to the front), when
  Settings closes, when the date changes and at 6 pm (the words change then); all 7 days come at once, so changing day loads nothing. The board keeps
  the last answer while a new one loads. A failure shows "Couldn't reach Nudge" with Try again, like
  `UpNext/empty`.
- **`TodayView`** takes the server's open bubbles in the order given (`TodayOrder` goes; the server owns the order;
  done ones count toward done / total but never go back on the board) and maps each to NudgeUI's `Bubble` (kind and nudge type to the stamp, `label`, `line`, `stars`, the friend's chip with
  initials and short name, or no chip for a promise to yourself). No friends and nothing on any of the 7 days: `UpNext/empty` (a promise to yourself still shows with no friends). Friends but nothing open: today shows a clean board with no words (2026-12-29); a later day shows
  just its name and nothing on it ("All clear" is only ever about today).
- **The strip** from each day's `friends`: today's card with their photo circles (initials for now) and `done / total`,
  the next 6 days as pills. Every day is already loaded.
- **Header chips** show, reading 0 until F7 (decision F); today's card keeps its colour all day (decision H).
- **Staging only:** a "Fill Today with samples" row in Settings (decision G).
- **Bubble's new look** (approved 2026-12-06, spec "How a bubble looks"): the chip, the stamp at 45° and the size from
  the words, in NudgeUI in its own pull request with the gallery's previews and screenshots.
- **Tests:** a fake-server test that the board shows bubbles in the server's order and the strip's counts.

## Later (in tasks, after the drafts are read)

- The 5-or-more scroll with the peeking bubble and the "6 more" hint (`UpNext/many`), Today's people
  (`UpNext/people-open`), the swipe between days, the all-clear moment with its haptic, Reduce Motion. Each is its own
  pull request with screenshots.
- StrykerJS mutation reports come with F7, whose rules (the day, streak, star limits, pips) are the ones section 9
  names; F3 adds fast-check for the order.

## New dependencies

`fast-check` (dev only), for the order's property test (spec section 9).
