import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type {
  Apns,
  Environment,
  Note,
  Sent,
} from "../../src/modules/reminders/apns.js";
import { sendPings } from "../../src/modules/reminders/pings.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The each-minute job that sends reminders' pings (specs/012-reminders, plan.md "API"; tasks S6), on the real database
// with a fake APNs and a fake clock. Mon Dec 14 2026, 10 AM in New York (15:00 UTC).
const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL,
  max: 4,
});
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

// Apple, faked: what it was sent, and what it answers by token (sent unless told).
interface Pushed {
  token: string;
  note: Note;
  collapseId: string;
}
let pushed: Pushed[] = [];
const answers = new Map<string, Sent>();
const fake: Apns = {
  async send(
    device: { token: string; environment: Environment },
    note: Note,
    collapseId: string,
  ) {
    // A moment's wait, as a real request has, so two runs at once overlap.
    await new Promise((resolve) => setTimeout(resolve, 20));
    pushed.push({ token: device.token, note, collapseId });
    return answers.get(device.token) ?? { status: "sent" };
  },
  close() {},
};
beforeEach(async () => {
  accounts.clock.now = new Date("2026-12-14T15:00:00Z");
  // Every test starts with no ping waiting from another test's account, all of whose pings were due on the same day.
  await pool.query(
    "update reminder_pings set sent_at = coalesce(sent_at, now())",
  );
  pushed = [];
  answers.clear();
});

const at = (iso: string) => new Date(iso);
const run = (now: Date) => sendPings(pool, fake, now);
let tokens = 0;
const phone = async (who: Signed): Promise<string> => {
  tokens += 1;
  const token = tokens.toString(16).padStart(64, "0");
  expect(
    (await call(who, "POST", "/v1/devices", { token, environment: "sandbox" }))
      .statusCode,
  ).toBe(204);
  return token;
};
const remind = async (
  who: Signed,
  body: Record<string, unknown>,
): Promise<{ id: string }> => {
  const made = await call(who, "POST", "/v1/reminders", {
    actionId: randomUUID(),
    what: "Pick up Sam's jersey",
    ...body,
  });
  expect(made.statusCode).toBe(201);
  return made.json<{ id: string }>();
};
const sentOf = async (id: string) =>
  (
    await pool.query<{ sent: boolean }>(
      "select sent_at is not null as sent from reminder_pings where reminder_id = $1",
      [id],
    )
  ).rows;

