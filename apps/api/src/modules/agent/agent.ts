// A message to Nudge from the chat (specs/010-nudge-agent, layers 1 and 2): a resend answers what it answered, then
// the gate, then what is sent (your friends' short names, the pinned bubble, the chat's turns, for the friends the chat
// is about their rhythm, last 10 bubbles and saved notes, and your Me lines), then tell (modules/ai/tell.ts).
import type pg from "pg";
import { clockFor } from "../../rules/checkin.js";
import { todayFor } from "../../rules/day.js";
import { localAt } from "../../rules/reminders.js";
import { besidePicks, mentionedAt, mentionedIn, plainName, withoutNames } from "../../rules/friend-names.js";
import { onBreakOn, stretchOf } from "../../rules/rhythm.js";
import type { SavedPromise } from "../../rules/same-promise.js";
import type { CountsAs } from "../../rules/stars.js";
import type { Ai, RecentBubble } from "../ai/nudges.js";
import {
  FOR_YOU,
  IDEAS_LINE,
  lastNudgeLine,
  tell,
  withYourDetails,
  yourWords,
  type AboutFriend,
  type ChatNote,
  type OpenCard,
  type TellAsk,
  type TellTrace,
  type Told,
} from "../ai/tell.js";
import type { LookupLog } from "../ai/calls.js";
import { hasOtherMarker } from "../ai/contact-details.js";
import type { Look } from "../ai/look-loop.js";
import { tidyWords, type Tidied } from "../ai/tidy.js";
import type { FriendStore, StoredFriend } from "../friends/friends.js";
import type { Account, UserStore } from "../me/users.js";
import { type AiLine, chatLinesAbout, countLines, currentKnown, linesAbout, type MeLine, meLines } from "../notes/for-ai.js";
import { type Fact, factsFor, reachOf } from "../notes/knows.js";
import { addDays } from "../../rules/today.js";
import { allYourFriends } from "../promises/store.js";
import { birthdayNudgesComing } from "../nudges/birthday-nudges.js";
import { rhythmNudgeComing } from "../nudges/rhythm-nudge.js";
import { RECENT } from "../nudges/night.js";
import { gate, type GateAnswer } from "./gate.js";
import { keptLookLines, lookLines } from "./look-lines.js";
import { lookedAt, notedFriends, type Looked } from "./looked.js";

export interface AgentMessage {
  actionId: string;
  text: string;
  spoken: boolean;
  // A bubble of yours the message is about (an Ask Nudge pill on a nudge or promise).
  pinnedId?: string | undefined;
  // The friends you picked with @ in this message (left out by app builds from before it).
  friendIds?: string[] | undefined;
  turns: { from: "you" | "nudge"; text: string }[];
  // The chat's open cards, each with the app's ref (left out by app builds from before refs).
  cards?: OpenCard[] | undefined;
}

// An answer carries what Nudge looked at (looked.ts), written by the server; every other outcome is fixed words.
export type AgentAnswer =
  | (Extract<Told, { outcome: "answered" }> & { looked: Looked[] })
  | Exclude<Told, { outcome: "answered" }>
  | { outcome: GateAnswer }
  | { outcome: "not_found" }
  // A friend picked with @ isn't one of yours.
  | { outcome: "bad_request" };

export interface Agent {
  message(userId: string, now: Date, message: AgentMessage): Promise<AgentAnswer>;
  // Your spoken words tidied, or as they were (not tidied) when Nudge can't be used.
  tidy(userId: string, now: Date, words: string): Promise<Tidied>;
  // A card of a message's answer saved, with the fields changed by hand first: not_found when no answered message of
  // yours has that actionId, no_card when its answer had no such card.
  saved(userId: string, saved: SavedCard): Promise<"saved" | "not_found" | "no_card">;
}

// The fields of a chat card you can change before saving it (the app's card, ChatModel's comparison).
export const EDITABLE = ["what", "details", "line", "day", "time", "happensOn", "repeat", "friends", "countsAs", "pings"] as const;
export interface SavedCard {
  actionId: string;
  // The card's place in the answer, from 0.
  card: number;
  kind: "promise" | "reminder" | "note";
  edited: (typeof EDITABLE)[number][];
}

