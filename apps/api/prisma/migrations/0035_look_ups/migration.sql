-- The chat's look-ups (specs/010-nudge-agent, "The chat looks things up"; #817): a call that asked for look-ups is
-- logged as look_up, and the call that answers stays tell, so a resend still finds the answer.
-- Replaces the old check with a wider one, as in 0026.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK (
    "purpose" IN ('nightly_nudges', 'reroll', 'text_draft', 'tell', 'tidy', 'screen', 'read_lines', 'look_up')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";

-- A look_up carries its message's actionId, as a tell does, so a resend finds which look-ups its answer used.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_action_id";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_action_id" CHECK (
    ("purpose" NOT IN ('text_draft', 'tell', 'look_up') OR "action_id" IS NOT NULL)
    AND ("action_id" IS NULL OR "purpose" IN ('text_draft', 'tell', 'screen', 'look_up'))
    AND ("bubble_id" IS NULL OR "purpose" = 'text_draft')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_action_id";

-- What each look-up was and how much it gave back: its tool, sizes, time and ok, never a word searched for or found.
-- So the 14-day wipe of input_text and output_text leaves it.
ALTER TABLE "ai_calls" ADD COLUMN "lookups" JSONB;
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_lookups" CHECK ("lookups" IS NULL OR "purpose" = 'look_up') NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_lookups";
