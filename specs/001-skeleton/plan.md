# 001 Skeleton: plan

Status: DRAFT for the founder's review. This plan follows `spec.md` and S1 to S6 as answered on 2026-12-01. P1 to P3 at the bottom were answered on 2026-12-01. Every version number and command flag is checked against the tool's own docs when its task is built, never guessed.

## Repo layout

```
.claude/settings.json      layer 2 and 3: denied reads, no bypass mode, the hook
.claude/hooks/guard.sh     the pre-tool hook (spec section 9, layer 3)
.github/workflows/         ci.yml, secrets.yml, deploy-staging.yml, testflight-staging.yml, promote.yml
apps/api/                  Fastify API, Prisma, Dockerfile
apps/ios/                  XcodeGen project.yml, the app, Config/*.xcconfig, Generated/ (the Swift client)
scripts/                   gen-swift-client.sh, pr-size.sh, image-size.sh, ios-archive.sh, test-guard.sh
ops/                       staging agent role SQL; the dump job (Railway cron, P2)
RUNBOOK.md                 deploy, promote, restore, roll back
docker-compose.yml         local Postgres: `nudge_test` for tests, `nudge_local` for `pnpm dev`
```

A pnpm workspace sits at the root (`pnpm-workspace.yaml`, `packageManager` pinned, `.nvmrc` = 22). Its one package is `apps/api`.

## Guardrails (task 1, before any code)

- **The hook.** `.claude/hooks/guard.sh` is a PreToolUse hook on Bash. It reads the command from the hook's JSON on stdin and exits 2 with a reason to block it. It blocks:
  - `git push` with `--force`, `-f`, `--force-with-lease` or a `+` refspec;
  - any push whose target is `main`, including a bare `git push` while `main` is checked out;
  - `prisma migrate reset` and `prisma db push --force-reset`;
  - `DROP` or `TRUNCATE` unless the command names a database ending in `_test`;
  - any command naming production: the variable name `PRODUCTION_DATABASE_URL`, or the production Supabase project ref. The ref isn't a secret, and it's added in task 23 once the project exists.

  `scripts/test-guard.sh` feeds it a list of commands that must be blocked and commands that must pass, and runs in CI.
- **Settings (layer 2).** Reads of `.env` and `.env.*` are denied, and bypass-permissions mode is turned off in `.claude/settings.json`. I'll check the exact setting names against Claude Code's docs in task 1.
- **Secret scanning.** GitHub secret scanning with push protection is on, which is free on a public repo. Two checks run alongside it:
  - **Before commit:** the hook runs `gitleaks` on the staged files before any `git commit` the agent makes. If `gitleaks` isn't installed, the commit is blocked.
  - **In CI:** a `secrets` job runs `gitleaks` over the full history. The release is pinned, and its download is checked against a sha256, the same pattern the old app uses for XcodeGen.
- **Branch protection on `main`.** The founder turns on: pull request required, no force push, no deletion. Each CI job is added to the required checks as soon as it exists (tasks.md says when).
- **CI security, because the repo is public.**
  - PR workflows use `pull_request`, never `pull_request_target`, with `permissions: contents: read`.
  - Deploy and upload jobs run only on push to `main` or a manual run, inside GitHub environments: `staging`, and `production` with the founder as the required reviewer. Fork PRs never see a secret.
  - Third-party actions are pinned to a commit SHA.
  - No self-hosted runner. A fork PR could run code on that machine. The old app's Mac runner stays with the old app.

## API (`apps/api`)

- **The pieces.**
  - Fastify with `fastify-type-provider-zod`, so each route's Zod schema both validates and types it.
  - `@fastify/swagger` builds the OpenAPI document from those schemas. `pnpm openapi` writes `apps/api/openapi.json`, which is committed and is the contract.
  - Code lives in `src/modules/<domain>/` and `src/rules/`. `pnpm test:rules` runs the rules tests; it passes with no tests until F1 adds some.
- **`GET /health`** answers `{ "status": "ok", "commit": "<sha>" }` while the process is up. `commit` is the commit the image was built from (`RELEASE`, which the Dockerfile sets from `GIT_SHA`; `unknown` in a local run), the same value Sentry reports as the release. Nothing else is added: it is public.
- **`GET /health/ready`** answers 200 when the database answers `SELECT 1`, every migration folder shipped in the image is finished in `_prisma_migrations`, and pg-boss has started. Otherwise it answers 503 with the names of what's missing, the same shape as the old app.
- **`GET /v1/me`** takes `Authorization: Bearer <Supabase access token>`. Verification:
  - The token is checked with `jose` against the project's public keys at `<SUPABASE_URL>/auth/v1/.well-known/jwks.json`.
  - The issuer must be `<SUPABASE_URL>/auth/v1`, the audience `authenticated`, and the token not expired.
  - On success it answers `{ "id": <sub> }`. Otherwise it answers 401 and says nothing more.
  - The API needs no Supabase secret. This depends on asymmetric signing keys, which I'll confirm are on in each project at setup.
  - Tests sign tokens with a key made in the test, and serve the key set locally. No network is used.
