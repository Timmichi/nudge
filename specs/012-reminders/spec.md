# 012 Reminders (F11 and F11a): spec

Status: approved by the founder on 2026-12-16, with the tables and routes in `plan.md` ("Just write up the spec,
but … you can go ahead and start executing on that."). Tim answered questions 1, 3 and 4 himself; 2, 5, 6, 7 and 8
are the recommended answers, approved with the rest (`docs/history.md`, 2026-12-16).
The behaviour comes from `nudge-rebuild-spec.md` F11, F11a, F4 (a promise's Remind me row), F5 (Remind me instead) and
F12 (a regular promise's reminder, built with F12), and isn't repeated here in full. Built alongside the Nudge agent
(`specs/010-nudge-agent`, #329): F9's chat makes reminders with the card below; this spec owns the card, the pings, the
reminders tray and Nudge's own notifications.

## What you can do when F11 is done

1. **Make a reminder by hand.** "＋ Reminder" over the box, the tray's +, a friend's page or Coming up opens the
   reminder card (F11a). The card has one day, the day it's due, and under it each ping as a sentence counted from
   that day ("The day and its pings" below). **A reminder pings only when it has a time** (Tim, 2026-12-22): "Pick up
   Sam's jersey", Sam, Thu, with a ping that day at 6 PM, pings Thu 6 PM; with no ping it pings nobody, waits quietly
   in the tray on Thursday and shows in Coming up on Thursday. "+ Another ping" adds another ping to the same reminder
   ("Noah leaves for Indonesia", Sun Mar 28, adds "a week before" at 9 AM). No ping is ever added by itself.
2. **One reminder, any number of pings, never two.** A reminder's day is the day on its card, saved as WHEN IT
   HAPPENS; one with none (made before the card had a day of its own) has its last ping's day, and gets that day as WHEN
   IT HAPPENS the next time its card saves. Example: "Send Sam the photos" for Sunday, with a ping on Friday: Friday's ping comes, it's in the
   tray from Friday as "For Sun", and in Coming up on Sunday (Tim, 2026-12-16).
3. **Get pinged.** At 6 PM Thursday your phone shows "Pick up Sam's jersey", even with Nudge closed. A ping is one
   notification; the reminder is the thing, with one title.
4. **See today's reminders in the tray.** The reminders button beside the action bar shows how many are left; tap it
   or swipe up for the tray. A reminder is there from its day, or its first ping's day if that is earlier, ping or
   not, until you tick it or delete it, soonest
   first. Moved to a later day, it leaves the tray until that day, or the day of a ping still to come before it: a ping
   sent before the move no longer keeps it there. One with No day yet is there every day, after the dated ones and before "Done · N", until you tick it or
   give it a day; its grey line says "No day yet" (Tim, 2026-12-22: "a reminder with no day should still show up in the
   Reminders tab"). It counts in the button's number like the others, and "Still need it?" never asks about it. Ticked, it moves under "Done · N" (folded until tapped), faded and struck through, until the
   day ends at 3 AM; swiping right on a done one un-ticks it, back with the others and its pings still to come (Tim,
   2026-12-22), and a ping whose time came while it was done isn't sent late. The latest swipe always wins and shows at
   once, however quick (Tim, 2026-12-23): swiped to done and straight back, or swiped again while the row is still green,
   it shows what the last swipe asked for, and the saving follows behind, one at a time. With no
   connection the row keeps what the last swipe asked for, and it's sent later (`specs/020-offline`). Undo of a tick
   shows at once too. Deleted, moved to a new day or made a promise, it leaves the tray at once, and that is saved after its swipes.
   The tray shows four rows and scrolls the rest: a drag that sets off up or down scrolls them wherever on a row it
   starts, and only one that sets off sideways swipes the row (Tim, 2026-12-23).
   Swiped left to delete, the red also shows faintly through the row itself, coming and going with the red beside it;
   the bin never shows through (Tim, 2026-12-23: "kind of like a hazy red").
   It shows fewer where four would bring it up to the pill under the day strip: on a small phone, with larger text, or
   when "Notifications are off" takes a line. It stops 8 points under where a pill ends, so the whole pill and its Undo
   stay clear of it (Tim, 2026-12-22), and the last row is cut part-way, so it's clear there are more. That height comes
   from the phone and the text size, whether or not a pill is showing, so the tray never changes as one comes or goes. A
   row and a half always shows, even where that covers the pill's place (the largest text on a small phone).
   Each row has its friend's face (none for Just me),
   its words, a quiet line under them, and a box to tick. The line says when it's due, then its ping with a bell, then
   who it's for (Tim, 2026-12-23): "For today · 🔔 Pings 6 PM · Sam", "For Thu · 🔔 Pings Wed 6 PM · Sam",
   "For Sun · 🔔 Pinged 9 AM · Mom", "For today · Just me" with no ping, "No day yet · Just me". A day within 6 days of
   today is its weekday, any other its date ("For Dec 28"). One not ticked whose day has gone by says "Was for Mon · 🔔
   Pinged Mon 5 PM", or "Was for Nov 12" further back. Of several pings it names the next to come, or with none
   left the last that rang; one on another day than today says its day. A ping's day is the day on the clock, here and
   wherever a ping is named: on Thursday evening one at 1 AM reads "Pings Fri 1 AM" (Tim, 2026-12-25). One before 3 AM is
   "Fri", never "tomorrow": at 1 AM on Friday today is still Thursday (it ends at 3 AM), and a ping at 2 AM is an hour
   away. Which day a reminder is listed under still goes by the day that ends at 3 AM. A ticked one names no ping: "For Sun · Just me". When the line doesn't fit, the name is cut
   and goes when only a letter of it would show, then the ping moves to a line of its own. VoiceOver reads the name either way. Ticking one off shows the Undo toast; ticking one with a ping still to come asks "It still pings you
   Sat at 9 AM" with "Done already? Mark it done and the ping won't come." (Keep the ping: it isn't
   done after all, it stays in the tray and that ping still comes; Mark it done: it moves under Done and the ping
   won't come) (Tim, 2026-12-16; the title says why the question came up, Tim, 2026-12-22). The tray
   is on Today only, and reminders never count toward the streak or Today's count. Being built next: "Today's and
   Anytime" below changes where No day yet reminders sit and what the button counts.
5. **"Still need it?"** A reminder still unticked 3 days after its day changes its row in the tray to "Send Sam the
   photos · 3 days late" with "Still need it? New day · Done · Delete" (Tim, 2026-12-16). No notification: Nudge
   doesn't nag. Each tap acts at once, with the Undo toast; there is no Submit, and it's not the check-in.
   - **New day:** Tomorrow, This weekend, Next week or No day yet. A day moves the reminder there, and its pings with it, each
     as early as before ("The day and its pings"); with no ping it waits in the tray on the new day; 3 days past that
     day, it asks again. No day yet keeps it in the tray, and in Coming
     up's "No day yet" list, and it never asks again.
   - **Done** is ticking it; **Delete** is deleting it.
   - **Ignored,** it stays in the tray with the question, at no cost: reminders never settle, and never cost stars
     or the streak.
6. **See what's ahead.** Coming up's list mixes reminders with promises by day (each on its day); the Reminders chip
   shows only reminders; reminders with no day are in "No day yet"; search finds any of them by friend or words.
   Tapping a row opens its card to change it.
7. **A promise's time of day sets its reminder.** Under the day, every promise asks one optional question, "Time of day":
   Morning, Afternoon, Evening or Pick a time (Tim, 2026-12-26). Morning reminds you at 9 AM, Afternoon at 1 PM, Evening
   at 5 PM, and an exact time an hour before. More than 7 days ahead, it also reminds you 7 days before. The line under
   the choices says when: "Reminds you at 5 PM", with Change, which moves the reminder, adds another or turns it off. With nothing
   picked the promise is only for that day, and the line says "No reminder". A choice you made yourself (a reminder you
   moved, added or turned off) is never changed by code (Tim, 2026-12-21). Examples: "Dinner with Noah, Fri 7 PM"
   reminds you Fri at 6 PM, and its bubble shows "7 PM" and a small bell; "Call Mom, Fri evening" reminds you Fri at 5
   PM. A promise card in the chat asks it too. Moving it (its day or its time) moves its
   pings by as much, and a quiet line under the card says so with a way back: "Reminder moved to Sat 6 PM · Keep
   the old time" puts the old times back; the line stays until the card closes (Tim, 2026-12-20). A promise's pings are notifications on the promise (Tim,
   2026-12-22): keeping it or calling it off stops them quietly, with nothing asked, even with one still to come;
   Undo brings them back.
8. **Turn something into a reminder.** "Make it a reminder instead" on a promise before its day; "Remind me instead"
   on a just-in-time or birthday nudge opens the reminder card filled in (the friend, the nudge's words, the nudge's
   day, and no ping until you add one), so another day can be picked, and saving it answers the nudge (Tim, 2026-12-16).
   Answered already, or saved for a later day once the idea's own is over, the card says "This idea isn't on Today
   anymore. Save again to keep it as a reminder." (Tim, 2026-12-27), and the next save makes the reminder alone. Remind me in the
   check-in, after a call-off and after a rhythm renewal makes one for today. Their "Soon" tags go. A reminder's menu
   in the tray offers "Make it a promise".
9. **Nudge's own notifications** (Tim, 2026-12-26). At 8 PM, tomorrow's promises, and who is due tomorrow. At 6 PM, who
   is due today, if you haven't caught up, but nobody already late: a call may not be enough for them. Two are about the
   flame (`specs/008-stars-streak`): at 6 PM on the second day someone is late, naming everyone late by two days or more,
   and at 10 AM on the third while this month's save is unused, naming those on their third. Several friends share one.
   The 6 PM one also names today's promises that are still open and have no reminder today (Tim, 2026-12-28), so a promise
   with no time of day isn't forgotten while you can still keep it. One whose reminder you turned off stays quiet.
   One whose reminder can't come anymore (moved to today after its time, or the server was down) is named.
   A friend you have an open promise with, for their due day or before it, isn't named as due: the promise is. After 3 days without
   opening Nudge, the 8 PM one goes quiet until the next open. The 6 PM one still comes (Tim, 2026-12-29), so someone
   away hears when a friend is due. The flame's still come, since those 3 days are when it
   goes out, and your reminders keep pinging. The check-in never closes, so it has none.
10. **Choose them in Settings › Notifications.** Three switches: Evening review, Due today, and Last day for your flame,
    which is for both of the flame's. The first two have their own time. iOS Settings links to this page. Turning Nudge's notifications off entirely stays in iOS Settings. A time
    switched off stays in place, greyed, so nothing on the page moves; while iOS Settings blocks Nudge, a card on top
    says so with "Turn on in iOS Settings", and the rows stay as chosen, dimmed, and can still be changed (Tim
    approved the board, 2026-12-20).
11. **Delete and bring back.** A deleted reminder waits 30 days in Settings › Recently deleted, like a promise.

Wording (F11): a title names the friend and the thing and fits on one line; the stakes go in the body; at most one
emoji, for the activity; never "free" or "cost" ("won't count against you").


## Today's and Anytime

DECIDED (Tim, 2026-12-23); how it looks still needs Tim's OK. The ★10 for finishing a day's reminders was dropped on
2026-12-26 ("drop the reminder stars"): reminders earn no stars.

- **Two parts in one tray, no new tab.** On top, today's: every reminder there for its day or its ping, late ones
  included, soonest first. Below a line, **Anytime**: the No day yet ones. Given a day, one moves up when that day
  comes. "Done · N" stays last. The button counts today's only.
- **What counts as today's:** reminders whose day is today, late ones, and ones there early for a ping. When the last is
  done the top says "All done for today", with no stars.
- **It never touches the streak.** Ticking off one about a friend can count as catching up ("Does it count?" below).

## Acceptance criteria

- A reminder can't be made without WHAT; one with No day yet has no ping and is in the tray every day until done or
  given a day; one with a day and no ping never pings and is in the tray from its day; one friend or nobody.
- Each ping arrives once, at its time in your current time zone, on a physical iPhone with Nudge closed (staging).
- A done, deleted, switched-off or No day yet reminder never pings; a called-off promise's reminder never pings; Undo
  of the call-off brings its pings back.
- The tray and the reminders button agree on the count; a reminder never appears on Today's board or in its count.
- "Still need it?" shows on the 3rd day after a reminder's day, not before; New day, Done and Delete each act at once
  and Undo puts the reminder back as it was; ignoring it changes nothing anywhere else.
- A promise with a time of day starts with its reminder on, one with none starts with it off, and picking or clearing
  one switches it, unless a ping was picked by hand or the reminder was switched by hand (turned off for "Dinner, Fri
  7 PM", it stays off when its time is removed and added back).
- Changing Morning to Evening, or Evening to 7 PM, moves a reminder nobody changed by hand to the new choice's time.
- A promise's default pings match the cases above, across time zones, the 3 AM day end (a promise on Monday at
  12:30 AM, Tuesday by the calendar, pings Monday at 11:30 PM) and daylight-saving nights (rule tests).
- Moving a promise shifts its pings still to come by the same amount; "Keep the old time" puts those pings back as
  they were.
- The evening review lists tomorrow's promises and due friends at the time set, once; the 6 PM one comes only while
  someone due today is waiting, or a promise for today with no reminder today is still open. After 3 days without an
  open, the evening review stops until the next open; the 6 PM one and the flame's come all the same, each once.
- Two accounts: B can't read, change, tick, move, delete or restore A's reminders (404, per route), and a device
  token sends only its owner's pings.
- Retrying any call makes nothing twice: one reminder, one set of pings, one notification per ping.

## Quick reminders (Tim, 2026-12-21)

Approved on the board "Exploring · quick reminders" ("Works"), after Tim asked for reminders he can change right away
and details he can see at a glance.

- **＋ Reminder opens ready to type:** the cursor in WHAT and the keyboard up. Save reminder stays faint until WHAT has
  words; from then the Return key saves too. The keyboard still covers the buttons (the sheet rule of 2026-12-15).
- **WHAT is the card's big title, as on a promise card** (Tim, 2026-12-22): no box, "What to remember?" in quiet ink
  until typed, the pencil after the words once the keyboard is away. A blank card opens as a new promise does: the
  sheet rises to full height in one motion, then the keyboard comes.
- **Who it's about, by itself** (Tim, 2026-12-22): the card has no friend picker. A friend named in WHAT ("Get Sam a
  gift") shows as a face and name with a × under the words; one tap on × removes it. With nobody named, nothing shows.
  Opened from a friend's page, that friend's face is there from the start. (A draft changes this: "Who a reminder is
  about", below.)
- **Then the day and its pings:** beside the face, "+ Details", and under them one card
  with the day and the pings ("The day and its pings"). Repeats will go on the day (spec 016).
- **Details waits** behind "+ Details" until tapped. The card keeps one
  height from the start, with room for Details, so nothing jumps when it opens.
- **A tray row:** the words get the full width, with its due day, its ping and who it's for in the quiet line under them. A note
  mark shows when it has details; tapping it opens a small white bubble under the row, its tail at the mark, and a tap
  anywhere else closes it.
- **Change it in the row** (Tim, 2026-12-22). Quick changes happen in the row, which keeps its height, with the tray
  riding above the keyboard or the picker. Its glass reaches down behind whichever is up, so no sky or bubble shows
  between them:
  - the words: tap them to type; Return saves, and so does a tap outside the row. No bar floats over the keyboard. A
    tap on the page while typing only ends the typing: the tray stays open;
  - when it's due and when it pings: tap that part of the line for "Day and pings" ("The due day tray" below);
  - who it's for: tap the name or face for the same small tray with Me and your friends' faces;
  - the details: tap the note mark, then the words in the bubble to change them; Done saves. One with none gets them
    from Add details in its hold menu: the empty bubble opens with the keyboard.
  A small pencil ends the quiet line ("For today · Just me ✎", after the note mark when there is one): it opens the
  reminder's whole card over the tray, for more than one quick change (Tim, 2026-12-22). A swipe that starts on it
  only swipes.
  Its due day or pings changed from its row, the pill has Undo, as New day's has (Tim, 2026-12-23). Undo gives back the old day
  and the pings not sent yet, also when the old day has gone by: "Return the library book" pinged Tue at 5 PM and is
  moved on Wed to Thu; Undo puts it back on Tue, "Pinged Tue 5 PM" showing again. It takes back the last change only:
  moved to Thu, then to Fri, Undo gives back Thu. The pencil, the due day or Change the day tapped while an Undo is on its
  way opens once Today shows the day it put back, so a ping is never picked for the day it has just left. If the Undo
  didn't go through, nothing opens: the pill says so. Make it a promise and a reminder tapped in Coming up wait the same
  way. Undo tapped with "Day and pings" open for it closes the small tray, with nothing sent.
  Holding a row still offers Make it a promise, Done, Edit (the words, in the row), Add details (with none yet),
  Change the day (the same "Day and pings") and Delete. The hint reads "Tap the
  words to change them · swipe right when done".
- **The due day tray** (Tim, 2026-12-23): a small tray in the keyboard's place, "Day and pings" with the reminder's
  words under it. The due part is a day, with no time; the time belongs to a ping. The row above it is lit, stays where
  it is, and shows each change as you make it. Nothing is sent until ✓; × puts everything back.
  - **Day:** today and the next 4 days, and More… for the month: the same tray glides up to fit it, then back down. A
    later day takes the last tile, so there are always 5. No day yet is beside the label. One whose day has gone by
    opens on today, so ✓ does what the tray shows.
  - **Pings:** the card's own rows ("Pings you that day at 6 PM"), then Another ping, or Add a ping. Many scroll. The
    card's rules hold ("The day and its pings"): another due day moves the pings with it, at the same time and just as
    early; one that would be in the past is left off, and the rows show it gone before you tap ✓; none is after the due
    day; No day yet has no pings.
  - **A ping** opens in the same place and at the same height, "Changing a ping": how early, the time, Remove this ping.
    Its ✓ goes back to the due day with the change shown; its × puts back only that ping.
  - Under the title, once something changed: "Thu, Nov 26 · was today", or with the same day "Pings 9 PM · was 6 PM".
  - Saved, the pill says "Moved to Thu, Nov 26" and "Pings you Wed at 6 PM"; with the same day, "Pings you today at 9
    PM" and the reminder's words.
- **The tray stays open until you close it** (Tim, 2026-12-21: "the reminders tab closes too easily"). It closes on
  its own close, the reminders button, a tap on the page, another tab, another day, holding a bubble, the action bar
  or ＋ Note. Undo on the pill leaves it open, with the reminder back in it. A card opened from a row, the tray's + or ＋
  Reminder opens over the tray, so it's still open when the card closes; ＋ Promise and Make it a promise do the same.

## Who a reminder is about (draft, 2026-12-31, waiting for Tim's OK)

The reminder card tags a friend the way a note does: by itself when your words name one, and by a tap when they don't.
Replaces "the card has no friend picker" (Tim, 2026-12-22).

**What prompted it.** "Sign up for hot cocoa run" was about a friend, but its words never named her. The chat, a friend's
page and the tray can all put a friend on a reminder. The card could only take one off.

| You type | The card shows |
|---|---|
| Title "Get Sam a gift" | About Sam × |
| Title "Sign up for the run", details "Priya is coming too" | About Priya × |
| Title "Call Sam", details "Ask about Noah's party" | About Sam × (the title wins) |
| Title "Call Sam", with Sam Kim and Sam Lee | "Sam?" · tap it to pick which one |
| Title "Call Sam", details "Sam Lee's new number", with both Sams | About Sam L. × |
| Title "Get tickets for Noah and Priya" | The empty tag spot |
| "Sign up for hot cocoa run" | The empty tag spot |

**The rules**

1. **The title first, then the details.** The details are read only when the title names nobody, or to settle which Sam
   it means. Names are found as now: whole words, on the phone, once typing pauses, with no AI.
2. **One friend a reminder.** Words that name two friends tag neither: the spot stays empty for you to pick.
3. **The empty tag spot** sits where the friend's name goes, beside "+ Details", and looks like the one on a note line.
   Tapping it, or the name on the card, opens the tray's own picker: Me and your friends' faces. Me leaves it empty.
4. **"Sam?" asks, and never blocks.** It opens the same picker with the two Sams first. Saved unanswered, the reminder is
   about nobody.
5. **What you choose stays.** A friend you pick, or one the card opened with, stays until you tap × or pick another,
   whatever you type next. One you take off, or Me, doesn't come back by itself while the words still name them.
6. **A saved reminder never changes by being opened.** Its words are read again only once you change them.
7. **"About", never "with" or "for":** the card says "About Priya", and the tray's quiet line "For Thu · 🔔 Pings Wed
   6 PM · About Sam". With nobody, the tray still says "Just me". With is for promises.

**Not changing:** the server, the chat (it picks the friend from what you said), and words changed right in a tray row,
which leave the friend as it is.

**Later:** AI working out "her" or "my sister", as in notes: you're looking at the card, and a tap is quicker. Several
friends on one reminder (Later, below).

## Promise it? (Tim, 2026-12-22; widened 2026-12-26)

Since 2026-12-26 it asks for anything that fits one of the seven kinds (text, call, think of them, play, give, help, meet up),
and for a reminder that repeats too, where a yes promises every date.

Board "Exploring · one job each" (DECIDED). A reminder about a friend is sometimes a promise, so Nudge may ask, on
Today, right after a reminder is saved by hand. The app decides from the words, with no AI, only when a friend is on the
reminder, and asks once per reminder.

- **Getting something for them** (get, buy, order, pick up): "Get Sam a gift" asks "Also promise to give it to Sam?"
  with **Today**, **Tomorrow** and **Pick a day**. The promise is "Give Sam the gift". The reminder stays.
- **Being in touch or showing up** (call, text, visit, meet): "Call Mom tonight" asks "Make this a promise instead?" with
  **Keep as reminder** and **Promise it**. Promise it makes the promise on the reminder's day, and the promise replaces
  the reminder. A promise needs a day, so a reminder with none opens the promise card to pick one.
- **Any other words get no question.**
- **How it looks:** a small card in place of the ＋ chips, and a faint bubble on Today marked "PROMISE?". Tapped, the
  bubble fills in and the pill says "Promised for today · Undo". × or doing nothing leaves the reminder as it is.

## Does it count? (Tim, 2026-12-26)

Ticking off a reminder with a friend on it asks "Count this as catching up with Mom?", with the kind already picked from the words.
Yes is a catch-up: that kind's stars, Mom's next due day, and never Kept your word. If you promised Mom the same kind for
today or it's late, Yes asks "Was this that call?" first (`specs/008-stars-streak`). No only finishes the reminder. A
repeating reminder asks each time, because each Sunday is its own catch-up. The tick is saved before the question, so
closing it without an answer is a No.

## The day and its pings (design A, Tim, 2026-12-22)

Approved on the board "Exploring · when a reminder pings", frames A1 to A6.

- **One day on the card,** the day it's due: "For today, Tue Dec 22", "For tomorrow, Wed Dec 23" or "For Thu, Dec 24".
  Its day gone by and not ticked, "Was for Sat, Dec 19", as its row in the tray says.
  Tapped, it opens "What day is it for?" and the month. It's saved as WHEN IT HAPPENS each time the card saves; the words
  WHEN IT HAPPENS leave the screen. A blank card starts on the day ＋ Promise would. "No day yet" is a day choice too: then it has no pings, and its ping rows wait until a day is picked.
- **Each ping is a sentence counted from the day,** with its date and time under it when that isn't plain: "Pings you
  that day at 6 PM"; "Pings you the day before · Sat, Mar 27 at 6 PM"; "2 days before"; "a week before"; "5 days
  before" for a day picked by hand.
- **With no ping,** the card says "No ping" with "+ Add a ping" under it (A2's rows, with no bell). It saves as a
  reminder for that day that pings nobody.
- **"+ Another ping"** is always on the card once it has a ping. Adding or tapping a ping opens the picker tray in the
  keyboard's place: "Changing a ping · Sat, Mar 27 at 6 PM · was 9 AM" with × and ✓; "How early, from Sun, Mar 28":
  That day, The day before, 2 days before, A week before, Pick a day (days up to the reminder's day, never after
  it); the time wheel; and "Remove this ping". A new ping starts on That day at 9 AM, or an hour from now once that
  has passed today. A choice that would be in the past can't be picked.
- **Changing the day moves the pings with it,** each as early as before (Tim, 2026-12-22): Noah's moves to Sat Apr 3, so
  "a week before" at 9 AM moves from Mar 21 to Mar 27. That goes for a ping already sent too: it stays as history, and
  a new one is set on the shifted day, so a moved reminder still pings. "Photos", Mon Dec 14, pinged at 6 PM and moved
  on Thu Dec 17 to Mon Dec 28, pings Dec 28 at 6 PM. A ping whose shifted time has already passed is left off, never
  sent late. The same goes for New day and the tray's Change the day.
- **No ping is added by itself** for a reminder, ever, and never a week before: a week before is one tap, "A week
  before". Giving a day-only reminder a time (a ping) is what makes it ping.
- A promise's pings follow its time of day (point 7); with none, it has no reminder.

## Decided with the spec (the recommended answers, 2026-12-16)

2. **A promise's pings show only as the bell** on the bubble and the reminder line on its card, never as a row in
   the tray or Coming up, before or after the promise is kept (Tim, 2026-12-22: they're there only to alert you; the
   app stores them as a reminder linked to the promise, which never lists). *Why:* the tray and Coming up would list
   every promise twice.
5. **In Coming up, a reminder sits on its day** (the day on its card, or with none its last ping's day), the row
   showing the bell and its next ping, or nothing on the right with no ping. *Why:* Coming up lists when things happen, as for promises; Tim's Sunday example
   settles the first half.
6. **Repeats on the reminder card ("Gym, every Tue") comes with regular promises (F12)**, next after this; the card
   leaves out Repeats until then. *Why:* the same repeat rules and code as a regular promise, built once.
7. **iOS asks to send notifications right after the first save that leads to one:** a reminder with a ping, any promise,
   or a friend saved with a catch-up rhythm, by hand or from a chat card (Tim, 2026-12-28; was only a save with a ping
   of its own). The evening before and due-day notifications are on for everyone, so a promise or a rhythm sends some
   even with no reminder, and someone who never set a reminder was never asked. It never asks for a note, a friend
   with no rhythm, a reminder with no ping, or a save that didn't go through. If they're off, the tray (when a reminder in it has a ping to come) and a promise's reminder
   line show one quiet line, "Notifications are off · Turn on", opening iOS Settings. *Why:* that's when the reason is obvious, and iOS asks only once.
8. **The friend's face on a notification comes later;** for now the title's line names them ("Read poems with Ingrid";
   Tim, 2026-12-21, was "Ingrid · Read poems"). *Why:* the face needs an extra iOS extension and Apple's
   messaging-notification setup; the name already says who.

## Smaller rules, approved with the spec

- New day's choices: This weekend is the coming Saturday (on a Saturday or Sunday, the next one); Next week is next
  Monday. Its pings move with it ("The day and its pings").
- Coming up's "No day yet" is one line under Repeating ("No day yet · 2"); tapping it opens the list. The reminder
  card's day can also be set to No day yet. Until Repeating comes (F12) the line is at the top of the list, and
  it opens in place, like a month (2026-12-21).
- In Coming up a day lists its promises first, then its reminders by their next ping; a reminder's row is lighter than
  a promise's, with its next ping on the right ("9 AM", or "Fri 9 AM" on another day). The header says "3 promises ·
  2 reminders ahead", counting No day yet with the reminders and leaving out a part that's 0 (2026-12-21).
- A promise more than 7 days ahead pings 7 days before at 9 AM, and again on the day: at 9 AM or an hour before its
  time if that is earlier (2026-12-16), or at its part's own time (Evening: 5 PM).
- A promise whose default ping has already passed: with a part of the day, an hour from now, as long as that is before
  the day ends at 3 AM; with a time, at the promise's time; if that has passed too, the reminder starts off.
- On a promise for today, a part of the day that has passed can't be picked: Morning from noon, Afternoon from 5 PM.
  Evening can be picked until the day ends at 3 AM. A part already saved still shows as picked.
- Tapping the picked part again clears it, back to "No reminder". Tapping an exact time opens its wheel, to change or
  remove it. A reminder you changed by hand stays through both.
- A promise with no time of day that already has a reminder keeps it, and the line shows it with Change.
- The line names every ping still to come, soonest first: "Reminds you Wed, Dec 30 at 9 AM, and at 5 PM on the day". Turned off, it says "No
  reminder" and keeps Change, to turn it on again.
- An Evening promise moved to another day reminds you at 5 PM on the new day (and 7 days before, when it's that far), as long
  as nobody changed the reminder by hand. One changed by hand moves by as many days, as with "Move it too".
- A part of the day never makes a promise late or broken by itself: the promise is open until its day ends.
- A reminder pings only when it has a time; a promise's starts off with no time of day (Tim, 2026-12-22, replacing
  "Reminders keep pinging by default" of 2026-12-21). On a made
  promise, the server counts a ping as picked by hand when it is neither the default the promise got when it was made
  nor an hour before its time, its time, its part's time, or 9 AM on a day with no time; changing the time of day leaves such a reminder as
  it is. A time you change and then put back to the usual one counts as the usual one again, so the next change moves it
  (Tim, 2026-12-27): "Call Mom, Fri evening" moved to 6 PM and back to 5 PM reminds you at 9 AM once you pick Morning.
  A reminder counts as switched by hand once the user flips it on the promise's card, or when the New promise
  card saves it the other way from how it starts (off with a time of day, on without); from then on the switch stays as the
  user left it.
- Promises made before F11 ships start with the row off, so nothing pings by surprise.
- "Make it a reminder instead" keeps the promise's pings still to come. With none (its reminder off, or no time of day), it has
  no ping: it waits in the tray on its day. No ping is added by itself. The promise is called off before its day, which never counts against you.
- One-tap Remind me (after a call-off, after a rhythm renewal) saves at once for today at the default time (9 AM, or an
  hour from now once that has passed; it has a time, so it pings) and shows
  the pill "Reminder at 4:15 PM · Undo"; in the check-in it is saved on its tap, like every check-in answer, and another answer on the row deletes it.
- "Make it a promise" from a reminder opens the promise card filled in; saving it deletes the reminder (to Recently
  deleted, with no pill), so the plan shows once, as the promise (Tim, 2026-12-22: marked done, it sat under Done with
  a green tick as if the plan had already happened).
- The card saves its day as WHEN IT HAPPENS, with its pings moved to match; No day yet takes the day off with its
  pings. The API still takes WHEN IT HAPPENS alone (the chat, and older apps) and then works the day out from all the
  pings, sent ones too (Tim, 2026-12-22: spec 2's "Send Sam the photos" is in the tray after Friday's ping and can
  still get Sunday). No reminder needs a ping still to come.
- A blank reminder card starts on the day ＋ Promise would (the day Today's strip shows, or today).
- Tapping a ping opens Today with the tray open; the evening review opens Today on tomorrow, or on today when it only
  says who is due, since a later day shows its promises alone; the others open Today. The evening review is not sent with
  nothing on tomorrow and nobody due.
- A ping more than an hour late (the server was down) isn't sent: it's already in the tray.
- Deleting a friend takes their reminders to Recently deleted with them; a friend on a break still gets your pings.
- The words (Tim, 2026-12-26):
  - 8 PM: "Tomorrow: Basketball with Sam, and Leo is due" / "Moving or calling off a promise tonight won't count against
    you."; with nobody promised, "Leo is due tomorrow" / "Anything you do for Leo counts." Several
    friends each need something, so for them this and both 6 PM ones say "Do something for Leo & Mom. Anything counts."
    (2026-12-29)
  - 6 PM: "Leo is due today" / "Anything you do for Leo counts." (Tim, 2026-12-29: it said "A call or a text is enough",
    which reads as if a visit or a gift doesn't count)
  - 6 PM, with a promise still open: "Promised for today: Call Leo" / "If you've done it, tap Did it in Nudge."; with a
    friend due too, "Promised for today: Call Leo, and Mom is due" (Tim, 2026-12-28). Several are counted as in the 8 PM
    one, "Promised for today: Call Leo, and 1 more plan" / "If you've done one, tap Did it in Nudge."
  - 6 PM, second day late: "Today is the last day to save your 22-day flame" / "Anything you do for Leo counts."
  - 10 AM, third day late: "Your flame is going out" / "Catch up with Leo today and it stays at 22."
  - Both of the flame's, for a friend with a missed promise still to answer, which a call doesn't end (Tim, 2026-12-26),
    also when their due day was missed first:
    "Do what you promised Mom to save it." and "Do what you promised Mom today and it stays at 22."

## Not in F11

- The Ask Nudge pill on the card and the chat's reminder card (F9, `specs/010-nudge-agent`); the card is this spec's.
- A regular promise's reminder (F12, main spec F12, Q33 i).

## Later

- The same words when "Remind me instead" is left open past 3 AM with the idea's own day still picked: the server refuses
  the day first, so the card says "Couldn't save · Try again" until another day is picked.
- Repeating reminders, with F12 (6 above).
- The friend's face on notifications (8 above); a Done button and snooze on the ping itself.
- A friend's page listing that friend's reminders (it can already make one).
- A reminder for several people (v1.1, with groups).
- A master switch in Settings for all of Nudge's own notifications at once.
- A repeating promise with no time of day whose reminder you turned on, then off again: it's saved as if you'd never
  touched it, so 6 PM still names it. Staying quiet needs the repeat to keep that you turned it off.
- A mark on each ping picked by hand. Until then the server guesses from the times (Smaller rules), so a ping picked at
  the promise's own time counts as the default, and a default a move shifted counts as picked.
- Nudge's own look-ups in the chat don't know a promise's part of the day: to them, "Call Mom, Fri evening" is on Friday.
- A line on the New promise card when a time picked by hand ends up after the promise (its day moved earlier).
- A paste that ends in a line break, in a new reminder's title, counts as Return and moves on (seen 2026-12-23). In the
  chat it's a space (`specs/010-nudge-agent`, "Changing a card by hand"); the title should do the same.
