# 001 Skeleton (phase 1)

Status: DRAFT for the founder's review. Nothing is set up until it is approved. Questions S1 to S6 were answered by the founder on 2026-12-01 (below); `plan.md` and `tasks.md` are drafts for review. Approval is the founder's own approving review on the pull request that adds them; only then does this line change.

## Why

The old app got its safety nets only after things broke (spec section 1). Phase 1 builds the empty pipe first, with no features in it: an app that signs in, an API that knows who is calling, two environments, CI that blocks bad merges, errors that reach Sentry, and a backup we have actually restored. Every feature in phase 2 then lands on rails.

## Exit (from spec section 10)

1. A signed-in empty app installs from TestFlight on a physical iPhone.
2. A staged error from the app and one from the API each show in Sentry.
3. A restore into staging has been done once, and the steps are in the runbook.
4. A rollback has been rehearsed: the API back to the previous deploy, the app back to the previous TestFlight build.

## What is in it, in build order (one task, one small PR each)

1. **Repo guardrails.** Branch protection on `main` (PR required, checks green, no force push). GitHub secret scanning with push protection, plus a secret scan in CI. `.gitignore` covers `.env*`. The layer 3 hook in `.claude/settings.json` blocks force push, push to main, `prisma migrate reset`, `DROP`/`TRUNCATE` outside `_test`, and any command naming the production database URL.
2. **API skeleton** in `apps/api`: Node 22, TypeScript strict, Fastify, Zod, an OpenAPI file built from the Zod schemas. Routes: `GET /health` (up), `GET /health/ready` (database reachable, migrations applied), `GET /v1/me` (needs a session; returns the signed-in user's id and nothing else). Modules folder and an empty `rules/` with its test runner.
3. **Database.** Prisma with migrations in the repo and no app tables yet. pg-boss is installed and starts against the same Postgres; no jobs. Tests refuse to run unless the database name ends in `_test`. The agent's database user exists on staging only and cannot reach production.
4. **iOS skeleton** in `apps/ios`: Swift 6, SwiftUI, iOS 26. Two apps from one code base (S1, S4): Nudge on `so.trynudge.app` (a new App Store record) talks to production; Nudge Staging on `so.trynudge.app.staging` talks to staging. One screen: Sign in with Apple, then an empty page that shows the id `GET /v1/me` returned. The Swift client is generated from the OpenAPI file; nothing is hand-written against the API.
5. **CI on every PR** (GitHub Actions): backend typecheck, lint, unit tests, integration tests against a throwaway Postgres, dependency audit; iOS build and unit tests, `swift format`, and compiler warnings as errors (added 2026-12-02); the generated Swift client is up to date; an API breaking-change report (oasdiff, not blocking until launch); the 400-line warning; the 200 KB image check.
6. **Staging and production.** Two Railway projects and two Supabase projects, each with its own secrets. Deploys run migrations first, then the API, then wait for `/health/ready`. Every merge to `main` builds the API image once and deploys it to staging; production moves only when the founder promotes a commit, and gets the same image staging ran (S4; build once, decided 2026-12-02).
7. **TestFlight from CI.** A merge to `main` builds, signs and uploads "Nudge Staging"; promoting a commit uploads the real app from the same commit. Both use `xcodebuild` (no fastlane, S5) to upload to TestFlight with an App Store Connect API key kept in GitHub secrets. Build numbers come from CI.
8. **Sentry and uptime.** Sentry in the app and the API, one project each, with release names from the git commit. One external uptime check on production `/health`. A staged error proves each: a debug button in a non-App Store build, and a staging-only route the production build does not register.
9. **Backups and rollback, rehearsed.** Backups per S3. The dump (daily until production moves to Pro, then weekly) runs as a Railway cron service in production and writes, encrypted, to a private R2 bucket; it is an ops job, not a product surface (spec section 4). Restore once into staging, rehearse both rollbacks, and write each as numbered steps in `RUNBOOK.md` at the repo root. Migrations stay backward compatible for one release (add first, remove later), so rolling the API back never needs a database rollback.
10. **Retire the old app**, after the new Nudge is on the founder's phone: one last encrypted backup of the old database, then shut down the old API and database, then archive `Timmichi/nudge-ai`. The landing site stays up.
11. **CLAUDE.md** fills in its "Run and test" lines with the real commands.

## Not in it

User and friend tables, onboarding, account deletion and the ownership tests (all F1). Any screen beyond sign-in and the empty page. NudgeUI components and `design/tokens.json` (the first feature that draws a screen). AI calls, push notifications and jobs that do anything.

## What only the founder can do

Make the accounts, keys and settings below, and type every secret into GitHub or Railway yourself. Never paste one into chat or a file. Apple: Sign in with Apple on `so.trynudge.app` (the existing record, kept) and on a new `so.trynudge.app.staging` with its own App Store Connect record, an APNs key (stored now, used in F10), an App Store Connect API key for CI. Supabase: a staging project (free) and a production project (free in its own organisation until before phase 4's testers, then Pro; S3), Sign in with Apple turned on in each. Railway: a staging and a production project for the new API, separate from the old app's. Sentry: an iOS and a backend project. GitHub: branch protection and secret scanning on `Timmichi/nudge`.

## Decisions (founder, 2026-12-01)

- **S1. Bundle ID.** At first a separate ID; changed the same day: the new app is Nudge on `so.trynudge.app` (the old app was only installed from Xcode and has no App Store record, so Nudge gets a new one), Nudge Staging is `so.trynudge.app.staging`, and the old app gets no more builds. Founder: "make this app the original, make the old one the old one … this should be Nudge", then "Just remove the old app … We don't need it anymore." Once the new Nudge is on the founder's phone from TestFlight, the old repo is archived and the old API and database are shut down after one last encrypted backup; the landing site stays up.
- **S2. How the phone signs in.** (a) The phone uses Supabase's Swift SDK for Sign in with Apple and keeping the session fresh, then calls only our API with that session. Added 2026-12-02: builds run from Xcode also get a test sign-in (Supabase anonymous sign-in), because UI tests can't complete Apple's sheet and Apple's server failed the simulator's sign-in. Founder: "Yeah, let's go with two." Locks: on in the staging Supabase project only; the button only in Debug builds; our API refuses anonymous users unless `ALLOW_TEST_SIGN_IN=true` and `APP_ENV=local` (the Mac only, never Railway).
- **S3. Production backups.** (a) Supabase Pro for production (daily backups, kept 7 days), free for staging, plus a weekly dump used for the restore rehearsal. The dump runs as a Railway cron service and is kept in a private R2 bucket (`plan.md`, P2). **Changed 2026-12-02:** production starts on Supabase's free plan, as a second free project beside staging, and moves to Pro before anyone but the founder uses it (phase 4's testers). It lives in its own organisation, because Supabase bills Pro per organisation and staging stays free. Until then our own dump runs **daily** (the free plan has no automatic backups). Founder: "Why do I have to pay?", then "yes, take the cheaper path".
- **S4. When production updates.** (a), with two apps: every merge deploys to staging and uploads "Nudge Staging"; production and the real app move only when the founder promotes. Founder: "let's do two apps so that it's just less confusing and we can still see the real one."
- **S5. Tools.** pnpm, XcodeGen, and plain `xcodebuild` with the App Store Connect API key for the upload; no fastlane.
- **S6. API address.** Railway's default addresses until phase 4. Founder: "The address can use the default railway addresses, sure."