- **A staged error route** is registered only when `APP_ENV=staging` (task 25). A test proves production doesn't register it.
- **Release name.** The image carries the commit SHA as the `RELEASE` variable (a build argument, see "Build once"); the API reads it at boot for Sentry's release.

## Database

- **Hosting.** Postgres is Supabase's (Q3 A): staging on the free plan; production on the free plan in its own organisation until before phase 4's testers, then Pro.
- **Connections.** The API, migrations and pg-boss all connect through Supabase's session-mode pooler, which works over IPv4 from Railway. The transaction-mode pooler isn't used because pg-boss needs session features. I'll confirm the address form when staging exists.
- **Prisma.**
  - The schema has no models.
  - One hand-written baseline migration (`0001_baseline`, a comment only) runs the migrate-then-deploy path end to end from day one.
  - If the current Prisma major needs a driver adapter, it uses `@prisma/adapter-pg`. I'll check this in task 7.
- **pg-boss** starts with the server against the same database and has no jobs.
- **The test guard.**
  - `test/db.ts` throws before connecting unless the database name in `DATABASE_URL` ends in `_test`, and a test proves it refuses `nudge`.
  - Locally that database is `nudge_test` in `docker-compose.yml`. In CI it's a Postgres service container.
  - The Postgres major matches staging's.
- **The agent's database user** exists on staging only.
  - `ops/staging/agent-role.sql` creates `nudge_agent`. It can read and write the app's tables, has no DDL and no access to the `auth` schema, and the file holds no password.
  - The founder runs it in staging's SQL editor and sets the password there.
  - The agent gets its address only as `STAGING_AGENT_DATABASE_URL` in the shell the founder starts it from, never from a file.
  - The production project never has this role.

## iOS (`apps/ios`)

- **Project.** `project.yml` (XcodeGen, version pinned) defines one app target and a unit test target, with three build configurations:

| Configuration | Used for | Bundle ID | Home-screen name | Backend |
|---|---|---|---|---|
| Debug | simulator and Xcode runs | `so.trynudge.app.staging` | Nudge Staging | the API on the Mac (`pnpm dev`), with staging's Supabase |
| Staging | TestFlight on every merge, and Xcode runs with the "Nudge Staging (staging server)" scheme | `so.trynudge.app.staging` | Nudge Staging | staging |
| Production | TestFlight on promote | `so.trynudge.app` | Nudge | production |

- **Configuration values.** Each configuration's `Config/<name>.xcconfig` sets the bundle ID, the display name, `API_BASE_URL`, `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`, and they reach the code through Info.plist.
  - Staging values are committed. The publishable key is public by design, and these are staging only.
  - Production values are never committed. Promote's `app` job writes the gitignored `Config/Production.values.xcconfig` with `scripts/write-production-values.sh`, from the `production` environment's variables: `PRODUCTION_URL` (the API), `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` (production's Supabase project; public by design, like staging's) and `SENTRY_DSN_IOS`. It refuses a missing or malformed value; the `api` job runs the same check, writing to a temp file, before production is touched, so a missing value stops the run before the API goes live. And `scripts/ios-archive.sh production` refuses an app whose API or Supabase values are empty, so the real app never ships pointing nowhere.
  - Debug calls the Mac by its Bonjour name (`<name>.local:3000`), which `pnpm dev` writes to the gitignored `Config/Local.xcconfig`, so an iPhone on the same Wi-Fi reaches it too (task 32). Without that file it's `localhost`, which only the simulator reaches. The API already listens on every interface; `NSAllowsLocalNetworking` lets plain http reach `.local` names and local addresses only.
  - Over plain http, only a test user's token is sent (decided 2026-12-03, from CodeRabbit on #54). Anyone on the same Wi-Fi can read plain http, and a real Sign in with Apple session's token would let them act as that staging account until it expires (up to an hour). So the token middleware attaches a real session's token only when the API address is https; a test user's token (Supabase marks the session anonymous) goes over http too, since every deployed server refuses it. Without a token, the Mac's server answers 401 and the page says "The server doesn't accept this sign-in." (the app stays signed in): on the phone against the Mac, use Test sign-in.
- **The Swift client.**
  - `scripts/gen-swift-client.sh` runs Apple's `swift-openapi-generator` at a pinned version on `apps/api/openapi.json`, writing `apps/ios/Generated/`. That folder is committed.
  - The app uses `swift-openapi-runtime` and `swift-openapi-urlsession`.
  - A middleware adds the Supabase access token to every call.
