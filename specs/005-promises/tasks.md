# 005 Promises and Coming up (F4): tasks

Status: DECIDED 2026-12-07. One visible behaviour per task, one small PR each (`plan.md`). **F** marks a step only
the founder can do.

- [ ] **0. F: confirm the doubled star values** (`spec.md`, decided item 18, inferred from your words).
- [ ] **1. The promise columns and `bubble_changes`** (`0007_promises`). Shows: tests that the database refuses a
  promise with no first day, a place on a Text promise and a second row for the same friend; the schema test passing.
- [ ] **2. The promise rules.** Shows: unit tests for the bonus (made ahead, moved, moved back, kept early, made on the
  day, a friend added on the day, counts as changed, Pick a new day), stars per friend, what's locked on its day.
- [ ] **3. Make, change and promise a nudge**, several friends. Shows: tests for each answer, a retry making one
  promise, B never touching A's, Today reading `friends`.
- [ ] **4. Keep it, call it off, Sam cancelled, I went anyway, Pick a new day, Undo, We caught up.** Shows: a test per
  state move, the midnight guard, undo inside and after 10 s, last caught up after keeping, retries.
- [ ] **5. Delete, restore, Recently deleted, the 30-day wipe.** Shows: tests for hidden, restored, wiped on day 31.
- [ ] **6. `GET /coming-up`.** Shows: tests for the 14 days, months, order, no nudges, no deleted, B never seeing A's.
- [ ] **7. F: approve the person chip (several friends) and the What field** (NudgeUI): previews and screenshots.
- [ ] **8. The promise card.** Shows: screenshots of new, edit, several friends, Just you, the merge question, the
  move sheet's bonus line, the "coming soon" pill.
- [ ] **9. Answering sheets and the Undo toast.** Shows: screenshots of each sheet, a promise to yourself's, Undo.
- [ ] **10. We caught up.** Shows: screenshots of the sheet and the friend's page after.
- [ ] **11. The Coming up tab and search.** Shows: screenshots of All, Promises, a month opened, a search, empty.
- [ ] **12. Recently deleted.** Shows: screenshots of the list, a restore, Delete now.
- [ ] **13. A failed save rolls back.** Shows: the fake-server test; a recording of "Couldn't save · Try again".
- [ ] **14. F: on your iPhone,** Nudge Staging: make, merge, move, undo, keep early, call off, We caught up, delete
  and restore, Coming up, search.
- [ ] **15. Close F4:** tick `spec.md`'s criteria, each with its test or your check.
