-- F7: stars and streak (specs/008-stars-streak, "The tables"). The star ledger (star_events), filled from what every
-- row has earned so far; the check-in's days and the settled days the streak is worked out from; what the app last
-- showed of the streak; and the pip reasons the settling code writes.
-- As in 0007: Prisma 7 runs these statements one by one, not in one transaction; every check on an existing table is
-- added NOT VALID and then validated, and every index on one is built CONCURRENTLY. Expand-only: stars_earned and
-- stars_from_wiped stay, still written, until a later contract migration (spec, "Moving to the ledger").

-- AlterTable: all nullable or with a constant default, so existing rows need nothing.
-- The streak the app last showed, so the number ticks up on the next open.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "users" ADD COLUMN "streak_seen" INTEGER NOT NULL DEFAULT 0;
-- Set when settling ends a streak: {"on": the day it ended, "from": the streak it ended, "best": the best streak}.
-- POST /streak/seen clears it only when its day matches, so the lost sheet shows once.
ALTER TABLE "users" ADD COLUMN "streak_lost" JSONB;
-- The Monday of the week "Full week ★" last played.
ALTER TABLE "users" ADD COLUMN "full_week_shown_on" DATE;
-- The broken promise or kept thing a pip change was for; a pointer only, emptied if the bubble is wiped.
ALTER TABLE "pip_changes" ADD COLUMN "bubble_id" UUID;

ALTER TABLE "users" ADD CONSTRAINT "users_streak_seen" CHECK ("streak_seen" >= 0) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_streak_seen";
ALTER TABLE "users" ADD CONSTRAINT "users_streak_lost" CHECK (
    "streak_lost" IS NULL OR (
        -- ?& first: with a key missing, the type checks below would be null, which a check lets through.
        jsonb_typeof("streak_lost") = 'object' AND "streak_lost" ?& array['on', 'from', 'best']
        AND jsonb_typeof("streak_lost"->'on') = 'string'
        AND ("streak_lost"->>'on') ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
        AND jsonb_typeof("streak_lost"->'from') = 'number'
        AND jsonb_typeof("streak_lost"->'best') = 'number'
    )
) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_streak_lost";
ALTER TABLE "users" ADD CONSTRAINT "users_full_week_shown_on" CHECK (extract(isodow FROM "full_week_shown_on") = 1) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_full_week_shown_on";

-- The reasons the settling code writes (spec F7, pips). Replaces the old check with a wider one, as in 0007.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "pip_changes" DROP CONSTRAINT "pip_changes_reason";
ALTER TABLE "pip_changes" ADD CONSTRAINT "pip_changes_reason" CHECK (
    "reason" IN ('new_friend', 'broken_promise', 'rhythm_ran_out', 'overdue', 'earned', 'made_up')
) NOT VALID;
ALTER TABLE "pip_changes" VALIDATE CONSTRAINT "pip_changes_reason";
ALTER TABLE "pip_changes" ADD CONSTRAINT "pip_changes_bubble_id_fkey" FOREIGN KEY ("bubble_id")
    REFERENCES "bubbles"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "pip_changes" VALIDATE CONSTRAINT "pip_changes_bubble_id_fkey";
-- CreateIndex
CREATE INDEX CONCURRENTLY "pip_changes_bubble_id_idx" ON "pip_changes"("bubble_id");

