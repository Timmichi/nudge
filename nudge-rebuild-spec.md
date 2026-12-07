# Nudge rebuild: spec

Status: phase 1, the skeleton (`specs/001-skeleton/spec.md`), closed on 2026-12-03, except the rollback rehearsal, which is deferred. Phase 2 starts with F1. The questions still open are listed in section 13. Carried over from phase 0: the onboarding cards are drawn before the onboarding feature, and the two new motions (the slide to tomorrow, and the rhythm line half a second after the done pill) are tuned on the prototype during phase 2.
Why things were decided: `docs/history.md` (the decision log and answered questions). A new decision gets a row at the end of that decision log, with the founder's words, and its rule is written into this file.
Final screens: `nudge-v1-final.pen` (one frame per screen, tagged FINAL, V1.1 or REFERENCE, every screen redrawn to one set of rules, with the rules every screen follows at the top). Sources: the redesign board (`nudge-ux-rethink.pen`, sections 20 to 37, kept as history), the field guide "Building a production app with AI in 2026", and a read of `nudge-ai` at `origin/main` (45ea8df4, 2026-11-23).

This is the top-level spec: scope, stack, data, guardrails, build order. Each feature in section 8 later gets its own short spec (30 to 60 lines) in `specs/NNN-name/` before it is built. This file stays the source of truth; if building proves it wrong, this file changes first.

---

## 1. Why rebuild

What the current repo looks like after 20 days (2026-11-04 to 2026-11-23):

