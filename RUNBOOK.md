# Runbook

Step-by-step for the jobs that need a person. Each one is rehearsed once and dated at the bottom (spec 001, plan.md
"Backups and rollback").

## Restore a backup

Puts a production backup into **staging**, to prove a backup can really be read back. It's the restore rehearsal
(phase 1, exit 3). About 25 minutes, on your Mac.

**Only while production has no real users (phase 1).** From phase 2 a backup holds real friends' data, and staging is
readable by the agent's database user, so later rehearsals restore somewhere else (plan.md, "Backups and rollback").

**What it replaces on staging.** Everything in the database: staging's app data, its job queue, and all of its
accounts and sign-ins, which become the backup's. Supabase's own settings (Sign in with Apple, the signing keys) aren't
in the database and stay as they are. Staging only ever holds test data, so nothing of value is lost, but you'll sign in
to Nudge Staging again at the end (step 9).

**If anything goes wrong partway, nothing changes.** The restore runs as one transaction and checks every table's row
count against the backup's before it commits. The one exception is a connection that drops at the very end: the
commit may already have happened, so step 6 says to run it again. The script only accepts staging's database address.

**Don't merge anything while you do this.** A merge redeploys staging, which would start it in the middle of the
restore.

### What you need

- **Docker Desktop**, running. The database tools run inside it, so nothing else is installed.
- **age**: already installed (`brew install age` if `age --version` says "not found").
- **1Password**: the secure note **"Nudge backup age key"** (the private key that opens backups).
- **Railway**: staging's database address.
- **A copy of `main`** to run the script from. Your `nudge` folder stays on its prototype branch, so the first time:
  ```sh
  cd ~/Documents/github/nudge && git fetch origin
  git worktree add --detach ~/Documents/github/nudge-main origin/main
  ```
  Later times: `cd ~/Documents/github/nudge-main && git fetch origin && git checkout --detach origin/main`.

### Steps

