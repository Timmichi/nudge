// Step 3 of the chat inspector: what our code did with the AI's form, one line a step, in plain words. Each line is
// read off the real trace (tell.ts, TellTrace), by comparing the form the AI filled in with what the app got: it
// describes what changed, never runs the rules again. A step that changes nothing ("Noah" is Noah) isn't listed.
import { pricesFor } from "../../src/modules/ai/calls.js";
import type { Called, ShownCard, TellTrace } from "../../src/modules/ai/tell.js";

// The form's fields as the AI writes them (tell.ts, Form); read loosely, since a bad answer can have anything. The AI
// writes "" for no ref, day or time; traces from before 2026-12-21 have null.
interface Person {
  name: string;
}

// The name a person was written as, from a trace of either age.
const nameOf = (person: Person | string): string => (typeof person === "string" ? person : person.name);

interface FormCard {
  kind?: string;
  ref?: string | null;
  what?: string;
  line?: string;
  details?: string;
  day?: string | null;
  happensOn?: string | null;
  time?: string | null;
  // Each person as the AI wrote them: { name, friend, between } since #657 (a plain name in older traces).
  friends?: (Person | string)[];
  friend?: Person | string | null;
  pings?: { day: string; time: string | null }[];
  needed?: string[];
}
interface Form {
  answer?: { kind?: string; cards?: FormCard[]; ideas?: { text: string }[] };
}

const OUTCOMES: Record<string, string> = {
  off_topic: "The AI said it's off topic, so the phone shows the app's fixed line for that.",
  cannot_help: "The AI said it can't help, so the phone shows the app's fixed line for that.",
  unclear: "The AI couldn't read any words to act on, so the phone shows the app's \"I didn't catch that\" line.",
  crisis: "The AI said it's about suicide or self-harm, so the phone shows the crisis screen and the words aren't kept.",
};

// "Fri Dec 25" and "7:00 PM", as the app writes them.
export function dayWords(date: string): string {
  return new Date(`${date}T12:00:00Z`)
    .toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone: "UTC" })
    .replace(",", "");
}
export function timeWords(hhmm: string): string {
  const [h = 0, m = 0] = hhmm.split(":").map(Number);
  return `${String(h % 12 || 12)}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}
const quoted = (text: string): string => `"${text}"`;
const joined = (names: string[]): string => (names.length < 2 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} and ${names.at(-1) ?? ""}`);

function readForm(text: string | null): Form | null {
  if (text === null) return null;
  try {
    return JSON.parse(text) as Form;
  } catch {
    return null;
  }
}

// One call's cost in dollars, from its tokens at our prices (calls.ts).
export function costOf(call: Called): string {
  const price = pricesFor(call.inputTokens + call.cacheWriteTokens + call.cacheReadTokens);
  const cost =
    call.inputTokens * Number(price.input) +
    call.cacheWriteTokens * Number(price.cacheWrite) +
    call.cacheReadTokens * Number(price.cacheRead) +
    call.outputTokens * Number(price.output);
  return (cost / 1_000_000).toFixed(6);
}

const ENDS = { ran: "ran", wrong: "was turned away for its input", failed: "failed", over: "wasn't run, past the third" };

// `names`: your friends' names by id.
export function stepsOf(trace: TellTrace, names: Map<string, string>): string[] {
  const steps: string[] = [];
  const sent = JSON.stringify(trace.sent.messages);
  const hidden = new Set(sent.match(/\[(?:phone|email) \d+\]/g) ?? []);
  if (hidden.size > 0) steps.push(`Hid ${joined([...hidden])} from the AI; your own come back in the answer.`);
  const safety: Record<string, string> = {
    ok: "The safety check passed.",
    blocked: "The safety check found it harmful: one strike, and 3 in a day pause Nudge until 3 AM.",
    failed: "The safety check didn't answer, so nothing is shown.",
  };
  steps.push(safety[trace.screen.result] ?? `The safety check answered ${trace.screen.result}.`);
  trace.rounds.forEach(({ looks }, i) => {
    for (const { name, end } of looks) steps.push(`Look-up, round ${String(i + 1)}: ${name} ${ENDS[end]}.`);
  });
  if (trace.empty !== null) steps.push("The AI's answer came back empty, so it was asked once more, without look-ups.");
  const form = readForm(trace.answer.text);
  if (trace.answer.text === null) steps.push("The AI didn't answer within 15 seconds, so the phone shows Couldn't reach Nudge · Try again.");
  else if (trace.result === "refused") steps.push("Anthropic refused to answer, so the phone shows can't help.");
  else if (trace.result === "bad_answer") steps.push("The answer broke a rule (a missing field, a day already past, more than 5 cards, a title that can't fit), so all of it was thrown away: can't help.");
  const told = trace.told;
  if (told.outcome !== "answered") {
    // Only when the AI's choice is what the phone shows: a blocked or failed safety check wins over it.
    const line = OUTCOMES[told.outcome];
    if (form?.answer?.kind === told.outcome && line !== undefined) steps.push(line);
    return [...steps, `Logged as ${trace.result}.`];
  }
  const answer = told.answer;
  if (form?.answer?.kind === "call_off") steps.push("The AI said to call something off. The chat never deletes, so Nudge says where to do it.");
  if (answer.kind === "cards") {
    answer.cards.forEach((card, i) => {
      for (const line of cardSteps(form?.answer?.cards?.[i] ?? {}, card, names)) steps.push(`Card ${String(i + 1)}: ${line}`);
    });
  }
  if (answer.kind === "ideas") {
    answer.ideas.forEach((idea, i) => {
      const was = form?.answer?.ideas?.[i]?.text;
      if (was !== undefined && was !== idea.text) steps.push(`Idea ${String(i + 1)}: ${quoted(was)} was cut to fit 40 characters: ${quoted(idea.text)}.`);
      const forWho = idea.friendIds.map((id) => names.get(id) ?? id);
      steps.push(`Idea ${String(i + 1)}: ${forWho.length === 0 ? "for nobody named, so for you" : `for ${joined(forWho)}, named in the message or its words`}.`);
    });
  }
  // A talk answer's words are the AI's, checked by code, which may cut an offer or add a question.
  const wrote = form?.answer?.kind === "talk" && answer.kind === "talk" ? "Nudge's line is the AI's words, after code checked them" : "Nudge's line is written by code from the answer, never by the AI";
  steps.push(`${wrote}: ${quoted(told.line)}`);
  return [...steps, `Logged as ${trace.result}.`];
}

