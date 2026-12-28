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
  the list ignored; "she" unclear gives "Who?" with the likely friends; answering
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
- [ ] **I8. The sentence under a nudge's fields, and Nudge noticed,** open the line.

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

Notes, second pass (spec, "One running list"; Tim, 2026-12-24)
- [x] **N1. NudgeUI**: New note as a pencil, 15 pt words in the list, 17 pt on the page.
- [x] **N2. The list**: swipe, then tap Delete; "Note deleted · Undo" under the title; the orb beside the pencil.
- [x] **N3. Names and dates under each line** of the open note.
- [x] **N4. Search by words**, in place of #793. Later: friends, meaning, and the consent sheet they need; the words found
  in bold; opening the note at the line.

Searching notes (spec, "Searching notes"; 2026-12-23)
Nothing goes to Voyage AI until there's a key and an Allow on version 3, so every task here is safe to merge before both.
- [x] **M1. Several friends in the word search.** Shows: notes about both come before notes about one, page after page;
  a friend with no words lists their lines; an app that sends one friend gets what it always did.
- [x] **M2. The table, the Voyage client and the pass that fills it** (the client faked in tests). Shows, each seen
  failing first: lines about nobody, only about you, on a deleted page, in a note with crisis words, or whose fact you
  removed (any piece of a split too) are never sent; a phone number goes as "[phone]"; an Allow on version 2 sends
  nothing and keeps the chat; new words get new numbers and stale ones are never saved; deleting a line or the account
  deletes its numbers; no key, no request.
- [x] **M3. Close in meaning** (`/v1/notes/search/close`). Shows: no note in both lists; an unrelated note stays out; a
  search with crisis words is never sent; Voyage AI slow, down or without a key is an empty list. Timed at 5,000 lines.
- [ ] **M4. F: Voyage AI's setup** (spec, "Setup for Tim"), once M1 to M3 are live and the iPhone has the version 3 sheet.
- [ ] **M5. F (or an agent): one live run by hand**, which sets the floor with real notes.
- [x] **M6. The chat message says which friends were picked with @** (after the chat redesign, #902 to #964).

Picking a friend with @ (spec, "Picking a friend with @"; 2026-12-23). Notes and search use N2 and N3 as they are.
- [x] **N1. The spec**, this.
- [x] **N2. NudgeUI: the friend list.** Shows, light, dark, at the largest text and on the smallest phone: 1, 5 and 42
  friends with half a row showing, two Sams with their last names, a long name cut. F's OK.
- [x] **N3. The rules, with no screen.** Shows, each seen failing first: an @ in an email address opens nothing; no match
  closes it and leaves the words; a pick puts in the name and a space; Backspace takes a whole marked name; a changed
  letter takes the mark off.
- [x] **N4. The server reads a first and last name in an earlier message** (spec 010). Shows: with two Sams, "How is Sam
  Lee doing?" and then "What should I ask him?" still sends Sam Lee's notes.
- [x] **N5. The chat** (spec 010, "Picking a friend with @"). Shows: "Dinner with @sa", a tap on Sam Lee, and the
  message going with his id; Retry sends it again; the chat closed and opened keeps the mark; a picked friend deleted
  before Try again isn't sent.

A line Nudge won't use (spec, "A line Nudge won't use"; 2026-12-23)
K2 and K3 merge after the new Notes pages.
- [x] **K1. The spec**, this.
- [x] **K2a. The column** (0041) **and every reader.** Shows, each seen failing first: a marked line, and a line in a marked
  note, is left out of each job that reads notes (the chat's three reads, its look-up and its count, What Nudge knows,
  nudges, drafts, the reading call to read and as context, search numbers and search by meaning); a mark made while a
  request is out holds.
- [x] **K2b. Marking and allowing.** Shows, each seen failing first: an edit, a split and a join keep the mark; the fact a
  marked one replaced stays struck through; the open nudge ends and a promise stays; allowed brings the same words back,
  or has the line read again.
- [x] **K3. The fields** (`allowed`, `wholeNote`, `wontUse`, `by`). Shows: B can't mark A's line; an app that sends
  `removed` as today gets what it always did.
- [ ] **K4. The phone**: the mark in the note and the list, the ⋯ menu, × in What Nudge knows, Undo.

"Who?" with no guess (spec, '"Who?" with no guess'; Tim, 2026-12-26)
- [x] **U1. The table** (0044) **and every reader.** Shows: only an `unsure` or `removed` tag has no friend, at most one a
  line; the page sends it with no `friendIds`, and never once it's `removed`.
- [x] **U2. Asking and answering.** Shows, with a fake AI: one a line, the first word; none beside a "Who?" with guesses, nor
  for a friend already on the line; a pick and Not a friend reach the page's lines about the same person, and hold after an
  edit; two accounts' lines with the same id each have their own.
- [x] **U3. The iPhone's tray**, titled 'Who is "he"?', with Not a friend first. Shows: a "Who?" with guesses keeps its
  menu; × or ✓ with nothing picked changes nothing; at the largest text neither the question nor Not a friend is cut.
