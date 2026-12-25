// A friend's notes as an AI job reads them (specs/015-notes, "What the AI reads, job by job"): their lines, each with
// its written day and code's date, and What Nudge knows about them. Lines go only when tagged to the friend (by you or
// Nudge) on a page not in Recently deleted, never with crisis words, never a line in What Nudge knows (it goes as a
// fact), and never one marked "Nudge won't use this" (decision 24): the line itself (known = 'removed') or its whole
// note (notes.wont_use). Each job picks its own window and limit, and who will see what it writes (factsFor).
import { soundsLikeCrisis } from "../../rules/crisis.js";
import type { DateSpan, LineDate } from "../../rules/line-dates.js";
import type { Db } from "./pages.js";
import { type Audience, createKnowsStore, type Fact, factsFor, REPLACER, type Share } from "./knows.js";
import type pg from "pg";
import { plainName } from "../../rules/friend-names.js";
import { firstNameShared, shortNameOf } from "../friends/friends.js";
import { addDays } from "../../rules/today.js";

export interface AiLine {
  lineId: string;
  written: string;
  text: string;
  // Its first date, when it has one (a removed date is none).
  on: LineDate | null;
  // For factsFor, when the job's words reach a friend.
  share: Share | null;
  writtenOn: string;
  friendIds: string[];
  replacedBy: string | null;
  // When its note was made and its place in it, so lines written the same day go note by note, in order.
  noteMade: string;
  position: number;
}

// What goes about one friend: lines oldest first, and What Nudge knows (facts as worded, patterns as sentences).
export interface FriendNotes {
  lines: AiLine[];
  facts: string[];
  patterns: string[];
}

export const NO_NOTES: FriendNotes = { lines: [], facts: [], patterns: [] };

interface Row {
  line_id: string;
  written_on: string;
  text: string;
  share: Share | null;
  replaced_by: string | null;
  note_made: string;
  position: number;
  friend_ids: string[];
  starts_on: string | null;
  ends_on: string | null;
  span: DateSpan | null;
  state: string | null;
}

// Of line l: the friends it's tagged to, and its first date you haven't removed (d).
const TAGGED_TO = `array(select x.friend_id::text from note_tags x where x.line_id = l.id and x.user_id = l.user_id
               and x.state in ('you', 'auto') order by x.friend_id)`;
const FIRST_DATE = `left join lateral (
    select starts_on, ends_on, span, state from note_line_dates x
    where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed' order by x.place limit 1) d on true`;

// $1 the user, $2 the friend, $3 the first written day, $4 lines to read a page at a time, $5 the offset, $6 one line
// only, or null.
const LINES = `
  select l.id::text as line_id, l.written_on::text, l.text, l.share, l.replaced_by::text, n.created_at::text as note_made, l.position,
         ${TAGGED_TO} as friend_ids,
         d.starts_on::text, d.ends_on::text, d.span, d.state
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
  join note_tags t on t.line_id = l.id and t.user_id = l.user_id and t.friend_id = $2 and t.state in ('you', 'auto')
  ${FIRST_DATE}
  where l.user_id = $1 and l.written_on >= $3::date and ($6::uuid is null or l.id = $6::uuid)
    and l.known is null
  order by l.written_on desc, n.created_at desc, l.position desc limit $4 offset $5`;

// The friend's newest `most` lines written on or after `from` (only `lineId` when given), that `audience` may reach on
// `today`, oldest first.
export async function linesAbout(
  db: Db,
  userId: string,
  friendId: string,
  { from, most, audience, today, lineId = null }: { from: string; most: number; audience: Audience; today: string; lineId?: string | null },
): Promise<AiLine[]> {
  const rows = await firstRows((limit, offset) => db.query<Row>(LINES, [userId, friendId, from, limit, offset, lineId]), most, (lines) => factsFor(audience, lines.map(lineOf), today));
  return rows.reverse();
}

