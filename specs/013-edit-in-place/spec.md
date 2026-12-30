# 013 Edit in place: spec

Status: DECIDED by Tim on 2026-12-16, after trying every option on his iPhone (throwaway build `try/editing-styles`:
"Edit in place", "Big title + pencil", "Round button"). The rules are in `nudge-rebuild-spec.md` F6 ("Edit in place"
and the sheet frame); why: `docs/history.md`, 2026-12-16.

## What changes for you

1. **No Save, Cancel or Done** on a promise's sheet or a nudge's sheet. The sheet's own buttons (Did it, Show up
   now, Promise, Skip…) stay the whole time.
2. **The words are a big title with a round glass pencil** after the last word. Tap either to change them in place. On
   a rhythm nudge the dice ("Try another idea · 3") sit after the pencil; while the words are typed, the pencil and the dice
   wait. The nudge sheet's WHAT box goes, so both sheets match.
3. **Changes save by themselves, in the background.** Words when the keyboard goes; a choice (day, time, Counts as,
   place, who) half a second after the last pick; anything left when the sheet closes. Nothing greys out or waits.
4. **"Saved · Undo"** shows quietly at the right of the sheet's top line for 6 s. Undo puts back what you had before
   your last run of changes. A moved day is taken back by the server's own Undo while it still can, so the Kept your
   word bonus comes back too.
5. **With no connection**, a promise's changes wait on the phone and are sent later (`specs/020-offline`). A nudge's or
   a repeating promise's need a connection: the line says "Couldn't save · Try again" and keeps your words; a tap
   tries again. Closed by then, Today's pill says "Couldn't save your change" with Try again. **If Nudge says no** to a
   change (a day after the due day), it goes back to what Nudge has, the sheet says why, and the next change saves
   without it.
6. **The keyboard goes three ways:** a drag down, a tap outside a field, or the hide-keyboard icon on a strip on its
   top edge. The sheet keeps its height when it goes.
   The drag has to set off more down than sideways: a swipe that starts sideways and drifts down doesn't count. A drag
   that starts on the day or time picks never does, whichever way it goes (Tim, 2026-12-23: "any slight downward
   movement just takes the keyboard away").
7. **New promise (＋ Promise)** keeps Promise it and Cancel, and saves nothing before Promise it. It gets the same title,
   pencil and keyboard handling. Since 2026-12-16 it opens on "Who's it for?" with the keyboard up
   (`specs/014-quick-promise`).
8. **A nudge's sheet says "↻ Catches you up with Noah"** under its title when doing it renews that friend's rhythm:
   a nudge for a friend whose rhythm is in its window, and the rhythm nudge itself. A promise's sheet says
   nothing about rhythm (2026-12-25).

## Moving the day (Tim, 2026-12-16)

Status: OK'd by Tim on his iPhone, 2026-12-16 ("Other than that, I think it looks fine."), with two changes: no
quick-pick days above the calendar, and moving back to the first day brings the bonus back (`specs/005-promises`).
Board "Exploring · moving a promise's day (concept, 2026-12-16)".

Why: with edit in place, a tapped day saved at once, so the Kept your word bonus, or the chance to move it again,
was gone before you knew. And the calendar jumped open.

1. **The Day page.** Tapping the Day row slides a Day page in from the right, inside the same sheet, while the sheet
   grows to full height in the same motion. On top: Back, named after the promise ("‹ Basketball with Sam"), and the
   title "Which day?". Then the month calendar with what's on each day (no quick-pick days above it: Tim found them
   redundant next to the calendar), and at the bottom what the day picked costs, with its button. Back, or a swipe from the left edge, slides it
   out and changes nothing.
2. **A tapped day only shows what's on it; every move waits for its maroon button** (Tim, 2026-12-16: "when I click
   on a different date, it just automatically confirms, and that's not something that I want to do"). Tapping days
   to look moves nothing; the button names the day ("Move to Sat"), with what the move costs above it, if anything.
   Then the page slides back and the move saves like any change, with "Saved · Undo". Tapping the promise's own day
   again takes the button away.
   - The bonus is still on offer and a day after its first day is picked: "Moving it to Sun ends the Kept your word bonus
     (+10 ★)." and "Move to Sun".
   - Today is picked: "On its day a promise is locked. You can't move it again: you keep it or say you can't make
     it." and "Move to today". The bonus stays (Tim, 2026-12-27).
   - A day past a friend's due day: the rhythm warning, as before, and "Move to Sat".
3. **A day that costs nothing** (the bonus is already gone, or the day is its first day or before it, and it isn't today)
   has the button alone: "Move to Sat". Moving back brings the bonus back.
4. **The stars** in the line are the server's own (`bonusStars`, per friend, from Coming up's answer), shown only
   with one person on the promise (you, or one friend); otherwise the line leaves the number out. This is the one
   place a sheet shows stars (spec F7: never while choosing), OK'd by Tim.
5. **A new promise** gets the same Day page with no costs: a tap shows the day, and "Choose Sat" picks it and slides
   back; a day past a friend's due day shows the rhythm warning above it.
6. Days read "today", "tomorrow", "Sun" within the week, "Sun Dec 27" after. "Moving it means no Kept your word
   bonus." on the card and on the old Pick a day goes.

## Example

Open "Basketball with Sam", tap the pencil, type "Basketball at the park", tap outside. The keyboard goes, the title
reads the new words straight away, and "Saved · Undo" shows top right. While that save is still out you open the
time and pick 6 PM, then 6:30: one more save goes with 6:30 once the first answers. On the subway with no
signal the card and Today show 6:30 too, and it's sent when Nudge can be reached.

## Flows

- Tap a bubble → its sheet → tap the title or pencil → type → tap outside → saved in the background → "Saved · Undo".
- Pick a time → half a second later it saves → "Saved · Undo" → Undo → the time before.
- Type → swipe the sheet away → it saves after closing. With no connection it waits on the phone; a nudge's says so
  on Today's pill, with Try again.

## Later

- Who's on it is the row of faces since 2026-12-21: Remove and Undo save like any change; Add opens the face picker in
  place, with no page.
- With several friends on a promise the bonus line has no number; a total would need Today's daily limits per friend.

- A title changed on another device while the sheet is open shows only once the sheet is opened again.
- A save sent as an answer button is tapped can arrive after the answer and be refused ("It was already answered");
  the answer buttons sit under the keyboard while typing, so it needs a save already out.
