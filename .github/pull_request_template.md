<!--
How Nudge PRs are written (CLAUDE.md, "Pull requests"). The founder reviews and merges, and doesn't read code,
so the top half is for a person. Technical detail goes at the bottom. Delete any section that doesn't apply.
-->

## In one sentence

<!-- What changes, said so someone who doesn't read code understands it. It should stand on its own. -->

## What you'll notice in the app

<!-- One plain line. TestFlight shows it with the build, for example "Reminders: a long tray scrolls wherever you start".
     If nobody using Nudge would see a difference, write "Nothing" instead of deleting this section. -->

## Why

<!-- The problem this solves, in plain words. -->

**For example:** <!-- An everyday before-and-after: "Before, if the database restarted at 3 AM, the server crashed. Now it says 'not ready' and recovers by itself." -->

## How you can check it

<!-- Things you can do without reading code: a screenshot, a link, what to tap in Nudge Staging, which check should be green. -->
- [ ]

## What could go wrong, and what catches it

<!-- Each risk, and the test, check or alarm that would notice it. -->
- **Risk:** … → **caught by:** …
- **To undo it:** <!-- revert this PR / reinstall the previous TestFlight build / promote the previous version -->

## Does it touch something sensitive?

<!-- Tick each that applies, and explain each ticked one in two plain sentences below it. -->
- [ ] Sign-in, or who can see whose data
- [ ] The database (a migration)
- [ ] A new package (dependency)
- [ ] GitHub checks or deploys (workflow files)
- [ ] Deletes something

## How this was made and checked

- **Written by:** <!-- Claude Code / the founder / both -->
- **Code review (`/code-review`):** <!-- what it found, and what was fixed -->
- **Not verified yet:** <!-- an honest list: what couldn't be tested here, and when it will be -->

---

## Technical detail

- **Start reading at:** <!-- the file that holds the change -->
- **Safe to skim:** <!-- generated code, lockfiles, renames -->

<!-- Implementation notes, alternatives considered, links. -->

## Test plan

<!-- For each new test: the break it catches, and where its expected answer came from (spec, worked example).
     For a fix: the run where the test failed without it. -->
- [ ]

<!-- Stacked on #… · Spec: specs/NNN-name/tasks.md, task … -->
