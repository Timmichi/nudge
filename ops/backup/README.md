# The encrypted database dump (task 28)

A Railway cron service in the **production** project runs `backup.sh` on a schedule. Each run:

1. **Dumps the database.** It dumps our schemas with their data: `public` (Prisma's tables) and `pgboss` (the job queue). It also dumps the `auth` schema's data, so accounts survive a total loss. A new Supabase project already has `auth`'s tables.
2. **Checks the dumps read back.** `pg_restore` must be able to read both.
3. **Encrypts.** It packs both dumps into one tar and encrypts it with [age](https://age-encryption.org) to the founder's **public** key.
4. **Uploads and checks.** It uploads the result to the private Cloudflare R2 bucket as `dumps/<UTC date>.tar.age`, then reads back the object's size.

**Schedule.** It runs **daily** while production is on Supabase's free plan, which has no automatic backups. Setup step S2b moves production to Pro, which keeps daily backups for 7 days. Then this job goes **weekly**. The schedule is one setting on the Railway service. Nothing in the code depends on it.

**Retention.** An R2 lifecycle rule deletes `dumps/` objects 30 days after upload (setup step B1). The job itself never deletes anything.

**Security.**
- Only the age **public** key is on Railway. Nothing in this job, in R2 or in GitHub can read a backup. The private key stays with the founder.
- The R2 key can only read and write this one bucket.

## What it prints

- **Success:** exactly one line, `BACKUP_OK key=dumps/2026-12-03.tar.age bytes=6856`.
- **Failure:** exactly one line, `BACKUP_FAILED step=<config|connect|version|dump|encrypt|upload> reason=…`, with a non-zero exit, so the Railway run shows as failed. The reason includes the tool's own error, for example `permission denied for schema auth` or `SignatureDoesNotMatch`.
- **Never** a password, a key, or the database URL. The test checks this for every run.

## The Railway service (production project)

Railway no longer applies `railway.json`, so these settings live on the service, set by hand:

| Setting | Value |
|---|---|
| Service | `db-backup`, source this repo, branch `main` |
| Root directory | `ops/backup` (it builds this folder's `Dockerfile`) |
| Watch paths | `/ops/backup/**`, so API changes don't rebuild it |
| Cron schedule | `0 3 * * *` (daily, 03:00 UTC). After S2b: `0 3 * * 0` (Sundays, 03:00 UTC) |
| Restart policy | Never (it runs once and exits) |

Variables:
- `DATABASE_URL`: production Supabase's **session pooler** URI, with the database password. Supabase recommends the direct connection for `pg_dump`, but that needs IPv6, which Railway doesn't have. The session pooler (port 5432, IPv4) is Supabase's stated alternative. Never use the transaction pooler (6543).
- `BACKUP_AGE_RECIPIENT`: the founder's `age1…` public key.
- `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`.

**Run it now:** in the service's Deployments, choose "Run now". Then look for the `BACKUP_OK` line in that run's logs.

## Restoring (written out step by step for the rehearsal, task 29)

1. **Download** `dumps/<date>.tar.age` with an R2 key that can read the bucket.
2. **Decrypt and unpack:** `age --decrypt --identity <key file> --output backup.tar <file>.tar.age`, then `tar -xf backup.tar`. This gives `app.dump` and `auth-data.dump`.
3. **Restore our schemas** into a fresh Supabase project. That project already has a `public` schema, so leave the dump's `SCHEMA public` entry out:
   ```sh
   pg_restore --list app.dump | grep -v ' SCHEMA - public ' > app.list
   pg_restore --no-owner --no-privileges --exit-on-error --use-list=app.list --dbname="$URL" app.dump
   ```
4. **Restore auth's data** with triggers off, as Supabase's own restore does:
   ```sh
   PGOPTIONS='-c session_replication_role=replica' pg_restore --data-only --exit-on-error --dbname="$URL" auth-data.dump
   ```

## Testing

`test-backup.sh` runs the real image against throwaway containers. It never touches a real database, bucket or key:
- **A Postgres 17 shaped like Supabase.** Our schemas are owned by a role that isn't a superuser. `auth` is owned by another role, which lets that role read it.
- **rclone's S3 server** standing in for R2.
- **An age key pair** made at runtime.

It checks:
- **A good run:** the object is in the bucket at the reported size, is encrypted, and decrypts and restores into a fresh database with the same rows.
- **Every failure** (each gives the right `BACKUP_FAILED` line):
  - a missing setting;
  - a bad key;
  - the database unreachable;
  - a role that can't read `auth`;
  - an unreadable dump;
  - the bucket refusing the upload;
  - a size mismatch;
  - a `pg_dump` older than the server.
- **Every run prints exactly one line, and none prints a secret.**

CI runs it in the `api-integration` job.
