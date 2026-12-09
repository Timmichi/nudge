import { randomUUID } from "node:crypto";
import type { LightMyRequestResponse } from "fastify";
import type { TestAccounts } from "./accounts.js";

// Helpers for the promise routes' integration tests (specs/005-promises): a signed-up account, its friends, and calls
// made the way the app makes them.
export interface Signed {
  id: string;
  authorization: string;
}

export function promiseHelpers(accounts: () => TestAccounts) {
  const call = (who: Signed, method: "GET" | "POST" | "PUT" | "PATCH" | "DELETE", url: string, payload?: object) =>
    accounts().app.inject({ method, url, headers: { authorization: who.authorization }, ...(payload ? { payload } : {}) });
  return {
    call,
    // A signed-up account in that time zone.
    signedUp: async (timeZone: string): Promise<Signed> => {
      const account = await accounts().account();
      await accounts().app.inject({ method: "PUT", url: "/v1/me", headers: { authorization: account.authorization }, payload: { timeZone } });
      return account;
    },
    friend: async (who: Signed, firstName: string): Promise<string> =>
      (await call(who, "POST", "/v1/friends", { firstName, rhythmDays: 14 })).json<{ id: string }>().id,
    // POST /v1/bubbles with a fresh id unless one is given.
    make: (who: Signed, body: { friendIds: string[]; day: string } & Record<string, unknown>): Promise<LightMyRequestResponse> =>
      call(who, "POST", "/v1/bubbles", { id: randomUUID(), text: "Basketball", countsAs: "meet_up", ...body }),
  };
}