// $1 the user, $2 the friend, $3 and $4 the first and last day a date of the line's may touch to come first, $5 the
// message's words ('' for none), $6 the first written day of the rest (null for any), $7 lines a page, $8 the offset.
// Dated lines first, then those sharing a word with the message (Postgres's English words, so "pottery?" finds "got
// into pottery" and "the" finds nothing), then the newest.
const CHAT_LINES = `
  select l.id::text as line_id, l.written_on::text, l.text, l.share, l.replaced_by::text, n.created_at::text as note_made, l.position,
         ${TAGGED_TO} as friend_ids,
         d.starts_on::text, d.ends_on::text, d.span, d.state
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
  join note_tags t on t.line_id = l.id and t.user_id = l.user_id and t.friend_id = $2 and t.state in ('you', 'auto')
  ${FIRST_DATE}
  cross join lateral (select
    exists (select 1 from note_line_dates x
            where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed'
              and coalesce(x.ends_on, x.starts_on) >= $3::date and x.starts_on <= $4::date) as dated,
    tsvector_to_array(to_tsvector('english', l.text)) && tsvector_to_array(to_tsvector('english', $5)) as matches) r
  where l.user_id = $1 and l.known is null and (r.dated or $6::date is null or l.written_on >= $6::date)
  order by r.dated desc, r.matches desc, l.written_on desc, n.created_at desc, l.position desc limit $7 offset $8`;

// Oldest first, then note by note in the order they were made, each note's lines in order.
const inOrder = (a: AiLine, b: AiLine): number =>
  a.writtenOn.localeCompare(b.writtenOn) || a.noteMade.localeCompare(b.noteMade) || a.position - b.position;

// What the chat picks from a friend's lines (specs/015-notes, "What the AI reads, job by job"): lines with a date
// within `dated`, then lines sharing a word with `words`, then the newest written on or after `writtenFrom` (any day
// when null), at most `most`, oldest first. The chat's own answer is for you, so every share goes, each line with what
// reachOf needs to say who a text drafted with it may reach.
export async function chatLinesAbout(
  db: Db,
  userId: string,
  friendId: string,
  { dated, words, writtenFrom, most, today }: { dated: { from: string; to: string }; words: string; writtenFrom: string | null; most: number; today: string },
): Promise<AiLine[]> {
  const rows = await firstRows(
    (limit, offset) => db.query<Row>(CHAT_LINES, [userId, friendId, dated.from, dated.to, words, writtenFrom, limit, offset]),
    most,
    (lines) => factsFor({ to: "you" }, lines.map(lineOf), today),
  );
  return rows.sort((a, b) => inOrder(a, b));
}

// Your Me lines as the chat reads them (specs/015-notes, "What the AI reads": at most 10): What Nudge knows about you
// (`fact`, in Nudge's wording or your line's words), then lines with a date still to come, then the newest from the
// last 14 days; lines oldest first, then facts. The chat's answer is for you, so every share goes, each with what
// factsFor needs (a fact is replaced only while the line that replaced it is in What Nudge knows, as on your page). A
// line or fact with crisis words never goes, nor one whose fact you removed. A Me line tagged to a friend goes only in
// that friend's block, when the chat is about them: never the notes of a friend the chat isn't about (spec 010,
// decision 11), and never twice with two shares (from /code-review).
export type MeLine = AiLine & { fact: boolean };
export const ME_LINES_MOST = 10;
const ME_LINE_DAYS = 14;

// $1 the user, $2 today, $3 the first written day of the newest lines, $4 lines a page, $5 the offset.
const ME_LINES = `
  select l.id::text as line_id, l.written_on::text, l.text, l.known_text, r.rank = 0 as fact, l.share, ${REPLACER}::text as replaced_by, n.created_at::text as note_made, l.position,
         '{}'::text[] as friend_ids, d.starts_on::text, d.ends_on::text, d.span, d.state
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
  ${FIRST_DATE}
  cross join lateral (select case
    when l.known in ('you', 'nudge') then 0
    when exists (select 1 from note_line_dates x where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed'
                 and coalesce(x.ends_on, x.starts_on) >= $2::date) then 1
    when l.written_on >= $3::date then 2 end as rank) r
  where l.user_id = $1 and l.about_me in ('you', 'auto') and l.known is distinct from 'removed' and r.rank is not null
    and not exists (select 1 from note_tags x where x.line_id = l.id and x.user_id = l.user_id and x.state in ('you', 'auto'))
  order by r.rank, l.written_on desc, n.created_at desc, l.position desc limit $4 offset $5`;

