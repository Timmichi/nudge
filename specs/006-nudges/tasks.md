# 006 Nudges from Nudge (F5, F5b): tasks

Status: DRAFT (2026-12-11). One visible behaviour per task, one small PR each. **F** marks a step only the founder
can do.

- [x] **0. F: answer `spec.md`'s questions A to I** (2026-12-09 to 11; all answered).
- [x] **0b. The day ends at 3 AM** (`todayFor(user)`, F5's first PR; `nudge-rebuild-spec.md` already says so).
  Shows: F3's and F4's dates read from it; 12:40 AM Tuesday is Monday; both daylight-saving nights in New York.
- [x] **1. The nudge tables** (`0010_nudges`). Shows: the schema test with `ai_calls`; the CHECKs refusing a reroll
  count on a promise and a `due_on` on a promise.
- [x] **2. The rhythm rules** (`rhythm.ts`). Shows: tests for weekly, 2-week and monthly windows, covering, a rhythm change each way, a move
  past the due day, "Sam cancelled" twice, a break ending, in two time zones.
- [x] **3. Which nudges a night makes** (`nudges.ts`, `fallbacks.ts`). Shows: nudges a day, birthdays (Feb 29), a
  late birthday, bad ones dropped; the hand-written list for **F** to read.
- [x] **4. F: an Anthropic key for staging into Railway.** I'll give the clicks.
- [x] **5. The AI module and its caps.** Shows: at 40 answered calls today, or 20,000 this month, no call and a list idea; 40 failed calls
  don't count;
  every call logged with its cost; a refusal or a bad answer falls back.
- [x] **6. The nightly job, `run-nudges` and Next day.** Shows: run twice, nothing twice; a missed hour caught up; B
  never gets A's nudges; Next day and Start over give 404 in production;
  Next day refused while sharing a bubble; after Start over, nothing of yours that happened (a catch-up, a done, a change) is dated after
  real today, and the only later dates are the nudges the job just made (their `due_on`) and the end of a break it kept, as it stands.
- [x] **7. Skip and Not today, with Undo.** Shows: tests for each 409; Not today on tomorrow's board.
- [x] **8. Reroll.** Shows: 3 then `no_rerolls_left`; `tell` sends your words; at the limit `daily_limit`; a failed
  call answers `nudge_unavailable` with the roll kept; a resent `actionId` answers the same idea.
- [x] **9. Today and F4's answers learn rhythm** (not_needed, renews rhythm, the rhythm line, still want, back line; the birthday words and `birthdayToday`;
  Today shows a nudge only from its `day`, and hidden nudges don't stop a day clearing).
- [x] **10. Nudges a day and birthday nudges on a friend** (the server; the friend's page is task 14).
- [x] **11. F: the design board** (spec "Screens" 1 to 5), one option set, then your picks.
- [x] **12. iOS: the nudge sheets and answers.** Shows: screenshots next to the final frames.
- [x] **13. iOS: the rhythm line, renews rhythm, back line, still want,** and the move warning (spec, "A promise's
  friends gain"), with its server part: `rhythmOverdue` on a promise's friends, and no `rhythmDueOn` when another open
  promise with that friend also covers. Shows: a screen recording.
- [x] **14. iOS: nudges about a friend, birthday nudges, the rhythm picker's live line.** Shows: screenshots.
- [x] **14b. iOS: Next day → and Start over** in Staging builds only. Shows: a week stepped through in a recording.
- [ ] **15. F: on your iPhone,** Nudge Staging stepping with Next day: the spec's last acceptance line.
- [ ] **16. Close F5:** tick `spec.md`'s criteria, each with its test or your check.
