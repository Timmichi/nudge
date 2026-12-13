// The nightly job's work (specs/006-nudges "The nightly job and the AI"): for one person, the nudges a day brings,
// picked by rules/nudges.ts, a rhythm nudge's words from Claude (modules/ai) or the hand-written list. Every query
// starts from one person's own rows, so nothing of one account reaches another's.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { daySql } from "../../rules/day.js";
import { nudgesFor, type NightFriend, type OnBoard, type Wanted } from "../../rules/nudges.js";
import type { CountsAs } from "../../rules/stars.js";
import { writeNudges, type Ai, type FriendToWrite, type RecentBubble } from "../ai/nudges.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";

// Someone whose day to prepare. daysAhead is Next day's (0 in production).
export interface Person {
  id: string;
  timeZone: string;
  daysAhead: number;
}

// A nudge the job made.
export interface MadeNudge {
  bubbleId: string;
  friendId: string;
  nudgeType: "rhythm" | "birthday";
  text: string;
  countsAs: CountsAs;
  day: string;
  dueOn: string | null;
}

export interface NudgeMaker {
  // Prepares `day` for one person now (run-nudges, Next day, Start over): what it made. Never waits to try Claude again.
  prepare(person: Person, day: string, now: Date): Promise<MadeNudge[]>;
}

interface FriendRow {
  id: string;
  first_name: string;
  last_name: string | null;
  first_name_shared: boolean;
  rhythm_days: number | null;
  rhythm_due_on: string | null;
  next_rhythm_days: number | null;
  added_on: string;
  last_caught_up_on: string | null;
  break_started_on: string | null;
  break_until: string | null;
  birthday_month: number | null;
  birthday_day: number | null;
  birthday_year: number | null;
  birthday_nudges: boolean;
  nudges_a_day: number;
  cancelled_on: string[];
  rhythm_open: boolean;
  birthday_keys: string[];
  on_board: OnBoard[];
}

// Your friends (none in Recently deleted) with what the rules need. $2 is the day being prepared. "Sam cancelled"
// days are the days of promises they cancelled on (state friend_cancelled). An open rhythm nudge and every birthday
// key count whether deleted or not, as the unique indexes on nudge_key do.
const FRIENDS = `
  select f.id, f.first_name, f.last_name, ${firstNameShared("f")} as first_name_shared,
    f.rhythm_days, f.rhythm_due_on::text as rhythm_due_on, f.next_rhythm_days,
    ${daySql("f.created_at", "u.time_zone")}::text as added_on, f.last_caught_up_on::text as last_caught_up_on,
    f.break_started_on::text as break_started_on, f.break_until::text as break_until,
    f.birthday_month, f.birthday_day, f.birthday_year, f.birthday_nudges, f.nudges_a_day,
    array(select b.day::text from bubble_members p join bubbles b on b.id = p.bubble_id
          where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'friend_cancelled'
            and b.deleted_at is null and b.day is not null) as cancelled_on,
    exists(select 1 from bubble_members p where p.user_id = f.user_id and p.nudge_key = 'rhythm:' || f.id
           and p.state = 'open') as rhythm_open,
    array(select p.nudge_key from bubble_members p where p.user_id = f.user_id and p.friend_id = f.id
          and p.nudge_key like 'birthday:%') as birthday_keys,
    coalesce((select json_agg(json_build_object('nudgeType', b.nudge_type, 'dueOn', b.due_on))
              from bubble_members p join bubbles b on b.id = p.bubble_id
              where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'open' and b.kind = 'nudge'
                and b.deleted_at is null and (b.day is null or b.day <= $2::date)), '[]') as on_board
  from friends f join users u on u.id = f.user_id
  where f.user_id = $1 and f.deleted_at is null
  order by f.created_at, f.id`;

// The last 10 bubbles with each of these friends, newest first, none deleted: what Claude is told about them.
const RECENT = `
  select friend_id, title, counts_as, outcome from (
    select p.friend_id, b.text as title, b.counts_as, p.state as outcome,
           row_number() over (partition by p.friend_id order by b.created_at desc, b.id desc) as n
    from bubble_members p join bubbles b on b.id = p.bubble_id
    where p.user_id = $1 and p.friend_id = any($2::uuid[]) and b.deleted_at is null) r
  where n <= 10 order by friend_id, n`;

const nightFriend = (row: FriendRow): NightFriend => ({
  id: row.id,
  rhythmDays: row.rhythm_days,
  rhythmDueOn: row.rhythm_due_on,
  nextRhythmDays: row.next_rhythm_days,
  addedOn: row.added_on,
  lastCaughtUpOn: row.last_caught_up_on,
  cancelledOn: row.cancelled_on,
  breakStartedOn: row.break_started_on,
  breakUntil: row.break_until,
  birthday:
    row.birthday_month === null || row.birthday_day === null
      ? null
      : { month: row.birthday_month, day: row.birthday_day, year: row.birthday_year },
  birthdayNudges: row.birthday_nudges,
  nudgesADay: row.nudges_a_day,
});

