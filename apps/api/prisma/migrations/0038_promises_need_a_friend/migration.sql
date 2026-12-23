-- No promises to yourself (specs/005-promises; Tim approved the deletion, the stars going and the rule, 2026-12-22).
-- A promise to yourself is a bubble_members row with no friend. Those rows and the stars they earned are deleted, then
-- the database requires a friend on every row. Nothing else is touched: a friend's row, its stars, and a bubble that
-- also has a friend on it all stay. The server has refused new ones since the release before.
--
-- The DO block at the end makes Prisma send this file as one script, so one transaction: if anything fails, nothing
-- here stays and the release before keeps running. Then find the cause, fix it in a new migration before this one, run
-- `prisma migrate resolve --rolled-back 0038_promises_need_a_friend` against that database, and deploy again.

-- The reminder of a promise that is only yours would be deleted with it. It becomes an ordinary reminder instead, with
-- the promise's words (up to a reminder's 140 characters), day and details, as "Make it a reminder instead" does.
-- First, one whose Remind me was off loses its unsent pings, so it stays quiet.
DELETE FROM "reminder_pings" p USING "reminders" r
WHERE r."id" = p."reminder_id" AND r."switched_off_at" IS NOT NULL AND p."sent_at" IS NULL
    AND EXISTS (SELECT 1 FROM "bubble_members" m WHERE m."bubble_id" = r."promise_id" AND m."friend_id" IS NULL)
    AND NOT EXISTS (SELECT 1 FROM "bubble_members" m WHERE m."bubble_id" = r."promise_id" AND m."friend_id" IS NOT NULL);

-- One whose promise was deleted stays deleted, and one whose promise was done, called off or missed is done, so
-- neither turns up in the tray or pings.
UPDATE "reminders" r SET
    "promise_id" = NULL,
    "switched_off_at" = NULL,
    "switched_by_hand" = false,
    "undo" = NULL,
    "what" = rtrim(left(b."text", 140)),
    "details" = b."details",
    "happens_on" = b."day",
    "day" = b."day",
    "deleted_at" = coalesce(r."deleted_at", b."deleted_at"),
    "done_at" = coalesce(r."done_at", CASE WHEN m."state" <> 'open' THEN m."updated_at" END)
FROM "bubbles" b
JOIN "bubble_members" m ON m."bubble_id" = b."id" AND m."friend_id" IS NULL
WHERE r."promise_id" = b."id"
    AND NOT EXISTS (SELECT 1 FROM "bubble_members" f WHERE f."bubble_id" = b."id" AND f."friend_id" IS NOT NULL);

-- Stars of promises to yourself whose row is already gone (Delete now, or the 30-day wipe) are also counted in
-- stars_from_wiped, so they come off there too. The 'wiped' rows stay: they mix stars from friends and can't be split.
UPDATE "users" u SET "stars_from_wiped" = u."stars_from_wiped" - gone."stars"
FROM (
    SELECT e."user_id", sum(e."amount") AS "stars" FROM "star_events" e
    WHERE e."source" = 'bubble' AND e."friend_id" IS NULL
        AND NOT EXISTS (
            SELECT 1 FROM "bubble_members" m
            WHERE m."bubble_id" = e."bubble_id" AND m."user_id" = e."user_id" AND m."friend_id" IS NULL
        )
    GROUP BY e."user_id"
) gone
WHERE gone."user_id" = u."id";

DELETE FROM "star_events" WHERE "source" = 'bubble' AND "friend_id" IS NULL;

-- The rows. A bubble left with nobody on it goes with them (the trigger from 0005), and its history with the bubble.
DELETE FROM "bubble_members" m USING "bubbles" b
WHERE b."id" = m."bubble_id" AND b."kind" = 'promise' AND m."friend_id" IS NULL;

-- Stops here if any row without a friend is left (none is expected: only promises were ever made without one). The
-- table is small, so the short lock while it's read is fine.
-- squawk-ignore adding-not-nullable-field
ALTER TABLE "bubble_members" ALTER COLUMN "friend_id" SET NOT NULL;

-- Every account's total is still the same read either way, as 0014 checked.
DO $$
DECLARE
    differing integer;
BEGIN
    SELECT count(*) INTO differing FROM "users" u
    WHERE coalesce((SELECT sum(e."amount") FROM "star_events" e WHERE e."user_id" = u."id"), 0)
        <> u."stars_from_wiped" + coalesce((SELECT sum(m."stars_earned") FROM "bubble_members" m WHERE m."user_id" = u."id"), 0);
    IF differing > 0 THEN
        RAISE EXCEPTION 'promises need a friend: % account(s) whose star totals differ; nothing changed', differing;
    END IF;
END
$$;
