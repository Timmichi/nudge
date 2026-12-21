-- Finishing the check-in (specs/008-stars-streak "Finishing the check-in"; Tim OK'd 2026-12-20): when the app showed
-- the moment for a settled day, so it plays once, on one phone. Empty only on a day that went through the check-in
-- and hasn't been shown; days already settled count as shown, so nobody gets a moment for an old day when this ships.
ALTER TABLE "settled_days" ADD COLUMN "finish_seen_at" TIMESTAMPTZ(3);

UPDATE "settled_days" SET "finish_seen_at" = "settled_at";
