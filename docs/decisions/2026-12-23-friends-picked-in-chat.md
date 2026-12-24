# 2026-12-23: A friend picked with @ in the chat is never guessed

Date: 2026-12-23
Decision: A chat message gets one new field, `friendIds`: the friends you picked with @. Nudge uses those friends and never works out who you mean from the words, so with two Sams it doesn't ask which one you mean. An id that isn't one of your friends is refused. An app that doesn't send the field works as before. Rule: `specs/010-nudge-agent`, "The AI calls" and decision 11.
Founder's words: "we should be able to mention your friends when you search for something, or when you want to mention a friend explicitly rather than by name." Then "Looks good to me." to the picture, with the new field on the chat message.
Was: Nudge picked every friend from the words, and asked "Which Sam do you mean?" when two fit.
