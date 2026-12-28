// Reroll (specs/006-nudges, "The rules" and "The API"): a rhythm nudge gets different words from Nudge, three times at
// most. The call to Anthropic can take seconds, so it's made between two short transactions, never inside one: the
// first reads what to send, the second saves the new words if the nudge can still be rerolled. A roll is used only when
// new words are saved.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { CountsAs } from "../../rules/stars.js";
import { capHit, type AiUser, type Db } from "../ai/calls.js";
import type { Ai, FriendToWrite, RecentBubble } from "../ai/nudges.js";
import { rerollNudge, type RerollHow } from "../ai/reroll.js";
import { knownAction, lockYours } from "../promises/change.js";
import { fingerprint, isBubbleId, readBubble, type YourBubble } from "../promises/read.js";
import { reread } from "../promises/store.js";
import { lockYou } from "./answers.js";
import { endIdeas, openIdeas, withIdea } from "./ideas.js";
import { RECENT, rhythmNotes } from "./night.js";
import { rhythmFriends } from "./renew.js";
import { todayFor } from "../../rules/day.js";
import { stretchOf } from "../../rules/rhythm.js";
import { NO_NOTES } from "../notes/for-ai.js";
import { NO_DRAFT } from "../show-up/no-draft.js";

// How to roll: `kind` comes with make_it, `words` (what you typed) with tell. `actionId` is the app's id for this
// reroll: a resend with it answers the same.
export interface RerollRequest {
  actionId: string;
  how: RerollHow;
  kind?: CountsAs | undefined;
  words?: string | undefined;
}

type Refused = { status: "not_found" | "bad_request" | "not_rhythm" | "not_open" | "no_rerolls_left" };
export type RerollAnswer =
  | { status: "rerolled"; bubble: YourBubble; rerollsLeft: number }
  | Refused
  | { status: "daily_limit" | "nudge_unavailable" };

export interface RerollStore {
  // Rerolls one of your rhythm nudges. `user` is your account as it really is (the caps count real days), `now` the
  // moment, `today` the day your Today shows (a pretend one on staging).
  reroll(user: AiUser, now: Date, today: string, id: string, request: RerollRequest): Promise<RerollAnswer>;
  // Whether you're at the daily limit, so the dice say "More rerolls at 3 AM" before you tap (7b).
  rerollsPaused(user: AiUser, now: Date): Promise<boolean>;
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

// A resend of a reroll already saved: the nudge and its rolls left as they are now (the same as that reroll answered,
// unless something changed it since); bad_request when that actionId was used for something else; null when it's new.
async function resent(db: Db, userId: string, id: string, actionId: string): Promise<RerollAnswer | null> {
  const known = await knownAction(db, userId, actionId);
  if (known === null) return null;
  if (known.kind !== "rerolled" || known.bubbleId !== id.toLowerCase()) return { status: "bad_request" };
  const bubble = await readBubble(db, userId, known.bubbleId);
  if (bubble === null || bubble.deletedAt !== null) return { status: "not_found" };
  const left = await db.query<{ rerolls_left: number | null }>("select rerolls_left from bubbles where id = $1", [bubble.id]);
  // A nudge promised since has no rolls.
  return { status: "rerolled", bubble, rerollsLeft: left.rows[0]?.rerolls_left ?? 0 };
}

// What Claude is told about the nudge's friend (question B): their short name, rhythm, the due day, and the last 10
// other bubbles with them; their notes are added before the call (rhythmNotes). null when there's no rhythm to roll
// for (cleared since the nudge came).
async function friendOf(db: Db, userId: string, bubble: YourBubble, today: string): Promise<FriendToWrite | null> {
  const friend = bubble.rows.find((r) => r.friend !== null)?.friend;
  if (friend == null) return null;
  const rhythm = (await rhythmFriends(db, userId, [friend.id])).get(friend.id);
  const rhythmDays = rhythm?.rhythmDays ?? null;
  // One that's there because you let go of a promise has no due day: the friend's next one, then.
  const dueOn = bubble.dueOn ?? (rhythm === undefined ? null : (stretchOf(rhythm, today)?.dueOn ?? null));
  if (rhythmDays === null || dueOn === null) return null;
  const recent = await db.query<{ title: string; counts_as: CountsAs; outcome: string }>(RECENT, [
    userId,
    [friend.id],
    bubble.id,
  ]);
  return {
    shortName: friend.shortName,
    rhythmDays,
    dueOn,
    recent: recent.rows.map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
    notes: NO_NOTES,
  };
}

export function rerollStore(pool: pg.Pool, ai: Ai | null): RerollStore {
  // A resend read under your answer lock, so a reroll saving meanwhile can't split its words from its rolls left.
  const resentNow = (userId: string, id: string, actionId: string) =>
    inTransaction(pool, async (db) => {
      await lockYou(db, userId);
      return resent(db, userId, id, actionId);
    });
  return {
    async reroll(user, now, today, id, request) {
      const known = await resentNow(user.id, id, request.actionId);
      if (known !== null) return known;
      const found = await rerollable(pool, user.id, id, false);
      // The first try may have saved (and used the last roll) just now.
      if (!("bubble" in found)) return (await resentNow(user.id, id, request.actionId)) ?? found;
      const rolling = await friendOf(pool, user.id, found.bubble, today);
      if (rolling === null) return { status: "not_rhythm" };
      // As the night's rhythm nudge reads them, counted from your real day.
      const friendId = found.bubble.rows.find((r) => r.friend !== null)?.friend?.id ?? "";
      const friend = { ...rolling, notes: await rhythmNotes(pool, user.id, friendId, todayFor(user, now).date) };
      const { text, details, countsAs } = found.bubble;
      // The words Today shows, which may be an idea's.
      const shown = withIdea(found.bubble, await openIdeas(pool, user.id, friendId, today), today);
      const current = { text: shown.text, details: shown.details, countsAs: shown.countsAs };
      const { how, kind, words } = request;
      const rolled = await rerollNudge(ai, pool, user, { friend, current, how, kind, words }, now);
      return inTransaction(pool, async (db) => {
        // One answer at a time for you: a resend whose first try was saved while this one was out answers as that
        // one did, even when this call failed.
        await lockYou(db, user.id);
        const again = await resent(db, user.id, id, request.actionId);
        if (again !== null) return again;
        if (rolled.status !== "rerolled") return { status: rolled.status };
        const still = await rerollable(db, user.id, id, true);
        if (!("bubble" in still)) return still;
        const { bubble, rerollsLeft } = still;
        // What was saved while the call was out stands: another reroll's words (no second roll for one change), your
        // own edit, or the rhythm cleared.
        if (bubble.text !== text || bubble.details !== details || bubble.countsAs !== countsAs) {
          return { status: "nudge_unavailable" };
        }
        if ((await friendOf(db, user.id, bubble, today)) === null) return { status: "not_rhythm" };
        await db.query(
          `update bubbles set text = $2, details = $3, counts_as = $4, written_by = 'nudge', rerolls_left = rerolls_left - 1,
                              ${NO_DRAFT}
           where id = $1`,
          [bubble.id, rolled.nudge.text, rolled.nudge.details, rolled.nudge.countsAs],
        );
        await endIdeas(db, user.id, friendId, today);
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
    async rerollsPaused(user, now) {
      return (await capHit(pool, user, now, "reroll")) === "day";
    },
  };
}
