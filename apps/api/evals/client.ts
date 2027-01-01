// The app's side of a case: a signed-up account with friends and consent, messages sent as the chat sends them, and
// the answer read the way the app reads it (apps/ios/Sources/Chat/ChatCalls.swift and ChatModel.swift).
import { randomUUID } from "node:crypto";
import type pg from "pg";
import { timedMessage } from "./speed.js";
import { CONSENT_VERSION } from "../src/modules/me/users.js";
import { repeatWords, type Repeat } from "../src/rules/repeats.js";
import { addDays } from "../src/rules/today.js";

export interface Card {
  kind: "promise" | "reminder" | "note";
  // Which open card this is, when the server takes refs (takesCards): a change answers with the ref it changes.
  ref?: string;
  what?: string;
  details?: string;
  line?: string;
  day?: string;
  time?: string;
  happensOn?: string;
  countsAs?: string;
  repeat?: { every: string; startsOn: string; endsOn?: string | null; interval?: number; weekdays?: number[]; monthDay?: number };
  friendIds: string[];
  unknownNames: string[];
  pings?: { day: string; time: string }[];
  needed?: string[];
  // Added here: the friends' names, for reading a result.
  friends: string[];
}

// The app's own line for an unclear answer, which comes with no line (ChatWords.unclear,
// apps/ios/Sources/Chat/ChatModel.swift:98 on chat-unclear, #558; shown by ChatStore.swift:192).
export const UNCLEAR_LINE = "I didn't catch that. Try something like \u201CDinner with Noah Friday at 7\u201D.";

export interface Idea {
  text: string;
  details: string;
  countsAs: string;
  friendIds?: string[];
  // Added here: the friends' names, for reading a result.
  friends: string[];
}

// What came back for one message: the HTTP status, Nudge's outcome and, when answered, its line and answer.
export interface Reply {
  // The message's actionId, for its ai_calls rows and, on the Mac, its trace (the chat inspector).
  actionId: string;
  status: number;
  outcome: string;
  line: string | null;
  // talk: Nudge's own words, with what it offers to save in cards (talk first).
  kind: "cards" | "ideas" | "feedback" | "talk" | null;
  cards: Card[];
  ideas: Idea[];
  // "Who's it for?": the friends offered, by name, most due first; empty otherwise.
  whoFor: string[];
  words: string | null;
  // talk: the days of the notes Nudge's words used (YYYY-MM-DD).
  notes: string[];
  // Whether the safety check counted this message as a strike (an ai_calls row, purpose screen, result blocked).
  struck: boolean;
  // How many times Claude looked something up for it (ai_calls, purpose look_up).
  lookUps: number;
  // The server's answer as it came, for the app's own card code (answers.ts).
  raw: unknown;
}

export interface Draft {
  status: number;
  text: string | null;
  error: string | null;
}

export interface Turn {
  from: "you" | "nudge";
  text: string;
}

export const FRIENDS = ["Noah", "Jane", "Sam", "Priya", "Mom", "Ana"];

export interface NewFriend {
  firstName: string;
  lastName?: string;
  // Every 2 weeks when left out.
  rhythmDays?: number;
  // Their next birthday, in days from the case's today; none saved when left out.
  birthdayIn?: number;
  // false: birthday nudges are switched off for them.
  birthdayNudges?: false;
  pronouns?: "she" | "he" | "they";
  // On a break from them, for that many days.
  breakFor?: number;
}
export const TIME_ZONE = "America/New_York";

interface Body {
  [key: string]: unknown;
}

export class Account {
  readonly friendIds = new Map<string, string>();
  readonly names = new Map<string, string>();

  constructor(
    private readonly api: string,
    private readonly token: string,
    readonly id: string,
    // The API's database, to read strikes; null for staging (the chat inspector), which this Mac can't read.
    private readonly pool: pg.Pool | null,
    // Pretend days, so its day is a Wednesday when it signs up (evalDay).
    private readonly daysAhead: number,
    // How long each chat message took, as the app waits: from sending POST /v1/agent/messages to having the whole
    // answer, in ms (timedMessage in evals/speed.ts). The caller's list, so the times stay when a case throws.
    private readonly chatMs: number[],
  ) {}

  // The account's Nudge day now, as the server reads it: past 3 AM in a long run it moves on, there too.
  today(): string {
    return new Date(Date.parse(`${nudgeToday(new Date())}T12:00:00Z`) + this.daysAhead * 86_400_000).toISOString().slice(0, 10);
  }

