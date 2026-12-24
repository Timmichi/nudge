// Changing a repeating promise from now on (specs/016-repeats, 7 and 11: "Every Tuesday from now"): the rule changes, and
// with it every date of it still open from today on. Answered ones stay as they are.
import { isDeepStrictEqual } from "node:util";
import { promisedKindAfter } from "../../rules/promises.js";
import { remindsByDefault } from "../../rules/reminders.js";
import { movedWithTime, type Remind } from "../../rules/repeats.js";
import type { CountsAs } from "../../rules/stars.js";
import { placeAfter, setFriends, writeBubble } from "../promises/change.js";
import { readBubble, type YourBubble } from "../promises/read.js";
import { hasDuplicates, Title } from "../promises/routes.js";
import { yourFriends } from "../promises/store.js";
import { movePromiseReminder, remindAgain } from "../reminders/promise-reminder.js";
import type { Db } from "../reminders/store.js";
import type { RegularChange } from "./change.js";
import { choiceOn, type Person, type Regular } from "./dates.js";
import { writeRule } from "./rule.js";

export async function changePromises(
  db: Db,
  person: Person,
  now: Date,
  today: string,
  before: Regular & { countsAs: CountsAs },
  sent: RegularChange,
): Promise<"changed" | "not_found" | "bad_request"> {
  const { friendIds, details, countsAs = before.countsAs } = sent;
  const title = Title.optional().safeParse(sent.text);
  const place = placeAfter(before, sent);
  // A new repeat comes with the next step (specs/016-repeats, tasks S4e).
  if (sent.repeat !== undefined && !isDeepStrictEqual(sent.repeat, before.repeat)) return "bad_request";
  if (!title.success || place === null || friendIds?.length === 0 || hasDuplicates(friendIds ?? [])) return "bad_request";
  // Everyone on it is in Recently deleted, or one sent isn't yours; locked before its dates, the order deleting a friend
  // takes them in.
  const live = await yourFriends(db, person.id, [...before.friendIds, ...(friendIds ?? [])]);
  const isLive = (id: string) => live.includes(id);
  if (!before.friendIds.some(isLive) || friendIds?.every(isLive) === false) return "not_found";
  const time = sent.time === undefined ? before.time : sent.time;
  // Its switch follows the time unless you switched it or picked its pings: on with one, off without, as on a one-time
  // promise.
  const untouched = before.remind.pings === null && before.remind.on === remindsByDefault(before);
  const on = untouched ? remindsByDefault({ time }) : before.remind.on;
  const remind: Remind = { on, pings: movedWithTime(before.remind, time), ...sent.remind, time };
  const { data: text = before.text } = title;
  await writeRule(
    db,
    person.id,
    { ...before, text, details: details ?? before.details, countsAs, ...place, remind },
    // One in Recently deleted stays on it, so restoring them brings their part back.
    friendIds === undefined ? null : [...friendIds, ...before.friendIds.filter((id) => !isLive(id))],
  );
  for (const { bubble, day } of await openDates(db, person.id, before.id, today)) {
    await writeBubble(db, bubble.id, {
      // Nothing when the kind you gave this one by itself has no place.
      ...placeAfter(bubble, sent),
      ...(title.data === undefined ? {} : { text }),
      ...(details === undefined ? {} : { details }),
      ...(sent.time === undefined ? {} : { time }),
      ...(sent.countsAs === undefined
        ? {}
        : { counts_as: countsAs, promised_counts_as: promisedKindAfter({ day, promisedCountsAs: bubble.promisedCountsAs ?? bubble.countsAs }, countsAs, today) }),
    });
    if (friendIds !== undefined) {
      // On its day nobody is taken off, and a part already answered stays (specs/005-promises).
      const staying = bubble.rows.flatMap((row) => (row.friend !== null && (day === today || row.state !== "open") ? [row.friend.id] : []));
      await setFriends(db, person.id, bubble, [...new Set([...friendIds, ...staying])], today);
    }
    const promise = { id: bubble.id, day, time: sent.time === undefined ? bubble.time : time };
    if (sent.remind !== undefined && !isDeepStrictEqual(remind, before.remind)) {
      await remindAgain(db, person.id, now, promise, choiceOn(day, remind, person.timeZone, now));
    } else if (promise.time !== bubble.time) {
      // Only its time changed: its pings move with it, and what you set on this date by itself stays.
      await movePromiseReminder(db, person.id, now, bubble.id, { day, time: bubble.time }, promise);
    }
  }
  return "changed";
}

// Its promises still to keep, from today on, each with its day now, locked for the change.
async function openDates(db: Db, userId: string, id: string, today: string): Promise<{ day: string; bubble: YourBubble }[]> {
  const found = await db.query<{ id: string; day: string }>(
    `select id, day::text as day from bubbles
     where regular_id = $1 and day >= $2::date and deleted_at is null order by regular_day for update`,
    [id, today],
  );
  const open = [];
  for (const { id: date, day } of found.rows) {
    const bubble = await readBubble(db, userId, date);
    if (bubble?.state === "open") open.push({ day, bubble });
  }
  return open;
}
