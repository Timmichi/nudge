# Decisions

One file per decision, named `YYYY-MM-DD-short-slug.md`, for example `2026-12-20-tab-fade.md`. It holds what a row of the decision log in `docs/history.md` held: the date, the decision with where its rule lives (spec path and section), and the founder's words. The rows already in `docs/history.md` stay there.

Why a file and not a row: two pull requests that each add a row at the end of the same table conflict as soon as one merges. Two new files never do.

Example:

```
# 2026-12-20: A tab change fades through

Date: 2026-12-20
Decision: The old page fades out in 0.09 s, then the new one fades in over 0.17 s. Rule: `specs/009-app-chrome`, "Motion".
Founder's words: "<what he said>"
```
