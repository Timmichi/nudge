# 003 Friends and rhythm (F2): spec

Status: APPROVED by the founder (2026-12-06: "API looks good. Go ahead. I approve all the changes too."), with every
recommended answer below and taking a break. The behaviour comes from `nudge-rebuild-spec.md` F2; this file only adds
what building needs.

## What you can do when F2 is done

1. Friends tab → search ends with "Add … as a friend" → name (or "Add from Contacts", see "Names and contact
   photo") → "How close are you?" (Inner circle, Close friends,
   Good friends, Keeping in touch) → the rhythm shows under it, already set (every week, 2 weeks, month, 3 months),
   changeable to any rhythm or None → optional birthday → optional pronouns (see "Pronouns") → the friend is in the
   list at once.
2. The list opens on "Who needs you": Needs you, This week, Everyone else, each row with the tag (F7) and what to do next ("The list").
3. Holding a row opens its menu: change rhythm, take a break, edit, delete. ("We caught up" needs bubbles, so it comes
   with F4.)

**Closeness is asked, and from 2026-12-30 kept** (Tim; not built yet). "How close are you?" is easier to answer than
"how many days?", so the app asks it and fills in the rhythm (7, 14, 30 or 90 days). Until 2026-12-30 the server stored
only the rhythm (decision 2026-12-06), because nothing else used the answer. Now the Friends list uses it:

- **Closest first.** The list gets one more order, "Closest": Inner circle, Close friends, Good friends, Keeping in
  touch, then friends who were never asked. Inside each group the order is Who needs you's. The list still opens on
  "Who needs you".
- **It's only what you said.** Nudge never works closeness out from how much you do or record, and the ⋯ menu can
  change it. Changing it never changes the rhythm.
- **The rhythm is optional for close friends.** Under Inner circle and Close friends one line says so: "Talk most
  days? Pick None and Nudge won't ask." They still start on every week and every 2 weeks. Not chosen: starting Inner
  circle on None, because someone who adds their closest people first would get an empty Today.
- **For Tim's OK before it's built:** one new column, `friends.closeness` (`inner_circle`, `close`, `good`,
  `keeping_in_touch`, or empty for a friend who was never asked); `POST /friends` and `PATCH /friends/:id` take it and
  `GET /friends` gives it. No new table. The list's look is drawn first.

## The tables

**`friends`**: one row per friend you keep up with.

| Column | Type | Why |
|---|---|---|
| `id` | uuid, made by the database | Same kind of id as `users.id` (question A). |
| `user_id` | uuid → `users.id`, `ON DELETE CASCADE` | Deleting your account deletes your friends. |
| `first_name` | text, 1 to 60 characters | Only thing needed to add a friend. Two friends may share a name. |
| `middle_name`, `last_name` | text, 1 to 60 characters, or empty | See "Names and contact photo". |
| `contact_id` | text, or empty | The phone's Contacts identifier for this friend, so the photo is read on the phone. |
| `rhythm_days` | whole number 1 to 365, or empty | Empty means rhythm None: never overdue. See question C. |
| `last_caught_up_on` | date, or empty | Your local date. Empty until the first catch-up (F4). |
| `pips` | 1 to 5 | Going (2026-12-26): the tag replaced pips. Kept until no build in use reads it (`specs/008-stars-streak`, "The tables"). |
| `birthday_month`, `birthday_day` | 1 to 12, 1 to 31, both or neither | See question E. |
| `birthday_year` | optional | Only to say how old they turn. |
| `pronouns` | `she`, `he` or `they`, or empty | Optional, for counting and for the chat's words. See "Pronouns". |
| `created_at`, `updated_at` | timestamps | |

Not yet (each comes with its feature): contact handle, tags (below), birthday nudges on
or off (F5b), nudges a day and paused (F5).

**`pip_changes`** (going, 2026-12-26; replaced by `misses`, `specs/008-stars-streak`): append-only pips history, owned by the rules engine; F2 writes only the first row, "new friend".
Columns: `id`, `user_id`, `friend_id` (cascade), `from_pips` (empty for a new friend), `to_pips`, `reason`
(`new_friend` now; F7 adds the rest), `at` (when it counted) and `created_at` (when the row was written). They can
differ: a pip change settled in a later check-in counts on the day things happened.

