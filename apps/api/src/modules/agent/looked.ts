// What Nudge looked at, shown above its reply (specs/010-nudge-agent, "The chat feels like an agent"): written here
// from what was sent to the AI, the look-ups code ran for it (look-lines.ts) and what code checked, never by the model, so
// a line can't claim a step that didn't happen.
import type pg from "pg";
import type { CountsAs } from "../../rules/stars.js";
import { plainName } from "../../rules/friend-names.js";
import { sentenceOf } from "../../rules/sentences.js";
import { onDay } from "../../rules/words.js";
import type { AboutFriend, Told } from "../ai/tell.js";
import type { StoredFriend } from "../friends/friends.js";
import { dateOf, dayName } from "./look-lines.js";

export interface Looked {
  // "Looked at your notes about Noah", "Checked your Saturday".
  text: string;
  // What code found, shown when the line is opened: "Sat, Dec 26: nothing else planned". Empty for a notes line.
  details: string[];
  // The friend whose notes went (tapping opens their page); null for a day's or a look-up's line.
  friendId: string | null;
}

// The most lines above one reply.
export const LOOKED_MAX = 3;

// The friends whose notes or What Nudge knows went with the message and who the reply is about: `named` (the message or
// Nudge's own words name them, or the message is about a bubble they're on), `used` (the answer used a note of theirs),
// or a card or idea of the answer is with them. Notes that went only because an earlier message named a friend get no line.
export function notedFriends(sent: AboutFriend[], told: Told & { outcome: "answered" }, { named, used }: { named: string[]; used: string[] }): string[] {
  const about = new Set([...named, ...used, ...withFriends(told.answer)]);
  return sent.filter((friend) => about.has(friend.id) && friend.notes.length + friend.patterns.length > 0).map((friend) => friend.id);
}

// The friends on an answer's cards and ideas.
function withFriends(answer: (Told & { outcome: "answered" })["answer"]): (string | null)[] {
  if (answer.kind === "ideas") return answer.ideas.flatMap((idea) => idea.friendIds);
  if (answer.kind !== "cards" && answer.kind !== "talk") return [];
  return answer.cards.flatMap((card) => (card.kind === "promise" ? card.friendIds : [card.friendId]));
}

// One line for each friend in `noted`, then one for the day of the first promise card with a day: what's already on it,
// and when you last caught up with its first friend. The look-ups' lines (`looks`) come first; at most 3 in all, the
// day's before the friends'.
export async function lookedAt(
  pool: pg.Pool,
  userId: string,
  { told, looks, noted, friends, today }: { told: Told; looks: Looked[]; noted: string[]; friends: StoredFriend[]; today: string },
): Promise<Looked[]> {
  if (told.outcome !== "answered") return [];
  const day = await checkedDay(pool, userId, told, friends, today);
  const notes = noted.flatMap((id): Looked[] => {
    const friend = friends.find((f) => f.id === id);
    return friend === undefined ? [] : [{ text: `Looked at your notes about ${plainName(friend.shortName)}`, details: [], friendId: id }];
  });
  // A look at the card's own day is the day's line already.
  const first = looks.filter((look) => look.text !== day?.text);
  const left = Math.max(0, LOOKED_MAX - first.length - (day === null ? 0 : 1));
  return [...first, ...notes.slice(0, left), ...(day === null ? [] : [day])].slice(0, LOOKED_MAX);
}

async function checkedDay(pool: pg.Pool, userId: string, told: Told & { outcome: "answered" }, friends: StoredFriend[], today: string): Promise<Looked | null> {
  const { answer } = told;
  if (answer.kind !== "cards" && answer.kind !== "talk") return null;
  const card = answer.cards.find((c) => c.kind === "promise" && c.day !== null);
  if (card?.kind !== "promise" || card.day === null) return null;
  const on = await pool.query<{ text: string; counts_as: CountsAs | null; friend_ids: string[] }>(
    `select b.text, b.counts_as,
            coalesce(array_agg(p.friend_id order by p.created_at, p.friend_id) filter (where p.friend_id is not null), '{}') as friend_ids
     from bubbles b join bubble_members p on p.bubble_id = b.id
     where p.user_id = $1 and b.kind = 'promise' and b.deleted_at is null and p.state = 'open' and b.day = $2::date
     group by b.id order by b.time nulls last, b.created_at, b.id`,
    [userId, card.day],
  );
  const date = dateOf(card.day);
  // Each plan with who it's with ("Hotpot with Rachel"), as everywhere else (docs/copy.md, "Names in sentences").
  const plans = on.rows.map((row) => {
    const names = row.friend_ids.flatMap((id) => friends.find((f) => f.id === id)?.shortName ?? []);
    return sentenceOf(row.text, names, row.counts_as).shortSentence;
  });
  const planned = plans.length === 0 ? "nothing else planned" : plans.length === 1 ? (plans[0] ?? "") : `${plans[0] ?? ""} and ${String(plans.length - 1)} more`;
  const friend = friends.find((f) => f.id === card.friendIds[0]);
  const since = friend === undefined ? null : sinceLine(friend, today);
  return { text: `Checked ${dayName(card.day, today)}`, details: [`${date}: ${planned}`, ...(since === null ? [] : [since])], friendId: null };
}

// "Nothing with Noah since Dec 5", "Caught up with Noah today"; null when you never have.
function sinceLine(friend: StoredFriend, today: string): string | null {
  const last = friend.lastCaughtUpOn;
  if (last === null) return null;
  const name = plainName(friend.shortName);
  return last >= today ? `Caught up with ${name} today` : `Nothing with ${name} since ${onDay(last, { month: "short", day: "numeric" })}`;
}
