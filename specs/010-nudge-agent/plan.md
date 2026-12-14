# 010 The Nudge agent (F9, with F11's reminders): plan

Status: DRAFT (2026-12-14), waiting for the founder's OK on the tables and the API below. For today's users only
(CLAUDE.md, "Build for now"). **Builds on F6** (`specs/007-hold-drop`): its migration brings `note`, `note_tag`,
`ai_calls.action_id` and the `text_draft` call, and its `POST /v1/bubbles/:id/draft` is the draft the agent redrafts.
F6 is merged first. Reminders' own rules (the card, pings, the tray, Settings) go in `specs/011-reminders/spec.md`,
written first; this plan lists only the tables and routes both need.

## Proposed tables (migrations take the next free numbers)

- **`ai_calls`, more kinds and the words for 14 days.** `purpose` gains `tell`, `tidy` and `screen` (redrafts use
  F6's `text_draft`); `result` gains `off_topic`, `cannot_help`, `crisis` and `blocked`; new `input_text` and
  `output_text` (text, nullable), emptied by the nightly job after 14 days and always empty for `tidy` and `crisis`.
  Each CHECK added NOT VALID then validated, as `0011` does. *Why:* caps, the pause and debugging read it.
- **`users`, two columns.** `agent_consent_at` (timestamptz, null until Allow) and `agent_paused_until`
  (timestamptz, set after 5 blocked messages in a Nudge day, or by hand). *Why:* the gate checks both before any AI call.
- **`reminders`.** `id`, `user_id`, `friend_id` (null = Just me), `what` (1 to 140), `details` (default ''),
  `happens_on` (date, null), `promise_id` (null, unique: at most one reminder per promise, Q33), `action_id`
  (unique per user: a resend makes nothing twice), `done_at`, `deleted_at`, `created_at`, `updated_at`. No `repeats`
  until F12 ("Build for now").
- **`reminder_pings`.** `id`, `reminder_id` (ON DELETE CASCADE), `day` (date), `time` (time), `sent_at` (null until
  sent), unique (`reminder_id`, `day`, `time`). One or more per reminder (F11a, "+ Add another time").
- **`push_devices`.** `id`, `user_id`, `token` (unique), `environment` (`sandbox` or `production`), `updated_at`.
  *Why:* pings go out by APNs from the server (CLAUDE.md, Push), which needs each iPhone's push address.
- **No chat table.** The chat lives on the phone (spec, decision 10). No feedback table: feedback goes by mail.

## Proposed routes (all under `/v1`, each into `openapi.json`, then the Swift client)

- **`POST /v1/agent/messages`**: `actionId`, `text` (1 to 2,000), `spoken`, `pinned` (a card or nudge id, optional),
  `turns` (the last 10). Runs the gate, prepare, `screen` beside `tell`, and the answer check; answers
  `{ line, answer }` or one of Nudge's fixed outcomes (`off_topic`, `cannot_help`, `crisis`, `paused`, `daily_limit`).
  A resent `actionId` answers the same thing with no second call.
- **`POST /v1/agent/tidy`**: `text` → `{ text }`, contact details masked and restored; falls back to the raw words.
- **`POST /v1/agent/consent`**: `allow` (true / false) → 204; `GET /v1/me` gains `agentConsent` and `agentPausedUntil`.
- **`POST /v1/bubbles/:id/draft`** (F6): gains the `screen` beside a `tell`, and the crisis outcome.
- **`POST /v1/notes/today/lines/batch`**: `lines` (each `actionId`, `text` 1 to 500, `friendIds`), all-or-nothing;
  runs the crisis word list first. F6's one-line route is unchanged.
- **Reminders**: `POST /v1/reminders` (`actionId`, `friendId`, `what`, `details`, `happensOn`, `pings`, `promiseId`),
  `GET /v1/reminders` (open ones, soonest ping first, for the tray), `PATCH /v1/reminders/:id`,
  `POST /v1/reminders/:id/done`, `DELETE /v1/reminders/:id` (to Recently deleted, 30 days, like a bubble).
- **`PUT /v1/me/push-device`**: `token`, `environment` → 204, sent when the app opens and iOS gives a token.

## API (`apps/api`)

- **`src/modules/ai/`** stays the only place that calls Anthropic: `tell`, `tidy` and `screen` beside reroll and
  `text_draft`; the gate (consent, pause, caps from `calls.ts`, 2,000 characters, `@fastify/rate-limit` 5 a minute on
  `/v1/agent/*`, new); the crisis word list and the phone/email masking in `src/rules/` (plain functions, tested
  alone); Zod answer forms with every length limit; the off switches `AGENT_ENABLED` and `AGENT_JOBS`.
- **`src/modules/agent/`**: the routes above. **`src/modules/reminders/`**: reminder routes and their checks, and a
  pg-boss job each minute that sends due pings by APNs (idempotent: a ping sent is marked, never sent twice).
- **`apps/api/evals/`**: promptfoo config and the 51 cases; a CI job on changes to `modules/ai/**` or `evals/**` and
  nightly, with `ANTHROPIC_EVAL_KEY`; Node pinned to 22.22.2 or later there (promptfoo needs it).

## iOS (`apps/ios`), a second track

- **NudgeUI first, each its own PR with previews for the founder's OK:** the two-bubble mark and its cooking
  animation; the chat (Nudge's line, cards, the in-place change line with Undo, suggestion chips); the listening bar;
  the consent sheet; the crisis screen; the reminder card (F11a).
- **The chat** opened from the pill, the orb and every Ask Nudge pill; kept on the phone until New chat or 3 AM.
- **Speaking**: SpeechAnalyzer on the phone, tap to start, ✓ to finish, 2 minutes; then `tidy`.
- **Reminder pings**: ask for notifications at the first reminder, send the push token; the tray from
  `GET /v1/reminders`.

## Setup only the founder can do

- `ANTHROPIC_EVAL_KEY` (a second key with its own small limit) into GitHub's secrets; the $25 monthly limit on the
  production workspace in the Anthropic Console; an APNs key (.p8) from Apple Developer into Railway for staging and
  production.
