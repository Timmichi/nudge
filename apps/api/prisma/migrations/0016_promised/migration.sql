-- A one-tap promise of a nudge is kept in bubble_changes as 'promised', with the nudge as it was, so Undo can turn
-- the promise back into the same nudge (specs/011-one-tap-promise, S1; Tim OK'd 2026-12-15). The old check is
-- replaced, as in 0007, 0010 and 0012.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today', 'rerolled', 'promised')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";
