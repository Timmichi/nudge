-- Notes have no title (docs/decisions/2026-12-22-notes-no-title.md): this release stops writing it, so a new note needs
-- a value for the column. 'Note' passes the notes_title check, and the release still running during the deploy can read
-- it. A later release drops the column, once no server that could still run uses it.
-- AlterTable
ALTER TABLE "notes" ALTER COLUMN "title" SET DEFAULT 'Note';
