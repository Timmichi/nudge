# 018 Friend links: spec

Status: APPROVED by Tim on 2026-12-27 for the first public launch, answering a link without the app and counting the
steps included. Not built yet. The web address is still open ("Needs Tim"). The endpoint for answering before sign-in
and the 90 days invite rows are kept weren't on the list Tim approved; they were worked out while writing this. This is
F13 and F14 from the main spec, whose "Linking rules" and "Social rules" still hold and aren't repeated in full. The
avatar itself is `specs/017-photo-avatars`.

## What you can do when it's done

In steps 2 to 5, Leo sent the link and you're Maya, opening it.

1. **Send Leo a link.** On Leo's page or in the first-time setup, "Send Leo a link" opens Messages with the link in a
   text you can edit. You can ask something with it, such as "Coffee on Saturday?", with a day and an optional time.
   "Show a code" shows the same link as a QR code to scan in person. Under the button: "Whoever opens this sees your
   name and avatar." With no avatar it says "your name". With a question it says "your name, avatar and question". The
   first time, you type the name friends see.
2. **Open a link.** You see who sent it before you sign in: the first name, and the avatar, which waves if it has Wave
   (Tim: "leo should wave as soon as the link opens"). With no avatar, the Nudge alien stands there with the first
   name. If Leo asked something, you can answer right there: "I'm in", "Another day" or "Can't this time". You need no
   app and no sign-in, so it works on Android too. Leo gets "Maya's in" and can tap Promise. Nothing becomes a promise
   by itself.
3. **Say yes.** Sign in, tap "That's my friend Leo", and pick Leo from your friends or add Leo as a new one. "I don't
   know this person" closes it and uses nothing up.
4. **Carry on while you wait.** You see "Leo will confirm it's you", and the setup and the app carry on as normal. Leo's
   page says the same until Leo answers, which could take hours.
5. **Confirm.** Leo gets "Maya opened your link", sees your name and avatar, and taps "That's Maya" or "Not Maya". On
   yes you're linked, and each avatar arrives on the other's Today. On no, nobody is told, and Leo stays on your list
   as an ordinary friend.
6. **Send each other nudges.** An ask ("Coffee on Saturday?") or a hello. It arrives sealed and pops open to who it's
   from (main spec, "Social rules"). "I'm in" puts a promise on your own list and tells Leo, who can then tap Promise.
   "Another day" and "Can't this time" cost nothing. A promise you both share comes in v1.1.
7. **End it.** "Remove link" on a friend's page ends it for both, and nobody is told. Block also stops new links between
   you. Settings lists who you've blocked, with Unblock.

Each of you keeps your own entry for the other. Rhythms, notes, stars and history are never shared and never touched by
linking or unlinking. Deleting a friend ends the link, and bringing the friend back doesn't bring the link back.

## Getting through the App Store

A link opens the app only when it's installed, and the App Store doesn't pass the link on. So:

- **The link is a web page** when Nudge isn't installed. In order: the person, their question with its three answers,
  then "Get Nudge". When there's a question, "Get Nudge" comes after the answer, with a quiet "Skip" for people who
  don't want to answer. It copies the link and opens the App Store. Under it: "Or come back and tap this link again."
- **After an answer** the page says "Leo will see you're in", "Leo will see you'd like another day" or "Leo will see you
  can't this time". An answer can't be changed on the page. Once the question's day or time has passed for the
  sender, the page shows the person without the question and an answer is no longer saved.
- **The app's first screen** has a quiet line, "Did a friend send you a link?", with Apple's own Paste button. That
  button reads the link without the iPhone's permission box. Pasting anything else says "That isn't a Nudge link. Open
  the link your friend sent and tap Get Nudge."
- Once the link is in, the first person you see in the app is Leo.
- **Previews:** Messages and other apps open links to draw a preview. The preview says "Someone sent you a Nudge link"
  with the alien. It never shows a name, avatar or question, never uses the link up and doesn't count as opening it.

This is one page, served by the API at the link's own web address. There is no web version of Nudge behind it.

## When Nudge suggests a link

- On one friend's page, after you've done something for them: "Is Leo on Nudge? Send a link." At most once per friend.
  "Not now" puts it away, and "Send Leo a link" stays in the ⋯ menu.
- One friend at a time, sent by you from your own Messages. Nudge never asks for your contact list and never texts
  anyone.
- No stars, money or anything else for sending a link or for someone joining.
- Nothing is locked when Leo never joins. Leo stays as the contact photo or the ghost.
- No shared streak: one person's bad week would cost the other.

## Tables

Every row has `created_at` and `updated_at`. A user and a friend are always saved as a pair, so an entry can only be its
owner's.

**`invites`**: one link you made.

