import type pg from "pg";
import { canUndo, sameWords, starsOf, starTotal, type Earned, type Stars } from "../../rules/promises.js";
import { insertedId, lockYours } from "./change.js";
import { factsOf, isBubbleId, readBubbles, type Db, type YourBubble } from "./read.js";
import { inTransaction, reread } from "./store.js";

// Keeping a bubble (POST /v1/bubbles/:id/done): what it earned, your total now, and the change, for Undo.
export type Kept =
  | { status: "done"; bubble: YourBubble; stars: Stars; starTotal: number; changeId: string | null }
  | { status: "not_found" | "not_open" | "in_check_in" };

export interface DoneStore {
  // Every open answer on it becomes done today, and each of those friends is caught up today. With none open but a
  // friend who cancelled, it's "I went anyway": done today, stars and all, but no catch-up. Already done: answered
  // as it is, nothing new. `now` is the moment, for Undo's window.
  done(userId: string, today: string, now: Date, id: string): Promise<Kept>;
}

// What each done answer earned, for the total: promises to yourself with the same words on the same day pay once.
function earned(bubbles: YourBubble[]): Earned[] {
  return bubbles.flatMap((bubble) => {
    const facts = factsOf(bubble);
    return bubble.rows.flatMap((row) =>
      row.doneOn === null
        ? []
        : [{ ...starsOf(facts, row), once: facts.forYourself ? `${sameWords(bubble.text)}|${row.doneOn}` : null }],
    );
  });
}

// Your stars, worked out from every bubble with a done answer, deleted ones included (no star table until F7), and
// what one bubble adds to them.
async function starsWith(db: Db, userId: string, bubbleId: string): Promise<{ total: Stars; added: Stars }> {
  const all = await readBubbles(db, userId, "p.done_on is not null");
  const total = starTotal(earned(all));
  const without = starTotal(earned(all.filter((b) => b.id !== bubbleId)));
  return { total, added: { kind: total.kind - without.kind, keptYourWord: total.keptYourWord - without.keptYourWord } };
}

// The bubble's latest change, if it's of this kind and still undoable: a resend answers it, so the app can still offer
// Undo; later, or after another change, it gets none.
export async function undoableChange(db: Db, bubbleId: string, kind: string, now: Date): Promise<{ id: string } | null> {
  const latest = await db.query<{ id: string; kind: string; created_at: Date }>(
    "select id, kind, created_at from bubble_changes where bubble_id = $1 and undone_at is null order by created_at desc limit 1",
    [bubbleId],
  );
  const row = latest.rows[0];
  return row?.kind === kind && canUndo(row.created_at, now, true) ? row : null;
}

// What the bubble's done change recorded it earned, so a resend answers the same stars whatever was kept since.
async function recordedStars(db: Db, bubbleId: string): Promise<Stars | null> {
  const recorded = await db.query<{ stars: Stars | null }>(
    `select new->'stars' as stars from bubble_changes where bubble_id = $1 and kind = 'done' and undone_at is null
     order by created_at desc limit 1`,
    [bubbleId],
  );
  return recorded.rows[0]?.stars ?? null;
}

export function doneStore(pool: pg.Pool): DoneStore {
  return {
    done(userId, today, now, id) {
      return inTransaction(pool, async (db) => {
        // Its friends first, then the bubble: the order deleting a friend takes them in (friend, then its bubbles),
        // so the two never wait on each other.
        await db.query(
          `select 1 from friends f join bubble_members p on p.friend_id = f.id and p.user_id = f.user_id
           where p.bubble_id = $2 and p.user_id = $1 for update of f`,
          [userId, isBubbleId(id) ? id : null],
        );
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        const open = bubble.rows.filter((r) => r.state === "open");
        // "I went anyway" only when it wasn't kept with anyone: kept with Sam after Priya cancelled is done.
        const wentAnyway = bubble.doneOn === null ? bubble.rows.filter((r) => r.state === "friend_cancelled") : [];
        let changeId: string | null;
        let stars: Stars;
        let total: Stars;
        if (open.length === 0 && wentAnyway.length === 0) {
          if (bubble.doneOn === null) return { status: "not_open" };
          changeId = (await undoableChange(db, bubble.id, "done", now))?.id ?? null;
          const worked = await starsWith(db, userId, bubble.id);
          stars = (await recordedStars(db, bubble.id)) ?? worked.added;
          total = worked.total;
        } else {
          // An open promise from an earlier day waits for the check-in (F7).
          if (bubble.kind === "promise" && bubble.day !== null && bubble.day < today) return { status: "in_check_in" };
          const states = open.length > 0 ? ["open"] : ["friend_cancelled"];
          // Keeping it is a catch-up with each friend kept with; "I went anyway" isn't (decision 13).
          const caughtUp = open.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
          const before = await db.query<{ id: string; last_caught_up_on: string | null }>(
            "select id, last_caught_up_on::text from friends where user_id = $1 and id = any($2::uuid[]) for update",
            [userId, caughtUp],
          );
          await db.query(
            `update bubble_members set state = case when state = 'open' then 'done' else state end, done_on = $3
             where bubble_id = $1 and user_id = $2 and state = any($4::text[]) and done_on is null`,
            [bubble.id, userId, today, states],
          );
          await db.query(
            `update friends set last_caught_up_on = greatest(coalesce(last_caught_up_on, $3::date), $3::date)
             where user_id = $1 and id = any($2::uuid[])`,
            [userId, caughtUp, today],
          );
          ({ added: stars, total } = await starsWith(db, userId, bubble.id));
          const rowsBefore = bubble.rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn }));
          const change = await db.query<{ id: string }>(
            `insert into bubble_changes (user_id, bubble_id, kind, old, new, created_at)
             values ($1, $2, 'done', $3, $4, $5) returning id`,
            [userId, bubble.id, { rows: rowsBefore, friends: before.rows }, { doneOn: today, friendIds: caughtUp, stars }, now],
          );
          changeId = insertedId(change.rows);
        }
        const after = await reread(db, userId, bubble.id);
        return { status: "done", bubble: after, stars, starTotal: total.kind + total.keptYourWord, changeId };
      });
    },
  };
}
