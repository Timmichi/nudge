# 016 Repeats (F12): spec

Status: APPROVED (Tim, 2026-12-23), with the tables and routes in `plan.md`; not built yet. Tim made this a priority on 2026-12-21: "Can we set a daily cadence/rhythm on the reminder? …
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
2. **A repeat is a rule, and the rule makes the reminders** (Tim, 2026-12-23), the way a rhythm makes nudges. "Take
   vitamins, every day at 9 AM" is the rule. It makes one reminder for each date it names, and each is a plain
   reminder with its own pings, its own Done and its own history. The rule is never in the tray, never done and never
   pings. The tray shows a date's reminder on its day, "Take vitamins · Just me · Every day".
3. **Done is done.** Marking today's reminder done finishes that reminder for good; nothing brings it back. It leaves
   the list like any finished reminder, under the folded "Done · N" until the day ends at 3 AM, and a message says
   when the next one is: "Done · Next one tomorrow at 9 AM · Undo" (6 s; "Next one Tuesday at 9 AM" for a weekly one,
   "Next one tomorrow" with no time, just "Done · Undo" when the repeat has ended). To skip one day, mark it done.
4. **Miss one and it goes quietly.** Not done by 3 AM, that date's reminder leaves the tray, recorded as not done, and
   the next date has its own. No "3 days late", no "Still need it?", and nothing piles up. Opening the repeat shows how
   it's going: "Done 5 of the last 7 days" for a daily one, "Done 3 of the last 4 times" for any other, counting only
   dates whose day has ended, and today's once it's done (Tim, 2026-12-23).
5. **A repeating promise makes one promise per date.** "Gym with June, every Tue" makes a promise for each Tuesday,
   each kept, called off or broken on its own. Nudge makes each date when it comes within the 7 days Today shows
   (Q27), so the day strip shows them and the check-in asks about them like any promise.
6. **Each date counts as its own promise, decided by code, never the AI.** Keeping one earns its stars (within the
   daily and weekly limits), adds Kept your word on every date except one that falls on the day you set the
   repeat up, and sets the friend's next due day (F7, 2026-12-26). Missing one makes you late from the next day, like any promise. Skipping a
   date before its day is free, with Undo; the second skip in a row asks "Stop repeating Gym with June?" (Stop
   repeating, Keep it), once Undo is gone. A repeating promise needs a friend, like every promise; one just for you is
   a repeating reminder.
7. **Change it.** Changing a repeating reminder (a new time, new words, a new repeat) changes the rule, so today's
   reminder if it's still open and every later one, with no question; finished ones keep what they said.
   One you moved by itself keeps its day and takes the other changes. A new repeat makes the open dates again, today's too.
   A repeating promise's date asks first, with the real day: "Just Tue Dec 22" or "Every Tuesday from now" (Q27). Every Tuesday from now changes the rule and every open date from today on: a date you
   moved by itself keeps its day and takes the other changes; a new repeat (Tue to Thu) remakes the dates after
   today. Today's date never changes day, as for any promise on its day.
8. **Stop it.** Deleting a repeating reminder asks "Just today's" or "Stop repeating": the first deletes that one
   reminder, the second ends the rule and deletes its open reminders, with Undo; finished ones stay as they are
   (Tim, 2026-12-23). Recently deleted then has today's only, and it comes back as a reminder that doesn't repeat. So does
   one you deleted by itself, once its day has ended. A repeating promise has Stop repeating on its card: the dates after today go, today's and earlier stay as they are, never a miss, with
   Undo for 10 s. Today's stays because calling off a promise on its day breaks it, and stopping can't be a way
   around that.
9. **See them in Coming up.** Repeating is one line at the top ("Repeating · 3"), opened in place: each rule once,
   with who, its repeat and its next date ("Call Mom · For Mom · Every Sun · next Sun, Dec 27 · 10 AM"). In the next
   2 weeks each repeat shows only its next date, with the repeat icon, never once per date (board frame 7). A date you
   moved by itself also shows, on its new day: Tuesday's Gym moved to Jan 4 is on Jan 4, and the next Gym is still on
   its Tuesday. The Reminders chip shows repeating reminders; the friend's page lists the rules for that friend.
   Tap a repeating promise to open its next date. One more than 7 days ahead isn't made yet (rule 5), so its card is the
   repeat's own: a change is for every date and asks nothing, and it has Skip this one and Stop repeating.
   Tap a repeating reminder for its next date's card. One not made yet opens the repeat's own too: its day can't be
   changed there, and Never on its Repeats row stops it.
10. **Tell Nudge.** "Remind me every day at 9 to take vitamins" fills the reminder card with Repeats Every day and
    9 AM; "gym with June every Tuesday" fills the promise card with June, Every Tue and its first Tuesday. The AI
    copies your repeat words and gives its reading; code reads the words into a repeat and works out every date, as
    for days (`docs/decisions/2026-12-20-days-and-times-from-code.md`). When the two disagree or code can't read the
    words, the Repeats row asks ("Repeats?") instead of picking. Days named with no "every" ("help June move Saturday
    and Sunday") are those days, once: a promise for each. Nothing saves until you tap the card's button.
11. **Get pinged.** A repeating reminder pings at its times on each of its dates. Each promise date gets its own
    reminder as it's made, from the rule's time of day, reminder switch and times (Q33 i): switching it off stops the pings of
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
  starts tomorrow). A first date after today stays, even when its ping the evening before has gone by: it's in the
  tray, without that ping. A repeating promise can start today, like any promise.

## Acceptance criteria

- The dates code gives match worked examples for each choice, across time zones, the 3 AM day end, daylight-saving
  nights, short months and leap years (rule tests).
