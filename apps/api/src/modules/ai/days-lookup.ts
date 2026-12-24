// The chat's days look-up (specs/010-nudge-agent/tools.md): the promises, reminders and friends' birthdays on some days,
// and today's open nudges. Never details or pings.
import { dayOrderTime } from "../../rules/day.js";
import { plainName } from "../../rules/friend-names.js";
import { nextBirthday, nudgeHidden } from "../../rules/nudges.js";
import { outcomeOf } from "../../rules/promise-counts.js";
import { addDays, isOnBoard } from "../../rules/today.js";
import { readFriends } from "../friends/friends.js";
import { readBubbles, type Db, type YourBubble } from "../promises/read.js";
import { remindersBetween } from "../reminders/store.js";
import { bubbleSent, promiseSent } from "./find-promises.js";
import { DAYS_MOST, type Lookup } from "./lookups.js";
import type { LookupResult } from "./run-lookup.js";
import { labelOf, refOf, type SentSoFar } from "./sent-so-far.js";

const LISTED_MOST = 30;

export async function daysLookup(
  db: Db,
  { id: userId, timeZone }: { id: string; timeZone: string },
  today: string,
  lookup: Extract<Lookup, { name: "days" }>,
  sent: SentSoFar,
): Promise<LookupResult> {
  const { from, to } = lookup.when ?? { from: today, to: addDays(today, 13) };
  // "Whose birthday is coming up?" names no days, and 14 of them seldom have one.
  const birthdaysTo = lookup.when === null ? addDays(today, DAYS_MOST - 1) : to;
  const promises = await readBubbles(db, userId, "b.kind = 'promise' and b.deleted_at is null and b.day between $2::date and $3::date", [from, to]);
  const reminders = await remindersBetween(db, userId, from, to);
  const nudges = from <= today && today <= to ? await openNudges(db, userId, today) : [];
  const birthdays = (await readFriends(db, userId, timeZone)).flatMap((friend) => {
    const day = friend.birthday === null ? null : nextBirthday(friend.birthday, from);
    return day === null || day > birthdaysTo ? [] : [{ id: friend.id, name: plainName(friend.shortName), day }];
  });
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
    ...birthdays.map(({ id, name, day }) => ({
      day,
      order: `3 ${name} ${id}`,
      item: () => ({ type: "birthday", line: sent.masked(`${name}'s birthday`), friends: [labelOf(sent, { id, shortName: name })] }),
    })),
  ].sort((a, b) => (`${a.day} ${a.order}` < `${b.day} ${b.order}` ? -1 : 1));
  const days = new Map<string, object[]>();
  for (const { day, item } of things.slice(0, LISTED_MOST)) days.set(day, [...(days.get(day) ?? []), item()]);
  const range = lookup.when === null ? { from, to, birthdaysTo } : { from, to };
  return { result: { ...range, of: things.length, days: [...days].map(([day, items]) => ({ day, items })) }, found: things.length };
}

// The nudges open on today's board.
async function openNudges(db: Db, userId: string, today: string): Promise<YourBubble[]> {
  const open = await readBubbles(
    db,
    userId,
    "b.kind = 'nudge' and b.deleted_at is null and p.state = 'open' and (b.day is null or b.day <= $2::date)",
    [today],
  );
  return open.filter((nudge) => {
    const friend = nudge.rows.find((r) => r.state === "open")?.friend;
    return isOnBoard(nudge, today, today, friend != null && nudgeHidden(friend, nudge.nudgeType, today));
  });
}
