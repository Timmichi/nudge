import type { ReminderAnswers } from "../../src/modules/reminders/answers.js";
import type { DeviceStore } from "../../src/modules/reminders/devices.js";
import type { ReminderStore } from "../../src/modules/reminders/store.js";

// For tests and scripts that build the app without using reminders: any call is a mistake in the test.
const unused = () => Promise.reject(new Error("reminders are not used here"));
export const unusedReminders: ReminderStore & ReminderAnswers & DeviceStore = {
  tray: unused,
  trayAhead: unused,
  comingUp: unused,
  make: unused,
  change: unused,
  remove: unused,
  restore: unused,
  deleteNow: unused,
  recentlyDeleted: unused,
  done: unused,
  notDone: unused,
  newDay: unused,
  undo: unused,
  saveDevice: unused,
};
