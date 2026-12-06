# 003 Friends and rhythm (F2): spec

Status: DRAFT for the founder's input (2026-12-06). **The tables and the API below are proposals; nothing is built
until the founder picks.** The behaviour comes from `nudge-rebuild-spec.md` F2; this file only adds what building needs.

## What you can do when F2 is done

1. Friends tab → search ends with "Add … as a friend" → name → "How close are you?" (Inner circle, Close friends,
   Good friends, Keeping in touch) → the rhythm shows under it, already set (every week, 2 weeks, month, 3 months),
   changeable to any rhythm or None → optional birthday → the friend is in the list at once.
2. The list opens on "Who needs you": Needs you, This week, Everyone else, each row with pips and one status line.
3. Holding a row opens its menu: change closeness, change rhythm, edit, delete. ("We caught up" needs bubbles, so it
   comes with F4.)

## Proposal 1: the tables (for your input)

**`friends`**: one row per friend you keep up with.

| Column | Type | Why |
|---|---|---|
| `id` | uuid, made by the database | See question A. |
| `user_id` | uuid → `users.id`, `ON DELETE CASCADE` | Deleting your account deletes your friends. |
| `name` | text, 1 to 60 characters | Only thing needed to add a friend. Two friends may share a name. |
| `layer` | `inner`, `close`, `good`, `in_touch` | How close. See question B. |
| `rhythm_days` | whole number 1 to 365, or empty | Empty means rhythm None. See question C. |
| `last_caught_up_on` | date, or empty | Your local date. Empty until the first catch-up (F4). |
| `pips` | 1 to 5 | Current pips; F7 owns the rules. See question D. |
| `birthday_month`, `birthday_day` | 1 to 12, 1 to 31, both or neither | See question E. |
| `birthday_year` | optional | Only to say how old they turn. |
| `created_at`, `updated_at` | timestamps | |

Not yet (each comes with its feature): contact photo (question F), contact handle, birthday nudges on or off (F5b),
nudges a day and paused (F5).

**`pip_changes`**: append-only history; F2 writes only the first row, "new friend". Columns: `id`, `user_id`,
`friend_id` (cascade), `from_pips` (empty for a new friend), `to_pips`, `reason` (`new_friend` now; F7 adds the rest),
`at`. Nothing ever edits or deletes a row, except deleting the friend or the account.

## Proposal 2: the API (for your input)

All under `/v1`, signed in, and only your own friends: someone else's friend id is 404, never 403 (a two-account test
for every route).

| Call | Body | Answers |
|---|---|---|
| `GET /friends` | | 200 `{ groups: [{ group, friends: [...] }] }` in "Who needs you" order. See question G. |
| `POST /friends` | `{ name, layer, rhythmDays (or null), birthday? }` | 201 the friend. 400 for a bad name, layer or date. |
| `GET /friends/:id` | | 200 the friend, or 404. |
| `PATCH /friends/:id` | any of `name`, `layer`, `rhythmDays`, `birthday` | 200 the friend. Only the fields sent change. Changing the layer never changes the rhythm. |
| `DELETE /friends/:id` | | 204. See question H. |

A friend reads: `{ id, name, layer, rhythmDays, birthday: { month, day, year } | null, pips, lastCaughtUpOn, status }`.
`status` is the row's one line ("Overdue 3 days", "Due Thu", "Caught up Mon"), worked out on the server.

## Questions for the founder

- **A. Friend ids.** (1, recommended) Plain UUIDs, the same as `users.id`. (2) Readable ids like `fr_01JC…`, which
  show what kind of thing an id is in logs, at the cost of a little code.
- **B. The layer column.** (1, recommended) Text with a check of the four words: adding a fifth layer later is one
  migration line. (2) A Postgres enum type: stricter, but changing it later is more awkward.
- **C. Rhythm.** (1, recommended) Any number of days, 1 to 365, with the four layer defaults (7, 14, 30, 90) as quick
  picks. (2) Only a fixed list (weekly, 2 weeks, monthly, 3 months, 6 months), simpler to show, but "every 10 days" is
  impossible.
- **D. Starting pips** for a new friend: 3 of 5 (recommended: room both ways), or 5, or by layer?
- **E. Birthday.** (1, recommended) Month, day and optional year as three small columns, so a birthday without a year
  is natural. (2) One date column with a made-up year for "no year", which every query has to remember.
- **F. Contact photo.** (1, recommended) Not in F2: friends show as ghosts with initials, as drawn; photos come
  later with their own storage decision. (2) In F2: needs somewhere to keep images (Supabase Storage), a bigger change.
- **G. List order.** (1, recommended) The server groups and orders the list, like Today, so the rules live in one
  place with tests. (2) The app sorts: fewer server rules, but the order logic would exist twice later.
- **H. Deleting a friend.** (1, recommended) Hard delete with everything of theirs (bubbles, pips history), after a
  confirmation that says so. (2) Archive: hidden but kept, can be restored; every query then skips archived friends.

## Later
- Contact photo and handle; birthday nudges switch (F5b); nudges a day and pause (F5); "We caught up" (F4).
