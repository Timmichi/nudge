// Writes openapi.json from the routes' Zod schemas. With --check, fails if the committed file is stale.
// The Swift client is generated from this file (task 13), so it is the contract between the app and the API.
import { readFile, writeFile } from "node:fs/promises";
import { buildApp } from "../src/app.js";
import type { FriendStore } from "../src/modules/friends/friends.js";
import type { BubbleStore } from "../src/modules/today/bubbles.js";
import type { NoteList } from "../src/modules/notes/list.js";
import type { NoteStore } from "../src/modules/notes/lines.js";
import type { PageStore } from "../src/modules/notes/pages.js";
import type { PageSaver } from "../src/modules/notes/save-page.js";
import type { NoteBin } from "../src/modules/notes/deleted.js";
import type { LineChanger } from "../src/modules/notes/line-change.js";
import type { LineFinder } from "../src/modules/notes/find.js";
import type { CloseFinder } from "../src/modules/notes/find-close.js";
import type { KnowsStore } from "../src/modules/notes/knows.js";
import type { ReminderStore } from "../src/modules/reminders/store.js";
import type { ReminderAnswers } from "../src/modules/reminders/answers.js";
import type { DeviceStore } from "../src/modules/reminders/devices.js";
import type { RegularStore } from "../src/modules/regulars/store.js";
import type { UserStore } from "../src/modules/me/users.js";
import type { NudgeMaker } from "../src/modules/nudges/night.js";
import type { PretendDays } from "../src/modules/nudges/pretend-days.js";
import type { CheckInStore } from "../src/modules/checkin/store.js";
import type { Agent } from "../src/modules/agent/agent.js";

// Building the document never reads accounts or friends, so the stores are never called.
const noUsers: UserStore = {
  find: () => Promise.reject(new Error("not used")),
  saveTimeZone: () => Promise.reject(new Error("not used")),
  saveNotifications: () => Promise.reject(new Error("not used")),
  remove: () => Promise.reject(new Error("not used")),
  saveConsent: () => Promise.reject(new Error("not used")),
};

const noFriends: FriendStore = {
  add: () => Promise.reject(new Error("not used")),
  find: () => Promise.reject(new Error("not used")),
  list: () => Promise.reject(new Error("not used")),
  change: () => Promise.reject(new Error("not used")),
  remove: () => Promise.reject(new Error("not used")),
  restore: () => Promise.reject(new Error("not used")),
  recentlyDeleted: () => Promise.reject(new Error("not used")),
  deleteNow: () => Promise.reject(new Error("not used")),
};

const noBubbles = new Proxy({} as BubbleStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});

const noNotes = new Proxy({} as NoteStore & PageStore & PageSaver & NoteBin & NoteList & LineChanger & LineFinder & CloseFinder & KnowsStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});
const noReminders = new Proxy({} as ReminderStore & ReminderAnswers & DeviceStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});
const noRegulars = new Proxy({} as RegularStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});

const noCheckIns = new Proxy({} as CheckInStore, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});

const noNudges = new Proxy({} as NudgeMaker & PretendDays, {
  get: (_store, key) => (key === "then" ? undefined : () => Promise.reject(new Error("not used"))),
});

const noAgent: Agent = {
  message: () => Promise.reject(new Error("not used")),
  tidy: () => Promise.reject(new Error("not used")),
  saved: () => Promise.reject(new Error("not used")),
};

const file = new URL("../openapi.json", import.meta.url);
// No network is used: building the document never fetches the signing keys.
// With staging's routes, so the sample and nudge routes (staging only; 404 on production) are in the contract the app
// uses.
const app = buildApp({ auth: { supabaseUrl: "https://example.supabase.co", allowTestUsers: false }, users: noUsers, friends: noFriends, bubbles: noBubbles, notes: noNotes, reminders: noReminders, regulars: noRegulars, agent: noAgent, now: () => new Date(), deletion: null, ready: () => Promise.resolve([]), commit: "unknown", stagingRoutes: true, nudges: { maker: noNudges, days: noNudges }, checkIns: noCheckIns });
await app.ready();
const json = JSON.stringify(app.swagger(), null, 2) + "\n";
await app.close();

if (process.argv.includes("--check")) {
  const committed = await readFile(file, "utf8").catch(() => "");
  if (committed !== json) {
    console.error("apps/api/openapi.json is out of date. Run: pnpm --filter @nudge/api openapi");
    process.exit(1);
  }
  console.log("openapi.json is up to date.");
} else {
  await writeFile(file, json);
  console.log("Wrote apps/api/openapi.json");
}
