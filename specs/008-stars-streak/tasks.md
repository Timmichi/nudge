# 008 Stars and streak (F7): tasks

Status: DRAFT (2026-12-14). One visible behaviour per task, one small PR each. **F** marks a step only the founder can
do. Server and iOS run as two tracks; iOS starts on fakes of the new answers and switches when the server lands.

- [x] **0. F: answer `spec.md`'s questions A to C, and OK the tables and the API.** (2026-12-14.)

Server
- [x] **1. The tables** (`0013_stars_streak`), with done, caught-up and Undo writing `star_events` beside
  `stars_earned` from then on. Shows: the schema test; `star_events` filled from today's `stars_earned`, with the total
  unchanged; a done and an Undo after the migration kept in step in both; the new pip reasons accepted, an unknown one
  refused.
- [x] **2. Star limits** (`rules/stars.ts`; the ledger reconciled with `stars_earned`, then the total switches to the
  ledger after a check that it matches; wipes keep the old counter for rollback; StrykerJS set up, its report on the PR). Shows: fast-check
  properties for the biggest-per-friend rule (by worth, so the week's limit can't lower it), 800 a week and 30 a day
  for yourself, and any order of done and Undo (the week's later rows worked out again too); Today's live per-friend
  numbers matching each friend's row in the done answer below the week's limit (a bubble with two friends can show ★80
  and pay +160 in all); `noneBecause` and `weekFull`; a wipe after the switch keeps the total.
- [x] **3. The streak rules** (`rules/streak.ts`). Shows: fast-check for never miss twice, quiet days, at risk, the month
  ring and milestones, in UTC−10 and UTC+14 and on both daylight-saving nights (the day boundary: `rules/day.test.ts`).
- [x] **4. The pip rules** (`rules/pips.ts`). Shows: fast-check for one change a day, a loss beating a gain, overdue each
  rhythm length, never below 1 or above 5, made up.
- [x] **5. The check-in** (`GET`/`POST /check-in`, `rules/checkin.ts`). Shows: the 12-hour clock and the 7-day limit;
  Submit twice settles once; a day with one row unanswered is refused, but a promise to yourself left blank isn't; B can't read or answer A's.
- [x] **6. Settling** (the hourly job, and Next day moving the check-in clocks). Shows: closed days settle as they stand,
  a day nobody came back to settles after 7 days, a day with nothing waiting settles at 3 AM, a rhythm running out costs
  its pip then, `settled_by` recorded; the provisional streak in the done answer (done, caught up, call off, skip, not
  today, promise: `test/integration/today-streak.test.ts`). Left for Tim: Undo and "Sam cancelled" answer with the bare
  bubble, so carrying `streak` changes their shape; until then the app reads it from `GET /today`.
- [x] **7. Today, stars and streak reads** (`/today` fields, `GET /stars`, `GET /streak`, `POST /streak/seen`). Shows:
  `wentUp` and `lost` once each, then gone after `seen`; a bubble that would add nothing has `stars` 0 and shows no number
  (never "★ 0"; the bubble part shipped early, 2026-12-15).
  (`test/integration/today-streak.test.ts`, `streak-sheets.test.ts`.)

iOS
- [x] **8. The check-in sheet and the "to settle" pill** (frames `Sheet/check-in · …`, `Toast · to settle`). Shows:
  screenshots of yesterday, several days, after a No and Later (`pr-screenshots/f7-check-in-sheet/`); the pill's
  and the note's words (`SettlePillWordsTests`, `CheckInNoteTests`); the journey answers a real day after Next day
  (`CheckInJourneyTests`). (#361, #362, #391, #389, #363, #364.)
- [ ] **9. The streak chip's states** (at risk, on hold, the evening pulse, the month ring; drawn in the motion prototype
  first). Shows: a video for the founder before the app PR.
- [ ] **10. The streak going up full screen, milestones and the lost sheet** (in the motion prototype first; `Streak/lost`). Shows: the
  prototype video for the founder, then the app's.
- [x] **11. The streak and stars sheets**, with "Full week ★" (`Sheet/streak`, `Sheet/stars`, `Celebrate/done · stars full`).
  The stars sheet lists the kinds' values and the week against 800, with no worked examples (Tim, 2026-12-15).
  Also the stars chip's "770 / 800" from 700 (the date beside it "TUE 24"), "Full week ★" under the pill that reaches
  it (no "· week's stars full" on the pill; Tim, 2026-12-15), and a friend's bubbles taking their new number right
  after a done. (NudgeUI #416, #417; screens #419, #420, #423; `StarsWeekTests`, `StreakSheetTests`,
  `UITests/StarsJourneyTests`.)
- [x] **12. Pips from the server everywhere they show** (the friend page, the hold stage, the check-in's lines). Shows: screenshots.
  The friend page and the hold stage read `GET /v1/friends`' pips, read again after Submit, Next day and coming back
  to the app (`HomeView`'s refresh); the check-in's lines draw no pips, only say "gets the pip back", which the
  server's make-up rule keeps true. Screenshots in #424.

Each tap counts (`spec.md` "Each tap counts", OK'd 2026-12-20); since 2026-12-24 the sheet sends them on Save ("Answers count on Save")
- [ ] **15. The spec** (this change): every Submit rule replaced, the decision in `docs/history.md`.
- [ ] **16. Server: an answer per tap** (`POST /check-in/answers`, migration `0021`). Shows: each answer counts at once
  and a resend counts once; another answer replaces the first, taking away what it made, also on a promise with two
  friends; refused once the day settled; B can't answer A's rows; the old Submit still settles.
- [ ] **17. Server: when an answered day settles** (the 10 s and 15 min guards, `settled_by answered`, `GET /check-in`'s
  `answered`). Shows: a day all answered settles on Today's read, not within 10 s; days answered out of order settle in
  date order.
- [ ] **18. iOS: the sheet answers on each tap** (`nudge-v1-final.pen`, "Row · morning check-in": `Sheet/check-in · …`,
  with `· did it another day`, `· can't count`, `· reopened`; `UpNext/after closing the check-in`). Shows: screenshots of each state; the stars chip moving on the tap; the journey answering a real day.

Finishing the check-in (`spec.md` "Finishing the check-in", OK'd 2026-12-20; its own stack, after 15 to 18)
- [ ] **19. Server: what a settled day did, read on Today** (`GET /today`'s `finished`, `POST /check-in/finished/seen`,
  migration `0023`; OK'd 2026-12-20). Shows: tests for a cleared day, a missed day, a 3-day return, a friend up one day
  and down another, and the moment playing once.
- [ ] **20. iOS: the sheet's cleared and missed words, and Today's moment** (board rows "Row · finishing the check-in" and "· missed day and milestone").
  Shows: screenshots of a cleared day, a missed day, a pip up and a pip down; Reduce Motion; full screen only at day 7.

The streak and stars page (`spec.md` item 6, Tim, 2026-12-23)
- [ ] **21. iOS: one page in place of the streak sheet and the stars sheet.** Shows: tests that a tap on a tile swaps the
  sides, that the page keeps its height, and that each chip opens it on its own side; pictures of both sides in light and
  dark, at 0, 41 and 365 days and at the largest text; one swipe closing it.

The streak and stars in one pill (`spec.md` item 7, Tim, 2026-12-23)
- [x] **22. iOS: one glass pill at the top of Today** that opens the page, also with no streak. Shows: tests of its
  width, its words and "12.4k"; the journey opening the sheet with no streak; films in light and dark.

- [ ] **13. F: on your iPhone,** Nudge Staging with Next day: the spec's last acceptance line.
- [ ] **14. Close F7:** tick `spec.md`'s criteria, each with its test or your check, and link the rules' mutation reports.
