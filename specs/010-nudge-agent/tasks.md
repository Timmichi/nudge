# 010 The Nudge agent (F9, with F11's reminders): tasks

Status: DRAFT (2026-12-14). One visible behaviour per task, one small PR each. **F** marks a step only the founder
can do. Server (S) and iOS (I) run as two tracks once F6 is merged; I1 to I4 don't need the server.

- [ ] **0. F: OK the tables and routes in `plan.md`**, and the questions in its PR.
- [ ] **0b. Write `specs/011-reminders/spec.md`** (F11 and F11a: the card, pings, the tray, the evening-before and
  6 PM notifications, Settings), for the founder's OK before S6.
- [ ] **S1. The agent's tables.** Shows: the schema test; a `tidy` row with words refused; the 14-day clear.
- [ ] **S2. The gate and the crisis word list.** Shows: no AI call without consent, when paused, at 40 today, at
  20,000 this month, over 2,000 characters, or at 6 a minute; "I want to end it all" while over the limit gives
  `crisis` and saves nothing.
- [ ] **S3. `tell` with `screen`.** Shows: a fake Anthropic answering each form; a refusal, a wrong form or a
  141-character What thrown away as `cannot_help`; `screen` saying self-harm wins over any card; notes sent in their
  labelled block with numbers and emails stripped; a resend makes no second call.
- [ ] **S4. `tidy` and consent.** Shows: an email kept through tidying; a lost marker keeps the raw words; Allow
  and Not now on `/v1/me`.
- [ ] **S5. Save as a note (batch lines).** Shows: 2,340 characters saved as lines, every character kept; a failed
  save saves none; a full note refused; a resend saves nothing twice.
- [ ] **S6. Reminders.** Shows: make, read, change, done and delete; one reminder per promise; B never sees A's.
- [ ] **S6b. Pings by APNs** (`push_devices`, the each-minute job). Shows: a due ping sent once with a fake APNs;
  a run twice sends nothing twice; a deleted reminder never pings.
- [ ] **S7. The evals in CI.** Shows: the 51 cases passing on staging's prompt; a forced off-topic failure blocks the PR.
- [ ] **I1. NudgeUI: the two-bubble mark and the cooking animation** (own PR, previews, F's OK).
- [ ] **I2. NudgeUI: the chat pieces** (line, cards, change line with Undo, chips, listening bar), F's OK.
- [ ] **I3. NudgeUI: the consent sheet, the crisis screen, the reminder card**, F's OK.
- [ ] **I4. Speaking** (SpeechAnalyzer, tap and ✓, 2 minutes). Shows: a recording on an iPhone, cut at 2:00.
- [ ] **I5. The chat, end to end.** Shows: "Dinner with Noah Fri 7, remind me at 6" → Promise it → on Today;
  "make it Sunday" changes the same card; Undo brings Friday back; closing and reopening keeps the chat.
- [ ] **I6. Reminders on the phone.** Shows: the tray lists them; a real ping arrives at its time on an iPhone
  with the app closed (staging, after the APNs key).
- [ ] **I7. Too long, Save as a note, feedback, Report.** Shows: a 2,340-character paste saved whole; the mail
  sheet filled in to support@trynudge.so.
- [ ] **8. F: the setup steps in `plan.md`.** I'll give the clicks.
- [ ] **9. F: on your iPhone,** talk to Nudge for a day; then the pre-launch attack scan.
- [ ] **10. Close F9:** tick `spec.md`'s criteria, each with its test or your check.
