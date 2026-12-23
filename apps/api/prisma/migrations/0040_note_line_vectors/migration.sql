-- Notes found by meaning (specs/015-notes, "Searching notes"): 512 numbers for each line about a friend, from Voyage AI,
-- compared in code. One row a line, deleted with the line or its owner.
CREATE TABLE "note_line_vectors" (
    "line_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    -- 512 whole numbers from -128 to 127, a byte each.
    "vector" BYTEA NOT NULL,
    -- What made them ("voyage-4-lite/512"): numbers from another model can't be compared, so those lines get new ones.
    "model" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "note_line_vectors_pkey" PRIMARY KEY ("line_id", "user_id"),
    CONSTRAINT "note_line_vectors_line_id_user_id_fkey" FOREIGN KEY ("line_id", "user_id") REFERENCES "note_lines"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_line_vectors_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "note_line_vectors_vector" CHECK (octet_length("vector") = 512)
);
-- A search reads all of one person's; also the index for the user_id foreign key.
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "note_line_vectors_user_id_idx" ON "note_line_vectors"("user_id");
CREATE TRIGGER "note_line_vectors_set_updated_at" BEFORE UPDATE ON "note_line_vectors"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- A line whose words change loses its numbers in the same transaction, whichever route changed it.
CREATE FUNCTION "note_line_forget_vector"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM "note_line_vectors" WHERE "line_id" = NEW."id" AND "user_id" = NEW."user_id";
    RETURN NULL;
END;
$$;
CREATE TRIGGER "note_lines_forget_vector" AFTER UPDATE OF "text" ON "note_lines"
    FOR EACH ROW WHEN (OLD."text" IS DISTINCT FROM NEW."text") EXECUTE FUNCTION "note_line_forget_vector"();

-- Each request to Voyage AI is logged as embed: tokens, cost, time and result. Replaces the old check with a wider one,
-- as in 0035. Prisma runs these statements one by one, not in one transaction (as 0007 says), so NOT VALID then VALIDATE
-- keeps the table open to writes while the rows are read.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "ai_calls" DROP CONSTRAINT "ai_calls_purpose";
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_purpose" CHECK (
    "purpose" IN ('nightly_nudges', 'reroll', 'text_draft', 'tell', 'tidy', 'screen', 'read_lines', 'look_up', 'embed')
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_purpose";
-- An embed row never holds a word of a note or a search.
ALTER TABLE "ai_calls" ADD CONSTRAINT "ai_calls_embed_words" CHECK (
    "purpose" <> 'embed' OR ("input_text" IS NULL AND "output_text" IS NULL)
) NOT VALID;
ALTER TABLE "ai_calls" VALIDATE CONSTRAINT "ai_calls_embed_words";
