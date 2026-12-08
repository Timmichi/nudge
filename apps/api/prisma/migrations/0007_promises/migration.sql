-- F4: promises (specs/005-promises, "The tables"). New bubble columns, one row of yours per friend on a promise, the
-- cancelled state, and bubble_changes (moves, call-offs and dones, for Undo and a promise's history).
-- Prisma 7 runs these statements one by one, not in one transaction: a statement that fails leaves the ones before it
-- applied (tried locally). So nothing here can fail on rows the release before writes meanwhile (see the backfill). Every
-- check is added NOT VALID and then validated, and every index is built CONCURRENTLY, so the tables are never locked
-- against writes for long.

-- AlterTable: all nullable or with a constant default, so existing rows need nothing. They stay optional: the running
-- F3 release (and a rollback to it) writes sample promises without them (specs/005-promises/plan.md, step 1). Readers
-- read a missing one as the backfill below fills it; the "set exactly for a promise" checks come in a later migration,
-- once no rollback target writes promises without them.
-- Only for Help and Meet up (bubbles_place, below).
ALTER TABLE "bubbles" ADD COLUMN "place" TEXT;
-- A promise's day as first set; never changes.
ALTER TABLE "bubbles" ADD COLUMN "first_day" DATE;
-- When it was first moved; empty = never moved.
ALTER TABLE "bubbles" ADD COLUMN "moved_at" TIMESTAMPTZ(3);
-- What it counted as when promised: follows every change before its day, stays put on its day.
ALTER TABLE "bubbles" ADD COLUMN "promised_counts_as" TEXT;
-- A promise made with Pick a new day points at the broken (or friend-cancelled) promise it makes up for.
ALTER TABLE "bubbles" ADD COLUMN "makes_up_for_bubble_id" UUID;
-- private is the only value in v1; v1.1 adds shared.
ALTER TABLE "bubbles" ADD COLUMN "visibility" TEXT NOT NULL DEFAULT 'private';
-- In Recently deleted since then.
ALTER TABLE "bubbles" ADD COLUMN "deleted_at" TIMESTAMPTZ(3);
-- Your local date this friend was promised (the bubble became a promise, or they were added).
ALTER TABLE "bubble_members" ADD COLUMN "promised_on" DATE;
-- What this row earned when done (kind and bonus), fixed then (until F7's star records). At most 120 a row, and a
-- total of millions a person would take thousands of years, so 32-bit is plenty for both.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "bubble_members" ADD COLUMN "stars_earned" INTEGER;
-- Stars of rows wiped for good (Delete now, the 30-day job), added before they go, so the total never drops.
-- squawk-ignore prefer-bigint-over-int
ALTER TABLE "users" ADD COLUMN "stars_from_wiped" INTEGER NOT NULL DEFAULT 0;

-- Promises already there (staging's samples) get what they'd have had: their day as the first day, their kind as the
-- promised kind, and the local date they were made as the day they were promised.
UPDATE "bubbles" SET "first_day" = "day", "promised_counts_as" = "counts_as"
WHERE "kind" = 'promise' AND "first_day" IS NULL;
UPDATE "bubble_members" p SET "promised_on" = (b."created_at" AT TIME ZONE u."time_zone")::date
FROM "bubbles" b, "users" u
WHERE b."id" = p."bubble_id" AND u."id" = p."user_id" AND b."kind" = 'promise' AND p."promised_on" IS NULL;

-- "We caught up" is a bubble of kind caught_up, made already done. Each of the three old checks below is replaced by a
-- wider one (as in 0004): everything it allowed is still allowed, so no guarantee is lost.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubbles" DROP CONSTRAINT "bubbles_kind";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_kind" CHECK ("kind" IN ('nudge', 'promise', 'caught_up')) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_kind";

-- A place is 1 to 200 characters, and only on Help or Meet up.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_place" CHECK (
    "place" IS NULL OR (char_length("place") BETWEEN 1 AND 200 AND "counts_as" IN ('help', 'meet_up'))
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_place";

-- The promised kind is one of the seven, like counts_as.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_promised_counts_as" CHECK (
    "promised_counts_as" IS NULL
    OR "promised_counts_as" IN ('text', 'call', 'think_of_them', 'play', 'give', 'help', 'meet_up')
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_promised_counts_as";

ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_visibility" CHECK ("visibility" = 'private') NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_visibility";

-- A promise never makes up for itself. Deleting the one it made up for leaves it a plain promise.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_makes_up_for_itself" CHECK ("makes_up_for_bubble_id" <> "id") NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_makes_up_for_itself";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_makes_up_for_bubble_id_fkey" FOREIGN KEY ("makes_up_for_bubble_id")
    REFERENCES "bubbles"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_makes_up_for_bubble_id_fkey";
-- The index for that foreign key. Not unique: each friend's part is made up once, so Sam's and later Priya's make-ups
-- can both point at the same promise.
-- CreateIndex
CREATE INDEX CONCURRENTLY "bubbles_makes_up_for_bubble_id_idx" ON "bubbles"("makes_up_for_bubble_id");

-- cancelled: called off before its day, at no cost.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_members" DROP CONSTRAINT "bubble_members_state";
ALTER TABLE "bubble_members" ADD CONSTRAINT "bubble_members_state" CHECK (
    "state" IN ('open', 'done', 'cancelled', 'skipped', 'missed', 'friend_cancelled', 'expired')
) NOT VALID;
ALTER TABLE "bubble_members" VALIDATE CONSTRAINT "bubble_members_state";

-- done always has the day it was done; "I went anyway" puts one on friend_cancelled too; nothing else has one.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_members" DROP CONSTRAINT "bubble_members_done_on";
ALTER TABLE "bubble_members" ADD CONSTRAINT "bubble_members_done_on" CHECK (
    ("state" <> 'done' OR "done_on" IS NOT NULL) AND ("done_on" IS NULL OR "state" IN ('done', 'friend_cancelled'))
) NOT VALID;
ALTER TABLE "bubble_members" VALIDATE CONSTRAINT "bubble_members_done_on";

-- One row of yours per friend on a bubble, and still only one with no friend (a promise to yourself): NULLS NOT
-- DISTINCT counts an empty friend as one value. Prisma can't say that, so it's written here by hand. The new index is
-- built before the old one goes (migration 0008), so there's never a moment with neither. It leads with bubble_id, so
-- it stays the index for that foreign key.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_members_bubble_id_user_id_friend_id_key"
    ON "bubble_members"("bubble_id", "user_id", "friend_id") NULLS NOT DISTINCT;

-- CreateTable: one row per move, call-off or done, written with it. Undo reads it; it's also a promise's moves.
CREATE TABLE "bubble_changes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "bubble_id" UUID NOT NULL,
    "kind" TEXT NOT NULL,
    -- The app's id for the action: a resend with it changes nothing, so a retry after Undo can't redo it. Required, so
    -- a write that forgot it can't slip past the unique key below (empty ids never clash).
    "action_id" UUID NOT NULL,
    -- Every value the action changed, before and after (a move with a new title keeps both).
    "old" JSONB NOT NULL,
    "new" JSONB NOT NULL,
    "undone_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "bubble_changes_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "bubble_changes_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "bubble_changes_bubble_id_fkey" FOREIGN KEY ("bubble_id") REFERENCES "bubbles"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "bubble_changes_kind" CHECK ("kind" IN ('moved', 'cancelled', 'done'))
);

-- A bubble's changes, newest last (Undo, the move history).
-- CreateIndex
CREATE INDEX CONCURRENTLY "bubble_changes_bubble_id_created_at_idx" ON "bubble_changes"("bubble_id", "created_at");
-- One change per action of yours; it leads with user_id, so it's also the index for that foreign key.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_changes_user_id_action_id_key" ON "bubble_changes"("user_id", "action_id");

-- OLD.* and NEW.*, not OLD and NEW as on the other tables: this table has columns called old and new.
CREATE TRIGGER "bubble_changes_set_updated_at" BEFORE UPDATE ON "bubble_changes"
    FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION "set_updated_at"();