- **Sign-in (S2 a).**
  - Sign in with Apple uses a SHA-256 nonce, then the Supabase Swift SDK (Auth only) calls `signInWithIdToken`. The SDK keeps the session in the Keychain and refreshes it.
  - The empty page calls `GET /v1/me` through the generated client and shows the id.
  - **Test sign-in (decided 2026-12-02).** Automated UI tests can't complete Apple's sheet, and on 2026-12-02 Apple's sign-in server failed the simulator's password step while the same sign-in worked on an iPhone. So builds run from Xcode also show a "Test sign-in" button. It calls the SDK's `signInAnonymously()`, which makes a throwaway staging user with no name or email, and it works only against the API running on the Mac (Debug builds point there). Locks:
    - Supabase: "Allow anonymous sign-ins" is on in the staging project and stays off in production. Staging's URL and key are public, so anyone can make an anonymous staging user; the next lock makes such a user useless outside the Mac.
    - Our API: a test user's token (Supabase marks it `is_anonymous: true`, sign-in method `anonymous`; anything but an explicit `is_anonymous: false` counts) gets 401 unless both `ALLOW_TEST_SIGN_IN=true` and `APP_ENV=local` are set, which happens only on the Mac, never on Railway. Any other `APP_ENV`, or none, means no, so the flag copied to a deploy does nothing. The server logs a warning at startup whenever test users are allowed. Tests prove each case.
    - The app: the button is inside `#if DEBUG`, so it's only in the Debug configuration (Xcode runs). Staging and Production are release-type configurations and never get the `DEBUG` flag; a button meant for Staging builds (such as task 26's "Send test error") uses its own flag. The `ios` CI job builds the Staging and Production configurations and fails if either app contains the button's identifier (`test-sign-in-button`, long enough to survive optimisation); it first builds Staging with `DEBUG` forced on and checks that the identifier is found, so the search is proven on an optimised build.
      From task 22 (decided 2026-12-02), this check moves to the TestFlight upload: the upload step searches the build it's about to upload (Nudge Staging in task 22, the real Nudge in task 24) and refuses to upload if the identifier is there, after first proving the search finds it in an optimised build with `DEBUG` forced on. The three extra builds then leave the PR checks, which saves about 6 minutes per PR; a leak is caught at upload, after merge, and still never reaches a phone.
    - Supabase's Email provider is turned off in both projects (it's on by default). Nudge signs in only with Apple, and an email account anyone could make with the public key would otherwise pass our API's token check.
    - Anonymous users left in staging are harmless (no data, no access to the deployed API) and can be deleted in the dashboard.
  - There's nothing else: no sign-out and no styling beyond system defaults, because NudgeUI comes later. Deleting the app signs out: task 14 clears a session left in the Keychain on the first launch after installing.

## Environments and deploys

| | Staging | Production |
|---|---|---|
| Railway | its own project, service `api` | its own project, service `api` |
| Supabase | free plan, Apple client ID = the staging bundle ID | free plan in its own organisation until before phase 4's testers, then Pro; Apple client ID = the real bundle ID |
| App | Nudge Staging | Nudge |
| Updates when | every merge to `main` | the founder approves the Promote run |