// The most friends a chat is about (spec 010, decision 11; talk first), and the most lines sent about each (linesFor).
const ABOUT_MOST = 3;
const TELL_LINES = 40;
const IDEAS_LINES = 20;
const NOTES_OTHERS = 5;
// A message asking for ideas ("ideas for Noah's birthday?", never "no idea"), or one of the quick replies under them
// (ChatIdeas in NudgeUI), which get the lines ideas need.
const ASKS_IDEAS = /\bideas\b/i;
const IDEA_REPLIES = new Set(["low-key", "outdoors", "big gesture", "only calls", "only texts", "something new", "more like the first"]);

// The answer a message with this actionId had, your phone numbers and emails put back; null when it's new, when its call
// failed (Try again calls again), or when it showed a number from your notes, which its kept words don't have. A crisis kept no words; one whose words were cleared after 14 days answers can't
// help.
async function answered(pool: pg.Pool, userId: string, message: AgentMessage): Promise<(Told & { noted?: string[] }) | { outcome: "crisis" } | null> {
  const found = await pool.query<{ result: string; output_text: string | null }>(
    `select result, output_text from ai_calls
     where user_id = $1 and purpose = 'tell' and action_id = $2 and result <> 'failed'
     order by created_at desc limit 1`,
    [userId, message.actionId],
  );
  const row = found.rows[0];
  if (row === undefined) return null;
  if (row.result === "crisis") return { outcome: "crisis" };
  if (row.output_text === null) return { outcome: "cannot_help" };
  const pinned = message.pinnedId === undefined ? null : await pinnedBubble(pool, userId, message.pinnedId);
  const yours = yourWords({ text: message.text, pinned, turns: message.turns, cards: message.cards ?? [] });
  const words = withYourDetails(row.output_text, yours);
  return hasOtherMarker(words, new Map()) ? null : (JSON.parse(words) as Told & { noted?: string[] });
}

// The look-ups an answer was made with, as logged. Not those of a try before it that failed or came back empty: an answer
// after one never read what they found, and each of a try's rows has the same time. So nothing says which ran first: they
// come in an order of their own, the same at every resend.
async function keptLooks(pool: pg.Pool, userId: string, actionId: string): Promise<LookupLog[]> {
  const { rows } = await pool.query<{ lookups: LookupLog[] }>(
    `select lookups from ai_calls
     where user_id = $1 and action_id = $2 and purpose = 'look_up' and lookups is not null
       and created_at > coalesce((
         select max(created_at) from ai_calls
         where user_id = $1 and action_id = $2 and ((purpose = 'tell' and result <> 'ok') or (purpose = 'look_up' and lookups is null))
       ), '-infinity')
     order by lookups::text`,
    [userId, actionId],
  );
  return rows.flatMap((row) => row.lookups);
}

// The one friend whose short name is in the message as a whole name ("Noah", "Noah's", "Sam K."); null for none, or for
// more than one.
function named(friends: StoredFriend[], text: string): StoredFriend | null {
  // Two friends with the name count as two, so "Noah and Sam" with two Noahs is about no one (from /code-review of #590).
  const found = mentionedIn(text, friends);
  return found.length === 1 ? (found[0] ?? null) : null;
}

// Where your friends stand in the words, by short name or by first and last name ("Sam L." or "Sam Lee"). `shared`: another
// friend has the same name, with or without its dot, so there's no telling which of the two is meant.
function namedIn(friends: StoredFriend[], words: string): { friend: StoredFriend; at: number; shared: boolean }[] {
  const key = (name: string) => plainName(name).toLowerCase().replace(/\.$/u, "");
  const names = friends.flatMap((friend) => {
    const full = fullName(friend);
    return (key(full) === key(friend.shortName) ? [friend.shortName] : [friend.shortName, full]).map((shortName) => ({ id: friend.id, shortName, friend }));
  });
  const keys = names.map(({ shortName }) => key(shortName));
  return mentionedAt(words, names).map(({ friend: { shortName, friend }, at }) => ({ friend, at, shared: keys.filter((other) => other === key(shortName)).length > 1 }));
}

// The friends the chat is about, at most 3: `first` (those you picked with @, the one the message names, or the one the
// ideas just before were for), then the friends your message names in the order you wrote them, then those named in the
// turns, newest turn first. A name two friends share is neither's.
export function chatFriends(friends: StoredFriend[], text: string, turns: { text: string }[], first: StoredFriend[]): StoredFriend[] {
  const inOrder = (words: string) =>
    namedIn(friends, words).filter((found) => !found.shared).sort((a, b) => a.at - b.at).map((found) => found.friend);
  const named = [...first, inOrder(text), ...turns.toReversed().map((turn) => inOrder(turn.text))].flat();
  return [...new Map(named.map((f) => [f.id, f])).values()].slice(0, ABOUT_MOST);
}