export async function meLines(db: Db, userId: string, today: string): Promise<MeLine[]> {
  type MeRow = Row & { known_text: string | null; fact: boolean };
  const rows = await firstRows(
    (limit, offset) => db.query<MeRow>(ME_LINES, [userId, today, addDays(today, -ME_LINE_DAYS), limit, offset]),
    ME_LINES_MOST,
    (lines) => {
      const fine = lines.filter((l) => l.known_text === null || !soundsLikeCrisis(l.known_text));
      return factsFor({ to: "you" }, fine.map((l) => ({ ...lineOf(l), fact: l.fact, text: l.fact ? (l.known_text ?? l.text) : l.text })), today);
    },
  );
  return rows.sort((a, b) => Number(a.fact) - Number(b.fact) || inOrder(a, b));
}

// A line or fact that a search of your notes found, under one of the friends it's about; `matches` is how many of the
// search's words it has.
export type FoundLine = AiLine & { fact: boolean; matches: number; friend: { id: string; firstName: string; shortName: string } };

// $1 the user, $2 the friends (empty for all of yours), $3 the words, $4 and $5 the written days (null for any). One row
// for each friend a line is tagged to. The words match as in CHAT_LINES, and a phrase ("New York") when the line has all
// of its words; a slash is a space, or Postgres reads "hiking/climbing" as a file's path. A fact's own words count as its
// line's do.
const SEARCH = `
  select l.id::text as line_id, l.written_on::text, l.text, l.known_text, l.known is not null as fact, l.share, n.created_at::text as note_made, l.position,
         case when l.known is null then l.replaced_by::text else ${REPLACER}::text end as replaced_by,
         ${TAGGED_TO} as friend_ids, d.starts_on::text, d.ends_on::text, d.span, d.state, w.matches::int,
         f.id::text as friend_id, coalesce(f.first_name, f.name) as first_name, f.last_name, ${firstNameShared("f")} as shared
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
  join note_tags t on t.line_id = l.id and t.user_id = l.user_id and t.state in ('you', 'auto')
  join friends f on f.id = t.friend_id and f.user_id = l.user_id and f.deleted_at is null
  cross join lateral (select count(*) as matches from unnest($3::text[]) asked
    where to_tsvector('english', translate(l.text || ' ' || coalesce(l.known_text, ''), '/', ' '))
          @@ plainto_tsquery('english', translate(asked, '/', ' '))) w
  ${FIRST_DATE}
  where l.user_id = $1 and (l.known is null or l.known in ('you', 'nudge')) and (cardinality($3::text[]) = 0 or w.matches > 0)
    and (cardinality($2::uuid[]) = 0 or f.id = any($2::uuid[]))
    and ($4::date is null or l.written_on >= $4::date) and ($5::date is null or l.written_on <= $5::date)
  order by w.matches desc, l.written_on desc, n.created_at desc, l.position desc`;

// Every line and current fact about your friends (or just `friendIds`) with any of `words`, or all of them with no
// words, written on the days of `when`: more words first, then the newest. The answer is for you, so every share comes;
// never crisis words, a fact you removed or one a newer line replaced, as everywhere here.
export async function searchLines(
  db: Db,
  userId: string,
  { words, friendIds, when }: { words: string[]; friendIds: string[]; when: { from: string; to: string } | null },
  today: string,
): Promise<FoundLine[]> {
  type Found = Row & { known_text: string | null; fact: boolean; matches: number; friend_id: string; first_name: string; last_name: string | null; shared: boolean };
  const { rows } = await db.query<Found>(SEARCH, [userId, friendIds, words, when?.from ?? null, when?.to ?? null]);
  const fine = rows.filter((r) => !soundsLikeCrisis(r.text) && !soundsLikeCrisis(r.known_text ?? ""));
  const lines = fine.map((r) => ({
    ...lineOf(r),
    text: r.fact ? (r.known_text ?? r.text) : r.text,
    fact: r.fact,
    matches: r.matches,
    friend: { id: r.friend_id, firstName: r.first_name, shortName: plainName(shortNameOf({ firstName: r.first_name, lastName: r.last_name }, r.shared)) },
  }));
  return factsFor({ to: "you" }, lines, today);
}

