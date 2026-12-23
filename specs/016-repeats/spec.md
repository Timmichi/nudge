# 016 Repeats (F12): spec

Status: DRAFT for Tim, 2026-12-21. Nothing is built until he answers the questions at the end and OKs the tables and
routes in `plan.md`. Tim made this a priority on 2026-12-21: "Can we set a daily cadence/rhythm on the reminder? …
Like we can do with promises … please prioritize this, this is an important feature". The board is
"Repeating reminders, and promises that repeat the same way" (PNG: `9 Repeating reminders.png`). The behaviour comes
from `nudge-rebuild-spec.md` F12 and Q27, Q33 (i) and `specs/012-reminders` decision 6 (Repeats comes with regular
promises, the same rules and code, built once); this file holds only the current rules.

## What you can do when F12 is done

1. **Set a repeat.** The reminder card and the promise card each get a Repeats row under the day and time (board
   frames 1 and 4). It starts at Never. Tapping it opens a tray, in the keyboard's place with × and ✓: Never, Every
   day, Weekdays (Mon to Fri), Every week, Every 2 weeks, Every month, Custom. Every week and Every 2 weeks take
   their day from the card's day ("Tuesdays"), Every month its date ("On the 22nd"). Custom picks days of the week,
   every week or every 2 weeks ("Mon, Wed, Fri"). Under the choices, an Ends line: Never, or a date. The tray's
   footer says what will happen, from the server: "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Dec 23." The
   first date is the first one on or after the card's day that the repeat names.
2. **A repeating reminder is one reminder.** "Take vitamins, every day at 9 AM" is one row in the tray,
   "Take vitamins · Just me · Every day", and pings at 9 AM each day. It never counts for stars or the streak.
3. **Mark it done and it's done for today.** It leaves the list like any finished reminder, and a message says when
   it's back: "Done · Back tomorrow at 9 AM · Undo" (6 s; "Back Tuesday at 9 AM" for a weekly one, "Back tomorrow"
   with no time). It sits under the folded "Done · N" until the day ends at 3 AM, so it can still be undone, then it's
   in the tray again on its next date (Tim, 2026-12-23; replaces board frame 6, which kept it in the list). Today's
   pings still to come don't ring, and nothing asks "Keep your reminder?". To skip one day, mark it done.
4. **Miss one and it moves on quietly.** Not done by 3 AM, it moves to its next date with that date's pings. No
   "3 days late", no "Still need it?", and nothing piles up: a missed day leaves no trace.
5. **A repeating promise makes one promise per date.** "Gym with June, every Tue" makes a promise for each Tuesday,
   each kept, called off or broken on its own. Nudge makes each date when it comes within the 7 days Today shows
   (Q27), so the day strip shows them and the check-in asks about them like any promise.
6. **Each date counts as its own promise, decided by code, never the AI.** Keeping one earns its stars (within the
   daily and weekly limits), counts toward the streak and pips, and renews the friend's rhythm; an open date covers
   the rhythm, so no rhythm nudge comes while you keep it (F12). Missing one is a miss for that date only. Skipping a
   date before its day is free; the second skip in a row asks "Stop repeating Gym with June?" (Stop repeating, Keep
   it). A promise to yourself, as always, never stops a day clearing.
7. **Change it.** A repeating reminder is one reminder, so a change (a new time, new words, a new repeat) applies
   from now, with no question. A repeating promise's date asks first, with the real day: "Just Tue Dec 22" or "Every
   Tuesday from now" (Q27). Every Tuesday from now changes the rule and every open date from today on: a date you
   moved by itself keeps its day and takes the other changes; a new repeat (Tue to Thu) remakes the dates after
   today. Today's date never changes day, as for any promise on its day.
8. **Stop it.** Deleting a repeating reminder deletes it with its repeat, with no question: "Deleted · Take vitamins
   won't repeat · Undo", and Settings › Recently deleted keeps it 30 days (board frame 8). A repeating promise has
   Stop repeating on its card: the dates after today go, today's and earlier stay as they are, never a miss, with
   Undo for 10 s. Today's stays because calling off a promise on its day breaks it, and stopping can't be a way
   around that.
9. **See them in Coming up.** Repeating is one line at the top ("Repeating · 3"), opened in place: each rule once,
   with who, its repeat and its next date ("Call Mom · For Mom · Every Sun · next Sun, Dec 27 · 10 AM"). In the next
   2 weeks each repeat shows only its next date, with the repeat icon, never once per date (board frame 7). The
   Reminders chip shows repeating reminders; the friend's page lists the rules for that friend.
10. **Tell Nudge.** "Remind me every day at 9 to take vitamins" fills the reminder card with Repeats Every day and
    9 AM; "gym with June every Tuesday" fills the promise card with June, Every Tue and its first Tuesday. The AI
    copies your repeat words and gives its reading; code reads the words into a repeat and works out every date, as
    for days (`docs/decisions/2026-12-20-days-and-times-from-code.md`). When the two disagree or code can't read the
    words, the Repeats row asks ("Repeats?") instead of picking. Nothing saves until you tap the card's button.
