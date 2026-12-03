# 002 Sign in and account (F1): tasks

Status: DRAFT for the founder's review (2026-12-03). Each task is one visible behaviour and one small PR, stacked with
`gh stack` when one is built before the last is merged. **F** marks a step only the founder can do. "Waits on" names
the setup from the list at the bottom.

## 1. Before the first table

- [ ] **1. Squawk in CI.** The `api` job runs a pinned Squawk on every migration file the PR adds.
  - Shows: a throwaway commit adding a required column without a default fails the check; it's then removed.

## 2. API

- [ ] **2. Your account and its time zone.** The `users` table, `PUT /v1/me` and `GET /v1/me`, and the two-account test
  support (`test/support/accounts.ts`).
  - Shows: tests for first sign-in, a later time zone change, a made-up time zone (400), `GET` before any `PUT` (404),
    and B's requests leaving A unchanged.
- [ ] **3. Which sign-ins the server accepts.** Apple everywhere; email only when marked demo and only on staging and
  the Mac; the sign-in must still exist in `auth.users`.
  - Shows: tests for each kind of sign-in in each `APP_ENV`, and for a token whose sign-in was deleted (401).
- [ ] **4. Delete account.** The deleted-accounts list in R2, `DELETE /v1/me`, and the `finish-account-delete` job.
  - Shows: tests that the id is on the list first, that a failed list write or sign-in delete changes nothing else,
    and that a failed row delete finishes within 60 seconds. Then on staging, a demo account deleted for real.
  - Waits on: A, C (for the staging run only).
- [ ] **5. Restores forget deleted accounts.** `ops/backup/forget-deleted.sh`, called by `restore-to-staging.sh`, and
  a line in `RUNBOOK.md`'s restore steps.
  - Shows: its test restores a dump holding a deleted account and finds it gone, `auth.users` included.
- [ ] **6. Demo accounts.** `pnpm --filter api demo:setup` makes or updates Alex and Sam on staging.
  - Shows: two runs in a row; the second changes nothing. Alex's token passes staging's API; a hand-made email
    account's token gets 401.
  - Waits on: A, B, D.

## 3. iOS

- [ ] **7. NudgeUI: the design tokens.** Colours, type and spacing from `nudge-v1-final.pen`, with a preview page.
  - Shows: screenshots of the preview page in light and dark; **F** approves the PR.
- [ ] **8. NudgeUI: Button and Sheet.** Every state previewed.
  - Shows: screenshots of every state; **F** approves the PR.
- [ ] **9. The empty Today.** `UpNext/empty` replaces the phase 1 page, after `PUT /v1/me`; the time zone is sent on
  each open and when it changes.
  - Shows: a screenshot next to the frame; a unit test that a time zone change sends a `PUT`.
- [ ] **10. Settings, sign out and delete account.** `Settings/default` and `Settings/delete-account`.
  - Shows: screenshots next to the frames; the UI test (test sign-in, empty page, Settings, Delete account, sign-in).
- [ ] **11. The demo list.** On `SignIn/default` in Debug and Staging builds; `DEMO_PASSWORD` reaches the Staging
  upload; the upload check refuses a Production app with the list and a Staging app without it.
  - Shows: the check's new cases in `scripts/test-ios-archive.sh`; the next Nudge Staging upload passes it.
  - Waits on: D.

## 4. Closing

- [ ] **12. F: on your iPhone, Nudge Staging from TestFlight.** Sign in with Apple and time it to the empty Today
  (under 10 seconds); sign in as Alex from the demo list; delete a demo account and land on the sign-in screen.
- [ ] **13. F: Promote to production**, approving both steps. Then on your iPhone, the real Nudge: sign in with Apple;
  there's no demo list.
  - Waits on: A and C for production.
- [ ] **14. Close F1:** tick `spec.md`'s criteria, each with its test or your check.

## Setup only the founder can do, and what waits on it

I'll walk you through each one, one step at a time, when its task comes up. You never paste a key into this chat.

- **A. Supabase's secret key, into Railway.** In Supabase, each project's Project Settings → API Keys → Secret keys;
  in Railway, the `api` service's Variables, as `SUPABASE_SECRET_KEY`. Staging first (task 4); production before
  task 13. Also into `apps/api/.env` on the Mac, staging's only (task 6).
- **B. Email sign-in on in staging's Supabase.** Authentication → Sign In / Providers → Email → on. Production stays
  off. (Task 6.)
- **C. The deleted-accounts buckets.** In Cloudflare R2, two buckets, `nudge-deleted-accounts-staging` and
  `nudge-deleted-accounts-production`, each with a key that reaches only that bucket (Object Read & Write) for Railway's
  `api` service, plus a read-only key for production's, kept in your password manager for restores. (Task 4 for
  staging, task 13 for production.)
- **D. A demo password.** Made in your password manager; saved in GitHub (Settings → Environments → `staging` →
  secret `DEMO_PASSWORD`) and in `apps/api/.env` on the Mac. (Tasks 6 and 11.)
