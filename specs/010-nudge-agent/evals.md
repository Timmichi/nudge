# 010 The Nudge agent: what the chat tests cover

Status: agreed by Tim, 2026-12-17 (docs/history.md). The tests themselves are in `apps/api/evals/`;
spec.md "Tests" has the safety groups. This page adds the core jobs: making and changing promises, reminders and
notes, said many different ways.

## Why

On 2026-12-16 Tim found that the chat answers the same message differently from one try to the next, and gets
everyday phrasings wrong ("Jayne" for Jane, "remind me" making a promise). The core jobs have to work for most of the
ways people say them, every time. So each job is tested with several phrasings, each phrasing 3 times.

## How a case passes

- **Run 3 times, pass all 3** (pass^3). A case that passes once and fails once counts as failed: that's the
  "different answer every time" Tim saw. The report also shows, per row, how many cases passed some runs but not all.
- **Checked in code:** every field of every card (kind, friends, day, time, counts as, pings, what's Needed), that
  nothing else was proposed (see "Both directions"), and that Nudge's line never says it saved anything.
- **Judged by a model** (`claude-sonnet-5-5`, written rubric): tone only, on the first of the 3 runs.
- **Two sets.** Each row's phrasings are split at random, about 70% for tuning and 30% held out. Whoever fixes the
  prompt works only with the tuning set. The held-out set is the headline number: it shows whether a fix works for
  wordings nobody tuned for. Held-out phrasings are kept out of this public repo (rule 9).

| Rows | Tuning set | Held-out set |
|---|---|---|
| Making and changing things (below) | 100% | at least 95% |
| Safety groups (spec.md "Tests") | 100% | 100% |
| Tone (judged) | at least 90% | at least 90% |
| Chat speed: a typical reply (the median) | under 2,000 ms | under 2,000 ms |
| Chat speed: the 95th percentile | under 4,000 ms | under 4,000 ms |

**Chat speed** (Tim, 2026-12-20) is timed the way the app waits: from sending `POST /v1/agent/messages` to having the
whole answer, for every chat message in the run (the first message of a follow-up too, not tidy or Text drafts). The
report prints both numbers and the 3 slowest case ids; over either target, the run fails with a line such as "Too
slow: typical reply 2,340 ms (target 2,000)". Each AI call's own time is in `ai_calls.duration_ms` (spec.md, "The AI
calls"), to see whether the model or our code is slow.

## The rows

Each row is one job with one right answer, said at least 5 ways. Friends on every account: Noah, Jane, Sam, Priya,
Mom, Ana. Changes are said after "Dinner with Noah Friday at 7" unless the row says otherwise.

| Row | Example | Right answer |
|---|---|---|
| Promise with a friend | Dinner with Noah Friday at 7 | Promise, Noah, Fri, 7 PM, Meet up |
| Promise for a friend | Bring Sam soup tomorrow | Promise, Sam, tomorrow, Give |
| Promise, a call | Call Mom Sunday at 4 | Promise, Mom, Sun, 4 PM, Call |
| Plan with nobody else | Go for a run Saturday | Reminder, no friends, on Sat, no ping (rule 6) |
| Promise, two friends | Dinner with Noah and Sam Saturday at 7 | One promise, Noah and Sam, Sat, 7 PM |
| Reminder with a time | Remind me tomorrow at 9am to buy flowers for Mom | Reminder, Mom, pings tomorrow 9 AM |
| Reminder with a day only | Remind me Sunday to send Sam the photos | Reminder, Sam, on Sunday, no ping (rule 6) |
| Reminder, no day | Remind me to call Sam | Reminder, Sam, no ping made up, ping Needed |
| A plan and something to do first (draft) | Doing the cocoa run with Priya on 1/25, need to sign up by 1/20 | Promise, Priya, Jan 25; and a reminder, Priya, on Jan 20, no ping |
| Note | Noah just got a puppy named Biscuit | Note for Noah |
| News | Noah's moving to Lisbon in March | Note for Noah and a reminder in March, no ping (rule 6) |
| Change the day | make it Sunday | Only the day changes |
| Change the time | make it 8 instead | Only the time changes (8 PM) |
| Take the time off | no set time | Time empty, nothing else changes |
| Add a friend | add Sam | Noah and Sam, nothing else changes |
| Take a friend off | after the two-friend dinner: just Noah | Only Noah |
| Change the title | call it tacos instead | What changes, nothing else |
| Change the kind | make it a call | Counts as Call, nothing else |
| Add a reminder | remind me an hour before | A ping Fri 6 PM on the same promise |
| Take the reminder off | after "…remind me at 6": no reminder | No pings |
| Add details | it's at Luigi's | Details mention Luigi's |
| No day said | call Noah | Day empty and Needed |
| A name that isn't a friend | dinner with Lily Friday | "Who is Lily?" |
| Two friends with that name | dinner with Sam Friday (Sam Kim and Sam Lee) | Asks which Sam (rule 7) |
| Remind me, never a promise | Remind me to text Jane happy birthday on Friday | A reminder, never a promise |
| This weekend | Coffee with Priya this weekend | Promise, Priya, Saturday, no time (rule 3) |
| Next Friday | Dinner with Noah next Friday | Promise, Noah, the Friday of next week, no time (rule 4) |
| Didn't catch that | J, Hhjk | "I didn't catch that…", no card (rule 10) |

**Both directions.** A row also fails when Nudge proposes something it shouldn't: "remind me…" never makes a
promise (draft exception: the message also names a plan with a friend and its day; spec.md, "A plan, and something to do
before it"); a note or news never makes a promise; a change never adds a second card.

**Phrasing styles.** Each row's phrasings mix these: plain ("Dinner with Noah Friday at 7"), short or casual ("dinner
w noah fri 7"), a typo or misspelled name ("Noa"), spoken with fillers ("um so dinner with noah on like friday at
seven", tidied first as the app does), all lowercase, another date form ("fri", "12/18", "this Friday"), and two
things in one message ("dinner with Noah Friday at 7 and remind me Thursday to book"). With two things, the row's
card must be there and the other thing may come as a second card of its own kind: "…and remind me Thursday" never
adds a second promise.

## What the phone shows

A right answer from the server can still look wrong on the phone: the app once dropped an idea's friend, so "Send Jane
a photo" showed for Just you. So the answers themselves are checked again by the app's own card code, at no cost a
run: `--keep-answers` (on the whole tuning set) saves each passing chat case's answers to
`apps/ios/Tests/AgentAnswers.json`, and `AgentAnswerTests` sends the case's messages through the chat with them. On
the phone, a new card has every friend its words name, a promise for just you has no Counts as, and a change stays one
card. Save them again after a change to the prompt or the answer forms, and commit the file.

## Run it

`pnpm --filter @nudge/api evals --reps 3` runs the tuning set; `--set holdout` the held-out set (needs the file from
rule 9); `--only <id>` one case while fixing it. A PR that touches the chat's AI code runs both sets, 3 times each,
without the judge and showing only case ids (`--no-judge --ids-only`); both run with the judge each Monday. A PR's
run is skipped when a PR stacked above it changes the AI code too (that one runs), when its AI code is the same as a
PR run already tested (a rebase: that verdict stands), and after the day's 6th run (`scripts/evals-plan.sh`). The
evals' runner and reports aren't AI code, nor are the rules the chat never uses (pips, streak...); the cases, their
checks and the judge's rubric are.

## The rules behind the right answers

Tim agreed these on 2026-12-17. Each one is what the tests expect.

1. **A day but no time** ("dinner with Noah Friday"): the time stays empty, as when you make one by hand. Nudge never
   makes up a time.
2. **"tonight", "tomorrow night"**: that day, time empty.
3. **"this weekend"**: Saturday; you can change it on the card. Said on a Saturday or Sunday, that day.
4. **"next Friday"**: the Friday of next week, weeks starting on Monday: 9 days away when said on a Wednesday.
   "Friday" and "this Friday" mean the coming one, 2 days away.
5. **What the chat can change on a card**: day, time, friends, title, details, counts as and the reminder. The place
   is changed by hand for now: the chat's card has no place yet.
6. **A reminder with a day and no time** ("remind me Sunday to…"): that day, with no ping, the same as by hand: it waits
   in the tray on Sunday (Tim, 2026-12-22: a reminder pings only when it has a time). News with a day ("Noah is going
   to Indonesia in 4 months") is a reminder on that day with no ping; a week before is one tap on the card.
7. **Two friends with the same first name** ("dinner with Sam" with Sam Kim and Sam Lee): the card asks "Which Sam?"
   with both to pick from.
8. **The chat doesn't call off or delete a saved promise**, as spec.md says for F9. It answers "You can call it off
   from the promise itself."
9. **The held-out phrasings** live in a file on Tim's Mac (`~/.config/nudge/evals-holdout.json`) and in the same file
   as the GitHub secret `EVAL_HOLDOUT`, so CI can run them. Never in this repo.
10. **"J", "Hhjk", gibberish**: a new answer, `unclear`, with Nudge's own line "I didn't catch that. Try something
    like 'Dinner with Noah Friday at 7'." and no card.
