-- F4: the old one-row-per-bubble key goes, now that 0007 built the one with the friend in it (specs/005-promises).
-- In a migration of its own: next to any other statement, Prisma's run of DROP INDEX CONCURRENTLY was refused by
-- Postgres ("cannot run inside a transaction block") when tried locally; alone it runs.
-- DropIndex
DROP INDEX CONCURRENTLY "bubble_members_bubble_id_user_id_key";
