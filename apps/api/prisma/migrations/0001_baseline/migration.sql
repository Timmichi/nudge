-- Baseline: no tables yet. It exists so the migrate-then-deploy path runs end to end from day one,
-- and /health/ready has a migration to check for (spec 001, plan "Database").
SELECT 1;
