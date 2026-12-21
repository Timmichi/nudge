-- F8 (specs/015-notes, plan.md "Tables"): a note's lines move out of notes.body into a table of their own, with up to
-- 2 dates each in note_line_dates, and note_tags point at a real line. From this release on nothing reads or writes
-- notes.body; 0027 drops it, after copying in any line the release before wrote there during the deploy. For those
-- few seconds the release before can't save a tagged line (its 'confirmed' tag and its line fail the new checks): the
-- app says "Couldn't save · Try again", and the retry reaches this release.
-- Every check and link on an existing table is added NOT VALID and then validated.

-- CreateTable: one line of a day's note. Its id carries over from notes.body (tags already point at it).
CREATE TABLE "note_lines" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "note_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    -- Its place on the page, from 0.
    -- squawk-ignore prefer-bigint-over-int
    "position" INTEGER NOT NULL,
    "text" TEXT NOT NULL,
    -- The Nudge day the line was first written; an edit never moves it. What "next week" is read against.
    "written_on" DATE NOT NULL,
    -- In What Nudge knows (S6): you or nudge put it there; removed stops Nudge adding it again. Empty = not in it.
    "known" TEXT,
    -- The short fact the AI worded (up to 80), or empty to show the line's own words.
    "known_text" TEXT,
    -- The Me tag: you, auto (code or Nudge), or removed (never comes back). Empty = not about you.
    "about_me" TEXT,
    -- When the reading call last read these words; emptied when the words change, so each line is sent once.
    "read_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    -- Yours by id: the app makes a line's id, and another account's line may carry the same one.
    CONSTRAINT "note_lines_pkey" PRIMARY KEY ("id", "user_id"),
    CONSTRAINT "note_lines_note_id_user_id_fkey" FOREIGN KEY ("note_id", "user_id") REFERENCES "notes"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_lines_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_lines_text" CHECK (char_length("text") BETWEEN 1 AND 2000),
    CONSTRAINT "note_lines_position" CHECK ("position" >= 0),
    CONSTRAINT "note_lines_known" CHECK ("known" IN ('you', 'nudge', 'removed')),
    CONSTRAINT "note_lines_known_text" CHECK (char_length("known_text") BETWEEN 1 AND 80),
    CONSTRAINT "note_lines_about_me" CHECK ("about_me" IN ('you', 'auto', 'removed'))
);
-- A page's lines in order; it leads with note_id, so it's also the index for that foreign key.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_lines_note_id_position_idx" ON "note_lines"("note_id", "position");
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_lines_user_id_idx" ON "note_lines"("user_id");
CREATE TRIGGER "note_lines_set_updated_at" BEFORE UPDATE ON "note_lines"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: a date code read from a line's words, up to 2 a line (Tim, 2026-12-21: a line shows up to 2 date chips).
CREATE TABLE "note_line_dates" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "line_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    -- 1 or 2: the order the words come in the line.
    -- squawk-ignore prefer-bigint-over-int
    "place" INTEGER NOT NULL,
    -- The day, or the first of a span, week or month.
    "starts_on" DATE NOT NULL,
    -- The last day of a span, week or month; empty for one day.
    "ends_on" DATE,
    -- day, days, week or month.
    "span" TEXT NOT NULL,
    -- The words it was read from: a typo fixed elsewhere in the line keeps the date.
    "words" TEXT NOT NULL,
    -- guessed (code read vague words: the chip shows "?"), read (code read exact words), confirmed (you), or removed
    -- (you tapped No date: never shown or sent, and kept so the same words don't bring it back).
    "state" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "note_line_dates_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "note_line_dates_line_id_user_id_fkey" FOREIGN KEY ("line_id", "user_id") REFERENCES "note_lines"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_line_dates_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_line_dates_place" CHECK ("place" IN (1, 2)),
    CONSTRAINT "note_line_dates_span" CHECK ("span" IN ('day', 'days', 'week', 'month')),
    CONSTRAINT "note_line_dates_ends_on" CHECK (("ends_on" IS NULL) = ("span" = 'day') AND ("ends_on" IS NULL OR "ends_on" > "starts_on")),
    CONSTRAINT "note_line_dates_words" CHECK (char_length("words") BETWEEN 1 AND 200),
    CONSTRAINT "note_line_dates_state" CHECK ("state" IN ('guessed', 'read', 'confirmed', 'removed'))
);
-- One date at each place on your line (another account's line may carry the same id); it leads with line_id, so it's
-- also the index for that foreign key.
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "note_line_dates_line_id_user_id_place_key" ON "note_line_dates"("line_id", "user_id", "place");
-- The nightly job's "lines dated tomorrow", and the index for the user_id foreign key.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_line_dates_user_id_starts_on_idx" ON "note_line_dates"("user_id", "starts_on");
CREATE TRIGGER "note_line_dates_set_updated_at" BEFORE UPDATE ON "note_line_dates"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- Each line in notes.body moves in with its id, in its place; its written day is its note's day.
INSERT INTO "note_lines" ("id", "note_id", "user_id", "position", "text", "written_on")
SELECT (l.line->>'id')::uuid, n."id", n."user_id", (l.ord - 1)::int, l.line->>'text', n."day"
FROM "notes" n CROSS JOIN LATERAL jsonb_array_elements(n."body") WITH ORDINALITY AS l(line, ord);

-- A tag whose line isn't in notes.body can't point at a line. None are expected (nothing removed lines before F8), so
-- one stops the migration with the count instead of deleting tags nobody has looked at.
DO $$
DECLARE
    "lost" INTEGER;
BEGIN
    SELECT count(*) INTO "lost" FROM "note_tags" t
    WHERE NOT EXISTS (SELECT 1 FROM "note_lines" l WHERE l."id" = t."line_id" AND l."user_id" = t."user_id");
    IF "lost" > 0 THEN
        RAISE EXCEPTION '% note tags point at a line that is not in notes.body: look at them before moving lines', "lost";
    END IF;
END $$;

-- AlterTable: the tag states become you (was confirmed), auto (was suggested), unsure ("Who?" or "Sam?", one row per
-- likely friend, waiting for a tap) or removed (never comes back on that line).
-- squawk-ignore ban-drop-constraint
ALTER TABLE "note_tags" DROP CONSTRAINT "note_tags_state";
UPDATE "note_tags" SET "state" = CASE "state" WHEN 'confirmed' THEN 'you' WHEN 'suggested' THEN 'auto' ELSE "state" END;
ALTER TABLE "note_tags" ADD CONSTRAINT "note_tags_state" CHECK ("state" IN ('you', 'auto', 'unsure', 'removed')) NOT VALID;
ALTER TABLE "note_tags" VALIDATE CONSTRAINT "note_tags_state";
-- For unsure rows: the words ("she", "Sam") for the menu's title, and the reading call's key for one unclear person
-- across the page, so one answer settles every line about them.
ALTER TABLE "note_tags" ADD COLUMN "said" TEXT;
ALTER TABLE "note_tags" ADD COLUMN "person" TEXT;
ALTER TABLE "note_tags" ADD CONSTRAINT "note_tags_said" CHECK ("said" IS NULL OR char_length("said") BETWEEN 1 AND 40) NOT VALID;
ALTER TABLE "note_tags" VALIDATE CONSTRAINT "note_tags_said";
-- The line is now a real link: deleting a line deletes its tags.
ALTER TABLE "note_tags" ADD CONSTRAINT "note_tags_line_id_user_id_fkey" FOREIGN KEY ("line_id", "user_id") REFERENCES "note_lines"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE NOT VALID;
ALTER TABLE "note_tags" VALIDATE CONSTRAINT "note_tags_line_id_user_id_fkey";
-- A line is tagged to a friend once; it leads with line_id, so it's also the index for that foreign key. Not
-- CONCURRENTLY: Prisma refuses it in a file that also moves rows, and note_tags holds a few hundred rows at most, so
-- the lock lasts milliseconds.
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "note_tags_line_id_friend_id_key" ON "note_tags"("line_id", "friend_id");
