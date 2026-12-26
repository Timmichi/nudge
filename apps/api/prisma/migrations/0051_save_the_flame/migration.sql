-- The day you saved your flame: caught up on the third day late, once a calendar month (specs/008-stars-streak "The
-- streak"). The day itself reads as paused, so an app or server from before this one still understands it. The default is
-- a constant, so adding it rewrites nothing.
-- AlterTable
ALTER TABLE "streak_days" ADD COLUMN "saved" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "streak_days" ADD CONSTRAINT "streak_days_saved" CHECK (NOT "saved" OR "change" = 'paused') NOT VALID;
ALTER TABLE "streak_days" VALIDATE CONSTRAINT "streak_days_saved";
