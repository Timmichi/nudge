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
3. Today → settings → `Settings/default`, in rounded groups (option B, decided 2026-12-05), which in F1 shows its
   header ("You"), **Appearance** (System, Light, Dark; kept on the phone), then **Sign out** and **Delete account**
   ("Everything goes. Asks you first.") in the last group, and the app version at the bottom. Its other rows (look, celebration, rhythms, nudges on Today, notifications) appear with F10, F2, F5 and
   F11; **Account** and **Help** have no drawn screens yet, so they wait until those are drawn.
4. **Delete account** → `Settings/delete-account` ("Delete your account? Everything goes: your friends, promises, notes
   and stars. It can't be undone."), with "Just need a break? Sign out instead." under it. The red **Delete account**
   stays off until you type `delete` (any letter case) → Apple's sheet asks you to confirm it's you (Face ID) →
   your data and your Supabase sign-in are removed, and Nudge is taken out of your Apple ID (Settings › Sign in with
   Apple; if Apple fails that one call, Nudge can stay listed there, and Sentry hears of it) →
   back to `SignIn/default`. Cancelling Apple's sheet deletes nothing. A hard delete, made deliberate, but within
   Apple's rule that deleting must not be "unnecessarily difficult" (decided 2026-12-06).

## Acceptance criteria (each checked on your iPhone or by a named test)

- A new user signs in with Apple and sees the empty Today in under 10 seconds on a physical iPhone (stopwatch, TestFlight
  build against staging).
- Signed out, the app shows `SignIn/default`; a request without a valid sign-in gets 401 (test).
- **Two accounts:** account B can't read, change or delete account A's data: each such request gets 404, and A's data
  is unchanged afterwards (test). Every later feature adds the same test for its own routes.
- Delete account removes every row of yours and your Supabase sign-in within 60 seconds, and the phone returns to
  sign-in (test, then on your iPhone).
- **Squawk** (a migration checker) runs in CI from F1's first table on, and fails a PR whose database change would
  break a database that already has rows. Example: a new required column with no default (CI, seen failing once).
- **Your time zone:** opening the app with the phone in a new time zone changes your account's time zone; a time zone
  name that doesn't exist is refused (test).

## Data F1 adds (from the sketch)

- **user**: your account, with the same id as your Supabase sign-in, your time zone (a name such as
  `America/Los_Angeles`) and when it was made. Look and celebration come with F10.

## Out of scope for F1

Onboarding (it asks for your inner circle first, so it comes with F2, once its cards are drawn); the full Today header,
day strip and bubbles (F3); the other Settings rows; editing a name or email (Nudge stores neither); demo accounts and the deleted-accounts list
(see "Later").

## Your setup for F1

- **Supabase's secret key** (not the publishable one), so the server can delete a sign-in: into Railway's `api`
  service in staging and production, as `SUPABASE_SECRET_KEY`. `tasks.md` gives the clicks.
- **A Sign in with Apple key** (a `.p8` file from the Apple Developer site), so the server can remove Nudge from a
  deleted user's Apple ID: into Railway's `api` service as `APPLE_TEAM_ID`, `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY`,
  plus `APPLE_CLIENT_ID` (the app's bundle id for that environment). `tasks.md` gives the clicks.

## Decided (founder, 2026-12-03)

1. **Demo accounts: later.** Decided as email sign-in on staging and the Mac only, accepted by our server only for
   accounts our setup command marks demo; production refuses every email sign-in. Built with the first feature that
   needs test scenarios, not in F1 (see "Later"). Founder: "Agreed with 1A and 3A."
2. **Your day follows where your phone is.**
   - Today is the date on your phone where you are now. The end of the day (3 AM), the 6 pm reminder and the check-in follow it. The
     phone tells the server its time zone each time the app opens, and when the time zone changes while it's open.
   - Travel never gives you a strike: a date that travel skipped or cut short costs nothing.
   - Today never goes backwards: crossing the date line back to a date you already finished keeps Nudge on the newer
     date until the clock catches up, so you're never asked about the same day twice.
   - A promise's time is clock time, like an alarm and unlike a calendar event: 3 pm stays 3 pm wherever you are.
   - Until the app opens once after a flight, reminders still follow the old time zone.
   F1 only stores the time zone. The day and strike rules are built with F3 and F7, in `src/rules` with their
   property tests. Founder: "2A as revised", after asking how apps handle travel.
3. **Deleted accounts stay deleted after a restore: later.** Decided as a list of deleted account ids outside the
   database, which every restore deletes again. Until outside testers have accounts there's nobody for a restore to
   bring back, so it's built before the first outside tester, not in F1 (see "Later"). Founder: "Agreed with 1A and 3A."

## Later (not built in F1; each has the moment it's needed)

- **Demo accounts** (decision 1): with the first feature that needs test scenarios.
- **The deleted-accounts list** (decision 3): before the first outside tester gets the app. The id goes on the outside
  list before the database delete, and a delete that fails after that is retried until it's done before Delete account
  says so; a restore deletes every listed id again, and the API refuses any token whose user id is on the list. So an
  interrupted delete can't come back after a restore, and an old token can't recreate the account.
- **An old token making a new empty account:** a sign-in token copied before a delete still works for up to an hour,
  and could make a new, empty account with the same id, for example from a second phone still signed in. The app
  signs out on delete, so only another signed-in device or a stolen token could. Fixed by the deleted-accounts list
  above. Before the first outside tester.

- **Retrying a failed Apple revoke:** if Apple fails the revoke during a delete, the data is still deleted and the
  error goes to Sentry, but Nudge stays in that Apple ID until the person removes it in Settings. Keeping the refresh
  token and retrying in a job (pg-boss) fixes it. Before the App Store submission.

The founder agreed on 2026-12-03 to build for today's users and list the rest here: "Let's fix whatever you think is
best for yourself, what you need to operate better, and for us to operate better."
