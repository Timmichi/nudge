-- "idea" is a retired word (CLAUDE.md, 2026-12-12): the nightly job's AI calls are logged as nightly_nudges.
-- Nothing calls the model yet, but any row already saying nightly_ideas is renamed, between dropping the old check and adding the new one.
-- As in 0007, the check is added NOT VALID and then validated.
-- The old check is replaced by the renamed one, as in 0007 and 0010.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
UPDATE "ai_calls" SET "purpose" = 'nightly_nudges' WHERE "purpose" = 'nightly_ideas';
-- F9 adds tell and draft, F8 notes.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK ("purpose" IN ('nightly_nudges', 'reroll')) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";
