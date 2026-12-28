// Show up now's Text draft (specs/007-hold-drop, "Show up now", E and "The API"): Nudge's AI writes a message for the
// friend picked, or changes the words in the bubble as asked (Change it); the app shows it as the blue message bubble it
// becomes, to edit, change or open in Messages. Nothing is sent for you. The call to Anthropic can take seconds, so
// it's made outside any transaction, as a reroll's is; the latest draft is saved on the bubble with the request that
// made it, so a lost answer can be sent again with no second call, and with the words before a change, for Undo.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import type { AiUser, Db } from "../ai/calls.js";
import type { Ai } from "../ai/nudges.js";
import { draftText } from "../ai/text-draft.js";
import { type AiLine, linesAbout } from "../notes/for-ai.js";
import { todayFor } from "../../rules/day.js";
import { addDays } from "../../rules/today.js";
import { isDueBubble } from "../nudges/due-bubble.js";
import { ideaShown, openIdeas } from "../nudges/ideas.js";
import { lockYours } from "../promises/change.js";
import { isBubbleId, readBubble, type YourBubble } from "../promises/read.js";

// Drafts per bubble: the first and 3 changes, like the dice (decision B, E). They count toward the 40 a day too.
export const DRAFTS = 4;

// `actionId` is the app's id for this draft request: a resend with it answers its own words. `friendId` is the friend
// it's for (one of the bubble's). A change (E) has `asked` (warmer, shorter, casual, or your words) and `current`, the
// words in the bubble now, hand edits included.
export interface DraftRequest {
  actionId: string;
  friendId: string;
  change?: { asked: string; current: string } | undefined;
}

type Drafted = { status: "drafted"; text: string; draftsLeft: number };
export type DraftAnswer =
  | Drafted
  | { status: "not_found" | "bad_request" }
  | { status: "not_open" | "no_drafts_left" | "draft_replaced" | "daily_limit" | "nudge_unavailable" };
export type UndoAnswer = Drafted | { status: "not_found" | "not_open" | "nothing_to_undo" };
// The saved draft as Show up now finds it: its words and whom it's for (null when there is none), the drafts left, and
// the actionId Undo can give back now (null when the draft is a first draft or its change was given back).
export type SavedDraft =
  | { status: "saved"; text: string | null; friendId: string | null; draftsLeft: number; undo: string | null }
  | { status: "not_found" | "not_open" };

export interface DraftStore {
  // A draft for an open Text of yours, or for a friend who's due. `user` is your account as it really is (the caps count
  // real days); `today` is the day your board shows.
  draft(user: AiUser, now: Date, today: string, id: string, request: DraftRequest): Promise<DraftAnswer>;
  // Undo of the change `actionId`: the words from before it, and the change given back.
  undoDraft(userId: string, id: string, actionId: string): Promise<UndoAnswer>;
  // The saved draft, read back when Show up now opens, so closing the app loses nothing and uses no draft.
  readDraft(userId: string, id: string): Promise<SavedDraft>;
}

// Drafts used on this bubble: the requests that got one, a request tried again counted once, and none given back.
async function used(db: Db, bubbleId: string): Promise<number> {
  const found = await db.query<{ n: number }>(
    `select count(distinct action_id)::int as n from ai_calls
     where bubble_id = $1 and purpose = 'text_draft' and result = 'ok' and not given_back`,
    [bubbleId],
  );
  return found.rows[0]?.n ?? 0;
}
const left = async (db: Db, bubbleId: string): Promise<number> => Math.max(0, DRAFTS - (await used(db, bubbleId)));
const answer = async (db: Db, bubbleId: string, text: string): Promise<Drafted> => ({
  status: "drafted",
  text,
  draftsLeft: await left(db, bubbleId),
});

// The bubble's saved draft: its words, whom it's for, the request that made it (with when the call whose words were
// saved was made: a request tried again, its last; and whether Undo gave it back), and the words before it when it was
// a change.
interface Saved {
  text: string | null;
  friendId: string | null;
  actionId: string | null;
  calledAt: Date | null;
  givenBack: boolean;
  before: string | null;
}
async function saved(db: Db, bubbleId: string): Promise<Saved> {
  const found = await db.query<Saved>(
    `select b.draft_text as "text", b.draft_friend_id as "friendId", b.draft_action_id as "actionId",
            b.draft_before as "before", c.called_at as "calledAt", coalesce(c.given_back, false) as "givenBack"
     from bubbles b
     left join lateral (
       select max(created_at) as called_at, bool_or(given_back) as given_back from ai_calls
       where bubble_id = b.id and action_id = b.draft_action_id and purpose = 'text_draft' and result = 'ok'
     ) c on true
     where b.id = $1`,
    [bubbleId],
  );
  const row = found.rows[0];
  if (row === undefined) throw new Error("The bubble was read just before.");
  return row;
}

