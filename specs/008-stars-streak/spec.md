# 008 Due days, stars and streak (F7): spec

Status: REWRITTEN 2026-12-26 from Tim's decisions of 2026-12-25 and 26. The rules that were here before (five pips, never
miss twice, cleared and quiet days, a check-in that closes after 12 hours, 800 stars a week) are in git and
`docs/history.md`. A line marked **(waiting 1)** to **(waiting 6)** is a suggestion Tim hasn't answered; "Questions for
the founder" lists them. Where another spec disagrees with this file, this file wins.

**In one line:** every friend has a due day. Do anything for them by then and you're caught up.

## Due days and being late

1. **The due day** is the last catch-up plus the friend's rhythm. Any catch-up moves it: a text on Monday to a weekly
   friend due Wednesday makes them due next Monday. A friend with rhythm None has no due day.
2. **On the due day** a bubble says "Due today" and "Catch up", under Leo's chip, unless Leo has
   another bubble that day. Nothing about the due day shows on Today before it. In code it's still the `rhythm` nudge.
3. **Late starts the day after.** Leo is due Wednesday and nothing happened: on Thursday Leo is 1 day late.
4. **A missed promise makes you late the same way,** from the promise's day, even when that friend's own due day is weeks
   away, and even if you caught up another way that day. With two reasons to be late, the earlier day counts, and it's
   the reason Today gives: a missed due day needs a catch-up, a missed promise needs its own answer. After 6 days a
   promise can't be answered any more and any catch-up ends it, so Today gives it as a missed due day.
5. **A promise never moves a due day.** Leo is due Wednesday and you promise a call on Friday: Leo is late on Thursday,
   and "Catch up with Leo" stays on Today until you do something. A promise dated from today to the due day stands in
   for the due bubble until its day, and one missed day is never two misses.
6. **Coming back.** Any catch-up ends being late, apart from an open missed promise: that needs an answer too (kept,
   cancelled or let go). After you let go of one with Mom, she's Drifting and "Catch up with Mom" is on Today until you
   do something for her. It isn't late, and it's no new miss.

## The tag

One word per friend, worked out from the rules above and never stored:

| Tag | When |
|---|---|
| Caught up | Not late, and not due today |
| Due | Due today |
| Drifting | 1 or 2 days late, or a missed promise you let go of, until you catch up **(waiting 3)** |
| Far away | 3 days late or more |
| On a break | Taking a break |

It replaces pips everywhere: the friend's page, Friends rows, the hold stage and the check-in. Friends sorts Far away
first, then Drifting, then whoever is due soonest. On Today the bubble says "1 day late" instead. The avatar is happy
when caught up or due, standing when drifting, sad when far away.

## The streak

The flame counts days in a row that nobody was late. "Three strikes and you're out" (Tim, 2026-12-26).

- **It grows by 1 a day,** as soon as nobody is late: at 3 AM on most days, or the moment you catch up with the last late
  friend. It grows on days you did nothing, because nobody was waiting.
- **Paused** while anyone is 1 or 2 days late. The number stays.
- **Out** on the third day anyone is late. It stays out until nobody is late, then starts again at 1 that day.
- **One save a month** (Tim, 2026-12-26). On that third day, catching up before it ends at 3 AM keeps the flame and its
  number, and it grows again the next day. The next third day in the same calendar month puts it out at once.