- **Build once, ship the same image (decided 2026-12-02).** CI builds the API image from `apps/api/Dockerfile` once per merge, pushes it to GitHub's container registry as `ghcr.io/timmichi/nudge-api`, tagged with the commit SHA, and deploys by the image's digest (its fingerprint). Staging and production run the byte-for-byte same image; Railway never builds.
  - **The image knows its commit.** CI passes the SHA as a build argument; the image carries it as the `org.opencontainers.image.revision` label and as the `RELEASE` variable the API reads (Sentry's release, task 25).
  - **Only main's deploy writes images, and Promote checks that.** Only `deploy-staging.yml`'s `image` job, run on `main`, pushes packages: CI's last job calls it (a reusable workflow) once CI's checks have passed on a push to `main`, and the job scans the repository for secrets (gitleaks, as `secrets.yml` does) before building, so a leaked key is never baked into an image. It runs on exactly the merged commit and its signed record names that commit. The image is pushed by digest, signed, and only then tagged with the SHA, so a failed signature never leaves a tag behind; a reused tag must carry this workflow's attestation for that exact commit. It never overwrites a SHA's tag that already exists, and it signs a build attestation (`actions/attest-build-provenance`) only for an image it built itself. A tag that already exists is reused only if it carries that workflow's attestation; otherwise the run stops for a person to look. Promote deploys a digest only after `gh attestation verify` confirms it was built by that workflow from `main`.
  - **One deploy at a time.** The staging deploy runs in one concurrency group: one deploy at a time, and every waiting deploy is kept in the queue (`queue: max`). GitHub's default keeps only one waiting run and cancels the one it replaces, which could drop a newer merge for an older one that arrived later. Images are built per commit and never cancelled. A run started by a merge deploys unless staging already runs a newer commit (its latest successful staging deployment record is ahead of this one), so an older run finishing last never replaces a newer one, and a merge whose newer neighbour failed its checks still reaches staging. If a newer commit's record never got its result (its run died before writing it), staging may run that commit, so the run stops and says to check Railway. A run started by hand with a SHA (a rollback) skips that check and can only be started from `main`. If a deploy fails after the service's settings were changed, the previous settings are put back, so nothing later (a variable edit in Railway, say) redeploys the failed image. A deployment the run leaves pending (at the time limit, when Railway's API fails or wants an approval, or when the run is cancelled) is cancelled in Railway first (a slow migration could otherwise finish and go live after the run reported failure); if it went live anyway, the deploy counts as done, and if it can't be confirmed stopped, or the request that starts it got no answer, the settings stay, the run says to look in Railway, and its deployment record is left unfinished (so the rule above stops older commits until a person checks).
  - **Migrations stay safe for the code still running.** A deploy applies its migrations while the previous image still serves, and a skipped merge, or a Promote that jumps several merges, means that previous image can be more than one commit behind. So a migration only adds (tables, nullable or defaulted columns). Removing or changing something ships only when no code that might run still uses it: not production's current release, not the release a rollback would go back to, and not the image staging runs ("expand, then contract"). In practice a removal ships at least two releases after the last code that used it, and never while staging is rolled back. This also covers a deploy whose migration succeeds but whose new code fails its readiness check: the previous release keeps serving, and rolling back past it still finds what it needs. Squawk (F1) checks the risky cases.
  - **The package is public** (the repo is public and the image holds no secrets), so Railway pulls it without a token: setup step G3, after the first image exists.
- **The Railway service.** Each service's source is that Docker image, not the repo. Every deploy sets the service's settings itself through Railway's API (`scripts/railway-deploy.sh`, task 21b; changed 2026-12-02 from "the settings live on Railway and `RUNBOOK.md` lists them"), so they're written in the repo and can't drift from what someone clicked (the old app found Railway no longer applies `railway.json`):
  - the source image, by digest;
  - pre-deploy command `node_modules/.bin/prisma migrate deploy`, so a failed migration stops the deploy and the old version keeps serving;
  - health check path `/health/ready`.
  The script reads the settings back and stops if Railway didn't apply them. Only the variables live on Railway: `APP_ENV`, `DATABASE_URL`, `SUPABASE_URL`, `PORT` and `SENTRY_DSN`, which the founder types in. `ALLOW_TEST_SIGN_IN` is never set on Railway.
- **`deploy-staging.yml`** runs on push to `main` once CI's server checks (`guard`, `api`, `api-integration`) have passed (CI's `publish-image` job calls it), in two jobs: `image` builds, pushes and attests the API image; `api` (GitHub environment `staging`) deploys that digest to staging using staging's project token and waits for `/health/ready`. It doesn't wait for the `ios` job, whose Mac can take an hour to free up. **`testflight-staging.yml`** uploads Nudge Staging: CI's `publish-app` job calls it once both the staging API deploy and the `ios` job have passed, so the app never reaches TestFlight before the staging API it calls, and a failed TestFlight upload never hides a successful API deploy (decided 2026-12-20). Run by hand with a SHA, it builds nothing: it deploys the image already recorded for that SHA, after verifying its attestation (staging's rollback). The `api` job writes GitHub's deployment record for `staging` itself (`scripts/deployment-record.sh`), naming the commit and the image digest it actually deployed (records and their statuses are read newest first by id, never by time: a deploy that fails fast posts `in_progress` and `failure` in the same second, and ordering by time once read such a record as unfinished): a run started by hand always runs on `main`'s newest commit, so the automatic record would name that commit, not the one rolled back to, and Promote's default would be wrong.
- **`promote.yml`** is a manual run that takes a commit SHA, which defaults to the SHA of staging's latest successful `api` deploy (GitHub's deployment record for the `staging` environment: what staging runs now). It refuses a SHA whose image never deployed successfully to staging, or whose CI `ios` job hasn't passed (staging deploys without waiting for it, decided 2026-12-20), and with no SHA given it stops while staging's newest deploy has no result (staging may be running that one). It also stops while production's newest deploy has no result (an interrupted Promote may still go live), until a person has checked Railway and ticks the run's "I checked Railway" box. It checks again in the `api` job once that run's turn comes, and the box covers only the record that was newest when the run started (`scripts/production-settled.sh`). It takes the image digest staging ran for that SHA from staging's record (it never rebuilds), verifies its attestation, waits for the founder's approval on the `production` environment, deploys that digest to production with the same deploy script, writes production's own deployment record (the commit and digest), checks `/health/ready` from outside at the `production` environment's `PRODUCTION_URL` variable, then builds and uploads the real app from the same SHA (task 24): the `app` job, on a macOS runner, starts only after the `api` job succeeded, so the app never reaches phones before the production API it calls. It also names the `production` environment for its secrets, so the run asks for the founder's approval a second time, for the app, once the API is live; declining it leaves production's API promoted and the app as it was. Rolling back is the same run with the previous release's SHA. Rollback is supported one release back, because migrations stay backward compatible for one release; going further back first needs a check that no migration since then dropped or changed something the older code uses.
- **The outside check** (`scripts/check-live.sh`, after every staging deploy and every Promote, at the environment's public address): `/health/ready` answers 200, `/health`'s `commit` is the commit just deployed, and `/v1/me` without a token answers 401. Ready and the right commit are retried together for up to about five minutes, while the old deployment may still answer. A different or missing commit fails the run: the environment's Railway token may belong to another project (staging's token in `production` would make Promote redeploy staging and report production), or the new deployment never took over. The check runs before the deployment record is finished, and a deploy Railway reported as done is recorded as success only when the check passes: when it fails the record says failure, so Promote's default never names a commit that failed the check (its default is the last commit recorded as successful; after a failed check that may not be what staging serves, so check Railway before promoting), and when the run is cancelled during the check the record stays unfinished, like an uncertain deploy. A rollback to an image built before `/health` reported its commit (only possible for the first release after this change) deploys, then fails the check with "no commit" and leaves a failed record: check by hand that `/health/ready` answers 200, and give Promote its SHA by hand until the next successful deploy. Decided 2026-12-03 (founder: option A, from the task 23 review).

