# 007 Hold and drop, and Show up now (F6): tasks

Status: DRAFT (2026-12-14). One visible behaviour per task, one small PR each. **F** marks a step only the founder
can do. Server (S) and iOS (I) run as two tracks; I1 to I3 don't need the server.

- [ ] **0. F: answer `spec.md`'s A to E, and OK the tables and API.**
- [ ] **S1. Migration `0013`** (`text_draft`, `ai_calls.bubble_id`; `notes` and `note_lines` if C is now). Shows:
  the schema test; the CHECKs refusing a 501-character line and a second note on one day.
- [ ] **S2. The text draft** (`POST /v1/bubbles/:id/draft`). Shows: tests for each 409, the count per bubble, a
  resent `actionId`, no call at the cap, a fake AI failure.
- [ ] **S3. Note lines from "Anything to remember"** (if C is now). Shows: a line on today's note, tagged; two accounts
  never see each other's.
- [ ] **I1. Show up now opens a sheet** from the hold stage (promise) and both details sheets, plus "Show up now
  instead" and the "Soon" Remind me instead. Shows: screenshots next to the frames.
- [ ] **I2. NudgeUI: the draft's message bubble and the welcome-back sheet** (own PR, previews, F's OK).
- [ ] **I3. The seven kind sheets**: Call, Directions, and the one-button kinds. Shows: a call and Maps opened on an
  iPhone.
- [ ] **I4. Text**: the draft, edit and reroll, then A's way of sending. Shows: a real text opened with a draft.
- [ ] **I5. Welcome back** and its answers through done (Did it on a nudge). Shows: leave the app, come back, We
  talked earns the stars; Not yet leaves it open.
- [ ] **I6. Anything to remember** (if C is now). Shows: the line saved and read back.
- [ ] **7. F: on your iPhone,** `spec.md`'s last acceptance line.
- [ ] **8. Close F6:** tick `spec.md`'s criteria, each with its test or your check.
