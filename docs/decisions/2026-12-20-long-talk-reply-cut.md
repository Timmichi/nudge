# 2026-12-20: A long talk reply is cut, not thrown away

Date: 2026-12-20
Decision: Nudge's own words in a talk answer are at most 400 characters. Longer, they're cut at the last full sentence
that ends within 400. Only when no sentence fits are they dropped, like words that claim a save: any cards offered
show under Nudge's own line ("Here's a plan for Priya."); with none, the can't-help line. Rule: `specs/010-nudge-agent`,
"Talk first, save when you're ready"; code in `apps/api/src/rules/talk-reply.ts`. The coordinator's pick under Tim's
"not too strict", on the talk-first build.
Founder's words: "prefer working well over strict rules" (Tim, 2026-12-20, on the chat: talk first, not strict).
