# 013 Edit in place: plan

Status: DECIDED (Tim, 2026-12-16). Spec: `spec.md`; the rules: `nudge-rebuild-spec.md` F6, "Edit in place".
Reference only: the throwaway branch `try/editing-styles` (c9843c0c, b2ba33ed). Its "Edit in place", "Big title +
pencil" and "Round button" are built cleanly here; the other styles and the "Try: editing" settings are not ported.

## API

None. Saves use the existing change call (`PATCH /v1/bubbles/:id`: `PromiseCalls.changed`, its `actionId` for a move,
`Saving.send`'s quiet retries) and, for undoing a move, the existing `POST /v1/bubbles/:id/undo` (OK'd 2026-12-16).

## Saving (Tim's design, 2026-12-16)

`InPlaceEdits`, one per bubble, held by `TodayStore` so it outlives the sheet:

- `shown`: the sheet's values, the truth while anything is unsent or unconfirmed. The sheet binds its fields to it.
- Waiting: every field whose shown value differs from what was last sent or saved; while the keyboard is up, the
  text fields (words, details, place) wait too and aren't sent.
- When: half a second after the last change; text once the keyboard goes; at once when the sheet closes.
- One request at a time: while one is out, changes only wait; its answer sends what's waiting (after the half second).
- An answer sets only fields with nothing waiting, so typing is never replaced and nothing flickers back.
- "Saved · Undo" once confirmed with nothing waiting, for 6 s on the store's clock, gone when typing starts. Undo goes
  back to before the last run of changes: a run that was one move uses `undo` with its `changeId` while the server
  takes it (else the change call); anything else, the change call.
- Fails: the values and what's waiting stay, with "Couldn't save · Try again"; an answer that couldn't be read counts
  as maybe-saved, so the retry resends with the same `actionId`. Once the sheet has closed, a failure goes to
  `TodayStore`'s retries with the pill "Couldn't save your change · Try again".
- A reroll waits for a save that's out, then drops the bubble's edits, so a late answer can't bring older words
  back. Answers (Did it, Promise, Skip…) wait for that bubble's save too; Promise reads the words after it.

## NudgeUI

- `PencilButton`: SF Symbol `pencil`, ink soft, medium, in a 32 pt round glass button.
- `TitleWithButtons`: the heading, then trailing buttons right after its last word, centred on that line, wrapping
  with it (8 pt apart); the words and buttons tap to edit.
- `NudgeSheet`: the keyboard strip (`keyboard.chevron.compact.down`), a tap outside a field or a drag down puts the
  keyboard away; once typed in, the sheet keeps its height until it closes, and the drag never closes it; the floating
  Done (#399) goes; the editable title shows as `TitleWithButtons` with the pencil (and the dice) until tapped; the top
  line's right shows `saved` ("Saved · Undo") or `failed` ("Couldn't save · Try again").

## Screens

- `PromiseSheet`: an existing promise's fields bind to its `InPlaceEdits`; Save/Cancel swap (#422) and close-on-save
  go; "Moving it means no Kept your word bonus." shows on Pick a day before a day is picked. New promise unchanged
  but for the title look (with "Remove the name" under it) and keyboard handling.
- `NudgeDetailsSheet`: the title with the pencil and dice replaces the WHAT box; Save and "Cancel, keep it as it was"
  go; `NudgeEdit` goes (its job is `InPlaceEdits`').

## Moving the day (2026-12-16)

No API change: `firstDay` and `bonusStars` are already in every promise the server sends; the app starts reading them.

- NudgeUI: `NudgeSheet(back:)` shows Back named after the page before, in place of the eyebrow, and takes a swipe from
  the left edge; `.sheetPage()` and `.sheetPageUnder()` slide a page in and the page under it out; `NudgeMotion.page`
  times both, with the sheet's growth to full height in the same animation.
- `MoveCost.of(...)`: what a move costs, as words and a button, from the day picked, the day shown, today, the first
  day, whether the bonus is on offer, its stars and whether Undo can still take the last move back. Pure, unit tested.
- `InPlaceEdits.moves`: the moves this sheet saved that the server's Undo hasn't taken back, so the bonus counts as
  gone at once, even for a promise past Today's 7 days whose copy isn't read again. `undoesMoveTo`: the day Undo
  would put back with the server's Undo.
- `PromiseSheet`'s Day page replaces Pick a day: a tap with a cost waits for the button; without, it saves and slides
  back.

## Tests

Unit (fake network and clock): typing goes on while a save is out; two quick picks are one save; the latest wins
after a save that's out; an answer doesn't replace newer typing; Undo restores (a move by the server's Undo); a failed
save keeps the words and Try again sends them; closing saves, and a failure after closing shows the pill; a reroll
isn't overwritten by a late save. UI tests (by hand, `pnpm dev`): no Save/Cancel, the keyboard's three ways, the
sheet keeps its height. Snapshot: the title with its buttons.
