# 2026-12-20: The iOS check runs once per stack, on the top PR

Date: 2026-12-20
Decision: On a pull request, CI's iOS job is skipped when an open PR stacked above it (from this repo, and not a draft unless this PR is one too) changes iOS files and already has this PR's newest commit; the highest such PR's run builds the whole stack. A PR with nothing above it, a PR from a fork, and every push to main run it as before, and any failed lookup runs it. Merge a stack only after its top PR's iOS job has passed: a lower PR shows the job as passed (skipped) even when the top one's fails. Rule: `scripts/ios-needed.sh` and the comment on the `ios-needed` job in `.github/workflows/ci.yml`.
Founder's words: "yes run the iphone check only on the top pr unless u see another solution"
