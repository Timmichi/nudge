import { describe, expect, it } from "vitest";
import { VoyageError, voyageFrom } from "../src/modules/ai/voyage.js";

// The client for Voyage AI (specs/015-notes, "Searching notes"), with the network faked: no test calls it for real.
const numbers = (n: number) => Array.from({ length: 512 }, () => n);
const answer = (...data: { index: number; embedding: number[] }[]) => Response.json({ object: "list", data, model: "voyage-4-lite", usage: { total_tokens: 7 } });
const env = { VOYAGE_API_KEY: "a-made-up-key" };
const TEXTS = ["Priya has knee surgery", "Noah likes tea"];

const failure = async (fetch: (url: unknown, init?: RequestInit) => Promise<Response>, within = 1000): Promise<VoyageError> => {
  const voyage = voyageFrom(env, fetch);
  const error: unknown = await voyage?.(TEXTS, "document", within).catch((e: unknown) => e);
  if (!(error instanceof VoyageError)) throw new Error("It didn't throw a VoyageError.");
  return error;
};

describe("voyageFrom", () => {
  // "Off by itself without a key, on every environment", and spec 010's switch for all of Nudge's AI. Break: a request
  // with no key, on the Mac or production, or notes still going out after Tim turns the AI off.
  it("is off without a key, and when Nudge's AI is off", () => {
    expect([voyageFrom({}), voyageFrom({ VOYAGE_API_KEY: "" }), voyageFrom({ ...env, AGENT_ENABLED: "false" })]).toEqual([null, null, null]);
    expect(voyageFrom({ ...env, AGENT_ENABLED: "true" })).not.toBeNull();
  });

  // Their API page's format. Break: another model or size, whose numbers can't be compared, or the answer's order (which
  // isn't promised) taken for the lines', so a line gets another line's numbers.
  it("asks for 512 whole numbers a text, and gives them back in the texts' order", async () => {
    const sent: { url: unknown; init: RequestInit | undefined }[] = [];
    const voyage = voyageFrom(env, (url, init) => {
      sent.push({ url, init });
      return Promise.resolve(answer({ index: 1, embedding: numbers(-128) }, { index: 0, embedding: numbers(127) }));
    });
    const got = await voyage?.(TEXTS, "query", 1000);
    expect([got?.tokens, got?.vectors.map((v) => [v.length, v[0]])]).toEqual([7, [[512, 127], [512, -128]]]);
    expect(sent.map((s) => [s.url, s.init?.method, new Headers(s.init?.headers).get("authorization")])).toEqual([
      ["https://api.voyageai.com/v1/embeddings", "POST", "Bearer a-made-up-key"],
    ]);
    expect(JSON.parse(sent[0]?.init?.body as string)).toEqual({
      input: TEXTS, model: "voyage-4-lite", input_type: "query", output_dimension: 512, output_dtype: "int8",
    });
  });

  // Break: half an answer saved, or numbers past a byte wrapping round to others.
  it("refuses an answer that isn't one set of numbers for each text", async () => {
    const one = { index: 0, embedding: numbers(1) };
    const bad = [
      () => answer(one),
      () => answer(one, one),
      () => answer(one, { index: 1, embedding: [1, 2] }),
      () => answer(one, { index: 1, embedding: numbers(200) }),
      () => Response.json({ hello: "there" }),
    ];
    for (const make of bad) expect((await failure(() => Promise.resolve(make()))).result).toBe("bad_answer");
  });

  // Errors go to our logs and Sentry. Break: one that quotes the note, the key or Voyage's own message; or a call that
  // never gives up.
  it("says what failed without a word that was sent", async () => {
    const slow = (_url: unknown, init?: RequestInit) =>
      new Promise<Response>((_resolve, reject) => init?.signal?.addEventListener("abort", () => { reject(init.signal?.reason as Error); }));
    const errors = [
      await failure(() => Promise.resolve(Response.json({ detail: `can't read "${TEXTS[0] ?? ""}"` }, { status: 400 }))),
      await failure(() => Promise.reject(new TypeError(`fetch failed for ${TEXTS[0] ?? ""}`))),
      await failure(() => Promise.resolve(new Response("Priya has knee surgery"))),
      await failure(slow, 20),
    ];
    expect(errors.map((e) => [e.result, e.message, e.cause])).toEqual([
      ["failed", "Voyage AI answered 400", undefined],
      ["failed", "Voyage AI couldn't be reached", undefined],
      ["failed", "Voyage AI couldn't be reached", undefined],
      ["failed", "Voyage AI didn't answer within 20 ms", undefined],
    ]);
  });
});
