-- F8 (specs/015-notes, plan.md "Tables"): the names you've tagged a friend by, and the purpose of Notes' reading call.

-- AlterTable: names you've tagged this friend by by hand ("Pri" for Priya), so code tags the next line that says
-- them. Empty on every friend until then; at most 20.
ALTER TABLE "friends" ADD COLUMN "other_names" TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE "friends" ADD CONSTRAINT "friends_other_names" CHECK (cardinality("other_names") <= 20) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_other_names";

-- read_lines (Notes' reading call: who each new line is about, its date words, lasting or not) joins the purposes.
-- Replaces the old check with a wider one, as in 0018.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK (
    "purpose" IN ('nightly_nudges', 'reroll', 'text_draft', 'tell', 'tidy', 'screen', 'read_lines')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";
