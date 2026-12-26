-- 100 stars, once per account, for the first friend you add (specs/008-stars-streak "Stars"): one star_events row with
-- the reason first_friend and no friend, bubble, kind or day, so it's in your total and in no week's 400.
-- Both checks are replaced with wider ones, as in 0018.
-- squawk-ignore ban-drop-constraint
ALTER TABLE "star_events" DROP CONSTRAINT "star_events_reason";
ALTER TABLE "star_events" ADD CONSTRAINT "star_events_reason" CHECK ("reason" IN ('kind', 'kept_your_word', 'first_friend')) NOT VALID;
ALTER TABLE "star_events" VALIDATE CONSTRAINT "star_events_reason";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "star_events" DROP CONSTRAINT "star_events_source";
ALTER TABLE "star_events" ADD CONSTRAINT "star_events_source" CHECK (
    ("source" = 'bubble' AND "reason" <> 'first_friend' AND "kind" IS NOT NULL AND "day" IS NOT NULL)
    OR ("source" = 'wiped' AND "reason" = 'kind' AND "kind" IS NULL AND "day" IS NULL AND "bubble_id" IS NULL
        AND "friend_id" IS NULL)
    OR ("source" = 'first_friend' AND "reason" = 'first_friend' AND "kind" IS NULL AND "day" IS NULL
        AND "bubble_id" IS NULL AND "friend_id" IS NULL)
) NOT VALID;
ALTER TABLE "star_events" VALIDATE CONSTRAINT "star_events_source";

-- One per account, ever.
-- CreateIndex
CREATE UNIQUE INDEX CONCURRENTLY "star_events_first_friend_key" ON "star_events"("user_id") WHERE "reason" = 'first_friend';

-- Everyone who already has a friend gets it now, Recently deleted included, so adding one more friend doesn't pay them
-- for a first friend they added long ago. Stars already earned stay as they are.
INSERT INTO "star_events" ("user_id", "reason", "worth", "amount", "source")
SELECT DISTINCT f."user_id", 'first_friend', 100, 100, 'first_friend' FROM "friends" f
ON CONFLICT DO NOTHING;
