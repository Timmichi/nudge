// Show up now's Text draft (specs/007-hold-drop, "Show up now" and "The API"): Nudge's AI writes a message for the
// friend picked; the app shows it as the blue message bubble it becomes, to edit, redo or open in Messages. Nothing is
// sent for you. The call to Anthropic can take seconds, so it's made outside any transaction, as a reroll's is; the
// latest draft is saved on the bubble so a lost answer can be sent again with no second call.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { AiUser, Db } from "../ai/calls.js";
import type { Ai } from "../ai/nudges.js";
import { draftText } from "../ai/text-draft.js";
import { lockYours } from "../promises/change.js";
import { isBubbleId, readBubble, type YourBubble } from "../promises/read.js";

// Drafts per Text bubble: the first and 3 new ones, like the dice (decision B). They count toward the 40 a day too.
export const DRAFTS = 4;

// `actionId` is the app's id for this draft request: a resend with it answers the saved draft. `friendId` is the friend
// it's for (one of the bubble's). A change (E) has `asked` (warmer, shorter, casual, or your words) and `current`, the
// words in the bubble now, hand edits included.
export interface DraftRequest {
  actionId: string;
  friendId: string;
  change?: { asked: string; current: string } | undefined;
}

export type DraftAnswer =
  | { status: "drafted"; text: string; draftsLeft: number }
  | { status: "not_found" | "bad_request" }
  | { status: "not_open" | "no_drafts_left" | "draft_replaced" | "daily_limit" | "nudge_unavailable" };

export interface DraftStore {
  // A draft for one of your open Text bubbles. `user` is your account as it really is (the caps count real days).
  draft(user: AiUser, now: Date, id: string, request: DraftRequest): Promise<DraftAnswer>;
}

// Drafts used on this bubble: the calls that gave one.
async function used(db: Db, bubbleId: string): Promise<number> {
  const found = await db.query<{ n: number }>(
    "select count(*)::int as n from ai_calls where bubble_id = $1 and purpose = 'text_draft' and result = 'ok'",
    [bubbleId],
  );
  return found.rows[0]?.n ?? 0;
}
const leftAfter = (count: number): number => Math.max(0, DRAFTS - count);

// The bubble's saved draft, and whom it's for.
async function saved(db: Db, bubbleId: string): Promise<{ text: string | null; friendId: string | null }> {
  const found = await db.query<{ text: string | null; friend_id: string | null }>(
    "select draft_text as text, draft_friend_id as friend_id from bubbles where id = $1",
    [bubbleId],
  );
  const row = found.rows[0];
  return { text: row?.text ?? null, friendId: row?.friend_id ?? null };
}

const isOpen = (bubble: YourBubble): boolean => bubble.deletedAt === null && bubble.state === "open";

// A resend of a request that already got a draft: the saved draft (no call, no draft used, even at the limit), or
// draft_replaced when the bubble's draft is now for another friend or was cleared; bad_request when that actionId got
// a draft for another bubble; null when it's new, or its call failed (tried again like a new one).
async function resent(db: Db, userId: string, bubble: YourBubble, request: DraftRequest): Promise<DraftAnswer | null> {
  const found = await db.query<{ bubble_id: string | null }>(
    "select bubble_id from ai_calls where user_id = $1 and action_id = $2 and purpose = 'text_draft' and result = 'ok' limit 1",
    [userId, request.actionId],
  );
  const row = found.rows[0];
  if (row === undefined) return null;
  if (row.bubble_id !== bubble.id) return { status: "bad_request" };
  if (!isOpen(bubble)) return { status: "not_open" };
  const draft = await saved(db, bubble.id);
  // Gone, for another friend now, or no longer fitting the bubble (changed from Text, or the friend taken off it).
  const friendId = request.friendId.toLowerCase();
  const fits = bubble.countsAs === "text" && bubble.rows.some((r) => r.friend?.id === friendId);
  if (draft.text === null || draft.friendId !== friendId || !fits) return { status: "draft_replaced" };
  return { status: "drafted", text: draft.text, draftsLeft: leftAfter(await used(db, bubble.id)) };
}

// Why this bubble can't have a new draft for this friend now; null when it can.
async function refusal(db: Db, bubble: YourBubble, friendId: string): Promise<DraftAnswer | null> {
  if (!isOpen(bubble)) return { status: "not_open" };
  // Text only, and only for a friend on it (so never a promise to yourself).
  if (bubble.countsAs !== "text" || !bubble.rows.some((r) => r.friend?.id === friendId.toLowerCase())) {
    return { status: "bad_request" };
  }
  return (await used(db, bubble.id)) >= DRAFTS ? { status: "no_drafts_left" } : null;
}

export function draftStore(pool: pg.Pool, ai: Ai | null): DraftStore {
  return {
    async draft(user, now, id, request) {
      if (!isBubbleId(id)) return { status: "not_found" };
      const bubble = await readBubble(pool, user.id, id);
      if (bubble === null) return { status: "not_found" };
      const known = await resent(pool, user.id, bubble, request);
      if (known !== null) return known;
      const refused = await refusal(pool, bubble, request.friendId);
      if (refused !== null) return refused;
      const friend = bubble.rows.find((r) => r.friend?.id === request.friendId.toLowerCase())?.friend;
      if (friend == null) return { status: "bad_request" };
      const ask = { shortName: friend.shortName, what: bubble.text, details: bubble.details, countsAs: bubble.countsAs, change: request.change };
      const drafted = await draftText(ai, pool, user, ask, { bubbleId: bubble.id, actionId: request.actionId }, now);
      if (drafted.status !== "drafted") return { status: drafted.status };
      return inTransaction(pool, async (db) => {
        // Saved only if it's still an open Text with that friend on it (any of them may change while the call is out);
        // the draft was still used, as a reroll's call is.
        const still = await lockYours(db, user.id, bubble.id);
        if (still === null || !isOpen(still)) return { status: "not_open" };
        if (still.countsAs !== "text" || !still.rows.some((r) => r.friend?.id === friend.id)) return { status: "bad_request" };
        await db.query("update bubbles set draft_text = $2, draft_friend_id = $3 where id = $1", [bubble.id, drafted.text, friend.id]);
        return { status: "drafted", text: drafted.text, draftsLeft: leftAfter(await used(db, bubble.id)) };
      });
    },
  };
}
