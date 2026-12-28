-- The day you saved your flame: caught up on the third day late, once a calendar month (specs/008-stars-streak "The
-- streak"). The day itself reads as paused, which an app or server from before this one understands. No check ties the
-- two together: a server from before this one counts the last days again without knowing this column. The default is a
-- constant, so adding it rewrites nothing.
-- AlterTable
ALTER TABLE "streak_days" ADD COLUMN "saved" BOOLEAN NOT NULL DEFAULT false;
