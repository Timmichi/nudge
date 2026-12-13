import type { Account, UserStore } from "../../src/modules/me/users.js";

// An account store in memory, for unit tests that build the app without a database. Integration tests use the
// real one (createUserStore) against the _test database. A seed without daysAhead has none, as in production.
export function memoryUsers(seed: (Omit<Account, "daysAhead"> & { daysAhead?: number })[] = []): UserStore {
  const rows = new Map(seed.map((account) => [account.id, { daysAhead: 0, ...account }]));
  return {
    find: (id) => Promise.resolve(rows.get(id) ?? null),
    saveTimeZone: (id, timeZone) => {
      const account = { id, timeZone, daysAhead: rows.get(id)?.daysAhead ?? 0 };
      rows.set(id, account);
      return Promise.resolve(account);
    },
    remove: (id) => {
      rows.delete(id);
      return Promise.resolve();
    },
  };
}