describe("sending pings", () => {
  // Spec 3: at its time your phone shows it, once (acceptance: "Each ping arrives once, at its time in your current
  // time zone"). 11 AM in New York is 16:00 UTC. Break: the moment read in UTC (sent at 11:00 UTC, 6 AM there), sent
  // before its time, or not marked (sent every minute).
  it("sends a due ping once, at its time where you are", async () => {
    const a = await signedUp("America/New_York");
    const token = await phone(a);
    const jersey = await remind(a, {
      pings: [{ day: "2026-12-14", time: "11:00" }],
    });
    expect((await run(at("2026-12-14T15:59:30Z"))).sent).toBe(0);
    expect(await run(at("2026-12-14T16:00:20Z"))).toEqual({
      sent: 1,
      failed: [],
    });
    await run(at("2026-12-14T16:01:20Z"));
    await run(at("2026-12-14T16:10:20Z"));
    expect(pushed.map((p) => [p.token, p.note])).toEqual([
      [token, { title: "Pick up Sam's jersey", body: "", open: "tray" }],
    ]);
    expect(await sentOf(jersey.id)).toEqual([{ sent: true }]);
  });

  // Plan.md: at least once. The server stops after Apple took it and before it's marked: 5 minutes on it's sent again
  // with the same collapse-id, so the phone replaces the first. Break: a claimed ping never tried again (lost), tried
  // again at once (two runs fighting), or with a new collapse-id (shown twice).
  it("sends again after a crash between send and mark, with the same collapse-id", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    await remind(a, { pings: [{ day: "2026-12-14", time: "11:00" }] });
    const crashing: Apns = {
      ...fake,
      send: async (...args) => {
        await fake.send(...args);
        throw new Error("the server stopped");
      },
    };
    await expect(
      sendPings(pool, crashing, at("2026-12-14T16:00:20Z")),
    ).rejects.toThrow("the server stopped");
    expect((await run(at("2026-12-14T16:04:20Z"))).sent).toBe(0);
    expect((await run(at("2026-12-14T16:05:20Z"))).sent).toBe(1);
    expect(pushed.map((p) => p.collapseId)).toEqual([
      pushed[0]?.collapseId,
      pushed[0]?.collapseId,
    ]);
  });

  // Acceptance: one notification per ping. Two runs at the same moment (a slow one and the next) take it once. Break:
  // a claimed ping taken again before its 5 minutes are up.
  it("sends once when two runs go at once", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    await remind(a, { pings: [{ day: "2026-12-14", time: "11:00" }] });
    const [first, second] = await Promise.all([
      run(at("2026-12-14T16:00:20Z")),
      run(at("2026-12-14T16:00:20Z")),
    ]);
    expect([first.sent + second.sent, pushed.length]).toEqual([1, 1]);
  });

  // Spec 4 (from /code-review): un-ticked, a ping whose time came while it was done isn't sent late; the next one
  // still comes. Ticked at 10 AM, un-ticked at 11:30 AM. Break: the 11 AM ping sent at 11:30, as the hour-late
  // window allows, or the 1 PM one lost.
  it("never sends late a ping whose time came while it was done", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const r = await remind(a, {
      pings: [
        { day: "2026-12-14", time: "11:00" },
        { day: "2026-12-14", time: "13:00" },
      ],
    });
    await call(a, "POST", `/v1/reminders/${r.id}/done`, { actionId: randomUUID() });
    accounts.clock.now = at("2026-12-14T16:30:00Z");
    expect((await call(a, "POST", `/v1/reminders/${r.id}/not-done`, { actionId: randomUUID() })).statusCode).toBe(200);
    expect((await run(at("2026-12-14T16:30:20Z"))).sent).toBe(0);
    expect((await run(at("2026-12-14T18:00:20Z"))).sent).toBe(1);
  });

  // Acceptance: "A done, deleted, switched-off or No day yet reminder never pings; a called-off promise's reminder
  // never pings". Break: the claim missing any of those checks.
  it("never sends a done, deleted, switched-off or called-off one", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const ping = { pings: [{ day: "2026-12-14", time: "11:00" }] };
    const done = await remind(a, ping);
    await call(a, "POST", `/v1/reminders/${done.id}/done`, {
      actionId: randomUUID(),
    });
    const deleted = await remind(a, ping);
    await call(a, "DELETE", `/v1/reminders/${deleted.id}`);
    const off = (
      await make(a, {
        friendIds: [],
        day: "2026-12-16",
        time: "19:00",
        reminder: ping,
      })
    ).json<{ id: string; reminder: { id: string } }>();
    await call(a, "PATCH", `/v1/reminders/${off.reminder.id}`, { on: false });
    const calledOff = (
      await make(a, {
        friendIds: [],
        day: "2026-12-16",
        time: "19:00",
        reminder: ping,
      })
    ).json<{ id: string }>();
    await call(a, "POST", `/v1/bubbles/${calledOff.id}/call-off`, {
      actionId: randomUUID(),
    });
    // Kept, its reminder left not done, as an older app's "Keep it" did (from /code-review on #816).
    const kept = (await make(a, { friendIds: [], day: "2026-12-16", time: "19:00", reminder: ping })).json<{
      id: string;
      reminder: { id: string };
    }>();
    await call(a, "POST", `/v1/bubbles/${kept.id}/done`, { actionId: randomUUID() });
    await pool.query("update reminders set done_at = null where id = $1", [kept.reminder.id]);
    await run(at("2026-12-14T16:00:20Z"));
    expect(pushed).toEqual([]);
  });

  // Plan.md: over an hour late (the server was down), it isn't sent; it's in the tray. Break: the late check missing,
  // so a morning's pings all arrive at once after an outage.
  it("doesn't send one over an hour late", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    await remind(a, { pings: [{ day: "2026-12-14", time: "11:00" }] });
    await run(at("2026-12-14T17:00:20Z"));
    expect(pushed).toEqual([]);
  });

  // Plan.md: a token Apple calls gone (410) is deleted; the ping still counts as sent (no phone is left to take it).
  // A phone Apple failed on is tried again 5 minutes on. Break: a gone token kept (tried for ever), or a failure marked
  // sent (that ping lost).
  it("deletes a gone token, and tries a failed phone again", async () => {
    const a = await signedUp("America/New_York");
    const gone = await phone(a);
    answers.set(gone, { status: "gone" });
    const first = await remind(a, {
      pings: [{ day: "2026-12-14", time: "11:00" }],
    });
    await run(at("2026-12-14T16:00:20Z"));
    const devices = await pool.query("select 1 from devices where token = $1", [
      gone,
    ]);
    expect([devices.rowCount, await sentOf(first.id)]).toEqual([
      0,
      [{ sent: true }],
    ]);

    const b = await signedUp("America/New_York");
    const down = await phone(b);
    answers.set(down, {
      status: "failed",
      detail: "APNs answered 503 ServiceUnavailable",
    });
    await remind(b, { pings: [{ day: "2026-12-14", time: "12:00" }] });
    expect(await run(at("2026-12-14T17:00:20Z"))).toEqual({
      sent: 0,
      failed: ["APNs answered 503 ServiceUnavailable"],
    });
    answers.delete(down);
    expect((await run(at("2026-12-14T17:05:20Z"))).sent).toBe(1);
  });

  // From the Claude review; Tim, 2026-12-18: each phone gets the ping. An iPhone takes it and Apple answers 503 for the
  // iPad: 5 minutes on, only the iPad is tried again, and once it takes it the ping is sent. Break: marked sent when
  // the iPhone took it (the iPad never gets it), or the iPhone sent it twice.
  it("tries again only the phone that didn't take it", async () => {
    const a = await signedUp("America/New_York");
    const iPhone = await phone(a);
    const iPad = await phone(a);
    answers.set(iPad, { status: "failed", detail: "APNs answered 503 ServiceUnavailable" });
    const made = await remind(a, { pings: [{ day: "2026-12-14", time: "11:00" }] });
    await run(at("2026-12-14T16:00:20Z"));
    const before = await sentOf(made.id);
    answers.delete(iPad);
    await run(at("2026-12-14T16:05:20Z"));
    await run(at("2026-12-14T16:10:20Z"));
    expect([before, pushed.map((p) => p.token), await sentOf(made.id)]).toEqual([
      [{ sent: false }],
      [iPhone, iPad, iPad],
      [{ sent: true }],
    ]);
  });

  // Acceptance: "a device token sends only its owner's pings". A's phone signed in to B since: A's pings go nowhere,
  // B's go to it. Break: devices looked up by anything but the ping's owner.
  it("sends to the phone's owner only", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const token = await phone(a);
    await call(b, "POST", "/v1/devices", { token, environment: "sandbox" });
    await remind(a, {
      what: "A's",
      pings: [{ day: "2026-12-14", time: "11:00" }],
    });
    await remind(b, {
      what: "B's",
      pings: [{ day: "2026-12-14", time: "11:00" }],
    });
    await run(at("2026-12-14T16:00:20Z"));
    expect(pushed.map((p) => [p.token, p.note.title])).toEqual([
      [token, "B's"],
    ]);
  });

  // Spec "Wording" and decision 8: the title is the line, the thing and then the friend ("Read bible with Rachel",
  // Tim 2026-12-21); the details are the body. A promise's ping says when it is: Dinner with Noah and Mia today at 7
  // PM, pinged at 11 AM. Break: the old "Rachel · Read bible", a name left out, or the promise's day said from the UTC
  // date.
  it("names the friend and the thing", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const sam = await friend(a, "Sam");
    const noah = await friend(a, "Noah");
    const mia = await friend(a, "Mia");
    const rachel = await friend(a, "Rachel ❤️");
    await remind(a, { friendId: rachel, what: "Read bible", pings: [{ day: "2026-12-14", time: "11:00" }] });
    await remind(a, {
      friendId: sam,
      what: "Bring the book",
      details: "The blue one",
      pings: [{ day: "2026-12-14", time: "11:00" }],
    });
    await make(a, {
      text: "Dinner",
      friendIds: [noah, mia],
      day: "2026-12-14",
      time: "19:00",
      reminder: { pings: [{ day: "2026-12-14", time: "11:00" }] },
    });
    await run(at("2026-12-14T16:00:20Z"));
    expect(
      pushed.map((p) => p.note).sort((x, y) => x.title.localeCompare(y.title)),
    ).toEqual([
      { title: "Bring Sam the book", body: "The blue one", open: "tray" },
      { title: "Dinner with Noah & Mia", body: "Today at 7 PM", open: "tray" },
      { title: "Read bible with Rachel", body: "", open: "tray" },
    ]);
  });

  // A friend in Recently deleted is hidden everywhere: not counted, never the one named, and their own reminders go to
  // Recently deleted with them, so send nothing. Break: "Dinner with Noah & Mia" with Mia deleted, Ava named, or a
  // ping for Zoe's reminder.
  it("leaves out friends in Recently deleted", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const [noah, mia, ava, ben, zoe] = [await friend(a, "Noah"), await friend(a, "Mia"), await friend(a, "Ava"), await friend(a, "Ben"), await friend(a, "Zoe")];
    const pings = [{ day: "2026-12-14", time: "11:00" }];
    await make(a, { text: "Dinner", friendIds: [noah, mia], day: "2026-12-14", time: "19:00", reminder: { pings } });
    await make(a, { text: "Lunch", friendIds: [ava, ben], day: "2026-12-14", time: "13:00", reminder: { pings } });
    await remind(a, { friendId: zoe, what: "Call Zoe", pings });
    for (const gone of [mia, ava, zoe]) expect((await call(a, "DELETE", `/v1/friends/${gone}`)).statusCode).toBe(204);
    await run(at("2026-12-14T16:00:20Z"));
    expect(pushed.map((p) => p.note.title).sort()).toEqual(["Dinner with Noah", "Lunch with Ben"]);
  });
});

