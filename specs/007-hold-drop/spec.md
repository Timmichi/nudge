# 007 Hold and drop, and Show up now (F6): spec

Status: DECIDED by the founder on 2026-12-14 (A to D, the tables and the API; "Decided" below). E, the Text
draft's Change it, decided 2026-12-15, with its table and API changes (approved by Tim the same day).
The behaviour comes from `nudge-rebuild-spec.md` F6 (and F4, F7, F8 where they touch it); this file only adds what
building needs, and what is already built. Frames: `nudge-v1-final.pen`.

## What you can do when F6 is done

1. **Hold and drop** any bubble on its actions (built, below).
2. **Show up now** on a promise (drop it on Show up now, or the button on its sheet) or on a nudge (the button on its
   sheet; the promise-from-drop sheet with "Show up now instead" was retired 2026-12-15, `specs/011-one-tap-promise`). On
   "Catch up with Leo" the two buttons on top of its sheet, **Text Leo** and **Call Leo**, open the Text and the Call sheet,
   whatever kind Nudge's suggestion is (Tim, 2026-12-26, `specs/008-stars-streak`). With several friends, Text and Call start with who (one friend); the other kinds cover them all. One
   sheet per kind (frames `Show up · Text`,
   `· Call`, `· Think of them`, `· Play`, `· Give`, `· Help`, `· Meet up`):
   - **Text:** an AI draft drawn as the blue message bubble it becomes, which you can edit by hand (tap it) or
     change with Nudge (E, below), then "Open Messages with the draft", as drawn (A). Nothing is ever sent for you:
     "we'll ask if you sent it when you're back".
   - **Call:** starts the call to the friend's number from Contacts (several numbers: pick one), or a FaceTime from
     the FaceTime button under it, which counts the same and is hidden on a phone without FaceTime (Tim,
     2026-12-15). Not linked to a contact: "Pick Noah's contact" opens F2's contact link, then calls; linked with no
     number: "Add Noah's number in Contacts".
   - **Help, Meet up:** the button that finishes it ("I helped", "We met up", as drawn), and "Directions" to the
     place (Apple Maps) only when one is set; with no place, the finishing button is all there is.
   - **Think of them, Play, Give:** one button that finishes it.
