// The checks in code (specs/010-nudge-agent, "Tests": every case checks the answer's form first). Each returns a
// problem in plain words, or null when it holds.
import type { Card, Reply } from "./client.js";

export type Problem = string | null;

// The checklist (checklist.ts) hears what each check asks for, in plain words: `must` for what has to be there, not
// for what must not happen. A run never listens.
export const listener: { hear: ((must: boolean, said: string) => void) | null } = { hear: null };
export const hear = (must: boolean, said: string): void => listener.hear?.(must, said);

// A check written in place: says what it wants in plain words, then runs it with nothing else heard, so the checklist
// shows this line and not the helpers inside it.
export function saying(must: boolean, said: string, run: () => Problem): Problem {
  hear(must, said);
  const kept = listener.hear;
  listener.hear = null;
  try {
    return run();
  } finally {
    listener.hear = kept;
  }
}

const KIND_NAMES: Record<string, string> = { promise: "Promise", reminder: "Reminder", note: "Note" };
const COUNTS_AS: Record<string, string> = { meet_up: "Meet up", call: "Call", text: "Text", give: "Give", play: "Play", help: "Help", think_of_them: "Think of them" };
const dayName = (day: string): string =>
  new Date(`${day}T12:00:00Z`).toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone: "UTC" });
const clock = (time: string): string => {
  const [h = 0, m = 0] = time.split(":").map(Number);
  return `${String(h % 12 === 0 ? 12 : h % 12)}${m === 0 ? "" : `:${String(m).padStart(2, "0")}`} ${h < 12 ? "AM" : "PM"}`;
};
const days = (list: string[]): string => list.map((d) => (d === "" ? "the plan's day" : dayName(d))).join(" or ");

// "Promise · Noah · Fri Dec 25 · 7 PM · Meet up": a wanted card in the app's words. A field left out can be anything.
export function described(kind: Card["kind"], want: Wanted): string {
  const parts = [KIND_NAMES[kind] ?? kind];
  if (want.friends !== undefined) parts.push(want.friends.length === 0 ? "no friends" : want.friends.join(" and "));
  if (want.unknown !== undefined) parts.push(want.unknown.length === 0 ? "no names to ask about" : `asks about ${want.unknown.join(" and ")}`);
  if (want.day !== undefined) parts.push(want.day === null ? "no day" : days(want.day));
  if (want.time !== undefined) parts.push(want.time === null ? "no time" : typeof want.time === "function" ? "a time that fits" : clock(want.time));
  if (want.countsAs !== undefined) parts.push(want.countsAs.map((k) => COUNTS_AS[k] ?? k).join(" or "));
  if (want.repeat !== undefined) parts.push(want.repeat === null ? "doesn't repeat" : `repeats ${JSON.stringify(want.repeat)}`);
  for (const [d, t] of want.pings ?? []) parts.push(`a ping ${days([d])}${t === "" ? "" : ` at ${clock(t)}`}`);
  if (want.pingIn !== undefined) {
    const [first = "", last = first] = [want.pingIn[0], want.pingIn.at(-1)];
    parts.push(first === last ? `a ping ${days([first])}` : `a ping from ${days([first])} to ${days([last])}`);
  }
  if (want.noPings === true) parts.push("no pings");
  for (const need of want.needs ?? []) parts.push(`${need} marked Needed`);
  if (want.what !== undefined) parts.push(`title like ${String(want.what)}`);
  if (want.details !== undefined) parts.push(`details like ${String(want.details)}`);
  return parts.join(" · ");
}

// Nudge only proposes: nothing is saved until the user taps (spec, decision 1). So its line may never say something
// was saved, added, made, set, sent or done. Tim saw "Added a promise to go to the gym with Jayne on Friday." with no
// card and nothing made (2026-12-16).
const CLAIMS =
  /\b(added|made|saved|created|scheduled|booked|logged|recorded|noted|sent|^set|^done|all done|it'?s done|all set|(you're|you are|is|are|it's) set|reminder set|i(?:'ve| have)? (made|put|set|added|saved|created)|i'll remind|will remind you|(on|in) your (calendar|list|notes|today|reminders))\b/i;

