# 012 Reminders (F11 and F11a): spec

Status: DRAFT (2026-12-16), waiting for the founder's OK and his answers to "Questions for Tim" below.
The behaviour comes from `nudge-rebuild-spec.md` F11, F11a, F4 (a promise's Remind me row), F5 (Remind me instead) and
F12 (a regular promise's reminder, built with F12), and isn't repeated here in full. Built alongside the Nudge agent
(`specs/010-nudge-agent`, #329): F9's chat makes reminders with the card below; this spec owns the card, the pings, the
reminders tray and Nudge's own notifications.

## What you can do when F11 is done

1. **Make a reminder by hand.** "＋ Reminder" over the box, the tray's +, a friend's page or Coming up opens the
   reminder card (F11a). Example: "Pick up Sam's jersey", Just me, Thu → Save reminder. With no time picked it pings
   at 9 AM, or an hour from now if 9 AM has passed. With WHEN IT HAPPENS set ("Noah leaves for Indonesia", Mar 28), it
   pings a week before at 9 AM. "+ Add another time" adds another ping to the same reminder.
2. **Get pinged.** At 9 AM Thursday your phone shows "Pick up Sam's jersey", even with Nudge closed. A ping is one
   notification; the reminder is the thing, with one title and any number of pings.
3. **See today's reminders in the tray.** The reminders button beside the action bar shows how many are left; tap it
   or swipe up for the tray: today's reminders, soonest ping first, each with its friend's face (none for Just me),
   its time and a box to tick. Ticking one off shows the Undo toast. The tray is on Today only, and reminders never
   count toward stars, the streak or Today's count.
4. **See what's ahead.** Coming up's list mixes reminders with promises by day; the Reminders chip shows only
   reminders; search finds them by friend or words, however far ahead. Tapping a row opens its card to change it.
5. **Every promise reminds you.** A promise card's Remind me row is on by default (an hour before the time; 9 AM that
   day with no time; 7 days before and that morning for a promise more than 7 days ahead), and every promise gets it,
   however it was made (Tim, Q33: "for all scenarios, it's always switched on"). Example: "Dinner with Noah, Fri
   7 PM" pings Fri 6 PM, and its bubble shows "7 PM" and a small bell. Moving it asks "Move your reminder too?";
   keeping it early with a ping still to come asks "Keep your reminder for Sat 9 AM?" (Keep it, Mark it done too);
   calling it off removes its pings.
6. **Turn something into a reminder.** "Make it a reminder instead" on a promise before its day, "Remind me instead"
   on a just-in-time or birthday nudge, and Remind me in the check-in, after a call-off and after a rhythm renewal all
   make a real reminder (their "Soon" tags go). On a reminder's day, its menu in the tray offers "Make it a promise".
7. **Nudge's own three notifications.** The evening before (8 PM), one lists tomorrow's promises, while moving or
   calling one off still won't count against you. At 6 PM, one if something on Today is still open. About an hour
   before a check-in closes, "Check-in closes at 8:40 PM" with what's left ("Basketball with Sam and 2 more from
   Monday"). After 3 days without opening Nudge, the first two go quiet until the next open; your reminders keep
   pinging.
8. **Choose them in Settings › Notifications.** Each of the three has its own switch, and the first two their own
   time. iOS Settings links to this page. Turning Nudge's notifications off entirely stays in iOS Settings.
9. **Delete and bring back.** A deleted reminder waits 30 days in Settings › Recently deleted, like a promise.

Wording (F11): a title names the friend and the thing and fits on one line; the stakes go in the body; at most one
emoji, for the activity; never "free" or "cost" ("won't count against you").

## Acceptance criteria

- A reminder can't be made without WHAT and at least one ping in the future; one friend or Just me.
- Each ping arrives once, at its time in your current time zone, on a physical iPhone with Nudge closed (staging).
- A done, deleted or switched-off reminder never pings; a called-off promise's reminder never pings; Undo of the
  call-off brings its pings back.
- The tray and the reminders button agree on the count; a reminder never appears on Today's board or in its count.
- A promise's default pings match the three cases above, across time zones, the 3 AM day end (a promise on Monday at
  12:30 AM, Tuesday by the calendar, pings Monday at 11:30 PM) and daylight-saving nights (rule tests).
- "Move it too" shifts every ping by the same amount; "Keep it as it is" changes none.
- The evening review lists tomorrow's promises at the time set, once; the 6 PM one comes only with something open;
  neither comes after 3 days without an open, and both come back on the next open.
- Two accounts: B can't read, change, tick, delete or restore A's reminders (404, per route), and a device token
  sends only its owner's pings.
- Retrying any call makes nothing twice: one reminder, one set of pings, one notification per ping.

## Questions for Tim

Each has a recommendation; one word ("yes", or the other option) is enough.

A. **Remind me instead on a nudge: one tap, or the card?** The main spec says it makes a reminder on the nudge's day
   and pings that morning, but F5's one-tap promise says "for another day there is Remind me instead".
   **Recommended:** it opens the reminder card already filled in (the friend, the nudge's words, the nudge's day at
   9 AM), so you can pick another day before Save reminder; saving it answers the nudge. *Why:* otherwise "another
   day" has no way in.
B. **Does a promise's own reminder show as a row of its own?** **Recommended:** no. While the promise is open, its
   reminder is the bell on the bubble and the Remind me row on its card, never a second row in the tray or Coming up.
   It gets a row only once the promise is kept and you chose Keep it. *Why:* every promise has a reminder by default,
   so the tray and Coming up would list everything twice.
C. **Does a reminder you didn't tick stay in the tray?** **Recommended:** yes, it stays from its ping's day until you
   tick or delete it, marked with its day ("Mon"). *Why:* a ping can be missed (phone off, Apple's delivery is best
   effort), and the tray is where you'd find it.
D. **Ticking a reminder that still has a ping to come** ("a week before" and "on the day"). **Recommended:** ask, as a
   promise does, "Keep your reminder for Sat 9 AM?" Keep it (it leaves the tray until then) or Mark it done (no more
   pings). *Why:* ticking the week-before ping shouldn't silently cancel the one on the day.
E. **Which day is a reminder on in Coming up?** **Recommended:** the day it happens (WHEN IT HAPPENS) when set,
   otherwise its next ping's day; the row shows the bell and that ping's time. *Why:* Coming up lists when things
   happen, as it does for promises.
F. **Repeats on the reminder card ("Gym, every Tue"): now or with regular promises (F12)?** **Recommended:** with F12,
   next after this; the card leaves out Repeats until then. *Why:* the same repeat rules and code as a regular promise,
   built once.
G. **When does Nudge ask to send notifications?** **Recommended:** iOS's own question, right after the first save
   that will ping (a reminder, or a promise with Remind me on). If they're off, the tray and the Remind me row show
   one quiet line, "Notifications are off · Turn on", opening iOS Settings. *Why:* that's the moment the reason is
   obvious, and iOS asks only once.
H. **The friend's face on a notification** (F11's wording rule). **Recommended:** later; the friend's name leads the
   title for now. *Why:* the face needs an extra iOS extension and Apple's messaging-notification setup; the name
   already says who.