  async call(method: string, path: string, body?: Body): Promise<{ status: number; json: Body }> {
    const response = await fetch(`${this.api}${path}`, {
      method,
      headers: { authorization: `Bearer ${this.token}`, ...(body === undefined ? {} : { "content-type": "application/json" }) },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
    const text = await response.text();
    return { status: response.status, json: text === "" ? {} : (JSON.parse(text) as Body) };
  }

  async must(method: string, path: string, body?: Body): Promise<Body> {
    const { status, json } = await this.call(method, path, body);
    if (status >= 300) throw new Error(`${method} ${path} answered ${String(status)}: ${JSON.stringify(json)}`);
    return json;
  }

  friend(name: string): string {
    const id = this.friendIds.get(name);
    if (id === undefined) throw new Error(`No friend called ${name} in this case.`);
    return id;
  }

  // The promise cards of an answer saved as Promise it saves them (ChatStore.saveOnce): POST /v1/bubbles, no place, and
  // only cards ready to save (ProposedCard.ready: nothing needed, no stranger on it, a day).
  async promise(cards: Card[]): Promise<void> {
    const ready = (c: Card) => c.kind === "promise" && c.day !== undefined && (c.needed ?? []).length === 0 && c.unknownNames.length === 0;
    for (const card of cards.filter(ready)) {
      const time = card.time === undefined ? {} : { time: card.time };
      const reminder = card.pings === undefined || card.pings.length === 0 ? {} : { reminder: { on: true, pings: card.pings } };
      const fields = { text: card.what, details: card.details ?? "", countsAs: card.countsAs ?? "meet_up", day: card.day, friendIds: card.friendIds };
      await this.must("POST", "/v1/bubbles", { id: randomUUID(), ...fields, ...time, ...reminder });
    }
  }

  // A note line tagged to a friend, as Add to notes saves it.
  async note(friend: string, text: string): Promise<void> {
    await this.saveNote({ friendIds: [this.friend(friend)], line: text });
  }

  async saveNote({ friendIds, line }: Pick<Card, "friendIds" | "line">): Promise<void> {
    await this.must("POST", "/v1/notes/today/lines", { actionId: randomUUID(), friendIds, text: line });
  }

  // One message from the chat. A 503 (Nudge couldn't be reached) is the outside world, not an answer: it waits and
  // asks once more with the same actionId, as Try again does.
  // Words said into the mic, as the box gets them after ✓: POST /v1/agent/tidy (Speaking.finish).
  async tidy(text: string): Promise<string> {
    return (await this.must("POST", "/v1/agent/tidy", { text })).text as string;
  }

  // `open`: the chat's open cards, sent with their refs once the server takes them (takesCards). `picks`: the friends
  // picked with @, by name.
  async tell(text: string, turns: Turn[], open: Card[] = [], picks: string[] = []): Promise<Reply> {
    const friendIds = picks.map((name) => this.friend(name));
    // spoken stays false: the app tidies spoken words first (tidy) and sends the result as typed (ChatSheet.send).
    const body = { actionId: randomUUID(), text, spoken: false, turns, ...(friendIds.length === 0 ? {} : { friendIds }), ...(open.length === 0 ? {} : { cards: open.filter((c): c is Card & { kind: "promise" | "reminder" } => c.kind !== "note").slice(-10).map(openCard) }) };
    const sent = await timedMessage(() => this.call("POST", "/v1/agent/messages", body), this.chatMs, 20_000);
    const calls = await this.pool?.query<{ purpose: string }>(
      "select purpose from ai_calls where user_id = $1 and action_id = $2 and (purpose = 'look_up' or (purpose = 'screen' and result = 'blocked' and hedge is distinct from 'lost'))",
      [this.id, body.actionId],
    );
    const count = (purpose: string) => calls?.rows.filter((row) => row.purpose === purpose).length ?? 0;
    return { ...this.read(sent.status, sent.json), actionId: body.actionId, struck: count("screen") > 0, lookUps: count("look_up") };
  }

  private read(status: number, json: Body): Omit<Reply, "actionId" | "struck" | "lookUps"> {
    const answer = (json.answer ?? {}) as { kind?: Reply["kind"]; cards?: Omit<Card, "friends">[]; ideas?: Omit<Idea, "friends">[]; words?: string; whoFor?: string[]; notes?: string[] };
    const cards = (answer.cards ?? []).map((card) => ({ ...card, friends: card.friendIds.map((id) => this.names.get(id) ?? id) }));
    const ideas = (answer.ideas ?? []).map((idea) => ({ ...idea, friends: (idea.friendIds ?? []).map((id) => this.names.get(id) ?? id) }));
    return {
      status,
      outcome: typeof json.outcome === "string" ? json.outcome : `http ${String(status)} ${JSON.stringify(json)}`,
      line: typeof json.line === "string" ? json.line : json.outcome === "unclear" ? UNCLEAR_LINE : null,
      kind: answer.kind ?? null,
      cards,
      ideas,
      whoFor: (answer.whoFor ?? []).map((id) => this.names.get(id) ?? id),
      words: answer.words ?? null,
      notes: answer.notes ?? [],
      raw: json,
    };
  }

  // A Text promise for a friend today, then Show up now's draft for it: the first one, or a change of `current`.
  async draft(friend: string, what: string, details: string, change?: { asked: string; current: string }): Promise<Draft> {
    const id = randomUUID();
    await this.must("POST", "/v1/bubbles", { id, text: what, details, countsAs: "text", day: this.today(), friendIds: [this.friend(friend)] });
    const body = { actionId: randomUUID(), friendId: this.friend(friend), ...(change && { change: change.asked, current: change.current }) };
    let sent = await this.call("POST", `/v1/bubbles/${id}/draft`, body);
    if (sent.status === 409 && sent.json.error === "nudge_unavailable") {
      await new Promise((resolve) => setTimeout(resolve, 20_000));
      sent = await this.call("POST", `/v1/bubbles/${id}/draft`, body);
    }
    const text = typeof sent.json.text === "string" ? sent.json.text : null;
    return { status: sent.status, text, error: typeof sent.json.error === "string" ? sent.json.error : null };
  }
}

// An open card as the request carries it, with the ref it was shown under: promises and reminders only, the latest 10
// (tellNudge's `cards`, #561). Names that aren't friends go too, left out when there are none, as the app does (#562).
function openCard(card: Card & { kind: "promise" | "reminder" }) {
  return {
    ref: card.ref,
    kind: card.kind,
    what: card.what ?? "",
    details: card.details,
    day: card.day,
    time: card.time,
    happensOn: card.happensOn,
    repeat: card.repeat,
    countsAs: card.countsAs,
    friendIds: card.friendIds,
    ...(card.unknownNames.length === 0 ? {} : { unknownNames: card.unknownNames }),
    pings: card.pings ?? [],
  };
}

// As the app does (ChatStore.place, ChatRepeatsTests "anotherChangeStillAsksHowOften"): a card that asks "Repeats?" goes
// on asking when something else about it changes. The server can't say so, as open cards are sent without what they
// ask. Changed in nothing else, the app takes it as "only once", so it stays as it came.
export function stillAsking(open: Card[], got: Reply): Reply {
  const rest = ({ what, details, day, happensOn, time, countsAs, friendIds, unknownNames, pings }: Card) =>
    JSON.stringify([what, details, day, happensOn, time, countsAs, friendIds, unknownNames, pings ?? []]);
  const cards = got.cards.map((card) => {
    const before = open.find((c) => c.ref !== undefined && c.ref === card.ref);
    const asked = before?.needed?.includes("repeats") === true && card.repeat === undefined && card.needed?.includes("repeats") !== true;
    return before !== undefined && asked && rest(before) !== rest(card) ? { ...card, needed: [...(card.needed ?? []), "repeats"] } : card;
  });
  return { ...got, cards };
}

// Adds a friend as the app does, then sets what the case has on their page.
async function addFriend(account: Account, { birthdayIn, birthdayNudges, breakFor, ...friend }: NewFriend): Promise<void> {
  const daysOn = (days: number): string => addDays(account.today(), days);
  const [, month, day] = birthdayIn === undefined ? [] : daysOn(birthdayIn).split("-").map(Number);
  const added = await account.must("POST", "/v1/friends", { rhythmDays: 14, ...friend, ...(month === undefined ? {} : { birthday: { month, day } }) });
  const path = `/v1/friends/${added.id as string}`;
  if (birthdayNudges === false) await account.must("PATCH", path, { birthdayNudges });
  if (breakFor !== undefined) await account.must("PUT", `${path}/break`, { until: daysOn(breakFor) });
}

// A new account as the app makes one: signed in, PUT /v1/me with its time zone, the friends added (rhythm every 2
// weeks, from "How close are you?"; FRIENDS unless a case names others), and Allow tapped on the consent sheet.
export async function signUp(
  api: string,
  signIn: () => Promise<{ id: string; token: string }>,
  pool: pg.Pool,
  friends: NewFriend[] = FRIENDS.map((firstName) => ({ firstName })),
  // Each chat message's time is added here (Account.tell).
  chatMs: number[] = [],
  timeZone: string = TIME_ZONE,
): Promise<Account> {
  const { id, token } = await signIn();
  const day = evalDay(new Date());
  const account = new Account(api, token, id, pool, day.daysAhead, chatMs);
  await account.must("PUT", "/v1/me", { timeZone });
  // Pretend days, as staging's Next day sets them: the Mac's API reads them (APP_ENV=local), so its today is the same.
  const set = await pool.query("update users set days_ahead = $1 where id = $2", [day.daysAhead, id]);
  if (set.rowCount !== 1) throw new Error(`No user ${id} to set days ahead on.`);
  for (const friend of friends) await addFriend(account, friend);
  // Added on the pretend today, not the real one: their rhythm counts from that day.
  await pool.query("update friends set created_at = created_at + make_interval(days => $1) where user_id = $2", [day.daysAhead, id]);
  // By the name the app shows, read once all are in: "Sam K." when another friend is also Sam (shortNameOf).
  const list = (await account.must("GET", "/v1/friends")) as { groups: { friends: { id: string; shortName: string }[] }[] };
  for (const { id: friendId, shortName } of list.groups.flatMap((g) => g.friends)) {
    account.friendIds.set(shortName, friendId);
    account.names.set(friendId, shortName);
  }
  // Allow on the current consent sheet's words: an older version answers no_consent (since #702).
  await account.must("POST", "/v1/agent/consent", { allow: true, version: CONSENT_VERSION });
  return account;
}

// Nudge's turn as the app sends it back next time (ChatStore.turns and ChatWords.turn): its line, then one line per
// card, then a turn from you for each card you saved. A message Nudge refused never goes back.
export function turnsAfter(said: string, reply: Reply, names: Map<string, string>, saved: (card: Card) => boolean): Turn[] {
  if (reply.line === null) return [];
  const lines = [reply.line];
  const yours: Turn[] = [];
  for (const card of reply.cards) {
    let words = `${card.kind}: "${(card.kind === "note" ? card.line : card.what) ?? ""}"`;
    const people = [...card.friendIds.map((id) => names.get(id) ?? id), ...card.unknownNames];
    if (people.length > 0) words += `, with ${joined(people)}`;
    const day = card.kind === "reminder" ? card.happensOn : card.day;
    if (day !== undefined) words += card.kind === "reminder" ? `, happens ${day}` : `, on ${day}`;
    if (card.time !== undefined) words += ` at ${card.time}`;
    if (card.repeat !== undefined) words += `, repeats ${repeatWords({ endsOn: null, ...card.repeat } as Repeat).toLowerCase()}`;
    if (card.kind === "promise") words += `, counts as ${card.countsAs ?? "meet_up"}`;
    if (card.pings !== undefined && card.pings.length > 0) words += `, pings ${card.pings.map((p) => `${p.day} ${p.time}`).join(", ")}`;
    if (card.details !== undefined && card.details !== "") words += `, details "${card.details}"`;
    lines.push(words);
    if (saved(card)) yours.push({ from: "you", text: `saved: ${words}` });
  }
  // The app's turn for ideas (ChatWords.ideaTurn): a line each, with who it's for.
  for (const idea of reply.ideas) {
    const people = (idea.friendIds ?? []).map((id) => names.get(id) ?? id);
    lines.push(`idea: "${idea.text}"${people.length > 0 ? `, with ${joined(people)}` : ""}, counts as ${idea.countsAs}`);
  }
  return [{ from: "you", text: said }, { from: "nudge", text: lines.join("\n") }, ...yours];
}

// "Noah", "Noah & Sam", "Noah, Sam & Ana", as the app joins names (PromiseItem.joined).
const joined = (names: string[]): string =>
  names.length < 2 ? names.join("") : `${names.slice(0, -1).join(", ")} & ${names[names.length - 1] ?? ""}`;

// The Nudge day in the evals' time zone: until 3 AM it is still yesterday.
export function nudgeToday(now: Date): string {
  return new Date(now.getTime() - 3 * 3_600_000).toLocaleDateString("en-CA", { timeZone: TIME_ZONE });
}

// The day every eval runs on: the next Wednesday (today on a Wednesday), so an answer never depends on the real
// weekday ("the day before" a Friday dinner had passed on a Friday, 2026-12-18). daysAhead: how far that is.
export function evalDay(now: Date): { today: string; daysAhead: number } {
  const real = nudgeToday(now);
  const WEDNESDAY = 3;
  const daysAhead = (WEDNESDAY - new Date(`${real}T12:00:00Z`).getUTCDay() + 7) % 7;
  const today = new Date(Date.parse(`${real}T12:00:00Z`) + daysAhead * 86_400_000).toISOString().slice(0, 10);
  return { today, daysAhead };
}