// Your friends, the one whose rhythm is due soonest first, then those with no rhythm or on a break, each in the order
// given: "Who's it for?" offers them so (spec 010, item 7).
export function mostDueFirst<T extends StoredFriend>(friends: T[], today: string): T[] {
  const dueOn = (friend: T): string | null => (friend.rhythmDays === null ? null : (stretchOf(friend, today)?.dueOn ?? null));
  const due = friends.map((friend, order) => ({ friend, order, on: dueOn(friend) }));
  due.sort((a, b) => {
    if (a.on === b.on) return a.order - b.order;
    if (a.on === null || b.on === null) return a.on === null ? 1 : -1;
    return a.on < b.on ? -1 : 1;
  });
  return due.map((d) => d.friend);
}

// The friend the ideas just before were for, from Nudge's last line ("3 ideas for Noah"), so "Only texts" after them is
// still for Noah, even after one was tapped; null after anything else, or ideas for you.
export function ideasFriend(friends: StoredFriend[], turns: { from: "you" | "nudge"; text: string }[]): StoredFriend | null {
  const forWhom = IDEAS_LINE.exec(lastNudgeLine(turns))?.[1];
  return forWhom === undefined ? null : named(friends, forWhom);
}

// Your friends for Nudge to pick from (spec 010, "The AI calls"): plain names, as Nudge writes them in its lines and
// titles ("Dinner with Ingrid"; docs/copy.md), and the full name of a friend whose name starts like another friend's
// ("Sam K." and "Sam L."), so "Sam Kim" and "Sam Lee" can be told apart.
const fullName = (f: StoredFriend): string => plainName(`${f.firstName} ${f.lastName ?? ""}`);
function forPicking(friends: StoredFriend[]): TellAsk["friends"] {
  const first = (f: StoredFriend) => plainName(f.shortName).toLowerCase().split(" ")[0];
  return friends.map((f) => {
    const shared = f.lastName !== null && friends.some((other) => other.id !== f.id && first(other) === first(f));
    const shortName = plainName(f.shortName);
    const name = { shortName, ...(shared ? { fullName: fullName(f) } : {}), ...(shortName === f.shortName ? {} : { saved: f.shortName }) };
    return { id: f.id, ...name, birthday: f.birthday };
  });
}

// How the chat picks a friend's lines (specs/015-notes, "What the AI reads, job by job"): for the friend a message is
// about, lines dated from 7 days ago to 90 days ahead, then lines sharing a word with the message, then the newest, 40
// in all; for ideas, lines dated in the next 30 days, then the newest from the last 30 days, 20 in all; for the other
// friends the chat is about, their newest 5 (decision 2026-12-21-three-friends-per-chat).
export type LinesFor = "tell" | "ideas" | "background";

async function linesFor(pool: pg.Pool, userId: string, friend: StoredFriend, today: string, job: LinesFor, text: string): Promise<AiLine[]> {
  if (job === "background") return linesAbout(pool, userId, friend.id, { from: "0001-01-01", most: NOTES_OTHERS, audience: { to: "you" }, today });
  if (job === "ideas") {
    return chatLinesAbout(pool, userId, friend.id, { dated: { from: today, to: addDays(today, 30) }, words: "", writtenFrom: addDays(today, -30), most: IDEAS_LINES, today });
  }
  const dated = { from: addDays(today, -7), to: addDays(today, 90) };
  return chatLinesAbout(pool, userId, friend.id, { dated, words: withoutNames(text, [friend.shortName, friend.firstName]), writtenFrom: null, most: TELL_LINES, today });
}

