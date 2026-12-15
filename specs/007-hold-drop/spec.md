# 007 Hold and drop, and Show up now (F6): spec

Status: DECIDED by the founder on 2026-12-14 (A to D, the tables and the API; "Decided" below).
The behaviour comes from `nudge-rebuild-spec.md` F6 (and F4, F7, F8 where they touch it); this file only adds what
building needs, and what is already built. Frames: `nudge-v1-final.pen`.

## What you can do when F6 is done

1. **Hold and drop** any bubble on its actions (built, below).
2. **Show up now** on a promise (drop it on Show up now, or the button on its sheet) or on a nudge (the button on its
   sheet; the promise-from-drop sheet with "Show up now instead" was retired 2026-12-15, `specs/011-one-tap-promise`). Not on a promise to yourself: there's no one to
   show up for. With several friends, Text and Call start with who (one friend); the other kinds cover them all. One
   sheet per kind (frames `Show up · Text`,
   `· Call`, `· Think of them`, `· Play`, `· Give`, `· Help`, `· Meet up`):
   - **Text:** an AI draft drawn as the blue message bubble it becomes, which you can edit or redo (3 new drafts,
     B), then "Open Messages with the draft", as drawn (A). Nothing is ever sent for you: "we'll ask if you sent it
     when you're back".
   - **Call:** starts the call to the friend's number from Contacts (several numbers: pick one), or a FaceTime from
     the FaceTime button under it, which counts the same and is hidden on a phone without FaceTime (Tim,
     2026-12-15). Not linked to a contact: "Pick Noah's contact" opens F2's contact link, then calls; linked with no
     number: "Add Noah's number in Contacts".
   - **Help, Meet up:** the button that finishes it ("I helped", "We met up", as drawn), and "Directions" to the
     place (Apple Maps) only when one is set; with no place, the finishing button is all there is.
   - **Think of them, Play, Give:** one button that finishes it.
