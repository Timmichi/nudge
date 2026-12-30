# Copy rules

How Nudge's words are written. This covers every word a person reads: on screen, in notifications, in the Nudge agent's fixed lines and prompts, and the plain-words part of PRs and specs. Tim asked for these on 2026-12-16 after the streak-lost sheet said "Two in a row starts the streak again from 0", which reads as the opposite of what it means.

## On screen

1. **Say what happened, then what to do,** with the real name, day and time. "You missed Monday and Tuesday" is better than "Two days were missed".
2. **Use everyday words.** Use the on-screen words from CLAUDE.md's Words table (Promise, Nudge, Streak, Reminder, Rhythm) and the lines Tim has approved ("↻ Catches you up with June"). Other spec words need a plain rewrite: settle, window, cleared day, quiet day, catch-up, counts. "Settle yesterday" becomes "Answer yesterday by 8:40 PM".
3. **Use names, never he or she.** One exception: in the chat, Nudge may use the pronouns you set for a friend (decision 2026-12-23). Never guess them.
4. **Keep it short.** Titles are a few words. A body is one or two short sentences, with one idea each.
5. **Make buttons say what happens:** "Promise it", "Start again today", "Keep it". Never use "OK" or "Yes" when a verb fits, and never show two buttons that do the same thing.
6. **Warn without scolding.** Say what happens and the fix, and still allow the choice: "Saturday is after Noah's due day. Noah is due Fri Dec 11 and will be 1 day late by then. Your flame pauses until you catch up."
7. **Be exact:** digits ("3 days"), real dates ("Fri Dec 11"), times like "8:40 PM".
8. **Errors say what didn't work and how to fix it:** "Couldn't save · Try again". Never write "Error", "Something went wrong" or "Oops".
9. **Use sentence case.** No exclamation marks, except a real celebration. No emoji in text; icons carry the feeling.
10. **Test it on a stranger.** If the line only makes sense to someone who read the spec, rewrite it.

## Names in sentences

People save friends with emoji ("Ingrid ❤️"), often from their phone's contacts, so Nudge keeps names as saved. Tim asked on 2026-12-20, after seeing "Take a break from Ingrid ❤️?" on a friend page.

- **Where the name stands alone as a label, show it as saved:** the friend page's big title, a Friends row, a person chip, a face's name.
- **Inside a sentence, use the plain name:** the name with emoji and decorative symbols taken out ("Ingrid"). That covers body text, headers, row titles, buttons, possessives ("Ingrid's birthday"), notifications, Nudge's chat lines, the titles Nudge writes, and what is sent to the AI.
- **A name that is only emoji** ("🐶") stays as saved, since nothing would be left.
- **Only the name is cleaned.** Emoji you type into a title or details stay.
- **A promise or reminder's line names the thing, then the friend:** "Read poems with Ingrid", "Dinner with Noah", "Text Jane". A title that already names them stays as typed ("Call June"); them, him and her become the name ("Text them" is "Text Jane", "Ask her mom" is "Ask Jane's mom"); a verb like Text, Call or Ask takes the name straight after it ("Ask Jane how the offer went"); anything else gets "with" the name, or "for" when it counts as Give or Help ("Flowers for Ingrid"). Several friends read "Ingrid & Jane" or "Ingrid, Jane & Noah", and "Ingrid +2" where one line must fit. Tim asked on 2026-12-21, after "Text them with Jane" in Coming up and "Ingrid · Read poems" in a ping. Coming up, the check-in, pings and Nudge's own notifications show this same line. The check-in asks "Still want to text Jane?", or "Still want hotpot with Ingrid?" when the line doesn't start with a verb.
- **"And 1 more" names what it counts** when a name is next to it: "Tomorrow: Hotpot with Ingrid, and 1 more plan", never "Hotpot with Ingrid and 1 more", which reads as another person. Where nudges are counted too, say what to do with them: "Basketball with Sam, and 2 more to answer from Monday".

In code: `plainName` (`apps/api/src/rules/friend-names.ts`, and the app's own of the same name), and the line, `sentenceOf` (`apps/api/src/rules/sentences.ts`), which the API sends as `sentence` and `shortSentence`.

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

## Learn from these

Before writing something new, read how one of these says a similar thing, and copy the habit, not the words.

- **[Slab's help center](https://help.slab.com)** (Tim's favourite):
  - A plain purpose line on top ("Learn how to create or import content in Slab").
  - The problem first, then the fix ("If you encounter a problem with loading…, clearing your app cache may help").
  - Short numbered steps with the button's exact name in bold.
  - It ends with what to do if it still doesn't work.
- **[Monzo's tone of voice](https://monzo.com/tone-of-voice/):**
  - Start from "What does my reader care about most?"
  - Say "We're sorry", not "We'd like to apologise".
  - No empty adjectives.
  - When something's gone wrong, be clear and kind, and leave the jokes out.
- **[Mailchimp's voice and tone](https://styleguide.mailchimp.com/voice-and-tone/):**
  - "It's always more important to be clear than entertaining."
  - Think about the reader's state of mind (someone who just lost a streak isn't in the mood for jokes).
  - Never force a joke.
- **[Mailchimp on accessible writing](https://styleguide.mailchimp.com/writing-for-accessibility/):**
  - "Would this language make sense to someone who doesn't work here?"
  - The most important thing first, then short sentences and familiar words.
- **[Airbnb's help center](https://www.airbnb.com/help):**
  - Entry points phrased the way people think ("I can't get into my account").
  - Answers that start with the condition ("If your plans have changed…").
  - Limits stated plainly ("Some listings are non-refundable…").
- **[GOV.UK's writing guidelines](https://guidance.publishing.service.gov.uk/writing-to-gov-uk-standards/writing-guidelines/):**
  - "buy" not "purchase", "help" not "assist", "you" for the reader.
  - Split sentences over 25 words.
  - Skip "please note".
  - Tone: "brisk, but not terse".
- **In apps:**
  - Duolingo for encouragement that doesn't nag. That fits streaks and the streak-going-up lines.
  - Slack for friendly, helpful status lines.
  - Mailchimp's error pages for playful but clear errors.

## Fixed examples

| Was | Now |
|---|---|
| Yesterday and the day before were both missed. Two in a row starts the streak again from 0. | You missed Monday and Tuesday. Missing 2 days in a row starts it over. |
| Sat won't renew your rhythm with Noah (due Fri) | Saturday is after Noah's due day. Noah is due Fri Dec 11 and will be 1 day late by then. |
| Show up for someone today and you're on day 1. | Do something for a friend today to start a new one. |

Sources: [Wikipedia: Signs of AI writing](https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing), [stop-slop](https://github.com/hardikpandya/stop-slop), [Apple HIG: Writing](https://developer.apple.com/design/human-interface-guidelines/writing).
