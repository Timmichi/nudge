import { randomUUID } from "node:crypto";
import type { LightMyRequestResponse } from "fastify";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// GET /v1/today's live star numbers (specs/008-stars-streak "The API": "each bubble's stars is now its live value for
// its friend today (the week's limit left out)"). Expected from the spec's examples: a Text 10, a Meet up 80 and its
// bonus 40 (bonusStars is the bonus's value whether or not it's on offer, F4; keptYourWord says which); text Sam and his meet-up shows ★70; already met up, his text shows no number; a bubble with two friends
// shows ★80 and pays +160; the week's limit never changes a bubble.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const idOf = (res: LightMyRequestResponse) => res.json<{ id: string }>().id;
const keep = (who: Signed, id: string) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId: randomUUID() });
const paid = (res: LightMyRequestResponse) => res.json<{ stars: { kind: number; keptYourWord: number } }>().stars;
// Something for `friends` today, made on its day (no Kept your word).
const today = (who: Signed, countsAs: string, friendIds: string[], text = "Hi") =>
  make(who, { text, countsAs, day: "2026-12-10", friendIds }).then(idOf);
// A bubble's numbers as Today shows them.
async function shown(who: Signed, id: string): Promise<{ stars: number; bonusStars: number } | undefined> {
  const days = (await call(who, "GET", "/v1/today")).json<{ days: { bubbles: { id: string; stars: number; bonusStars: number }[] }[] }>().days;
  const bubble = days.flatMap((d) => d.bubbles).find((b) => b.id === id);
  return bubble && { stars: bubble.stars, bonusStars: bubble.bonusStars };
}

// Thursday 10 December 2026, 10 am in Paris.
let a: Signed;
let sam: string;
let priya: string;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = new Date("2026-12-10T09:00:00Z");
  a = await signedUp("Europe/Paris");
  [sam, priya] = [await friend(a, "Sam"), await friend(a, "Priya")];
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("Today's live star numbers", () => {
  // Break: Today showing the kind's full stars after a text for Sam, or a number the keep then doesn't pay.
  it("drop Sam's meet-up to ★70 after a text, and the keep pays what it showed", async () => {
    const meetUp = await today(a, "meet_up", [sam]);
    expect(await shown(a, meetUp)).toEqual({ stars: 80, bonusStars: 40 });
    await keep(a, await today(a, "text", [sam]));
    expect(await shown(a, meetUp)).toEqual({ stars: 70, bonusStars: 40 });
    expect(paid(await keep(a, meetUp))).toEqual(expect.objectContaining({ kind: 70 }));
  });

  // "Already met up, and his text shows no number." Break: the text still showing ★10, or a promise made ahead
  // showing its bonus still on offer after Sam's day is spent.
  it("show nothing for Sam once his biggest thing is done", async () => {
    const coffee = idOf(await make(a, { text: "Coffee", countsAs: "text", day: "2026-12-11", friendIds: [sam] }));
    expect(await shown(a, coffee)).toEqual({ stars: 10, bonusStars: 5 });
    await keep(a, await today(a, "meet_up", [sam]));
    expect(await shown(a, coffee)).toEqual({ stars: 0, bonusStars: 0 });
  });

  // "A bubble with two friends can show ★80 and pay +160 in all." Break: the number summed over friends, or taken
  // from the friend with less left (Sam, after a call).
  it("show the most any one friend would add, and pay each their own", async () => {
    await keep(a, await today(a, "call", [sam]));
    const lunch = await today(a, "meet_up", [sam, priya]);
    expect(await shown(a, lunch)).toEqual({ stars: 80, bonusStars: 40 });
    expect(paid(await keep(a, lunch))).toEqual(expect.objectContaining({ kind: 40 + 80 }));
  });

  // Break: a part already kept counted as if still to do, so the lunch shows Sam's ★80 while keeping it pays only
  // Priya's 40 (she had a call today).
  it("count only the parts still to do", async () => {
    await keep(a, await today(a, "call", [priya]));
    const lunch = await today(a, "meet_up", [sam, priya]);
    await call(a, "POST", `/v1/bubbles/${lunch}/done`, { actionId: randomUUID(), friendIds: [sam] });
    expect(await shown(a, lunch)).toEqual({ stars: 40, bonusStars: 40 });
    expect(paid(await keep(a, lunch))).toEqual(expect.objectContaining({ kind: 40 }));
  });

  // "The weekly limit never changes a bubble." Break: the week's 800 taken into the bubble's number.
  it("leave the week's limit out", async () => {
    await pool.query(
      `insert into star_events (user_id, friend_id, reason, worth, amount, kind, source, day)
       values ($1, gen_random_uuid(), 'kind', 790, 790, 'meet_up', 'bubble', '2026-12-07')`,
      [a.id],
    );
    const meetUp = await today(a, "meet_up", [priya]);
    expect(await shown(a, meetUp)).toEqual({ stars: 80, bonusStars: 40 });
    expect(paid(await keep(a, meetUp))).toEqual(expect.objectContaining({ kind: 10, weekFull: true }));
  });

  // Break: a promise to yourself showing ★10 once the day's 30 are paid, or after the same words were.
  it("show nothing for yourself past the 30, or for the same words", async () => {
    for (const text of ["Run", "Read"]) await keep(a, await today(a, "play", [], text));
    const run = await today(a, "play", [], "run");
    const swim = await today(a, "play", [], "Swim");
    expect([await shown(a, run), await shown(a, swim)]).toEqual([{ stars: 0, bonusStars: 0 }, { stars: 10, bonusStars: 0 }]);
    await keep(a, swim);
    expect(await shown(a, await today(a, "play", [], "Walk"))).toEqual({ stars: 0, bonusStars: 0 });
  });
});
