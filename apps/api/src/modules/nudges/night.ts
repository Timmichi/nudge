// The nightly job (specs/006-nudges "The nightly job and the AI"): for one person, the nudges a day brings,
// picked by rules/nudges.ts, a rhythm nudge's words from Claude (modules/ai, only with Allow) or the hand-written list,
// and nudges from notes (specs/015-notes), only Claude's and only with Allow. Every query starts from one person's own
// rows, so nothing of one account reaches another's.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { daySql, todayFor } from "../../rules/day.js";
import { nightNudges, type NightFriend, type NoteWanted, type OnBoard, type Wanted } from "../../rules/nudges.js";
import { onBreakOn } from "../../rules/rhythm.js";
import type { CountsAs } from "../../rules/stars.js";
import type { Db } from "../ai/calls.js";
import { writeNoteNudges, type FriendNotesToWrite, type WrittenNote } from "../ai/note-nudges.js";
import { writeNudges, type Ai, type FriendToWrite, type RecentBubble } from "../ai/nudges.js";
import { knownAbout, linesAbout, NO_NOTES, type FriendNotes } from "../notes/for-ai.js";
import { addDays } from "../../rules/today.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { CONSENTED_SQL } from "../me/users.js";
import { insertNudge } from "./birthday-nudges.js";
import { noteCandidates } from "./note-lines.js";
import { redateAfterBreaks } from "./renew.js";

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
  nudgeType: "rhythm" | "birthday" | "just_in_time";
  text: string;
  countsAs: CountsAs;
  day: string;
  dueOn: string | null;
}

export interface NudgeMaker {
  // Prepares `day` for one person now (run-nudges, Next day, Start over): what it made. Never waits to try Claude again.
  prepare(person: Person, day: string, now: Date): Promise<MadeNudge[]>;
  // The hourly run: everyone whose day an hour from now is after their nudges_made_for. A call to Claude that fails is
  // tried once more about a minute later (`wait`), then the list. One person's error is passed to onError with their
  // account id and the rest go on; that person is tried again the next hour.
  runNight(
    clock: () => Date,
    wait: (ms: number) => Promise<void>,
    onError: (error: unknown, userId: string) => void,
  ): Promise<void>;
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
  hopes: string[];
  cancelled_on: string[];
  rhythm_open: boolean;
  birthday_keys: string[];
  on_board: OnBoard[];
}

// Your friends (none in Recently deleted) with what the rules need. $2 is the day being prepared. "Sam cancelled"
// days are the days of promises they cancelled on (state friend_cancelled). An open rhythm nudge and every birthday
// key count whether deleted or not, as the unique indexes on nudge_key do. A birthday nudge hidden by the switch is on no
// board, and an earlier day's is gone, so neither counts toward nudges a day; a late rhythm nudge stays on Today
// (rules/today.ts staysOnToday), so it does.
const FRIENDS = `
  select f.id, f.first_name, f.last_name, ${firstNameShared("f")} as first_name_shared,
    f.rhythm_days, f.rhythm_due_on::text as rhythm_due_on, f.next_rhythm_days,
    ${daySql("f.created_at", "u.time_zone")}::text as added_on, f.last_caught_up_on::text as last_caught_up_on,
    f.break_started_on::text as break_started_on, f.break_until::text as break_until,
    f.birthday_month, f.birthday_day, f.birthday_year, f.birthday_nudges, f.nudges_a_day, f.hopes,
    array(select b.day::text from bubble_members p join bubbles b on b.id = p.bubble_id
          where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'friend_cancelled'
            and b.deleted_at is null and b.day is not null) as cancelled_on,
    exists(select 1 from bubble_members p where p.user_id = f.user_id and p.nudge_key = 'rhythm:' || f.id
           and p.state = 'open') as rhythm_open,
    array(select p.nudge_key from bubble_members p where p.user_id = f.user_id and p.friend_id = f.id
          and p.nudge_key like 'birthday:%') as birthday_keys,
    coalesce((select json_agg(json_build_object('nudgeType', b.nudge_type))
              from bubble_members p join bubbles b on b.id = p.bubble_id
              where p.user_id = f.user_id and p.friend_id = f.id and p.state = 'open' and b.kind = 'nudge'
                and b.deleted_at is null
                and (b.day is null or b.day = $2::date or (b.nudge_type = 'rhythm' and b.day < $2::date))
                and (b.nudge_type <> 'birthday' or f.birthday_nudges)), '[]') as on_board
  from friends f join users u on u.id = f.user_id
  where f.user_id = $1 and f.deleted_at is null
  order by f.created_at, f.id`;

