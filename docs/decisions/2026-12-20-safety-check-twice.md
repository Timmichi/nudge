# 2026-12-20: The safety check can go out twice

Date: 2026-12-20
Decision: With `SCREEN_HEDGE=on`, a safety check with no answer after 2 seconds is sent again and the first answer is used. Both are logged (`ai_calls.hedge`, migration 0022), and the unused copy is never a strike. Off until the evals can measure it. Rule: `specs/010-nudge-agent`, "The AI calls".
Founder's words: The coordinator, after runs where a few checks took 7 to 9 seconds at Anthropic and put the 95th percentile at 4,157 ms; built off by default when Tim paused the AI tests.