11. **Get pinged.** A repeating reminder pings at its times on each of its dates. Each promise date gets its own
    reminder as it's made, from the rule's Remind me switch and times (Q33 i): switching it off stops the pings of
    every date from now, made ones included; on again brings them back. The evening review lists tomorrow's dates
    like any promise. Reminders keep pinging when you haven't opened Nudge, as they do now.

## Dates, time zones and daylight saving

- Dates are Nudge days in your current time zone; times are clock times. 9 AM stays 9 AM after a flight or a clock
  change, and pings follow your current time zone, as all pings do (`specs/012-reminders`).
- A time before 3 AM belongs to the Nudge day before (Monday's 1 AM ping rings early Tuesday by the calendar), and a
  ping at a time the clock skips (2:30 AM on the spring-forward night) rings an hour on, as now.
- Every 2 weeks counts from the first date. Every month on the 29th, 30th or 31st falls on the last day of a shorter
  month (Feb 28).
- A repeating reminder saved after today's last ping starts on its next date ("Every day at 9", saved at 10 AM,
  starts tomorrow). A repeating promise can start today, like any promise.

## Acceptance criteria

- The dates code gives match worked examples for each choice, across time zones, the 3 AM day end, daylight-saving
  nights, short months and leap years (rule tests).
- A daily reminder done, missed or ignored for a week is still one row and pings at 9 AM every day; Undo of Done
  puts back its day and pings.
- A weekly promise kept, skipped and broken on three Tuesdays shows each date's own stars, streak day and pip change,
  the same as three promises made by hand.
- Each date is made once, however often the job runs or a save is resent; no two dates of one rule on one day.
- Stop repeating removes only dates after today, and Undo brings them back.
- Two accounts: B can't read, change, skip or stop A's repeats (404, per route).

## Smaller rules

- Adding Repeats to a saved promise makes that promise the first date; setting a rule date to Never is Stop
  repeating.
- Moving a date onto a day that already has a date of the same rule isn't allowed; the sheet offers "Skip this one"
  instead (F12).
- Deleting a friend takes them off their repeats; a repeating promise left with nobody stops (its dates go with the
  friend, as promises do).
- A repeating reminder has no WHEN IT HAPPENS and no No day yet; the card hides both while Repeats is set.
- "Make it a promise" on a repeating reminder opens a promise card with the same Repeats.

## Questions for Tim

See `plan.md` for the tables and routes. Each answer changes what gets built.

1. **Is the reminder one row and the promise one per date?** My pick: yes, as above. A daily reminder has nothing to
   score, so one row that moves forward is all it needs: it can't pile up, and Delete clears it in one tap. A
   repeating promise needs a promise per date, because each Tuesday is kept or missed on its own and scored on its
   own (F12 and Q27 already say so). Making the next one only when you finish one would stop "Take vitamins" for good the
   first day you forget.
2. **A missed day of a repeating reminder moves on quietly?** My pick: yes. If Take vitamins isn't done by 3 AM,
   it moves to tomorrow with no "3 days late" and no "Still need it?". That question fits a one-off reminder, not
   one that comes back tomorrow anyway.
3. **Once it's done, does it stay in today's list?** DECIDED (Tim, 2026-12-23): no. It goes away until its next day,
   and a message says when it's back.
4. **Changing a repeating reminder: from now, no question?** My pick: yes. Moving Take vitamins to 8 AM moves every
   day from now. A repeating promise still asks "Just Tue Dec 22" or "Every Tuesday from now" (Q27), since each date
   is its own promise.
5. **Every day and Weekdays on promises too?** My pick: yes. "Call Mom every day" is a fair promise: missing a day
   costs only that day, skipping before the day is free, and a promise to yourself never stops a day clearing. The
   other way, promises get only Every week, Every 2 weeks, Every month and Custom.
6. **An Ends line in v1?** My pick: yes, one line under the choices: Never, or a date. The chat fills it from
   "until Dec 31" or "for 4 weeks" (code turns "for 4 weeks" into the last date). "10 times" waits for later. Without
   it, stopping is only by Delete or Stop repeating, and the chat can't keep "until Dec 31".
7. **Every month on the 31st: the last day of shorter months?** My pick: yes, Feb 28 (29 in a leap year). The other
   way, those months are skipped, as Google Calendar does.
8. **Does a kept date of a repeating promise earn Kept your word?** My pick: yes. Each date is made up to a week
   ahead and kept on its day, which is what the bonus rewards; the daily and weekly star limits still apply. The other
   way, rule dates earn their normal stars only.

## Later

- Monthly on a weekday ("Dinner with Mom, 1st Fri"), and "10 times".
- A repeating promise shared with a friend (v1.1, F15); the month calendar (v1.1, Q27).
- One check-in row for several missed dates of one rule ("Call Mom · Mon, Tue, Wed").
