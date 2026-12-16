# 013 Edit in place: tasks

Status: DECIDED (2026-12-16). One `gh stack`. **F** marks a step only Tim can do.

- [x] **0. F: pick the style** on the try build (Tim, 2026-12-16: "edit in place definitely looks the best … the round
  glass edit button"), and the saving design (Tim, 2026-12-16).
- [x] **1. F: OK the server's Undo for undoing a move** (no API change; coordinator for Tim, 2026-12-16).
- [x] **2. Spec** (this folder, `nudge-rebuild-spec.md` F6, `docs/history.md`).
- [x] **3. NudgeUI: `PencilButton` and `TitleWithButtons`.** Shows: previews (short, wrapping, with dice, large type),
  a snapshot test, screenshots, the component on the board's Components page.
- [x] **4. NudgeUI: the sheet's keyboard.** The strip, a tap outside, a drag; keeps its height; Done gone. Shows: the
  keyboard UI tests updated.
- [x] **5. NudgeUI: the sheet's title and save line.** The editable title with the pencil; "Saved · Undo" and
  "Couldn't save · Try again". Shows: previews, screenshots.
- [x] **6. Saving in the background** (`InPlaceEdits`, `TodayStore`). Shows: the unit tests in `plan.md`.
- [x] **7. A promise's sheet edits in place.** Shows: UI tests, screenshots.
- [x] **8. The nudge sheet edits in place** (title, pencil and dice; reroll ordering). Shows: tests, screenshots.
- [x] **8b. The nudge sheet's "Renews your rhythm with …" line** (Tim, 2026-12-16), from `renewsRhythmFor` as on a
  promise's sheet. Shows: a unit test, the nudge sheet's UI test.
- [ ] **9. F: on your iPhone:** open a promise, tap the pencil, type, tap outside: "Saved · Undo", then Undo; pick
  two times quickly; move it a day and Undo (the bonus stays); turn on Airplane Mode and change Details: "Couldn't
  save · Try again", turn it off and tap; swipe the sheet away while typing; open a rhythm nudge, change its words,
  then roll the dice.
- [ ] **10. F: OK the Day page** (board "Exploring · moving a promise's day (concept, 2026-12-16)"), the stars on its
  line, and the words in `spec.md`, "Moving the day".
- [ ] **11. NudgeUI: a page inside a sheet** (Back named after the page before, the slide, the swipe from the left
  edge). Shows: previews, a snapshot test, screenshots.
- [ ] **12. What a move costs** (`MoveCost`), from the promise's first day, its bonus and the moves saved in place.
  Shows: unit tests for each line.
- [ ] **13. The Day page** in a promise's sheet. Shows: snapshot tests of each line, the UI test that a day with a
  cost doesn't save until its button is tapped, screenshots.
- [ ] **14. F: on your iPhone:** open a promise for a later day, tap the day: the page slides in; tap a day, read the
  line, tap Back (nothing changed); tap a day and its button; open it again and move it to today.