| Column | What it holds |
|---|---|
| `user_id`, `friend_id` | You, and which of your friends it's for |
| `code_hash` | A scrambled copy of the code, unique. The code itself is never saved |
| `question`, `question_day`, `question_time` | What you asked, at most 40 characters, its day, and its time if it has one. Empty when you only sent a link |
| `answer`, `answered_at` | `joined`, `another_day` or `cant`, and when it came |
| `opened_at` | When someone first opened it |
| `expires_at` | 7 days after it was made. Taking it back, sending a new one or "Not Maya" sets it to now. Empty once someone says yes |
| `accepted_by`, `accepted_friend_id`, `accepted_at` | Who said yes, their entry for you, and when. Empty until then |
| `confirmed_at` | When you confirmed it's them |

One open link per friend: making a new one ends the old one. The 7 days are for answering and saying yes; after a yes
it waits for you to confirm. Rows stay 90 days from the day the link was made, so the steps can be counted, and then
the hourly clean-up deletes them, a yes you never confirmed included. Wiping a deleted friend removes that friend's
rows sooner.

**`links`**: `user_id`, `friend_id` and `other_user_id`. Two rows per pair, one from each side, made and removed
together. A friend entry has one link at most, and two people are linked once at most. The database enforces both.

**`blocks`**: `user_id` and `blocked_user_id`, once per pair. It outlives the link.

**`users`** gains `display_name`, 1 to 60 characters. **`bubbles`** gains `sent_by`, `ask_or_hello`, `opened_at` and
`ends_at` for a nudge from a person. **`bubble_members`** gains `answer`: `pending`, `joined`, `another_day`, `cant` or
`expired`.

Deleting an account removes the invites it made, the ones it said yes to, its links and its blocks. The other person
keeps their entry and history.

## Endpoints

| Route | What it does |
|---|---|
| `POST /v1/friends/:id/link` | Makes the link for that friend, with the question if there is one, and returns it once |
| `GET /v1/links/:code` | Who it's from: name, and the avatar with its finished clips if there is one, the question, and whether it's been answered (never what the answer was). Works before sign-in. Never uses the link up |
| `POST /v1/links/:code/answer` | Saves "I'm in", "Another day" or "Can't this time". Works before sign-in. Never uses the link up |
| `POST /v1/links/:code/accept` | Says yes, with your entry for them, or none to add them as a new friend |
| `POST /v1/friends/:id/link/confirm` | "That's Maya". Links you both |
| `DELETE /v1/friends/:id/link` | Takes back a link, says "Not Maya" or ends the connection, whichever applies |
| `POST /v1/friends/:id/block` | Ends the link and blocks them |
| `GET /v1/blocks`, `DELETE /v1/blocks/:id` | Who you've blocked, and unblock |
| `POST /v1/friends/:id/nudges` | Sends a linked friend an ask or a hello |
| `POST /v1/bubbles/:id/open` | Pops a sealed nudge and shows who it's from |
| `POST /v1/bubbles/:id/answer` | Answers an ask: I'm in, Another day or Can't this time |

`PATCH /v1/me` takes the display name. Each friend in `GET /v1/friends` says where the link stands (none, sent, waiting
for you, waiting for them, linked), with the other person's name and avatar once they've said yes.

- A used, expired, taken-back or made-up code always gets the same answer: "This link doesn't work any more. Ask your
  friend for a new one." So does accepting when either of you has blocked the other.
- **Answering before sign-in** takes one of the three answers and nothing typed. One answer per link: the first one
  counts, and a later one changes nothing and says "This has already been answered." It's limited per minute, like
  opening. A dead link gets the same reply as above.
- Nudge can't tell who tapped the answer. It shows as Maya's because the link was for Maya, so it only tells Leo. It
  makes no promise, earns no stars and isn't a catch-up.
- Two people accepting at once: the first one gets it. Your own link says "This is your own link."
- A friend entry, link or block that isn't yours returns 404.
- The code is at least 128 random bits. Opening, answering and accepting are limited per minute. The code never goes in
  logs or Sentry.

## Counting each step

Links made, opened, answered, accepted and confirmed (from `invites`), and how many of both people still open Nudge 4
weeks later, next to people who never linked. People who link are often keener to begin with, so a gap doesn't prove
the link did it.

## Needs Tim

**The web address for links.** The app and the page both need one, and it's hard to change once links are out.

## Order of work

1. The tables and endpoints for links, the answer included, with no screens.
2. The web address and the page with its question, tried on a real iPhone with and without Nudge installed, and on
   Android.
3. Send, open, answer, wait and confirm in the app, then Paste on the first screen.
4. Remove, block and the list in Settings.
5. Sending nudges: the columns, the three endpoints, then the sealed bubble and its answers.
6. The suggestion on a friend's page.
7. The counts.

Done when two people on two iPhones, one starting without Nudge, answer and link from a text, then send each other a
nudge.

## Later

- An App Clip, if the counts show many people drop out at the App Store.
- v1.1: promises you both share, groups, mute, and sharing your birthday.
