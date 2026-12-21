# 2026-12-20: Moving a promise moves its reminder

Date: 2026-12-20
Decision: Moving a promise no longer asks "Move your reminder too?". Its pings move with it, as the server already did, and a quiet line under Remind me says "Reminder moved to Sat 6 PM · Keep the old time"; one tap puts the old times back. The line stays until the card closes; the same for a new time. The card saves a move on its own half a second after it, so there was no moment to ask first. Rule: `specs/012-reminders`, spec 7.
Founder's words: Tim picked option (c), a line under the Remind me row after a move, over asking on the Day page or in a sheet after the save: "Go with C."
