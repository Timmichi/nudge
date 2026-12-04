# 001 Skeleton: tasks

Status: DRAFT for the founder's review. Each task is one visible behaviour, about 15 to 30 minutes of work, and one small PR. Tasks are stacked with `gh stack` when one is built before the last is merged. **F** marks a step only the founder can do. "Waits on" names the setup from the list at the bottom.

## 1. Repo guardrails (before any code)

- [x] **1. The hook and settings.** Add `.claude/settings.json` and `.claude/hooks/guard.sh` (see plan, Guardrails), plus `scripts/test-guard.sh`.
  - Shows: `scripts/test-guard.sh` lists every blocked command as refused and every allowed one as passed.
  - Waits on: L1.
- [x] **2. CI: `secrets` and `guard`.** A pinned gitleaks scan of the full history, and the hook's tests, on every PR and on `main`.
  - Shows: both checks are green on the PR.
- [x] **3. F: branch protection and secret scanning.**
  - Shows: a direct push to `main` is refused, and `secrets` and `guard` are required checks.
  - Waits on: G1.

## 2. API skeleton

- [x] **4. `GET /health`.** The pnpm workspace, `apps/api` (TypeScript strict, Fastify, ESLint, Vitest), `src/modules/`, and `src/rules/` with `pnpm test:rules`.
  - Shows: `curl localhost:<port>/health` answers `{"status":"ok"}`, and the tests pass.
  - Waits on: L2.
- [x] **5. The OpenAPI file.** Zod schemas on the routes, `pnpm openapi` writing `openapi.json`, and `pnpm openapi:check` failing when the file is stale.
  - Shows: the committed `openapi.json` describes `/health`.
- [x] **6. `GET /v1/me`.** Supabase token checking with `jose`, tested with keys made in the test.
  - Shows: tests prove a valid token gets its id back, and a missing, expired, wrong-issuer or wrong-key token gets 401.

## 3. Database

- [x] **7. Prisma and the baseline migration**, with `docker-compose.yml` for `nudge_test`.
  - Shows: `prisma migrate deploy` applies `0001_baseline` to the local test database.
  - Waits on: L3.
- [x] **8. The `_test` guard.**
  - Shows: a test proves the suite refuses to connect to a database named `nudge`, and runs against `nudge_test`.
- [x] **9. `GET /health/ready`.**
  - Shows: it answers 200 with the database up and migrated. It answers 503 with `database_unreachable` when the database is down, and `migrations_pending` before migrating.
- [x] **10. pg-boss starts with the server**, with no jobs.
  - Shows: `/health/ready` reports pg-boss started, and an integration test proves its schema exists.
- [x] **11. The agent's staging user.** Add `ops/staging/agent-role.sql`. **F** runs it on staging and sets the password.
  - Shows: as `nudge_agent`, a read on staging works and `CREATE TABLE` is refused. There's no such role on production.
  - Waits on: S1, and task 21b: **F** runs the script after the first staging deploy, which creates Prisma's migration-history table the script locks down.

## 4. iOS skeleton

- [x] **12. The Xcode project.** `project.yml` with the Debug, Staging and Production configurations and their `.xcconfig` files, and a placeholder sign-in screen.
  - Shows: "Nudge Staging" runs in the simulator (screenshot in the PR).
  - Waits on: L2 (nothing else; the bundle IDs are decided).
- [x] **13. The generated Swift client.** Add `scripts/gen-swift-client.sh`, `apps/ios/Generated/` and the token middleware.
  - Shows: a unit test decodes `/health` through the generated client with a stub transport.
- [x] **14. Sign in with Apple through Supabase.**
  - Shows: on the founder's iPhone (Apple's server failed the simulator's sign-in), signing in lands on the empty page with the Supabase user id, and it stays signed in after reopening (screenshots). A reinstall starts signed out (unit test).
  - Waits on: A1, S1.
- [x] **14b. The test sign-in.** A "Test sign-in" button in Debug builds only (`signInAnonymously()`); the API refuses anonymous tokens unless `ALLOW_TEST_SIGN_IN=true` and `APP_ENV=local` (the Mac only); the `ios` job checks the Staging and Production builds have no such button.
  - Shows: in the simulator, "Test sign-in" lands on the empty page with a new staging user id (screenshot). API tests: an anonymous token gets 401 without the setting, 200 with it on the Mac (`APP_ENV=local`), and 401 with it anywhere else, including with no `APP_ENV`.
  - Waits on: S1b, and tasks 6, 14 and 18 (all built).
- [x] **15. The empty page asks the API who you are.**
  - Shows: the page shows the id returned by `GET /v1/me` from a local API pointed at staging Supabase (simulator screenshot, signed in with the test sign-in).
  - Waits on: S1, 14b.

## 5. CI on every PR

- [x] **16. `api` job**: typecheck, lint, unit tests, audit, `openapi:check`.
  - Shows: green on its PR. **F** adds it to required checks.
