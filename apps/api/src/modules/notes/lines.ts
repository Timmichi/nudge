// "Anything to remember about Noah?" (specs/007-hold-drop, decision C): one line added to today's note, made if
// there's none, tagged to every friend it covered as confirmed. The line's id is the app's actionId, so a resend finds
// the line and saves nothing twice. Lines live in note_lines (spec 015, "Tables"); F8 adds the Notes page on top.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { onDay } from "../../rules/words.js";
import { allYourFriends } from "../promises/store.js";
import { dateByCode } from "./dates.js";
import { dayNote } from "./pages.js";

export interface NoteLine {
  // The line's id: the actionId it was saved with.
  id: string;
  text: string;
  // The note's day: your local date (the Nudge day it was written on).
  day: string;
  friendIds: string[];
}

export type Remembered = { status: "saved" | "resent"; line: NoteLine } | { status: "bad_request" } | { status: "in_recently_deleted" };
export type RememberedAll =
  | { status: "saved" | "resent"; lines: NoteLine[] }
  | { status: "bad_request" }
  | { status: "note_full" }
  | { status: "in_recently_deleted" };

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
    `select l.id::text as id, l.text, n.day::text as day,
            array(select t.friend_id::text from note_tags t where t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto')
                  order by t.created_at, t.friend_id) as "friendIds"
     from note_lines l join notes n on n.id = l.note_id
     where l.user_id = $1 and l.id = $2::uuid`,
    [userId, lineId],
  );
  return found.rows[0] ?? null;
}

// A new note for `day`. Every writer holds the note lock, so nothing here leans on the database allowing one note a day.
export async function newNote(db: Db, userId: string, day: string, title: string): Promise<string> {
  const note = await db.query<{ id: string }>("insert into notes (user_id, day, title) values ($1, $2, $3) returning id::text as id", [userId, day, title]);
  const noteId = note.rows[0]?.id;
  if (noteId === undefined) throw new Error("making a note returned no note");
  return noteId;
}

// `note`, marked changed, or a new one for today titled with the day ("Tue, Dec 15").
async function noteFor(db: Db, userId: string, today: string, note: { id: string } | null): Promise<string> {
  if (note === null) return newNote(db, userId, today, onDay(today, { weekday: "short", month: "short", day: "numeric" }));
  await db.query("update notes set updated_at = now() where id = $1 and user_id = $2", [note.id, userId]);
  return note.id;
}

// Adds the lines after the note's last one, in order, written today, each with the dates its words name.
async function addLines(db: Db, userId: string, noteId: string, today: string, lines: { id: string; text: string }[]): Promise<void> {
  await db.query(
    `insert into note_lines (id, note_id, user_id, position, text, written_on)
     select x.id, $1, $2, last.next + x.ord - 1, x.text, $5
     from unnest($3::uuid[], $4::text[]) with ordinality as x(id, text, ord),
          (select coalesce(max(position) + 1, 0) as next from note_lines where note_id = $1) last`,
    [noteId, userId, lines.map((l) => l.id), lines.map((l) => l.text), today],
  );
  for (const line of lines) await dateByCode(db, userId, line.id, line.text, today);
}

// Tags a saved line to each friend, in the order sent, a millisecond apart (one transaction has one now()), so they
// read back in that order.
async function tag(db: Db, userId: string, noteId: string, lineId: string, friends: string[]): Promise<void> {
  for (const [i, friendId] of friends.entries()) {
    await db.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state, created_at)
       values ($1, $2, $3, $4, 'you', now() + $5 * interval '1 millisecond')`,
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
        // A line saved into a note in Recently deleted would be hidden (Tim, 2026-12-21: the app asks you to restore it
        // first).
        const note = await dayNote(db, userId, today);
        if (note?.deleted === true) return { status: "in_recently_deleted" };
        if (saved.length > 0 || !(await allYourFriends(db, userId, [...new Set(lines.flatMap((l) => l.friendIds))]))) {
          return { status: "bad_request" };
        }
        const used = await db.query<{ used: number }>(
          "select coalesce(sum(char_length(text)), 0)::int as used from note_lines where user_id = $1 and note_id = $2::uuid",
          [userId, note?.id ?? null],
        );
        const adding = lines.reduce((sum, l) => sum + Array.from(l.text).length, 0);
        if ((used.rows[0]?.used ?? 0) + adding > NOTE_MAX) return { status: "note_full" };
        const noteId = await noteFor(db, userId, today, note);
        await addLines(db, userId, noteId, today, lines);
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
        const note = await dayNote(db, userId, today);
        if (note?.deleted === true) return { status: "in_recently_deleted" };
        if (!(await allYourFriends(db, userId, friends))) return { status: "bad_request" };
        const noteId = await noteFor(db, userId, today, note);
        await addLines(db, userId, noteId, today, [{ id: lineId, text }]);
        await tag(db, userId, noteId, lineId, friends);
        return { status: "saved", line: { id: lineId, text, day: today, friendIds: friends } };
      });
    },
  };
}