- A daily rule makes one reminder a day, pinging at 9 AM, whether the last one was done, missed or ignored for a week.
  A finished one stays finished, the tray never shows two of one rule, and Undo of Done reopens only that one.
- A weekly promise kept, skipped and broken on three Tuesdays shows each date's own stars, streak day and miss,
  the same as three promises made by hand.
- Each date is made once, however often the job runs or a save is resent; no two dates of one rule on one day.
- Stop repeating on a promise removes only dates after today. On a reminder it also removes today's if it's open, so
  its ping doesn't ring. Undo brings back all of them.
- Two accounts: B can't read, change, skip or stop A's repeats (404, per route).

## Smaller rules

- Adding Repeats to a saved promise makes that promise the first date; setting a rule date to Never is Stop
  repeating.
- Moving a date onto a day that already has a date of the same rule isn't allowed; the sheet offers "Skip this one"
  instead (F12).
- Deleting a friend takes them off their repeats; a repeating promise left with nobody stops (its dates go with the
  friend, as promises do), and so does their repeating reminder. While they're in Recently deleted it makes no dates;
  restored, it goes on from that day.
- A repeating reminder about a friend doesn't stop a nudge from that friend's notes, as a single one near the event
  does (`specs/015-notes`): a daily one would stop them all.
- A repeating reminder with a ping the day before is in the tray from that day, like any reminder. A daily one's next
  date waits while today's is there, done or not.
- A repeating reminder has no WHEN IT HAPPENS and no No day yet; the card hides both while Repeats is set. One date of
  it keeps its day whatever its pings.
- "Make it a promise" on a repeating reminder opens a promise card with the same Repeats.

## Questions for Tim

See `plan.md` for the tables and routes. All 8 are answered, and the tables and routes are approved (Tim, 2026-12-23).

1. **Does the reminder carry the repeat, or is the repeat its own rule?** DECIDED (Tim, 2026-12-23): its own rule,
   which makes the reminders, the same as for promises. Finished means finished, each day keeps its own record, and
   promises and reminders share one set of rules and code. (The draft had one reminder that moved to its next date.)
2. **A missed day of a repeating reminder goes quietly?** DECIDED (Tim, 2026-12-23): yes.
3. **Once it's done, does it stay in today's list?** DECIDED (Tim, 2026-12-23): no. It goes away until its next day,
   and a message says when it's back.
4. **Changing a repeating reminder: from now, no question?** DECIDED (Tim, 2026-12-23): yes. A repeating promise still
   asks "Just Tue Dec 22" or "Every Tuesday from now" (Q27).
5. **Every day and Weekdays on promises too?** DECIDED (Tim, 2026-12-23): yes.
6. **An Ends line in v1?** DECIDED (Tim, 2026-12-23): yes, Never or a date. "10 times" waits for later.
7. **Every month on the 31st: the last day of shorter months?** DECIDED (Tim, 2026-12-23): yes.
8. **Does a kept date of a repeating promise earn Kept your word?** DECIDED (Tim, 2026-12-23): yes, within the limits.

## Later

- In the chat, "until Dec 20" said after Dec 20 means next year's, and "starting next week" asks how it repeats.
- A chat reminder for one day with a ping that repeats another way ("Leo's party Friday, remind me every day") asks when
  you want it.
- Monthly on a weekday ("Dinner with Mom, 1st Fri"), and "10 times".
- A repeating promise shared with a friend (v1.1, F15); the month calendar (v1.1, Q27).
- A date you deleted and then removed with Delete now comes back if you change its repeat in the same week.
- A date you moved onto a day a new repeat names counts as that day's own from then on, so changing the repeat back
  puts it on its old day again.
- Un-ticking one you finished before its repeat changed opens it with its old words; after Stop repeating it doesn't
  say it repeated, and it goes when its day ends.
- A date you deleted, restored after its repeat changed, has its old words, time and day.
- Days a friend was in Recently deleted count as missed in "Done 5 of the last 7 days".
- A saved promise made to repeat while one of its friends is in Recently deleted: restored, that friend is on the first
  date only.
- Undo of a move, pressed within 10 seconds of making that promise repeat, puts the first date back on its old day.
- You stop a repeat with June and Leo while Leo is in Recently deleted, with June's part of a later date already answered:
  restored, Leo's part of that date is still open.
- A make-up you delete no longer counts as that day's, so changing the repeat can make a date there.
- June cancels Tuesday's Gym with June and Leo and picks Friday, then Gym changes to Fridays: that Friday has only
  June's, and Leo's next one is the Friday after.
- Skip a date, stop the repeat, then undo the skip, all within 10 seconds: that date is open again. The same goes for a
  friend you delete between Stop repeating and its Undo.
- A ping 7 days before whose new time falls on the 8th day before stays at 7.
- A new time of day for the rule reaches every date already made, one with its own time included, as any new time does.
- A reminder set for every date to the time its time of day gives anyway is the usual one (Tim, 2026-12-27): "Call Mom,
  Sundays", evening, set to 6 PM and back to 5 PM, reminds you at 9 AM on every date once you pick Morning. A date you
  gave a 6 PM of its own keeps it.
- The reminder switched on for a repeat with no time, then a time added and taken away: dates already made keep pinging,
  later ones don't.
- A stopped repeat's words stay in the database until you delete your account; Recently deleted wipes only its
  reminders.
- The day picker, "Add Sam to it?" and the "+40 ★" in the move warning read Coming up for days past Today's 7, so
  there they know only a repeat's next date: the 7th day ahead of a daily promise looks free.
