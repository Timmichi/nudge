// How each friend stands, counted now (specs/008-stars-streak "The API"): what Friends and a friend's page show.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { todayFor } from "../../rules/day.js";
import type { Miss } from "../../rules/late.js";
import { onTime } from "../../rules/tag.js";
import type { Person } from "../checkin/store.js";
import { countStreak, lastCountedOf } from "./count.js";

export interface FriendCount {
  misses: Miss[];
  // The last day you caught up, or they cancelled, which counts the same.
  lastCounted: string | null;
  onTime: { good: number; of: number };
  // Every star they've brought you.
  stars: number;
}

export interface StandingReads {
  // By friend id, Recently deleted included.
  standings(person: Person, now: Date): Promise<Map<string, FriendCount>>;
}

export const standingReads = (pool: pg.Pool): StandingReads => ({
  standings: (person, now) =>
    inTransaction(pool, async (db) => {
      await db.query("select pg_advisory_xact_lock(hashtext('keep:' || $1))", [person.id]);
      const today = todayFor(person, now).date;
      const { friends } = await countStreak(db, person.id, today);
      const earned = await db.query<{ friend_id: string; stars: number }>(
        "select friend_id, sum(amount)::int as stars from star_events where user_id = $1 and friend_id is not null group by friend_id",
        [person.id],
      );
      const stars = new Map(earned.rows.map((r) => [r.friend_id, r.stars]));
      return new Map(
        friends.map((friend) => [
          friend.friendId,
          {
            misses: friend.misses,
            lastCounted: lastCountedOf(friend),
            onTime: onTime(friend, today),
            stars: stars.get(friend.friendId) ?? 0,
          },
        ]),
      );
    }),
});
