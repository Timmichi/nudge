-- The safety check's second copy (specs/010-nudge-agent, "The AI calls"; 2026-12-20): with SCREEN_HEDGE=on, a check
-- with no answer after 2 seconds goes out again and the first answer is used. On both of those rows, won for the copy
-- used and lost for the other (cancelled, or answered too late); empty on every other call. A lost row is never a
-- strike. Nullable with no default, so adding it rewrites nothing; the check is added NOT VALID, then validated.
ALTER TABLE "ai_calls" ADD COLUMN "hedge" TEXT;
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_hedge" CHECK ("hedge" IS NULL OR ("hedge" IN ('won', 'lost') AND "purpose" = 'screen')) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_hedge";
