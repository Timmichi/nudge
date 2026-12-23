import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { wipeRecentlyDeleted } from "../../src/modules/promises/wipe.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// Deleting a page and bringing it back (specs/015-notes, tasks S3; spec item 9: "it waits 30 days in Recently
// deleted"): DELETE /v1/notes/:day and POST /v1/notes/:day/restore on the real database. The clock is faked.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

// Los Angeles (UTC-8). Monday 21 December 2026, 10 am there.
const la = (local: string) => new Date(new Date(`${local}Z`).getTime() + 8 * 3600_000);
let a: Signed;
let priya: string;

interface Page {
  version: string | null;
  lines: { id: string; text: string; tags: { friendId: string; state: string }[] }[];
}

const page = async (who: Signed, day: string) => (await call(who, "GET", `/v1/notes/${day}`)).json<Page>();
const save = (who: Signed, day: string, version: string | null, lines: { id: string; text: string }[]) =>
  call(who, "PUT", `/v1/notes/${day}`, { title: null, version, lines });
const list = async (who: Signed) => (await call(who, "GET", "/v1/notes")).json<{ days: { day: string }[] }>().days.map((d) => d.day);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});

beforeEach(async () => {
  accounts.clock.now = la("2026-12-21T10:00:00");
  a = await signedUp("America/Los_Angeles");
  priya = await friend(a, "Priya");
});

afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("DELETE /v1/notes/:day and POST /v1/notes/:day/restore", () => {
  // Spec item 9 and plan "Routes": a deleted page leaves the list and can't be written into; restoring it brings back
  // the same lines, ids and tags. Break: a deleted page still listed or still shown, or restore losing its lines.
  it("hides a deleted page until it's restored, with its lines and tags", async () => {
    const job = { id: randomUUID(), text: "Priya got the Figma job" };
    await save(a, "2026-12-21", null, [job]);

    expect((await call(a, "DELETE", "/v1/notes/2026-12-21")).statusCode).toBe(204);
    expect(await list(a)).toEqual([]);
    expect(await page(a, "2026-12-21")).toMatchObject({ version: null, lines: [] });
    const refused = await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "Back again" }]);
    expect([refused.statusCode, refused.json()]).toEqual([409, { error: "in_recently_deleted" }]);

    const restored = await call(a, "POST", "/v1/notes/2026-12-21/restore");
    expect(restored.statusCode).toBe(200);
    expect(restored.json<Page>()).toMatchObject({ lines: [{ id: job.id, text: job.text, tags: [{ friendId: priya, state: "auto" }] }] });
    expect(await page(a, "2026-12-21")).toEqual(restored.json<Page>());
    expect(await list(a)).toEqual(["2026-12-21"]);
    expect((await save(a, "2026-12-21", restored.json<Page>().version, [job, { id: randomUUID(), text: "Back again" }])).statusCode).toBe(200);
  });

  // Recently deleted keeps it 30 days: deleted Mon Dec 21, it can come back until Wed Jan 20 and is gone on Jan 21
  // (rules/recently-deleted.ts wipedOn), whether or not the wipe has run. Break: a page restored after its 30 days.
  it("restores a page until its 30 days are up", async () => {
    await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "Noah is moving" }]);
    await save(a, "2026-12-20", null, [{ id: randomUUID(), text: "Lemon pasta" }]);
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    await call(a, "DELETE", "/v1/notes/2026-12-20");
    accounts.clock.now = la("2027-01-20T23:00:00");
    expect((await call(a, "POST", "/v1/notes/2026-12-20/restore")).statusCode).toBe(200);
    accounts.clock.now = la("2027-01-21T10:00:00");
    expect((await call(a, "POST", "/v1/notes/2026-12-21/restore")).statusCode).toBe(404);
  });

  // Tim, 2026-12-21: "Anything to remember" and Save as a note into today's deleted page answer 409
  // in_recently_deleted, and the app asks you to restore it. Break: the line saved into the hidden page and lost.
  it("refuses a chat save into today's page while it's in Recently deleted", async () => {
    await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "Noah is moving" }]);
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    const one = await call(a, "POST", "/v1/notes/today/lines", { actionId: randomUUID(), friendIds: [priya], text: "Priya got the job" });
    expect([one.statusCode, one.json()]).toEqual([409, { error: "in_recently_deleted" }]);
    const batch = await call(a, "POST", "/v1/notes/today/lines/batch", { lines: [{ actionId: randomUUID(), friendIds: [], text: "Lemon pasta" }] });
    expect([batch.statusCode, batch.json()]).toEqual([409, { error: "in_recently_deleted" }]);
    expect((await call(a, "POST", "/v1/notes/2026-12-21/restore")).json<Page>().lines.map((l) => l.text)).toEqual(["Noah is moving"]);
  });

  // Tim, 2026-12-21: deleted pages are listed in Settings → Recently deleted with Delete now, and wiped 30 days on, as
  // promises are. Break: a deleted page missing from the list, Delete now or the wipe leaving it (its day then refused
  // for good), or the wipe taking it a day early.
  it("lists a deleted page in Recently deleted until Delete now or the wipe takes it", async () => {
    await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "Priya got the Figma job" }]);
    await save(a, "2026-12-20", null, [{ id: randomUUID(), text: "Lemon pasta" }]);
    await call(a, "DELETE", "/v1/notes/2026-12-21");
    accounts.clock.now = la("2026-12-21T10:01:00");
    await call(a, "DELETE", "/v1/notes/2026-12-20");
    const listed = (await call(a, "GET", "/v1/recently-deleted")).json<{ notes: object[] }>().notes;
    expect(listed).toEqual([
      { id: expect.any(String) as string, day: "2026-12-20", title: "Sunday, Dec 20", firstWords: "Lemon pasta", deletedAt: expect.any(String) as string, wipedOn: "2027-01-21" },
      { id: expect.any(String) as string, day: "2026-12-21", title: "Monday, Dec 21", firstWords: "Priya got the Figma job", deletedAt: expect.any(String) as string, wipedOn: "2027-01-21" },
    ]);

    expect((await call(a, "DELETE", "/v1/recently-deleted/notes/2026-12-21")).statusCode).toBe(204);
    expect((await call(a, "DELETE", "/v1/recently-deleted/notes/2026-12-21")).statusCode).toBe(404);
    expect((await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "A fresh page" }])).statusCode).toBe(200);

    await wipeRecentlyDeleted(pool, la("2027-01-20T10:00:00"));
    expect((await call(a, "GET", "/v1/recently-deleted")).json<{ notes: object[] }>().notes).toHaveLength(1);
    await wipeRecentlyDeleted(pool, la("2027-01-21T10:00:00"));
    expect((await save(a, "2026-12-20", null, [{ id: randomUUID(), text: "Back on the 20th" }])).statusCode).toBe(200);
  });

  // A page with no note, or one already back, and another account's page. Break: B deleting or restoring A's day, a
  // 204 for a day with no note, or restoring a page that isn't deleted failing.
  it("answers 404 for a day with no note, and touches only your own", async () => {
    expect((await call(a, "DELETE", "/v1/notes/2026-12-19")).statusCode).toBe(404);
    expect((await call(a, "POST", "/v1/notes/2026-12-19/restore")).statusCode).toBe(404);
    await save(a, "2026-12-21", null, [{ id: randomUUID(), text: "Priya got the Figma job" }]);
    expect((await call(a, "POST", "/v1/notes/2026-12-21/restore")).json<Page>().lines).toHaveLength(1);
    const b = await signedUp("America/Los_Angeles");
    expect((await call(b, "DELETE", "/v1/notes/2026-12-21")).statusCode).toBe(404);
    expect(await list(a)).toEqual(["2026-12-21"]);
  });
});