const isOpen = (bubble: YourBubble): boolean => bubble.deletedAt === null && bubble.state === "open";

// A Text, or "Catch up with Leo" whatever kind its suggestion is (Text Leo on its sheet), with this friend on it.
const takesText = (bubble: YourBubble, friendId: string | null): boolean =>
  (bubble.countsAs === "text" || isDueBubble(bubble)) && bubble.rows.some((r) => r.friend !== null && r.friend.id === friendId);

// A resend of a request that already got a draft. Its own words while they are the bubble's draft (no call, no draft
// used, even at the limit); draft_replaced once Undo gave them back, a newer draft replaced them, the draft is for
// another friend or was cleared; "again" when its save never landed (an older draft is still the bubble's), so it's
// tried again, counted once; bad_request when that actionId got a draft for another bubble; null when it's new, or
// its call failed (tried again like a new one).
async function resent(db: Db, userId: string, bubble: YourBubble, request: DraftRequest): Promise<DraftAnswer | "again" | null> {
  const found = await db.query<{ bubble_id: string | null; created_at: Date }>(
    `select bubble_id, created_at from ai_calls
     where user_id = $1 and action_id = $2 and purpose = 'text_draft' and result = 'ok' order by created_at limit 1`,
    [userId, request.actionId],
  );
  const row = found.rows[0];
  if (row === undefined) return null;
  if (row.bubble_id !== bubble.id) return { status: "bad_request" };
  if (!isOpen(bubble)) return { status: "not_open" };
  // No longer fitting the bubble (changed from Text, or the friend taken off it).
  if (!takesText(bubble, request.friendId)) return { status: "draft_replaced" };
  const draft = await saved(db, bubble.id);
  if (draft.text === null) return { status: "draft_replaced" }; // cleared: the bubble deleted and restored
  if (draft.actionId === request.actionId) {
    return draft.givenBack || draft.friendId !== request.friendId ? { status: "draft_replaced" } : answer(db, bubble.id, draft.text);
  }
  if (draft.actionId === null || draft.calledAt === null) {
    // A draft saved before Change it, with no request on it: a first draft's resend keeps the rule it was made under
    // (the saved draft, while it's for that friend); a change is never one, so its save never landed.
    if (request.change !== undefined) return "again";
    return draft.friendId === request.friendId ? answer(db, bubble.id, draft.text) : { status: "draft_replaced" };
  }
  // A draft whose call came at the same moment counts as newer: a resend never risks older words.
  return draft.calledAt >= row.created_at ? { status: "draft_replaced" } : "again";
}

// Why this bubble can't have a new draft for this friend now; null when it can. A request tried again (`again`) isn't
// held to the count: it was counted the first time.
async function refusal(db: Db, bubble: YourBubble, friendId: string, again: boolean): Promise<DraftAnswer | null> {
  if (!isOpen(bubble)) return { status: "not_open" };
  if (!takesText(bubble, friendId)) return { status: "bad_request" };
  return !again && (await used(db, bubble.id)) >= DRAFTS ? { status: "no_drafts_left" } : null;
}

// What a draft reads of the friend's notes (specs/015-notes, "What the AI reads, job by job"): the line the nudge came
// from, if any, and up to 5 lines from the last 14 days, only those this friend may be told about (factsFor), on your
// real day. At most 6, oldest first.
const DRAFT_LINES = 5;
const DRAFT_LINE_DAYS = 14;
async function draftNotes(pool: pg.Pool, user: AiUser, bubbleId: string, friendId: string, now: Date): Promise<AiLine[]> {
  const today = todayFor(user, now).date;
  const audience = { to: "friend" as const, friendId };
  const from = await pool.query<{ from_line: string | null }>("select from_line::text from bubbles where id = $1", [bubbleId]);
  const lineId = from.rows[0]?.from_line ?? null;
  const own = lineId === null ? [] : await linesAbout(pool, user.id, friendId, { from: "0001-01-01", most: 1, audience, today, lineId });
  const recent = await linesAbout(pool, user.id, friendId, { from: addDays(today, -DRAFT_LINE_DAYS), most: DRAFT_LINES + own.length, audience, today });
  const others = recent.filter((l) => l.lineId !== lineId).slice(-DRAFT_LINES);
  return [...own, ...others].sort((a, b) => (a.written < b.written ? -1 : a.written > b.written ? 1 : 0));
}