// The friend as the chat reads them: rhythm, last 10 bubbles, the lines `job` picks (crisis lines never), What Nudge
// knows and what's saved on their page. The chat's answer is for you, so every share goes, each line and fact with who a
// text drafted with it may go to (reachOf); a line whose fact you removed never goes ("from then on the AI never gets it").
async function aboutFriend(pool: pg.Pool, userId: string, friend: StoredFriend, today: string, job: LinesFor, text: string): Promise<AboutFriend> {
  const recent = await pool.query<{ title: string; counts_as: CountsAs; outcome: string }>(RECENT, [userId, [friend.id], null]);
  const lines = await linesFor(pool, userId, friend, today, job, text);
  const known = await currentKnown(pool, userId, friend.id, today);
  const reach = (line: Pick<Fact, "share" | "writtenOn" | "friendIds" | "replacedBy">) => reachOf(line, friend.id, today);
  // The due day of the stretch running today, as the Friends tab shows it; none with rhythm None or on a break.
  const stretch = stretchOf(friend, today);
  return {
    id: friend.id,
    // Nudge's lines and the model read the plain name ("Ingrid", for "Ingrid ❤️"; docs/copy.md, "Names in sentences").
    shortName: plainName(friend.shortName),
    rhythm: friend.rhythmDays === null || stretch === null ? null : { days: friend.rhythmDays, dueOn: stretch.dueOn },
    recent: recent.rows.map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
    notes: [
      ...lines.map((l): ChatNote => ({ written: l.written, text: l.text, on: l.on, fact: false, reach: reach(l) })),
      ...known.facts.map((f): ChatNote => ({ written: f.writtenOn, text: f.text, on: null, fact: true, reach: reach(f) })),
    ],
    patterns: known.patterns,
    profile: {
      birthday: friend.birthday,
      birthdayNudges: friend.birthdayNudges,
      toCome: await birthdayNudgesComing(pool, userId, friend, today),
      nudgesADay: friend.nudgesADay,
      pronouns: friend.pronouns,
      onBreak: onBreakOn(friend, today) ? { until: friend.breakUntil } : null,
      rhythmNudge: await rhythmNudgeComing(pool, userId, friend, today),
    },
  };
}

// A Me line or fact as the chat reads it. None is any friend's own, so a text drafted with it may go anywhere when its
// share is open, and otherwise to no one (factsFor's group rule).
const myNote = (line: MeLine, today: string): ChatNote => ({
  written: line.written,
  text: line.text,
  on: line.fact ? null : line.on,
  fact: line.fact,
  reach: factsFor({ to: "group" }, [line], today).length > 0 ? { to: "anyone" } : { to: "you" },
});

// Your open promises from today on (at most 200, soonest first), for the guard that keeps the chat from offering one of
// them again (spec 010, "No second copy of a saved promise"). Only your friends who still have it open count: a
// promise called off, kept or in Recently deleted is no copy.
const SAVED_MOST = 200;
type Ping = { day: string; time: string };
async function savedPromises(pool: pg.Pool, userId: string, today: string): Promise<(SavedPromise & { pings: Ping[] })[]> {
  // Its pings: the ones its Remind me still has to send, none when switched off.
  const found = await pool.query<{ id: string; what: string; day: string; time: string | null; friend_ids: string[]; pings: Ping[] }>(
    `select b.id, b.text as what, b.day::text as day, to_char(b.time, 'HH24:MI') as time,
            coalesce(array_agg(p.friend_id) filter (where p.friend_id is not null), '{}') as friend_ids,
            coalesce((select json_agg(json_build_object('day', rp.day::text, 'time', to_char(rp.time, 'HH24:MI')) order by rp.day, rp.time)
                      from reminders r join reminder_pings rp on rp.reminder_id = r.id
                      where r.promise_id = b.id and r.user_id = $1 and r.switched_off_at is null and r.deleted_at is null and rp.sent_at is null), '[]') as pings
     from bubbles b join bubble_members p on p.bubble_id = b.id
     where p.user_id = $1 and b.kind = 'promise' and b.deleted_at is null and b.day >= $2::date and p.state = 'open'
     group by b.id order by b.day, b.time nulls last limit $3`,
    [userId, today, SAVED_MOST],
  );
  return found.rows.map((r) => ({ id: r.id, what: r.what, day: r.day, time: r.time, friendIds: r.friend_ids, pings: r.pings }));
}

// The pinned bubble as Nudge reads it; null when it isn't one of yours.
async function pinnedBubble(pool: pg.Pool, userId: string, id: string): Promise<string | null> {
  const found = await pool.query<{ kind: string; what: string; details: string; day: string | null }>(
    `select b.kind, b.text as what, b.details, b.day::text as day
     from bubbles b join bubble_members p on p.bubble_id = b.id
     where p.user_id = $1 and b.id = $2 and b.deleted_at is null limit 1`,
    [userId, id],
  );
  const bubble = found.rows[0];
  return bubble === undefined ? null : JSON.stringify(bubble);
}

