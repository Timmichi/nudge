# 015 Notes (F8): plan

Status: approved by Tim 2026-12-21 ("yes start building notes with that"), with yes to (a) and (b) and two
additions: pasting, and a "?" only on a guessed date (spec decisions 13 to 16). Builds on the note store from F6
(`modules/notes/lines.ts`), the chat's notes in `modules/agent/agent.ts`, the AI log and caps in
`modules/ai/calls.ts`, the jobs in `modules/jobs/boss.ts`, and the day words in `rules/day-words.ts`.

## Tables (spec, "Tables"; migrations 0025 on, each its own PR; limits as CHECKs added NOT VALID then validated)

- **0025 `note_lines`**: `id`, `note_id` (deleted with the note), `user_id`, `position`, `text` (1 to 2,000),
  `written_on` (date), `event_on`, `event_until`, `event_span` (`day`, `days`, `week`, `month`), `event_words`,
  `event_state` (`guessed` for vague words, `read` for exact
  words, `confirmed` by you), `known` (`you`, `nudge`, `removed`), `known_text` (up to 80), `about_me`
  (`you`, `auto`, `removed`: a removed Me tag never comes back, like a friend's), `read_at`. Indexes: (`note_id`,
  `position`), (`user_id`, `event_on`) for the nightly job. Each line in `notes.body` moves in with its id; its
  `written_on` is its note's day.
  `note_tags.line_id` becomes a real link (deleted with the line); `state` becomes `you` (was `confirmed`), `auto`
  (was `suggested`), `unsure` ("Sam?", waiting for a tap) or `removed`.
- **0026** `friends.other_names` (text[], empty); `ai_calls.purpose` gains `read_lines`. (0028 is the consent
  version's; re-check main's migrations before each push.)
- **0027** `notes.body` goes, once no code reads it (a later PR than 0025, so the API running during a deploy still
  works).
- **Later PRs**: `friends.hidden_patterns` (with What Nudge knows), `bubbles.from_line` and the
  `note:<friend>:<line>:<date>` key (with nudges from notes).

## Routes (spec, "Routes"; all under `/v1`, Zod into `openapi.json`, then the Swift client)

- `GET /notes?before=2026-12-20` → `{ days: [{ day, title, firstWords, faces: [friendId] }], more }`, 30 days a page.
- `GET /notes/:day` → `{ day, title, version, lines: [{ id, text, writtenOn, tags: [{ friendId, state }], me,
  date: { on, until, span, sure } | null, known }] }`; `sure` is false only while `event_state` is `guessed`. A day with no note answers an empty page (it's made on the
  first save).
- `PUT /notes/:day` with `{ title, version, lines: [{ id, text }] }`: the app makes a new line's id (a UUID). Answers
  the page as `GET` does, with code's tags already on it, and `crisis: true` when a new or changed line has the crisis
  words. 409 `note_full` (over 20,000), 409 `changed` (another phone saved since `version`, which is the note's
  `updated_at`), 400 for an id on another page.
- `PATCH /notes/lines/:id` with any of `{ tags: { add, remove }, me, date: "confirm" | { on } | null, known }`.
- `DELETE /notes/:day`, `POST /notes/:day/restore`; `GET /notes/search?q=&friendId=`.
- `GET /friends/:id/notes?before=` → `{ knows: [{ key, text, lineId?, writtenOn? }], lines, more }`, 50 a page;
  `DELETE /friends/:id/patterns/:key`.
- `POST /notes/today/lines` and `/batch` stay, now writing to `note_lines`.

## Saving and tagging

- **Pasting** (Tim, 2026-12-21): the save path splits any line with line breaks into lines there, and a line over
  2,000 characters at its last sentence end (". ", "! ", "? ") before 2,000, or at 2,000 with none; the first piece
  keeps the id, the rest get new ones. Code only, never the AI. A long typed line under 2,000 stays one line, tagged
  to every friend it names.
- **Dates** (`lineDate` in `rules/day-words.ts`, beside `dayFor`): `guessed` for "next week", "this weekend", a month
  alone, "in N weeks/months" (the chat's `dayGuessed` words, #709, plus "next week"); `read` for exact words ("Jan 3
  to 10", "Friday", "on the 7th", "at Christmas").
- `PUT` runs in one transaction under the note lock (as `remember` does): keeps ids, sets `written_on` to today on new
  lines, empties `read_at` on changed words, drops the date only when its `event_words` are no longer in the line,
  and tags by code (`mentionedIn` plus `other_names`; two Sams give one `unsure` tag each). Never logs the words.
- **The reading call** (`modules/ai/read-lines.ts`): a pg-boss job per person, at most once a minute, reads every line
  of theirs not yet read, in one call, and only with Allow given, the agent on, and under 100 `read_lines` calls that
  day and the month's cap. Lines with crisis words are marked read without being sent. Sent per line: `{ ref, text }`
  plus up to 2 tagged lines above it as context; friends as `f1`, `f2` labels, `me`, `none`, `unsure`. Back per line:
  `who`, `dateWords`, `lasting`, `fact` (up to 80). Code checks each label is on the list, turns `dateWords` into a
  date with `lineDate`. Room for "Who?" (board with Tim): a `who` of `unsure` could later carry the AI's likely
  friends as choices, stored as `unsure` tags. The prompt says never to mark feelings, health, religion, sexuality or politics as lasting
  (an eval case, not a code check). Contact details masked; log words kept 14 days as for `tell`.
- The app saves a moment after typing stops and reads the page again a few seconds later for Nudge's tags.

## The app (frames in the board's "Notes" group)

- NudgeUI first, each its own PR with previews and snapshots, for Tim's OK: the note line with its tags and the
  empty tag spot (`tags appear`), "Sam?" (`which Sam`), the date chip (`the date chip`), What Nudge knows with
  removing one (`Friend/about`).
- Then the screens: Notes list, today's page (the editor, line by line), a friend's page section, search, the mic.

## PR order

Server: S1 tables → S2 page routes → S3 line, delete and search routes → S4 `lineDate` and dates on save → S5 the
reading call → S6 What Nudge knows and patterns → S7 the AI jobs read lines per the spec's table → S8 nudges from
notes → S9 consent words, asking for more, "Set Noah's birthday?". App: I1–I4 NudgeUI (start now, no server needed),
then I5 onward on the generated client.