**`friend_changes`**: append-only history of what you changed by hand, so an edit never erases the story. Columns:
`id`, `user_id`, `friend_id` (cascade), `kind` (`rhythm`, `break_started`, `break_moved`, `break_ended`; `tag_added` and `tag_removed` come with tags),
`from_value` and `to_value` (text, empty for None), `at` (when it counted) and `created_at`. Written in the same
transaction as the change. A name, birthday or
pronouns fix is a correction, not a change in the relationship, so it isn't logged.

Neither history table is ever edited; rows go only with the friend or the account. Every table has `created_at` and
`updated_at`, set by the database, history tables included: one rule, no exceptions (founder: "there should always be
a created-at whenever something is created"). A `set_updated_at` trigger moves `updated_at` (the API writes plain SQL, so
Prisma can't). Ids default to `gen_random_uuid()`: `uuidv7()` needs Postgres 18 and staging runs 17.12. A test on the
migrated database fails if a table lacks either column or the trigger, or a foreign key column leads no index.

**Indexes:** `friends (user_id)`; on both history tables `(user_id)` and `(friend_id, at)`. Every foreign key column
leads an index, so deleting an account or a friend never scans a table. Every query starts from "my friends"
or "this friend's history"; inside one person's few hundred rows, any other filter is instant without one.

## The API

All under `/v1`, signed in, and only your own friends: someone else's friend id is 404, never 403 (a two-account test
for every route).

| Call | Body | Answers |
|---|---|---|
| `GET /friends` | | 200 `{ groups: [{ group, friends: [...] }] }` in "Who needs you" order. See question G. |
| `POST /friends` | `{ firstName, middleName?, lastName?, contactId?, rhythmDays?, birthday?, pronouns? }` | 201 the friend. 400 for a bad name, rhythm, date or pronouns. |
| `GET /friends/:id` | | 200 the friend, or 404. |
| `GET /friends/:id/history` | `?after=` | 200 `{ items, next }`, newest first, 30 at a time, or 404. See "Friend history". |
| `PATCH /friends/:id` | any of `firstName`, `middleName`, `lastName`, `contactId`, `rhythm: { days? }`, `birthday`, `removeBirthday: true`, `pronouns`, `remove: ["middleName" \| "lastName" \| "contactId" \| "pronouns"]` | 200 the friend. Only the fields sent change. |
| `PUT /friends/:id/break` | `{ until? }` | 200 the friend, on a break. See "Taking a break". |
| `DELETE /friends/:id/break` | | 200 the friend, back from a break today; not on a break, nothing changes. |
| `DELETE /friends/:id` | | 204, to Recently deleted with everything of theirs. See question H. |

