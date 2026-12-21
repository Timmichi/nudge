-- F11 (specs/012-reminders, plan.md "Tables"): each phone gets a ping. The device tokens that have taken it, so a run
-- that tries again sends only to the phones that haven't (Tim, 2026-12-18). A constant default, so adding it rewrites
-- nothing.
ALTER TABLE "reminder_pings" ADD COLUMN "sent_to" TEXT[] NOT NULL DEFAULT '{}';
