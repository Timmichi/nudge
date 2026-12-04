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
- **`DELETE /v1/me`** deletes your `users` row (everything cascades), then your Supabase sign-in through Supabase's
  admin API with `SUPABASE_SECRET_KEY`, and answers 204. Both steps are safe to repeat: a sign-in that's already gone
  counts as deleted, so if the second step fails (503), Try again finishes it with the same token.
- **Which sign-ins the server accepts** (`verify.ts`, from the token's `app_metadata`, which only Supabase can set):
  Sign in with Apple everywhere, test users on the Mac only (unchanged), anything else 401.
- **Two-account tests:** `test/support/accounts.ts` makes users A and B. F1's test: B's `PUT` and `DELETE` leave A's
  row unchanged. Each later route that takes an id adds "B asks for A's row, gets 404".

Later (`spec.md` "Later", not in F1): a second signed-in phone recreating a deleted account, and revoking Sign in with
Apple on delete.

## iOS (`apps/ios`)

- **NudgeUI starts here** (Q28): the design tokens, **Button** and **Sheet**, each in its own small PR with screenshots
  for your approval before a screen uses it.
- **`UpNext/empty`** replaces the phase 1 page that showed your id, after `PUT /v1/me` succeeds; if it fails, "Couldn't
  reach Nudge" with Try again.
- **Time zone:** `TimeZone.current.identifier`, sent on sign-in, each time the app comes to the front, and on
  `NSSystemTimeZoneDidChange`.
- **`Settings/default`:** the header, **Sign out** (moved out of `#if DEBUG`, this phone only) and **Delete account**.
- **`Settings/delete-account`:** the Sheet. Only a 204 counts as deleted: the app then signs out and shows
  `SignIn/default`. Anything else, a 401 included, stays and says "Couldn't delete your account. Try again."; the
  Supabase SDK refreshes an expired session before the retry.
- **UI test:** test sign-in → empty page → Settings → Delete account → sign-in screen, against the Mac's API.

## CI

- **Squawk** (pinned) checks every migration the PR adds, proven failing once on a required column without a default.

## New dependencies

- Squawk in CI (decided 2026-12-01). Nothing else.

## Checked while building

- Apple sign-ins carry `app_metadata.provider: "apple"` (read from a real staging token; the test pins it).
- The header Supabase's admin delete wants with the new secret key, tried on staging with a throwaway account.
