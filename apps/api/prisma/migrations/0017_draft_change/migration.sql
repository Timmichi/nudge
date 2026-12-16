-- F6 E: Change it on a Text draft (specs/007-hold-drop, "The tables"; Tim approved 2026-12-15). The request that made
-- the bubble's draft, so a resend answers its own words only while they are the draft; the words before a change, so
-- Undo can bring them back; and a change given back by Undo, which the draft count skips. As in 0015, every check on
-- an existing table is added NOT VALID and then validated.

-- AlterTable: all nullable (or with a default), so existing rows need nothing.
-- The draft request (actionId) that made draft_text. Written with draft_text and cleared with it.
ALTER TABLE "bubbles" ADD COLUMN "draft_action_id" UUID;
-- The words in the bubble before that request, when it was a change (1 to 500 characters); empty for a first draft.
ALTER TABLE "bubbles" ADD COLUMN "draft_before" TEXT;
-- True once Undo gave this change back: the draft count skips it (the call still counts toward the 40 a day).
ALTER TABLE "ai_calls" ADD COLUMN "given_back" BOOLEAN NOT NULL DEFAULT false;

-- The words before are 1 to 500 characters and belong to a change; a draft request only with a draft.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_draft_change" CHECK (
    ("draft_before" IS NULL OR (char_length("draft_before") BETWEEN 1 AND 500 AND "draft_action_id" IS NOT NULL))
    AND ("draft_action_id" IS NULL OR "draft_text" IS NOT NULL)
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_draft_change";
-- Only a text draft's call can be given back.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_given_back" CHECK (NOT "given_back" OR "purpose" = 'text_draft') NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_given_back";
