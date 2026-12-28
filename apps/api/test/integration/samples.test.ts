import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// POST /v1/debug/sample-today (specs/004-today, question G): staging only. Break: the route reaching production, or
// pressing it twice piling up samples.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let staging: TestAccounts;
let production: TestAccounts;

beforeAll(async () => {
  staging = await testAccounts(pool, { stagingRoutes: true });
  production = await testAccounts(pool);
});

afterAll(async () => {
  await staging.app.close();
  await production.app.close();
  await pool.end();
});

async function signedUp(accounts: TestAccounts): Promise<string> {
  const { authorization } = await accounts.account();
  await accounts.app.inject({ method: "PUT", url: "/v1/me", headers: { authorization }, payload: { timeZone: "Europe/Paris" } });
  return authorization;
}

const samples = (accounts: TestAccounts, authorization: string) =>
  accounts.app.inject({ method: "POST", url: "/v1/debug/sample-today", headers: { authorization } });

describe("staging samples", () => {
  it("don't exist on production", async () => {
    const authorization = await signedUp(production);
    expect((await samples(production, authorization)).statusCode).toBe(404);
  });

  it("need a friend first", async () => {
    const authorization = await signedUp(staging);
    const res = await samples(staging, authorization);
    expect(res.statusCode).toBe(409);
    expect(res.json()).toEqual({ error: "add_a_friend_first" });
  });

  it("fill Today, and replace themselves when made again", async () => {
    // Tuesday 8 December 2026, 10 am in Paris: a fixed day, so midnight can't fall between the fill and the read.
    staging.clock.now = new Date("2026-12-08T09:00:00Z");
    const authorization = await signedUp(staging);
    for (const name of ["Sam", "Priya"]) {
      await staging.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload: { firstName: name, rhythmDays: 7 } });
    }
    // Six with two friends: Priya can have only one open rhythm nudge. Break: two, which the unique key refuses.
    expect((await samples(staging, authorization)).json()).toEqual({ added: 6 });
    // Twice more at the same moment: one at a time, so still six. Break: no lock lets both add seven.
    const twice = await Promise.all([samples(staging, authorization), samples(staging, authorization)]);
    expect(twice.map((r) => r.statusCode)).toEqual([201, 201]);

    const today = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } });
    const { days } = today.json<{
      days: { bubbles: { text: string; stars: number; friend: { name: string } | null }[]; friends: { name: string }[] }[];
    }>();
    const read = (bubbles: { text: string; friend: { name: string } | null }[] = []) =>
      bubbles.map((b) => `${b.text} · ${b.friend?.name ?? "nobody"}`);
    // Four on today's board and the soup two days out, not twice as many; no title names the friend, and each is for
    // one. Priya is late, so the idea for her is the line on her bubble (specs/008-stars-streak "Due days and being
    // late", 2). Break: a sample with a name in its title, one for nobody, or the idea beside "Catch up with Priya".
    expect(read(days[0]?.bubbles)).toEqual([
      "Go for a run · Sam",
      "Basketball · Sam",
      "Wish a happy birthday · Priya",
      "Ask how the offer went · Priya",
    ]);
    expect(days[0]?.friends.map((f) => f.name)).toEqual(["Sam", "Priya"]);
    expect(read(days[2]?.bubbles)).toEqual(["Bring some soup · Sam"]);
  });
});

