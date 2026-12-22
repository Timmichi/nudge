-- F8 (specs/015-notes, "What Nudge knows"): the patterns you removed from a friend's What Nudge knows, by key
-- ("mostly:text"), so they're never shown or sent again. Empty on every friend until then; at most 20.
-- 0029 is kept for repeating reminders and promises (PR #726).

-- AlterTable
ALTER TABLE "friends" ADD COLUMN "hidden_patterns" TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE "friends" ADD CONSTRAINT "friends_hidden_patterns" CHECK (cardinality("hidden_patterns") <= 20) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_hidden_patterns";
