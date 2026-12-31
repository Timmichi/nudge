# 010 The Nudge agent (F9, with F11's reminders): tasks

Status: approved (2026-12-16). One visible behaviour per task, one small PR each. **F** marks a step only the founder
can do. Server (S) and iOS (I) run as two tracks once F6 is merged; I1 to I4 don't need the server.

- [x] **0. F: OK the tables and routes in `plan.md`**, and the questions in its PR (2026-12-16).
- [x] **0b. Reminders' spec** (F11 and F11a): `specs/012-reminders/`, approved 2026-12-16. Its tasks replace S6, S6b
  and I6 here, and its I1 is the reminder card the chat uses.
- [ ] **S1. The agent's tables.** Shows: the schema test; a `tidy` row with words refused; the 14-day clear.
- [ ] **S2. The gate and the crisis word list.** Shows: no AI call without consent, when paused, at 40 today, at
  20,000 this month, over 2,000 characters, or at 6 a minute; paused after the 3rd harmful message in a Nudge day,
  never after cursing, off-topic, can't help or crisis; "I want to end it all" while over the limit gives
  `crisis` and saves nothing.
- [ ] **S3. `tell` with `screen`.** Shows: a fake Anthropic answering each form; a refusal, a wrong form or a
  141-character What thrown away as `cannot_help`; `screen` saying self-harm wins over any card; notes sent in their
  labelled block with numbers and emails stripped; a resend makes no second call.
- [ ] **S4. `tidy` and consent.** Shows: an email kept through tidying; a lost marker keeps the raw words; Allow
  and Not now on `/v1/me`.
- [ ] **S5. Save as a note (batch lines).** Shows: 2,340 characters saved as lines, every character kept; a failed
  save saves none; a full note refused; a resend saves nothing twice.
