-- How long each AI call took (specs/010-nudge-agent, "The AI calls"; Tim, 2026-12-20): milliseconds from sending the
-- request to having the whole answer, or to giving up on a failed one, timed on the server around the Anthropic call.
-- Empty for a capped call, which is never sent, and for every row from before this column. Nullable with no default,
-- so adding it rewrites nothing. 32-bit holds about 24 days of milliseconds, and every call gives up within minutes.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "ai_calls" ADD COLUMN "duration_ms" INTEGER;
