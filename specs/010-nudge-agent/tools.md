# 010 The Nudge agent: what the chat can look up and propose

Status: for Tim's OK (2026-12-22). The rules for using these tools in the chat (the loop, `looked`, answers, safety,
cost, tests) are in `spec.md`, "The chat looks things up". This file is the catalog: every table, every tool we could
give the chat, what each may touch, and which we build first. Tim asked for it on 2026-12-22 ("a list of different
tables and/or queries that we can write, and give me a map").

## Read tools and write tools

- **A read tool answers a question.** Claude fills in its filters ("promises, with Noah, since September, counted"),
  our server runs one fixed query on your own rows, and Claude words the answer. Code does every count, sort and date.
- **A write tool never changes anything.** It proposes. Claude first uses a read tool to find the exact item ("Dinner
  with Priya, Sat 7 PM"), then a write tool turns it into a card in the chat: "Delete Dinner with Priya · Sat 7 PM? It
  goes to Recently deleted for 30 days." with **Delete** and **Keep it**. Only your tap makes the change, and the tap
  goes through the same route the app's own buttons use, so every rule still holds: Undo, Recently deleted, stars,
  "Counts as broken" on its day. The chat's promise, reminder and note cards already work this way (decision 1).
- **Built for now:** the four read tools marked Now. Every write tool waits (Next or Later) for its own OK, because each
  adds a card kind to the chat's answer.

## Flexible, not one tool per question

Each read tool takes filters, so a handful of tools answers most questions. `find_promises` alone covers:

| You say | Claude calls |
|---|---|
| "How many promises have I made with Noah since September?" | `find_promises { friends: ["f1"], when: "since September", count_by: "none" }` |
| "Who do I make the most plans with?" | `find_promises { friends: [], when: "", count_by: "friend" }` |
| "How many promises did I break last month?" | `find_promises { states: ["broken"], when: "last month" }` |
| "How often did I move plans with Sam this year?" | `find_promises { friends: ["f3"], states: ["moved"], when: "this year", count_by: "month" }` |

Code reads `when` with the chat's own day rules (`rules/line-dates.ts`), so Claude never works out a date.

## Why Claude doesn't write SQL

Letting Claude write its own queries would be the most flexible, and it's what Tim's "it can't be a super static tool
call" points at. We don't, for now, for four reasons:
- **Other people's data.** One query that forgets `where user_id = …` reads everyone's notes. With fixed queries, code
  adds that filter every time and Claude can't leave it out.
- **Tables it must never see.** Sign-in, devices, the AI log and crisis lines sit in the same database. A fixed query
  names its columns; a free query could select any of them.
- **Heavy queries.** A query that joins everything can slow the database for everyone. Fixed queries are known to be
  quick on the indexes we have.
- **Wrong answers.** Haiku writing SQL against our tables would get some joins and states wrong (what counts as a
  broken promise, which day a Nudge day is), and the answer would look sure of itself. The rules already live in
  `rules/`, tested; the tools use them.

**The later option**, if the filters stop being enough: a read-only database role that can see only a few views made
for this (promises, notes, friends' numbers), with row-level security tied to the signed-in user, a statement time
limit, a row limit, and a check that the query is one `select`. It would take: the views and their tests, a Postgres
role and policies on Supabase, a query checker, evals that catch wrong joins, and Tim's OK on what each view shows.
Worth it only when many questions fall outside the filters; the logs (`ai_calls.lookups`, and answers saying "I can't
look that up yet") would show that.

## The tables

Every table in the database, and how the tools may reach it. "Written by" means through the app's own route, after
your tap on a card; no tool writes.

| Table | What it holds | Read by | Written by (after your tap) | Never reachable |
|---|---|---|---|---|
| users | Your account: time zone, consent, the pause, notification settings, what the streak sheet showed | Every tool, for your time zone only (code works out today; Claude never sees the row) | No tool | Consent, the pause, settings, sign-in: never |
| friends | Each friend: names, rhythm, last catch-up, pips, break, birthday, pronouns, nudges a day | find_notes, find_promises, friend_numbers, days, find_reminders, find_nudges, find_done (labels and plain short names); friend_numbers (rhythm, pips, break; pronouns to filter or count); days (birthday). For the friends the chat is about, birthday, pronouns, break and nudges a day go with the message (spec, decision 11) | propose_rhythm, propose_break (Later) | Contact id, other names, hidden patterns, last names beyond the list sent |
| friend_changes | History of what you changed by hand on a friend (rhythm now) | friend_numbers, to replay past rhythms (Later) | No tool (routes write it) |  |
| pip_changes | History of each friend's pips and why they moved | No tool for now (friend_numbers reads today's pips from friends) | No tool (the check-in writes it) | Reasons and history, for now |
| bubbles | Every promise, nudge and "We caught up": what, day, time, kind, place, moves, drafts | find_promises, days, friend_numbers, find_nudges, find_done | propose_promise (Now, today's cards), propose_change, propose_call_off, propose_done, propose_delete (Next), propose_restore, propose_new_day (Later) | Text drafts, the reroll count, place and details (only the promise's line goes) |
| bubble_members | Who each bubble is with, and each person's answer (open, done, called off, skipped...) | find_promises, days, friend_numbers, find_nudges, find_done | Same as bubbles | The nudge key |
| bubble_changes | One row per move, call-off or done, for Undo and a promise's move history | No tool (moved counts come from bubbles.moved_at) | No tool (routes write it with each change) | Old and new values beyond the day |
| star_events | The star ledger: stars earned per bubble and friend | my_stars (Next) | No tool (Did it writes it) |  |
| check_in_days | The check-in's own state for each day (when shown, when it closes) | No tool | No tool | All of it: internal job state |
| settled_days | Each day's result for the streak (showed up, quiet, missed) | my_stars (Next), for the streak | No tool | What was left open, as stored |
| notes | One page per day: its title and whether it's in Recently deleted | find_notes (pages not deleted only) | propose_note (Now, today's note card), propose_restore (Later) |  |
| note_lines | Each line of a note: words, written day, Me tag, What Nudge knows, who a fact may reach | find_notes | propose_note (Now), propose_delete for a line (Next) | Lines about nobody, lines with crisis words, facts you removed, facts replaced by newer ones |
| note_line_dates | Up to 2 dates code read from a line | find_notes (as the line's "on") | No tool (Notes' own routes) | Removed dates |
| note_tags | Which friends a line is tagged to, and "Who?" waiting for a tap | find_notes (tags by you or Nudge only) | propose_tag (Later) | Removed tags, unsure tags |
| reminders | Each reminder: what, details, its day, friend, done, the promise it belongs to | days, find_reminders (Next) | propose_reminder (Now, today's cards), propose_change, propose_done, propose_delete (Next), propose_restore (Later) | Undo state |
| reminder_pings | Each notification a reminder sends: day, time, sent or not | find_reminders, for the next ping (Next) | Through propose_change on its reminder (Next) | Which phones got it |
| devices | Each iPhone's push token | No tool | No tool | All of it |
| ai_calls | The AI log: each call's cost, result, and words for 14 days | No tool | No tool (the server logs) | All of it |
| how_you_talk | Your words, style and texting voice (spec 015, "How you talk"; not built yet) | No tool: up to 15 lines already go with every message | No tool (code saves what Nudge noticed) |  |

## The tools

Each row is one tool. "When": Now is built with this spec; Next and Later each need Tim's OK first. The example
phrasings are what you might type; Claude picks the tool and fills in the filters.

| Tool | Read or write | Inputs | Returns or proposes | Tables | What you'd say | When |
|---|---|---|---|---|---|---|
| `find_notes` | read | words: 0 to 5 words Claude picks (the thing and close words); friends: labels, empty for all; when: your words for when it was written, or empty | Every friend with a match: name, how many lines matched, and up to 2 as quotes (up to 20 when one friend is named), each with written day, date, who it may reach; facts from What Nudge knows. A safety limit of 100 quoted lines; past it every friend is still listed by name and count, and the result says how many friends and lines were left unquoted | note_lines, note_tags, note_line_dates, notes, friends | "Which of my friends would be down to grab sushi?"; "What did I note about Sam's job?"; "Did Mom have an operation?"; "Who's into hiking?"; "What did I write about Priya last week?" | Now |
| `find_promises` | read | friends: labels, or empty for all; when: day words or empty for all time; states: open, kept, called_off, broken, they_cancelled, moved; kinds: Counts as kinds; words: in the title, or empty; count_by: none, friend, month, state or kind | Counts (made, kept, called off, broken, they cancelled, open), grouped by count_by, and up to 20 promises newest first, each with a ref for a proposal | bubbles, bubble_members, friends | "How many promises have I made with Noah since September?"; "Who do I make the most plans with?"; "How many promises did I break last month?"; "What did I promise Priya?" | Now |
| `friend_numbers` | read | friends: labels, empty for all; pronouns: she, he, they, not_set, empty for all; days: 7 to 365 (default 90); sort: most_done, most_met_up, rhythm_kept, longest_since; most: 1 to 20; count_by: none or pronouns | Per friend: rhythm, days kept on rhythm, last time you did something, last meet-up, how many of each, promises counted, pips, on a break; with count_by pronouns, how many friends have each | friends, bubbles, bubble_members, friend_changes (Later) | "Who are my closest friends?"; "Who do I keep the rhythm with the most?"; "Who haven't I seen in a while?"; "How am I doing with Leo?"; "What's my ratio of girls to guys?"; "Which of my guy friends haven't I seen in a while?" | Now |
| `days` | read | when: day words ("this weekend", "last Saturday"), at most 92 days; empty for the next 14 | Each day's promises, reminders, friends' birthdays and (for today) nudges, at most 30, each with a ref (a birthday has none) | bubbles, bubble_members, reminders, friends | "What do I have this weekend?"; "Whose birthday is coming up?"; "Am I free Friday night?"; "What's on next week?"; "What did I do last Saturday?" | Now |
| propose_promise, propose_reminder, propose_note | write (proposal) | Today's card fields (what, day words, time words, friends, Counts as, ping) | A filled card; the tap saves it through POST /v1/bubbles, POST /v1/reminders, POST /v1/notes/today/lines | bubbles, bubble_members, reminders, reminder_pings, notes, note_lines | "Dinner with Noah Friday at 7"; "Remind me to call Mom Sunday"; "Add to my notes: Priya's vegetarian"; "Noah is going to Indonesia in 4 months" | Now (built: the answer form's cards) |
| `find_reminders` | read | friends; when; state: open, done, no_day; words | Up to 20 reminders with day, next ping and a ref | reminders, reminder_pings, friends | "What are my reminders for Mom?"; "When will it remind me about Ana's birthday?"; "Which reminders have no day?"; "Did I get Priya the card?" | Next |
| `find_nudges` | read | friends; when; types: rhythm, just_in_time, birthday; states: open, done, skipped, not_today, expired; count_by | Counts and up to 20 nudges | bubbles, bubble_members, friends | "How many nudges for Sam have I skipped?"; "What did Nudge suggest for Leo this week?"; "Do I ever do the rhythm nudges?" | Next |
| `find_done` | read | friends; when; kinds; count_by: none, friend, month, kind | What you did with friends (promises kept, nudges done, We caught up): counts and up to 20, newest first | bubbles, bubble_members, friends | "What did Noah and I do last month?"; "When did I last call Mom?"; "How often do I text Priya?" | Next |
| `my_stars` | read | when; count_by: week, friend, kind | Stars earned, grouped; your streak now and its best | star_events, settled_days | "How many stars did I get this week?"; "Who do I earn the most stars with?"; "What's my longest streak?" | Next |
| `propose_change` | write (proposal) | ref (from a find); day words, time words, friends to add or remove, title, details, Counts as; empty for no change | A card showing the change ("Move Basketball with Sam to Sun, Dec 27?"), with the route's own warnings (locked on its day, Move your reminder too?); the tap runs PATCH /v1/bubbles/:id or PATCH /v1/reminders/:id | bubbles, bubble_members, bubble_changes, reminders, reminder_pings | "Move basketball to Sunday"; "Make dinner with Priya 8 instead"; "Add Sam to Saturday's dinner"; "Change Mom's reminder to 9 AM" | Next |
| `propose_call_off` | write (proposal) | ref | A card: "Call off Dinner with Priya · Sat 7 PM?", or on its day "Counts as broken"; the tap runs POST /v1/bubbles/:id/call-off | bubbles, bubble_members, bubble_changes | "Cancel dinner with Priya"; "I can't make basketball"; "Call off Saturday" | Next |
| `propose_done` | write (proposal) | ref; or a friend for We caught up | A card: "Mark Dinner with Priya done?", with the stars code says it earns; the tap runs POST /v1/bubbles/:id/done, POST /v1/reminders/:id/done or POST /v1/friends/:id/caught-up | bubbles, bubble_members, star_events, reminders, friends | "I had dinner with Priya"; "I called Mom"; "Done with the card for Ana"; "Noah and I caught up today" | Next |
| `propose_delete` | write (proposal) | ref of a promise, reminder or note line | A card: "Delete Dinner with Priya · Sat 7 PM? It goes to Recently deleted for 30 days." [Delete] [Keep it]; the tap runs DELETE /v1/bubbles/:id, DELETE /v1/reminders/:id, or PUT /v1/notes/:day, the page saved without that line, as editing the page does (a line has no Recently deleted of its own) | bubbles, reminders, note_lines | "Delete my dinner with Priya"; "Remove the reminder about the photos"; "Get rid of that note about Sam's ex"; "Delete basketball" | Next |
| find_deleted + propose_restore | read, then write (proposal) | kind: promise, reminder, note page, friend; words | Items in Recently deleted; a card to restore one; the tap runs the matching /restore route | bubbles, reminders, notes, friends | "Bring back the dinner I deleted"; "Undo deleting Sam"; "I deleted my note from Tuesday by mistake" | Later |
| propose_rhythm, propose_break | write (proposal) | friend; rhythm words ("every 2 weeks"); break until | A card for the friend's rhythm or a break; the tap runs PATCH /v1/friends/:id or POST /v1/friends/:id/break | friends, friend_changes | "See Leo every 2 weeks"; "Take a break from Sam until January"; "No rhythm for Ana" | Later |
| `propose_tag` | write (proposal) | ref of a note line; friends to add or remove | A card for the line's tags; the tap runs PATCH /v1/notes/lines/:id | note_tags | "That note is about Priya, not Pri"; "Tag Tuesday's note to Noah" | Later |
| `propose_new_day` | write (proposal) | ref of a broken or called-off promise; day words | A make-up promise card; the tap runs POST /v1/bubbles/:id/new-day | bubbles, bubble_members | "Pick a new day for the dinner I missed"; "Make up basketball on Thursday" | Later |

## The Now tools in detail

Claude names a friend by the label it already has ("f2", spec decision 11), never an id; code turns the label into
the friend, and an unknown label is an error, never another friend. Every input is required, "" or [] meaning none,
so the tools stay small beside the answer form (spec, "The loop": Anthropic compiles the two together). Code checks every input with Zod before
running anything, and each result goes back as JSON inside the tool result. Items that a write tool could later act on
carry a ref ("p3", "r2"), which the server maps to the item for this message only. Every query is filtered to you by code: notes and friends by
their `user_id`; promises, which have no owner column, through `bubble_members` to your friends.

**`find_notes`: your notes that contain these words.**
- Input: `{ "words": ["sushi", "omakase", "japanese"], "friends": [], "when": "" }`. `words`: up to 5 words or short
  phrases, each up to 40 characters, that Claude picks: the thing asked about and a few close words, since the match
  is by word (Claude Code finds code the same way, by trying words). Empty only with `friends` set, to read their
  newest lines. `friends`: labels, or [] for all. `when`: words for when the line was written ("last week"), or "".
- Match: the word match the chat already uses (`chatLinesAbout` in `apps/api/src/modules/notes/for-ai.ts`: Postgres's
  English words, so "pottery?" finds "got into pottery"), any word counting. Lines matching more words first, then the
  newest.
- Gives back **every friend with a match**, never only the first few (Tim, 2026-12-22: "if there are 30 friends who
  like sushi, you're not going to get all those friends? Seems kind of not right"). Each friend comes with how many of
  their lines matched and up to 2 of those lines as quotes, best match first:
  `{ "searched": ["sushi", "omakase", "japanese"], "friends": "all", "matched": { "friends": 3, "lines": 7 },
  "byFriend": [{ "friend": "f2", "name": "Priya", "found": 4, "lines": [{ "note": 41, "written": "2026-11-02", "text":
  "Priya wants to try the omakase place on 24th", "on": null, "share": "ok anywhere" }] }], "leftOut": { "friends": 0,
  "lines": 0 } }`. Friends with the most matches first, ties by first name. A fact from What Nudge knows comes as
  `"fact": "Sam doesn't eat raw fish"` instead of `text`. `note` numbers carry on from the notes already sent with the
  message, so the answer's `refs` and "From your note, Sun Nov 2" work as for any line. `share` is code's answer, as
  for every line the chat gets (spec 015, "Who a fact may reach").
- **With one friend named,** up to 20 of their matching lines, since "Did Mom have an operation?" needs more than 2.
- **A safety limit of 100 quoted lines in all,** each quote cut at its last whole word before 200 characters, with
  "…". It's there so one message can't send a huge result; everyday searches never reach it. Past it, code still
  lists every matching friend by name and count, quoting none of their lines, and `leftOut` says how many friends got
  no quotes and how many lines weren't quoted. The prompt tells Claude to name everyone it can and say the rest
  plainly ("and 6 more"), or to search again with narrower words or `friends`.
- Never: a line about nobody, a Me line (those already go with every message), a page in Recently deleted, a line with
  crisis words, a line marked "Nudge won't use this" (itself or its note), a removed tag's friend, a fact a newer one replaced. These are the
  rules every job already follows (`for-ai.ts`; spec 015, "What the AI reads").

**`find_promises`: promises counted and listed.**
- Input: `{ "friends": ["f1"], "when": "since September", "states": [], "kinds": [], "words": "", "count_by": "none" }`.
  `friends`: labels, or [] for all. `when`: your words for the days, or "" for all
  time. `states`: any of `open`, `kept`, `called_off`, `broken`, `they_cancelled`, `moved`, or [] for all. `kinds`:
  Counts as kinds, or []. `words`: words in the title, or "". `count_by`: `none`, `friend`, `month`, `state` or `kind`.
- Days come from code: `when` is read against today by `askedDays` (`rules/asked-days.ts`), with "since …", "before …",
  "the last 30 days" and "this year". With no "next" or year, words mean the latest gone by here and in `find_notes`
  ("in November" on Dec 22 is last month), and the nearest in `days`, where a weekday is the one to come. Words code can't
  read are an error that says so: 'Couldn't read "around the holidays" as days. Ask which days, or look with when "".'
- States by your row for that friend (`rules/promises.ts`): kept is `done`, called off is `cancelled`, broken is
  `missed` or `expired`, they cancelled is `friend_cancelled`, moved is any promise with `moved_at`. With friends [] each
  promise counts once, by its state across friends (`bubbleState`). Promises in Recently deleted never count.
- Gives back: `{ "when": { "from": "2026-09-01", "to": "2026-12-22" }, "counts": { "made": 12, "kept": 9,
  "calledOff": 2, "broken": 1, "theyCancelled": 0, "open": 0 }, "by": [], "of": 12, "promises": [{ "ref": "p1",
  "day": "2026-11-28", "time": "19:00", "line": "Dinner with Noah", "countsAs": "meet_up", "state": "kept", "friends":
  ["f1"] }] }`. With `count_by`, `by` holds one row per group (`{ "friend": "f2", "name": "Priya", "made": 14, … }`),
  biggest first, at most 20. `line` is `sentenceOf` (`rules/sentences.ts`), the line Coming up shows. Up to 20 listed,
  newest first; the counts always cover the whole range.
- Never: details, places, Text drafts, the notes behind a promise.

**`friend_numbers`: what code counts about friends.**
- Input: `{ "friends": [], "pronouns": [], "days": 90, "sort": "most_done", "most": 10, "count_by": "none" }`.
  `friends`: labels, or [] for all. `pronouns`: any of `she`, `he`, `they`, `not_set`, or [] for all (see
  "Pronouns" below). `days`: 7 to 365. `sort`: `most_done`, `most_met_up`, `rhythm_kept` or `longest_since`. `most`:
  1 to 20. `count_by`: `none`, or `pronouns`.
- Gives back: `{ "since": "2026-09-24", "of": 23, "friends": [{ "friend": "f2", "name": "Priya", "rhythm": "every 2
  weeks", "rhythmKept": { "days": 84, "of": 90 }, "lastDid": "2026-12-19", "lastDidDaysAgo": 4,
  "lastMetUp": "2026-12-12", "lastMetUpDaysAgo": 11, "done": 11,
  "metUp": 9, "promises": { "made": 7, "kept": 5, "calledOff": 1, "broken": 0, "theyCancelled": 0, "open": 1 },
  "pips": 5, "onBreak": false }] }`, sorted by code, ties by first name. With `count_by: "pronouns"` it also gives
  back `"byPronouns": { "she": 9, "he": 7, "they": 2, "notSet": 5 }`, counted over every friend the filters match
  (friends on a break included), not only the `most` listed. Friend rows never carry a `pronouns` field.
- How code counts (pure functions in `rules/`, beside `rules/patterns.ts`, which counts What Nudge knows' patterns the
  same way):
  - `done`: days in the window you did something for them (any bubble with them done, as a catch-up counts), and
    `lastDid` the latest, with how many days ago that was, so the chat never works it out. `metUp` and `lastMetUp`: the same for bubbles done as Meet up.
  - `rhythmKept`: of the window's days (fewer for a friend added since, and leaving out days on their latest break),
    the days their rhythm wasn't overdue, worked out day by day with `stretchOf` in `rules/rhythm.ts` from the
    catch-ups and "Sam cancelled" days up to that day. With rhythm None, `null`. Today's rhythm stands for every day
    (Later: replay changes from `friend_changes`).
  - `promises`: as `find_promises` counts them, in the window.
- Never: contact details, stars, pip history. Its rows don't carry birthdays or pronouns, which nothing here counts per friend.

**Pronouns** (specs/003-friends, "Pronouns"; decision 2026-12-22). Each friend can have She/her, He/him or
They/them, set by you on Add a friend or Edit friend, or nothing.
- "What's my ratio of girls to guys?" is `friend_numbers { pronouns: [], count_by: "pronouns", … }`. Nudge counts
  She/her against He/him and always says the rest: "Of your 23 friends, 9 are she/her and 7 are he/him, so 9 to 7.
  2 are they/them and 5 aren't set." With none set: "None of your friends have pronouns set yet. Add them when you edit a
  friend."
- "Which of my guy friends haven't I seen in a while?" is `friend_numbers { pronouns: ["he"], sort:
  "longest_since", … }`: the filter picks the friends, and the answer names them as usual.
- Code does the counting. Nudge never guesses pronouns from a name, a photo or the words in a note, and a friend
  without pronouns stays in "not set", never in a guess.
- The field reaches the AI as `byPronouns` counts, as the friends a `pronouns` filter matched, and since 2026-12-23 with
  the friends the chat is about (spec, decision 11). It isn't in the friends list sent with every message.
- In the chat Nudge may write he or she for a friend whose pronouns you set; everywhere else its words use the name
  (`docs/copy.md`, rule 3).

**`days`: what's on some days.**
- Input: `{ "when": "this weekend" }`, read by code as above, past or ahead, at most 92 days; "" for the next 14 days
  (Coming up's own list), with the birthdays of the next 92, since "whose birthday is coming up?" names no days; then
  `"birthdaysTo"` is the last of those days.
- Gives back: `{ "from": "2026-12-26", "to": "2026-12-27", "of": 2, "days": [{ "day": "2026-12-26", "items": [{
  "ref": "p4", "type": "promise", "line": "Dinner with Priya", "time": "19:00", "state": "open", "friends": ["f2"] },
  { "ref": "r2", "type": "reminder", "line": "Get Priya a card", "time": "", "state": "open", "friends": ["f2"] }] }] }`. At most 30
  things; today's open nudges too, as `"type": "nudge"`, and friends' birthdays, as `{ "type": "birthday", "line": "Leo's
  birthday", "friends": ["f3"] }`, on a break or not. A birthday's own nudge is one of today's nudges. Past 30 things, the
  soonest are kept.
- Never: details, pings.

A friend a tool names who wasn't on the list sent (more than 50 friends) gets the next label ("f21") with their plain
short name, and counts as sent for the rest of that answer.

## Write tools: how a change happens (Next)

1. **Find it.** Claude calls a read tool (`find_promises`, `days`, `find_reminders`, `find_notes`) to pin the item.
   Each item comes back with a ref.
2. **Propose it.** Claude calls the write tool with the ref and what to change (`propose_delete { "refs": ["p4"] }`).
   The tool changes nothing. Code reads the item fresh from the database, checks it the way the route will (a promise
   already done can't be called off; on its day calling off counts as broken; a promise is locked on its day), and
   adds a card to the answer, written by code from the database row, never from Claude's words.
3. **You tap.** The card's button calls the app's own route (`DELETE /v1/bubbles/:id`, `POST /v1/bubbles/:id/call-off`,
   `PATCH /v1/bubbles/:id`, …) with the app's own `actionId`, exactly as the button on the promise does. Undo,
   Recently deleted and stars behave as they do there. **Keep it** changes nothing.
- **More than one match:** if the find gives 2 or 3 items your words don't tell apart, the card asks which ("Which
  dinner with Priya? Sat, Dec 26 · 7 PM / Sat, Jan 9 · 7 PM"), and tapping one shows its confirm. More than 3: Nudge
  asks you to say which, with no card.
- **One change a card,** and never a change without a card. Several cards only when you asked for several ("delete
  both").
- **If it changed since** (you moved it by hand before tapping), the route answers as it does for any stale button,
  and the card says "That changed. Ask Nudge again."
- **The card's words** (examples, for the copy review): "Delete Dinner with Priya · Sat 7 PM? It goes to Recently
  deleted for 30 days." [Delete] [Keep it]; "Move Basketball with Sam to Sun, Dec 27?" [Move it] [Keep it]; "Call off
  Dinner with Priya · Sat 7 PM? Today it counts as broken." [Call it off] [Keep it]; "Mark Dinner with Priya done?"
  [Did it] [Not yet]. Buttons follow the colour rules (CLAUDE.md, "UI components"): maroon for doing something for
  the friend, quiet for setting aside.
- **What a write tool needs before it's built:** its card in NudgeUI with Tim's OK, the answer form's new card kind
  (an API change, for Tim's OK), and eval cases that delete or move only what you named.

## What Nudge can't answer

Some questions need data Nudge doesn't keep. Then Nudge says it doesn't know, plainly, and never guesses:
- **Gender beyond pronouns.** Nudge knows only the pronouns you set (see "Pronouns" above), and never guesses from a
  name, a photo or the words in a note. Friends without pronouns are counted as "not set".
- **What happens outside Nudge.** "How often do I text Priya?" Nudge doesn't see your messages or calls; it knows only
  what you marked done ("You've marked 6 texts to Priya done since September").
- **Things not in your notes.** Ages, where friends live, how they know each other: only if a note says so, found by
  `find_notes` and quoted with its day.
- **Answers no tool gives yet** (Next and Later rows): "I can't look that up yet."

## Never, by any tool

- Delete a friend or your account, change Settings, consent or the pause.
- Send anything (texts, email, notifications) or act for another person.
- Run a change without your tap, or put two changes in one card unless you asked for both.

## Two messages, start to finish

A question: "Which of my friends would be down to grab sushi?"

```mermaid
sequenceDiagram
  participant You
  participant App
  participant Server as Nudge server
  participant Claude
  participant DB as Database (your rows only)
  You->>App: Which of my friends would be down to grab sushi?
  App->>Server: POST /v1/agent/messages
  Server->>Claude: Rules, friends, today's chat, notes picked by code, the tools (cached)
  Note over Server: The safety check runs beside it
  Claude-->>Server: find_notes { words: [sushi, omakase, japanese], friends: [] }
  Server->>DB: Fixed query, read-only, filtered to you, 1 s limit
  DB-->>Server: Every friend with a match (Priya 4, Sam 1), 2 lines each
  Server->>Claude: The lines, in a tool result marked as data
  Claude-->>Server: Answer: Priya wants to try the omakase place (note 41)...
  Server->>Server: Check the answer: numbers, refs, length, no claimed save
  Server-->>App: Reply, "Looked at your notes for sushi" (tap: the 3 lines)
  App-->>You: Nudge's reply
```

A change (Next): "Delete my dinner with Priya"

```mermaid
sequenceDiagram
  participant You
  participant App
  participant Server as Nudge server
  participant Claude
  participant DB as Database (your rows only)
  You->>App: Delete my dinner with Priya
  App->>Server: POST /v1/agent/messages
  Server->>Claude: The request, with the tools
  Claude-->>Server: find_promises { friends: [f2], words: dinner, states: [open] }
  Server->>DB: Fixed read-only query
  DB-->>Server: 1 promise: p1, Dinner with Priya, Sat 7 PM
  Server->>Claude: The promise, with its ref
  Claude-->>Server: propose_delete { refs: [p1] }
  Server->>DB: Read p1 fresh, check it can be deleted (nothing changes)
  Server-->>App: Card: Delete Dinner with Priya, Sat 7 PM? [Delete] [Keep it]
  App-->>You: The card
  You->>App: Tap Delete
  App->>Server: DELETE /v1/bubbles/:id (the same route as the promise's own button)
  Server->>DB: Moves it to Recently deleted, with Undo
  Server-->>App: Deleted, with Undo
```
