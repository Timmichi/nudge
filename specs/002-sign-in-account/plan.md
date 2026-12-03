# 002 Sign in and account (F1): plan

Status: DRAFT for the founder's review (2026-12-03). How `spec.md` gets built. Things I'll confirm while building are
under "Risks checked while building".

## API (`apps/api`)

- **The `users` table** (Prisma model `User`; `user` is a reserved word in Postgres). Columns: `id` (uuid, the same id
  as the Supabase sign-in, set by us, never generated), `time_zone` (text, an IANA name such as `America/Los_Angeles`),
  `created_at`. No foreign key to Supabase's `auth.users`: Prisma doesn't manage the `auth` schema, and the test
  database doesn't have it. Every later table has a `user_id` that references `users.id` with `ON DELETE CASCADE`, so
  deleting the user row deletes everything of theirs in one statement.
- **The `deleted_accounts` table:** a deleted account's id and when, nothing else. It's what stops a sign-in token
  from before the delete (valid for up to an hour) from making the account again.
- **`PUT /v1/me`** with `{ "timeZone": "Europe/Paris" }` makes your account the first time and updates the time zone
  after that, and answers `{ "id", "timeZone" }`. The app calls it after sign-in, each time it opens, and when the
  phone's time zone changes while it's open.
  - **The time zone** is stored as Node names it (`Intl.DateTimeFormat`'s `resolvedOptions().timeZone`, so
    `europe/paris` becomes `Europe/Paris`). A name it doesn't know, and an offset such as `+05:30`, are a 400. Tests
    include `Asia/Calcutta`, the older name some iPhones still send for India, which must be accepted.
  - **A deleted id is refused** with 401, inside a transaction that takes the same per-account lock as the delete, so
    a `PUT` arriving mid-delete can't bring the account back.
- **`GET /v1/me`** answers the same shape, or 404 `no_account` before the first `PUT`.
- **`DELETE /v1/me`** answers 204 once your account is gone:
  1. **One transaction**, under the per-account lock: add your id to `deleted_accounts`, delete your `users` row
     (everything else cascades), and queue the pg-boss job `finish-account-delete` (pg-boss keeps its jobs in the same
     database, so the job is queued only if the delete commits). If it fails, 503 and nothing changed: Try again
     works with the same token.
  2. **The job**, retried every 10 seconds until both are done: write your id to the deleted-accounts list in R2, then
     delete your Supabase sign-in through Supabase's admin API with `SUPABASE_SECRET_KEY` (one already gone counts as
     done). Your rows are gone at step 1; the list and the sign-in follow within the spec's 60 seconds. If it still
     fails after 5 minutes, Sentry gets an error naming the job, not you.
  - Your id reaches the list only once your account is really gone, so a restore never deletes an account whose
    delete failed.
  - A repeated `DELETE` (the answer was lost and the app tried again) answers 204 when the id is in
    `deleted_accounts`. The app also treats a 401 to `DELETE` as done: it signs out and shows the sign-in screen.
- **Which sign-ins the server accepts** (`verify.ts`, checked on every request, from the token's `app_metadata`, which
  only Supabase and our secret key can set):
  - Sign in with Apple (`provider: "apple"`): everywhere.
  - Email (`provider: "email"`): only with `demo: true`, and only when `APP_ENV` is `staging` or `local`. Production
    refuses every email sign-in, demo or not.
  - Test users (anonymous): unchanged, the Mac only.
  - Anything else: 401. A provider we haven't decided on can't slip in by being turned on in a dashboard.
- **Every route but `PUT /v1/me` needs your `users` row**, so after a delete an old token gets 404 everywhere, and
  `PUT` refuses it (above). No check against Supabase's own tables is needed, which keeps the Mac's API (whose
  database has no `auth` tables) working.
- **The deleted-accounts list** (`src/modules/account/deleted-list.ts`): one object per account in the environment's
  own R2 bucket, `deleted/<id>`, holding the time, written only by the job. One object each means two deletes never overwrite each other. Its
  key reaches only that bucket, never the backups. Requests are signed with `aws4fetch` (new dependency, below).
- **Two-account tests.** `test/support/accounts.ts` makes two signed-in users, A and B, with the test key set. F1's
  test: B's `PUT` and `DELETE` change only B; A's row and time zone are unchanged afterwards. Every later route that
  takes an id adds "B asks for A's row, gets 404, and A's row is unchanged".

## Demo accounts (decision 1)

- **`pnpm --filter api demo:setup`** (`apps/api/scripts/demo-setup.ts`), run on the Mac. It reads `SUPABASE_URL`,
  `SUPABASE_SECRET_KEY` and `DEMO_PASSWORD` from `apps/api/.env`, and refuses any Supabase URL but staging's. It makes
  or updates Alex and Sam: an email on a domain that can't receive mail, the demo password, email already confirmed (so
  Supabase sends nothing), and `app_metadata.demo = true`. It prints only the names it made or updated. Running it
  twice changes nothing. Their accounts are made by the app's `PUT /v1/me` on first sign-in, like anyone's; F2's
  scenario script fills them.