1. **Download the newest backup.** In Cloudflare: **R2 Object Storage → nudge-production-dumps → dumps/**. Click the
   newest file (the names are times in UTC, e.g. `2026-12-03T030000Z.dump.age`), then **Download**. It lands in
   Downloads. It's encrypted, so it's safe there.
2. **Note the commit staging runs.** On GitHub: **github.com/Timmichi/nudge/deployments/staging**. Open the newest
   successful one and copy its commit's full ID (the copy icon on the commit page). Step 7 puts this same commit back.
3. **Download Supabase's certificate**, so the script can check it's really talking to Supabase: in Supabase,
   **Nudge Staging → Project Settings → Database → SSL Configuration → Download certificate**. It lands in Downloads
   (as `prod-ca-2021.crt` or similar). It's public, not a secret.
4. **Copy staging's database address.** In Railway: **nudge-staging → api → Variables → `DATABASE_URL`** → the eye icon,
   then copy it. It's the Supabase **session pooler** address (`…pooler.supabase.com:5432/postgres`).
5. **Stop staging's server**, so nothing uses the database while it's replaced. First, on GitHub, **Actions**: if a
   **CI** or **Deploy staging** run on `main` is queued or in progress, wait until it has finished (a CI run on `main`
   ends by deploying staging), or it could start staging again in the middle of the restore. Then, in Railway, **nudge-staging → api →
   Deployments**, the active deployment's **⋮** menu → **Remove**. Staging is offline until step 7 starts it again.
6. **Run the restore** in Terminal (not inside Claude: it asks you questions). Type the first two lines, then a
   space, then drag the backup file from Downloads into the Terminal window, a space, then the certificate file
   (dragging pastes each file's path), and press Enter. It looks like this, with your file names:
   ```sh
   cd ~/Documents/github/nudge-main
   ops/backup/restore-to-staging.sh ~/Downloads/2026-12-04T030000Z.dump.age ~/Downloads/prod-ca-2021.crt
   ```
   - **"Staging's database address"**: paste it and press Enter. It isn't shown as you paste. Anything that isn't
     staging's Session pooler address is refused before anything happens, and it says why.
   - **"Type RESTORE STAGING"**: type exactly that.
   - **"Copy the whole note…"**: in 1Password, open **"Nudge backup age key"**, copy the whole note, then press Enter.
     The script takes the key from the clipboard and clears the clipboard straight after; the key never touches the
     disk.

   It ends with one of:
   - `RESTORE_OK: …`, above it the restored tables with their row counts (each one matched the backup). Go on.
   - `RESTORE_FAILED: …`, with the reason. Usually it says it was rolled back: staging is unchanged. If it says the
     connection dropped, run step 6 again (it's safe: it replaces everything again). Either way, do step 7 to start
     staging again, and send me the lines above it (they never contain a password or the key). "certificate verify
     failed" means the certificate from step 3 doesn't match: nothing was sent.
7. **Start staging again** with the commit from step 2. It also applies any database changes newer than the backup:
   1. On GitHub, **Actions → Deploy staging → Run workflow**, paste the commit ID into the box, and click
      **Run workflow**.
   2. Wait for it to go green (a few minutes). Its step **Staging answers from outside, with this commit** ends with
      `https://api-production-e2b2c688.up.railway.app runs <commit>.`: staging's `/health/ready` answered 200 on the
      restored data, from outside. Together with step 6's `RESTORE_OK`, that's the proof this rehearsal is after.
      (After a `RESTORE_FAILED` that says it was rolled back, green here only means staging is back on its own
      data. After a dropped connection, staging may hold either; run step 6 again before this step.)
8. **Check the agent's database user** still can't change the migration history (the restore and step 7 recreate
   that table): in Supabase, open **Nudge Staging → SQL Editor**, paste all of `ops/staging/agent-role.sql`, and
   **Run**. In the result, `can_write_migration_history` must be **false**.
9. **Sign back in on your phone.** Your staging account was replaced by the backup's accounts. Delete **Nudge Staging**,
   reinstall it from TestFlight and sign in with Apple. (If the backup holds an account for your Apple ID, you get
   that one; otherwise a new one.)
10. **Write it down**: add a line below (or tell me and I'll add it). It's a pass only with `RESTORE_OK` (step 6), the
    redeploy green (step 7) and `can_write_migration_history` false (step 8); anything else is written down as a
    failure, with what stopped it.

### Rehearsals

**When:** every 3 months, and after any change to the backups (a new schema, the move to Supabase Pro, a Postgres upgrade). The first rehearsal (phase 1) restores into staging, which holds no features yet. Later ones restore into a throwaway database, never staging, so your test accounts and demo data stay (`specs/001-skeleton/plan.md`, "Backups and rollback"); these steps are updated for that before the next one.

| Date | Backup | Result | By |
|---|---|---|---|
| 2026-12-03 | `dumps/2026-12-03T181103Z.dump.age` (production, 18:11 UTC) | **Pass.** `RESTORE_OK` (every table matched the dump: 1 account, pg-boss set up, 1 migration); staging redeployed `91c533d` by hand, green, `/health/ready` 200 with that commit (run 47182406107); `can_write_migration_history` false | Tim |

## Roll back

Puts the server, and the app on your phone, back to an earlier version, then forward again. It's the rollback
rehearsal (phase 1, exit 4). Not run yet: it runs before anyone other than you installs a TestFlight build, or before the App Store launch, whichever comes first (plan.md, "Backups and rollback"). About 1 hour 15 minutes, most of it waiting for GitHub and Apple; you click for about
15 minutes.

**The rule (decided 2026-12-03).** While only TestFlight testers have the app, roll back the server and the app
together, to the same version. After the App Store launch you can't move installed apps back, so the server may only
go back to a version that still works with every app version people have installed. If there isn't one, fix forward
instead: ship a corrected server through Promote (plan.md, "Backups and rollback").

**Pick versions from #58 on.** Versions from before #58 (commit `51c7470`) don't report their version number, so the
check at the end of a deploy fails on them even though the server starts. Every version below is from after #58.

**Don't merge anything until you've finished.** A merge redeploys staging and changes what Promote picks. Before
step 1, open **github.com/Timmichi/nudge/actions** and wait until no **CI**, **Deploy staging** or **Promote** run is
queued or in progress: a deploy already on its way would replace the version you're rehearsing with. Then check
Railway too: in **nudge-staging → api → Deployments** and **nudge-production → api → Deployments**, nothing may show
**Building**, **Deploying** or **Initializing**. A deploy whose GitHub run ended without hearing back from Railway can
still go live there; wait for it to finish (or tell me) before step 1. One case waiting doesn't fix: if the newest row
on **github.com/Timmichi/nudge/deployments/production** has no check mark and no cross (an interrupted Promote), check
**nudge-production → api** in Railway; once nothing there is building or deploying, tick **I checked Railway** in every
Promote you start below. Otherwise leave it unticked.

### What you need

- **The commit IDs**, copied from **github.com/Timmichi/nudge/commits/main**: each line there is a merge
  ("Merge pull request #…"), and the copy icon on its right copies its full commit ID. The deployments pages below
  show which merge each environment runs.
- **Your iPhone**, with **Nudge Staging** and **Nudge** installed from TestFlight.

### Part 1: staging (about 10 minutes)

This part rehearses the server. Nudge Staging on your phone stays on its current build; the app half is rehearsed in
Part 2, where each Promote has its own build.

1. **Note what staging runs now and before.** Open **https://api-production-e2b2c688.up.railway.app/health**: its
   `"commit"` is what staging runs now (call it NOW). Then open **github.com/Timmichi/nudge/deployments/staging** and
   find NOW's row (its commit box starts with the same characters). Going down from it, the first row with a check
   mark and a different PR number is the version before (call it BEFORE). BEFORE must also be an older merge than NOW (further down
   **github.com/Timmichi/nudge/commits/main**): after a restore by hand, a newer version can sit below NOW, so skip it.
   Note both PR numbers (for example "#64" and "#62"). Skip rows with a red cross (that deploy failed) and rows repeating NOW's PR number (a redeploy of the same
   version).
2. **Copy BEFORE's commit ID.** On **github.com/Timmichi/nudge/commits/main**, find "Merge pull request #…" with
   BEFORE's PR number and click its copy icon.
3. **Put staging back to BEFORE.** Open **github.com/Timmichi/nudge/actions/workflows/deploy-staging.yml** → **Run
   workflow** → paste the ID into "The commit to put back on staging" → green **Run workflow**. Wait for the run to
   turn green (about 3 minutes). Its job **api**, step **Staging answers from outside, with this commit**, ends with
   `https://api-production-e2b2c688.up.railway.app runs <BEFORE's ID>.`
4. **See it yourself.** Open **https://api-production-e2b2c688.up.railway.app/health**: `"commit"` is BEFORE's ID.
5. **Put staging forward to NOW.** Same as step 3, with NOW's commit ID (copied the same way as step 2). Green, and
   `/health` shows NOW's ID again.

### Part 2: production (about 1 hour, mostly waiting)

Check **github.com/Timmichi/nudge/deployments/production** first, and note what production runs now (CURRENT): its
commit, and the app build its Promote run uploaded (job **app**).
- **If there's an earlier successful release** (from #58 on), use the one **just before** CURRENT (PREVIOUS); the
  expand-then-contract rule (plan.md) only promises one release back. Skip A. In B, use PREVIOUS's commit and its
  TestFlight build. In C, paste CURRENT's commit (not an empty box) and install CURRENT's build.
- **If production has only had `fc14cca`** (the merge of #59, app build **1.1**), first check staging's `/health`
  isn't `fc14cca` too (if it is, put staging on a newer merge with Part 1 step 3), so the versions really change. Then
  move forward to what staging runs (A), back to `fc14cca` (B), and forward again (C) as written.

**A. Forward to staging's version, with its app (about 40 minutes, mostly waiting).**
1. Open **github.com/Timmichi/nudge/actions/workflows/promote.yml** → **Run workflow**. Leave the commit box empty
   (empty means "what staging runs now") and leave "I checked Railway" unticked → green **Run workflow**.
2. When the run asks, click **Review deployments**, tick **production**, **Approve and deploy** (the server). When
   it asks a second time, approve again (the app).
3. Wait for the run to turn green. Job **api**, step **Production answers from outside, with this commit**, ends with
   `https://api-production-f26a8de7.up.railway.app runs <ID>.` Job **app** ends with "Uploaded Nudge build …"
   (note that build number, for example `3.1`).
4. When **Nudge** in TestFlight offers that build (10 to 30 minutes after the upload), install it.

**B. Back to `fc14cca` (about 10 minutes).**
1. Same as A1, but paste this into the commit box (the merge of #59, what production ran first):
   `fc14cca7f5320b2003beed6529e6f391c6e27c4e`
2. Approve the first request (the server). When it asks the second time (the app), click **Review deployments**,
   tick **production** and **Reject**: the app for `fc14cca` is already in TestFlight as build **1.1**, so it isn't
   built again. The run ends red, with job **app** marked rejected; that's expected.
3. Job **api**'s step **Production answers from outside, with this commit** ends with `… runs fc14cca…`. You can
   also open **https://api-production-f26a8de7.up.railway.app/health**: `"commit"` starts with `fc14cca`.
4. **The app back too.** On your iPhone, **TestFlight → Nudge → Previous Builds** (or **Builds**) → **1.1** →
   **Install**. Open Nudge: it's the older version, signed in, showing your id from production. (TestFlight builds
   expire 90 days after upload. If 1.1 is missing or marked expired, run B again and approve the app request this
   time: Promote then builds `fc14cca`'s app again. Wait for its job **app** to end with "Uploaded Nudge build …",
   note that build number, and install **that** build from TestFlight when it appears, 10 to 30 minutes later, before
   going on to C.)

**C. Forward again (about 10 minutes).**
1. Same as A1 (commit box empty, so it's staging's version again).
2. Approve the server; **Reject** the app, as in B2 (A's build is already in TestFlight).
3. Job **api** ends with `… runs <A's ID>.`, and `/health` shows it.
4. **The app forward too.** **TestFlight → Nudge** → install the build from A3 again. Open Nudge and check you're
   signed in.

### In a real emergency

- **The server:** Part 1 (staging) or B (production), with the last good version. On production, also approve the
  app request unless that version's build is already in TestFlight and not expired (TestFlight builds expire 90 days
  after upload; Promote can always build that version's app again).
- **The app:** in **App Store Connect → Nudge → TestFlight**, open the bad build and choose **Expire Build**, so no
  tester can open it any more. Testers then install the previous build from **Previous Builds**. If that build has expired, the server step above
built that version's app again: note the new build number from job **app** and tell testers to install that one once it
appears in TestFlight. (The rehearsal
  doesn't expire anything: an expired build can't be installed again.)
- **After the App Store launch:** follow the rule at the top. If no earlier server version supports the installed
  apps, fix forward.

### Rehearsals

| Date | Staging (back → forward) | Production (back → forward) | App | Result | By |
|---|---|---|---|---|---|
