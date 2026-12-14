# 007 Hold and drop, and Show up now (F6): spec

Status: DRAFT (2026-12-14), waiting on the founder's answers to "Open" (A to E) and an OK on the tables and API.
The behaviour comes from `nudge-rebuild-spec.md` F6 (and F4, F7, F8 where they touch it); this file only adds what
building needs, and what is already built. Frames: `nudge-v1-final.pen`.

## What you can do when F6 is done

1. **Hold and drop** any bubble on its actions (built, below).
2. **Show up now** on a promise (drop it on Show up now, or the button on its sheet) or on a nudge (the button on its
   sheet, or "Show up now instead" on the promise sheet a drop opens). One sheet per kind (frames `Show up · Text`,
   `· Call`, `· Think of them`, `· Play`, `· Give`, `· Help`, `· Meet up`):
   - **Text:** an AI draft drawn as the blue message bubble it becomes, which you can edit or reroll, then "Open
     Messages with the draft" (A). Nothing is ever sent for you.
   - **Call:** starts the call to the friend's number from Contacts (several numbers: pick one; none: "Add Noah's
     number in Contacts").
   - **Help, Meet up:** "Directions" to the place when one is set (Apple Maps).
   - **Think of them, Play, Give:** one button that finishes it.
3. **Welcome back** (`Show up · C · welcome back`): back in Nudge the same day after Text, Call, Help or Meet up,
   "How did it go with Noah?": "We talked" (the kind's words) finishes it as done; "Didn't reach him" keeps it open
   for later today; "Not yet" just closes. On a nudge, done is Did it, and Not yet leaves it a nudge with nothing at
   stake. The phone remembers which Show up now is waiting (nothing on the server); after 3 AM it goes to F7's
   check-in instead.
4. **Anything to remember about Noah?** after "We talked" or a done on a Text, Call or Meet up: one optional line,
   Done or Skip (C). Never after Think of them, Play, Give or Help.
5. **Remind me instead** on the promise-from-drop sheet shows with F4's small "Soon" tag until reminders exist (F11).

## Already built (F3 to F5, merged)

- The hold stage: lift after 0.2 s, the stage from under the day strip to the tab bar, the friend's photo centred
  with no name, their pips and word under it, "Drag onto an action" then the "Let go: …" pill just under the day
  strip, ghosts, colours by the action rule (#266, #265, #269, #261, #270).
- A bubble lifted on an action waits 0.3 s silently (`HoldActions.swift`).
- Drop on Promise opens the promise sheet filled in (F4); Did it, Skip, Not today, Call it off by drop and on the
  sheets (F4, F5 task 12).
- Quiet retries, then undo on screen with "Couldn't save · Try again" (F3, decided 2026-12-06).
- Sheets are the frosted, floating iOS 26 sheet (`NudgeSheet`), full height when swiped up.

**Still to build:** Show up now (the drop pill on a promise, the buttons on both sheets, "Show up now instead"), the
seven sheets, the Text draft, welcome back, Anything to remember, and the "Soon" Remind me instead.

## The tables (proposed, migration `0013`; OK needed)

**`ai_calls`**: `purpose` gains `text_draft`; new column `bubble_id` (uuid, or empty) so drafts are counted per
bubble (B) without keeping any words (F5 4a).

Only if C is "now": **`notes`** (one per user per Nudge day: `user_id`, `day`, unique together) and **`note_lines`**
(`note_id`, `user_id`, `friend_id` or empty, `text` 1 to 500, `made_from` = `remember`, `created_at`,
`deleted_at`). F8 adds the Notes page, typed lines and tags on top; nothing here is sent to the AI until F8.

## The API (proposed; OK needed)

| Call | Body | Answers |
|---|---|---|
| `POST /v1/bubbles/:id/draft` | `actionId`, `tell?` (your words for the redo) | `{ text, draftsLeft }`; 409 `no_drafts_left`, `daily_limit` (F5's 40), `nudge_unavailable` (the AI failed; the app shows an empty bubble to type in). Text kind only. A resent `actionId` answers the same draft. |
| `POST /v1/bubbles/:id/done` (F4's) | unchanged | Show up now finishes through it; Didn't reach him and Not yet save nothing. |
| `POST /v1/note-lines` (only if C is "now") | `actionId`, `friendId`, `text` | 201 the line, added to today's note. |

## Open (answer each with its letter)

- **A. Sending the text.** (a) An iPhone message sheet inside Nudge: you tap Send, and Nudge knows it went, so
  "Texted Noah ★ +10" comes straight away with no welcome-back question. (b) Jump to the Messages app with the draft;
  the welcome-back sheet asks when you come back (as drawn). **Recommend (a):** one less step, and no guessing.
- **B. New drafts.** (a) 3 per text, like the dice. (b) As many as you like within your 40 AI uses a day. (c) None;
  edit it yourself. **Recommend (a).**
- **C. "Anything to remember about Noah?"** (a) Now: it saves into your notes, which F8's Notes page then shows. (b)
  Wait for F8 and don't ask until then. **Recommend (a):** right after a call is when you remember the most, and the
  tables are F8's own.
- **D. The words when letting go on Did it** (Q17 g). (a) "Let go: did it" for every kind, as built; the done pill
  after it says "Called Leo ★ +40". (b) The kind's words: "Let go: called", "Let go: texted". **Recommend (a).**
- **E. The held friend's face** (Q17 j). (a) The contact photo as it is; faces that change expression wait for
  avatars (F10). (b) Draw expression art for v1 (blocked: needs new art). **Recommend (a).**

## Changes to `nudge-rebuild-spec.md`

- F6: the hold stage is approved and built as the motion prototype (Tim, 2026-12-13); the pips and the word sit
  under the photo. Done in this PR. Q17 (g) and (j) close with D and E.
- F7, first-time hints (line "Every action that can be undone…"): replace "breathing slowly, with no pill and no
  timer; each stays until…" with Tim's rule of 2026-12-13: one faint line at the bottom, one thing at a time; the
  hold hint for 8 s at most once a day until the first drag, then "2 more ›" or "↺ Back to start"; the days hint the
  same until the first change of day. #276 carries this edit, as it builds the rule.

## Acceptance criteria

- Tests from this spec: the draft's 409s and its count per bubble; a resent `actionId` answers the same draft; at
  the cap no call is made; Show up now's done equals Did it (stars, rhythm renewed, Kept your word).
- On your iPhone: each of the seven sheets from a promise and from a nudge; a real text opened with a draft; a real
  call started; directions opened; welcome back after leaving the app; Anything to remember (if C is now); Remind
  me instead says Soon (screenshots).

## Later

- "Nudge noticed · from your notes" on the Text sheet (F8: there are no notes to notice yet).
- Missing frames: the Text sheet with no draft (cap or AI failure), and Call with no number or several numbers.
