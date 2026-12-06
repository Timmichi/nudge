# 003 Friends and rhythm (F2): spec

Status: DRAFT for the founder's input (2026-12-06). The tables and API below follow the founder's answers so far
(closeness is a question, not a column; tags later, with history); questions still open are at the end. The behaviour
comes from `nudge-rebuild-spec.md` F2; this file only adds what building needs.

## What you can do when F2 is done

1. Friends tab → search ends with "Add … as a friend" → name → "How close are you?" (Inner circle, Close friends,
   Good friends, Keeping in touch) → the rhythm shows under it, already set (every week, 2 weeks, month, 3 months),
   changeable to any rhythm or None → optional birthday → the friend is in the list at once.
2. The list opens on "Who needs you": Needs you, This week, Everyone else, each row with pips and one status line.
3. Holding a row opens its menu: change rhythm, edit, delete. ("We caught up" needs bubbles, so it comes with F4.)

**Closeness is a question, not a column** (decision 2026-12-06): "How close are you?" is easier to answer than "how
many days?", so the app asks it and fills in the rhythm (7, 14, 30 or 90 days). The server stores only the rhythm,
because nothing else would use the answer. If a later feature needs closeness, it adds the column then.

## The tables

**`friends`**: one row per friend you keep up with.

| Column | Type | Why |
|---|---|---|
| `id` | uuid, made by the database | Same kind of id as `users.id` (question A). |
| `user_id` | uuid → `users.id`, `ON DELETE CASCADE` | Deleting your account deletes your friends. |
| `name` | text, 1 to 60 characters | Only thing needed to add a friend. Two friends may share a name. |
| `rhythm_days` | whole number 1 to 365, or empty | Empty means rhythm None: never overdue. See question C. |
| `last_caught_up_on` | date, or empty | Your local date. Empty until the first catch-up (F4). |
| `pips` | 1 to 5, starts at 3 | Current pips (Q34: room both ways); F7 owns the rules. |
| `birthday_month`, `birthday_day` | 1 to 12, 1 to 31, both or neither | See question E. |
| `birthday_year` | optional | Only to say how old they turn. |
| `created_at`, `updated_at` | timestamps | |

Not yet (each comes with its feature): contact photo (question F), contact handle, tags (below), birthday nudges on
or off (F5b), nudges a day and paused (F5).

**`pip_changes`**: append-only pips history, owned by the rules engine; F2 writes only the first row, "new friend".
Columns: `id`, `user_id`, `friend_id` (cascade), `from_pips` (empty for a new friend), `to_pips`, `reason`
(`new_friend` now; F7 adds the rest), `at`.

**`friend_changes`**: append-only history of what you changed by hand, so an edit never erases the story. Columns:
`id`, `user_id`, `friend_id` (cascade), `kind` (`rhythm` now; `tag_added` and `tag_removed` come with tags),
`from_value` and `to_value` (text, empty for None), `at`. Written in the same transaction as the change. A name or
birthday fix is a correction, not a change in the relationship, so it isn't logged.

Neither history table is ever edited; rows go only with the friend or the account.

**Indexes:** `friends (user_id)`, and `(friend_id, at)` on both history tables. Every query starts from "my friends"
or "this friend's history"; inside one person's few hundred rows, any other filter is instant without one.

## The API

All under `/v1`, signed in, and only your own friends: someone else's friend id is 404, never 403 (a two-account test
for every route).

| Call | Body | Answers |
|---|---|---|
| `GET /friends` | | 200 `{ groups: [{ group, friends: [...] }] }` in "Who needs you" order. See question G. |
| `POST /friends` | `{ name, rhythmDays (or null), birthday? }` | 201 the friend. 400 for a bad name, rhythm or date. |
| `GET /friends/:id` | | 200 the friend, or 404. |
| `PATCH /friends/:id` | any of `name`, `rhythmDays`, `birthday` | 200 the friend. Only the fields sent change. |
| `DELETE /friends/:id` | | 204, and everything of theirs goes with them. See question H. |

