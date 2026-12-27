-- Missed days and the flame's days (specs/008-stars-streak "Tables"). The server works both out from what happened
-- (src/modules/streak/count.ts), so nobody's earlier days are filled in here: the first hourly run after this release
-- counts each person from their first catch-up, by the same rules as every day after. As in 0010: Prisma runs these
-- statements one by one, and a check on a table with rows is added NOT VALID and then validated.

-- CreateTable
CREATE TABLE "misses" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    -- The due day, or the promise's day, that passed. Late from the day after.
    "day" DATE NOT NULL,
    "reason" TEXT NOT NULL,
    -- The missed promise; empty for a due day.
    "bubble_id" UUID,
    -- The day being late ended and what ended it; both empty while it hasn't.
    "ended_on" DATE,
    "ended_by" TEXT,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "misses_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "misses_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    -- A friend of the same account, always.
    CONSTRAINT "misses_friend_id_user_id_fkey" FOREIGN KEY ("friend_id", "user_id") REFERENCES "friends"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "misses_bubble_id_fkey" FOREIGN KEY ("bubble_id") REFERENCES "bubbles"("id") ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT "misses_reason" CHECK ("reason" IN ('due_day', 'promise')),
    CONSTRAINT "misses_ended" CHECK (
        ("ended_on" IS NULL) = ("ended_by" IS NULL)
        AND ("ended_by" IS NULL OR "ended_by" IN ('caught_up', 'kept', 'cancelled', 'let_go', 'break', 'removed'))
        AND ("ended_on" IS NULL OR "ended_on" >= "day")
    )
);

-- One missed day per friend, never two (it leads with user_id, so it's that foreign key's index too).
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "misses_user_id_friend_id_day_key" ON "misses"("user_id", "friend_id", "day");

-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "misses_friend_id_idx" ON "misses"("friend_id");

-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "misses_bubble_id_idx" ON "misses"("bubble_id");

CREATE TRIGGER "misses_set_updated_at" BEFORE UPDATE ON "misses"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- One row per day of the flame, from the first catch-up. Replaces settled_days, which goes in a later release.
-- CreateTable
CREATE TABLE "streak_days" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "day" DATE NOT NULL,
    -- grew (nobody was late), paused, or out.
    "change" TEXT NOT NULL,
    -- The flame after the day; 0 while it's out.
    -- squawk-ignore prefer-bigint-over-int
    "count" INTEGER NOT NULL,
    -- For out: whose lateness put it out, and why. The friend is emptied if they're wiped.
    "friend_id" UUID,
    "why" TEXT,
    -- A friend was wiped after this day, so it can't be counted again.
    "fixed" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "streak_days_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "streak_days_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "streak_days_friend_id_fkey" FOREIGN KEY ("friend_id") REFERENCES "friends"("id") ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT "streak_days_change" CHECK (
        ("change" = 'out' AND "count" = 0 AND "why" IS NOT NULL AND "why" IN ('far_away', 'let_go', 'break', 'removed'))
        OR ("change" IN ('grew', 'paused') AND "count" >= 1 AND "why" IS NULL AND "friend_id" IS NULL)
    )
);

-- One row per day of yours (it leads with user_id, so it's that foreign key's index too).
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "streak_days_user_id_day_key" ON "streak_days"("user_id", "day");

-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "streak_days_friend_id_idx" ON "streak_days"("friend_id");

CREATE TRIGGER "streak_days_set_updated_at" BEFORE UPDATE ON "streak_days"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- The Nudge day a rhythm or break change counted, and the day a friend was deleted. Empty on rows from before this:
-- read as the day of `at` and `deleted_at`.
-- AlterTable
ALTER TABLE "friend_changes" ADD COLUMN "day" DATE;
-- AlterTable
ALTER TABLE "friends" ADD COLUMN "deleted_on" DATE;

-- Letting go of a missed promise is a change with Undo, like the others.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today', 'rerolled', 'promised', 'missed', 'friend_cancelled', 'let_go')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";
