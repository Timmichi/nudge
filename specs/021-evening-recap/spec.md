# 021 Evening recap: spec

Status: Tim OK'd the idea on 2026-12-28 ("yes add both and leave the check-in alone"), then the look the same day. Not
built. The look is the board "FINAL · Evening recap" in `nudge-explore-social.pen`.

**In one line:** in the evening Nudge asks who you talked to today, you say it once, and Nudge fills in the rest for you
to save.

**Why:** a call you didn't plan is only in Nudge if you remember to add it. The morning check-in doesn't help, because it
asks only about promises and due days.

## What it does

1. **You turn it on** in Settings › Notifications, where it's a fourth switch, "Daily recap" ("Asks who you talked to
   today"), under Evening review. It has its own time, 8 PM to start, and it's off until you turn it on.
2. **At that time a notification asks** "Who did you talk to today?", then "Tell Nudge once and it fills in the rest."
   Tapping it opens the usual box with that question in it. Above it, a chip for each promise still open today ("Called
   Leo") puts those words in the box. Set for the same time as Evening review, the two are one notification: the question
   is the title, and tomorrow's promises are the body.
3. **You answer in your own words:** "Called Leo, he got the job. Texted Priya."
4. **Nudge shows one card** with a row for each thing: Called Leo, the note "Leo got the job", Texted Priya, with the stars
   each earns. One button, "Save all 3", saves them all, and nothing is saved before that tap. Change on a row opens a
   bottom sheet to switch the friend, the day or how you caught up, or to "Leave this one out".
5. **It answers what's open.** If you promised to call Leo today, that row says "keeps your promise", saving marks it kept,
   and the check-in doesn't ask about it tomorrow. Leo's due day moves as with any catch-up.
6. **Saved, the card keeps its size** and shows the stars earned, with Undo, which takes back everything it saved. Nudge
   then names a promise still open today, so it can still be kept: "You kept your promise to Leo. Call Mom is still open
   today."
7. **Stars and days are the same as by hand** (`specs/008-stars-streak`), and so is the limit of 6 days back.
8. **Skipping it costs nothing.** It doesn't ask again that evening, and like the evening review it goes quiet after 3 days
   without opening Nudge.

The same words work in the chat at any time of day.

## The recap and the check-in

| | Evening recap | Morning check-in |
|---|---|---|
| Asks | Who did you talk to today? | Did you keep your word? |
| Comes | If you turned it on | Only when a promise or a due day has no answer |
| Can you skip it? | Yes | No, it stays until you answer |

The check-in's rules don't change (`specs/008-stars-streak`, "The morning check-in").

## What it needs first

- `propose_done` in `specs/010-nudge-agent/tools.md` (marked Next): today the chat can't save a catch-up.
- One card that holds several things and saves them together. If one can't be saved, none are, and the card says so.

## Acceptance criteria

- Off by default; on, it comes once an evening at the time picked, and never after 3 days without an open.
- "Called Leo, he got the job" gives one card with a catch-up row and a note row, and saves neither before the tap.
- With an open promise to call Leo today, saving marks it kept, and the next morning's check-in doesn't list it.
- Undo after saving puts the stars, the promise, the due day and the note back as they were.
- Set for the same time as Evening review, one notification comes, never two.
- Skipped, it changes nothing: no stars, streak, due day or check-in question.