-- CreateTable: the star ledger, one row per time stars are earned; totals are sums of amount.
CREATE TABLE "star_events" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    -- Who it was for; empty for a promise to yourself (and on the wiped row). No foreign key: a wiped friend's rows
    -- stay theirs, so they never look like promises to yourself and the ledger never loses them.
    "friend_id" UUID,
    -- Emptied if the bubble is ever wiped; the row and its stars stay.
    "bubble_id" UUID,
    -- kind (the kind's stars) or kept_your_word (the bonus).
    "reason" TEXT NOT NULL,
    -- What it was worth before any limit (a friend's day is its biggest worth), and what it paid. At most 120
    -- a row, and a total of millions a person would take thousands of years, so 32-bit is plenty.
    -- squawk-ignore prefer-bigint-over-int
    "worth" INTEGER NOT NULL,
    -- squawk-ignore prefer-bigint-over-int
    "amount" INTEGER NOT NULL,
    -- What the bubble counted as, copied, so the row never needs the bubble. Empty on the wiped row.
    "kind" TEXT,
    -- bubble, or wiped: the stars kept from rows wiped before the ledger (users.stars_from_wiped).
    "source" TEXT NOT NULL,
    -- Your date it counts on; empty on the wiped row, so no week counts it.
    "day" DATE,
    -- Done order: each part's later than every one before it, so the rows of one keep (one per friend) never tie. A
    -- part's kind and Kept your word rows share theirs, which keeps them together once their bubble is wiped.
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "star_events_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "star_events_reason" CHECK ("reason" IN ('kind', 'kept_your_word')),
    CONSTRAINT "star_events_amount" CHECK ("amount" >= 0 AND "amount" <= "worth"),
    CONSTRAINT "star_events_kind" CHECK (
        "kind" IS NULL OR "kind" IN ('text', 'call', 'think_of_them', 'play', 'give', 'help', 'meet_up')
    ),
    -- A bubble's row has its kind and day; the wiped row is only an amount.
    CONSTRAINT "star_events_source" CHECK (
        ("source" = 'bubble' AND "kind" IS NOT NULL AND "day" IS NOT NULL)
        OR ("source" = 'wiped' AND "reason" = 'kind' AND "kind" IS NULL AND "day" IS NULL AND "bubble_id" IS NULL
            AND "friend_id" IS NULL)
    )
);

-- At most one row per bubble, friend and reason of yours (an empty friend counting as one value), while the bubble is
-- there: a wiped bubble's rows all lose it, so they can't clash. It leads with user_id, so it's also the index for
-- that foreign key. The table is created above in this migration, so it is empty: nothing waits on the indexes.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "star_events_user_id_bubble_id_friend_id_reason_key"
    ON "star_events"("user_id", "bubble_id", "friend_id", "reason") NULLS NOT DISTINCT WHERE "bubble_id" IS NOT NULL;
-- One wiped row per person.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "star_events_wiped_key" ON "star_events"("user_id") WHERE "source" = 'wiped';
-- Your week's and day's stars.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "star_events_user_id_day_idx" ON "star_events"("user_id", "day");
-- The index for the bubble's foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "star_events_bubble_id_idx" ON "star_events"("bubble_id");

CREATE TRIGGER "star_events_set_updated_at" BEFORE UPDATE ON "star_events"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- The ledger from what's there now, in one statement so both halves read the same moment (a wipe can't land between
-- them and be counted twice or not at all): one kind row per row that has earned stars (worth and amount both what it
-- earned, bonus included, counted on the day it was done), and one wiped row per person with stars from wiped rows.
-- Anything the release before writes or undoes after this, task 2 reconciles before the total switches to the ledger.
INSERT INTO "star_events" ("user_id", "friend_id", "bubble_id", "reason", "worth", "amount", "kind", "source", "day", "created_at")
SELECT p."user_id", p."friend_id", p."bubble_id", 'kind', p."stars_earned", p."stars_earned", b."counts_as", 'bubble',
       -- Every row with stars has its done day (bubble_members_done_on); the day it was written stands in otherwise,
       -- so no stars are ever left out.
       coalesce(p."done_on", (p."updated_at" AT TIME ZONE u."time_zone")::date), p."updated_at"
FROM "bubble_members" p
JOIN "bubbles" b ON b."id" = p."bubble_id"
JOIN "users" u ON u."id" = p."user_id"
WHERE p."stars_earned" IS NOT NULL
UNION ALL
SELECT u."id", NULL, NULL, 'kind', u."stars_from_wiped", u."stars_from_wiped", NULL, 'wiped', NULL, CURRENT_TIMESTAMP
FROM "users" u
WHERE u."stars_from_wiped" > 0;