## TestFlight

- **Signing (decided 2026-12-02: manual signing).** A CI runner starts empty, so automatic signing would create a new development certificate on every run, and cloud signing needs an Admin-role API key; an unsigned archive also loses the app's entitlements (Sign in with Apple) when exported. So CI signs manually with one Apple Distribution certificate and an App Store provisioning profile per app, kept as GitHub environment secrets. Nothing is created on Apple's side per run, and the API key stays App Manager.
- **Building and uploading.** `scripts/ios-archive.sh staging|production`:
  - imports the certificate into a temporary keychain created and deleted in the job, and installs the environment's profile;
  - first builds the same configuration with `DEBUG` forced on (`NUDGE_EXTRA_CONDITIONS=DEBUG`) and checks that the test sign-in's identifier (`test-sign-in-button`) is found in it, so the search below is proven on an optimised device build;
  - runs `xcodebuild archive` with `CODE_SIGN_STYLE=Manual`, the "Apple Distribution" identity and the profile, and the build number;
  - refuses to upload if the archived app contains `test-sign-in-button`, or if the signed app lacks the Sign in with Apple entitlement (`com.apple.developer.applesignin`);
  - runs `xcodebuild -exportArchive` with method `app-store-connect`, destination `upload`, manual signing and `manageAppVersionAndBuildNumber` off, authenticated with the App Store Connect API key.