export function draftStore(pool: pg.Pool, ai: Ai | null): DraftStore {
  return {
    async draft(user, now, today, id, sent) {
      if (!isBubbleId(id)) return { status: "not_found" };
      // Ids compared as Postgres writes them (the phone sends capitals).
      const request = { ...sent, actionId: sent.actionId.toLowerCase(), friendId: sent.friendId.toLowerCase() };
      const bubble = await readBubble(pool, user.id, id);
      if (bubble === null) return { status: "not_found" };
      const known = await resent(pool, user.id, bubble, request);
      if (known !== null && known !== "again") return known;
      const refused = await refusal(pool, bubble, request.friendId, known === "again");
      if (refused !== null) return refused;
      const friend = bubble.rows.find((r) => r.friend?.id === request.friendId)?.friend;
      if (friend == null) return { status: "bad_request" };
      // About the words Today shows, which may be an idea's, with the note those came from.
      const idea = isDueBubble(bubble) ? ideaShown(bubble, await openIdeas(pool, user.id, friend.id, today), today) : undefined;
      const { id: from, text: what, details } = idea ?? bubble;
      const notes = await draftNotes(pool, user, from, friend.id, now);
      const ask = { shortName: friend.shortName, what, details, countsAs: "text", change: request.change, notes };
      const drafted = await draftText(ai, pool, user, ask, { bubbleId: bubble.id, actionId: request.actionId }, now);
      if (drafted.status !== "drafted") return { status: drafted.status };
      return inTransaction(pool, async (db) => {
        // Saved only if it's still open and takes a text to that friend (any of them may change while the call is out);
        // the draft was still used, as a reroll's call is.
        const still = await lockYours(db, user.id, bubble.id);
        if (still === null || !isOpen(still)) return { status: "not_open" };
        if (!takesText(still, friend.id)) return { status: "bad_request" };
        // With the request that made it, and the words before a change (none for a first draft), all in one update.
        await db.query(
          "update bubbles set draft_text = $2, draft_friend_id = $3, draft_action_id = $4, draft_before = $5 where id = $1",
          [bubble.id, drafted.text, friend.id, request.actionId, request.change?.current ?? null],
        );
        return answer(db, bubble.id, drafted.text);
      });
    },

    async readDraft(userId, id) {
      const bubble = await readBubble(pool, userId, id);
      if (bubble === null) return { status: "not_found" };
      if (!isOpen(bubble)) return { status: "not_open" };
      const draftsLeft = await left(pool, id);
      const draft = await saved(pool, id);
      // A draft that no longer fits the bubble (changed from Text, or its friend taken off it) is no draft, as a resend
      // of it is draft_replaced.
      if (!takesText(bubble, draft.friendId)) return { status: "saved", text: null, friendId: null, draftsLeft, undo: null };
      const undo = draft.before !== null && !draft.givenBack ? draft.actionId : null;
      return { status: "saved", text: draft.text, friendId: draft.friendId, draftsLeft, undo };
    },

    // One step back only: when the bubble's draft is that change. The first time, the words before it come back and
    // the change is given back; a resend of the same Undo answers the same words and gives nothing back twice.
    async undoDraft(userId, id, sentActionId) {
      if (!isBubbleId(id)) return { status: "not_found" };
      const actionId = sentActionId.toLowerCase();
      if ((await readBubble(pool, userId, id)) === null) return { status: "not_found" };
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null || !isOpen(bubble)) return { status: "not_open" };
        const draft = await saved(db, id);
        // A first draft, a newer draft since, an older change, or a change whose save never landed.
        if (draft.actionId !== actionId || draft.before === null) return { status: "nothing_to_undo" };
        if (!draft.givenBack) {
          await db.query("update bubbles set draft_text = draft_before where id = $1", [id]);
          await db.query(
            "update ai_calls set given_back = true where bubble_id = $1 and action_id = $2 and purpose = 'text_draft' and result = 'ok'",
            [id, actionId],
          );
        }
        return answer(db, id, draft.before);
      });
    },
  };
}
