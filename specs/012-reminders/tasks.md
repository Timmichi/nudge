# 012 Reminders (F11 and F11a): tasks

Status: approved (2026-12-16). One visible behaviour per task, one small PR each. **F** marks a step only Tim can do.
Server (S) and iOS (I) run as two tracks; I1 to I3 need no server, and the screens start on fakes of the new answers.

- [x] **0a. F: answer questions 1, 3 and 4** (2026-12-16; written into `spec.md` and the main spec's F5 and F11a).
- [x] **0. F: the final OK** on `spec.md` and the tables and routes in `plan.md` (2026-12-16).

Server
- [ ] **S1. The tables** (`reminders`, `reminder_pings`, `devices`, the `users` columns, `check_in_days.warned_at`).
  Shows: the schema test (triggers, indexes, CHECKs); a second reminder for one promise refused.
- [ ] **S2. The rules** (`rules/reminders.ts`, `GET /reminders/default-pings`). Shows: fast-check for a promise's
  three defaults, the 9 AM fallback, a 12:30 AM promise, a ping on a daylight-saving night, a reminder's day, the
  tray from the first ping until ticked, "Still need it?" on the 3rd day after, New day's dates and a move's shift,
  in UTC−10 and UTC+14.
- [ ] **S3. Reminder routes** (make, change, done with Keep it, New day, Undo, delete, restore, Delete now). Shows:
  B gets 404 on each of A's; a resend makes one reminder; a ping in the past refused; no WHAT refused; New day then
  Undo gives back the old day and pings; No day yet leaves no ping.
- [ ] **S4. Promises and their reminders** (`POST /bubbles` default, `PATCH` move or keep, done, call-off and its
  Undo, `make-reminder`, `fromBubbleId` answering a nudge). Shows: each with its pings read back.
- [ ] **S5. Today and Coming up carry reminders** (after I5 is on TestFlight, section 9). Shows: the tray answer with
  `daysLate`, a promise's bell fields, reminder items and "No day yet" in Coming up.
- [ ] **S6. Pings by APNs** (`POST /devices`, the each-minute job). Shows, with a fake APNs and clock: a due ping
  sent once; a crash between send and mark sends it again with the same `collapse-id`; two runs at once send it
  once; done, deleted, switched-off and called-off never ping; over an hour late isn't sent; a 410 token deleted.
- [ ] **S7. Nudge's three notifications and Settings** (`PATCH /me`, `opened_at`). Shows: the review once at its
  time with tomorrow's promises, none with nothing tomorrow; 6 PM only with something open; the check-in warning
  an hour before `closes_at`, once; the evening review quiet after 72 hours without an open, back after one.

iOS
- [ ] **I1. NudgeUI: the reminder card** (F11a frames; For with face or Just me; "+ Add another time"; the line "A
  reminder pings you. No stars, no streak."; Save reminder and Cancel, or "Make it a promise instead" for 010's chat).
  Own PR, every state, Tim's OK.
- [ ] **I2. NudgeUI: the tray and its rows** (tick, the day mark, "· 3 days late" with "Still need it? New day ·
  Done · Delete" and New day's four choices, +, empty, the menu's "Make it a promise"), and the reminders button's
  count. Own PR, Tim's OK.
- [ ] **I3. NudgeUI: the bell on `Bubble` and the Remind me row** on the promise card (on, off, two pings, "Notifications
  are off"). Own PR, Tim's OK.
- [ ] **I4. Making and changing reminders by hand** (＋ Reminder, the tray's +, a friend's page, Coming up), the tray
  on Today, tick (and "It still pings you Sat at 9 AM") and Undo, "Still need it?" acting at once, delete and
  Recently deleted. Shows: screenshots by the frames.
- [ ] **I5. Coming up's reminders**: the Reminders chip, "No day yet", search, a reminder row opening its card; reads
  `type: "reminder"` and skips types it doesn't know. Shows: screenshots.
- [ ] **I6. A promise's reminder**: the row on every promise card, "Reminder moved to … · Keep the old time", "It still pings you
  Sat at 9 AM", Make it a reminder instead, Remind me instead (the card, filled in), and Remind me in the check-in, after a call-off and after
  a rhythm renewal. Shows: a video of each sheet.
- [ ] **I7. Notifications on the phone**: the capability, the token, iOS's question at the first save that leads to one,
  taps opening the tray, tomorrow or the check-in, and Settings › Notifications linked from iOS Settings. Shows: a
  screenshot of each.

Design A, "The day and its pings" (Tim, 2026-12-22)
- [ ] **A1. Spec** (this): one day on the card, pings as sentences, a reminder pings only when it has a time.
- [ ] **A2. API: a reminder pings only when it has a time.** No `no_ping` for a day with no ping; the tray from its day
  or first ping; no default ping for a day alone; a moved day moves its pings; Make it a reminder instead with no
  pings to come. Shows: rule and integration tests.
- [ ] **A3. API: the chat's day-only reminder has no ping** (tell-cards, the news case). Shows: unit tests; the chat
  evals run by hand by Tim.
- [ ] **A4. NudgeUI: the day and ping rows, the ping picker, the tray row's bell.** Own PR, every state, Tim's OK.
- [ ] **A5. The card: the day and its pings,** saved as WHEN IT HAPPENS, the picker tray, the move rule. Shows:
  screenshots by A1 to A4, the journey with a day-only and a timed reminder.
- [ ] **A6. The tray: the bell line, Change the day, a time for a day-only reminder.** Shows: screenshots by A6.
- [ ] **A7. The chat's reminder card:** the day row and ping sentences. Shows: a screenshot.

- [x] **P1. API: the 6 PM notification names today's open promises with no reminder today** (spec, point 9). Shows: rule and
  integration tests for a promise with no time of day, one with a reminder, one turned off by hand, one already kept, and
  one with a friend due the same day.

Who a reminder is about (draft, 2026-12-31; each after Tim's OK of the spec)
- [ ] **W1. NudgeUI: the card's friend line and the tray row's "About Sam".** The empty tag spot, "Sam?" and "About
  Priya ×". Own PR, a preview of every state, screenshots, the board's Components page, Tim's OK.
- [ ] **W2. The card: names in the details, "Sam?", and picking a friend** with the tray's picker. Shows: a unit test for
  each row of the spec's table and for rules 5 and 6; a journey that picks a friend the words don't name, saves, and
  finds them on the reminder.

- [ ] **8. F: the setup in `plan.md`** (the APNs key into Railway, Push Notifications on the app id).
- [ ] **9. F: on your iPhone** (Nudge Staging against staging, after S6 and 8): make a reminder for two minutes from
  now and lock the phone; it pings once. Make "Dinner with Noah" for tonight, see the bell, move it and see its reminder move;
  call it off and see no ping. Tick a reminder and Undo. With Next day, let one go 3 days late and pick New day ›
  Tomorrow. Get the 8 PM review and the 6 PM one (set their times a
  minute ahead in Settings › Notifications). Screenshots.
- [ ] **10. Close F11:** tick `spec.md`'s criteria, each with its test or your check.
