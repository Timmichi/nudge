# Data model: the things Nudge stores and how they connect

The one-page sketch behind `nudge-rebuild-spec.md` section 6 (its tables). Names and connections only, no columns:
each feature's spec adds the columns it needs. Read the diagram as "one user keeps up with many friends", and so on.
Drafted 2026-12-03 for the founder's review.

```mermaid
erDiagram
    USER ||--o{ FRIEND : "keeps up with"
    FRIEND ||--o| INVITE : "has one open link to send"
    FRIEND ||--o| LINK : "is linked to an account"
    USER ||--o{ BLOCK : "has blocked"
    BUBBLE ||--|{ BUBBLE_MEMBER : "people in it"
    USER |o--o{ BUBBLE_MEMBER : "is in (v1.1: or a friend entry, for someone not on Nudge)"
    FRIEND |o--o{ BUBBLE_MEMBER : "is for"
    FRIEND |o--o{ REGULAR : "is for"
    REGULAR |o--o{ BUBBLE : "makes one promise per date (only for repeating ones)"
    USER ||--o{ REMINDER : owns
    FRIEND |o--o{ REMINDER : "is for (or nobody)"
    BUBBLE |o--o| REMINDER : "a promise has at most one"
    REMINDER ||--|{ REMINDER_PING : sends
    USER ||--o{ NOTE : "any number a day"
    NOTE ||--o{ NOTE_TAG : "lines tagged"
    FRIEND ||--o{ NOTE_TAG : "is tagged in"
    BUBBLE |o--o{ STAR_EVENT : earns
    USER ||--o{ STAR_EVENT : "running count"
    FRIEND ||--o{ MISS : "due days and promises missed"
    FRIEND ||--o{ FRIEND_CHANGE : "changes made by hand"
    USER ||--o{ CHECK_IN_DAY : "mornings with questions"
    USER ||--o{ STREAK_DAY : "the flame, day by day"
    USER ||--o{ DEVICE : "gets notifications on"
    USER ||--o{ AI_CALL : "uses AI (capped)"
    USER ||--o{ AVATAR : "makes from photos"
    AVATAR ||--o{ AVATAR_CLIP : "moves in"
```

## How the things connect