## Small calls in this draft (say if you disagree)

- A promise whose default ping has already passed: with no time, an hour from now (F11's rule); with a time, at the
  promise's time; if that has passed too, the row starts off.
- Promises made before F11 ships start with the row off, so nothing pings by surprise.
- "Make it a reminder instead" keeps the promise's pings still to come; with none, 9 AM on its day (or an hour from
  now). The promise is called off before its day, which never counts against you.
- One-tap Remind me (after a call-off, after a rhythm renewal) saves at once for today at the default time and shows
  the pill "Reminder at 4:15 PM · Undo"; in the check-in it is saved on Submit, like the other answers.
- "Make it a promise" from a reminder opens the promise card filled in; saving it marks the reminder done.
- A blank reminder card starts on the day ＋ Promise would (the day Today's strip shows, or today).
- A reminder with WHEN IT HAPPENS less than a week away pings today at 9 AM (or an hour from now).
- Tapping a ping opens Today with the tray open; the evening review opens Today on tomorrow; the check-in warning
  opens the check-in. The evening review is not sent when nothing is on tomorrow.
- A ping more than an hour late (the server was down) isn't sent: it's already in the tray.
- Deleting a friend takes their reminders to Recently deleted with them; a friend on a break still gets your pings.
- Starting copy, to tune: the evening review "Tomorrow: Dinner with Noah and 2 more" / "Moving or calling one off
  tonight won't count against you."; the 6 PM one "Basketball with Sam is still open" / "and 1 more · answer by 3 AM".

## Not in F11

- The Ask Nudge pill on the card and the chat's reminder card (F9, `specs/010-nudge-agent`); the card is this spec's.
- A regular promise's reminder (F12, main spec F12, Q33 i).

## Later

- Repeating reminders, with F12 (question F).
- The friend's face on notifications (question H); a Done button and snooze on the ping itself.
- A friend's page listing that friend's reminders (it can already make one).
- A reminder for several people (v1.1, with groups).
- A master switch in Settings for all of Nudge's own notifications at once.
