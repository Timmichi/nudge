-- F9 (specs/010-nudge-agent, "What's logged"): which fields of a chat card you changed by hand before saving it, per
-- card of the tell call's answer, so a field changed often is where Nudge should ask instead of guess (Tim,
-- 2026-12-20). Field names only, no words, so the 14-day wipe of input_text and output_text leaves it.
ALTER TABLE "ai_calls" ADD COLUMN "saved_cards" JSONB;
