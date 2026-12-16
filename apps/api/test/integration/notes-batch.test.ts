import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Save as a note (specs/010-nudge-agent, decision 9; tasks S5): POST /v1/notes/today/lines/batch on the real database.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

const save = (who: Signed, texts: string[], friendIds: string[][] = []) =>
  call(who, "POST", "/v1/notes/today/lines/batch", {
    lines: texts.map((text, i) => ({ actionId: randomUUID(), text, friendIds: friendIds[i] ?? [] })),
  });
// Today's note as saved: its lines' text, in order.
const noted = async (who: Signed): Promise<string[]> =>
  (
    await pool.query<{ text: string }>(
      "select line->>'text' as text from notes n cross join jsonb_array_elements(n.body) line where n.user_id = $1",
      [who.id],
    )
  ).rows.map((r) => r.text);

describe("POST /v1/notes/today/lines/batch", () => {
  // Decision 9: a 2,340-character paste goes into today's note whole, "so every character is kept"; a resend "answers
  // the lines already saved, so a retry never doubles them". Break: a line cut or dropped, or saved twice.
  it("saves 2,340 characters as lines, every character kept, and a resend saves nothing twice", async () => {
    const a = await signedUp("America/New_York");
    // Split at a space, the space kept at the line's end, and a line break as a line of its own.
    const texts = Array.from({ length: 5 }, (_, i) => `${String(i)}${"Noah said the trip is on. ".repeat(18)}`.slice(0, 467));
    texts.splice(2, 0, "\n");
    texts[4] = `${texts[4] ?? ""}    `;
    const body = { lines: texts.map((text) => ({ actionId: randomUUID(), text, friendIds: [] })) };
    const first = await call(a, "POST", "/v1/notes/today/lines/batch", body);
    expect(first.statusCode).toBe(201);
    expect((await noted(a)).join("")).toBe(texts.join(""));
    expect(texts.join("").length).toBe(2340);
    const again = await call(a, "POST", "/v1/notes/today/lines/batch", body);
    expect([again.statusCode, again.json()]).toEqual([200, first.json()]);
    expect(await noted(a)).toEqual(texts);
  });

  // Decision 9: "all-or-nothing in one transaction". Break: the lines before the bad one saved.
  it("saves none when one line fails", async () => {
    const a = await signedUp("America/New_York");
    const b = await signedUp("America/New_York");
    const theirs = await friend(b, "Sam");
    expect((await save(a, ["one", "two", "three"], [[], [], [theirs]])).statusCode).toBe(400);
    expect(await noted(a)).toEqual([]);
  });

  // Decision 9: "If today's note hasn't room left (20,000 characters a day, F8)… nothing is ever cut." Break: part of
  // the paste saved, or a note past 20,000.
  it("refuses lines that don't fit in today's note, saving none", async () => {
    const a = await signedUp("America/New_York");
    expect((await save(a, Array.from({ length: 40 }, () => "x".repeat(495)))).statusCode).toBe(201); // 19,800
    const full = await save(a, ["y".repeat(150), "z".repeat(51)]);
    expect([full.statusCode, full.json()]).toEqual([409, { error: "note_full" }]);
    expect((await save(a, ["y".repeat(200)])).statusCode).toBe(201);
    expect((await noted(a)).join("").length).toBe(20_000);
  });

  // Decision 5: the gate's crisis word list runs first; "a match shows the crisis screen and saves nothing", even with
  // the phrase split across two lines. Break: the list skipped, or run line by line.
  it("answers crisis and saves nothing for words about self-harm", async () => {
    const a = await signedUp("America/New_York");
    const crisis = await save(a, ["Dinner on Friday. Some days I want to end", "it all."]);
    expect([crisis.statusCode, crisis.json()]).toEqual([422, { error: "crisis" }]);
    expect(await noted(a)).toEqual([]);
  });
});
