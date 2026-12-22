// A friend's notes as an AI job reads them (specs/015-notes, "What the AI reads, job by job"): their lines, each with
// its written day and code's date, and What Nudge knows about them. Lines go only when tagged to the friend (by you or
// Nudge) on a page not in Recently deleted, never with crisis words, never a line in What Nudge knows (it goes as a
// fact), and never one whose fact you removed ("from then on the AI never gets it"). Each job picks its own window and limit, and who will see what it writes (factsFor).
import { soundsLikeCrisis } from "../../rules/crisis.js";
import type { DateSpan, LineDate } from "../../rules/line-dates.js";
import type { Db } from "./pages.js";
import { type Audience, createKnowsStore, factsFor, type Share } from "./knows.js";
import type pg from "pg";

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
  friend_ids: string[];
  starts_on: string | null;
  ends_on: string | null;
  span: DateSpan | null;
  state: string | null;
}

// $1 the user, $2 the friend, $3 the first written day, $4 lines to read a page at a time, $5 the offset, $6 one line
// only, or null.
const LINES = `
  select l.id::text as line_id, l.written_on::text, l.text, l.share, l.replaced_by::text,
         array(select x.friend_id::text from note_tags x where x.line_id = l.id and x.user_id = l.user_id
               and x.state in ('you', 'auto') order by x.friend_id) as friend_ids,
         d.starts_on::text, d.ends_on::text, d.span, d.state
  from note_lines l
  join notes n on n.id = l.note_id and n.user_id = l.user_id and n.deleted_at is null
  join note_tags t on t.line_id = l.id and t.user_id = l.user_id and t.friend_id = $2 and t.state in ('you', 'auto')
  left join lateral (
    select starts_on, ends_on, span, state from note_line_dates x
    where x.line_id = l.id and x.user_id = l.user_id and x.state <> 'removed' order by x.place limit 1) d on true
  where l.user_id = $1 and l.written_on >= $3::date and ($6::uuid is null or l.id = $6::uuid)
    and l.known is null
  order by l.written_on desc, l.position desc limit $4 offset $5`;

// The friend's newest `most` lines written on or after `from` (only `lineId` when given), that `audience` may reach on
// `today`, oldest first.
// The crisis words are code, not SQL, so lines are read a page at a time until there are enough or none are left.
export async function linesAbout(
  db: Db,
  userId: string,
  friendId: string,
  { from, most, audience, today, lineId = null }: { from: string; most: number; audience: Audience; today: string; lineId?: string | null },
): Promise<AiLine[]> {
  const kept: AiLine[] = [];
  for (let offset = 0; kept.length < most; offset += most) {
    const rows = (await db.query<Row>(LINES, [userId, friendId, from, most, offset, lineId])).rows;
    const lines = rows.filter((r) => !soundsLikeCrisis(r.text)).map(lineOf);
    kept.push(...factsFor(audience, lines, today).slice(0, most - kept.length));
    if (rows.length < most) break;
  }
  return kept.reverse();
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
});

// What Nudge knows about the friend that `audience` may reach on `today`: facts through factsFor, and patterns (counted
// from your own history, so only for you). Empty for a friend who isn't yours or is in Recently deleted.
export async function knownAbout(pool: pg.Pool, userId: string, friendId: string, audience: Audience, today: string): Promise<Pick<FriendNotes, "facts" | "patterns">> {
  const known = await createKnowsStore(pool).knows(userId, friendId, today);
  return {
    facts: factsFor(audience, known?.facts ?? [], today).map((f) => f.text),
    patterns: audience.to === "you" ? (known?.patterns ?? []).map((p) => p.text) : [],
  };
}
