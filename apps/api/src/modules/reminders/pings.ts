// Sending reminders' pings by APNs (specs/012-reminders, plan.md "API"), from the job that runs each minute. At least
// once: a ping is claimed, sent, then marked sent. One claimed over 5 minutes ago and never marked (the server stopped
// between sending and marking) is sent again with the same collapse-id, its own id, so the phone shows it once. A
// ping's moment is its day and time in the owner's current time zone. Over an hour late (the server was down), it
// isn't sent: it's already in the tray.
import type pg from "pg";
import type { Apns, Environment, Note } from "./apns.js";

const CLAIM_MINUTES = 5;
const LATE_MINUTES = 60;

export interface Due {
  id: string;
  userId: string;
  what: string;
  details: string;
}

// What a ping shows: its title, and its details as the body.
export function pingNote(due: Due): Note {
  return { title: due.what, body: due.details, open: "tray" };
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
    `select p.id, r.user_id as "userId", r.what, r.details
     from reminder_pings p join reminders r on r.id = p.reminder_id
     where p.id = any($1::uuid[])`,
    [ids],
  );
  return found.rows;
}

// Sends to each phone of the ping's owner that hasn't taken it yet, and records each that does; a token Apple calls
// gone is deleted. Marked sent once every phone left has it (or there's none); while Apple fails for one (503, 429,
// the network), it stays claimed, so a run 5 minutes on tries that phone again, until it's an hour late. Answers what
// failed.
async function sendOne(pool: pg.Pool, apns: Apns, now: Date, due: Due): Promise<string[]> {
  const devices = await pool.query<{ token: string; environment: Environment }>(
    `select d.token, d.environment from devices d join reminder_pings p on p.id = $2
     where d.user_id = $1 and not (d.token = any(p.sent_to)) order by d.token`,
    [due.userId, due.id],
  );
  const note = pingNote(due);
  const failed: string[] = [];
  for (const device of devices.rows) {
    const sent = await apns.send(device, note, due.id);
    if (sent.status === "sent") await pool.query("update reminder_pings set sent_to = array_append(sent_to, $2) where id = $1", [due.id, device.token]);
    if (sent.status === "gone") await pool.query("delete from devices where token = $1 and user_id = $2", [device.token, due.userId]);
    if (sent.status === "failed") failed.push(sent.detail);
  }
  if (failed.length > 0) return failed;
  await pool.query("update reminder_pings set sent_at = $2 where id = $1", [due.id, now]);
  return [];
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
