# 011 One-tap promise and the promise sheet: plan

Status: DECIDED by Tim on 2026-12-15 ("OK, go ahead with the promise board"): board "Exploring · one-tap promise
and the promise sheet (DECIDED)" in `nudge-explore-social.pen`; final frames `Sheet/details · nudge`,
`Sheet/details · rhythm nudge`, `Sheet/details · promise` (`· swiped up`, `· editing`) and `Toast/promised` in
`nudge-v1-final.pen`. `Sheet/promise-from-drop` is retired. The rules are in `nudge-rebuild-spec.md` ("Promise is
one tap", the rhythm nudge's day row, Remind me instead, the details sheet, the sheet frame); why: `docs/history.md`,
2026-12-15.

**Changed 2026-12-27:** a rhythm nudge can't be promised (`specs/008-stars-streak/spec.md`, "Bubbles"), so its day row
(point 2 and I2 below) is gone.

## What changes for you

1. Promise on a nudge's sheet, or a drop on Promise, promises it at once for the nudge's day (today, or the day it
   has). The bubble turns maroon where it sits, or leaves Today for a later day, both at the tap; a save that fails
   puts the nudge back. The pill under the day strip says "Promised for today · Add a time · Undo" for 6 s. No second
   sheet.
2. A rhythm nudge's sheet shows PROMISE FOR: a tile per day up to the due day (the due day's says "due day"), More…
   for the calendar, nothing picked. Tap one and it's promised. Not today is a quiet line.
3. A promise's sheet is the same glass as a nudge's, as tall as what's on it; day, time and Counts as in one card;
   swipe up for details and place (a second card) and who's on it.
4. While you change anything on a sheet, Save and Cancel take the buttons' place.

## API (`apps/api`): one change (OK'd by Tim, 2026-12-15)

Promising a nudge already works with the defaults: `POST /v1/bubbles/:id/promise` with only `day` keeps the nudge's
words, details and kind (`promises/change.ts` `promise`). Undo doesn't: that route writes no `bubble_changes` row and
answers no `changeId`, so `POST /v1/bubbles/:id/undo` has nothing to take back. S1, OK'd by Tim on 2026-12-15:

- **Migration** (the next free number after F7's): `bubble_changes_kind` gains `promised`, replaced NOT VALID then
  validated as `0012` does.
- **`POST /v1/bubbles/:id/promise`** takes the app's `actionId`. Installed apps send only `day` and have no Undo:
  for them the server makes the action id, as the database needs one. It writes a `promised` change row whose `old`
  keeps the nudge as it was (`kind`, `due_on`, `rerolls_left`, `day`, `first_day`, `counts_as`, `promised_counts_as`,
  `text`, `details`, `time`, `place`, each row's `promised_on`, and each friend's rhythm due day), and `new.after`
  the promise's fingerprint. It still answers the bubble at the top level, as installed apps read it, with one more
  field, `changeId`. A resend finds its change by `actionId`: still a promise, the same answer and `changeId`;
  undone since, the nudge as it is now, not promised again. Already a promise with no row (made before S1, or
  from the card): answered as today, with no `changeId`.
- **`POST /v1/bubbles/:id/undo`** takes it back like the others (10 s, latest change only, else 409 `too_late`;
  a resent Undo of the same change answers the restored bubble again): the same nudge returns, same id, words,
  rerolls left and due day. S1 extends Undo to write back the nudge's `kind`, `due_on`, `rerolls_left` and
  `first_day`, and each row's `promised_on` to null. It's 409 after any edit, even one changed back: S1 makes every
  edit of a promise, its friends included, touch the bubble's `updated_at`, which the row keeps. It's 409 too once
  a friend's rhythm due day moved (a catch-up kept meanwhile), so a renewal is never undone. Nothing was earned, so
  nothing is paid back.

**Order:** I1 and I2 merge only with S1 and I3. Until Undo exists, a mistaken tap is a promise for today, and
calling it off the same day counts as missed (`call-off.ts`).

## iOS (`apps/ios`): a `gh stack`, one visible change per PR

- **I1 One tap.** `TodayStore.promise(_:day:)`: the save path every answer uses (quiet retries, "Couldn't save ·
  Try again"), then Today reads again so the bubble shows as the promise it now is. A new pill kind `.promised`
  ("Promised for today", "· Add a time"); Add a time opens the promise's sheet at Time of day and
  takes the pill away, Undo with it (a saved time is a later change Undo would refuse). The nudge
  sheet's Promise and the drop on Promise call it for a today-only or dated nudge; Remind me instead (Soon) moves to
  that sheet as a quiet line.
- **I2 The rhythm day row.** PROMISE FOR on the rhythm nudge's sheet (today to the due day, from the friend's
  `rhythmDueOn`, which the server reckons as it checks a promise's last day; on the due day only Today; overdue, the
  next 7; More… opens the month picker, whose Promise button stays off past the last day, with a line saying why), Not today as a quiet line, the
  "Due Fri, from your rhythm · Fixed" row gone. A drop on Promise opens the sheet with just that row
  (`TodaySheet.promiseDay`). `PromiseSheet.Mode.fromNudge` and its code go.
- **I3 Undo** on the pill, after S1: the pill's Undo calls the existing undo with the promise's `changeId`.
- **I4 The promise's sheet.** Glass, `.fit` height with a swipe up to full; one grouped card (Day · Time · Counts
  as), then Details · Place and who below the fold; Save and Cancel replace the footer while anything is changed, on every
  sheet with fields. Builds on the "buttons stay put" change to `NudgeSheet` (branch `sheet-footer-stays-put`).
- **I5 New promise (+)** gets the same look and opening height.

Each PR: red-green tests (the store's promise and pill, the day row's days for due, due-today and overdue, the
footer swap), screenshots next to the frames, the full gate (`CLAUDE.md`).

## Not in this

Reminders themselves (F11: Remind me instead stays "Soon"), a time asked on promising (Tim: the pill's Add a time
is enough), several days at once.
