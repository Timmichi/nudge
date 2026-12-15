-- F6: Show up now (specs/007-hold-drop, "The tables"). A Text bubble's AI draft, counted per bubble and recognised
-- when resent; the latest draft kept on the bubble so a lost answer can be sent again with no second call; and the
-- note and note tag tables (nudge-rebuild-spec section 5), so "Anything to remember about Noah?" saves a line in
-- today's note tagged to Noah. F8 adds the Notes page on top.
-- As in 0007: Prisma 7 runs these statements one by one, not in one transaction; every check on an existing table is
-- added NOT VALID and then validated, and every index on one is built CONCURRENTLY.

-- AlterTable: all nullable, so existing rows need nothing.
-- The Text bubble a draft call was for; emptied if the bubble is ever wiped (the call still counts).
ALTER TABLE "ai_calls" ADD COLUMN "bubble_id" UUID;
-- The app's id for the draft request, so a resend is recognised. Several rows can share one: a failed call is tried
-- again with the same id.
ALTER TABLE "ai_calls" ADD COLUMN "action_id" UUID;
-- The latest Text draft (up to 500 characters) and the friend it's for. Your own data, like the title; cleared when
-- the bubble is done or deleted.
ALTER TABLE "bubbles" ADD COLUMN "draft_text" TEXT;
ALTER TABLE "bubbles" ADD COLUMN "draft_friend_id" UUID;

-- text_draft joins the purposes. Replaces the old check with a wider one, as in 0011.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK ("purpose" IN ('nightly_nudges', 'reroll', 'text_draft')) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";
-- Every draft call has its actionId, and only draft calls have a bubble or an actionId.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_text_draft" CHECK (
    ("purpose" = 'text_draft') = ("action_id" IS NOT NULL) AND ("bubble_id" IS NULL OR "purpose" = 'text_draft')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_text_draft";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_bubble_id_fkey" FOREIGN KEY ("bubble_id")
    REFERENCES "bubbles"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_bubble_id_fkey";
-- A bubble's draft calls (counted per bubble) and the index for that foreign key.
-- CreateIndex
CREATE INDEX CONCURRENTLY "ai_calls_bubble_id_idx" ON "ai_calls"("bubble_id");

-- A draft is 1 to 500 characters and always has its friend; the friend may be emptied if they're ever wiped, and the
-- words then stay unused until the next draft.
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_draft" CHECK (
    ("draft_text" IS NULL OR char_length("draft_text") BETWEEN 1 AND 500)
    AND ("draft_friend_id" IS NULL OR "draft_text" IS NOT NULL)
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_draft";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_draft_friend_id_fkey" FOREIGN KEY ("draft_friend_id")
    REFERENCES "friends"("id") ON DELETE SET NULL ON UPDATE CASCADE NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_draft_friend_id_fkey";
-- CreateIndex
CREATE INDEX CONCURRENTLY "bubbles_draft_friend_id_idx" ON "bubbles"("draft_friend_id");

-- CreateTable: one note per person per day, titled with the date. The body is its lines in order, each
-- {"id": a uuid, "text": the line}; a line keeps its id when the note is edited, so a tag never moves.
CREATE TABLE "notes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    -- Your local date (the Nudge day it was written on).
    "day" DATE NOT NULL,
    "title" TEXT NOT NULL,
    "body" JSONB NOT NULL DEFAULT '[]',
    -- In Recently deleted since then (30 days).
    "deleted_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "notes_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "notes_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "notes_title" CHECK (char_length("title") BETWEEN 1 AND 100),
    CONSTRAINT "notes_body" CHECK (jsonb_typeof("body") = 'array')
);
-- One note per person per day; it leads with user_id, so it's also the index for that foreign key. A new table is
-- empty: nothing waits on its indexes.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "notes_user_id_day_key" ON "notes"("user_id", "day");
-- (id, user_id), so a tag can only point at one of your own notes.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "notes_id_user_id_key" ON "notes"("id", "user_id");
CREATE TRIGGER "notes_set_updated_at" BEFORE UPDATE ON "notes"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: a line of a note tagged to a friend. The note and the friend must both be yours; deleting either for
-- good takes the tag.
CREATE TABLE "note_tags" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "note_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    -- The line's id in the note's body.
    "line_id" UUID NOT NULL,
    "friend_id" UUID NOT NULL,
    -- confirmed (you tagged it) or suggested (F8's dotted tag, not yet confirmed).
    "state" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "note_tags_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "note_tags_note_id_user_id_fkey" FOREIGN KEY ("note_id", "user_id") REFERENCES "notes"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_tags_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_tags_friend_id_user_id_fkey" FOREIGN KEY ("friend_id", "user_id") REFERENCES "friends"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_tags_state" CHECK ("state" IN ('confirmed', 'suggested'))
);
-- A line is tagged to a friend once; it leads with note_id, so it's also the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "note_tags_note_id_line_id_friend_id_key" ON "note_tags"("note_id", "line_id", "friend_id");
-- A friend's lines (what F8's nudges from notes read), and the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_tags_friend_id_idx" ON "note_tags"("friend_id");
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_tags_user_id_idx" ON "note_tags"("user_id");
CREATE TRIGGER "note_tags_set_updated_at" BEFORE UPDATE ON "note_tags"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
