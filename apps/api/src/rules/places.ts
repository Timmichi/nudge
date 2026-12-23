// Times in another place (specs/010-nudge-agent, "Times in another place"): Tim, in California, wanted to call Rachel
// "before 12 AM for her", in Philly (staging, 2026-12-22). Code knows the time zones of the places people name most, and
// works out every time in them, so the model never does the sums for a card. Pure: plain values in and out.
import { addDays } from "./today.js";
import { localAt, momentOf, promiseMoment } from "./reminders.js";
import { timesIn } from "./day-words.js";

// A place someone named, as written, and its time zone; `yours` when you put yourself there ("I'm in Chicago").
export interface Place {
  said: string;
  timeZone: string;
  yours: boolean;
}

// Places by the words people use for them, in lower case. Only places with one time zone; a word that is often
// something else ("jersey", "central", "LA" in lower case) or two places ("Portland", Oregon or Maine) isn't here.
const ZONES: Record<string, string[]> = {
  "America/New_York": [
    "new york", "new york city", "brooklyn", "manhattan", "queens", "philly", "philadelphia", "boston", "washington dc",
    "miami", "orlando", "atlanta", "new jersey", "new england", "nyc", "pittsburgh", "baltimore", "charlotte", "detroit", "east coast",
    "eastern time",
  ],
  "America/Toronto": ["toronto", "montreal", "ottawa", "london, ontario"],
  "America/Chicago": ["chicago", "texas", "dallas", "houston", "austin", "nashville", "minneapolis", "new orleans", "paris, texas", "central time"],
  "America/Denver": ["denver", "colorado", "utah", "salt lake city", "mountain time"],
  "America/Phoenix": ["phoenix", "arizona"],
  "America/Los_Angeles": [
    "california", "los angeles", "san francisco", "bay area", "san diego", "seattle", "las vegas", "vegas",
    "west coast", "pacific time", "sf",
  ],
  "America/Anchorage": ["alaska", "anchorage"],
  "Pacific/Honolulu": ["hawaii", "honolulu"],
  "America/Mexico_City": ["mexico city"],
  "Europe/London": ["london", "england", "scotland", "uk"],
  "Europe/Dublin": ["dublin", "ireland"],
  "Europe/Lisbon": ["lisbon", "portugal"],
  "Europe/Paris": ["paris", "france"],
  "Europe/Madrid": ["madrid", "barcelona", "spain"],
  "Europe/Berlin": ["berlin", "germany"],
  "Europe/Amsterdam": ["amsterdam"],
  "Europe/Rome": ["rome", "italy"],
  "Asia/Kolkata": ["india", "mumbai", "delhi", "bangalore"],
  "Asia/Singapore": ["singapore"],
  "Asia/Manila": ["manila", "philippines"],
  "Asia/Shanghai": ["china", "shanghai", "beijing"],
  "Asia/Hong_Kong": ["hong kong"],
  "Asia/Seoul": ["seoul", "korea"],
  "Asia/Tokyo": ["tokyo", "japan"],
  "Australia/Sydney": ["sydney", "melbourne"],
};
// Words with a place's name inside them that aren't one.
const NOT_PLACES = ["little italy", "drag queens"];
// Short names, only as written in capitals ("NY", "LA", "ET"): in lower case "la" and "et" are other words. "CT"
// (Connecticut) and "PT" (physical therapy) are clocks only after a time (CLOCK_WORDS).
const CAPITALS: Record<string, string[]> = {
  "America/New_York": ["NY", "DC", "ET", "EST", "EDT"],
  "America/Chicago": ["CST", "CDT"],
  "America/Denver": ["MT", "MST", "MDT"],
  "America/Los_Angeles": ["LA", "PST", "PDT"],
};

