import type pg from "pg";
import { mask } from "../../src/modules/ai/contact-details.js";
import { checkLookup, type Lookup } from "../../src/modules/ai/lookups.js";
import { runLookup } from "../../src/modules/ai/run-lookup.js";
import type { SentSoFar } from "../../src/modules/ai/sent-so-far.js";
import type { Signed } from "./promises.js";

// Helpers for the chat's look-up tests (specs/010-nudge-agent/tools.md), on Tuesday Dec 22 2026 at 10 AM in Los
// Angeles.
export const TODAY = "2026-12-22";
export const NOW = new Date("2026-12-22T18:00:00Z");

type State = "open" | "done" | "cancelled" | "missed" | "expired" | "friend_cancelled";
// A promise already answered, one state for each friend (null for you alone).
export async function promised(pool: pg.Pool, who: Signed, day: string, text: string, rows: [string | null, State][], { kind = "promise", countsAs = "meet_up", moved = false, nudgeType = null as string | null } = {}): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, first_day, promised_counts_as, moved_at, due_on)
     values ($1, $2, $3, $4, $5, case when $1 = 'promise' then $5::date end, case when $1 = 'promise' then $4 end, case when $6 then now() end, case when $2 = 'rhythm' then $5::date end) returning id`,
    [kind, nudgeType, text, countsAs, day, moved],
  );
  const id = made.rows[0]?.id ?? "";
  for (const [friendId, state] of rows) {
    await pool.query(
      `insert into bubble_members (bubble_id, user_id, friend_id, state, done_on, promised_on, nudge_key)
       values ($1, $2, $3, $4, case when $4 = 'done' then $5::date end, case when $6 = 'promise' then $5::date end, case when $6 = 'nudge' then $7 end)`,
      [id, who.id, friendId, state, day, kind, `rhythm:${friendId ?? ""}`],
    );
  }
  return id;
}
// What Claude was sent: these friends, in order.
export const sentWith = (...friends: [string, string][]): SentSoFar => ({
  friends: friends.map(([shortName, id], i) => ({ ref: `f${String(i + 1)}`, id, shortName })),
  notes: [],
  refs: new Map(),
  masked: (text) => mask([text], 0).texts[0] ?? "",
});
// The look-up as Claude would ask for it, for the signed-in account.
export async function look(pool: pg.Pool, who: Signed, name: Lookup["name"], input: object, sent = sentWith()): Promise<unknown> {
  const checked = checkLookup(name, input, sent.friends, TODAY);
  if ("error" in checked) throw new Error(checked.error);
  return (await runLookup(pool, who.id, TODAY, checked.lookup as Extract<Lookup, { name: "find_notes" | "find_promises" }>, sent)).result;
}
