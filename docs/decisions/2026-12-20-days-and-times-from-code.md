# 2026-12-20: Days and times come from code

Date: 2026-12-20
Decision: The model returns the user's words for each day and time with its own reading beside them; the server reads the words in the user's time zone, and when the two disagree, or the server can't read the words, the card asks which day instead of picking one. Written rules for the cases that could go either way: a weekday that is today is today, "next Sunday" a week on, a day of the month already gone is next month's, an hour with no am or pm is the model's pick of the two or else the evening. Kept the server's own reader over the chrono package: it already holds Tim's answers of 2026-12-17 ("next Friday" is the Friday of next week), and needs no new package. Rule: `specs/010-nudge-agent`, "Days and times come from code".
Founder's words: on the coordinator's report "Decisions Nudge keeps from AI" ("Dates go wrong by exactly one day"): "yes make the four changes from the report".
