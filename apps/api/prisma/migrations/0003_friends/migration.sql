-- F2: friends, their pips history and the history of changes made by hand (specs/003-friends), and updated_at on
-- users, so every table has created_at and updated_at (founder, 2026-12-06). Everything is
-- yours: user_id cascades from users, and each history row also cascades from its friend. Checks hold the limits
-- even if a bug in the API skips its own validation. Foreign keys are inline because the tables are new.

-- updated_at moves on every real change to a row. The API writes with plain SQL, so the database does it, not Prisma:
-- one function, and a trigger on every table. "WHEN (OLD IS DISTINCT FROM NEW)" skips updates that change nothing,
-- such as the app saving the same time zone each time it opens.
CREATE FUNCTION "set_updated_at"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW."updated_at" = now();
    RETURN NEW;
END;
$$;

-- AlterTable: a constant-per-statement default, so existing rows are filled without rewriting the table.
ALTER TABLE "users" ADD COLUMN "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP;
CREATE TRIGGER "users_set_updated_at" BEFORE UPDATE ON "users"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable
-- Its INTEGER columns are small numbers with CHECK limits (pips 1 to 5, days 1 to 365, month and day), never ids,
-- so 32-bit is plenty: each carries its own squawk-ignore, because Squawk reports the column, not the statement.
CREATE TABLE "friends" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    -- squawk-ignore prefer-bigint-over-int
    "rhythm_days" INTEGER,
    "last_caught_up_on" DATE,
    -- squawk-ignore prefer-bigint-over-int
    "pips" INTEGER NOT NULL DEFAULT 3,
    -- squawk-ignore prefer-bigint-over-int
    "birthday_month" INTEGER,
    -- squawk-ignore prefer-bigint-over-int
    "birthday_day" INTEGER,
    -- squawk-ignore prefer-bigint-over-int
    "birthday_year" INTEGER,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "friends_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "friends_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "friends_name_length" CHECK (char_length("name") BETWEEN 1 AND 60),
    CONSTRAINT "friends_rhythm_days_range" CHECK ("rhythm_days" BETWEEN 1 AND 365),
    CONSTRAINT "friends_pips_range" CHECK ("pips" BETWEEN 1 AND 5),
    -- A birthday is a month and a day together, or nothing; the year is optional but never alone. The IS NOT NULLs
    -- matter: a check that comes out NULL passes, so "month BETWEEN 1 AND 12" alone would let a month in with no day.
    CONSTRAINT "friends_birthday" CHECK (
        ("birthday_month" IS NULL AND "birthday_day" IS NULL AND "birthday_year" IS NULL)
        OR ("birthday_month" IS NOT NULL AND "birthday_day" IS NOT NULL
            AND "birthday_month" BETWEEN 1 AND 12 AND "birthday_day" BETWEEN 1 AND 31
            AND ("birthday_year" IS NULL OR "birthday_year" BETWEEN 1900 AND 9999))
    )
);

-- CreateTable
-- Its INTEGER columns are small numbers with CHECK limits (pips 1 to 5, days 1 to 365, month and day), never ids,
-- so 32-bit is plenty: each carries its own squawk-ignore, because Squawk reports the column, not the statement.
CREATE TABLE "pip_changes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    -- squawk-ignore prefer-bigint-over-int
    "from_pips" INTEGER,
    -- squawk-ignore prefer-bigint-over-int
    "to_pips" INTEGER NOT NULL,
    "reason" TEXT NOT NULL,
    "at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "pip_changes_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "pip_changes_friend_id_fkey" FOREIGN KEY ("friend_id") REFERENCES "friends"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "pip_changes_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "pip_changes_pips_range" CHECK ("to_pips" BETWEEN 1 AND 5 AND ("from_pips" IS NULL OR "from_pips" BETWEEN 1 AND 5)),
    -- F7 adds the other reasons.
    CONSTRAINT "pip_changes_reason" CHECK ("reason" IN ('new_friend'))
);

-- CreateTable
CREATE TABLE "friend_changes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    "kind" TEXT NOT NULL,
    "from_value" TEXT,
    "to_value" TEXT,
    "at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "friend_changes_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "friend_changes_friend_id_fkey" FOREIGN KEY ("friend_id") REFERENCES "friends"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "friend_changes_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    -- Tags add tag_added and tag_removed.
    CONSTRAINT "friend_changes_kind" CHECK ("kind" IN ('rhythm'))
);

-- Every query starts from "my friends" or "this friend's history" (specs/003-friends, "Indexes"), and every foreign
-- key column leads an index, so deleting an account or a friend never scans a whole table.
-- CreateIndex
-- The table is created above in this migration, so it is empty: nothing waits on the index.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "friends_user_id_idx" ON "friends"("user_id");

-- CreateIndex
-- The table is created above in this migration, so it is empty: nothing waits on the index.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "pip_changes_user_id_idx" ON "pip_changes"("user_id");

-- CreateIndex
-- The table is created above in this migration, so it is empty: nothing waits on the index.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "pip_changes_friend_id_at_idx" ON "pip_changes"("friend_id", "at");

-- CreateIndex
-- The table is created above in this migration, so it is empty: nothing waits on the index.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "friend_changes_user_id_idx" ON "friend_changes"("user_id");

-- CreateIndex
-- The table is created above in this migration, so it is empty: nothing waits on the index.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "friend_changes_friend_id_at_idx" ON "friend_changes"("friend_id", "at");

CREATE TRIGGER "friends_set_updated_at" BEFORE UPDATE ON "friends"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
CREATE TRIGGER "pip_changes_set_updated_at" BEFORE UPDATE ON "pip_changes"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
CREATE TRIGGER "friend_changes_set_updated_at" BEFORE UPDATE ON "friend_changes"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
