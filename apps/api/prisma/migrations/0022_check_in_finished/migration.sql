-- Finishing the check-in (specs/008-stars-streak "Finishing the check-in"; Tim OK'd 2026-12-20): when the app last
-- showed the moment for a settled day, so it plays once, on one phone. Days already settled count as shown, so nobody
-- gets a moment for an old day when this ships.
ALTER TABLE "check_in_days" ADD COLUMN "finish_seen_at" TIMESTAMPTZ(3);

UPDATE "check_in_days" AS c SET "finish_seen_at" = now()
WHERE EXISTS (SELECT 1 FROM "settled_days" AS s WHERE s."user_id" = c."user_id" AND s."day" = c."day");
