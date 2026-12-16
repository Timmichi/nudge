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
export type RememberedAll = { status: "saved" | "resent"; lines: NoteLine[] } | { status: "bad_request" } | { status: "note_full" };

// The most characters a day's note holds (spec F8), as a person counts them.
export const NOTE_MAX = 20_000;

export interface NoteStore {
  // Adds `text` to your note for `today`, tagged to `friendIds` (all yours, none in Recently deleted). A resend with
  // the same actionId answers the line already saved, whatever day it was saved on.
  remember(userId: string, today: string, actionId: string, friendIds: string[], text: string): Promise<Remembered>;
  // Adds every line to your note for `today` in one go, or none (specs/010-nudge-agent, Save as a note): note_full when
  // they don't fit in today's 20,000 characters. A resend (every actionId already saved) answers the lines saved.
  rememberAll(userId: string, today: string, lines: { actionId: string; text: string; friendIds: string[] }[]): Promise<RememberedAll>;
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

// Tags a saved line to each friend, in the order sent, a millisecond apart (one transaction has one now()), so they
// read back in that order.
async function tag(db: Db, userId: string, noteId: string, lineId: string, friends: string[]): Promise<void> {
  for (const [i, friendId] of friends.entries()) {
    await db.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state, created_at)
       values ($1, $2, $3, $4, 'confirmed', now() + $5 * interval '1 millisecond')`,
      [noteId, userId, lineId, friendId, i],
    );
  }
}

export function createNoteStore(pool: pg.Pool): NoteStore {
  return {
    rememberAll(userId, today, sent) {
      const lines = sent.map((l) => ({ id: l.actionId.toLowerCase(), text: l.text, friendIds: [...new Set(l.friendIds.map((f) => f.toLowerCase()))] }));
      return inTransaction(pool, async (db) => {
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        const known = await Promise.all(lines.map((l) => savedLine(db, userId, l.id)));
        const saved = known.filter((l) => l !== null);
        if (saved.length === lines.length) return { status: "resent", lines: saved };
        if (saved.length > 0 || !(await allYourFriends(db, userId, [...new Set(lines.flatMap((l) => l.friendIds))]))) {
          return { status: "bad_request" };
        }
        const used = await db.query<{ used: number }>(
          `select coalesce(sum(char_length(line->>'text')), 0)::int as used
           from notes n cross join jsonb_array_elements(n.body) line where n.user_id = $1 and n.day = $2`,
          [userId, today],
        );
        const adding = lines.reduce((sum, l) => sum + Array.from(l.text).length, 0);
        if ((used.rows[0]?.used ?? 0) + adding > NOTE_MAX) return { status: "note_full" };
        const title = onDay(today, { weekday: "short", month: "short", day: "numeric" });
        const body = JSON.stringify(lines.map((l) => ({ id: l.id, text: l.text })));
        const note = await db.query<{ id: string }>(
          `insert into notes (user_id, day, title, body) values ($1, $2, $3, $4::jsonb)
           on conflict (user_id, day) do update set body = notes.body || excluded.body
           returning id`,
          [userId, today, title, body],
        );
        const noteId = note.rows[0]?.id;
        if (noteId === undefined) throw new Error("saving note lines returned no note");
        for (const line of lines) await tag(db, userId, noteId, line.id, line.friendIds);
        return { status: "saved", lines: lines.map((l) => ({ ...l, day: today })) };
      });
    },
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
        await tag(db, userId, noteId, lineId, friends);
        return { status: "saved", line: { id: lineId, text, day: today, friendIds: friends } };
      });
    },
  };
}