3. **Welcome back** (`Show up · C · welcome back`): back in Nudge the same day after leaving for Messages, a call or
   Directions,
   "How did it go with Noah?": "We talked" (the kind's words) finishes it as done; "Didn't reach him" keeps it open
   for later today; "Not yet" just closes. On a nudge, done is Did it, and Not yet leaves it a nudge with nothing at
   stake. The phone remembers which Show up now is waiting and for which friends (nothing on the server), and done
   covers only those friends. It is only asked the same Nudge
   day: started at 1 AM and back at 4 AM, nothing is asked or saved, and the bubble is answered like any other from
   an earlier day (a nudge stays on Today, F5 E; a promise waits for F7's check-in, as in F4).
4. **Anything to remember about Noah?** after "We talked" or a done on a Text, Call or Meet up: one optional line,
   Done or Skip, saved as a line in today's note tagged to every friend it covered ("Anything to remember about Sam
   and Priya?" after a meet-up with both) (C). Never after Think of them, Play, Give or Help.
5. **Remind me instead**, a quiet line on a just-in-time or birthday nudge's sheet, shows with F4's small "Soon" tag
   until reminders exist (F11); never for a rhythm nudge, since a reminder can't renew the rhythm.

## Already built (F3 to F5, merged)

- The hold stage: lift after 0.2 s, the stage from under the day strip to the tab bar, the friend's photo centred
  with no name, their pips and word under it, "Drag onto an action" then the "Let go: …" pill just under the day
  strip, ghosts, colours by the action rule (#266, #265, #269, #261, #270).
- A bubble lifted on an action waits 0.3 s silently (`HoldActions.swift`).
- Drop on Promise opened the promise sheet filled in (F4; one tap from `specs/011-one-tap-promise`); Did it, Skip, Not today, Call it off by drop and on the
  sheets (F4, F5 task 12).
- Quiet retries, then undo on screen with "Couldn't save · Try again" (F3, decided 2026-12-06).
- Sheets are the frosted, floating iOS 26 sheet (`NudgeSheet`), full height when swiped up.

**Still to build:** Show up now (the drop pill on a promise, the buttons on both sheets), the
seven sheets, the Text draft, welcome back, Anything to remember, and the "Soon" Remind me instead.

## The tables (migration `0015`, approved 2026-12-14)

**`ai_calls`**: `purpose` gains `text_draft`; new columns `bubble_id` and `action_id` (uuid, or empty), so drafts
are counted per bubble (B) and any earlier draft request is recognised when resent. The log still keeps no words
(F5 4a).

**`bubbles`**: `draft_text` (the latest draft, up to 500 characters, or empty) and `draft_friend_id` (whom it's
for), so a lost answer can be sent again without another AI call. Your own data, like the title; cleared when the
bubble is done or deleted.

**`note`** and **`note_tag`**, exactly as `nudge-rebuild-spec.md` section 5 has them: a `note` per user per day
(title the date, body a list of lines with stable ids, `deleted_at`), and a `note_tag` (note, line id, friend,
confirmed or suggested). A remembered line is appended to today's note (made if there's none) with the request's
`actionId` as its line id, and tagged to the friend as confirmed; a resent `actionId` finds that line and saves
nothing twice. F8 adds the Notes page, typed lines and suggested tags on top. Nudge reading these lines overnight to make a
nudge comes with F8's nudges from notes (as F5 already says); until then they are only kept.

## The API (approved 2026-12-14)

| Call | Body | Answers |
|---|---|---|
| `POST /v1/bubbles/:id/draft` | `actionId`, `friendId` (the friend picked), `tell?` (your words for the redo) | `{ text, draftsLeft }`; 409 `no_drafts_left`, `daily_limit` (F5's 40), `nudge_unavailable` (the AI failed; the app shows an empty bubble to type in). Text kind only. A resent `actionId` that already got a draft (an `ok` call in `ai_calls` for this bubble) answers the saved draft, with no AI call and no draft used, even at the limit; if that draft is now for another friend, or was cleared (the bubble deleted and restored), 409 `draft_replaced`. A resent `actionId` whose call failed is tried again like a new one. After the bubble is done or deleted, 409 `not_open`, as F4's calls answer. |
| `POST /v1/bubbles/:id/done` (F4's) | unchanged | Show up now finishes through it; Didn't reach him and Not yet save nothing. |
| `POST /v1/notes/today/lines` | `actionId`, `friendIds`, `text` (1 to 500) | 201 the line, added to today's note and tagged; a resent `actionId` answers the line already saved. |

## Decided (2026-12-14)

- **A.** Text goes through the Messages app, as the final frame `Show up · Text` draws ("Open Messages with the
  draft"), and the welcome-back sheet asks how it went. The frame has no send-inside-Nudge button (checked
  2026-12-14); an in-app message sheet is under Later.
- **B.** 3 new drafts per text, like the dice; they count toward the 40 AI uses a day.
- **C.** "Anything to remember about Noah?" is asked now, and saved as a line in today's note, tagged to that friend (F8's `note` and `note_tag`, built here).
- **D.** "Let go: did it" for every kind; the done pill afterwards says what you did ("Called Leo ★ +40"). Closes
  Q17 (g).
- Q17 (j), expression art: nothing to decide; the contact photo stays as it is (closed).
- The tables and the API above are approved.

## Changes to `nudge-rebuild-spec.md`

- F6: the hold stage is approved and built as the motion prototype (Tim, 2026-12-13); the pips and the word sit
  under the photo. Q17 (g) and (j) close (above). Done in this PR.
- F7, first-time hints (line "Every action that can be undone…"): replace "breathing slowly, with no pill and no
  timer; each stays until…" with Tim's rule of 2026-12-13: one faint line at the bottom, one thing at a time; the
  hold hint for 8 s at most once a day until the first drag, then "2 more ›" or "↺ Back to start"; the days hint the
  same until the first change of day. #276 carries this edit, as it builds the rule.

## Acceptance criteria

- Tests from this spec: the draft's 409s and its count per bubble; a resent `actionId` answers the same words with
  no AI call, even after the third draft; a resend after a failed call or for a replaced friend never returns old
  words; done from welcome back covers only the friends picked; at
  the cap no call is made; Show up now's done equals Did it (stars, rhythm renewed, Kept your word).
- On your iPhone: each of the seven sheets from a promise and from a nudge; a real text opened with a draft; a real
  call started; directions opened; welcome back after leaving the app; Anything to remember; Remind
  me instead says Soon and is missing on a rhythm nudge; a Show up now started at 1 AM asks nothing at 4 AM
  (screenshots).

## Later

- "Nudge noticed · from your notes" on the Text sheet (F8: there are no notes to notice yet).
- An in-app message sheet for Text (send without leaving Nudge, so no welcome-back question): not drawn; ask Tim
  before adding.
- Two copies of one draft request arriving at the same moment (before either is saved) can use two drafts; one
  request at a time, as the app sends them, can't.
- A resend answers the bubble's latest draft for that friend, which can be a newer one than the resent request got
  (a late resend after a redo), or an older one when the save failed after the AI call (a restart between the two;
  that call still counts). Keeping the draft's actionId on the bubble would tie each answer to its request (a column:
  Tim first).
- A remembered line on a day whose note is in Recently deleted goes on that note (nothing can delete a note until F8).
- The day's 20,000-character limit for a note: checked when F8 lets you type one; a remembered line is 500 at most.
- Missing frames: the Text sheet with no draft (cap or AI failure), and Call with no number or several numbers.
- Show up now · Call kept open while another phone changes the bubble (a promise's only friend swapped, its contact
  relinked): it follows the board, so "We talked" can finish the new friend's part. Two phones only; Tim's one can't.
- A contact number saved with fullwidth digits ("(２１２) 555-0199") loses them in Call's link; numbers saved in
  ordinary digits, as Contacts saves them in the US, are whole.