// The last 10 bubbles with each of these friends, newest first, none deleted: what Claude is told about them. $3 is a
// bubble to leave out (a reroll's own nudge), or null.
export const RECENT = `
  select friend_id, title, counts_as, outcome from (
    select p.friend_id, b.text as title, b.counts_as, p.state as outcome,
           row_number() over (partition by p.friend_id order by b.created_at desc, b.id desc) as n
    from bubble_members p join bubbles b on b.id = p.bubble_id
    where p.user_id = $1 and p.friend_id = any($2::uuid[]) and b.deleted_at is null and b.id is distinct from $3::uuid) r
  where n <= 10 order by friend_id, n`;

const nightFriend = (row: FriendRow): NightFriend => ({
  id: row.id,
  firstName: row.first_name,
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

// What a rhythm nudge (and a reroll of one) reads of the friend's notes (specs/015-notes, "What the AI reads, job by
// job"): What Nudge knows, and the newest 10 lines from the last 30 days before `day`. A nudge is your own suggestion,
// so every fact may shape it (factsFor's "you").
export const RHYTHM_LINES = 10;
export const RHYTHM_LINE_DAYS = 30;
export async function rhythmNotes(pool: pg.Pool, userId: string, friendId: string, day: string): Promise<FriendNotes> {
  const lines = await linesAbout(pool, userId, friendId, { from: addDays(day, -RHYTHM_LINE_DAYS), most: RHYTHM_LINES, audience: { to: "you" }, today: day });
  return { lines, ...(await knownAbout(pool, userId, friendId, { to: "you" }, day)) };
}

// A note nudge written tonight as the rules read it.
const noteWanted = (note: WrittenNote, day: string): NoteWanted => ({
  nudgeType: "just_in_time",
  key: note.key,
  day,
  lineId: note.lineId,
  dated: note.dated,
  written: note.written,
});

// The nudges `day` should bring this person's friends, by the rules, from the database as it stands, with the note
// nudges written tonight whose lines could still be one (specs/015-notes). `db` is the pool, or the transaction that
// saves.
async function wantedOn(db: Db, userId: string, day: string, notes: WrittenNote[]): Promise<{ row: FriendRow; wanted: Wanted }[]> {
  const friends = (await db.query<FriendRow>(FRIENDS, [userId, day])).rows;
  const still = notes.length === 0 ? new Set<string>() : new Set((await noteCandidates(db, userId, day)).map((c) => c.key));
  const input = friends.map((row) => ({
    friend: nightFriend(row),
    made: { rhythmOpen: row.rhythm_open, birthdayKeys: new Set(row.birthday_keys) },
    onBoard: row.on_board,
    notes: notes.filter((n) => n.friendId === row.id && still.has(n.key)).map((n) => noteWanted(n, day)),
  }));
  return nightNudges(input, day).flatMap((wanted, i) => {
    const row = friends[i];
    return row === undefined ? [] : wanted.map((w) => ({ row, wanted: w }));
  });
}

// Tonight's lines that could be a nudge, for each friend not on a break, with What Nudge knows about them (every fact:
// a nudge is the user's own suggestion, factsFor's "you"), and the nudges the AI wrote from them.
async function writeFromNotes(pool: pg.Pool, ai: Ai, person: Person, day: string, now: Date, hopes: string[]) {
  const friends = (await pool.query<FriendRow>(FRIENDS, [person.id, day])).rows;
  const candidates = await noteCandidates(pool, person.id, day);
  const toWrite: FriendNotesToWrite[] = [];
  for (const row of friends) {
    const lines = candidates.filter((c) => c.friendId === row.id);
    if (lines.length === 0 || onBreakOn(nightFriend(row), day)) continue;
    const known = await knownAbout(pool, person.id, row.id, { to: "you" }, day);
    toWrite.push({
      friendId: row.id,
      shortName: shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.first_name_shared),
      lines: lines.map((c) => ({ key: c.key, lineId: c.lineId, dated: c.on !== null, written: c.writtenOn, text: c.text, on: c.on })),
      ...known,
      hopes: row.hopes,
    });
  }
  return writeNoteNudges(ai, pool, { id: person.id, timeZone: person.timeZone }, day, toWrite, now, hopes);
}

// Saves the nudges in one transaction holding the person's advisory 'keep:' lock, which every change to their
// bubbles also takes first. No row is locked, so a friend change (which locks the friend, then writes rows pointing at
// the account) can't end up waiting on this while this waits on it. Under the lock the rules are asked again, so only
// what is still wanted is made, as it stands now: a second run at once finds the first's (nothing twice), and a
// catch-up, a break or a Start over while Claude was writing wins. With pretend days, a Next day or Start over since
// the run began means `day` is no longer theirs: nothing is made. Moves nudges_made_for on to `day`. Nothing when the
// account is gone.
async function save(
  pool: pg.Pool,
  person: Person,
  day: string,
  toMake: ToMake[],
  notes: WrittenNote[],
  pretendDays: boolean,
): Promise<MadeNudge[]> {
  return inTransaction(pool, async (db) => {
    await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [person.id]);
    // And the note lock, which every change to a note line takes (a save, a tag, a date, Delete), so a line deleted,
    // untagged or redated now either lands first, and its nudge isn't made, or waits for this one and ends it. Nothing
    // that holds the note lock takes 'keep:', so the two can't wait on each other.
    if (notes.length > 0) await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [person.id]);
    const you = await db.query<{ days_ahead: number }>("select days_ahead from users where id = $1", [person.id]);
    const daysAhead = you.rows[0]?.days_ahead;
    if (daysAhead === undefined || (pretendDays && daysAhead !== person.daysAhead)) return [];
    // Before the rules are asked, so a nudge back on this day's board counts toward nudges a day.
    await redateAfterBreaks(db, person.id, day);
    const words = new Map(toMake.map((m) => [m.wanted.key, m]));
    const made: MadeNudge[] = [];
    for (const { wanted } of await wantedOn(db, person.id, day, notes)) {
      const m = words.get(wanted.key);
      if (m === undefined) continue;
      const dueOn = wanted.nudgeType === "rhythm" ? wanted.dueOn : null;
      const bubbleId = await insertNudge(db, person.id, m.friendId, wanted, m, made.length);
      made.push({ bubbleId, friendId: m.friendId, nudgeType: wanted.nudgeType, text: m.text, countsAs: m.countsAs, day, dueOn });
    }
    await db.query(
      "update users set nudges_made_for = greatest(coalesce(nudges_made_for, $2::date), $2::date) where id = $1",
      [person.id, day],
    );
    return made;
  });
}

