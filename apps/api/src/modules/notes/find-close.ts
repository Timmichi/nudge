// Lines close in meaning to a search (specs/015-notes, "Searching notes"): the ones the words didn't find. A line's numbers
// come from the pass in ai/note-vectors.ts, the search's from Voyage AI, and they're compared here, in code.
import type pg from "pg";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import { asSent, MAY_GO } from "../ai/note-vectors.js";
import { MADE_BY, numbersFor, VoyageError, type Voyage } from "../ai/voyage.js";
import { anywhere, LINES_IN_REACH, type FoundLine } from "./find.js";
import { LINE_COLUMNS } from "./pages.js";

export interface CloseFinder {
  // Up to 10 of your lines close in meaning to `search` and tagged to at least one of `friendIds` (when it has any):
  // those about all of them first, then the closest. None from a note that has a line with every word of `words`: the word
  // search shows that one. Empty when Voyage AI doesn't answer in time, or there's no key. Only for someone whose Allow
  // covers Voyage AI (Account.searchConsent): it's sent the search.
  closeLines(userId: string, search: string, words: string[], friendIds: string[]): Promise<FoundLine[]>;
}

const WAIT_MS = 1000;
const MOST = 10;
// Cosine: 1 is the same meaning, 0 none in common. A guess until it's checked with real answers (tasks, M5).
const FLOOR = 0.4;

const dot = (a: Int8Array, b: Int8Array): number => {
  let sum = 0;
  for (let i = 0; i < a.length; i += 1) sum += (a[i] ?? 0) * (b[i] ?? 0);
  return sum;
};

// `failed` hears of a problem on our side (the request couldn't be logged), which no search shows. Voyage AI's own failures
// are in ai_calls.
export function createCloseFinder(pool: pg.Pool, voyage: Voyage | null, failed: (message: string, reason: string) => void): CloseFinder {
  // The search's numbers, or null when there are none, whatever went wrong.
  const numbersOf = async (voyage: Voyage, userId: string, search: string): Promise<Int8Array | null> => {
    try {
      return (await numbersFor(voyage, pool, userId, [asSent(search)], "query", WAIT_MS))[0] ?? null;
    } catch (error) {
      if (!(error instanceof VoyageError)) {
        failed("getting the numbers for a Notes search failed", error instanceof Error ? `${error.name}: ${error.message}` : "unknown error");
      }
      return null;
    }
  };
  return {
    async closeLines(userId, search, words, friendIds) {
      if (voyage === null || soundsLikeCrisis(search)) return [];
      const [asked, numbered] = await Promise.all([
        numbersOf(voyage, userId, search),
        pool.query<{ id: string; aboutAll: boolean; vector: Buffer }>(
          `with reach as (${LINES_IN_REACH}),
           by_words as (select note_id from reach where text ilike all($3::text[]))
           select l.id::text, r.about_all as "aboutAll", v.vector
           from reach r join note_lines l on l.id = r.id and l.user_id = $1
           join note_line_vectors v on v.line_id = l.id and v.user_id = l.user_id and v.model = $2
           where r.note_id not in (select note_id from by_words) and ${MAY_GO}`,
          [userId, MADE_BY, words.map(anywhere), friendIds],
        ),
      ]);
      if (asked === null) return [];
      const size = Math.sqrt(dot(asked, asked));
      const close = numbered.rows
        .map(({ id, aboutAll, vector }) => {
          const line = new Int8Array(vector.buffer, vector.byteOffset, vector.length);
          return { id, aboutAll, closeness: dot(asked, line) / (size * Math.sqrt(dot(line, line))) };
        })
        .filter((l) => l.closeness >= FLOOR)
        .toSorted((a, b) => Number(b.aboutAll) - Number(a.aboutAll) || b.closeness - a.closeness)
        .slice(0, MOST);
      const lines = await pool.query<Omit<FoundLine, "aboutAll">>(
        `select ${LINE_COLUMNS}, n.id::text as "noteId", n.day::text as day
         from note_lines l join notes n on n.id = l.note_id
         where l.user_id = $1 and n.user_id = $1 and n.deleted_at is null and l.id = any($2::uuid[])`,
        [userId, close.map((l) => l.id)],
      );
      return close.flatMap(({ id, aboutAll }) => lines.rows.filter((l) => l.id === id).map((l) => ({ ...l, aboutAll })));
    },
  };
}
