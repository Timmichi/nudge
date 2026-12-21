-- F8 (specs/015-notes, plan.md "Tables"): notes.body goes. Nothing reads or writes it since 0025. First, any line the
-- release before 0025 saved there during that deploy and that isn't in note_lines yet moves in the way 0025 moved them.
-- Its tags can't exist: 0025's tag checks refused the old release's 'confirmed' and 'suggested' states.
INSERT INTO "note_lines" ("id", "note_id", "user_id", "position", "text", "written_on")
SELECT (l.line->>'id')::uuid, n."id", n."user_id", (l.ord - 1)::int, l.line->>'text', n."day"
FROM "notes" n CROSS JOIN LATERAL jsonb_array_elements(n."body") WITH ORDINALITY AS l(line, ord)
WHERE char_length(l.line->>'text') BETWEEN 1 AND 2000
ON CONFLICT ("id", "user_id") DO NOTHING;

-- AlterTable
-- squawk-ignore ban-drop-column
ALTER TABLE "notes" DROP COLUMN "body";
