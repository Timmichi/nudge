# 008 Stars and streak (F7): plan

Status: DRAFT (2026-12-14). Every question answered and the tables and API OK'd. For
today's users only (CLAUDE.md, "Build for now"). Builds on F4's done and Undo and on F5's job and Next day.

## API (`apps/api`), one stack

- **Migration `0013_stars_streak`**: `star_events`, `check_in_days`, `settled_days`, the two `users` columns, and the
  `pip_changes` reasons and `bubble` column. Every limit is also a CHECK (amount ≥ 0, `result`, `settled_by`, pips 1 to 5),
  added NOT VALID then validated, as `0007` does. Expand-only: `stars_earned` and `stars_from_wiped` stay until a later
  contract migration.
- **`src/rules/stars.ts`, `streak.ts`, `pips.ts`, `checkin.ts`**: plain values in, no database, with fast-check
  properties beside the worked examples. `todayFor(user)` (F5) is the only clock, so Next day reaches all of them.
- **`src/modules/promises/`** (done, caught-up, undo): write and remove `star_events` in the same transaction as the
  `bubble_changes` row; the answer carries `noneBecause`.
- **`src/modules/checkin/`**: `GET`/`POST /check-in`; Submit settles each day in its own order (pips, the day's result,
  stars, rhythms) in one transaction per user, keyed by the action id.
- **The F5 job** gains a settling step each hour: check-in days past `closes_at`, and days 7 days old nobody came back to.
- **Today**: `streak`, `stars` and `toSettle`; `GET /stars`, `GET /streak`, `POST /streak/seen`.
- OpenAPI, then the Swift client regenerated in the same PR as each route.

## iOS (`apps/ios`), the second track

- **Check-in**: a sheet built from `NudgeSheet` and the existing row and button components; the to-settle pill is the
  existing `Toast` with its own words. No new NudgeUI component unless the frames need one, and then in its own PR.
- **Streak chip**: `StreakFlame` gains the at-risk, on-hold and pulse states and the month ring, tried in the motion
  prototype first, then a NudgeUI PR with a preview of every state.
- **Moments**: the streak going up takes the full screen each time (the flame grows, wisps, the number ticks up, a tap
  dismisses it), bigger at milestones, with haptics and the fire sound, tried in the motion prototype first. Reduce
  Motion: only the number changes, in the chip.
- **Sheets**: streak (the month from `GET /streak`), stars, and streak lost, from the drawn frames.

## Testing

- The rules: fast-check properties (section 9), and a StrykerJS mutation report on the changed rule files (section 9:
  F7 brings StrykerJS; a report on risky PRs, not a gate), set up with task 2. The routes: integration tests on the real database, with the two-account test.
- The founder steps through a week with Next day on his iPhone (task 13).
