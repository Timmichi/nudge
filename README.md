# Nudge

- **Problem:** people lose touch with friends they care about because nothing reminds them at the right moment, and reminder apps feel like chores.
- **Core workflow:** a user can see a few things to do for friends today and mark one done, so that no friendship goes quiet by accident.
- **Core loop:** open Up Next → do one bubble (text, call, help, meet up) → mark it → stars and a celebration.

## How to run

**Setup, once:** Node 22.13 or later (`brew install node@22`), and pnpm through Corepack. pnpm 12 needs Corepack 0.34.5 or later, which some Node 22 releases don't bundle, so check with `corepack --version` and update it if needed (`npm install -g corepack@latest`). Then `corepack enable pnpm`, and `pnpm install` in this folder.

The run and test commands are filled in at the end of phase 1 (task 32).

## Source of truth

[`nudge-rebuild-spec.md`](./nudge-rebuild-spec.md) is the source of truth for scope, stack, data, guardrails and build order. If building proves it wrong, the spec changes first, then the code. Per-feature specs live in [`specs/`](./specs).