- **The secrets.** In each GitHub environment: the API key as `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8`; the certificate as `DIST_CERT_P12` (the `.p12`, base64) and `DIST_CERT_PASSWORD`; and that environment's profile, `PROFILE_STAGING` (`so.trynudge.app.staging`) or `PROFILE_PRODUCTION` (`so.trynudge.app`), base64. CI writes each to a temp file and deletes it after. The certificate and profiles expire after a year and are renewed then (setup step A3).
- **Build numbers** are set by CI as `CURRENT_PROJECT_VERSION`. Nudge Staging has a new record, so its builds count from the workflow's run number. Nudge gets a new App Store Connect record on `so.trynudge.app` in task 24: the old app was only ever installed from Xcode, never uploaded, so it has no record and no builds to stay above. Nudge starts at marketing version `1.0.0` (set for the Production configuration in `project.yml`; Nudge Staging stays `0.1.0`), and its builds count from Promote's run number plus the attempt (`<run>.<attempt>`), so every Promote run and re-run uploads a higher build. Nudge Staging's upload skips only once a newer CI run on `main` has uploaded, or may have (its upload step ran; `scripts/newer-staging-upload.sh`); otherwise it uploads even if `main` has moved on, and the newer run uploads after it, one at a time. ("Only `main`'s newest commit uploads" skipped every run while merges kept coming.) Promote ships the commit it was given, so it never skips because `main` has moved on; it skips only when production no longer runs that commit (`scripts/production-runs.sh`: production's newest record must be a success naming that commit; after a re-run of an older Promote, or a newer deploy that failed or hasn't finished, the app might not match production's API). The app job takes the same queue as the `api` job, so production can't change between that check and the upload.
- **What each build says about itself (2026-12-24).** After an upload, `scripts/testflight-notes.mjs` fills in TestFlight's "What to Test":
  - **What changed** since the last build Apple accepted, from the merged pull requests. A pull request's "What you'll notice in the app" line goes under "What you'll notice"; "Nothing", or a change to tests, docs or tools only, goes under "Behind the scenes" by its title; one with no line goes under "Other changes" by its title.
  - **What is still in progress**, so a build with one Reminders fix doesn't look like finished Reminders: for each part of the app the build changes, the pull requests merged after it and the open ones, drafts included. Work with no pull request yet doesn't show. A fork's pull request never does (the repo is public). The parts come from how the title opens ("Reminders: …"; "Repeating promises: …" counts for both), or else the one the title, branch and files mention most. A change in the build counts for every part its title names, so "Repeats: change a repeating reminder" also shows the open Reminders work.
  - **Where the next one starts.** The last line names the build's commit, and the next note starts there, so a skipped upload or a failed note makes the next list longer, never incomplete.
  - The note stays under 1,800 bytes: Apple allows 4,000, but a developer reported long ones not showing. The complete list is on the GitHub run's page, linked from the note.
  - The build is already uploaded, so a note that fails shows on the run and fails nothing. Staging's runs on Linux while Apple lists the build (20 minutes at most). Promote's is a step of its `app` job, because another job that names `production` would ask for a third approval; it stops after 15 minutes, because the next Promote (perhaps a rollback) waits for it.
- **The CI image.** The repo is public, so CI uses GitHub's hosted macOS runners, which are free here. Task 18 checks the image has Xcode 27 before anything relies on it. If it doesn't, I'll stop and ask you.

## Sentry and uptime

- **The API** uses `@sentry/node`, set up before Fastify and attached to its error handler, with the release from `RELEASE` and the environment from `APP_ENV`. Staging's `POST /debug/error` throws an error tagged as staged.
- **The app** uses `sentry-cocoa` with the DSN per configuration and the release set to the commit SHA. A "Send test error" button is compiled into the Debug and Staging configurations only, never Production. CI uploads dSYMs with `sentry-cli`, using `SENTRY_AUTH_TOKEN` from the environment.
  - **Per build** (Info.plist from `Config/*.xcconfig`): Staging sends to project `nudge-ios` with environment `staging` (its DSN is committed, public by design); Production uses the same project with environment `production`, its DSN written by CI from the `production` environment's `SENTRY_DSN_IOS` variable (task 24); Debug (Xcode runs) sends nothing (an empty DSN), so the button there says Sentry is off. Tests never start Sentry. The release is the commit SHA passed at build time (`NUDGE_RELEASE`, "unknown" locally) and the dist is the build number. No personal data (`sendDefaultPii` stays off) and no tracing. Sentry still records each request's address and status, so no URL may carry personal data (bodies and auth headers are never sent).
  - **The button** is compiled in by its own condition, `NUDGE_TEST_ERROR_BUTTON` (Debug and Staging set it in their `.xcconfig`; never `DEBUG`, which Staging must not get). CI checks the Production build doesn't contain it (and that Staging does), in the same step as the test sign-in.
  - **Comes with the iOS Sentry follow-up, after task 24, for both uploads:** stamping `NUDGE_RELEASE` with the commit SHA and the build number with the run number, and the dSYM upload. Until then every build's release is "unknown" and stack traces aren't symbolicated.
- **Uptime:** one Sentry uptime monitor on production `/health/ready` (P3), so a database that's down or paused alerts too.

## Backups and rollback

- **Production:** until phase 4's testers join, production is on Supabase's free plan, which has no automatic backups, so the encrypted dump (P2) runs **daily**, and dumps are kept 30 days (an R2 lifecycle rule deletes older ones). Moving production's organisation to Pro before then adds Supabase's daily backups (kept 7 days), and the dump can go back to weekly: its schedule is one setting (setup step S2b).
  - The dump job reuses the old app's proven pattern: `pg_dump`, check that `pg_restore` can read it, encrypt with `age` to the founder's public key, upload, read back the size.
  - It prints one `BACKUP_OK` or `BACKUP_FAILED step=… reason=…` line and never prints a secret.
  - It dumps our schemas plus the `auth` schema's data, so accounts survive a total loss.
  - One `pg_dump` covers `public`, `pgboss` and `auth`'s data, so app rows and accounts come from the same moment; `auth.schema_migrations`' rows are left out (a fresh Supabase project has its own). Each dump is stored as `dumps/<UTC time>.dump.age`, so a second run the same day never overwrites the first. The restore (task 29) loads `auth`'s data only, with `session_replication_role = replica`.
