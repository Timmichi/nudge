# 2026-12-22: Promises, reminders and notes have one job each

Date: 2026-12-22
Decision: Four rules, in this order of building.
1. A promise is something you'll do for or with a friend, and needs at least one. There are no promises to yourself, so no bubbles, stars or streak rules for them. Existing ones are deleted with the stars they earned; a reminder on one stays as an ordinary reminder. Replaces Q39 and part of Q26 in `docs/history.md`. Rule: `nudge-rebuild-spec.md` F4 and F7.
2. A reminder is anything else. Its card has no friend picker: a friend named in the words shows as a face, and one tap on × removes it. Rule: `specs/012-reminders`, "Quick reminders".
3. When a reminder's words name a friend, the app may ask once: an errand offers to also promise, calling or meeting up offers a promise instead. Plain word rules in the app, no AI. Rule: `specs/012-reminders`, "Promise it?".
4. A note is something you learned about a friend. Notes are one running list, newest first, as many a day as you like, with no titles. Replaces one note per day (2026-12-20). Rule: `specs/015-notes`, "One running list".

Why: using the app, Tim found all the bubbles overwhelming and the line between a reminder and a promise blurred.
Founder's words: after seeing the boards "Exploring · one job each" and "Exploring · notes as one list": "yes start building the four rules".
