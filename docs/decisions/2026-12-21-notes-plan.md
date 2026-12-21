# 2026-12-21: Notes are built from the approved plan

Date: 2026-12-21
Decision: The Notes tables and routes in `specs/015-notes/plan.md` are approved. A tag can wait on a tap (`unsure`, "Sam?"), and the Me tag is yours, Nudge's or removed; a removed Me tag never comes back. Code tags names it knows when the page saves, and the reading call (a background job per person, at most once a minute) adds the AI's tags a few seconds later. Pasted text is split into lines by code at its line breaks, and a paragraph over 2,000 characters at its last full sentence before 2,000; a long typed line stays one line with any number of tags. The date chip shows "?" only when the words were vague and the day is a guess ("next week", "this weekend", a month alone, "in 3 weeks"); exact words ("Jan 3 to 10", "Friday", "on the 7th") show a plain chip. Rule: `specs/015-notes/spec.md`, "A "?" only on a guess" and "What you can do when F8 is done" item 8; decisions 13 to 16.
Founder's words: "yes to everything except notes plan can u elaborate", then, after the plan was explained: "yes start building notes with that". On the date chips: "some of these feel like they shouldnt have question marks". On pasting: "wht happens if notes are oen huge block of text? Does ai separate it into lines? how does it work?"

Later the same day, on the board "Exploring · note dates without a ?, and one long block": when the AI can't tell who "she" or "her sister" means, the line shows a dotted "Who?" with the likely friends, Someone else… and Not a friend (also in "Which Sam"), and one answer covers the page's other lines about the same person. Nudge never splits a paragraph by itself; a line with a "Who?" or more than 2 people offers Split into lines, with Undo (its frame is being drawn). A line shows up to 2 date chips; "this weekend" in a note shows both days ("Dec 26 to 27?"); guessed and exact chips look the same apart from the "?". Spoken notes arrive one line per thought. Rule: `specs/015-notes/spec.md`, decisions 17 to 19.
Founder's words: "should we be more opinated on making sure people use line breaks or maybe force bullet points?", then, on the board: "yes it should do that".

Then, the same day: the dates move to a table of their own, `note_line_dates` (up to 2 a line), inside migration 0025, and the Split into lines frames are approved: a quiet button under the chips, and "Split into 5 lines · Undo" in Today's ink toast for 6 seconds. Rule: `specs/015-notes/spec.md`, "Tables" and item 8; board "Split into lines" in `nudge-explore-social.pen`.
Founder's words: "looks good".

Then, the same day, for the line, delete and search routes (S3): a "Who?" is answered by its words, at most one a word
on a line, and code's "Sam?" is its own on each line; a hand tag learns a name like "Pri" only when one capitalised
word in the line starts the friend's name; search and a friend's lines come 50 lines at a time in whole days; deleted
pages are listed in Recently deleted with Delete now and wiped 30 days on; "Anything to remember" and Save as a note
into today's deleted page answer "Today's note is in Recently deleted. Restore it to add to it." with Restore; No date
keeps the date as `removed` (0025's check), so the same words never bring it back. Rule: `specs/015-notes/plan.md`,
"Routes"; `specs/015-notes/spec.md`, item 9 and decisions 20 and 21.
Founder's words: "Sure on notes".
