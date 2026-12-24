-- A whole note marked "Nudge won't use this" (specs/015-notes, decision 24): its lines, those added later too, go to no
-- AI job. A line's own mark is note_lines.known = 'removed', as before.
ALTER TABLE "notes" ADD COLUMN "wont_use" BOOLEAN NOT NULL DEFAULT false;
-- A mark isn't a change to the words, so the note keeps its version (updated_at) and an open editor can still save.
CREATE OR REPLACE TRIGGER "notes_set_updated_at" BEFORE UPDATE ON "notes"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW AND OLD."wont_use" = NEW."wont_use") EXECUTE FUNCTION "set_updated_at"();
-- A marked line keeps no numbers for search. These are left from facts removed before that rule.
DELETE FROM "note_line_vectors" v USING "note_lines" l
WHERE l."id" = v."line_id" AND l."user_id" = v."user_id" AND l."known" = 'removed';
