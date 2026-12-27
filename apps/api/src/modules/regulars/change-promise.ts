// Changing a repeating promise from now on (specs/016-repeats, 7 and 11: "Every Tuesday from now"): the rule changes, and
// with it every date of it still open from today on. Answered ones stay as they are.
import { isDeepStrictEqual } from "node:util";
import { sameTiming, timingAfter } from "../../rules/part-of-day.js";
import { promisedKindAfter } from "../../rules/promises.js";
import { remindsByDefault } from "../../rules/reminders.js";
import { movedWithTime, nextDate, pickedPings, type Remind } from "../../rules/repeats.js";
import type { CountsAs } from "../../rules/stars.js";
import { addDays } from "../../rules/today.js";
import { placeAfter, setFriends, writeBubble } from "../promises/change.js";
import { readBubble, type YourBubble } from "../promises/read.js";
import { hasDuplicates, Title } from "../promises/routes.js";
import { yourFriends } from "../promises/store.js";
import { movePromiseReminder, remindAgain } from "../reminders/promise-reminder.js";
import type { Db } from "../reminders/store.js";
import type { RegularChange } from "./change.js";
import { choiceOn, makeDates, type Person, type Regular } from "./dates.js";
import { keepNamed, writeRule, type OpenDate } from "./rule.js";

export async function changePromises(
  db: Db,
  person: Person,
  now: Date,
  today: string,
  before: Regular & { countsAs: CountsAs },
  sent: RegularChange,
): Promise<"changed" | "not_found" | "past_day" | "bad_request"> {
  const { friendIds, details, countsAs = before.countsAs } = sent;
  const title = Title.optional().safeParse(sent.text);
  const place = placeAfter(before, sent);
  if (!title.success || place === null || friendIds?.length === 0 || hasDuplicates(friendIds ?? [])) return "bad_request";
  // Everyone on it is in Recently deleted, or one sent isn't yours; locked before its dates, the order deleting a friend
  // takes them in.
  const live = await yourFriends(db, person.id, [...before.friendIds, ...(friendIds ?? [])]);
  const isLive = (id: string) => live.includes(id);
  if (!before.friendIds.some(isLive) || friendIds?.every(isLive) === false) return "not_found";
  const timing = timingAfter(before, sent);
  // Its switch follows the time of day unless you switched it or picked its pings: on with one, off without, as on a
  // one-time promise.
  const picked = sameTiming(timing, before) ? before.remind.pings : pickedPings(before.remind, before);
  const untouched = picked === null && before.remind.on === remindsByDefault(before);
  const on = untouched ? remindsByDefault(timing) : before.remind.on;
  const remind: Remind = { on, pings: movedWithTime({ ...before.remind, pings: picked }, timing.time), ...sent.remind, time: timing.time };
  const remade = sent.repeat !== undefined && !isDeepStrictEqual(sent.repeat, before.repeat);
  const repeat = sent.repeat ?? before.repeat;
  let madeThrough = before.madeThrough;
  if (remade) {
    if (repeat.startsOn < today && repeat.startsOn !== before.repeat.startsOn) return "past_day";
    // Its dates after today are made again; today's too when it's told to start today.
    madeThrough = repeat.startsOn === today ? null : today;
    const hasToday = madeThrough === null || before.dates.some((date) => date.day === today);
    if (nextDate(repeat, hasToday ? today : addDays(today, 1)) === null) return "bad_request";
  }
  const { data: text = before.text } = title;
  await writeRule(
    db,
    person.id,
    { ...before, text, details: details ?? before.details, countsAs, ...place, partOfDay: timing.partOfDay, repeat, remind, madeThrough },
    // One in Recently deleted stays on it, so restoring them brings their part back.
    friendIds === undefined ? null : [...friendIds, ...before.friendIds.filter((id) => !isLive(id))],
  );
  const open = await openDates(db, person.id, before.id, today);
  for (const { bubble, day } of remade ? await keepNamed(db, "bubbles", before.id, open, repeat) : open) {
    // The time or part sent reaches every date, one with its own included.
    const onDate = timingAfter(bubble, sent);
    await writeBubble(db, bubble.id, {
      // Nothing when the kind you gave this one by itself has no place.
      ...placeAfter(bubble, sent),
      ...(title.data === undefined ? {} : { text }),
      ...(details === undefined ? {} : { details }),
      time: onDate.time,
      part_of_day: onDate.partOfDay,
      ...(sent.countsAs === undefined
        ? {}
        : { counts_as: countsAs, promised_counts_as: promisedKindAfter({ day, promisedCountsAs: bubble.promisedCountsAs ?? bubble.countsAs }, countsAs, today) }),
    });
    if (friendIds !== undefined) await setDateFriends(db, person.id, bubble, day, friendIds, today);
    const promise = { id: bubble.id, day, ...onDate };
    if (sent.remind !== undefined && !isDeepStrictEqual(remind, before.remind)) {
      await remindAgain(db, person.id, now, promise, choiceOn(day, remind, person.timeZone, now));
    } else if (!sameTiming(onDate, bubble) && (remind.pings === null || (onDate.time !== null && bubble.time !== null))) {
      // Only its time of day changed: its pings move with it, and what you set on this date by itself stays. Pings you
      // picked move only from one time to another, as the rule's do (movedWithTime).
      await movePromiseReminder(db, person.id, now, bubble.id, { day, time: bubble.time, partOfDay: bubble.partOfDay }, promise);
    }
  }
  await makeDates(db, person, today, now);
  return "changed";
}

// Who one date is with becomes `friendIds`; on its day nobody is taken off, and a part already answered stays
// (specs/005-promises).
export async function setDateFriends(db: Db, userId: string, bubble: YourBubble, day: string, friendIds: string[], today: string): Promise<void> {
  const staying = bubble.rows.flatMap((row) => (row.friend !== null && (day === today || row.state !== "open") ? [row.friend.id] : []));
  await setFriends(db, userId, bubble, [...new Set([...friendIds, ...staying])], today);
}

// SQL: whether you've answered a part of the promise `b`, also one with someone now in Recently deleted, which readBubble
// doesn't show. Such a date stays under a new repeat and when it stops (stop.ts).
export const ANSWERED = "exists (select 1 from bubble_members m where m.bubble_id = b.id and m.state <> 'open')";

// Its promises still to keep, from today on, locked for the change. Today's, and one with a part already answered, stay
// under a new repeat.
async function openDates(db: Db, userId: string, id: string, today: string): Promise<(OpenDate & { bubble: YourBubble })[]> {
  const found = await db.query<OpenDate & { answered: boolean }>(
    `select id, day::text as day, regular_day::text as "regularDay", ${ANSWERED} as answered
     from bubbles b where regular_id = $1 and day >= $2::date and deleted_at is null order by regular_day for update`,
    [id, today],
  );
  const open = [];
  for (const { answered, ...date } of found.rows) {
    const bubble = await readBubble(db, userId, date.id);
    if (bubble?.state !== "open") continue;
    open.push({ ...date, bubble, stays: date.day === today || answered });
  }
  return open;
}
