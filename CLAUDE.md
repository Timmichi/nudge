# CLAUDE.md — Nudge

`nudge-rebuild-spec.md` is the source of truth. If building proves it wrong, the spec is fixed and committed first, then the code. Each feature gets its own spec in `specs/NNN-name/` (spec.md, plan.md, tasks.md) before it is built.

## Stack (pinned; do not change without asking the founder)

| Layer | Choice | Why |
|---|---|---|
| iOS | Swift 6, SwiftUI, iOS 26+, Xcode 27 | The main screen is a gesture-driven, animated glass surface. The guide's own rule sends that case to native. See Q1 and Q2 in `docs/history.md`. |
| Backend | TypeScript strict, Node 22, Fastify, one deployable | Your strongest language, so you can review it. Modular monolith, modules by domain. |
| Validation and contract | Zod schemas → OpenAPI → generated Swift client | One contract. A wrong shape fails to compile on both sides. |
| Database | Postgres, Prisma, migrations in the repo | Already known. Hosted on Supabase. See Q3 in `docs/history.md`. |
| Auth | Managed (Supabase Auth), Sign in with Apple first | The guide's rule: do not build auth. The current app hand-rolled it. See Q3 in `docs/history.md`. |
| AI | Anthropic API, server-side only, `claude-haiku-5-5` by default | Keys never reach the phone. Per-user daily cap and a monthly cap. |
| Jobs | pg-boss in the same Postgres | Daily nudge generation and reminders. No extra service. |
| Push | APNs directly from the backend | No third-party push service needed at this size. |
| Hosting | Railway for the API (already set up) | Staging and production as separate projects, databases and secrets. |
| Errors and uptime | Sentry on iOS and backend, one external uptime check | From day one, proven with a staged error. |
| Avatars | Drawn from your photos through fal.ai, with short clips for the moves, served by URL (`specs/017-photo-avatars`) | No ready-made looks. Photos go through the server, never straight from the phone (Tim, 2026-12-27). |
| Assets | Asset catalog for a small fixed set of app art | No image over 200 KB in git, except the app icon (up to 1.5 MB), which Apple requires at 1024 pixels. |

## Words (one per thing, same on screen, in the API and in code)

| Word | Meaning |
|---|---|
| Friend | Someone the user keeps up with. |
| Bubble | One thing to do for a friend, or for yourself (a promise to yourself). Every bubble is a nudge or a promise. |
| Nudge | A suggestion nobody has committed to. Only from Nudge or, later, from a friend; you don't make nudges for yourself. Two kinds: just-in-time (from something Nudge noticed; leaving it costs nothing) and rhythm ("Catch up with Leo", on Leo's due day, unless you've promised Leo something). |
| Due day | A friend's last catch-up plus their rhythm. From the day after, you're late with them; a missed promise makes you late too. |
| Tag | How a friend is doing now: Caught up, Due, Drifting (1 or 2 days late), Far away (3 or more), On a break. |
| Streak | Days in a row that nobody was late, shown as the flame. Paused while a friend is 1 or 2 days late, out on the third. |
| Promise | A bubble the user committed to. It always has a day. Only you, For a friend, or With a friend; or a promise to yourself, with no friend. Committing is what makes it a promise. |
| Regular promise | A rule that makes one promise for each date it names ("Basketball, Tuesdays"). You keep the promise it made, never the rule. |
| Rhythm | The set schedule: the longest the user wants to go between catch-ups with a friend. One per friend. |
| Catch-up | Anything you do for a friend and mark in the app (any bubble done, "We caught up", a Yes in the check-in, a reminder you say counts), stars or not. Every catch-up sets that friend's next due day. |
| Today | The main page: today's bubbles, a strip of days, and the reminders tray. |
| Day strip | The row of days under the title on Today: today as a wide card, the next days as pills with who is on them. |
| Coming up | A tab of its own (Today · Coming up · Friends · Notes) for everything after today: plans on top (later), then one list by day mixing promises and reminders, then one line per month. |
| Reminder | Something to remember, for a plan or just for you. It earns no stars and never makes you late. Lives in the reminders tray (Today above the line, Anytime below it for ones with no day), never a bubble. |
| Ping | One notification a reminder sends. A reminder has one title and any number of pings. |
| Skip | Answering a nudge with no, for good and at no cost. Also the no on a "Still want to…?" sheet. A rhythm nudge has no Skip: it stays until you catch up. |
| Action bar | Nudge's entry at the bottom of every tab: on Today a pill, "Tell Nudge anything…", with Nudge's mark and the mic; on the other tabs a small orb with the mark. Tapping it opens the box docked on the keyboard: type or speak to make a promise, reminder or note; later, act on existing ones. Was "Tell Nudge". In components, `ActionBar`. |
| Drawer | What the menu (≡, top left of every tab) opens, as does a swipe in from the left edge: you, your streak and stars, and Settings. |
| Chat | Where Nudge answers what you sent from the action bar. It opens by itself when you send, and shows the same cards as making things by hand, filled in from what you said; you confirm there. Not chat between people. |
| Nudge agent | The AI behind the action bar, the chat and Ask Nudge. It only proposes; the user taps to save. On screen just "Nudge". In code `agent`. |
| Note | One per day, plain text, lines can be tagged to a friend. |
| Star | Points earned by completing a bubble or writing a note about a friend, plus 100 once for adding your first friend. A running count. Nothing to spend them on yet. |
| Ghost | A friend who isn't linked to you: a soft white shape with their initials, or their contact photo if they have one. |
| Link | The connection between a user's friend entry and that friend's own account. |

