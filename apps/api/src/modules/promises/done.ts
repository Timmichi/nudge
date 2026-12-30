import type pg from "pg";
import { doneFrom, missedSince } from "../../rules/late.js";
import { starsOf } from "../../rules/promises.js";
import { staysOnToday } from "../../rules/today.js";
import { answerable, fingerprint, factsOf, readBubble, type Db, type YourBubble, type YourRow } from "./read.js";
import { insertedId, knownAction, lockYours } from "./change.js";
import { isAnswered } from "./let-go.js";
import { madeUpParts } from "./new-day.js";
import { inTransaction } from "../../db.js";
import { reread } from "./store.js";
import { paidInAll, payStars, weekParts, type Paid } from "./star-events.js";
import { renewedAnswer, renewRhythms, type Floated, type RhythmBefore } from "../nudges/renew.js";
import type { Award } from "../../rules/stars.js";
import { doneWithPromise } from "../reminders/promise-reminder.js";
import { NO_DRAFT } from "../show-up/no-draft.js";

type Renewed = ReturnType<typeof renewedAnswer>;

// Keeping a bubble (POST /v1/bubbles/:id/done): what it earned, your total now, and the change, for Undo.
export type Kept =
  | ({ status: "done"; bubble: YourBubble; stars: Paid; starTotal: number; changeId: string } & Renewed)
  | { status: "not_found" }
  | { status: "not_open" | "in_check_in" | "bad_request" | "bad_day" | "too_old" };

export interface DoneStore {
  // Your open answers on it (or only `friendIds`'s) become done today, each earning its stars, and each of those
  // friends is caught up today, which renews their rhythm: an open rhythm nudge of theirs floats off (rhythmRenewed),
  // and "Still want to do this?" asks about one in your own words (stillWant). A friend named in `friendIds` who cancelled is "I went anyway": done today, stars and
  // all, but no catch-up. A resend with the same `actionId` changes nothing. `now` is the moment, for Undo's window.
  // `on` is "I did it earlier" on a late promise: done on that day instead, one of the 6 before today (else bad_day).
  // `today` is the day you tapped it and `arrivedOn` the day it got here, later when it was tapped offline
  // (specs/020-offline): the rules go by the first, and what it renews by the second, as for an earlier day. null: too
  // long ago to count (too_old), unless it's a resend.
  done(
    userId: string,
    today: string | null,
    now: Date,
    id: string,
    actionId: string,
    friendIds?: string[],
    on?: string,
    arrivedOn?: string,
  ): Promise<Kept>;
}

// Your star total: what the ledger paid, wiped rows' stars included (specs/008-stars-streak, "Sums"). Never read from
// stars_from_wiped, which is only kept up for a rollback until the contract migration.
export async function starTotalOf(db: Db, userId: string): Promise<number> {
  const total = await db.query<{ total: number }>("select coalesce(sum(amount), 0)::int as total from star_events where user_id = $1", [
    userId,
  ]);
  return total.rows[0]?.total ?? 0;
}