- **Letting go of a missed promise puts it out.** So does taking a break from a friend who is due or late, setting their
  rhythm to None, or deleting them. It starts again the next day nobody is late. (None and deleting are the builder's
  reading of Tim's rule for breaks: otherwise either one dodges it.)
- It starts with your first catch-up, and grows only while at least one friend has a rhythm.
- Several late friends pause it once. The friend who has waited longest decides when it goes out.
- **Worked example.** The flame is at 22 and Leo is due Wed, Dec 30. Thu 31: 22, paused, Leo 1 day late. Fri, Jan 1: 22,
  paused. Sat, Jan 2: out. Call Leo on Friday instead and it's 23 that day, 24 on Saturday.

## On time, last 90 days

One number on each friend's page, "13 of 16". The second number is every promise whose day came, every other day you
caught up, and every due day missed. The first is how many of those weren't late. A missed promise and a late catch-up
count the same. Called off before its day, or cancelled by the friend, counts in neither. A miss stays for 90 days after
you catch up. The name "On time" isn't confirmed by Tim.

## Stars

| What you did | Stars | As a kept promise |
|---|---|---|
| Text, Think of them | 10 | 20 |
| Call, Play | 20 | 30 |
| Give, Help, Meet up | 40 | 50 |

- **Kept your word is always 10,** once a day per friend, for a promise made for any day but the day you made it and kept on
  its day. As before, a promise moved to another day, or made up after a miss, doesn't earn it.
- **The biggest thing per friend per day earns.** Text Leo, then see Leo: 40 in all. Both show in Leo's history.
- **At most 400 a week,** Monday 3 AM to Monday 3 AM. Past it everything still counts for the due day and the streak.
  Within 50 of it the stars chip shows "370 / 400".
- **100 to start,** once, when you add your first friend. It counts toward no week and no friend. Until
  you earn anything else, the stars page says so under "This week": "100 stars to start", "For adding your first friend."
- **Being late never takes stars.** Finishing a day's reminders earns none, and nor does a long streak.
- **A bubble with several friends** pays each friend's page in full, and your own total once: the most any one of them
  earned **(waiting 4)**.
- A bubble shows live what it would still add, never ★ 0, and the weekly limit never rewrites it. The done pill says why
  when nothing was added ("Already got stars for Noah today", "Full week of stars").
- Wave costs 200, other moves 400 and $0.99. Not built here.

## Bubbles and what leaving one does

| | Promise | Just-in-time or birthday nudge | "Catch up with Leo" |
|---|---|---|---|
| Popped | Kept, caught up | Caught up | Caught up |
| Left | Late from tomorrow | Floats off at 3 AM, at no cost **(waiting 1)** | Late from tomorrow |
| Next morning | Nudge asks | Gone | Nudge asks; the bubble stays |

- **A nudge for a friend who's due** is a small suggestion on "Catch up with Leo", never its own bubble **(waiting 1)**: "Ask
  about the new job", with Another idea (the reroll) and your own words. Popping the bubble with anything counts.
- **"Catch up with Leo" offers** what you did (the seven kinds), Promise a day, and once late "I did it earlier". It has no
  Skip and no Not today.
- **Notifications** (Tim, 2026-12-26), never for a just-in-time nudge: 8 PM the evening before a due day; 6 PM on the due
  day if you haven't caught up and aren't already late with them; 6 PM on the second day late, before the flame goes out; 10 AM on the third day late, if you
  can still save it. Several friends share one. Their words are in `specs/012-reminders`, spec 9.

## The morning check-in

It asks about two things only, and never closes (Tim, 2026-12-26):
- **A promise you didn't tick off:** "Did you call Mom yesterday?" Yes, I did · Not yet · Mom cancelled · Let it go.
- **A friend whose due day passed:** "Did you catch up with Leo yesterday?" Yes (then what you did) · Not yet.

- **Yes** counts on the day it happened, so nothing was late.
- **Not yet** leaves it on Today. The question doesn't come back; the late bubble has the same answers.
- **Cancelled** costs nothing, and the friend counts as caught up from that day, once in a row.
- **Let it go** ends the promise as a miss and puts the flame out, so it says so before you save.
- Missed dates of one repeating promise share one question, and you tick the days you did.
- Unanswered, it waits behind the "2 to answer" pill under the day strip. Meanwhile the late rules above run as if you'd said
  Not yet, and a later Yes puts everything right. After 6 days the miss is final and the question goes.
- **A tap picks and Save sends** (Tim, 2026-12-24): nothing leaves the sheet while it's open, picks not saved are kept until
  the app is closed, a row that can't save says "Couldn't save · Try again", and another pick on a saved row replaces it.
  Finish later is the quiet link under Save; Back to Today shows once every row is answered.

## Logging an earlier day

"I did it earlier" (on a late bubble, and in the message when the flame goes out) and "We caught up" on a friend's page
both let you pick today or one of the 6 days before. Nudge then counts those days again as if it had been told at the
time (Tim, 2026-12-26). A promise can't be kept on a day before you made it (the builder's reading, for Tim to check). What that touches **(waiting 6)**:

