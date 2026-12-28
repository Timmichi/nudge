# 004 Today (F3): tasks

Status: DECIDED (2026-12-06). One visible behaviour per task, one small PR each. **F** marks a step only the founder can
do.

- [x] **0. F: answer the spec's questions** (2026-12-06, "Decided" in `spec.md`).
- [ ] **1. The bubble tables.** Shows: tests that a bubble can't point at someone else's friend, that deleting a friend
  or an account leaves no bubble behind, and the schema test passing with the two new tables.
- [ ] **2. The order and the words** (`src/rules/today.ts`). Shows: the 20-fixture order test; a fast-check property
  that any shuffle of a board gives the same order; label and line tests for each kind, in a time zone ahead of and
  behind UTC. (StrykerJS comes with F7's rules; `plan.md`, "Later".)
- [ ] **3. `GET /v1/today`.** Shows: tests for all 7 days in order, the strip's faces and counts, done bubbles counted,
  your time zone, and B never seeing A's bubbles.
- [ ] **4. Staging samples** (decision G). Shows: a test that it isn't there on production (it is on staging and the Mac); seven bubbles (six on today's board,
  one in the strip), one of them a promise to yourself.
- [ ] **5. Today reads the server.** Shows: the fake-server test; screenshots of Today with samples next to
  `UpNext/default` and `UpNext/other-day`.
- [ ] **6. Five or more bubbles scroll** (`UpNext/many`). Shows: screenshots, the hint, 60 fps with 10 bubbles.
- [ ] **7. Today's people** (`UpNext/people-open`). Shows: screenshots.
- [x] **8. Swipe between days.** Shows: a screen recording.
- [ ] **9. The all-clear moment and its haptic,** and the quiet all-clear until the day ends at 3 AM. Shows: a recording; Reduce
  Motion's fade.
- [x] **10. F: Bubble's new look** (the person chip, the stamp at 45°, sized by its words): approved 2026-12-06; its own
  NudgeUI pull request with screenshots.
- [ ] **11. F: on your iPhone,** Nudge Staging with samples: Today, the strip, another day.
- [ ] **12. Close F3:** tick `spec.md`'s criteria, each with its test or your check.
