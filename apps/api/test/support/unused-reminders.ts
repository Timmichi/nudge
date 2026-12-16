import type { ReminderStore } from "../../src/modules/reminders/store.js";

// For tests and scripts that build the app without using reminders: any call is a mistake in the test.
export const unusedReminders: ReminderStore = {
  make: () => Promise.reject(new Error("reminders are not used here")),
};
