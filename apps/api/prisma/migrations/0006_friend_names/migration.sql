-- F2: a friend's name in parts, and the link to their phone contact (specs/003-friends, "Names and contact photo").
-- Existing friends keep their name: the first word becomes the first name and the rest the last name.

-- Expand, then contract (specs/001-skeleton/plan.md): "name" stays, NOT NULL and with its check, because the release
-- before this one, which a deploy or a rollback can still run, reads and writes it. The API keeps it filled with the
-- parts joined, and the trigger below fills the parts from it when that release writes it alone. Both go once no
-- running or rollback-target release reads "name" (spec "Later").

-- AlterTable: nullable, so existing rows need nothing. first_name is required by the API, and the trigger fills it
-- when the release before adds a friend without it.
ALTER TABLE "friends" ADD COLUMN "first_name" TEXT;
ALTER TABLE "friends" ADD COLUMN "middle_name" TEXT;
ALTER TABLE "friends" ADD COLUMN "last_name" TEXT;
-- The phone's Contacts identifier, so the app reads the photo on the phone; no photo is ever uploaded.
ALTER TABLE "friends" ADD COLUMN "contact_id" TEXT;

-- The release before writes only "name": adding a friend, or renaming one. Then the parts are split from it the same
-- way as the existing names below, so the API never shows, or later writes back, a name that release has replaced. A
-- write from the API sets the parts itself and is left alone. Made before the split below: Prisma runs these
-- statements one by one, and the release before can add a friend in between.
CREATE FUNCTION "friends_name_parts_from_name"() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW."first_name" IS NULL
        OR (TG_OP = 'UPDATE' AND NEW."name" IS DISTINCT FROM OLD."name"
            AND NEW."first_name" IS NOT DISTINCT FROM OLD."first_name"
            AND NEW."middle_name" IS NOT DISTINCT FROM OLD."middle_name"
            AND NEW."last_name" IS NOT DISTINCT FROM OLD."last_name") THEN
        NEW."first_name" := coalesce(substring(NEW."name" FROM '\S+'), btrim(NEW."name"));
        NEW."middle_name" := NULL;
        NEW."last_name" := NULLIF(btrim(substring(NEW."name" FROM '^\s*\S+\s+(.*)$'), E' \t\r\n'), '');
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER "friends_name_parts_from_name" BEFORE INSERT OR UPDATE ON "friends"
    FOR EACH ROW EXECUTE FUNCTION "friends_name_parts_from_name"();

-- Split each name at its first space (or tab): "Sam Lee Kim" is first name Sam, last name "Lee Kim". Spaces before the
-- first word are skipped, the rest is trimmed, and a name with nothing after the first word has no last name. The first
-- name is never empty. This also touches every friend's updated_at (friends_set_updated_at), which nothing reads yet.
UPDATE "friends" SET
    "first_name" = coalesce(substring("name" FROM '\S+'), btrim("name")),
    "last_name" = NULLIF(btrim(substring("name" FROM '^\s*\S+\s+(.*)$'), E' \t\r\n'), '');

-- Each part is 1 to 60 characters or empty, as the name is. Added NOT VALID and then validated, so the check doesn't
-- block writes to the table while existing rows are read.
ALTER TABLE "friends" ADD CONSTRAINT "friends_first_name_length" CHECK (char_length("first_name") BETWEEN 1 AND 60) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_first_name_length";
ALTER TABLE "friends" ADD CONSTRAINT "friends_middle_name_length" CHECK (char_length("middle_name") BETWEEN 1 AND 60) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_middle_name_length";
ALTER TABLE "friends" ADD CONSTRAINT "friends_last_name_length" CHECK (char_length("last_name") BETWEEN 1 AND 60) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_last_name_length";
ALTER TABLE "friends" ADD CONSTRAINT "friends_contact_id_length" CHECK (char_length("contact_id") BETWEEN 1 AND 200) NOT VALID;
ALTER TABLE "friends" VALIDATE CONSTRAINT "friends_contact_id_length";