| Measure | Now |
|---|---|
| Commits on main | 712 (PR numbers reach #734) |
| Database | 41 models, 72 migrations |
| Backend | 26 route files, about 95 service files |
| Surfaces | iOS app, web app, Mac helper, landing site, avatar worker, bubble site |
| Swift | 328 files in the app, 46 in the helper |
| Tracked files | 8,229, of which about 6,400 are images |
| Local checkout | 129 worktrees, 1,451 branch refs, 574 commits behind main |
| Main branch | 20 "post-merge fail, main may be red, fix forward" alerts on Nov 20 to 21 |
| Incidents | UI tests wrote into the founder's real database (Nov 5); a builder printed session tokens into a transcript (Nov 6) |

Causes, in the guide's terms:

- Features were built before the skeleton, so every safety net was added after something broke.
- There is no single spec. Rules live in about 65 briefs, and one file "overrides everything else".
- Safety relied on instructions to agents, not on checks that software enforces.
- Too many builders ran at once, so main was repaired forward instead of kept green.
- The MVP grew sideways (web app, Mac helper, shop, chat relay) before the core loop was settled.

The redesign also changed the product enough (bubbles, nudge and promise only, ghosts, For and With) that most screens and several tables no longer match.

## 2. The product in three lines

- **Problem:** people lose touch with friends they care about because nothing reminds them at the right moment, and reminder apps feel like chores.
- **Core workflow:** a user can see a few things to do for friends today and mark one done, so that no friendship goes quiet by accident.
- **Core loop:** open Today → do one bubble (text, call, think of them, play, give, help, meet up) → mark it → stars and a celebration.

Everything outside that loop is scope that has to earn its place.

## 3. Words (one per thing, same on screen, in the API and in code)

| Word | Meaning |
|---|---|
| Friend | Someone the user keeps up with. |
| Bubble | One thing to do for a friend, or for yourself (a promise to yourself). Every bubble is a nudge or a promise. |
| Nudge | A suggestion nobody has committed to. From Nudge or, later, from a friend; you don't make nudges for yourself (Q26). Two kinds from Nudge: a just-in-time nudge and a rhythm nudge. |
| Just-in-time nudge | A nudge from something Nudge noticed ("Noah is sick"). Never costs a pip, though like every bubble it needs an answer for the day to count; can be skipped (Skip: gone for good, at no cost), never rerolled. |
| Rhythm nudge | The nudge that comes from a friend's rhythm: you're due a catch-up. It appears before the rhythm runs out, and any catch-up with that friend makes it go, not only this bubble. It can be rerolled, never skipped. |
| Birthday nudge | A just-in-time nudge Nudge makes from a friend's birthday: a week before and on the day. |
| Promise | A bubble the user committed to. It always has a day. Only you, For a friend, or With a friend; or a promise to yourself, with no friend (Q39). Committing is what makes it a promise. |
| Regular promise | A rule that makes one promise for each date it names ("Basketball, Tuesdays"). You keep the promise it made, never the rule. |
| Rhythm | The set schedule: the longest the user wants to go between catch-ups with a friend. One per friend, or None (no rhythm nudges, never overdue). A clock that restarts with every catch-up. |
| Catch-up | Anything you do for a friend and mark in the app: any bubble done for them (a nudge done, a promise kept), "We caught up", or a Yes in the check-in. Every catch-up keeps that friend's rhythm, counts toward their next pip, and makes the day one you showed up, whether or not it earned stars (stars are once per friend a day). A text sent outside the app counts once it's marked. The rhythm is the schedule; a catch-up is what keeps it. "Catch-up nudge" stays retired: that nudge is the rhythm nudge. |
| Catching up | Completing any bubble for a friend: a nudge done or a promise kept. Making a promise is not catching up; keeping it is. |
| Pips | Five marks per friend showing how the relationship is going. Changed by kept and broken promises and by the rhythm. |
| Streak | Days you showed up for someone, kept going as long as you never miss two days in a row. A day with every bubble on Today answered and nothing broken is cleared: it adds one if you did something for someone, and leaves the streak as it is if you didn't. An uncleared day is a missed day (a strike). |
| Today | The main page: today's bubbles, a strip of days, and the reminders tray. |
| Day strip | The row of days under the title on Today: today as a wide card with its people's contact photos and "done / total", the next days as pills with who is on them (Q24). |
| Coming up | A tab of its own (Today · Coming up · Friends · Notes) for everything after today: plans on top (later), then one list by day mixing promises and reminders, then one line per month. |
| Reminder | Something to remember, for a plan or just for you. No stars, no streak. Lives in the reminders tray, never a bubble. |
| Ping | One notification a reminder sends. A reminder has one title and any number of pings (Q33). |
| Skip | Answering a nudge with no, for good and at no cost; also the no on a "Still want to…?" sheet. Not today is only for rhythm nudges, which come back. |
| Action bar | The bar at the bottom of every tab ("Tell Nudge anything…"): type or speak to make a promise, reminder or note; later, act on existing ones. Was "Tell Nudge". In components, `ActionBar`. |
| Chat | Where Nudge answers what you sent from the action bar. It opens by itself when you send, and shows the same cards as making things by hand, filled in from what you said; you confirm there. Not chat between people. |
| Note | One per day, plain text, lines can be tagged to a friend. |
| Star | Points earned only by completing a bubble. A running count. Nothing to spend them on yet. |
| Ghost | A friend who isn't linked to you: a soft white shape with their initials, or their contact photo if they have one. |
| Link | The connection between a user's friend entry and that friend's own account. |

On screen a rhythm is always "due": "Rhythm due Fri", "Rhythm due today", "Rhythm due tonight" (from 6 pm), "Rhythm 9 days overdue"; a promise is "due tonight" on its day. "Runs out" and "ran out" are not used on screen.

Retired words: idea, reach-out, pick, move, deck, catch-up nudge, timely nudge, kept in a row, weekly streak, your nudge (2026-11-27: what you make is a promise or a reminder). They do not appear in new code. In code a regular promise is `regular`. Also retired 2026-11-30 and 12-01: Dismiss and Let it go (now Skip), pass (never miss twice). Also retired 2026-11-27 and 28: Later (now the day strip and Coming up), Up Next (now Today), Tell Nudge as a name (now the action bar; the placeholder keeps "Tell Nudge anything…"), GlassChip (now Chip).

## 4. Scope

### In v1 (single player, to 5 to 10 testers)
Sign in, friends, rhythm, birthdays, Today bubbles, nudges from Nudge, promises with a day and an optional time, regular promises, the day strip and Coming up, hold and drop, stars and streak, notes, the action bar (type or speak to Nudge), Show up now with an AI text draft, your avatar picked from the looks that already exist, reminders, account deletion.

### In v1.1 (social, after testers have used v1)
Invite and link, ghosts turning into real avatars, nudge a friend, shared promises With a friend and private promises For a friend (Social rules below), groups up to six, mute, sharing your own birthday with linked friends (F2), a month calendar view of what's coming up (Q27), time together as an estimate (Q32), and a Help or Meet up promise covering several days in a row (Q17 f).

### Later, not yet scheduled (noted so they are not lost)
Choosing phone or FaceTime on a call, how a gift gets there, more special events beside birthdays (F5b), and the star shop and avatar items (Q19).

### Non-goals (not built, not stubbed)
- Android, and a web version of the app.
- The Mac helper and any reading of Messages or WhatsApp.
- Chat between people, read receipts, a feed. (The chat with Nudge behind the action bar is in v1, F9. The talk inside a shared bubble in v1.1 is the one exception: messages belong to that bubble, with no inbox or chat list of their own.)
- Shop, closet, buying stars, any payments, and any reward that stars unlock.
- Making an avatar from a photo, and any avatar generation. This comes back as its own feature once the art style is settled. Its spec will need the style reference, the cost per avatar, a dollar cap, and a rule that the photo is deleted after the avatar is made (Q7).
- Widgets, photo moments, recap.
- Scoring or ranking friendships, and any tally of who reached out to whom. (In v1.1, once friends link, Nudge may now and then say something good about a linked friend from what they did with or for you, e.g. "Priya has really shown up for you lately": never a number or a comparison.)

## 5. Stack (pinned; an agent may not change these without asking)

| Layer | Choice | Why |
|---|---|---|
| iOS | Swift 6, SwiftUI, iOS 26+, Xcode 27 | The main screen is a gesture-driven, animated glass surface. The guide's own rule sends that case to native. See Q1 and Q2 in `docs/history.md`. |
| Backend | TypeScript strict, Node 22, Fastify, one deployable | Your strongest language, so you can review it. Modular monolith, modules by domain. |
| Validation and contract | Zod schemas → OpenAPI → generated Swift client | One contract. A wrong shape fails to compile on both sides. |
| Database | Postgres, Prisma, migrations in the repo | Already known. Hosted on Supabase (Q3). |
| Auth | Managed (Supabase Auth), Sign in with Apple first | The guide's rule: do not build auth. The current app hand-rolled it. See Q3 in `docs/history.md`. |
| AI | Anthropic API, server-side only, `claude-haiku-5-5` by default | Keys never reach the phone. Per-user daily cap and a monthly cap. |
| Jobs | pg-boss in the same Postgres | Daily nudge generation and reminders. No extra service. |
| Push | APNs directly from the backend | No third-party push service needed at this size. |
| Hosting | Railway for the API (already set up) | Staging and production as separate projects, databases and secrets. |
| Errors and uptime | Sentry on iOS and backend, one external uptime check | From day one, proven with a staged error. |
| Avatars | A fixed set of existing looks, each a small set of images (standing, happy, sad, head) served by URL | No generation in v1. A look is data, so a new art style later is a new set of files, not new code. |
| Assets | Asset catalog for a small fixed set of app art | No image over 200 KB in git, except the app icon (up to 1.5 MB), which Apple requires at 1024 pixels. |

### Architecture rules
- **The backend owns every rule.** Ordering, what is due, stars, streaks and misses are pure functions in one `rules/` module with exhaustive unit tests. The phone only draws what it is given. This is the part that survives any future rewrite.
- **Modules by domain:** `friends`, `bubbles`, `notes`, `stars`, `ai`, `avatars`, `auth`. A module talks to another only through its exported functions.
- **Thin client:** one generated API client, one view model per screen, no business rules on the device.
- **Online for writes, cached for reads** in v1. No offline queue.
- **Hosting (Q3):** Supabase holds Auth, Postgres and avatar storage. The phone uses Supabase Auth only to sign in and keep its session fresh; for everything else it talks only to the Fastify API on Railway.

### What the AI does, sees and costs
- **Three jobs only in v1.** (1) The action bar and its chat: turn what the user typed or said, and what they say after in the chat, into a filled-in promise, reminder or note card. (2) Timely nudges: read note lines that are tagged to a friend and propose a nudge when one is worth acting on. This runs overnight only: Nudge adds nudges before the day starts and never during it, so Today never gains a nudge you might not see in time; a note written at 2 pm becomes a nudge the next morning at the earliest. (3) Text drafts: on the Show up now sheet of a Text bubble, draft a short message the user edits before sending. Nothing is ever sent for the user.
- **It proposes, the user decides.** Nothing the AI produces is saved as a promise or changes a note without a tap from the user. Nudges are suggestions already, so they need no confirmation.
- **What it is sent:** what the user typed or said in the chat, the user's friend names, note lines tagged to a friend, and for a text draft the bubble's what and details. Note lines with no friend tag are never sent to the AI.
- **Where the key lives:** the Anthropic key is a secret on the server. The phone calls our API; our API calls Anthropic. A key inside the app could be pulled out of the app file and used to spend our money.
- **Per-user daily cap:** each user gets a fixed number of AI calls a day (40 today). After that the action bar still works but saves plain text as a note, and the Text sheet shows your details with no draft. This stops one user or one bug from running up the bill.
- **Monthly cap:** a ceiling on calls for the whole app (20,000 today). At the cap, AI features switch off for everyone and the rest of the app keeps working. This is the worst-case bill, chosen in advance.
- **Every call is logged** with its purpose and cost, so the caps are set from real numbers.

## 6. Data model for v1 (16 tables, down from 41)

| Table | Holds |
|---|---|
| `user` | Account, time zone, chosen look, celebration choice. |
| `friend` | Owner, name, rhythm in days (empty means None), last caught up date (a cached copy, like pips below), contact photo (optional) and which to show (photo or initials), pips (1 to 5, current), optional contact handle, birthday (month and day, optional year), birthday nudges on or off (on by default), nudges a day (1, 2, 3 or any; 1 by default; F5), nudges paused. |
| `bubble` | Kind (`nudge` or `promise`), nudge type (`rhythm`, `just_in_time` or `birthday`; `yours` retired with Q26), text (at most 40 characters, F4), details, counts as (`text`, `call`, `think_of_them`, `play`, `give`, `help`, `meet_up`), day (required for a promise, optional for a nudge), time (optional), place (optional, Help and Meet up only, F4), first day (a promise's day as first set; moving it never changes this, F4), plan state (`on`, `kept`, `called_off`, `expired`), made by (only a record of who made it; empty once they delete their account), source, regular it came from (emptied if that regular's owner leaves). No owner and no friend here: both are per person, on `bubble_member`. |
| `bubble_member` | Bubble, person (a user; from v1.1 a user or, for someone not on Nudge, the maker's friend entry; exactly one is set), friend (that person's own friend entry the bubble is for or with; empty for a promise to yourself, and on the row of someone not on Nudge, whose identity is already the maker's friend entry), state (`open`, `done`, `skipped`, `missed`, `friend_cancelled`, `expired`: a nudge nobody answered, gone when the check-in closed), done on (the local date it happened, which can differ from its day: done early, or Did it another day, F4), last read item number. One row per person per bubble (unique); in v1 every bubble has exactly one, its owner's. Who can see or change a bubble = whoever has a user row on it; every route checks that, never a single owner. |
| `regular` | Owner, friend, text, counts as, pattern (weekly on a weekday, every N weeks, monthly on a date), starts on, ended on. |
| `note` | Owner, date (unique per user per day), title, body (a list of lines, each with a stable id; saving an edit keeps the ids of lines that are still there). |
| `note_tag` | Note, line id (each line of a note has a stable id, so editing above it never moves a tag), friend, confirmed or suggested. |
| `reminder` | Owner, friend (empty means Just me), what, details, happens on (optional day), repeats (optional rule, as a regular promise), promise it belongs to (optional; at most one reminder per promise, set when made from the promise card and never changed, Q33), done at, deleted at. |
| `reminder_ping` | Reminder, day, time. One or more per reminder (F11a). |
| `star_event` | Owner, friend (optional), bubble (optional; emptied if the bubble is ever deleted), reason (`kind` or `kept_your_word`), amount, kind (copied, so the row never needs the bubble), source (`bubble` in v1; later `quest`, `cheering`), date. One row per time stars are earned, and at most one per person, bubble and reason (the kind's stars, the Kept your word bonus). A ledger; totals are computed. |
| `pip_change` | Owner, friend, from pips, to pips, reason (`broken_promise`, `rhythm_ran_out`, `overdue`, `earned`, `made_up`, `new_friend`), bubble (optional), at. Append-only history; the friend row keeps the current pips (and last caught up date), written only in the same transaction as their history, by the rules module; a check rebuilds them and compares (pips from `pip_change`, last caught up from the latest done-on date of that person's bubbles with that friend). The bubble is a pointer only, emptied if the bubble is deleted. |
| `friend_change` | Owner, friend, kind (`rhythm`; tags later add `tag_added`, `tag_removed`), from, to, at. Append-only history of what the user changed by hand, written in the same transaction as the change, so an edit never erases the story (F2). |
| `check_in_day` | Owner, date, first shown at, closes at (first shown + 12 h, but never later than 7 days after the day ended), settled at. One row per day that had something waiting (F7 Settling a day). |
| `strike` | Owner, night, the bubbles left open or broken that night (their titles copied, so the row never needs them). One row per uncleared (missed) day (F7). Append-only. The streak is computed from it. |
| `device` | Owner, APNs token. |
| `ai_call` | Owner, purpose, tokens, cost, result. For caps and debugging. |

v1.1 adds `link`, `invite`, `reschedule_request` (who asked, new day and time, answer, ends at) and `bubble_item`, and new columns on three tables:
- `bubble_member` gains day (each person's own local date of a shared promise's moment; Today, the check-in and strikes use it), role (`with` or `for`), answer (`pending`, `joined`, `another_day`, `cant`, `called_off`, `released`, `expired`), done by and wasn't there. A shared bubble is one bubble with one row per person; each person's stars, pips and strikes stay their own history.
- `bubble` gains sent by, ask or hello, opened at (sealed until then) and ends at (a nudge with a time) for nudges from a person, and a time zone for a shared promise: it stores one moment (its time in the maker's time zone) and shows it in each person's local time. What a shared promise with a day and no time stores is decided in F15's spec. A promise for you alone stays clock time (3 PM stays 3 PM wherever you are).
- `user` gains a display name, shown to linked friends and on invites. Nudge still stores no email.
- `bubble_item` holds everything that lives on a bubble: bubble, number (1, 2, 3… per bubble, given by the server when saved from a counter on the bubble, so the order never depends on a phone's clock and a number is never given twice, even after its item or its writer is deleted), added by, type (`message`, `voice`, `photo`, `link`, `detail`), content (checked per type by the API's schemas), file in storage for a photo or voice note, the phone's own id (a resend after a dropped connection saves once), edited at, deleted at (a deleted item keeps its number and shows "deleted"), added at. Unread = items numbered above that person's last read number. The talk loads 50 at a time, older by number. A new kind of thing on a bubble later (a checklist, a poll, a place) is a new item type, not a new table.

Who owns a shared bubble: everyone on its list. Made by is only a record. When someone deletes their account, only their rows go (their row on each bubble, their items, their own history), made by becomes empty if they made it, rows for people not on Nudge that came from their friend entries go too, and the bubble stays for everyone else; others' friend entries for them become unlinked (the ghost). A bubble is deleted when its last person row goes. Nothing is ever handed to someone else. History rows keep their own copy of what they need, so deleting a bubble never breaks anyone's history. A bubble with friends who aren't on Nudge is yours alone, even when it lists them (as your own friend entries, v1.1): if one of them joins Nudge later, nothing about your bubbles changes. Sharing a bubble with someone is always a manual invite (v1.1), never automatic (founder, 2026-12-06).

Later: `plan`, `plan_step` and `quest`. Nothing in v1 has to change shape for any of this.

How these connect, the choices that are hard to change later, and which feature adds what: `specs/data-model.md` (draft, 2026-12-03).

Example bubble as the API returns it:

```json
{
  "id": "bub_01JD…",
  "kind": "promise",
  "friendId": "fr_01JC…",
  "text": "Basketball with Sam",
  "details": "",
  "countsAs": "meet_up",
  "stars": 40,
  "day": "2026-11-24",
  "state": "open",
  "label": "PROMISE · TODAY",
  "order": 1
}
```

## 7. API for v1

REST and JSON under `/v1`. Every route requires a signed-in user and checks ownership on the server (for a bubble: that the user has a row on its list). About 20 routes:

- `GET /me`, `PUT /me` (makes your account on first sign-in, then updates its time zone; sent on every open, so it has to be safe to repeat), `DELETE /me`. `PATCH /me` comes with the first setting you change yourself, and changes only the fields sent (decided 2026-12-06).
- `GET /friends`, `POST /friends`, `GET /friends/:id`, `PATCH /friends/:id`, `DELETE /friends/:id`
- `GET /today?date=`
- `GET /coming-up?filter=all|promises|reminders` (repeating rules, the next 14 days in full, and a count per later month), `GET /coming-up/month?filter=&month=` (one month, loaded when it is opened), `GET /coming-up/search?q=` (promises and reminders ahead, by friend or words)
- `POST /bubbles`, `PATCH /bubbles/:id`, `POST /bubbles/:id/done`, `POST /bubbles/:id/skip`, `POST /bubbles/:id/promise`, `POST /bubbles/:id/draft` (Text only: returns an AI draft, saves nothing)
- `GET /notes?from=&to=`, `PUT /notes/:date`
- `POST /tell` (what was said in the chat in, filled-in promise, reminder or note cards out; nothing saved until confirmed on the card)
- `POST /devices`
- `GET /regulars`, `POST /regulars`, `PATCH /regulars/:id`, `POST /regulars/:id/end`, `POST /regulars/:id/skip`
- `GET /looks`
- `GET /health`, `GET /health/ready`

## 8. Features and acceptance criteria

A criterion counts only if a test or a named manual check can prove it. Each feature gets its own spec file before it is built.

Product rules below come from the board. The numbers that do not (time limits, frame rate, the 30-day rule, the streak rule in F7) are my proposals, there so each criterion can be tested. Change them freely.

**F1 Sign in and account**
- A new user signs in with Apple and lands on an empty Today page in under 10 seconds on a physical iPhone.
- A request without a valid session returns 401. A request for another user's row returns 404. Both are tested with two accounts.
- Delete account removes every row for that user within 60 seconds and signs the device out.
- Settings shows its rows in rounded groups, danger last (decided 2026-12-05, board "Settings, with your research", option B). **Appearance** (System, Light, Dark; System by default) is a row of three choices right on Settings, applies at once and is kept on the phone, not the server. Dark is the Obsidian look. When a second dark look exists, Appearance becomes its own page. The app version shows at the bottom of Settings, for bug reports.
- F1's first migration with tables also turns on a migration check in CI: Squawk reads each new migration and fails the pull request on a change that breaks on a database that already has data. Example: adding a required column with no default (`adding-required-field`) works on the empty test database but fails on staging's real rows. Staging stays the last check for surprises only real data has.

**F2 Friends and rhythm**
- Adding a friend needs only a name. The Friends list shows them at once.
- Search on Friends always ends with "Add … as a friend" (the main button when nothing matches); the add sheet shows the friend's Nudge link first, drawn but off in v1 (it comes with friends on Nudge), then adding by name (decision log 2026-11-28).
- Closeness: adding a friend asks one question, "How close are you?", following Dunbar's research that people keep friends in layers of about 5, 15, 50 and 150, and that closer layers are seen more often. Four answers, each with its usual size and one line saying why: Inner circle (about 5), Close friends (about 15), Good friends (about 50), Keeping in touch (about 150). The answer only fills in the rhythm; starting values, to tune: every week, every 2 weeks, every month, every 3 months (Dunbar gives at least weekly for the closest 5 and at least monthly for the next 15). The rhythm shows right under the answer, already set, and can be changed there or any time later to any rhythm, because some friends are close without being seen often. The rhythm can also be None: that friend gets no rhythm nudges and is never overdue. The answer itself isn't stored (2026-12-06): nothing else would use it, so the friend keeps only the rhythm, and the ⋯ menu changes the rhythm, not the closeness. Onboarding still starts with your closest people: it asks for your inner circle first, then close friends, each step skippable. Pips are how you're keeping up (F7), never set by closeness. Tags (where you know someone from: Family, Work, College…) come later, with their history; see `specs/003-friends/spec.md`.
- The list is plain rows with no swipe-left actions. Holding a row opens the menu (`Friends/holding-row`). Its "We caught up" makes a done bubble on the spot: the user picks the kind and it earns that kind's stars, within the usual limits.
- "Who needs you" order, in three quiet groups with small headers and counts, no row fill (layout A, section 34): Needs you (rhythm overdue, longest first, so friends with rhythm None never land here for their rhythm; then rhythm runs out tonight; then anyone at 1 or 2 pips), then This week (anything due in the next 7 days, soonest first), then Everyone else (fewest pips first, then longest since caught up). A promise more than 7 days away does not move a friend up. Each row shows the pips and one status line.
- The list always opens on "Who needs you"; the last sort picked is not remembered. When the first two groups are empty, the list shows one line ("You're caught up with everyone.") and then everyone.
- Changing rhythm from the ⋯ menu changes when the next rhythm nudge is due, covered by rule tests.
- A friend can have a birthday: month and day, and an optional year so the app can say how old they turn. It comes from the contact picked when adding the friend (the contact picker hands over that one contact and nothing else), or the user types it. Birthday nudges (F5b) are on by default, with one switch in Settings and one on each friend's page.
- In v1.1, linked friends can share their own birthday: one skippable sign-up step (month, day, optional year). Month and day are seen by linked friends unless switched off; the year has its own switch, off by default. A shared birthday fills the friend's entry and stays up to date; if the user typed a different date, they are asked once which to keep; turning sharing off removes it unless the user typed it themselves.

**F3 Today**
- The main page is called Today (it was Up Next). Frame names keep `UpNext/` as ids.
- The header has the date on its own line, then the title on a row with the streak chip, the stars chip and settings, centred on the title (header fix 1, section 36). The chips never overlap the date or the title: stars of 10,000 or more show as "12.4k", and the layout is checked at a 365-day streak and 12.4k stars.
- The background (gradient and backdrop circles) is one layer behind the whole screen, header and bottom bar included. No section clips it, so nothing stops at a hard line.
- With 4 or fewer open bubbles for today, they sit in a still cluster with the most important in the middle.
- With 5 or more, four are in view and the next one peeks in half off the right edge (once scrolled, the one behind peeks in on the left). Sideways scrolling is free and weightless, with momentum and soft ends: no wrapping, no page ticks, one soft bump at each end. Starting numbers from the prototype: 55 pt of finger travel per bubble; landing on a bubble is a spring of 0.2 s, damping 0.7. No dot strip. Until someone has scrolled once, the peeking bubble nudges in every few seconds and a "6 more ›" pill sits under the bubbles; every few seconds its glass stretches to read "Swipe to see 6 more" and shrinks back (frame `UpNext/many · hint stretched`). A back-to-the-start button shows only at the end. Until someone has done one hold-and-drop, a hint sits under the header: "Hold a bubble and drag it to an action". Frames: `UpNext/default`, `UpNext/many`.
- A bubble is as big as its words need: at least 26 pt between the words and its edge, the title at most 3 lines, then "…", and the line under it at most 2; importance can make a bubble bigger, never smaller than its words need. This changes the approved Bubble component in NudgeUI, so its pull request redraws it; the four-in-view number is checked again in the motion prototype.
- Order on Today (Q22 d): bubbles rank by what it costs to leave them, soonest first: (1) your promises for today, earliest time first; (2) what a person sent you, and birthdays; (3) rhythm nudges due today or overdue; (4) Nudge's other ideas; (5) anything with no cost (hellos, plan steps with no day). Within a rank: earliest time, then longest waiting. The top rank gets the biggest bubble and the first spot (top left); the lowest is the one peeking off the edge. As bubbles are answered the rest move up with the least movement.
- Bubbles move with soft physics: they drift toward their place, push each other gently apart, and when one leaves, each of the rest takes the nearest open spot (the most important still goes to the middle).
- Order comes from the server. Given the same data, the order is identical on every load (rule test with 20 fixtures).
- The cluster holds 60 fps or better with 10 bubbles on an iPhone 15, measured in a release build.
- Today shows only today's things. All clear means nothing is left for today; rhythm nudges sent to tomorrow with Not today do not block it. Anything you add yourself for today counts toward today from when you add it (Q23 b); something you add for another day counts on that day.
- The day strip (Q24) shows people as contact photos, not names: today is a wide card with today's people (one photo per friend, a count badge when a friend has more than one bubble, "+N" past five) and "done / total"; other days show who's on them (two photos, then +N). Tapping today's card opens "Today's people": each friend's contact photo with their bubbles and what's left, open ones first; tapping a friend opens their bubble's details. There is no separate photos line above the title. On another day, today's card contracts to a pill like the others, still showing "done / total", with its photos small and stacked. To compare in tuning: a ring round today's pill.
- Who a bubble is for: every bubble shows its person first, as a chip with their contact photo and short name, like a mention ("Sam", or "Sam K." when two share a first name), then what to do, without the name. No faces on the bubble's edge and no avatars on bubbles; a promise to yourself has no chip. The kind's stamp sits on the bubble's edge at the top right, half over it: promise maroon with a handshake, rhythm blue with the repeat arrows, just-in-time blue with a calendar clock. Bubbles stay scattered, never in a row along the bottom. Designs: `nudge-explore-social.pen`, board "Exploring · a promise to yourself" (DECIDED). A time on a bubble ("6 PM") only says when, like a reminder; missing it doesn't matter (Q24).
- Moving between days (Q25): tap a day in the strip, or swipe sideways anywhere on the board; when a day's bubbles scroll (5 or more), the swipe scrolls them first and at their end goes on to the next day. The swipe must go 180 pt (the board follows at about half speed); it clicks when it passes the line, the next day's name waits at the edge and goes solid, and only past the line does it change day; the swap is clean, with no ghosts. The board goes forward from today only: past days are answered in the check-in, filled in by telling Nudge, and seen in the streak month and each friend's history. The one-time hints are "Hold a bubble and drag it to an action", then "Swipe sideways for other days".
- The daily rule is taught on one onboarding screen ("Clear your bubbles each day: do it, promise it, or push it") and by the 6 pm notification when something is left (Q23 c).
- Swiping up on the reminders tray opens it (decision log 2026-11-27).
- When the last open bubble of the day is done, the all-clear moment plays once that day (frame `UpNext/all-clear-moment`). After that, Today shows the quiet all-clear state (`UpNext/all-clear`) until local midnight, including when the app is reopened. A new bubble arriving the same day replaces the quiet state; the moment does not play again that day.
- The all-clear moment, in starting numbers to tune in the motion prototype:
  - Bloom (0 to 1.2 s): the friends done today rise in their own bubbles; small bubbles pop into stars.
  - Collapse (1.6 to 1.95 s, ease-in): every bubble, face and star is pulled into the centre.
  - Blink (1.95 to 2.2 s): one star flashes at the centre and is gone.
  - Settle (2.2 to 2.6 s): "All clear for today" fades in.
- Haptics, in starting numbers to tune in the motion prototype:
  - Marking a bubble done plays the system success haptic.
  - The all-clear moment plays one custom Core Haptics pattern, used nowhere else:
    - four soft taps during the bloom, about 90 ms apart, intensity 0.4 rising to 0.7, sharpness 0.3;
    - a continuous swell during the collapse, intensity 0.2 to 0.6 over 300 ms;
    - one sharp tap at the blink, intensity 1.0, sharpness 0.8.
- With Reduce Motion on, the moment is replaced by a fade to the quiet state, and the haptic still plays. The screen must make sense when the system skips the haptic.

**F4 Promises and Coming up**
- A promise cannot be saved without a day.
- What is at most 40 characters, counted as a person would (an emoji is one); a counter ("9 left") shows from 30 on. Longer text goes in Details, which shows on the bubble's sheet. If you type the chosen friend's name into What, a quiet one-tap "Remove the name" appears, since the chip already shows it (F3); the name is never removed silently.
- A promise to yourself (Q39) is a normal promise with no friend: on the card, "Just you", with "Stars for you. The streak is for friends." under it. Its bubble has no chip. Its mark is one of two, decided after living with both: plain (the same maroon handshake) or your own contact photo as the stamp, with a maroon ring. TestFlight builds have a "Beta" group in Settings, never in the App Store build: "Promise to yourself: Plain | Your photo". The first one you finish, once ever, says "That one was for you. +5 stars." with "Streak days come from friends." under it. Stars and streak: F7. Designs: `nudge-explore-social.pen`, board "Exploring · a promise to yourself" (DECIDED).
- Making or moving a promise picks its day on a month calendar, where any future date can be picked. Making up a promise that didn't happen (Pick a new day in the check-in and after calling one off) shows fewer choices instead: the next 7 days as date tiles, plus "Another date…" for the calendar (frame `Sheet/pick-a-new-day`).
- A promise that covers several days in a row (Help or Meet up) moves to v1.1 (Q17 f). In v1 a promise is one day; several days are several promises, or a regular promise (F12).
- The place field shows only for Help and Meet up.
- A promise for a later day shows in the day strip and in Coming up, not in today's bubbles; on its day it becomes a bubble with the promise stamp on its rim, like every bubble (Q24).
- Coming up is its own tab in the tab bar: Today · Coming up · Friends · Notes (board "Exploring · getting to Coming up" in `nudge-explore-social.pen`). It lists everything ahead, built to stay short however much there is:
  - Top to bottom: the plans row (later: this week's quest first, then your plans with their trails; hidden while there are none); filter chips All · Promises · Reminders (Plans later), opening on All; Repeating as one line however many rules there are ("Repeating · 2 · Call Leo Sun · Dinner with Mom 1st Fri"), tapping it opens the list of rules; then the next 14 days by day in one list that mixes promises and reminders (later also plan and quest steps), each row with its stamp, days with nothing skipped, a repeating one's next date shown with ↻; then one line per later month with a count ("January · 2"), opened in place on tap. Months with nothing in them are not shown.
  - A repeating promise or reminder never shows once per date, only as its rule and its next date.
  - Only the 14 days and the month counts load when the page opens; a month's items load when it is opened.
  - Search (top right) finds promises and reminders ahead by friend name or words, whatever the filter, however far ahead.
  - Tapping a row opens its card. Nudges are never listed (F5).
- Before its day a promise can be moved, edited or called off as often as the user likes, with no pip or streak cost. Moving it to another day drops its Kept your word bonus (below). On its day its what, day and counts-as are locked; details and contact stay editable. "I can't make it" on its day counts as broken, so it asks first: a sheet names the promise and shows what happens, that friend's pip going down and today not counting as cleared (one missed day is fine; after a missed yesterday the streak starts over), with "Keep the promise" as the main button, plus "Show up now instead" and "Call it off", and a quiet "Noah cancelled". "Noah cancelled" is the one reason that doesn't count against you, because it isn't on you: no pip, and the bubble counts as answered. Every other reason (sick, couldn't find a time) counts as broken and is made up instead (below). Both are followed by the "Still want to…?" sheet.
- Before its day a promise's details sheet also offers "Make it a reminder instead": it becomes a reminder for that friend on the same day, for free (Q26 follow-on). On its day this is gone.
- Marking it kept awards stars once. A second tap awards nothing.
- If its day ends still open, it leaves the board at the user's local midnight and waits in the check-in; nothing is taken yet (F7 Settling a day). Answered No, or still unanswered when the check-in closes, it becomes `missed`: a broken promise, one pip off for that friend, and that day isn't cleared (F7). What happens to the promised thing afterwards (Q26 d): in the check-in, picking No on a promise asks one question under its row, "Still want to call Priya?", with Pick a new day (a new promise, picked from the next 7 days), Did it another day, Remind me (a reminder for that friend today, in the reminders tray, which pings at the default time in F11) and Skip, plus a quiet "Priya cancelled" that takes the No back as not counting. Did it another day shows the last 7 days as tiles: a day on or before the promise's day means it was kept, counted on the day it was done, bonus included; a later day means it was broken and made up. Skip is picked unless the user changes it, so Submit stays on, and nothing comes back later by surprise. A check-in that settles itself unanswered skips it. Calling it off on its day asks the same question right after: a short sheet, "Still want to play basketball with Sam?", with Pick a new day as the main button and Remind me and Skip as quiet text below; ignoring it (tapping outside or swiping it down) skips it, so it never needs an answer. Frame `Sheet/call-off · still want to?`. The uncleared day stands either way; the pip comes back only if it's made up (below). Frame `Sheet/check-in · after a No`.
- A promise made at least one day before its day and kept on or before the day it was first set earns 50% bonus stars, shown as "Kept your word". A promise made on its own day earns the normal stars.
- Everything counts on the day it was done. A promise done early (from the day strip or Coming up) is kept, counts on the day it was done (stars, rhythm, streak, today's count: "0 of 3" becomes "1 of 4") and leaves its own day.
- Making it up: a broken promise that is made up gives back the pip it took (`made_up`); the day it broke stays uncleared. Made up means a new promise from Pick a new day kept on one of the next 7 days, or Did it another day for a later day. When Did it another day is answered in the same check-in, no pip is taken at all. A break that took no pip (one pip per friend a night) gives none back. The make-up tiles say so: "Keep it this week and Priya gets her pip back". A day picked from Another date… beyond those 7 days is a new promise with no pip back.
- Every promise card has a Remind me row, on by default (Q33): one line already filled in (an hour before the time; 9 AM that day with no time; 7 days before and that morning for a promise more than 7 days ahead), tap to change, "+ Add another time" for another ping of the same reminder (same words, another time). Keeping the promise while a ping is still to come asks "Keep your reminder for Sat 9 AM?" (Keep it, Mark it done too); with none left it says nothing and the reminder is marked done. One promise has one reminder, linked for good: switching the row off keeps it, off, deleting it keeps it, deleted, and switching the row on again brings it back. Moving the promise's day or time asks "Move your reminder too?" (Move it too, the main button, shifts each ping by the same amount; Keep it as it is; Change it…); calling it off removes its pings. The bubble shows the time and a small bell (Q33).
- Moving a promise to another day keeps it a promise but drops the bonus: kept, it earns the normal stars. The move's toast says so ("Moved to Sat · no Kept your word bonus"), and the move sheet says it before the user confirms. Moving it back to its first day does not bring the bonus back. A promise made through Pick a new day, after a call-off or a broken promise, counts as moved and earns no bonus.

**F5 Nudges from Nudge**
- Nudge's own ideas are verb-first, about 30 characters, and never include the friend's name, because the chip shows it (F3): "Ask how the offer went", not "Ask Priya how the offer went". The user's own words stay as written (F4).
- Nudges about a friend a day: a per-friend setting, at most 1 a day by default, or 2, 3 or Any, on the last row of a nudge's details sheet and on the friend's page, next to Pause nudges for that friend (since 2026-12-06 "Take a break", which also stops the rhythm, freezes pips and turns birthday nudges off: `specs/003-friends/spec.md`, "Taking a break from a friend"). It counts only Nudge's ideas; promises and reminders never count. A rhythm nudge that's due today or overdue never counts against it. When Nudge has more ideas than the setting allows, it shows the one that matters most today (one with a date today first), and the others wait for a later day. Frame `Sheet/nudges-about-friend`.
- Every bubble is its own thing (Q36). A friend can have several bubbles on Today, such as a promise, a just-in-time nudge and a birthday nudge, and each needs its own answer: keeping a daily promise with Rachel doesn't answer a nudge about her. The one exception is the rhythm nudge, because it only means you're due to be in touch: anything you do for that friend keeps the rhythm and it floats off (below). Doing the rhythm nudge doesn't answer that friend's other nudges. A friend with more than one bubble gets a count badge on their photo in the day strip (Q24). Frames `Celebrate/did-it · rhythm kept` and `UpNext/rhythm-kept line`.
- A rhythm nudge appears before the rhythm runs out: a quarter of the rhythm early, at least 1 day and at most 7 (weekly: 2 days, every 2 weeks: 3 to 4, monthly: 7). Its label shows the due day ("RHYTHM · DUE FRI"). Its title is Nudge's idea ("Send that playlist"), or your own words if you edited it, and the line under it reads "This, or any catch-up by Fri" (on its due day "This, or any catch-up today"; once overdue "This, or any catch-up"), so it's clear the bubble is one way to keep the rhythm and any catch-up before the due day does it (frame `Sheet/details · rhythm nudge`). A reroll changes the idea.
- If the rhythm runs out with nothing done for that friend, that is one pip off, and that day isn't cleared; like everything at midnight, it is settled by that day's check-in, so something done on the due day and filled in later keeps the rhythm and no pip is taken. While it stays overdue, one more pip comes off every rhythm length (at least 7 days; weekly every week, monthly every month), never below 1 (Q34). Its label shows how late it is ("RHYTHM · 9 DAYS OVERDUE"). 
- A rhythm nudge offers Did it, Promise (for any day up to its due day) and Not today (back tomorrow). On its due day Not today is gone, and the screen says why (frame `UpNext/hold-rhythm-due · tip`): holding it, the top line reads "Due today · any catch-up with Noah counts", and Not today shows greyed out with a lock where it usually sits; dropping on it or tapping it shows a short tip, "Noah's due today, so it can't wait for tomorrow. Any catch-up counts: a text, a call, a promise for today, or We caught up." Once overdue, it is the same bubble every day until something is done for that friend, and Not today comes back, with Promise offering the next 7 days (Q35): the streak is hit once, on the due day, and the friendship keeps paying with a pip every rhythm length. A promise made for it hides it and stops the pips until that promise's day. Once something is done, it closes as done ("Caught up with Priya · 9 days late"), the clock restarts from that day, and the next rhythm nudge comes a quarter of the rhythm before the next due day. It has no Skip; Pause nudges in the friend menu stops the clock. When it was sent to tomorrow with Not today and something is then done for that friend, there's nothing on Today to float off: the done moment's line ("↻ Rhythm with Noah kept · next due Dec 16") says it, and tomorrow's board no longer has it.
- Doing any bubble for that friend, or keeping a promise dated on or before the due day, restarts the clock and removes the rhythm nudge. A promise dated on or before the due day also hides the rhythm nudge until then. The moment it stops covering the rhythm (moved past the due day, called off, made a reminder, or broken), the rhythm nudge comes back, with a one-time line saying why ("Back: dinner moved to Sat"). Moving it past the due day warns first: "Sat won't keep your rhythm with Noah (due Fri). We'll nudge you to catch up before then."
- While a friend's rhythm is in its window, anything that would keep it carries a small "↻ Keeps his rhythm" mark in the rhythm's blue with the rhythm's repeat icon (shape and words, never colour alone): that friend's other bubbles on Today, a promise that covers it (its bubble, its line in Coming up, and the friend's Friends list line, "Promise Thu · ↻ keeps rhythm"). The rhythm nudge's sheet says "Any catch-up with Noah by Fri keeps it"; a promise sheet opened from a rhythm nudge says it covers the rhythm if kept. When another catch-up keeps the rhythm, the rhythm bubble floats off and, about 0.5 s after the done pill, a second dark line slides in under it, "Rhythm with Noah kept · till Dec 16"; both stay until Undo runs out (6 s) and fade together (starting numbers, to tune; frame `Celebrate/did-it · rhythm kept`). If the rhythm nudge was waiting on tomorrow's board after Not today, the board slides to tomorrow, the bubble lifts and fades there, and the board slides back to Today before the line shows; with Reduce Motion on only the line shows (frame `UpNext/other-day · rhythm floating off`). If the rhythm nudge had your own words on it, a sheet then asks once, "The soup counted as your catch-up. Still want to do this?", showing what you wrote on his rhythm bubble, with Make it a promise, Remind me and Skip (tapping outside skips it); Nudge's own ideas just go (frame `Sheet/rhythm-kept · still want to?`). Frame `Friends/list · keeps rhythm`.
- A just-in-time nudge is for its day only: its label says so, "TODAY ONLY", and from 6 pm "UNTIL TONIGHT". Like every bubble on Today it needs an answer for the day to be cleared; Skip is the one-tap answer. Left unanswered, it leaves the board at midnight and waits in the morning check-in with the rest (Q23 e). It never costs a pip. Like every bubble it has no ring (Q24).
- A rhythm nudge can be rerolled: Nudge suggests a different idea for the same catch-up. Just-in-time nudges are never rerolled.
- Reroll is a dice button on the idea in the sheet, showing how many are left (3 per nudge). It opens a menu of ways to reroll (like this, from what Nudge knows, surprise, a challenge) and tell Nudge what you want. A reroll replaces what, details and counts-as together; the day stays.
- A just-in-time nudge offers Did it, Promise and Skip when held, plus Show up now on its details sheet. Skip removes it for good and never costs a pip or the day. Its details sheet (tap the bubble; `Sheet/rhythm-nudge` for a rhythm nudge) is where you edit: change the words and Save, and it stays a nudge with your words until it's answered. On a rhythm nudge the due day stays fixed (Promise is how to pick a day) and the dice still offers Nudge's ideas. Frames `Sheet/details · rhythm nudge` and `Sheet/details · nudge`.
- A skipped nudge is never recreated with the same text for that friend within 30 days.
- A just-in-time or birthday nudge nobody answered, even in the check-in, is let go when the check-in closes (`expired`): it never comes back, and the same words aren't suggested again for 30 days (Q35 e).
- A just-in-time nudge can have a day. Its label shows it ("NUDGE · THU"). On that day it needs an answer like any bubble; it never costs a pip.
- Dropping a nudge that has a day onto Promise fills that day in on the promise sheet.
- The promise sheet opened from a nudge is already filled in with the nudge's words, edits included, and has Remind me instead beside Not now, under Promise and Show up now instead: it makes a reminder for that friend on the day picked, with the nudge's words; it pings that morning and sits in the reminder tray, never on Today and never counting. For a just-in-time nudge this answers it and it leaves Today. A rhythm nudge's promise sheet has no Remind me instead: a reminder can't keep the rhythm (Q36 b). Frame `Sheet/promise-from-drop`.
- A nudge and a promise use the same sheet and the same fields: what, details, day, place, counts as. The only differences are who made it and whether anyone has committed.
- Counts as is one of seven kinds, from nudge-friend-core 2.19b: Text (anything you send), Call (talking live), Think of them (nothing reaches them, such as prayer), Play (together from different places), Give (a thing changes hands, including a card, a loan or paying), Help (a job you do for them), Meet up (time in the same place). There is no catch-all. Nudge picks by asking in order and taking the first yes: nothing reaches them, a thing changes hands, a job for them, same place, together apart, talking live, anything else sent. When two fit, the one worth more stars wins.
- Nudge fills in counts-as from the what, and fills it in again whenever the what changes, until the user picks a kind; from then on it stays. While Nudge is reading, the line shows "Counts as ···"; before anything is written there is no line. Tapping the kind on the kind line opens a menu of the seven kinds with their stars and a check on the current one; picking one changes only the kind. "Make it a…" in the reroll menu opens the same seven as a submenu and rerolls the idea into the kind picked.
- The day strip holds promises only. A nudge with a day floats on Today from the moment it exists, so Nudge creates its own dated nudges no more than 2 days ahead.
- Nudges are never listed ahead of their day anywhere else: not in Coming up, not on a friend's page. Anything the user needs to count on is a promise (with stakes) or a reminder (without); both show ahead and can be edited. Nudges are Nudge's ideas and nobody relies on one. The one place a nudge shows before its day: a rhythm nudge sent away with Not today is on tomorrow's board when the user swipes to tomorrow; it is not in the day strip.

**F5a Your nudges: REMOVED 2026-11-27 (Q26 a).** What you make yourself is a promise (committed, with stakes) or a reminder (no stakes, can be for a friend); only Nudge makes nudges. Its lines are kept for the record in `docs/history.md`; none of them is built. The line below, a Q26 follow-on, stays here until the final screens settle it.
- The first time someone opens the promise sheet and leaves without promising, a one-time tip reads "Not sure yet? Remind me: no streak, no pressure." (Q26 follow-on). An empty Coming up says "Nothing coming up. Want a nudge about someone?"

**F5b Birthday nudges**
- With a birthday on a friend and birthday nudges on, Nudge makes two just-in-time nudges: 7 days before ("Plan something for Saturday") and on the day ("Text happy birthday", counts as Text), with the birthday on the line under the title. With a year, that line can say the age ("Turns 30 on Saturday").
- Neither costs a pip if it passes (like every bubble, each needs an answer for its day to be cleared). A birthday nudge is a nudge like any other (Q36): it shows beside any other bubble for that friend, and doing it keeps the rhythm, like anything done for them.

**F6 Hold and drop**
- Holding a bubble still for 0.2 s lifts it, with a haptic; moving before that scrolls, and letting go before that is a tap. Holding shows the friend large and still (only their expression changes), the other bubbles shrink, fade and rise, and the top reads "Drag onto an action" (plain words with a drag icon, not a pill; decision log 2026-11-27). The actions are pills only, with no outline on the body and nothing drawn at the feet:
  - a nudge: Did it high on the right beside the friend's head, Promise lower on the right beside their chest with clear space between, Skip on the left edge at head height (Not today for a rhythm nudge, and nothing there on a rhythm nudge's due day);
  - a promise: Already showed up high on the right, Show up now lower on the right, Call it off on the left edge.
  Nothing covers the friend's face or feet (layout B), and nothing sits low on the right, where a right thumb holding the bubble covers it.
  Frames: `UpNext/holding`, `UpNext/holding-promise`, `UpNext/hold-rhythm`, `UpNext/hold-rhythm-due`.
- Over an action, its pill jumps up into the top bar ("Let go: promise", magenta) and leaves a ghost outline where it was; the others dim. Setting aside (Call it off, Skip, Not today) goes dark instead of magenta, and Call it off on a promise's day reads "counts as broken". The held bubble shrinks behind the pills so the words stay readable. Frames: `UpNext/holding-over`, `UpNext/holding-call-off`.
- If a bubble lifts already on an action, nothing happens until it stays there 0.3 s, silently; then the action is live as normal.
- Dropping on Promise opens the promise sheet with the text filled in.
- Dropping a promise on Show up now opens one sheet whose buttons change with the kind (the Show up now group of the final screens): Text has an AI draft to edit or reroll and opens Messages with it; Call starts the call; Help and Meet up offer directions when a place is set; Think of them, Play and Give finish with one button. Nothing is sent for the user. Coming back to Nudge afterwards shows the welcome-back sheet, which asks how it went: "We talked" (in the kind's words) finishes it, "Didn't reach him" keeps it open for later today, "Not yet" just closes. The sheet tells its parts apart: what you wrote is plain white with a pen ("You wrote"), what Nudge picked up from notes is blue with sparkles ("Nudge noticed · from your notes"), and the Text draft is drawn as the blue message bubble it will become (decision log 2026-11-28).
- Anything to remember: coming back from Show up now on a text, call or meet-up, after "We talked", or marking one of those done, the sheet asks "Anything to remember about Noah?": one optional line, typed or spoken, no date needed ("he has an interview coming up"), then Done or Skip; Done with nothing typed is the same as Skip. It's saved as a note line tagged to that friend (F8). Nudge reads it overnight and decides when it's worth a nudge, within that friend's nudges a day; the nudge's Why this nudge quotes the user's own words. Never asked after Think of them, Play, Give or Help. Frames `Sheet/welcome-back · anything to remember` and `Sheet/details · nudge from your note`.
- A nudge can also be done right away without promising, through Show up now in two places: first on its details sheet, and as "Show up now instead" on the promise sheet that opens when a nudge is dropped on Promise (frame `Sheet/promise-from-drop`). It opens the same Show up now sheet and welcome-back sheet as a promise; coming back, the kind's done words count as Did it, and "Not yet" leaves it a nudge with nothing at stake. It is not a drag pill: the three pill spots keep one meaning each (done, next step, set aside), and a fourth pill would have to sit low on the left.
- Tapping a bubble opens its details sheet: the bubble's words, editable in place (change one and a Save appears above the actions), and every action as a button at the bottom. A nudge: Did it, Show up now, Promise, and Skip (Not today on a rhythm nudge; greyed out on its due day). A promise: Already showed up, Show up now, Call it off. A nudge's last row is "Nudges about Noah · at most 1 a day" (F5). Holding and dragging stays the fast way. The sheet is also the non-drag way for VoiceOver. Frames `Sheet/details · rhythm nudge`, `Sheet/details · nudge` and `Sheet/details · promise`. A nudge's sheet has no "Promise it" row: its day shows read-only, because a nudge's day can never be changed; Promise is how to pick a day for it, and Not today (rhythm nudges only) sends it to tomorrow.
- An action that can't be saved (done, promise, skip, call off…) is retried quietly a couple of times; then it is undone on screen: the bubble returns to its place, the stars and streak go back, and a pill says "Couldn't save · Try again".
- Every sheet uses one frame: frosted glass like the iOS 26 system sheet, inset from the sides and bottom, one spacing rule, label and title on the left. It starts floating and expands to full height when swiped all the way up (decision log 2026-11-27 and 11-28).

**F7 Stars and streak**
- Text 5, call 20, think of them 10, play 20, give 20, help 40, meet up 40. Stars once per friend a day: if two things are done for the same friend, the bigger one earns. At most 400 stars a week, Monday to Sunday in the user's time zone. Past either limit the thing still counts for pips, rhythm and streak. The bubble always shows what it's worth, so nobody skips a catch-up for want of stars; only the done pill says when none were added and why, on a second line inside the pill ("Noah's stars already earned today" for the friend limit, "Full week of stars" for the weekly one), never a bare zero (frame `Celebrate/did-it · stars already earned`). The stars sheet (tap the stars chip) shows a quiet bar for this week against the 400 and how stars work. Reaching 400 plays a small "Full week ★" moment once that week, so the limit reads as a win, not a wall.
- Stars come only from completing a bubble. No other action awards them.
- A promise made at least one day ahead and kept on or before the day it was first set earns 50% bonus stars; a moved promise earns the normal stars (F4). Half stars round up, in every star rule (a Text promise with the bonus: 5 → 8).
- A promise to yourself (Q39) earns 5 stars, whatever its kind, plus Kept your word. At most 15 stars a day come from promises to yourself, so the first 3 count; more can still be ticked off, for 0. The same words twice in a day pay once. All of it counts toward the weekly 400. They sit outside the streak entirely: they can't add a day or cost one, and one left unanswered doesn't stop the day being cleared. All clear on a day with only your own reads "All clear. Today was for you."
- Today's count shows done out of what's still for today: a bubble moved to another day, promised for a later day, called off or skipped leaves the count instead of counting as done, so "0 of 3" becomes "0 of 2", never "1 of 3". Only doing a bubble moves the first number. A promise for a later day done today joins today's count as done ("1 of 4", F4). The day is still cleared only when everything is answered.
- No pill or toast is ever wider than the screen less 16 pt each side. Words that don't fit wrap to a second line and the pill grows taller; nothing is cut off or runs under the screen's edge. Copy is written to fit one line where it can.
- Every action that can be undone shows a small toast under the strip (34 pt high, taller only when it wraps) with Undo, and a thin ring round the Undo button that runs down while Undo is still possible (starting number 6 s, to tune in the prototype). First-time hints are quiet grey words in the background under the bubbles, breathing slowly, with no pill and no timer; each stays until you've done what it says (one hold-and-drop, then one change of day), one hint at a time.
- The streak counts the days you showed up (Q31 a; never miss twice, below). A day is cleared when everything due that day is done and every other bubble on Today is answered (Did it, Promise, Not today or Skip, in the check-in too), with nothing broken. A cleared day where you did something for someone adds one. A cleared day where you didn't (Not today and Skip on everything, or nothing on Today) is quiet: the streak stays as it is, and it isn't a miss, so someone with few friends isn't punished for a day with nothing to do. Reminders never count toward it. A day that isn't cleared is one missed day (a strike), however many things were left. Ignoring a nudge costs the day, never a pip: pips are about the friendship, and only a broken promise or a rhythm running out touches them. A broken promise or a rhythm that ran out still takes a pip from that friend, at most one pip per friend a night: a promise dated on the rhythm's due day that breaks as the rhythm runs out counts once, and the check-in names both.
- Never miss twice (Q31 b): one missed day doesn't break the streak, but adds nothing to it; a second missed day in a row starts it over at 0. A quiet day isn't a miss, so missed, quiet, missed is not two in a row. The day after a miss is the day to win it back: the header shows the at-risk flame, and clearing that day keeps the streak going. Misses are judged by date, not by when the app was opened, so days filled in at the check-in count on their own dates.
- Settling a day: at midnight nothing is decided. Open things leave the board and wait; no pip comes off and no strike is written, and the streak chip shows it's on hold. The next open starts with the check-in for every day that has something waiting, up to 7 days back, grouped by day ("Did these happen yesterday?" when it's only yesterday; "Welcome back" with a section per day when it's more (frame `Sheet/check-in · welcome back, several days`), and "Anything else happen? Tell Nudge…" for things done that weren't on the app). From the moment a day is first shown in the check-in it stays open for 12 hours, but never past that day's 7-day limit, whichever comes first (first seen at 11:50 pm, it stays open until 11:50 am; first seen 10 minutes before the 7-day limit, it has 10 minutes). Each waiting day has its own clock; days added later get their own. While anything is waiting, a pill under the strip always shows it with the soonest closing time ("2 to settle · closes 8:40 PM"); in the last hour it counts down ("closes in 42 min"); tapping it reopens the check-in. Later closes the sheet and says "You can finish this until 8:40 PM". Submitting settles each day in order: pips, missed days and the streak, stars, rhythms, all counted on the day things happened. When a day's check-in closes, rows still unanswered settle as they stand: a promise is broken, a just-in-time nudge is gone (`expired`), a rhythm nudge stays on Today, overdue; and any day with a row left unanswered isn't cleared, because every bubble needs an answer, in the check-in too. Answering in the check-in counts as answering on the day: back after 6 days away, answering every row, with nothing broken, clears all 6. A day nobody comes back for settles itself the same way after 7 days. So someone back after 10 days away finds the three oldest days already settled as missed (which, two in a row, starts the streak over), and the last 7 days in the check-in, each with its own closing time; the streak counts again from the days they clear, and the streak-lost sheet comes after the check-in. Older days can only be added to a friend's history, with no stars, streak or pips.
- In the check-in each row has two answers: a promise Yes (counts) or No (breaks it), a rhythm nudge Yes or Move to today, a just-in-time nudge Yes or Skip. Answers can be changed freely and nothing counts until Submit, which turns on only when every row has an answer (Q23 e).
- Each friend has five pips; a new friend starts at 3 (Q34). Down one for a broken promise or a rhythm running out, then one more every rhythm length while it stays overdue, never below 1. Up one for every three separate days you did anything for that friend (a promise kept, a nudge done, "We caught up"), up to 5. At most one pip change per friend a day, up or down. A day with a loss for that friend (a broken promise, or their rhythm running out) doesn't count toward their next pip, even if something else was kept with them that day; the −1 still happens (Q34 e). Pips are per friend: a break with Sam never touches Priya. A broken promise made up cancels its own loss (F4); that isn't a gain, so the one-a-day limit never blocks it. Star limits never touch pips. Five pips, everyone starting at 3, so there's room both ways; the user never sets pips, because pips measure keeping up, not how close you are.
- On Today no bubble has a time-left ring (Q24): every bubble must be answered by midnight, so every bubble carries only its kind's stamp on its edge, and today's card in the day strip shows done out of what's still for today. Pips mean the relationship. Photos carry no progress ring.
- The streak shows as a flame chip in the Today header, with no shield; the day after a missed day it shows the at-risk flame. With no streak yet, or just after losing one, it shows a faded flame and 0 (decision log 2026-11-28). The flame is one drawn shape whose colour marks the streak: a smaller starter flame for days 0 to 6, orange from 7, gold from 30, blue from 100, violet from 365. Its core is white-hot and its glow is drawn in code, so the art is one image per colour. The flame is always gently alive: a soft glow and a slow, small flicker. After 6pm, while anything on Today is still open, the flame and the streak number pulse, slowly fading out and back in, and stop as soon as it's done. With Reduce Motion on nothing moves; an at-risk flame turns orange-red instead. Tapping the chip opens the streak sheet: the month (the flame on each day that added one, a small dot on a quiet day, the date alone on a missed one), best streak, days showed up, next milestone. Tapping a missed day says why ("Tue · missed · 'Bring Noah some soup' wasn't answered", "Wed · missed · broke Basketball with Sam"); this is the only place a nudge nobody answered ever shows (Q35 f). Days showed up is the total of days that added one to the streak (you did something for someone, everything answered, nothing broken); quiet and missed days don't add to it, and it never goes down, even when the streak starts over (Q31 c).
- A calendar month with no missed day shows a thin white-gold ring behind the flame, whatever its colour, with two thin wisps drifting up off it. No badge and no colour change. The ring is what marks the month: it stays with Reduce Motion on, when the wisps do not move.
- The streak going up plays on the flame. When the last open thing on Today is answered on a day you showed up for someone, the flame swells, hops and leans, and three thin wisps rise off its tip and fade. On the first open after the streak went up, the number ticks up with a small hop. Milestones are 3, 7, 14, 30, 50, 100, 200 and 365 days, then every 100; on a milestone the moment is bigger, with four wisps, and when the milestone changes the colour the flame grows into the new one (day 7: the starter grows into the orange flame). With Reduce Motion on only the number changes. A haptic rumble plays whenever the streak changes, bigger on a milestone, with a fire sound and no chime (decision log 2026-11-27).
- The star in the stars chip is the drawn star, with no white outline, always glowing a little, with one small sparkle twinkling now and then. When stars land it glows brighter, grows a little and three sparkles twinkle at its tips, then it settles. Kept your word does the same again on its second beat; there is no third look.
- A lost streak starts again from 0. There is no winning it back with stars: never miss twice is the way to keep it, by clearing the day after a miss.
- The streak-lost sheet comes up once, over Today, right after the check-in that settled it, or on the first open after a day settled itself (F7 Settling a day). In v1 it says what happened, keeps the best streak, and offers Start again.
- Keeping a promise that earns the Kept your word bonus (F4) plays a second beat after the done moment: its own gold "Kept your word" pill, a bigger gold star burst, the avatar jumps, a second haptic, then the bonus settles into the star count.
- Pips: 5 Close, 4 Warm, 3 Steady, 2 Needs care, 1 Drifting. The friend's avatar is happy at 4 to 5, standing at 3 and sad at 1 to 2.
- The rules above (one star award per friend a day, the weekly cap, cleared days, never miss twice, time zones and midnight) are tested as properties with fast-check, not hand-picked dates (section 9, "Testing by stage").

**F8 Notes**
- One note per day. Opening Notes on a new day creates today's note titled with the date.
- Typing a friend's name offers a dotted tag; confirming it links that line to the friend. The note's words are never changed by the app.
- A note can be about anything. Lines with no friend tag are stored and searchable, are never sent to the AI, and never produce a bubble.
- A friend's page lists every line tagged to them across all days, newest first.

**F9 Action bar**
- Ask Nudge (v1): every promise, reminder and note card has one small pill with the action bar's look. Tap it: the chat opens with that card pinned at the top, the mic as the big button and the keyboard one tap away. Hold it: talk straight away, let go to send. It never starts listening by itself. The chat answers on the same card, showing what would change, and nothing changes until you save; the same rules apply as editing by hand. It uses the same AI calls and daily cap as the action bar. Frames `Card/ask-nudge`, `Chat/ask-nudge · card pinned`, `Chat/ask-nudge · speaking` and `Chat/ask-nudge · answer`.
- The bar at the bottom of Today and every tab, with the placeholder "Tell Nudge anything…". In v1 it makes promises, reminders and notes; later it will also act on existing nudges and promises.
- Sending what was typed or said opens the chat by itself (Q26 c). Everything from the action bar is confirmed in the chat, so the user can keep talking to change it ("make it Sunday"). Making something by hand (from a friend, a bubble, Coming up or the reminders tray) opens its card directly, with no chat.
- In the chat, Nudge answers with the same card as making it by hand (the New promise card, the reminder card, the note), filled in from what was said. The card offers Promise it and Remind me. Nothing is guessed: with no day given ("call Noah"), Nudge asks "When do you want to call Noah?", the card shows the day as Needed, and both buttons wait until a day is said or picked on the card. Once saved, the card shrinks to one line. Nothing is saved until the user taps. A promise's time and its reminder are filled in together from what was said ("dinner at 7, remind me at 6") (Q33 g). Frames `Tell/one-thing` and `Tell/review`.
- Several things in one message show as one card per thing, each confirmed on its own. Nothing is saved until confirmed.
- News about a friend that isn't a plan ("Noah is going to Indonesia in 4 months") gets two cards, each named and saved on its own: NEW NOTE LINE · NOAH (the line, tagged to that friend, "Add to notes") and NEW REMINDER · NOAH, the same card as a reminder made by hand (F11a), filled in by Nudge: WHEN IT HAPPENS around Mar 28 and REMIND ME a week before at 9 AM. Nudge says "Two things: a note, and a reminder." The reminder card also offers "Make it a promise instead", which swaps it for the promise card. Nudge does not make a promise or plan nudges from it. On the reminder's day, its menu offers "Make it a promise". Frames `Tell/news · note and reminder`, `Tell/news · reminder card` and `UpNext/reminder-menu · make it a promise`.
- Something to do ("call Noah") is always offered as a promise or a reminder, never as a note. A note line is made only when the user asks for one ("add to my notes: call Noah"); then it is saved as asked, and the card adds one quiet line, "Sounds like something to do. Make it a reminder?", with a tap to swap it.
- If the AI call fails or the daily cap is reached, the text is kept and the user sees "Saved as a note for now".

**F10 Your avatar and celebration**
- A user picks one look from the existing set and can change it at any time. No image is generated.
- When stars are earned, the celebration the user chose plays once.
- A friend who isn't linked to you (not on Nudge, or on Nudge but not linked) shows their contact photo if they have one, otherwise the ghost with their initials; the user can switch between the two on that friend's page. Designs: `nudge-explore-social.pen`, board "friends without an avatar".
- A moment big enough to celebrate beyond its bubble takes the full screen, never a slide-up sheet; which moments do (against F3's all-clear and F7's milestone flame, as specified today) is decided in the F7 and F10 specs. The Nudge character appears only in full-screen moments and transitions, never on bubbles or busy screens, and it acts rather than lectures. Designs: `nudge-explore-social.pen`, board "full-screen moments".

**F11 Reminders**
- The evening before, one notification lists tomorrow's promises so the user can review them while moving or calling off still costs no pip or streak.
- On the day, one notification at 6pm only if something on Today is still open.
- About an hour before a check-in closes (F7 Settling a day), one notification if anything in it is still unanswered: the title "Check-in closes at 8:40 PM", the body naming what's left ("Basketball with Sam and 2 more from Monday"). Besides these three, only reminders the user made ping, each one at its time. A reminder with no time given pings at 9 AM, or an hour from now if 9 AM has passed (Q22 c).
- After 3 days without the app being opened, notifications go quiet so Nudge never nags; they start again the next time the app is opened. The evening-before review and the 6 pm one stop; reminders the user made keep pinging. Nothing is sent to say they stopped (Q30).
- Settings › Notifications gives each reminder its own switch and time. Defaults: the evening-before review at 8pm, the still-open one at 6pm, the check-in warning on. Turning Nudge off entirely, sounds and banners stay in iOS Settings; the app registers its own notification settings page so iOS Settings links to it.
- Wording is person first: the title names the friend and the thing and fits on one line, because iOS cuts a longer title off; the stakes go in the body; at most one emoji, for the activity; the friend's face as the picture on the right. The streak is not the lead.
- On screen, never "free" or "cost" for what doesn't count against you: say "won't count against you", or just name the action ("Skip this day", "Call it off", "Skipped"). Day names are the same three letters everywhere, in the strip and the title ("Fri", "Sat", "Sun"); the date line above the title spells the date.

**F11a The reminder card** (frames `Sheet/new-reminder · for a friend` and `Sheet/new-reminder · just me, repeating`)
- Making a reminder by hand (the tray's +, a friend's page, Coming up) and from the chat opens the same card, built like the new promise sheet. Eyebrow "NEW REMINDER · NOAH", or "NEW REMINDER · JUST ME".
- Fields, top to bottom: WHAT (required); DETAILS (optional, any length); REMIND ME, when it pings, a day and a time, with "+ Add another time" for more than one ping; WHEN IT HAPPENS, the day of the thing itself, optional and only for reference, so a reminder can ping days before; For, a friend shown with their face and name, or Just me; Repeats, the same choices as a promise (F12).
- No Counts as and no place. A line above the button says "A reminder pings you. No stars, no streak." The button is Save reminder, then Cancel. In the chat, Cancel is replaced by "Make it a promise instead".
- Defaults: with WHEN IT HAPPENS set, REMIND ME is a week before at 9 AM; without it, the day picked at 9 AM (F11). Day and time use the same picker as a promise (F4).
- One friend per reminder in v1; a reminder for several people comes with groups in v1.1.

**F12 Regular promises**
- On the promise sheet the day row offers "Repeats": weekly on a weekday, every N weeks, or monthly on a date.
- Each date becomes its own promise. The next one shows in the day strip no more than 7 days ahead, and becomes a bubble on its day.
- Keeping one counts as catching up, so no rhythm nudge appears for that friend while the regular promise is being kept.
- Ending a regular promise removes future dates and leaves past ones as they were. Ending is never a miss.
- A regular promise has no end unless one is given ("until Dec 31", "for 4 weeks"). Beyond the 7-day strip it shows once, as the rule ("Call Rachel · every day · next today"), on the friend's page and in Coming up's Repeating section. Changing one date asks "Just this day" or "Every day from now" (Q27).
- A promise can be made for any future date. It shows in Coming up and on the friend's page, joins the strip in its last 7 days, and gets a reminder 7 days before and on the morning, both editable (Q27).
- Coming up (its own tab) shows a regular promise once, as its rule, under Repeating, and its next date in the 14 days (F4). A month calendar view is v1.1 (Q27).
- Missing one date is a miss for that date only. A missed day of a daily or regular promise does not come back as an extra nudge; the next day's is already there (Q23 e).
- Skipping a date before its day is free, once in a row. A second skip in a row asks whether to end the regular promise.
- A regular promise's reminder (Q33 i): the regular promise holds one Remind me switch and its ping times, for every date from now. Each date gets its own linked reminder as it's made, 7 days ahead. Switching it off stops the pings of every date from now, including dates already made; switching it on again brings them back. Changing one date's reminder asks "Just this day" or "Every day from now", like changing a date. Calling off one date removes that date's pings; ending the regular promise removes future dates and their reminders. The switch is on the regular promise's card, opened from its bubble, the friend's page or Coming up › Repeating.
- Moving one date onto a day that already has a date of the same regular promise is not allowed; the app offers to skip this date instead.

**v1.1 features (specs written after v1 is in testers' hands):** F13 invite and link, F14 nudge a friend, F15 shared promises For and With (including regular ones), F16 groups up to six, F17 mute. The rules are already written on the board in section 29, card "For or With (decided)". A With promise is the maker's real commitment, but until someone joins the maker can call it off for free, even on its day; at its time with nobody joined the maker is asked "Did you go anyway?" (Yes: kept, as a promise to yourself; No: it ends, no cost) (changed 2026-12-04, see Social rules below); asking ("Dinner Saturday?") is a nudge and commits nobody (Q13). The v1.1 spec decides whether a promise from a friend's "I'm in" and "No need, thanks" stay sheet buttons or become drops (Q11).

**Linking rules for v1.1 (decided, Q15):**
- An account is identified by its sign-in, which nobody else ever sees. Display names are not unique and do not need to be.
- No usernames, and no lookup by phone number or email. The only way to link is a single-use invite link that expires after 7 days.
- Both people confirm. The person who opens the link sees the inviter's name and avatar; the inviter then sees theirs and confirms it is the right person.
- A link is one shared thing. Either person can remove it, it is removed for both, and nobody is notified.
- A friend's history shows what you did with them (any bubble done), your promises (kept, broken, called off) and rhythms that ran out. Nudges from Nudge that passed or were skipped are not shown; they are kept only for the 30-day no-repeat rule.
- Your history with a friend (stars together, catch-ups, pips, past promises, tagged notes) belongs to your friend entry and is never touched by unlinking. Linking again reconnects the same entry, so everything is still there.
- On unlink, an open shared promise stays with everyone who was in as an only-you promise, and its "Coming to you" card disappears for anyone it was merely for.
- Removing a friend is different: it deletes your entry and your history with them, after a confirmation.

**Social rules for v1.1 (decided 2026-12-04; written into F13 to F15 when specced).** Designs: `nudge-explore-social.pen`, board "Bubble states · who sent it, who it's about".
- Invites: the same single-use link can be shown as a QR code to scan in person.
- How bubbles read: Nudge's own idea is a clear bubble with a NUDGE line and the person chip for who it's about (F3). A nudge from a person has the person inside the bubble and their words in quotes; "MOM ASKS" wants an answer, "NOAH SAYS" is a hello. Promises keep the handshake; a shared promise shows its people on one chip (below). No feed.
- A person's nudge arrives sealed ("Someone sent you a nudge"): popping it opens a full-screen reveal of who it is; several waiting play one after another.
- Answers to an ask: I'm in (it becomes a shared promise), Another day (it leaves your Today and waits on their page and in Coming up until they answer), Can't this time (it goes away, no cost). A hello: send one back (hug, high five or wave) or pop it; there is no reply to a reply, and a hello never stops a day clearing.
- Timing: a friend's nudge arrives right away; before 6 pm (their time) it's on today's board, after 6 pm on tomorrow's, and the sender is told which. A nudge whose time comes before tomorrow ("Drinks at 8?" sent at 7 pm) goes on today's board anyway; it ends at its time at no cost, so it never stops today clearing. Unanswered, an ask goes to the check-in like any row and needs an answer there, except an ask with a time that has passed: it ended at its time and never goes to the check-in. A nudge with a time ends at that time at no cost to anyone, and only these get the warble-then-glitch look (Designs: `nudge-explore-social.pen`, board "a friend's nudge with a time").
- A shared promise is one bubble; each person's half (in, done, called off, stars, pips, streak) is their own. Either person's Done marks both, and the other can say they weren't there. Joining stays open until the plan's time, or until the end of its day if it has no time; until someone joins, the maker can call it off at no cost (`released`), and at that point is asked "Did you go anyway?" (in the check-in if it had no time) (yes counts as a promise to yourself). Changing its day or time on the day needs both: the one who asked loses the Kept your word bonus, the one who agreed keeps theirs, nobody loses a pip or streak; a change asked for and unanswered by the plan's time is a no.
- A shared promise's person chip: at most 3 photos, then first names or nicknames, "Sam & Priya" when it fits, otherwise "Sam +2" (only one "+N"). You never appear on your own chip. The first person who joined leads (before anyone joins, the first person you invited), and the photos follow the same order. Two people with the same first name both get a last initial ("Sam P."). A long name is cut at the end with "…"; the "+N" and the status are never cut. A photo shows only "hasn't answered": faded, with a dashed edge. No badges on photos: they're hard to read at this size (Microsoft Fluent advises against them). The end of the chip says where things stand: nothing when it's private (only you know), a clock when it's shared and waiting, "1 of 3" when some are in, a green check when everyone's in. Someone who declines leaves the chip and the count. VoiceOver reads it in full: "Sam, Priya and Leo. Priya joined, 2 invited".
- Sending a nudge or a hello to a friend counts as reaching out: stars like a text (5), progress toward that friend's next pip, it keeps their rhythm and counts as showing up for the streak, within the usual limits (once per friend a day, 400 stars a week, one pip change per friend a day).
- Everyone keeps their own score, from their own side: a shared promise kept gives each person the kind's stars plus their own Kept your word bonus, and pip progress with each other person in it; someone else calling off costs you nothing.
- Groups (3 or more people): a kept promise earns one star award, not one per friend. Calling off your part of a group promise costs your streak but no pips; a one-to-one shared promise called off still costs the pip.
- A promise for a friend is private by default; "Let Priya know" shows her a small "Coming to you" card, not a bubble. There is no "let them know" on promises to yourself.
- Unlinking keeps each person's history, and both keep the talk inside shared bubbles. Deleting an account removes that person's rows only (their place in each shared bubble, what they added to it, their history); the bubble stays for everyone else (section 6).

**Plans (later; journeys you make, quests Nudge offers).** Designs: `nudge-explore-social.pen`, board "journeys and quests".
- A plan is ordered steps; each step is a bubble, and only the current step is on Today (quests are the exception below: each step shows on its own day). Plan steps look like any bubble plus the violet trail to the next steps.
- Private by default; inviting a friend shows them only the steps they're in.
- Steps stay in order: a step's day can't be before the one above it; moving a step past the next asks "Move the later steps too?". "Already done" works out of order. A plan can be changed any time, except a step that's a promise on its own day, or a step shared with a friend (they're asked first).
- Quests are weekly. On the first open each Monday a full-screen moment offers three quests, each saying how many steps it has; "None of these? Make your own plan" opens the chat to make a plan instead (no reroll), and "Not this week" skips. A quest's steps can't be edited.
- After picking, each step gets a day up front (Nudge suggests; days before the step above can't be picked, the same day is fine). A step is a bubble on Today only on its day, with a gold compass stamp and "QUEST · STEP 2 OF 3". Quest steps use the plans' dotted trail, in gold: steps on Today together are joined by it in order, and a finished step shrinks to a small gold tick on the trail. Moving a step later is allowed, never before the step above; moving past the next asks to shift the rest.
- A step whose day passes waits in the check-in like any bubble: "Move it" offers the days left this week, and "Let it go" (the only choice once the week is over) ends that step; both cost nothing. Left unanswered, it counts like any unanswered row. If the week runs out, the quest ends at however far you got, with no other penalty; the reward comes only when every step is done.
- The quest's progress is the first card in Coming up's plans row: gold, a Mon–Sun row of dots, days left, and its hidden reward. Sunday a full-screen moment wraps the week. Designs: board "Exploring · getting to Coming up".

## 9. Guardrails

Instructions are preferences. Everything below marked **enforced** is checked by software, not by asking an agent nicely.

### The five layers
| Layer | What we do |
|---|---|
| 1 Instructions | One `CLAUDE.md`: stack pins, run and test commands, the words in section 3, the never-list below. Under 150 lines. |
| 2 Approvals | Shell approvals stay on. No skip-permissions mode. Agents cannot read `.env` files. |
| 3 Hooks (**enforced**) | A pre-tool hook blocks: force push, push to main, `prisma migrate reset`, any `DROP` or `TRUNCATE` outside the test database, and any command naming the production database URL. |
| 4 Outside the agent (**enforced**) | Branch protection on main: pull request required, all checks green, no force push. Secret scanning before commit and in CI. The agent's database user cannot connect to production at all. |
| 5 Isolation | Agents run with their own least-privilege credentials. Never the founder's cloud account or production keys. |

### CI gates on every pull request (**enforced**)
- Backend: typecheck, lint, unit tests, integration tests against a throwaway Postgres, dependency audit.
- iOS: build and unit tests. UI smoke tests only through the test backend.
- Contract: the generated Swift client is up to date with the OpenAPI file.
- Swift: `swift format` with the rules in `apps/ios/.swift-format`. Compiler warnings in the app's code fail the build, including the generated client, which is compiled with it; a generator update that adds a warning is pinned back or fixed before it merges.
- Not yet enforced: a breaking-change report (oasdiff) compares the PR's OpenAPI file with main's. It becomes a fail at launch (below).
- Size: a fail, with an exception only the founder can grant (the label alone, no written reason). If hand-written changes exceed 400 lines, CI fails unless the founder adds the `size-exception` label to the PR. Generated code, migrations, and the generated Swift client do not count toward the 400. The 400 is a heuristic for "still reviewable in one sitting", not an industry standard. A big change is split into stacked PRs (below), not split artificially to get under the number — gaming the count defeats the check.
- Images: fails if an image over 200 KB is added. The one exception is the app icon (`AppIcon.appiconset`), up to 1.5 MB: Apple requires it at 1024 pixels, and its photo-like art can't get under 200 KB without visible loss.
- Tests refuse to run unless the database name ends in `_test`. This rule exists because of the Nov 5 incident.

### Testing by stage
What's worth testing changes as Nudge grows; the rules for each test (CLAUDE.md, "Tests") don't.
- **Skeleton (now).** Cheap checks, and tests only at the public edges (the API, what the screen shows), so the insides can change freely. Protected: sign-in, the database, the API contract. The API breaking-change check only reports, since no old app version is in use.
- **Features (phase 2).** Every route that returns a user's data has a two-account test that the other user is refused (F1). The rules in `src/rules` (day, streak, star limits and pips) get property tests (fast-check: a rule stated once, checked on hundreds of generated dates and time zones) and a mutation report (StrykerJS, on changed rule files, a report on risky PRs, not a gate). Both are added by the first feature spec that puts a rule in `src/rules` (F3 or F7), not before. Migrations get Squawk (F1). **Demo accounts:** staging and the Mac get named demo accounts whose data comes from a script of scenarios (for example a friend whose rhythm is overdue, a promise due today, a 30-day streak), with both sides of every relationship, so a social interaction can be seen from each account. One command rebuilds them; a tricky case found while testing becomes a new named scenario. They need stable sign-ins that work only on staging and the Mac, never production; the first feature that needs test scenarios builds them (F1, "Later"). Hand-made test data can live beside them, and staging is never wiped for a restore rehearsal after phase 1.
- **Launch (the first public App Store release; real users, older app versions on phones).** Production is already on Supabase Pro: it moved before phase 4's testers (setup S2b). The breaking-change check fails the PR; a breaking change needs the founder's exception. A handful of end-to-end journeys (sign in, see Today, finish a bubble, still there after relaunch) run in the simulator on every merge to `main`, against a local copy of the API on the CI machine with the test sign-in (the deployed staging API always refuses test users). AI features get evals: 20 to 50 real cases, run nightly, not on PRs. **Production demo accounts** (for App Review, screenshots and demos) are ordinary Sign in with Apple accounts: their data is made by using the app, never written to the database by a script; they are marked as demo, so real users never see or reach them and the product-market fit report leaves them out; and production never has a shortcut sign-in. Specified before App Review.
- **Growth (more people, slower checks).** Only when PR checks take more than 10 minutes: affected tests on PRs, the full suite after merge. A monthly look at the suite: test count, PR check time, flaky rate, tests deleted.

### Test sign-in
Builds run from Xcode get a test sign-in (Supabase anonymous sign-in), so the simulator and UI tests can sign in without Apple. Three locks keep it off real users: anonymous sign-ins are on in the staging Supabase project only; the button is only in the Debug configuration, and CI checks the Staging and Production builds don't contain it; and the API refuses anonymous users unless both `ALLOW_TEST_SIGN_IN=true` and `APP_ENV=local` are set, which only the Mac does (a deploy never sets `APP_ENV=local`, so a copied flag or a missing `APP_ENV` means no). Decided 2026-12-02; details in `specs/001-skeleton/spec.md` (S2).

### Working rules
- **One spec, then one task, then one small pull request.** Spec, tasks and code are reviewed together.
- **Stacked PRs are how a big change is split.** One task = one PR, each PR based on the last one, merged bottom-up. Review each small piece in order instead of one giant diff at the end. If a change is legitimately over 400 lines (generated client, migration plus its tests, a large refactor), it is reviewed as an exception with a reason, not failed by CI.
- **One builder at a time until the skeleton is done.** After that, at most two, in different modules.
- **Main is never repaired forward.** A red main is reverted first, then fixed on a branch.
- **You review every diff.** An agent's "done" is not a review.
- **A mistake made twice becomes a check:** a lint rule, a test, a hook or a CI step.
- **A new table, route or dependency needs a line in a spec first.**
- **Rules are tried on the phone prototype,** never on hand-built simulation pages (decision log 2026-12-01).
- **Done means** the acceptance criteria pass and the flow works on a physical iPhone, not only in the simulator.

### Never
Commit secrets. Delete or weaken a failing test to get green. Edit the production database by hand. Add a surface (web, helper, worker) that is not in section 4. Call an AI model from the phone.

## 10. Build order and exits

| Phase | What | Exit |
|---|---|---|
| 0 Spec and screens | This file reviewed. One clean set of final screens made from the board. Today motion prototype tuned on a phone. | Every blocking question is decided (the answers are in `docs/history.md`). Every v1 screen and state has a named frame. The motion numbers are written into the Today spec. |
| 1 Skeleton | New repo, CI gates, staging and production, auth, empty database, Sentry, TestFlight from CI, health checks, backup and restore. No features. | A signed-in empty app installs from TestFlight. A staged error shows in Sentry. A restore into staging has been done once. A rollback has been rehearsed (deferred, decided 2026-12-03: before anyone other than the founder installs a TestFlight build, or before the App Store launch, whichever comes first). |
| 2 Core loop | F1 to F7, in that order. | You use it daily for a week with your real friends and nothing is lost. |
| 3 The rest of v1 | F8 to F12. | All section 8 criteria pass. |
| 4 Testers | 5 to 10 people. Watch them use it; fix confusion, not requests. Measure product-market fit (below). | Each tester completes the core loop without help. |
| 5 Social | F13 to F17. | Two testers complete a shared promise end to end on two phones. |

### Measuring product-market fit (phase 4)

Product-market fit means testers keep coming back on their own because Nudge solves a real problem, and would miss it if it went away. Downloads and sign-ups don't count. Weeks count from the day a tester gets v1; nothing here can be measured before.

- **Week 1, getting started.** A tester has started when they have added friends (inner circle first), set a rhythm for each, finished one bubble and answered one check-in. A tester who stalls at a step shows that step is the problem: ask them which step felt hard; don't guess.
- **Weeks 2 to 4, coming back** (the real test). Per tester, per week, without prompting them: at least one bubble done a week, three weeks running; check-in days answered, against days that closed unanswered; pips going up for at least some friends; note lines written and tagged to a friend (timely nudges starve without them).
- **End of week 4, the Sean Ellis question.** Ask every tester: "How disappointed would you be if Nudge disappeared tomorrow?" (Very, Somewhat, Not). 40% or more saying Very is the signal. Then ask "What would you miss most?": the check-in, knowing who's due, or pips means the loop works; only the streak or stars is a weaker signal; nothing specific means no fit yet, even if use looked fine. Also ask which kinds of bubble get done and which never do.
- **The 40% is the signal we watch, not the exit.** Phase 4's exit stays "each tester completes the core loop without help".
- **Where the numbers come from.** Our own database, as a weekly read-only report; no analytics or tracking service in the app, and no tester data sent to one. The report only reads production and is run by the founder, since agents never reach production (section 9). So the feature specs that touch bubbles, the check-in, pips and notes keep what it needs: when each bubble was done and its kind, whether each check-in day was answered or closed unanswered, each pip change with its date, and each note line with its friend tag. The report itself gets its own short spec before phase 4.

Risks to watch:
1. **The daily rule feels like nagging.** Every bubble needs an answer. If testers feel nagged, weeks 2 to 4 show it; don't explain it away.
2. **Notes run dry.** If almost no note lines are written, timely nudges have nothing to work from; the fix is in onboarding and the note prompt, not more notifications.
3. **Cold start for social.** v1 works with no friends on the app; v1.1 needs a friend to install it too, so the first shared promise has to feel clearly better on the first try.

What would change the answer:
- Few testers get started in week 1: the problem is onboarding and the first bubble, not fit. Fix the first session before judging the product.
- Few come back in weeks 2 to 4, but many say Very disappointed: they value it and something in the daily loop gets in the way. Ask what, and look at the daily rule first.
- They come back, but fewer than 40% say Very disappointed: a nice habit, not a must-have; the problem isn't painful enough for this audience.
- Group challenges are not built or counted to test fit; "challenge" exists only as a reroll option for a nudge idea.

## 11. How we work, feature by feature

### Before the first feature
- **One clean set of final screens.** Done: `nudge-v1-final.pen`. One frame per screen and state, with fixed names such as `UpNext/default` and `UpNext/holding`, all redrawn to the rules card at the top of the file. Each feature spec links the frames it implements.
- **Design values come from the file, not from pixels.** The builder reads the pen.dev file for exact colours, sizes and radii. They are written once to `design/tokens.json`, and Swift constants are generated from it. Pasted screenshots are welcome as extra reference.
- **A small component library (Q28).** NudgeUI, one Swift package in the iOS app, holds the design tokens (colours, type, spacing, radii, glass, motion) and about a dozen components drawn from the final screens, each with a SwiftUI preview for every state and shown together on one gallery screen in a debug build. A component is approved by Tim in its own small pull request (the code, screenshots of every state, the matching component on the board's Components page), then locked by snapshot tests. Screens use only NudgeUI components and tokens (CLAUDE.md, "UI components").
- **A flow list per feature**, inside its spec: "tap bubble → sheet → save → Coming up". This is the storyboard. Nothing creates it automatically.
- **Motion is prototyped, not drawn.** Bubble drift, the spin and the celebration do not show in a screenshot. Up Next is built first as a throwaway prototype on a phone, tuned by feel, and the numbers are then written into its spec.

### The loop for each feature
1. **Spec.** The founder names the next feature. The builder drafts `specs/NNN-name/spec.md` (30 to 60 lines) from this file and the linked frames, and asks about anything unclear. The founder edits and approves.
2. **Tasks.** The builder writes `plan.md` and `tasks.md`. Each task is one visible behaviour, 15 to 30 minutes of work.
3. **Build.** One task per session, started with a short prompt such as "do task 3 of specs/002-friends". The result is one small pull request with a simulator screenshot attached.
4. **Review.** The checks in section 9 run. The founder reads the diff, compares the screenshot with the frame, and merges or comments.
5. **Phone check.** At the end of the feature the founder runs its acceptance criteria on a physical iPhone.

If building shows the spec is wrong, the spec is fixed and committed first, then the tasks are regenerated.

### Reviewing
- The GitHub pull request page is the place of record: diff, check results, screenshot and comments together.
- Neovim is home base for review and editing. The founder uses Neovim; `gh pr diff`, diffview.nvim and octo.nvim cover review in the terminal. Claude Code runs in the terminal, separate from the review tool — the agent writes, the founder reviews its output in Neovim.
- Cursor / VS Code is an optional second tool for a GUI diff on a specific big PR, not a replacement. SwiftUI previews and running on a real iPhone still need Xcode.
- Xcode is needed to build and run on the simulator and the phone, not to edit.

### Tasks and docs
- No Trello or Jira yet. `specs/NNN-name/tasks.md` is the plan. GitHub Issues / GitHub Projects is the board if a visual one is wanted — PRs link to issues automatically, and closing a PR closes the task. A separate board would become a second source of truth that drifts from the specs.
- Technical docs live in the repo, not in a separate wiki. Per feature: `spec.md` (what/why, acceptance criteria), `plan.md` (how, data, API), `tasks.md` (checklist). Plus the OpenAPI file as the contract, the `rules/` tests as executable docs for tricky logic, an ADR only for a big hard-to-reverse decision, and one README / runbook at the repo root (how to run, deploy, roll back).

## 12. What carries over from the current repo

| Keep | Leave behind |
|---|---|
| Bundle ID `so.trynudge.app`, the App Store and TestFlight setup, the domains | The web app |
| The landing site, unchanged | The Mac helper and message sync |
| The Railway deploy pattern: migrate before deploy, `/health/ready` | Shop, star purchases, equipped looks |
| The rule that tests can never reach a real database | Chat, relay, device pairing, user keys |
| AI call logging with daily and monthly caps | Recap, photo moments, moves |
| The starter looks that already exist, as image files | The avatar generation worker and its tables |
| The idea of a regular promise and its date rules | 30 or so of the 41 tables |
| The "one word per thing" habit | The 65 briefs, replaced by this file and `specs/` |

The old app gets no new builds: the new app takes its bundle ID `so.trynudge.app` in phase 1, with a new App Store record, because the old app was only ever installed from Xcode and never had one. Once the new Nudge is on the founder's phone from TestFlight, `Timmichi/nudge-ai` is archived and the old API and database are shut down after one last encrypted backup; the landing site stays up. Existing data: the new app starts empty, and a one-off import of friends and notes is written once F2 and F8 exist (Q6).

## 13. Open questions

Each needs your decision. Nothing here is decided by an agent. Answered questions are in `docs/history.md`; a "(Qn)" in the sections above marks the rule that question decided. Board names below are history: the exploring boards were removed on 2026-12-01.

**Q14. The later avatar style.** Decision: OPEN; doesn't block v1 (v1 avatars are picked from the looks that already exist, Q7); decided before the avatar feature's spec. You named B1 and B1.1; I could not find a sheet with those labels, so point me to it when we get to that feature.

**Q17. What is left from sections 33 to 36.** Decision: OPEN for (g) and (j), which don't block phase 1 and are settled in the F3 and F6 feature specs; the rest is decided, removed or moved. (c) the broken-promise pill shows once on the first open after midnight and leaves after 6 seconds or a tap (superseded 2026-11-30: a break is shown in the check-in that settles it, F7); (d) the win-back price in stars (removed 2026-11-30 with win-back); (f) a promise covering several days moved to v1.1 on 2026-12-01 (founder: "Let's save … a promise covering several days for … V1.1 … can't a recurring promise technically do what this is doing?"); its proposed rules (locked from its first day, broken if not done by midnight after its last day, stars for each day together up to 7) wait for that spec; (g) the Did it drop uses the kind's words ("We talked", "He has it"). (i) Show up now: founder direction (2026-11-26) is that it opens a sheet that encourages you to text, call, or go and do the thing, and to come back to the app when you're done; picked 2026-11-26: one sheet for each of the seven kinds plus the welcome-back sheet (C), in the final screens' Show up now group; this pulls opening Messages, the phone and Maps from the later list into v1; (j) expression art for the held friend (hopeful, glad, let down).

**Q18. How Nudge makes money.** Decision: OPEN; doesn't block v1 for 5 to 10 testers; decided before a public launch. Founder direction (2026-11-26): free to use and useful for free; paid for things people understand as extra, such as special avatars, notes and AI memory kept past 30 days, and more AI use. Needs: what is free, what is paid, the price, and what the app does when the free AI is used up (today: the action bar saves plain text as a note after the daily cap). Research noted in the product-market fit plan (2026-12-01): free for 10 to 15 friends, one paid tier at about $4.99 a month; nothing decided, and pricing is not tested with the v1 testers.

**Q19. Stars: prices and what they buy (v1.1 and later).** Decision: OPEN; v1.1 and later, doesn't block v1. The limits are decided (F7). Proposal for later: stars buy only things that cost Nudge nothing per use (avatar items drawn once, the streak restore); anything with a real cost each time (a new AI avatar, more AI) is money, never stars; colours stay free; worn items 300, held props 600, streak restore 300, seasonal 1,000 to 1,500; emotes earned by the friendship, not bought. Avatar items use way 2 (each item drawn once per pose and placed on the avatar), the founder's pick; a throwaway test app, built after phase 0 and capped at 2 to 3 days (founder OK, 2026-11-26), proves whether it looks good before the shop is specced: 6 avatars, 4 poses, 5 items, passing if about 80% of combinations look right without hand fixes.

**Q29. Voice input that writes what you meant.** Decision: direction DECIDED 2026-11-30, details OPEN; doesn't block phase 1 or 2; decided before the F9 action bar spec. Founder: "I don't like it when you speak-to-text like that. It shows what you're saying as you say it … like how Wispr Flow does it, where you say it and it just shows that it's listening to you … There's an X where you can cancel what you were saying and redo it", "our voice-to-text engine should be able to be like Wispr Flow or Granola, where they do some transcription editing and put up exactly what your intent is". Proposal, drawn on the board "Exploring · how Nudge works next", section 2 b and b2: (a) the same mic everywhere (action bar, chat, "Tell Nudge how" under a draft, adding a line to a note): tapping it turns the box into a listening bar with × (throw it away), a waveform that moves with the voice, a timer and ✓ (done); no words appear while talking; after ✓, "Writing it up…", then the tidied words land in the box to fix and send; nothing is sent by the mic itself; (b) tidying removes filler words and false starts, keeps the last correction ("Tuesday, no, Wednesday" becomes "Wednesday"), adds punctuation and spells friends' names from the friend list, and keeps the user's own words instead of rewriting them in an AI voice; (c) pipeline: transcription on the phone with Apple's SpeechAnalyzer (iOS 26; the audio never leaves the phone), then the raw text goes to our API, where `claude-haiku-5-5` tidies it with the friend names; the alternative, audio sent to a cloud speech service, adds a vendor (a stack change) and sends audio off the phone. Open: (d) whether Apple's on-device speech model is allowed under "never call an AI model from the phone" (the rule is about AI services and keys; this is a system framework); (e) tidying becomes a fourth AI job in section 5 and counts toward the caps; (f) numbers to tune: longest recording, how long silence waits, how fast the tidy-up must be; (g) offline or capped: put in the raw words, marked as not tidied. References, for design only (check licences before reusing any code): Wispr Flow (iPhone keyboard, AI-polished dictation), Granola (the user's own notes steer the AI write-up and stay visible as theirs), and open-source dictation apps with an AI clean-up step: FreeFlow (MIT, Mac), OpenWispr (MIT; mic, voice detection, transcription, vocabulary fixes, clean-up, optional on-device polish), Handy (MIT), Blurt (MIT, by AssemblyAI), VoiceInk (GPLv3, Mac).

**Q37. Pausing, and how much grace.** Decision: OPEN; doesn't block phase 1; from the product-market fit plan (2026-12-01). How much grace a user gets, how long a pause lasts, and what happens to rhythms, promises and reminders while paused. A "today stays today" freeze was already turned down. Pause nudges for one friend (F5) already exists and is separate from this (now "Take a break" for one friend, `specs/003-friends/spec.md`).

**Q23 c, what is left. Does today's card turn maroon after 6 pm?** Decision: OPEN; decided in the F3 spec. Q23 (c) taught the daily rule in three places; the third, a "2 left today" count by the date that turned maroon from 6 pm with the flame's pulse, was replaced by today's card ("done / total", Q24). The onboarding screen and the 6 pm notification stay (F3). Still to decide: whether today's card itself turns maroon after 6 pm.

**Q38. The talk inside a shared bubble.** Decision: OPEN; v1.1. Three layouts drawn (board "a nudge between friends"): talk under the plan, a chat with the plan pinned on top, or folded into one row.

**Q40. Quests.** Decision: mostly DECIDED 2026-12-04 (the rules are under Plans in section 8); OPEN: what a finished quest gives.

**Q41. New avatar poses.** Decision: OPEN; blocked. Poses beyond the one standing pose need new art; Higgsfield has 0 credits on the Free plan (checked 2026-12-04).
