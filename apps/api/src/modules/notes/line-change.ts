// One line changed from anywhere (specs/015-notes, plan "Routes": PATCH /notes/lines/:id): tags added or removed by
// hand, a "Sam?" or "Who?" answered, the Me tag, a date confirmed, fixed or removed, and What Nudge knows (Not
// replaced included). A removed
// tag stays removed: code's tags never bring it back (save-page.ts). The page's version doesn't change, so a tap on a
// tag doesn't make the editor's next save fail.
import type pg from "pg";
import { inTransaction } from "../../db.js";
import { learnedName } from "../../rules/note-tags.js";
import { allYourFriends } from "../promises/store.js";
import { endLineNudges } from "./line-nudges.js";
import { type Db, type Page, readNote } from "./pages.js";
import { yourFriends } from "./save-page.js";

export interface LineChange {
  tags?: { add?: string[] | undefined; remove?: string[] | undefined } | undefined;
  // The "Sam?" or "Who?" by its words, and the friend picked (from the list or Someone else…) or Not a friend.
  who?: { said: string; answer: string } | undefined;
  me?: "you" | "removed" | undefined;
  // What Nudge knows: added by you. removed marks the line "Nudge won't use this", a fact or not, and allowed takes the
  // mark off.
  known?: "you" | "removed" | "allowed" | undefined;
  // removed or allowed for the whole note: its own mark, which leaves each line's alone.
  wholeNote?: true | undefined;
  // Not replaced: the fact is current again, undoing a replacement by the reading call.
  replaced?: false | undefined;
  // The date at place 1 or 2: That's right, another day, or No date.
  date?: { place: 1 | 2; to: "confirm" | { on: string } | null } | undefined;
}

export const NOT_A_FRIEND = "not_a_friend";

export type LineChanged = { status: "changed"; page: Page } | { status: "not_found" } | { status: "bad_request" };

export interface LineChanger {
  changeLine(userId: string, lineId: string, change: LineChange): Promise<LineChanged>;
}

