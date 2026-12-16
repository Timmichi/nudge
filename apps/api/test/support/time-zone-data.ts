import { dayAt } from "../../src/rules/day.js";

// Node reads its time zone data from disk the first time anything works out a date in a time zone. On a CI machine
// whose disk stalled, that one read took 6.9 s inside whichever test came first, and timed it out (the rhythm and
// stars time zone tests, PR #441's run, 2026-12-16). Read here, before any test, it counts as setup, not test time.
dayAt("America/New_York", new Date());
