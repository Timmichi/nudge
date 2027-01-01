import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Settings › Notifications on a new account (specs/012-reminders, spec 9 and 10): the review at 8 PM, the still-open
// one at 6 PM, and the check-in warning, all on.
const notifications = { reviewOn: true, reviewAt: "20:00", stillOpenOn: true, stillOpenAt: "18:00", checkInWarningOn: true };

// Deleting your account (spec F1 flow 4, task 5). Expected answers from plan.md "API": you confirm with Apple; the code
// must be from your own Apple account; then your rows go, then your Supabase sign-in, then Nudge is removed from your
// Apple ID; 204 only when the rows and sign-in are gone; a failed sign-in delete is 503 and Try again finishes it.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(() => {
  accounts.supabase.failing = false;
  accounts.supabase.meanwhile = null;
  accounts.apple.unreachable = false;
  accounts.apple.revokeFails = false;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const request = (method: "GET" | "PUT", authorization: string) =>
  accounts.app.inject({
    method,
    url: "/v1/me",
    headers: { authorization },
    ...(method === "PUT" ? { payload: { timeZone: "Europe/Paris" } } : {}),
  });

type Account = Awaited<ReturnType<TestAccounts["account"]>>;

// DELETE /v1/me with a fresh code from confirming with Apple, as the phone sends it; or with the code given.
const remove = (account: Account, code: string | null = accounts.apple.code(account.appleUserId)) =>
  accounts.app.inject({
    method: "DELETE",
    url: "/v1/me",
    headers: { authorization: account.authorization },
    ...(code === null ? {} : { payload: { appleAuthorizationCode: code } }),
  });

describe("deleting your account", () => {
  it("removes your account and your sign-in, then answers 204", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    const res = await remove(a);
    expect(res.statusCode).toBe(204);
    expect((await request("GET", a.authorization)).statusCode).toBe(404);
    expect(accounts.supabase.deleted).toContain(a.id);
  });

  it("answers 503 when Supabase fails, and the same sign-in finishes it on Try again", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    accounts.supabase.failing = true;
    const first = await remove(a);
    expect(first.statusCode).toBe(503);
    expect(first.json()).toEqual({ error: "try_again" });
    expect((await request("GET", a.authorization)).statusCode).toBe(404);

    accounts.supabase.failing = false;
    expect((await remove(a)).statusCode).toBe(204);
    expect(accounts.supabase.deleted).toContain(a.id);
  });

  it("is fine for an account that was never made", async () => {
    const a = await accounts.account();
    expect((await remove(a)).statusCode).toBe(204);
  });

  it("never touches account A when account B deletes", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await request("PUT", a.authorization);
    await request("PUT", b.authorization);

    expect((await remove(b)).statusCode).toBe(204);
    expect((await request("GET", a.authorization)).json()).toEqual({ id: a.id, timeZone: "Europe/Paris", hopes: [], agentConsent: false, searchConsent: false, notifications, hiddenKinds: ["pray_for_them"] });
    expect(accounts.supabase.deleted).not.toContain(a.id);
  });

  it("leaves no account even if the phone makes it again while the sign-in is being deleted", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    accounts.supabase.meanwhile = () => request("PUT", a.authorization);

    expect((await remove(a)).statusCode).toBe(204);
    expect((await request("GET", a.authorization)).statusCode).toBe(404);
  });

  // Break: revoking only on the 204 path loses it for good when Supabase deletes the sign-in but its answer is lost.
  it("removes Nudge from your Apple ID even when Supabase's delete then fails", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    accounts.supabase.failing = true;

    expect((await remove(a)).statusCode).toBe(503);
    expect(accounts.apple.revoked).toContain(`refresh-${a.appleUserId}`);
  });

  // Break: skipping Apple when the sign-in is already gone leaves the grant from confirming again in the Apple ID.
  it("finishes with 204 when an earlier 204 was lost, and takes the new Apple grant back out", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    expect((await remove(a)).statusCode).toBe(204);

    expect((await remove(a)).statusCode).toBe(204);
    expect(accounts.apple.revoked.filter((token) => token === `refresh-${a.appleUserId}`)).toHaveLength(2);
  });

  // Break: only logging a failed revoke means nobody hears that Nudge is still in someone's Apple ID.
  it("still deletes when Apple fails the revoke, and reports it to Sentry", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    accounts.apple.revokeFails = true;

    expect((await remove(a)).statusCode).toBe(204);
    expect((await request("GET", a.authorization)).statusCode).toBe(404);
    expect(accounts.reported).toContainEqual(["Apple didn't revoke a deleted account's Sign in with Apple", "Apple answered 500"]);
  });

  it("removes Nudge from your Apple ID once your account is gone", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    expect((await remove(a)).statusCode).toBe(204);
    expect(accounts.apple.revoked).toContain(`refresh-${a.appleUserId}`);
  });
});

// Break for each: deleting without the Apple step, with a stale code, or with someone else's Apple confirmation.
describe("deleting needs you to confirm with your own Apple ID", () => {
  it("answers 400 apple_code_needed without a code, and deletes nothing", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    const res = await remove(a, null);
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "apple_code_needed" });
    expect((await request("GET", a.authorization)).statusCode).toBe(200);
    expect(accounts.supabase.deleted).not.toContain(a.id);
  });

  it("answers 400 apple_code_refused for a code Apple refuses (already used, or expired), and deletes nothing", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    const res = await remove(a, "code-that-apple-never-gave");
    expect(res.statusCode).toBe(400);
    expect(res.json()).toEqual({ error: "apple_code_refused" });
    expect((await request("GET", a.authorization)).statusCode).toBe(200);
  });

  it("answers 403 not_you for a code from a different Apple ID, and deletes nothing", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await request("PUT", a.authorization);

    const res = await remove(a, accounts.apple.code(b.appleUserId));
    expect(res.statusCode).toBe(403);
    expect(res.json()).toEqual({ error: "not_you" });
    expect((await request("GET", a.authorization)).statusCode).toBe(200);
    expect(accounts.supabase.deleted).not.toContain(a.id);
    // Redeeming B's code put Nudge in B's Apple ID; it's taken back out.
    expect(accounts.apple.revoked).toContain(`refresh-${b.appleUserId}`);
  });

  it("answers 503 when Apple can't be reached, and deletes nothing", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    accounts.apple.unreachable = true;

    expect((await remove(a)).statusCode).toBe(503);
    expect((await request("GET", a.authorization)).statusCode).toBe(200);
  });
});

