-- Pray for them, and the ways to catch up you turned off (specs/022-ways-to-catch-up). Everyone starts with Pray for
-- them off. Each check below is replaced by one that allows one more kind, so the server before this one keeps working.
ALTER TABLE "users" ADD COLUMN "hidden_kinds" TEXT[] NOT NULL DEFAULT '{pray_for_them}';
ALTER TABLE "users" ADD CONSTRAINT "users_hidden_kinds"
    CHECK ("hidden_kinds" <@ ARRAY['play', 'give', 'help', 'think_of_them', 'pray_for_them']) NOT VALID;
ALTER TABLE "users" VALIDATE CONSTRAINT "users_hidden_kinds";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubbles" DROP CONSTRAINT "bubbles_counts_as";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_counts_as" CHECK (
    "counts_as" IN ('text', 'call', 'meet_up', 'play', 'give', 'help', 'think_of_them', 'pray_for_them')
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_counts_as";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "bubbles" DROP CONSTRAINT "bubbles_promised_counts_as";
ALTER TABLE "bubbles" ADD CONSTRAINT "bubbles_promised_counts_as" CHECK (
    "promised_counts_as" IS NULL
    OR "promised_counts_as" IN ('text', 'call', 'meet_up', 'play', 'give', 'help', 'think_of_them', 'pray_for_them')
) NOT VALID;
ALTER TABLE "bubbles" VALIDATE CONSTRAINT "bubbles_promised_counts_as";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "star_events" DROP CONSTRAINT "star_events_kind";
ALTER TABLE "star_events" ADD CONSTRAINT "star_events_kind" CHECK (
    "kind" IS NULL
    OR "kind" IN ('text', 'call', 'meet_up', 'play', 'give', 'help', 'think_of_them', 'pray_for_them')
) NOT VALID;
ALTER TABLE "star_events" VALIDATE CONSTRAINT "star_events_kind";

-- squawk-ignore ban-drop-constraint
ALTER TABLE "regulars" DROP CONSTRAINT "regulars_counts_as";
ALTER TABLE "regulars" ADD CONSTRAINT "regulars_counts_as" CHECK (
    "counts_as" IN ('text', 'call', 'meet_up', 'play', 'give', 'help', 'think_of_them', 'pray_for_them')
) NOT VALID;
ALTER TABLE "regulars" VALIDATE CONSTRAINT "regulars_counts_as";
