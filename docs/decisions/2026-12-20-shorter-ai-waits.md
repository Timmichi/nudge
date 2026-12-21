# 2026-12-20: Shorter waits for the AI

Date: 2026-12-20
Decision: A chat message, its safety check and a tidy wait at most 10 seconds in all, with one quick retry (was 15 seconds with two), then "Couldn't reach Nudge · Try again". A retry is only for an answer Anthropic couldn't give and only while time is left; never for a spend cap. Rerolls and Text drafts keep 15 seconds with two, the nightly nudges 5 minutes. Why: about 10 seconds is how long a wait holds attention (Nielsen Norman Group), and an outage day shouldn't feel broken. Rule: `specs/010-nudge-agent`, "The AI calls".
Founder's words: Tim approved the shorter waits in the report "Decisions Nudge keeps from AI", section "Outages, spend caps and injection".
