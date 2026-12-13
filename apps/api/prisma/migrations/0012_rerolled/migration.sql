-- A reroll is a change too (specs/006-nudges 7a): its row keeps the app's actionId, so a resend answers the same, and
-- what the nudge said before. It has no Undo (2c). The old check is replaced, as in 0007 and 0010.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today', 'rerolled')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";
