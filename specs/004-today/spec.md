# 004 Today (F3): spec

Status: DECIDED by the founder (2026-12-06; "Decided" below). The behaviour comes from `nudge-rebuild-spec.md` F3
(Q22 d, Q24, Q25); this file only adds what building needs. Frames:
`UpNext/default`, `UpNext/many`, `UpNext/other-day`, `UpNext/people-open`, `UpNext/empty`, `UpNext/all-clear`.

## What you can do when F3 is done

1. Open Nudge → Today shows today's bubbles from the server, most important biggest and first, the rest by what it
   costs to leave them. More than fit (five or more, or fewer with long words) scroll sideways, with the next one
   peeking in.
2. The day strip shows today's card (its friends' photo circles and "done / total"; it never changes colour, even after 6 pm, Q23 c) and
   the next 6 days with who's on them (photo circles: their contact photo, or initials). Tapping a day, or swiping 180 pt, shows that day's promises, already loaded.
3. Tapping today's card opens "Today's people": each friend, their bubbles, open ones first.
4. When the last bubble that counts today is done, the all-clear moment fills the screen, once a day at most. A
   just-in-time nudge still open floats on, and doing it later doesn't play the moment again. With nothing left on the
   board, it stays clean, with no words, until 3 AM.
   A new bubble for today ends it (main spec, Today): the board shows the new bubble, it counts in today's card and
   Today's people like any other, and the moment doesn't play again that day.

F3 reads bubbles; it makes none. Promises are made in F4, Nudge's nudges in F5, and the answers (did it, promise,
skip) come with hold and drop in F6. Until then, a staging-only "Fill Today with samples" row in Settings adds seven
sample bubbles for your first friends (decision G; never on production).

## The tables

