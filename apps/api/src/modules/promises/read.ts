import type pg from "pg";
import { daySql } from "../../rules/day.js";
import { bubbleState, type MemberState, type PromiseFacts } from "../../rules/promises.js";
import type { Birthday } from "../../rules/nudges.js";
import type { PartOfDay } from "../../rules/part-of-day.js";
import type { CountsAs } from "../../rules/stars.js";
import type { BoardBubble } from "../../rules/today.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { reminderColumns, ruleSql, shown, type Rule } from "../reminders/shape.js";
import type { Reminder, StoredReminder } from "../reminders/store.js";

export type Db = Pick<pg.Pool, "query">; // a pool, or a client inside a transaction

// One of your friends on a bubble: "Sam" (or "Sam K." next to another Sam), and their iPhone contact for the photo.
export interface FriendOn {
  id: string;
  shortName: string;
  contactId: string | null;
  breakStartedOn: string | null;
  breakUntil: string | null;
  // For a birthday nudge's words (rules/words.ts birthdayWords).
  birthday: Birthday | null;
  // Off hides their birthday nudges (rules/nudges.ts nudgeHidden).
  birthdayNudges: boolean;
}

// One of your rows on a bubble: one per friend on it.
export interface YourRow {
  friend: FriendOn | null;
  state: MemberState;
  // Local dates (YYYY-MM-DD), or null.
  doneOn: string | null;
  promisedOn: string | null;
}

// A bubble as you see it, with your rows on it in the order the friends were put on (by name when put on together).
export interface YourBubble extends BoardBubble {
  partOfDay: PartOfDay | null;
  text: string;
  details: string;
  countsAs: CountsAs;
  place: string | null;
  firstDay: string | null;
  movedAt: Date | null;
  promisedCountsAs: CountsAs | null;
  makesUpForBubbleId: string | null;
  deletedAt: Date | null;
  // Whose words the title is (specs/006-nudges): Nudge's until you edit it; and a rhythm nudge's rerolls left.
  writtenBy: "nudge" | "you";
  rerollsLeft: number | null;
  // A promise's reminder (specs/012-reminders, its Remind me row), not in Recently deleted; null on a nudge and on a
  // promise made before reminders.
  reminder: Reminder | null;
  // The repeat it is one date of (specs/016-repeats); null when it doesn't repeat, or its repeat has stopped.
  regular: Rule | null;
  // The date that repeat made it for; its `day` is another once you moved it by itself.
  regularDay: string | null;
  rows: YourRow[];
  // From your rows: open while anyone's is open (rules/promises.ts bubbleState), and the latest day it was done.
  state: MemberState;
  doneOn: string | null;
}

// One of your rows with its bubble and friend, named as YourBubble names them.
type Row = Omit<YourBubble, "rows" | "state" | "doneOn" | "reminder"> & {
  reminder: StoredReminder | null;
  rowState: MemberState;
  rowDoneOn: string | null;
  promisedOn: string | null;
  friendId: string | null;
  firstName: string | null;
  lastName: string | null;
  firstNameShared: boolean | null;
  contactId: string | null;
  breakStartedOn: string | null;
  breakUntil: string | null;
  birthdayMonth: number | null;
  birthdayDay: number | null;
  birthdayYear: number | null;
  birthdayNudges: boolean | null;
};

// SQL: a promise's column, or what migration 0007's backfill puts there (a sample from the release before had none).
const promise = (column: string, fallback: string): string =>
  `coalesce(${column}, case when b.kind = 'promise' then ${fallback} end)`;

