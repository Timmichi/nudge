// The chat's find_promises look-up (specs/010-nudge-agent/tools.md): your promises counted, in groups too when asked,
// and the newest of them listed.
import { withoutNames } from "../../rules/friend-names.js";
import { countOutcomes, outcomeOf, type Outcome } from "../../rules/promise-counts.js";
import { bubbleState } from "../../rules/promises.js";
import { readBubbles, type Db, type YourBubble, type YourRow } from "../promises/read.js";
import { bubbleSentences } from "../promises/shape.js";
import type { Lookup } from "./lookups.js";
import type { LookupResult } from "./run-lookup.js";
import { labelOf, refOf, type SentSoFar } from "./sent-so-far.js";

const LISTED_MOST = 20;
const GROUPS_MOST = 20;
type Asked = Extract<Lookup, { name: "find_promises" }>;

export async function findPromises(db: Db, userId: string, lookup: Asked, sent: SentSoFar): Promise<LookupResult> {
  const { friendIds, when, states } = lookup;
  // The AI has no Pray for them to ask for, so Think of them finds both (specs/022-ways-to-catch-up).
  const kinds = lookup.kinds.includes("think_of_them") ? [...lookup.kinds, "pray_for_them"] : lookup.kinds;
  const names = sent.friends.filter((f) => friendIds.includes(f.id)).map((f) => f.shortName);
  // A title doesn't say its friends' names. A word finds "Dinners" and "dinner" alike, or the start
  // of a word ("din"), never the middle of one: "run" isn't in "Brunch".
  const words = names.length === 0 ? lookup.words : withoutNames(lookup.words, names);
  const found = await readBubbles(
    db,
    userId,
    `b.kind = 'promise' and b.deleted_at is null and ($2::date is null or b.day between $2::date and $3::date)
     and (cardinality($4::text[]) = 0 or b.counts_as = any($4::text[]))
     and ($5 = '' or b.text ~* ('(^|[^[:alnum:]])' || $6) or to_tsvector('english', b.text) @@ plainto_tsquery('english', $5))`,
    [when?.from ?? null, when?.to ?? null, kinds, words, words.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")],
  );
  const asked = (row: YourRow) => friendIds.length === 0 || (row.friend !== null && friendIds.includes(row.friend.id));
  const fits = (bubble: YourBubble, outcome: Outcome) =>
    states.length === 0 || states.includes(outcome) || (states.includes("moved") && bubble.movedAt !== null);
  // A promise's state is that of your rows for the friends asked about. Counted by friend, only the rows in a state asked
  // for: one Priya cancelled and Noah came to is in the totals of "who cancelled", as it is in Priya's.
  const inState = (bubble: YourBubble) => (row: YourRow) => lookup.countBy !== "friend" || fits(bubble, outcomeOf(row.state));
  const theirs = found.map((bubble) => ({ bubble, rows: bubble.rows.filter(asked).filter(inState(bubble)) })).filter(({ rows }) => rows.length > 0);
  const promises = theirs
    .map(({ bubble, rows }) => ({ bubble, outcome: outcomeOf(bubbleState(rows.map((r) => r.state))) }))
    .filter(({ bubble, outcome }) => fits(bubble, outcome))
    .sort((a, b) => (newest(a.bubble) < newest(b.bubble) ? 1 : -1));

  const groups = new Map<string, { key: object; outcomes: Outcome[] }>();
  const add = (id: string, key: () => object, outcome: Outcome) => {
    const group = groups.get(id) ?? { key: key(), outcomes: [] };
    groups.set(id, group);
    group.outcomes.push(outcome);
  };
  switch (lookup.countBy) {
    case "none":
      break;
    case "friend":
      // By each friend's own row: Leo cancelled, and it was kept with Noah.
      for (const { rows } of theirs) {
        for (const { friend, state } of rows) {
          if (friend !== null) add(friend.id, () => ({ friend: labelOf(sent, friend), name: sent.masked(friend.shortName) }), outcomeOf(state));
        }
      }
      break;
    case "month":
      for (const { bubble, outcome } of promises) {
        const month = bubble.day?.slice(0, 7) ?? "";
        add(month, () => ({ month }), outcome);
      }
      break;
    case "state":
      for (const { outcome } of promises) add(outcome, () => ({ state: outcome }), outcome);
      break;
    case "kind":
      for (const { bubble, outcome } of promises) add(bubble.countsAs, () => ({ kind: bubble.countsAs }), outcome);
  }
  const by = [...groups.values()].sort((a, b) => b.outcomes.length - a.outcomes.length);
  return {
    result: {
      ...(when === null ? {} : { when }),
      counts: countOutcomes(promises.map((p) => p.outcome)),
      by: by.slice(0, GROUPS_MOST).map(({ key, outcomes }) => ({ ...key, ...countOutcomes(outcomes) })),
      ...(by.length > GROUPS_MOST ? { groups: by.length } : {}),
      of: promises.length,
      promises: promises.slice(0, LISTED_MOST).map(({ bubble, outcome }) => ({ ...promiseSent(bubble, sent), countsAs: bubble.countsAs, state: outcome })),
    },
    found: promises.length,
  };
}

const newest = (b: YourBubble): string => `${b.day ?? ""} ${b.time ?? ""} ${b.id}`;

// A promise as Claude reads it: the line Coming up shows, and never its details or place.
export const promiseSent = (bubble: YourBubble, sent: SentSoFar) => ({ ref: refOf(sent, "p", bubble.id), ...bubbleSent(bubble, sent) });

// Any bubble so: a nudge has no label, or it would use up a promise's.
export const bubbleSent = (bubble: YourBubble, sent: SentSoFar) => ({
  day: bubble.day,
  time: bubble.time ?? "",
  line: sent.masked(bubbleSentences(bubble).sentence),
  friends: bubble.rows.flatMap((r) => (r.friend === null ? [] : [labelOf(sent, r.friend)])),
});
