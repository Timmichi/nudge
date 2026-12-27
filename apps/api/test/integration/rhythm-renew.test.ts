import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Any catch-up renews the rhythm (specs/006-nudges "Any catch-up"; nudge-rebuild-spec F5): keeping a bubble with Sam,
// "We caught up" or "Sam cancelled" closes his open rhythm nudge (not_needed) when the new stretch shows after today,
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

// Sam, weekly, added Fri Dec 4: due Fri Dec 11, his rhythm nudge showing from Wed Dec 9 (a quarter early, 2 days),
// on today's board, Thu Dec 10 (unanswered Wednesday, the check-in moved it here: F7).
async function weeklySam(writtenBy: "nudge" | "you"): Promise<void> {
  await pool.query("update friends set rhythm_days = 7, created_at = $2 where id = $1", [sam, la("2026-12-04T12:00:00")]);
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'text', '2026-12-10', '2026-12-11', 3, $1) returning id`,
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
  // specs/008-stars-streak: promising his nudge leaves a fresh "Catch up with Sam", in Nudge's words. Break: keeping a
  // promise you wrote yourself asking "Still want to do this?" about it, or leaving the fresh one on Today.
  it("asks nothing after a promise made from the nudge in your own words is kept", async () => {
    await weeklySam("you");
    expect((await call(a, "POST", `/v1/bubbles/${rhythmNudge}/promise`, { day: "2026-12-10" })).statusCode).toBe(200);
    const kept = await done(a, rhythmNudge);
    expect(kept.json()).toMatchObject({ rhythmRenewed: [{ friendId: sam }], stillWant: null });
    const left = await pool.query("select 1 from bubble_members where user_id = $1 and nudge_key = $2 and state = 'open'", [a.id, `rhythm:${sam}`]);
    expect(left.rows).toEqual([]);
  });

  // Break: keeping a promise with Sam leaving his rhythm nudge on Today, the done answer not naming his renewal or
  // giving the wrong next due day (today + 7 = Thu Dec 17), or "Still want to do this?" missing your own words.
  it("floats Sam's rhythm nudge off when a promise with him is kept, and asks about your own words", async () => {
    await weeklySam("you");
    const basketball = await promiseWithSam();
    const kept = await done(a, basketball);
    expect(kept.json()).toMatchObject({
      rhythmRenewed: [{ friendId: sam, shortName: "Sam", nextDueOn: "2026-12-17" }],
      stillWant: { bubbleId: rhythmNudge, friendId: sam, text: "Send that playlist" },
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

  // Review of #231: a rhythm changed after the keep is a later change, so Undo is too late (as after an edit) and
  // nothing is half put back. Keeping basketball renews Sam weekly; within Undo's 10 seconds the rhythm sheet makes
  // him daily. Break: Undo putting weekly back over the daily you just chose, or undoing the catch-up but leaving his
  // due day and nudge as the catch-up made them.
  it("is too late once the rhythm has been changed since", async () => {
    await weeklySam("nudge");
    const basketball = await promiseWithSam();
    const kept = await done(a, basketball);
    const changed = await call(a, "PATCH", `/v1/friends/${sam}`, { rhythm: { days: 1 } });
    expect(changed.statusCode).toBe(200);
    const after = await rhythmOf();
    expect((await undo(a, basketball, kept.json<{ changeId: string }>().changeId)).json()).toEqual({ error: "too_late" });
    expect([await rhythmOf(), await nudgeState()]).toEqual([after, "not_needed"]);
    const stillKept = await pool.query<{ state: string }>("select state from bubble_members where bubble_id = $1", [basketball]);
    expect(stillKept.rows.map((r) => r.state)).toEqual(["done"]);
  });

  // Review of #258: a later catch-up with Sam rewriting his rhythm isn't a rhythm-sheet change, so Undo of an earlier,
  // backdated one still works. Sam every 2 weeks, last caught up Tue Dec 8; the sheet makes him weekly (due Tue Dec
  // 15); "We caught up" backdated to Mon Dec 7 moves nothing; basketball kept today restarts his clock. Break: Undo of
  // the Dec 7 catch-up answering too_late because basketball rewrote the due day it compares.
  it("still undoes an earlier catch-up when a later one renewed the rhythm since", async () => {
    await weeklySam("nudge");
    await pool.query("update friends set rhythm_days = 14, last_caught_up_on = '2026-12-08' where id = $1", [sam]);
    expect((await call(a, "PATCH", `/v1/friends/${sam}`, { rhythm: { days: 7 } })).statusCode).toBe(200);
    const id = randomUUID();
    const earlier = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id, countsAs: "call", day: "2026-12-07" });
    expect(earlier.statusCode).toBe(201);
    expect((await done(a, await promiseWithSam())).statusCode).toBe(200);
    const undone = await call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: earlier.json<{ changeId: string }>().changeId });
    expect(undone.statusCode).toBe(200);
  });

  // CodeRabbit on #258: a backdated catch-up is still too late to undo once you changed the rhythm, whatever later
  // catch-up the dates show. Sam last caught up Tue Dec 8; "We caught up" backdated to Mon Dec 7, then the sheet makes
  // him daily. Break: Undo going through because Dec 8 is later than Dec 7.
  it("is too late for a backdated catch-up once the rhythm has been changed since", async () => {
    await weeklySam("nudge");
    await pool.query("update friends set last_caught_up_on = '2026-12-08' where id = $1", [sam]);
    const id = randomUUID();
    const earlier = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id, countsAs: "call", day: "2026-12-07" });
    expect(earlier.statusCode).toBe(201);
    expect((await call(a, "PATCH", `/v1/friends/${sam}`, { rhythm: { days: 1 } })).statusCode).toBe(200);
    const undone = await call(a, "POST", `/v1/bubbles/${id}/undo`, { changeId: earlier.json<{ changeId: string }>().changeId });
    expect(undone.json()).toEqual({ error: "too_late" });
  });

  // Review of #223: Undo never erases a later catch-up (undo.ts recatchUp). Break: undoing the first of two keeps
  // reopening the nudge and putting the waiting monthly rhythm back while the second still stands.
  it("keeps the renewal when a later catch-up still stands", async () => {
    await weeklySam("nudge");
    await pool.query("update friends set next_rhythm_days = 30 where id = $1", [sam]);
    const basketball = await promiseWithSam();
    const first = await done(a, basketball);
    accounts.clock.now = la("2026-12-10T10:00:02");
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

  // Break: "We caught up" not renewing the rhythm or not saying so (your own words: "Still want to do this?"), or
  // its Undo not bringing the nudge back.
  it("floats it off for We caught up, and back with its Undo", async () => {
    await weeklySam("you");
    const id = randomUUID();
    const caught = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id, countsAs: "call" });
    expect(caught.statusCode).toBe(201);
    expect(caught.json()).toMatchObject({ rhythmRenewed: [{ friendId: sam }], stillWant: { bubbleId: rhythmNudge } });
    expect(await nudgeState()).toBe("not_needed");
    await undo(a, id, caught.json<{ changeId: string }>().changeId);
    expect(await nudgeState()).toBe("open");
    // Review of #228: sent again (a retry), the undone catch-up renews nothing. Break: "Rhythm with Sam renewed" and
    // "Still want to…?" again, for a catch-up that no longer exists.
    const again = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id, countsAs: "call" });
    expect(again.json()).toMatchObject({ rhythmRenewed: [], stillWant: null });
  });

  // Spec: "A backdated one that moves the clock less re-dates the open nudge instead". Sam added Nov 20, every 3 days:
  // due Nov 23. Caught up Sat Dec 5: due Tue Dec 8, so he's still late, by 2 days. Break: closing it, or leaving it 17
  // days late.
  const everyThreeDays = async () => {
    await pool.query("update friends set rhythm_days = 3, created_at = $2 where id = $1", [sam, la("2026-11-20T12:00:00")]);
    await pool.query("update bubbles set day = '2026-11-23', due_on = '2026-11-23' where id = $1", [rhythmNudge]);
  };
  it("re-dates it for a backdated catch-up that leaves him late", async () => {
    await weeklySam("nudge");
    await everyThreeDays();
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call", day: "2026-12-05" });
    expect(await nudgeState()).toBe("open");
    expect((await onToday()).find((b) => b.id === rhythmNudge)?.label).toBe("Rhythm · 2 days late");
  });

  // Review of #223: Undo puts back only what the catch-up left. Break: Undo of a backdated catch-up reopening the
  // rhythm nudge you've since done.
  it("leaves a nudge answered since alone on Undo", async () => {
    await weeklySam("nudge");
    await everyThreeDays();
    const id = randomUUID();
    const caught = await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id, countsAs: "call", day: "2026-12-05" });
    expect((await done(a, rhythmNudge)).statusCode).toBe(200);
    const undone = await undo(a, id, caught.json<{ changeId: string }>().changeId);
    expect([undone.statusCode, await nudgeState()]).toEqual([200, "done"]);
  });

  // Spec "Any catch-up": one dated before the clock's start moves nothing, but still starts a waiting monthly rhythm,
  // closing the nudge if he's then due after today. Sam every 3 days, back from a break on Sat Dec 5 (due Tue Dec 8);
  // caught up Fri Dec 4: now monthly from Dec 5, due Mon Jan 4. Break: the nudge left on Today, late, for a month.
  it("closes the nudge when a catch-up before the clock's start pushes the due day out of view", async () => {
    await weeklySam("nudge");
    await pool.query(
      "update friends set rhythm_days = 3, next_rhythm_days = 30, break_started_on = '2026-11-25', break_until = '2026-12-05' where id = $1",
      [sam],
    );
    await pool.query("update bubbles set day = '2026-12-08', due_on = '2026-12-08' where id = $1", [rhythmNudge]);
    await call(a, "POST", `/v1/friends/${sam}/caught-up`, { id: randomUUID(), countsAs: "call", day: "2026-12-04" });
    expect(await nudgeState()).toBe("not_needed");
  });

  // Spec: "Sam cancelled" on a promise renews the rhythm as if caught up, once in a row. Break: it not renewing.
  it("floats it off when Sam cancels on today's promise", async () => {
    await weeklySam("nudge");
    const dinner = await promiseWithSam();
    const cancelled = await call(a, "POST", `/v1/bubbles/${dinner}/friend-cancelled`, { friendId: sam });
    expect(cancelled.statusCode).toBe(200);
    expect(await nudgeState()).toBe("not_needed");
  });
});