// The answer to a keep already made with this action id: the bubble now, the stars that keep earned, your total.
async function again(db: Db, userId: string, change: { id: string; bubbleId: string }): Promise<Kept> {
  const recorded = await db.query<{ stars: Paid | null; renewed: Renewed | null }>(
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
    done(userId, today, now, id, actionId, friendIds, day, arrivedOn = today ?? undefined) {
      return inTransaction(pool, async (db) => {
        // One keep at a time for you, so what another keep pays at the same moment is seen.
        await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [userId]);
        const known = await knownAction(db, userId, actionId);
        if (known !== null) return known.bubbleId === id.toLowerCase() ? again(db, userId, known) : { status: "bad_request" };
        if (today === null || arrivedOn === undefined) return { status: "too_old" };
        const on = day ?? today;
        const bubble = await lockYours(db, userId, id);
        if (bubble === null) return { status: "not_found" };
        const named = friendIds?.map((f) => f.toLowerCase());
        // A friend named who isn't on it (or isn't yours) is 404, like any id that isn't yours.
        if (named?.some((f) => !bubble.rows.some((r) => r.friend?.id === f))) return { status: "not_found" };
        // A promise still open when you tapped it, and missed for good before it got here (checkin/passed-days.ts).
        const missed = bubble.kind === "promise" && bubble.day !== null && missedSince(bubble.day, today, arrivedOn);
        const yours: YourRow[] = [];
        for (const r of bubble.rows) {
          if (answerable(bubble, r, today)) yours.push(r);
          else if (missed && r.state === "missed" && !(await isAnswered(db, userId, bubble.id, r.friend?.id ?? null))) yours.push(r);
        }
        // The rows to keep: your open ones, or only those named, open or cancelled by that friend ("I went anyway").
        const rows = bubble.rows.filter((r) =>
          named === undefined
            ? yours.includes(r)
            : r.friend !== null && named.includes(r.friend.id) && (yours.includes(r) || (r.state === "friend_cancelled" && r.doneOn === null)),
        );
        if (rows.length === 0 || (named !== undefined && rows.length !== named.length)) return { status: "not_open" };
        // "I went anyway" isn't for a part Pick a new day made up: the make-up is the one to keep.
        const madeUp = await madeUpParts(db, userId, bubble.id);
        if (rows.some((r) => r.state === "friend_cancelled" && madeUp.includes(r.friend?.id ?? ""))) return { status: "not_open" };
        // A just-in-time or birthday nudge from an earlier day is gone; a late promise or rhythm nudge stays on Today.
        if (bubble.kind !== "caught_up" && bubble.day !== null && bubble.day < today && !staysOnToday(bubble, today)) {
          return { status: "in_check_in" };
        }
        const lateFrom = bubble.kind === "promise" && staysOnToday(bubble, today) && rows.every((r) => yours.includes(r)) ? bubble.day : null;
        const from = lateFrom === null ? today : doneFrom({ day: lateFrom, promisedOn: rows.map((r) => r.promisedOn) }, today);
        if (on !== today && (on > today || on < from)) return { status: "bad_day" };
        const { awards, caughtUp, rhythm, floated } = await keepRows(db, userId, bubble, rows, on, arrivedOn, today);
        const stars = paidInAll(awards);
        const renewed = renewedAnswer(floated);
        // Its reminder is done too once nothing is left to ping (specs/012-reminders).
        const reminderDone = await doneWithPromise(db, userId, now, bubble.id);
        const after = await reread(db, userId, bubble.id);
        const old = {
          rows: rows.map((r) => ({ friendId: r.friend?.id ?? null, state: r.state, doneOn: r.doneOn, starsEarned: null })),
          rhythm,
        };
        const change = await db.query<{ id: string }>(
          `insert into bubble_changes (user_id, bubble_id, kind, action_id, old, new, created_at)
           values ($1, $2, 'done', $3, $4, $5, $6) returning id`,
          [userId, bubble.id, actionId, old, { doneOn: on, caughtUp, stars, renewed, after: fingerprint(after), reminderDone }, now],
          // reminderDone: its reminder was marked done at the change's own moment, created_at.
        );
        const starTotal = await starTotalOf(db, userId);
        return { status: "done", bubble: after, stars, starTotal, changeId: insertedId(change.rows), ...renewed };
      });
    },
  };
}

// Keeps `rows` of `bubble` as done on `day`: today, or the earlier day you say you did it. Each row is paid within
// the limits (specs/008-stars-streak "The rules") on that day, from what it's worth before them: its kind's stars and
// Kept your word. Keeping it is a catch-up that day with each friend kept with, which renews
// their rhythm; "I went anyway" isn't (decision 13). `tapped`: the day you said so, when that got here later. Runs
// inside the caller's transaction, after its 'keep:' lock.
export async function keepRows(
  db: Db,
  userId: string,
  bubble: YourBubble,
  rows: YourRow[],
  day: string,
  today: string,
  tapped = today,
): Promise<{ awards: Award[]; caughtUp: string[]; rhythm: RhythmBefore[]; floated: Floated[] }> {
  const week = await weekParts(db, userId, day);
  const awards = [];
  for (const row of rows) {
    await db.query(
      `update bubble_members set state = case when state in ('open', 'expired', 'missed') then 'done' else state end, done_on = $4
       where bubble_id = $1 and user_id = $2 and friend_id is not distinct from $3::uuid`,
      [bubble.id, userId, row.friend?.id ?? null, day],
    );
    const worth = starsOf(factsOf(bubble), { ...row, doneOn: day });
    const part = { userId, bubbleId: bubble.id, friendId: row.friend?.id ?? null };
    awards.push(await payStars(db, part, { worth, kind: bubble.countsAs, day }, week));
  }
  // The Text draft goes once it's done for its friend (specs/007-hold-drop): keeping Noah's part leaves Mia's draft.
  const kept = rows.flatMap((r) => (r.friend === null ? [] : [r.friend.id]));
  await db.query(
    `update bubbles set ${NO_DRAFT}
     where id = $1 and (draft_friend_id is null or draft_friend_id = any($2::uuid[]))`,
    [bubble.id, kept],
  );
  const caughtUp = rows.flatMap((r) => (r.state !== "friend_cancelled" && r.friend !== null ? [r.friend.id] : []));
  const missedPromise = bubble.kind === "promise" && bubble.day !== null && bubble.day < tapped;
  // "Catch up with Mom" after you let go of a promise has no due day.
  const heldIdeas = missedPromise || (bubble.nudgeType === "rhythm" && bubble.dueOn === null);
  // Read before last_caught_up_on moves, so the rules see each friend as they were.
  const { before: rhythm, floated } = await renewRhythms(db, userId, caughtUp, day, "catch_up", today, heldIdeas, tapped);
  await db.query(
    `update friends set last_caught_up_on = greatest(coalesce(last_caught_up_on, $3::date), $3::date)
     where user_id = $1 and id = any($2::uuid[])`,
    [userId, caughtUp, day],
  );
  return { awards, caughtUp, rhythm, floated };
}
