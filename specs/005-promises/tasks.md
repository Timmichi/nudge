# 005 Promises and Coming up (F4): tasks

Status: DRAFT. One visible behaviour per task, one small PR each (`plan.md`). **F** marks a step only the founder can do.

- [ ] **0. F: answer the spec's questions A to J** (`spec.md`, "Questions for you").
- [ ] **1. The promise columns** (`0006_promises`). Shows: tests that the database refuses a promise with no first
  day and a place on a Text promise, and saves a promise to yourself; the schema test passing.
- [ ] **2. The promise rules.** Shows: unit tests for the bonus (made ahead, moved, moved back, kept early, made on the
  day, Pick a new day), half stars rounding up, what's locked on its day, which call-offs break.
- [ ] **3. Make, change and promise a nudge** (`POST /bubbles`, `PATCH /bubbles/:id`, `POST /bubbles/:id/promise`).
  Shows: tests for each answer in the spec's table, a retry making one promise, B never touching A's.
- [ ] **4. Keep it, call it off, Sam cancelled, Pick a new day.** Shows: a test per state move, the midnight guard,
  the friend's last caught up date after keeping, retries giving the same answer.
- [ ] **5. `GET /coming-up`.** Shows: tests for the 14 days, the month counts, the order, no nudges, B never seeing A's.
- [ ] **6. F: approve the person chip and the What field** (NudgeUI): previews and screenshots first.
- [ ] **7. The promise card.** Shows: screenshots of new, edit, a promise to yourself, the move sheet's bonus line.
- [ ] **8. Call it off and "I can't make it".** Shows: screenshots of both sheets and "Still want to…?".
- [ ] **9. The Coming up tab and search.** Shows: screenshots of All, Promises, a month opened, a search, empty.
- [ ] **10. A failed save rolls back.** Shows: the fake-server test; a recording of "Couldn't save · Try again".
- [ ] **11. F: on your iPhone,** Nudge Staging: make, move, keep early, call off, Coming up, search.
- [ ] **12. Close F4:** tick `spec.md`'s criteria, each with its test or your check.
