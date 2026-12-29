# 016 Repeats (F12): tasks

Status: APPROVED (Tim, 2026-12-23). One visible behaviour per task, one small PR each, stacked with `gh stack`. **F** marks a step only
Tim can do. AI tests are paused (2026-12-20): eval cases are written, not run, and each AI PR says "Not checked
against the real AI (tests paused 2026-12-20)".

- [x] **0. F: answer the spec's 8 questions** (Tim, 2026-12-23).
- [x] **0a. F: OK the tables and routes** in `plan.md` (Tim, 2026-12-23).

Server
- [x] **S1. The date rules** (`rules/repeats.ts`, no database). Shows: Every day, Weekdays, Every Tue, Every 2 weeks
  from Tue Dec 22, Mon/Wed/Fri, Every month on the 31st (Feb 28, Feb 29 in 2028), an end date, across a
  daylight-saving night and the 3 AM day end; words for each.
- [x] **S2. The migration** (`regulars`, `regular_friends`, and `regular_id` and `regular_day` on `bubbles` and
  `reminders`). Shows: the migration test; existing promises and reminders read back unchanged.
- [x] **S3. Repeating reminders**, in small pull requests of at most 400 lines each. Shows: "Take vitamins, every day
  9 AM" makes one reminder a day, once, even with two runs at once; a done one stays done; a missed one leaves the tray
  with no `daysLate`; Stop repeating; B gets 404.
  - [x] **S3a.** The nightly job makes each rule's dates.
  - [x] **S3b.** `POST /regulars` saves a rule and makes its first dates.
  - [x] **S3c.** The tray, Coming up and Done know a repeating reminder.
  - [x] **S3d.** Change and stop a repeat:
    - [x] one date keeps its day, and never lands on another of its repeat;
    - [x] `PATCH /regulars/:id`;
    - [x] Stop repeating and its Undo;
    - [x] `fromReminderId`: a saved reminder becomes the first date.
  - [x] **S3e.** What a repeat says:
    - [x] `GET /repeats/preview`, the tray's footer;
    - [x] `GET /regulars`, with how it's going.
- [x] **S4. Repeating promises** (`POST`, `GET`, `PATCH /regulars`, dates made on save and by the nightly job). Shows:
  Gym with June every Tue makes the Tuesdays in the next 7 days, once, even with two runs at once; each date's
  reminder follows the rule's Remind me; Every Tuesday from now keeps a moved date's day.
  - [x] **S4a.** `POST /regulars` saves a promise's rule and makes its first dates; the nightly job makes the later ones.
  - [x] **S4b.** A promise says its repeat, and `GET /regulars` lists a friend's.
  - [x] **S4c.** Each date's reminder follows the rule's Remind me.
  - [x] **S4d.** `PATCH /regulars/:id` for a promise: its words, time, place, kind and friends.
  - [x] **S4e.** The same with a new repeat (Tue to Thu).
  - [x] **S4f.** `fromBubbleId`: a saved promise becomes the first date.
- [x] **S5. Skip, stop and the counts.** Shows: the second skip in a row answers `askToEnd`; Stop repeating keeps
  today's date and Undo brings the rest back; three Tuesdays kept, skipped and broken score like three hand-made
  promises (stars, streak, pips, rhythm).
  - [x] **S5a.** Stop repeating a promise, and its Undo.
  - [x] **S5b.** Skip one date, and `askToEnd` at the second in a row.
  - [x] **S5c.** One date moved onto another of its repeat is refused (`PATCH /bubbles/:id`, 409 `same_rule_day`).
  - [x] **S5d.** Each date scores like a promise made by hand.
- [x] **S6. Coming up and Today** (`repeating`, one next date per rule, the `repeat` field). Shows: a daily reminder
  and a weekly promise each appear once in the next 2 weeks, and once under Repeating.
  - [x] **S6a.** Coming up shows a repeating promise once, on its next date.
  - [x] **S6b.** `repeating`: every repeat that goes on, once, soonest first.
  - [x] **S6c.** A next date not made yet (a monthly one's) is on its day in Coming up, as the repeat itself.
- [ ] **S7. The chat** (`repeat-words.ts`, the card's `repeat`). Shows: "remind me every day at 9 to take vitamins"
  and "gym with June every Tuesday" read by code; words the code can't read leave Repeats empty; eval cases
  written, not run.
  - [x] **S7a.** Code reads the words (`repeat-words.ts`). "Every weekend" and "every second Tuesday" can mean two
    things, so the card asks.
  - [x] **S7b.** The chat's card carries the repeat. "For 2 weeks" counts from the first date made: once today's time
    has passed, that's tomorrow.
  - [ ] **S7c.** The AI's rules and the chat's guide say it can, after A4: an app from before then shows one day.
  - The chat's look at your days reads 30 rows at most and calls a missed date "open": a few daily repeats fill it.
  - The nightly nudges show the AI your last 10 bubbles with a friend (`night.ts`, `RECENT`): a daily promise fills them.

NudgeUI (each needs Tim's OK on previews and screenshots)
- [x] **U1. Repeats row** on the reminder and promise cards.
- [x] **U2. Repeats tray** with Custom's days and Ends, in two pull requests of at most 400 lines each.
  - [x] **U2a.** The calendar that picks when it ends.
  - [x] **U2b.** The tray around it: How often, Custom and Ends.
- [x] **U3. Repeating reminder row**, and the "Done · Next one tomorrow at 9 AM · Undo" pill.
- [x] **U4. Coming up's Repeating line and rule row**, and the repeat icon on a day's row.
- [x] **U5. "Just Tue Dec 22 / Every Tuesday from now"** and "Stop repeating Gym with June?" sheets.

App
- [x] **A1. The reminder card and tray** with repeats (after S3, U1 to U3).
- [x] **A2. The promise card** with repeats, change and stop (after S4, S5, U5).
  - [x] **A2a.** The card shows Repeats and Stop repeating, with Undo; the second skip in a row asks to stop.
  - [x] **A2b.** A change asks "Just Tue Dec 22" or "Every Tuesday from now"; a date moved onto another of its repeat
    offers "Skip this one".
  - [x] **A2c.** The same question for the card's Remind me.
  - [x] **A2d.** A tap in Coming up opens its next date; one not made yet opens the repeat's own card, with Skip this one
    and Stop repeating. Every skip has Undo.
  - [x] **A2e.** The Repeats row on a saved promise opens the tray: Never becomes a repeat with this promise as its first
    date, a changed repeat is for every date with nothing asked, and Never on a repeating one asks to stop.
  - [x] **A2f.** The same row and tray on a new promise; Promise it makes the repeat with everything on the card. Every
    week and Every month go with the card's day when it moves.
  - Every day is taken on an "Every day" promise, so a missed one has no new day to pick: hide Pick a new day there (for
    Tim to confirm).
  - Turning Remind me off sends the repeat's pings along; without them the server goes back to the default.
- [x] **A3. Coming up and the friend's page** (after S6, U4).
- [ ] **A4. The chat card** (after S7).
- [ ] **A5. F: on your iPhone:** make "Take vitamins, every day 9 AM", mark it done, leave it the next day, and see it
  ping each morning; make "Gym with June, every Tue" and keep one.
