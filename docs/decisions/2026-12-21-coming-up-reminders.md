# 2026-12-21: Reminders in Coming up

Date: 2026-12-21
Decision: Coming up lists each reminder on its day, after that day's promises, by next ping. GET /v1/coming-up gives each item a `type` ("promise" or "reminder") as a plain string, so an app that meets a type it doesn't know skips that item instead of failing the whole list. Reminders with No day yet come in their own list, `noDayYet`, newest first, and show as one line at the top of Coming up that opens in place, until Repeating comes with F12. A reminder's row is lighter than a promise's and shows its next ping. The header says "3 promises · 2 reminders ahead". Rule: `specs/012-reminders/spec.md`, point 6 and "Smaller rules". Board: `ComingUp/reminders · month open` (older than the promise rows; the row is redrawn in NudgeUI for Tim's OK).
Founder's words: none yet. The coordinator chose these on 2026-12-21 within the routes Tim approved on 2026-12-16 (plan.md, "Changed"); Tim reviews them in the pull requests.
