import type pg from "pg";

// A friend of `userId` with that rhythm, last caught up on `day`, and their open "Catch up with Leo" due `dueOn`, as the
// nightly job makes it. Returns the bubble's id.
export async function dueBubble(pool: pg.Pool, userId: string, friendId: string, caughtUpOn: string, dueOn: string): Promise<string> {
  await pool.query(
    "update friends set created_at = $2::date + time '12:00', last_caught_up_on = $2, rhythm_days = $3::date - $2::date where id = $1",
    [friendId, caughtUpOn, dueOn],
  );
  await pool.query(
    `with b as (insert into bubbles (kind, text, counts_as, created_at) values ('caught_up', 'Called', 'call', $3::date + time '20:00') returning id)
     insert into bubble_members (bubble_id, user_id, friend_id, state, done_on) select id, $1, $2, 'done', $3 from b`,
    [userId, friendId, caughtUpOn],
  );
  const made = await pool.query<{ id: string }>(
    `insert into bubbles (kind, nudge_type, text, counts_as, day, due_on, rerolls_left, written_by)
     values ('nudge', 'rhythm', 'Catch up', 'call', $1, $1, 3, 'nudge') returning id`,
    [dueOn],
  );
  const id = made.rows[0]?.id;
  if (id === undefined) throw new Error("no bubble was made");
  await pool.query("insert into bubble_members (bubble_id, user_id, friend_id, nudge_key) values ($1, $2, $3, $4)", [
    id,
    userId,
    friendId,
    `rhythm:${friendId}`,
  ]);
  return id;
}