3. **Welcome back** (`Show up · C · welcome back`): back in Nudge the same day after leaving for Messages, a call or
   Directions,
   "How did it go with Noah?": "We talked" (the kind's words) finishes it as done; "Didn't reach Noah" (the frame's
   "him": the app never says he or she) keeps it open for later today; "Not yet" just closes. The line under them: "No answer? The promise stays open today" on a call (the frame's
   "A missed call doesn't count; …" in docs/copy.md's words), "Not yet? …" on the others. Asked once, on the first
   return after leaving Nudge from the open Show up now sheet; swiping it away is Not yet. On a nudge, done is Did it, and Not yet leaves it a nudge with nothing at
   stake. On "Catch up with Leo", done catches you up by what you opened, a text or a call, and Not yet leaves it on Today. The phone remembers which Show up now is waiting and for which friends (nothing on the server), and done
   covers only those friends. It is only asked the same Nudge
   day: started at 1 AM and back at 4 AM, nothing is asked or saved, and the bubble is answered like any other from
   an earlier day (a nudge stays on Today, F5 E; a promise waits for F7's check-in, as in F4).
4. **Anything to remember about Noah?** after "We talked" or a done on a Text, Call or Meet up: one optional line,
   Done or Skip, saved as a line in today's note tagged to every friend it covered ("Anything to remember about Sam
   and Priya?" after a meet-up with both) (C). Never after Think of them, Play, Give or Help. Asked from Show up now
   only: welcome back's done, or Meet up's "We met up"; a Did it by drop or on a details sheet asks nothing (as built,
   2026-12-16). "Nudge will bring it back at a good time" under the field waits for F8's nudges from notes.
5. **Remind me instead**, a quiet line on a just-in-time or birthday nudge's sheet, shows with F4's small "Soon" tag
   until reminders exist (F11); never for a rhythm nudge, since a reminder can't renew the rhythm.

## Already built (F3 to F5, merged)

- The hold stage: lift after 0.2 s, the stage from under the day strip to the tab bar, the friend's photo centred
  with no name, their pips and word under it, "Drag onto an action" then the "Let go: …" pill just under the day
  strip, ghosts, colours by the action rule (#266, #265, #269, #261, #270).
- A bubble lifted on an action waits 0.3 s silently (`HoldActions.swift`).
- On a later day (picked in the day strip) a promise can be held too, with only Did it and Call it off
  (Tim, 2026-12-15): done early it joins today's count as done, called off before its day it's free. The one-time
  hold hint stays on today only.
- Drop on Promise opened the promise sheet filled in (F4; one tap from `specs/011-one-tap-promise`); Did it, Skip, Not today, Call it off by drop and on the
  sheets (F4, F5 task 12).
- Quiet retries, then the answer waits on the phone and is sent later (`specs/020-offline`).
- Sheets are the frosted, floating iOS 26 sheet (`NudgeSheet`), full height when swiped up.

**Still to build:** Show up now (the drop pill on a promise, the buttons on both sheets), the
seven sheets, the Text draft, welcome back, Anything to remember, and the "Soon" Remind me instead.

## The tables (migration `0015`, approved 2026-12-14; E's columns approved 2026-12-15)

**`ai_calls`**: `purpose` gains `text_draft`; new columns `bubble_id` and `action_id` (uuid, or empty), so drafts
are counted per bubble (B) and any earlier draft request is recognised when resent. The log still keeps no words
(F5 4a).

**`bubbles`**: `draft_text` (the latest draft, up to 500 characters, or empty) and `draft_friend_id` (whom it's
for), so a lost answer can be sent again without another AI call. Your own data, like the title; cleared when the
bubble is done or deleted.

**For E, the next migration (approved 2026-12-15):** on `bubbles`, `draft_action_id` (the request that made the saved
draft) and `draft_before` (the words in the bubble before that request when it was a change, 1 to 500
characters; empty for a first draft), written in the same update as `draft_text` and cleared with it; and `ai_calls.given_back`
(true when Undo gave that change back; the draft count skips those calls).

**`note`** and **`note_tag`**, exactly as `nudge-rebuild-spec.md` section 5 has them: a `note` per user per day
(body a list of lines with stable ids, `deleted_at`), and a `note_tag` (note, line id, friend,
confirmed or suggested). A remembered line is appended to today's note (made if there's none) with the request's
`actionId` as its line id, and tagged to the friend as confirmed; a resent `actionId` finds that line and saves
nothing twice. F8 adds the Notes page, typed lines and suggested tags on top. Nudge reading these lines overnight to make a
nudge comes with F8's nudges from notes (as F5 already says); until then they are only kept.

## The API (approved 2026-12-14)

| Call | Body | Answers |
|---|---|---|
| `POST /v1/bubbles/:id/draft` | `actionId`, `friendId` (the friend picked); for a change (E, approved 2026-12-15; it replaces `tell?`): `change` (`warmer`, `shorter`, `casual`, or your own words, 1 to 140 characters) and `current` (the words in the bubble now, hand edits included, 1 to 500: with an empty bubble the chips and the field wait) | `{ text, draftsLeft }`; a change rewrites `current` as asked, for the friend picked (picking another friend asks a fresh first draft, with no change, which clears `draft_before`). Your words in `change` and `current` go to the AI as your request, as data, and every change gets F9's safety screen once it's built (`current` is always your words). Phone numbers and emails in everything sent, on a first draft too (the bubble's what and details, the friend's name, the notes), are swapped for markers ("[email 1]") before the call (`specs/010-nudge-agent`, decision 11). The ones in `current` and the bubble's what and details are put back after, letter for letter; if one from `current` comes back missing, it answers `current` unchanged, with the change still used. A marker from `change`, the friend's name or a note is never put back, so "don't mention ana@x.com" never adds the address, even when the bubble has it too, typed another way: an answer holding one is `nudge_unavailable` on a first draft, and `current` unchanged on a change. A change's answer has the first draft's limit, 500. A change that fails (`nudge_unavailable`) keeps your words in the bubble and uses no change; only a failed first draft shows an empty bubble. With E, a resend answers its own words only while they are the bubble's draft (`draft_action_id`); after a newer draft, or once Undo gave that change back, it is 409 `draft_replaced`. A resend of a request made before S4 keeps today's rule and answers the saved draft; a change is never one, so a resent change whose save never landed (a first draft's too, after S4) is tried again, even at the limit, and counts as one change (both calls count toward the 40), unless a newer draft was saved since (`draft_action_id` is a request whose call came later): then it's `draft_replaced`; 409 `no_drafts_left`, `daily_limit` (F5's 40), `nudge_unavailable` (the AI failed; on a first draft the app shows an empty bubble to type in). Text kind only. A resent `actionId` that already got a draft (an `ok` call in `ai_calls` for this bubble) answers the saved draft, with no AI call and no draft used, even at the limit; if that draft is now for another friend, or was cleared (the bubble deleted and restored), 409 `draft_replaced`. A resent `actionId` whose call failed is tried again like a new one. After the bubble is done or deleted, 409 `not_open`, as F4's calls answer. |
| `POST /v1/bubbles/:id/draft/undo` (E, approved 2026-12-15) | `actionId` (the change's own) | `{ text, draftsLeft }`: the words from before that change, and the change given back. No AI call, and not one of the 40 (the change's call still is). One step back only, when the bubble's `draft_action_id` is that change: not given back yet, the draft becomes `draft_before` and the change is given back (`draft_action_id` stays); already given back, it's this Undo resent, and it answers the same words without giving anything back twice. Anything else is 409 `nothing_to_undo` (a first draft, a newer draft since, an older change's late resend, a change whose save never landed). `not_open` as above. |
| `GET /v1/bubbles/:id/draft` (approved 2026-12-15, so a draft survives closing the app) | none | `{ text, friendId, draftsLeft, undo }`: the bubble's saved draft and whom it's for (both empty when there is none), the drafts left, and `undo`, the `actionId` Undo can give back now (the saved draft is a change, not given back yet; else empty). A draft that no longer fits the bubble (not a Text now, unless it's "Catch up with Leo", or its friend taken off it) reads as none, as a resend of it is `draft_replaced`. No AI call, nothing used. Show up now reads it when it opens: a draft for the friend picked shows with its changes left and "Changed it · Undo" when `undo` is set (which change it was isn't kept); for another friend, or none, the app asks a first draft as before. 404 for anyone else's bubble; 409 `not_open` once it's done or deleted. |
| `POST /v1/bubbles/:id/done` (F4's) | unchanged | Show up now finishes through it; Didn't reach him and Not yet save nothing. |
| `POST /v1/notes/today/lines` | `actionId`, `friendIds`, `text` (1 to 500) | 201 the line, added to today's note and tagged; a resent `actionId` answers the line already saved. |

## Decided (2026-12-14)

- **A.** Text goes through the Messages app, as the final frame `Show up · Text` draws ("Open Messages with the
  draft"), and the welcome-back sheet asks how it went. The frame has no send-inside-Nudge button (checked
  2026-12-14); an in-app message sheet is under Later. Replaced for Text on 2026-12-30: "Text is sent from inside
  Nudge", below.
- **B.** 3 new drafts per text, like the dice; they count toward the 40 AI uses a day.
- **C.** "Anything to remember about Noah?" is asked now, and saved as a line in today's note, tagged to that friend (F8's `note` and `note_tag`, built here).
- **D.** "Let go: did it" for every kind; the done pill afterwards says what you did ("Called Leo ★ +40"). Closes
  Q17 (g).
- Q17 (j), expression art: nothing to decide; the contact photo stays as it is (closed).
- The tables and the API above are approved (E's changes on 2026-12-15).
- **E** (2026-12-15, board "Exploring · Text draft, Change it"): "New draft" becomes **Change it**. Under the draft,
  three quick changes, **Warmer · Shorter · More casual**, and a field to say anything else, typed or by tap-to-talk
  (tap the mic, say it, ✓ to finish, ✕ to throw it away; never on by itself: the action bar's mic, `specs/010-nudge-agent`; typing until F9 builds it). Still 4 drafts in all (B): the first
  plus 3 changes, shown as "3 changes left". A change rewrites the words in the bubble, your hand edits included;
  while it writes, the old words fade under "Making it warmer…" and can't be edited, and Open Messages waits, so
  nothing typed meanwhile can be lost. "Made it warmer · Undo"
  brings the earlier words back and gives the change back; it goes away once you edit the words by hand, so Undo never
  throws away your typing. When no changes are left (`draftsLeft` 0; a first draft for another friend uses one too) the chips and the field fade: "That's all
  the changes for this text. Tap it to change the words yourself." The draft stays editable by hand throughout.
  Closing Show up now and opening it again, even after closing the app, finds the saved draft (2026-12-15, read
  back with `GET /v1/bubbles/:id/draft`): no new first draft, so none is used up. Hand edits stay while the app runs;
  only Nudge's words are saved. A nudge's draft goes when the suggestion it was written for changes ("Try another idea",
  or your own words), and when a catch-up answers "Catch up with Leo": Undo brings the bubble back without it.

## Changes to `nudge-rebuild-spec.md`

- F6: the hold stage is approved and built as the motion prototype (Tim, 2026-12-13); the pips and the word sit
  under the photo. Q17 (g) and (j) close (above). Done in this PR.
- F7, first-time hints (line "Every action that can be undone…"): replace "breathing slowly, with no pill and no
  timer; each stays until…" with Tim's rule of 2026-12-13: one faint line at the bottom, one thing at a time; the
  hold hint for 8 s at most once a day until the first drag, then "2 more ›" or "↺ Back to start"; the days hint the
  same until the first change of day. #276 carries this edit, as it builds the rule.

## Acceptance criteria

- Tests from this spec: the saved draft read back (its friend, drafts left and `undo`, which empties once Undo gave
  the change back, and nothing used); the draft's 409s and its count per bubble; a change sends `current` and the change with
  phone numbers and emails masked and put back (a number typed into the draft survives Warmer, and a first draft can
  give the bubble's own number); Undo answers the
  earlier words with no AI call, gives the change back, answers the same when resent, and 409s after a newer draft,
  after another friend's first draft, on an older change's late resend, or on a change whose save didn't land; a
  resent change after its Undo or a newer draft is `draft_replaced`; a failed change keeps the words; a resent last change whose save failed is tried again without `no_drafts_left`; a resent
  `actionId` answers the same words while it is the bubble's draft (after a newer one, `draft_replaced`, S4), with
  no AI call, even after the third draft; a resend after a failed call or for a replaced friend never returns old
  words; done from welcome back covers only the friends picked; at
  the cap no call is made; Show up now's done equals Did it (stars, rhythm renewed, Kept your word).
- On your iPhone: each of the seven sheets from a promise and from a nudge; a real text opened with a draft;
  Warmer, then Undo, then your own words typed, then no changes left (by voice: F9's check); a real
  call started; directions opened; welcome back after leaving the app; Anything to remember; Remind
  me instead says Soon and is missing on a rhythm nudge; a Show up now started at 1 AM asks nothing at 4 AM
  (screenshots).

## Later

- Learn how you text (board card "Later · Learn how you text"): start from your edits to drafts in Nudge (what you
  change before sending shapes the next draft). It keeps some of your words, and the AI log keeps none today, so
  your privacy decision comes first. Nudge inside Messages and a Mac helper are the other two options on the card.
- A rhythm nudge sent to tomorrow with Not today is only to look at on tomorrow's board: it can't be held there.
  Which actions it would have on a later day is for Tim to decide when it comes up.
- "Nudge noticed · from your notes" on the Text sheet (F8: there are no notes to notice yet).
- **Text is sent from inside Nudge** (Tim, 2026-12-30; replaces A for Text; not built yet). Text opens Apple's own
  message sheet over the Text sheet, with the draft and the friend's number filled in. You still press send yourself.
  - Sent: the bubble is done at once, with the done pill and Undo, and welcome back asks nothing.
  - Cancelled: you're back on the Text sheet and nothing changed.
  - A phone that can't show the sheet (no SIM and no iMessage, or the simulator): Messages opens as in A, and welcome
    back asks.
  - Tried on Tim's iPhone before it merges, because the simulator can't send a text.
- Two copies of one draft request arriving at the same moment (before either is saved) can use two drafts; one
  request at a time, as the app sends them, can't.
- Until S4, a resend answers the bubble's latest draft for that friend, which can be a newer one than the resent
  request got, or an older one when the save failed after the AI call (that call still counts). S4's
  `draft_action_id` ties each answer to its request (E).
- A remembered line on a day whose note is in Recently deleted goes on that note (nothing can delete a note until F8).
- The day's 20,000-character limit for a note: checked when F8 lets you type one; a remembered line is 500 at most.
- Missing frames: the Text sheet with no draft (cap or AI failure), and Call with no number or several numbers.
- Show up now · Call kept open while another phone changes the bubble (a promise's only friend swapped, its contact
  relinked): it follows the board, so "We talked" can finish the new friend's part. Two phones only; Tim's one can't.
- Words you typed into the draft that look like a marker ("[phone 1]") are dropped from a change's answer.
- A resent change whose save never landed, on a bubble with no saved draft (the first draft failed and you typed the
  words), answers `draft_replaced` (it can't be told from a cleared draft): your words stay, and the change is tapped again.
- A contact number saved with fullwidth digits ("(２１２) 555-0199") loses them in Call's link; numbers saved in
  ordinary digits, as Contacts saves them in the US, are whole.