describe("a reminder moved to a new day", () => {
  const on = (day: string, time = "18:00") => ({ day, time });
  const pingsOf = async (who: Signed, id: string, day: string) =>
    (
      await call(who, "POST", `/v1/reminders/${id}/new-day`, {
        actionId: randomUUID(),
        day,
      })
    ).json<{ pings: { day: string; time: string; sent: boolean }[] }>().pings;

  // "The day and its pings": every ping moves with the day, sent or not; the sent one stays as history. "Photos", Mon
  // Dec 14, pinged at 6 PM; New day on Thursday to Mon Dec 28 pings Dec 28 at 6 PM, once. Break: only the unsent pings
  // moved, so an overdue reminder's New day never pings.
  it("pings again on the new day when its ping had gone", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const photos = await remind(a, {
      happensOn: "2026-12-14",
      pings: [on("2026-12-14")],
    });
    expect((await run(at("2026-12-14T23:00:20Z"))).sent).toBe(1);
    accounts.clock.now = at("2026-12-17T15:00:00Z");
    expect(await pingsOf(a, photos.id, "2026-12-28")).toEqual([
      { ...on("2026-12-28"), sent: false },
    ]);
    expect((await run(at("2026-12-17T15:01:00Z"))).sent).toBe(0);
    expect((await run(at("2026-12-28T23:00:20Z"))).sent).toBe(1);
    expect((await run(at("2026-12-28T23:01:20Z"))).sent).toBe(0);
  });

  // The same for a ping a week before: Mon Dec 21 moved to Mon Dec 28 after its Dec 14 ping pings Dec 21, a week
  // before the new day. Break: the week-before ping lost, or set on the new day itself.
  it("pings a week before the new day when the week-before ping had gone", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const noah = await remind(a, {
      happensOn: "2026-12-21",
      pings: [on("2026-12-14")],
    });
    expect((await run(at("2026-12-14T23:00:20Z"))).sent).toBe(1);
    accounts.clock.now = at("2026-12-15T15:00:00Z");
    expect(await pingsOf(a, noah.id, "2026-12-28")).toEqual([
      { ...on("2026-12-21"), sent: false },
    ]);
    expect((await run(at("2026-12-21T23:00:20Z"))).sent).toBe(1);
  });

  // A shifted ping whose time has passed is left off. Moved at 6:30 PM on Thu Dec 17 to that day, a 6 PM ping would be
  // 30 minutes ago, inside the hour in which the job still sends a late one. Break: it goes off at once.
  it("never sends a shifted ping whose time had passed when it was moved", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const photos = await remind(a, {
      happensOn: "2026-12-14",
      pings: [on("2026-12-14")],
    });
    expect((await run(at("2026-12-14T23:00:20Z"))).sent).toBe(1);
    accounts.clock.now = at("2026-12-17T23:30:00Z");
    expect(await pingsOf(a, photos.id, "2026-12-17")).toEqual([]);
    expect((await run(at("2026-12-17T23:30:20Z"))).sent).toBe(0);
  });

  // From /code-review: "Photos" pinged Thu Dec 17 at 6 PM; that evening New day to Sat Dec 19, then to Sun Dec 20.
  // Break: Thursday's ping moving again too, so the phone also pings on Friday, a day nobody picked.
  it("pings once after two moves", async () => {
    const a = await signedUp("America/New_York");
    await phone(a);
    const photos = await remind(a, { happensOn: "2026-12-17", pings: [on("2026-12-17")] });
    expect((await run(at("2026-12-17T23:00:20Z"))).sent).toBe(1);
    accounts.clock.now = at("2026-12-18T00:00:00Z");
    await pingsOf(a, photos.id, "2026-12-19");
    expect(await pingsOf(a, photos.id, "2026-12-20")).toEqual([{ ...on("2026-12-20"), sent: false }]);
    expect((await run(at("2026-12-18T23:00:20Z"))).sent).toBe(0);
    expect((await run(at("2026-12-20T23:00:20Z"))).sent).toBe(1);
  });
});
