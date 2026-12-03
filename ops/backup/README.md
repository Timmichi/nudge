# The encrypted database dump (task 28)

A Railway cron service in the **production** project runs `backup.sh` on a schedule. Each run:

1. **Dumps the database in one `pg_dump`,** so everything comes from the same moment. It covers our schemas, `public` (Prisma's tables) and `pgboss` (the job queue), plus the `auth` schema, so accounts survive a total loss. It leaves out the rows of `auth.schema_migrations`, because a new Supabase project has its own.
2. **Checks the dump reads back** with `pg_restore`.
3. **Encrypts it** with [age](https://age-encryption.org) to the founder's **public** key.
4. **Uploads it** to the private Cloudflare R2 bucket as `dumps/<UTC time>.dump.age` (for example `dumps/2026-12-03T030000Z.dump.age`), then reads back the object's size. The time is in the name, so a second run on the same day never replaces an earlier backup.

**Schedule.** The job runs **daily** while production is on Supabase's free plan, which has no automatic backups. Once setup step S2b moves production to Pro (daily backups, kept 7 days), it goes **weekly**. The schedule is one setting on the Railway service; nothing in the code depends on it.

**Retention.** An R2 lifecycle rule deletes `dumps/` objects 30 days after upload (setup step B1). The job itself never deletes anything.

**Who can read a backup.**
- Only the age **public** key is on Railway. Nothing in this job, in R2 or in GitHub can read a backup.
- The private key stays with the founder.
- The R2 key can only read and write this one bucket.

## What it prints

- **On success:** exactly one line, `BACKUP_OK key=dumps/2026-12-03T030000Z.dump.age bytes=6094`.
- **On failure:** exactly one line, `BACKUP_FAILED step=<config|connect|version|dump|encrypt|upload> reason=…`, with a non-zero exit, so the Railway run shows as failed. The reason includes the tool's own error, so you can tell what broke. For example: `password authentication failed`, `permission denied for schema auth`, `SignatureDoesNotMatch`.
- **Never** a password, a key, or the database URL. The URL and the bucket secret are removed from any error as plain text (never as a pattern), and the test checks every run's output for them.

## The Railway service (production project)

Railway no longer applies `railway.json`, so these settings live on the service, set by hand:

| Setting | Value |
|---|---|
| Service | `db-backup`, source this repo, branch `main` |
| Root directory | `ops/backup` (it builds this folder's `Dockerfile`) |
| Watch paths | `/ops/backup/**`, so API changes don't rebuild it |
| Cron schedule | `0 3 * * *` (daily, 03:00 UTC); after S2b, `0 3 * * 0` (Sundays) |
| Restart policy | Never (it runs once and exits) |

**Variables:**
- `DATABASE_URL`: production Supabase's **session pooler** URI, with the database password. Supabase recommends the direct connection for `pg_dump`, but that needs IPv6, which Railway doesn't have. The session pooler (port 5432, IPv4) is Supabase's stated alternative. Never use the transaction pooler (6543).
- `BACKUP_AGE_RECIPIENT`: the founder's `age1…` public key.
- `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`.
- Optional `BACKUP_DUMP_TIMEOUT`: seconds the dump may take (default 3600). A stalled step never holds the run open. The connection gets 60 s, the dump this limit, the upload 30 minutes and the read-back 2 minutes. A step past its limit fails with "… timed out after N s".

**Run it now:** in the service's Deployments, choose "Run now". Then look for the `BACKUP_OK` line in that run's logs.

## Restoring (written out step by step for the rehearsal, task 29)

Into staging, follow `RUNBOOK.md`, "Restore a backup": `restore-to-staging.sh` does steps 2 and 3 there, and first empties staging's own rows, since staging isn't a fresh project. The steps below are for a fresh Supabase project.

1. Download `dumps/<time>.dump.age` with an R2 key that can read the bucket.
2. Decrypt it: `age --decrypt --identity <key file> --output nudge.dump <file>.dump.age`.
3. Restore into a fresh Supabase project. That project already has the `public` and `auth` schemas and `auth`'s tables, so restore our schemas whole, and of `auth` only its data and sequence values:
   ```sh
   pg_restore --list nudge.dump \
     | awk '/ SCHEMA - (public|auth) / { next } / auth / && !/ (TABLE DATA|SEQUENCE SET) auth / { next } { print }' > nudge.list
   PGOPTIONS='-c session_replication_role=replica' \
     pg_restore --no-owner --no-privileges --exit-on-error --use-list=nudge.list --dbname="$URL" nudge.dump
   ```
   `session_replication_role = replica` turns triggers off while loading, as Supabase's own restore does.

## Testing

`test-backup.sh` runs the real image against throwaway containers. It never touches a real database, bucket or key. It uses:
- **A Postgres 17 shaped like Supabase:** our schemas are owned by a role that isn't a superuser. `auth`, including Auth's own migration history, is owned by another role, which lets that role read it.
- **rclone's S3 server** standing in for R2.
- **An age key pair** made at runtime.

**What it checks:**
- **A good run:** the object is in the bucket at the reported size, and it's encrypted. It decrypts and restores, using the steps above, into a fresh database that already has `auth`'s tables and migration rows. The friends, jobs, accounts and identities all match.
- **Each failure gives the right `BACKUP_FAILED` line:**
  - a missing setting;
  - a bad key;
  - the database unreachable;
  - a wrong password;
  - a role that can't read `auth`, with a password full of special characters;
  - an unreadable dump;
  - the bucket refusing the upload;
  - a size mismatch;
  - a `pg_dump` older than the server.
- **Every run prints exactly one line, and none prints a secret.**

CI runs it in the `api-integration` job.
