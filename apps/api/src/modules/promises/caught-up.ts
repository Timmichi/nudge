import type pg from "pg";
import { starsFor } from "../../rules/stars.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { isFriendId } from "../friends/friends.js";
import { starTotalOf } from "./done.js";
import { fingerprint, readBubble, type YourBubble } from "./read.js";
import { inTransaction } from "../../db.js";
import { reread } from "./store.js";
import { paidInAll, payStars, weekParts, type Paid } from "./star-events.js";
import { renewedAnswer, renewRhythms, type RhythmBefore } from "../nudges/renew.js";

// "We caught up" (POST /v1/friends/:id/caught-up): what you did, already done on `day`.
export interface CatchUp {
  // The app's own id, so a resend makes one.
  id: string;
  countsAs: CountsAs;
  text: string;
  // "Anything to remember about Leo?" until notes exist (F8).
  details: string;
  // The day it happened: today (left out too) or up to 6 days back.
  day?: string | undefined;
}

export type CaughtUp =
  | ({ status: "new" | "again"; bubble: YourBubble; stars: Paid; starTotal: number; changeId: string } & Renewed)
  | { status: "not_found" }
  | { status: "id_taken" }
  | { status: "bad_day" | "too_old" };

type Renewed = ReturnType<typeof renewedAnswer>;

export interface CaughtUpStore {
  // A bubble of kind caught_up, done on its day for that friend, earning its kind's stars; the friend's last catch-up
  // becomes the later of what it was and that day. The same id again: the one already made, even after the day ends. A
  // new one's day must be `today` or up to 6 days before (bad_day). `today` is the day you tapped it, null when that's
  // too long ago (too_old), and `arrivedOn` the day it got here, as for keeping a bubble (done.ts).
  caughtUp(userId: string, friendId: string, today: string | null, now: Date, catchUp: CatchUp, arrivedOn?: string): Promise<CaughtUp>;
}

export function caughtUpStore(pool: pg.Pool): CaughtUpStore {
  return {
    caughtUp(userId, friendId, today, now, made, arrivedOn = today ?? undefined) {
      return inTransaction(pool, async (db) => {
        if (!isFriendId(friendId)) return { status: "not_found" };
        // Ids as Postgres writes them, so an id sent in capitals is the same catch-up.
        const c = { ...made, id: made.id.toLowerCase() };
        const day = made.day ?? today;
        // One keep at a time for you, taken before any row as keeping takes it, so the two can't wait on each other.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        // The friend locked next, as every change to their bubbles does (lockYours), so a delete can't cross it.
        const friend = await db.query("select 1 from friends where user_id = $1 and id = $2 and deleted_at is null for no key update", [userId, friendId]);
        if (friend.rowCount === 0) return { status: "not_found" };
        let status: "new" | "again" = "again";
        let rhythm: RhythmBefore[] = [];
        let renewed: Renewed = { rhythmRenewed: [], stillWant: null };
        let paid: Paid | null = null;
        const already = await readBubble(db, userId, c.id);
        if (already !== null) {
          // A resend: the same catch-up with the same friend; any other bubble of yours with that id isn't one.
          if (already.kind !== "caught_up" || already.rows[0]?.friend?.id !== friendId.toLowerCase()) return { status: "id_taken" };
        } else {
          if (today === null || day === null) return { status: "too_old" };
          if (day > today || day < addDays(today, -6)) return { status: "bad_day" };
          const inserted = await db.query(
            `insert into bubbles (id, kind, text, details, counts_as, day, created_at) values ($1, 'caught_up', $2, $3, $4, $5, $6)
             on conflict (id) do nothing`,
            [c.id, c.text, c.details, c.countsAs, day, now],
          );
          if (inserted.rowCount === 0) return { status: "id_taken" };
          // It renews their rhythm (an open rhythm nudge floats off), read before last_caught_up_on moves.
          const renewal = await renewRhythms(db, userId, [friendId.toLowerCase()], day, "catch_up", arrivedOn ?? today, false, today);
          rhythm = renewal.before;
          renewed = renewedAnswer(renewal.floated);
          await db.query("insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) values ($1, $2, $3, 'done', $4)", [
            c.id,
            userId,
            friendId,
            day,
          ]);
          // Its kind's stars (no Kept your word: nothing was promised), within the limits of the day it happened.
          const row = { userId, bubbleId: c.id, friendId: friendId.toLowerCase() };
          const done = { worth: { kind: starsFor(c.countsAs), keptYourWord: 0 }, kind: c.countsAs, day, text: c.text };
          paid = paidInAll([await payStars(db, row, done, await weekParts(db, userId, day))]);
          await db.query(
            `update friends set last_caught_up_on = greatest(coalesce(last_caught_up_on, $3::date), $3::date)
             where user_id = $1 and id = $2`,
            [userId, friendId, day],
          );
          status = "new";
        }
        const bubble = await reread(db, userId, c.id);
        // Kept as a change, so the done pill's Undo can turn its row cancelled (hidden), take back its stars and work
        // out last_caught_up_on again (undo.ts). Its action id is a fresh one: the catch-up's own id may already be the
        // action id of something else you did, and the catch-up is found by its bubble.
        if (status === "new") {
          await db.query(
            `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
             values ($1, $2, 'done', gen_random_uuid(), $3, $4, $5)`,
            [
              userId,
              c.id,
              { rows: [{ friendId, state: "cancelled", doneOn: null, starsEarned: null }], rhythm },
              { doneOn: day, caughtUp: [friendId], renewed, stars: paid, after: fingerprint(bubble) },
              now,
            ],
          );
        }
        const change = await db.query<{ id: string; renewed: Renewed | null; stars: Paid | null; undone: boolean }>(
          `select id, new->'renewed' as renewed, new->'stars' as stars, undone_at is not null as undone from bubble_changes
           where bubble_id = $1 and user_id = $2 and kind = 'done' order by created_at limit 1`,
          [c.id, userId],
        );
        const changeId = change.rows[0]?.id;
        if (changeId === undefined) throw new Error(`catch-up ${c.id} has no change`);
        // A resend answers what the first paid, and nothing once undone. One from before the limits kept only its row's
        // stars.
        const earned = await db.query<{ stars: number | null }>(
          "select stars_earned as stars from bubble_members where bubble_id = $1 and user_id = $2",
          [c.id, userId],
        );
        const nothing = { kind: earned.rows[0]?.stars ?? 0, keptYourWord: 0, noneBecause: null, weekFull: false };
        const stars = change.rows[0]?.undone === true ? nothing : (change.rows[0]?.stars ?? nothing);
        // A resend answers what the first said (none kept from before F5); once undone, it renewed nothing.
        const said = change.rows[0]?.undone === true ? { rhythmRenewed: [], stillWant: null } : (change.rows[0]?.renewed ?? renewed);
        return { status, bubble, stars, starTotal: await starTotalOf(db, userId), changeId, ...said };
      });
    },
  };
}
