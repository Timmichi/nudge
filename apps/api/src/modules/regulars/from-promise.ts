// Adding Repeats to a saved promise (specs/016-repeats, "Smaller rules"): it becomes the first date of the new repeat.
import { promisedKindAfter } from "../../rules/promises.js";
import { movedTo, writeBubble } from "../promises/change.js";
import type { YourBubble } from "../promises/read.js";
import { promiseReminderOf, remindAgain, savePromiseReminder } from "../reminders/promise-reminder.js";
import type { Db } from "../reminders/store.js";
import { setDateFriends } from "./change-promise.js";
import { choiceOn, type Person } from "./dates.js";
import type { NewRegular } from "./store.js";

export type SavedPromise = YourBubble & { day: string };

// Whether a promise can become a first date: still to keep, its day not over, and not one of another repeat's.
export const canRepeat = (bubble: YourBubble, today: string): bubble is SavedPromise =>
  bubble.kind === "promise" && bubble.state === "open" && bubble.regular === null && bubble.day !== null && bubble.day >= today;

// The saved promise becomes the date `named` of the repeat `id`, with everything the repeat says. Today's stays on today
// with everyone on it, as for any promise on its day (7). makeDates then makes the others.
export async function becomeFirstPromise(
  db: Db,
  person: Person,
  now: Date,
  today: string,
  first: SavedPromise,
  id: string,
  named: string,
  sent: NewRegular,
): Promise<void> {
  const { text, details, place, partOfDay, remind, friendIds } = sent;
  const countsAs = sent.countsAs ?? first.countsAs;
  const day = first.day === today ? today : named;
  await writeBubble(db, first.id, {
    regular_id: id,
    regular_day: day,
    ...(day === first.day ? {} : movedTo(first, day, now)),
    text,
    details,
    time: remind.time,
    part_of_day: partOfDay,
    place,
    counts_as: countsAs,
    promised_counts_as: promisedKindAfter({ day: first.day, promisedCountsAs: first.promisedCountsAs ?? first.countsAs }, countsAs, today),
  });
  await setDateFriends(db, person.id, first, first.day, friendIds, today);
  const date = { id: first.id, text, day, time: remind.time, partOfDay };
  const choice = choiceOn(day, remind, person.timeZone, now);
  // One made before promises had reminders has none to change.
  const missing = first.reminder === null ? await promiseReminderOf(db, person.id, now, date, choice) : null;
  if (missing !== null) await savePromiseReminder(db, person.id, now, date, missing);
  else await remindAgain(db, person.id, now, date, choice);
}
