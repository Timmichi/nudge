import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Any catch-up renews the rhythm (specs/006-nudges "Any catch-up"; nudge-rebuild-spec F5): keeping a bubble with Sam
// closes his open rhythm nudge (not_needed) when the new stretch shows after today,
// starts a "less often" change waiting for it, and the done answer says whose rhythm renewed and asks "Still want to
// do this?" about one in your own words. Undo puts it all back. Expected answers worked out from the spec's rules.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);
const done = (who: Signed, id: string, actionId = randomUUID()) => call(who, "POST", `/v1/bubbles/${id}/done`, { actionId });
const undo = (who: Signed, id: string, changeId: string) => call(who, "POST", `/v1/bubbles/${id}/undo`, { changeId });

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;
let rhythmNudge: string;

// Sam, weekly, added Fri Dec 4: due Fri Dec 11, his rhythm nudge showing from Wed Dec 9 (a quarter early, 2 days).
async function weeklySam(writtenBy: "nudge" | "you"): Promise<void> {
  await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-04T12:00:00")]);
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', '2026-12-09', '2026-12-11', 3, $1) returning id`,
    [writtenBy],
  );
  rhythmNudge = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    rhythmNudge,
    a.id,
    sam,
    `rhythm:${sam}`,
  ]);
}

interface Board {
  days: { bubbles: { id: string; label: string }[] }[];
}
const onToday = async (): Promise<{ id: string; label: string }[]> =>
  (await call(a, "GET", "/v1/today")).json<Board>().days[0]?.bubbles ?? [];
const nudgeState = async (): Promise<string | undefined> =>
  (await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [rhythmNudge])).rows[0]?.state;
const rhythmOf = async (): Promise<{ rhythm_days: number | null; next_rhythm_days: number | null } | undefined> =>
  (await pool.query<{ rhythm_days: number | null; next_rhythm_days: number | null }>(
    "select rhythm_days, next_rhythm_days from friends where id = $1",
    [sam],
  )).rows[0];
const dueOn = async (): Promise<string | undefined> =>
  (await pool.query<{ due: string }>("select due_on::text as due from bubbles where id = $1", [rhythmNudge])).rows[0]?.due;
const promiseWithSam = async (day = "2026-12-10"): Promise<string> =>
  (await make(a, { day, friendIds: [sam] })).json<{ id: string }>().id;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("a catch-up renews the rhythm", () => {
  // Break: keeping a promise with Sam leaving his rhythm nudge on Today, the done answer not naming his renewal or
  // giving the wrong next due day (today + 7 = Thu Dec 17), or "Still want to do this?" missing your own words.
  it("floats Sam's rhythm nudge off when a promise with him is kept, and asks about your own words", async () => {
    await weeklySam("you");
    const basketball = await promiseWithSam();
    const kept = await done(a, basketball);
    expect(kept.json()).toMatchObject({
      rhythmRenewed: [{ friendId: sam, shortName: "Sam", nextDueOn: "2026-12-17" }],
      stillWant: { bubbleId: rhythmNudge, text: "Send that playlist" },
    });
    expect(await nudgeState()).toBe("not_needed");
    expect((await onToday()).map((b) => b.id)).not.toContain(rhythmNudge);
  });

  // Break: Undo leaving the rhythm nudge closed, or a resend answering without the renewal.
  it("brings it back with Undo, and answers a resend the same", async () => {
    await weeklySam("nudge");
    const basketball = await promiseWithSam();
    const actionId = randomUUID();
    const kept = await done(a, basketball, actionId);
    // Nudge's own words just go: no "Still want to do this?".
    expect(kept.json()).toMatchObject({ rhythmRenewed: [{ friendId: sam }], stillWant: null });
    expect((await done(a, basketball, actionId)).json()).toEqual(kept.json());
    await undo(a, basketball, kept.json<{ changeId: string }>().changeId);
    // Open again and due Fri, as before the keep.
    expect([await nudgeState(), await dueOn()]).toEqual(["open", "2026-12-11"]);
  });

  // Spec: doing the rhythm nudge itself closes it as done, so nothing else floats off. Break: it named as renewed by
  // another catch-up (a second pill after its own done pill).
  it("closes the rhythm nudge as done when it's the one done", async () => {
    await weeklySam("nudge");
    expect((await done(a, rhythmNudge)).json()).toMatchObject({ rhythmRenewed: [], stillWant: null });
    expect(await nudgeState()).toBe("done");
  });

  // Spec 5a: "less often waits in next_rhythm_days until the next catch-up". Break: the waiting change not starting,
  // or Undo not putting it back to wait.
  it("starts a less-often rhythm waiting for the catch-up, and Undo puts it back", async () => {
    await weeklySam("nudge");
    await pool.query("update friends set next_rhythm_days = 30 where id = $1", [sam]);
    const basketball = await promiseWithSam();
    const kept = await done(a, basketball);
    // Monthly from today: Sat Jan 9.
    expect(kept.json()).toMatchObject({ rhythmRenewed: [{ nextDueOn: "2027-01-09" }] });
    expect(await rhythmOf()).toEqual({ rhythm_days: 30, next_rhythm_days: null });
    await undo(a, basketball, kept.json<{ changeId: string }>().changeId);
    expect(await rhythmOf()).toEqual({ rhythm_days: 7, next_rhythm_days: 30 });
  });

  // Review of #223: Undo never erases a later catch-up (undo.ts recatchUp). Break: undoing the first of two keeps
  // reopening the nudge and putting the waiting monthly rhythm back while the second still stands.
  it("keeps the renewal when a later catch-up still stands", async () => {
    await weeklySam("nudge");
    await pool.query("update friends set next_rhythm_days = 30 where id = $1", [sam]);
    const basketball = await promiseWithSam();
    const first = await done(a, basketball);
    await done(a, await promiseWithSam());
    await undo(a, basketball, first.json<{ changeId: string }>().changeId);
    expect(await nudgeState()).toBe("not_needed");
    expect(await rhythmOf()).toEqual({ rhythm_days: 30, next_rhythm_days: null });
  });

  // CodeRabbit on #223: a promise made from the rhythm nudge keeps its nudge key, but is a promise, not the nudge.
  // Dinner from it on Fri; Basketball today kept. Break: the dinner closed as not_needed (gone from Today).
  it("leaves a promise made from the rhythm nudge open", async () => {
    await weeklySam("nudge");
    await call(a, "POST", `/v1/bubbles/${rhythmNudge}/promise`, { day: "2026-12-11" });
    await done(a, await promiseWithSam());
    expect(await nudgeState()).toBe("open");
  });
});
