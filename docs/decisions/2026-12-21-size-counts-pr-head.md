# 2026-12-21: The size check counts the PR's own head

Date: 2026-12-21
Decision: The Size check (`.github/workflows/size.yml`) checks out the PR's head commit, not GitHub's merge commit, so a stacked PR is counted against its current base and picks up none of main's newer commits. Rule: `specs/` section 9 (400 hand-written lines).
Founder's words: "Tim approved size handling overnight, 2026-12-20"
