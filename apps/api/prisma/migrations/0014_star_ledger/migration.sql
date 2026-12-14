-- F7 task 2: the star total switches to the ledger (specs/008-stars-streak, "Moving to the ledger"). First the ledger
-- is brought in line with stars_earned for every row, so anything the release before 0013's code wrote or undid after
-- 0013's copy is caught; then every account's totals are checked, and the migration stops (the deploy with it, so the
-- release before keeps running) if any differs. stars_earned and stars_from_wiped are still written until a later
-- contract migration, so rolling back to task 1 never loses stars.
--
-- If it stops ("star ledger: N account(s) ..."): Prisma sends a file with a DO block as one script, so one transaction,
-- and nothing it did stays. Prisma records the migration as failed and won't run it again until told: find the cause
-- (the accounts whose totals differ), fix it in code (a new migration before this one, never by hand), run
-- `prisma migrate resolve --rolled-back 0014_star_ledger` against that database, then deploy again.

-- A row's stars in the ledger are its ledger rows with the same bubble and friend. A wiped bubble's rows (bubble
-- emptied) and a wiped friend's rows (no row left) stand as they are, as stars_from_wiped holds them. Two statements,
-- each safe to run again, and the release before keeps the ledger in step meanwhile, so neither can undo the other's
-- work.
-- Undone (the row has no stars) or changed (its ledger rows add up to something else, as when Undo passed an award on):
-- its ledger rows go.
DELETE FROM "star_events" e USING "bubble_members" p
WHERE e."user_id" = p."user_id" AND e."bubble_id" = p."bubble_id" AND e."friend_id" IS NOT DISTINCT FROM p."friend_id"
    AND p."stars_earned" IS DISTINCT FROM (
        SELECT sum(s."amount") FROM "star_events" s
        WHERE s."user_id" = p."user_id" AND s."bubble_id" = p."bubble_id" AND s."friend_id" IS NOT DISTINCT FROM p."friend_id"
    );

-- Missing (done after 0013's copy, or just removed above): one kind row of what it earned, as 0013 copied.
INSERT INTO "star_events" ("user_id", "friend_id", "bubble_id", "reason", "worth", "amount", "kind", "source", "day", "created_at")
SELECT p."user_id", p."friend_id", p."bubble_id", 'kind', p."stars_earned", p."stars_earned", b."counts_as", 'bubble',
       coalesce(p."done_on", (p."updated_at" AT TIME ZONE u."time_zone")::date), p."updated_at"
FROM "bubble_members" p
JOIN "bubbles" b ON b."id" = p."bubble_id"
JOIN "users" u ON u."id" = p."user_id"
WHERE p."stars_earned" IS NOT NULL
    AND NOT EXISTS (
        SELECT 1 FROM "star_events" e
        WHERE e."user_id" = p."user_id" AND e."bubble_id" = p."bubble_id" AND e."friend_id" IS NOT DISTINCT FROM p."friend_id"
    );

-- Every account's total is the same read either way: the ledger's, and stars_from_wiped plus every row's stars_earned.
DO $$
DECLARE
    differing integer;
BEGIN
    SELECT count(*) INTO differing FROM "users" u
    WHERE coalesce((SELECT sum(e."amount") FROM "star_events" e WHERE e."user_id" = u."id"), 0)
        <> u."stars_from_wiped" + coalesce((SELECT sum(p."stars_earned") FROM "bubble_members" p WHERE p."user_id" = u."id"), 0);
    IF differing > 0 THEN
        RAISE EXCEPTION 'star ledger: % account(s) whose ledger total differs from stars_earned; not switching', differing;
    END IF;
END
$$;
