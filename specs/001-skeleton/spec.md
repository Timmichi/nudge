# 001 Skeleton (phase 1)

Status: DRAFT for the founder's review. Nothing is set up until it is approved. Questions S1 to S6 are open; nothing below picks an answer for them.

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
4. **iOS skeleton** in `apps/ios`: Swift 6, SwiftUI, iOS 26, bundle ID per S1. One screen: Sign in with Apple, then an empty page that shows the id `GET /v1/me` returned. The Swift client is generated from the OpenAPI file; nothing is hand-written against the API.
5. **CI on every PR** (GitHub Actions): backend typecheck, lint, unit tests, integration tests against a throwaway Postgres, dependency audit; iOS build and unit tests; the generated Swift client is up to date; the 400-line warning; the 200 KB image check.
6. **Staging and production.** Two Railway projects and two Supabase projects, each with its own secrets. Deploys run migrations first, then the API, then wait for `/health/ready`. Promotion from staging to production per S4.
7. **TestFlight from CI.** A merge to `main` (or a tag, per S4) builds, signs and uploads to TestFlight with an App Store Connect API key kept in GitHub secrets. Build numbers come from CI.
8. **Sentry and uptime.** Sentry in the app and the API, one project each, with release names from the git commit. One external uptime check on production `/health`. A staged error proves each: a debug button in a non-App Store build, and a staging-only route the production build does not register.
9. **Backups and rollback, rehearsed.** Backups per S3. Restore once into staging, rehearse both rollbacks, and write each as numbered steps in `RUNBOOK.md` at the repo root. Migrations stay backward compatible for one release (add first, remove later), so rolling the API back never needs a database rollback.
10. **CLAUDE.md** fills in its "Run and test" lines with the real commands.

## Not in it

User and friend tables, onboarding, account deletion and the ownership tests (all F1). Any screen beyond sign-in and the empty page. NudgeUI components and `design/tokens.json` (the first feature that draws a screen). AI calls, push notifications and jobs that do anything.

## What only the founder can do

Make the accounts, keys and settings below, and type every secret into GitHub or Railway yourself. Never paste one into chat or a file. Apple: the bundle ID's Sign in with Apple capability, an APNs key (stored now, used in F10), an App Store Connect API key for CI. Supabase: a staging and a production project, Sign in with Apple turned on in each. Railway: a staging and a production project for the new API, separate from the old app's. Sentry: an iOS and a backend project. GitHub: branch protection and secret scanning on `Timmichi/nudge`.

## Open questions

- **S1. Bundle ID while the old app still runs.** Spec section 12 keeps `so.trynudge.app`, and the old app keeps running until phase 3 ends. Do new builds go to the same App Store record (new builds would replace the old app on every tester's phone that has it), or to a separate bundle ID such as `so.trynudge.app.next` until the switch?
- **S2. How the phone signs in.** (a) The phone asks Supabase Auth directly for sign-in only (its Swift SDK handles the Apple token and keeps the session fresh), then calls only our API with that session. (b) The phone sends the Apple token to our API, which talks to Supabase. Q3 says our API is the only thing the phone talks to; (a) bends that for sign-in only.
- **S3. Production backups.** Supabase's free plan has no automatic backups; Pro has daily backups kept 7 days (about $25 a month at the last check; confirm the current price). (a) Pro for production, free for staging, plus a weekly dump used for the restore rehearsal. (b) Free for both, with our own nightly dump to private storage.
- **S4. When production updates.** (a) Every merge to `main` deploys to staging and uploads a TestFlight build; production moves only when the founder promotes it. (b) Every merge goes to both.
- **S5. Tools.** pnpm for the backend; XcodeGen for the iOS project file (the old app and the motion prototype use it); fastlane or plain `xcodebuild` plus the App Store Connect API for the TestFlight upload.
- **S6. API address.** Railway's default addresses until testers (phase 4), or an `api.` subdomain of the existing domain now?
