-- F8 (specs/015-notes, "Nudges from notes, overnight"): the note line a nudge came from, and its key, so one line
-- brings one nudge per friend. 0029 is kept for repeating reminders and promises (PR #726).
-- As in 0010: Prisma runs these statements one by one; every check is added NOT VALID and then validated, and every
-- index is built CONCURRENTLY.

-- AlterTable: the line a nudge from your notes came from, for Why this nudge. Your line by id: note_lines' key is
-- (id, user_id) and bubbles have no owner column (bubble_members do), so there is no foreign key; the trigger below
-- empties it when the line goes.
ALTER TABLE "bubbles" ADD COLUMN "from_line" UUID;
-- CreateIndex: for the trigger, which looks a deleted line's nudges up by it.
CREATE INDEX CONCURRENTLY "bubbles_from_line_idx" ON "bubbles"("from_line") WHERE "from_line" IS NOT NULL;

-- A third key shape: note:<friend id>:<line id>:<date or undated>, still naming this row's own friend.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubble_members" DROP CONSTRAINT "bubble_members_nudge_key";
ALTER TABLE "bubble_members" ADD CONSTRAINT "bubble_members_nudge_key" CHECK (
    "nudge_key" IS NULL OR (
        "nudge_key" ~ '^(rhythm:[^:]+|birthday:[^:]+:[0-9]{4}:(before|day)|note:[^:]+:[^:]+:([0-9]{4}-[0-9]{2}-[0-9]{2}|undated))$'
        AND "friend_id" IS NOT NULL AND split_part("nudge_key", ':', 2) = "friend_id"::text
    )
) NOT VALID;
ALTER TABLE "bubble_members" VALIDATE CONSTRAINT "bubble_members_nudge_key";

-- Each note nudge once, ever: Skip means that line never brings that nudge back.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "bubble_members_note_key"
    ON "bubble_members"("nudge_key") WHERE "nudge_key" LIKE 'note:%';

-- Deleting a line ends its open nudge (not_needed: nothing earned or lost, and the day can still clear) and empties
-- from_line, in the same transaction, however the line goes: dropped from a saved page, Delete now, the 30-day wipe.
-- A promise made from the nudge (the same bubble, now kind promise) is yours: it stays, and only forgets the line.
CREATE FUNCTION "note_line_end_nudges"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE "bubble_members" m SET "state" = 'not_needed'
    FROM "bubbles" b
    WHERE b."id" = m."bubble_id" AND b."from_line" = OLD."id" AND b."kind" = 'nudge' AND m."user_id" = OLD."user_id"
      AND m."state" = 'open';
    UPDATE "bubbles" b SET "from_line" = NULL
    WHERE b."from_line" = OLD."id"
      AND EXISTS (SELECT 1 FROM "bubble_members" m WHERE m."bubble_id" = b."id" AND m."user_id" = OLD."user_id");
    RETURN OLD;
END;
$$;
CREATE TRIGGER "note_lines_end_nudges" BEFORE DELETE ON "note_lines"
    FOR EACH ROW EXECUTE FUNCTION "note_line_end_nudges"();
