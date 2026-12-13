import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { createNudgeMaker, type Person } from "../../src/modules/nudges/night.js";

// The nightly job's work (specs/006-nudges "The nightly job and the AI") against the real database; Anthropic and the
// clock are faked. Noah is weekly and added on Tue Dec 8 2026 in New York: due Tue Dec 15, so his rhythm nudge shows
// from Sun Dec 13 (a weekly rhythm shows 2 days early, "The rules").
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
afterAll(() => pool.end());

// 3 PM Sun Dec 13 in New York.
const NOW = new Date("2026-12-13T20:00:00Z");

async function person(): Promise<Person> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return { id, timeZone: "America/New_York", daysAhead: 0 };
}

// A weekly friend added at noon on Tue Dec 8 in New York.
async function weeklyFriend(userId: string, name = "Noah"): Promise<string> {
  const friend = await pool.query<{ id: string }>(
    `insert into friends (user_id, name, first_name, rhythm_days, created_at)
     values ($1, $2, $2, 7, '2026-12-08T17:00:00Z') returning id`,
    [userId, name],
  );
  return friend.rows[0]?.id ?? "";
}

interface Row {
  friend_id: string;
  nudge_key: string;
  day: string;
  due_on: string;
  text: string;
  rerolls_left: number;
  written_by: string;
}
const nudgesOf = async (userId: string): Promise<Row[]> =>
  (
    await pool.query<Row>(
      `select p.friend_id, p.nudge_key, b.day::text as day, b.due_on::text as due_on, b.text, b.rerolls_left,
              b.written_by
       from bubble_members p join bubbles b on b.id = p.bubble_id where p.user_id = $1 order by b.created_at`,
      [userId],
    )
  ).rows;
const madeFor = async (userId: string): Promise<string | null> =>
  (await pool.query<{ d: string | null }>("select nudges_made_for::text as d from users where id = $1", [userId]))
    .rows[0]?.d ?? null;

// What the hand-written list gives a friend with no bubbles yet (fallbacks.ts: the first one).
const FROM_LIST = "Send them a photo from your day";

describe("preparing a day", () => {
  // Break: not checking nudge_key before saving, or not moving nudges_made_for on.
  it("makes the day's rhythm nudge once, however often it runs", async () => {
    const a = await person();
    const noah = await weeklyFriend(a.id);
    const job = createNudgeMaker(pool, null);

    // Saturday is before it shows: nothing, but the day is done.
    expect(await job.prepare(a, "2026-12-12", NOW)).toEqual([]);
    expect(await madeFor(a.id)).toBe("2026-12-12");

    await job.prepare(a, "2026-12-13", NOW);
    await Promise.all([job.prepare(a, "2026-12-13", NOW), job.prepare(a, "2026-12-13", NOW)]);
    expect(await nudgesOf(a.id)).toEqual([
      {
        friend_id: noah,
        nudge_key: `rhythm:${noah}`,
        day: "2026-12-13",
        due_on: "2026-12-15",
        text: FROM_LIST,
        rerolls_left: 3,
        written_by: "nudge",
      },
    ]);
    expect(await madeFor(a.id)).toBe("2026-12-13");
  });

  // Break: a query that reads friends without the person's id, so B is given A's friends.
  it("never gives B A's nudges", async () => {
    const a = await person();
    const b = await person();
    const noah = await weeklyFriend(a.id);
    const job = createNudgeMaker(pool, null);
    expect(await job.prepare(b, "2026-12-13", NOW)).toEqual([]);
    await job.prepare(a, "2026-12-13", NOW);
    expect((await nudgesOf(a.id)).map((n) => n.friend_id)).toEqual([noah]);
    expect(await nudgesOf(b.id)).toEqual([]);
  });

  // 6b: by hand (run-nudges, Next day), a failed call isn't tried again later. Break: an Anthropic outage leaving
  // the rhythm nudge out.
  it("takes the hand-written list at once when Claude is down", async () => {
    const a = await person();
    await weeklyFriend(a.id);
    const ai: Ai = {
      ask: () => Promise.reject(new Anthropic.APIConnectionError({ message: "down" })),
      report: () => undefined,
    };
    const made = await createNudgeMaker(pool, ai).prepare(a, "2026-12-13", NOW);
    expect(made.map((n) => n.text)).toEqual([FROM_LIST]);
    expect((await nudgesOf(a.id)).map((n) => n.text)).toEqual([FROM_LIST]);
    await pool.query("delete from ai_calls where user_id = $1", [a.id]);
  });
});
