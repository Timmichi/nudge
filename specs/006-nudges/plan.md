# 006 Nudges from Nudge (F5, F5b): plan

Status: DRAFT (2026-12-10), every question answered (2026-12-11). For today's users only
(CLAUDE.md, "Build for now"). Builds on F4 (merged: `0007`, `0008`, `0009` and F4's routes).

## API (`apps/api`), one stack

- **Migration `0010_nudges`**: the columns (with `friends.rhythm_due_on` and `next_rhythm_days`), `not_needed`, `ai_calls` and the indexes in `spec.md`, each limit also a
  CHECK (`rerolls_left` 0 to 3 and only on a rhythm nudge, `written_by`, `nudges_a_day` 1 to 3, `due_on` on a rhythm nudge
  only, and required there), added NOT VALID then validated, as `0007` does. F2's schema test covers the new table.
- **`src/rules/rhythm.ts`**: the clock, due day, window, covering, "Sam cancelled" once in a row, Not today, the
  promise days a rhythm nudge allows, a rhythm change (5a). Plain values in, no database; worked examples from the spec, in time zones
  ahead of and behind UTC.
- **`src/rules/nudges.ts`**: which nudges tonight makes for one person (rhythm, birthday), nudges a day, a late
  birthday (5c), the checks on an idea (40 characters by `title.ts`, a real kind).
- **`src/rules/fallbacks.ts`**: the hand-written ideas (3 to 5 per kind), for the founder to read in its PR.
- **`src/modules/ai/`**: the only place that calls Anthropic (`@anthropic-ai/sdk`, new): the caps, one row in
  `ai_calls` per call, the price list, structured output checked with Zod. Tests fake Anthropic (the outside world);
  the caps are tested against the real database.
- **`src/modules/nudges/`**: the nightly pg-boss job (hourly, idempotent by `nudge_key`), `POST /v1/debug/run-nudges`,
  `next-day` and `start-over` (staging and local only, like `sample-today`), skip, not-today, reroll. One `todayFor(user)`
  replaces every direct read of the date, so `days_ahead` reaches the rules and F3/F4's routes alike.
- **Today and F4's routes**: Today hides not-needed and Not-today'd nudges and adds the new fields; done, promise and
  PATCH gain the F5 answers; Undo learns `skipped` and `not_today`.
- **Friends** (owned by the "github-9c" session): `nudgesADay` and `birthdayNudges` on `PATCH /friends/:id` and the
  friend read; agreed with that session before it's built, so neither edits the other's module unannounced.
- Each route into `openapi.json`, then the Swift client regenerated.

## iOS (`apps/ios`), a second stack once the board is decided

- The details sheet for a rhythm nudge (Did it, Promise, Not today with its locked state and tip, no Skip; the
  reroll menu with the dice count) and for any other nudge (Did it, Promise, Skip, no Not today, no reroll).
- The rhythm line after a done pill, "Still want to do this?", the rhythm chip ("↻ Renews rhythm") on bubbles and in Friends, "Back: …".
- Next day → and Start over in Staging builds; every date on screen comes from the server's today, never the
  phone's.
- The "Nudges about Noah" section on the friend's page (About tab; no sheet of its own), the birthday nudge and the rhythm picker's live line (`rhythm-choices`), once
  designed (spec "Screens" 1 to 5).
- Holding and dropping stay F6's; it calls the same routes.

## Setup only the founder can do

- An Anthropic API key for staging into Railway as `ANTHROPIC_API_KEY` (then one for production before F5 ships
  there), and a monthly spend limit on that key's workspace in the Anthropic Console as a second guard behind our cap.

## Later

- In `spec.md` "Later".
