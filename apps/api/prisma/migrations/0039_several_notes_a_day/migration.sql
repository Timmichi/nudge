-- Notes as one running list (specs/015-notes, "One running list"): a day can hold as many notes as you like. The server
-- must already save without this rule (no "on conflict (user_id, day)") when it goes.
-- As in 0010: Prisma runs these statements one by one, and an index on a table with rows is built CONCURRENTLY.

-- CreateIndex: your notes by day, and the index for the user_id foreign key. Made first, so there's always one.
-- If this is cut short, Postgres keeps a half-made index and the old rule stays. Run
-- `DROP INDEX "notes_user_id_day_idx"` and `prisma migrate resolve --rolled-back 0039_several_notes_a_day` against that
-- database, then deploy again.
CREATE INDEX CONCURRENTLY "notes_user_id_day_idx" ON "notes"("user_id", "day");

-- DropIndex. Not CONCURRENTLY: Prisma refuses that in this file, and dropping an index only removes its entry, so the
-- lock lasts milliseconds.
-- squawk-ignore require-concurrent-index-deletion
DROP INDEX "notes_user_id_day_key";
