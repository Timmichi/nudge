# 019 Evening recap: spec

Status: Tim OK'd the idea on 2026-12-28 ("yes add both and leave the check-in alone"). How it looks needs Tim's OK on the
board before anything is built.

**In one line:** in the evening Nudge asks who you talked to today, you say it once, and Nudge fills in the rest for you
to save.

**Why:** a call you didn't plan is only in Nudge if you remember to add it. The morning check-in doesn't help, because it
asks only about promises and due days.

## What it does

1. **You turn it on** in Settings › Notifications and pick its time. It's off until then.
2. **At that time a notification asks** "Who did you talk to today?" Tapping it opens the box where you type or speak.
3. **You answer in your own words:** "Called Leo, he got the job. Texted Priya."
4. **Nudge shows cards:** a call with Leo, a text to Priya, and a note, "Leo got the job". You can change or remove each
   one. Nothing is saved until you tap.
5. **It answers what's open.** If you promised to call Leo today, the card marks that promise kept, and the check-in
   doesn't ask about it tomorrow. Leo's due day moves as with any catch-up.
6. **Stars and days are the same as by hand** (`specs/008-stars-streak`), and so is the limit of 6 days back.
7. **Skipping it costs nothing.** It doesn't ask again that evening, and like the evening review it goes quiet after 3 days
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

## To settle with the design

- How the cards look together, and whether one tap saves them all.
- Whether it shares one notification with the evening review when both are set for the same time.

## Acceptance criteria

- Off by default; on, it comes once an evening at the time picked, and never after 3 days without an open.
- "Called Leo, he got the job" gives a catch-up card and a note card, and saves neither before a tap.
- With an open promise to call Leo today, saving marks it kept, and the next morning's check-in doesn't list it.
- Skipped, it changes nothing: no stars, streak, due day or check-in question.