A friend reads: `{ id, name, rhythmDays, birthday: { month, day, year } | null, pips, lastCaughtUpOn, status }`.
`status` is the row's one line in the spec's on-screen words ("Rhythm 3 days overdue", "Rhythm due today", "Rhythm due
tonight" from 6 pm, "Rhythm due Fri", "Rhythm due Dec 16", "Caught up Dec 3", "No rhythm"), worked out on the server in
your time zone. A rhythm counts from the last catch-up, or from the day you added them until the first one. Groups, as
in nudge-rebuild-spec F2: Needs you (overdue, longest first, then due today), This week (due in the next 7 days,
soonest first), Everyone else (longest since caught up first); ties go by name. Every route needs your account (PUT
/v1/me), for your time zone: without it, 404.

## Friend history

A friend's page shows how the relationship moved, built from rows that already keep their dates, never copied: bubbles
done, promises kept, broken or called off (F4), note lines tagged to the friend (F8), `pip_changes` (F7) and
`friend_changes`. F2 builds only the tables; the history screen comes once there's something to show.

Broken promises show; nudges you skipped or let pass don't, because they were only suggestions (decision 2026-12-06,
as in `nudge-rebuild-spec.md` F13). In v1.1 a shared bubble a person sent you and you declined is that person's answer
(`bubble_person`), not a skipped suggestion, so it shows.

## PROPOSAL: taking a break from a friend (not built; its own PR once the founder confirms)

The founder (2026-12-06): "It shouldn't be a delete... more like an archive or a hide feature... not give nudges for
that person and not penalize you... keep all the settings... that person just goes to the bottom... like an expand
button." Picks below are the recommendation; the two open questions are at the end.

- **One action**, "Take a break", in the friend's ⋯ menu. It replaces F5's "Pause nudges for that friend", so there is
  one pause, not two. Everything about the friend (rhythm, birthday, history) is kept.
- **While on a break:** no nudges and no rhythm nudges; the rhythm clock stops, so the friend is never overdue; pips
  are frozen; birthday nudges are off. Promises already made with them stay, because you made them: the break sheet
  lists them, and each can be called off from there.
- **Length:** 2 weeks, a month, 3 months, or "Until I'm ready". When it ends, the friend comes back quietly and the
  rhythm counts again from that day, so they're not overdue the moment it ends.
- **Friends list:** a folded "Taking a break (2)" section at the bottom, closed by default.
- **Private:** in v1.1 a linked friend never sees it.
- **Schema:** two columns on `friends`, `break_started_on` and `break_until` (dates, or empty; `break_until` empty with
  `break_started_on` set is "Until I'm ready"). Starting and ending a break write `friend_changes` rows
  (`break_started`, `break_ended`), so the history shows it.
- Separate from Q37 (pausing the whole app), which stays open.
- **Open for the founder:** (1) the name: "Take a break", "Give space" or "Pause"; (2) whether birthday nudges should
  still come during a break.

## Questions for the founder

- **A. Friend ids.** (1, recommended) Plain UUIDs, the same as `users.id`. (2) Readable ids like `fr_01JC…`.
- **C. Rhythm.** (1, recommended) Any number of days, 1 to 365, with 7, 14, 30 and 90 as the quick picks. (2) Only a
  fixed list, which can't do "every 10 days".
- **E. Birthday.** (1, recommended) Month, day and optional year as three columns. (2) One date with a made-up year.
- **F. Contact photo.** (1, recommended) Not in F2: friends show as ghosts with initials, as drawn. (2) In F2, with
  Supabase Storage.
- **G. List order.** (1, recommended) The server groups and orders the list, so the rules live in one tested place.
  (2) The app sorts.
- **H. Deleting a friend.** (1, recommended) Hard delete with their history, after a confirmation that says so.
  (2) Archive: hidden but kept, and every query skips archived friends.

## Later: tags

- Where you know someone from, not how close: presets Family, Work, College, School, Neighbour, Online, plus your own;
  a friend can have several, one tap each.
- `friend_tags` (`friend_id`, `tag`, `added_at`); adding or removing one writes a `friend_changes` row, so the history
  shows "Work → also Close to home".
- The list never splits by tag, so everyone is seen as a person first; filtering by a tag is on request only.
- Nudge can use a tag to suggest stepping outside that setting ("Dinner with Sam, not at the office").
- Nudge suggesting a tag change from the history ("You've met Sam outside work 4 times; still just Work?") is a new
  AI job, so it needs its own decision on what is sent to the AI (v1.1).

## Later
- Contact photo and handle; birthday nudges switch (F5b); nudges a day and pause (F5); "We caught up" (F4); the
  friend history screen.
- Pips in the list order (F7, when pips can first change): anyone at 1 or 2 pips joins Needs you, and Everyone else
  puts fewest pips first.
