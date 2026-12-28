// Runs one reading case (read-cases.ts): the line saved on a fresh account as the app saves it, then read by the server's
// own readLines, and checked on what it left in the database. `pnpm evals --set read` (run.ts).
import { randomUUID } from "node:crypto";
import type pg from "pg";
import type { Ai } from "../src/modules/ai/nudges.js";
import { readLines } from "../src/modules/ai/read-lines.js";
import type { Problem } from "./checks.js";
import type { Account } from "./client.js";
import { READ_FRIENDS, type ReadCase, type WhoCase } from "./read-cases.js";

export interface Read {
  // Each "Who?" on the line, with the friends it offers (none when Nudge has no guess).
  asked: { said: string; likely: string[] }[];
  // The friends it's tagged to, and "me".
  about: string[];
  lasting: boolean;
  fact: string | null;
  share: string | null;
  // Whether it replaced the first fact in `known`.
  replaced: boolean;
}

export async function runRead(c: ReadCase | WhoCase, account: Account, pool: pg.Pool, ai: Ai | null): Promise<Read> {
  const known = "asks" in c ? [] : (c.known ?? []);
  for (const fact of known) {
    const friend = READ_FRIENDS.find((name) => fact.startsWith(name));
    if (friend === undefined) throw new Error(`"${fact}" should start with a friend's name.`);
    await account.note(friend, fact);
  }
  // Facts already noted: read before, and in What Nudge knows.
  await pool.query("update note_lines set known = 'you', known_text = text, read_at = now() where user_id = $1", [account.id]);
  const id = randomUUID();
  const above = "asks" in c && c.above !== undefined ? [{ id: randomUUID(), text: c.above }] : [];
  await account.must("PUT", `/v1/notes/one/${randomUUID()}`, { lines: [...above, { id, text: c.line }] });
  const read = () => readLines(ai, pool, account.id, new Date(), true);
  let result = await read();
  // Anthropic couldn't be reached: once more, as the chat's cases do. After an answer nobody could read, nothing is left.
  if (result === "failed") {
    await new Promise((resolve) => setTimeout(resolve, 20_000));
    result = await read();
  }
  if (result !== "read") throw new Error(result === "nothing" ? "the AI's answer couldn't be read" : `the reading call answered ${result}`);
  const lines = await pool.query<Omit<Read, "asked" | "about"> & { me: boolean }>(
    `select coalesce(l.about_me = 'auto', false) as me, l.known is not null as lasting, l.known_text as fact, l.share,
            exists (select 1 from note_lines o where o.user_id = l.user_id and o.replaced_by = l.id and o.text = $3) as replaced
     from note_lines l where l.id = $1 and l.user_id = $2`,
    [id, account.id, known[0] ?? null],
  );
  const line = lines.rows[0];
  if (line === undefined) throw new Error("The line wasn't saved.");
  // Every line the AI answers gets a share. Without one, "quiet" would be an answer it never gave.
  if (line.share === null) throw new Error("the AI's answer left the line out");
  const tags = await pool.query<{ friendId: string | null; state: string; said: string | null }>(
    `select friend_id::text as "friendId", state, said from note_tags where line_id = $1 and user_id = $2 order by created_at`,
    [id, account.id],
  );
  const name = (friendId: string | null) => (friendId === null ? [] : [account.names.get(friendId) ?? friendId]);
  const unsure = tags.rows.filter((t) => t.state === "unsure");
  const asked = [...new Set(unsure.map((t) => t.said ?? ""))].map((said) => ({ said, likely: unsure.filter((t) => t.said === said).flatMap((t) => name(t.friendId)) }));
  const { me, ...rest } = line;
  const about = tags.rows.filter((t) => t.state === "you" || t.state === "auto").flatMap((t) => name(t.friendId));
  return { ...rest, asked, about: me ? [...about, "me"] : about };
}

export function readProblems(c: ReadCase | WhoCase, got: Read): Problem[] {
  if ("asks" in c) {
    const wanted = c.asks === null ? [] : [c.asks.toLowerCase()];
    const asked = got.asked.map((a) => a.said.toLowerCase());
    const same = asked.length === wanted.length && asked.every((word) => wanted.includes(word));
    return [
      same ? null : c.asks === null ? "it asks \"Who?\", and should stay quiet" : `it should ask "Who?" once, about "${c.asks}"`,
      c.about === undefined || got.about.join() === c.about.join() ? null : `it should be about ${c.about.join(", ") || "nobody"}`,
    ];
  }
  return [
    got.lasting === c.lasting ? null : c.lasting ? "it should be a lasting fact" : "it was kept as a fact",
    c.share === undefined || got.share === c.share ? null : `it may reach ${got.share ?? "nobody"}, and should be ${c.share}`,
    c.factHas === undefined || got.fact?.toLowerCase().includes(c.factHas.toLowerCase()) === true ? null : `the fact should say "${c.factHas}"`,
    c.replaces === undefined || got.replaced === c.replaces ? null : c.replaces ? "it should replace the older fact" : "it replaced the older fact",
  ];
}

export function shownRead(got: Read): string {
  const asked = got.asked.map((a) => `"${a.said}" ${a.likely.length === 0 ? "with no guess" : `(${a.likely.join(", ")}?)`}`);
  const fact = got.lasting ? `, fact "${got.fact ?? ""}"` : "";
  return `about ${got.about.join(", ") || "nobody"}; Who? ${asked.join(", ") || "none"}; ${got.share ?? "not read"}${fact}${got.replaced ? ", replaced the older fact" : ""}`;
}
