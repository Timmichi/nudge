// The chat's days look-up (specs/010-nudge-agent/tools.md): the promises and reminders on some days, and today's open
// nudges. Never birthdays, details or pings.
import { dayOrderTime } from "../../rules/day.js";
import { nudgeHidden } from "../../rules/nudges.js";
import { outcomeOf } from "../../rules/promise-counts.js";
import { addDays, isOnBoard } from "../../rules/today.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { remindersBetween } from "../reminders/store.js";
import { bubbleSent, promiseSent } from "./find-promises.js";
import type { Lookup } from "./lookups.js";
import type { LookupResult } from "./run-lookup.js";
import { labelOf, refOf, type SentSoFar } from "./sent-so-far.js";

const LISTED_MOST = 30;

export async function daysLookup(db: Db, userId: string, today: string, lookup: Extract<Lookup, { name: "days" }>, sent: SentSoFar): Promise<LookupResult> {
  const { from, to } = lookup.when ?? { from: today, to: addDays(today, 13) };
  const promises = await readBubbles(db, userId, "b.kind = 'promise' and b.deleted_at is null and b.day between $2::date and $3::date", [from, to]);
  const reminders = await remindersBetween(db, userId, from, to);
  const nudges = from <= today && today <= to ? await openNudges(db, userId, today) : [];
  // Labels are given only to what's sent, in the order it's sent.
  const things = [
    ...promises.map((b) => ({
      day: b.day ?? "",
      order: `0 ${b.time === null ? "~" : dayOrderTime(b.time)} ${b.id}`,
      item: () => {
        const { ref, time, line, friends } = promiseSent(b, sent);
        return { ref, type: "promise", line, time, state: outcomeOf(b.state), friends };
      },
    })),
    ...reminders.map((r) => ({
      day: r.day ?? "",
      order: `1 ${r.what} ${r.id}`,
      item: () => ({
        ref: refOf(sent, "r", r.id),
        type: "reminder",
        line: sent.masked(r.sentence),
        time: "",
        state: r.done ? "done" : "open",
        friends: r.friend === null ? [] : [labelOf(sent, r.friend)],
      }),
    })),
    ...nudges.map((b) => ({
      day: today,
      order: `2 ${b.id}`,
      item: () => {
        const { time, line, friends } = bubbleSent(b, sent);
        return { type: "nudge", line, time, state: "open", friends };
      },
    })),
  ].sort((a, b) => (`${a.day} ${a.order}` < `${b.day} ${b.order}` ? -1 : 1));
  const days = new Map<string, object[]>();
  for (const { day, item } of things.slice(0, LISTED_MOST)) days.set(day, [...(days.get(day) ?? []), item()]);
  return { result: { from, to, of: things.length, days: [...days].map(([day, items]) => ({ day, items })) }, found: things.length };
}

// The nudges open on today's board, but a birthday's.
async function openNudges(db: Db, userId: string, today: string): Promise<YourBubble[]> {
  const open = await readBubbles(
    db,
    userId,
    "b.kind = 'nudge' and b.nudge_type <> 'birthday' and b.deleted_at is null and p.state = 'open' and (b.day is null or b.day <= $2::date)",
    [today],
  );
  return open.filter((nudge) => {
    const friend = nudge.rows.find((r) => r.state === "open")?.friend;
    return isOnBoard(nudge, today, today, friend != null && nudgeHidden(friend, nudge.nudgeType, today));
  });
}
