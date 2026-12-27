// What the days that have passed leave behind (specs/008-stars-streak "The check-in" and "Tables"): the hourly job, Next
// day and the reads of Today and the check-in all go through here, so it's true whether or not the job has run. One
// transaction per person, holding their 'keep:' lock. Every query is by your own account id.
import { todayFor } from "../../rules/day.js";
import { ANSWER_DAYS } from "../../rules/late.js";
import { addDays } from "../../rules/today.js";
import type { Db } from "../promises/read.js";
import { syncLetGoBubbles } from "../nudges/let-go-bubble.js";
import { countStreak } from "../streak/count.js";
import type { Person } from "./store.js";

// A just-in-time or birthday nudge left on its day is gone, at no cost. A promise nobody answered for 6 days is missed
// for good; with a friend in Recently deleted it waits, since bringing them back calls it off (friends.ts restore).
// Then the flame counts, and "Catch up with Mom" follows a promise you let go of.
export async function settlePassedDays(db: Db, person: Person, now: Date): Promise<void> {
  const today = todayFor(person, now).date;
  await db.query(
    `update bubble_members p set state = case when b.kind = 'promise' then 'missed' else 'expired' end
     from bubbles b
     where b.id = p.bubble_id and p.user_id = $1 and p.state = 'open' and b.deleted_at is null
       and not exists (select 1 from friends f where f.id = p.friend_id and f.deleted_at is not null)
       and ((b.kind = 'promise' and b.day < $3::date)
         or (b.kind = 'nudge' and b.nudge_type is distinct from 'rhythm' and b.day < $2::date))`,
    [person.id, today, addDays(today, -ANSWER_DAYS)],
  );
  const { friends } = await countStreak(db, person.id, today);
  await syncLetGoBubbles(db, person.id, friends, today);
}
