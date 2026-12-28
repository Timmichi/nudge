// Everything that happened with each of your friends, as rules/late.ts reads it: catch-ups, cancels, rhythm changes,
// breaks, the day you deleted them, and the promises that made a day. Every query is by your own account id.
import { daySql } from "../../rules/day.js";
import type { FriendHistory, PromiseDay } from "../../rules/late.js";
import { cancelledOnSql } from "../friends/friends.js";
import type { Db } from "../promises/read.js";

interface PromiseRow {
  bubbleId: string;
  day: string;
  state: "open" | "done" | "missed";
  doneOn: string | null;
  letGoOn: string | null;
  didOn: string | null;
  loggedSince: string[];
}

interface ChangeRow {
  kind: "rhythm" | "break_started" | "break_moved" | "break_ended";
  on: string;
  from: string | null;
  to: string | null;
  thenCaughtUp: boolean;
}

interface Row {
  id: string;
  added_on: string;
  rhythm_days: number | null;
  removed_on: string | null;
  break_started_on: string | null;
  break_until: string | null;
  catch_ups: string[];
  cancelled_on: string[];
  changes: ChangeRow[];
  promises: PromiseRow[];
}

// When a done row was logged: its latest done, or, for "We caught up" with no change row, when it was made.
const LOGGED_AT = `coalesce((select max(d.created_at) from bubble_changes d
  where d.bubble_id = b.id and d.kind = 'done' and d.undone_at is null), b.created_at)`;

// $1 you. letGoOn: Let it go, a No in the old check-in, or a call-off on its own day, for this friend (a No can be for one
// friend of two); didOn: the day under that No's "Did it another day". A missed promise with none of those
// was closed by the old check-in with no answer, so it still waits for one. Never before the promise's day: with
// pretend days (staging) a change's own time can be.
// Friends in Recently deleted are here too: deleting one who was late put the flame out.
const HISTORY = `
  select f.id, ${daySql("f.created_at", "u.time_zone")}::text as added_on,
    coalesce(f.next_rhythm_days, f.rhythm_days) as rhythm_days,
    case when f.deleted_at is not null then coalesce(f.deleted_on, ${daySql("f.deleted_at", "u.time_zone")})::text end as removed_on,
    f.break_started_on::text as break_started_on, f.break_until::text as break_until,
    array(select p.done_on::text from bubble_members p where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'done'
          union select f.last_caught_up_on::text where f.last_caught_up_on is not null) as catch_ups,
    ${cancelledOnSql("f")} as cancelled_on,
    (select coalesce(jsonb_agg(jsonb_build_object('kind', c.kind, 'on', c.on_day, 'from', c.from_value, 'to', c.to_value,
              'thenCaughtUp', exists (select 1 from bubble_members p join bubbles b on b.id = p.bubble_id
                where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'done' and p.done_on = c.on_day
                  and ${LOGGED_AT} > c.created_at)) order by c.created_at, c.id), '[]')
     from (select fc.*, coalesce(fc.day, ${daySql("fc.at", "u.time_zone")}) as on_day from friend_changes fc
           where fc.user_id = f.user_id and fc.friend_id = f.id) c) as changes,
    (select coalesce(jsonb_agg(jsonb_build_object('bubbleId', b.id, 'day', b.day, 'state', p.state, 'doneOn', p.done_on,
              'letGoOn', g.on_day, 'didOn', g.did_on, 'loggedSince', array(select l.done_on from bubble_members l join bubbles lb on lb.id = l.bubble_id
                where l.user_id = f.user_id and l.friend_id = f.id and l.state = 'done' and lb.kind = 'caught_up'
                  and lb.created_at > g.created_at))), '[]')
     from bubble_members p join bubbles b on b.id = p.bubble_id
     left join lateral (select x.created_at, greatest(b.day, coalesce((x.new->>'on')::date, ${daySql("x.created_at", "u.time_zone")})) as on_day,
                               x.new->'checkIn'->>'doneOn' as did_on
                        from bubble_changes x where x.bubble_id = b.id and x.user_id = f.user_id
                          and (x.kind in ('missed', 'let_go') or (x.kind = 'cancelled' and x.new->>'state' = 'missed'))
                          and x.undone_at is null and x.old->'rows' @> jsonb_build_array(jsonb_build_object('friendId', f.id))
                        order by x.created_at desc limit 1) g on p.state = 'missed'
     where p.user_id = f.user_id and p.friend_id = f.id and b.kind = 'promise' and b.day is not null and b.deleted_at is null
       and p.state in ('open', 'done', 'missed')) as promises
  from friends f join users u on u.id = f.user_id
  where f.user_id = $1
  order by f.id`;

function promiseDay({ bubbleId, day, state, doneOn, letGoOn, didOn, loggedSince }: PromiseRow): PromiseDay {
  if (state === "done") return { bubbleId, day, state: "kept", on: doneOn ?? day };
  if (state === "missed" && didOn !== null) return { bubbleId, day, state: "kept", on: didOn };
  if (state === "missed" && letGoOn !== null) return { bubbleId, day, state: "let_go", on: letGoOn, loggedSince };
  return { bubbleId, day, state: "open" };
}

// Each break from its changes: a move or an end is always the latest break's. One still on the friend with no change row
// (Start over clears those) counts too.
function breaksOf({ changes, break_started_on: startedOn, break_until: until }: Row): FriendHistory["breaks"] {
  const breaks: FriendHistory["breaks"] = [];
  for (const { kind, on, to } of changes) {
    if (kind === "rhythm") continue;
    const latest = breaks.at(-1);
    if (kind === "break_started" || latest === undefined) breaks.push({ startedOn: on, until: to });
    else latest.until = to;
  }
  if (startedOn !== null && !breaks.some((b) => b.startedOn === startedOn)) breaks.push({ startedOn, until });
  return breaks;
}

const days = (value: string | null): number | null => (value === null ? null : Number(value));

function historyOf(row: Row): FriendHistory {
  const rhythms = row.changes.filter((c) => c.kind === "rhythm");
  const first = rhythms[0];
  return {
    friendId: row.id,
    addedOn: row.added_on,
    rhythmDays: first === undefined ? row.rhythm_days : days(first.from),
    rhythmChanges: rhythms.map(({ on, to, thenCaughtUp }) => ({ on, rhythmDays: days(to), thenCaughtUp })),
    breaks: breaksOf(row),
    removedOn: row.removed_on,
    catchUps: row.catch_ups,
    cancelledOn: row.cancelled_on,
    promises: row.promises.map(promiseDay),
  };
}

export async function readHistory(db: Db, userId: string): Promise<FriendHistory[]> {
  const rows = await db.query<Row>(HISTORY, [userId]);
  return rows.rows.map(historyOf);
}
