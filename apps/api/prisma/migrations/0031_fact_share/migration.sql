-- F8 (specs/015-notes, decision 22): who a line's fact may reach, and the newer line that replaced it.
-- 0029 is kept for repeating reminders and promises (PR #726); 0030 is friends.hidden_patterns.

-- AlterTable: the reading call's answer for the line's current words: open (anywhere), them (only to that friend,
-- for 6 weeks) or private (only your own suggestions). Empty until read, and emptied when the words change: code
-- counts empty as private.
ALTER TABLE "note_lines" ADD COLUMN "share" TEXT;
ALTER TABLE "note_lines" ADD CONSTRAINT "note_lines_share" CHECK ("share" IN ('open', 'them', 'private')) NOT VALID;
ALTER TABLE "note_lines" VALIDATE CONSTRAINT "note_lines_share";

-- AlterTable: the newer line of yours whose fact replaced this one ("back on burgers" replaces "vegetarian"). When
-- that line goes, only this column is emptied (never user_id), and the old fact is current again.
ALTER TABLE "note_lines" ADD COLUMN "replaced_by" UUID;
ALTER TABLE "note_lines" ADD CONSTRAINT "note_lines_replaced_by_fkey" FOREIGN KEY ("replaced_by", "user_id")
    REFERENCES "note_lines"("id", "user_id") ON DELETE SET NULL ("replaced_by") ON UPDATE CASCADE NOT VALID;
ALTER TABLE "note_lines" VALIDATE CONSTRAINT "note_lines_replaced_by_fkey";
-- The index for that foreign key. Not CONCURRENTLY: Prisma refuses it in this file (as in 0025), and note_lines holds
-- a few hundred rows at most, so the lock lasts milliseconds.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_lines_replaced_by_idx" ON "note_lines"("replaced_by", "user_id") WHERE "replaced_by" IS NOT NULL;

-- Facts already in What Nudge knows keep an empty share (private) until their line is edited: reading them again
-- under the new rules could drop or reword them (from /code-review).
