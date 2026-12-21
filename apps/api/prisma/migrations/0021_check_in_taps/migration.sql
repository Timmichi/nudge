-- The check-in counts each tap (specs/008-stars-streak "Each tap counts"; Tim OK'd 2026-12-20). Each answer is a
-- bubble_changes row, so Undo and a changed answer can put it back: a No is 'missed', "Priya cancelled" is
-- 'friend_cancelled'. A day answered by tap settles as 'answered', and last_answer_at (the check-in clock at the latest
-- tap) holds it back for a moment so an Undo can't race it. The old checks are replaced, as in 0016.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today', 'rerolled', 'promised', 'missed', 'friend_cancelled')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "check_in_days" DROP CONSTRAINT "check_in_days_settled";
ALTER TABLE "check_in_days" ADD CONSTRAINT "check_in_days_settled" CHECK (
    ("settled_at" IS NULL) = ("settled_by" IS NULL)
    AND ("settled_by" IS NULL OR "settled_by" IN ('answered', 'submit', 'closed', 'unvisited'))
) NOT VALID;
ALTER TABLE "check_in_days" VALIDATE CONSTRAINT "check_in_days_settled";

ALTER TABLE "check_in_days" ADD COLUMN "last_answer_at" TIMESTAMPTZ(3);
