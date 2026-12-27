-- The check-in no longer closes (specs/008-stars-streak "The check-in"): a promise its old closing marked missed
-- without an answer is open again while it can still be answered, 6 days. Left missed, it would make its friend late
-- with nothing on Today to answer. It stays as it is when you said No or picked a new day for it, and when it was made
-- from a rhythm nudge, since that friend may have a newer nudge open. A day ends at 3 AM, so the date is the one 3
-- hours ago.
UPDATE "bubble_members" p SET "state" = 'open'
FROM "bubbles" b, "users" u
WHERE b."id" = p."bubble_id" AND u."id" = p."user_id"
  AND p."state" = 'missed' AND p."friend_id" IS NOT NULL AND p."nudge_key" IS NULL
  AND b."kind" = 'promise' AND b."deleted_at" IS NULL
  AND b."day" >= (now() AT TIME ZONE u."time_zone" - interval '3 hours')::date - 6
  AND NOT EXISTS (
    SELECT 1 FROM "bubble_changes" c
    WHERE c."bubble_id" = b."id" AND c."user_id" = p."user_id" AND c."undone_at" IS NULL
      AND c."kind" IN ('missed', 'let_go', 'cancelled')
  )
  -- The old Submit saved a No on the day, not on the promise.
  AND NOT EXISTS (
    SELECT 1 FROM "check_in_days" d
    WHERE d."user_id" = p."user_id" AND d."day" = b."day" AND d."settled_by" = 'submit'
  )
  AND NOT EXISTS (
    SELECT 1 FROM "bubbles" n JOIN "bubble_members" m ON m."bubble_id" = n."id"
    WHERE n."makes_up_for_bubble_id" = b."id" AND n."deleted_at" IS NULL
      AND m."user_id" = p."user_id" AND m."friend_id" = p."friend_id"
  );
