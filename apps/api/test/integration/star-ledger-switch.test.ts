import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// Migration 0014 (specs/008-stars-streak, "Moving to the ledger"): before the total switches to the ledger, the ledger
// is reconciled with stars_earned ("adds what's missing, fixes what changed, removes what was undone"), then every
// account's totals are checked. Run on copies of the real tables in a schema of their own, all undone by the rollback,
// so other tests' rows don't count.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function inCopies(run: (client: pg.PoolClient) => Promise<void>): Promise<void> {
  const client = await pool.connect();
  try {
    await client.query("begin");
    await client.query("create schema star_switch");
    await client.query("set local search_path to star_switch, public");
    for (const table of ["users", "bubbles", "bubble_members", "star_events"]) {
      await client.query(`create table star_switch.${table} (like public.${table} including all)`);
    }
    // Until 0038 a promise to yourself had a row with no friend.
    await client.query("alter table star_switch.bubble_members alter column friend_id drop not null");
    await run(client);
  } finally {
    await client.query("rollback");
    client.release();
  }
}

const migration = () => readFile(new URL("../../prisma/migrations/0014_star_ledger/migration.sql", import.meta.url), "utf8");

describe("the star ledger switch", () => {
  // Break: a row done or undone by the release before (after 0013's copy) left out, counted twice or kept; an award
  // passed on left at 0; or the rows of a wiped bubble or a wiped friend taken out.
  it("brings the ledger in line with every row, and leaves wiped stars as they stand", async () => {
    await inCopies(async (client) => {
      const [you, sam, priya, noah] = [randomUUID(), randomUUID(), randomUUID(), randomUUID()];
      const [text, call, run, meetUp, lunch] = [randomUUID(), randomUUID(), randomUUID(), randomUUID(), randomUUID()];
      // 120 kept from wiped rows: 40 from before the ledger, and Noah's 80 on Lunch, wiped with him (Lunch stays).
      await client.query("insert into users (id, time_zone, stars_from_wiped) values ($1, 'Europe/Paris', 120)", [you]);
      const bubbles: [string, string][] = [[text, "text"], [call, "call"], [run, "play"], [meetUp, "meet_up"], [lunch, "meet_up"]];
      for (const [id, kind] of bubbles) {
        await client.query("insert into bubbles (id, kind, text, counts_as, day) values ($1, 'caught_up', 'Hi', $2, '2026-12-10')", [id, kind]);
      }
      // Sam's text kept with its bonus, in step; Priya's call done after the copy; a run passed an award by Undo (10,
      // the ledger still 0); a meet-up undone (no stars, the ledger still 80).
      await client.query(
        `insert into bubble_members (bubble_id, user_id, friend_id, state, done_on, stars_earned) values
           ($1, $5, $6, 'done', '2026-12-10', 15), ($2, $5, $7, 'done', '2026-12-11', 40), ($3, $5, null, 'done', '2026-12-10', 10),
           ($4, $5, $6, 'open', null, null)`,
        [text, call, run, meetUp, you, sam, priya],
      );
      await client.query(
        `insert into star_events (user_id, bubble_id, friend_id, reason, worth, amount, kind, source, day) values
           ($1, null, null, 'kind', 40, 40, null, 'wiped', null), ($1, $2, $3, 'kind', 80, 80, 'meet_up', 'bubble', '2026-12-09'),
           ($1, $4, $5, 'kind', 10, 10, 'text', 'bubble', '2026-12-10'), ($1, $4, $5, 'kept_your_word', 5, 5, 'text', 'bubble', '2026-12-10'),
           ($1, $6, null, 'kind', 0, 0, 'play', 'bubble', '2026-12-10'), ($1, $7, $5, 'kind', 80, 80, 'meet_up', 'bubble', '2026-12-10')`,
        [you, lunch, noah, text, sam, run, meetUp],
      );
      await client.query(await migration());

      const rows = await client.query(
        "select bubble_id, friend_id, reason, amount, day::text from star_events order by day nulls first, amount desc, friend_id nulls first",
      );
      expect(rows.rows).toEqual([
        { bubble_id: null, friend_id: null, reason: "kind", amount: 40, day: null },
        { bubble_id: lunch, friend_id: noah, reason: "kind", amount: 80, day: "2026-12-09" },
        { bubble_id: run, friend_id: null, reason: "kind", amount: 10, day: "2026-12-10" },
        { bubble_id: text, friend_id: sam, reason: "kind", amount: 10, day: "2026-12-10" },
        { bubble_id: text, friend_id: sam, reason: "kept_your_word", amount: 5, day: "2026-12-10" },
        { bubble_id: call, friend_id: priya, reason: "kind", amount: 40, day: "2026-12-11" },
      ]);
      // 120 + 15 + 40 + 10, either way.
      const total = await client.query<{ total: number }>("select sum(amount)::int as total from star_events");
      expect(total.rows[0]?.total).toBe(185);

      // Break: a second run (after a failed deploy) changing anything.
      await client.query(await migration());
      expect((await client.query("select 1 from star_events")).rowCount).toBe(6);
    });
  });

  // Break: the check missing, so the total switches to a ledger that disagrees with what you were shown.
  it("stops when any account's ledger total still differs", async () => {
    await inCopies(async (client) => {
      // 40 kept from wiped rows that never reached the ledger.
      await client.query("insert into users (id, time_zone, stars_from_wiped) values ($1, 'Europe/Paris', 40)", [randomUUID()]);
      await expect(client.query(await migration())).rejects.toThrow(/star ledger: 1 account\(s\) whose ledger total differs/);
    });
  });
});
