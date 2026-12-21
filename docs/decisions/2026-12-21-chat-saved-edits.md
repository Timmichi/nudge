# 2026-12-20: The chat logs which fields of a card you changed before saving it

Date: 2026-12-20
Decision: `ai_calls.saved_cards` (migration 0024) and `POST /v1/agent/saved` record field names only, kept past the 14-day wipe, so a field changed on more than 1 saved card in 5 shows where Nudge should ask instead of guess. Rule: `specs/010-nudge-agent`, "The AI calls".
Founder's words: "yes record the edits" (Tim, after asking how often the AI should ask when it isn't sure)
