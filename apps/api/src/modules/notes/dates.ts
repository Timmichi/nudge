// A note line's dates by code (specs/015-notes, tasks S4): datesIn reads the line's words against the day it was
// written, guessed for vague words. A date already on the line stays as it is (confirmed, fixed or removed with No
// date) while its words are still there and mean the same: "on Friday" and "Friday" are the same words, so a removed
// date never comes back from them; "Jan 1" isn't in "Jan 12", and "Tuesday" inside "next Tuesday" is read again.
// Chips go in the order their words come; a line keeps at most 2 dates, removed ones included, so a third is left off.
// Never logs the words.
import { dateCore, datesIn, type FoundDate } from "../../rules/line-dates.js";
import type { Db } from "./pages.js";

// note_line_dates.words holds at most 200 characters.
const MOST_WORD_CHARS = 200;
const MOST_DATES = 2;

interface DateRow {
  starts_on: string;
  ends_on: string | null;
  span: string;
  words: string;
  state: string;
  // Where its words sit in the line now.
  at: number;
}

const escaped = (text: string): string => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
// Where the words are in the text as whole words, any case, or -1.
const wholeWordsAt = (text: string, words: string): number =>
  new RegExp(`(?<![\\p{L}\\p{N}])${escaped(words)}(?![\\p{L}\\p{N}])`, "iu").exec(text)?.index ?? -1;
const covers = (date: FoundDate, at: number, length: number): boolean => date.at <= at && at + length <= date.at + date.words.length;
const overlaps = (row: DateRow, date: FoundDate): boolean => row.at < date.at + date.words.length && date.at < row.at + row.words.length;

// Dates a new or changed line by its words, written on `writtenOn`.
export async function dateByCode(db: Db, userId: string, lineId: string, text: string, writtenOn: string): Promise<void> {
  const found = datesIn(text, writtenOn, Infinity);
  const rows = await datesOf(db, userId, lineId);
  const kept = rows.flatMap((row): DateRow[] => {
    const same = found.find((date) => dateCore(date.words) === dateCore(row.words));
    // Kept with the words as the line now says them ("Jan 3 - 10" for "Jan 3 to 10"), so they can still be found in it.
    if (same !== undefined) return [{ ...row, words: same.words, at: same.at }];
    const at = wholeWordsAt(text, row.words);
    // Gone, or now part of other date words ("Tuesday" in "next Tuesday").
    return at === -1 || found.some((date) => covers(date, at, row.words.length)) ? [] : [{ ...row, at }];
  });
  await placeDates(db, userId, lineId, kept, found);
}

// Adds dates read from words already picked out (the reading call's), keeping every date already on the line.
export async function addDates(db: Db, userId: string, lineId: string, text: string, found: FoundDate[]): Promise<void> {
  const rows = await datesOf(db, userId, lineId);
  const kept = rows.map((row) => ({ ...row, at: Math.max(0, wholeWordsAt(text, row.words)) }));
  await placeDates(db, userId, lineId, kept, found);
}

// Where the date words are in the line, as whole words, or null when the line doesn't say them.
export function foundAt(text: string, words: string): number | null {
  const at = wholeWordsAt(text, words);
  return at === -1 ? null : at;
}

async function datesOf(db: Db, userId: string, lineId: string): Promise<Omit<DateRow, "at">[]> {
  const found = await db.query<Omit<DateRow, "at">>(
    "select starts_on::text, ends_on::text, span, words, state from note_line_dates where line_id = $1 and user_id = $2 order by place",
    [lineId, userId],
  );
  return found.rows;
}

// The line's dates from now on: the kept ones, then new ones whose words aren't a kept date's, up to 2, numbered in
// the order their words come. Written afresh, so two dates can swap places.
async function placeDates(db: Db, userId: string, lineId: string, kept: DateRow[], found: FoundDate[]): Promise<void> {
  const added = found
    .filter((date) => Array.from(date.words).length <= MOST_WORD_CHARS)
    .filter((date) => !kept.some((row) => dateCore(row.words) === dateCore(date.words) || overlaps(row, date)))
    .slice(0, Math.max(0, MOST_DATES - kept.length))
    .map((date) => ({ starts_on: date.startsOn, ends_on: date.endsOn, span: date.span, words: date.words, state: date.sure ? "read" : "guessed", at: date.at }));
  const dates = [...kept, ...added].sort((x, y) => x.at - y.at);
  await db.query("delete from note_line_dates where line_id = $1 and user_id = $2", [lineId, userId]);
  for (const [i, date] of dates.entries()) {
    await db.query(
      `insert into note_line_dates (line_id, user_id, place, starts_on, ends_on, span, words, state)
       values ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [lineId, userId, i + 1, date.starts_on, date.ends_on, date.span, date.words, date.state],
    );
  }
}