Status values in the database may use a standard backend word where the screen word differs (`cancelled` in the database and API; "Call it off" and "Called off" on screen). The screen words can change; the database names the behaviour.

Every word a person reads (screens, notifications, the agent's fixed lines, the plain part of PRs and specs) follows `docs/copy.md`: what happened and what to do, in everyday words, and nothing that sounds like AI.

Let it go is back since 2026-12-26, only as the answer that ends a missed promise. Idea is back since 2026-12-27, for what Nudge suggests; the dice say it. Retired words: Not today, pips, strike, never miss twice, cleared day, overdue (now late), reach-out, pick, move, deck, catch-up nudge, timely nudge, kept in a row, weekly streak, Up Next, Later, your nudge, Dismiss, pass, Tell Nudge (as a name; now the action bar), GlassChip (now Chip). They do not appear in new code. In code a regular promise is `regular`.

## Run and test

First time on a Mac: `pnpm install`, Docker Desktop running, then `(cd apps/ios && xcodegen generate)` (again after any change to `project.yml`). Commands below run from the repo root.

- Run the API: `pnpm dev`. It starts the local Postgres, makes and migrates its own database `nudge_local` (tests use `nudge_test`), allows the test sign-in, reloads on save, and points Debug builds at this Mac by name. Ctrl-C stops the API; `pnpm --filter @nudge/api db:down` stops the database.
- Run the iOS app: open `apps/ios/Nudge.xcodeproj`, pick a scheme, press Run.
  - **Nudge Staging**: the app against `pnpm dev`, on the simulator or an iPhone on the same Wi-Fi (allow "local network" the first time). Has the "Test sign-in" button.
  - **Nudge Staging (staging server)**: the app against staging, with real Sign in with Apple. For app-only changes; staging runs `main`, so it lacks unmerged server changes.
  - On an iPhone, choose your team under Signing & Capabilities (it isn't kept in the repo).
- Backend tests: `pnpm --filter @nudge/api test`; with the database: `pnpm --filter @nudge/api db:up && pnpm --filter @nudge/api test:integration`.
- iOS tests: `xcodebuild test -project apps/ios/Nudge.xcodeproj -scheme "Nudge Staging" -destination "platform=iOS Simulator,name=iPhone 18 Pro"`. The sign-in journey (needs `pnpm dev`): the same with `-scheme "Nudge Journeys"`. Don't pass `CODE_SIGNING_ALLOWED=NO` to it: an unsigned app can't keep its session, so the API gets no token.
- Regenerate the Swift client from OpenAPI: `pnpm --filter @nudge/api openapi && scripts/gen-swift-client.sh`, and commit both.
- Format the Swift code: `swift format --in-place --recursive apps/ios/Sources apps/ios/Tests apps/ios/UITests apps/ios/NudgeUI` (CI fails on unformatted code; rules in `apps/ios/.swift-format`)
- Change an iOS package version: edit `apps/ios/project.yml`, run `scripts/update-ios-pins.sh` (`--latest` also updates the packages underneath), commit `apps/ios/Package.resolved` (CI builds only those versions)

## Tests

Before adding a test, answer these; a test that fails one is rewritten, replaced by a cheaper check, or not added.
- **Name the break.** One sentence: what realistic change to the code turns it red.
- **The expected answer comes from the spec** or a worked example, never from running the code and copying its output.
- **Cheapest check first:** the compiler, a lint rule or the generated client before a test.
- **Test what a user or API caller sees** (screen state, HTTP status and body, data read back), never private state or call counts. Infrastructure tests (the `_test` guard, migrations, the job queue) may check the infrastructure itself.
- **Fake only the outside world** (network, Apple, Supabase, the clock). Integration tests use the real database and our real code; unit tests run without a database and may stand in for another module at its public interface.
- **A fix comes with a test seen failing without it** (red-green), shown in the PR.
- **A flaky test** (passes and fails on the same code) is fixed or deleted within a week. Moving it out of the required checks while that happens is the one exception to "never weaken a failing test", and needs the founder's OK in the PR. Never retry a failed test to get green.

What each stage adds: spec section 9, "Testing by stage".

## UI components (Q28)

- Screens are built only from NudgeUI components and its tokens (colours, type, spacing, radii, glass, motion). No one-off colours, fonts or sizes in a screen.
- NudgeUI stays small (about a dozen components). A new component, or a change to how one looks, goes in its own pull request with the code, a preview of every state, screenshots, and the matching component on the board's Components page. Tim approves it before anything uses it.
- Colour carries meaning (2026-12-07; actions 2026-12-13): maroon for promise things (a promise's own sheet keeps its maroon, apart from Call it off and "I can't make it", which are quiet), the one main button, and every action that does something for the friend (Did it, Promise, Show up now), with setting aside (Skip, Call it off, Let it go) dark or quiet; blue only for "this is a nudge" (stamps, labels, rhythm, the reroll dice) (apart from the spec's named exceptions: the streak flame's colours and the Text draft, drawn as the blue message bubble it becomes); text links and controls in ink soft at medium weight; labels on promise sheets in ink soft. Whether every label moves from blue to ink soft is still open (Tim is choosing on the board).
- Snapshot tests lock each approved component. A failing snapshot is a design change: it needs the same approval, never a re-record to get green.

## Pull requests (the founder reviews and merges)

- Fill in `.github/pull_request_template.md`: plain language on top, with an everyday example and how to check it; technical detail below. Keep the code itself plain enough to read when fixing something.
- Run `/code-review` before asking for a merge, and say what it found. Fix what can happen to today's users, and any build, test or deploy breakage; list the rest in the PR under "Later", unfixed.
- Once something runs on a phone, show it in a screenshot.

## Build for now

- Build what today's users (the founder, then a few testers) and the feature in hand need. A case that can't happen yet becomes one line under "Later" in the feature's spec, not code.
- Before adding a script, check, table or setup step, name the user-visible problem it solves today.

## Never

- Commit secrets.
- Delete or weaken a failing test to get green.
- Edit the production database by hand.
- Add a surface (web, helper, worker) that is not in section 4 of the spec.
- Call an AI model from the phone.
