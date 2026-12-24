// Saving a note as typed, by its id or by its day (specs/015-notes, plan.md "Saving and tagging"): keeps line ids, gives new lines today as
// their written day, splits pasted text into lines (linePieces), tags names code knows (codeTags) and dates new and
// changed lines (dateByCode). Never logs the words.
import { randomUUID } from "node:crypto";
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import { linePieces, piecesCut } from "../../rules/note-lines.js";
import { codeTags, type TaggableFriend } from "../../rules/note-tags.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { dateByCode } from "./dates.js";
import { newNote, NOTE_MAX } from "./lines.js";
import { endLineNudges } from "./line-nudges.js";
import { type Db, dayNote, type FoundNote, type Page, readNote, titleFor, yourNote } from "./pages.js";

export type Saved =
  | { status: "saved"; page: Page; crisis: boolean }
  | { status: "changed" }
  | { status: "note_full" }
  | { status: "in_recently_deleted" }
  | { status: "bad_request" };

interface Sent {
  version: string | null;
  lines: { id: string; text: string }[];
}

export interface PageSaver {
  // Saves your note as typed, if `version` is still the note's. A null version makes it, with the id the app gave it,
  // on `today`; bad_request when that id is taken.
  saveNote(userId: string, noteId: string, today: string, sent: Sent): Promise<Saved>;
  // Saves the page as typed, written `today`, if `version` is still the page's.
  savePage(
    userId: string,
    day: string,
    today: string,
    sent: Sent & { title: string | null },
  ): Promise<Saved>;
}

// Your friends as code tags by them: the short name the app shows ("Sam K."), the first name and other names.
export async function yourFriends(db: Db, userId: string): Promise<TaggableFriend[]> {
  const found = await db.query<{ id: string; first_name: string; last_name: string | null; other_names: string[]; shared: boolean }>(
    `select f.id::text, coalesce(f.first_name, f.name) as first_name, f.last_name, f.other_names, ${firstNameShared("f")} as shared
     from friends f where f.user_id = $1 and f.deleted_at is null order by f.created_at, f.id`,
    [userId],
  );
  return found.rows.map((f) => ({
    id: f.id,
    shortName: shortNameOf({ firstName: f.first_name, lastName: f.last_name }, f.shared),
    firstName: f.first_name,
    otherNames: f.other_names,
    lastName: f.last_name,
  }));
}