1. The streak goes to the number it would have been, also when it was out.
2. The miss goes if the day picked was on time. A day late, and the miss stays.
3. The next due day counts from the latest catch-up, so an older one never moves it back.
4. Stars count on the day it happened, inside that day's and that week's limits; Kept your word only for a promise
   already made.
5. The late bubble leaves Today, and a notification not sent yet isn't sent.
6. A streak that passes 7 or 30 this way celebrates once.
7. A let go or a break that put the flame out no longer does, if you had caught up in time.
8. Undo puts all of it back.

**Worked example.** The flame is at 20 on Mon, Dec 28, and Leo, due Wednesday, is missed. On Saturday it's out. Log a call for
Wednesday and it reads 25 on Saturday, with no miss.

## Groups

- One bubble, and popping it catches you up with everyone on it. Missed, everyone on it is late and the flame pauses once.
- **Someone didn't come (waiting 5):** you kept your promise. Nothing changes for Sam: no miss, no stars, the same due day. If
  that day has passed, Sam is due the day after the plan.
- Nobody came: they cancelled, and it costs nothing.

## Reminders and things that repeat

- Saving a reminder for a friend that fits any of the seven kinds asks once "Also promise it?", also when it repeats: a yes
  promises every date.
- Ticking off a reminder for a friend asks "Count this as catching up with Mom?" Yes earns that kind's stars and moves the due
  day, never with Kept your word. A repeating one asks each time.
- A repeating promise earns Kept your word on every date except one that falls on the day you set it up.

## The tables (from migration 0045)

- **`misses`** (new): user, friend, day (the due day or the promise's day), reason (`due_day`, `promise`), bubble (the promise,
  or empty), ended on, ended by (`caught_up`, `kept`, `cancelled`, `let_go`, `break`, `removed`). One per user, friend and
  day. Being late, the tag and "On time" all read it.
- **`streak_days`** (replaces `settled_days`): user, day, change (`grew`, `paused`, `out`), count after it, and for `out` the
  friend and why (`far_away`, `let_go`, `break`, `removed`). One per user and day. The last 6 days can be written again;
  older rows never change.
- **`star_events`** gains the reason `first_friend`; the week and the total are still sums of `amount`.
- **`check_in_days`** loses its closing time. An answer is kept per question, so one is never asked twice.
- **Going:** `pip_changes`, `friends.pips`, `users.streak_lost`. They're dropped in a later migration, once every build in use has
  stopped reading them. Until then the server sends `pips` worked out from the tag: Caught up and Due 5, Drifting 2, Far away 1.

## The API

| Route | Change |
|---|---|
| `GET /friends`, `GET /friends/:id` | adds `standing: { tag, daysLate, dueOn }`; the page also gets `onTime: { good, of }` and `stars` |
| `GET /today` | `streak: { days, state: going \| paused \| out \| none, outOn, late: [{ friendId, daysLate, reason: due_day \| promise }] }`, `stars.weekLimit`, `toAnswer: { count }`; a rhythm bubble gets `daysLate` and `suggestion` |
| `GET /check-in`, `POST /check-in/answers` | rows are promises and due days only; answers `yes` (with `countsAs`, `doneOn`), `not_yet`, `cancelled`, `let_go`; no closing times |
| `POST /friends/:id/caught-up` | `day` from 6 days ago; answers with the streak as counted again |
| `POST /bubbles/:id/let-go` | new: ends a missed promise |
| `GET /streak?month=` | each day `grew`, `paused` or `out`, with who was late; best and next milestone |

Old fields stay until the TestFlight build that stops reading them is in use. Every new route has the two-account test.

## Screens

