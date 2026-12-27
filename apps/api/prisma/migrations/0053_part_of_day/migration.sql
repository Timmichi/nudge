-- The part of the day a promise is for: morning, afternoon or evening, instead of an exact time (specs/012-reminders, point
-- 7). A repeating promise has one too, for each date it makes. Only on a promise, and never with a time. Every promise
-- already saved has none and keeps its reminder. Only adds, so the server before this one keeps working on it.
ALTER TABLE "bubbles" ADD COLUMN "part_of_day" TEXT;
ALTER TABLE "regulars" ADD COLUMN "part_of_day" TEXT;

ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_part_of_day" CHECK (
    "part_of_day" IS NULL
    OR ("part_of_day" IN ('morning', 'afternoon', 'evening') AND "kind" = 'promise' AND "time" IS NULL)
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_part_of_day";
ALTER TABLE "regulars" ADD CONSTRAINT "regulars_part_of_day" CHECK (
    "part_of_day" IS NULL
    OR ("part_of_day" IN ('morning', 'afternoon', 'evening') AND "makes" = 'promise' AND "time" IS NULL)
) NOT VALID;
ALTER TABLE "regulars" VALIDATE CONSTRAINT "regulars_part_of_day";
