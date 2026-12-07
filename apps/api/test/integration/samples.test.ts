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
    expect((await samples(staging, authorization)).json()).toEqual({ added: 7 });
    // Twice more at the same moment: one at a time, so still seven. Break: no lock lets both add seven.
    const twice = await Promise.all([samples(staging, authorization), samples(staging, authorization)]);
    expect(twice.map((r) => r.statusCode)).toEqual([201, 201]);

    const today = await staging.app.inject({ method: "GET", url: "/v1/today", headers: { authorization } });
    const { days } = today.json<{
      days: { bubbles: { text: string; stars: number; friend: { name: string } | null }[]; friends: { name: string }[] }[];
    }>();
    const read = (bubbles: { text: string; friend: { name: string } | null }[] = []) =>
      bubbles.map((b) => `${b.text} · ${b.friend?.name ?? "just you"}`);
    // Six on today's board and the soup two days out, not twice as many; no title names the friend, and the run is a
    // promise to yourself. Break: a sample with a name in its title, or one without a friend dropped by the query.
    expect(read(days[0]?.bubbles)).toEqual([
      "Go for a run · just you",
      "Basketball · Sam",
      "Wish a happy birthday · Priya",
      "Ask how the week went · Sam",
      "Send that playlist · Priya",
      "Ask how the offer went · Priya",
    ]);
    // A promise to yourself is a flat 10 stars (Q39, doubled 2026-12-07), though it counts as play (40). Break: stars
    // by kind alone.
    expect(days[0]?.bubbles[0]?.stars).toBe(10);
    // A promise to yourself adds no one to the strip.
    expect(days[0]?.friends.map((f) => f.name)).toEqual(["Sam", "Priya"]);
    expect(read(days[2]?.bubbles)).toEqual(["Bring some soup · Priya"]);
  });
});
