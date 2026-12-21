# 016 Repeats (F12): tasks

Status: DRAFT. One visible behaviour per task, one small PR each, stacked with `gh stack`. **F** marks a step only
Tim can do. AI tests are paused (2026-12-20): eval cases are written, not run, and each AI PR says "Not checked
against the real AI (tests paused 2026-12-20)".

- [ ] **0. F: answer the spec's 8 questions** and OK the board.
- [ ] **0a. F: OK the tables and routes** in `plan.md`.

Server
- [ ] **S1. The date rules** (`rules/repeats.ts`, no database). Shows: Every day, Weekdays, Every Tue, Every 2 weeks
  from Tue Dec 22, Mon/Wed/Fri, Every month on the 31st (Feb 28, Feb 29 in 2028), an end date, across a
  daylight-saving night and the 3 AM day end; words for each.
- [ ] **S2. Migration 0029** (both tables' repeat columns, `regulars`, `regular_friends`, `bubbles.regular_id` and
  `regular_day`). Shows: the migration test; existing promises and reminders read back unchanged.
- [ ] **S3. Repeating reminders** (`repeat` on `POST` and `PATCH /reminders`, done moves it, Undo, the hourly move,
  `GET /repeats/preview`). Shows: "Take vitamins, every day 9 AM" ticked, missed and ignored for a week is one row
  pinging daily; Undo puts the day back; no `daysLate`; delete stops it; B gets 404.
- [ ] **S4. Repeating promises** (`POST`, `GET`, `PATCH /regulars`, dates made on save and by the nightly job). Shows:
  Gym with June every Tue makes the Tuesdays in the next 7 days, once, even with two runs at once; each date's
  reminder follows the rule's Remind me; Every Tuesday from now keeps a moved date's day.
- [ ] **S5. Skip, stop and the counts.** Shows: the second skip in a row answers `askToEnd`; Stop repeating keeps
  today's date and Undo brings the rest back; three Tuesdays kept, skipped and broken score like three hand-made
  promises (stars, streak, pips, rhythm).
- [ ] **S6. Coming up and Today** (`repeating`, one next date per rule, the `repeat` field). Shows: a daily reminder
  and a weekly promise each appear once in the next 2 weeks, and once under Repeating.
- [ ] **S7. The chat** (`repeat-words.ts`, the card's `repeat`). Shows: "remind me every day at 9 to take vitamins"
  and "gym with June every Tuesday" read by code; words the code can't read leave Repeats empty; eval cases
  written, not run.

NudgeUI (each needs Tim's OK on previews and screenshots)
- [ ] **U1. Repeats row** on the reminder and promise cards.
- [ ] **U2. Repeats tray** with Custom's days and Ends.
- [ ] **U3. Repeating reminder row**, ticked with its next time, and the "Done for today · next tomorrow 9 AM" pill.
- [ ] **U4. Coming up's Repeating line and rule row**, and the repeat icon on a day's row.
- [ ] **U5. "Just Tue Dec 22 / Every Tuesday from now"** and "Stop repeating Gym with June?" sheets.

App
- [ ] **A1. The reminder card and tray** with repeats (after S3, U1 to U3).
- [ ] **A2. The promise card** with repeats, change and stop (after S4, S5, U5).
- [ ] **A3. Coming up and the friend's page** (after S6, U4).
- [ ] **A4. The chat card** (after S7).
- [ ] **A5. F: on your iPhone:** make "Take vitamins, every day 9 AM", tick it, skip ticking the next day, and see it
  ping each morning; make "Gym with June, every Tue" and keep one.