- [x] **17. `api-integration` job** with a Postgres service container.
  - Shows: green on its PR. **F** adds it to required checks.
- [x] **18. `ios` job** on GitHub's hosted macOS runner: XcodeGen, build, unit tests, and the Swift client regenerated and unchanged.
  - Shows: green, and it logs Xcode 27. If the image has no Xcode 27, I stop and ask you. **F** adds it to required checks.
- [x] **18b. Swift format and warnings** (added 2026-12-02). `swift format lint --strict` in the `ios` job with the rules in `apps/ios/.swift-format`; compiler warnings fail the build.
  - Shows: a planted force unwrap and a planted unused value each fail the `ios` job.
- [x] **18c. API breaking-change report** (added 2026-12-02). oasdiff compares the PR's `apps/api/openapi.json` with the base branch's and writes breaking changes to the job summary. Not a required check until launch.
  - Shows: a test PR that removes a response field lists it as breaking; the job stays green.
- [x] **19. `images` and `size` jobs.**
  - Shows: a test PR with a 300 KB image fails. A test PR with 500 hand-written lines fails, and passes only once the founder adds the `size-exception` label (since 2026-12-02 the label alone; no written reason). **F** adds `images` and `size` to required checks.

## 6. Staging and production

- [x] **20. The API's Dockerfile.**
  - Shows: `docker build` and `docker run` against `nudge_test` answer `/health/ready` with 200.
