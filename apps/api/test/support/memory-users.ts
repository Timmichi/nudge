import { CONSENT_VERSION, DEFAULT_NOTIFICATIONS, SEARCH_CONSENT_VERSION, type Account, type UserStore } from "../../src/modules/me/users.js";

// An account store in memory, for unit tests that build the app without a database. Integration tests use the
// real one (createUserStore) against the _test database. A seed without daysAhead has none, as in production.
export function memoryUsers(seed: { id: string; timeZone: string; daysAhead?: number }[] = []): UserStore {
  const fresh = { hopes: [], daysAhead: 0, agentConsent: false, searchConsent: false, agentPausedUntil: null, notifications: DEFAULT_NOTIFICATIONS, hiddenKinds: ["pray_for_them" as const] };
  const rows = new Map<string, Account>(seed.map((account) => [account.id, { ...fresh, ...account }]));
  return {
    find: (id) => Promise.resolve(rows.get(id) ?? null),
    saveTimeZone: (id, timeZone, _now, hopes) => {
      const old = rows.get(id);
      const account = { ...fresh, ...old, id, timeZone, hopes: hopes ?? old?.hopes ?? [] };
      rows.set(id, account);
      return Promise.resolve(account);
    },
    saveSettings: (id, { notifications = {}, hiddenKinds }) => {
      const account = rows.get(id);
      if (account === undefined) return Promise.resolve(null);
      const given = Object.fromEntries(Object.entries(notifications).filter(([, value]) => value !== undefined));
      const changed = { ...account, notifications: { ...account.notifications, ...given }, hiddenKinds: hiddenKinds ?? account.hiddenKinds };
      rows.set(id, changed);
      return Promise.resolve(changed);
    },
    remove: (id) => {
      rows.delete(id);
      return Promise.resolve();
    },
    saveConsent: (id, allowed) => {
      const account = rows.get(id);
      const covers = (version: number) => allowed !== null && allowed >= version;
      if (account !== undefined) rows.set(id, { ...account, agentConsent: covers(CONSENT_VERSION), searchConsent: covers(SEARCH_CONSENT_VERSION) });
      return Promise.resolve(account !== undefined);
    },
  };
}
