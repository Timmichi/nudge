# 011 One-tap promise and the promise sheet: tasks

Status: DECIDED (2026-12-15). One visible change per PR. **F** marks a step only Tim can do.

- [x] **0. F: OK the board** (2026-12-15, with suggestions a and b: no time asked; nothing picked in the day row).
- [x] **1. F: OK the API change for Undo** (Tim, 2026-12-15: "Yeah, okay, I approve") (`plan.md`, "API"): the `promised` change kind, `actionId` and
  `changeId` on `POST /v1/bubbles/:id/promise`, Undo taking it back.
- [x] **S1. Undo a promised nudge** (after task 1). Shows: promise then Undo gives back the same nudge (id, words,
  rerolls left, due day); the same Undo resent answers that nudge again; a new Undo after 10 s or after an edit is
  409, and so is one after a catch-up renewed the rhythm; a resent promise answers the same `changeId`, or after Undo
  the nudge; an app that doesn't know `changeId` still reads the answer, and one that sends no `actionId` still
  promises.
- [ ] **I1. One tap** (merges with S1 and I3) from a today-only or dated nudge's sheet and from a drop; the "Promised for today · Add a
  time" pill; Add a time opens the time wheel; Remind me instead (Soon) on the nudge's sheet. Shows: a video, sheet
  to maroon bubble to pill.
- [ ] **I2. The rhythm nudge's day row** and Not today as a quiet line; a drop opens just the row; the old card's
  from-a-nudge mode removed. Shows: tests for the days (due Fri, due today, overdue); screenshots by the frame.
- [ ] **I3. Undo on the promised pill** (after S1). Shows: promise, Undo, the nudge is back with its rerolls.
- [x] **I4. The promise's sheet in glass**, as tall as its content, swipe up for the rest, the grouped card, Save
  and Cancel while editing. Shows: screenshots by `Sheet/details · promise`, `· swiped up` and `· editing`.
- [x] **I5. New promise (+)** in the same look. Shows: a screenshot.
- [ ] **6. F: on your iPhone:** promise a today nudge in one tap and Undo it; promise another and add a time from
  the pill; promise a rhythm nudge for tomorrow; open a promise and swipe it up; edit its details (saved in
  place since `specs/013-edit-in-place`).
