# 002 Sign in and account (F1): spec

Status: DRAFT for the founder's review (2026-12-03). From `nudge-rebuild-spec.md` F1 and section 9, the data model
sketch (`specs/data-model.md`) and the final screens. `plan.md` and `tasks.md` follow once this is approved.

## What F1 delivers

Your Nudge account, end to end: sign in with Apple, land on an empty Today, see your account in Settings, sign out,
and delete the account. Phase 1 already proved sign-in works; F1 turns it into a real account that features hang off.

## Flows (frames in `nudge-v1-final.pen`)

1. First open → `SignIn/default` (the Nudge icon, one line, "Sign in with Apple") → Apple's sheet → `UpNext/empty`
   ("Who do you want to keep up with?"). Your account is made on that first sign-in, with your phone's time zone.
2. Later opens → straight to Today, still signed in. Deleting the app signs you out (already true since phase 1).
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
- **Demo accounts on staging and the Mac:** one command creates named demo accounts (to start, Alex and Sam); Xcode
  and Nudge Staging builds can sign in as them from a small list; the real Nudge app and the production server refuse
  them (test). F2 onwards fill them with scenarios.

## Data F1 adds (from the sketch)

- **user**: your account, linked to your Supabase sign-in, with your time zone. Look and celebration come with F10.
- Outside the database, if question 3 is answered A: a list of deleted account ids (nothing else), kept next to the
  backups, so a restore can't bring a deleted account back.

## Out of scope for F1

Onboarding (it asks for your inner circle first, so it comes with F2, once its cards are drawn); the full Today header,
day strip and bubbles (F3); the other Settings rows; editing a name or email (Nudge stores neither); production demo
accounts (specified before App Review).

## Your setup for F1

The server needs Supabase's **secret key** (not the publishable one) to delete a sign-in: you add it to Railway's
`api` service in staging and production, as `SUPABASE_SECRET_KEY`. I'll give the clicks in `tasks.md`.

## Open questions (your answers decide the plan)

1. **How demo accounts sign in on staging.** Email sign-in is off on staging on purpose: anyone could otherwise make
   an email account that our server would accept.
   - **A (recommended):** turn email sign-in on in staging only, and have our server accept an email sign-in only if
     Supabase marks it as a demo account, a mark only our setup command can set. Anyone else's email account is refused.
     Production keeps email off, and its server refuses demo accounts anyway.
   - **B:** keep email off; demo accounts are separate Apple IDs you create and sign in with by hand. No new rule, but
     slow to set up and hard to share.
2. **Which time zone your "day" follows.** Midnight, the 6 pm reminder and the check-in all use it.
   - **A (recommended):** your phone's time zone, updated whenever you open the app somewhere new. A day that already
     started keeps the time zone it started in.
   - **B:** a home time zone, changed only in Settings. Travel doesn't move your midnight.
3. **Deleted accounts and backups.** Backups keep 30 days, so a restore could bring back an account deleted since.
   - **A (recommended):** when an account is deleted, write only its id to a list kept outside the database, in the
     private backup storage (a restore replaces the database, so a list inside it would be rolled back too). Every
     restore deletes those accounts again before the server starts.
   - **B:** accept that a restore may bring back recently deleted accounts, and delete them by hand.
