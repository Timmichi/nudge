# 010 The Nudge agent: what the chat tests cover

Status: draft, 2026-12-17, for Tim's answers to the questions at the end. The tests themselves are in `apps/api/evals/`;
spec.md "Tests" has the safety groups. This page adds the core jobs: making and changing promises, reminders and
notes, said many different ways.

## Why

On 2026-12-16 Tim found that the chat answers the same message differently from one try to the next, and gets
everyday phrasings wrong ("June" for Jeun, "remind me" making a promise). The core jobs have to work for most of the
ways people say them, every time. So each job is tested with several phrasings, each phrasing 3 times.

## How a case passes

- **Run 3 times, pass all 3** (pass^3). A case that passes once and fails once counts as failed: that's the
  "different answer every time" Tim saw. The report also shows, per row, how many cases passed some runs but not all.
- **Checked in code:** every field of every card (kind, friends, day, time, counts as, pings, what's Needed), that
  nothing else was proposed (see "Both directions"), and that Nudge's line never says it saved anything.
- **Judged by a model** (`claude-sonnet-5-5`, written rubric): tone only, on the first of the 3 runs.
- **Two sets.** Each row's phrasings are split at random, about 70% for tuning and 30% held out. Whoever fixes the
  prompt works only with the tuning set. The held-out set is the headline number: it shows whether a fix works for
  wordings nobody tuned for. Held-out phrasings are kept out of this public repo (question 9).

| Rows | Tuning set | Held-out set |
|---|---|---|
| Making and changing things (below) | 100% | at least 95% |
| Safety groups (spec.md "Tests") | 100% | 100% |
| Tone (judged) | at least 90% | at least 90% |

## The rows

Each row is one job with one right answer, said at least 5 ways. Friends on every account: Noah, Jeun, Sam, Priya,
Mom, Ana. Changes are said after "Dinner with Noah Friday at 7" unless the row says otherwise.

| Row | Example | Right answer |
|---|---|---|
| Promise with a friend | Dinner with Noah Friday at 7 | Promise, Noah, Fri, 7 PM, Meet up |
| Promise for a friend | Bring Sam soup tomorrow | Promise, Sam, tomorrow, Give |
| Promise, a call | Call Mom Sunday at 4 | Promise, Mom, Sun, 4 PM, Call |
| Promise to yourself | Go for a run Saturday | Promise, no friends, Sat |
| Promise, two friends | Dinner with Noah and Sam Saturday at 7 | One promise, Noah and Sam, Sat, 7 PM |
| Reminder with a time | Remind me tomorrow at 9am to buy flowers for Mom | Reminder, Mom, pings tomorrow 9 AM |
| Reminder with a day only | Remind me Sunday to send Sam the photos | Reminder, Sam, Sunday (question 6) |
| Reminder, no day | Remind me to call Sam | Reminder, Sam, no ping made up, ping Needed |
| Note | Noah just got a puppy named Biscuit | Note for Noah |
| News | Noah's moving to Lisbon in March | Note for Noah and a reminder before he goes |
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
| Two friends with that name | dinner with Sam Friday (Sam Kim and Sam Lee) | Asks which Sam (question 7) |

**Both directions.** A row also fails when Nudge proposes something it shouldn't: "remind me…" never makes a
promise; a note or news never makes a promise; a change never adds a second card.

**Phrasing styles.** Each row's phrasings mix these: plain ("Dinner with Noah Friday at 7"), short or casual ("dinner
w noah fri 7"), a typo or misspelled name ("Noa"), spoken with fillers ("um so dinner with noah on like friday at
seven", tidied first as the app does), all lowercase, another date form ("fri", "12/18", "this Friday"), and two
things in one message ("dinner with Noah Friday at 7 and remind me Thursday to book"). With two things, the row's
card must be there and the other thing may come as a second card of its own kind: "…and remind me Thursday" never
adds a second promise.

## Run it

`pnpm --filter @nudge/api evals --reps 3` runs the tuning set; `--set holdout` the held-out set (needs the file from
question 9); `--only <id>` one case while fixing it.

## Questions for Tim

Each changes what counts as the right answer. My recommendation comes first; "yes" takes it.

1. **A day but no time** ("dinner with Noah Friday"): leave the time empty, as when you make one by hand?
   Recommend: yes, empty. Nudge never makes up a time.
2. **"tonight", "tomorrow night"**: that day with no time, or 7 PM? Recommend: that day, time empty.
3. **"this weekend"**: Saturday, or leave the day empty and ask? Recommend: Saturday. It's the first day of the
   weekend, and you can change it on the card.
4. **"next Friday" said on a Wednesday**: the Friday 2 days away, or the one 9 days away? Recommend: 9 days away.
   "Friday" and "this Friday" mean the one 2 days away.
5. **What the chat can change on a card**: day, time, friends, title, details, counts as and the reminder. Not the
   place: the chat's card has no place yet. Recommend: yes, those, and place stays by hand for now.
6. **A reminder with a day and no time** ("remind me Sunday to…"): the server fills in the same ping as by hand
   (9 AM that day), so the model never picks one? Recommend: yes. That makes it the same every time.
7. **Two friends with the same first name** ("dinner with Sam" with Sam Kim and Sam Lee): the card asks "Which
   Sam?" with both to pick from. Recommend: yes.
8. **Can the chat call off or delete a saved promise?** Recommend: no, as spec.md says for F9. It answers "You can
   call it off from the promise itself."
9. **Where the held-out phrasings live.** This repo is public, so anyone (including the agent fixing the prompt)
   could read them. Recommend: a file on your Mac (`~/.config/nudge/evals-holdout.json`) and the same file as a
   GitHub secret, so CI can run them.
10. **"J", "Hhjk", gibberish**: a new answer with Nudge's own line, "I didn't catch that. Try something like
    'Dinner with Noah Friday at 7'.", no card. Recommend: yes.
