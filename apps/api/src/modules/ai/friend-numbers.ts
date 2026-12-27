// The chat's friend_numbers look-up (specs/010-nudge-agent/tools.md): what you did with each friend, counted by code
// (rules/friend-numbers.ts).
import { plainName } from "../../rules/friend-names.js";
import { byNumbers, friendNumbers, rhythmWords, sinceDay } from "../../rules/friend-numbers.js";
import { outcomeOf } from "../../rules/promise-counts.js";
import type { MemberState } from "../../rules/promises.js";
import { onBreakOn } from "../../rules/rhythm.js";
import type { CountsAs } from "../../rules/stars.js";
import { ON_TIME_DAYS, onTime, tagWords } from "../../rules/tag.js";
import { dayNumber } from "../../rules/today.js";
import { readFriends, type StoredFriend } from "../friends/friends.js";
import { standingNow } from "../friends/standing.js";
import type { Db } from "../promises/read.js";
import { countFriends, lastCountedOf } from "../streak/count.js";
import type { Lookup, PronounFilter } from "./lookups.js";
import type { LookupResult } from "./run-lookup.js";
import { labelOf, type SentSoFar } from "./sent-so-far.js";

type Asked = Extract<Lookup, { name: "friend_numbers" }>;
interface Row {
  friendId: string;
  countsAs: CountsAs;
  state: MemberState;
  doneOn: string | null;
  // The promise's day; null for anything else.
  promiseDay: string | null;
}

export async function friendNumbersLookup(db: Db, user: { id: string; timeZone: string }, today: string, lookup: Asked, sent: SentSoFar): Promise<LookupResult> {
  const counted = new Map((await countFriends(db, user.id, today)).map((f) => [f.friendId, f]));
  // The tag and "13 of 16" on their page (modules/friends/routes.ts).
  const tagOn = (friend: StoredFriend): string | null => {
    const count = counted.get(friend.id);
    return count === undefined ? null : tagWords[standingNow(friend, { misses: count.misses, lastCounted: lastCountedOf(count) }, today).tag];
  };
  const onTimeWith = (friend: StoredFriend): { good: number; of: number } | null => {
    const count = counted.get(friend.id);
    const found = count === undefined ? null : onTime(count, today);
    return found === null || found.of === 0 ? null : found;
  };
  const daysAgo = (day: string | null) => (day === null ? null : dayNumber(today) - dayNumber(day));
  const setTo = (pronouns: PronounFilter) => (friend: { pronouns: string | null }) => (friend.pronouns ?? "not_set") === pronouns;
  const friends = (await readFriends(db, user.id, user.timeZone)).filter(
    (f) => (lookup.friendIds.length === 0 || lookup.friendIds.includes(f.id)) && (lookup.pronouns.length === 0 || lookup.pronouns.some((p) => setTo(p)(f))),
  );
  const { rows } = await db.query<Row>(
    `select p.friend_id as "friendId", b.counts_as as "countsAs", p.state, p.done_on::text as "doneOn",
            case when b.kind = 'promise' then b.day::text end as "promiseDay"
     from bubble_members p join bubbles b on b.id = p.bubble_id
     where p.user_id = $1 and p.friend_id = any($2::uuid[]) and b.deleted_at is null and (b.kind = 'promise' or p.state = 'done')`,
    [user.id, friends.map((f) => f.id)],
  );
  const ranked = friends
    .map((friend) => {
      const theirs = rows.filter((r) => r.friendId === friend.id);
      const numbers = friendNumbers(
        {
          done: theirs.flatMap((r) => (r.state === "done" && r.doneOn !== null ? [{ on: r.doneOn, countsAs: r.countsAs }] : [])),
          promises: theirs.flatMap((r) => (r.promiseDay === null ? [] : [{ day: r.promiseDay, outcome: outcomeOf(r.state) }])),
        },
        today,
        lookup.days,
      );
      return { friend, name: plainName(friend.shortName), addedOn: friend.addedOn, onTime: onTimeWith(friend), ...numbers };
    })
    .sort(byNumbers(lookup.sort));
  const count = (pronouns: PronounFilter) => friends.filter(setTo(pronouns)).length;
  return {
    result: {
      since: sinceDay(today, lookup.days),
      // Always the page's 90 days, whatever was asked.
      onTimeSince: sinceDay(today, ON_TIME_DAYS),
      of: friends.length,
      // Never their pronouns: Claude gets them only as the counts below, or as the friends a filter matched.
      friends: ranked.slice(0, lookup.most).map((r) => ({
        friend: labelOf(sent, { id: r.friend.id, shortName: r.name }),
        name: sent.masked(r.name),
        rhythm: rhythmWords(r.friend.rhythmDays),
        tag: tagOn(r.friend),
        onTime: r.onTime,
        lastDid: r.lastDid,
        // Counted here, so "20 days ago" is a number the chat was given and never one it worked out.
        lastDidDaysAgo: daysAgo(r.lastDid),
        lastMetUp: r.lastMetUp,
        lastMetUpDaysAgo: daysAgo(r.lastMetUp),
        done: r.done,
        metUp: r.metUp,
        promises: r.promises,
        onBreak: onBreakOn(r.friend, today),
      })),
      ...(lookup.countBy === "none" ? {} : { byPronouns: { she: count("she"), he: count("he"), they: count("they"), notSet: count("not_set") } }),
    },
    found: friends.length,
  };
}
