# 2026-12-23: Nudge's AI is told which friends were picked with @

Date: 2026-12-23
Decision: When you pick friends with @ in a chat message, the message to the AI lists them in `picked`, by the label each friend already has there ("f3"), never an id, and only when you picked someone. One sentence joins the AI's rules: "'picked' has the refs of the friends the user picked by hand in this message: a name in it that fits one of them means that friend, never another with the same name." Code still puts your pick on the card if the AI answers with someone else, and keeps a friend saved as plain "Sam" apart from the Sam K. you picked when you wrote both. Rule: `specs/010-nudge-agent`, "Friends you picked with @".
Founder's words: Yes to the field and to the sentence, word for word (Dec 23, about 8:15 PM).
Was: only code knew who was picked, and the AI guessed from the names (`2026-12-23-friends-picked-in-chat.md`).
