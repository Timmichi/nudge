# 2026-12-24: A weekday you typed is worked out by code

Date: 2026-12-24
Decision: When the day is one plain weekday typed in this message ("Friday", "fri", "this Friday"), nothing else in the message (nor a "before" or "after" earlier in the chat) names another day or moves it, and the model's date is one day off the server's, the server's date is used and the card doesn't ask which day. Everything else still asks when the two dates differ. Why: on Wed, Dec 30, 2026 the model read "Friday" as Jan 2 in 6 of 48 tries, and the card lost its day. Rule: `specs/010-nudge-agent`, "Days and times come from code".
Founder's words: "merge eveerything please", to the question whether this fix could merge (2026-12-24).
Was: every difference asks, never one of the two picked quietly (`2026-12-20-days-and-times-from-code.md`).
