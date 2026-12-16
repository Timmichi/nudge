import type { CheckInStore } from "../../src/modules/checkin/store.js";

// For tests that build the app without using the check-in or Today: any call is a mistake in the test. `then` stays
// undefined, so the store is never taken for a promise.
export const unusedCheckIns = new Proxy({} as CheckInStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("the check-in is not used here"))),
});
