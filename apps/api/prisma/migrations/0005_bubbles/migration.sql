-- F3: bubbles and the people in them (specs/004-today, "Proposal 1"; the shared-bubble model of 2026-12-04, PR #72).
-- A bubble has no owner column: who can see it is whoever has a row in bubble_members, and each person's answer lives
-- on their own row. In v1 every bubble has exactly one person, you. Checks hold every limit even if the API forgot.

-- Your own friend only: bubble_members points at (friend, you), so a row can never name someone else's friend; with
-- no friend (a promise to yourself) the key isn't checked, as Postgres does for any empty foreign key. That
-- needs (id, user_id) to be unique on friends. Built without blocking writes, then attached as a constraint.
CREATE UNIQUE INDEX CONCURRENTLY "friends_id_user_id_key" ON "friends"("id", "user_id");

-- CreateTable
CREATE TABLE "bubbles" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "kind" TEXT NOT NULL,
    "nudge_type" TEXT,
    "text" TEXT NOT NULL,
    "details" TEXT NOT NULL DEFAULT '',
    "counts_as" TEXT NOT NULL,
    "day" DATE,
    "time" TIME(0),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "bubbles_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "bubbles_kind" CHECK ("kind" IN ('nudge', 'promise')),
    -- A nudge says which kind of nudge; a promise keeps the type of the nudge it came from, if any.
    CONSTRAINT "bubbles_nudge_type" CHECK (
        ("nudge_type" IS NULL OR "nudge_type" IN ('rhythm', 'just_in_time', 'birthday'))
        AND ("kind" <> 'nudge' OR "nudge_type" IS NOT NULL)
    ),
    -- A promise always has a day (spec F4).
    CONSTRAINT "bubbles_promise_day" CHECK ("kind" <> 'promise' OR "day" IS NOT NULL),
    -- A title is at most 40 characters as a person counts them, which the API checks (src/rules/title.ts). Postgres
    -- counts code points, and one emoji can be several, so this is only a backstop the API also holds.
    CONSTRAINT "bubbles_text_length" CHECK (char_length("text") BETWEEN 1 AND 160),
    CONSTRAINT "bubbles_details_length" CHECK (char_length("details") <= 2000),
    CONSTRAINT "bubbles_counts_as" CHECK (
        "counts_as" IN ('text', 'call', 'think_of_them', 'play', 'give', 'help', 'meet_up')
    )
);

-- CreateTable
CREATE TABLE "bubble_members" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "bubble_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    -- Empty for a promise to yourself (specs/004-today, decision B).
    "friend_id" UUID,
    "state" TEXT NOT NULL DEFAULT 'open',
    "done_on" DATE,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "bubble_members_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "bubble_members_bubble_id_fkey" FOREIGN KEY ("bubble_id") REFERENCES "bubbles"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "bubble_members_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "bubble_members_friend_id_user_id_fkey" FOREIGN KEY ("friend_id", "user_id") REFERENCES "friends"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "bubble_members_state" CHECK (
        "state" IN ('open', 'done', 'skipped', 'missed', 'friend_cancelled', 'expired')
    ),
    -- The day it was done is there exactly when it's done.
    CONSTRAINT "bubble_members_done_on" CHECK (("state" = 'done') = ("done_on" IS NOT NULL))
);

-- Indexes are built CONCURRENTLY, as Squawk asks of every index (the tables are new and empty, so it costs nothing).
-- One row per person per bubble. It also leads with bubble_id, so it's the index for that foreign key.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_members_bubble_id_user_id_key" ON "bubble_members"("bubble_id", "user_id");

-- Today reads your open rows (and the ones done that day); deleting your account finds your rows.
-- CreateIndex
CREATE INDEX CONCURRENTLY "bubble_members_user_id_state_idx" ON "bubble_members"("user_id", "state");

-- Deleting a friend finds their rows.
-- CreateIndex
CREATE INDEX CONCURRENTLY "bubble_members_friend_id_idx" ON "bubble_members"("friend_id");

-- A bubble goes when its last person goes (#72): deleting a friend or an account cascades to the rows, and this
-- tidies up the bubbles nobody is in any more. In v1.1 a shared bubble stays while anyone is left in it.
-- The bubble row is locked first, so two people leaving at the same moment take turns: the second check runs after the
-- first delete has committed and sees nobody left.
CREATE FUNCTION "delete_empty_bubble"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM "bubbles" WHERE "id" = OLD."bubble_id" FOR UPDATE;
    DELETE FROM "bubbles" b
    WHERE b."id" = OLD."bubble_id"
      AND NOT EXISTS (SELECT 1 FROM "bubble_members" p WHERE p."bubble_id" = OLD."bubble_id");
    RETURN NULL;
END;
$$;
CREATE TRIGGER "bubble_members_delete_empty_bubble" AFTER DELETE ON "bubble_members"
    FOR EACH ROW EXECUTE FUNCTION "delete_empty_bubble"();

CREATE TRIGGER "bubbles_set_updated_at" BEFORE UPDATE ON "bubbles"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
CREATE TRIGGER "bubble_members_set_updated_at" BEFORE UPDATE ON "bubble_members"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
