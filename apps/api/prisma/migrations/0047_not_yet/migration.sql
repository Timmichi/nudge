-- The check-in's Not yet (specs/008-stars-streak "The check-in"): it changes nothing on the bubble, and is kept so the
-- question isn't asked again.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today', 'rerolled', 'promised', 'missed', 'friend_cancelled', 'let_go', 'not_yet')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";
