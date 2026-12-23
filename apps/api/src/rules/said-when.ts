// What a sentence of Nudge's says besides its counts: the days it names, and your friends' names. The number check reads
// both (found-numbers.ts). Pure.
import { dayFor, MONTHS, WEEKDAYS } from "./day-words.js";

const either = (words: Iterable<string>): string => [...words].sort((a, b) => b.length - a.length).join("|");
const WEEKDAY = `(?:${either(WEEKDAYS.keys())})`;
const DATE = `(?:${either(MONTHS.keys())})\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?(?:,?\\s+\\d{4})?`;
const DAY = new RegExp(`\\b(?:${WEEKDAY},?\\s+${DATE}|${DATE}|(?:next |this )?${WEEKDAY}|today|tonight|tomorrow|the \\d{1,2}(?:st|nd|rd|th))\\b`, "gi");

// Each day named, as YYYY-MM-DD: "Friday" is the nearest one.
export const daysSaid = (sentence: string, today: string): string[] =>
  [...sentence.matchAll(DAY)].flatMap(([said]) => dayFor(said, today) ?? []);

const escaped = (text: string): string => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// The words with "Friend" for each of your friends' names ("Mike 3"). A name with a number beside it stays: it may be a
// date ("April 3", "12 June").
export const withoutNames = (text: string, names: string[]): string =>
  names.filter((name) => name !== "").reduce((left, name) => left.replaceAll(new RegExp(`(?<![\\p{L}\\p{N}]|\\d(?:st|nd|rd|th)?\\s+(?:of\\s+)?)${escaped(name.replaceAll("’", "'"))}(?![\\p{L}\\p{N}]|\\s+\\d)`, "gu"), "Friend"), text);