// Samples for task 15 on a phone (specs/006-nudges): each rhythm nudge is linked to its friend (its nudge_key, as the
// nightly job's are), and each friend's rhythm runs to match, so the rhythm flows show within a week of Next days.
describe("staging samples and rhythms", () => {
  it("link each rhythm nudge to its friend, and spread their due days", async () => {
    staging.clock.now = new Date("2026-12-08T09:00:00Z"); // Tuesday 8 December, 10 am in Paris
    const authorization = await signedUp(staging);
    const add = async (firstName: string) =>
      (await staging.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload: { firstName } })).json<{
        id: string;
      }>().id;
    const sam = await add("Sam");
    const priya = await add("Priya");
    const leo = await add("Leo");
    const ids = [sam, priya, leo];
    const dueDays = async () => {
      const due: Record<string, string | null> = {};
      for (const id of ids) {
        const res = await staging.app.inject({ method: "GET", url: `/v1/friends/${id}`, headers: { authorization } });
        due[id] = res.json<{ rhythmDueOn: string | null }>().rhythmDueOn;
      }
      return due;
    };
    const expected = { [leo]: "2026-12-07", [priya]: "2026-12-08", [sam]: "2026-12-08" };

    expect((await samples(staging, authorization)).json()).toEqual({ added: 7 });
    // Leo was due yesterday, Priya and Sam are due today, Sam with Basketball standing in. Break: friends left with no
    // rhythm, or added today, so nobody is due or late.
    expect(await dueDays()).toEqual(expected);
    // Filled again, the same friends get the same days: they stay your first three, in the order you added them.
    // Break: moving them back reorders them.
    await samples(staging, authorization);
    expect(await dueDays()).toEqual(expected);

    // Tonight's job makes no second rhythm nudge for Leo or Priya: theirs are open. It makes Sam's, due today. Break:
    // samples without nudge_key.
    const run = await staging.app.inject({ method: "POST", url: "/v1/debug/run-nudges", headers: { authorization } });
    const made = run.json<{ made: { bubbleId: string; friendId: string; nudgeType: string }[] }>().made;
    const rhythm = made.filter((m) => m.nudgeType === "rhythm");
    expect(rhythm.map((m) => m.friendId)).toEqual([sam]);

    // A promise made from Sam's rhythm nudge keeps its key; filling again leaves it. Break: deleting by key alone.
    const promise = rhythm[0]?.bubbleId ?? "none";
    const promised = await staging.app.inject({
      method: "POST",
      url: `/v1/bubbles/${promise}/promise`,
      headers: { authorization },
      payload: { day: "2026-12-10" },
    });
    expect(promised.statusCode).toBe(200);
    await samples(staging, authorization);
    const read = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } });
    expect(read.json<{ days: { bubbles: { id: string }[] }[] }>().days.flatMap((d) => d.bubbles.map((b) => b.id))).toContain(
      promise,
    );
  });

  // Break: the fill refused by the unique index (one open rhythm nudge a friend) after you promised something from
  // Priya's, which leaves a fresh "Catch up with Priya" beside the promise.
  it("fill in every sample after a promise made from a friend's rhythm nudge", async () => {
    staging.clock.now = new Date("2026-12-08T09:00:00Z"); // Tuesday 8 December, 10 am in Paris
    const authorization = await signedUp(staging);
    for (const firstName of ["Sam", "Priya", "Leo"]) {
      await staging.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload: { firstName } });
    }
    await samples(staging, authorization);
    const today = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } });
    const hers = today
      .json<{ days: { bubbles: { id: string; nudgeType: string | null; friend: { name: string } | null }[] }[] }>()
      .days[0]?.bubbles.find((b) => b.friend?.name === "Priya" && b.nudgeType === "rhythm");
    const promised = await staging.app.inject({
      method: "POST",
      url: `/v1/bubbles/${hers?.id ?? "none"}/promise`,
      headers: { authorization },
      payload: { day: "2026-12-10" },
    });
    expect(promised.statusCode).toBe(200);
    expect((await samples(staging, authorization)).json()).toEqual({ added: 7 });
  });

  // Spec 008, "Bubbles and what leaving one does": the suggestion is the line on Leo's own bubble, and "Popping the
  // bubble with anything counts". Break: the suggestion left open, a bubble of its own once you've caught up with Leo.
  it("take the late friend's suggestion with them when you catch up", async () => {
    staging.clock.now = new Date("2026-12-08T09:00:00Z"); // Tuesday 8 December, 10 am in Paris
    const authorization = await signedUp(staging);
    for (const firstName of ["Sam", "Priya", "Leo"]) {
      await staging.app.inject({ method: "POST", url: "/v1/friends", headers: { authorization }, payload: { firstName } });
    }
    await samples(staging, authorization);
    const leosOpen = async () => {
      const res = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } });
      const { days } = res.json<{
        days: { bubbles: { id: string; state: string; nudgeType: string | null; suggestion?: string; friend: { name: string } | null }[] }[];
      }>();
      return (days[0]?.bubbles ?? []).filter((b) => b.friend?.name === "Leo" && b.state === "open");
    };
    const late = (await leosOpen()).find((b) => b.nudgeType === "rhythm");
    expect(late?.suggestion).toBe("Ask how the offer went");

    const done = await staging.app.inject({
      method: "POST",
      url: `/v1/bubbles/${late?.id ?? "none"}/done`,
      headers: { authorization },
      payload: { actionId: randomUUID() },
    });
    expect(done.statusCode).toBe(200);
    expect((await leosOpen()).map((b) => b.nudgeType)).toEqual(["birthday"]);
  });
});