const escaped = (text: string): string => text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const wholeWord = (word: string, flags: string): RegExp => new RegExp(`(?<![\\p{L}\\p{N}])${escaped(word)}(?![\\p{L}\\p{N}])`, flags);
const NAMES: { word: string; timeZone: string | null; pattern: RegExp }[] = [
  ...NOT_PLACES.map((word) => ({ word, timeZone: null, pattern: wholeWord(word, "iu") })),
  ...Object.entries(ZONES).flatMap(([timeZone, words]) => words.map((word) => ({ word, timeZone, pattern: wholeWord(word, "iu") }))),
  ...Object.entries(CAPITALS).flatMap(([timeZone, words]) => words.map((word) => ({ word, timeZone, pattern: wholeWord(word, "u") }))),
  // Longest first, so "new york city" is read before "new york", and "new england" before "england".
].sort((a, b) => b.word.length - a.word.length);

// Words that put you in the place after them ("I'm in", "I'll be in", "I live in", "we're flying to", "my trip to").
const YOU_THERE = new RegExp(
  `(?:${[
    "\\b(?:i['’]?m|i am|we['’]?re|we are|i['’]?ll be|i will be|we['’]?ll be|we will be)\\s+(?:(?:still|now|currently|out|over|back|staying)\\s+)?(?:in|at|visiting|(?:going|flying|heading|headed|moving|traveling)\\s+to)",
    "\\b(?:i|we)\\s+(?:live in|land in|arrive in|fly to|moved to|(?:got|get) (?:to|in))",
    "\\b(?:my|our)\\s+(?:\\p{L}+\\s+)?(?:trip|flight|visit|move|vacation)\\s+(?:to|in)",
    "\\bhere\\s+in",
  ].join("|")})\\s+$`,
  "iu",
);

