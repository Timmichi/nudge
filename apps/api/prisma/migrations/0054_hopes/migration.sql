-- What you hope for, picked in the first setup (specs/019-first-setup, "What gets saved"): yours, and what you'd like
-- with each friend. Everyone already saved starts empty, which means never asked. Only adds, so the server before this
-- one keeps working on it.
ALTER TABLE "users" ADD COLUMN "hopes" TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE "friends" ADD COLUMN "hopes" TEXT[] NOT NULL DEFAULT '{}';

ALTER TABLE "users" ADD CONSTRAINT "users_hopes"
    CHECK ("hopes" <@ ARRAY['closer', 'steady', 'back', 'words', 'gentle', 'else']) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_hopes";
ALTER TABLE "friends" ADD CONSTRAINT "friends_hopes"
    CHECK ("hopes" <@ ARRAY['closer', 'steady', 'back', 'gentle']) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_hopes";
