import type { FriendStore } from "../../src/modules/friends/friends.js";

// For tests and scripts that build the app without using friends: any call is a mistake in the test.
export const unusedFriends: FriendStore = {
  add: () => Promise.reject(new Error("friends are not used here")),
  find: () => Promise.reject(new Error("friends are not used here")),
  list: () => Promise.reject(new Error("friends are not used here")),
  change: () => Promise.reject(new Error("friends are not used here")),
  remove: () => Promise.reject(new Error("friends are not used here")),
  restore: () => Promise.reject(new Error("friends are not used here")),
  recentlyDeleted: () => Promise.reject(new Error("friends are not used here")),
  deleteNow: () => Promise.reject(new Error("friends are not used here")),
};
