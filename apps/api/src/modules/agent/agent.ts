// A message to Nudge from the chat (specs/010-nudge-agent, layers 1 and 2): a resend answers what it answered, then
// the gate, then what is sent (your friends' short names, the pinned bubble, the chat's turns, and for the one friend
// the message names, their rhythm, last 10 bubbles and saved notes), then tell (modules/ai/tell.ts).
import type pg from "pg";
import { clockFor } from "../../rules/checkin.js";
import { todayFor } from "../../rules/day.js";
import { localAt } from "../../rules/reminders.js";
import { mentionedAt, mentionedIn, plainName } from "../../rules/friend-names.js";
import { stretchOf } from "../../rules/rhythm.js";
import type { CountsAs } from "../../rules/stars.js";
import type { Ai, RecentBubble } from "../ai/nudges.js";
import { FOR_YOU, IDEAS_LINE, lastNudgeLine, tell, withYourDetails, yourWords, type AboutFriend, type OpenCard, type TellAsk, type TellTrace, type Told } from "../ai/tell.js";
import { tidyWords, type Tidied } from "../ai/tidy.js";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import type { FriendStore, StoredFriend } from "../friends/friends.js";
import type { UserStore } from "../me/users.js";
import { reachOf, type Share } from "../notes/knows.js";
import { RECENT } from "../nudges/night.js";
import { gate, type GateAnswer } from "./gate.js";

export interface AgentMessage {
  actionId: string;
  text: string;
  spoken: boolean;
  // A bubble of yours the message is about (an Ask Nudge pill on a nudge or promise).
  pinnedId?: string | undefined;
  turns: { from: "you" | "nudge"; text: string }[];
  // The chat's open cards, each with the app's ref (left out by app builds from before refs).
  cards?: OpenCard[] | undefined;
}

export type AgentAnswer = Told | { outcome: GateAnswer } | { outcome: "not_found" };

export interface Agent {
  message(userId: string, now: Date, message: AgentMessage): Promise<AgentAnswer>;
  // Your spoken words tidied, or as they were (not tidied) when Nudge can't be used.
  tidy(userId: string, now: Date, words: string): Promise<Tidied>;
  // A card of a message's answer saved, with the fields changed by hand first: not_found when no answered message of
  // yours has that actionId, no_card when its answer had no such card.
  saved(userId: string, saved: SavedCard): Promise<"saved" | "not_found" | "no_card">;
}

// The fields of a chat card you can change before saving it (the app's card, ChatModel's comparison).
export const EDITABLE = ["what", "details", "line", "day", "time", "happensOn", "friends", "countsAs", "pings"] as const;
export interface SavedCard {
  actionId: string;
  // The card's place in the answer, from 0.
  card: number;
  kind: "promise" | "reminder" | "note";
  edited: (typeof EDITABLE)[number][];
}

// The most friends a chat is about (spec 010, decision 11; talk first), and the most saved notes sent about each,
// newest first: the first friend 20, the others 5, as background (decision 2026-12-21-three-friends-per-chat).
const ABOUT_MOST = 3;
const NOTES_FIRST = 20;
const NOTES_OTHERS = 5;

// The answer a message with this actionId had, your phone numbers and emails put back; null when it's new, or when its
// call failed (Try again calls again). A crisis kept no words; one whose words were cleared after 14 days answers can't
// help.
async function answered(pool: pg.Pool, userId: string, message: AgentMessage): Promise<AgentAnswer | null> {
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
  return JSON.parse(withYourDetails(row.output_text, yours)) as Told;
}

// The one friend whose short name is in the message as a whole name ("Noah", "Noah's", "Sam K."); null for none, or for
// more than one.
function named(friends: StoredFriend[], text: string): StoredFriend | null {
  // Two friends with the name count as two, so "Noah and Sam" with two Noahs is about no one (from /code-review of #590).
  const found = mentionedIn(text, friends);
  return found.length === 1 ? (found[0] ?? null) : null;
}

