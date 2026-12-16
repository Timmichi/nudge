# 013 Edit in place: spec

Status: DECIDED by Tim on 2026-12-16, after trying every option on his iPhone (throwaway build `try/editing-styles`:
"Edit in place", "Big title + pencil", "Round button"). The rules are in `nudge-rebuild-spec.md` F6 ("Edit in place"
and the sheet frame); why: `docs/history.md`, 2026-12-16.

## What changes for you

1. **No Save, Cancel or Done** on a promise's sheet or a nudge's sheet. The sheet's own buttons (Already showed up, Did
   it, Show up now, Promise, Skip…) stay the whole time.
2. **The words are a big title with a round glass pencil** after the last word. Tap either to change them in place. On
   a rhythm nudge the dice ("New idea · 3") sit after the pencil; while the words are typed, the pencil and the dice
   wait. The nudge sheet's WHAT box goes, so both sheets match.
3. **Changes save by themselves, in the background.** Words when the keyboard goes; a choice (day, time, Counts as,
   place, who) half a second after the last pick; anything left when the sheet closes. Nothing greys out or waits.
4. **"Saved · Undo"** shows quietly at the right of the sheet's top line for 6 s. Undo puts back what you had before
   your last run of changes. A moved day is taken back by the server's own Undo while it still can, so the Kept your
   word bonus comes back too.
5. **If a save fails**, the line says "Couldn't save · Try again" and keeps your words; a tap tries again. Closed by
   then, Today's pill says "Couldn't save your change" with Try again. **If Nudge says no** to a change (a day after
   the due day), it goes back to what Nudge has, the sheet says why, and the next change saves without it.
6. **The keyboard goes three ways:** a drag down, a tap outside a field, or the hide-keyboard icon on a strip on its
   top edge. The sheet keeps its height when it goes.
7. **New promise (＋ Promise)** keeps Promise it and Cancel, and saves nothing before Promise it. It gets the same title,
   pencil and keyboard handling. Since 2026-12-16 it opens on "Who's it for?" with the keyboard up
   (`specs/014-quick-promise`).
8. **A nudge's sheet says "↻ Renews your rhythm with Noah"** under its title when doing it renews that friend's rhythm,
   as a promise's sheet does: a nudge for a friend whose rhythm is in its window, and the rhythm nudge itself.

## Example

Open "Basketball with Sam", tap the pencil, type "Basketball at the park", tap outside. The keyboard goes, the title
reads the new words straight away, and "Saved · Undo" shows top right. While that save is still out you open the
time and pick 6 PM, then 6:30: one more save goes with 6:30 once the first answers. On the subway with no signal the
line says "Couldn't save · Try again"; your words stay; a tap sends them.

## Flows

- Tap a bubble → its sheet → tap the title or pencil → type → tap outside → saved in the background → "Saved · Undo".
- Pick a time → half a second later it saves → "Saved · Undo" → Undo → the time before.
- Type → swipe the sheet away → it saves after closing; if it can't, Today's pill says so with Try again.

## Later

- A title changed on another device while the sheet is open shows only once the sheet is opened again.
- A save sent as an answer button is tapped can arrive after the answer and be refused ("It was already answered");
  the answer buttons sit under the keyboard while typing, so it needs a save already out.
