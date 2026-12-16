# 007 Hold and drop, and Show up now (F6): tasks

Status: DRAFT (2026-12-14). One visible behaviour per task, one small PR each. **F** marks a step only the founder
can do. Server (S) and iOS (I) run as two tracks; I1 to I3 don't need the server.

- [x] **0. F: answer `spec.md`'s questions, and OK the tables and API** (2026-12-14).
- [x] **S1. Migration `0015`** (`text_draft`, `ai_calls.bubble_id`, `ai_calls.action_id`, `bubbles.draft_text` and `draft_friend_id`, `note`, `note_tag`). Shows:
  the schema test; a second note on one day refused.
- [x] **S2. The text draft** (`POST /v1/bubbles/:id/draft`). Shows: tests for each 409, the count per bubble, a
  resent `actionId` answering the saved draft with no call, even at the limit, a fake AI failure.
- [x] **S3. Lines from "Anything to remember"**. Shows: a line on today's note, tagged; 501 characters refused; a resend saves it once; two accounts
  never see each other's.
- [x] **I1. Show up now opens a sheet** from the hold stage (promise) and both details sheets, plus the "Soon" Remind me
  instead (not on a rhythm nudge; it moves to the nudge's sheet in `specs/011-one-tap-promise`). Shows: screenshots
  next to the frames.
- [ ] **I2. NudgeUI: the draft's message bubble and the welcome-back sheet** (own PR, previews, F's OK).
- [x] **I3. The seven kind sheets**: Call, Directions, and the one-button kinds. Shows: a call and Maps opened on an
  iPhone.
- [x] **S4. Change it on the server** (E; API approved 2026-12-15). Shows: `spec.md`'s change and Undo tests.
- [x] **I4. Text**: the draft, edited by hand or with Change it (Warmer, Shorter, More casual, or your own words,
  typed or spoken; 3 changes; Undo), then Open Messages with it. Shows: a real text opened with a changed draft;
  Undo; no changes left.
- [x] **S5. The saved draft read back** (`GET /v1/bubbles/:id/draft`, approved 2026-12-15). Shows: its tests.
- [x] **I4b. Text opens the saved draft**: reopening Show up now, even after closing the app, shows the draft, its
  changes left and Undo, with no new first draft. Shows: close the app, come back, same words.
- [ ] **I5. Welcome back** and its answers through done (Did it on a nudge). Shows: leave the app, come back, We
  talked earns the stars; Not yet leaves it open; started at 1 AM, nothing asked at 4 AM.
- [ ] **I6. Anything to remember**. Shows: the line saved and read back.
- [ ] **7. F: on your iPhone,** `spec.md`'s last acceptance line.
- [ ] **8. Close F6:** tick `spec.md`'s criteria, each with its test or your check.
