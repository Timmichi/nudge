-- The consent sheet's version (specs/010-nudge-agent, "Fixed words"; Tim, 2026-12-21): which words you allowed, so
-- Nudge asks again when they change. Every Allow before this saw the words before talk first, version 1.
-- A small version number, never an id, so 32-bit is plenty (as 0003_friends).
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "users" ADD COLUMN "agent_consent_version" INTEGER;
UPDATE "users" SET "agent_consent_version" = 1 WHERE "agent_consent_at" IS NOT NULL;
