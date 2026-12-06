-- F2: taking a break from a friend (specs/003-friends, "Taking a break"). Both dates are your local dates;
-- break_until is the day they're back, empty for "Until I'm ready".

-- AlterTable
ALTER TABLE "friends" ADD COLUMN "break_started_on" DATE;
ALTER TABLE "friends" ADD COLUMN "break_until" DATE;

-- A break ends on or after the day it started, and has no end without a start. Added NOT VALID and then validated,
-- so the check doesn't block writes to the table while existing rows are read.
ALTER TABLE "friends" ADD CONSTRAINT "friends_break" CHECK (
    "break_until" IS NULL OR ("break_started_on" IS NOT NULL AND "break_until" >= "break_started_on")
) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_break";

-- The history gains break_started, break_moved and break_ended. The old check is replaced by a wider one in the same
-- migration: everything it allowed is still allowed, so no guarantee is lost.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "friend_changes" DROP CONSTRAINT "friend_changes_kind";
ALTER TABLE "friend_changes" ADD CONSTRAINT "friend_changes_kind" CHECK (
    "kind" IN ('rhythm', 'break_started', 'break_moved', 'break_ended')
) NOT VALID;
ALTER TABLE "friend_changes" VALIDATE CONSTRAINT "friend_changes_kind";
