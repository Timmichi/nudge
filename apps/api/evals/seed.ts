// What a case has saved before its message that the app's own calls can't make: old note lines, with what the reading
// call would have added (its share, date or fact), and promises already answered. Straight into the evals' own database.
import { randomUUID } from "node:crypto";
import type pg from "pg";
import { promised } from "../test/support/look-ups.js";
import { addDays } from "./checks.js";
import type { Account } from "./client.js";

export interface SavedLine {
  // "me" for a Me line.
  friend: string;
  line: string;
  writtenDaysAgo: number;
  // Not read yet, so private, when left out.
  share?: "open" | "them" | "private";
  // In What Nudge knows.
  fact?: true;
  // Its date, in days from the case's today; guessed when not `sure`.
  on?: { from: number; to?: number; span: "day" | "days" | "week"; sure: boolean };
}
export interface SavedPromise {
  friend: string;
  what: string;
  daysAgo: number;
  state: "done" | "missed";
}

export async function saveLines(pool: pg.Pool, account: Account, lines: SavedLine[]): Promise<void> {
  const pages = new Map<number, string>();
  for (const [position, { friend, line, writtenDaysAgo, share, fact, on }] of lines.entries()) {
    const written = addDays(account.today(), -writtenDaysAgo);
    const page = pages.get(writtenDaysAgo) ?? randomUUID();
    if (!pages.has(writtenDaysAgo)) await pool.query("insert into notes (id, user_id, day) values ($1, $2, $3)", [page, account.id, written]);
    pages.set(writtenDaysAgo, page);
    const id = randomUUID();
    await pool.query(
      "insert into note_lines (id, note_id, user_id, position, text, written_on, share, known, about_me, read_at) values ($1, $2, $3, $4, $5, $6, $7, $8, $9, now())",
      [id, page, account.id, position, line, written, share ?? null, fact === true ? "nudge" : null, friend === "me" ? "you" : null],
    );
    if (friend !== "me") await pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'you')", [page, account.id, id, account.friend(friend)]);
    if (on !== undefined) {
      await pool.query(
        "insert into note_line_dates (line_id, user_id, place, starts_on, ends_on, span, words, state) values ($1, $2, 1, $3, $4, $5, 'words', $6)",
        [id, account.id, addDays(account.today(), on.from), on.to === undefined ? null : addDays(account.today(), on.to), on.span, on.sure ? "read" : "guessed"],
      );
    }
  }
}

export async function savePromises(pool: pg.Pool, account: Account, promises: SavedPromise[]): Promise<void> {
  if (promises.length === 0) return;
  // Their rhythm counts from the day they were added, so before the first promise.
  await pool.query("update friends set created_at = created_at - make_interval(days => $1) where user_id = $2", [Math.max(...promises.map((p) => p.daysAgo)) + 1, account.id]);
  for (const { friend, what, daysAgo, state } of promises) await promised(pool, account, addDays(account.today(), -daysAgo), what, [[account.friend(friend), state]]);
}