// How many lines and current facts searchLines would find about each of `friendIds` with no words, by friend id, for
// "40 of 63" on every message about a friend: only the words are read, as the crisis words are code, not SQL.
export async function countLines(db: Db, userId: string, friendIds: string[]): Promise<Map<string, number>> {
  const { rows } = await db.query<{ friend_id: string; text: string; known_text: string | null }>(
    `select t.friend_id::text, l.text, l.known_text
     from note_tags t
     join friends f on f.id = t.friend_id and f.user_id = t.user_id and f.deleted_at is null
     join note_lines l on l.id = t.line_id and l.user_id = t.user_id
     join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null and not n.wont_use
     where t.user_id = $1 and t.friend_id = any($2::uuid[]) and t.state in ('you', 'auto')
       and case when l.known is null then l.replaced_by is null when l.known in ('you', 'nudge') then ${REPLACER} is null else false end`,
    [userId, friendIds],
  );
  const counts = new Map(friendIds.map((id) => [id, 0]));
  for (const r of rows) {
    if (soundsLikeCrisis(r.text) || soundsLikeCrisis(r.known_text ?? "")) continue;
    counts.set(r.friend_id, (counts.get(r.friend_id) ?? 0) + 1);
  }
  return counts;
}

// The first `most` rows `read` gives (a page of `most` at a time, from an offset) that aren't crisis lines and that
// `keep` keeps. The crisis words are code, not SQL, so pages are read until there are enough or none are left.
async function firstRows<R extends Row, T>(read: (limit: number, offset: number) => Promise<{ rows: R[] }>, most: number, keep: (rows: R[]) => T[]): Promise<T[]> {
  const kept: T[] = [];
  for (let offset = 0; kept.length < most; offset += most) {
    const { rows } = await read(most, offset);
    kept.push(...keep(rows.filter((r) => !soundsLikeCrisis(r.text))).slice(0, most - kept.length));
    if (rows.length < most) break;
  }
  return kept;
}

const lineOf = (row: Row): AiLine => ({
  lineId: row.line_id,
  written: row.written_on,
  text: row.text,
  on: row.starts_on === null || row.span === null ? null : { startsOn: row.starts_on, endsOn: row.ends_on, span: row.span, sure: row.state !== "guessed" },
  share: row.share,
  writtenOn: row.written_on,
  friendIds: row.friend_ids,
  replacedBy: row.replaced_by,
  noteMade: row.note_made,
  position: row.position,
});

// What Nudge knows about the friend that `audience` may reach on `today`: facts through factsFor, and patterns (counted
// from your own history, so only for you). Empty for a friend who isn't yours or is in Recently deleted.
export async function knownAbout(pool: pg.Pool, userId: string, friendId: string, audience: Audience, today: string): Promise<Pick<FriendNotes, "facts" | "patterns">> {
  const known = await currentKnown(pool, userId, friendId, today);
  return {
    facts: factsFor(audience, known.facts, today).map((f) => f.text),
    patterns: audience.to === "you" ? known.patterns : [],
  };
}

// What Nudge knows about the friend on `today`, for any audience: every current fact, each with what factsFor and
// reachOf need, and the patterns as sentences. A fact whose words or line have crisis words never goes, as a line with
// them never does.
export async function currentKnown(pool: pg.Pool, userId: string, friendId: string, today: string): Promise<{ facts: Fact[]; patterns: string[] }> {
  const known = await createKnowsStore(pool).knows(userId, friendId, today);
  return {
    facts: (known?.facts ?? []).filter((f) => !soundsLikeCrisis(f.lineText) && !soundsLikeCrisis(f.text)),
    patterns: (known?.patterns ?? []).map((p) => p.text),
  };
}
