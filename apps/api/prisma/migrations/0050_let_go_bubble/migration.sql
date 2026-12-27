-- "Catch up with Mom" after a missed promise you let go of (specs/008-stars-streak "The bubbles") has no due day: she's
-- waiting for you, and no day of hers has passed. Until now every rhythm nudge had to have one. Everything else still
-- may not. Only widens what's allowed, so the server before this one keeps working on it.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubbles" DROP CONSTRAINT "bubbles_due_on";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_due_on" CHECK (
    "due_on" IS NULL OR ("kind" = 'nudge' AND "nudge_type" = 'rhythm')
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_due_on";