interface ToMake {
  friendId: string;
  wanted: Wanted;
  text: string;
  details: string;
  countsAs: CountsAs;
}

// Saves what's still wanted, in one transaction holding the person's row, so two runs at once make nothing twice:
// the second finds the first's keys. Moves nudges_made_for on to `day`. Nothing when the account is gone.
async function save(pool: pg.Pool, userId: string, day: string, toMake: ToMake[]): Promise<MadeNudge[]> {
  return inTransaction(pool, async (db) => {
    const person = await db.query("select 1 from users where id = $1 for update", [userId]);
    if (person.rowCount !== 1) return [];
    const keys = toMake.map((m) => m.wanted.key);
    const taken = await db.query<{ nudge_key: string }>(
      `select nudge_key from bubble_members where user_id = $1 and nudge_key = any($2::text[])
       and (state = 'open' or nudge_key like 'birthday:%')`,
      [userId, keys],
    );
    const made: MadeNudge[] = [];
    for (const m of toMake.filter((t) => !taken.rows.some((r) => r.nudge_key === t.wanted.key))) {
      const dueOn = m.wanted.nudgeType === "rhythm" ? m.wanted.dueOn : null;
      // A millisecond apart, in the pick order: one transaction has one now(), and Today breaks ties by arrival.
      const row = await db.query<{ bubble_id: string }>(
        `with bubble as (
           insert into bubbles (kind, nudge_type, text, details, counts_as, day, due_on, rerolls_left, written_by,
                                created_at)
           values ('nudge', $1, $2, $3, $4, $5, $6, case when $1 = 'rhythm' then 3 end, 'nudge',
                   now() + make_interval(secs => $10::int / 1000.0))
           returning id)
         insert into bubble_members (bubble_id, user_id, friend_id, nudge_key)
         select id, $7, $8, $9 from bubble returning bubble_id`,
        [m.wanted.nudgeType, m.text, m.details, m.countsAs, m.wanted.day, dueOn, userId, m.friendId, m.wanted.key, made.length],
      );
      const bubbleId = row.rows[0]?.bubble_id;
      if (bubbleId === undefined) throw new Error("saving a nudge returned no row");
      made.push({ bubbleId, friendId: m.friendId, nudgeType: m.wanted.nudgeType, text: m.text, countsAs: m.countsAs, day, dueOn });
    }
    await db.query(
      "update users set nudges_made_for = greatest(coalesce(nudges_made_for, $2::date), $2::date) where id = $1",
      [userId, day],
    );
    return made;
  });
}

export function createNudgeMaker(pool: pg.Pool, ai: Ai | null): NudgeMaker {
  // What `day` should bring this person, with Claude's words; "failed" when the call failed and holdIfFailed asks to
  // try again later rather than take the list now.
  async function prepareDay(person: Person, day: string, now: Date, holdIfFailed: boolean): Promise<MadeNudge[] | "failed"> {
    const friends = (await pool.query<FriendRow>(FRIENDS, [person.id, day])).rows;
    const wanted = friends.flatMap((row) =>
      nudgesFor(nightFriend(row), day, { rhythmOpen: row.rhythm_open, birthdayKeys: new Set(row.birthday_keys) }, row.on_board).map(
        (w) => ({ row, wanted: w }),
      ),
    );
    const rhythm = wanted.filter((w) => w.wanted.nudgeType === "rhythm");
    const recent = (
      await pool.query<{ friend_id: string; title: string; counts_as: CountsAs; outcome: string }>(RECENT, [
        person.id,
        rhythm.map((w) => w.row.id),
      ])
    ).rows;
    const toWrite: FriendToWrite[] = rhythm.map(({ row, wanted: w }) => ({
      shortName: shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.first_name_shared),
      // A rhythm nudge is only wanted with a rhythm.
      rhythmDays: row.rhythm_days ?? 0,
      dueOn: w.nudgeType === "rhythm" ? w.dueOn : day,
      recent: recent
        .filter((r) => r.friend_id === row.id)
        .map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
    }));
    // The caps count real days: Claude is told who, never the pretend days.
    const written = await writeNudges(ai, pool, { id: person.id, timeZone: person.timeZone }, toWrite, now);
    if (holdIfFailed && written.result === "failed") return "failed";
    const toMake = wanted.map(({ row, wanted: w }): ToMake => {
      if (w.nudgeType === "birthday") return { friendId: row.id, wanted: w, text: w.text, details: "", countsAs: w.countsAs };
      const words = written.nudges[rhythm.findIndex((r) => r.wanted === w)];
      if (words === undefined) throw new Error("no words for a rhythm nudge");
      return { friendId: row.id, wanted: w, ...words };
    });
    return save(pool, person.id, day, toMake);
  }

  return {
    async prepare(person, day, now) {
      const made = await prepareDay(person, day, now, false);
      return made === "failed" ? [] : made;
    },
  };
}
