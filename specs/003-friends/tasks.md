# 003 Friends (F2): tasks

F2 itself was built before this file existed (see `spec.md`). This file holds what's added to it since.

## Pronouns (2026-12-22)

Status: approved by Tim 2026-12-22. One small PR each, stacked with `gh stack`. **F** marks a step only Tim can do.

- [x] **0. F: OK the spec and the board** ("Exploring · pronouns on a friend").
- [x] **P1. Migration and API** (0034 `friends.pronouns`). Shows: `POST /friends` with `pronouns: "she"` reads back
  `"she"`; left out reads back `null`; `PATCH` with `pronouns: "they"` changes it and with `remove: ["pronouns"]`
  empties it; both at once is 400; `"her"` is 400; a friend saved before the migration reads `null`; B can't set A's
  friend's pronouns (404). The generated Swift client has the three values.
- [ ] **P2. The Pronouns row on Add a friend and Edit friend** (iOS). Shows: picking He/him and adding Noah saves
  `he`; tapping He/him again clears it; on Edit, picking They/them and Save sends only `pronouns`, clearing sends
  `remove: ["pronouns"]`, and Save with no change sends nothing. Screenshots of every board frame: empty, each choice
  picked, and a long name, on both sheets.
- [ ] **P3. The friend look-ups filter and count by pronouns** (spec 010, `tools.md`, after the look-ups' own L
  tasks). Shows: with 9 she, 7 he, 2 they and 5 not set, "What's my ratio of girls to guys?" says 9 to 7 and names
  the 2 and the 5, digit for digit; with none set it says none are set yet and where to add them; a friend's name or a
  note never changes a count.
