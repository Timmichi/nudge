import type { BubbleStore } from "../../src/modules/today/bubbles.js";

// For tests and scripts that build the app without using bubbles: any call, whichever it is, is a mistake in the test.
// `then` stays undefined, so the store is never taken for a promise.
export const unusedBubbles = new Proxy({} as BubbleStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("bubbles are not used here"))),
});
