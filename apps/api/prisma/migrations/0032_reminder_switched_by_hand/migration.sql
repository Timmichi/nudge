-- A promise's Remind me switched by the user (specs/012-reminders, spec 7; Tim, 2026-12-21): from then on a change of
-- the promise's time leaves the switch as it is. Until then the switch follows the time, so every row made before this
-- starts false.
ALTER TABLE "reminders" ADD COLUMN "switched_by_hand" BOOLEAN NOT NULL DEFAULT false;
