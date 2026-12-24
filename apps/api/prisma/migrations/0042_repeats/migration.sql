-- F12: repeats (specs/016-repeats, plan.md "Tables"; Tim approved them, 2026-12-23). A regular is a rule ("Gym with
-- June, every Tuesday") that makes one promise or reminder for each date it names. Nothing writes these yet.
-- 0041 is taken by notes (#1019). As in 0010: Prisma runs these statements one by one; every check and key on a table
-- with rows is added NOT VALID and then validated, and every index on one is built CONCURRENTLY.

-- CreateTable
CREATE TABLE "regulars" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "makes" TEXT NOT NULL,
    -- The repeat (src/rules/repeats.ts): every day; every week or every 2 weeks on these weekdays (0 Sunday to 6
    -- Saturday); or every month on this day, the last day of a shorter month. The checks below keep the numbers small.
    "every" TEXT NOT NULL,
    -- squawk-ignore prefer-bigint-over-int
    "interval" INTEGER NOT NULL DEFAULT 1,
    -- squawk-ignore prefer-bigint-over-int
    "weekdays" INTEGER[],
    -- squawk-ignore prefer-bigint-over-int
    "month_day" INTEGER,
    -- The first date asked for, and the last day one can fall on (empty = Never ends).
    "starts_on" DATE NOT NULL,
    "ends_on" DATE,
    -- What each date's promise or reminder says.
    "text" TEXT NOT NULL,
    "details" TEXT NOT NULL DEFAULT '',
    "counts_as" TEXT,
    "place" TEXT,
    -- Clock time; empty = any time.
    "time" TIME(0),
    -- Remind me for every date, and its pings: empty = each date's default, else [{ daysBefore, time }].
    "remind_on" BOOLEAN NOT NULL DEFAULT true,
    "pings" JSONB,
    -- The last day its dates are made up to, so the nightly job goes on from there.
    "made_through" DATE,
    -- Stop repeating.
    "ended_at" TIMESTAMPTZ(3),
    -- The app's id for the request that made it: a resend makes nothing twice.
    "action_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "regulars_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "regulars_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    -- Only a promise counts as something and has a place, and it always counts as something.
    CONSTRAINT "regulars_makes" CHECK (
        ("makes" = 'promise' AND "counts_as" IS NOT NULL)
        OR ("makes" = 'reminder' AND "counts_as" IS NULL AND "place" IS NULL)
    ),
    -- "is not null" on each part: a CHECK lets through what comes out as null.
    CONSTRAINT "regulars_repeat" CHECK (
        ("every" = 'day' AND "interval" = 1 AND "weekdays" IS NULL AND "month_day" IS NULL)
        OR ("every" = 'week' AND "interval" IN (1, 2) AND "month_day" IS NULL AND "weekdays" IS NOT NULL
            AND cardinality("weekdays") BETWEEN 1 AND 7 AND "weekdays" <@ ARRAY[0, 1, 2, 3, 4, 5, 6])
        OR ("every" = 'month' AND "interval" = 1 AND "weekdays" IS NULL AND "month_day" IS NOT NULL
            AND "month_day" BETWEEN 1 AND 31)
    ),
    CONSTRAINT "regulars_ends_on" CHECK ("ends_on" >= "starts_on"),
    -- The API holds a promise to 40 characters and a reminder to 140, as a person counts them; this is the backstop, as
    -- on bubbles.
    CONSTRAINT "regulars_text_length" CHECK (char_length("text") BETWEEN 1 AND 160),
    CONSTRAINT "regulars_details_length" CHECK (char_length("details") <= 2000),
    CONSTRAINT "regulars_counts_as" CHECK (
        "counts_as" IN ('text', 'call', 'think_of_them', 'play', 'give', 'help', 'meet_up')
    ),
    CONSTRAINT "regulars_place" CHECK (
        "place" IS NULL OR (char_length("place") BETWEEN 1 AND 200 AND "counts_as" IN ('help', 'meet_up'))
    ),
    CONSTRAINT "regulars_pings" CHECK (jsonb_typeof("pings") = 'array')
);
-- It leads with user_id, so it's also the index for that foreign key. A new table is empty: nothing waits on its index.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "regulars_user_id_action_id_key" ON "regulars"("user_id", "action_id");
-- So a friend on a rule can point at the rule and its owner together, below.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "regulars_id_user_id_key" ON "regulars"("id", "user_id");
CREATE TRIGGER "regulars_set_updated_at" BEFORE UPDATE ON "regulars"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: who a rule is with: 1 to 5 friends for a promise, none or one for a reminder (the API counts them).
CREATE TABLE "regular_friends" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "regular_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "regular_friends_pkey" PRIMARY KEY ("id"),
    -- (rule, you) must be one of your own rules, and (friend, you) one of your own friends.
    CONSTRAINT "regular_friends_regular_id_user_id_fkey" FOREIGN KEY ("regular_id", "user_id") REFERENCES "regulars"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "regular_friends_friend_id_user_id_fkey" FOREIGN KEY ("friend_id", "user_id") REFERENCES "friends"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE
);
-- Each friend once; it leads with regular_id, so it's also the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "regular_friends_regular_id_friend_id_key" ON "regular_friends"("regular_id", "friend_id");
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "regular_friends_friend_id_idx" ON "regular_friends"("friend_id");
CREATE TRIGGER "regular_friends_set_updated_at" BEFORE UPDATE ON "regular_friends"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- AlterTable: the rule that made a promise or a reminder, and the rule's date it was made for, which stays when the
-- promise is moved. Empty on every row there is now. If the rule goes, the row stays and its regular_id is emptied.
ALTER TABLE "bubbles" ADD COLUMN "regular_id" UUID;
ALTER TABLE "bubbles" ADD COLUMN "regular_day" DATE;
ALTER TABLE "reminders" ADD COLUMN "regular_id" UUID;
ALTER TABLE "reminders" ADD COLUMN "regular_day" DATE;

ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_regular_day" CHECK ("regular_id" IS NULL OR "regular_day" IS NOT NULL) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_regular_day";
ALTER TABLE "reminders" ADD CONSTRAINT "reminders_regular_day" CHECK ("regular_id" IS NULL OR "regular_day" IS NOT NULL) NOT VALID;
ALTER TABLE "reminders" VALIDATE CONSTRAINT "reminders_regular_day";

ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_regular_id_fkey" FOREIGN KEY ("regular_id")
    REFERENCES "regulars"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_regular_id_fkey";
ALTER TABLE "reminders" ADD CONSTRAINT "reminders_regular_id_fkey" FOREIGN KEY ("regular_id")
    REFERENCES "regulars"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "reminders" VALIDATE CONSTRAINT "reminders_regular_id_fkey";

-- One promise or reminder for each date of a rule, however often the job runs. Also the index for each foreign key.
-- If one is cut short, Postgres keeps a half-made index: drop it by name, run `prisma migrate resolve --rolled-back
-- 0042_repeats` after undoing the statements above it, and deploy again.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubbles_regular_id_regular_day_key"
    ON "bubbles"("regular_id", "regular_day") WHERE "regular_id" IS NOT NULL;
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "reminders_regular_id_regular_day_key"
    ON "reminders"("regular_id", "regular_day") WHERE "regular_id" IS NOT NULL;
