// Reroll (specs/006-nudges, "The rules" and "The API"): a rhythm nudge gets different words from Nudge, three times at
// most. The call to Anthropic can take seconds, so it's made between two short transactions, never inside one: the
// first reads what to send, the second saves the new words if the nudge can still be rerolled. A roll is used only when
// new words are saved.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { CountsAs } from "../../rules/stars.js";
import type { AiUser, Db } from "../ai/calls.js";
import type { Ai, FriendToWrite, RecentBubble } from "../ai/nudges.js";
import { rerollNudge, type RerollHow } from "../ai/reroll.js";
import { lockYours } from "../promises/change.js";
import { fingerprint, isBubbleId, readBubble, type YourBubble } from "../promises/read.js";
import { reread } from "../promises/store.js";
import { RECENT } from "./night.js";

// How to roll: `kind` comes with make_it, `words` (what you typed) with tell. `actionId` is the app's id for this
// reroll, kept on its change row.
export interface RerollRequest {
  actionId: string;
  how: RerollHow;
  kind?: CountsAs | undefined;
  words?: string | undefined;
}

type Refused = { status: "not_found" | "not_rhythm" | "not_open" | "no_rerolls_left" };
export type RerollAnswer =
  | { status: "rerolled"; bubble: YourBubble; rerollsLeft: number }
  | Refused
  | { status: "daily_limit" | "nudge_unavailable" };

export interface RerollStore {
  // Rerolls one of your rhythm nudges. `user` is your account as it really is (the caps count real days), `now` the
  // moment.
  reroll(user: AiUser, now: Date, id: string, request: RerollRequest): Promise<RerollAnswer>;
}

// One of your rhythm nudges with rerolls left, and how many; or why it can't be rerolled.
async function rerollable(
  db: Db,
  userId: string,
  id: string,
  lock: boolean,
): Promise<{ bubble: YourBubble; rerollsLeft: number } | Refused> {
  if (!isBubbleId(id)) return { status: "not_found" };
  const bubble = lock ? await lockYours(db, userId, id) : await readBubble(db, userId, id);
  if (bubble === null || bubble.deletedAt !== null) return { status: "not_found" };
  if (bubble.kind !== "nudge" || bubble.nudgeType !== "rhythm") return { status: "not_rhythm" };
  if (bubble.state !== "open") return { status: "not_open" };
  const left = await db.query<{ rerolls_left: number | null }>("select rerolls_left from bubbles where id = $1", [bubble.id]);
  const rerollsLeft = left.rows[0]?.rerolls_left ?? null;
  return rerollsLeft !== null && rerollsLeft > 0 ? { bubble, rerollsLeft } : { status: "no_rerolls_left" };
}

// What Claude is told about the nudge's friend (question B): their short name, rhythm, the due day, and the last 10
// other bubbles with them. null when there's no rhythm to roll for (cleared since the nudge came).
async function friendOf(db: Db, userId: string, bubble: YourBubble): Promise<FriendToWrite | null> {
  const friend = bubble.rows.find((r) => r.friend !== null)?.friend;
  if (friend == null || bubble.dueOn == null) return null;
  const rhythm = await db.query<{ rhythm_days: number | null }>(
    "select rhythm_days from friends where user_id = $1 and id = $2",
    [userId, friend.id],
  );
  const rhythmDays = rhythm.rows[0]?.rhythm_days ?? null;
  if (rhythmDays === null) return null;
  const recent = await db.query<{ title: string; counts_as: CountsAs; outcome: string }>(RECENT, [
    userId,
    [friend.id],
    bubble.id,
  ]);
  return {
    shortName: friend.shortName,
    rhythmDays,
    dueOn: bubble.dueOn,
    recent: recent.rows.map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
  };
}

export function rerollStore(pool: pg.Pool, ai: Ai | null): RerollStore {
  return {
    async reroll(user, now, id, request) {
      const found = await rerollable(pool, user.id, id, false);
      if (!("bubble" in found)) return found;
      const friend = await friendOf(pool, user.id, found.bubble);
      if (friend === null) return { status: "not_rhythm" };
      const { text, details, countsAs } = found.bubble;
      const { how, kind, words } = request;
      const rolled = await rerollNudge(ai, pool, user, { friend, current: { text, details, countsAs }, how, kind, words }, now);
      if (rolled.status !== "rerolled") return { status: rolled.status };
      return inTransaction(pool, async (db) => {
        const still = await rerollable(db, user.id, id, true);
        if (!("bubble" in still)) return still;
        const { bubble, rerollsLeft } = still;
        await db.query(
          `update bubbles set text = $2, details = $3, counts_as = $4, written_by = 'nudge', rerolls_left = rerolls_left - 1
           where id = $1`,
          [bubble.id, rolled.nudge.text, rolled.nudge.details, rolled.nudge.countsAs],
        );
        const after = await reread(db, user.id, bubble.id);
        const old = { text: bubble.text, details: bubble.details, countsAs: bubble.countsAs, rerollsLeft };
        await db.query(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, 'rerolled', $3, $4, $5, $6)`,
          [user.id, bubble.id, request.actionId, old, { after: fingerprint(after) }, now],
        );
        return { status: "rerolled", bubble: after, rerollsLeft: rerollsLeft - 1 };
      });
    },
  };
}
