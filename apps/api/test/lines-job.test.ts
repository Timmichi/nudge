import { beforeEach, describe, expect, it } from "vitest";
import { createLinesJob } from "../src/modules/ai/lines-job.js";
import { VoyageError } from "../src/modules/ai/voyage.js";

// Notes' background job for one person (specs/015-notes, "When"): the reading call, then their lines' numbers. Both are
// faked here; each has its own tests.
const down = new VoyageError("failed", "Voyage AI answered 503");
let ran: string[];
let logged: string[];
let reported: string[];
let time: number;
let read: () => Promise<boolean>;
let number: () => Promise<boolean>;
// One server's job, over the fakes above as they are when it runs.
const job = () =>
  createLinesJob({
    read: (userId) => (ran.push(`read ${userId}`), read()),
    number: (userId) => (ran.push(`number ${userId}`), number()),
    log: (_details, message) => logged.push(message),
    report: (message, reason) => reported.push(`${message}: ${reason}`),
    now: () => time,
  });

beforeEach(() => {
  [ran, logged, reported, time] = [[], [], [], Date.UTC(2026, 11, 23, 9)];
  read = number = () => Promise.resolve(false);
});

describe("Notes' background job", () => {
  // "Right after it, so Nudge's own tags count." Break: the numbers first, so a line Nudge tags waits for the next save.
  it("reads the lines, then gets their numbers", async () => {
    expect(await job()("a")).toBe(false);
    expect(ran).toEqual(["read a", "number a"]);
  });

  // "Asks for itself again while more are left." Break: 1,001 lines at the first Allow, and the last never found.
  it("asks for another run when either has more to do", async () => {
    read = () => Promise.resolve(true);
    expect(await job()("a")).toBe(true);
    read = () => Promise.resolve(false);
    number = () => Promise.resolve(true);
    expect(await job()("a")).toBe(true);
  });

  // Break: notes no longer read, or a run that says it has nothing more, because Voyage AI is down; or the other way round.
  it("goes on with one when the other fails", async () => {
    read = () => Promise.resolve(true);
    number = () => Promise.reject(down);
    expect(await job()("a")).toBe(true);
    read = () => Promise.reject(new Error("no database"));
    number = () => Promise.resolve(true);
    expect(await job()("b")).toBe(true);
    expect(ran).toEqual(["read a", "number a", "read b", "number b"]);
    expect(reported).toEqual([
      "getting the numbers for one person's note lines failed: VoyageError: Voyage AI answered 503 (account a)",
      "reading one person's note lines failed: Error: no database (account b)",
    ]);
  });

  // From the review of #975. Break: an alert for every person at every save while Voyage AI is down or the key is wrong, or
  // none the next hour; or a problem of our own hidden behind Voyage AI's.
  it("reports Voyage AI's failures once an hour for everyone, and logs each", async () => {
    const run = job();
    number = () => Promise.reject(down);
    for (const userId of ["a", "b", "a"]) await run(userId);
    expect([logged.length, reported.length]).toEqual([3, 1]);
    number = () => Promise.reject(new Error("no database"));
    await run("a");
    await run("b");
    expect([logged.length, reported.length]).toEqual([5, 3]);
    number = () => Promise.reject(down);
    time += 60 * 60 * 1000 - 1;
    await run("a");
    expect(reported).toHaveLength(3);
    time += 1;
    await run("a");
    expect(reported).toHaveLength(4);
  });
});