// Tags the line to each friend as yours, a millisecond apart so they read back in order; a tag already there in any
// state (removed or waiting on a tap) becomes yours.
async function tagAsYours(db: Db, userId: string, noteId: string, lineId: string, friendIds: string[]): Promise<void> {
  for (const [i, friendId] of friendIds.entries()) {
    await db.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state, created_at)
       values ($1, $2, $3, $4, 'you', now() + $5 * interval '1 millisecond')
       on conflict (line_id, friend_id) do update set state = 'you', said = null, person = null`,
      [noteId, userId, lineId, friendId, i],
    );
  }
}

// Answers the "Who?" (or "Sam?") on `lineId` and every other line of the page about the same person: the friend picked
// is tagged as yours, except on another line where you removed them by hand (from /code-review). The choices not
// picked are dropped, not removed, so a later edit naming one of them still tags it. Not a friend drops them all and
// keeps the lines' other tags. An answered "Who?" with no guess stays as removed, so those lines never ask one again
// (Tim, 2026-12-26).
async function answerWho(db: Db, userId: string, noteId: string, lineId: string, persons: string[], answer: string): Promise<void> {
  if (answer !== NOT_A_FRIEND) {
    await db.query(
      `insert into note_tags (note_id, user_id, line_id, friend_id, state)
       select distinct $1::uuid, $2::uuid, t.line_id, $4::uuid, 'you' from note_tags t
       where t.note_id = $1 and t.user_id = $2 and t.state = 'unsure' and t.person = any($3::text[]) and t.line_id <> $5
       on conflict (line_id, friend_id) do update set state = 'you', said = null, person = null where note_tags.state = 'unsure'`,
      [noteId, userId, persons, answer, lineId],
    );
    await tagAsYours(db, userId, noteId, lineId, [answer]);
  }
  await db.query(
    `update note_tags set state = 'removed', said = null, person = null
     where note_id = $1 and user_id = $2 and state = 'unsure' and friend_id is null and person = any($3::text[])`,
    [noteId, userId, persons],
  );
  await db.query("delete from note_tags where note_id = $1 and user_id = $2 and state = 'unsure' and person = any($3::text[])", [
    noteId,
    userId,
    persons,
  ]);
}

// A hand tag teaches the name the line calls the friend by, when there's one (learnedName), so code tags the next
// line that says it. At most 20 a friend; a name already kept isn't added twice. Taking the tag off never removes a
// name: only you remove one, on the friend's card.
async function learnName(db: Db, userId: string, text: string, friendId: string): Promise<void> {
  const friend = await db.query<{ first_name: string; last_name: string | null }>(
    "select coalesce(first_name, name) as first_name, last_name from friends where user_id = $1 and id = $2",
    [userId, friendId],
  );
  const row = friend.rows[0];
  if (row === undefined) return;
  const name = learnedName(text, { firstName: row.first_name, lastName: row.last_name }, await yourFriends(db, userId));
  if (name === null) return;
  await db.query(
    `update friends set other_names = array_append(other_names, $3)
     where user_id = $1 and id = $2 and cardinality(other_names) < 20 and not ($3 = any(other_names))`,
    [userId, friendId, name],
  );
}

// The people the line's "Who?"s are about, by the words said or by a friend among the choices.
async function waitingOn(db: Db, userId: string, lineId: string, where: string, value: unknown): Promise<string[]> {
  const found = await db.query<{ person: string }>(
    `select distinct person from note_tags where line_id = $1 and user_id = $2 and state = 'unsure' and ${where}`,
    [lineId, userId, value],
  );
  return found.rows.map((r) => r.person);
}

// Marks the line "Nudge won't use this" (spec decision 24), or takes the mark off: its fact is back in the same words, or
// with none the line is read again.
async function markLine(db: Db, userId: string, lineId: string, known: "removed" | "allowed"): Promise<void> {
  if (known === "removed") {
    await db.query("update note_lines set known = 'removed' where id = $1 and user_id = $2", [lineId, userId]);
    return stopUsing(db, userId, [lineId]);
  }
  await db.query(
    `update note_lines set known = case when known_text is not null then 'nudge' end, read_at = case when known_text is not null then read_at end
     where id = $1 and user_id = $2 and known = 'removed'`,
    [lineId, userId],
  );
}

// Marks your whole note, or takes its mark off.
async function markNote(db: Db, userId: string, noteId: string, wontUse: boolean): Promise<void> {
  await db.query("update notes set wont_use = $3 where id = $1 and user_id = $2", [noteId, userId, wontUse]);
  if (!wontUse) return;
  const lines = await db.query<{ id: string }>("select id::text from note_lines where note_id = $1 and user_id = $2", [noteId, userId]);
  await stopUsing(db, userId, lines.rows.map((l) => l.id));
}

// A line no longer marked that has to be read again, for its new words or a fact it lost: what its old words replaced is
// current until then.
async function strikeNoMore(db: Db, userId: string): Promise<void> {
  await db.query(
    `update note_lines o set replaced_by = null from note_lines r join notes n on n.id = r.note_id and not n.wont_use
     where o.user_id = $1 and r.user_id = $1 and r.id = o.replaced_by and r.read_at is null and r.known is distinct from 'removed'`,
    [userId],
  );
}

// Lines marked just now lose their numbers for search, and their open nudges end. After the mark is written, never before:
// fillVectors saves no numbers once it sees the mark, and the mark waits for numbers being saved.
async function stopUsing(db: Db, userId: string, lineIds: string[]): Promise<void> {
  await db.query("delete from note_line_vectors where user_id = $1 and line_id = any($2::uuid[])", [userId, lineIds]);
  await endLineNudges(db, userId, lineIds);
}

export function createLineChanger(pool: pg.Pool): LineChanger {
  return {
    changeLine(userId, lineId, change) {
      return inTransaction(pool, async (db): Promise<LineChanged> => {
        // Under the note lock, as a save takes it, so a save at the same moment doesn't drop the change.
        await db.query("select pg_advisory_xact_lock(hashtext('note:' || $1))", [userId]);
        // A line on a page in Recently deleted is hidden, so it can't be changed.
        const found = await db.query<{ note_id: string; text: string }>(
          `select l.note_id::text, l.text from note_lines l join notes n on n.id = l.note_id
           where l.user_id = $1 and l.id = $2::uuid and n.deleted_at is null`,
          [userId, lineId],
        );
        const line = found.rows[0];
        if (line === undefined) return { status: "not_found" };
        const { note_id: noteId, text } = line;

        // Every check first, so a refused change writes nothing.
        const { known } = change;
        if (change.wholeNote === true && known !== "removed" && known !== "allowed") return { status: "bad_request" };
        const picked = change.who !== undefined && change.who.answer !== NOT_A_FRIEND ? [change.who.answer] : [];
        if (!(await allYourFriends(db, userId, [...(change.tags?.add ?? []), ...picked]))) return { status: "bad_request" };
        let persons: string[] = [];
        if (change.who !== undefined) {
          persons = await waitingOn(db, userId, lineId, "said = $3", change.who.said);
          if (persons.length === 0) return { status: "bad_request" };
        }
        if (change.date !== undefined) {
          const dated = await db.query("select 1 from note_line_dates where line_id = $1 and user_id = $2 and place = $3 and state <> 'removed'", [
            lineId,
            userId,
            change.date.place,
          ]);
          if (dated.rowCount === 0) return { status: "bad_request" };
        }

        if (change.who !== undefined) await answerWho(db, userId, noteId, lineId, persons, change.who.answer);
        // A friend added by hand who was one of a "Who?"'s choices answers it (from /code-review).
        for (const friendId of new Set(change.tags?.add ?? [])) {
          const about = await waitingOn(db, userId, lineId, "friend_id = $3::uuid", friendId);
          if (about.length > 0) await answerWho(db, userId, noteId, lineId, about, friendId);
        }
        await tagAsYours(db, userId, noteId, lineId, [...new Set(change.tags?.add ?? [])]);
        for (const friendId of new Set(change.tags?.add ?? [])) await learnName(db, userId, text, friendId);
        const removed = change.tags?.remove ?? [];
        if (removed.length > 0) {
          await db.query("update note_tags set state = 'removed' where line_id = $1 and user_id = $2 and friend_id = any($3::uuid[])", [
            lineId,
            userId,
            removed,
          ]);
          // The nudge the line made for them ends with their tag.
          await endLineNudges(db, userId, [lineId], { friendIds: removed });
        }
        if (change.me !== undefined) {
          await db.query("update note_lines set about_me = $3 where id = $1 and user_id = $2", [lineId, userId, change.me]);
        }
        if (known === "you") {
          // Yours shows your line's own words, so Nudge's shorter wording goes.
          await db.query("update note_lines set known = 'you', known_text = null where id = $1 and user_id = $2", [lineId, userId]);
        } else if (known !== undefined) {
          await (change.wholeNote === true ? markNote(db, userId, noteId, known === "removed") : markLine(db, userId, lineId, known));
        }
        if (known === "you" || known === "allowed") await strikeNoMore(db, userId);
        if (change.replaced === false) {
          await db.query("update note_lines set replaced_by = null where id = $1 and user_id = $2", [lineId, userId]);
        }
        const date = change.date;
        if (date !== undefined) {
          const where = "where line_id = $1 and user_id = $2 and place = $3";
          const at = [lineId, userId, date.place];
          // Fixed or removed, the date's nudge ends; That's right keeps it.
          if (date.to !== "confirm") {
            const was = await db.query<{ starts_on: string }>(`select starts_on::text from note_line_dates ${where}`, at);
            for (const row of was.rows) await endLineNudges(db, userId, [lineId], { on: row.starts_on });
          }
          // No date keeps it as removed, never shown, so the same words don't bring it back (Tim, 2026-12-21).
          if (date.to === null) await db.query(`update note_line_dates set state = 'removed' ${where}`, at);
          else if (date.to === "confirm") await db.query(`update note_line_dates set state = 'confirmed' ${where}`, at);
          else {
            await db.query(`update note_line_dates set starts_on = $4, ends_on = null, span = 'day', state = 'confirmed' ${where}`, [
              ...at,
              date.to.on,
            ]);
          }
        }
        const page = await readNote(db, userId, noteId);
        if (page === null) throw new Error("a changed line's note couldn't be read back");
        return { status: "changed", page };
      });
    },
  };
}
