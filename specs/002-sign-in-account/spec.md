# 002 Sign in and account (F1): spec

Status: DRAFT for the founder's review (2026-12-03). From `nudge-rebuild-spec.md` F1 and section 9, the data model
sketch (`specs/data-model.md`) and the final screens. Its three questions were answered on 2026-12-03 ("Decided"
below). `plan.md` and `tasks.md` are in the next pull request of this stack.

## What F1 delivers

Your Nudge account, end to end: sign in with Apple, land on an empty Today, see your account in Settings, sign out,
and delete the account. Phase 1 already proved sign-in works; F1 turns it into a real account that features hang off.

## Flows (frames in `nudge-v1-final.pen`)

1. First open → `SignIn/default` (the Nudge icon, one line, "Sign in with Apple") → Apple's sheet → `UpNext/empty`
   ("Who do you want to keep up with?"). Your account is made on that first sign-in, with your phone's time zone.
2. Later opens → straight to Today, still signed in. Each open tells the server your phone's time zone, so travel
   updates it (decision 2). Deleting the app signs you out (already true since phase 1).
3. Today → settings → `Settings/default`, which in F1 shows only its header ("You") and **Sign out** and **Delete
   account**. Its other rows (look, celebration, rhythms, nudges on Today, notifications) appear with F10, F2, F5 and
   F11; **Account** and **Help** have no drawn screens yet, so they wait until those are drawn.
4. **Delete account** → `Settings/delete-account` ("Delete your account? Everything goes: your friends, promises, notes
   and stars. It can't be undone.") → **Delete account** → back to `SignIn/default`.

## Acceptance criteria (each checked on your iPhone or by a named test)

- A new user signs in with Apple and sees the empty Today in under 10 seconds on a physical iPhone (stopwatch, TestFlight
  build against staging).
- Signed out, the app shows `SignIn/default`; a request without a valid sign-in gets 401 (test).
- **Two accounts:** account B can't read, change or delete account A's data: each such request gets 404, and A's data
  is unchanged afterwards (test). Every later feature adds the same test for its own routes.
- Delete account removes every row of yours and your Supabase sign-in within 60 seconds, and the phone returns to
  sign-in. A sign-in token from before the delete is refused afterwards, even though it hasn't expired yet (test).
- **Squawk** (a migration checker) runs in CI from F1's first table on, and fails a PR whose database change would
  break a database that already has rows. Example: a new required column with no default (CI, seen failing once).
- **Your time zone:** opening the app with the phone in a new time zone changes your account's time zone; a time zone
  name that doesn't exist is refused (test).
- **Deleted stays deleted:** a deleted account's id is on the deleted-accounts list within 60 seconds, and a restore
  deletes every listed account again before the server starts (tests of the delete and of the restore).
- **Demo accounts on staging and the Mac:** one command creates named demo accounts (to start, Alex and Sam); Xcode
  and Nudge Staging builds can sign in as them from a small list, with no Apple ID. The server accepts an email
  sign-in only from an account marked demo, and only on staging and the Mac; the real Nudge app has no demo list, and
  the production server refuses every email sign-in (tests, and the upload check). F2 onwards fill them with scenarios.

## Data F1 adds (from the sketch)

- **user**: your account, with the same id as your Supabase sign-in, your time zone (a name such as
  `America/Los_Angeles`) and when it was made. Look and celebration come with F10.
- Outside the database: the **deleted-accounts list**, each deleted account's id and when, nothing else (decision 3).
  It has its own private storage, not the backups' bucket, so the server can add to the list but can never read a
  backup. Inside the database, a small `deleted_accounts` table holds the same ids, so a sign-in token from before
  the delete (valid for up to an hour) can't make the account again.

## Out of scope for F1

Onboarding (it asks for your inner circle first, so it comes with F2, once its cards are drawn); the full Today header,
day strip and bubbles (F3); the other Settings rows; editing a name or email (Nudge stores neither); production demo
accounts (specified before App Review).

## Your setup for F1 (about 15 minutes, in one sitting; `tasks.md` gives the clicks)

- **Supabase's secret key** (not the publishable one), so the server can delete a sign-in: into Railway's `api`
  service in staging and production, as `SUPABASE_SECRET_KEY`.
- **Email sign-in on in staging's Supabase only**, for the demo accounts (decision 1). Production stays off.
- **Two small private buckets in Cloudflare R2** for the deleted-accounts list, one for staging and one for production,
  each with a key that reaches only its own bucket, into Railway.
- **A demo password** from your password manager, into GitHub (the `staging` environment) and the Mac's settings file.

## Decided (founder, 2026-12-03)

1. **Demo accounts sign in with an email and password, on staging and the Mac only.** Email sign-in is turned on in
   staging's Supabase. Our setup command makes each demo account and marks it demo, a mark only Supabase's secret key
   can set. Our server accepts an email sign-in only from an account marked demo, and only when it's staging or the
   Mac; anyone else's email account is refused. Production keeps email sign-in off, and its server refuses every email
   sign-in anyway. Founder: "Agreed with 1A and 3A."
2. **Your day follows where your phone is.**
   - Today is the date on your phone where you are now. Midnight, the 6 pm reminder and the check-in follow it. The
     phone tells the server its time zone each time the app opens, and when the time zone changes while it's open.
   - Travel never gives you a strike: a date that travel skipped or cut short costs nothing.
   - Today never goes backwards: crossing the date line back to a date you already finished keeps Nudge on the newer
     date until the clock catches up, so you're never asked about the same day twice.
   - A promise's time is clock time, like an alarm and unlike a calendar event: 3 pm stays 3 pm wherever you are.
   - Until the app opens once after a flight, reminders still follow the old time zone.
   F1 only stores the time zone. The day and strike rules are built with F3 and F7, in `src/rules` with their
   property tests. Founder: "2A as revised", after asking how apps handle travel.
3. **Deleted accounts stay deleted after a restore.** Backups keep 30 days, so a restore could bring back an account
   deleted since. Once an account is deleted, its id is written to the deleted-accounts list, outside the database (a
   restore replaces the whole database, so a list inside it would be rolled back too). Every restore deletes the
   listed accounts again before the server starts. Founder: "Agreed with 1A and 3A."