// Your bubbles matching `where`, a condition on your row `p` and its bubble `b`, written in code (never from a
// request); its values are `params`, numbered from $2 ($1 is you). Every row read is one of yours on bubble_members,
// so someone else's bubble is never read. A friend in Recently deleted is hidden with their rows (specs/005-promises,
// "Deleting"): a promise also with Leo shows Leo alone, and one with only them isn't read at all. Nor is a promise to
// yourself from before every promise was for a friend (Tim, 2026-12-22). Dates and times come as text, so pg never
// moves them into the server's time zone.
export async function readBubbles(db: Db, userId: string, where: string, params: unknown[] = []): Promise<YourBubble[]> {
  const result = await db.query<Row>(
    `select b.id, b.kind, b.nudge_type as "nudgeType", b.text, b.details, b.counts_as as "countsAs", b.day::text as day,
            b.due_on::text as "dueOn",
            to_char(b.time, 'HH24:MI') as time, b.part_of_day as "partOfDay", b.created_at as "createdAt", b.place,
            ${promise("b.first_day", "b.day")}::text as "firstDay",
            b.moved_at as "movedAt", ${promise("b.promised_counts_as", "b.counts_as")} as "promisedCountsAs",
            b.makes_up_for_bubble_id as "makesUpForBubbleId", b.deleted_at as "deletedAt",
            b.written_by as "writtenBy", b.rerolls_left as "rerollsLeft",
            (select row_to_json(x) from (select ${reminderColumns} from reminders r
              where r.promise_id = b.id and r.user_id = $1 and r.deleted_at is null) x) as reminder,
            ${ruleSql("b")} as regular, b.regular_day::text as "regularDay",
            p.state as "rowState", p.done_on::text as "rowDoneOn",
            ${promise("p.promised_on", daySql("b.created_at", "u.time_zone"))}::text as "promisedOn",
            f.id as "friendId", f.first_name as "firstName", f.last_name as "lastName",
            ${firstNameShared("f")} as "firstNameShared", f.contact_id as "contactId",
            f.break_started_on::text as "breakStartedOn", f.break_until::text as "breakUntil",
            f.birthday_month as "birthdayMonth", f.birthday_day as "birthdayDay", f.birthday_year as "birthdayYear",
            f.birthday_nudges as "birthdayNudges"
     from bubble_members p
     join bubbles b on b.id = p.bubble_id
     join users u on u.id = p.user_id
     join friends f on f.id = p.friend_id and f.user_id = p.user_id
     where p.user_id = $1 and f.deleted_at is null
       and b.id in (select b.id from bubble_members p join bubbles b on b.id = p.bubble_id
                    join friends f on f.id = p.friend_id and f.user_id = p.user_id
                    where p.user_id = $1 and f.deleted_at is null and (${where}))
     order by b.id, p.created_at, f.first_name, f.last_name, p.id`,
    [userId, ...params],
  );
  const byId = new Map<string, YourBubble>();
  for (const row of result.rows) {
    const { rowState, rowDoneOn, promisedOn, friendId, firstName, lastName, firstNameShared: shared, ...rest } = row;
    const { contactId, breakStartedOn, breakUntil, birthdayMonth, birthdayDay, birthdayYear, birthdayNudges, ...bubbleColumns } =
      rest;
    const { reminder, ...columns } = bubbleColumns;
    const bubble = byId.get(row.id) ?? { ...columns, reminder: reminder === null ? null : shown(reminder), rows: [], state: "open", doneOn: null };
    byId.set(row.id, bubble);
    const shortName = firstName === null ? null : shortNameOf({ firstName, lastName }, shared === true);
    const birthday =
      birthdayMonth === null || birthdayDay === null ? null : { month: birthdayMonth, day: birthdayDay, year: birthdayYear };
    const friend =
      friendId === null || shortName === null
        ? null
        : { id: friendId, shortName, contactId, breakStartedOn, breakUntil, birthday, birthdayNudges: birthdayNudges ?? true };
    bubble.rows.push({ friend, state: rowState, doneOn: rowDoneOn, promisedOn });
  }
  return [...byId.values()].map((bubble) => {
    const doneOns = bubble.rows.flatMap((r) => (r.doneOn === null ? [] : [r.doneOn])).sort();
    return { ...bubble, state: bubbleState(bubble.rows.map((r) => r.state)), doneOn: doneOns.at(-1) ?? null };
  });
}

// One of yours by id, deleted or not; null when it isn't yours (or isn't an id at all), or only a friend in Recently
// deleted is on it.
export async function readBubble(db: Db, userId: string, id: string): Promise<YourBubble | null> {
  if (!isBubbleId(id)) return null;
  return (await readBubbles(db, userId, "b.id = $2", [id]))[0] ?? null;
}

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// Bubble (and change) ids are UUIDs; anything else can't be one of yours, and Postgres would refuse to compare it.
export const isBubbleId = (id: string): boolean => uuid.test(id);

// Whether you can still answer your part: open, or a nudge that ended with its day when you tapped it on that day
// (`today`, the day of the tap) and it got here later (specs/020-offline).
export const answerable = (b: YourBubble, row: YourRow, today: string): boolean =>
  row.state === "open" || (row.state === "expired" && b.kind === "nudge" && b.day === today);

// Everything about a bubble an edit or answer can change, as one string: a change row keeps it, so Undo can tell
// whether anything changed the bubble since (spec: "409 too_late ... or the bubble changed since").
export const fingerprint = (b: YourBubble): string =>
  JSON.stringify([
    b.text, b.details, b.countsAs, b.promisedCountsAs, b.day, b.time, b.place, b.movedAt?.toISOString() ?? null,
    b.deletedAt !== null, b.rows.map((r) => [r.friend?.id ?? null, r.state, r.doneOn]),
    // Only when it has one, so a change kept before parts of the day were saved still matches.
    ...(b.partOfDay === null ? [] : [b.partOfDay]),
  ]);

// Made by Pick a new day: told by its link to the broken promise, or, once that's emptied, by moved_at set the moment it
// was made.
export const isMakeUp = (b: YourBubble): boolean =>
  b.makesUpForBubbleId !== null || (b.movedAt !== null && b.movedAt.getTime() === b.createdAt.getTime());

// What the promise rules need to know about a bubble (rules/promises.ts).
export const factsOf = (bubble: YourBubble): PromiseFacts => ({
  // Moved to an earlier day, it's kept by that day: missed there, its first day no longer counts.
  keepBy: bubble.firstDay !== null && bubble.day !== null && bubble.day < bubble.firstDay ? bubble.day : bubble.firstDay,
  moved: isMakeUp(bubble) || (bubble.firstDay !== null && bubble.day !== null && bubble.day > bubble.firstDay),
  countsAs: bubble.countsAs,
  promisedCountsAs: bubble.promisedCountsAs,
});