// The friends the chat is about, at most 3: `first` (the one the message names, or the one the ideas just before were
// for), then the friends your message names in the order you wrote them, then those named in the turns, newest turn
// first. Two friends saved under the same name are neither: there's no telling which one a turn means.
export function chatFriends(friends: StoredFriend[], text: string, turns: { text: string }[], first: StoredFriend | null): StoredFriend[] {
  const keys = friends.map((f) => plainName(f.shortName).toLowerCase());
  const count = new Map<string, number>();
  for (const key of keys) count.set(key, (count.get(key) ?? 0) + 1);
  const unique = friends.filter((_, i) => count.get(keys[i] ?? "") === 1);
  const inOrder = (words: string) => mentionedAt(words, unique).sort((a, b) => a.at - b.at).map((found) => found.friend);
  const named = [...(first === null ? [] : [first]), inOrder(text), ...turns.toReversed().map((turn) => inOrder(turn.text))].flat();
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
// titles ("Dinner with Rachel"; docs/copy.md), and the full name of a friend whose name starts like another friend's
// ("Sam K." and "Sam L."), so "Sam Kim" and "Sam Lee" can be told apart.
function forPicking(friends: StoredFriend[]): TellAsk["friends"] {
  const first = (f: StoredFriend) => plainName(f.shortName).toLowerCase().split(" ")[0];
  return friends.map((f) => {
    const shared = f.lastName !== null && friends.some((other) => other.id !== f.id && first(other) === first(f));
    const fullName = shared ? plainName(`${f.firstName} ${f.lastName ?? ""}`) : undefined;
    return { id: f.id, shortName: plainName(f.shortName), ...(fullName === undefined ? {} : { fullName }) };
  });
}

async function aboutFriend(pool: pg.Pool, userId: string, friend: StoredFriend, today: string, notesSent: number): Promise<AboutFriend> {
  const recent = await pool.query<{ title: string; counts_as: CountsAs; outcome: string }>(RECENT, [userId, [friend.id], null]);
  // Lines with the gate's crisis words are never sent (specs/015-notes). The word list is code, not SQL, so the newest
  // lines are read a page at a time and the crisis ones dropped, until there are `notesSent` others or none are left.
  // Each line comes with what reachOf needs: the line's share, the newer line that replaced it, and every friend it's
  // tagged to, those in Recently deleted too (a line about Sam and Jun is never Sam's alone).
  // A line whose fact you removed from What Nudge knows is never sent ("from then on the AI never gets it").
  type NoteRow = { written: string; text: string; share: Share | null; replacedBy: string | null; friendIds: string[] };
  const notes: NoteRow[] = [];
  for (let offset = 0; notes.length < notesSent; offset += notesSent) {
    const page = await pool.query<NoteRow>(
      `select l.written_on::text as written, l.text, l.share, l.replaced_by::text as "replacedBy",
              array(select o.friend_id::text from note_tags o
                    where o.line_id = l.id and o.user_id = l.user_id and o.state in ('you', 'auto')) as "friendIds"
       from note_lines l join notes n on n.id = l.note_id
       join note_tags t on t.line_id = l.id and t.user_id = l.user_id
       where l.user_id = $1 and n.deleted_at is null and t.friend_id = $2 and t.state in ('you', 'auto')
         and l.known is distinct from 'removed'
       order by l.written_on desc, l.position desc limit $3 offset $4`,
      [userId, friend.id, notesSent, offset],
    );
    for (const line of page.rows) {
      if (notes.length < notesSent && !soundsLikeCrisis(line.text)) notes.push(line);
    }
    if (page.rows.length < notesSent) break;
  }
  // The due day of the stretch running today, as the Friends tab shows it; none with rhythm None or on a break.
  const stretch = stretchOf(friend, today);
  return {
    id: friend.id,
    // Nudge's lines and the model read the plain name ("Rachel", for "Rachel ❤️"; docs/copy.md, "Names in sentences").
    shortName: plainName(friend.shortName),
    rhythm: friend.rhythmDays === null || stretch === null ? null : { days: friend.rhythmDays, dueOn: stretch.dueOn },
    recent: recent.rows.map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
    notes: notes.map((n) => ({
      written: n.written,
      text: n.text,
      reach: reachOf({ share: n.share, writtenOn: n.written, friendIds: n.friendIds, replacedBy: n.replacedBy }, friend.id, today),
    })),
  };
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
        const card = told.answer?.kind === "cards" ? told.answer.cards?.[saved.card] : undefined;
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

  async function answerOnce(userId: string, now: Date, message: AgentMessage): Promise<AgentAnswer> {
    const resent = await answered(pool, userId, message);
    if (resent !== null) return resent;
    const user = await users.find(userId);
    if (user === null) return { outcome: "not_found" };
    const stopped = await gate(pool, userId, now, message.text, on.tell && ai !== null);
    if (stopped !== null || ai === null) return { outcome: stopped ?? "daily_limit" };
    const pinned = message.pinnedId === undefined ? null : await pinnedBubble(pool, userId, message.pinnedId);
    if (message.pinnedId !== undefined && pinned === null) return { outcome: "not_found" };
    const today = todayFor(user, now).date;
    const yours = mostDueFirst(await friends.list(userId, user.timeZone), today);
    // The ideas just before only carry over to a message that names nobody and isn't for you ("Only texts"), never to
    // "ideas for myself" or "Priya and Sam" (from /code-review).
    const carries = mentionedIn(message.text, yours).length === 0 && !FOR_YOU.test(message.text);
    const friend = named(yours, message.text) ?? (carries ? ideasFriend(yours, message.turns) : null);
    // Staging's Next day moves the chat's clock with today, as the check-in's (from /code-review of #592: the model got
    // the real date beside the pretend today). Production's days_ahead is always 0. Limits and logs keep the real time.
    const clock = clockFor(user, now);
    // The friends the chat is about, the first with 20 notes, the others 5 (talk first).
    const about = await Promise.all(
      chatFriends(yours, message.text, message.turns, friend).map((f, i) => aboutFriend(pool, userId, f, today, i === 0 ? NOTES_FIRST : NOTES_OTHERS)),
    );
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
    };
    const keep = traces === null ? undefined : (trace: TellTrace) => { traces.keep(userId, message.actionId, trace); };
    return tell(ai, pool, { id: userId, timeZone: user.timeZone }, ask, message.actionId, now, keep);
  }
}
