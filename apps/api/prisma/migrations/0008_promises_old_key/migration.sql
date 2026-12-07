-- F4: the old one-row-per-bubble key goes, now that 0007 built the one with the friend in it (specs/005-promises).
-- On its own: Prisma sends a migration with DROP INDEX CONCURRENTLY and anything else as one transaction, which
-- Postgres refuses for CONCURRENTLY; a migration of one statement runs by itself.
-- DropIndex
DROP INDEX CONCURRENTLY "bubble_members_bubble_id_user_id_key";