-- The ledger's foreign keys come after the copy, so a bubble or account deleted for good while the release before
-- still serves can't make the copy fail halfway: adding them waits for any such delete to finish, from then on a delete
-- empties the bubble (or takes the account's rows) itself, and the copy's rows left pointing at one already gone are
-- put right before the keys are checked. A wiped bubble's rows keep their stars, as every wipe does.
ALTER TABLE "star_events" ADD CONSTRAINT "star_events_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE NOT VALID;
ALTER TABLE "star_events" ADD CONSTRAINT "star_events_bubble_id_fkey" FOREIGN KEY ("bubble_id") REFERENCES "bubbles"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
UPDATE "star_events" e SET "bubble_id" = NULL WHERE e."bubble_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "bubbles" b WHERE b."id" = e."bubble_id");
DELETE FROM "star_events" e WHERE NOT EXISTS (SELECT 1 FROM "users" u WHERE u."id" = e."user_id");
ALTER TABLE "star_events" VALIDATE CONSTRAINT "star_events_user_id_fkey";
ALTER TABLE "star_events" VALIDATE CONSTRAINT "star_events_bubble_id_fkey";

-- CreateTable: one row per day that had something waiting for the check-in.
CREATE TABLE "check_in_days" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "day" DATE NOT NULL,
    -- Empty until the check-in first shows it (a day nobody came back to never is).
    "first_shown_at" TIMESTAMPTZ(3),
    -- First shown + 12 h, never past 7 days after the day ended.
    "closes_at" TIMESTAMPTZ(3),
    "settled_at" TIMESTAMPTZ(3),
    -- submit, closed (settled as it stood at closes_at) or unvisited (nobody came back within 7 days).
    "settled_by" TEXT,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "check_in_days_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "check_in_days_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "check_in_days_shown" CHECK (
        ("first_shown_at" IS NULL) = ("closes_at" IS NULL) AND ("closes_at" IS NULL OR "closes_at" >= "first_shown_at")
    ),
    CONSTRAINT "check_in_days_settled" CHECK (
        ("settled_at" IS NULL) = ("settled_by" IS NULL)
        AND ("settled_by" IS NULL OR "settled_by" IN ('submit', 'closed', 'unvisited'))
    )
);

-- One row per day of yours; it leads with user_id, so it's also the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "check_in_days_user_id_day_key" ON "check_in_days"("user_id", "day");

CREATE TRIGGER "check_in_days_set_updated_at" BEFORE UPDATE ON "check_in_days"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: one row per settled day; append-only. The streak, the best streak, days showed up, the at-risk flame
-- and the month ring are all worked out from it (it replaced strike, 2026-12-14).
CREATE TABLE "settled_days" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "day" DATE NOT NULL,
    -- showed_up, quiet or missed.
    "result" TEXT NOT NULL,
    -- For a missed day, what was left or broke, copied so the row never needs them: a list of
    -- {"title": …, "how": "unanswered" | "broken"}, for the streak sheet's "'Bring Noah some soup' wasn't answered"
    -- and "broke Basketball with Sam". Empty on every other day.
    "left_open" JSONB NOT NULL DEFAULT '[]',
    "settled_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "settled_days_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "settled_days_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "settled_days_result" CHECK ("result" IN ('showed_up', 'quiet', 'missed')),
    CONSTRAINT "settled_days_left_open" CHECK (
        jsonb_typeof("left_open") = 'array' AND ("result" = 'missed' OR "left_open" = '[]'::jsonb)
    )
);

-- One row per day of yours; it leads with user_id, so it's also the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "settled_days_user_id_day_key" ON "settled_days"("user_id", "day");

CREATE TRIGGER "settled_days_set_updated_at" BEFORE UPDATE ON "settled_days"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
