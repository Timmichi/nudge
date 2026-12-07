import type { BubbleStore } from "../../src/modules/today/bubbles.js";

// For tests and scripts that build the app without using bubbles: any call is a mistake in the test.
export const unusedBubbles: BubbleStore = {
  forBoards: () => Promise.reject(new Error("bubbles are not used here")),
  hasFriends: () => Promise.reject(new Error("bubbles are not used here")),
  replaceSamples: () => Promise.reject(new Error("bubbles are not used here")),
};