- **Staging's Supabase:** the Email provider is turned on (it was turned off in phase 1). Anyone can make an email
  account there with the public key, but without the demo mark our server refuses it.

## iOS (`apps/ios`)

- **NudgeUI starts here** (spec Q28): F1's three screens need the design tokens (colours, type, spacing), **Button**
  and **Sheet**. Each is its own small pull request with screenshots of every state, approved by you before a screen
  uses it.
- **`UpNext/empty`** replaces the phase 1 page that showed your id: "Who do you want to keep up with?", drawn from
  `nudge-v1-final.pen`, with the settings button. Before showing it, the app calls `PUT /v1/me`; if that fails it shows
  "Couldn't reach Nudge" with Try again (the phase 1 page's behaviour, restyled).
- **Time zone.** `TimeZone.current.identifier`, sent on sign-in, each time the app comes to the front, and on
  `NSSystemTimeZoneDidChange`.
- **`Settings/default`** with only the header ("You"), **Sign out** and **Delete account**. Sign out leaves the
  `#if DEBUG` block it lives in today, keeps `scope: .local` (this phone only) and goes back to `SignIn/default`.
- **`Settings/delete-account`**, the Sheet: "Delete your account? Everything goes: your friends, promises, notes and
  stars. It can't be undone." **Delete account** calls `DELETE /v1/me`; on 204 the app signs out on the phone and
  shows `SignIn/default`. On failure it stays open and says "Couldn't delete your account. Try again."
- **The demo list** on `SignIn/default`, under Sign in with Apple, in Debug and Staging builds only: "Demo accounts:
  Alex, Sam". It signs in with the SDK's email and password sign-in. Its flag, `NUDGE_DEMO_SIGN_IN`, comes from the
  Debug and Staging `.xcconfig` (like the "Send test error" button), and the password from `DEMO_PASSWORD`: on the Mac
  `pnpm dev` copies it from `apps/api/.env` into the gitignored `Config/Local.xcconfig` it already writes, in CI from the `staging` environment's secret, passed by name to the
  reusable workflow (the lesson of #53). `scripts/ios-archive.sh` refuses to upload a Production app that contains the
  list's identifier, and a Staging app that doesn't.
- **Plain http on the Mac:** a demo account's token is sent over plain http too, like a test user's: it only reaches
  demo data on staging. A real Apple session's token still never is.
- **The demo password is inside every Nudge Staging build**, so anyone with that TestFlight build could dig it out and
  sign in to staging as Alex or Sam. Accepted: they'd see and change only demo data, which one command rebuilds; the
  demo mark can only be set with the secret key; and Nudge Staging goes only to you and the testers you invite.
- **UI test:** test sign-in → the empty page → Settings → Delete account → the sign-in screen, against the Mac's API.

## Restores (decision 3)

- **`ops/backup/forget-deleted.sh`** reads every `deleted/<id>` from the deleted-accounts list of the environment
  **the dump came from** (production's, for `restore-to-staging.sh`, which loads a production backup into staging)
  and, in one transaction, deletes those ids from `users` (cascading) and from `auth.users`, and adds them to
  `deleted_accounts`. It prints how many it deleted, and
  fails if it can't read the whole list. Its key is read-only, pasted from the clipboard when the script asks (like the
  age key), never saved.
- Every restore runs it after the data is in and before the server starts: `restore-to-staging.sh` calls it, and
  `RUNBOOK.md`'s restore steps gain a line. Tested like the restore itself, against a local Postgres and a local list.

## CI

- **Squawk** (pinned) runs in the `api` job on every migration file the PR adds, and fails on Squawk's rules for
  changes that break a database with rows, such as `adding-required-field`. It's proven failing once on a throwaway
  migration that adds a required column without a default.
- `api-contract` already regenerates the Swift client and fails on drift; the new routes go through it.

## New dependencies (each needs your yes, per spec section 9)

- **API:** `aws4fetch` (about 10 KB, no dependencies of its own) to sign requests to R2. The alternative, Amazon's
  `@aws-sdk/client-s3`, is many megabytes for the two calls we make.
- **CI:** Squawk, pinned (decided 2026-12-01).
- **iOS:** none. The Supabase SDK already has email sign-in.

## Risks checked while building

- **Supabase's token claims:** that Apple sign-ins carry `app_metadata.provider: "apple"` and the demo accounts
  `"email"`, read from a real staging token of each kind (the test then pins those shapes).
- **Supabase's admin delete with the new secret key** (`sb_secret_…`): the header it wants, and that deleting a sign-in
  also ends its refresh tokens, tried on staging with a demo account.
- **pg-boss inside our transaction:** queuing `finish-account-delete` in the same transaction as the delete, through
  pg-boss's option to use our own database connection; tested by failing the delete and finding no job.
