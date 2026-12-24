-- A whole note marked "Nudge won't use this" (specs/015-notes, decision 24): its lines, those added later too, go to no
-- AI job. A line's own mark is note_lines.known = 'removed', as before.
ALTER TABLE "notes" ADD COLUMN "wont_use" BOOLEAN NOT NULL DEFAULT false;
-- A marked line keeps no numbers for search. These are left from facts removed before that rule.
DELETE FROM "note_line_vectors" v USING "note_lines" l
WHERE l."id" = v."line_id" AND l."user_id" = v."user_id" AND l."known" = 'removed';
