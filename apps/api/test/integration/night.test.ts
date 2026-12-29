import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import type { Message } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { createNudgeMaker, type Person } from "../../src/modules/nudges/night.js";
import { allowAi } from "../support/consent.js";

// The nightly job's work (specs/006-nudges "The nightly job and the AI") against the real database; Anthropic and the
// clock are faked. Noah is weekly and added on Sun Dec 6 2026 in New York, so he's due Sun Dec 13, when his rhythm
// nudge comes.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
afterAll(() => pool.end());

// 3 PM Sun Dec 13 in New York.
const NOW = new Date("2026-12-13T20:00:00Z");

async function person(): Promise<Person> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return { id, timeZone: "America/New_York", daysAhead: 0 };
}

// A weekly friend added at noon on Sun Dec 6 in New York.
async function weeklyFriend(userId: string, name = "Noah"): Promise<string> {
  const friend = await pool.query<{ id: string }>(
    `insert into friends (user_id, name, first_name, rhythm_days, created_at)
     values ($1, $2, $2, 7, '2026-12-06T17:00:00Z') returning id`,
    [userId, name],
  );
  return friend.rows[0]?.id ?? "";
}

// Allow on the consent sheet (specs/010-nudge-agent, decision 8): Claude writes a rhythm nudge's words only with it.
const allow = (userId: string) => allowAi(pool, userId);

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

    // Saturday is before he's due: nothing, but the day is done.
    expect(await job.prepare(a, "2026-12-12", NOW)).toEqual([]);
    expect(await madeFor(a.id)).toBe("2026-12-12");

    await job.prepare(a, "2026-12-13", NOW);
    await Promise.all([job.prepare(a, "2026-12-13", NOW), job.prepare(a, "2026-12-13", NOW)]);
    expect(await nudgesOf(a.id)).toEqual([
      {
        friend_id: noah,
        nudge_key: `rhythm:${noah}`,
        day: "2026-12-13",
        due_on: "2026-12-13",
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

  // specs/019-first-setup, "What the answers change": both lists go to Claude, with what they mean. Break: the hopes
  // picked in the setup never reach the ideas, or someone who picked none is sent the rules for them.
  it("tells Claude what you hope for, and nothing about hopes when you picked none", async () => {
    const sent: { system: unknown; content: unknown }[] = [];
    const ai: Ai = {
      ask: (request) => {
        sent.push({ system: request.system, content: request.messages[0]?.content });
        return Promise.reject(new Anthropic.APIConnectionError({ message: "down" }));
      },
      report: () => undefined,
    };
    const job = createNudgeMaker(pool, ai);
    const hoping = await person();
    await allow(hoping.id);
    await pool.query("update users set hopes = '{words,else}' where id = $1", [hoping.id]);
    const noah = await weeklyFriend(hoping.id);
    await pool.query("update friends set hopes = '{closer,gentle}' where id = $1", [noah]);
    await weeklyFriend(hoping.id, "Sam");
    const none = await person();
    await allow(none.id);
    await weeklyFriend(none.id);

    await job.prepare(hoping, "2026-12-13", NOW);
    await job.prepare(none, "2026-12-13", NOW);

    const about = { rhythm: "every 7 days", due: "Sun Dec 13", recent: [] };
    expect(sent.map(({ content }) => JSON.parse(content as string) as unknown)).toEqual([
      { hopes: ["words"], friends: expect.arrayContaining([
        expect.objectContaining({ name: "Noah", ...about, hopes: ["closer", "gentle"] }),
        { friend: expect.any(Number) as number, name: "Sam", ...about },
      ]) as unknown },
      { friends: [{ friend: 1, name: "Noah", ...about }] },
    ]);
    expect(sent.map(({ system }) => String(system).includes("gentle: short"))).toEqual([true, false]);
  });

  // 6b: by hand (run-nudges, Next day), a failed call isn't tried again later. Break: an Anthropic outage leaving
  // the rhythm nudge out.
  it("takes the hand-written list at once when Claude is down", async () => {
    const a = await person();
    await weeklyFriend(a.id);
    await allow(a.id);
    const ai: Ai = {
      ask: () => Promise.reject(new Anthropic.APIConnectionError({ message: "down" })),
      report: () => undefined,
    };
    const made = await createNudgeMaker(pool, ai).prepare(a, "2026-12-13", NOW);
    expect(made.map((n) => n.text)).toEqual([FROM_LIST]);
    expect((await nudgesOf(a.id)).map((n) => n.text)).toEqual([FROM_LIST]);
    await pool.query("delete from ai_calls where user_id = $1", [a.id]);
  });

  // Break: saving what was worked out before Claude answered, so a break you started meanwhile still gets a nudge.
  it("makes nothing for a friend you started a break with while Claude was writing", async () => {
    const a = await person();
    const noah = await weeklyFriend(a.id);
    await allow(a.id);
    const ai: Ai = {
      ask: async () => {
        await pool.query("update friends set break_started_on = '2026-12-13' where id = $1", [noah]);
        return {
          content: [{ type: "text", text: JSON.stringify({ friends: [] }), citations: null }],
          stop_reason: "end_turn",
          usage: { input_tokens: 1500, output_tokens: 400 },
        } as unknown as Message;
      },
      report: () => undefined,
    };
    expect(await createNudgeMaker(pool, ai).prepare(a, "2026-12-13", NOW)).toEqual([]);
    expect(await nudgesOf(a.id)).toEqual([]);
    await pool.query("delete from ai_calls where user_id = $1", [a.id]);
  });

  // Break: a run that began on a pretend day saving after Start over, so pretend-dated nudges come back and
  // nudges_made_for skips the real days ahead.
  it("makes nothing once Next day or Start over has moved the day it began on", async () => {
    const a = await person();
    await weeklyFriend(a.id);
    // The run began 5 pretend days ahead; Start over has since put days_ahead back to 0.
    const made = await createNudgeMaker(pool, null, { pretendDays: true }).prepare(
      { ...a, daysAhead: 5 },
      "2026-12-18",
      NOW,
    );
    expect(made).toEqual([]);
    expect(await nudgesOf(a.id)).toEqual([]);
    expect(await madeFor(a.id)).toBeNull();
  });
});
