-- F5: nudges from Nudge (specs/006-nudges, "The tables"). A rhythm nudge's due day and rerolls, whose words a title
-- is, the not_needed state and the key that stops the nightly job making a nudge twice, Skip and Not today for Undo,
-- each friend's nudge settings, how far the job has got, and one row per AI call for the caps and the bill.
-- As in 0007: Prisma 7 runs these statements one by one, not in one transaction; every check is added NOT VALID and
-- then validated, and every index is built CONCURRENTLY.

-- AlterTable: all nullable or with a constant default, so existing rows need nothing.
-- Whose words the title is: Nudge's until you edit it or make it yourself; a reroll makes it nudge again.
ALTER TABLE "bubbles" ADD COLUMN "written_by" TEXT NOT NULL DEFAULT 'you';
-- 3 on a new rhythm nudge; empty on everything else.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "bubbles" ADD COLUMN "rerolls_left" INTEGER;
-- A rhythm nudge's due day ("DUE MON"); `day` is now the board it's on. Required on one, empty on everything else.
ALTER TABLE "bubbles" ADD COLUMN "due_on" DATE;
-- What a nudge from Nudge is for, so the job never makes it twice: rhythm:<friend id> or
-- birthday:<friend id>:<year>:before|day. Empty on everything else.
ALTER TABLE "bubble_members" ADD COLUMN "nudge_key" TEXT;
-- Nudges a day for this friend (1 to 3), and whether their birthday makes nudges.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "friends" ADD COLUMN "nudges_a_day" INTEGER NOT NULL DEFAULT 1;
ALTER TABLE "friends" ADD COLUMN "birthday_nudges" BOOLEAN NOT NULL DEFAULT true;
-- A "more often" rhythm change: the due day it set, used until the next catch-up starts the clock again.
ALTER TABLE "friends" ADD COLUMN "rhythm_due_on" DATE;
-- A "less often" rhythm change: the rhythm that takes over at the next catch-up.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "friends" ADD COLUMN "next_rhythm_days" INTEGER;
-- The last of your days the nightly job finished.
ALTER TABLE "users" ADD COLUMN "nudges_made_for" DATE;
-- Next day's count (staging and local only; production always uses 0).
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "users" ADD COLUMN "days_ahead" INTEGER NOT NULL DEFAULT 0;

ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_written_by" CHECK ("written_by" IN ('nudge', 'you')) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_written_by";

-- Rerolls only on a rhythm nudge (a promise made from one drops them), 0 to 3.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_rerolls_left" CHECK (
    "rerolls_left" IS NULL OR ("rerolls_left" BETWEEN 0 AND 3 AND "kind" = 'nudge' AND "nudge_type" = 'rhythm')
) NOT VALID;

-- A due day exactly on a rhythm nudge: required there, refused on everything else (a promise made from one drops it).
-- Added before the backfill below, so a rhythm nudge the release before writes meanwhile (staging's sample button) is
-- refused rather than slipping in without one and failing the validation. Until the new release is live (and after a
-- rollback to the one before), that release's sample button and its Promise on a rhythm nudge are refused too: it
-- doesn't know these columns. Only staging has rhythm nudges so far (its samples), so that's the whole cost.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_due_on" CHECK (
    ("kind" = 'nudge' AND "nudge_type" = 'rhythm') = ("due_on" IS NOT NULL)
) NOT VALID;