// A ref, day or time the AI gave, or null for none ("" or, in older traces, null).
const given = (value: string | null | undefined): string | null => (value == null || value === "" ? null : value);

function cardSteps(form: FormCard, card: ShownCard, names: Map<string, string>): string[] {
  const steps: string[] = [];
  // Names: the AI copies them as you wrote them; the code finds your friend, or asks who it is.
  const said = (form.friends ?? (form.friend == null ? [] : [form.friend])).map(nameOf);
  const ids = "friendIds" in card ? card.friendIds : card.friendId === null ? [] : [card.friendId];
  // A name written as your friend's ("Noah", "noah") needs no line; the rest ("Noa") matched the friends left over.
  const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
  const onCard = ids.map((id) => names.get(id) ?? id);
  const slips = said.filter((n) => !card.unknownNames.includes(n) && !onCard.some((f) => same(f, n)));
  const others = onCard.filter((f) => !said.some((n) => same(f, n)));
  const [slip] = slips;
  const [other] = others;
  // One of each: that name is that friend. More: which is which isn't in the trace, so they're named together.
  const pair = slips.length === 1 && others.length === 1 && slip !== undefined && other !== undefined ? { slip, other } : null;
  if (pair !== null) steps.push(`${quoted(pair.slip)} matched your friend ${pair.other}.`);
  else if (slips.length > 0 && others.length > 0) steps.push(`${joined(slips.map(quoted))} matched your friends ${joined(others)}.`);
  for (const name of card.unknownNames) steps.push(`${quoted(name)} isn't one of your friends, so Nudge asks who it is.`);
  if (said.length === 0 && ids.length > 0) {
    steps.push(`Nobody was on the card, but its words name ${joined(ids.map((id) => names.get(id) ?? id))}, so it's for them.`);
  }
  // The title: names spelled as you saved them, then cut to fit (40 for a promise, 140 for a reminder).
  const what = card.kind === "note" ? card.line : card.what;
  const wrote = form.what ?? form.line;
  if (wrote !== undefined && wrote !== what) {
    const word = pair === null ? "" : pair.slip.replace(/[^\p{L}\p{N}]/gu, "");
    const spelled = word === "" || pair === null ? null : wrote.replace(new RegExp(`\\b${word}\\b`, "iu"), pair.other);
    const cut = card.kind !== "note" && card.details.startsWith(wrote.replace(/[.!?]+$/, ""));
    if (spelled === what) steps.push(`The title spells the name as you saved it: ${quoted(what)}.`);
    else if (cut) steps.push(`The title didn't fit, so it was cut to ${quoted(what)} and the full words went into Details.`);
    else steps.push(`The title became ${quoted(what)} (names spelled as you saved them, then cut to fit).`);
  }
  if (card.kind === "note") return steps;
  // The day and time: the AI copies your words ("friday"); the code turns them into a date.
  const formDay = given(card.kind === "promise" ? form.day : form.happensOn);
  const formTime = given(form.time);
  const cardDay = card.kind === "promise" ? card.day : card.happensOn;
  if (formDay !== null && cardDay !== null && formDay !== cardDay) steps.push(`${quoted(formDay)} became ${dayWords(cardDay)}.`);
  if (formDay !== null && cardDay === null) steps.push(`${quoted(formDay)} couldn't be read as a day still to come, so it was left empty.`);
  if (card.kind === "promise" && formTime !== null && formTime !== card.time) {
    steps.push(card.time === null ? `${quoted(formTime)} isn't a time, so the card has none.` : `${quoted(formTime)} became ${timeWords(card.time)}.`);
  }
  // Pings: from the AI's words, or the default a reminder made by hand gets.
  const formPings = form.pings ?? [];
  const pings = card.pings.map((p) => `${dayWords(p.day)} at ${timeWords(p.time)}`);
  if (formPings.length === 0 && pings.length > 0) steps.push(`The AI gave no reminder time, so it got the default one, as by hand: ${joined(pings)}.`);
  if (formPings.length > 0) {
    const words = formPings.map((p) => {
      const time = given(p.time);
      return time === null ? p.day : `${p.day} ${time}`;
    });
    steps.push(`The reminder words ${joined(words.map(quoted))} became ${pings.length === 0 ? "nothing still to come" : joined(pings)}.`);
  }
  const added = card.needed.filter((n) => !(form.needed ?? []).includes(n));
  if (added.length > 0) steps.push(`Marked as still needing ${joined(added)}, so the card asks for it.`);
  // Refs: the AI names an open card by its place in the list; the code swaps in the app's own ref.
  const ref = given(form.ref);
  if (ref !== null) {
    steps.push(
      card.ref === undefined
        ? `The AI said it changes open card ${ref}, but that card is another kind (or not there), so this is a new card.`
        : `Changes open card ${ref}, so the phone puts it in that card's place.`,
    );
  }
  return steps;
}