- [ ] **S7. The evals in CI.** Shows: the 51 cases passing on staging's prompt; a forced off-topic failure blocks the PR.
- [ ] **I1. NudgeUI: the two-bubble mark and the cooking animation** (own PR, previews, F's OK).
- [ ] **I2. NudgeUI: the chat pieces** (line, cards, change line with Undo, chips, listening bar), F's OK.
- [ ] **I3. NudgeUI: the consent sheet and the crisis screen**, F's OK.
- [ ] **I4. Speaking** (SpeechAnalyzer, tap and ✓, 2 minutes). Shows: a recording on an iPhone, cut at 2:00.
- [ ] **I5. The chat, end to end.** Shows: "Dinner with Noah Fri 7, remind me at 6" → Promise it → on Today;
  "make it Sunday" changes the same card; Undo brings Friday back; closing and reopening keeps the chat.
- [ ] **I7. Too long, feedback, Report.** Shows: a 2,340-character paste kept whole in the box with the Too long line;
  the mail sheet filled in to support@trynudge.so. Save as a note waits for the Notes tab (F8; Tim, 2026-12-16).
- [ ] **T1 to T6. Talk first** (`plan.md`, "Talk first: how it's built"). Shows: a talk answer with an offer; a reply
  that claims a save dropped; 101st chat message stopped while a reroll still works; the offer's four board states on
  the simulator; the consent sheet's new words.
- [ ] **A0. F: OK `looked` and `GET /v1/knows`** (spec, "The chat feels like an agent", For Tim's OK).
- [ ] **A1. Server: `looked`.** Shows: "Looked at your notes about Noah" only when Noah's lines or facts went and the
  reply is about him;
  "Checked your Saturday" with "Sat, Dec 26: nothing else planned" for a card on an empty day, and the plan's name
  when one is there; none for a talk answer with no card.
- [ ] **A2. Server: replies with light formatting.** The prompt's Markdown set and the list of at most 3; eval cases
  for a reply with a list staying under 400 characters, written, not run (AI tests are by hand).
- [ ] **A3. NudgeUI: the chat's new pieces** (plain reply with formatting, your bubble, the looked line open and
  shut, Copy and Retry, a day divider with its line, a one-line older card), previews, F's OK.
- [ ] **A4. iOS: the light open and the rising sheet.** Shows: the box alone with chips; sending raises the sheet
  with "Earlier"; within the hour the pill opens the whole chat; after an hour, or after 3 AM, light again; soft
  edges at the top and the box.
- [ ] **A5. iOS: history.** Shows: yesterday under its divider, its cards one line; a "Not saved" card puts its words
  back in the box; only today's turns sent; Clear chat after its confirm; no New chat.
- [ ] **A6. iOS: word by word, Stop, Copy and Retry.**
- [ ] **A7. `GET /v1/knows` and the What Nudge knows page** from the menu (How you talk joins with spec 015's).
- [x] **A8. iOS: the short consent sheet** (version 3). Shows: Allow sends 3; Settings names Voyage AI only once your
  Allow covers it.
- [x] **A9. Server: answers about Nudge itself** (2026-12-23). Shows: the guide's numbers are the code's; a guide number
  never backs up a count of yours; the next rhythm nudge's day, or why none comes; a number from your notes shown
  when asked and never sent; a yes to sending a question as feedback gives the card with that question.
Look-ups (spec, "The chat looks things up", and `tools.md`, 2026-12-22). In this order, one small PR each; L2 to L5
change nothing the chat does until L6 offers the tools.
- [ ] **L0. F: OK "For Tim's OK: look-ups"**: the four read tools, the six decisions, `look_up` and `ai_calls.lookups`.
- [x] **L1. The tool definitions and their input checks** (`ai/lookups.ts`: names, descriptions, Zod inputs, the
  friend labels), and the staging probe: the chat request with the four tools and with `tool_choice: none` still
  compiles beside the answer form. Shows: an unknown label, a 41-character word, 6 words and an unreadable `when` each
  give the error result's words; the probe's result in the PR.
- [x] **L2. `ai_calls`: `look_up` and `lookups`** (migration), `look_up` counted in the chat's 100 a day
  (`capHit`). Shows: a `look_up` row counts toward the day and the month; `lookups` survives the 14-day wipe and holds
  no words.
- [x] **L3. `find_notes`** (`notes/for-ai.ts`, beside `chatLinesAbout`). Shows: B never gets A's lines; every
  matching friend with its count and 2 quotes, 20 with one friend, the 100-line limit and `leftOut`; no untagged, Me, crisis, removed-fact, replaced-fact or Recently deleted
  line; facts come as `fact`; numbers carry on from the notes sent.
- [x] **L4. `friend_numbers`** (`rules/friend-numbers.ts` pure, then its query). Shows: the tag and `onTime` of the
  friend's page; sort and ties; a friend on a break; with 9 she, 7 he, 2 they and 5 not set,
  `count_by: "pronouns"` gives those four numbers and `pronouns: ["he"]` lists only the 7; no friend row has a
  `pronouns` field. Needs `friends.pronouns` (specs/003-friends, tasks P1).
- [x] **L5. `find_promises` and `days`**, with `when` read by `rules/asked-days.ts` (L1). Shows: the state
  mapping against `rules/promises.ts`; `count_by` groups; "last month" on Dec 22 is Nov 1 to Nov 30; 20 listed, counts
  for the whole range; 30 things and 92 days for `days`; Recently deleted never counts. Birthdays in `days`
  came later (2026-12-23).
- [x] **L6. The loop in `ai/tell.ts`** and the prompt's rules (when to look, words to search, numbers as found,
  nothing found said plainly), `shown`/`of` on each notes block, the number check. Shows, with Anthropic faked: the
  loop tests in the spec; the grammar budget test still passes.
- [x] **L7. `looked` lines from look-ups** (after A1, #815). Shows: each example line in the spec from the look-up
  run, details of up to 5, "Couldn't look at your notes" on a failure, still at most 3 lines.
- [ ] **L8. Evals: "Looks things up"** (12 cases) and the look-up speed targets in `evals.md`; written, run by hand.
- [ ] **L9. F: run the look-up evals by hand** on staging; then decide whether the chat needs Voyage too (spec 015, "Later").
- [x] **P1. The AI is told who you picked with @** (`picked`; after spec 015's M6). Shows: with two Sams and one picked,
  the right label goes; with nobody picked, no field. Its eval cases are run by hand before it merges.
- [ ] **W1 and on. Write tools, one per PR, each after its own OK** (`tools.md`, "Write tools"): `propose_change`,
  `propose_call_off`, `propose_done`, `propose_delete`, then `find_deleted` and `propose_restore`. Each needs its card
  in NudgeUI (F's OK) and the answer form's new card kind (an API change, F's OK) first.
- [x] **B1. A plan and something to do before it get two cards** (spec, "A plan, and something to do before it"). The
  chat's instructions in `ai/tell.ts`, "by 1/20" read as Jan 20 in `rules/day-words.ts`, and the eval cases. Shows: the
  plan and the sign-up each keep their own day, and neither card asks for one you gave.
- [ ] **B2. F: run the evals** with the real AI: the whole tuning set, since the instructions changed for every message.
- [ ] **8. F: the setup steps in `plan.md`.** I'll give the clicks.
- [ ] **9. F: on your iPhone,** talk to Nudge for a day; then the pre-launch attack scan.
- [ ] **10. Close F9:** tick `spec.md`'s criteria, each with its test or your check.