- **The restore rehearsal (exit 3)** is run by the founder, who holds the `age` private key. The steps in `RUNBOOK.md` are: download the newest dump from the Cloudflare dashboard, stop staging's API in Railway (so nothing uses the database meanwhile), run `ops/backup/restore-to-staging.sh` on it, redeploy staging's current commit by hand (`deploy-staging.yml`, which applies any newer migrations and restarts pg-boss), check that staging's `/health/ready` answers 200, and re-run `ops/staging/agent-role.sql` to confirm the agent's user still can't write the migration history.
  - The script refuses any database but staging's session pooler (its project ref and database name; the direct address is IPv6-only, which Docker on a Mac can't reach), asks before replacing anything, takes the `age` key from the clipboard and clears it, and never prints a secret. Its tools (`pg_restore`, `psql`) run in the pinned Postgres 17 image, so nothing is installed on the Mac.
  - Staging isn't a fresh project, so in one transaction it empties everything in staging's `public` schema that isn't an extension's, drops `pgboss`, deletes every `auth` table's rows (Auth's own migration history stays), loads the dump as `ops/backup/README.md` describes, compares each table's row count with the dump's, and re-applies the agent's revoke on `_prisma_migrations`. Any error rolls everything back, so staging is either fully restored or unchanged.
  - It connects over TLS with `verify-full` against Supabase's CA certificate (downloaded from the dashboard; the pooler's certificate isn't from a public CA), so the password and the data never reach an impostor. Only one plain host name on port 5432 (the session pooler) is accepted, and a `%` in the password must be a valid escape (libpq would print the raw password otherwise). Errors are printed tersely, without row contents.
  - Auth's sequences aren't set from the dump: `setval` survives a rollback. At the very end each one moves so its next id is past its column's highest restored value, never down, so a failed restore leaves at worst a gap. `auth`'s tables are locked against writes until the commit, so no sign-in adds an uncounted row. Nothing may be merged during the rehearsal: a merge would redeploy staging mid-restore.
  - `session_replication_role` is set with `SET LOCAL` inside the transaction, not as a connection option, which Supabase's pooler drops. It needs Supabase's `postgres` role to be allowed to set `session_replication_role`, to delete and insert `auth`'s rows, and to read and move `auth`'s sequences. The test grants exactly that to a non-superuser stand-in; the rehearsal proves Supabase does.
  - In phase 1 production has no user data, so this is safe.
  - **Later rehearsals (decided 2026-12-03):** every 3 months, and after any change to the backups (a new schema, the move to Supabase Pro, a Postgres upgrade). They never restore into staging: from phase 2 it holds the founder's test accounts and demo scenarios, and a restore would also copy real friends' data where the agent's user can read it. They restore into a scratch Supabase project that's deleted afterwards. While production is free that's not possible (the free plan allows 2 active projects, used by staging and production), so until production moves to Pro a rehearsal restores into a local Postgres on the Mac instead. That rehearsal checks the local database itself: `pg_restore` must exit cleanly, the restored database's migration history must match the dump's, and each table's row count must match the dump's, or the rehearsal fails. (Phase 1's check, staging's `/health/ready`, applies only to a restore into staging.) A plain local Postgres has none of the `auth` tables Supabase creates, so a data-only restore of `auth` would stop there: the local target must be a local Supabase stack (likely the Supabase CLI's `supabase start`, which creates the same `auth` tables). That's a new tool, so it's decided with the founder before the next rehearsal (due 3 months after the first); staging is not the fallback.
