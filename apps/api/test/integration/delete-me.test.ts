import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";

// Deleting your account (spec F1 task 5). Expected answers from plan.md "API": your rows go, then your Supabase
// sign-in; 204 only when both are gone; a failed sign-in delete is 503 and the same token finishes it.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(() => {
  accounts.supabase.failing = false;
  accounts.supabase.meanwhile = null;
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const request = (method: "GET" | "PUT" | "DELETE", authorization: string) =>
  accounts.app.inject({
    method,
    url: "/v1/me",
    headers: { authorization },
    ...(method === "PUT" ? { payload: { timeZone: "Europe/Paris" } } : {}),
  });

describe("deleting your account", () => {
  it("removes your account and your sign-in, then answers 204", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    const res = await request("DELETE", a.authorization);
    expect(res.statusCode).toBe(204);
    expect((await request("GET", a.authorization)).statusCode).toBe(404);
    expect(accounts.supabase.deleted).toContain(a.id);
  });

  it("answers 503 when Supabase fails, and the same sign-in finishes it on Try again", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);

    accounts.supabase.failing = true;
    const first = await request("DELETE", a.authorization);
    expect(first.statusCode).toBe(503);
    expect(first.json()).toEqual({ error: "try_again" });
    expect((await request("GET", a.authorization)).statusCode).toBe(404);

    accounts.supabase.failing = false;
    expect((await request("DELETE", a.authorization)).statusCode).toBe(204);
    expect(accounts.supabase.deleted).toContain(a.id);
  });

  it("is fine for an account that was never made", async () => {
    const a = await accounts.account();
    expect((await request("DELETE", a.authorization)).statusCode).toBe(204);
  });

  it("never touches account A when account B deletes", async () => {
    const a = await accounts.account();
    const b = await accounts.account();
    await request("PUT", a.authorization);
    await request("PUT", b.authorization);

    expect((await request("DELETE", b.authorization)).statusCode).toBe(204);
    expect((await request("GET", a.authorization)).json()).toEqual({ id: a.id, timeZone: "Europe/Paris" });
    expect(accounts.supabase.deleted).not.toContain(a.id);
  });

  it("leaves no account even if the phone makes it again while the sign-in is being deleted", async () => {
    const a = await accounts.account();
    await request("PUT", a.authorization);
    accounts.supabase.meanwhile = () => request("PUT", a.authorization);

    expect((await request("DELETE", a.authorization)).statusCode).toBe(204);
    expect((await request("GET", a.authorization)).statusCode).toBe(404);
  });
});
