import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Undo of a one-tap promise (specs/011-one-tap-promise, S1; Tim OK'd 2026-12-15): POST /v1/bubbles/:id/promise
// answers a changeId, and POST /v1/bubbles/:id/undo with it gives back the same nudge (id, words, rerolls left, due
// day), within about 10 s, unless the promise was edited (even back) or a catch-up with its friend came since. The
// database and the routes are real.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call: request, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Thursday 10 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let sam: string;
let tap: string;

// Sam's rhythm nudge from Nudge, shown today, due Saturday, with 3 rerolls left.
async function nudge(): Promise<string> {
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, details, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Send that playlist', 'The road trip one.', 'text', '2026-12-10', '2026-12-12', 3, 'nudge')
     returning id`,
  );
  const id = made.rows[0]?.id ?? "";
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, state) values ($1, $2, $3, 'open')", [id, a.id, sam]);
  return id;
}
const saved = async (id: string) =>
  (
    await pool.query<Record<string, unknown> & { kind: string }>(
      `select b.kind, b.text, b.details, b.counts_as, b.promised_counts_as, b.day::text, b.first_day::text,
              b.due_on::text, b.rerolls_left, b.time::text, p.promised_on::text
       from bubbles b join bubble_members p on p.bubble_id = b.id where b.id = $1`,
      [id],
    )
  ).rows[0];
const promise = (id: string, body: object = {}) => request(a, "POST", `/v1/bubbles/${id}/promise`, { day: "2026-12-11", ...body });
const undo = (id: string, changeId: string) => request(a, "POST", `/v1/bubbles/${id}/undo`, { changeId });
const later = (seconds: number) => {
  accounts.clock.now = new Date((accounts.clock.now ?? new Date()).getTime() + seconds * 1000);
};

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-10T10:00:00");
  a = await signedUp("America/Los_Angeles");
  sam = await friend(a, "Sam");
  tap = randomUUID();
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("Undo a one-tap promise", () => {
  // Break: no changeId (nothing to undo), or Undo leaving a promise, a new bubble, or the nudge without its rerolls,
  // due day or first words.
  it("gives back the same nudge", async () => {
    const id = await nudge();
    const before = await saved(id);
    const promised = await promise(id, { actionId: tap });
    expect([promised.statusCode, promised.json()]).toMatchObject([200, { id, kind: "promise", day: "2026-12-11" }]);
    const { changeId } = promised.json<{ changeId: string }>();
    expect(typeof changeId).toBe("string");
    later(5);
    const undone = await undo(id, changeId);
    expect([undone.statusCode, undone.json()]).toMatchObject([200, { id, kind: "nudge", text: "Send that playlist" }]);
    expect(await saved(id)).toEqual(before);
  });

  // Break: a resent tap promising twice, or answering no changeId so its Undo is lost; after Undo, a late resend
  // promising it again.
  it("answers a resent tap with the same change, and after Undo with the nudge", async () => {
    const id = await nudge();
    const first = (await promise(id, { actionId: tap })).json<{ changeId: string }>();
    const again = await promise(id, { actionId: tap });
    expect([again.statusCode, again.json()]).toMatchObject([200, { kind: "promise", changeId: first.changeId }]);
    expect((await undo(id, first.changeId)).statusCode).toBe(200);
    const late = await promise(id, { actionId: tap });
    expect(late.statusCode).toBe(200);
    expect(late.json()).toMatchObject({ kind: "nudge" });
    expect(late.json()).not.toHaveProperty("changeId");
    // The same Undo resent answers the nudge again.
    expect([(await undo(id, first.changeId)).statusCode, (await saved(id))?.kind]).toEqual([200, "nudge"]);
  });

  // Installed apps send no actionId. Break: their promise refused (the change row needs one), or no Undo for a resend.
  it("works without an actionId, and a resend finds the same change", async () => {
    const id = await nudge();
    const first = await promise(id);
    expect(first.json()).toMatchObject({ kind: "promise", changeId: expect.any(String) as unknown });
    expect((await promise(id)).json()).toMatchObject({ changeId: first.json<{ changeId: string }>().changeId });
  });

  // Break: a promise made before S1 (no change row) answering a changeId Undo can't use, or failing.
  it("answers a promise with no change row as it is, with no changeId", async () => {
    const id = await nudge();
    await pool.query("update bubbles set kind = 'promise', due_on = null, rerolls_left = null, first_day = day, promised_counts_as = counts_as where id = $1", [id]);
    const answer = await promise(id);
    expect(answer.statusCode).toBe(200);
    expect(answer.json()).not.toHaveProperty("changeId");
  });

  // Break: Undo after the 10 s, putting back a nudge the person has moved on from.
  it("is too late after about 10 seconds", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id)).json<{ changeId: string }>();
    later(11);
    expect([(await undo(id, changeId)).statusCode, (await saved(id))?.kind]).toEqual([409, "promise"]);
  });

  // A time added, then taken off again, leaves it looking the same. Break: Undo throwing away an edit.
  it("is too late after an edit, even one changed back", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id)).json<{ changeId: string }>();
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { time: "18:00" })).statusCode).toBe(200);
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { remove: ["time"] })).statusCode).toBe(200);
    expect([(await undo(id, changeId)).statusCode, (await saved(id))?.kind]).toEqual([409, "promise"]);
  });

  // Who's on it changed and changed back writes no change row. Break: Undo missing that edit.
  it("is too late after a friend was added and taken off again", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id)).json<{ changeId: string }>();
    const leo = await friend(a, "Leo");
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { friendIds: [sam, leo] })).statusCode).toBe(200);
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { friendIds: [sam] })).statusCode).toBe(200);
    expect((await undo(id, changeId)).statusCode).toBe(409);
  });

  // Sending the same friends again changes nothing (/code-review on #393). Break: Undo refused after a save that
  // left who's on it as it was.
  it("still undoes after a save with the same friends", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id)).json<{ changeId: string }>();
    expect((await request(a, "PATCH", `/v1/bubbles/${id}`, { friendIds: [sam] })).statusCode).toBe(200);
    expect([(await undo(id, changeId)).statusCode, (await saved(id))?.kind]).toEqual([200, "nudge"]);
  });

  // Tap A undone, then tap B promises it again; A's late resend isn't B's promise (/code-review on #393). Break: A's
  // changeId answered, whose Undo says undone while B's promise stands.
  it("answers an undone tap's resend with no changeId once another tap promised it again", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id, { actionId: tap })).json<{ changeId: string }>();
    expect((await undo(id, changeId)).statusCode).toBe(200);
    expect((await promise(id, { actionId: randomUUID() })).json()).toMatchObject({ kind: "promise" });
    const resent = await promise(id, { actionId: tap });
    expect([resent.statusCode, resent.json<{ kind: string }>().kind]).toEqual([200, "promise"]);
    expect(resent.json<{ changeId?: string }>().changeId).toBeUndefined();
  });

  // A catch-up with Sam since renewed the rhythm. Break: Undo bringing back a rhythm nudge that's no longer due.
  it("is too late after a catch-up with its friend", async () => {
    const id = await nudge();
    const { changeId } = (await promise(id)).json<{ changeId: string }>();
    const caught = await request(a, "POST", `/v1/friends/${sam}/caught-up`, {
      id: randomUUID(),
      countsAs: "call",
    });
    expect(caught.statusCode).toBe(201);
    expect([(await undo(id, changeId)).statusCode, (await saved(id))?.kind]).toEqual([409, "promise"]);
  });
});