- **Rollbacks (exit 4).**
  - **API, production:** the Promote run with the previous SHA.
  - **API, staging:** `deploy-staging.yml` run by hand with a SHA redeploys that SHA's existing image (no rebuild), so staging goes back without touching production. (From CodeRabbit's review.)
  - Both work because of the expand-then-contract rule above: nothing the serving release, its rollback target, or staging's image uses is removed or changed, including after a deploy whose migration succeeded but whose code failed.
  - **App:** in App Store Connect, expire the bad build, then install the previous build from TestFlight's Previous Builds.
  - **Server and app go back together (decided 2026-12-03).** While only TestFlight testers have the app, a rollback puts back the server and the app of the same commit: Promote with the previous SHA, and on phones that commit's TestFlight build. After the App Store launch, installed apps can't be moved back (Apple has no downgrade), so a server rollback may only go to a version that still answers every request of every app version people have installed; when none does, fix forward: ship a corrected server through Promote.
  - **Rollback targets are from #58 (`51c7470`) on.** Older images report no `commit` in `/health`, so the outside check fails closed on them (the run fails even though the older server starts).
  - **The rehearsal (task 30, `RUNBOOK.md` "Roll back").** Staging goes back one commit and forward again by hand. The production target is chosen when the rehearsal runs: the release just before the current one (the expand-then-contract rule promises one back) and its TestFlight build, and forward again to the current one's commit and build. If production has still had only `fc14cca` (and staging's current commit isn't `fc14cca` too, so the versions really change) (#59's merge: the first Promote ran while staging's #60 deploy hadn't finished, so it took the newest finished one), the rehearsal first promotes staging's current commit with its app (production then has a previous release), rolls back to `fc14cca` with Promote, and forward again. For those two runs the app approval is rejected and the phone installs the matching TestFlight build instead (1.1 is `fc14cca`'s): it rehearses the TestFlight path above and skips two 20-minute builds. No build is expired in the rehearsal, since an expired build can't be installed again.
  - Both are rehearsed once and written as numbered steps.
  - **The rehearsal is deferred (decided 2026-12-03).** Phase 1 closes without it, and phase 2 starts. It runs before anyone other than the founder installs a TestFlight build, or before the App Store launch, whichever comes first. Until then only the founder has the app, so a rollback that goes wrong costs nothing but time, and one needed meanwhile follows the same steps, unrehearsed.

## CI jobs and required checks

| Job | Runs | Required on `main` from |
|---|---|---|
| `secrets` | gitleaks over the full history | task 2 |
| `guard` | `scripts/test-guard.sh` | task 2 |
| `api` | typecheck, lint, unit tests, `pnpm audit --audit-level high`, `openapi.json` up to date | task 16 |
| `api-integration` | tests against a Postgres service container named `nudge_test` | task 17 |
| `ios` | XcodeGen, build, unit tests on the simulator, Swift client regenerated and unchanged; the Staging and Production builds contain no test sign-in (until task 22 moves it to the upload). Builds are cached between runs (`actions/cache`), keyed on the Xcode version and the pinned packages, and extra builds target Apple-chip simulators only | task 18; the test sign-in check in 14b; the cache 2026-12-02 |
| `images` | fails if an added image is over 200 KB (the app icon up to 1.5 MB) | task 19 |
| `size` | fails when the PR's own hand-written lines exceed 400, unless the founder adds the `size-exception` label. Claude Code's guard refuses to add that label. It leaves out `apps/ios/Generated/`, `openapi.json`, `prisma/migrations/` and `pnpm-lock.yaml` | task 19 |

## New dependencies (each needs your yes, per spec section 9)

- **API:** `fastify`, `zod`, `fastify-type-provider-zod`, `@fastify/swagger`, `jose`, `prisma` and `@prisma/client` (plus `@prisma/adapter-pg` and `pg` if needed), `pg-boss`, `@sentry/node`.
- **API dev:** `typescript`, `tsx`, `vitest`, `eslint`, `typescript-eslint`, `@types/node`.
- **iOS:** `supabase-swift` (Auth product only), `swift-openapi-runtime`, `swift-openapi-urlsession`, `sentry-cocoa`.
- **Build tools:** `swift-openapi-generator`, XcodeGen, gitleaks, `sentry-cli` and the Railway CLI, each pinned.

## Risks checked while building

- Xcode 27 on GitHub's hosted macOS image (task 18).
- Asymmetric JWT signing keys on in each Supabase project (task 6 and setup).
- The session pooler address, and whether pg-boss works through it (task 10, then the staging deploy).
- Supabase free projects pause after a week without database activity, and production is free until phase 4 too. Both servers' job queues (pg-boss) query their database every few seconds while running, and the daily dump reads production, so neither should pause. If one does, the deploy fails loudly at `/health/ready`, and the production uptime monitor checks `/health/ready` (which needs the database) so a paused production alerts.

## Decided in this plan (founder, 2026-12-01)

- **P1. Bundle IDs and names.** The real app is Nudge on `so.trynudge.app`, with a new App Store Connect record made in task 24 (the old app never had one); Nudge Staging is `so.trynudge.app.staging`. The old app gets no more builds (spec 001, S1). Once made, the `so.trynudge.app` record must never be deleted: Apple never lets a deleted app's bundle ID be used again. The store name must be unique on the App Store; if "Nudge" is taken, the founder picks a longer store name, and the name under the icon stays Nudge.
- **P2. The dump** (weekly when decided; daily since 2026-12-02 while production is on the free plan). (a) A Railway cron service in the production project writes to a new private R2 bucket in the existing Cloudflare account, adapted from the old app's job. It's an ops job, not a product surface, and a line in the spec says so. Founder: "Yeah, sure, on the weekly backup run."
- **P3. The uptime check.** (a) Sentry's uptime monitor. Founder: "Sure, let's use Sentry."