// Tags a line by code: new auto tags for names it says, and "Sam?" for a first name two friends share. A tag already
// on the line in any state (removed included) is left as it is. Code can't tell whether two lines' Sams are the same
// Sam, so each line's "Sam?" is its own person (from /code-review); only the reading call joins lines.
async function tagByCode(db: Db, userId: string, noteId: string, lineId: string, text: string, friends: TaggableFriend[]): Promise<void> {
  const found = codeTags(text, friends);
  // A "Sam?" you already answered on this line (one of them tagged yours or removed) isn't asked again (from
  // /code-review).
  const tagged = new Set(
    (await db.query<{ friend_id: string }>("select friend_id::text from note_tags where line_id = $1 and user_id = $2", [lineId, userId])).rows.map(
      (r) => r.friend_id,
    ),
  );
  found.unsure = found.unsure.filter((u) => !u.friendIds.some((id) => tagged.has(id)));
  const rows = [
    ...found.friendIds.map((friendId) => ({ friendId, state: "auto", said: null as string | null })),
    ...found.unsure.flatMap((u) => u.friendIds.map((friendId): { friendId: string; state: string; said: string | null } => ({ friendId, state: "unsure", said: u.said }))),
  ];
  for (const [i, row] of rows.entries()) {
    await db.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state, said, person, created_at)
       values ($1, $2, $3, $4, $5, $6, $8, now() + $7 * interval '1 millisecond')
       on conflict (line_id, friend_id) do nothing`,
      [noteId, userId, lineId, row.friendId, row.state, row.said, i, row.said === null ? null : `${lineId}:${row.said}`],
    );
  }
}

// Saves the lines into the note `find` answers, under the note lock. `place` makes that note when there's none, or marks
// it changed, and answers its id; null when it can't be made.
async function saveLines(
  pool: pg.Pool,
  userId: string,
  today: string,
  sent: Sent,
  find: (db: Db) => Promise<FoundNote | null>,
  place: (db: Db, note: FoundNote | null) => Promise<string | null>,
): Promise<Saved> {
  // Pasted text split into lines; the first piece keeps the line's id, the rest get new ones. `from` is the line sent.
  const lines = sent.lines.flatMap(({ id, text }) => {
    const from = id.toLowerCase();
    return linePieces(text).map((piece, i) => ({ id: i === 0 ? from : randomUUID(), from, text: piece }));
  });
  if (lines.reduce((sum, l) => sum + Array.from(l.text).length, 0) > NOTE_MAX) return Promise.resolve({ status: "note_full" });
  return inTransaction(pool, async (db): Promise<Saved> => {
    await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
    const note = await find(db);
    // The note is in Recently deleted: writing into it would hide the new lines and drop its own (from
    // /code-review). It has to be restored first (S3).
    if (note?.deleted === true) return { status: "in_recently_deleted" };
    if ((note?.version ?? null) !== sent.version) return { status: "changed" };
    // A line of yours on another note can't move here.
    const elsewhere = await db.query(
      "select 1 from note_lines where user_id = $1 and id = any($2::uuid[]) and ($3::uuid is null or note_id <> $3::uuid)",
      [userId, lines.map((l) => l.id), note?.id ?? null],
    );
    if (elsewhere.rowCount !== 0) return { status: "bad_request" };
    const noteId = await place(db, note);
    if (noteId === null) return { status: "bad_request" };
    const before = new Map(
      (
        await db.query<{ id: string; text: string; known: string | null; marked: boolean; written_on: string }>(
          `select l.id::text, l.text, l.known, l.known is not distinct from 'removed' or n.wont_use as marked, l.written_on::text
           from note_lines l join notes n on n.id = l.note_id where l.note_id = $1`,
          [noteId],
        )
      ).rows.map((l) => [l.id, l]),
    );
    await db.query("delete from note_lines where note_id = $1 and not (id = any($2::uuid[]))", [noteId, lines.map((l) => l.id)]);
    // A fact you removed stays removed on every piece of its line, split here (`from`) or by the app, which sends the later
    // pieces as new lines.
    const added = lines.filter((l) => !before.has(l.id));
    const removed = [...before.values()].filter((l) => l.known === "removed");
    const pieces = new Set(removed.flatMap((l) => [...piecesCut(l.text, lines.find((x) => x.id === l.id)?.text ?? "", added)]));
    const factRemoved = (line: { id: string; from: string }) => pieces.has(line.id) || removed.some((l) => l.id === line.from);
    // A line whose new words take in a marked line that's gone was joined with it, so it's marked too.
    const gone = removed.filter((l) => !lines.some((x) => x.id === l.id)).map((l) => l.text.trim());
    const joined = (was: string, now: string) => gone.some((words) => now.includes(words) && !was.includes(words));
    const friends = await yourFriends(db, userId);
    // Nothing new in it: the app sends the same words again when a save's answer never reached it, so they're all checked
    // for crisis words. Otherwise an unchanged line was answered for when it was saved.
    const again = lines.length === before.size && lines.every((l) => before.get(l.id)?.text === l.text);
    let crisis = again && lines.some((l) => soundsLikeCrisis(l.text));
    for (const [position, line] of lines.entries()) {
      const was = before.get(line.id);
      if (was?.text === line.text) {
        await db.query("update note_lines set position = $2 where id = $1 and user_id = $3", [line.id, position, userId]);
        continue;
      }
      if (was === undefined) {
        await db.query(
          "insert into note_lines (id, note_id, user_id, position, text, written_on, known) values ($1, $2, $3, $4, $5, $6, $7)",
          [line.id, noteId, userId, position, line.text, today, factRemoved(line) ? "removed" : null],
        );
      } else {
        // New words are tagged as a new line's would be: Nudge's own tags and Me go with the old words, and code
        // (here) and the reading call tag them again, so a split's first piece doesn't keep the paragraph's
        // people. Tags you set or removed stay. The reading call never reads crisis words, nor a line marked "Nudge
        // won't use this", so on those Nudge's tags stay, except on a marked line a friend only its old words named. An
        // old "Sam?" goes either way, for code to ask again.
        const joins = joined(was.text, line.text);
        const marked = was.marked || joins;
        const retag = !marked && !soundsLikeCrisis(line.text);
        const named = codeTags(line.text, friends).friendIds;
        const unnamed = marked ? codeTags(was.text, friends).friendIds.filter((id) => !named.includes(id)) : [];
        // A date whose words are gone goes with them, in dateByCode. Until the new words are read they count as
        // private, and Nudge's fact goes with the old words (spec decision 22): the reading call adds it back when
        // the new words are lasting. A fact you added stays, in the new words. A line struck by a newer one is
        // current again: what replaced it was its old words.
        await db.query(
          `update note_lines set position = $2, text = $3, read_at = null, share = null, known_text = null, replaced_by = null,
           known = case when $6 then 'removed' else nullif(known, 'nudge') end,
           about_me = case when $5 then nullif(about_me, 'auto') else about_me end
           where id = $1 and user_id = $4`,
          [line.id, position, line.text, userId, retag, joins],
        );
        if (joins) await endLineNudges(db, userId, [line.id]);
        await db.query(
          `delete from note_tags where line_id = $1 and user_id = $2
             and (state = 'unsure' or state = 'auto' and ($3 or friend_id = any($4::uuid[])))`,
          [line.id, userId, retag, unnamed],
        );
        // And facts the old words replaced are current again; the reading call may replace them from the new words. Not on a
        // line you marked: old news isn't used instead (spec decision 24).
        if (was.known !== "removed" && !joins) await db.query("update note_lines set replaced_by = null where replaced_by = $1 and user_id = $2", [line.id, userId]);
      }
      crisis ||= soundsLikeCrisis(line.text);
      await tagByCode(db, userId, noteId, line.id, line.text, friends);
      // Dates count from the day the line was written, never the day of the edit.
      await dateByCode(db, userId, line.id, line.text, was?.written_on ?? today);
    }
    const page = await readNote(db, userId, noteId);
    if (page === null) throw new Error("a saved note couldn't be read back");
    return { status: "saved", page, crisis };
  });
}

export function createPageSaver(pool: pg.Pool): PageSaver {
  return {
    saveNote(userId, noteId, today, sent) {
      return saveLines(
        pool,
        userId,
        today,
        sent,
        (db) => yourNote(db, userId, noteId),
        async (db, note) => {
          if (note === null) {
            // Nothing is made when the id is someone else's note, so the answer is a 400 and never an error.
            const made = await db.query<{ id: string }>(
              "insert into notes (id, user_id, day, title) values ($1, $2, $3, $4) on conflict do nothing returning id::text as id",
              [noteId, userId, today, titleFor(today)],
            );
            return made.rows[0]?.id ?? null;
          }
          await db.query("update notes set updated_at = now() where id = $1 and user_id = $2", [note.id, userId]);
          return note.id;
        },
      );
    },
    savePage(userId, day, today, sent) {
      return saveLines(
        pool,
        userId,
        today,
        sent,
        (db) => dayNote(db, userId, day),
        async (db, note) => {
          const title = sent.title ?? titleFor(day);
          if (note === null) return newNote(db, userId, day, title);
          await db.query("update notes set title = $3, updated_at = now() where id = $1 and user_id = $2", [note.id, userId, title]);
          return note.id;
        },
      );
    },
  };
}
