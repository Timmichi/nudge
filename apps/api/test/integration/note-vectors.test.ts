import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { fillVectors } from "../../src/modules/ai/note-vectors.js";
import { VoyageError, type Voyage } from "../../src/modules/ai/voyage.js";
import { testAccounts, type TestAccounts } from "../support/accounts.js";
import { promiseHelpers, type Signed } from "../support/promises.js";

// The pass that gets lines their numbers for Notes search (specs/015-notes, "Searching notes"), on the real database with
// Voyage AI faked: what it's sent is what would leave our server.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 3 });
let accounts: TestAccounts;
const { call, signedUp, friend } = promiseHelpers(() => accounts);

const sent: string[][] = [];
// Runs while the request is out, to stand in for an edit at that moment.
let meanwhile: () => Promise<unknown> = () => Promise.resolve();
const voyage: Voyage = async (texts) => {
  sent.push(texts);
  await meanwhile();
  return { vectors: texts.map((text) => new Int8Array(512).fill(text.length)), tokens: 5 };
};

let a: Signed;
let priya: string;
const fill = () => fillVectors(voyage, pool, a.id);
const line = (text: string) => ({ id: randomUUID(), text });
// Writes a new note, or saves one again. A line naming a friend is tagged to them by the save.
const write = async (lines: { id: string; text: string }[], note: string = randomUUID(), version: string | null = null) => {
  const saved = await call(a, "PUT", `/v1/notes/one/${note}`, { version, lines });
  expect(saved.statusCode).toBe(200);
  return { note, ...saved.json<{ version: string; day: string }>() };
};
const change = async (id: string, body: object) => {
  expect((await call(a, "PATCH", `/v1/notes/lines/${id}`, body)).statusCode).toBe(200);
};
// A note with a line about nobody, then one whose fact you added and removed: both lines, and the note's version now.
const removedFact = async (text: string) => {
  const [above, fact] = [line("Dinner on Monday."), line(text)];
  const { note } = await write([above, fact]);
  await change(fact.id, { known: "you" });
  await change(fact.id, { known: "removed" });
  const { version } = (await call(a, "GET", `/v1/notes/one/${note}`)).json<{ version: string }>();
  return { above, fact, note, version };
};
const allow = async (version: number) => {
  expect((await call(a, "POST", "/v1/agent/consent", { allow: true, version })).statusCode).toBe(204);
};
// The lines with numbers, and the first number of each (the fake's is the length of the words sent).
const saved = async () =>
  (
    await pool.query<{ line_id: string; first: number }>(
      "select line_id::text, get_byte(vector, 0) as first from note_line_vectors where user_id = $1 order by created_at, line_id",
      [a.id],
    )
  ).rows.map((r) => [r.line_id, r.first]);

beforeAll(async () => {
  accounts = await testAccounts(pool);
});
beforeEach(async () => {
  sent.length = 0;
  meanwhile = () => Promise.resolve();
  a = await signedUp("America/Los_Angeles");
  await allow(3);
  priya = await friend(a, "Priya");
});
afterAll(async () => {
  await accounts.app.close();
  await pool.end();
});

