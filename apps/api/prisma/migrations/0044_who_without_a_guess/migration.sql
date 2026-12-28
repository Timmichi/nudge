-- A "Who?" Nudge has no guess for (specs/015-notes; Tim approved it, 2026-12-26): a note_tags row with no friend. Only
-- for a word still waiting on a tap (unsure), or one you have answered (removed), which stops Nudge asking about that
-- line again. A tag that's yours or Nudge's always has its friend. No row changes, and nothing writes one yet.
-- As in 0010: Prisma runs these statements one by one, and the check is added NOT VALID and then validated, so the table
-- stays open to writes while its rows are read.
-- AlterTable
-- An older server copes with an empty friend: its page leaves the row out, and its other reads ask for yours or Nudge's.
-- squawk-ignore ban-drop-not-null
ALTER TABLE "note_tags" ALTER COLUMN "friend_id" DROP NOT NULL;
ALTER TABLE "note_tags" ADD CONSTRAINT "note_tags_friend" CHECK (
    "friend_id" IS NOT NULL OR "state" IN ('unsure', 'removed')
) NOT VALID;
ALTER TABLE "note_tags" VALIDATE CONSTRAINT "note_tags_friend";
-- One a line of yours: a line's key is (id, user_id). The unique index on (line_id, friend_id) can't hold it to that: to
-- Postgres, two empty friends differ.
-- If it's cut short, Postgres keeps a half-made index: drop it by name, run `prisma migrate resolve --rolled-back
-- 0044_who_without_a_guess` after undoing the statements above it, and deploy again.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "note_tags_line_id_user_id_no_friend_key" ON "note_tags"("line_id", "user_id") WHERE "friend_id" IS NULL;