- [x] **21. Every merge builds the API image once** (`deploy-staging.yml`, its `image` job). The image goes to `ghcr.io/timmichi/nudge-api`, tagged with the commit SHA, with a signed build attestation.
  - Shows: after a merge, the image for that SHA is in the registry and its attestation verifies. **F** then makes the package public (G3).
  - Waits on: G2, and task 14b (anonymous sign-ins are already on in staging's Supabase, so the API that refuses them must be in the image before anything deploys).
- [x] **21b. Every merge deploys that image to staging** (the `api` job). The deploy sets the Railway service's settings (image by digest, pre-deploy command, health check path) through Railway's API.
  - Shows: staging runs that SHA's digest, `/health/ready` answers 200 and `/v1/me` answers 401 with no token. A manual run with an older SHA redeploys its image.
  - Waits on: S1, R1, G3.
- [x] **22. Every merge uploads Nudge Staging.** Add `scripts/ios-archive.sh` and the upload step (manual signing, plan.md "TestFlight").
  - Shows: a new build appears in TestFlight under Nudge Staging, numbered by CI, and it signs in on your iPhone and shows your id. The upload refuses a build that contains the test sign-in (`test-sign-in-button`), after proving the search finds it in a `DEBUG`-forced optimised build, or that lacks the Sign in with Apple entitlement; the PR check that built three extra copies for the test sign-in is removed.
  - Waits on: A1, A2, A3, G2.
- [x] **23. Promote deploys the API to production** (`promote.yml`): the image staging ran for that SHA, by digest, never rebuilt. The production project ref goes into the hook.
  - Shows: the run waits for your approval, then production runs the same digest as staging (both in the run log) and `/health/ready` answers 200. The hook refuses a command naming the production ref.
  - Waits on: S2, R2 (with `PRODUCTION_URL`), G2, A5 (since task 24, Promote checks the app's values first).
- [x] **24. Promote uploads the real app.**
  - Shows: exit 1. The real app installs from TestFlight on your iPhone, signs in, and shows your id from production. Like task 22's upload, it refuses a build that contains the test sign-in, after the same proof the search works, or that lacks the Sign in with Apple entitlement.
  - Waits on: A1, A2, A3, S2, A4, A5.

## 7. Sentry and uptime

- [x] **25. Sentry in the API**, and staging's `POST /debug/error`.
  - Shows: the staged error is in Sentry with the release SHA. A test proves production doesn't register the route.
  - Waits on: E1.
- [ ] **26. Sentry in the app**, the Staging-only "Send test error" button, and the dSYM upload.
  - Shows: exit 2. The staged error from Nudge Staging is in Sentry with a readable stack trace, and the real app has no button.
  - Waits on: E1.
- [x] **27. F: the Sentry uptime monitor** on production `/health/ready`.
  - Shows: the check is green, and it alerts when pointed at a bad path once.
  - Waits on: E1.

## 8. Backups and rollback

- [x] **28. The encrypted dump** (daily while production is on the free plan): a Railway cron service in production writing to a private R2 bucket.
  - Shows: one `BACKUP_OK` line, and the object is in the bucket.
  - Waits on: B1, S2.
- [x] **29. F: the restore rehearsal.** I write the steps in `RUNBOOK.md`, and you run them, because the private key is yours.
  - Shows: exit 3. Staging's `/health/ready` answers 200 on restored data, and the date is written in the runbook.
- [ ] **30. The rollback rehearsal.** Steps written; the rehearsal itself is deferred and runs before anyone other than the founder installs a TestFlight build, or before the App Store launch, whichever comes first (plan.md, "Backups and rollback"). Production's API goes back to the previous SHA through Promote, and staging's through a manual run of `deploy-staging.yml` with that SHA (it redeploys the existing image, no rebuild). The app goes back to the previous TestFlight build. Both are written as numbered steps in `RUNBOOK.md`.
  - Shows: exit 4. Production runs the older SHA, then the newer one again, and your phone runs the older build.

## 9. Retire the old app (after task 24)

- [x] **31. One last backup of the old database, then shut the old app down.**
  - First I check where the landing site runs, so it stays up.
  - **F** runs the old `db-backup` job once and checks for a `BACKUP_OK` line.
  - **F** stops the old API and database services in the old Railway project.
  - With your OK at that moment, I archive `Timmichi/nudge-ai` with `gh repo archive`. Otherwise you do it.
  - Nudge's `so.trynudge.app` App Store record (made in task 24) is never deleted.
  - Shows: `api.trynudge.so` no longer answers, the landing site still loads, the newest old backup is in R2, and the repo shows as archived.
  - Waits on: 24.

## 10. Closing

- [x] **32. `CLAUDE.md` "Run and test"** lines filled in with the real commands.
  - Shows: each command works from a clean checkout.

## Setup only the founder can do, and what waits on it

Type every secret into GitHub, Railway or the service's own page yourself. Never paste one into chat or a file.

| Id | Setup | Blocks |
|---|---|---|
| L1 | On your Mac: `brew install gitleaks`, and `gh extension install github/gh-stack` | 1 |
| L2 | On your Mac: Node 22 (you have 20.11 now), and pnpm through Corepack | 4 |
| L3 | On your Mac: Docker Desktop running (local test database) | 7 |
| G1 | GitHub: branch protection on `main`, secret scanning with push protection | 3 |
| G2 | GitHub: environments `staging` and `production`, with you as `production`'s required reviewer | 21 to 24 |
| A1 | Apple: Sign in with Apple and push on the App IDs `so.trynudge.app` and `so.trynudge.app.staging`; the App Store Connect record "Nudge Staging"; an APNs key, stored for F10. (Done 2026-12-02. The old app was never uploaded, so it has no record; Nudge's record is made in task 24.) | 14, 22, 24 |
| A2 | Apple: an App Store Connect API key (App Manager), into both GitHub environments | 22, 24 |
| A3 | Apple: one Apple Distribution certificate (Xcode → Settings → Accounts → Manage Certificates → + → Apple Distribution, exported as a `.p12` with a password) and App Store provisioning profiles for `so.trynudge.app.staging` and `so.trynudge.app`. Into both GitHub environments: `DIST_CERT_P12` (base64) and `DIST_CERT_PASSWORD`; into `staging`: `PROFILE_STAGING`; into `production`: `PROFILE_PRODUCTION` (base64). Renewed yearly | 22, 24 |
| A4 | Apple: the App Store Connect record "Nudge" on `so.trynudge.app` | 24 |
| A5 | GitHub `production`: the variables `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` (production's Supabase project, Project Settings → API; both public by design). Promote checks them before it deploys anything, so every Promote needs them | 23, 24 |
| S1 | Supabase staging project (free): Apple provider on, client ID = the staging bundle ID; asymmetric JWT keys on | 11, 14, 15, 21b |
| S1b | Supabase staging only: Authentication → Sign In / Providers → "Allow anonymous sign-ins" on. Never in production. Also turn the Email provider off (on by default; Nudge signs in only with Apple, and an email account made with the public key would pass our API's token check). | 14b |
| S2 | Supabase production project (free plan, in its own new organisation so only it is upgraded later): the same, with the real bundle ID; "Allow anonymous sign-ins" stays off, and the Email provider is turned off | 23, 24, 28 |
| S2b | Before phase 4's testers use production: upgrade production's organisation to Pro ($25 a month) in Supabase billing; then the dump's schedule goes back to weekly (one setting, task 28) | phase 4 |
| R1 | Railway staging project (separate from the old app's) with its service's source set to a Docker image, its variables, and a project token in GitHub `staging` | 21b |
| R2 | Railway production project with its service's source set to a Docker image, its variables, and a project token in GitHub `production`; the service's public address (`https://…up.railway.app`) as the variable `PRODUCTION_URL` in GitHub `production` | 23 |
| G3 | GitHub: make the `nudge-api` package public (Package settings → Change visibility), once task 21 has published the first image | 21b, 23 |
| E1 | Sentry: an iOS and a backend project; DSNs into Railway and GitHub variables; an auth token into both GitHub environments | 25, 26 |
| B1 | Backups: a new private R2 bucket in your Cloudflare account, with a key for that bucket only; your `age` public key, in Railway production | 28 |

Tasks 1, 2, 4 to 10, 16, 17, 19 and 20 need no accounts, so they can start right after this plan is approved and L1 to L3 are done. Tasks 12, 13 and 18 can start too.
