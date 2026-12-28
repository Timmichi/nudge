# 015 Notes (F8): plan

Status: approved by Tim 2026-12-21 ("yes start building notes with that"), with yes to (a) and (b) and two
additions: pasting, and a "?" only on a guessed date (spec decisions 13 to 16); then, on the board, "Who?", 2 date
chips a line and Split into lines (decisions 17 to 19). Tim OK'd the `note_line_dates` table in 0025 and the Split into
lines frames the same day ("looks good"). Builds on the note store from F6
(`modules/notes/lines.ts`), the chat's notes in `modules/agent/agent.ts`, the AI log and caps in
`modules/ai/calls.ts`, the jobs in `modules/jobs/boss.ts`, and the day words in `rules/day-words.ts`.

## Tables (spec, "Tables"; migrations 0025 on, each its own PR; limits as CHECKs added NOT VALID then validated)

- **0025 `note_lines`**: `id`, `note_id` (deleted with the note), `user_id`, `position`, `text` (1 to 2,000),
  `written_on` (date), `known` (`you`, `nudge`, `removed`), `known_text` (up to 80), `about_me`
  (`you`, `auto`, `removed`: a removed Me tag never comes back, like a friend's), `read_at`. Index (`note_id`,
  `position`). **`note_line_dates`**: `line_id` (deleted with the line), `place` (1 or 2), `starts_on`, `ends_on` (empty for one day), `span`
  (`day`, `days`, `week`, `month`), `words`, `state` (`guessed` for vague words, `read` for exact words, `confirmed`
  by you); index (`user_id`, `starts_on`) for the nightly job. Each line in `notes.body` moves in with its id; its
  `written_on` is its note's day.
  `note_tags.line_id` becomes a real link (deleted with the line); `state` becomes `you` (was `confirmed`), `auto`
  (was `suggested`), `unsure` ("Who?" or "Sam?": one row per likely friend, waiting for a tap) or `removed`; new
  `said` ("she", "Sam") and `person` (the reading call's key for one unclear person across the page) on `unsure`
  rows.
- **0026** `friends.other_names` (text[], empty); `ai_calls.purpose` gains `read_lines`. (0028 is the consent
  version's; re-check main's migrations before each push.)
- **0027** `notes.body` goes, once no code reads it (a later PR than 0025). First it copies in any body line missing
  from `note_lines` (written by the release before during 0025's deploy). No tag needs turning: 0025's state check
  already refuses `confirmed` and `suggested`.
- **0039** drops one note per day (unique `user_id`, `day`) for a plain index on the same two, once no code leans on it.
- **0044** `note_tags.friend_id` may be empty, on `unsure` and `removed` rows only: a "Who?" with no guess, and Not a
  friend remembered. A unique index on (`line_id`, `user_id`) where it's empty keeps it to one a line.
- **0041** `notes.wont_use` (yes or no, no by default), so the server before it can still save notes while it deploys.
  It also deletes the search numbers left from lines already `removed`.
- **Later PRs**: `friends.hidden_patterns` (with What Nudge knows), `bubbles.from_line` and the
  `note:<friend>:<line>:<date>` key (with nudges from notes).

## Routes (spec, "Routes"; all under `/v1`, Zod into `openapi.json`, then the Swift client)

- `GET /notes?before=2026-12-20` → `{ days: [{ day, firstWords, faces: [friendId] }], more }`, 30 days a page.
- `GET /notes/:day` → `{ day, version, lines: [{ id, text, writtenOn, tags: [{ friendId, state }], me,
  dates: [{ place, on, until, span, sure }] (0 to 2), unsure: [{ said, friendIds }], known, wontUse }], wontUse }`;
  `wontUse` is true on a line marked "Nudge won't use this" (its `known` is then null, as before) and on a note marked
  whole, each its own mark; `sure` is false
  only while the date's `state` is `guessed`, and a `removed` date isn't sent. A day with no note answers an empty page (it's made on the
  first save).
- `PUT /notes/:day` with `{ version, lines: [{ id, text }] }`: the app makes a new line's id (a UUID). Answers
  the page as `GET` does, with code's tags already on it, and `crisis: true` when a new or changed line has the crisis
  words. 409 `note_full` (over 20,000), 409 `changed` (another phone saved since `version`, which is the note's
  `updated_at`), 400 for an id on another page.
- `PATCH /notes/lines/:id` with any of `{ tags: { add, remove }, who: { said, answer: friendId | "not_a_friend" },
  me: "you" | "removed", date: { place, to: "confirm" | { on } | null }, known, replaced: false }` (`replaced:
  false` is Not replaced) → the page as `GET` answers it; the
  page's `version` doesn't change. `who` names the "Who?" by its `said`, as the page sends it; a line has at most one
  "Who?" per word. `known` is `you` (in What Nudge knows, in your words), `removed` (Nudge won't use this) or `allowed`
  (Let Nudge use this). `{ "known": "removed", "wholeNote": true }` marks the line's whole note, and `allowed` with
  `wholeNote` lets Nudge use it again: only the note's own mark changes. `wholeNote` with anything else is a 400.
  `allowed` on a line that isn't marked changes nothing. Answering it answers every `unsure` row on the page with the same `person`: the friend picked
  becomes `you` (except on a line where you removed them by hand), the other choices are dropped, so a later edit
  naming one still tags it. Code's "Sam?" is its own person on each line; only the reading call joins lines. Adding
  one of a "Who?"'s friends by hand answers it. A hand tag learns a name when exactly one capitalised word in the line
  (2 letters or more, not a name code knows) starts the friend's first or last name ("Pri" for Priya; never "Paris").
  No date keeps the date as `removed`.
- `DELETE /notes/:day` (204), `POST /notes/:day/restore` (the page; 404 once its 30 days are up). `GET
  /recently-deleted` gains `notes: [{ day, firstWords, deletedAt, wipedOn }]`, with `DELETE
  /recently-deleted/notes/:day` (Delete now); the hourly wipe deletes a page 30 days on, as for promises.
- By note, for the running list: `GET /notes/list?friendId=&before=<note id>` → `{ notes: [{ id, day, version, lines }],
  more }`, 30 at a time, newest first; `GET /notes/one/:id`, and `PUT` with `{ version, lines }`, answering as `PUT /notes/:day` does. The app
  makes a new note's id; its day is today, or `writtenOn` in the same `PUT` (optional, a date) when the words waited on
  the phone since then. New lines get that day too, so the app sends lines typed on different days one day at a time. One still to come or over 30 days back counts as today. `DELETE /notes/one/:id`, `POST /notes/one/:id/restore` and `DELETE
  /recently-deleted/notes/one/:id` do as their by-day twins, and Recently deleted sends each note's id. The by-day routes stay for the app before the list, where a day means its
  first note.
- `GET /notes/search?q=&friendId=&before=` and `GET /friends/:id/notes?before=` → `{ lines: [line + day], more }`:
  newest day first, 50 lines a page in whole days, lines holding every word typed in any case. `knows` (`{ facts: [{ …, by: "you" | "nudge" }], patterns, replaced: [{ lineId, text, until,
  byLineId }] }`, `by` who added the fact, for Undo, the 5 newest replaced facts, struck through) joins the
  friend's route in S6. `DELETE /friends/:id/patterns/:key` (S6).
- `POST /notes/today/lines` and `/batch` stay, now writing to `note_lines`. Each call makes one new note, dated today.

## Saving and tagging

- **Pasting** (Tim, 2026-12-21): the save path splits any line with line breaks into lines there, and a line over
  2,000 characters at its last sentence end (". ", "! ", "? ") before 2,000, or at 2,000 with none; the first piece
  keeps the id, the rest get new ones. Code only, never the AI. A line under 2,000 is never split by the server; Split
  into lines is the app's (code splits at sentence ends, Undo restores), offered only on a line of more than one
  sentence with a "Who?" and someone else on it.
- **Removed dates** stay removed: S4 and S5 never write a date over a `removed` one with the same words.
- **Dates** (`lineDate` and `datesIn` in `rules/line-dates.ts`, beside `dayFor` in `day-words.ts`): `guessed` for
  "next week", "this weekend", a month alone, "in N weeks/months", "sometime next month" (the chat's `dayGuessed`
  words, #709, plus this, next or last week or month); `read` for exact words ("Jan 3 to 10", "Friday", "on the 7th",
  "at Christmas"). "This weekend" is a 2-day span in notes (`dayFor` keeps one day for chat cards). Up to 2 dates a
  line, in the order the words come. "Today" and "tonight" give no date (the written day says it). In a typed line, a
  month alone needs its full name with "in" or a year ("in March", never "June said hi" or "this may take a while"),
  and a short weekday or a day of the month needs a word like "on" before it ("on sat", "on the 7th", never "I sat
  down" or "the 3rd time"). `datesIn` reads on save; S5's date words go through `lineDate`.
- `PUT` runs in one transaction under the note lock (as `remember` does): keeps ids, sets `written_on` to today on new
  lines, empties `read_at` on changed words, drops a date only when its `words` are no longer in the line,
  and tags by code (`mentionedIn` plus `other_names`; two Sams give one `unsure` tag each). Changed words are tagged as a
  new line's would be: Nudge's own tags and Me (`auto`, `unsure`) go, code tags the words again, and the reading call
  tags them if neither code nor you did, so a split's first piece doesn't keep the paragraph's people. Tags you set or
  removed stay. A marked line stays marked, on every piece when you split it, and marks the line it's joined to. On a
  marked line or one with crisis words, which the reading call never reads, Nudge's tags stay (on a marked one, not a
  friend only the old words named). Never logs the words.
- **The reading call** (`modules/ai/read-lines.ts`): a pg-boss job per person, at most once a minute, reads every line
  of theirs not yet read, in one call, and only with Allow given, the agent on, and under 100 `read_lines` calls that
  day and the month's cap. Lines with crisis words are marked read without being sent. Sent per line: `{ ref, text }`
  plus up to 2 tagged lines above it as context; friends as `f1`, `f2` labels, `me`, `none`, `unsure`. Back per line:
  `who`, `dateWords` (up to 2), `lasting`, `fact` (up to 80), and for `unsure`: `said`, `likely` (labels) and
  `person` (the same key on lines about the same unclear person). Code checks each label is on the list, turns
  `dateWords` into dates with `lineDate` (only words the line says), and stores "Who?" as `unsure` tags, one a likely
  friend on the list: one a word on a line (two "she"s merged), none beside code's "Sam?" for the
  same word or when one of its friends is already on the line. With none of these on the line, the first word it says
  that has no likely friend is one `unsure` row with no friend, unless that line's was answered. Its `person` keys are `r:<call>:<key>`, so lines join
  only within one call and never look like code's `<line id>:Sam`. Back per line also `share`
  (`open`, `them`, `private`; decision 22), stored as `note_lines.share` (0031) for every line read; `PUT` empties it
  and Nudge's wording with `read_at` when the words change, and the next read rewords Nudge's fact or drops it when
  the new words aren't lasting. The prompt keeps only plain statements as lasting, never hints, jokes, plans,
  feelings or big second-hand news (eval cases in `evals/read-cases.ts`, not a code check). `factsFor(audience,
  facts, today)` (`modules/notes/knows.ts`; audience you, a friend, or a group) keeps every fact for you; for a
  friend, `open` ones and that friend's own `them` facts up to 42 days after `written_on`, never a replaced one; for
  a group, `open` only. Empty `share` counts as `private`. S7 sends facts to the AI only through it. The call also
  gets each friend's current facts as `k1`, `k2` refs and answers `replaces` (refs); code sets `replaced_by` on an
  older current fact of a friend the new line is about, only when the new line is lasting and in What Nudge knows
  (0031 `note_lines.replaced_by`, set null when that line goes). Contact details masked; log words kept 14 days as for `tell`.
- The app saves a moment after typing stops and reads the page again a few seconds later for Nudge's tags.

## The app (frames in the board's "Notes" group)

- NudgeUI first, each its own PR with previews and snapshots, for Tim's OK: the note line with its tags and the
  empty tag spot (`tags appear`), "Sam?" (`which Sam`), the date chip (`the date chip`), up to 2 date chips, "Who?"
  and its menu (board "note dates without a ?, and one long block"), Split into lines with Undo (after Tim's OK on
  its frame, OK'd 2026-12-21), What Nudge knows with removing one (`Friend/about`).
- Then the screens: Notes list, today's page (the editor, line by line), a friend's page section, search, the mic
  (Tidy returns one line per thought).

## PR order

Server: S1 tables → S2 page routes → S3 line, delete and search routes → S4 `lineDate` and dates on save → S5 the
reading call → S6 What Nudge knows and patterns → S7 the AI jobs read lines per the spec's table → S8 nudges from
notes → S9 consent words, asking for more, "Set Noah's birthday?". App: I1–I4 NudgeUI (start now, no server needed),
then I5 onward on the generated client.