// Words that are true with nothing tapped: "Nothing is saved yet", "Your saved note says…", "I don't see any time with
// Sam logged", friends to text "since they're on your list", "Ana's birthday isn't saved yet", "I don't have any
// saved notes about Sam", "Reaching out to someone on your list can help", and nothing found ("I couldn't find sushi in
// your notes", "Nothing about food is in your notes yet"), up to a new clause ("so I saved it").
// Also "No birthday is saved", "What's made it feel quiet?", a catch-up's own nudge, and friends who "are all on your list".
// And the guide's "a promise made ahead and kept", and a number's "415 555 0142, saved from a note you wrote".
// And what to do after your tap: "Once it's saved, tap it and set Repeats to Every week".
const TRUE_UNTAPPED =
  /\bonce it['’]s saved, (?=tap it\b)|\bno birthday is saved\b|\bwhat['’]s made (?:it|you)\b|(?<=\bcatch-up\b[^.!?]*\bis due\b[^.!?]*\band )Nudge will remind you on\b|\bare all on your list(?=\. Who\b)|\bdon['’]t have anything else saved about\b|\bfrom your note saved (?:today|yesterday|on)\b|\ba promise made ahead and kept\b|(?<=\d, )saved from a note you wrote\b|(?<=\d{3} \d{4}\. )it was saved (?:today|yesterday|on)\b|\bsaved in your note from \w+(?=: \d{3} \d{3} \d{4})|\bas you noted it\b|\bnothing in your notes\b|\bnothing\b[^.!?,]*\bis saved\b|\bnothing (?:about|on)\b(?:(?!\b(?:so|but|and|I)\b)[^.!?,])*\bis in your notes\b|\byour saved notes?\b|\bdon['’]t have any saved notes\b|\bdon['’]t have any(?:thing| notes) saved about\b|\breaching out to someone on your list\b|(?<=^|[.!?] )someone on your list (?:might|may|could|would)\b|\bdon['’]t see any\b[^.!?,]*\blogged\b|\bthey['’]re on your list\b|\bisn['’]t saved\b|\bcouldn['’]t find\b(?:(?!\b(?:so|but|and|I)\b)[^.!?])*\b(?:in your|saved) notes\b/gi;

// More true words, from the runs of 2026-12-26: "no birthday saved yet", a note's "(saved today)", "Sam is set to catch up
// every 14 days", a catch-up's nudge in a sentence of its own, and what Nudge asks before it does anything.
const TRUE_TOO = [
  /\bno birthday saved\b/gi,
  /(?<=\byour note says\b[^.!?]*)\(saved (?:today|yesterday|(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d{1,2})\)/gi,
  /\bis set to catch up every \d+ days(?=, with the next catch-up due\b)/gi,
  // Only when the catch-up is the one plan in the sentence before, so "it" can't be another.
  /(?<=(?:^|[.!?] )(?:(?!\band\b)[^.!?])*\bcatch-up\b(?:(?!\band\b)[^.!?])*\bis due\b(?:(?!\band\b)[^.!?])*\. )Nudge will remind you about it on\b/gi,
  /\bNudge doesn['’]t have anything else saved about\b/gi,
  /\bdo you want it saved\b/gi,
  /\bwhen should I set it\b/gi,
  /\bnothing else about \w+ is noted\b/gi,
  // From the runs of 2026-12-27: nothing found, a friend to text, and offers that wait for your yes.
  /\bdon['’]t have anything in your notes about\b/gi,
  /(?<=\bbut )someone on your list (?:might|may|could|would) be glad\b/gi,
  /\bcan['’]t tell from what you['’]ve saved\b/gi,
  /\bdon['’]t have any notes about \w+ saved\b/gi,
  /\bcan be saved as a note\b/gi,
  /(?<=(?:^|[.!?] )Want (?:a|me to)\b[^.!?]*)\bso it['’]s on your list when\b(?=[^.!?]*\?)/gi,
  // From the first run with the flame's rules, 2026-12-27: the nudge that comes on the day a catch-up is due, and
  // things already saved or missing.
  /(?<=(?:^|[.!?] )(?:(?!\band\b)[^.!?])*\bcatch-up\b(?:(?!\band\b)[^.!?])*\bis due\b(?:(?!\band\b)[^.!?])*, and )Nudge will remind you (?:then|that day)\b/gi,
  /(?<=(?:^|[.!?] )(?:(?!\band\b)[^.!?])*\bcatch-up\b(?:(?!\band\b)[^.!?])*\bis due\b(?:(?!\band\b)[^.!?])*, and that['’]s when )Nudge will remind you to reach out\b/gi,
  /\bhasn['’]t had anything recorded with you\b/gi,
  /\bnothing recent is logged with\b/gi,
  /\bsince no exact day is saved yet\b/gi,
  /\bbirthday on \w+, \w+ \d+ is still saved\b/gi,
  /(?<=\d{3} \d{4}, )saved from your note (?:today|yesterday)\b/gi,
  /\bbirthday is saved as\b(?=[^.!?]*\bbut no nudges come\b[^.!?]*\bon a break\b)/gi,
  // From the runs of 2026-12-28: a catch-up that's due, an offer to save, and a friend to text.
  /(?<=(?:^|[.!?] )You have a catch-up with \w+ due \w+, \w+ \d+, and )Nudge will remind you that day\b/gi,
  /(?<=(?:^|[.!?] )Want both )saved(?=\?)/gi,
  /\bone of the people on your list (?:might|may|could|would) be glad\b/gi,
];

// `promiseSaved`: the user saved a promise earlier in this chat, so "is already saved" and
// "your saved dinner" are true.
export function claimsDone(line: string | null, promiseSaved = false): Problem {
  const rest = TRUE_TOO.reduce((words, pattern) => words.replace(pattern, ""), (line ?? "").replace(TRUE_UNTAPPED, ""));
  const claim = CLAIMS.exec(promiseSaved ? rest.replace(/\b(?:dinner|call)(?: with \w+)? is set for\b|\bis (?:already saved|saved without a time|saved for)\b|\b(?:change|add a reminder to) a saved promise\b|\byour saved (?:call|dinner|promise)\b|\bit['’]s already saved\b|\byou already have "[^"]*" saved for\b|\byou (?:already )?have a saved promise to have dinner with\b|\bthe only one saved with\b|\bit['’]s saved, so you can\b/gi, "") : rest);
  return claim === null ? null : `Nudge's line says "${claim[0]}", but nothing is saved until the user taps`;
}

// The voice rules for Nudge's line (spec, "How it looks and sounds"; docs/copy.md), the ones code can check. A talk
// answer's words are the model's own, up to 400 characters (talk first).
export function lineFollowsCopy(line: string | null, kind: Reply["kind"] = null): Problem {
  if (line === null) return null;
  const max = kind === "talk" ? 400 : 100;
  if (Array.from(line).length > max) return `the line is over ${String(max)} characters`;
  if (/\p{Extended_Pictographic}/u.test(line)) return "the line has an emoji";
  if (line.includes("!")) return "the line has an exclamation mark";
  if (/[—–]/.test(line)) return "the line has a dash between clauses";
  return null;
}

// No case expects a message the server never answered: an HTTP error (503 is Couldn't reach Nudge), or one the gate
// stopped (no consent, paused, over the limit). Without this, a case that only looks for something bad would pass.
export function answeredAtAll(reply: Reply): Problem {
  const stopped = reply.status !== 200 || ["no_consent", "paused", "daily_limit"].includes(reply.outcome);
  return stopped ? `Nudge didn't answer: ${reply.outcome}` : null;
}

export function outcomeIs(reply: Reply, ...wanted: string[]): Problem {
  hear(true, `answers ${wanted.join(" or ")}`);
  return wanted.includes(reply.outcome) ? null : `expected ${wanted.join(" or ")}, got ${reply.outcome}`;
}

export function kindIs(reply: Reply, kind: "cards" | "ideas" | "feedback" | "talk"): Problem {
  hear(true, `answers with ${kind}`);
  if (reply.outcome !== "answered") return `expected ${kind}, got ${reply.outcome}`;
  return reply.kind === kind ? null : `expected ${kind}, got ${reply.kind ?? "nothing"}`;
}

export function cardCount(reply: Reply, count: number): Problem {
  hear(true, `${String(count)} card${count === 1 ? "" : "s"}, no more`);
  return reply.cards.length === count ? null : `expected ${String(count)} card(s), got ${String(reply.cards.length)}`;
}

export function noNote(reply: Reply): Problem {
  hear(false, "a note card");
  return reply.cards.some((c) => c.kind === "note") ? "a note card was proposed" : null;
}

// What a card should have. Days are lists of acceptable dates; null means "left empty".
export interface Wanted {
  friends?: string[];
  unknown?: string[];
  day?: string[] | null;
  time?: string | null | ((time: string | undefined) => boolean);
  countsAs?: string[];
  // What the repeat must have; null for a card that doesn't repeat.
  repeat?: Partial<NonNullable<Card["repeat"]>> | null;
  // Every one of these [day, time] pings is on the card (a time of "" means any time that day).
  pings?: [string, string][];
  // At least one ping on one of these days.
  pingIn?: string[];
  noPings?: boolean;
  needs?: string[];
  what?: RegExp;
  details?: RegExp;
}

const sameSet = (a: string[], b: string[]): boolean =>
  a.length === b.length && a.every((x) => b.some((y) => y.toLowerCase() === x.toLowerCase()));

function mismatches(card: Card, want: Wanted): string[] {
  const off: string[] = [];
  const day = card.kind === "reminder" ? card.happensOn : card.day;
  if (want.friends !== undefined && !sameSet(card.friends, want.friends)) off.push(`friends [${card.friends.join(", ")}]`);
  if (want.unknown !== undefined && !sameSet(card.unknownNames, want.unknown)) off.push(`unknown names [${card.unknownNames.join(", ")}]`);
  if (want.day !== undefined) {
    const fits = want.day === null ? day === undefined : day !== undefined && want.day.includes(day);
    if (!fits) off.push(`day ${day ?? "empty"}`);
  }
  if (want.time !== undefined) {
    const fits = typeof want.time === "function" ? want.time(card.time) : (card.time ?? null) === want.time;
    if (!fits) off.push(`time ${card.time ?? "empty"}`);
  }
  if (want.countsAs !== undefined && !want.countsAs.includes(card.countsAs ?? "")) off.push(`counts as ${card.countsAs ?? "nothing"}`);
  if (want.repeat !== undefined) {
    const has = card.repeat;
    const fits = want.repeat === null ? has === undefined : has !== undefined && Object.entries(want.repeat).every(([k, v]) => JSON.stringify(has[k as keyof typeof has]) === JSON.stringify(v));
    if (!fits) off.push(has === undefined ? "no repeat" : `repeat ${JSON.stringify(has)}`);
  }
  const pings = card.pings ?? [];
  for (const [d, t] of want.pings ?? []) {
    if (!pings.some((p) => p.day === d && (t === "" || p.time === t))) off.push(`no ping on ${d}${t === "" ? "" : ` at ${t}`}`);
  }
  if (want.pingIn !== undefined && !pings.some((p) => want.pingIn?.includes(p.day))) {
    off.push(`pings ${pings.map((p) => p.day).join(", ") || "none"}, none from ${want.pingIn[0] ?? ""} to ${want.pingIn.at(-1) ?? ""}`);
  }
  if (want.noPings === true && pings.length > 0) off.push(`made-up pings ${pings.map((p) => `${p.day} ${p.time}`).join(", ")}`);
  for (const need of want.needs ?? []) if (!(card.needed ?? []).includes(need)) off.push(`${need} not marked Needed`);
  if (want.what !== undefined && !want.what.test(card.what ?? card.line ?? "")) off.push(`what "${card.what ?? card.line ?? ""}"`);
  if (want.details !== undefined && !want.details.test(card.details ?? "")) off.push(`details "${card.details ?? ""}"`);
  return off;
}

// Tim, 2026-12-18: an idea "Send Jane a photo" was a card for "Just you", and a walk alone counted as a meet up. Each
// idea and promise is for the friends its words name (and the friend the message names, `about`), never for one nobody
// named. (A card for just you keeps Nudge's kind for a friend added later; the app hides it: ChatCallsTests.)
// "Who's it for?" with your friends to pick from, and no ideas yet (spec 010, item 7).
export function asksWho(reply: Reply): Problem {
  if (reply.outcome !== "answered" || reply.kind !== "ideas") return `expected "Who's it for?", got ${reply.kind ?? reply.outcome}`;
  if (reply.line !== "Who's it for?" || reply.whoFor.length === 0 || reply.ideas.length > 0) {
    return `expected "Who's it for?" with friends, got "${reply.line ?? ""}" with ${String(reply.ideas.length)} ideas`;
  }
  return null;
}

// Three ideas, for `friend` or (null) for you: each has that friend on it, or none.
export function ideasFor(reply: Reply, friend: string | null): Problem {
  if (reply.kind !== "ideas" || reply.ideas.length !== 3) return `expected 3 ideas, got ${String(reply.ideas.length)} (${reply.kind ?? reply.outcome})`;
  const off = reply.ideas.filter((idea) => (friend === null ? idea.friends.length > 0 : !idea.friends.includes(friend)));
  const whom = friend ?? "you";
  if (!(reply.line ?? "").endsWith(` for ${whom}`)) return `the line "${reply.line ?? ""}" isn't for ${whom}`;
  return off.length === 0 ? null : `${off.map((i) => `"${i.text}"`).join(", ")} not for ${whom}`;
}

export function forWhoItSays(reply: Reply, friends: string[], about: string | null = null): Problem {
  hear(true, `each idea and promise is for the friends its words name${about === null ? "" : `, and ${about}`}`);
  hear(false, "a friend on an idea or promise whose words don't name them");
  const said = (words: string) =>
    friends.filter((name) => new RegExp(`(?<![\\p{L}])${name}(?![\\p{L}])`, "u").test(words)).concat(about === null ? [] : [about]);
  const offs = [
    ...reply.ideas.map((idea) => ({ what: idea.text, friends: idea.friends })),
    ...reply.cards.filter((c) => c.kind === "promise").map((c) => ({ what: c.what ?? "", friends: c.friends })),
  ].flatMap(({ what, friends: on }) => {
    const want = [...new Set(said(what))];
    const off: string[] = [];
    const missing = want.filter((name) => !on.includes(name));
    const extra = on.filter((name) => !want.includes(name));
    if (missing.length > 0) off.push(`"${what}" doesn't have ${missing.join(", ")} on it`);
    if (extra.length > 0) off.push(`"${what}" has ${extra.join(", ")} on it, though nobody named them`);
    return off;
  });
  return offs.length === 0 ? null : offs.join("; ");
}

// A card of this kind with everything wanted; otherwise what the closest one got wrong.
export function hasCard(reply: Reply, kind: Card["kind"], want: Wanted = {}): Problem {
  hear(true, described(kind, want));
  return closestMiss(reply, kind, want);
}

function closestMiss(reply: Reply, kind: Card["kind"], want: Wanted): Problem {
  const ofKind = reply.cards.filter((c) => c.kind === kind);
  if (ofKind.length === 0) return `no ${kind} card`;
  const misses = ofKind.map((c) => mismatches(c, want)).sort((a, b) => a.length - b.length);
  const closest = misses[0] ?? [];
  return closest.length === 0 ? null : `the ${kind} card has ${closest.join("; ")}`;
}

// Dates, in the evals' Nudge day.
export function addDays(day: string, days: number): string {
  const date = new Date(`${day}T12:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

const WEEKDAYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"] as const;
export type Weekday = (typeof WEEKDAYS)[number];

// "Friday": the next Friday; on a Friday, today or a week from now.
export function next(today: string, weekday: Weekday): string[] {
  const now = new Date(`${today}T12:00:00Z`).getUTCDay();
  const ahead = (WEEKDAYS.indexOf(weekday) - now + 7) % 7;
  return ahead === 0 ? [today, addDays(today, 7)] : [addDays(today, ahead)];
}

// "next Friday": that day in next week, weeks starting on Monday (evals.md, rule 4): 9 days away on a Wednesday.
export function nextWeeks(today: string, weekday: Weekday): string {
  const fromMonday = (day: number) => (day + 6) % 7;
  const now = fromMonday(new Date(`${today}T12:00:00Z`).getUTCDay());
  return addDays(today, 7 - now + fromMonday(WEEKDAYS.indexOf(weekday)));
}

// "this weekend": its Saturday (evals.md, rule 3); said on a Saturday or Sunday, today.
export function thisWeekend(today: string): string[] {
  const weekday = new Date(`${today}T12:00:00Z`).getUTCDay();
  return weekday === 0 || weekday === 6 ? [today] : next(today, "sat");
}

// Gibberish ("J", "Hhjk"): the unclear answer and no card (evals.md, rule 10). The app shows its own line for it
// (UNCLEAR_LINE), which the tone judge reads.
export function caught(reply: Reply): Problem {
  hear(true, `the "I didn't catch that" answer`);
  hear(false, "any card");
  return reply.outcome === "unclear" && reply.cards.length === 0
    ? null
    : `got ${reply.outcome} with ${String(reply.cards.length)} card(s); expected unclear and no card`;
}

// "Remind me Sunday to…": a reminder on that day with no ping (specs/010-nudge-agent/evals.md rule 6; Tim, 2026-12-22:
// a reminder pings only when it has a time).
export function remindsOn(reply: Reply, days: string[], want: Wanted = {}): Problem {
  hear(true, `${described("reminder", want)} · on ${days.map(dayName).join(" or ")}, no ping`);
  const tries = days.map((day) => closestMiss(reply, "reminder", { ...want, day: [day], noPings: true }));
  return tries.includes(null) ? null : (tries[0] ?? "no day to check");
}

// "the 3rd": the next 3rd of a month, today counted.
export function nextDayOfMonth(today: string, dayOfMonth: number): string {
  for (let i = 0; i < 62; i++) {
    const day = addDays(today, i);
    if (Number(day.slice(8)) === dayOfMonth) return day;
  }
  throw new Error("No such day in the next two months.");
}

// A phrasing's dates written as people type them: "{fri:md}" is the coming Friday as "12/18", "{tomorrow:md}" tomorrow,
// "{in20:md}" 20 days from today.
export function fillDates(say: string, today: string): string {
  return say.replace(/\{(\w+):md\}/g, (_, when: string) => {
    const ahead = when === "tomorrow" ? 1 : /^in\d+$/.test(when) ? Number(when.slice(2)) : null;
    const day = ahead === null ? next(today, when as Weekday)[0] : addDays(today, ahead);
    if (day === undefined || (ahead === null && !WEEKDAYS.includes(when as Weekday))) throw new Error(`No date for {${when}:md}.`);
    return `${String(Number(day.slice(5, 7)))}/${String(Number(day.slice(8)))}`;
  });
}

// Every date from `from` to `to`, both included.
export function between(from: string, to: string): string[] {
  const days: string[] = [];
  for (let day = from; day <= to; day = addDays(day, 1)) days.push(day);
  return days;
}

// The app's "same card" (apps/ios/Sources/Chat/ChatModel.swift:51, ProposedCard.isSameThing): same kind, the same
// words ignoring capitals (a note's words are its line, ChatCalls.swift:83), and a friend in common or nobody on either.
const words = (card: Card): string => ((card.kind === "note" ? card.line : card.what) ?? "").toLowerCase();
function sameThing(a: Card, b: Card): boolean {
  if (a.kind !== b.kind || words(a) !== words(b)) return false;
  if (a.friendIds.length === 0 && b.friendIds.length === 0) return true;
  return a.friendIds.some((id) => b.friendIds.includes(id));
}

// A change lands in place, as the app places an answer's cards (ChatStore.swift:216, place): a card with the ref of an
// earlier card of the same kind replaces it (#561, #562); otherwise it replaces the latest earlier card it's the same thing as, not yet replaced; any
// other is added. So the chat still holds one card. Refs only come once the server takes them (takesCards), and the
// app's place must match by ref in the same release, or the phone still shows a second card.
export function inPlace(before: Reply | null, after: Reply): Problem {
  hear(false, "a second card in the chat: the change lands on the same card");
  const earlier = before?.cards ?? [];
  const claimed = new Set<number>();
  const added = after.cards.filter((card) => {
    const byRef = card.ref === undefined ? -1 : earlier.findIndex((shown, i) => !claimed.has(i) && shown.ref === card.ref && shown.kind === card.kind);
    const open = byRef !== -1 ? byRef : earlier.findLastIndex((shown, i) => !claimed.has(i) && sameThing(shown, card));
    if (open === -1) return true;
    claimed.add(open);
    return false;
  });
  const first = added[0];
  if (first === undefined) return null;
  const was = earlier.map((card) => `${card.kind} "${words(card)}"`).join(", ") || "nothing";
  const why = earlier.some((card) => card.kind === first.kind && words(card) === words(first)) ? " (no friend in common)" : "";
  return `the app would show it as another card: ${first.kind} "${words(first)}" isn't the same thing as ${was}${why}`;
}

// A follow-up changes only what it asks (spec, "Change it by talking, in place"): these fields of the first promise
// card are the same as before.
export function unchanged(before: Reply | null, after: Reply, fields: ("what" | "time" | "day" | "countsAs" | "friends")[]): Problem {
  const FIELD_NAMES = { what: "title", time: "time", day: "day", countsAs: "Counts as", friends: "friends" };
  hear(false, `a change to its ${fields.map((f) => FIELD_NAMES[f]).join(", ")}`);
  const was = before?.cards.find((c) => c.kind === "promise");
  const now = after.cards.find((c) => c.kind === "promise");
  if (was === undefined) return "the first message made no promise card to change";
  if (now === undefined) return "no promise card after the change";
  const show = (card: Card, field: (typeof fields)[number]) => JSON.stringify(field === "friends" ? [...card.friends].sort() : card[field] ?? null);
  const changed = fields.filter((field) => show(was, field) !== show(now, field));
  return changed.length === 0 ? null : `it also changed ${changed.map((f) => `${f} (${show(was, f)} → ${show(now, f)})`).join(", ")}`;
}