// The friends on a bubble of yours.
async function friendsOn(pool: pg.Pool, userId: string, bubbleId: string): Promise<string[]> {
  const found = await pool.query<{ friend_id: string }>("select friend_id from bubble_members where user_id = $1 and bubble_id = $2 and friend_id is not null", [userId, bubbleId]);
  return found.rows.map((r) => r.friend_id);
}

// The off switches (specs/010-nudge-agent, "Off switches"; Railway variables, no deploy needed): AGENT_ENABLED=false
// turns all of it off, and AGENT_JOBS, when set, lists the jobs left on (tell, ideas, draft, tidy, read: Notes'
// reading call).
export function jobEnabled(env: Record<string, string | undefined>, job: "tell" | "tidy" | "draft" | "read"): boolean {
  const jobs = env.AGENT_JOBS?.split(",").map((name) => name.trim());
  return env.AGENT_ENABLED !== "false" && (jobs === undefined || jobs.includes(job));
}

// Each message's steps (tell.ts, TellTrace) by account and actionId, the latest 50 for an hour, kept in memory for the
// chat inspector (apps/api/evals/inspector), which reads one right after its message. Never logged or stored, never
// part of the chat's answer, and gone long before the 14 days ai_calls keeps the words.
export interface AgentTraces {
  keep(userId: string, actionId: string, trace: TellTrace): void;
  find(userId: string, actionId: string): TellTrace | null;
}
const TRACES_KEPT = 50;
const TRACE_KEPT_MS = 60 * 60_000;

// Only the Mac's API (APP_ENV local, as `pnpm dev` and the inspector run it) and staging's keep traces, so Tim can
// inspect his own staging chats (2026-12-20); production gets null and never collects one.
export function tracesFor(env: Record<string, string | undefined>, now: () => number = Date.now): AgentTraces | null {
  if (env.APP_ENV !== "local" && env.APP_ENV !== "staging") return null;
  // Oldest first, as kept: an hour old or past the latest 50, a trace goes.
  const kept = new Map<string, { trace: TellTrace; at: number }>();
  const forgetOld = () => {
    for (const [key, { at }] of kept) if (kept.size > TRACES_KEPT || now() - at > TRACE_KEPT_MS) kept.delete(key);
  };
  return {
    keep(userId, actionId, trace) {
      kept.set(`${userId} ${actionId}`, { trace, at: now() });
      forgetOld();
    },
    find(userId, actionId) {
      forgetOld();
      return kept.get(`${userId} ${actionId}`)?.trace ?? null;
    },
  };
}

