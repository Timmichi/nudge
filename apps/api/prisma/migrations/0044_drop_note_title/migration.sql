-- Notes have no title (docs/decisions/2026-12-22-notes-no-title.md): the column goes, with the titles people typed and
-- its notes_title check. Nothing reads or writes it since 0043. The notes, lines, tags and dates stay.
-- AlterTable
-- squawk-ignore ban-drop-column
ALTER TABLE "notes" DROP COLUMN "title";