A friend reads: `{ id, firstName, middleName, lastName, shortName, contactId, rhythmDays, birthday: { month, day, year } | null, pronouns: "she" | "he" | "they" | null, pips, lastCaughtUpOn, onBreak: { since,
until } | null, status }`, one shared `Friend` schema in `openapi.json`. Requests never use null, because the generated
Swift client can't send it (a nil field is left out): a field left out means "no change" (PATCH) or "none" (POST:
no rhythm, no birthday, no year); clearing is said with a value, `rhythm: {}` for rhythm None, `removeBirthday:
true`, and `remove` for the optional name parts, the contact link and pronouns. A `birthday` sent in PATCH replaces the whole birthday, so `{ month, day }` with no year clears the year.
`status` is the row's one line in the spec's on-screen words ("Rhythm 3 days overdue", "Rhythm due today", "Rhythm due
tonight" from 6 pm, "Rhythm due Fri", "Rhythm due Dec 16", "Caught up Dec 3", "No rhythm"), worked out on the server in
your time zone. A rhythm counts from the last catch-up (or the day you added them, before the first one), or from the
end of a break if that's later. "Caught up" and the Everyone else order always use the last catch-up itself. Groups, as
in nudge-rebuild-spec F2: Needs you (overdue, longest first, then due today), This week (due in the next 7 days,
soonest first), Everyone else (longest since caught up first); ties go by first name, then last name. Every route needs your account (PUT
/v1/me), for your time zone: without it, 404.

## Names and contact photo

Decided 2026-12-06 (see `docs/history.md`).

- **Names:** first name required; middle and last optional. The app shows the first name nearly everywhere; the full
  name shows on the friend's page and in search. The add form shows First and Last; Middle is filled in from Contacts or
  added when editing.
- **Same first name:** when two of your friends share a first name, `shortName` adds the first letter of the last name
  ("Sam K."). With no last name to tell them apart it stays "Sam". Every other friend's `shortName` is the first name.
  The server works it out on every read (nothing is stored), so adding a second Sam changes the first Sam's short
  name too, and every screen says the same thing. A bubble's person chip shows the current short name; words already
  saved on a bubble keep what they said, as any saved words do.
- **Emoji in a name** (decided 2026-12-20): allowed and kept as saved ("Ingrid ❤️"). A name on its own, as a label
  (the page's title, a Friends row, a chip), shows as saved; inside a sentence, a notification, Nudge's chat lines, the
  titles Nudge writes and what is sent to the AI, the plain name is used, with emoji and decorative symbols taken out
  ("Take a break from Ingrid?"). A name that is only emoji stays as saved. The chat finds "ingrid" as "Ingrid ❤️".
  `docs/copy.md`, "Names in sentences".
- **Initials:** first letters of the first and last names ("SK"), or of the first name alone.
- **Add from Contacts:** fills in the names, the birthday and the link to the contact. The name can still be typed.
- **The photo lives on the phone:** Nudge asks for Contacts access once (full or "only these contacts"), keeps each
  friend's `contact_id`, and reads the photo from Contacts every time it shows them. No photo is ever uploaded, so the
  server never holds a picture of someone who didn't sign up, and a new photo in Contacts shows up on its own. A
  contact that's gone or no longer shared shows the initials; the friend keeps their link until it's changed.
- **No photo yet:** right after picking a contact with no photo, and on the friend's Edit sheet until their page is
  built (then as a quiet line there; never on Today), the app says "Faces are easier to spot than letters. Add a photo of Sam and it shows up here." with an
  **Add a photo** button that opens the contact card inside Nudge; back in Nudge, the face shows at once. Beside it a
  short looping animation turns an initials bubble into a face (drawn in SwiftUI, not a GIF; one sample face, kept in
  Drive with the other art masters). A friend typed in by hand is first found in Contacts, then linked.
- **Contacts access:** asked the first time you add from Contacts. If Nudge can't read the picked contact ("only
  these contacts" without it, or access off), the sheet says the photo won't show and links to Settings.
- **Existing friends:** the migration splits `name` at the first space: first word to `first_name`, the rest, trimmed,
  to `last_name` (empty when nothing is left).

## Pronouns

Decided 2026-12-22 (`docs/decisions/2026-12-22-pronouns.md`). Tim wanted the chat to answer "What's my ratio of
girls to guys?", stored on each friend and shown as pronouns, not as "girl, guy, other".

- **The row:** **Pronouns**, optional, with three choices side by side: She/her, He/him, They/them. Nothing picked is
  the default and is fine. It's a `NudgeField` holding three `ChoicePill`s, the same pills as the rhythm picker: white,
  navy when picked. No new component and no icon.
- **Where it's set:** Add a friend, on the "How close are you with Noah?" step, under Birthday; and Edit friend, under
  Birthday. Board "Exploring · pronouns on a friend" in `nudge-explore-social.pen`. Add from Contacts leaves it empty.
- **Changing and clearing:** tapping another choice moves the pick. Tapping the picked one again clears it, so
  nothing is picked. On Edit, Save sends only what changed: `pronouns` for a new pick, `remove: ["pronouns"]` for a
  cleared one. The row is the same height picked or not, so nothing on the sheet moves.
- **Fit:** 8 points between the label and the pills, each pill a third of the row, every choice on one line. The row
  comes last, so on a 402 x 874 screen it starts partly behind the buttons and you scroll to it: the buttons stay
  put and the fields scroll behind them, as `NudgeSheet` already does. Edit friend opens at full height.
- **Existing friends** start empty. Nudge never fills it in or guesses it: not from a name, a photo, Contacts or a
  note.
- **What reads it:** the chat. Its friend look-ups (spec 010, `tools.md`) can filter by it
  and count by it: "What's my ratio of girls to guys?" counts She/her against He/him and says how many are They/them
  and how many aren't set. For a friend the chat is about, Nudge knows them and may write "she" (2026-12-23). Nudge's
  other sentences, notifications and the titles it writes keep using names (`docs/copy.md`, rule 3), and nudges, the
  note reader and the friend page don't read it.
- **What the AI gets:** a look-up's counts, or the friends that matched, and the pronouns of the friends the chat is
  about (spec 010, decision 11). With none saved it is told so, and to use the name or "they" unless you or a note say
  he or she (2026-12-28: told nothing, it guessed from the name). They are never in the friends list sent with every message, and never sent with nudges.
- **Private:** only you see it. A linked friend never sees what you picked for them.
- **Not logged** in `friend_changes`: like a name, it's a correction, not a change in the relationship.

**API.** `POST /friends` and `PATCH /friends/:id` take `pronouns: "she" | "he" | "they"`: left out is none on POST
and no change on PATCH. `remove: ["pronouns"]` clears it; sending `pronouns` and removing it at once is 400
`bad_request`, as for the name parts. Any other value is 400 `bad_request`. Every friend reads with `pronouns: "she" |
"he" | "they" | null` (`GET /friends`, `GET /friends/:id`, and every route that answers with a friend). In code one
Zod enum, `Pronouns = z.enum(["she", "he", "they"])`, used by `AddFriend`, `ChangeFriend` (`Removable` gains
`"pronouns"`) and `FriendShape` (`.nullable()`). It is written into `openapi.json` where it's used, like the other enums
(a shared one would come out twice, `Pronouns` and `PronounsInput`), so the app has its own `Pronouns` with the same
three values.

**Migration** `0034_friend_pronouns` (the next number on main on 2026-12-22; if another migration merges first, it
takes the next free one):

```sql
-- A friend's pronouns (specs/003-friends, "Pronouns"): optional, only for counting and filtering. Every friend
-- already saved starts empty. Added NOT VALID and then validated, as in 0004.
ALTER TABLE "friends" ADD COLUMN "pronouns" TEXT;
ALTER TABLE "friends" ADD CONSTRAINT "friends_pronouns" CHECK ("pronouns" IN ('she', 'he', 'they')) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_pronouns";
```

Adding a column that can be empty changes no row, and the release before simply doesn't read it, so a rollback is
safe. Prisma: `pronouns String? @map("pronouns")` on `Friend`.

## The list

The line under a name on Friends says what to do next. The first of these that fits:

- A promise you missed that's still open, when it's what makes you late: "Call, 2 days late". It names what you promised, because catching up doesn't answer a missed promise.
- Late on their rhythm: "Catch up, 1 day late".
- A promise for today: "Call today, you promised".
- On a break: "Back Mon, Jan 11", or "Until you're ready".
- Due today: "Catch up today".
- Due later: "Catch up by Jan 5".
- No rhythm: "No rhythm".

The tag comes from the server, and the promise from the Today the app already has. Until Today has loaded, a friend shows the line for their rhythm; one on a break shows "2 days late". A long name wraps; the line stays whole.

## A friend's page

Tim, 2026-12-26, on the moving mock-up: "The friends page looks good." Decision: `docs/decisions/2026-12-26-a-friends-page.md`.

- **The top is a sky** with the friend in a big glass circle: their contact photo, or their initials. Their first name
  stands large and soft behind the circle, with the last name small under it. A long name gets smaller until it fits on
  its line; it never wraps or gets cut.
- **Swiping up** brings the sheet over the sky. The name moves up between the back button and ⋯, and once the sheet is
  at the top it's their small photo and first name there. Letting go halfway settles on the nearer end. Larger text
  makes the sheet's words larger, not the sky's name.
- **On the sheet, in order:** the tag and when they're due ("Drifting · 1 day late", "Caught up · Due Sat, Jan 9"); four
  actions, Caught up, Promise, Reminder and Note; Rhythm; on time and stars together; What Nudge knows; notes; what's
  coming up; what happened with them ("Friend history", below); Birthday with its nudges switch; Take a break.
- **What's there to see comes first, all of it one tap away:** What Nudge knows shows 2 and notes shows the newest,
  each with a row that opens the rest ("See all 8", "All 12 notes"). A part with nothing in it isn't there. With
  nothing known or written yet, one row says what to tell Nudge ("Tell Nudge something about Mia", "A job, a birthday,
  a food they can't eat").
- **Rhythm** opens the rhythm sheet, which also has Nudges a day.
- **Note** opens a new note that starts with their name. Left with nothing after it, it isn't kept.
- **What you do from here says so here:** the pill with Undo shows under the two top buttons, also for a promise or a
  reminder opened from the page.
- **⋯** has Edit, Show initials (or Show photo) and Remove. The switch is only there for a friend with a contact photo.
  It changes their face everywhere in the app and is kept on this phone, next to the photo itself; a new phone starts
  with photos.

Later: the friend's avatar standing in the sky instead of the circle, once friends are linked and have one.

## Friend history

A friend's page lists what happened between you, under what's coming up ("With Leo"; Tim, 2026-12-26: "definitely list everything
in Leo's history"). It's built from rows that already keep their dates, never copied. The latest 5 show, then the rest a
page at a time; with nothing yet, there's no section. Newest first, by Nudge day (3 AM). Each row has a day and, when it
added any, its stars with this friend:

- **What you did:** "Called", "Texted", "Met up". When a bigger thing that day took the stars, the row shows with no number.
- **A promise you kept:** "Kept your word: lunch", its stars and the bonus in one number. Kept after its day: "Kept late:
  lunch", on the day you did it.
- **Late:** "Late catch-up", "Due Wed, Dec 30": every due day that passed. It stays after you catch up, and goes if you
  log something for that day later. A missed promise made for that day says it instead, in one row.
- **A promise you didn't keep:** "Missed: call Leo" until you answer it, "Let go: call Leo" once you let it go.
- **A promise that cost nothing:** "Leo cancelled: dinner", "Called off: dinner", on the promise's day.

Tapping "13 of 16" on the page scrolls down to this list and opens it past the latest 5, back through all 90 days, with
late and missed ones in amber. There's no separate list of the ones you missed. With nothing in the list, the number
isn't a button.

A thing done with several friends is on each one's page, with that friend's stars. Undone, deleted and wiped things don't
show, nor do nudges you skipped or let pass, because they were only suggestions (decision 2026-12-06, as in
`nudge-rebuild-spec.md` F13). In v1.1 a shared bubble a person sent you and you declined is that person's answer
(`bubble_member`), not a skipped suggestion, so it shows.

## Taking a break from a friend

The founder (2026-12-06): "It shouldn't be a delete... more like an archive or a hide feature... not give nudges for
that person and not penalize you... keep all the settings... that person just goes to the bottom... like an expand
button." Approved the same day with the name "Take a break" and birthday nudges off during a break.

- **One action**, "Take a break", in the friend's ⋯ menu. It replaces F5's "Pause nudges for that friend", so there is
  one pause, not two. Everything about the friend (rhythm, birthday, history) is kept.
- **While on a break:** no nudges and no rhythm nudges (F5); the rhythm clock stops, so the friend has no due day; birthday nudges are off
  (F5b). Promises already made with them stay, because you made them: the break sheet lists them, and each can be
  called off from there (F4). One you keep counts as usual, and one you miss still makes you late.
- **It can't save the flame** (Tim, 2026-12-26: "yes, a break should put the flame out"): taking a break from a friend who is
  due today or late puts the flame out, and the sheet says so before you confirm. It starts again at 1 the next day.
  From a friend who isn't due, a break costs nothing.
- **Length:** 2 weeks, a month, 3 months, or "Until I'm ready", counted from Nudge's today. When it ends, the friend comes back quietly and the
  rhythm counts again from that day, so they're not overdue the moment it ends.
- **A rhythm nudge left open when the break started** comes back as the same nudge, with the words it had, on the new
  stretch: due a whole rhythm after the day they're back, and on Today from the day that stretch shows
  (`specs/006-nudges`, "The rules"). Weekly Noah, back on Monday: due the next Monday, on Today from Saturday, even if
  he was overdue before the break. Ending the break by hand gives it the new dates at once. For a break that runs to its
  day, the nightly job does it before that day starts, and for a friend in Recently deleted then, restoring them does. A
  nudge still waiting in the check-in for a day before the break is asked about as usual, and gets the new dates if that
  check-in closes with no answer. Move to today puts it on Today at once, with the new due day.
- **Friends list:** a fourth group, `taking_a_break`, last; the app shows it folded ("Taking a break (2)"), closed by
  default. Its status line is "Taking a break until Jan 5" or "Taking a break".
- **Private:** a linked friend never sees it.
- **Schema:** `friends.break_started_on` and `friends.break_until` (local dates, or empty). `break_until` is the day
  they're back; empty with `break_started_on` set is "Until I'm ready". A friend is on a break from `break_started_on`
  until the day before `break_until`; after that the dates stay, so the rhythm counts from the later of
  `break_until` and the last catch-up.
- **API:** `PUT /friends/:id/break` with `{ until }` starts a break (`until` a day after today, left out for "Until I'm
  ready"; the app works out 2 weeks, a month or 3 months); `DELETE /friends/:id/break` ends it today (not on a
  break, including a retry after it ended: nothing changes). Its own
  resource, so `PATCH` stays the friend's own fields. Starting writes a `friend_changes`
  row `break_started` (to the end day, or empty); ending by hand writes `break_ended`. A break that runs to its day
  ends by itself, and the history reads its end from the latest `break_started` or `break_moved` row. Changing the
  end of a break that's already on keeps its start and writes `break_moved` (from the old end to the new).
- Separate from Q37 (pausing the whole app), which stays open.

## Answered (2026-12-06, all as recommended)

- **A. Friend ids:** plain UUIDs, the same as `users.id`.
- **C. Rhythm:** any number of days, 1 to 365, with 7, 14, 30 and 90 as the quick picks.
- **E. Birthday:** month, day and optional year as three columns.
- **F. Contact photo:** not in the first F2 build; added the same day, see "Names and contact photo".
- **G. List order:** the server groups and orders the list.
- **H. Deleting a friend:** changed 2026-12-07 (`specs/005-promises/spec.md`, "F2 follow-up"): the friend goes to
  Settings → Recently deleted for 30 days with their promises, notes and history (`friends.deleted_at`), hidden
  everywhere, restorable, then deleted for good by a nightly job or at once with "Delete now". Adding the same contact
  or name within 30 days asks "Bring back your history with Sam?". Taking a break is still the gentle option.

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
- Two friends with the same first name and last initial (Sam Kim, Sam Khan) both show "Sam K."; show more of the
  last name if that ever happens to a tester.
- A friend typed in by hand who isn't in Contacts at all: Add a photo finds nothing to link. Offer "New contact"
  (filled in with their name) if a tester runs into it.
- A second phone: a contact link is the identifier on the phone that made it, so another phone would show initials.
- Contact handle; "Goes by" (a nickname shown instead of the first name); birthday nudges switch (F5b); nudges a day and pause (F5); "We caught up" (F4).
- Friend history: note lines tagged to the friend, and changes made by hand (their rhythm, breaks).
- The tag in the list order: Far away first, then Drifting, then soonest due (F7).
- Pronouns: more choices (she/they, he/they, your own words) if a tester asks. The note reader using a friend's
  pronouns to tell who "she" is in a note is a new use, so it needs Tim's OK first.
- Drop `friends.name` and its trigger once no running or rollback-target release reads or writes it (at least two
  releases after this one), and make `first_name` NOT NULL then.