// Words that say you left the place after them, or come from it ("I'm from", "I got back from", "my flight from"): no
// one is there, so it's neither your place nor your friend's.
const YOU_LEFT = /(?:\b(?:i['’]?m|i am|we['’]?re|we are)\s+(?:(?:originally|just|now|back|home)\s+)*from|\b(?:i|we)(?:['’]ve)?\s+(?:just\s+)?(?:got|get|came|come)\s+(?:back\s+|home\s+)?from|\b(?:my|our)\s+(?:\p{L}+\s+)?(?:trip|flight|visit|move|vacation)\s+from)\s+$/iu;

// The places these words name, in the order first written, each once, or twice when you're there and someone else is
// too. A place that is one of `names` (a friend called Charlotte or Austin) isn't one.
export function placesIn(text: string, names: string[] = []): Place[] {
  const people = new Set(names.map((name) => name.toLowerCase()));
  const found: (Place & { at: number })[] = [];
  const taken: [number, number][] = [];
  for (const { timeZone, pattern } of NAMES)
    for (const match of text.matchAll(new RegExp(pattern.source, `${pattern.flags}g`))) {
      const [said] = match;
      const at = match.index;
      // Inside a longer name already read ("England" in "New England").
      if (taken.some(([from, to]) => at < to && at + said.length > from)) continue;
      taken.push([at, at + said.length]);
      if (timeZone === null || people.has(said.toLowerCase())) continue;
      const before = text.slice(Math.max(0, at - 40), at);
      if (YOU_LEFT.test(before)) continue;
      found.push({ said, timeZone, yours: YOU_THERE.test(before), at });
    }
  const inOrder = found.sort((a, b) => a.at - b.at).map(({ said, timeZone, yours }) => ({ said, timeZone, yours }));
  return eachOnce(inOrder);
}

// Each place once by name, or twice when it's both yours and theirs.
export const eachOnce = (places: Place[]): Place[] =>
  places.filter((p, i) => places.findIndex((q) => q.said.toLowerCase() === p.said.toLowerCase() && q.yours === p.yours) === i);

// Minutes a time zone is ahead of UTC at a moment.
const offsetAt = (timeZone: string, moment: Date): number => {
  const local = localAt(timeZone, moment);
  return Math.round((Date.parse(`${local.day}T${local.time}:00Z`) - moment.getTime()) / 60_000);
};

// What the model is told about a place: the time there now (HH:MM), how many hours it is ahead of you (behind when below
// 0), and the days in the next 60 when that changes (the US and Europe change their clocks weeks apart).
const CHANGES_WITHIN = 60;
export interface PlaceNow extends Place {
  now: string;
  hoursAhead: number;
  changes?: { from: string; hoursAhead: number }[];
}
export function placeNow(place: Place, yourZone: string, now: Date): PlaceNow {
  const aheadAt = (moment: Date): number => (offsetAt(place.timeZone, moment) - offsetAt(yourZone, moment)) / 60;
  const hoursAhead = aheadAt(now);
  const today = localAt(yourZone, now).day;
  const changes: { from: string; hoursAhead: number }[] = [];
  for (let n = 1; n <= CHANGES_WITHIN && place.timeZone !== yourZone; n++) {
    const from = addDays(today, n);
    const then = aheadAt(new Date(`${from}T12:00:00Z`));
    if (then !== (changes.at(-1)?.hoursAhead ?? hoursAhead)) changes.push({ from, hoursAhead: then });
  }
  return { ...place, now: localAt(place.timeZone, now).time, hoursAhead, ...(changes.length === 0 ? {} : { changes }) };
}

// Zone words that name a clock only at the end of a time ("8pm eastern", "8 PM PT"); anywhere else they're other words
// ("Central Park", "PT at 5").
const CLOCK_WORDS: { timeZone: string; pattern: RegExp }[] = [
  ...Object.entries({
    "America/New_York": "eastern",
    "America/Chicago": "central",
    "America/Denver": "mountain",
    "America/Los_Angeles": "pacific",
  }).map(([timeZone, word]) => ({ timeZone, pattern: wholeWord(word, "iu") })),
  { timeZone: "America/Chicago", pattern: wholeWord("CT", "u") },
  { timeZone: "America/Los_Angeles", pattern: wholeWord("PT", "u") },
];

// Words around a time that make it a guess ("after 8 PM", "like 10 PM", "any time before 12 AM").
const AROUND = /^(?:(?:(?:some|any)\s?time|after|before|by|until|till|past|from|no later than|not before|like|maybe|probably|about|around|roughly)\s+)+/iu;
const timesAround = (clock: string): string[] => timesIn(clock.replace(AROUND, ""));

// Time words ending in a place ("9pm Philly time", "midnight in Philly", "8 PM ET", "8pm eastern"): the words before
// it and the place's zone; null when they don't end in one. "7 at Grand Central" doesn't: only a time goes before
// "central" the clock.
function placeAtEnd(words: string, people: Set<string>): { before: string; timeZone: string } | null {
  for (const { timeZone, pattern } of [...NAMES, ...CLOCK_WORDS]) {
    const found = new RegExp(`(${pattern.source})(?:\\s+time)?$`, pattern.flags).exec(words);
    if (found === null || people.has((found[1] ?? "").toLowerCase())) continue;
    if (timeZone === null) return null;
    const before = words.slice(0, found.index).replace(/(?:[\s,]+in)?[\s,]*$/iu, "");
    if (CLOCK_WORDS.some((c) => c.pattern === pattern) && timesAround(before).length === 0) continue;
    return before === "" ? null : { before, timeZone };
  }
  return null;
}

// The clock words left once whose clock it is has been taken off either end ("10 PM for her in Philly", "3pm London time
// for him", "her 10 PM", "10 PM James' time"), with the zone named, and whether they say it's someone else's. "7 there"
// and "8pm for Sam" may only be where the plan is, or who it's for: "maybe".
function clockOf(said: string, names: string[]): { clock: string; timeZone: string | null; theirs: "yes" | "maybe" | null } {
  const people = new Set(names.map((name) => name.toLowerCase()));
  const named = names.map(escaped).join("|");
  const owner = `(?:her|his|their${named === "" ? "" : `|(?:${named})['’]s?`})`;
  const them = `(?:her|him|them${named === "" ? "" : `|${named}`})`;
  const atEnd = new RegExp(`[\\s,]+(?:(${owner}\\s+time)|for\\s+${them}|(?:over\\s+)?there)$`, "iu");
  const atStart = new RegExp(`^${owner}\\s+(?=\\S)`, "iu");
  let clock = said.trim();
  let timeZone: string | null = null;
  let theirs: "yes" | "maybe" | null = null;
  for (;;) {
    const place = placeAtEnd(clock, people);
    const person = place === null ? atEnd.exec(clock) : null;
    if (place !== null) {
      timeZone ??= place.timeZone;
      clock = place.before;
    } else if (person !== null) {
      theirs = person[1] !== undefined || theirs === "yes" ? "yes" : "maybe";
      clock = clock.slice(0, person.index);
    } else break;
  }
  const first = atStart.exec(clock);
  return first === null ? { clock, timeZone, theirs } : { clock: clock.slice(first[0].length), timeZone, theirs: "yes" };
}

// Whose zone "her time" is: the one other place's in the nearest words that name one; none when they name two zones.
function theirZone(nearest: Place[][]): string | null {
  const others = nearest.map((places) => places.filter((p) => !p.yours)).find((places) => places.length > 0) ?? [];
  const [zone, ...more] = new Set(others.map((p) => p.timeZone));
  return zone === undefined || more.length > 0 ? null : zone;
}

// "10pm Bali time": a clock code doesn't know. "10pm My time" is yours, and "7 PM dinner time" is no clock.
const OTHER_CLOCK = /(?:\d|[Nn]oon|[Mm]idnight).*\s(?!(?:My|Our|Your|This|Same|Local|The)\s)\p{Lu}\S*\s+[Tt]ime$/u;

export interface OnYourClock {
  readings: { day: string | null; time: string }[];
  guessed: boolean;
}

// A time said on another place's clock ("12 AM her time", "9pm Philly time", "8 PM ET"), on yours: each reading of the
// clock words on `day` there, as your day and time (HH:MM), which can be the day before or after. `nearest`: the places
// in your message, then the turns, then the friend's notes; `names`: your friends'. "unknown" when code can't place the
// clock ("her time" with no other place named, or two; no day to work it out on); null when the words are on your own.
export function onYourClock(said: string, day: string | null, nearest: Place[][], yourZone: string, names: string[] = []): OnYourClock | "unknown" | null {
  const { clock, timeZone, theirs } = clockOf(said, names);
  if (timeZone === null && theirs === null) return OTHER_CLOCK.test(said.trim()) ? "unknown" : null;
  // "7 there" is another clock only when the chat itself names the place: an old city in a note isn't it.
  const zone = timeZone ?? theirZone(theirs === "maybe" ? nearest.slice(0, 2) : nearest);
  if (zone === null) return theirs === "maybe" ? null : "unknown";
  const exact = timesIn(clock);
  const guessed = exact.length === 0;
  const times = guessed ? timesAround(clock) : exact;
  // Where you'll be yourself ("I'll be in Chicago, dinner at 7 PM Chicago time"), your phone will be on that clock.
  // The chat's words win over an old note's, and a place named again ("Chicago time") is still the one you're in.
  const inZone = (places: Place[]) => places.filter((p) => p.timeZone === zone);
  const inChat = inZone(nearest.slice(0, 2).flat());
  const there = inChat.length > 0 ? inChat : inZone(nearest.slice(2).flat());
  const youThere = there.length > 0 && there.every((p) => p.yours || there.some((q) => q.yours && q.said.toLowerCase() === p.said.toLowerCase()));
  if (zone === yourZone || youThere) return { readings: times.map((time) => ({ day, time })), guessed };
  if (day === null) return "unknown";
  const readings = times.map((time) => {
    const yours = localAt(yourZone, momentOf(zone, promiseMoment(day, time)));
    // Your day runs until 3 AM.
    return { day: yours.time < "03:00" ? addDays(yours.day, -1) : yours.day, time: yours.time };
  });
  return { readings, guessed };
}

// Details without the line code added for a time it couldn't place ("Time: 10 PM her time"), so a time set or changed
// later doesn't leave the old one behind.
export function withoutTimeLine(details: string, names: string[]): string {
  const line = /(?:^|\n)Time: ([^\n]+)$/u.exec(details);
  return line === null || onYourClock(line[1] ?? "", null, [], "UTC", names) !== "unknown" ? details : details.slice(0, line.index);
}
