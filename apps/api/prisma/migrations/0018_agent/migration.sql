-- F9: the Nudge agent (specs/010-nudge-agent, plan.md "Proposed tables"). ai_calls gains the agent's purposes and
-- results, and each call's words for 14 days (spec decision 10); users gain the consent and the pause the gate checks
-- before any AI call (decisions 8 and 9).
-- As in 0015: Prisma 7 runs these statements one by one, not in one transaction; every check on an existing table is
-- added NOT VALID and then validated, and every index on one is built CONCURRENTLY.

-- AlterTable: all nullable, so existing rows need nothing.
-- Your message and the answer, for debugging: emptied 14 days on by the hourly wipe, and at once when the account is
-- deleted (the trigger below). Always empty for tidy and for a crisis.
ALTER TABLE "ai_calls" ADD COLUMN "input_text" TEXT;
ALTER TABLE "ai_calls" ADD COLUMN "output_text" TEXT;
-- When you tapped Allow on the consent sheet; empty until then, and again after "Not now" in Settings › Privacy.
ALTER TABLE "users" ADD COLUMN "agent_consent_at" TIMESTAMPTZ(3);
-- The agent is paused for you until then: after 3 harmful messages in a Nudge day, to the next 3 AM, or set by hand.
ALTER TABLE "users" ADD COLUMN "agent_paused_until" TIMESTAMPTZ(3);

-- tell (a chat message), tidy (spoken words tidied) and screen (the safety check beside tell and a draft) join the
-- purposes. Replaces the old check with a wider one, as in 0015.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK (
    "purpose" IN ('nightly_nudges', 'reroll', 'text_draft', 'tell', 'tidy', 'screen')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";

-- What Nudge showed instead of cards: off_topic, cannot_help and crisis (a tell's answer, or a screen that found
-- self-harm), and blocked (a screen that found the message harmful: one strike toward the pause).
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_result";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_result" CHECK (
    "result" IN ('ok', 'failed', 'refused', 'bad_answer', 'capped', 'off_topic', 'cannot_help', 'crisis', 'blocked')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_result";
-- Only the safety check blocks; strikes are counted from its rows.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_blocked" CHECK ("result" <> 'blocked' OR "purpose" = 'screen') NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_blocked";

-- A tell has the app's actionId like a draft (a resend answers the same thing with no second call), and its screen may
-- carry it too; nothing else has one. Only a draft has a bubble. Replaces 0015's ai_calls_text_draft, which allowed an
-- actionId on text_draft alone.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_text_draft";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_action_id" CHECK (
    ("purpose" NOT IN ('text_draft', 'tell') OR "action_id" IS NOT NULL)
    AND ("action_id" IS NULL OR "purpose" IN ('text_draft', 'tell', 'screen'))
    AND ("bubble_id" IS NULL OR "purpose" = 'text_draft')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_action_id";

-- No words for tidy or a crisis (decision 5: "never the words"), nor once the account is gone.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_words" CHECK (
    ("input_text" IS NULL AND "output_text" IS NULL)
    OR ("purpose" <> 'tidy' AND "result" <> 'crisis' AND "user_id" IS NOT NULL)
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_words";

-- Deleting an account empties user_id on its calls (they still count towards the month); this empties their words in
-- the same step, so no words outlive the account.
CREATE FUNCTION "ai_calls_forget_words"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW."user_id" IS NULL THEN
        NEW."input_text" := NULL;
        NEW."output_text" := NULL;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER "ai_calls_forget_words" BEFORE UPDATE OF "user_id" ON "ai_calls"
    FOR EACH ROW EXECUTE FUNCTION "ai_calls_forget_words"();

-- The rows still holding words, oldest first, so the hourly wipe finds the ones past 14 days without reading every call.
-- CreateIndex
CREATE INDEX CONCURRENTLY "ai_calls_words_created_at_idx" ON "ai_calls"("created_at")
    WHERE "input_text" IS NOT NULL OR "output_text" IS NOT NULL;
