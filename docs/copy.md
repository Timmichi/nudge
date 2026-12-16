# Copy rules

How Nudge's words are written. This covers every word a person reads: on screen, in notifications, in the Nudge agent's fixed lines and prompts, and the plain-words part of PRs and specs. Tim asked for these on 2026-12-16 after the streak-lost sheet said "Two in a row starts the streak again from 0", which reads as the opposite of what it means.

## On screen

1. **Say what happened, then what to do,** with the real name, day and time. "You missed Monday and Tuesday" is better than "Two days were missed".
2. **Use everyday words.** Use the on-screen words from CLAUDE.md's Words table (Promise, Nudge, Streak, Reminder, Rhythm) and the lines Tim has approved ("↻ Renews your rhythm with June"). Other spec words need a plain rewrite: settle, window, cleared day, quiet day, catch-up, counts. "Settle yesterday" becomes "Answer yesterday by 8:40 PM".
3. **Use names, never he or she.** The app doesn't know pronouns.
4. **Keep it short.** Titles are a few words. A body is one or two short sentences, with one idea each.
5. **Make buttons say what happens:** "Promise it", "Start again today", "Keep it". Never use "OK" or "Yes" when a verb fits, and never show two buttons that do the same thing.
6. **Warn without scolding.** Say what happens, the fix, and that the choice is still allowed: "Saturday is after Noah's due day. Pick Fri Dec 11 or earlier. Saturday still works, but it won't keep your rhythm."
7. **Be exact:** digits ("3 days"), real dates ("Fri Dec 11"), times like "8:40 PM".
8. **Errors say what didn't work and how to fix it:** "Couldn't save · Try again". Never write "Error", "Something went wrong" or "Oops".
9. **Use sentence case.** No exclamation marks, except a real celebration. No emoji in text; icons carry the feeling.
10. **Test it on a stranger.** If the line only makes sense to someone who read the spec, rewrite it.

## Never sound like AI

- **Banned words:** delve, crucial, pivotal, vital, key (as an adjective), seamless, robust, leverage, unlock, elevate, empower, foster, journey, landscape, tapestry, testament, navigate, meaningful, effortless, game-changer.
- **No filler or throat-clearing:** "It's worth noting", "Here's the thing", "At its core", "When it comes to", "Let's dive in", "simply", "just", "really", "truly", "actually", "genuinely".
- **No "not X, it's Y" and no "not just X, but Y".** Say Y.
- **No lists of three by habit.** One or two is usually enough.
- **No em dashes.** Use a period, a comma or a colon.
- **No chatbot voice:** "Great question", "Certainly!", "I hope this helps", "Feel free to".
- **No inflated importance:** "a key moment", "this changes everything", "stands as a reminder".
- **Use the active voice and name who does it.** Write "Nudge saves it", not "It is saved".
- **Be concrete, not vague:** the thing, the number, the day. Cut "the stakes are high" style lines.
- **Don't end on a slogan.** If a line sounds like a poster quote, rewrite it plainly.

## Before it ships

1. **Read it out loud.** Would a friend text it like that?
2. **Delete each word in turn.** If the meaning holds without it, leave it out.
3. **Show Tim new copy in a screenshot,** in context.

## Fixed examples

| Was | Now |
|---|---|
| Yesterday and the day before were both missed. Two in a row starts the streak again from 0. | You missed Monday and Tuesday. Missing 2 days in a row starts it over. |
| Sat won't renew your rhythm with Noah (due Fri) | Saturday is after Noah's due day. Pick Fri Dec 11 or earlier. |
| Show up for someone today and you're on day 1. | Do something for a friend today to start a new one. |

Sources: [Wikipedia: Signs of AI writing](https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing), [stop-slop](https://github.com/hardikpandya/stop-slop), [Apple HIG: Writing](https://developer.apple.com/design/human-interface-guidelines/writing).