-- Rhythm nudges already there (staging's samples): F3 kept the due day in `day`, so it moves across, with a new rhythm
-- nudge's 3 rerolls. A rhythm nudge with no day (none is made that way) takes your local date it was made, as 0007
-- does. Every nudge so far is a sample, in Nudge's words.
UPDATE "bubbles" b SET "due_on" = coalesce(b."day", (b."created_at" AT TIME ZONE u."time_zone")::date), "rerolls_left" = 3
FROM "bubble_members" p, "users" u
WHERE p."bubble_id" = b."id" AND u."id" = p."user_id"
    AND b."kind" = 'nudge' AND b."nudge_type" = 'rhythm' AND b."due_on" IS NULL;
UPDATE "bubbles" SET "written_by" = 'nudge' WHERE "kind" = 'nudge' AND "written_by" = 'you';

ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_rerolls_left";
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_due_on";

-- not_needed: a rhythm nudge something else made unnecessary (another catch-up, a rhythm change). Replaces the old
-- check with a wider one, as in 0007.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_members" DROP CONSTRAINT "bubble_members_state";
ALTER TABLE "bubble_members" ADD CONSTRAINT "bubble_members_state" CHECK (
    "state" IN ('open', 'done', 'cancelled', 'skipped', 'missed', 'friend_cancelled', 'expired', 'not_needed')
) NOT VALID;
ALTER TABLE "bubble_members" VALIDATE CONSTRAINT "bubble_members_state";

-- A key is one of the two shapes and names this row's own friend, so a misspelt or mismatched key can't slip past
-- the unique indexes below.
ALTER TABLE "bubble_members" ADD CONSTRAINT "bubble_members_nudge_key" CHECK (
    "nudge_key" IS NULL OR (
        "nudge_key" ~ '^(rhythm:[^:]+|birthday:[^:]+:[0-9]{4}:(before|day))$'
        AND "friend_id" IS NOT NULL AND split_part("nudge_key", ':', 2) = "friend_id"::text
    )
) NOT VALID;
ALTER TABLE "bubble_members" VALIDATE CONSTRAINT "bubble_members_nudge_key";

-- At most one open rhythm nudge per friend; once it closes, the next stretch's can take the key.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_members_open_rhythm_key"
    ON "bubble_members"("nudge_key") WHERE "state" = 'open' AND "nudge_key" LIKE 'rhythm:%';
-- Each birthday nudge once, ever: an answered one never comes back that year.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_members_birthday_key"
    ON "bubble_members"("nudge_key") WHERE "nudge_key" LIKE 'birthday:%';

-- Skip and Not today are changes too, so both have Undo.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_changes" DROP CONSTRAINT "bubble_changes_kind";
ALTER TABLE "bubble_changes" ADD CONSTRAINT "bubble_changes_kind" CHECK (
    "kind" IN ('moved', 'cancelled', 'done', 'skipped', 'not_today')
) NOT VALID;
ALTER TABLE "bubble_changes" VALIDATE CONSTRAINT "bubble_changes_kind";

ALTER TABLE "friends" ADD CONSTRAINT "friends_nudges_a_day" CHECK ("nudges_a_day" BETWEEN 1 AND 3) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_nudges_a_day";
-- The same limits as rhythm_days.
ALTER TABLE "friends" ADD CONSTRAINT "friends_next_rhythm_days_range" CHECK ("next_rhythm_days" BETWEEN 1 AND 365) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_next_rhythm_days_range";

ALTER TABLE "users" ADD CONSTRAINT "users_days_ahead" CHECK ("days_ahead" >= 0) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_days_ahead";

-- CreateTable: one row per call to the model, for the daily and monthly caps and the bill. No words, only counts.
-- Deleting an account keeps its calls (they were spent) without saying whose they were.
CREATE TABLE "ai_calls" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID,
    "purpose" TEXT NOT NULL,
    "model" TEXT NOT NULL,
    -- Tokens of one call, far below 2 billion.
    -- squawk-ignore prefer-bigint-over-int
    "input_tokens" INTEGER NOT NULL,
    -- squawk-ignore prefer-bigint-over-int
    "output_tokens" INTEGER NOT NULL,
    -- Dollars, exact: worked out from the tokens and the price list in code, rounded only for display.
    "cost_usd" NUMERIC NOT NULL,
    -- Only answered calls count towards the caps; capped is a call the caps stopped before it was sent.
    "result" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ai_calls_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "ai_calls_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE,
    -- F9 adds tell and draft, F8 notes.
    CONSTRAINT "ai_calls_purpose" CHECK ("purpose" IN ('nightly_ideas', 'reroll')),
    CONSTRAINT "ai_calls_result" CHECK ("result" IN ('ok', 'failed', 'refused', 'bad_answer', 'capped')),
    CONSTRAINT "ai_calls_counts" CHECK ("input_tokens" >= 0 AND "output_tokens" >= 0 AND "cost_usd" >= 0)
);

-- Your calls today (the daily cap); it leads with user_id, so it's also the index for that foreign key.
-- CreateIndex
CREATE INDEX CONCURRENTLY "ai_calls_user_id_created_at_idx" ON "ai_calls"("user_id", "created_at");
-- Everyone's calls this month (the monthly cap).
-- CreateIndex
CREATE INDEX CONCURRENTLY "ai_calls_created_at_idx" ON "ai_calls"("created_at");

CREATE TRIGGER "ai_calls_set_updated_at" BEFORE UPDATE ON "ai_calls"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
