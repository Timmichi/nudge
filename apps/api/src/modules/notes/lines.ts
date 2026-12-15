// "Anything to remember about Noah?" (specs/007-hold-drop, decision C): one line added to today's note, made if
// there's none, tagged to every friend it covered as confirmed. The line's id is the app's actionId, so a resend finds
// the line and saves nothing twice. F8 adds the Notes page, typed lines and suggested tags on top.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { onDay } from "../../rules/words.js";
import { allYourFriends } from "../promises/store.js";

export interface NoteLine {
  // The line's id: the actionId it was saved with.
  id: string;
  text: string;
  // The note's day: your local date (the Nudge day it was written on).
  day: string;
  friendIds: string[];
}

export type Remembered = { status: "saved" | "resent"; line: NoteLine } | { status: "bad_request" };

export interface NoteStore {
  // Adds `text` to your note for `today`, tagged to `friendIds` (all yours, none in Recently deleted). A resend with
  // the same actionId answers the line already saved, whatever day it was saved on.
  remember(userId: string, today: string, actionId: string, friendIds: string[], text: string): Promise<Remembered>;
}

type Db = Pick<pg.PoolClient, "query">;

// Your line with this id, on any of your notes, with the friends it's tagged to.
async function savedLine(db: Db, userId: string, lineId: string): Promise<NoteLine | null> {
  const found = await db.query<NoteLine>(
    `select line->>'id' as id, line->>'text' as text, n.day::text as day,
            array(select t.friend_id::text from note_tags t where t.note_id = n.id and t.line_id = $3::uuid
                  order by t.created_at, t.friend_id) as "friendIds"
     from notes n, jsonb_array_elements(n.body) line
     where n.user_id = $1 and line->>'id' = $2::text`,
    // The id twice: as text for the body's lines, as a uuid for the tags.
    [userId, lineId, lineId],
  );
  return found.rows[0] ?? null;
}

export function createNoteStore(pool: pg.Pool): NoteStore {
  return {
    remember(userId, today, actionId, friendIds, text) {
      const lineId = actionId.toLowerCase();
      const friends = [...new Set(friendIds.map((f) => f.toLowerCase()))];
      return inTransaction(pool, async (db) => {
        // One line at a time for you, so a resend arriving with its first try can't add the line twice.
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        const known = await savedLine(db, userId, lineId);
        if (known !== null) return { status: "resent", line: known };
        if (!(await allYourFriends(db, userId, friends))) return { status: "bad_request" };
        const title = onDay(today, { weekday: "short", month: "short", day: "numeric" });
        const note = await db.query<{ id: string }>(
          `insert into notes (user_id, day, title, body) values ($1, $2, $3, jsonb_build_array(jsonb_build_object('id', $4::text, 'text', $5::text)))
           on conflict (user_id, day) do update set body = notes.body || excluded.body
           returning id`,
          [userId, today, title, lineId, text],
        );
        const noteId = note.rows[0]?.id;
        if (noteId === undefined) throw new Error("saving a note line returned no note");
        // In the order sent, a millisecond apart (one transaction has one now()), so they read back in that order.
        for (const [i, friendId] of friends.entries()) {
          await db.query(
            `insert into note_tags (note_id, user_id, line_id, friend_id, state, created_at)
             values ($1, $2, $3, $4, 'confirmed', now() + $5 * interval '1 millisecond')`,
            [noteId, userId, lineId, friendId, i],
          );
        }
        return { status: "saved", line: { id: lineId, text, day: today, friendIds: friends } };
      });
    },
  };
}
