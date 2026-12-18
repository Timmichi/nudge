// Sending reminders' pings by APNs (specs/012-reminders, plan.md "API"), from the job that runs each minute. At least
// once: a ping is claimed, sent, then marked sent. One claimed over 5 minutes ago and never marked (the server stopped
// between sending and marking) is sent again with the same collapse-id, its own id, so the phone shows it once. A
// ping's moment is its day and time in the owner's current time zone. Over an hour late (the server was down), it
// isn't sent: it's already in the tray.
import type pg from "pg";
import { pingNudgeDay } from "../../rules/reminders.js";
import { clockWord, dayWord } from "../../rules/words.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import type { Apns, Environment, Note } from "./apns.js";

const CLAIM_MINUTES = 5;
const LATE_MINUTES = 60;

export interface Due {
  id: string;
  userId: string;
  // The ping's calendar day and time.
  day: string;
  time: string;
  what: string;
  details: string;
  // The friend it's for, or a promise's first friend; null for Just me or a promise to yourself.
  firstName: string | null;
  lastName: string | null;
  shared: boolean | null;
  // A promise's other friends, for "and 2 more".
  others: number;
  // A promise's reminder: the promise's day and time.
  promiseDay: string | null;
  promiseTime: string | null;
}

// What a ping shows (spec, "Wording" and decision 8): the friend's name leads the title, then the thing. A reminder's
// body is its details; a promise's says when it is ("Today at 7 PM").
export function pingNote(due: Due): Note {
  const name =
    due.firstName === null ? null : shortNameOf({ firstName: due.firstName, lastName: due.lastName }, due.shared === true);
  const who = name === null ? null : due.others > 0 ? `${name} and ${String(due.others)} more` : name;
  const title = who === null ? due.what : `${who} · ${due.what}`;
  if (due.promiseDay === null) return { title, body: due.details, open: "tray" };
  const when = dayWord(due.promiseDay, pingNudgeDay({ day: due.day, time: due.time }));
  const at = due.promiseTime === null ? "" : ` at ${clockWord(due.promiseTime)}`;
  return { title, body: `${when.charAt(0).toUpperCase()}${when.slice(1)}${at}`, open: "tray" };
}

// Claims the pings due at `now`, each by one run only (skip locked: a second run at the same moment takes none of
// them). Never a done, deleted or switched-off reminder's, nor one whose promise is deleted.
async function claim(pool: pg.Pool, now: Date): Promise<string[]> {
  const claimed = await pool.query<{ id: string }>(
    `with due as (
       select p.id from reminder_pings p
       join reminders r on r.id = p.reminder_id
       join users u on u.id = r.user_id
       left join bubbles b on b.id = r.promise_id
       where p.sent_at is null
         and (p.claimed_at is null or p.claimed_at <= $1::timestamptz - make_interval(mins => $2))
         and r.done_at is null and r.deleted_at is null and r.switched_off_at is null
         and (r.promise_id is null or b.deleted_at is null)
         and ((p.day + p.time) at time zone u.time_zone) <= $1
         and ((p.day + p.time) at time zone u.time_zone) > $1::timestamptz - make_interval(mins => $3)
       for update of p skip locked
     )
     update reminder_pings p set claimed_at = $1 from due where p.id = due.id returning p.id`,
    [now, CLAIM_MINUTES, LATE_MINUTES],
  );
  return claimed.rows.map((row) => row.id);
}

async function dueOf(pool: pg.Pool, ids: string[]): Promise<Due[]> {
  const found = await pool.query<Due>(
    `select p.id, r.user_id as "userId", p.day::text as day, to_char(p.time, 'HH24:MI') as time, r.what, r.details,
            f.first_name as "firstName", f.last_name as "lastName", ${firstNameShared("f")} as shared,
            greatest(coalesce(m.count, 0) - 1, 0)::int as others,
            b.day::text as "promiseDay", to_char(b.time, 'HH24:MI') as "promiseTime"
     from reminder_pings p join reminders r on r.id = p.reminder_id
     left join bubbles b on b.id = r.promise_id
     -- A promise's friends: the first one added, and how many.
     left join lateral (
       select (array_agg(m.friend_id order by m.created_at, m.friend_id))[1] as first_id, count(*) as count
       from bubble_members m where m.bubble_id = b.id and m.user_id = r.user_id and m.friend_id is not null
     ) m on true
     left join friends f on f.user_id = r.user_id and f.id = coalesce(r.friend_id, m.first_id)
     where p.id = any($1::uuid[])`,
    [ids],
  );
  return found.rows;
}

// Sends to every phone of the ping's owner; a token Apple calls gone is deleted. Marked sent once any phone took it,
// or when there's no phone to send to; left claimed when every phone failed, so a run 5 minutes on tries again.
// Answers what failed.
async function sendOne(pool: pg.Pool, apns: Apns, now: Date, due: Due): Promise<string[]> {
  const { took, failed } = await toPhones(pool, apns, due.userId, pingNote(due), due.id);
  if (failed.length > 0 && !took) return failed;
  await pool.query("update reminder_pings set sent_at = $2 where id = $1", [due.id, now]);
  return [];
}

// Sends a note to every phone of `userId`, deleting a token Apple calls gone: whether any phone took it, and why any
// failed. Nudge's own notifications use it too (own-notes.ts).
export async function toPhones(
  pool: pg.Pool,
  apns: Apns,
  userId: string,
  note: Note,
  collapseId: string,
): Promise<{ took: boolean; failed: string[] }> {
  const devices = await pool.query<{ token: string; environment: Environment }>(
    "select token, environment from devices where user_id = $1",
    [userId],
  );
  const failed: string[] = [];
  let took = false;
  for (const device of devices.rows) {
    const sent = await apns.send(device, note, collapseId);
    if (sent.status === "gone") await pool.query("delete from devices where token = $1 and user_id = $2", [device.token, userId]);
    if (sent.status === "failed") failed.push(sent.detail);
    if (sent.status === "sent") took = true;
  }
  return { took, failed };
}

// One run of the job: every ping due at `now`. Answers how many were sent, and why any phone failed.
export async function sendPings(pool: pg.Pool, apns: Apns, now: Date): Promise<{ sent: number; failed: string[] }> {
  const ids = await claim(pool, now);
  if (ids.length === 0) return { sent: 0, failed: [] };
  let sent = 0;
  const failed: string[] = [];
  for (const due of await dueOf(pool, ids)) {
    const failures = await sendOne(pool, apns, now, due);
    if (failures.length === 0) sent += 1;
    failed.push(...failures);
  }
  return { sent, failed };
}
