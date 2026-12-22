import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers } from "../support/promises.js";

// The line each promise and reminder reads as (docs/copy.md, "Names in sentences"; Tim, 2026-12-21), sent as sentence
// and shortSentence, on the real database. On Thu Dec 10 2026 at 10 AM in Los Angeles.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend, make } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
  accounts.clock.now = new Date("2026-12-10T18:00:00Z");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

interface Line {
  id: string;
  text?: string;
  what?: string;
  sentence: string;
  shortSentence: string;
  reminder?: Line | null;
}
type Item = { type: string; promise?: Line; reminder?: Line };

describe("sentence and shortSentence", () => {
  // Break: Coming up's old join ("Text them with Jeun", "Hotpot with Rachel ❤️ +2"), a reminder without its friend, or
  // a promise's reminder that reads differently from the promise.
  it("are each promise's and reminder's line, with the friends' plain names", async () => {
    const a = await signedUp("America/Los_Angeles");
    const jeun = await friend(a, "Jeun");
    const rachel = await friend(a, "Rachel ❤️");
    const noah = await friend(a, "Noah");
    const sat = "2026-12-12";
    await make(a, { text: "Text them", countsAs: "text", day: sat, friendIds: [jeun] });
    await make(a, { text: "Hotpot", day: sat, time: "19:00", friendIds: [rachel, jeun, noah] });
    const flowers = await make(a, { text: "Flowers", countsAs: "give", day: sat, time: "12:00", friendIds: [rachel] });
    for (const reminder of [{ friendId: rachel, what: "Read bible" }, { what: "Book flights" }]) {
      const made = await call(a, "POST", "/v1/reminders", { actionId: randomUUID(), ...reminder, pings: [{ day: sat, time: "09:00" }] });
      expect(made.statusCode).toBe(201);
    }

    expect(flowers.json<Line>().reminder).toMatchObject({ sentence: "Flowers for Rachel" });
    const read = await call(a, "GET", "/v1/coming-up");
    const items = read.json<{ days: { items: Item[] }[] }>().days.flatMap((d) => d.items);
    const lines = items.map((i) => {
      const line = i.promise ?? i.reminder;
      return [i.promise?.text ?? i.reminder?.what, line?.sentence, line?.shortSentence];
    });
    expect(lines).toEqual(
      expect.arrayContaining([
        ["Text them", "Text Jeun", "Text Jeun"],
        ["Hotpot", "Hotpot with Rachel, Jeun & Noah", "Hotpot with Rachel +2"],
        ["Flowers", "Flowers for Rachel", "Flowers for Rachel"],
        ["Read bible", "Read bible with Rachel", "Read bible with Rachel"],
        ["Book flights", "Book flights", "Book flights"],
      ]),
    );
  });

  // From /code-review: a ping reads as the promise's card does. Break: "Dinner with Noah & Mia" on the reminder after
  // Mia's part was called off, while the promise reads "Dinner with Noah".
  it("names on a promise's reminder only those still on the promise", async () => {
    const a = await signedUp("America/Los_Angeles");
    const noah = await friend(a, "Noah");
    const mia = await friend(a, "Mia");
    const dinner = (await make(a, { text: "Dinner", day: "2026-12-12", time: "19:00", friendIds: [noah, mia] })).json<Line>();
    expect(dinner.reminder?.sentence).toBe("Dinner with Noah & Mia");
    const off = await call(a, "POST", `/v1/bubbles/${dinner.id}/call-off`, { actionId: randomUUID(), friendIds: [mia] });
    expect(off.statusCode).toBe(200);
    const bubble = off.json<{ bubble: Line }>().bubble;
    expect([bubble.sentence, bubble.reminder?.sentence]).toEqual(["Dinner with Noah", "Dinner with Noah"]);
  });
});
