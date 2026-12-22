# 015 Notes (F8): tasks

Status: approved by Tim 2026-12-21. One visible behaviour per task, one small PR each, stacked with `gh stack`. **F** marks a
step only Tim can do. AI tests are paused (2026-12-20): eval cases are written, not run, and each AI PR says "Not
checked against the real AI (tests paused 2026-12-20)".

- [x] **0. F: the spec** (approved 2026-12-20).
- [x] **0a. F: OK the tables and routes** in `plan.md` (2026-12-21).

Server
- [x] **S1. Lines in their own table** (0025, with `note_line_dates`, OK'd 2026-12-21). Shows: a page saved before the migration reads back the same lines,
  ids and tags; deleting a line deletes its tags; "Anything to remember" and Save as a note still save, resend and
  fill up as before; the chat still gets a friend's 20 newest lines.
- [x] **S2. Read and save a page** (`GET /notes`, `GET` and `PUT /notes/:day`, 0026 `other_names`). Shows: a new
  line gets today as its written day, also on an old page; an edit keeps it; "Priya got the job" comes back tagged
  Priya, "sam" with two Sams as two `unsure` tags; a removed tag stays removed after an edit; a pasted block splits
  at its line breaks and a 2,500-character paragraph at its last sentence end before 2,000; 409 `changed` and
  `note_full`; `crisis: true`; B gets 404 on A's day; a 1,500-character typed paragraph stays one line.
- [x] **S3. One line, delete and search** (`PATCH /notes/lines/:id`, delete, restore, search, a friend's lines).
  Shows: a hand tag "Pri" saves Pri for Priya and tags the next line; a deleted note's lines leave search and the
  friend's page and come back on restore; B can't patch A's line.
- [x] **S4. Dates by code** (`lineDate` beside `dayFor`). Shows the spec's cases: "Jan 3 to 10" a span, "at
  Christmas" Dec 25, "next week" written Tue Dec 1 the week of Dec 7, written Sun Dec 20 the week of Dec 21, "Tuesday"
  written Sun Dec 20 Tue Dec 22, "on the 3rd" written Dec 20 Jan 3, "last Friday" past; a typo fix keeps the date;
  "next week", "this weekend", "March", "in 3 weeks", "sometime next month" come back guessed ("?"), "Jan 3 to 10",
  "Friday", "on the 7th" sure; "this weekend" written Mon Dec 21 is Dec 26 to 27; "Saturday ... sometime next month"
  gives 2 dates.
- [x] **S5. The reading call** (0026 `read_lines`). Shows, with a fake AI: a new line read once, not again until its
  words change; a line about nobody never sent again, not even as context; crisis lines never sent; a label not on
  the list ignored; "she" unclear gives "Who?" with the likely friends, and none likely gives no "Who?"; answering
  "Who?" on one line answers the page's lines with the same person; nothing sent without Allow, then read once Allow
  is given; one call a minute, 100 a day. Eval
  cases written for "Reading a line" and "Lasting or not".
- [x] **S6. What Nudge knows** (`known`, patterns in `rules/patterns.ts`, `hidden_patterns`). Shows: a lasting line
  listed with its source line and day; removed stays removed; "You mostly text Priya" from 90 days of history.
- [x] **S7. The AI jobs read lines** (chat, ideas, rerolls, text draft) with `written`, `on`, refs, limits per the
  spec's table, Me lines, "From your note, Tue Dec 1". After #663 and talk-first; eval cases written. Left for later:
  a chat card's day checked against Me dates ("You noted you're away Jan 3 to 10"), which needs a new field on the
  card in the API.
- [x] **S8. Nudges from notes overnight** (`from_line`, the key, 3 a morning, quote check, consent). Shows the spec's
  "Nudges from notes" rules with a fake AI and clock; deleting the line ends its open nudge.
- [ ] **S9. The words around it**: consent sheet, "I don't know much about Jeun yet…", "Set Noah's birthday?".

iOS (NudgeUI first; each needs Tim's OK before a screen uses it)
- [x] **I1. NudgeUI: a note line with its tags** and the empty tag spot (frame `Notes/today · tags appear`).
- [x] **I2. NudgeUI: "Sam?"** (frame `which Sam`).
- [x] **I3. NudgeUI: the date chip** and its tray: That's right, another day, No date (frame `the date chip`); up to
  2 chips a line, guessed and exact alike apart from the "?".
- [x] **I3a. NudgeUI: "Who?"** dotted chip and its menu ('Who is "she"?', likely friends, Someone else…, Not a
  friend); "Sam?" uses Not a friend too.
- [x] **I3b. NudgeUI: Split into lines** button and Undo (frames OK'd 2026-12-21).
- [x] **I4. NudgeUI: What Nudge knows** and removing one (frames `Friend/about · What Nudge knows`, `removed one`).
- [x] **I5. The Notes tab**: the list, today's page, saving as you type, Nudge's tags arriving, "Who?" answered,
  Split into lines with Undo.
- [ ] **I6. A friend's page**: What Nudge knows, their lines by day with Open, search.
- [ ] **I7. Search all notes; Recently deleted notes; the mic and Tidy on Notes** (Tidy returns one line per
  thought).
- [ ] **I8. Why this nudge and Nudge noticed** open the line.

How you talk (spec, "How you talk", 2026-12-22). In this order; each a small PR.
- [ ] **V0. F: OK `how_you_talk`, `DELETE /v1/how-you-talk/:id`, `POST /v1/bubbles/:id/draft/sent` and `howYouTalk`
  on `GET /v1/knows`** (spec, "For Tim's OK: how you talk").
- [ ] **V1. The table and its routes.** Shows: × keeps a line removed, also when Nudge notices it again; B can't
  remove A's line; at most 50 lines.
- [ ] **V2. Your words from the chat** (`noticed` in the answer form, code's checks, friend picks). Shows: the
  grammar budget test still passes; a word not in your messages, a friend's own name or a label not on the list is
  never saved; "dinner with the boys Friday" with that line gives one card with Sam, Leo and Noah.
- [ ] **V3. Your style, by code.** Shows: 5 lowercase messages today make "Writes short, lowercase messages"; 4 don't;
  at most once a day.
- [ ] **V4. Drafts you changed** (`draft/sent` and the comparison). Shows: "basketball" changed to "hoops" twice makes
  one word line, once makes none; a full rewrite teaches nothing; "see ya" added twice makes the sign-off line.
- [ ] **V5. The lines go to the chat and Text drafts** (15, yours first, cached), with the prompt's rules on
  matching style and never commenting on feelings; eval cases written, run by hand.
- [ ] **V6. The How you talk group** on the What Nudge knows page (after spec 010's A7), with its line under it.

Later
Notes found by meaning (spec, "Notes found by meaning (later)"). Moved here on 2026-12-22: the chat's notes look-up
(spec 010, tasks L0 to L9) comes first, and these are built only if its evals show search words missing real notes.
In this order: nothing goes to Voyage until M4's consent words are allowed, so M2 and M3 are safe to merge before it.
- [ ] **M0. F: OK `note_line_vectors` and `ai_calls` `embed`** (spec, "For Tim's OK"). Then, before M2 is switched on
  in production: the Atlas setup steps, and a check that production's Supabase offers `vector` 0.8 or later
  (staging offers 0.8.2).
- [ ] **M1. pgvector everywhere, and the table.** The local and CI Postgres images gain pgvector (today
  `postgres:17-alpine`, which has none; CI pulls from Amazon's mirror since Docker Hub refused GitHub on 2026-12-16,
  so find a mirror with pgvector first), the migration (`vector` in Supabase's `extensions` schema), `embed`.
  Shows: deleting a line or an account deletes its vector.
- [ ] **M2. Lines get their vector in the reading pass** (a Voyage client, faked in tests). Shows: a tagged line gets
  one vector, once; an edit replaces it; a stale answer after a fast edit is dropped; crisis, untagged, Me-only and
  known lines are never sent; nothing is sent before an Allow on version 3; Voyage down leaves the lines for the next
  pass and nothing else fails.
- [ ] **M3. The backfill job.** Shows: every waiting line of an allowed user gets a vector; a second run sends nothing.
- [ ] **M4. The consent words, version 3** (spec 010 "Fixed words", the Settings subtitle, `CONSENT_VERSION` and
  `AgentConsentSheet.version` to 3; a NudgeUI copy change, F's OK on the screenshot).
- [ ] **M5. The chat's lookup by meaning, and the golden set.** Shows: the golden pairs found from stored vectors;
  "Mom loves gardening" kept out by the floor; Voyage slow past 1 second still answers by words; a friend with 40
  lines or fewer sends nothing to Voyage.
- [ ] **M6. F (or an agent): the live golden run by hand**, which sets the floor and checks 512 against 1024.