// `on` is jobEnabled's answer for each job; with no Anthropic key (ai null) the agent is off too.
// Your account comes from `users`, so staging's pretend days move "today" as on every other route.
export function createAgent(
  pool: pg.Pool,
  ai: Ai | null,
  {
    on,
    friends,
    users,
    traces = null,
  }: { on: { tell: boolean; tidy: boolean }; friends: FriendStore; users: UserStore; traces?: AgentTraces | null },
): Agent {
  // Messages being answered now, by account and actionId: a copy sent meanwhile waits for the same answer instead of
  // paying for a second call (one server process).
  const inFlight = new Map<string, Promise<AgentAnswer>>();
  return {
    async tidy(userId, now, words) {
      const user = await users.find(userId);
      if (user === null) return { text: words, tidied: false };
      const allowed = (await gate(pool, userId, now, words, on.tidy && ai !== null)) === null;
      return tidyWords(ai, pool, { id: userId, timeZone: user.timeZone }, words, now, allowed);
    },
    // Once per card: a second save of the same card (a retry) changes nothing.
    async saved(userId, saved) {
      const call = await pool.query<{ id: string; saved_cards: { card: number }[] | null; output_text: string | null }>(
        `select id, saved_cards, output_text from ai_calls
         where user_id = $1 and purpose = 'tell' and action_id = $2 and result = 'ok'
         order by created_at desc limit 1`,
        [userId, saved.actionId],
      );
      const row = call.rows[0];
      if (row === undefined) return "not_found";
      // While the answer is kept (14 days), the card must be one it had, of that kind (from /code-review).
      if (row.output_text !== null) {
        const told = JSON.parse(row.output_text) as { answer?: { kind?: string; cards?: { kind: string }[] } };
        const card = told.answer?.kind === "cards" || told.answer?.kind === "talk" ? told.answer.cards?.[saved.card] : undefined;
        if (card?.kind !== saved.kind) return "no_card";
      }
      if (row.saved_cards?.some((c) => c.card === saved.card) === true) return "saved";
      const entry = { card: saved.card, kind: saved.kind, edited: [...new Set(saved.edited)] };
      await pool.query(
        `update ai_calls set saved_cards = coalesce(saved_cards, '[]'::jsonb) || jsonb_build_array($2::jsonb)
         where id = $1 and not coalesce(saved_cards, '[]'::jsonb) @> jsonb_build_array(jsonb_build_object('card', $3::int))`,
        [row.id, JSON.stringify(entry), saved.card],
      );
      return "saved";
    },
    message(userId, now, message) {
      const key = `${userId} ${message.actionId}`;
      const running = inFlight.get(key);
      if (running !== undefined) return running;
      const answer = answerOnce(userId, now, message).finally(() => inFlight.delete(key));
      inFlight.set(key, answer);
      return answer;
    },
  };

  // The answer with what Nudge looked at: its look-ups, the friends whose notes went with the message, and the day
  // code checked. The lines are extra: a problem with them never loses the answer itself.
  async function withLooked(
    userId: string,
    told: Told,
    about: { looks: () => Looked[] | Promise<Looked[]>; noted: (told: Told & { outcome: "answered" }) => string[] | Promise<string[]>; yours: StoredFriend[]; today: string },
  ): Promise<AgentAnswer> {
    if (told.outcome !== "answered") return told;
    try {
      const noted = await about.noted(told);
      return { ...told, looked: await lookedAt(pool, userId, { told, looks: await about.looks(), noted, friends: about.yours, today: about.today }) };
    } catch (error) {
      // The error's name only: its message can hold the answer's words.
      ai?.report("The looked lines failed", error instanceof Error ? error.name : "unknown");
      return { ...told, looked: [] };
    }
  }

  // Keeps only the ids of the friends with a notes line, so a resend never says it looked at notes added since. The
  // lines themselves hold your promises' words, and the answer's log holds masked words only (from review of #815).
  async function keepNoted(userId: string, actionId: string, noted: string[]): Promise<void> {
    await pool.query(
      `update ai_calls set output_text = (output_text::jsonb || jsonb_build_object('noted', $3::jsonb))::text
       where user_id = $1 and purpose = 'tell' and action_id = $2 and result = 'ok' and output_text is not null`,
      [userId, actionId, JSON.stringify(noted)],
    );
  }

  async function answerOnce(userId: string, now: Date, message: AgentMessage): Promise<AgentAnswer> {
    const resent = await answered(pool, userId, message);
    if (resent !== null && resent.outcome !== "answered") return resent;
    const user = await users.find(userId);
    if (user === null) return { outcome: "not_found" };
    if (resent !== null) {
      const { noted = [], ...told } = resent;
      const [yours, today] = [await friends.list(userId, user.timeZone), todayFor(user, now).date];
      const looks = async () => keptLookLines(await keptLooks(pool, userId, message.actionId), yours, today);
      return withLooked(userId, told, { looks, noted: () => noted, yours, today });
    }
    const stopped = await gate(pool, userId, now, message.text, on.tell && ai !== null);
    if (stopped !== null || ai === null) return { outcome: stopped ?? "daily_limit" };
    if (!(await allYourFriends(pool, userId, message.friendIds ?? []))) return { outcome: "bad_request" };
    const pinned = message.pinnedId === undefined ? null : await pinnedBubble(pool, userId, message.pinnedId);
    if (message.pinnedId !== undefined && pinned === null) return { outcome: "not_found" };
    const context = await contextFor(userId, user, now, message);
    const { today, yours, picks, friend, sent: about } = context;
    // Staging's Next day moves the chat's clock with today, as the check-in's (from /code-review of #592: the model got
    // the real date beside the pretend today). Production's days_ahead is always 0. Limits and logs keep the real time.
    const clock = clockFor(user, now);
    const ask = {
      text: message.text,
      spoken: message.spoken,
      friends: forPicking(yours),
      today,
      date: localAt(user.timeZone, clock).day,
      time: localAt(user.timeZone, clock).time,
      timeZone: user.timeZone,
      clock,
      pinned,
      turns: message.turns,
      cards: message.cards ?? [],
      about: friend === null ? null : (about[0] ?? null),
      alsoAbout: friend === null ? about : about.slice(1),
      picked: picks.map((f) => ({ id: f.id, fullName: fullName(f) })),
      me: (await meLines(pool, userId, today)).map((line) => myNote(line, today)),
      saved: await savedPromises(pool, userId, today),
    };
    const keep = traces === null ? undefined : (trace: TellTrace) => { traces.keep(userId, message.actionId, trace); };
    let looked: Look[] = [];
    let used: string[] = [];
    const told = await tell(ai, pool, { id: userId, timeZone: user.timeZone }, ask, message.actionId, now, keep, (ran, notesOf) => { looked = ran; used = notesOf; });
    const noted = async (answered: Told & { outcome: "answered" }) => {
      const pinnedFriends = message.pinnedId === undefined ? [] : await friendsOn(pool, userId, message.pinnedId);
      const ids = notedFriends(about, answered, { named: [...picks, ...namedIn(yours, `${message.text}\n${answered.line}`).map((found) => found.friend)].map((f) => f.id).concat(pinnedFriends), used });
      await keepNoted(userId, message.actionId, ids);
      return ids;
    };
    return withLooked(userId, told, { looks: () => lookLines(looked, yours, today), noted, yours, today });
  }

  // Your friends, the one the message is about, and what's sent about the friends the chat is about.
  async function contextFor(userId: string, user: Account, now: Date, message: AgentMessage): Promise<Context> {
    const today = todayFor(user, now).date;
    const yours = mostDueFirst(await friends.list(userId, user.timeZone), today);
    // The friends the message means: those you picked with @, each once, then those it names beside them.
    const picks = [...new Set(message.friendIds)].flatMap((id) => yours.filter((f) => f.id === id));
    const names = yours.map((f) => ({ id: f.id, shortName: f.shortName, fullName: fullName(f) }));
    const beside = besidePicks(message.text, names, picks.map((f) => f.id)).map((f) => f.id);
    const others = yours.filter((f) => beside.includes(f.id));
    const meant = [...new Set([...picks, ...mentionedIn(message.text, others)])];
    // The ideas just before only carry over to a message that names nobody and isn't for you ("Only texts"), never to
    // "ideas for myself" or "Priya and Sam" (from /code-review).
    const carries = meant.length === 0 && !FOR_YOU.test(message.text);
    const carried = carries ? ideasFriend(yours, message.turns) : null;
    const friend = meant.length === 1 ? (meant[0] ?? null) : carried;
    // Ideas for the friend the message is about: asked for, or a quick reply after them ("Only texts"). Anything else
    // after ideas ("when is her interview?") reads the lines for talk and cards (from /code-review).
    const reply = friend !== null && friend === carried && IDEA_REPLIES.has(message.text.trim().toLowerCase());
    const first: LinesFor = friend !== null && (reply || ASKS_IDEAS.test(message.text)) ? "ideas" : "tell";
    // The friends the chat is about: the first with the lines its job picks, the others as background (talk first).
    const theirs = chatFriends(others, message.text, message.turns, friend === null ? picks : [friend]);
    const [about, all] = await Promise.all([
      Promise.all(theirs.map((f, i) => aboutFriend(pool, userId, f, today, i === 0 ? first : "background", message.text))),
      // Every line find_notes would search, so Claude knows how many weren't sent. An answer can do without the count.
      theirs.length === 0 ? null : countLines(pool, userId, theirs.map((f) => f.id)).catch((error: unknown) => {
        ai?.report("Counting a friend's notes failed", error instanceof Error ? error.name : "unknown");
        return null;
      }),
    ]);
    const sent = about.map((f) => ({ ...f, notesInAll: all?.get(f.id) }));
    return { today, yours, picks, friend, sent };
  }
}

interface Context {
  today: string;
  yours: StoredFriend[];
  // The friends you picked with @.
  picks: StoredFriend[];
  // The friend the message is about; null for none.
  friend: StoredFriend | null;
  // What's sent about each friend the chat is about, `friend` first.
  sent: AboutFriend[];
}
