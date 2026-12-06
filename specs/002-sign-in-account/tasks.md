# 002 Sign in and account (F1): tasks

Status: DRAFT for the founder's review (2026-12-03). One visible behaviour per task, one small PR each. **F** marks a
step only the founder can do.

- [x] **1. Squawk in CI.** Shows: a throwaway migration adding a required column without a default fails the check.
- [x] **2. Your account and its time zone:** the `users` table, `PUT` and `GET /v1/me`, the two-account test support.
  Shows: tests for first sign-in, a time zone change, a bad name (400), `GET` before `PUT` (404), B leaving A alone.
- [x] **3. Only Apple sign-ins** (and test users on the Mac). Shows: tests for each kind of sign-in.
- [ ] **4. F: Supabase's secret key into Railway** (staging, then production before task 10). I'll give the clicks.
- [ ] **5. Delete account** (`DELETE /v1/me`). Shows: tests that everything of yours is gone, that a failed sign-in
  delete finishes on Try again, and that A is untouched; then a throwaway staging account deleted for real.
- [ ] **5b. Delete is deliberate and leaves your Apple ID** (spec flow 4, 2026-12-06): `DELETE /v1/me` takes the code
  from confirming with Apple, checks it's your own Apple ID, deletes, then revokes at Apple. Shows: tests for no code,
  a refused code, someone else's Apple ID and Apple being down before the code is accepted (each deletes nothing), and
  the revoke (a revoke that fails after the delete leaves the data deleted and goes to Sentry).
- [ ] **5c. F: a Sign in with Apple key into Railway** (staging, then production before task 10). I'll give the clicks.
- [ ] **9b. The delete sheet asks you to type `delete` and confirm with Apple.** Shows: screenshots; the UI test.
- [ ] **6. NudgeUI: design tokens.** Shows: screenshots in light and dark; **F** approves.
- [ ] **7. NudgeUI: Button and Sheet.** Shows: screenshots of every state; **F** approves.
- [ ] **8. The empty Today**, time zone sent on open and on change. Shows: a screenshot next to the frame.
- [ ] **9. Settings, sign out, delete account.** Shows: screenshots next to the frames; the UI test.
- [ ] **10. F: on your iPhone**, Nudge Staging: sign in (under 10 seconds), sign out, sign in, delete the account. Then
  Promote, and sign in on the real Nudge.
- [ ] **11. Close F1:** tick `spec.md`'s criteria, each with its test or your check.
