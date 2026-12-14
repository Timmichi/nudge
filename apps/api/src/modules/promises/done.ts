import type pg from "pg";
import { sameWords, starsOf, type Stars } from "../../rules/promises.js";
import { fingerprint, factsOf, readBubble, type Db, type YourBubble, type YourRow } from "./read.js";
import { insertedId, knownAction, lockYours } from "./change.js";
import { madeUpParts } from "./new-day.js";
import { inTransaction } from "../../db.js";
import { reread } from "./store.js";
import { recordStars } from "./star-events.js";
import { renewedAnswer, renewRhythms } from "../nudges/renew.js";

type Renewed = ReturnType<typeof renewedAnswer>;

// Keeping a bubble (POST /v1/bubbles/:id/done): what it earned, your total now, and the change, for Undo.
export type Kept =
  | ({ status: "done"; bubble: YourBubble; stars: Stars; starTotal: number; changeId: string } & Renewed)
  | { status: "not_found" }
  | { status: "not_open" | "in_check_in" | "bad_request" };

export interface DoneStore {
  // Your open answers on it (or only `friendIds`'s) become done today, each earning its stars, and each of those
  // friends is caught up today, which renews their rhythm: an open rhythm nudge of theirs floats off (rhythmRenewed),
  // and "Still want to do this?" asks about one in your own words (stillWant). A friend named in `friendIds` who cancelled is "I went anyway": done today, stars and
  // all, but no catch-up. A resend with the same `actionId` changes nothing. `now` is the moment, for Undo's window.
  done(userId: string, today: string, now: Date, id: string, actionId: string, friendIds?: string[]): Promise<Kept>;
}

// Your star total: every row's stars as earned (deleted bubbles' too), plus what wiped rows had earned (until F7).
export async function starTotalOf(db: Db, userId: string): Promise<number> {
  const total = await db.query<{ total: number }>(
    `select (u.stars_from_wiped + coalesce((select sum(p.stars_earned) from bubble_members p where p.user_id = u.id), 0))::int
            as total
     from users u where u.id = $1`,
    [userId],
  );
  return total.rows[0]?.total ?? 0;
}

// What a row kept today earns: its kind's stars and Kept your word; a promise to yourself whose words were already paid
// for that day (another bubble's row) earns nothing. Your own row is paid as one, even next to a friend's part kept
// before they were deleted and brought back after the promise became "Just you".
async function award(db: Db, userId: string, bubble: YourBubble, row: YourRow, today: string): Promise<Stars> {
  const facts = { ...factsOf(bubble), forYourself: row.friend === null };
  if (facts.forYourself) {
    const paid = await db.query<{ text: string }>(
      `select b.text from bubble_members p join bubbles b on b.id = p.bubble_id
       where p.user_id = $1 and p.friend_id is null and p.done_on = $2 and p.stars_earned > 0 and b.id <> $3`,
      [userId, today, bubble.id],
    );
    if (paid.rows.some((r) => sameWords(r.text) === sameWords(bubble.text))) return { kind: 0, keptYourWord: 0 };
  }
  return starsOf(facts, { ...row, doneOn: today });
}

// The answer to a keep already made with this action id: the bubble now, the stars that keep earned, your total.
async function again(db: Db, userId: string, change: { id: string; bubbleId: string }): Promise<Kept> {
  const recorded = await db.query<{ stars: Stars | null; renewed: Renewed | null }>(
    "select new->'stars' as stars, new->'renewed' as renewed from bubble_changes where id = $1",
    [change.id],
  );
  const stars = recorded.rows[0]?.stars;
  if (stars === undefined || stars === null) return { status: "bad_request" };
  // A keep from before F5 kept no renewal.
  const renewed = recorded.rows[0]?.renewed ?? { rhythmRenewed: [], stillWant: null };
  const bubble = await readBubble(db, userId, change.bubbleId);
  // Deleted since (it, or the only friend on it): it's in Recently deleted, hidden everywhere.
  if (bubble === null || bubble.deletedAt !== null) return { status: "not_found" };
  return { status: "done", bubble, stars, starTotal: await starTotalOf(db, userId), changeId: change.id, ...renewed };
}

export function doneStore(pool: pg.Pool): DoneStore {
  return {
    done(userId, today, now, id, actionId, friendIds) {
      return inTransaction(pool, async (db) => {
        // One keep at a time for you, so a promise to yourself paid in another keep at the same moment is seen.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const known = await knownAction(db, userId, actionId);
        if (known !== null) return known.bubbleId === id.toLowerCase() ? again(db, userId, known) : { status: "bad_request" };
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        const named = friendIds?.map((f) => f.toLowerCase());
        // A friend named who isn't on it (or isn't yours) is 404, like any id that isn't yours.
        if (named?.some((f) => !bubble.rows.some((r) => r.friend?.id === f))) return { status: "not_found" };
        // The rows to keep: your open ones, or only those named, open or cancelled by that friend ("I went anyway").
        const rows = bubble.rows.filter((r) =>
          named === undefined
            ? r.state === "open"
            : r.friend !== null && named.includes(r.friend.id) && (r.state === "open" || (r.state === "friend_cancelled" && r.doneOn === null)),
        );
        if (rows.length === 0 || (named !== undefined && rows.length !== named.length)) return { status: "not_open" };
        // "I went anyway" isn't for a part Pick a new day made up: the make-up is the one to keep.
        const madeUp = await madeUpParts(db, userId, bubble.id);
        if (rows.some((r) => r.state === "friend_cancelled" && madeUp.includes(r.friend?.id ?? ""))) return { status: "not_open" };
        // An open promise from an earlier day waits for the check-in (F7).
        if (bubble.kind === "promise" && bubble.day !== null && bubble.day < today) return { status: "in_check_in" };
        const stars: Stars = { kind: 0, keptYourWord: 0 };
        for (const row of rows) {
          const earned = await award(db, userId, bubble, row, today);
          stars.kind += earned.kind;
          stars.keptYourWord += earned.keptYourWord;
          await db.query(
            `update bubble_members set state = case when state = 'open' then 'done' else state end, done_on = $4,
                    stars_earned = $5
             where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid`,
            [bubble.id, userId, row.friend?.id ?? null, today, earned.kind + earned.keptYourWord],
          );
          const part = { userId, bubbleId: bubble.id, friendId: row.friend?.id ?? null };
          await recordStars(db, part, { stars: earned, kind: bubble.countsAs, day: today });
        }
        // Keeping it is a catch-up with each friend kept with; "I went anyway" isn't (decision 13).
        const caughtUp = rows.flatMap((r) => (r.state === "open" && r.friend !== null ? [r.friend.id] : []));
        // Read before last_caught_up_on moves, so the rules see each friend as they were.
        const { before: rhythm, floated } = await renewRhythms(db, userId, caughtUp, today, "catch_up", today);
        const renewed = renewedAnswer(floated);
        await db.query(
          `update friends set last_caught_up_on = greatest(coalesce(last_caught_up_on, $3::date), $3::date)
           where user_id = $1 and id = any($2::uuid[])`,
          [userId, caughtUp, today],
        );
        const after = await reread(db, userId, bubble.id);
        const old = {
          rows: rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })),
          rhythm,
        };
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, 'done', $3, $4, $5, $6) returning id`,
          [userId, bubble.id, actionId, old, { doneOn: today, caughtUp, stars, renewed, after: fingerprint(after) }, now],
        );
        const starTotal = await starTotalOf(db, userId);
        return { status: "done", bubble: after, stars, starTotal, changeId: insertedId(change.rows), ...renewed };
      });
    },
  };
}
