# 020 Offline: spec

Status: APPROVED by Tim on 2026-12-29, free for everyone. Not built yet.

Made for gaps of up to a day, like the subway or a weak signal. Longer trips work for up to 6 days, without new nudges.

## What you can do when it's done

You're on the subway at 9:30 PM with no signal.

1. **Open Nudge.** Today shows as it was at 9:10 PM, when it last loaded. A quiet line under the title says "Can't reach
   Nudge · Last updated 9:10 PM".
2. **Use it.** Tap Did it on "Coffee with Leo": the bubble goes and the stars go up, as they do online. Make a promise
   for Saturday and it shows on Saturday. The line now says "Can't reach Nudge · 2 changes will save later".
3. **Get signal back.** With Nudge open, both changes save and the line goes. If you closed Nudge, they save the next
   time you open it, and Leo's coffee still counts for the day you tapped.

## What works

| Works offline | Needs a connection |
|---|---|
| Seeing Today and the next 6 days, Coming up, Friends, Notes, and any friend's page or note you've opened before | Chat, and anything else the AI writes: Text drafts, rerolls, tidied speech |
| Did it, Promise, Skip, Call it off, Let it go, Pick a new day, "We caught up" | New nudges, which the server makes overnight |
| Making, changing and deleting a promise or a reminder, and ticking a reminder | Repeating promises and reminders, whose dates the server works out |
| Writing notes (works today), deleting a note and bringing it back with Undo | Adding or changing a friend, search, Settings, signing in |

Something that needs a connection says "Couldn't reach Nudge · Try again" and keeps what you typed. So does a friend's
page or a note you've never opened. A chat message waits for you to tap Try again and never sends itself: you may have
made the promise by hand by then.

## Opening

- Each time Nudge opens with a connection, it saves a copy of Today, Coming up, Friends and Notes on the phone.
- Opening waits up to 2 seconds for the server, then shows the copy. On a good connection it looks as it does now.
- A slow server isn't "Can't reach Nudge" (Tim, 2026-12-31). The line under the title comes when a read or a save fails,
  or when 10 seconds pass with no answer.
- When the server answers, the fresh screen replaces the copy.
- The line under the title shows on Today, Coming up, Friends and Notes, in the same place on each.
- The copy relies on the iPhone's own lock, with no Face ID of its own, and stays out of iCloud backups.
- **After 3 AM** Today moves to the new day, using the days already in the copy. The morning check-in, overnight nudges
  and anything left from yesterday appear once Nudge is back online.
- **A copy more than 6 days old** has no Today left to show. It says "Can't reach Nudge. Last updated Tue Dec 22", with
  Try again.
- The first time you sign in on a phone, you need a connection.

## Saving

- Every change goes on one list on the phone before it's sent, and leaves it when the server answers. Closing Nudge or
  restarting the phone loses nothing.
- **Nudge sends the list** when it opens, when the connection comes back while it's open, and after each new change. It
  sends before it reads Today, so you never see a lost flame that a waiting change would have kept.
- Changes to the same thing go in the order you made them. One that's stuck never holds up the rest.
- **Undo** on a change still waiting takes it off the list.
- A waiting change has no mark of its own: the line under the title counts them.
- **A note deleted offline** leaves the list at once and goes to Recently deleted when it's sent, after any words of it
  still waiting.
- **The same thing changed on two phones:** the change that reaches the server last wins.
- The flame, late counts and star total stay the server's to work out. Until it answers, the flame stays as it was, and
  the stars go up by what the bubble showed.
- **If the server says no,** the screen goes back to what the server has, and a pill stays until you close it: "Couldn't
  save "Coffee with Leo"", with the reason, such as "It was already answered". Later changes to something
  that was never saved go with it, in the same pill. Several at once share one pill, "Couldn't save 3 changes": tap it
  for each one and its reason.
- **Signing out** sends the list first, for up to 5 seconds, as notes do. Then it asks "2 changes aren't saved yet. Sign
  out anyway?" Signing out or deleting your account removes the copies and the list.
- If your sign-in ends by itself, the copies go, and the list waits for you to sign in again with the same account.

## What the server needs

No new tables or columns.

| Change | Why |
|---|---|
| Every change can carry the time you tapped (`madeAt`), and the server uses that time to decide which day it counts for | Today, "Catch up with Leo" done Tuesday and sent Wednesday counts for Wednesday. A nudge that ended at 3 AM can't be marked done at all |
| `POST /v1/reminders` takes an id made on the phone, as promises already do | So you can tick or change a reminder before it's saved |

- **More than 6 days late:** Did it, Skip and other answers are refused with "That was more than 6 days ago", the limit
  "We caught up" has now. A new or changed promise or reminder saves if its day hasn't passed.
- A promise that arrives after its day saves as late. A ping whose time has passed is left out, and the reminder saves.
- A time in the future, from a phone with a wrong clock, counts as now.

## Building it

Both parts come before the first public launch.

1. **Opening** first: app only, useful by itself.
2. **Saving** next: the server changes, then the list on the phone. The check-in's answers and notes keep the lists they
   have.

Tim approves a picture of the line under the title before it's built. The pull request that builds Saving also updates
the lines that say a failed save comes back with "Couldn't save · Try again": the main spec's Today section, and specs
004, 005, 007 and 013.

## Later

- **Reminders while offline.** Pings come from the server, so a phone with no connection gets none until it's back. The
  phone could schedule its own, up to 64, once we can be sure you never get the same one twice.
- **Saving with Nudge closed.** Until then, a ping can still name a promise you marked done offline.
- Adding a friend offline. The server needs a phone-made id there too, or a resend adds the friend twice.
