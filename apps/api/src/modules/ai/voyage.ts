// Voyage AI (a MongoDB company) turns a line of a note, or a search, into 512 numbers for its meaning, so lines close in
// meaning can be found (specs/015-notes, "Searching notes"). The only place that calls it. What may be sent is decided
// before it gets here. Its API: https://docs.voyageai.com/reference/embeddings-api (read 2026-12-23).
import { z } from "zod";
import type { Db } from "./calls.js";

// The one line to change for a key made in MongoDB Atlas instead: https://ai.mongodb.com/v1/embeddings.
const ADDRESS = "https://api.voyageai.com/v1/embeddings";
const MODEL = "voyage-4-lite";
const NUMBERS = 512;
// Dollars per million tokens (https://docs.voyageai.com/docs/pricing, read 2026-12-23); a string, so the cost is exact.
const PRICE = "0.02";
// Kept beside a line's numbers: only numbers made the same way can be compared.
export const MADE_BY = `${MODEL}/${String(NUMBERS)}`;

const Answer = z.object({
  data: z.array(z.object({ index: z.int(), embedding: z.array(z.int().min(-128).max(127)).length(NUMBERS) })),
  usage: z.object({ total_tokens: z.int().nonnegative() }),
});

// Why there are no numbers. Its message never holds the words sent, or Voyage's own message, which could quote them.
export class VoyageError extends Error {
  constructor(
    readonly result: "failed" | "bad_answer",
    message: string,
  ) {
    super(message);
    this.name = "VoyageError";
  }
}

// The numbers for each text, in the order given, within so many milliseconds. A saved line is a "document", a search a
// "query". Throws a VoyageError. Tests pass a fake.
export type Voyage = (
  texts: string[],
  kind: "document" | "query",
  within: number,
) => Promise<{ vectors: Int8Array[]; tokens: number }>;

// Null without a key, on any environment, or with Nudge's AI switched off (AGENT_ENABLED=false): then nothing is sent.
// The key goes into the request's header and nowhere else.
export function voyageFrom(env: Record<string, string | undefined>, fetch = globalThis.fetch): Voyage | null {
  const key = env.VOYAGE_API_KEY;
  if (key === undefined || key === "" || env.AGENT_ENABLED === "false") return null;
  return async (texts, kind, within) => {
    let body: unknown;
    try {
      const response = await fetch(ADDRESS, {
        method: "POST",
        headers: { authorization: `Bearer ${key}`, "content-type": "application/json" },
        body: JSON.stringify({ input: texts, model: MODEL, input_type: kind, output_dimension: NUMBERS, output_dtype: "int8" }),
        signal: AbortSignal.timeout(within),
      });
      if (!response.ok) throw new VoyageError("failed", `Voyage AI answered ${String(response.status)}`);
      body = await response.json();
    } catch (error) {
      if (error instanceof VoyageError) throw error;
      const timedOut = error instanceof Error && error.name === "TimeoutError";
      throw new VoyageError("failed", timedOut ? `Voyage AI didn't answer within ${String(within)} ms` : "Voyage AI couldn't be reached");
    }
    const answer = Answer.safeParse(body);
    const data = answer.success ? answer.data.data.toSorted((a, b) => a.index - b.index) : [];
    if (!answer.success || data.length !== texts.length || data.some((d, i) => d.index !== i)) {
      throw new VoyageError("bad_answer", "Voyage AI's answer isn't one set of numbers for each text");
    }
    return { vectors: data.map((d) => Int8Array.from(d.embedding)), tokens: answer.data.usage.total_tokens };
  };
}

// Asks Voyage AI and logs the request as one embed row in ai_calls, never with a word. What went wrong is thrown on.
export async function numbersFor(
  voyage: Voyage,
  db: Db,
  userId: string,
  texts: string[],
  kind: "document" | "query",
  within: number,
): Promise<Int8Array[]> {
  const started = performance.now();
  const log = (result: "ok" | VoyageError["result"], tokens: number) =>
    db.query(
      `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, duration_ms)
       values ((select id from users where id = $1), 'embed', $2, $3::int, 0, trim_scale($3::int * $4::numeric / 1000000), $5, $6)`,
      [userId, MODEL, tokens, PRICE, result, Math.round(performance.now() - started)],
    );
  let answer;
  try {
    answer = await voyage(texts, kind, within);
  } catch (error) {
    await log(error instanceof VoyageError ? error.result : "failed", 0);
    throw error;
  }
  await log("ok", answer.tokens);
  return answer.vectors;
}