describe("which lines go to Voyage AI", () => {
  // Spec, "Which lines get numbers". Each case writes one line that must stay here, beside one about Priya that may go.
  // Break: the rule in its name left out of the query (or of the code, for crisis words).
  const stays: [string, () => Promise<unknown>][] = [
    ["a line about nobody", () => write([line("Bought oat milk")])],
    ["a line only about you", async () => {
      const me = line("I'm away in January");
      await write([me]);
      await change(me.id, { me: "you" });
    }],
    ["a line whose tag you took off", async () => {
      const untagged = line("Priya's street is loud");
      await write([untagged]);
      await change(untagged.id, { tags: { remove: [priya] } });
    }],
    ["a line whose fact you removed", async () => {
      const fact = line("Priya is vegetarian");
      await write([fact]);
      await change(fact.id, { known: "you" });
      await change(fact.id, { known: "removed" });
    }],
    // "Split a line whose fact you removed, and none of its pieces goes again": by the server, at a line break; by the
    // phone, which sends the pieces after the first as new lines; and moved whole to a new line.
    ["a piece of a line whose fact you removed, split by the server", async () => {
      const { fact, note, version } = await removedFact("Priya is vegetarian. Priya hates mushrooms");
      await write([{ ...fact, text: "Priya is vegetarian.\nPriya can't stand mushrooms" }], note, version);
    }],
    ["a piece of a line whose fact you removed, split on the phone", async () => {
      const { fact, note, version } = await removedFact("Priya is vegetarian. Priya hates mushrooms");
      await write([{ ...fact, text: "Priya is vegetarian." }, line("Priya hates mushrooms")], note, version);
    }],
    ["a line whose fact you removed, cut and pasted as a new line", async () => {
      const { above, fact, note, version } = await removedFact("Priya is vegetarian");
      await write([line(fact.text), above], note, version);
    }],
    ["a line with crisis words", () => write([line("Priya said she wants to die")])],
    // "A note with crisis words on any line sends none of its lines", whether that line is about a friend or not.
    ["a harmless line of a note with crisis words", () => write([line("Noah is suicidal"), line("Priya brought Noah soup")])],
    ["the lines of a note whose crisis words run from one line to the next", () => write([line("Priya said she wants to"), line("die and I don't know what to do")])],
    ["a line added to a note with crisis words", async () => {
      const bad = line("I want to die");
      const first = await write([bad]);
      await write([bad, line("Priya came by")], first.note, first.version);
    }],
    ["a note whose title has crisis words", async () => {
      await call(a, "PUT", "/v1/notes/2026-01-05", { title: "Noah is suicidal", version: null, lines: [line("Priya rang about it")] });
    }],
    ["a note in Recently deleted", async () => {
      const { note } = await write([line("Priya got the job")]);
      expect((await call(a, "DELETE", `/v1/notes/one/${note}`)).statusCode).toBe(204);
    }],
    ["a line about a friend in Recently deleted", async () => {
      const noah = await friend(a, "Noah");
      await write([line("Noah likes tea")]);
      expect((await call(a, "DELETE", `/v1/friends/${noah}`)).statusCode).toBeLessThan(300);
    }],
  ];
  it.each(stays)("never sends %s", async (_rule, hold) => {
    const goes = line("Priya loves ramen");
    await write([goes]);
    await hold();
    expect(await fill()).toBe(false);
    expect(sent).toEqual([["Priya loves ramen"]]);
    expect(await saved()).toEqual([[goes.id, 17]]);
  });

  // Only the removed fact's own words are held back, and only as you split its line. Break: other new lines of that
  // note never found by meaning, or words you write again on purpose, or the pieces of any line you split.
  it("sends what else you write beside a line whose fact you removed, and the pieces of other lines", async () => {
    const { fact, note, version } = await removedFact("Priya is vegetarian. Priya hates mushrooms");
    const split = [{ ...fact, text: "Priya is vegetarian." }, line("Priya hates mushrooms"), line("Priya rang")];
    const second = await write(split, note, version);
    await write([...split, line("Priya hates mushrooms, she says")], note, second.version);
    const other = line("Priya loves ramen. Priya likes tea");
    const third = await write([other]);
    await write([{ ...other, text: "Priya loves ramen." }, line("Priya likes tea")], third.note, third.version);
    await fill();
    expect(sent.flat().toSorted()).toEqual(["Priya hates mushrooms, she says", "Priya likes tea", "Priya loves ramen.", "Priya rang"]);
  });

  // "Phone numbers and emails are masked first." Break: a friend's number sent to Voyage AI.
  it("swaps phone numbers and emails for markers", async () => {
    await write([line("Priya: 415-555-0134, priya@example.com"), line("Priya's new number is 415-555-0199")]);
    await fill();
    expect(sent.flat().toSorted()).toEqual(["Priya's new number is [phone 1]", "Priya: [phone 1], [email 1]"]);
  });

  // "Who": version 3 names Voyage AI, so the new words are on the phone before the first note is sent. Break: a line sent
  // on version 2's Allow, or after Not now.
  it("sends nothing on an Allow from before the words named Voyage AI, and the chat's Allow stands", async () => {
    await write([line("Priya loves ramen")]);
    await allow(2);
    expect([await fill(), sent]).toEqual([false, []]);
    expect((await call(a, "GET", "/v1/me")).json()).toMatchObject({ agentConsent: true, searchConsent: false });
    await call(a, "POST", "/v1/agent/consent", { allow: false });
    expect([await fill(), sent]).toEqual([false, []]);
    await allow(3);
    await fill();
    expect(sent).toEqual([["Priya loves ramen"]]);
  });

  // "Off without a key." Break: a crash, or a row logged for a request that never went.
  it("does nothing without a key", async () => {
    await write([line("Priya loves ramen")]);
    expect(await fillVectors(null, pool, a.id)).toBe(false);
    expect((await pool.query("select 1 from ai_calls where user_id = $1", [a.id])).rowCount).toBe(0);
  });
});

