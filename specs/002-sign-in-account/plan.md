# 002 Sign in and account (F1): plan

Status: DRAFT for the founder's review (2026-12-03). How `spec.md` gets built, for today's users only (CLAUDE.md,
"Build for now").

## API (`apps/api`)

- **The `users` table** (Prisma model `User`; `user` is reserved in Postgres): `id` (the Supabase sign-in's id, set by
  us), `time_zone` (text) and `created_at`. Every later table's `user_id` references it with `ON DELETE CASCADE`, so
  deleting the user row deletes everything of theirs.
- **`PUT /v1/me`** with `{ "timeZone": "Europe/Paris" }` makes your account the first time, updates the time zone after
  that, and answers `{ "id", "timeZone" }`. The name is stored as Node writes it (`resolvedOptions().timeZone`); an
  unknown name or an offset like `+05:30` is a 400. A test includes `Asia/Calcutta`, which some iPhones still send.
- **`GET /v1/me`** answers the same, or 404 before the first `PUT`. Every other route will need the `users` row.
- **`DELETE /v1/me`** with `{ "appleAuthorizationCode" }`, the one-time code from confirming with Apple on the phone:
  1. Looks up which Apple account your Supabase sign-in belongs to (admin API, `SUPABASE_SECRET_KEY`). An answer it
     can't read is 503, never "no Apple account". If the sign-in is already gone (an earlier try's 204 was lost),
     your data is already gone too, so there's nothing left to protect: a code, if sent, is handed to Apple and
     revoked (whichever Apple ID it's from), so confirming again can't leave Nudge in an Apple ID, and the rest
     finishes with 204. With no code (a test user) it just finishes.
  2. Hands the code to Apple (`/auth/token`, signed with our Sign in with Apple key) and gets back which Apple account
     confirmed and a refresh token. A refused or expired code is 400 `apple_code_refused`, a code from a different
     Apple account is 403 `not_you` (that Apple ID's new grant is revoked again), a missing one is 400
     `apple_code_needed`; nothing is deleted in those cases.
  3. Deletes your `users` row (everything cascades).
  4. Revokes the refresh token at Apple (`/auth/revoke`), which removes Nudge from your Apple ID. Before the sign-in
     goes, since afterwards a retry can't tell which Apple ID it was. A failure here is logged to Sentry, not answered:
     your data is gone either way.
  5. Deletes your Supabase sign-in and answers 204. Safe to repeat: a sign-in that's already gone counts as deleted, so
     if this step fails (503), Try again finishes it. Each Apple code works once, so every try confirms with Apple
     again first.
  A sign-in with no Apple account behind it (a test user on the Mac) skips steps 2 and 4 and needs no Apple key. For a
  sign-in with an Apple account, a missing Apple key makes the server answer 503 and delete nothing.
- **Which sign-ins the server accepts** (`verify.ts`, from the token's `app_metadata`, which only Supabase can set):
  Sign in with Apple everywhere, test users on the Mac only (unchanged), anything else 401.
- **Two-account tests:** `test/support/accounts.ts` makes users A and B. F1's test: B's `PUT` and `DELETE` leave A's
  row unchanged. Each later route that takes an id adds "B asks for A's row, gets 404".

Later (`spec.md` "Later", not in F1): a second signed-in phone recreating a deleted account.

## iOS (`apps/ios`)

- **NudgeUI starts here** (Q28): the design tokens, **Button** and **Sheet**, each in its own small PR with screenshots
  for your approval before a screen uses it.
- **`UpNext/empty`** replaces the phase 1 page that showed your id, after `PUT /v1/me` succeeds; if it fails, "Couldn't
  reach Nudge" with Try again.
- **Time zone:** `TimeZone.current.identifier`, sent on sign-in, each time the app comes to the front, and on
  `NSSystemTimeZoneDidChange`.
- **`Settings/default`:** the header, **Sign out** (moved out of `#if DEBUG`, this phone only) and **Delete account**.
- **`Settings/delete-account`:** the Sheet, with a field where you type `delete`; the red button stays off until it
  matches. The button opens Apple's sign-in sheet (`ASAuthorizationAppleIDProvider`, no scopes) and sends its
  `authorizationCode` with `DELETE /v1/me`. Cancelling Apple's sheet changes nothing. Only a 204 counts as deleted: the
  app then signs out and shows `SignIn/default`. `apple_code_refused` asks Apple again; `not_you` says "That's a
  different Apple ID."; anything else, a 401 included, stays and says "Couldn't delete your account. Try again."; the
  Supabase SDK refreshes an expired session before the retry. A test user (Mac only) skips Apple's sheet.
- **UI test:** test sign-in → empty page → Settings → Delete account → sign-in screen, against the Mac's API.

## CI

- **Squawk** (pinned) checks every migration the PR adds, proven failing once on a required column without a default.

## New dependencies

- Squawk in CI (decided 2026-12-01). Nothing else.

## Checked while building

- Apple sign-ins carry `app_metadata.provider: "apple"` (read from a real staging token; the test pins it).
- The header Supabase's admin delete wants with the new secret key, tried on staging with a throwaway account.
