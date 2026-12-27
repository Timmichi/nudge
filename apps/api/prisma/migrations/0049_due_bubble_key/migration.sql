-- A promise made from "Catch up with Leo" no longer holds Leo's place for that bubble (specs/008-stars-streak "Due days
-- and being late": a promise never moves a due day). Without this, no new one could be made for him while the promise
-- is open. The next nightly job makes it if he's due.
UPDATE "bubble_members" p SET "nudge_key" = NULL
FROM "bubbles" b
WHERE b."id" = p."bubble_id" AND b."kind" = 'promise' AND p."state" = 'open' AND p."nudge_key" LIKE 'rhythm:%';
