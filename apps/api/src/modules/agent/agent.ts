// A message to Nudge from the chat (specs/010-nudge-agent, layers 1 and 2): a resend answers what it answered, then
// the gate, then what is sent (your friends' short names, the pinned bubble, the chat's turns, and for the one friend
// the message names, their rhythm, last 10 bubbles and saved notes), then tell (modules/ai/tell.ts).
import type pg from "pg";
import { todayFor } from "../../rules/day.js";
import type { CountsAs } from "../../rules/stars.js";
import type { Ai, RecentBubble } from "../ai/nudges.js";
import { tell, type AboutFriend, type Told } from "../ai/tell.js";
import { tidyWords, type Tidied } from "../ai/tidy.js";
import type { FriendStore, StoredFriend } from "../friends/friends.js";
import { RECENT } from "../nudges/night.js";
import { gate, type GateAnswer } from "./gate.js";

export interface AgentMessage {
  actionId: string;
  text: string;
  spoken: boolean;
  // A bubble of yours the message is about (an Ask Nudge pill on a nudge or promise).
  pinnedId?: string | undefined;
  turns: { from: "you" | "nudge"; text: string }[];
}

export type AgentAnswer = Told | { outcome: GateAnswer } | { outcome: "not_found" };

export interface Agent {
  message(userId: string, now: Date, message: AgentMessage): Promise<AgentAnswer>;
  // Your spoken words tidied, or as they were (not tidied) when Nudge can't be used.
  tidy(userId: string, now: Date, words: string): Promise<Tidied>;
}

// The most saved notes sent about a friend, newest first.
const NOTES_SENT = 20;

// The answer a message with this actionId had; null when it's new. A crisis kept no words; one whose words were
// cleared after 14 days answers can't help.
async function answered(pool: pg.Pool, userId: string, actionId: string): Promise<AgentAnswer | null> {
  const found = await pool.query<{ result: string; output_text: string | null }>(
    "select result, output_text from ai_calls where user_id = $1 and purpose = 'tell' and action_id = $2",
    [userId, actionId],
  );
  const row = found.rows[0];
  if (row === undefined) return null;
  if (row.result === "crisis") return { outcome: "crisis" };
  return row.output_text === null ? { outcome: "cannot_help" } : (JSON.parse(row.output_text) as Told);
}

// The one friend whose short name is a word of the message; null for none, or for more than one.
function named(friends: StoredFriend[], text: string): StoredFriend | null {
  const words = new Set(text.toLowerCase().match(/[\p{L}\p{N}'.]+/gu) ?? []);
  const found = friends.filter((f) => words.has(f.shortName.toLowerCase()));
  return found.length === 1 ? (found[0] ?? null) : null;
}

async function aboutFriend(pool: pg.Pool, userId: string, friend: StoredFriend): Promise<AboutFriend> {
  const recent = await pool.query<{ title: string; counts_as: CountsAs; outcome: string }>(RECENT, [userId, [friend.id], null]);
  const notes = await pool.query<{ text: string }>(
    `select line->>'text' as text
     from notes n cross join jsonb_array_elements(n.body) line
     join note_tags t on t.note_id = n.id and t.line_id = (line->>'id')::uuid
     where n.user_id = $1 and n.deleted_at is null and t.friend_id = $2
     order by n.day desc limit $3`,
    [userId, friend.id, NOTES_SENT],
  );
  const { rhythmDays, rhythmDueOn } = friend;
  return {
    shortName: friend.shortName,
    rhythm: rhythmDays === null || rhythmDueOn === null ? null : { days: rhythmDays, dueOn: rhythmDueOn },
    recent: recent.rows.map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
    notes: notes.rows.map((n) => n.text),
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

const localTime = (timeZone: string, now: Date): string =>
  new Intl.DateTimeFormat("en-GB", { timeZone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).format(now);

// The off switches (specs/010-nudge-agent, "Off switches"; Railway variables, no deploy needed): AGENT_ENABLED=false
// turns all of it off, and AGENT_JOBS, when set, lists the jobs left on (tell, ideas, draft, tidy).
export function jobEnabled(env: Record<string, string | undefined>, job: "tell" | "tidy"): boolean {
  const jobs = env.AGENT_JOBS?.split(",").map((name) => name.trim());
  return env.AGENT_ENABLED !== "false" && (jobs === undefined || jobs.includes(job));
}

// `on` is jobEnabled's answer for each job; with no Anthropic key (ai null) the agent is off too.
export function createAgent(pool: pg.Pool, ai: Ai | null, on: { tell: boolean; tidy: boolean }, friends: FriendStore): Agent {
  const timeZoneOf = async (userId: string) =>
    (await pool.query<{ time_zone: string }>("select time_zone from users where id = $1", [userId])).rows[0]?.time_zone;
  return {
    async tidy(userId, now, words) {
      const timeZone = await timeZoneOf(userId);
      if (timeZone === undefined) return { text: words, tidied: false };
      const allowed = (await gate(pool, userId, now, words, on.tidy && ai !== null)) === null;
      return tidyWords(ai, pool, { id: userId, timeZone }, words, now, allowed);
    },
    async message(userId, now, message) {
      const resent = await answered(pool, userId, message.actionId);
      if (resent !== null) return resent;
      const found = await pool.query<{ timeZone: string; daysAhead: number }>(
        `select time_zone as "timeZone", days_ahead as "daysAhead" from users where id = $1`,
        [userId],
      );
      const user = found.rows[0];
      if (user === undefined) return { outcome: "not_found" };
      const stopped = await gate(pool, userId, now, message.text, on.tell && ai !== null);
      if (stopped !== null || ai === null) return { outcome: stopped ?? "daily_limit" };
      const pinned = message.pinnedId === undefined ? null : await pinnedBubble(pool, userId, message.pinnedId);
      if (message.pinnedId !== undefined && pinned === null) return { outcome: "not_found" };
      const yours = await friends.list(userId, user.timeZone);
      const friend = named(yours, message.text);
      const ask = {
        text: message.text,
        spoken: message.spoken,
        friends: yours.map((f) => ({ id: f.id, shortName: f.shortName })),
        today: todayFor(user, now).date,
        time: localTime(user.timeZone, now),
        timeZone: user.timeZone,
        pinned,
        turns: message.turns,
        about: friend === null ? null : await aboutFriend(pool, userId, friend),
      };
      return tell(ai, pool, { id: userId, timeZone: user.timeZone }, ask, message.actionId, now);
    },
  };
}
