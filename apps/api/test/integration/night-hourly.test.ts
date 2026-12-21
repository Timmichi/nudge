import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import type { Message } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { Ai } from "../../src/modules/ai/nudges.js";
import { createNudgeMaker } from "../../src/modules/nudges/night.js";

// The hourly run of the nightly job (specs/006-nudges "The nightly job and the AI") against the real database;
// Anthropic and the clock are faked. Noah is weekly and added on Tue Dec 8 2026 in New York: due Tue Dec 15, so his
// rhythm nudge shows from Sun Dec 13 (a weekly rhythm shows 2 days early, "The rules").
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
const people: string[] = [];

// The run is for everyone in the database: the people other tests left are marked as already prepared, so only
// this file's are made for.
beforeEach(() => pool.query("update users set nudges_made_for = '2999-01-01'"));
afterAll(async () => {
  await pool.query("delete from ai_calls where user_id = any($1::uuid[])", [people]);
  await pool.end();
});

async function person(): Promise<string> {
  const id = randomUUID();
  people.push(id);
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return id;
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

// Allow on the consent sheet (specs/010-nudge-agent, decision 8): Claude writes a rhythm nudge's words only with it.
const allow = (userId: string) => pool.query("update users set agent_consent_at = now() where id = $1", [userId]);

const nudgesOf = async (userId: string): Promise<{ key: string; day: string; text: string }[]> =>
  (
    await pool.query<{ key: string; day: string; text: string }>(
      `select p.nudge_key as key, b.day::text as day, b.text
       from bubble_members p join bubbles b on b.id = p.bubble_id where p.user_id = $1 order by b.created_at`,
      [userId],
    )
  ).rows;
const madeFor = async (userId: string): Promise<string | null> =>
  (await pool.query<{ d: string | null }>("select nudges_made_for::text as d from users where id = $1", [userId]))
    .rows[0]?.d ?? null;

const at = (iso: string) => () => new Date(iso);
const noWait = () => Promise.resolve();
// Errors for this file's people (others may have test time zones Node doesn't know).
const errors: unknown[] = [];
const onError = (error: unknown, userId: string) => {
  if (people.includes(userId)) errors.push(error);
};
beforeEach(() => {
  errors.length = 0;
});

describe("the hourly run", () => {
  // Break: preparing today instead of the day an hour from now (Sunday's nudge would wait until 3 AM Monday's run),
  // or ignoring nudges_made_for (each hour would ask Claude again).
  it("makes a day's nudges in the hour before it starts, once", async () => {
    const a = await person();
    const noah = await weeklyFriend(a);
    const job = createNudgeMaker(pool, null);

    // 1:05 AM Sun Dec 13 in New York: an hour from now is still Saturday's day, before his nudge shows.
    await job.runNight(at("2026-12-13T06:05:00Z"), noWait, onError);
    expect(await nudgesOf(a)).toEqual([]);
    expect(await madeFor(a)).toBe("2026-12-12");

    // 2:05 AM: an hour from now is Sunday, the day it shows from.
    await job.runNight(at("2026-12-13T07:05:00Z"), noWait, onError);
    await job.runNight(at("2026-12-13T08:05:00Z"), noWait, onError);
    expect(await nudgesOf(a)).toEqual([{ key: `rhythm:${noah}`, day: "2026-12-13", text: "Send them a photo from your day" }]);
    expect(await madeFor(a)).toBe("2026-12-13");
    expect(errors).toEqual([]);
  });

  // Break: preparing only in the hour before the day, so a deploy at 2 AM loses the day's nudges.
  it("catches up a missed hour the next hour", async () => {
    const a = await person();
    const noah = await weeklyFriend(a);
    // 3:05 AM Sun Dec 13: the 2:05 run was missed.
    await createNudgeMaker(pool, null).runNight(at("2026-12-13T08:05:00Z"), noWait, onError);
    expect((await nudgesOf(a)).map((n) => [n.key, n.day])).toEqual([[`rhythm:${noah}`, "2026-12-13"]]);
  });

  // 6b: at night, one more try about a minute later, then the list. Break: going straight to the list, or waiting a
  // minute per person rather than once.
  it("tries Claude once more a minute later when a call fails", async () => {
    const a = await person();
    const b = await person();
    await weeklyFriend(a);
    await weeklyFriend(b, "Sam");
    await allow(a);
    await allow(b);
    let calls = 0;
    const answer = { friends: [{ friend: 1, nudges: [{ text: "Ask about the new flat", details: "", countsAs: "text" }] }] };
    const ai: Ai = {
      // The first call for each of them fails; the next ones answer.
      ask: () => {
        calls += 1;
        if (calls <= 2) return Promise.reject(new Anthropic.APIConnectionError({ message: "down" }));
        return Promise.resolve({
          content: [{ type: "text", text: JSON.stringify(answer), citations: null }],
          stop_reason: "end_turn",
          usage: { input_tokens: 1500, output_tokens: 400 },
        } as unknown as Message);
      },
      report: () => undefined,
    };
    const waits: number[] = [];
    const wait = (ms: number) => {
      waits.push(ms);
      return Promise.resolve();
    };
    await createNudgeMaker(pool, ai).runNight(at("2026-12-13T07:05:00Z"), wait, onError);
    expect(waits).toEqual([60_000]);
    expect((await nudgesOf(a)).map((n) => n.text)).toEqual(["Ask about the new flat"]);
    expect((await nudgesOf(b)).map((n) => n.text)).toEqual(["Ask about the new flat"]);
    expect(errors).toEqual([]);
  });

  // Spec 010, "What Allow covers": without Allow (never asked, or Not now) nothing of yours goes to Anthropic, and the
  // rhythm nudge still comes, from the hand-written list. Break: the job sending a friend's name and recent plans to
  // Claude for someone who hasn't allowed it.
  it("sends nothing to Claude for someone without Allow, and their nudge comes from the list", async () => {
    const allowed = await person();
    const notNow = await person();
    await weeklyFriend(allowed);
    await weeklyFriend(notNow, "Sam");
    await allow(allowed);
    const sent: string[] = [];
    const answer = { friends: [{ friend: 1, nudges: [{ text: "Ask about the new flat", details: "", countsAs: "text" }] }] };
    const ai: Ai = {
      ask: (request) => {
        sent.push(JSON.stringify(request.messages));
        return Promise.resolve({
          content: [{ type: "text", text: JSON.stringify(answer), citations: null }],
          stop_reason: "end_turn",
          usage: { input_tokens: 1500, output_tokens: 400 },
        } as unknown as Message);
      },
      report: () => undefined,
    };
    await createNudgeMaker(pool, ai).runNight(at("2026-12-13T07:05:00Z"), noWait, onError);
    expect((await nudgesOf(allowed)).map((n) => n.text)).toEqual(["Ask about the new flat"]);
    expect((await nudgesOf(notNow)).map((n) => n.text)).toEqual(["Send them a photo from your day"]);
    expect(sent.some((words) => words.includes("Noah"))).toBe(true);
    expect(sent.filter((words) => words.includes("Sam"))).toEqual([]);
    const logged = await pool.query("select 1 from ai_calls where user_id = $1", [notNow]);
    expect(logged.rows).toEqual([]);
    expect(errors).toEqual([]);
  });

  // Break: working out everyone's day before the loop, so one unknown time zone stops the whole night.
  it("goes on past someone whose time zone is unknown", async () => {
    const lost = await person();
    await pool.query("update users set time_zone = 'Atlantis/Lost' where id = $1", [lost]);
    const a = await person();
    await weeklyFriend(a);
    await createNudgeMaker(pool, null).runNight(at("2026-12-13T07:05:00Z"), noWait, onError);
    expect((await nudgesOf(a)).length).toBe(1);
    expect(errors.map((e) => (e as Error).name)).toEqual(["RangeError"]);
  });
});
