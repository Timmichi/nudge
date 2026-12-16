-- F11: reminders (specs/012-reminders, plan.md "Tables"). A reminder and its pings, the phones that get them, the
-- notification settings and send marks on users, and the check-in warning's mark on check_in_days. Nothing pings yet:
-- the each-minute job comes with the APNs task.
-- As in 0015: Prisma 7 runs these statements one by one, not in one transaction; every check on an existing table is
-- added NOT VALID and then validated, and every index on one is built CONCURRENTLY.

-- AlterTable: all nullable or with a constant default, so existing rows need nothing.
-- The last time the app opened (PUT /v1/me, sent on every open): Nudge's own notifications go quiet after 72 hours
-- without one. Empty until the first open after this release.
ALTER TABLE "users" ADD COLUMN "opened_at" TIMESTAMPTZ(3);
-- Settings › Notifications: the evening review (on, 8 PM), the still-open one (on, 6 PM) and the check-in warning (on).
ALTER TABLE "users" ADD COLUMN "review_on" BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE "users" ADD COLUMN "review_at" TIME(0) NOT NULL DEFAULT '20:00';
ALTER TABLE "users" ADD COLUMN "still_open_on" BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE "users" ADD COLUMN "still_open_at" TIME(0) NOT NULL DEFAULT '18:00';
ALTER TABLE "users" ADD COLUMN "check_in_warning_on" BOOLEAN NOT NULL DEFAULT true;
-- The Nudge day each of the first two was last sent for, so each goes once a day.
ALTER TABLE "users" ADD COLUMN "review_sent_for" DATE;
ALTER TABLE "users" ADD COLUMN "still_open_sent_for" DATE;
-- When the "Check-in closes at 8:40 PM" warning went for this day, so it goes once.
ALTER TABLE "check_in_days" ADD COLUMN "warned_at" TIMESTAMPTZ(3);

-- CreateTable: something to remember, for a friend or Just me. One title, any number of pings (reminder_pings).
CREATE TABLE "reminders" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    -- Empty = Just me. Wiped with the friend (deleting one sends their reminders to Recently deleted with them first).
    "friend_id" UUID,
    "what" TEXT NOT NULL,
    "details" TEXT NOT NULL DEFAULT '',
    -- WHEN IT HAPPENS: the day of the thing itself, for reference.
    "happens_on" DATE,
    -- The promise this is the reminder of: at most one per promise, set when made and never changed (Q33). Wiped with it.
    "promise_id" UUID,
    -- The promise card's Remind me row switched off: the reminder and its pings are kept, and nothing pings.
    "switched_off_at" TIMESTAMPTZ(3),
    -- Its day: WHEN IT HAPPENS, or with none its last ping's day, worked out on each save; set directly by New day.
    -- Empty = No day yet (no pings).
    "day" DATE,
    -- Keep it: out of the tray until its next ping's day (the Nudge day it was ticked).
    "cleared_on" DATE,
    -- What the last done, New day or Keep it replaced, for Undo within 10 seconds.
    "undo" JSONB,
    -- The app's id for the request that made it: a resend makes nothing twice.
    "action_id" UUID NOT NULL,
    "done_at" TIMESTAMPTZ(3),
    -- In Recently deleted since then (30 days).
    "deleted_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "reminders_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "reminders_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    -- (friend, you) must be one of your own friends.
    CONSTRAINT "reminders_friend_id_user_id_fkey" FOREIGN KEY ("friend_id", "user_id") REFERENCES "friends"("id", "user_id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "reminders_promise_id_fkey" FOREIGN KEY ("promise_id") REFERENCES "bubbles"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "reminders_what" CHECK (char_length("what") BETWEEN 1 AND 140),
    -- The same limit as a promise's details.
    CONSTRAINT "reminders_details" CHECK (char_length("details") <= 2000),
    -- Only a promise's reminder has the Remind me row to switch off.
    CONSTRAINT "reminders_switched_off_at" CHECK ("switched_off_at" IS NULL OR "promise_id" IS NOT NULL),
    CONSTRAINT "reminders_undo" CHECK ("undo" IS NULL OR jsonb_typeof("undo") = 'object')
);
-- A resend makes nothing twice; it leads with user_id, so it's also the index for that foreign key. A new table is
-- empty: nothing waits on its indexes.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "reminders_user_id_action_id_key" ON "reminders"("user_id", "action_id");
-- At most one reminder per promise, and the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "reminders_promise_id_key" ON "reminders"("promise_id");
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "reminders_friend_id_idx" ON "reminders"("friend_id");
CREATE TRIGGER "reminders_set_updated_at" BEFORE UPDATE ON "reminders"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: one notification a reminder sends, at a day and time on your clock in your current time zone.
CREATE TABLE "reminder_pings" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "reminder_id" UUID NOT NULL,
    -- The calendar date the clock shows, not the Nudge day: a promise at 12:30 AM on its Monday is Tuesday 12:30 AM,
    -- so its hour-before ping is Monday 11:30 PM (rules/day.ts dayOrderTime).
    "day" DATE NOT NULL,
    "time" TIME(0) NOT NULL,
    -- Taken by a run of the ping job; one claimed over 5 minutes ago and not sent is sent again.
    "claimed_at" TIMESTAMPTZ(3),
    "sent_at" TIMESTAMPTZ(3),
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "reminder_pings_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "reminder_pings_reminder_id_fkey" FOREIGN KEY ("reminder_id") REFERENCES "reminders"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
-- One ping per moment per reminder; it leads with reminder_id, so it's also the index for that foreign key.
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "reminder_pings_reminder_id_day_time_key" ON "reminder_pings"("reminder_id", "day", "time");
CREATE TRIGGER "reminder_pings_set_updated_at" BEFORE UPDATE ON "reminder_pings"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();

-- CreateTable: an iPhone that gets your pings, by APNs. A token Apple calls gone (410) is deleted.
CREATE TABLE "devices" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "user_id" UUID NOT NULL,
    "token" TEXT NOT NULL,
    -- Which APNs server the token belongs to: sandbox (builds from Xcode) or production (TestFlight, the App Store).
    "environment" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "devices_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "devices_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "devices_environment" CHECK ("environment" IN ('sandbox', 'production')),
    -- An APNs token is hex; anything else is refused.
    CONSTRAINT "devices_token" CHECK ("token" ~ '^[0-9a-f]{64,200}$')
);
-- A phone is one row, whoever signed in last on it (upserted by token).
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE UNIQUE INDEX "devices_token_key" ON "devices"("token");
-- CreateIndex
-- squawk-ignore require-concurrent-index-creation
CREATE INDEX "devices_user_id_idx" ON "devices"("user_id");
CREATE TRIGGER "devices_set_updated_at" BEFORE UPDATE ON "devices"
    FOR EACH ROW WHEN (OLD IS DISTINCT FROM NEW) EXECUTE FUNCTION "set_updated_at"();
