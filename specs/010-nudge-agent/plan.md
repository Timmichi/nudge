# 010 The Nudge agent (F9, with F11's reminders): plan

Status: approved by the founder on 2026-12-16, the tables and the API below included. For today's users only
(CLAUDE.md, "Build for now"). **Builds on F6** (`specs/007-hold-drop`): its migration brings `note`, `note_tag`,
`ai_calls.action_id` and the `text_draft` call, and its `POST /v1/bubbles/:id/draft` is the draft the agent redrafts.
F6 is merged first. Reminders' own rules, tables and routes (the card, pings, the tray, Settings, devices) are in
`specs/012-reminders/`; the chat saves its reminder cards through those routes and its promise cards, reminder
included, through `POST /v1/bubbles`.

## Proposed tables (migrations take the next free numbers)

- **`ai_calls`, more kinds and the words for 14 days.** `purpose` gains `tell`, `tidy` and `screen` (redrafts use
  F6's `text_draft`); `result` gains `off_topic`, `cannot_help`, `crisis` and `blocked`; new `input_text` and
  `output_text` (text, nullable), emptied by the nightly job after 14 days and always empty for `tidy` and `crisis`.
  Each CHECK added NOT VALID then validated, as `0011` does. *Why:* caps, the pause and debugging read it.
- **`users`, two columns.** `agent_consent_at` (timestamptz, null until Allow) and `agent_paused_until`
  (timestamptz, set after 3 harmful messages in a Nudge day, spec decision 9, or by hand). *Why:* the gate checks both before any AI call.
- **Reminders, pings and devices:** `specs/012-reminders/plan.md`.
- **No chat table.** The chat lives on the phone (spec, decision 10). No feedback table: feedback goes by mail.

## Proposed routes (all under `/v1`, each into `openapi.json`, then the Swift client)

- **`POST /v1/agent/messages`**: `actionId`, `text` (1 to 2,000), `spoken`, `pinned` (a card or nudge id, optional),
  `turns` (the last 20; talk first, 2026-12-20). Runs the gate, prepare, `screen` beside `tell`, and the answer check; answers
  `{ outcome: "answered", line, answer }` or one of Nudge's fixed outcomes (`off_topic`, `cannot_help`, `crisis`,
  `paused`, `daily_limit`, and `no_consent` when Allow was never tapped: the app shows the consent sheet; Tim OK'd it
  2026-12-16). The agent switched off and the app's month used up answer `daily_limit` (the same screen). 503
  `nudge_unavailable` when Nudge can't be reached ("Couldn't reach Nudge · Try again"), 429 at 6 a minute. A resent
  `actionId` answers the same thing with no second call.
- **`POST /v1/agent/tidy`**: `text` → `{ text, tidied }`, contact details masked and restored; falls back to the raw
  words with `tidied: false` (Tim OK'd the flag 2026-12-16).
- **`POST /v1/agent/saved`**: `actionId`, `card` (its place in the answer, from 0), `kind`, `edited` (field names:
  what, details, line, day, time, happensOn, friends, countsAs, pings) → 204, once per card (a retry changes nothing);
  404 when no answered message of yours has that actionId. 60 a minute, apart from the messages' 5.
- **`POST /v1/agent/consent`**: `allow` (true / false) → 204; Allow covers the chat, tidying and Text drafts; the
  nightly nudge ideas don't check it (Tim 2026-12-16); `GET /v1/me` gains `agentConsent` and `agentPausedUntil`.
- **`POST /v1/bubbles/:id/draft`** (F6): gains the `screen` beside every change (the bubble's words are always yours), and the crisis outcome. Before Allow it answers 409 `no_consent` with no call (Tim 2026-12-16).
- **`POST /v1/notes/today/lines/batch`**: `lines` (each `actionId`, `text` 1 to 500, `friendIds`), all-or-nothing;
  runs the crisis word list first. F6's one-line route is unchanged.
- **Reminders and devices:** `specs/012-reminders/plan.md`.

## API (`apps/api`)

- **`src/modules/ai/`** stays the only place that calls Anthropic: `tell`, `tidy` and `screen` beside reroll and
  `text_draft`; the gate (consent, pause, caps from `calls.ts`, 2,000 characters, `@fastify/rate-limit` 5 a minute on
  `/v1/agent/*`, new); the crisis word list and the phone/email masking in `src/rules/` (plain functions, tested
  alone); Zod answer forms with every length limit; the off switches `AGENT_ENABLED` and `AGENT_JOBS`. The cap count in `calls.ts` changes: `screen` rows never count (one
  message = one of the 40), and the new results `off_topic`, `cannot_help` and `crisis` count like `ok` (Anthropic
  charged for them); tests for both.
- **`src/modules/agent/`**: the routes above. Reminders' module and the ping job: `specs/012-reminders/plan.md`.
- **`apps/api/evals/`**: promptfoo config and the 51 cases; a CI job on changes to the chat's AI code (`.github/workflows/evals.yml` lists it) and
  weekly, with `ANTHROPIC_EVAL_KEY`; Node pinned to 22.22.2 or later there (promptfoo needs it).

## iOS (`apps/ios`), a second track

- **NudgeUI first, each its own PR with previews for the founder's OK:** the two-bubble mark and its cooking
  animation; the chat (Nudge's line, cards, the in-place change line with Undo, suggestion chips); the listening bar;
  the consent sheet; the crisis screen. The reminder card (F11a) is `specs/012-reminders` I1; the chat uses it.
- **The chat** opened from the pill, the orb and every Ask Nudge pill; kept on the phone until New chat or 3 AM.
- **Speaking**: SpeechAnalyzer on the phone, tap to start, ✓ to finish, 2 minutes; then `tidy`.

## Setup only the founder can do

- `ANTHROPIC_EVAL_KEY` (a second key with its own small limit) into GitHub's secrets; the $25 monthly limit on the
  production workspace in the Anthropic Console. (The APNs key: `specs/012-reminders/plan.md`.)