describe("keeping the numbers true to the words", () => {
  // Break: a line sent again every pass, or found by words it no longer has.
  it("sends a line once, and again when its words change", async () => {
    const [ramen, tea] = [line("Priya loves ramen"), line("Priya likes tea")];
    const first = await write([ramen, tea]);
    await fill();
    await fill();
    expect(sent.map((texts) => texts.length)).toEqual([2]);
    await write([{ ...ramen, text: "Priya hates ramen now" }, tea], first.note, first.version);
    expect(await saved()).toEqual([[tea.id, 15]]);
    await fill();
    expect(sent[1]).toEqual(["Priya hates ramen now"]);
    expect(await saved()).toHaveLength(2);
  });

  // Break: numbers for the old words saved over an edit made while the request was out, so they stay for good.
  it("never saves numbers for words that changed while Voyage AI was answering", async () => {
    const ramen = line("Priya loves ramen");
    const first = await write([ramen]);
    meanwhile = () => write([{ ...ramen, text: "Priya hates ramen now" }], first.note, first.version);
    await fill();
    expect(await saved()).toEqual([]);
  });

  // "The same rules": a line that may no longer go when the answer comes gets no numbers. Break: numbers kept for a line
  // after you turned Nudge's AI off, took its tag off or removed its fact.
  const gone: [string, (id: string) => Promise<unknown>][] = [
    ["you took your Allow back", () => call(a, "POST", "/v1/agent/consent", { allow: false })],
    ["you took its tag off", (id) => change(id, { tags: { remove: [priya] } })],
    ["you removed its fact", (id) => change(id, { known: "removed" })],
  ];
  it.each(gone)("never saves numbers when %s while Voyage AI was answering", async (_what, act) => {
    const ramen = line("Priya loves ramen");
    await write([ramen]);
    meanwhile = () => act(ramen.id);
    // It asks for another pass, which finds nothing to send.
    const asked = [await fill(), await fill()];
    expect([asked, sent.length, await saved()]).toEqual([[true, false], 1, []]);
  });

  // Break: the pass waiting on a save that hasn't finished (or the save on it), or saving the old words' numbers past it, or
  // the line left waiting for the next save.
  it("skips a line that is being saved at that moment, and asks for another pass", async () => {
    const ramen = line("Priya loves ramen");
    await write([ramen]);
    const editing = await pool.connect();
    try {
      await editing.query("begin");
      await editing.query("update note_lines set text = 'Priya hates ramen now' where id = $1 and user_id = $2", [ramen.id, a.id]);
      expect(await fill()).toBe(true);
      await editing.query("commit");
    } finally {
      editing.release();
    }
    expect(await saved()).toEqual([]);
    await fill();
    expect(await saved()).toEqual([[ramen.id, 21]]);
  });

  // "Deleting a line or the account deletes its numbers." Break: numbers of a deleted line, or a deleted person, kept.
  it("deletes a line's numbers with the line, and all of them with the account", async () => {
    const [ramen, tea] = [line("Priya loves ramen"), line("Priya likes tea")];
    const first = await write([ramen, tea]);
    await fill();
    await write([tea], first.note, first.version);
    expect(await saved()).toEqual([[tea.id, 15]]);
    await pool.query("delete from users where id = $1", [a.id]);
    expect(await saved()).toEqual([]);
  });
});

describe("when it runs", () => {
  // The first Allow covers every line from before. Break: lines past one request's room never get numbers, or a request
  // too big for Voyage AI, refused every time.
  it("sends up to 1,000 lines or 500,000 characters at once, and says when more are waiting", async () => {
    await write(Array.from({ length: 1000 }, (_, n) => line(`Priya ${String(n)}`)));
    await write([line("Priya loves ramen")]);
    expect([await fill(), await fill(), await fill()]).toEqual([true, false, false]);
    expect(sent.map((texts) => texts.length)).toEqual([1000, 1]);
    await write(Array.from({ length: 251 }, (_, n) => line(`Priya long ${String(n)}`)));
    await pool.query("update note_lines set text = rpad(text, 2000, ' long') where user_id = $1 and text like 'Priya long%'", [a.id]);
    expect([await fill(), await fill()]).toEqual([true, false]);
    expect(sent.slice(2).map((texts) => texts.length)).toEqual([250, 1]);
    // 1,251 lines saved: past vitest's 5 seconds on a busy Mac.
  }, 30_000);

  // "If Voyage AI is down, they wait for the next ask." Break: the lines marked done, or the job told to go round again.
  it("leaves the lines waiting when Voyage AI fails", async () => {
    await write([line("Priya loves ramen")]);
    const down: Voyage = () => Promise.reject(new VoyageError("failed", "Voyage AI answered 503"));
    await expect(fillVectors(down, pool, a.id)).rejects.toThrow("Voyage AI answered 503");
    expect(await saved()).toEqual([]);
    await fill();
    expect(sent).toEqual([["Priya loves ramen"]]);
  });

  // "A tag added by hand asks for it." Break: a line tagged from the menu with no numbers until the next save.
  it("asks for the job when a line's tags change", async () => {
    const ramen = line("Loves ramen");
    await write([ramen]);
    accounts.readAsked.length = 0;
    await change(ramen.id, { tags: { add: [priya] } });
    expect(accounts.readAsked).toEqual([a.id]);
    await fill();
    expect(sent).toEqual([["Loves ramen"]]);
  });

  // "A note or friend restored asks for it": the pass skips them while they're deleted. Break: a route that brings one
  // back without asking, so its lines aren't found by meaning until something else is saved.
  it("asks for the job when a note or a friend comes back from Recently deleted", async () => {
    const { note, day } = await write([line("Priya loves ramen")]);
    for (const path of [`/v1/notes/one/${note}`, `/v1/notes/${day}`, `/v1/friends/${priya}`]) {
      expect((await call(a, "DELETE", path)).statusCode).toBe(204);
      await fill();
      accounts.readAsked.length = 0;
      expect((await call(a, "POST", `${path}/restore`)).statusCode).toBe(200);
      expect([path, sent, accounts.readAsked]).toEqual([path, [], [a.id]]);
    }
    await fill();
    expect(sent).toEqual([["Priya loves ramen"]]);
  });
});
