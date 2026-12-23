-- A friend's pronouns (specs/003-friends, "Pronouns"): optional, only for counting and filtering. Every friend
-- already saved starts empty. Added NOT VALID and then validated, as in 0004.
ALTER TABLE "friends" ADD COLUMN "pronouns" TEXT;
ALTER TABLE "friends" ADD CONSTRAINT "friends_pronouns" CHECK ("pronouns" IN ('she', 'he', 'they')) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_pronouns";