Board "How Nudge works now" in `nudge-explore-social.pen` (2026-12-26), waiting for Tim's OK. What stays from before:
one glass pill for the flame and the stars at the top of Today, one page with a tile for each, the flame's five colours
(7, 30, 100, 365), and the number rolling up. While paused, the flame shrinks, loses a little colour and flickers, more
on the second day, and its number fades a little. It never turns grey until it is out (Tim, 2026-12-26). On the page the
flame breathes slowly and lets off small wisps; a paused one flickers low, and one that is out stands still. Only the
tile you picked moves: tap the flame in the pill and the page opens on the flame; tap the star and it opens on the
stars, where the big star tilts a little and glints. With Reduce Motion on nothing moves. The drawer shows the same
flame as Today, grey over a 0 once it's out. The month shows a flame on each day it grew, a small pause mark on a paused
day, and the date alone on a day it was out.

The page's card says who is late and what keeps the flame. Paused with nobody late, it says why (Tim, 2026-12-26):
- The day you saved it: "You saved your flame", "It grows again tomorrow if nobody is late."
- No friend has a rhythm: "Your flame is paused", "None of your friends has a rhythm. Set one and your flame can grow
  again."
- With no friends at all it's paused too, and has no words of its own yet: the card shows the flame's rule.

Three full screens for the flame (board `CFrlT`, Tim, 2026-12-26). The first and last have Catch up and Not now; a tap closes
the middle one:
- **Your flame is going out:** Nudge in homemade wings, trying. "Catch up with Leo today and it stays at 22. You can save
  your flame once a month."
- **You saved your flame:** the halo lights up. "Your next save is on Feb 1."
- **Your flame went out:** a sad Nudge and a short film of the flame dying, then the words. "It got to 22 days. Catch up
  with Leo and a new one starts at 1." With Reduce Motion on it's a still picture and the words are there at once.

When they open:
- **Going out** opens the first time Today shows on the third late day; **went out**, the first time it shows once the
  flame is out, that day or later. **Saved** opens on Today right after the answer that saved it.
- **Each shows once** on a phone, kept for each account: not again when Today is read again, when you come back to
  Nudge, or after Undo and the same save. Undo doesn't bring back "going out" either.
- **They name everyone the flame waits for**, and ask for a missed promise in the notifications' words
  (`specs/012-reminders`, spec 9): "Do what you promised Mom today and it stays at 22."
- **Went out needs someone late to name.** If the only missed promise was let go, nobody is late any more and the screen
  stays closed; it has no words for that yet.
- **The button** asks for the first of them and opens their bubble on Today, or their page when nothing of theirs is on
  today. "Not now" closes the screen.
- **One at a time.** The check-in goes first, since its answers can change the flame; then the flame's screen, from Today
  read again. "You saved your flame" goes before All clear. The flame going up waits until the screen is closed.

## Questions for the founder

1. A just-in-time nudge costs nothing and floats off at night, or is a small suggestion when the friend is due?
2. At most the three notifications above, and none for a just-in-time nudge?
3. After letting go, the friend stays Drifting until you catch up?
4. A group dinner counts once in your own stars, and in full on each friend's page?
5. A friend who didn't come keeps the same due day, and it never counts against you?
6. Logging an earlier day counts everything again in the eight ways above?

Also open: the name "On time", and whether setting None or deleting a late friend puts the flame out.

## Later

- Two people both on Nudge in one group promise, each with their own streak.
- The month before this one on the streak page.

## Acceptance criteria

- Each rule and worked example above is a test written from this file, in time zones ahead of and behind UTC.
- fast-check: a friend never earns more than their biggest thing plus 10 in a day; a week never passes 400; the streak never grows on a
  day someone is late, and never survives a third day late; logging a day late and logging it on time give the same streak,
  stars and due day; any order of done and Undo ends the same as doing only what's left.
- Nothing becomes late before 3 AM. User B can't read or answer A's check-in.
- On an iPhone with Next day: Leo missed for 3 days, the flame paused, then out; the call logged for the due day, and the
  flame back; a missed promise let go; the check-in with one promise and one due day (screenshots).
