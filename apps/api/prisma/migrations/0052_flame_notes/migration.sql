-- The Nudge day each of the flame's two notifications was last sent for, so each goes once a day (specs/012-reminders,
-- spec 9): the evening before it goes out, and the morning you can still save it. Empty until the first one.
-- AlterTable
ALTER TABLE "users" ADD COLUMN "last_day_sent_for" DATE,
ADD COLUMN "save_sent_for" DATE;