- **User and friend.** A user keeps up with many friends. A friend is the user's own entry for someone: a name, a rhythm,
  a birthday (closeness is asked when adding and fills in the rhythm; from 2026-12-30 the answer is kept too, not built yet), and optional pronouns
  (She/her, He/him or They/them, only for the chat's counts; decision 2026-12-22). It belongs to that one user and exists whether or not the person
  is on Nudge (then it shows as a ghost). Rhythm is part of the friend, not a thing of its own.
- **Bubbles and the people in them.** Every bubble has a list of the people in it (`bubble_member`); in v1 that's just its owner. Each person's answer (open, done, missed…) lives on their row, and the list decides who can see the bubble. In v1.1 a shared bubble just has more rows. A bubble with friends who aren't on Nudge is yours alone, even when it lists them (v1.1); the one thing they can answer is the question on a link you sent, and that answer is kept on the invite (`specs/018-friend-links`). Their joining Nudge later changes nothing, and sharing it with someone on Nudge is a separate manual invite (v1.1). Each person's row also says which of their own friends it's for. A promise marked "Only you" still has its
  friend: it means nobody else is in it. Every bubble has at least one friend (Tim, 2026-12-22). A nudge and a promise are the same thing with a
  different kind: answering a nudge with "Promise" changes that bubble's kind, it doesn't make a second one, so its
  history stays in one place. A regular promise is a rule that makes one bubble (a promise) for each date it names; most bubbles have no regular
  promise behind them.
- **Reminders and pings.** A reminder belongs to a user, is for one friend or nobody, and sends one or more pings.
  A promise can have at most one reminder. Reminders are never bubbles: no stars, no streak.
- **Notes.** Any number a day, each with the day it was written (Tim, 2026-12-22). A line can be tagged to a friend; only tagged lines ever reach the AI.
- **Stars, misses and the streak are history, not totals.** Each star earned is a row; each due day or promise missed is
  a row, with when and how it ended; each rhythm change made by hand is a row; each day of the flame is a row. The star count, a friend's tag and "on time" are
  worked out from those rows. A miss, and the last 6 days of the flame, are written again when an earlier day is logged (F7). Apart from that nothing edits or deletes a history row, except deleting its friend or the whole account, and emptying a
  row's pointer to a bubble that was deleted (the row keeps its own copy of what it needs).
- **Every table has `created_at` and `updated_at`**, set by the database, history tables included; no exceptions. A
  history row's own date (when it counted) is separate from when it was written. A `set_updated_at` trigger keeps
  `updated_at`, and every foreign key column leads an index; a test checks both on the migrated database.
- **Check-in days.** One row per day that had something waiting, recording when it was shown and answered. It never closes.
- **Devices and AI calls.** The phones a user gets notifications on, and a log of every AI call for the caps.
- **Avatars and their clips.** A user makes avatars from photos, any number of them, and each has at most one clip per
  move. The user row says which one friends see (Tim, 2026-12-27, `specs/017-photo-avatars`).
- **Deleted accounts** are not in the diagram on purpose: deleting an account removes every row of it, user included,
  except shared bubbles, which stay for the others on their list (made by is emptied only if they made it, and rows for people not on Nudge that came from
  their friend entries go with them).
  Before the first outside tester, deleted ids also go on a list **outside** the database, because a restore replaces
  the whole database and could bring a deleted account back (F1, decision 3, "Later").

## Choices that are hard to change later

1. **A friend entry is not an account.** Adding a friend never needs them to be on Nudge. When they join, both of you confirm a
   **link** between your friend entry and their account; nothing is merged or moved. Each of you keeps your own entry
   for the other, with your own rhythm and tag.
2. **One shape for nudges and promises.** Today, the day strip and Coming up all read one list of bubbles. Splitting
   them later would touch every screen.
3. **What "a day" means.** Every day in Nudge (a promise's day, a note's date, a check-in day, a strike) is a date in
   the user's own time zone, stored as a date, never worked out from a clock time on the server. Times of events are
   stored in UTC. Each user has a time zone: where their phone is, updated when the app opens. Today never goes backwards, and travel never costs a strike (F1, decision 2).
4. **Every row has an owner, and a bubble's owners are the people on its list.** That keeps "another user's row
   returns 404" and "delete everything for this user" simple. A shared bubble belongs to everyone on its list: deleting
   an account removes only that person's rows, the bubble stays for the rest, and it goes when its last person does.
   History rows keep their own copy of what they need, so they never depend on a bubble existing.
5. **What the product-market fit report needs** (spec "Measuring product-market fit"): when each bubble was done and
   its kind, whether each check-in day was answered, every miss with its date, every note
   line with its friend tag. All of these are history rows above, so the report only reads them. Demo accounts carry
   a demo marker (added before App Review) so the report leaves them out.

## Later (v1.1 and on), shown so v1 leaves room

- **Invite**, **link** (your friend entry ↔ their account) and **block** (F13), and nudges from a person (F14) come sooner, in the
  first public launch: `specs/018-friend-links`.
- **More people in a bubble** (more `bubble_member` rows), for shared promises (F15) and **groups** up to six (F16); **items on a bubble** (`bubble_item`: messages, voice notes, photos, links, details, numbered in order) and `reschedule_request`. Columns are in the spec's section 6.

## Which feature adds what

| Feature | Adds |
|---|---|
| F1 Sign in and account | user (and, outside the database, the deleted-accounts list if question 3 is A) |
| F2 Friends and rhythm | friend (with rhythm, birthday, pronouns added 2026-12-22); friend change |
| F3 Today | bubble (the shape; Today reads it) and bubble member (one row, its owner) |
| F4 Promises and Coming up | promises in bubble (day, time, place, first day) and done on, on bubble member |
| F5 Nudges from Nudge, F5b birthdays | nudges in bubble; AI call |
| F6 Hold and drop | a Text bubble's draft, and draft calls in AI call; note, note tag (for "Anything to remember") |
| F7 Stars and streak | star event, miss, streak day, check-in day |
| F8 Notes | nothing new (the Notes page on F6's note and note tag) |
| F9 Action bar | nothing new (uses AI call, makes bubbles, reminders, notes) |
| F10 Your avatar and celebration | avatar, avatar clip; the avatar friends see and the celebration, on user |
| F11 Reminders | reminder, reminder ping, device |
| F12 Regular promises | regular |
| F13 Friend links | invite (with its question and answer), link, block; the display name on user |
| F14 Nudge a friend | on bubble: sent by, ask or hello, opened at, ends at; on bubble member: answer |
