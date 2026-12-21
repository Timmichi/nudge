// A note line's dates by code (specs/015-notes, tasks S4): datesIn reads the line's words against the day it was
// written, and each date found goes in a free place (1 or 2), guessed for vague words. A date already on the line from
// the same words is kept as it is: confirmed, fixed or removed (No date), so the same words never bring a removed
// date back. Never logs the words.
import { datesIn } from "../../rules/line-dates.js";
import type { Db } from "./pages.js";

// note_line_dates.words holds at most 200 characters.
const MOST_WORD_CHARS = 200;

export async function dateByCode(db: Db, userId: string, lineId: string, text: string, writtenOn: string): Promise<void> {
  const kept = (
    await db.query<{ place: number; words: string }>("select place, lower(words) as words from note_line_dates where line_id = $1 and user_id = $2", [
      lineId,
      userId,
    ])
  ).rows;
  const free = [1, 2].filter((place) => !kept.some((k) => k.place === place));
  for (const date of datesIn(text, writtenOn)) {
    const words = date.words.toLowerCase();
    // "on Friday" where "Friday" was dated (or removed) is the same date.
    if (kept.some((k) => words.includes(k.words) || k.words.includes(words))) continue;
    if (Array.from(date.words).length > MOST_WORD_CHARS) continue;
    const place = free.shift();
    if (place === undefined) return;
    await db.query(
      `insert into note_line_dates (line_id, user_id, place, starts_on, ends_on, span, words, state)
       values ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [lineId, userId, place, date.startsOn, date.endsOn, date.span, date.words, date.sure ? "read" : "guessed"],
    );
  }
}
