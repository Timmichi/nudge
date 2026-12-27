# 018 Friend links: spec

Status: the tables, the endpoints, the waiting step and sending nudges were APPROVED by Tim on 2026-12-27, for the first
public launch. Not built yet. "Needs Tim" lists what isn't approved. This is F13 and F14 from the main spec, whose
"Linking rules" and "Social rules" still hold and aren't repeated in full. The avatar itself is `specs/017-photo-avatars`.

## What you can do when it's done

In steps 2 to 5, Leo sent the link and you're Maya, opening it.

1. **Send Leo a link.** On Leo's page or in the first-time setup, "Send Leo a link" opens Messages with the link in a
   text you can edit. "Show a code" shows the same link as a QR code to scan in person. Under the button: "Whoever opens
   this sees your name and avatar." With no avatar it says "Whoever opens this sees your name." The first time, you type
   the name friends see.
2. **Open a link.** You see who sent it before you sign in: the first name, and the avatar, which waves if it has Wave
   (Tim: "leo should wave as soon as the link opens"). With no avatar, the Nudge alien stands there with the first name.
3. **Say yes.** Sign in, tap "That's my friend Leo", and pick Leo from your friends or add Leo as a new one. "I don't
   know this person" closes it and uses nothing up.
4. **Carry on while you wait.** You see "Leo will confirm it's you", and the setup and the app carry on as normal. Leo's
   page says the same until Leo answers, which could take hours.
5. **Confirm.** Leo gets "Maya opened your link", sees your name and avatar, and taps "That's Maya" or "Not Maya". On yes
   you're linked, and each avatar arrives on the other's Today. On no, nobody is told, and Leo stays on your list as an
   ordinary friend.
6. **Send each other nudges.** An ask ("Coffee on Saturday?") or a hello. It arrives sealed and pops open to who it's from
   (main spec, "Social rules"). "I'm in" puts a promise on your own list and tells Leo, who can then tap Promise. "Another
   day" and "Can't this time" cost nothing. A promise you both share comes in v1.1.
7. **End it.** "Remove link" on a friend's page ends it for both, and nobody is told. Block also stops new links between
   you. Settings lists who you've blocked, with Unblock.

Each of you keeps your own entry for the other. Rhythms, notes, stars and history are never shared and never touched by
linking or unlinking. Deleting a friend ends the link, and bringing the friend back doesn't bring the link back.

## Getting through the App Store

A link opens the app only when it's installed, and the App Store doesn't pass the link on. So:

- **The link is a web page** when Nudge isn't installed. It shows the same person, then "Get Nudge", which copies the link
  and opens the App Store. Under it: "Or come back and tap this link again."
- **The app's first screen** has a quiet line, "Did a friend send you a link?", with Apple's own Paste button. That button
  reads the link without the iPhone's permission box. Pasting anything else says "That isn't a Nudge link. Open the link
  your friend sent and tap Get Nudge."
- Once the link is in, the first person you see in the app is Leo.
- **Previews:** Messages and other apps open links to draw a preview. The preview says "Someone sent you a Nudge link"
  with the alien. It never shows a name or avatar and never uses the link up.

This is one page, served by the API at the link's own web address. There is no web version of Nudge behind it.

## When Nudge suggests a link

- On one friend's page, after you've done something for them: "Is Leo on Nudge? Send a link." At most once per friend. "Not
  now" puts it away, and "Send Leo a link" stays in the ⋯ menu.
- One friend at a time, sent by you from your own Messages. Nudge never asks for your contact list and never texts anyone.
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
| `expires_at` | 7 days after it was made |
| `accepted_by`, `accepted_friend_id`, `accepted_at` | Who said yes, their entry for you, and when. Empty until then |

One open link per friend: making a new one ends the old one. The 7 days are for saying yes; after that it waits for you to
confirm. The row goes once you confirm or say no. The hourly clean-up clears links that ran out.

**`links`**: `user_id`, `friend_id` and `other_user_id`. Two rows per pair, one from each side, made and removed together.
A friend entry has one link at most, and two people are linked once at most. The database enforces both.

**`blocks`**: `user_id` and `blocked_user_id`, once per pair. It outlives the link.

**`users`** gains `display_name`, 1 to 60 characters. **`bubbles`** gains `sent_by`, `ask_or_hello`, `opened_at` and
`ends_at` for a nudge from a person.

Deleting an account removes its invites, links and blocks. The other person keeps their entry and history.

## Endpoints

| Route | What it does |
|---|---|
| `POST /v1/friends/:id/link` | Makes the link for that friend and returns it once |
| `GET /v1/links/:code` | Who it's from: name, and the avatar with its finished clips if there is one. The only one that works before sign-in. Never uses the link up |
| `POST /v1/links/:code/accept` | Says yes, with your entry for them, or none to add them as a new friend |
| `POST /v1/friends/:id/link/confirm` | "That's Maya". Links you both |
| `DELETE /v1/friends/:id/link` | Takes back a link, says "Not Maya" or ends the connection, whichever applies |
| `POST /v1/friends/:id/block` | Ends the link and blocks them |
| `GET /v1/blocks`, `DELETE /v1/blocks/:id` | Who you've blocked, and unblock |

`PATCH /v1/me` takes the display name. Each friend in `GET /v1/friends` says where the link stands (none, sent, waiting for
you, waiting for them, linked), with the other person's name and avatar once they've said yes.

- A used, expired, taken-back or made-up code always gets the same answer: "This link doesn't work any more. Ask your
  friend for a new one." So does accepting when either of you has blocked the other.
- Two people accepting at once: the first one gets it. Your own link says "This is your own link."
- A friend entry, link or block that isn't yours returns 404.
- The code is at least 128 random bits. Opening and accepting are limited per minute. The code never goes in logs or Sentry.

## Counting each step

Links made, opened, accepted and confirmed, and how many of both people still open Nudge 4 weeks later, next to people who
never linked. People who link are often keener to begin with, so a gap doesn't prove the link did it.

## Needs Tim

1. **Answering in the browser, before getting the app.** The link asks "Coffee on Saturday?", and Leo taps "I'm in",
   "Another day" or "Can't this time" on the web page with no app and no sign-in. It would also reach friends on Android. It
   adds four columns to `invites` (the question, its day and time, the answer, when it came) and changes the main spec's
   rule that a friend who isn't on Nudge can't answer. Answering wouldn't use the link up, and "I'm in" wouldn't make a
   promise by itself.
2. **The rest of what sending nudges needs.** The four columns on `bubbles` are approved. It also needs `answer` on
   `bubble_members`, already named in the main spec, and three endpoints: `POST /v1/friends/:id/nudges` to send one,
   `POST /v1/bubbles/:id/open` for the reveal and `POST /v1/bubbles/:id/answer`.
3. **Keeping link rows so the steps can be counted.** Approved, the row goes once you confirm. Counting needs it kept, with
   when it was first opened and when it was confirmed: two more columns.
4. **The web address for links.** The app and the page both need one, and it's hard to change once links are out.

## Order of work

1. The tables and endpoints for links, with no screens.
2. The web address and the page, tried on a real iPhone with and without Nudge installed.
3. Send, open, wait and confirm in the app, then Paste on the first screen.
4. Remove, block and the list in Settings.
5. Sending nudges, once "Needs Tim" 2 is answered.
6. The suggestion on a friend's page.

Done when two people on two iPhones, one starting without Nudge, link from a text and send each other a nudge.

## Later

- An App Clip, if the counts show many people drop out at the App Store.
- v1.1: promises you both share, groups, mute, and sharing your birthday.
