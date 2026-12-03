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