// pretendDays: staging and the Mac, where Next day and Start over can move a person's day while a run is under way.
export function createNudgeMaker(pool: pg.Pool, ai: Ai | null, { pretendDays = false } = {}): NudgeMaker {
  // What `day` should bring this person, with Claude's words; "failed" when the call failed and holdIfFailed asks to
  // try again later rather than take the list now.
  async function prepareDay(person: Person, day: string, now: Date, holdIfFailed: boolean): Promise<MadeNudge[] | "failed"> {
    // Without notes: every rhythm nudge that may be made tonight. A note nudge can only take one's place.
    const wanted = await wantedOn(pool, person.id, day, []);
    const rhythm = wanted.filter((w) => w.wanted.nudgeType === "rhythm");
    const recent = (
      await pool.query<{ friend_id: string; title: string; counts_as: CountsAs; outcome: string }>(RECENT, [
        person.id,
        rhythm.map((w) => w.row.id),
        null,
      ])
    ).rows;
    // Claude writes the words only with Allow on the consent sheet (specs/010-nudge-agent, "What Allow covers"); without
    // it nothing is sent and the words come from the hand-written list. The caps count real days: Claude is told who,
    // never the pretend days.
    const allowed = await pool.query<{ consent: boolean; paused: boolean; hopes: string[] }>(
      `select ${CONSENTED_SQL} as consent, coalesce(agent_paused_until > $2, false) as paused, hopes from users where id = $1`,
      [person.id, now],
    );
    const writer = allowed.rows[0]?.consent === true ? ai : null;
    const hopes = allowed.rows[0]?.hopes ?? [];
    const toWrite: FriendToWrite[] = [];
    for (const { row, wanted: w } of rhythm) {
      toWrite.push({
        shortName: shortNameOf({ firstName: row.first_name, lastName: row.last_name }, row.first_name_shared),
        // A rhythm nudge is only wanted with a rhythm.
        rhythmDays: row.rhythm_days ?? 0,
        dueOn: w.nudgeType === "rhythm" ? w.dueOn : day,
        recent: recent
          .filter((r) => r.friend_id === row.id)
          .map((r): RecentBubble => ({ title: r.title, countsAs: r.counts_as, outcome: r.outcome })),
        // Read only when they'll be sent.
        notes: writer === null ? NO_NOTES : await rhythmNotes(pool, person.id, row.id, day),
        hopes: row.hopes,
      });
    }
    // Nudges from notes send notes, so only with Allow, and never while Nudge is paused for you (specs/015-notes).
    const fromNotes =
      writer === null || allowed.rows[0]?.paused !== false
        ? { result: null, nudges: [] }
        : await writeFromNotes(pool, writer, person, day, now, hopes);
    if (holdIfFailed && fromNotes.result === "failed") return "failed";
    const written = await writeNudges(writer, pool, { id: person.id, timeZone: person.timeZone }, toWrite, now, hopes);
    if (holdIfFailed && written.result === "failed") return "failed";
    const toMake = wanted.map(({ row, wanted: w }): ToMake => {
      if (w.nudgeType === "birthday") return { friendId: row.id, wanted: w, text: w.text, details: "", countsAs: w.countsAs };
      if (w.nudgeType === "just_in_time") throw new Error("a note nudge without notes");
      const words = written.nudges[rhythm.findIndex((r) => r.wanted === w)];
      if (words === undefined) throw new Error("no words for a rhythm nudge");
      return { friendId: row.id, wanted: w, ...words };
    });
    const notes = fromNotes.nudges.map((n): ToMake => ({ friendId: n.friendId, wanted: noteWanted(n, day), text: n.text, details: n.details, countsAs: n.countsAs }));
    return save(pool, person, day, [...toMake, ...notes], fromNotes.nudges, pretendDays);
  }

  return {
    async prepare(person, day, now) {
      const made = await prepareDay(person, day, now, false);
      return made === "failed" ? [] : made;
    },
    async runNight(clock, wait, onError) {
      const now = clock();
      const people = await pool.query<{ id: string; timeZone: string; daysAhead: number; madeFor: string | null }>(
        `select id, time_zone as "timeZone", ${pretendDays ? "days_ahead" : "0"} as "daysAhead",
                nudges_made_for::text as "madeFor" from users order by id`,
      );
      const later: { person: Person; day: string }[] = [];
      for (const person of people.rows) {
        try {
          // The day that is theirs an hour from now, so a day's nudges are made in the hour before it starts. A time
          // zone Node doesn't know throws here, for that person only.
          const day = todayFor(person, new Date(now.getTime() + 3_600_000)).date;
          if (person.madeFor !== null && day <= person.madeFor) continue;
          if ((await prepareDay(person, day, now, true)) === "failed") later.push({ person, day });
        } catch (error) {
          onError(error, person.id);
        }
      }
      if (later.length === 0) return;
      await wait(60_000);
      for (const d of later) {
        try {
          await prepareDay(d.person, d.day, clock(), false);
        } catch (error) {
          onError(error, d.person.id);
        }
      }
    },
  };
}