They follow the shared-bubbles model decided on 2026-12-04 (PR #72): a bubble has a **list of its members** from v1
(in v1, just you), each member's answer is their own, and deleting your account removes only you. A bubble with
friends who aren't on Nudge is yours alone; their joining Nudge later changes nothing; sharing is a manual invite
(v1.1). Each feature adds its own columns (`specs/data-model.md`).

**`bubbles`**: the thing itself.

| Column | Type | Why |
|---|---|---|
| `id` | uuid, made by the database | As `friends.id` (`uuidv7()` needs Postgres 18; staging runs 17). |
| `kind` | `nudge` or `promise` | Answering a nudge with Promise changes this, so its history stays in one place. |
| `nudge_type` | `rhythm`, `just_in_time`, `birthday`, or empty | Required for a nudge. Kept when a nudge becomes a promise. |
| `text` | text, 1 to 40 characters as a person counts them (an emoji is one; PR #127) | The bubble's title ("Basketball"); three lines at most on screen. Nudge's own titles never name the friend, since the chip shows who; your own words stay as you wrote them (F4, F5). |
| `details` | text, up to 2,000 characters, empty by default | Shown on the details sheet. |
| `counts_as` | `text`, `call`, `think_of_them`, `play`, `give`, `help`, `meet_up` | Sets its stars (F7). |
| `day` | date, or empty | Your local date. Required for a promise; a nudge's day is when it's about ("offer day"). |
| `time` | clock time, or empty | "6 PM" stays 6 PM wherever you are (F1 decision 2). |
| `created_at`, `updated_at` | timestamps | Every table, by the database (F2's `set_updated_at` trigger). |

Not yet, each with its feature: place and first day (F4), made by and plan state (F4; v1.1 for sharing), source and
the regular it came from (F5, F12), the v1.1 columns in #72.

**`bubble_members`**: who is in a bubble, and each member's answer (decision A: "member", not "person").

| Column | Type | Why |
|---|---|---|
| `id` | uuid | v1.1 adds people who aren't on Nudge, so the key can't be (bubble, user). |
| `bubble_id` | → `bubbles.id`, cascade | |
| `user_id` | → `users.id`, cascade | Deleting your account deletes your rows. One row per person per bubble. |
| `friend_id` | → `friends.id`, cascade | Which of **your** friends it's for; the database checks it's yours, and requires it (B). |
| `state` | `open`, `done`, `skipped`, `missed`, `friend_cancelled`, `expired`; `open` to start | Your answer. |
| `done_on` | date, or empty | Your local date it was done, set exactly when `state` is `done`. It can differ from `day` (done early). |
| `created_at`, `updated_at` | timestamps | |

- **A bubble goes when its last person goes** (#72), by a database trigger, so deleting a friend or an account never
  leaves a bubble with nobody in it.
- **The 40 characters** are counted by the API, as a person counts them (`src/rules/title.ts`). Postgres can't count
  that way, so its check is a backstop of 160 code points (an emoji can be several). A title is therefore at most 40
  characters **and** at most 160 code points; only a long run of family or flag emoji reaches the second limit. The API
  refuses either, so the database never answers with an error.
- **Indexes:** `bubble_members (user_id, state)` for Today, `(friend_id)` and `(bubble_id, user_id)` unique. Every
  foreign key leads an index; the schema test from F2 checks it, and the timestamps and trigger, on every table.

## The API

`GET /v1/today` answers today and the next 6 days in one go (decision E), so moving between days needs no request.
404 before your account exists (`PUT /v1/me`). Days after these 7 belong to Coming up; splitting the answer is a later
optimisation if it ever grows too big.

It answers `{ hasFriends, days: [Day ×7] }`, today first:

- `hasFriends` tells "add your first friend" (`UpNext/empty`) from a quiet day with friends. The first says "Add a friend
  and Nudge tells you when it's time to catch up. Your first friend gives you 100 stars." The second sentence shows only
  at 0 stars: anyone who has had the 100 (`specs/008-stars-streak`, "100 to start") has at least that many.
  When these words and "Add a friend" don't fit above the bottom bar, they scroll, and the scroll bar flashes as Today
  opens. At the accessibility text sizes the day strip scrolls with them. The header never moves.
- A day is `{ date, name ("Wed"), bubbles, friends: [{ id, name, contactId?, count }], done, total }`. `bubbles` is that day's
  open bubbles **in order** (rules below), then, on today only, what you did today (by `done_on`), for "done / total"
  and Today's people. The app places the open ones as given and never sorts. `friends`, `done` and `total` are the
  strip's. An open just-in-time nudge is in `bubbles` and `friends` but not in `total`; done, it's in both `done` and
  `total`, so 0 / 2 becomes 1 / 3. `contactId` is the friend's iPhone contact, left out when they have none: the phone reads its photo from
  Contacts (never uploaded, specs/003-friends "Names and contact photo") for the chip and the strip.
- A bubble reads `{ id, kind, nudgeType, text, details, countsAs, stars, day, time, state, label, line, friend }`,
  where `friend` is `{ id, name, contactId? }`, never null (B). `stars` is its kind's stars (text 5, call 20, think of them 10, play 20, give 20, help 40, meet up 40) (F7's limits and Kept your word come later). `label` and `line` are words made on the server in your time zone
  (decision D). What Today's bubbles say is in "The words on a bubble" below.
- The header's pill always shows the stars, and the streak beside them once there's one (decision F). It opens the streak
  and stars page either way (`specs/008-stars-streak`, item 7).
- Nudge's day ends at 3 AM, so Today loads again at 3 AM, with an empty Today moving its date on then too. From midnight
  to 3 AM today's card says "Tonight" where its date was, and a friend due that day says "Due tonight" on the bubble and
  its sheet (agreed 2026-12-26). Before midnight it's "Due today". A promise's words stay as they are.

## The words on a bubble (approved by the founder, 2026-12-26)

Board "Today's bubbles, at their longest", phone 2, in `nudge-explore-social.pen`. Clear glass for every kind: no ring
and no tint. Everything inside starts at one left edge, 12 pt or more from the glass.

| Bubble | Small line | Title | Under it | Stars |
|---|---|---|---|---|
| Catch-up, on the due day | Due today | Catch up | Nudge's suggestion, with the small Nudge beside it, or your own words without it | up to 40 |
| Catch-up, late | 1 day late | Catch up | The same | up to 40 |
| Promise, today | Promise · Today, 7 PM ("Promise · Today" with no time) | What you promised | | what it earns |
| Promise, missed | 1 day late | What you promised | | what it earns |
| Just-in-time nudge | from (the small Nudge) · optional | What Nudge says | | what it earns |

- Due and late are in maroon. The kind stamp is on promises and birthdays only.
- **The longest words:** a title and Nudge's line are 40 characters at most: a title takes up to three lines, Nudge's
  line two. A name too long for its chip is cut ("Christopher-J…"), and the bubble's sheet shows it in full.
- A catch-up still open after you let go of a promise isn't due or late, so it has no small line.
- **When they don't fit:** the bubble grows with its words, from about 200 pt across to about 250. Bubbles that don't
  all fit on the board scroll sideways, as five or more do.

## How a bubble looks (approved by the founder, 2026-12-06; the words, stamps and sizes above are newer)

Board "Exploring · a promise to yourself" (DECIDED) in `nudge-explore-social.pen`. It changes the approved Bubble, in
its own NudgeUI pull request.

- **The person chip comes first**, then the label, title and line: a 20 pt photo circle and the short name (DM Sans
  12.5 bold; "Sam", or "Sam K." when two friends share a first name, which comes with F2's names, #137) on a white pill (corner radius 12, padding 2 / 8 / 2 / 2, a 1 pt stroke of #1C2742 at 10%). The
  circle shows their contact photo, or initials on a grey gradient when there's none. No face
  on the bubble's edge.
- **The kind stamp** sits on the edge, its centre on the circle at 45° top right, half over the edge: the maroon
  handshake for a promise, the blue calendar clock for a just-in-time nudge, the blue repeat for rhythm (the gold gift
  for a birthday, unchanged).
- **Sized to its words**, at least 20 pt between the text and the edge; bubbles stay scattered, never in a row along
  the bottom.
- **The day strip** shows small photo circles (contact photo, or initials) for who is on each day.

**Which bubbles are on a day's board** (yours, `open`):
- Today: promises whose day is today, and every open nudge from Nudge, whatever its day, because a nudge floats on Today
  from the moment it exists (spec F5). A promise for a later day is only in the strip.
- A later day: the promises for that day. (F6 adds a rhythm nudge sent there with Not today.)
- A friend you're taking a break from has no nudges on the board; promises you made with them stay (F2).
- Until settling exists (F7), nothing moves when the day ends (3 AM): a promise from an earlier day is on no board, and an open
  nudge stays on Today. F7 moves past days into the check-in.

**The order** (Q22 d, a rule module with a 20-fixture test; the same data always gives the same order):
1. Your promises for the day shown (on a later day, the only rank). 2. Birthdays (and, with friend links, what a person sent you). 3. Rhythm nudges due today or
overdue. 4. Nudge's other nudges, rhythm nudges not yet due included. 5. Anything that costs nothing to leave (none in
v1). Within a rank: a time before no time (decision C), earliest time first (a part of the day counts as its reminder's
time: 9 AM, 1 PM or 5 PM), then longest waiting (`created_at`), then
the id.

Someone else's bubble never appears; the two-account test checks B's board never holds A's bubbles.

## Decided (founder, 2026-12-06)

- **A.** Tables as above: a bubble has a list of members; each member's done is their own; deleting your account
  removes only you. Named `bubble_members` ("bubble person" was confusing; #72 matches).
- **B.** Every bubble has a friend: there are no promises to yourself (Tim, 2026-12-22, replacing Q39).
- **C.** Within a rank, a bubble with a time goes first.
- **D.** The server writes the label and line ("the backend should hold all that text"). Nudge's own titles never
  name the friend; the chip shows who. Your own words stay as written (F4 offers "Remove the name").
- **E.** All 7 days in one answer, with the strip; no `?date=`. Days beyond these 7 belong to Coming up.
- **F.** Show the stars, and the streak once there's one, in one glass pill (main spec F7; Tim, 2026-12-23).
- **G.** The staging-only samples button.
- **H.** Today's card never changes colour after 6 pm (Q23 c: "I don't think the Today card should turn any color").

## Acceptance criteria

- The order rule test: 20 fixtures, each loaded twice, identical order (test).
- Two accounts: none of B's 7 days shows A's bubbles (test).
- Deleting a friend deletes their bubbles; deleting an account leaves no bubble with nobody in it (test).
- Today holds 60 fps with 10 bubbles on an iPhone 15, release build (Instruments, by hand).
- Your iPhone: Today matches `UpNext/default` and `UpNext/many` with staging samples (screenshots).

## Later
- The tab names in the bottom bar are cut at the largest text sizes ("Com…").
- The header chips (F7), hold and drop (F6), the check-in and settling (F7), Today's people's actions (F6).
- **Today never goes backwards** (F1, decision 2): after flying west across midnight Today shows the earlier date's
  board again. In F3 nothing about a day is ever finished (no check-in, no settling), so that only shows the same
  promises again; F7, which finishes days, keeps the newer date (CodeRabbit on #106).
- **For F7: chips that update at once.** `POST /bubbles/:id/done` answers with the new star total and streak. The done
  animation shows "+40" at once from the bubble's own stars, and the chip takes the server's number when it arrives.
  Stars are a ledger of insert-only rows, so quick earnings can't be lost; one star row per person per bubble, so a
  double tap can't award twice; spending (later) checks the balance inside a locked transaction; the app ignores an
  older answer that arrives after a newer one.
- **For F4 and F6: an action that fails to save is undone on screen.** The app retries it quietly a couple of times;
  if it still fails, it rolls back on screen (the bubble returns to its place, the stars and streak go back) and
  shows the pill "Couldn't save · Try again". Founder: "show a pill error and show reverse, like the action. It should
  undo the action. The bubble should come back, and it should say 'Try again'". Since 2026-12-29 that's
  only for what needs a connection; everything else waits on the phone and is sent later (`specs/020-offline`).
- The phone's time zone sent with `GET /v1/today` itself, so the board never depends on the last `PUT /v1/me` having
  landed (a lost reply, a failed send while travelling). Until then, Today reloads after a send in the zone the
  server is known to have (CodeRabbit on #114 and #115).
