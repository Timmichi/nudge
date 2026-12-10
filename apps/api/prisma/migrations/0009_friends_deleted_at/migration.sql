-- F2 follow-up (specs/005-promises, "F2 follow-up"; specs/003-friends, question H): a deleted friend waits 30 days in
-- Recently deleted, hidden everywhere, then is wiped by the hourly job or "Delete now".

-- AlterTable: nullable, so existing rows need nothing; empty means not deleted.
-- In Recently deleted since then.
ALTER TABLE "friends" ADD COLUMN "deleted_at" TIMESTAMPTZ(3);

-- The hourly wipe looks for deleted friends across everyone.
-- CreateIndex
CREATE INDEX CONCURRENTLY "friends_deleted_at_idx" ON "friends"("deleted_at");
