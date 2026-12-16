# 014 A quick new promise: plan

Status: DECIDED by Tim on 2026-12-16 (see `spec.md`). iOS only. One `gh stack`, one visible change per PR, each
under 400 lines. The PromiseSheet steps wait for the day-picker stack (#478 to #481) to be on `main`.

## API: no change

- `POST /v1/bubbles` already takes `friendIds`: `[]` is a promise to yourself, at most 5, and a promise is never both
  (`specs/005-promises`). Me and friends never mixing is the app's rule on top.
- What's on each day comes from what the sheet already loads: Today's 7 days (`store.board`) and `GET /v1/coming-up`
  (`PromiseCalls.comingUp`), which answers every open promise ahead, the months after the next 14 days included.
  `PromiseSheet.allPlans` already merges them for the Day page. The quick picks read the same map.
- The faces' order is `FriendsStore.all`, the server's "Who needs you" groups in order.

## iOS (`apps/ios`)

- **Q1 NudgeUI `MakeChips`.** ＋ Promise, ＋ Reminder and ＋ Note, out of `ActionBox`'s private chip, so the box and
  Today draw the same chips. The box gains ＋ Note. Snapshot test, light and dark.
- **Q2 Today's chips.** `BottomChrome`'s Today row puts `MakeChips` above the action bar, under the same glass ID as
  the box's, so they ride up with it. Hidden with the row while a bubble is held. ＋ Note shows "Notes are coming
  soon" until F8. UI test: ＋ Promise on Today opens the sheet with no box.
- **Q3 NudgeUI `FacePicker` and `QuickPicks`.** `FacePicker`: Me, then faces; the ringed first match; picked faces
  with a maroon ring and check; faded once 5 are picked. `QuickPicks`: chips with who's on the day (two faces, "+2",
  a dot), one lit in maroon, scrolled to the lit one. Previews of every state, snapshot tests.
- **Q4 Who first** (after #481 is on `main`). `PromiseSheet`'s new mode opens on Who: the title field filters the
  faces, then holds What. The rules in a small value type, `WhoPick` (pick, take off, Me versus friends, at most 5,
  the ringed match, the title's prompt), with unit tests from the spec's examples. Opened with friends, it starts on
  What; with words too, keyboard down.
- **Q5 Day and Time on the keyboard.** `DayWords` and `TimeWords` turn "fri", "tom", "27", "7" into picks (unit
  tests: the spec's examples, a Friday typed on a Friday, "7" after 7 PM has passed). The Day and Time rows become
  fields while their step is on, with `QuickPicks` pinned to the keyboard's top edge. Return walks Who, What, Day,
  Time; after Time the keyboard goes. "More days…" opens the Day page; "Pick a time…" the wheel. Command-Return
  presses Promise it.

## Risks, checked on Tim's iPhone with a try build before Q5 merges

- **The keyboard drops and rises** when Return moves the cursor to another field in SwiftUI (Apple's forums, since
  iOS 16). Who and What share one field, so only What to Day and Day to Time move it. If it bounces, the fix is to
  keep focus in a field whose Return never ends editing (a UIKit field that answers `textFieldShouldReturn` with
  false), wrapped once in the screen code.
- **VoiceOver on the strip:** reports say iOS 26.1 hides buttons in the keyboard's own toolbar. `QuickPicks` is our
  own view pinned above the keyboard, not a toolbar item; checked with VoiceOver on.
- **Focus as the sheet opens** can land before the field exists; set again once it's on screen, as the action bar's
  box does.

## Tests (CLAUDE.md "Tests")

- `WhoPick`, `DayWords`, `TimeWords`: unit tests from the spec. Each names the break (Me left on with a friend
  picked; "fri" on a Friday lighting next week; a past time lit).
- UI test: ＋ Promise, Return (Me), type, Return three times, Promise it: the promise is on Today. Run without
  `pnpm dev` it uses the sample data the promise sheet's UI tests use.
- Snapshot tests for `MakeChips`, `FacePicker`, `QuickPicks`.
