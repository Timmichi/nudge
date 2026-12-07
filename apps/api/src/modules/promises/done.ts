import type pg from "pg";
import { sameWords, starsOf, starTotal, type Earned, type Stars } from "../../rules/promises.js";
import { lockYours } from "./change.js";
import { factsOf, readBubble, readBubbles, type Db, type YourBubble } from "./read.js";
import { inTransaction } from "./store.js";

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

// The latest change of this kind on the bubble not undone: a resend answers it, so the app can still offer Undo.
export async function latestChange(db: Db, bubbleId: string, kind: string): Promise<string | null> {
  const latest = await db.query<{ id: string }>(
    "select id from bubble_changes where bubble_id = $1 and kind = $2 and undone_at is null order by created_at desc limit 1",
    [bubbleId, kind],
  );
  return latest.rows[0]?.id ?? null;
}

export function doneStore(pool: pg.Pool): DoneStore {
  return {
    done(userId, today, now, id) {
      return inTransaction(pool, async (db) => {
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        const open = bubble.rows.filter((r) => r.state === "open");
        const wentAnyway = bubble.rows.filter((r) => r.state === "friend_cancelled" && r.doneOn === null);
        let changeId: string | null;
        if (open.length === 0 && wentAnyway.length === 0) {
          if (bubble.doneOn === null) return { status: "not_open" };
          changeId = await latestChange(db, bubble.id, "done");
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
          const rowsBefore = bubble.rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn }));
          const change = await db.query<{ id: string }>(
            `insert into bubble_changes (user_id, bubble_id, kind, old, new, created_at)
             values ($1, $2, 'done', $3, $4, $5) returning id`,
            [userId, bubble.id, { rows: rowsBefore, friends: before.rows }, { doneOn: today, friendIds: caughtUp }, now],
          );
          changeId = change.rows[0]?.id ?? null;
        }
        const after = await readBubble(db, userId, bubble.id);
        if (after === null) return { status: "not_found" };
        const { total, added } = await starsWith(db, userId, bubble.id);
        return { status: "done", bubble: after, stars: added, starTotal: total.kind + total.keptYourWord, changeId };
      });
    },
  };
}
