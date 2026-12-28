# 014 A quick new promise: spec

Status: DECIDED by Tim on 2026-12-16, on the board "Exploring · a faster new promise (concept, 2026-12-16)" in
`nudge-explore-new-promise.pen` ("This looks better for sure."; on showing what's on each day: "Yeah, this all
sounds fine."). The rules are in `nudge-rebuild-spec.md` (the action bar, the sheet frame, the New promise card);
why: `docs/history.md`, 2026-12-16.

## What changes for you

1. **＋ Promise, ＋ Reminder and ＋ Note sit above the action bar on Today all the time.** They're the chips the box
   already shows when you type, so opening the box doesn't move them. While a bubble is held they go with the action
   bar's row. ＋ Reminder opens the reminder card (spec 012) and ＋ Note a blank note (spec 015), there, over the box
   and in the chat. Other tabs keep the orb; the chips show there only above the box.
2. **The New promise sheet opens on "Who's it for?"** at full height, with the keyboard up and the cursor in the big
   title. Under it a row of faces: your friends in the Friends tab's order (Needs you, This week,
   everyone else, then those taking a break). With nothing typed no face has a ring, so nobody looks picked already
   (2026-12-22): "Tap a face or type a name." sits under the faces, and Return picks nobody and leaves the keyboard up.
   Typing narrows the faces by name; the first match has a ring, the line adds "Return picks Noah.", and Return picks it.
   When no name matches, every face shows again with no ring: "Nobody by that name. Tap a face.", and Return picks
   nobody. The rows below stay where they are while you type.
3. **A promise needs a friend** (Tim, 2026-12-22; there is no Me). Tap more faces to add them, at most 5 (the
   server's limit), and tap a picked face to take it off. The eyebrow says who: "NEW PROMISE · NOAH & PRIYA". Taking the last face off goes back to
   "Who's it for?" as in point 2: no ring until something is typed, and Promise it waits for a pick. Words already typed
   for What are kept, hidden while on Who, and come back with the next pick (Tim, 2026-12-16).
4. **After a pick, the cursor is on What** in the same title, empty: "What will you do for
   Noah & Priya?". The name typed to find them goes with the pick; it never becomes the promise's words. The faces stay, so another tap adds someone without moving the cursor.
   The title is one line high until the words wrap (Tim, 2026-12-27; it kept a second line empty). When they wrap, and
   when "9 left" shows, what's below slides down to make room; delete words and it slides back up. With Reduce Motion it
   moves at once. The question stays on one line, a little smaller when the names need it, so picking another face moves
   nothing (at the accessibility text sizes it wraps).
5. **The keyboard's Return walks the steps:** Who, What, Day, Time. It reads "next", and "done" on Time.
   - **Day:** the Day row becomes a small field and the keyboard stays up. On the keyboard's top edge: Today and the
     next 6 days ("Today", "Tomorrow", then "Thu 26"), then "More days…". Each shows who's already on that day, as
     Today's strip does: two faces, then "+2". The sheet's day is lit first.
     Typing narrows them: "fri" lights Fri 27, "tom" Tomorrow, "27" the next 27th. Return takes the lit one.
     "More days…" opens the Day page (`specs/013-edit-in-place`, "Moving the day"), where each day shows who's on
     it and the list under the month says what's on the picked day ("Movie night with Noah · 8 PM").
   - **Time:** the same, with "No time" (lit first), "9 AM", "12 PM", "6 PM", "7 PM" and "Pick a time…", which opens
     the "What time?" page: a wheel on the promise's time, or 6 PM with none, a button that says what it sets
     ("Choose 6 PM"), and "Remove the time" under it when there is one. Typing "7" shows 7 AM and 7 PM and lights the first one not already past on that day; "7:3" is on
     its way to 7:30. When every time it can mean has passed today, none lights, and Return leaves the time empty.
   - After Time, the keyboard goes and the whole promise shows, with Promise it. One tap makes it. iOS can't name
     the Return key "Promise it", so Return never makes a promise unseen.
6. **A hardware keyboard:** Command-Return is Promise it.
7. **Opened with someone already on it** (a friend's page, a chat card, "Still want to…?"), the sheet starts on What;
   with the words known too, it opens with the keyboard down, ready for Promise it.

8. **Counts as notices the words** (Tim, 2026-12-16). When the words point to one kind and Counts as says another
   ("Give him a christmas gift" counting as Meet up), a quiet line under the card says "Sounds like a gift · Count it
   as Give", and one tap switches it. It never switches by itself, and stops once you pick a kind yourself. The guess
   is a short list of words on the phone ("gift", "call", "text", "dinner", "basketball"), never an AI call; words
   that point two ways ("Call Sam about dinner") guess nothing. On a promise that's already made, only once its words
   are changed there, as its kind may have been picked by hand before.
9. **Promise it asks first when you already promised the same kind for that day** (Tim, 2026-12-27): "You already promised to
   call Mom on Fri.", with Change that one and Make another, in the sheet's place. Closed, the card is as you left it. The
   rules are in `specs/008-stars-streak`, "A second promise of the same kind".

Nothing is saved before Promise it, as before. A day past a friend's due day still shows the rhythm warning on the
card once it's picked.

## Example

Tap ＋ Promise on Today. The keyboard is up on "Who's it for?". Tap Noah, then Priya. Type "Dinner at Bestia",
Return. Type "fri", Return (Fri 27, which already shows Noah and Leo). Type "7", Return (7 PM). Tap Promise it.
"Gym" is for nobody else, so it's a reminder: tap ＋ Reminder.

## Later

- The reminder card (`specs/012-reminders`, built like this sheet) gets the same Who step if Tim likes it here.
- Typing a full date ("dec 3") into the Day field.
- The reminders tray rises over the chips on Today, not straight out of its button (Claude review on #501).
- Tab on a hardware keyboard walking Who, What, Day and Time as Return does. Until then Tab goes where iOS sends it.
- At the largest text sizes on a small phone, the open box can push the wrapped chips above it under the status bar: the box's cap of half the room doesn't count the chips (/code-review on #500).
